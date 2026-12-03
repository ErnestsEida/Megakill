extends CanvasLayer
## Death screen: run stats. R = new run, Esc = main menu.

const STYLE := preload("res://scripts/ui/style_meter.gd")

var stats: Dictionary = {}
static var team := {}          # co-op: peer -> {name, kills, style, score, round}
static var current: Node = null
var _team_box: VBoxContainer

## Called on every peer (Net.broadcast_static + locally) with each player's summary.
static func _team_stat(peer: int, pname: String, kills: int, style: int, score: int) -> void:
	team[peer] = {"name": pname, "kills": kills, "style": style, "score": score}
	if current != null and is_instance_valid(current):
		current._refresh_team()

func team_rows() -> int:
	return team.size()

func _ready() -> void:
	layer = 15
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Music.play("game_over", 1.0)
	Sfx.play("run_over", 0.0, 0.0)
	current = self
	_build()
	if Net.in_game:
		var me := Net.local_id()
		var args := [me, Net.name_of(me), int(stats.get("kills", 0)), int(stats.get("style", 0.0)), int(stats.get("score", 0))]
		Net.broadcast_static("res://scripts/run/run_over.gd", "_team_stat", args)
		_team_stat.callv(args)

func _exit_tree() -> void:
	if current == self:
		current = null
		team.clear()

func _refresh_team() -> void:
	if _team_box == null:
		return
	for c in _team_box.get_children():
		c.queue_free()
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 34)
	_team_box.add_child(g)
	for h in ["PLAYER", "KILLS", "STYLE", "SCORE"]:
		g.add_child(_lbl(h, 18, Color(0.6, 0.6, 0.6)))
	var peers := team.keys()
	peers.sort_custom(func(a, b): return Net.slot_of(a) < Net.slot_of(b))
	for peer in peers:
		var r: Dictionary = team[peer]
		g.add_child(_lbl(str(r["name"]) + (" (YOU)" if peer == Net.local_id() else ""), 22, Net.color_of(peer)))
		g.add_child(_lbl(str(r["kills"]), 22, Color.WHITE))
		g.add_child(_lbl(_fmt_int(int(r["style"])), 22, Color.WHITE))
		g.add_child(_lbl(_fmt_int(int(r["score"])), 22, Color(1, 0.85, 0.4)))

static func _fmt_int(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out

func _fmt_time(t: float) -> String:
	return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.25, 0.0, 0.0, 0.0)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	dim.create_tween().tween_property(dim, "color:a", 0.75, 0.8)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	center.add_child(v)

	v.add_child(_lbl("TEAM WIPED" if Net.in_game else "YOU DIED", 72, Color(1, 0.2, 0.15)))
	var d: int = stats.get("difficulty", 2)
	var mode := "%s%s" % [Run.difficulty_name(d), "  ·  DAILY RUN " + str(stats.get("date", "")) if stats.get("daily", false) else ""]
	v.add_child(_lbl(mode, 22, Run.DIFFICULTIES[clampi(d, 0, 4)]["color"]))
	var rank_on_board: int = stats.get("rank", -1)
	var score_l := _lbl("SCORE  %s" % _fmt_int(int(stats.get("score", 0))), 40, Color(1, 0.85, 0.4))
	v.add_child(score_l)
	if rank_on_board == 0:
		var nh := _lbl("NEW HIGH SCORE!", 34, Color(1.0, 0.95, 0.3))
		v.add_child(nh)
		nh.pivot_offset = Vector2(300, 20)
		var tw := nh.create_tween().set_loops()
		tw.tween_property(nh, "modulate", Color(1, 0.4, 0.2), 0.35)
		tw.tween_property(nh, "modulate", Color(1, 1, 0.4), 0.35)
		Sfx.play("highscore" if Sfx.has_sound("highscore") else "upgrade_pick", 2.0, 0.0)
	elif rank_on_board > 0:
		v.add_child(_lbl("#%d ON THE %s BOARD" % [rank_on_board + 1, "DAILY" if stats.get("daily", false) else Run.difficulty_name(d)], 26, Color(1, 0.9, 0.6)))
	var rank: int = stats.get("best_rank", 0)
	var lines := [
		["ROUND REACHED", str(stats.get("round", 0))],
		["MAP", "%s%s" % [stats.get("map", "?"), ("  (LOOP %d)" % stats.get("loop", 0)) if stats.get("loop", 0) > 0 else ""]],
		["KILLS", str(stats.get("kills", 0))],
		["STYLE EARNED", _fmt_int(int(stats.get("style", 0.0)))],
		["TIME", _fmt_time(stats.get("time", 0.0))],
		["BEST STYLE", "%s  %s" % [STYLE.RANKS[rank], STYLE.RANK_NAMES[rank]]],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for l in lines:
		var a := _lbl(l[0], 24, Color(0.8, 0.8, 0.8))
		a.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(a)
		var b := _lbl(l[1], 24, Color(1, 0.9, 0.6))
		b.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		grid.add_child(b)

	var ups: Array = stats.get("upgrades", [])
	if ups.size() > 0:
		var counts := {}
		for id in ups:
			counts[id] = counts.get(id, 0) + 1
		var names := []
		for id in counts:
			var nm: String = Upgrades.def(id).get("name", id)
			names.append(nm + (" x%d" % counts[id] if counts[id] > 1 else ""))
		var u := _lbl("UPGRADES: " + ", ".join(names), 18, Color(0.75, 0.75, 0.75))
		u.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		u.custom_minimum_size = Vector2(700, 0)
		v.add_child(u)

	if Net.in_game:
		v.add_child(_lbl("CO-OP  ·  %d PLAYERS" % Net.player_count(), 20, Color(0.6, 0.9, 1.0)))
		_team_box = VBoxContainer.new()
		v.add_child(_team_box)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 20)
	v.add_child(spacer)
	if Net.in_game and not Net.is_host():
		v.add_child(_lbl("WAITING FOR HOST TO RESTART        [ESC]  LEAVE", 26, Color.WHITE))
	else:
		v.add_child(_lbl("[R]  NEW RUN        [ESC]  %s" % ("LEAVE" if Net.in_game else "MAIN MENU"), 26, Color.WHITE))

func _lbl(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	return l

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		get_viewport().set_input_as_handled()
		Run.restart_run()
	elif event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		Run.quit_to_menu()
