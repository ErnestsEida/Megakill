extends Node3D
## Main menu: animated 3D backdrop (orbiting camera around a moody procedural arena) + title + buttons.
## Self-contained: only uses Mk helpers and autoloads.

const SETTINGS_PANEL := preload("res://scripts/ui/settings_panel.gd")

const DIFFICULTIES := [
	["HARMLESS", "Enemies are slow and weak. Lots of healing. Learn the moves."],
	["LENIENT", "Forgiving damage and timings. A relaxed run."],
	["STANDARD", "The intended experience."],
	["VIOLENT", "Faster, angrier enemies. Less healing. For veterans."],
	["BRUTAL", "Everything hits hard and nothing waits. Good luck."],
]
const DIFF_COLORS := [Color(0.45, 0.85, 1.0), Color(0.5, 1.0, 0.55), Color(1.0, 0.85, 0.35), Color(1.0, 0.45, 0.2), Color(1.0, 0.12, 0.1)]

## Overridable for tests. Called with the run options: {"difficulty": d} or {"daily": true, "difficulty": d}.
var start_callback: Callable = func(opts: Dictionary): _default_start(opts)
## Overridable for tests (default: Run.start_practice()).
var practice_callback: Callable = func(): _default_practice()

var camera: Camera3D
var _t := 0.0
var _lights: Array[OmniLight3D] = []
var _light_base: Array[float] = []
var _debris: Array[Node3D] = []
var _monolith_eye: MeshInstance3D

var ui: Control
var title: Label
var _title_ghost: Label
var _subtitle: Label
var _main_col: VBoxContainer
var _settings: PanelContainer
var _controls: PanelContainer
var _difficulty: PanelContainer
var _scores: PanelContainer
var _scores_list: VBoxContainer
var _scores_seg: HBoxContainer
var _diff_desc: Label
var _diff_seg: HBoxContainer
var _diff_pick := 2
var _controls_grid: GridContainer
var _fade: ColorRect
var _first_button: Button
var _title_base := Vector2.ZERO
var _shake := 0.0
var _leaving := false
var _left_col: VBoxContainer
var _lobby: LobbyPanel
## Optional fake Net for tests (set before the menu enters the tree).
var lobby_net: Node = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = false
	Engine.time_scale = 1.0
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_world()
	_build_ui()
	var music := get_node_or_null("/root/Music")
	if music != null:
		music.play("menu", 1.5)
	_fade_in()

