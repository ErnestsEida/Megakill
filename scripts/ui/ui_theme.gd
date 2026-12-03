class_name UiTheme
## Shared blood-red / black UI theme + small widget helpers used by every menu.

const RED := Color(0.86, 0.12, 0.08)
const RED_HOT := Color(1.0, 0.3, 0.18)
const RED_DARK := Color(0.35, 0.03, 0.02)
const BG := Color(0.045, 0.035, 0.035, 0.96)
const TEXT := Color(0.95, 0.9, 0.86)
const TEXT_DIM := Color(0.62, 0.55, 0.52)

static var _theme: Theme
static var _title_font: Font
static var _body_font: Font

static func title_font() -> Font:
	if _title_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Impact", "Haettenschweiler", "Arial Black", "Bebas Neue", "DejaVu Sans", "Liberation Sans"])
		f.font_weight = 900
		f.font_stretch = 85
		_title_font = f
	return _title_font

static func body_font() -> Font:
	if _body_font == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial", "DejaVu Sans", "Liberation Sans"])
		f.font_weight = 700
		_body_font = f
	return _body_font

static func _box(bg: Color, border: Color, bw := 2, margin := 14.0, skew := 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.content_margin_left = margin + 6.0
	sb.content_margin_right = margin + 6.0
	sb.content_margin_top = margin * 0.5
	sb.content_margin_bottom = margin * 0.5
	sb.skew = Vector2(skew, 0.0)
	sb.anti_aliasing = true
	return sb

static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = 20

	# Panels
	var panel := _box(BG, RED, 3, 26.0)
	panel.content_margin_top = 26.0
	panel.content_margin_bottom = 26.0
	panel.shadow_color = Color(0.6, 0.02, 0.0, 0.35)
	panel.shadow_size = 18
	panel.border_width_left = 8
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)

	# Buttons (slight skew = aggressive look)
	var sk := -0.12
	t.set_stylebox("normal", "Button", _box(Color(0.1, 0.06, 0.06, 0.95), Color(0.45, 0.08, 0.05), 2, 14.0, sk))
	var hover := _box(RED_DARK, RED_HOT, 2, 14.0, sk)
	hover.border_width_left = 6
	t.set_stylebox("hover", "Button", hover)
	var pressed := _box(RED, Color(1, 0.8, 0.6), 2, 14.0, sk)
	t.set_stylebox("pressed", "Button", pressed)
	var focus := _box(Color(0, 0, 0, 0), Color(1.0, 0.85, 0.5), 2, 14.0, sk)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("disabled", "Button", _box(Color(0.08, 0.07, 0.07, 0.8), Color(0.2, 0.15, 0.15), 1, 14.0, sk))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_DIM)
	t.set_font("font", "Button", title_font())
	t.set_font_size("font_size", "Button", 26)
	t.set_constant("outline_size", "Button", 0)

	# Labels
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 0.9))
	t.set_constant("outline_size", "Label", 4)

	# Sliders
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.16, 0.1, 0.1)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	track.set_corner_radius_all(2)
	t.set_stylebox("slider", "HSlider", track)
	var fill := StyleBoxFlat.new()
	fill.bg_color = RED
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4
	t.set_stylebox("grabber_area", "HSlider", fill)
	var fill_h := fill.duplicate()
	fill_h.bg_color = RED_HOT
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_h)
	t.set_icon("grabber", "HSlider", _grabber_icon(Color(0.95, 0.9, 0.85)))
	t.set_icon("grabber_highlight", "HSlider", _grabber_icon(Color(1.0, 0.45, 0.3)))
	var sfocus := StyleBoxFlat.new()
	sfocus.draw_center = false
	sfocus.border_color = Color(1.0, 0.85, 0.5)
	sfocus.set_border_width_all(1)
	t.set_stylebox("focus", "HSlider", sfocus)

	# CheckBox / CheckButton
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)
	t.set_color("font_focus_color", "CheckBox", Color.WHITE)
	t.set_color("font_pressed_color", "CheckBox", TEXT)
	t.set_icon("checked", "CheckBox", _check_icon(true))
	t.set_icon("unchecked", "CheckBox", _check_icon(false))
	var cb_empty := StyleBoxEmpty.new()
	for s in ["normal", "hover", "pressed", "hover_pressed"]:
		t.set_stylebox(s, "CheckBox", cb_empty)
	t.set_stylebox("focus", "CheckBox", sfocus)

	# Scroll bars
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Color(0.1, 0.07, 0.07)
	sb_bg.content_margin_left = 6
	sb_bg.content_margin_right = 6
	t.set_stylebox("scroll", "VScrollBar", sb_bg)
	var grab := StyleBoxFlat.new()
	grab.bg_color = RED_DARK.lightened(0.2)
	t.set_stylebox("grabber", "VScrollBar", grab)
	var grab_h := grab.duplicate()
	grab_h.bg_color = RED
	t.set_stylebox("grabber_highlight", "VScrollBar", grab_h)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab_h)

	# Text fields (lobby name / direct IP)
	var le := _box(Color(0.07, 0.04, 0.04, 0.95), Color(0.45, 0.08, 0.05), 2, 12.0)
	le.content_margin_top = 8.0
	le.content_margin_bottom = 8.0
	t.set_stylebox("normal", "LineEdit", le)
	var le_f := _box(Color(0.1, 0.05, 0.05, 0.98), RED_HOT, 2, 12.0)
	le_f.content_margin_top = 8.0
	le_f.content_margin_bottom = 8.0
	t.set_stylebox("focus", "LineEdit", le_f)
	t.set_stylebox("read_only", "LineEdit", le)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	t.set_color("caret_color", "LineEdit", RED_HOT)
	t.set_color("selection_color", "LineEdit", Color(RED.r, RED.g, RED.b, 0.5))
	t.set_font_size("font_size", "LineEdit", 22)
	_theme = t
	return t

