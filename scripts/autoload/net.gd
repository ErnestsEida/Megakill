extends Node
## LAN co-op networking hub (autoload "Net"). All RPCs live here (same node path on every peer).
## See dev-docs/CONTRACTS_0.4_NET.md for the architecture.
##
## ---------------------------------------------------------------- session API
##   offline: is_online() == false, is_host() == true, is_authority() == true, local_id() == 1, player_count() == 1
##   host(player_name) -> Error            start a server (we are peer 1 and a player)
##   join(ip, player_name) -> Error        connect to a host (result: lobby_updated / session_ended("...") )
##   leave()                               disconnect (host leaving ends the session for everyone)
##   set_local_info(name, color) / set_ready(bool)
##   players: {peer_id: {"name", "color", "ready", "slot", "ping"}}   (includes the local player)
##   start_discovery() / stop_discovery()  -> servers_found(list[{ip, name, players, max, version, in_game}])
##       (delegated to scripts/net/discovery.gd if present: it should implement start_discovery(),
##        stop_discovery(), set_advertising(enabled: bool) and emit Net.servers_found itself;
##        Net.advertise_info() returns the dictionary to broadcast)
##   start_game(opts)  (host) every peer resets Run with the same options + seed and loads the game scene
##   last_end_reason   why the last session ended (menus can show it)
##   ping_ms(peer)     round-trip time to that peer (host measures, broadcast to everyone)
##   signals: peer_joined(id), peer_left(id), lobby_updated, session_started, session_ended(reason), servers_found(list)
##
## ---------------------------------------------------------------- entity API (phase-2 agents use these)
##   register(node, id := -1) -> int        give a node a net_id (host assigns; clients pass the host's id)
##   get_entity(id) -> Node / net_id_of(node) -> int (-1 if none)
##   is_puppet(node) -> bool                node is a client-side mirror of a host entity
##   spawn(script_path, props := {}, parent := null) -> Node
##        HOST/offline: creates script.new(), sets props (incl. "position", "velocity", ...), add_child, registers
##        and (online) makes every client create the same object with the same net_id (meta "net_puppet" = true).
##        Clients calling it get null (only the host spawns world objects).
##   despawn(node)                          host: free it everywhere (clients: frees only the local mirror)
##   entity_call(node, method, args := [])  host -> every client calls node.method(args...) on its mirror
##   request_call(node, method, args := [])  client -> host calls node.method(args...) on the real entity
##   broadcast_static(script_path, method, args := [])  every OTHER peer calls load(script_path).method(args...)
##        (e.g. one-shot FX). The caller runs its own copy locally.
##   request_damage(enemy, info)            client -> host applies info (premultiplied) to the enemy
##   damage_player(peer, amount, from_pos, source) / heal_player(peer, amount) / impulse_player(peer, v)
##   revive_player(peer, hp_frac := 0.5)
##   Player API on a REMOTE player (player.is_remote) forwards take_damage/heal/add_impulse to its owner.
##
## Enemies: EnemyBase does its own replication (spawn on _ready, 20 Hz snapshots, hits, death).

signal peer_joined(id: int)
signal peer_left(id: int)
signal lobby_updated
signal session_started
signal session_ended(reason: String)
signal servers_found(list: Array)

const GAME_PORT := 24565
const DISCOVERY_PORT := 24566
const MAX_PLAYERS := 4
const PROTOCOL_VERSION := "redline-0.4.0"
const COLORS := [Color(0.95, 0.25, 0.2), Color(0.25, 0.75, 1.0), Color(1.0, 0.8, 0.2), Color(0.4, 0.95, 0.45)]
const MENU_SCENE := "res://scenes/main_menu.tscn"

var players := {}
var in_game := false
var local_name := "Player"
var local_color: Variant = null           # Color or "#rrggbb"; null/"" = Settings colour, else slot colour
var lobby_options := {}                    # host-chosen run options shown in the lobby (e.g. {"difficulty": 2})
## session_ended reason codes (the lobby maps them to text; "left" = we left on purpose, show nothing)
const END_REASON_TEXT := {"host_left": "HOST LEFT THE GAME", "kicked": "KICKED BY THE HOST",
	"version_mismatch": "VERSION MISMATCH", "full": "LOBBY IS FULL", "in_game": "GAME ALREADY IN PROGRESS",
	"connection_failed": "COULD NOT CONNECT", "timeout": "CONNECTION TIMED OUT", "left": ""}