# ------------------------------------------------------------------ 3D backdrop
func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.08, 0.01, 0.01)
	sm.sky_horizon_color = Color(0.3, 0.05, 0.03)
	sm.ground_bottom_color = Color(0.02, 0.0, 0.0)
	sm.ground_horizon_color = Color(0.3, 0.05, 0.02)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.25
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 1.0
	env.glow_bloom = 0.15
	env.fog_enabled = true
	env.fog_light_color = Color(0.35, 0.06, 0.03)
	env.fog_density = 0.012
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.8, 0.3, 0.25)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.45, 0.3)
	sun.light_energy = 0.5
	sun.rotation_degrees = Vector3(-30, 140, 0)
	sun.shadow_enabled = true
	add_child(sun)

	var floor_m := Mk.mat(Color(0.12, 0.09, 0.09))
	var stone := Mk.mat(Color(0.22, 0.17, 0.16))
	var dark := Mk.mat(Color(0.05, 0.03, 0.03))
	var glow := Mk.mat(Color(1.0, 0.15, 0.05), 4.0)
	add_child(Mk.box(Vector3(140, 1, 140), floor_m, Vector3(0, -0.5, 0)))
	# grid of glowing cracks on the floor
	for i in range(-6, 7):
		add_child(Mk.box(Vector3(0.08, 0.02, 80), Mk.mat(Color(0.5, 0.04, 0.02), 0.6), Vector3(i * 6.0, 0.01, 0)))
		add_child(Mk.box(Vector3(80, 0.02, 0.08), Mk.mat(Color(0.5, 0.04, 0.02), 0.6), Vector3(0, 0.01, i * 6.0)))
	# ring of pillars, some broken
	for i in 12:
		var a := TAU * i / 12.0
		var r := 22.0
		var h := 16.0 if i % 3 != 1 else randf_range(4.0, 8.0)
		var p := Vector3(cos(a) * r, h * 0.5, sin(a) * r)
		var pillar := Mk.box(Vector3(2.2, h, 2.2), stone, p)
		pillar.rotation.y = a
		add_child(pillar)
		add_child(Mk.box(Vector3(2.8, 0.6, 2.8), dark, Vector3(p.x, 0.3, p.z)))
		if i % 2 == 0:
			var l := OmniLight3D.new()
			l.light_color = Color(1.0, 0.2, 0.08)
			l.light_energy = 2.5
			l.omni_range = 12.0
			l.position = Vector3(cos(a) * (r - 2.0), 3.0, sin(a) * (r - 2.0))
			add_child(l)
			_lights.append(l)
			_light_base.append(l.light_energy)
			add_child(Mk.box(Vector3(0.3, 0.6, 0.3), glow, l.position))
	# central monolith with a burning "eye"
	add_child(Mk.box(Vector3(4, 1.2, 4), dark, Vector3(0, 0.6, 0)))
	var mono := Mk.box(Vector3(2.4, 11, 1.2), Mk.mat(Color(0.09, 0.07, 0.07)), Vector3(0, 6.7, 0))
	add_child(mono)
	_monolith_eye = Mk.sphere(0.5, Mk.mat(Color(1.0, 0.25, 0.1), 8.0), Vector3(0, 9.5, 0.62))
	add_child(_monolith_eye)
	var eye_l := OmniLight3D.new()
	eye_l.light_color = Color(1.0, 0.25, 0.1)
	eye_l.light_energy = 4.0
	eye_l.omni_range = 18.0
	eye_l.position = Vector3(0, 9.5, 1.5)
	add_child(eye_l)
	_lights.append(eye_l)
	_light_base.append(eye_l.light_energy)
	# idle husk silhouettes standing around the monolith
	for i in 7:
		var a := TAU * i / 7.0 + 0.3
		var r := randf_range(7.0, 13.0)
		var s := Node3D.new()
		s.position = Vector3(cos(a) * r, 0, sin(a) * r)
		s.rotation.y = atan2(-s.position.x, -s.position.z) + PI
		add_child(s)
		var torso := Mk.box(Vector3(0.7, 0.9, 0.45), dark, Vector3(0, 0.95, 0))
		torso.rotation_degrees.x = 18.0
		s.add_child(torso)
		s.add_child(Mk.box(Vector3(0.22, 0.6, 0.22), dark, Vector3(-0.2, 0.3, 0)))
		s.add_child(Mk.box(Vector3(0.22, 0.6, 0.22), dark, Vector3(0.2, 0.3, 0)))
		s.add_child(Mk.box(Vector3(0.16, 0.75, 0.16), dark, Vector3(-0.45, 0.85, -0.1)))
		s.add_child(Mk.box(Vector3(0.16, 0.75, 0.16), dark, Vector3(0.45, 0.85, -0.1)))
		s.add_child(Mk.sphere(0.27, dark, Vector3(0, 1.5, -0.15)))
		s.add_child(Mk.box(Vector3(0.22, 0.04, 0.04), Mk.mat(Color(1.0, 0.3, 0.1), 6.0), Vector3(0, 1.53, -0.4)))
	# floating debris
	for i in 40:
		var d := Mk.box(Vector3.ONE * randf_range(0.15, 0.7), stone if i % 4 else glow,
			Vector3(randf_range(-20, 20), randf_range(1.0, 14.0), randf_range(-20, 20)))
		d.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		d.set_meta("spin", Vector3(randf_range(-0.6, 0.6), randf_range(-0.6, 0.6), randf_range(-0.6, 0.6)))
		d.set_meta("base_y", d.position.y)
		d.set_meta("phase", randf() * TAU)
		add_child(d)
		_debris.append(d)
	# embers
	var p := CPUParticles3D.new()
	p.amount = 160
	p.lifetime = 8.0
	p.preprocess = 8.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(30, 0.5, 30)
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.5
	var em := BoxMesh.new()
	em.size = Vector3.ONE * 0.05
	p.mesh = em
	p.material_override = Mk.mat(Color(1.0, 0.4, 0.1), 6.0, true)
	p.position = Vector3(0, 0.2, 0)
	add_child(p)

	camera = Camera3D.new()
	camera.fov = 70.0
	camera.current = true
	add_child(camera)
	_update_camera(0.0)

