class_name LobbyPanel
extends PanelContainer
## Main-menu MULTIPLAYER screens (LAN co-op, up to 4 players):
##   home  - player name + colour, HOST GAME / JOIN GAME / BACK
##   host  - difficulty, CREATE LOBBY
##   join  - auto-refreshing LAN server list (Net discovery) + direct IP
##   room  - 4 player slots (colour, name, host/you tags, ready, ping), READY, START (host), LEAVE, KICK (host)
## Talks to `net` (defaults to the Net autoload; tests inject a fake). Every optional Net call is guarded.
## Net API used (dev-docs/CONTRACTS_0.4_NET.md): host(name), join(ip, name), leave(), start_discovery(), stop_discovery(),
##   start_game(opts), is_online(), is_host(), local_id(), players, MAX_PLAYERS, signals lobby_updated, peer_joined,
##   peer_left, session_ended(reason), servers_found(list).
## Optional (used when present): set_ready(bool), set_player_info(name, color_html), kick(peer_id), get_ping(peer_id),
##   lobby_options (Dictionary, e.g. {"difficulty": 2}), set_lobby_option(key, value).

signal back

const DIFF_NAMES := ["HARMLESS", "LENIENT", "STANDARD", "VIOLENT", "BRUTAL"]
const DIFF_COLORS := [Color(0.45, 0.85, 1.0), Color(0.5, 1.0, 0.55), Color(1.0, 0.85, 0.35), Color(1.0, 0.45, 0.2), Color(1.0, 0.12, 0.1)]
const CONNECT_TIMEOUT := 8.0
const REASONS := {
	"host_left": "THE HOST CLOSED THE GAME",
	"kicked": "YOU WERE KICKED FROM THE LOBBY",
	"version_mismatch": "VERSION MISMATCH - BOTH PLAYERS NEED THE SAME BUILD",
	"full": "THAT LOBBY IS FULL",
	"in_game": "THAT GAME IS ALREADY IN PROGRESS",
	"connection_failed": "COULD NOT CONNECT",
	"timeout": "CONNECTION TIMED OUT",
	"left": "",
}

var net: Node = null                  # injected; defaults to /root/Net
var page := "home"
var status_text := ""                 # last message shown (tests read this)
var difficulty := 2
var ready_local := false
var servers: Array = []

var _pages := {}
var _status: Label
var _name_edit: LineEdit
var _swatches: HBoxContainer
var _diff_seg: HBoxContainer
var _diff_desc: Label
var _server_list: VBoxContainer
var _searching: Label
var _ip_edit: LineEdit
var _room_title: Label
var _room_info: Label
var _slots: VBoxContainer
var _ready_btn: Button
var _start_btn: Button
var _connecting := 0.0                # >0 while waiting for a join to complete
var _connecting_ip := ""
var _t := 0.0

func _ready() -> void:
	if net == null:
		net = get_node_or_null("/root/Net")
	name = "LobbyPanel" if name == "" else name
	custom_minimum_size = Vector2(900, 0)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	add_child(v)
	var head := UiTheme.title("MULTIPLAYER", 54)
	head.name = "LobbyTitle"
	v.add_child(head)
	v.add_child(UiTheme.rule())
	for p in ["home", "host", "join", "room"]:
		var box := VBoxContainer.new()
		box.name = "Page_" + p
		box.add_theme_constant_override("separation", 12)
		box.visible = false
		v.add_child(box)
		_pages[p] = box
	v.add_child(UiTheme.rule())
	_status = UiTheme.label("", 19, UiTheme.RED_HOT)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 28)
	v.add_child(_status)
	_build_home(_pages["home"])
	_build_host(_pages["host"])
	_build_join(_pages["join"])
	_build_room(_pages["room"])
	_connect_net()
	set_status("")
	show_page("home")

