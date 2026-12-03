extends Node
## NET-LOBBY tests: lobby screens (with a fake Net), LAN discovery (same process + second process), settings.
##   --suite=lobby     (runs on the normal game scene; builds its own UI)
var main: Node = null
var failures := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[lobby] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _secs(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

# ------------------------------------------------------------------ fake Net (contract API)
class FakeNet extends Node:
	signal peer_joined(id: int)
	signal peer_left(id: int)
	signal lobby_updated
	signal session_started
	signal session_ended(reason: String)
	signal servers_found(list: Array)
	const MAX_PLAYERS := 4
	const PROTOCOL_VERSION := "test-1"
	var players := {}
	var lobby_options := {}
	var online := false
	var hosting := false
	var my_id := 1
	var started_opts = null
	var ready_calls := []
	var kicked := []
	var disc: LanDiscovery = null
	var fail_join := false
	func is_online() -> bool: return online
	func is_host() -> bool: return not online or hosting
	func is_authority() -> bool: return is_host()
	func local_id() -> int: return my_id if online else 1
	func host(n: String) -> Error:
		online = true; hosting = true; my_id = 1
		players = {1: {"name": n, "color": "#e0201a", "ready": true, "slot": 0}}
		lobby_updated.emit()
		return OK
	func join(_ip: String, n: String) -> Error:
		if fail_join:
			return OK   # never connects -> UI must time out
		online = true; hosting = false; my_id = 2
		players = {1: {"name": "HOSTY", "color": "#3a7bff", "ready": true, "slot": 0}, 2: {"name": n, "color": "#ffd23a", "ready": false, "slot": 1}}
		lobby_updated.emit.call_deferred()
		return OK
	func leave() -> void:
		online = false; hosting = false; players = {}
	func set_ready(b: bool) -> void:
		ready_calls.append(b)
		if players.has(my_id): players[my_id]["ready"] = b
		lobby_updated.emit()
	func set_player_info(n: String, c: String) -> void:
		if players.has(my_id):
			players[my_id]["name"] = n
			players[my_id]["color"] = c
	func set_lobby_option(k: String, v) -> void: lobby_options[k] = v
	func kick(id: int) -> void: kicked.append(id)
	func get_ping(_id: int) -> int: return 12
	func start_game(opts := {}) -> void: started_opts = opts
	func start_discovery() -> void:
		disc = LanDiscovery.new()
		disc.version = PROTOCOL_VERSION
		add_child(disc)
		disc.servers_found.connect(func(l): servers_found.emit(l))
		disc.listen()
	func stop_discovery() -> void:
		if disc: disc.queue_free()
		disc = null
	func add_peer(id: int, n: String) -> void:
		players[id] = {"name": n, "color": "#4ce06a", "ready": false, "slot": players.size()}
		peer_joined.emit(id)
		lobby_updated.emit()

func run() -> int:
	failures = 0
	var backup := FileAccess.get_file_as_bytes(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else PackedByteArray()
	Game.god_mode = true
	if main and main.get("director"):
		main.director.paused_by_test = true
	await _test_discovery_same_process()
	await _test_discovery_second_process()
	await _test_settings()
	await _test_screens()
	await _test_main_menu_entry()
	if backup.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	else:
		var f := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	Settings.load_settings()
	print("\n==== LOBBY: %d failed ====" % failures)
	return failures

# ------------------------------------------------------------------ discovery
func _test_discovery_same_process() -> void:
	var host_a := LanDiscovery.new()
	var host_b := LanDiscovery.new()
	var client := LanDiscovery.new()
	client.version = "v-test"
	for n in [host_a, host_b, client]:
		add_child(n)
	host_a.advertise({"name": "ALPHA HOST", "players": 1, "max": 4, "version": "v-test", "in_game": false, "port": 24565})
	host_b.advertise({"name": "BRAVO HOST", "players": 4, "max": 4, "version": "v-old", "in_game": false, "port": 24575})
	var err := client.listen()
	_check("discovery listener binds UDP 24566", err == OK, "err %d" % err)
	var got := []
	client.servers_found.connect(func(l):
		got.clear()
		got.append_array(l))
	await _secs(2.5)
	var names := got.map(func(s): return s["name"])
	_check("finds a host advertising on this machine", "ALPHA HOST" in names, str(names))
	_check("finds several hosts at once", "ALPHA HOST" in names and "BRAVO HOST" in names, str(names))
	var bravo: Dictionary = {}
	for s in got:
		if s["name"] == "BRAVO HOST":
			bravo = s
	_check("server entry carries players/max/port/version", not bravo.is_empty() and bravo["players"] == 4 and bravo["max"] == 4 and bravo["port"] == 24575)
	_check("version mismatch is flagged", not bravo.is_empty() and bravo["compatible"] == false)
	var alpha_count := names.count("ALPHA HOST")
	_check("same host is listed once (broadcast + loopback merged)", alpha_count == 1, "count %d" % alpha_count)
	host_a.update_info({"players": 3, "in_game": true})
	await _secs(1.5)
	var a2 := got.filter(func(s): return s["name"] == "ALPHA HOST")
	_check("beacon updates propagate", a2.size() == 1 and a2[0]["players"] == 3 and a2[0]["in_game"])
	host_b.stop_advertising()
	await _secs(LanDiscovery.EXPIRE + 1.5)
	names = got.map(func(s): return s["name"])
	_check("stopped host expires after ~3 s", not ("BRAVO HOST" in names) and "ALPHA HOST" in names, str(names))
	for n in [host_a, host_b, client]:
		n.queue_free()
	await _frames(3)

func _test_discovery_second_process() -> void:
	var client := LanDiscovery.new()
	add_child(client)
	var err := client.listen()
	var got := []
	client.servers_found.connect(func(l):
		got.clear()
		got.append_array(l))
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://scripts/tests/lobby_beacon.gd", "--", "OTHER PROCESS", "8"])
	_check("second process launched", pid > 0 and err == OK)
	var found := false
	for i in 40:
		await _secs(0.25)
		if got.any(func(s): return s["name"] == "OTHER PROCESS"):
			found = true
			break
	_check("finds a host advertising from another process", found, str(got.map(func(s): return s["name"])))
	if pid > 0:
		OS.kill(pid)
	client.queue_free()
	await _frames(3)

# ------------------------------------------------------------------ settings
func _test_settings() -> void:
	Settings.set_value("player_name", "  Doom[Guy]\"Supercalifragilistic ")
	_check("player name is cleaned and capped at 16", Settings.player_name() == "DoomGuySupercali", Settings.player_name())
	Settings.set_value("player_color", "#2fd6e0")
	Settings.load_settings()
	_check("player name + colour persist", Settings.player_name() == "DoomGuySupercali" and str(Settings.get_value("player_color")) == "#2fd6e0")
	_check("player_color() parses", Settings.player_color().is_equal_approx(Color("#2fd6e0")))
	Settings.set_value("player_name", "")
	_check("empty name falls back to a default", Settings.player_name() != "")

# ------------------------------------------------------------------ screens
func _make_lobby(fake: FakeNet) -> LobbyPanel:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var root := Control.new()
	root.theme = UiTheme.get_theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	var c := CenterContainer.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(c)
	var lp := LobbyPanel.new()
	lp.net = fake
	c.add_child(lp)
	return lp

func _btn(lp: Node, n: String) -> Button:
	return lp.find_child(n, true, false) as Button

func _test_screens() -> void:
	var fake := FakeNet.new()
	add_child(fake)
	var lp := _make_lobby(fake)
	await _frames(5)
	_check("lobby opens on home page", lp.page == "home" and lp.find_child("Page_home", true, false).visible)
	for n in ["NameEdit", "ColorSwatches", "HostButton", "JoinButton", "HomeBack"]:
		_check("home has " + n, lp.find_child(n, true, false) != null)
	# name edit + swatch write settings
	var ne: LineEdit = lp.find_child("NameEdit", true, false)
	ne.text = "Slayer"
	ne.text_changed.emit("Slayer")
	_check("typing a name saves it", Settings.player_name() == "Slayer")
	var sw: Button = lp.find_child("Swatch_4ce06a", true, false)
	sw.pressed.emit()
	_check("colour swatch saves colour", str(Settings.get_value("player_color")) == "#4ce06a")
	var center := lp.get_global_rect().get_center()
	var vp: Vector2 = (lp.get_parent() as Control).get_global_rect().get_center()   # full-rect CenterContainer
	_check("lobby panel is centred", center.distance_to(vp) < 3.0, "%s vs %s" % [center, vp])

	# HOST flow
	_btn(lp, "HostButton").pressed.emit()
	await _frames(2)
	_check("HOST opens host page", lp.page == "host")
	(lp.find_child("HostDifficulty", true, false).get_child(4) as Button).pressed.emit()
	_check("difficulty pick stored", lp.difficulty == 4)
	_btn(lp, "CreateButton").pressed.emit()
	await _frames(3)
	_check("CREATE LOBBY hosts and opens room", fake.hosting and lp.page == "room")
	_check("host sends name/colour + difficulty", fake.players[1]["name"] == "Slayer" and fake.players[1]["color"] == "#4ce06a" and fake.lobby_options.get("difficulty") == 4)
	var slots := lp.find_child("Slots", true, false)
	_check("room shows 4 slots", slots.get_child_count() == 4)
	_check("host can start alone", _btn(lp, "StartButton").visible and not _btn(lp, "StartButton").disabled)
	fake.add_peer(2, "BUDDY")
	await _frames(3)
	var slot1: Node = slots.get_child(1)
	_check("joined peer appears in slot 2", slot1 != null and (slot1.find_child("Name", true, false) as Label).text == "BUDDY")
	_check("START waits for everyone ready", _btn(lp, "StartButton").disabled)
	_check("host sees KICK + ping for peers", slot1.find_child("Kick", true, false) != null)
	fake.players[2]["ready"] = true
	fake.lobby_updated.emit()
	await _frames(3)
	_check("START enables when all ready", not _btn(lp, "StartButton").disabled)
	_btn(lp, "StartButton").pressed.emit()
	_check("START calls Net.start_game with difficulty", fake.started_opts is Dictionary and fake.started_opts.get("difficulty") == 4)
	_btn(lp, "LeaveButton").pressed.emit()
	await _frames(2)
	_check("LEAVE returns home and leaves session", lp.page == "home" and not fake.online)

	# JOIN flow (list from real discovery through the fake Net)
	var beacon := LanDiscovery.new()
	add_child(beacon)
	beacon.advertise({"name": "LAN PARTY", "players": 1, "max": 4, "version": FakeNet.PROTOCOL_VERSION, "in_game": false, "port": 24565})
	_btn(lp, "JoinButton").pressed.emit()
	await _frames(2)
	_check("JOIN opens server list and starts discovery", lp.page == "join" and fake.disc != null)
	var row: Node = null
	for i in 16:
		await _secs(0.25)
		row = lp.find_child("JoinServer", true, false)
		if row != null:
			break
	_check("LAN server shows in the list with a JOIN button", row != null and not (row as Button).disabled)
	beacon.update_info({"in_game": true})
	await _secs(1.6)
	var jb: Button = lp.find_child("JoinServer", true, false)
	_check("in-game server can't be joined", jb != null and jb.disabled)
	beacon.update_info({"in_game": false})
	await _secs(1.6)
	jb = lp.find_child("JoinServer", true, false)
	jb.pressed.emit()
	await _frames(4)
	_check("joining from list connects and opens room", fake.online and lp.page == "room" and fake.disc == null)
	_check("joined client sees itself + host", lp.find_child("Slots", true, false).get_child(1).find_child("Name", true, false).text == "Slayer")
	_check("client has READY, no START", _btn(lp, "ReadyButton").visible and not _btn(lp, "StartButton").visible)
	_btn(lp, "ReadyButton").pressed.emit()
	await _frames(2)
	_check("READY toggles via Net.set_ready", fake.ready_calls.size() > 0 and fake.ready_calls[-1] == true and _btn(lp, "ReadyButton").text == "NOT READY")
	fake.leave()
	fake.session_ended.emit("host_left")
	await _frames(2)
	_check("host leaving shows a message and returns home", lp.page == "home" and "HOST CLOSED" in lp.status_text, lp.status_text)
	fake.session_ended.emit("kicked")
	_check("kick message", "KICKED" in lp.status_text)
	beacon.queue_free()

	# direct IP validation + connect timeout
	lp.show_page("join")
	await _frames(2)
	lp.join_ip("not.an.ip")
	_check("invalid IP rejected", "NOT A VALID" in lp.status_text and lp.page == "join")
	fake.fail_join = true
	lp.join_ip("192.168.77.77")
	_check("direct IP join shows connecting", lp.page == "room" and "CONNECTING" in lp.status_text)
	_check("last IP remembered", str(Settings.get_value("last_ip")) == "192.168.77.77")
	await _secs(LobbyPanel.CONNECT_TIMEOUT + 0.5)
	_check("connection timeout returns home with a message", lp.page == "home" and "COULD NOT CONNECT" in lp.status_text, lp.status_text)
	_check("go_back at home closes the panel", lp.go_back() == false)
	lp.get_parent().get_parent().get_parent().queue_free()
	fake.queue_free()
	await _frames(3)

func _test_main_menu_entry() -> void:
	var scene: PackedScene = load("res://scenes/main_menu.tscn")
	var mm: Node = scene.instantiate()
	var fake := FakeNet.new()
	add_child(fake)
	mm.lobby_net = fake
	add_child(mm)
	await _frames(5)
	var b: Button = mm.find_child("MultiplayerButton", true, false)
	_check("main menu has MULTIPLAYER", b != null)
	b.pressed.emit()
	await _frames(3)
	var lp: LobbyPanel = mm.find_child("LobbyPanel", true, false)
	_check("MULTIPLAYER opens the lobby panel", lp != null and lp.visible and not mm.find_child("Buttons", true, false).visible)
	_check("lobby panel uses injected Net", lp.net == fake)
	lp.back.emit()
	await _frames(2)
	_check("lobby BACK returns to main buttons", not lp.visible and mm.find_child("Buttons", true, false).visible)
	var t: Label = mm.find_child("Title", true, false)
	_check("title says REDLINE", t != null and t.text == "REDLINE")
	mm.queue_free()
	fake.queue_free()
	await _frames(3)