func _update_camera(t: float) -> void:
	var a := t * 0.06 + 0.8
	var r := 17.0 + sin(t * 0.13) * 2.0
	camera.position = Vector3(cos(a) * r, 3.2 + sin(t * 0.21) * 0.8, sin(a) * r)
	camera.look_at(Vector3(0, 5.5 + sin(t * 0.17) * 0.6, 0), Vector3.UP)
	# shift the view so the arena sits right of the button column
	camera.h_offset = -6.0

# ------------------------------------------------------------------ UI
func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	ui = Control.new()
	ui.name = "UI"
	ui.theme = UiTheme.get_theme()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ui)

	# left-side darkening gradient behind the menu column
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0.85))
	grad.set_color(1, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var shade := TextureRect.new()
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	shade.anchor_right = 0.62
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 90)
	margin.add_theme_constant_override("margin_top", 70)
	margin.add_theme_constant_override("margin_bottom", 50)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(margin)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 0)
	col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left_col = col
	margin.add_child(col)

	var title_box := Control.new()
	title_box.custom_minimum_size = Vector2(760, 150)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title_box)
	_title_ghost = UiTheme.title("REDLINE", 140, Color(1.0, 0.1, 0.0, 0.45))
	_title_ghost.add_theme_constant_override("outline_size", 0)
	title_box.add_child(_title_ghost)
	title = UiTheme.title("REDLINE", 140, UiTheme.RED)
	title.name = "Title"
	title_box.add_child(title)
	_subtitle = UiTheme.label("ALPHA " + _version(), 24, UiTheme.TEXT_DIM)
	_subtitle.name = "Subtitle"
	_subtitle.add_theme_font_override("font", UiTheme.title_font())
	col.add_child(_subtitle)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 46)
	col.add_child(gap)

	_main_col = VBoxContainer.new()
	_main_col.name = "Buttons"
	_main_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_main_col.add_theme_constant_override("separation", 14)
	col.add_child(_main_col)
	_first_button = _menu_button("PlayButton", "PLAY", func(): _show_panel("difficulty"))
	_menu_button("MultiplayerButton", "MULTIPLAYER", func(): _show_panel("lobby"))
	_menu_button("DailyButton", "DAILY RUN", _on_daily)
	var practice := _menu_button("PracticeButton", "PRACTICE", _on_practice)
	if not _has_run_method("start_practice"):
		practice.disabled = true
		practice.tooltip_text = "Practice room not available in this build"
	_menu_button("ScoresButton", "HIGH SCORES", func(): _show_panel("scores"))
	_menu_button("SettingsButton", "SETTINGS", func(): _show_panel("settings"))
	_menu_button("ControlsButton", "CONTROLS", func(): _show_panel("controls"))
	_menu_button("QuitButton", "QUIT", func(): get_tree().quit())

	var foot := UiTheme.label("Godot 4.7  ·  fast arena FPS  ·  greybox build", 14, Color(0.5, 0.4, 0.38))
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	foot.offset_left = -480
	foot.offset_top = -40
	foot.offset_right = -24
	foot.offset_bottom = -14
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui.add_child(foot)

	# sub panels, centred over the right part of the screen
	var center := CenterContainer.new()
	center.name = "PanelCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(center)
	_settings = SETTINGS_PANEL.new()
	_settings.name = "SettingsPanel"
	_settings.visible = false
	_settings.back.connect(func(): _show_panel(""))
	center.add_child(_settings)
	_controls = _build_controls()
	center.add_child(_controls)
	_difficulty = _build_difficulty()
	center.add_child(_difficulty)
	_scores = _build_scores()
	center.add_child(_scores)
	_lobby = LobbyPanel.new()
	_lobby.name = "LobbyPanel"
	_lobby.visible = false
	if lobby_net != null:
		_lobby.net = lobby_net
	_lobby.back.connect(func(): _show_panel(""))
	center.add_child(_lobby)

	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_fade)

	_first_button.grab_focus.call_deferred()