# ------------------------------------------------------------------ net helpers
func _connect_net() -> void:
	if net == null:
		return
	for pair in [["lobby_updated", _on_lobby_updated], ["peer_joined", _on_peer_joined], ["peer_left", _on_peer_left],
			["session_ended", _on_session_ended], ["servers_found", _on_servers_found]]:
		if net.has_signal(pair[0]) and not net.is_connected(pair[0], pair[1]):
			net.connect(pair[0], pair[1])

func _call(method: String, args := []) -> Variant:
	if net != null and net.has_method(method):
		return net.callv(method, args)
	return null

func _online() -> bool:
	return net != null and net.has_method("is_online") and net.is_online()

func _is_host() -> bool:
	return net != null and net.has_method("is_host") and net.is_host()

func _local_id() -> int:
	return int(_call("local_id")) if net != null and net.has_method("local_id") else 1

func _players() -> Dictionary:
	return net.players if net != null and "players" in net else {}

func _max_players() -> int:
	return int(net.MAX_PLAYERS) if net != null and "MAX_PLAYERS" in net else 4

func set_status(text: String, good := false) -> void:
	status_text = text
	_status.text = text
	_status.visible = text != ""
	_status.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6) if good else UiTheme.RED_HOT)

# ------------------------------------------------------------------ pages
func show_page(p: String) -> void:
	if page == "join" and p != "join":
		_call("stop_discovery")
	page = p
	for k in _pages:
		_pages[k].visible = k == p
	match p:
		"home":
			_name_edit.text = Settings.player_name() if str(Settings.get_value("player_name", "")) != "" else ""
			_name_edit.placeholder_text = Settings.player_name()
			(_pages["home"].find_child("HostButton", true, false) as Button).grab_focus.call_deferred()
		"host":
			UiTheme.set_segment(_diff_seg, difficulty)
			(_pages["host"].find_child("CreateButton", true, false) as Button).grab_focus.call_deferred()
		"join":
			servers = []
			_fill_servers()
			_call("start_discovery")
			_ip_edit.grab_focus.call_deferred()
		"room":
			_refresh_room()

## ESC / BACK: one level up. Returns false when already at the top (caller closes the panel).
func go_back() -> bool:
	match page:
		"host", "join":
			show_page("home")
			return true
		"room":
			leave_lobby()
			return true
	return false

