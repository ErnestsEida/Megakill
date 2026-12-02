extends Node
## Menus test module. Usable two ways:
##  - integrator suite: set `main`, add as child, `await run()` -> failure count
##  - standalone: make it a scene root (godot --headless res://scenes/<runner>.tscn) -> quits with exit code
var main: Node = null
var failures := 0

func _ready() -> void:
	if get_tree().current_scene == self:
		Game.autotest = true
		var f: int = await run()
		print("\n==== TEST MENUS: %d failed ====" % f)
		get_tree().quit(1 if f > 0 else 0)

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[menus] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func run() -> int:
	failures = 0
	# tests write settings: back up the player's file and restore it afterwards
	var backup := FileAccess.get_file_as_bytes(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else PackedByteArray()
	await _test_main_menu()
	await _test_settings_roundtrip()
	for res in [Vector2i(1280, 720), Vector2i(2560, 1080)]:
		await _test_pause_centered(res)
	await _test_rebinding()
	await _test_graphics()
	await _test_crosshair_and_tabs()
	if backup.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	else:
		var f := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		f.store_buffer(backup)
		f.close()
	Settings.load_settings()
	Settings.apply()
	Settings.apply_bindings()
	return failures

func _test_main_menu() -> void:
	var scene: PackedScene = load("res://scenes/main_menu.tscn")
	_check("main menu scene loads", scene != null)
	if scene == null:
		return
	var mm: Node = scene.instantiate()
	add_child(mm)
	await _frames(5)
	for n in ["PlayButton", "DailyButton", "PracticeButton", "ScoresButton", "SettingsButton", "ControlsButton", "QuitButton",
			"Title", "SettingsPanel", "ControlsPanel", "DifficultyPanel", "ScoresPanel"]:
		_check("main menu has " + n, mm.find_child(n, true, false) != null)
	var title: Label = mm.find_child("Title", true, false)
	_check("title says MEGAKILL", title != null and title.text == "MEGAKILL")
	var play: Button = mm.find_child("PlayButton", true, false)
	_check("play button has focus for keyboard nav", play != null and play.has_focus())
	# settings / controls panels toggle
	mm.find_child("SettingsButton", true, false).emit_signal("pressed")
	await _frames(2)
	_check("settings button opens settings panel", mm.find_child("SettingsPanel", true, false).visible and not mm.find_child("Buttons", true, false).visible)
	mm.find_child("SettingsPanel", true, false).back.emit()
	await _frames(2)
	_check("settings back returns to buttons", mm.find_child("Buttons", true, false).visible)
	mm.find_child("ControlsButton", true, false).emit_signal("pressed")
	await _frames(2)
	_check("controls panel opens", mm.find_child("ControlsPanel", true, false).visible)
	mm.find_child("ControlsBack", true, false).emit_signal("pressed")
	await _frames(2)
	# high scores panel
	mm.find_child("ScoresButton", true, false).emit_signal("pressed")
	await _frames(3)
	var sp: Control = mm.find_child("ScoresPanel", true, false)
	_check("high scores panel opens", sp.visible)
	var list: Node = mm.find_child("ScoresList", true, false)
	_check("high scores list has header + rows or a 'no runs' line", list.get_child_count() >= 2)
	mm.find_child("ScoresBack", true, false).emit_signal("pressed")
	await _frames(2)
	# PLAY -> difficulty picker -> START (callback swapped so the scene isn't changed)
	var got := [null]
	mm.start_callback = func(opts): got[0] = opts
	var old_diff: int = Settings.get_value("difficulty")
	play.emit_signal("pressed")
	await _frames(2)
	_check("PLAY opens the difficulty picker", mm.find_child("DifficultyPanel", true, false).visible)
	var seg: HBoxContainer = mm.find_child("DifficultySeg", true, false)
	_check("difficulty picker has 5 options", seg != null and seg.get_child_count() == 5)
	seg.get_child(3).emit_signal("pressed")
	await _frames(1)
	_check("picking a difficulty updates the description", "veteran" in mm.find_child("DifficultyDesc", true, false).text.to_lower())
	_check("picked difficulty is remembered in Settings", int(Settings.get_value("difficulty")) == 3)
	mm.find_child("StartRunButton", true, false).emit_signal("pressed")
	await get_tree().create_timer(0.3, true, false, true).timeout
	_check("START RUN calls start_new_run with the difficulty", got[0] is Dictionary and got[0].get("difficulty") == 3, str(got[0]))
	mm.queue_free()
	await _frames(2)
	# DAILY RUN
	var mm2: Node = scene.instantiate()
	add_child(mm2)
	await _frames(3)
	got[0] = null
	mm2.start_callback = func(opts): got[0] = opts
	mm2.find_child("DailyButton", true, false).emit_signal("pressed")
	await get_tree().create_timer(0.3, true, false, true).timeout
	_check("DAILY RUN starts a daily run", got[0] is Dictionary and got[0].get("daily", false), str(got[0]))
	var default_cb: Callable = load("res://scripts/ui/main_menu.gd").new().start_callback
	_check("default start_callback is valid", default_cb.is_valid())
	mm2.queue_free()
	Settings.set_value("difficulty", old_diff)
	await _frames(2)

func _test_settings_roundtrip() -> void:
	var old_music: float = Settings.get_value("music_volume")
	var old_sens: float = Settings.get_value("mouse_sens")
	var old_fs: bool = Settings.get_value("fullscreen")
	Settings.set_value("music_volume", 0.33)
	Settings.set_value("mouse_sens", 0.27)
	Settings.set_value("fullscreen", not old_fs)
	Settings.values.clear()
	Settings.load_settings()
	_check("settings roundtrip music_volume", absf(float(Settings.get_value("music_volume")) - 0.33) < 0.001, str(Settings.get_value("music_volume")))
	_check("settings roundtrip fullscreen", Settings.get_value("fullscreen") == (not old_fs))
	Settings.apply()
	_check("mouse_sens applied to Tuning", absf(Tuning.mouse_sens - 0.27) < 0.0001)
	var mi := AudioServer.get_bus_index("Music")
	if mi != -1:
		_check("music bus volume applied", absf(AudioServer.get_bus_volume_db(mi) - linear_to_db(0.33)) < 0.05)
	Settings.set_value("music_volume", old_music)
	Settings.set_value("mouse_sens", old_sens)
	Settings.set_value("fullscreen", old_fs)

func _test_pause_centered(res: Vector2i) -> void:
	var sv := SubViewport.new()
	sv.size = res
	sv.disable_3d = true
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	var menus: CanvasLayer = load("res://scripts/ui/menus.gd").new()
	sv.add_child(menus)
	await _frames(2)
	menus.open_pause()
	await _frames(3)
	var panel: Control = menus.find_child("PausePanel", true, false)
	var rect := panel.get_global_rect()
	var c := rect.get_center()
	var vc := Vector2(res) * 0.5
	_check("pause panel centred at %dx%d" % [res.x, res.y], c.distance_to(vc) <= 2.0, "panel centre %s vs %s" % [c, vc])
	_check("pause tree paused while open", get_tree().paused)
	menus.open_tuning()
	await _frames(3)
	var tp: Control = menus.find_child("TuningPanel", true, false)
	_check("tuning panel centred at %dx%d" % [res.x, res.y], tp.get_global_rect().get_center().distance_to(vc) <= 2.0)
	menus.close_all()
	await _frames(1)
	_check("closing restores unpaused state", not get_tree().paused)
	# menus must not unpause something that was already paused (e.g. upgrade screen)
	get_tree().paused = true
	menus.open_pause()
	menus.close_all()
	_check("closing keeps pre-existing pause", get_tree().paused)
	get_tree().paused = false
	sv.queue_free()
	await _frames(2)

# ------------------------------------------------------------------ 0.3.0
func _has_event(action: String, desc: String) -> bool:
	for ev in InputMap.action_get_events(action):
		if Settings.describe(ev) == desc:
			return true
	return false

func _test_rebinding() -> void:
	Settings.reset_bindings()
	_check("defaults: jump = SPACE", _has_event("jump", "k:%d" % KEY_SPACE))
	var kp: VBoxContainer = load("res://scripts/ui/keybind_panel.gd").new()
	add_child(kp)
	await _frames(2)
	_check("keybind panel lists every rebindable action", kp.find_child("Bind_grapple", true, false) != null and kp.find_child("Bind_weapon_5", true, false) != null)
	kp.start_capture("jump", 0)
	var k := InputEventKey.new()
	k.physical_keycode = KEY_K
	k.pressed = true
	kp.feed(k)
	await _frames(2)
	_check("rebinding jump to K updates the InputMap", _has_event("jump", "k:%d" % KEY_K) and not _has_event("jump", "k:%d" % KEY_SPACE))
	# mouse button + wheel
	kp.start_capture("punch", 1)
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_XBUTTON1
	m.pressed = true
	kp.feed(m)
	await _frames(2)
	_check("mouse buttons can be bound", _has_event("punch", "m:%d" % MOUSE_BUTTON_XBUTTON1))
	kp.start_capture("grapple", 0)
	var wh := InputEventMouseButton.new()
	wh.button_index = MOUSE_BUTTON_WHEEL_UP
	wh.pressed = true
	kp.feed(wh)
	await _frames(2)
	_check("wheel can be bound (and the old wheel-up owner swaps)", _has_event("grapple", "m:%d" % MOUSE_BUTTON_WHEEL_UP) and _has_event("weapon_prev", "k:%d" % KEY_E))
	# conflict: bind W (move_forward) to dash slot 0 -> move_forward gets dash's old SHIFT
	kp.start_capture("dash", 0)
	var w := InputEventKey.new()
	w.physical_keycode = KEY_W
	w.pressed = true
	kp.feed(w)
	await _frames(2)
	_check("conflicting key swaps between actions", _has_event("dash", "k:%d" % KEY_W) and _has_event("move_forward", "k:%d" % KEY_SHIFT))
	# ESC cancels, BACKSPACE clears
	kp.start_capture("slide", 1)
	var esc := InputEventKey.new()
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	kp.feed(esc)
	_check("ESC cancels capture without changing the binding", not kp.is_capturing() and _has_event("slide", "k:%d" % KEY_C))
	kp.start_capture("slide", 1)
	var bs := InputEventKey.new()
	bs.physical_keycode = KEY_BACKSPACE
	bs.pressed = true
	kp.feed(bs)
	_check("BACKSPACE clears a slot", not _has_event("slide", "k:%d" % KEY_C) and _has_event("slide", "k:%d" % KEY_CTRL))
	# persisted + re-applied after reload
	Settings.load_settings()
	InputMap.action_erase_events("jump")
	Settings.apply_bindings()
	_check("bindings persist in settings.cfg and re-apply", _has_event("jump", "k:%d" % KEY_K))
	_check("binding labels are readable", Settings.binding_text("jump") == "K" and "MOUSE 4" in Settings.binding_text("punch"), Settings.binding_text("punch"))
	Settings.reset_bindings()
	_check("reset restores defaults", _has_event("jump", "k:%d" % KEY_SPACE) and _has_event("move_forward", "k:%d" % KEY_W) and _has_event("weapon_prev", "m:%d" % MOUSE_BUTTON_WHEEL_UP))
	kp.queue_free()
	await _frames(1)

func _test_graphics() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.ssao_enabled = true
	env.glow_enabled = true
	env.fog_enabled = true
	we.environment = env
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	var holder := Node3D.new()
	add_child(holder)
	holder.add_child(we)
	holder.add_child(sun)
	await _frames(2)
	Settings.set_value("ssao", false)
	Settings.set_value("glow", false)
	Settings.set_value("shadows", 0)
	_check("SSAO / glow off apply to the WorldEnvironment", not env.ssao_enabled and not env.glow_enabled and env.fog_enabled)
	_check("shadows off applies to directional lights", not sun.shadow_enabled)
	Settings.set_value("ssao", true)
	Settings.set_value("glow", true)
	Settings.set_value("shadows", 2)
	_check("turning effects back on restores the map's design", env.ssao_enabled and env.glow_enabled and sun.shadow_enabled)
	# a NEW environment (scene change / new map) picks the settings up automatically
	Settings.set_value("fog", false)
	var we2 := WorldEnvironment.new()
	var env2 := Environment.new()
	env2.fog_enabled = true
	we2.environment = env2
	holder.add_child(we2)
	await _frames(2)
	_check("new WorldEnvironments get the settings on spawn", not env2.fog_enabled)
	Settings.set_value("fog", true)
	Settings.set_value("render_scale", 0.75)
	_check("render scale applies to the root viewport", absf(get_tree().root.scaling_3d_scale - 0.75) < 0.001)
	Settings.set_value("render_scale", 1.0)
	Settings.set_value("fps_cap", 144)
	_check("fps cap applies", Engine.max_fps == 144)
	Settings.set_value("fps_cap", 0)
	holder.queue_free()
	await _frames(1)

func _test_crosshair_and_tabs() -> void:
	Settings.set_value("crosshair_style", 2)
	Settings.set_value("crosshair_color", "#3dff6e")
	Settings.set_value("crosshair_size", 1.5)
	Settings.set_value("crosshair_gap", 9.0)
	Settings.load_settings()
	_check("crosshair settings persist", int(Settings.get_value("crosshair_style")) == 2 and str(Settings.get_value("crosshair_color")) == "#3dff6e"
		and absf(float(Settings.get_value("crosshair_size")) - 1.5) < 0.001 and absf(float(Settings.get_value("crosshair_gap")) - 9.0) < 0.001)
	var panel: PanelContainer = load("res://scripts/ui/settings_panel.gd").new()
	add_child(panel)
	await _frames(2)
	for t in ["GAMEPLAY", "CONTROLS", "CROSSHAIR", "VIDEO", "AUDIO"]:
		_check("settings tab " + t, panel.find_child("Tab_" + t, true, false) != null and panel.find_child("Page_" + t, true, false) != null)
	panel.show_tab(2)
	_check("crosshair tab shows a live preview", panel.find_child("CrosshairPreview", true, false).is_visible_in_tree())
	panel.find_child("Swatch_ff3b2f", true, false).emit_signal("pressed")
	_check("colour swatch sets crosshair_color", str(Settings.get_value("crosshair_color")) == "#ff3b2f")
	var seg: HBoxContainer = panel.find_child("Seg_crosshair_style", true, false)
	seg.get_child(3).emit_signal("pressed")
	_check("style buttons set crosshair_style", int(Settings.get_value("crosshair_style")) == 3)
	panel.show_tab(3)
	var sh: HBoxContainer = panel.find_child("Seg_shadows", true, false)
	sh.get_child(1).emit_signal("pressed")
	_check("video tab: shadows LOW", int(Settings.get_value("shadows")) == 1)
	panel.show_tab(1)
	_check("controls tab hosts the keybind list", panel.find_child("KeybindPanel", true, false).is_visible_in_tree())
	panel.queue_free()
	for k in ["crosshair_style", "crosshair_color", "crosshair_size", "crosshair_gap", "shadows"]:
		Settings.set_value(k, Settings.DEFAULTS[k])
	await _frames(1)
	# settings panel inside the pause menu stays centred and on-screen at 1280x720
	var sv := SubViewport.new()
	sv.size = Vector2i(1280, 720)
	sv.disable_3d = true
	add_child(sv)
	var menus: CanvasLayer = load("res://scripts/ui/menus.gd").new()
	sv.add_child(menus)
	await _frames(2)
	menus.open_pause()
	menus._show("settings")
	await _frames(4)
	var sp: Control = menus.find_child("SettingsPanel", true, false)
	var r := sp.get_global_rect()
	_check("pause settings panel centred + fully on screen at 1280x720",
		r.get_center().distance_to(Vector2(640, 360)) <= 2.0 and r.position.y >= 0.0 and r.end.y <= 720.0, str(r))
	menus.close_all()
	sv.queue_free()
	await _frames(2)