func _version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.1.0")).trim_suffix("-alpha")

func _menu_button(node_name: String, text: String, cb: Callable) -> Button:
	var b := UiTheme.button(text, cb, 380)
	b.name = node_name
	b.custom_minimum_size = Vector2(380, 54)
	b.add_theme_font_size_override("font_size", 30)
	b.focus_entered.connect(func(): _shake = maxf(_shake, 0.15))
	_main_col.add_child(b)
	return b

func _build_controls() -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "ControlsPanel"
	p.visible = false
	p.custom_minimum_size = Vector2(700, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(UiTheme.title("CONTROLS", 54))
	v.add_child(UiTheme.rule())
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 34)
	g.add_theme_constant_override("v_separation", 6)
	v.add_child(g)
	_controls_grid = g
	_fill_controls()
	v.add_child(UiTheme.rule())
	v.add_child(UiTheme.label("Combos: slide-jump keeps speed · dash-slide for a fast slide · slam from high up then jump to bounce.", 16, UiTheme.TEXT_DIM))
	v.add_child(UiTheme.label("Rebind keys in SETTINGS > CONTROLS.", 16, UiTheme.TEXT_DIM))
	var back := UiTheme.button("BACK", func(): _show_panel(""), 200)
	back.name = "ControlsBack"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(back)
	return p

## Rows show the CURRENT bindings (rebinding updates them).
func _fill_controls() -> void:
	for c in _controls_grid.get_children():
		c.queue_free()
	var b := func(a: String) -> String: return Settings.binding_text(a)
	var rows := [
		["%s %s %s %s" % [b.call("move_forward"), b.call("move_left"), b.call("move_back"), b.call("move_right")], "Move"],
		[b.call("jump"), "Jump · wall-jump (x3 in the air)"],
		[b.call("dash"), "Dash (stamina pips, invulnerable)"],
		[b.call("slide"), "Slide on ground · ground-slam in air"],
		[b.call("fire"), "Fire"],
		[b.call("alt_fire"), "Alt-fire (charge / coin / core / ...)"],
		["%s - %s" % [b.call("weapon_1"), b.call("weapon_5")], "Revolver · Shotgun · Nailgun · Railcannon · Rockets"],
		["SAME KEY AGAIN", "Cycle weapon variant"],
		["%s / %s" % [b.call("weapon_next"), b.call("weapon_prev")], "Cycle weapons"],
		[b.call("punch"), "Punch · parry projectiles & glowing attacks"],
		[b.call("grapple"), "Grappling hook"],
		[b.call("switch_arm"), "Switch arm"],
		[b.call("restart"), "Restart"],
		[b.call("pause"), "Pause"],
		["F1", "Live tuning   (F2 god · F3 spawn · F4 slow-mo)"],
	]
	for r in rows:
		var k := UiTheme.label(r[0], 22, UiTheme.RED_HOT)
		k.add_theme_font_override("font", UiTheme.title_font())
		_controls_grid.add_child(k)
		_controls_grid.add_child(UiTheme.label(r[1], 19))

# ------------------------------------------------------------------ difficulty + high scores
func _build_difficulty() -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "DifficultyPanel"
	p.visible = false
	p.custom_minimum_size = Vector2(820, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(UiTheme.title("DIFFICULTY", 54))
	v.add_child(UiTheme.rule())
	_diff_pick = clampi(int(Settings.get_value("difficulty", 2)), 0, DIFFICULTIES.size() - 1)
	var names := []
	for d in DIFFICULTIES:
		names.append(d[0])
	_diff_seg = UiTheme.segmented(names, _diff_pick, _pick_difficulty, 140)
	_diff_seg.name = "DifficultySeg"
	v.add_child(_diff_seg)
	_diff_desc = UiTheme.label("", 20)
	_diff_desc.name = "DifficultyDesc"
	_diff_desc.custom_minimum_size = Vector2(0, 56)
	_diff_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_diff_desc)
	v.add_child(UiTheme.rule())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var go := UiTheme.button("START RUN", func(): _start({"difficulty": _diff_pick}), 300)
	go.name = "StartRunButton"
	h.add_child(go)
	var back := UiTheme.button("BACK", func(): _show_panel(""), 200)
	back.name = "DifficultyBack"
	h.add_child(back)
	_pick_difficulty(_diff_pick)
	return p

