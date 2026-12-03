extends CanvasLayer
## Blood Market: spend style points earned this run. Pauses the game.
## Keys: 1-6 buy, Esc / E / Tab leave. Prices grow per portal visit and per purchase.

const UPGRADE_SCREEN := preload("res://scripts/run/upgrade_screen.gd")

## id -> {name, desc, base, max (per run, 0 = unlimited)}
const ITEMS := [
	{"id": "patch", "name": "PATCH UP", "desc": "Full health and clear all hard damage.", "base": 600, "max": 0},
	{"id": "vitality", "name": "VITALITY", "desc": "+15 max health (and heal 15).", "base": 1000, "max": 0},
	{"id": "adrenal", "name": "ADRENAL GLAND", "desc": "+20% stamina regeneration.", "base": 900, "max": 4},
	{"id": "upgrade", "name": "EXTRA UPGRADE", "desc": "Choose 1 of 3 new upgrade cards.", "base": 2000, "max": 0},
	{"id": "arms", "name": "ARMS DEALER", "desc": "A random weapon unlock or weapon card.", "base": 1800, "max": 0},
	{"id": "secondwind", "name": "SECOND WIND", "desc": "Survive one death with half health.", "base": 4000, "max": 2},
]

var _rows := []          # [{item, button, price_label}]
var _points_label: Label
var _root: Control
var _closed := false
var _busy := false       # an upgrade screen is open on top

func _ready() -> void:
	layer = 19
	process_mode = Node.PROCESS_MODE_ALWAYS
	_open()
	Sfx.play("shop_open" if Sfx.has_sound("shop_open") else "ui_confirm", 0.0, 0.0)
	Events.shop_opened.emit()
	_build()
	_refresh()

func _open() -> void:
	NetUi.block(get_tree(), true)
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

static func price(id: String) -> int:
	var base := 0
	for it in ITEMS:
		if it["id"] == id:
			base = it["base"]
	var visits := maxi(Run.shop_visits, 1)
	var bought: int = Run.shop_bought.get(id, 0)
	var p := base * (1.0 + 0.35 * (visits - 1)) * (1.0 + 0.5 * bought)
	return int(round(p / 50.0) * 50)

static func item_def(id: String) -> Dictionary:
	for it in ITEMS:
		if it["id"] == id:
			return it
	return {}

## Why an item can't be bought right now ("" = it can).
static func blocked_reason(id: String) -> String:
	var it := item_def(id)
	if it.is_empty():
		return "?"
	var mx: int = it["max"]
	if mx > 0 and Run.shop_bought.get(id, 0) >= mx:
		return "SOLD OUT"
	var p: Node = Game.player
	match id:
		"patch":
			if p != null and p.hp >= Tuning.max_hp and p.hard_damage <= 0.0:
				return "FULL HEALTH"
		"arms":
			if arms_pool(p).is_empty():
				return "SOLD OUT"
		"upgrade":
			if Upgrades.roll(p, 3).is_empty():
				return "SOLD OUT"
	if Run.style_points < price(id):
		return "NOT ENOUGH"
	return ""

static func arms_pool(player: Node) -> Array:
	var out := []
	var defs := Upgrades.all_defs()
	for id in defs:
		var d: Dictionary = defs[id]
		if (d.get("rarity", "") == "weapon" or d.has("requires_weapon")) and Upgrades.is_eligible(id, player):
			out.append(id)
	return out

## Buys `id` if possible. Returns true on success. (Also used by tests.)
func buy(id: String) -> bool:
	if _busy or _closed:
		return false
	var why := blocked_reason(id)
	if why != "":
		Sfx.play("shop_deny" if Sfx.has_sound("shop_deny") else "ui_back", -2.0, 0.0)
		return false
	var cost := price(id)
	var p: Player = Game.player
	match id:
		"patch":
			p.hard_damage = 0.0
			p.hp = Tuning.max_hp
		"vitality":
			Tuning.max_hp += 15.0
			p.heal(15.0)
		"adrenal":
			Tuning.stamina_regen *= 1.2
		"secondwind":
			Run.second_winds += 1
		"arms":
			var pool := arms_pool(p)
			var pick: String = pool[Upgrades.card_rng().randi() % pool.size()]
			Upgrades.apply(pick, p)
			Events.hud_message.emit("ARMS DEALER: " + str(Upgrades.def(pick).get("name", pick)).to_upper(), 2.0)
		"upgrade":
			_spend(id, cost)
			_open_upgrade()
			return true
	_spend(id, cost)
	_refresh()
	return true