static func _grabber_icon(c: Color) -> Texture2D:
	var img := Image.create(14, 22, false, Image.FORMAT_RGBA8)
	img.fill(c)
	for y in 22:
		img.set_pixel(0, y, Color(0, 0, 0, 0.8))
		img.set_pixel(13, y, Color(0, 0, 0, 0.8))
	return ImageTexture.create_from_image(img)

static func _check_icon(on: bool) -> Texture2D:
	var s := 22
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.12, 0.08, 0.08))
	for i in s:
		for b in [0, 1, s - 1, s - 2]:
			img.set_pixel(i, b, RED)
			img.set_pixel(b, i, RED)
	if on:
		for y in range(5, s - 5):
			for x in range(5, s - 5):
				img.set_pixel(x, y, RED_HOT)
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------ widgets
## Themed button with hover/click sounds. `cb` runs after the click sound.
static func button(text: String, cb: Callable, min_w := 360.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 52)
	b.focus_mode = Control.FOCUS_ALL
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.mouse_entered.connect(func():
		if not b.disabled:
			b.grab_focus())
	b.focus_entered.connect(func(): _sfx("ui_hover", -12.0))
	b.pressed.connect(func():
		_sfx("ui_back" if text.begins_with("BACK") else "ui_click", -4.0)
		cb.call())
	return b

static func title(text: String, size := 64, color := RED) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", title_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0, 0, 1))
	l.add_theme_color_override("font_shadow_color", Color(0.7, 0.02, 0.0, 0.55))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 4)
	l.add_theme_constant_override("shadow_outline_size", 18)
	return l

static func label(text: String, size := 20, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

## Thin red separator line.
static func rule(width := 0.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(RED.r, RED.g, RED.b, 0.6)
	r.custom_minimum_size = Vector2(width, 3)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

static func _sfx(name: String, db: float) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var sfx: Node = tree.root.get_node_or_null("Sfx") if tree != null else null
	if sfx != null:
		sfx.play(name, db, 0.03)

# ------------------------------------------------------------------ 0.3.0 helpers
## Row of toggle buttons acting like radio buttons. `on_pick(index)` is called on click.
## Returns the HBoxContainer; call `set_segment(box, i)` to update without firing.
static func segmented(options: Array, current: int, on_pick: Callable, min_w := 0.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	var group := ButtonGroup.new()
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(min_w, 40)
		b.add_theme_font_size_override("font_size", 18)
		b.add_theme_stylebox_override("pressed", _box(RED, Color(1, 0.8, 0.6), 2, 10.0, -0.12))
		b.add_theme_stylebox_override("hover_pressed", _box(RED, Color(1, 0.9, 0.7), 2, 10.0, -0.12))
		for s in ["normal", "hover", "focus", "disabled"]:
			var base: StyleBoxFlat = get_theme().get_stylebox(s, "Button").duplicate()
			base.content_margin_left = 16.0
			base.content_margin_right = 16.0
			b.add_theme_stylebox_override(s, base)
		b.button_pressed = i == current
		var idx := i
		b.pressed.connect(func():
			_sfx("ui_click", -6.0)
			on_pick.call(idx))
		h.add_child(b)
	return h

static func set_segment(box: HBoxContainer, i: int) -> void:
	for c in box.get_child_count():
		(box.get_child(c) as Button).set_pressed_no_signal(c == i)

## Draws the player's crosshair (Settings: crosshair_style/color/size/gap) on any CanvasItem.
## HUD can call this from its draw callback:  UiTheme.draw_crosshair(self, center)
static func draw_crosshair(ci: CanvasItem, center: Vector2, cfg := {}) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var st: Node = tree.root.get_node_or_null("Settings") if tree != null else null
	var gv := func(k: String, d: Variant) -> Variant:
		if cfg.has(k):
			return cfg[k]
		return st.get_value(k, d) if st != null else d
	var style: int = int(gv.call("crosshair_style", 0))
	var col := Color.from_string(str(gv.call("crosshair_color", "#ffffff")), Color.WHITE)
	var s: float = float(gv.call("crosshair_size", 1.0))
	var gap: float = float(gv.call("crosshair_gap", 5.0)) * s
	var line := 9.0 * s
	var w := maxf(1.5, 2.0 * s)
	var shadow := Color(0, 0, 0, 0.65)
	if style == 0 or style == 3:
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			ci.draw_line(center + d * gap, center + d * (gap + line), shadow, w + 2.0)
			ci.draw_line(center + d * gap, center + d * (gap + line), col, w)
	if style == 1 or style == 3:
		ci.draw_circle(center, maxf(1.5, 2.2 * s) + 1.0, shadow)
		ci.draw_circle(center, maxf(1.5, 2.2 * s), col)
	if style == 2:
		var r := gap + line * 0.6
		ci.draw_arc(center, r, 0, TAU, 48, shadow, w + 2.0, true)
		ci.draw_arc(center, r, 0, TAU, 48, col, w, true)
		ci.draw_circle(center, maxf(1.0, 1.5 * s), col)