var last_end_reason := ""
var port := GAME_PORT

var entities := {}          # net_id -> Node
var _next_id := 1
var _peer: ENetMultiplayerPeer = null
var _pending_hello := {}     # peer -> seconds waited (host)
var _ping_t := 0.0
var _ready_tokens := {}      # peer -> scene token (host)
var _discovery: Node = null      # LanDiscovery listening for hosts (start_discovery)
var _advertiser: Node = null     # LanDiscovery advertising our lobby (host)
var _closing := false
var _join_t := -1.0              # client: seconds since join() until the host accepted us

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--net-port="):
			port = int(a.substr(11))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

# ================================================================ queries
func is_online() -> bool:
	return _peer != null and multiplayer.has_multiplayer_peer() \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func is_host() -> bool:
	return not is_online() or multiplayer.is_server()

## True where world simulation (enemies, director, run state) must run.
func is_authority() -> bool:
	return is_host()

func local_id() -> int:
	return multiplayer.get_unique_id() if is_online() else 1

func player_count() -> int:
	return maxi(1, players.size()) if is_online() else 1

func ping_ms(peer: int) -> float:
	return float(players.get(peer, {}).get("ping", -1.0))   # -1 = not measured yet (host's own entry stays 0)

func slot_of(peer: int) -> int:
	return int(players.get(peer, {}).get("slot", 0))

func color_of(peer: int) -> Color:
	var c = players.get(peer, {}).get("color", null)
	if c is Color and c.r >= 0.0:
		return c
	if c is String and c != "" and Color.html_is_valid(c):
		return Color.html(c)
	return COLORS[slot_of(peer) % COLORS.size()]

## Same as ping_ms (lobby API name).
func get_ping(peer: int) -> float:
	return ping_ms(peer)

## Colour argument (Color, "#rrggbb", null) -> stored html string; falls back to the slot colour.
func _norm_color(c: Variant, slot: int) -> String:
	if c is Color and c.r >= 0.0:
		return "#" + (c as Color).to_html(false)
	if c is String and c != "" and Color.html_is_valid(c):
		return "#" + Color.html(c).to_html(false)
	return "#" + (COLORS[maxi(slot, 0) % COLORS.size()] as Color).to_html(false)

func _settings_name() -> String:
	return Settings.player_name() if Settings.has_method("player_name") else "Player"

func _settings_color() -> Variant:
	return Settings.player_color() if Settings.has_method("player_color") else null

func name_of(peer: int) -> String:
	return str(players.get(peer, {}).get("name", "Player %d" % peer))

# ================================================================ session
func host(player_name := "") -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		_peer = null
		last_end_reason = "connection_failed"
		return err
	multiplayer.multiplayer_peer = _peer
	local_name = _clean_name(player_name if player_name != "" else _settings_name())
	if local_color == null or (local_color is String and local_color == ""):
		local_color = _settings_color()
	players = {1: _make_info(local_name, 0, local_color)}
	players[1]["ready"] = true   # the host counts as ready
	lobby_options = {"difficulty": Run.difficulty}
	in_game = false
	_set_advertising(true)
	lobby_updated.emit()
	return OK

func join(ip: String, player_name := "") -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(ip.strip_edges(), port)
	if err != OK:
		_peer = null
		last_end_reason = "connection_failed"
		return err
	multiplayer.multiplayer_peer = _peer
	local_name = _clean_name(player_name if player_name != "" else _settings_name())
	if local_color == null or (local_color is String and local_color == ""):
		local_color = _settings_color()
	_join_t = 0.0
	players = {}
	in_game = false
	return OK

func leave() -> void:
	if _peer == null:
		return
	_closing = true
	_join_t = -1.0
	last_end_reason = "left"
	_set_advertising(false)
	_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_peer = null
	players.clear()
	entities.clear()
	in_game = false
	_ready_tokens.clear()
	_pending_hello.clear()
	_closing = false

func set_local_info(player_name: String, color: Variant = null) -> void:
	local_name = _clean_name(player_name)
	local_color = color
	if is_online():
		var c := _norm_color(color, slot_of(local_id()))
		if is_host():
			_rpc_update_info(local_name, c)
		else:
			_rpc_update_info.rpc_id(1, local_name, c)