# ------------------------------------------------------------------ home
func _build_home(box: VBoxContainer) -> void:
	box.add_child(UiTheme.label("LAN CO-OP  ·  UP TO 4 PLAYERS  ·  SAME NETWORK", 18, UiTheme.TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var nl := UiTheme.label("NAME", 24)
	nl.add_theme_font_override("font", UiTheme.title_font())
	nl.custom_minimum_size = Vector2(120, 0)
	row.add_child(nl)
	_name_edit = LineEdit.new()
	_name_edit.name = "NameEdit"
	_name_edit.max_length = Settings.NAME_MAX
	_name_edit.custom_minimum_size = Vector2(420, 48)
	_name_edit.text_changed.connect(func(t: String):
		Settings.set_value("player_name", Settings.clean_name(t)))
	row.add_child(_name_edit)

	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 16)
	box.add_child(crow)
	var cl := UiTheme.label("COLOUR", 24)
	cl.add_theme_font_override("font", UiTheme.title_font())
	cl.custom_minimum_size = Vector2(120, 0)
	crow.add_child(cl)
	_swatches = HBoxContainer.new()
	_swatches.name = "ColorSwatches"
	_swatches.add_theme_constant_override("separation", 8)
	crow.add_child(_swatches)
	for html in Settings.PLAYER_COLORS:
		var b := Button.new()
		b.name = "Swatch_" + html.substr(1)
		b.custom_minimum_size = Vector2(44, 44)
		b.focus_mode = Control.FOCUS_ALL
		b.set_meta("html", html)
		var col := Color.from_string(html, Color.RED)
		for s in ["normal", "hover", "pressed", "focus"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = col if s != "focus" else Color(0, 0, 0, 0)
			sb.draw_center = s != "focus"
			sb.border_color = Color(1, 0.9, 0.7) if s in ["hover", "focus"] else Color(0, 0, 0, 0.8)
			sb.set_border_width_all(3 if s in ["hover", "focus"] else 2)
			b.add_theme_stylebox_override(s, sb)
		b.pressed.connect(func():
			UiTheme._sfx("ui_click", -6.0)
			Settings.set_value("player_color", html)
			_update_swatches())
		_swatches.add_child(b)
	_update_swatches()

	box.add_child(UiTheme.rule())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	box.add_child(h)
	var host := UiTheme.button("HOST GAME", func(): show_page("host"), 260)
	host.name = "HostButton"
	h.add_child(host)
	var join := UiTheme.button("JOIN GAME", func(): show_page("join"), 260)
	join.name = "JoinButton"
	h.add_child(join)
	var bk := UiTheme.button("BACK", func(): back.emit(), 180)
	bk.name = "HomeBack"
	h.add_child(bk)
	box.add_child(UiTheme.label("If nobody can see your game, allow the game through your firewall (UDP 24565 and 24566).", 16, UiTheme.TEXT_DIM))

func _update_swatches() -> void:
	var cur := str(Settings.get_value("player_color", "#e0201a")).to_lower()
	for b in _swatches.get_children():
		var on: bool = str(b.get_meta("html")).to_lower() == cur
		b.text = "X" if on else ""
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_outline_color", Color.BLACK)
		b.add_theme_constant_override("outline_size", 6)

# ------------------------------------------------------------------ host
func _build_host(box: VBoxContainer) -> void:
	var l := UiTheme.label("HOST A LAN GAME", 26)
	l.add_theme_font_override("font", UiTheme.title_font())
	box.add_child(l)
	difficulty = clampi(int(Settings.get_value("difficulty", 2)), 0, 4)
	_diff_seg = UiTheme.segmented(DIFF_NAMES, difficulty, _pick_diff, 140)
	_diff_seg.name = "HostDifficulty"
	box.add_child(_diff_seg)
	_diff_desc = UiTheme.label("", 18)
	_diff_desc.custom_minimum_size = Vector2(0, 30)
	box.add_child(_diff_desc)
	_pick_diff(difficulty)
	box.add_child(UiTheme.label("Enemy health and numbers scale with the number of players.", 16, UiTheme.TEXT_DIM))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	box.add_child(h)
	var go := UiTheme.button("CREATE LOBBY", host_lobby, 320)
	go.name = "CreateButton"
	h.add_child(go)
	var bk := UiTheme.button("BACK", func(): show_page("home"), 180)
	bk.name = "HostBack"
	h.add_child(bk)

func _pick_diff(i: int) -> void:
	difficulty = i
	var descs: Array = load("res://scripts/ui/main_menu.gd").DIFFICULTIES
	_diff_desc.text = DIFF_NAMES[i] + ("  -  " + str(descs[i][1]) if i < descs.size() else "")
	_diff_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_diff_desc.add_theme_color_override("font_color", DIFF_COLORS[i])
	if int(Settings.get_value("difficulty", 2)) != i:
		Settings.set_value("difficulty", i)

func host_lobby() -> void:
	set_status("")
	if net == null or not net.has_method("host"):
		set_status("MULTIPLAYER IS NOT AVAILABLE IN THIS BUILD")
		return
	var err: int = net.host(Settings.player_name())
	if err != OK:
		set_status("COULD NOT HOST (PORT 24565 IN USE OR BLOCKED) - ERROR %d" % err)
		return
	_call("set_player_info", [Settings.player_name(), str(Settings.get_value("player_color", "#e0201a"))])
	_call("set_lobby_option", ["difficulty", difficulty])
	_call("set_ready", [true])
	ready_local = true
	show_page("room")
	set_status("LOBBY OPEN - WAITING FOR PLAYERS", true)

# ------------------------------------------------------------------ join
func _build_join(box: VBoxContainer) -> void:
	var l := UiTheme.label("GAMES ON YOUR NETWORK", 26)
	l.add_theme_font_override("font", UiTheme.title_font())
	box.add_child(l)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 250)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_server_list = VBoxContainer.new()
	_server_list.name = "ServerList"
	_server_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_server_list)
	_searching = UiTheme.label("SEARCHING", 20, UiTheme.TEXT_DIM)
	_searching.name = "Searching"

	box.add_child(UiTheme.rule())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	box.add_child(h)
	var il := UiTheme.label("DIRECT IP", 22)
	il.add_theme_font_override("font", UiTheme.title_font())
	il.custom_minimum_size = Vector2(150, 0)
	h.add_child(il)
	_ip_edit = LineEdit.new()
	_ip_edit.name = "IpEdit"
	_ip_edit.placeholder_text = "192.168.1.20"
	_ip_edit.custom_minimum_size = Vector2(320, 48)
	_ip_edit.text = str(Settings.get_value("last_ip", ""))
	_ip_edit.text_submitted.connect(func(t: String): join_ip(t))
	h.add_child(_ip_edit)
	var jb := UiTheme.button("JOIN", func(): join_ip(_ip_edit.text), 160)
	jb.name = "DirectJoin"
	h.add_child(jb)
	var bk := UiTheme.button("BACK", func(): show_page("home"), 180)
	bk.name = "JoinBack"
	box.add_child(bk)
	bk.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