func _pick_difficulty(i: int) -> void:
	_diff_pick = i
	_diff_desc.text = DIFFICULTIES[i][1]
	_diff_desc.add_theme_color_override("font_color", DIFF_COLORS[i])
	if int(Settings.get_value("difficulty", 2)) != i:
		Settings.set_value("difficulty", i)

func _build_scores() -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "ScoresPanel"
	p.visible = false
	p.custom_minimum_size = Vector2(900, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	v.add_child(UiTheme.title("HIGH SCORES", 54))
	var names := []
	for d in DIFFICULTIES:
		names.append(d[0])
	_scores_seg = UiTheme.segmented(names, int(Settings.get_value("difficulty", 2)), _fill_scores, 140)
	_scores_seg.name = "ScoresSeg"
	v.add_child(_scores_seg)
	v.add_child(UiTheme.rule())
	_scores_list = VBoxContainer.new()
	_scores_list.name = "ScoresList"
	_scores_list.add_theme_constant_override("separation", 4)
	_scores_list.custom_minimum_size = Vector2(0, 380)
	v.add_child(_scores_list)
	v.add_child(UiTheme.rule())
	var back := UiTheme.button("BACK", func(): _show_panel(""), 200)
	back.name = "ScoresBack"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(back)
	return p

func _fill_scores(diff: int) -> void:
	for c in _scores_list.get_children():
		c.queue_free()
	var header := ["#", "ROUND", "KILLS", "TIME", "STYLE", "DATE"]
	var widths := [50, 110, 110, 130, 130, 260]
	_scores_list.add_child(_score_row(header, widths, UiTheme.RED_HOT, true))
	var scores: Array = []
	if _has_run_method("load_scores"):
		scores = Run.load_scores(diff)
	if scores.is_empty():
		var l := UiTheme.label("NO RUNS ON %s YET. GO MAKE SOME NOISE." % DIFFICULTIES[diff][0], 20, UiTheme.TEXT_DIM)
		l.name = "NoScores"
		_scores_list.add_child(l)
		return
	for i in mini(scores.size(), 10):
		var e: Dictionary = scores[i]
		var t := float(e.get("time", 0.0))
		var date := str(e.get("date", ""))
		if e.get("daily", false):
			date += "  DAILY"
		var row := [str(i + 1), str(e.get("round", 0)), str(e.get("kills", 0)), "%d:%04.1f" % [int(t / 60.0), fmod(t, 60.0)],
			str(e.get("style", e.get("best_rank", "-"))), date]
		_scores_list.add_child(_score_row(row, widths, UiTheme.TEXT if i > 0 else Color(1.0, 0.85, 0.35), false))

func _score_row(cells: Array, widths: Array, color: Color, header: bool) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	for i in cells.size():
		var l := UiTheme.label(str(cells[i]), 18 if header else 20, color)
		if header:
			l.add_theme_font_override("font", UiTheme.title_font())
		l.custom_minimum_size = Vector2(widths[i], 0)
		h.add_child(l)
	return h

func _show_panel(which: String) -> void:
	_main_col.visible = which == ""
	_settings.visible = which == "settings"
	_controls.visible = which == "controls"
	_difficulty.visible = which == "difficulty"
	_scores.visible = which == "scores"
	_lobby.visible = which == "lobby"
	if which == "lobby":
		_lobby.show_page(_lobby.page if _lobby.page == "room" else "home")
	if which == "controls":
		_fill_controls()
	if which == "scores":
		var d := int(Settings.get_value("difficulty", 2))
		UiTheme.set_segment(_scores_seg, d)
		_fill_scores(d)
	# dim the title while a panel covers the middle of the screen
	var tw := create_tween()
	tw.tween_property(_left_col, "modulate:a", 1.0 if which == "" else 0.12, 0.15)
	match which:
		"":
			_first_button.grab_focus.call_deferred()
		"settings":
			_settings.focus_first.call_deferred()
		"controls":
			_controls.find_child("ControlsBack", true, false).grab_focus.call_deferred()
		"difficulty":
			_difficulty.find_child("StartRunButton", true, false).grab_focus.call_deferred()
		"scores":
			_scores.find_child("ScoresBack", true, false).grab_focus.call_deferred()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _lobby.visible:
		get_viewport().set_input_as_handled()
		UiTheme._sfx("ui_back", -4.0)
		if not _lobby.go_back():
			_show_panel("")
		return
	if event.is_action_pressed("ui_cancel") and (_controls.visible or _difficulty.visible or _scores.visible):
		get_viewport().set_input_as_handled()
		UiTheme._sfx("ui_back", -4.0)
		_show_panel("")

func _has_run_method(m: String) -> bool:
	var run := get_node_or_null("/root/Run")
	return run != null and run.has_method(m)

func _on_daily() -> void:
	_start({"daily": true, "difficulty": 2})

func _on_practice() -> void:
	_leave(func(): practice_callback.call())

func _start(opts: Dictionary) -> void:
	_leave(func(): start_callback.call(opts))

func _leave(then: Callable) -> void:
	if _leaving:
		return
	_leaving = true
	_shake = 1.0
	var music := get_node_or_null("/root/Music")
	if music != null:
		music.stop(0.4)
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.35 if not Game.autotest else 0.01)
	tw.tween_callback(then)