## Lobby API: name + colour (Color or "#rrggbb").
func set_player_info(player_name: String, color_html: Variant = null) -> void:
	set_local_info(player_name, color_html)

## Host: remove a player from the lobby (they get session_ended("kicked")).
func kick(peer: int) -> void:
	if not (is_online() and is_host()) or peer == 1 or not players.has(peer):
		return
	_rpc_rejected.rpc_id(peer, "kicked")
	get_tree().create_timer(0.3).timeout.connect(func(): if _peer: _peer.disconnect_peer(peer))

## Host: change a lobby option (shown to everyone, used by start_game).
func set_lobby_option(key: String, value: Variant) -> void:
	if is_online() and not is_host():
		return
	lobby_options[key] = value
	if is_online():
		_rpc_lobby_options.rpc(lobby_options)
	lobby_updated.emit()

@rpc("authority", "call_remote", "reliable")
func _rpc_lobby_options(o: Dictionary) -> void:
	lobby_options = o
	lobby_updated.emit()

func set_ready(r: bool) -> void:
	if not is_online():
		return
	if is_host():
		_rpc_set_ready(r)
	else:
		_rpc_set_ready.rpc_id(1, r)

## Client: listen for LAN hosts; servers_found(list) fires as the list changes.
func start_discovery() -> void:
	if _discovery != null:
		return
	_discovery = _new_lan_discovery("Discovery")
	if _discovery == null:
		return
	_discovery.servers_found.connect(func(list): servers_found.emit(list))
	_discovery.listen()

func stop_discovery() -> void:
	if _discovery != null:
		if _discovery.has_method("stop_listening"):
			_discovery.stop_listening()
		_discovery.queue_free()
		_discovery = null

func _new_lan_discovery(n: String) -> Node:
	if not ResourceLoader.exists("res://scripts/net/discovery.gd"):
		return null
	var d: Node = load("res://scripts/net/discovery.gd").new()
	d.name = n
	if "version" in d:
		d.version = PROTOCOL_VERSION
	add_child(d)
	return d

func advertise_info() -> Dictionary:
	return {"name": name_of(1) if players.has(1) else local_name, "players": players.size(), "max": MAX_PLAYERS,
		"version": PROTOCOL_VERSION, "in_game": in_game, "port": port}

func _set_advertising(on: bool) -> void:
	if on:
		if _advertiser == null:
			_advertiser = _new_lan_discovery("Advertiser")
		if _advertiser:
			_advertiser.advertise(advertise_info())
	elif _advertiser != null:
		if _advertiser.has_method("stop_advertising"):
			_advertiser.stop_advertising()
		_advertiser.queue_free()
		_advertiser = null

func _update_advertising() -> void:
	if _advertiser != null and _advertiser.has_method("update_info"):
		_advertiser.update_info(advertise_info())

## Host: every peer resets Run with these options (+ a shared seed) and loads the game scene.
func start_game(opts := {}) -> void:
	if not is_online() or not is_host():
		return
	var o: Dictionary = lobby_options.duplicate()
	o.merge(opts, true)
	if not o.has("seed"):
		o["seed"] = randi()
	if not o.has("difficulty"):
		o["difficulty"] = Run.difficulty
	_rpc_start_game.rpc(o)
	_rpc_start_game(o)

func _make_info(n: String, slot: int, color: Variant = null) -> Dictionary:
	return {"name": n, "color": _norm_color(color, slot), "ready": false, "slot": slot, "ping": (0.0 if slot == 0 else -1.0)}

func _clean_name(n: String) -> String:
	n = n.strip_edges().substr(0, 16)
	return n if n != "" else "Player"

func _free_slot() -> int:
	var used := []
	for id in players:
		used.append(int(players[id]["slot"]))
	for s in MAX_PLAYERS:
		if s not in used:
			return s
	return -1

func _broadcast_players() -> void:
	if is_online() and is_host():
		_rpc_players.rpc(players)
		_update_advertising()
	lobby_updated.emit()

# ---------------------------------------------------------------- multiplayer callbacks
func _on_peer_connected(id: int) -> void:
	if is_host():
		_pending_hello[id] = 0.0   # must say hello within 5 s

