extends CanvasLayer
## Pick 1 of 3 upgrade cards. Pauses the game. Click a card or press 1/2/3.
## emits `picked(id)` then frees itself.

signal picked(id: String)

var offers: Array = []
var player: Node

var _cards: Array[Control] = []
var _done := false
var _prev_music := ""

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_prev_music = Music.current_track
	Music.play("upgrade", 0.6)
	Sfx.play("upgrade_appear", 0.0, 0.0)
	Events.upgrade_offered.emit(offers)
	_build()

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 28)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(v)

	var title := Label.new()
	title.text = "ROUND %d CLEAR  -  CHOOSE AN UPGRADE" % Run.round
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_constant_override("outline_size", 8)
	title.add_theme_color_override("font_outline_color", Color.BLACK)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	v.add_child(title)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	for i in offers.size():
		var card := _make_card(offers[i], i)
		row.add_child(card)
		_cards.append(card)
		# entrance animation
		card.modulate.a = 0.0
		var tw := card.create_tween()
		tw.tween_interval(0.08 * i)
		tw.tween_property(card, "modulate:a", 1.0, 0.2)

	var hint := Label.new()
	hint.text = "CLICK A CARD OR PRESS 1 / 2 / 3"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(1, 1, 1, 0.6)
	v.add_child(hint)

func _make_card(id: String, index: int) -> Control:
	var d := Upgrades.def(id)
	var col := Upgrades.color(id)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 380)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.06, 0.06, 0.96)
	sb.border_color = col
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(20)
	sb.shadow_color = Color(col.r, col.g, col.b, 0.35)
	sb.shadow_size = 0
	panel.add_theme_stylebox_override("panel", sb)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)

	var key := _lbl("[%d]" % (index + 1), 18, Color(1, 1, 1, 0.5))
	v.add_child(key)
	var rarity := _lbl(str(d.get("rarity", "")).to_upper(), 16, col)
	v.add_child(rarity)
	var icon := ColorRect.new()
	icon.custom_minimum_size = Vector2(72, 72)
	icon.color = col.darkened(0.3)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var abbr := _lbl(d.get("abbr", "?"), 30, Color.WHITE)
	abbr.set_anchors_preset(Control.PRESET_FULL_RECT)
	abbr.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.add_child(abbr)
	v.add_child(icon)
	var name_l := _lbl(d.get("name", id), 28, Color.WHITE)
	v.add_child(name_l)
	var desc := _lbl(d.get("desc", ""), 18, Color(0.85, 0.85, 0.85))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(256, 0)
	v.add_child(desc)
	var have := Run.stacks(id)
	var lvl := _lbl("LEVEL %d / %d" % [have + 1, int(d.get("max", 1))] if int(d.get("max", 1)) > 1 else "", 15, Color(1, 1, 1, 0.55))
	v.add_child(lvl)

	panel.resized.connect(func(): panel.pivot_offset = panel.size * 0.5)
	panel.mouse_entered.connect(func(): _hover(panel, sb, true))
	panel.mouse_exited.connect(func(): _hover(panel, sb, false))
	panel.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			pick(index))
	return panel

func _lbl(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _hover(panel: Control, sb: StyleBoxFlat, on: bool) -> void:
	if _done:
		return
	var tw := panel.create_tween()
	tw.tween_property(panel, "scale", Vector2.ONE * (1.06 if on else 1.0), 0.1)
	sb.shadow_size = 18 if on else 0
	if on:
		Sfx.play("ui_hover", -8.0, 0.05)

func pick(index: int) -> void:
	if _done or index < 0 or index >= offers.size():
		return
	_done = true
	var id: String = offers[index]
	Upgrades.apply(id, player)
	Sfx.play("upgrade_pick", 0.0, 0.0)
	var card := _cards[index]
	var tw := card.create_tween()
	tw.tween_property(card, "scale", Vector2.ONE * 1.15, 0.12)
	if Game.autotest:
		_finish(id)
	else:
		tw.tween_interval(0.25)
		tw.tween_callback(_finish.bind(id))

func _finish(id: String) -> void:
	get_tree().paused = false
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _prev_music != "" and _prev_music != "upgrade":
		Music.play(_prev_music, 0.6)
	picked.emit(id)
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: pick(0)
			KEY_2: pick(1)
			KEY_3: pick(2)
	# swallow everything else (Esc must not open the pause menu while choosing)
	get_viewport().set_input_as_handled()
