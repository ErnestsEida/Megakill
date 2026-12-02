extends PanelContainer
## Reusable tabbed settings panel (pause menu + main menu). Emits `back` when the player leaves it.
## Tabs: GAMEPLAY · CONTROLS · CROSSHAIR · VIDEO · AUDIO. Every change applies + saves instantly.

signal back

const KEYBIND_PANEL := preload("res://scripts/ui/keybind_panel.gd")
const TABS := ["GAMEPLAY", "CONTROLS", "CROSSHAIR", "VIDEO", "AUDIO"]
const CROSSHAIR_COLORS := ["#ffffff", "#ff3b2f", "#3dff6e", "#3de8ff", "#ffe23d", "#ff4dff"]

var current_tab := 0
var _sliders := {}
var _checks := {}
var _segments := {}           # key -> [HBoxContainer, values Array]
var _first: Control
var _tab_buttons: Array[Button] = []
var _pages: Array[Control] = []
var _scroll: ScrollContainer
var _keybinds: VBoxContainer
var _preview: Control

func _ready() -> void:
	theme = UiTheme.get_theme()
	custom_minimum_size = Vector2(900, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	add_child(v)
	v.add_child(UiTheme.title("SETTINGS", 50))

	var tabs := HBoxContainer.new()
	tabs.name = "Tabs"
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	for i in TABS.size():
		var b := Button.new()
		b.name = "Tab_" + TABS[i]
		b.text = TABS[i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(160, 42)
		b.add_theme_font_size_override("font_size", 20)
		b.add_theme_stylebox_override("pressed", UiTheme._box(UiTheme.RED, Color(1, 0.8, 0.6), 2, 10.0, -0.12))
		b.add_theme_stylebox_override("hover_pressed", UiTheme._box(UiTheme.RED, Color(1, 0.9, 0.7), 2, 10.0, -0.12))
		var idx := i
		b.pressed.connect(func():
			UiTheme._sfx("ui_click", -6.0)
			show_tab(idx))
		tabs.add_child(b)
		_tab_buttons.append(b)
	v.add_child(UiTheme.rule())

	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(860, 480)
	v.add_child(_scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(pages)
	for i in TABS.size():
		var page := VBoxContainer.new()
		page.name = "Page_" + TABS[i]
		page.add_theme_constant_override("separation", 12)
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pages.add_child(page)
		_pages.append(page)
	_build_gameplay(_pages[0])
	_build_controls(_pages[1])
	_build_crosshair(_pages[2])
	_build_video(_pages[3])
	_build_audio(_pages[4])

	v.add_child(UiTheme.rule())
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var back_b := UiTheme.button("BACK", func(): back.emit(), 200)
	back_b.name = "SettingsBack"
	h.add_child(back_b)
	h.add_child(UiTheme.button("RESET DEFAULTS", func():
		Settings.reset_to_defaults()
		refresh(), 260))
	visibility_changed.connect(func():
		if visible:
			_fit_height()
			refresh())
	get_viewport().size_changed.connect(_fit_height)
	show_tab(0)

## Keep the whole panel on screen at any resolution (content scrolls).
func _fit_height() -> void:
	if not is_inside_tree():
		return
	var vh := get_viewport().get_visible_rect().size.y
	_scroll.custom_minimum_size.y = clampf(vh - 330.0, 260.0, 560.0)

func show_tab(i: int) -> void:
	current_tab = i
	for t in _pages.size():
		_pages[t].visible = t == i
		_tab_buttons[t].set_pressed_no_signal(t == i)
	_scroll.scroll_vertical = 0

# ------------------------------------------------------------------ pages
func _build_gameplay(p: VBoxContainer) -> void:
	p.add_child(_section("AIM"))
	_slider_row(p, "mouse_sens", "MOUSE SENSITIVITY", 0.01, 0.5, 0.005, func(x): return "%.3f" % x)
	_slider_row(p, "fov", "FIELD OF VIEW", 70.0, 130.0, 1.0, func(x): return "%d°" % int(x))
	p.add_child(_section("FEEDBACK"))
	_slider_row(p, "screen_shake", "SCREEN SHAKE", 0.0, 1.5, 0.05, _pct)
	_check_row(p, "damage_numbers", "DAMAGE NUMBERS")
	_check_row(p, "health_bars", "ENEMY HEALTH BARS")
	_check_row(p, "show_speedometer", "SPEEDOMETER")

func _build_controls(p: VBoxContainer) -> void:
	_keybinds = KEYBIND_PANEL.new()
	_keybinds.name = "KeybindPanel"
	p.add_child(_keybinds)

func _build_crosshair(p: VBoxContainer) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 24)
	p.add_child(h)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(left)
	left.add_child(_section("STYLE"))
	_segment_row(left, "crosshair_style", "", ["CROSS", "DOT", "CIRCLE", "CROSS+DOT"], [0, 1, 2, 3])
	left.add_child(_section("COLOUR"))
	var sw := HBoxContainer.new()
	sw.name = "Swatches"
	sw.add_theme_constant_override("separation", 8)
	left.add_child(sw)
	for c in CROSSHAIR_COLORS:
		var b := Button.new()
		b.name = "Swatch_" + c.substr(1)
		b.custom_minimum_size = Vector2(46, 40)
		b.focus_mode = Control.FOCUS_ALL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color.from_string(c, Color.WHITE)
		sb.border_color = Color(0, 0, 0, 0.8)
		sb.set_border_width_all(3)
		b.add_theme_stylebox_override("normal", sb)
		var sbh := sb.duplicate()
		sbh.border_color = Color(1.0, 0.85, 0.5)
		b.add_theme_stylebox_override("hover", sbh)
		b.add_theme_stylebox_override("focus", sbh)
		b.add_theme_stylebox_override("pressed", sbh)
		var col: String = c
		b.pressed.connect(func():
			UiTheme._sfx("ui_click", -6.0)
			Settings.set_value("crosshair_color", col)
			_preview.queue_redraw())
		sw.add_child(b)
	var picker := ColorPickerButton.new()
	picker.name = "ColorPicker"
	picker.custom_minimum_size = Vector2(80, 40)
	picker.edit_alpha = false
	picker.color_changed.connect(func(c: Color):
		Settings.set_value("crosshair_color", "#" + c.to_html(false))
		_preview.queue_redraw())
	sw.add_child(picker)
	left.add_child(_section("SHAPE"))
	_slider_row(left, "crosshair_size", "SIZE", 0.5, 2.0, 0.05, func(x): return "%.2fx" % x)
	_slider_row(left, "crosshair_gap", "GAP", 0.0, 20.0, 1.0, func(x): return "%d px" % int(x))
	# live preview
	var right := VBoxContainer.new()
	h.add_child(right)
	right.add_child(_section("PREVIEW"))
	var box := PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.3, 0.22, 0.2)
	bg.border_color = UiTheme.RED_DARK
	bg.set_border_width_all(2)
	box.add_theme_stylebox_override("panel", bg)
	right.add_child(box)
	_preview = Control.new()
	_preview.name = "CrosshairPreview"
	_preview.custom_minimum_size = Vector2(220, 220)
	_preview.draw.connect(func(): UiTheme.draw_crosshair(_preview, _preview.size * 0.5))
	box.add_child(_preview)
	Settings.changed.connect(func(k, _v):
		if str(k).begins_with("crosshair") and is_instance_valid(_preview):
			_preview.queue_redraw())

func _build_video(p: VBoxContainer) -> void:
	p.add_child(_section("DISPLAY"))
	_check_row(p, "fullscreen", "FULLSCREEN")
	_check_row(p, "vsync", "VSYNC")
	_segment_row(p, "fps_cap", "FPS CAP", ["OFF", "60", "120", "144", "240"], [0, 60, 120, 144, 240])
	_slider_row(p, "render_scale", "RENDER SCALE", 0.5, 1.0, 0.05, _pct)
	p.add_child(_section("EFFECTS"))
	_segment_row(p, "shadows", "SHADOWS", ["OFF", "LOW", "HIGH"], [0, 1, 2])
	_check_row(p, "ssao", "AMBIENT OCCLUSION (SSAO)")
	_check_row(p, "glow", "GLOW / BLOOM")
	_check_row(p, "fog", "FOG")

func _build_audio(p: VBoxContainer) -> void:
	p.add_child(_section("VOLUME"))
	_slider_row(p, "master_volume", "MASTER VOLUME", 0.0, 1.0, 0.01, _pct)
	_slider_row(p, "music_volume", "MUSIC VOLUME", 0.0, 1.0, 0.01, _pct)
	_slider_row(p, "sfx_volume", "SFX VOLUME", 0.0, 1.0, 0.01, _pct)

# ------------------------------------------------------------------ widgets
func _pct(x: float) -> String:
	return "%d%%" % int(round(x * 100.0))

func _section(text: String) -> Label:
	var l := UiTheme.label(text, 16, UiTheme.RED_HOT)
	l.add_theme_font_override("font", UiTheme.title_font())
	return l

func _slider_row(parent: Control, key: String, text: String, lo: float, hi: float, step: float, fmt: Callable) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	var l := UiTheme.label(text, 20)
	l.custom_minimum_size = Vector2(260, 0)
	h.add_child(l)
	var s := HSlider.new()
	s.name = "Slider_" + key
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size = Vector2(240, 26)
	s.focus_mode = Control.FOCUS_ALL
	h.add_child(s)
	var val := UiTheme.label("", 20, UiTheme.TEXT_DIM)
	val.custom_minimum_size = Vector2(80, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(val)
	s.value_changed.connect(func(x):
		val.text = fmt.call(x)
		if absf(float(Settings.get_value(key)) - x) > 0.00001:
			Settings.set_value(key, x))
	_sliders[key] = [s, val, fmt]
	if _first == null:
		_first = s

func _check_row(parent: Control, key: String, text: String) -> void:
	var c := CheckBox.new()
	c.name = "Check_" + key
	c.text = "  " + text
	c.focus_mode = Control.FOCUS_ALL
	c.add_theme_font_override("font", UiTheme.title_font())
	c.add_theme_font_size_override("font_size", 22)
	c.toggled.connect(func(on):
		UiTheme._sfx("ui_click", -6.0)
		if bool(Settings.get_value(key)) != on:
			Settings.set_value(key, on))
	parent.add_child(c)
	_checks[key] = c

func _segment_row(parent: Control, key: String, text: String, labels: Array, vals: Array) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	parent.add_child(h)
	if text != "":
		var l := UiTheme.label(text, 20)
		l.custom_minimum_size = Vector2(260, 0)
		h.add_child(l)
	var cur := vals.find(Settings.get_value(key))
	var seg := UiTheme.segmented(labels, cur, func(i): Settings.set_value(key, vals[i]))
	seg.name = "Seg_" + key
	h.add_child(seg)
	_segments[key] = [seg, vals]

## Pull current values from Settings into the widgets (no change events fired).
func refresh() -> void:
	for k in _sliders:
		var s: HSlider = _sliders[k][0]
		s.set_value_no_signal(float(Settings.get_value(k)))
		_sliders[k][1].text = _sliders[k][2].call(s.value)
	for k in _checks:
		_checks[k].set_pressed_no_signal(bool(Settings.get_value(k)))
	for k in _segments:
		UiTheme.set_segment(_segments[k][0], (_segments[k][1] as Array).find(Settings.get_value(k)))
	var picker: ColorPickerButton = find_child("ColorPicker", true, false)
	if picker:
		picker.color = Color.from_string(str(Settings.get_value("crosshair_color")), Color.WHITE)
	if _keybinds:
		_keybinds.refresh()
	if _preview:
		_preview.queue_redraw()

func focus_first() -> void:
	if current_tab < _tab_buttons.size():
		_tab_buttons[current_tab].grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		if _keybinds and _keybinds.is_capturing():
			return
		get_viewport().set_input_as_handled()
		back.emit()