func _on_peer_disconnected(id: int) -> void:
	_pending_hello.erase(id)
	_ready_tokens.erase(id)
	if players.has(id):
		var n := name_of(id)
		players.erase(id)
		peer_left.emit(id)
		_broadcast_players()
		if in_game:
			Events.hud_message.emit("%s LEFT THE GAME" % n.to_upper(), 2.5)
			var s := session()
			if s:
				s.on_peer_left(id)

func _on_connected_to_server() -> void:
	_rpc_hello.rpc_id(1, local_name, PROTOCOL_VERSION, _norm_color(local_color, -1) if local_color != null else "")

func _on_connection_failed() -> void:
	_end_session("connection_failed")

func _on_server_disconnected() -> void:
	_end_session("host_left")

func _end_session(reason: String) -> void:
	if _closing:
		return
	last_end_reason = reason
	var was_in_game := in_game
	leave()
	session_ended.emit(reason)
	if was_in_game:
		Run.active = false
		Events.hud_message.emit(str(END_REASON_TEXT.get(reason, reason)), 3.0)
		if ResourceLoader.exists(MENU_SCENE) and not Game.autotest:
			Run.quit_to_menu()

func _process(delta: float) -> void:
	if _join_t >= 0.0 and _peer != null:
		_join_t += delta
		if players.has(local_id()) and is_online():
			_join_t = -1.0
		elif _join_t > 8.0:
			_end_session("timeout")
			return
	if not is_online():
		return
	if is_host():
		for id in _pending_hello.keys():
			_pending_hello[id] += delta
			if _pending_hello[id] > 5.0:
				_pending_hello.erase(id)
				_peer.disconnect_peer(id)
		_ping_t -= delta
		if _ping_t <= 0.0:
			_ping_t = 1.0
			_rpc_ping.rpc(Time.get_ticks_msec())
			_rpc_pings.rpc(_ping_table())

func _ping_table() -> Dictionary:
	var t := {}
	for id in players:
		t[id] = players[id].get("ping", 0.0)
	return t

# ---------------------------------------------------------------- lobby RPCs
@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(pname: String, version: String, color: String) -> void:
	if not is_host():
		return
	var id := multiplayer.get_remote_sender_id()
	_pending_hello.erase(id)
	var reason := ""
	if version != PROTOCOL_VERSION:
		reason = "version_mismatch"
	elif in_game:
		reason = "in_game"
	elif players.size() >= MAX_PLAYERS or _free_slot() < 0:
		reason = "full"
	if reason != "":
		_rpc_rejected.rpc_id(id, reason)
		get_tree().create_timer(0.3).timeout.connect(func(): if _peer: _peer.disconnect_peer(id))
		return
	players[id] = _make_info(_clean_name(pname), _free_slot(), color if color != "" else null)
	_broadcast_players()
	_rpc_lobby_options.rpc_id(id, lobby_options)
	peer_joined.emit(id)

@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason: String) -> void:
	_end_session(reason)