func _on_servers_found(list: Array) -> void:
	servers = list
	if page == "join":
		_fill_servers()

func _fill_servers() -> void:
	for c in _server_list.get_children():
		if c != _searching:
			c.queue_free()
	if _searching.get_parent() == null:
		_server_list.add_child(_searching)
	_searching.visible = servers.is_empty()
	for s in servers:
		var row := HBoxContainer.new()
		row.name = "Server_%s" % str(s.get("ip", "")).replace(".", "_")
		row.add_theme_constant_override("separation", 12)
		var nm := UiTheme.label(str(s.get("name", "HOST")), 22)
		nm.add_theme_font_override("font", UiTheme.title_font())
		nm.custom_minimum_size = Vector2(250, 0)
		nm.clip_text = true
		row.add_child(nm)
		row.add_child(_cell(str(s.get("ip", "")), 180, UiTheme.TEXT_DIM))
		var full: bool = int(s.get("players", 1)) >= int(s.get("max", 4))
		row.add_child(_cell("%d / %d" % [int(s.get("players", 1)), int(s.get("max", 4))], 80, UiTheme.RED_HOT if full else UiTheme.TEXT))
		var why := ""
		if not s.get("compatible", true):
			why = "VERSION " + str(s.get("version", "?")).trim_prefix("megakill-").trim_prefix("redline-")
		elif s.get("in_game", false):
			why = "IN GAME"
		elif full:
			why = "FULL"
		row.add_child(_cell(why if why != "" else "OPEN", 140, UiTheme.RED_HOT if why != "" else Color(0.55, 1.0, 0.6)))
		var ip := str(s.get("ip", ""))
		var b := UiTheme.button("JOIN", func(): join_ip(ip), 120)
		b.name = "JoinServer"
		b.disabled = why != ""
		row.add_child(b)
		_server_list.add_child(row)

func _cell(text: String, w: float, col: Color) -> Label:
	var l := UiTheme.label(text, 19, col)
	l.custom_minimum_size = Vector2(w, 0)
	l.clip_text = true
	return l

func join_ip(ip: String) -> void:
	ip = ip.strip_edges()
	set_status("")
	if ip == "":
		set_status("ENTER THE HOST'S IP ADDRESS (SHOWN IN THEIR LOBBY)")
		return
	if not (ip.is_valid_ip_address() or ip == "localhost"):
		set_status("THAT IS NOT A VALID IP ADDRESS")
		return
	if net == null or not net.has_method("join"):
		set_status("MULTIPLAYER IS NOT AVAILABLE IN THIS BUILD")
		return
	if ip == "localhost":
		ip = "127.0.0.1"
	Settings.set_value("last_ip", ip)
	var err: int = net.join(ip, Settings.player_name())
	if err != OK:
		set_status("COULD NOT CONNECT TO %s (ERROR %d)" % [ip, err])
		return
	_connecting = CONNECT_TIMEOUT
	_connecting_ip = ip
	ready_local = false
	show_page("room")
	set_status("CONNECTING TO %s ..." % ip, true)

