extends VBoxContainer
## Key rebinding list: every rebindable action with a primary + secondary binding.
## Click a binding, then press a key / mouse button / wheel. ESC cancels, BACKSPACE clears the slot.
## Conflicts swap automatically (the other action gets your old key). Changes save + apply instantly.

signal capture_changed(active: bool)

var _buttons := {}           # action -> [Button, Button]
var _capturing := ""         # action being rebound
var _capture_slot := 0
var _status: Label

func _ready() -> void:
	add_theme_constant_override("separation", 4)
	_status = UiTheme.label("Click a binding, then press a key or mouse button.  ESC cancels · BACKSPACE clears.", 15, UiTheme.TEXT_DIM)
	_status.name = "BindStatus"
	add_child(_status)
	var group := ""
	for r in Settings.REBINDABLE:
		if r[2] != group:
			group = r[2]
			var sec := UiTheme.label(group, 15, UiTheme.RED_HOT)
			sec.add_theme_font_override("font", UiTheme.title_font())
			add_child(sec)
		add_child(_row(r[0], r[1]))
	var reset := UiTheme.button("RESET ALL BINDINGS", func(): Settings.reset_bindings(), 300)
	reset.name = "ResetBindings"
	reset.custom_minimum_size = Vector2(300, 44)
	add_child(reset)
	Settings.bindings_changed.connect(refresh)
	refresh()

func _row(action: String, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = "Bind_" + action
	h.add_theme_constant_override("separation", 10)
	var l := UiTheme.label(text, 18)
	l.custom_minimum_size = Vector2(240, 0)
	h.add_child(l)
	var pair := []
	for slot in Settings.SLOTS:
		var b := Button.new()
		b.name = "Slot%d" % slot
		b.custom_minimum_size = Vector2(190, 36)
		b.focus_mode = Control.FOCUS_ALL
		b.add_theme_font_size_override("font_size", 18)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(func(): start_capture(action, slot))
		b.mouse_entered.connect(func(): b.grab_focus())
		h.add_child(b)
		pair.append(b)
	_buttons[action] = pair
	return h

func refresh() -> void:
	for a in _buttons:
		var descs: Array = Settings.get_binding_descs(a)
		for s in Settings.SLOTS:
			var b: Button = _buttons[a][s]
			b.text = Settings.desc_label(descs[s])
			b.modulate = Color(1, 1, 1, 1) if descs[s] != "" else Color(1, 1, 1, 0.55)

func is_capturing() -> bool:
	return _capturing != ""

func start_capture(action: String, slot: int) -> void:
	_capturing = action
	_capture_slot = slot
	var b: Button = _buttons[action][slot]
	b.text = "PRESS A KEY..."
	b.modulate = Color(1.0, 0.85, 0.5)
	UiTheme._sfx("ui_click", -6.0)
	capture_changed.emit(true)

func _end_capture() -> void:
	_capturing = ""
	refresh()
	capture_changed.emit(false)

## Exposed for tests: feed an event as if the player pressed it while capturing.
func feed(ev: InputEvent) -> bool:
	if _capturing == "":
		return false
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var k: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		if k == KEY_ESCAPE:
			UiTheme._sfx("ui_back", -6.0)
			_end_capture()
			return true
		if k == KEY_BACKSPACE or k == KEY_DELETE:
			Settings.clear_binding(_capturing, _capture_slot)
			_end_capture()
			return true
		var clean := InputEventKey.new()
		clean.physical_keycode = k as Key
		_bind(clean)
		return true
	if ev is InputEventMouseButton and ev.pressed:
		var m := InputEventMouseButton.new()
		m.button_index = ev.button_index
		_bind(m)
		return true
	return false

func _bind(ev: InputEvent) -> void:
	var action := _capturing
	var swapped := Settings.set_binding(action, _capture_slot, ev)
	UiTheme._sfx("ui_confirm" if Sfx.has_sound("ui_confirm") else "ui_click", -4.0)
	if swapped != "":
		_status.text = "%s swapped with %s." % [Settings.event_label(ev), Settings.action_label(swapped)]
		_status.add_theme_color_override("font_color", UiTheme.RED_HOT)
	else:
		_status.text = "%s → %s" % [Settings.action_label(action), Settings.event_label(ev)]
		_status.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	# swallow the button's own release / click so it doesn't instantly restart capture
	_capturing = ""
	await get_tree().process_frame
	refresh()
	capture_changed.emit(false)

func _input(event: InputEvent) -> void:
	if _capturing == "" or not is_visible_in_tree():
		return
	if feed(event):
		get_viewport().set_input_as_handled()