func _spend(id: String, cost: int) -> void:
	Run.style_points -= cost
	Run.shop_bought[id] = Run.shop_bought.get(id, 0) + 1
	Sfx.play("shop_buy" if Sfx.has_sound("shop_buy") else "upgrade_pick", 0.0, 0.0)

func _open_upgrade() -> void:
	_busy = true
	_root.visible = false
	var us := UPGRADE_SCREEN.new()
	us.offers = Upgrades.roll(Game.player, 3)
	us.player = Game.player
	us.picked.connect(func(_id):
		_busy = false
		if _closed:
			return
		_root.visible = true
		_open()
		_refresh())
	get_tree().current_scene.add_child(us)

func close() -> void:
	if _closed or _busy:
		return
	_closed = true
	NetUi.block(get_tree(), false)
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Sfx.play("ui_back", -4.0, 0.0)
	Events.shop_closed.emit()
	queue_free()

# ------------------------------------------------------------------ UI
func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.0, 0.0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.05, 0.04, 0.97)
	sb.border_color = Color(0.95, 0.7, 0.2)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	v.add_child(_lbl("BLOOD MARKET", 44, Color(1.0, 0.8, 0.3)))
	_points_label = _lbl("", 24, Color.WHITE)
	v.add_child(_points_label)
	var sep := HSeparator.new()
	v.add_child(sep)
	for i in ITEMS.size():
		var it: Dictionary = ITEMS[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		v.add_child(row)
		var key := _lbl("[%d]" % (i + 1), 20, Color(1, 1, 1, 0.5))
		key.custom_minimum_size = Vector2(44, 0)
		row.add_child(key)
		var col := VBoxContainer.new()
		col.custom_minimum_size = Vector2(420, 0)
		col.add_theme_constant_override("separation", 0)
		row.add_child(col)
		var nm := _lbl(it["name"], 24, Color(1, 0.9, 0.7))
		nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		col.add_child(nm)
		var ds := _lbl(it["desc"], 16, Color(0.8, 0.8, 0.8))
		ds.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		col.add_child(ds)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(190, 48)
		btn.add_theme_font_size_override("font_size", 20)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(buy.bind(it["id"]))
		btn.mouse_entered.connect(func(): Sfx.play("ui_hover", -10.0, 0.05))
		row.add_child(btn)
		_rows.append({"item": it, "button": btn})
	v.add_child(HSeparator.new())
	var hint := _lbl("PRICES RISE WITH EVERY VISIT  ·  [ESC] LEAVE", 16, Color(1, 1, 1, 0.55))
	v.add_child(hint)
	var leave := Button.new()
	leave.text = "LEAVE"
	leave.custom_minimum_size = Vector2(0, 44)
	leave.add_theme_font_size_override("font_size", 22)
	leave.focus_mode = Control.FOCUS_NONE
	leave.pressed.connect(close)
	v.add_child(leave)

func _refresh() -> void:
	_points_label.text = "STYLE POINTS:  %s" % _fmt(int(Run.style_points))
	for r in _rows:
		var id: String = r["item"]["id"]
		var why := blocked_reason(id)
		var btn: Button = r["button"]
		if why == "SOLD OUT" or why == "FULL HEALTH":
			btn.text = why
			btn.disabled = true
		else:
			btn.text = _fmt(price(id))
			btn.disabled = false
			btn.modulate = Color(1, 1, 1) if why == "" else Color(1, 0.45, 0.4)

static func _fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out

func _lbl(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 5)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	return l

func _unhandled_input(event: InputEvent) -> void:
	if _busy or _closed:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode
		if k >= KEY_1 and k <= KEY_6:
			buy(ITEMS[k - KEY_1]["id"])
		elif k == KEY_ESCAPE or k == KEY_E or k == KEY_TAB:
			close()
	get_viewport().set_input_as_handled()
