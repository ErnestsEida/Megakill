extends Node
## Per-scene co-op session node ("NetSession", child of the game scene, only when Net.is_online()).
## - creates / removes remote player puppets
## - batches enemy snapshots (host, 20 Hz) into one packet
## - host: waits until every peer has loaded the map before starting rounds
## - host: downed / revive tracking, all-down -> run over, portal countdown
##
## API: remotes {peer: Player}, player_for_peer(peer), peer_of(player), revive_progress {peer: 0..1},
##      portal_countdown (s, -1 = none), start_when_ready(director)

const PLAYER := preload("res://scripts/player/player.gd")
const REVIVE_TIME := 3.0
const REVIVE_RADIUS := 2.5

var main: Node
var remotes := {}              # peer -> Player (remote puppet)
var revive_progress := {}      # peer -> 0..1 (host computes, clients receive)
var portal_countdown := -1.0
var _portal_requests := {}
var _rows_f := PackedFloat32Array()
var _rows_s := PackedStringArray()
var _queued := {}
var _director: Node = null
var _waiting_start := false
var _wait_t := 0.0
var _run_over_sent := false
var _all_down_t := 0.0
var _revive_send_t := 0.0
var _last_countdown_shown := -1

func _ready() -> void:
	name = "NetSession"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for id in Net.players:
		if id != Net.local_id():
			add_remote(id)
	Net.lobby_updated.connect(_sync_remotes)

func _sync_remotes() -> void:
	for id in Net.players:
		if id != Net.local_id() and not remotes.has(id):
			add_remote(id)
	for id in remotes.keys():
		if not Net.players.has(id):
			on_peer_left(id)

func add_remote(peer: int) -> Player:
	var p: Player = PLAYER.new()
	p.is_remote = true
	p.owner_peer = peer
	p.player_name = Net.name_of(peer)
	p.name = "Remote_%d" % peer
	var spawn: Transform3D = Game.map.get_player_spawn() if Game.map else Transform3D.IDENTITY
	p.position = spawn_offset(spawn, Net.slot_of(peer))
	get_parent().add_child(p)
	remotes[peer] = p
	return p

static func spawn_offset(spawn: Transform3D, slot: int) -> Vector3:
	var side := spawn.basis.x.normalized()
	var offs := [0.0, 1.6, -1.6, 3.2]
	return spawn.origin + side * offs[clampi(slot, 0, 3)]

func on_peer_left(peer: int) -> void:
	var p: Node = remotes.get(peer, null)
	remotes.erase(peer)
	revive_progress.erase(peer)
	_portal_requests.erase(peer)
	if p != null and is_instance_valid(p):
		p.queue_free()
	if Net.is_host():
		var dir := Net._director()
		if dir and dir.has_method("net_peer_left"):
			dir.net_peer_left(peer)

func on_player_state(peer: int, st: Dictionary) -> void:
	var p: Player = remotes.get(peer, null)
	if p == null and Net.players.has(peer):
		p = add_remote(peer)
	if p != null and is_instance_valid(p):
		p.net_push_state(st)

func player_for_peer(peer: int) -> Player:
	if peer == Net.local_id():
		return Game.player
	return remotes.get(peer, null)

func peer_of(p: Node) -> int:
	if p == Game.player:
		return Net.local_id()
	return int(p.get("owner_peer")) if p != null else 0

# ---------------------------------------------------------------- enemy snapshots (host)
func queue_enemy(e: Node) -> void:
	if _queued.has(e):
		return
	_queued[e] = true
	var row: Array = e.net_snapshot_row()
	if row[0] < 0.0:
		return
	for v in row:
		_rows_f.append(v)
	_rows_s.append(str(e.state))

func _physics_process(delta: float) -> void:
	if not Net.is_online():
		return
	if _rows_s.size() > 0:
		Net.send_enemy_snaps(_rows_f, _rows_s)
		_rows_f = PackedFloat32Array()
		_rows_s = PackedStringArray()
	_queued.clear()
	if Net.is_host():
		_host_tick(delta)

# ---------------------------------------------------------------- host logic
func start_when_ready(director: Node) -> void:
	_director = director
	_waiting_start = true
	_wait_t = 0.0

func _host_tick(delta: float) -> void:
	if _waiting_start:
		_wait_t += delta
		if Net.all_ready() or _wait_t > 15.0:
			_waiting_start = false
			if _director and is_instance_valid(_director):
				_director.begin()
	_revive_tick(delta)
	_portal_tick(delta)

func _all_players() -> Array:
	var out := []
	if Game.player != null and is_instance_valid(Game.player):
		out.append(Game.player)
	for id in remotes:
		var p: Node = remotes[id]
		if is_instance_valid(p):
			out.append(p)
	return out

func _revive_tick(delta: float) -> void:
	if Run.practice or not Run.active:
		return
	var all := _all_players()
	if all.is_empty():
		return
	var alive := all.filter(func(p): return not p.dead)
	if alive.is_empty():
		_all_down_t += delta
		if _all_down_t > 0.5 and not _run_over_sent and Run.active:   # grace: second winds revive instantly
			_run_over_sent = true
			Net.host_run_over()
		return
	_all_down_t = 0.0
	for p in all:
		var peer := peer_of(p)
		if not p.dead:
			revive_progress.erase(peer)
			continue
		var near := false
		for a in alive:
			if a.global_position.distance_to(p.global_position) < REVIVE_RADIUS:
				near = true
				break
		var t: float = revive_progress.get(peer, 0.0)
		t = t + delta / REVIVE_TIME if near else maxf(0.0, t - delta / REVIVE_TIME)
		revive_progress[peer] = t
		if t >= 1.0:
			revive_progress.erase(peer)
			Net.revive_player(peer, 0.5)
	_revive_send_t -= delta
	if _revive_send_t <= 0.0:
		_revive_send_t = 0.1
		for peer in revive_progress:
			Net.send_revive_progress(peer, revive_progress[peer])

## Someone walked into the portal. Countdown so teammates can come along; immediate if everyone's in.
func portal_request(peer: int) -> void:
	_portal_requests[peer] = true
	if portal_countdown < 0.0:
		portal_countdown = 1.0 if Game.autotest else 10.0
		_last_countdown_shown = -1
	var everyone := true
	for p in _all_players():
		if not p.dead and not _portal_requests.has(peer_of(p)):
			everyone = false
	if everyone:
		portal_countdown = 0.0

func _portal_tick(delta: float) -> void:
	if portal_countdown < 0.0:
		return
	portal_countdown -= delta
	var secs := int(ceil(portal_countdown))
	if secs != _last_countdown_shown and portal_countdown > 0.0:
		_last_countdown_shown = secs
		var msg := "PORTAL CLOSES IN %d" % secs
		Events.hud_message.emit(msg, 1.1)
		Net.send_director_state({"ev": "hud", "text": msg, "dur": 1.1})
	if portal_countdown <= 0.0:
		portal_countdown = -1.0
		_portal_requests.clear()
		Net.host_next_map()