# ------------------------------------------------------------------ room
func _build_room(box: VBoxContainer) -> void:
	_room_title = UiTheme.label("LOBBY", 28)
	_room_title.name = "RoomTitle"
	_room_title.add_theme_font_override("font", UiTheme.title_font())
	box.add_child(_room_title)
	_room_info = UiTheme.label("", 18, UiTheme.TEXT_DIM)
	_room_info.name = "RoomInfo"
	_room_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_room_info)
	_slots = VBoxContainer.new()
	_slots.name = "Slots"
	_slots.add_theme_constant_override("separation", 8)
	box.add_child(_slots)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	box.add_child(h)
	_ready_btn = UiTheme.button("READY", toggle_ready, 220)
	_ready_btn.name = "ReadyButton"
	h.add_child(_ready_btn)
	_start_btn = UiTheme.button("START", start_game, 220)
	_start_btn.name = "StartButton"
	h.add_child(_start_btn)
	var lv := UiTheme.button("LEAVE", leave_lobby, 200)
	lv.name = "LeaveButton"
	h.add_child(lv)

func _slot_row(i: int, pid: int, info: Dictionary) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "Slot%d" % i
	var empty := info.is_empty()
	var col: Color = Color.from_string(str(info.get("color", "#555555")), Color(0.4, 0.4, 0.4)) if info.get("color") is String \
		else (info.get("color", Color(0.3, 0.3, 0.3)) as Color)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.05, 0.05, 0.9) if not empty else Color(0.05, 0.04, 0.04, 0.6)
	sb.border_color = col if not empty else Color(0.2, 0.15, 0.15)
	sb.border_width_left = 10
	sb.set_border_width(SIDE_TOP, 1)
	sb.set_border_width(SIDE_BOTTOM, 1)
	sb.set_border_width(SIDE_RIGHT, 1)
	sb.content_margin_left = 18
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	p.add_child(h)
	var nm := UiTheme.label("EMPTY SLOT" if empty else str(info.get("name", "PLAYER")), 24, UiTheme.TEXT_DIM if empty else UiTheme.TEXT)
	nm.name = "Name"
	nm.add_theme_font_override("font", UiTheme.title_font())
	nm.custom_minimum_size = Vector2(300, 40)
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(nm)
	var tags := []
	if not empty:
		if pid == 1:
			tags.append("HOST")
		if pid == _local_id():
			tags.append("YOU")
	h.add_child(_cell("  ".join(tags), 120, UiTheme.RED_HOT))
	var is_ready: bool = not empty and (info.get("ready", false) or pid == 1)
	var rl := _cell("" if empty else ("READY" if is_ready else "NOT READY"), 150,
		Color(0.55, 1.0, 0.6) if is_ready else UiTheme.TEXT_DIM)
	rl.name = "Ready"
	h.add_child(rl)
	var ping := -1
	if not empty and pid != _local_id():
		if net != null and net.has_method("get_ping"):
			ping = int(net.get_ping(pid))
		elif info.has("ping"):
			ping = int(info["ping"])
	h.add_child(_cell("" if ping < 0 else "%d ms" % ping, 90, UiTheme.TEXT_DIM))
	if not empty and _is_host() and pid != _local_id() and net.has_method("kick"):
		var k := UiTheme.button("KICK", func(): net.kick(pid), 110)
		k.name = "Kick"
		k.custom_minimum_size = Vector2(110, 40)
		h.add_child(k)
	return p