@rpc("authority", "call_remote", "reliable")
func _rpc_players(p: Dictionary) -> void:
	var before := players.keys()
	players = p
	for id in before:
		if not players.has(id) and id != local_id():
			peer_left.emit(id)
			var s := session()
			if s:
				s.on_peer_left(id)
	for id in players:
		if id not in before:
			peer_joined.emit(id)
	lobby_updated.emit()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_update_info(pname: String, color: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = 1
	if not players.has(id):
		return
	players[id]["name"] = _clean_name(pname)
	players[id]["color"] = _norm_color(color, slot_of(id))
	_broadcast_players()

@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_ready(r: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		id = 1
	if players.has(id):
		players[id]["ready"] = r
		_broadcast_players()

@rpc("authority", "call_remote", "unreliable")
func _rpc_ping(t: int) -> void:
	_rpc_pong.rpc_id(1, t)

@rpc("any_peer", "call_remote", "unreliable")
func _rpc_pong(t: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if players.has(id):
		players[id]["ping"] = float(Time.get_ticks_msec() - t)

@rpc("authority", "call_remote", "unreliable")
func _rpc_pings(t: Dictionary) -> void:
	for id in t:
		if players.has(id):
			players[id]["ping"] = t[id]

# ---------------------------------------------------------------- game flow RPCs
@rpc("authority", "call_remote", "reliable")
func _rpc_start_game(opts: Dictionary) -> void:
	in_game = true
	_update_advertising()
	_ready_tokens.clear()
	entities.clear()
	session_started.emit()
	Run.start_coop_run(opts)

## Called by main.gd (online) once the game scene is built. Host collects these before starting rounds.
func report_scene_ready() -> void:
	if not is_online():
		return
	var token := scene_token()
	if is_host():
		_ready_tokens[1] = token
	else:
		_rpc_scene_ready.rpc_id(1, token)

func scene_token() -> String:
	return "%d:%d" % [Run.map_index, Run.loop]

@rpc("any_peer", "call_remote", "reliable")
func _rpc_scene_ready(token: String) -> void:
	_ready_tokens[multiplayer.get_remote_sender_id()] = token

## Host: true once every connected player reported the current scene ready.
func all_ready() -> bool:
	var token := scene_token()
	for id in players:
		if _ready_tokens.get(id, "") != token:
			return false
	return true

## Host: map change for everybody.
func host_next_map() -> void:
	_rpc_next_map.rpc()
	_rpc_next_map()

@rpc("authority", "call_remote", "reliable")
func _rpc_next_map() -> void:
	entities.clear()
	Run._next_map_local()

## Client: asks the host to go through the portal.
func request_portal() -> void:
	if is_host():
		var s := session()
		if s:
			s.portal_request(1)
	else:
		_rpc_portal_request.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_portal_request() -> void:
	var s := session()
	if s and is_host():
		s.portal_request(multiplayer.get_remote_sender_id())

@rpc("authority", "call_remote", "reliable")
func _rpc_run_over() -> void:
	Run.end_run()

func host_run_over() -> void:
	_rpc_run_over.rpc()
	Run.end_run()

## Host: restart the whole co-op run (same options, new seed).
func host_restart() -> void:
	start_game({"difficulty": Run.difficulty})

# ---------------------------------------------------------------- director state
## Host -> clients: director/round state (reliable, sent on every change).
func send_director_state(d: Dictionary) -> void:
	if is_online() and is_host():
		_rpc_director.rpc(d)

@rpc("authority", "call_remote", "reliable")
func _rpc_director(d: Dictionary) -> void:
	var dir := _director()
	if dir and dir.has_method("apply_net_state"):
		dir.apply_net_state(d)

## Client -> host: picked an upgrade card (host waits for everybody).
func send_upgrade_picked(id: String) -> void:
	if not is_online():
		return
	if is_host():
		var dir := _director()
		if dir:
			dir.net_upgrade_picked(1)
	else:
		_rpc_upgrade_picked.rpc_id(1, id)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_upgrade_picked(_id: String) -> void:
	var dir := _director()
	if dir and is_host():
		dir.net_upgrade_picked(multiplayer.get_remote_sender_id())

func _director() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null("RoundDirector") if sc else null

func session() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null("NetSession") if sc else null

# ================================================================ entities
func register(node: Node, id := -1) -> int:
	if id < 0:
		id = _next_id
		_next_id += 1
	entities[id] = node
	node.set_meta("net_id", id)
	if not node.tree_exiting.is_connected(_on_entity_exit):
		node.tree_exiting.connect(_on_entity_exit.bind(id))
	return id

func _on_entity_exit(id: int) -> void:
	entities.erase(id)

func get_entity(id: int) -> Node:
	var n = entities.get(id, null)
	return n if n != null and is_instance_valid(n) else null

func net_id_of(node: Node) -> int:
	return int(node.get_meta("net_id", -1)) if node != null else -1

func is_puppet(node: Node) -> bool:
	return node != null and bool(node.get_meta("net_puppet", false))

# ---------------------------------------------------------------- generic replicated spawns
func spawn(script_path: String, props := {}, parent: Node = null) -> Node:
	if is_online() and not is_host():
		return null
	var n := _make(script_path, props)
	(parent if parent else get_tree().current_scene).add_child(n)
	if is_online():
		var id := register(n)
		_rpc_spawn.rpc(id, script_path, _sanitize(props))
	return n

func _make(script_path: String, props: Dictionary) -> Node:
	var n: Node = load(script_path).new()
	for k in props:
		n.set(k, props[k])
	return n

@rpc("authority", "call_remote", "reliable")
func _rpc_spawn(id: int, script_path: String, props: Dictionary) -> void:
	var sc := get_tree().current_scene
	if sc == null or not ResourceLoader.exists(script_path):
		return
	var n := _make(script_path, props)
	n.set_meta("net_puppet", true)
	register(n, id)
	sc.add_child(n)

func despawn(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var id := net_id_of(node)
	if is_online() and is_host() and id >= 0:
		_rpc_despawn.rpc(id)
	node.queue_free()

@rpc("authority", "call_remote", "reliable")
func _rpc_despawn(id: int) -> void:
	var n := get_entity(id)
	if n:
		n.queue_free()

func entity_call(node: Node, method: String, args := []) -> void:
	var id := net_id_of(node)
	if is_online() and is_host() and id >= 0:
		_rpc_entity_call.rpc(id, method, _sanitize(args))

@rpc("authority", "call_remote", "reliable")
func _rpc_entity_call(id: int, method: String, args: Array) -> void:
	var n := get_entity(id)
	if n and n.has_method(method):
		n.callv(method, args)

func request_call(node: Node, method: String, args := []) -> void:
	var id := net_id_of(node)
	if not is_online() or is_host():
		if node and node.has_method(method):
			node.callv(method, args)
		return
	if id >= 0:
		_rpc_request_call.rpc_id(1, id, method, _sanitize(args))

@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_call(id: int, method: String, args: Array) -> void:
	var n := get_entity(id)
	if n and is_host() and n.has_method(method):
		n.callv(method, args)

func broadcast_static(script_path: String, method: String, args := []) -> void:
	if is_online():
		_rpc_static.rpc(script_path, method, _sanitize(args))

@rpc("any_peer", "call_remote", "reliable")
func _rpc_static(script_path: String, method: String, args: Array) -> void:
	if ResourceLoader.exists(script_path):
		var s: Script = load(script_path)
		Callable(s, method).callv(args)

## Strip anything that can't (or shouldn't) cross the wire: Nodes/Objects.
func _sanitize(v: Variant) -> Variant:
	if v is Dictionary:
		var d := {}
		for k in v:
			var x = v[k]
			if x is Object:
				continue
			d[k] = _sanitize(x)
		return d
	if v is Array:
		var a := []
		for x in v:
			a.append(null if x is Object else _sanitize(x))
		return a
	return v

# ---------------------------------------------------------------- enemies (used by EnemyBase)
func announce_enemy(e: Node) -> void:
	if not (is_online() and is_host()):
		return
	var path: String = e.get_script().resource_path
	if path == "" or not path.begins_with("res://"):
		return   # inner-class enemies (e.g. totems) need custom replication (NET-ENEMIES)
	var id := register(e)
	var flags := {"boss": e.is_boss, "split": e.is_split_child, "max_hp": e.max_hp, "hp": e.hp,
		"yaw": e.rotation.y, "shield": e.shield_hp}
	_rpc_spawn_enemy.rpc(id, path, e.global_position, e.elite_mods, flags)

@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_enemy(id: int, path: String, pos: Vector3, mods: Array, flags: Dictionary) -> void:
	var sc := get_tree().current_scene
	if sc == null or not ResourceLoader.exists(path) or get_entity(id) != null:
		return
	var e: Node3D = load(path).new()
	e.set_meta("net_puppet", true)
	if not mods.is_empty():
		Elites.prepare(e, mods)
	e.is_boss = bool(flags.get("boss", false))
	e.is_split_child = bool(flags.get("split", false))
	e.position = pos
	e.rotation.y = float(flags.get("yaw", 0.0))
	register(e, id)
	sc.add_child(e)
	e.hp = float(flags.get("hp", e.hp))
	e.max_hp = float(flags.get("max_hp", e.max_hp))
	e.shield_hp = float(flags.get("shield", e.shield_hp))
	if e.is_boss:
		Events.boss_spawned.emit(e)

func send_enemy_snaps(f: PackedFloat32Array, s: PackedStringArray) -> void:
	_rpc_enemy_snaps.rpc(f, s)

@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_enemy_snaps(f: PackedFloat32Array, s: PackedStringArray) -> void:
	var stride := 13
	var n := s.size()
	for i in n:
		var b := i * stride
		if b + stride > f.size():
			break
		var e := get_entity(int(f[b]))
		if e and e.has_method("net_push_snapshot"):
			e.net_push_snapshot(f.slice(b, b + stride), s[i])

func send_enemy_hit(e: Node, info: Dictionary, except_peer := 0) -> void:
	var id := net_id_of(e)
	if id < 0:
		return
	var clean: Dictionary = _sanitize(info)
	for p in players:
		if p != 1 and p != except_peer:
			_rpc_enemy_hit.rpc_id(p, id, clean)

@rpc("authority", "call_remote", "reliable")
func _rpc_enemy_hit(id: int, info: Dictionary) -> void:
	var e := get_entity(id)
	if e and e.has_method("net_remote_hit"):
		e.net_remote_hit(info)

func send_enemy_death(e: Node, info: Dictionary) -> void:
	var id := net_id_of(e)
	if id >= 0:
		_rpc_enemy_die.rpc(id, _sanitize(info))

@rpc("authority", "call_remote", "reliable")
func _rpc_enemy_die(id: int, info: Dictionary) -> void:
	var e := get_entity(id)
	if e and not e.dead:
		info["net_remote"] = true
		e.die(info)

func request_damage(e: Node, info: Dictionary) -> void:
	var id := net_id_of(e)
	if id < 0 or not is_online():
		return
	var clean: Dictionary = _sanitize(info)
	clean["premultiplied"] = true
	clean["peer"] = local_id()
	_rpc_damage.rpc_id(1, id, clean)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_damage(id: int, info: Dictionary) -> void:
	if not is_host():
		return
	var e := get_entity(id)
	if e == null or e.dead:
		return
	info["peer"] = multiplayer.get_remote_sender_id()
	info["premultiplied"] = true
	e.take_damage(info)

func request_knockback(e: Node, v: Vector3) -> void:
	var id := net_id_of(e)
	if id >= 0 and is_online() and not is_host():
		_rpc_knock.rpc_id(1, id, v)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_knock(id: int, v: Vector3) -> void:
	var e := get_entity(id)
	if e and is_host() and not e.dead:
		e.knockback(v)

# ---------------------------------------------------------------- players
## Local player -> everyone (30 Hz). Dictionary built by Player.net_state().
func send_player_state(st: Dictionary) -> void:
	_rpc_player_state.rpc(st)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_player_state(st: Dictionary) -> void:
	var s := session()
	if s:
		s.on_player_state(multiplayer.get_remote_sender_id(), st)

func damage_player(peer: int, amount: float, from_pos: Vector3, source: String) -> void:
	if peer == local_id():
		if Game.player:
			Game.player.take_damage(amount, from_pos, source)
	elif is_online():
		_rpc_player_damage.rpc_id(peer, amount, from_pos, source)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_player_damage(amount: float, from_pos: Vector3, source: String) -> void:
	if Game.player and is_instance_valid(Game.player):
		Game.player.take_damage(amount, from_pos, source)

func heal_player(peer: int, amount: float) -> void:
	if peer == local_id():
		if Game.player:
			Game.player.heal(amount)
	elif is_online():
		_rpc_player_heal.rpc_id(peer, amount)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_player_heal(amount: float) -> void:
	if Game.player and is_instance_valid(Game.player):
		Game.player.heal(amount)

func impulse_player(peer: int, v: Vector3) -> void:
	if peer == local_id():
		if Game.player:
			Game.player.add_impulse(v)
	elif is_online():
		_rpc_player_impulse.rpc_id(peer, v)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_player_impulse(v: Vector3) -> void:
	if Game.player and is_instance_valid(Game.player):
		Game.player.add_impulse(v)

func revive_player(peer: int, hp_frac := 0.5) -> void:
	if peer == local_id():
		if Game.player:
			Game.player.net_revive(hp_frac)
	elif is_online():
		_rpc_player_revive.rpc_id(peer, hp_frac)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_player_revive(hp_frac: float) -> void:
	if Game.player and is_instance_valid(Game.player):
		Game.player.net_revive(hp_frac)

## Host -> everyone: revive progress for HUD (peer being revived, 0..1).
func send_revive_progress(peer: int, t: float) -> void:
	_rpc_revive_progress.rpc(peer, t)

@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_revive_progress(peer: int, t: float) -> void:
	var s := session()
	if s:
		s.revive_progress[peer] = t

# ---------------------------------------------------------------- test helpers
## Host -> all: generic message for multi-process tests (barriers etc).
func test_msg(msg: Dictionary) -> void:
	if is_online():
		_rpc_test.rpc(msg)

signal test_message(from: int, msg: Dictionary)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_test(msg: Dictionary) -> void:
	test_message.emit(multiplayer.get_remote_sender_id(), msg)
