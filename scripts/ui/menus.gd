extends CanvasLayer
## In-game overlay menus: pause (ESC), settings (from pause) and the F1 live tuning panel.
## Every panel sits inside a full-rect CenterContainer over a dark backdrop, so it is centred at any
## resolution / aspect ratio. Opening a menu pauses the tree and frees the mouse; closing restores
## the pause state that existed before (so menus never unpause an upgrade screen etc.).

const SETTINGS_PANEL := preload("res://scripts/ui/settings_panel.gd")

var state := "none"            # none | pause | settings | tuning

var _root: Control
var _backdrop: ColorRect
var _center: CenterContainer
var _pause: PanelContainer
var _settings: PanelContainer
var _tuning: PanelContainer
var _pause_first: Button
var _info: Label
var _was_paused := false
var _prev_mouse := Input.MOUSE_MODE_CAPTURED

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.theme = UiTheme.get_theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	add_child(_root)

	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.03, 0.0, 0.0, 0.72)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_backdrop)
	# subtle red vignette bars top / bottom
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0.5, 0.02, 0.0, 0.35)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		if top:
			bar.offset_bottom = 6
		else:
			bar.offset_top = -6
		_root.add_child(bar)

	_center = CenterContainer.new()
	_center.name = "Center"
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_center)

	_build_pause()
	_settings = SETTINGS_PANEL.new()
	_settings.name = "SettingsPanel"
	_settings.visible = false
	_settings.back.connect(func(): _show("pause"))
	_center.add_child(_settings)
	_build_tuning()
	_capture(true)

# ------------------------------------------------------------------ build
func _build_pause() -> void:
	_pause = PanelContainer.new()
	_pause.name = "PausePanel"
	_pause.custom_minimum_size = Vector2(480, 0)
	_pause.visible = false
	_center.add_child(_pause)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_pause.add_child(v)
	var t := UiTheme.title("PAUSED", 76)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	_info = UiTheme.label("", 18, UiTheme.TEXT_DIM)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info)
	v.add_child(UiTheme.rule())
	_pause_first = UiTheme.button("RESUME", func(): close_all())
	_pause_first.name = "ResumeButton"
	v.add_child(_pause_first)
	var b := UiTheme.button("RESTART RUN", func():
		close_all()
		_restart_run())
	b.name = "RestartButton"
	v.add_child(b)
	b = UiTheme.button("SETTINGS", func(): _show("settings"))
	b.name = "SettingsButton"
	v.add_child(b)
	b = UiTheme.button("QUIT TO MAIN MENU", func():
		close_all()
		_quit_to_menu())
	b.name = "MainMenuButton"
	v.add_child(b)
	b = UiTheme.button("QUIT GAME", func(): get_tree().quit())
	b.name = "QuitButton"
	v.add_child(b)
	var hint := UiTheme.label("ESC  resume      F1  live tuning", 15, UiTheme.TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)

func _build_tuning() -> void:
	_tuning = PanelContainer.new()
	_tuning.name = "TuningPanel"
	_tuning.visible = false
	_center.add_child(_tuning)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_tuning.add_child(v)
	v.add_child(UiTheme.title("LIVE TUNING", 44))
	v.add_child(UiTheme.label("F1 close    F2 god mode    F3 spawn enemy    F4 slow-mo", 15, UiTheme.TEXT_DIM))
	v.add_child(UiTheme.rule())
	var sc := ScrollContainer.new()
	sc.name = "Scroll"
	sc.custom_minimum_size = Vector2(640, 540)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	sc.add_child(list)
	for row in Tuning.TUNABLES:
		_tuning_row(list, row[0], row[1], row[2], row[3])

func _tuning_row(parent: Control, prop: String, lo: float, hi: float, step: float) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	var name_l := UiTheme.label(prop, 17)
	name_l.custom_minimum_size = Vector2(230, 0)
	h.add_child(name_l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = Tuning.get(prop)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(240, 24)
	h.add_child(s)
	var val_l := UiTheme.label(str(snappedf(s.value, step)), 17, UiTheme.TEXT_DIM)
	val_l.custom_minimum_size = Vector2(70, 0)
	val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(val_l)
	s.value_changed.connect(func(x):
		Tuning.set(prop, x)
		val_l.text = str(snappedf(x, step)))
	# keep sliders in sync with values changed elsewhere (settings, upgrades) when the panel opens
	_tuning.visibility_changed.connect(func():
		if _tuning.visible:
			s.set_value_no_signal(Tuning.get(prop))
			val_l.text = str(snappedf(s.value, step)))

# ------------------------------------------------------------------ state
func is_open() -> bool:
	return state != "none"

## Pause panel (used by ESC). Public so other systems / tests can open it.
func open_pause() -> void:
	_open("pause")

func open_tuning() -> void:
	_open("tuning")

func _open(s: String) -> void:
	if state == "none":
		_was_paused = get_tree().paused
		_prev_mouse = Input.mouse_mode
		if Net.in_game:
			NetUi.block(get_tree(), true)   # co-op: the world keeps running
	if not Net.in_game:
		get_tree().paused = true
	_capture(false)
	_show(s)

func _show(s: String) -> void:
	state = s
	_root.visible = s != "none"
	_pause.visible = s == "pause"
	_settings.visible = s == "settings"
	_tuning.visible = s == "tuning"
	match s:
		"pause":
			_update_info()
			var rb := _pause.find_child("RestartButton", true, false)
			if rb is Button:
				rb.disabled = Net.in_game and not Net.is_host()
				rb.tooltip_text = "Only the host can restart a co-op run" if rb.disabled else ""
			_pause_first.grab_focus.call_deferred()
		"settings":
			_settings.focus_first.call_deferred()

func close_all() -> void:
	if state == "none":
		return
	_show("none")
	if Net.in_game:
		NetUi.block(get_tree(), false)
	else:
		get_tree().paused = _was_paused
	if not _was_paused:
		_capture(true)
	elif not Game.autotest:
		Input.mouse_mode = _prev_mouse

func _update_info() -> void:
	var parts := []
	var run := get_node_or_null("/root/Run")
	if run != null and run.get("active"):
		parts.append("ROUND %d" % int(run.get("round")))
	if Game.map != null and Game.map.get("map_name") != null:
		parts.append(str(Game.map.get("map_name")))
	if Game.timer_running or Game.run_time > 0.0:
		parts.append("%d:%04.1f" % [int(Game.run_time / 60.0), fmod(Game.run_time, 60.0)])
	parts.append("KILLS %d" % Game.kills)
	_info.text = "   ·   ".join(parts)

func _capture(on: bool) -> void:
	if Game.autotest:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _restart_run() -> void:
	if Net.in_game:
		if Net.is_host():
			Run.restart_run()   # restarts the co-op run for everybody
		return
	var run := get_node_or_null("/root/Run")
	if run != null and run.has_method("start_new_run"):
		run.start_new_run()
	else:
		Game.full_restart()

func _quit_to_menu() -> void:
	var run := get_node_or_null("/root/Run")
	if run != null and run.has_method("quit_to_menu"):
		run.quit_to_menu()
	else:
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		match state:
			"none":
				_open("pause")
			"settings":
				_show("pause")
			_:
				close_all()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("debug_overlay"):
		if state == "tuning":
			close_all()
		elif state == "none":
			_open("tuning")
		else:
			_show("tuning")
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and state == "none" and not get_tree().paused:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_capture(true)