func _refresh_room() -> void:
	if _slots == null:
		return
	for c in _slots.get_children():
		c.queue_free()
	var plist := _players()
	var ids := plist.keys()
	ids.sort_custom(func(a, b): return int(plist[a].get("slot", a)) < int(plist[b].get("slot", b)))
	var host_name := ""
	for id in ids:
		if int(id) == 1:
			host_name = str(plist[id].get("name", ""))
	_room_title.text = ("LOBBY - " + host_name) if host_name != "" else "LOBBY"
	var info := []
	var opts: Dictionary = net.lobby_options if net != null and "lobby_options" in net and net.lobby_options is Dictionary else {}
	var d := int(opts.get("difficulty", difficulty))
	info.append("DIFFICULTY: " + DIFF_NAMES[clampi(d, 0, 4)])
	if _is_host() and _online():
		info.append("YOUR IP: " + ", ".join(lan_addresses()))
	_room_info.text = "   ·   ".join(info)
	for i in _max_players():
		var pid: int = int(ids[i]) if i < ids.size() else 0
		_slots.add_child(_slot_row(i, pid, plist[ids[i]] if i < ids.size() else {}))
	var host := _is_host() and _online()
	_ready_btn.visible = not host
	_ready_btn.text = "NOT READY" if ready_local else "READY"
	_start_btn.visible = host
	_start_btn.disabled = not all_ready()
	_start_btn.text = "START" if all_ready() else "WAITING..."

func all_ready() -> bool:
	var plist := _players()
	if plist.is_empty():
		return false
	for id in plist:
		if int(id) != 1 and not plist[id].get("ready", false):
			return false
	return true

func toggle_ready() -> void:
	ready_local = not ready_local
	_call("set_ready", [ready_local])
	_refresh_room()

func start_game() -> void:
	if not _is_host() or not all_ready():
		return
	set_status("STARTING...", true)
	_call("start_game", [{"difficulty": difficulty}])

func leave_lobby() -> void:
	_connecting = 0.0
	ready_local = false
	_call("leave")
	show_page("home")

## Local IPv4 LAN addresses to show the host (players can type these into DIRECT IP).
static func lan_addresses() -> Array:
	var out := []
	for a in IP.get_local_addresses():
		if a.is_valid_ip_address() and not ":" in a and not a.begins_with("127.") and not a.begins_with("169.254."):
			out.append(a)
	if out.is_empty():
		out.append("127.0.0.1")
	return out

# ------------------------------------------------------------------ net events
func _on_lobby_updated() -> void:
	if page == "room":
		var plist := _players()
		if _connecting > 0.0 and plist.has(_local_id()) and _online():
			_connecting = 0.0
			set_status("CONNECTED - PRESS READY WHEN YOU ARE", true)
			_call("set_player_info", [Settings.player_name(), str(Settings.get_value("player_color", "#e0201a"))])
		_refresh_room()

func _on_peer_joined(_id: int) -> void:
	UiTheme._sfx("ui_confirm", -4.0)
	if page == "room":
		_refresh_room()

func _on_peer_left(_id: int) -> void:
	UiTheme._sfx("ui_back", -4.0)
	if page == "room":
		_refresh_room()

func _on_session_ended(reason: String) -> void:
	_connecting = 0.0
	ready_local = false
	if page == "room" or page == "join":
		show_page("home")
	var msg: String = REASONS.get(reason, reason.to_upper().replace("_", " "))
	if msg != "":
		set_status(msg)

# ------------------------------------------------------------------ loop
func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	if page == "join" and _searching.visible:
		_searching.text = "SEARCHING FOR GAMES ON YOUR NETWORK" + ".".repeat(int(_t * 2.0) % 4)
	if _connecting > 0.0:
		_connecting -= delta
		if _connecting <= 0.0:
			_call("leave")
			show_page("home")
			set_status("COULD NOT CONNECT TO %s - IS THE GAME HOSTED AND THE FIREWALL OPEN?" % _connecting_ip)
	# keep ping columns fresh
	if page == "room" and int(_t * 2.0) != int((_t - delta) * 2.0) and _online():
		_refresh_room()