## Run.start_new_run(opts) when META's version takes options, else the old no-arg call.
func _default_start(opts: Dictionary) -> void:
	var run := get_node_or_null("/root/Run")
	if run == null:
		return
	var argc := 0
	for m in run.get_method_list():
		if m["name"] == "start_new_run":
			argc = (m["args"] as Array).size()
	if argc >= 1:
		run.start_new_run(opts)
	else:
		run.start_new_run()

func _default_practice() -> void:
	if _has_run_method("start_practice"):
		Run.start_practice()
	else:
		_leaving = false
		_fade.color.a = 0.0

func _fade_in() -> void:
	_fade.color.a = 1.0
	var tw := create_tween()
	tw.tween_interval(0.15)
	tw.tween_property(_fade, "color:a", 0.0, 1.2).set_ease(Tween.EASE_OUT)

# ------------------------------------------------------------------ animation
func _process(delta: float) -> void:
	_t += delta
	_update_camera(_t)
	for i in _lights.size():
		var flick := 1.0
		if randf() < 0.04:
			flick = randf_range(0.2, 0.7)
		_lights[i].light_energy = lerpf(_lights[i].light_energy, _light_base[i] * flick * (0.85 + 0.15 * sin(_t * 7.0 + i)), 0.35)
	for d in _debris:
		d.rotation += d.get_meta("spin") * delta
		d.position.y = d.get_meta("base_y") + sin(_t * 0.6 + d.get_meta("phase")) * 0.5
	if _monolith_eye:
		_monolith_eye.scale = Vector3.ONE * (1.0 + 0.12 * sin(_t * 3.0))

	# title: occasional glitch shake + flicker, red ghost offset
	if randf() < 0.008:
		_shake = maxf(_shake, randf_range(0.3, 0.8))
	_shake = maxf(0.0, _shake - delta * 2.5)
	var off := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 10.0 * _shake * _shake
	title.position = _title_base + off
	_title_ghost.position = _title_base + Vector2(6, 3) + off * 2.0 + Vector2(sin(_t * 2.0) * 2.0, 0)
	title.modulate.a = 0.55 if randf() < 0.015 else 1.0
	_title_ghost.modulate.a = 0.6 + 0.4 * sin(_t * 1.7)
