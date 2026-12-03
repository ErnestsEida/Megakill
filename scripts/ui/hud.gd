extends CanvasLayer
## In-game HUD: health / hard damage, stamina, upgrades, round info, style, weapon panel, crosshair, messages.
## Everything is laid out from the viewport size every frame, so it works at any resolution.
## The weapon panel is driven only by player.weapons.hud_state() (see dev-docs/CONTRACTS.md).
## 0.3.0: speedometer, weapon freshness tag, boss bar, world health bars over elites, floating damage
## numbers, directional damage arcs + off-screen threat arrows, crosshair from Settings. Also spawns the
## FX director (blood decals, multi-kill / last-kill juice).

var player: Player
var style: Node
var director: Node          # RoundDirector (optional)
var level: Node             # legacy (unused)

const HP_W := 320.0
const SLOT_NAMES := {"revolver": "REV", "shotgun": "SHOT", "nailgun": "NAIL", "railcannon": "RAIL", "rocket": "RCKT"}

var _root: Control
var _vignette: ColorRect
var _heal_flash: ColorRect
var _lowhp: ColorRect
# health / stamina
var _hp_bg: ColorRect
var _hp_fill: ColorRect
var _hard_fill: ColorRect
var _hp_label: Label
var _pip_bgs: Array[ColorRect] = []
var _pips: Array[ColorRect] = []
# upgrades
var _up_row: HBoxContainer
var _up_sig := ""
# round
var _round_label: Label
var _round_sub: Label
# style
var _style_bg: ColorRect
var _rank_label: Label
var _rank_name: Label
var _rank_bar: ColorRect
var _feed_labels: Array[Label] = []
# weapon
var _weapon_bg: ColorRect
var _weapon_label: Label
var _seg_pips: Array[ColorRect] = []
var _cont_bar_bg: ColorRect
var _cont_bar: ColorRect
var _slot_row: HBoxContainer
var _slot_sig := ""
# center
var _crosshair: Control
var _charge_bar: ColorRect
var _hit_marker := 0.0
var _kill_marker := 0.0
var _msg: Label
var _msg_time := 0.0
var _info: Label
var _lowhp_t := 0.0
# 0.3.0
var fx: Node                       # scripts/fx/fx_director.gd
var _overlay: Control              # world-projected bars, damage numbers, threat arrows, damage arcs
var _speed_label: Label
var _speed_unit: Label
var _speed_bar_bg: ColorRect
var _speed_bar: ColorRect
var _fresh_label: Label
var _fresh_bar_bg: ColorRect
var _fresh_bar: ColorRect
var _boss_bg: ColorRect
var _boss_fill: ColorRect
var _boss_shield: ColorRect
var _boss_name: Label
var boss: Node = null
var _boss_shown_hp := 1.0
var numbers: Array = []            # [{pos: Vector3, text, color, t, scale}]
var damage_arcs: Array = []        # [{angle, t, strength}]
var threats: Array = []            # [{angle, kind}] rebuilt every frame
var _last_hit := {}                # enemy instance id -> time of last hit
var _known_threats := {}
var _warn_cd := 0.0
var _t := 0.0
const MAX_NUMBERS := 40
const BOSS_W := 620.0

func _ready() -> void:
	layer = 5
	if Net.in_game:
		var ch := CanvasLayer.new()
		ch.set_script(load("res://scripts/run/coop_hud.gd"))
		ch.name = "CoopHud"
		add_child(ch)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_vignette = _full_rect(Color(0.8, 0.0, 0.0, 0.0))
	_heal_flash = _full_rect(Color(0.2, 1.0, 0.3, 0.0))
	_lowhp = _full_rect(Color(0.6, 0.0, 0.0, 0.0))

	# --- health (bottom-left)
	_hp_bg = _rect(Color(0, 0, 0, 0.6), Vector2(HP_W + 8, 36))
	_hp_fill = _rect(Color(0.85, 0.12, 0.1), Vector2(HP_W, 28), _hp_bg)
	_hp_fill.position = Vector2(4, 4)
	_hard_fill = _rect(Color(0.35, 0.35, 0.35), Vector2(0, 28), _hp_bg)
	_hard_fill.position = Vector2(4, 4)
	_hp_label = _label("100", 22, _hp_bg)
	_hp_label.position = Vector2(12, 3)

	_up_row = HBoxContainer.new()
	_up_row.add_theme_constant_override("separation", 4)
	_up_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_up_row)

	# --- round (top-center)
	_round_label = _label("", 30)
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_label.size = Vector2(600, 40)
	_round_sub = _label("", 16)
	_round_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_sub.size = Vector2(600, 24)
	_round_sub.modulate = Color(1, 1, 1, 0.8)

	# --- style (right)
	_style_bg = _rect(Color(0, 0, 0, 0.45), Vector2(280, 300))
	_rank_label = _label("D", 72, _style_bg)
	_rank_label.position = Vector2(14, 0)
	_rank_name = _label("DRAB", 22, _style_bg)
	_rank_name.position = Vector2(80, 38)
	var bar_bg := _rect(Color(0.1, 0.1, 0.1, 0.8), Vector2(252, 8), _style_bg)
	bar_bg.position = Vector2(14, 96)
	_rank_bar = _rect(Color.WHITE, Vector2(0, 8), bar_bg)
	for i in 7:
		var l := _label("", 18, _style_bg)
		l.position = Vector2(14, 112 + i * 26)
		_feed_labels.append(l)

	# --- weapon (bottom-right)
	_weapon_bg = _rect(Color(0, 0, 0, 0.55), Vector2(330, 62))
	_weapon_label = _label("", 20, _weapon_bg)
	_weapon_label.position = Vector2(12, 4)
	_cont_bar_bg = _rect(Color(0.1, 0.1, 0.1, 0.8), Vector2(306, 10), _weapon_bg)
	_cont_bar_bg.position = Vector2(12, 40)
	_cont_bar = _rect(Color.WHITE, Vector2(0, 10), _cont_bar_bg)
	_slot_row = HBoxContainer.new()
	_slot_row.add_theme_constant_override("separation", 4)
	_slot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_slot_row)

	# --- crosshair + charge bar
	_crosshair = Control.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_crosshair)
	_crosshair.draw.connect(_draw_crosshair)
	_charge_bar = _rect(Color(0.3, 0.9, 1.0, 0.9), Vector2(0, 4))

	# --- text
	_msg = _label("", 40)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.size = Vector2(900, 120)
	_info = _label("", 14)
	_info.position = Vector2(12, 8)
	_info.modulate = Color(1, 1, 1, 0.6)

	Events.player_damaged.connect(func(_a): _vignette.color.a = 0.45)
	_build_030()
	Events.player_healed.connect(func(a): _heal_flash.color.a = minf(0.25, _heal_flash.color.a + a * 0.006))
	Events.enemy_hit.connect(_on_enemy_hit)
	Events.enemy_killed.connect(func(_e, _i): _kill_marker = 1.0)
	Events.hud_message.connect(show_message)
	Events.run_ended.connect(func(_s): _root.visible = false)
	Events.player_revived.connect(func(): _root.visible = true)

func _full_rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(r)
	return r

func _rect(c: Color, size: Vector2, parent: Control = null) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(parent if parent else _root).add_child(r)
	return r

func _label(text: String, size: int, parent: Control = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(parent if parent else _root).add_child(l)
	return l

func show_message(text: String, duration := 2.0) -> void:
	_msg.text = text
	_msg_time = duration

# ------------------------------------------------------------------ dynamic rows
func _rebuild_pips(n: int) -> void:
	for b in _pip_bgs:
		b.queue_free()
	_pip_bgs.clear()
	_pips.clear()
	var w := (HP_W + 8.0 - (n - 1) * 9.0) / n
	for i in n:
		var bg := _rect(Color(0, 0, 0, 0.6), Vector2(w, 14))
		var pip := _rect(Color(0.3, 0.75, 1.0), Vector2(w - 4, 10), bg)
		pip.position = Vector2(2, 2)
		_pip_bgs.append(bg)
		_pips.append(pip)

func _rebuild_upgrades() -> void:
	var sig := ",".join(Run.upgrades_taken)
	if sig == _up_sig:
		return
	_up_sig = sig
	for c in _up_row.get_children():
		c.queue_free()
	var seen := []
	for id in Run.upgrades_taken:
		if id in seen:
			continue
		seen.append(id)
		var d: Dictionary = Upgrades.def(id)
		var sq := ColorRect.new()
		sq.custom_minimum_size = Vector2(34, 34)
		sq.color = Upgrades.color(id).darkened(0.35)
		sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l := Label.new()
		var n := Run.stacks(id)
		l.text = d.get("abbr", "?") + ("\n" + str(n) if n > 1 else "")
		l.add_theme_font_size_override("font_size", 12 if n > 1 else 14)
		l.add_theme_constant_override("line_spacing", -4)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.set_anchors_preset(Control.PRESET_FULL_RECT)
		l.add_theme_constant_override("outline_size", 4)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		sq.add_child(l)
		_up_row.add_child(sq)

func _rebuild_slots(slots: Array) -> void:
	var sig := ""
	for s in slots:
		sig += "%s%s%s|" % [s.get("id", ""), s.get("unlocked", false), s.get("active", false)]
	if sig == _slot_sig:
		return
	_slot_sig = sig
	for c in _slot_row.get_children():
		c.queue_free()
	for s in slots:
		var unlocked: bool = s.get("unlocked", false)
		var active: bool = s.get("active", false)
		var box := ColorRect.new()
		box.custom_minimum_size = Vector2(62, 30)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.color = Color(0.9, 0.5, 0.15, 0.85) if active else (Color(0, 0, 0, 0.55) if unlocked else Color(0, 0, 0, 0.3))
		var l := Label.new()
		l.text = "%s %s" % [s.get("key", ""), SLOT_NAMES.get(s.get("id", ""), str(s.get("id", "")).left(4).to_upper())]
		l.add_theme_font_size_override("font_size", 13)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.set_anchors_preset(Control.PRESET_FULL_RECT)
		l.modulate = Color.WHITE if unlocked else Color(1, 1, 1, 0.3)
		l.add_theme_constant_override("outline_size", 3)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		box.add_child(l)
		_slot_row.add_child(box)

func _set_segments(n: int) -> void:
	while _seg_pips.size() < n:
		var c := _rect(Color.WHITE, Vector2(26, 10), _weapon_bg)
		_seg_pips.append(c)
	for i in _seg_pips.size():
		_seg_pips[i].visible = i < n

# ------------------------------------------------------------------ frame
func _layout(vp: Vector2) -> void:
	_hp_bg.position = Vector2(30, vp.y - 90)
	for i in _pip_bgs.size():
		_pip_bgs[i].position = Vector2(30 + i * (_pip_bgs[i].size.x + 9), vp.y - 48)
	_up_row.position = Vector2(30, vp.y - 134)
	_style_bg.position = Vector2(vp.x - 310, 140)
	_weapon_bg.position = Vector2(vp.x - 360, vp.y - 92)
	_slot_row.position = Vector2(vp.x - 360, vp.y - 128)
	_crosshair.position = vp * 0.5
	_charge_bar.position = vp * 0.5 + Vector2(-30, 26)
	_msg.position = Vector2(vp.x * 0.5 - 450, vp.y * 0.18)
	_round_label.position = Vector2(vp.x * 0.5 - 300, 12)
	_round_sub.position = Vector2(vp.x * 0.5 - 300, 50)

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	var vp := get_viewport().get_visible_rect().size
	_layout(vp)
	_process_030(delta, vp)

	# health
	var max_hp := Tuning.max_hp
	_hp_fill.size.x = HP_W * clampf(player.hp / max_hp, 0.0, 1.0)
	_hard_fill.size.x = HP_W * clampf(player.hard_damage / max_hp, 0.0, 1.0)
	_hard_fill.position.x = 4 + HP_W - _hard_fill.size.x
	_hp_label.text = "%d / %d" % [int(ceil(player.hp)), int(max_hp)]
	var n_pips := int(ceil(Tuning.stamina_max))
	if n_pips != _pips.size():
		_rebuild_pips(n_pips)
	for i in _pips.size():
		var f := clampf(player.stamina - i, 0.0, 1.0)
		var w := _pip_bgs[i].size.x - 4.0
		_pips[i].size.x = w * f
		_pips[i].color = Color(0.3, 0.75, 1.0) if f >= 1.0 else Color(0.2, 0.4, 0.6)
	_rebuild_upgrades()

	# low health pulse
	var frac := player.hp / max_hp
	_lowhp_t += delta
	_lowhp.color.a = (0.18 + 0.1 * sin(_lowhp_t * 6.0)) if frac < 0.3 and not player.dead else 0.0

	# round (hidden in the practice room: no rounds there)
	var practice: bool = Run.get("practice") == true
	if practice:
		_round_label.text = ""
		_round_sub.text = ""
	elif Run.active:
		var map_name: String = Game.map.map_name if Game.map != null and is_instance_valid(Game.map) else ""
		var state: String = director.state if director != null and is_instance_valid(director) else ""
		_round_label.text = ("ROUND %d" % Run.round) if Run.round > 0 else "GET READY"
		var sub := map_name
		if Run.loop > 0:
			sub += "  +%d" % Run.loop
		if director != null and is_instance_valid(director):
			match state:
				"fighting":
					sub += "   ·   %d ENEMIES LEFT" % director.remaining()
				"breather":
					sub += "   ·   NEXT ROUND IN %d" % int(ceil(director.breather_left))
				"portal":
					sub += "   ·   FIND THE PORTAL"
				"upgrade":
					sub += "   ·   UPGRADE"
		if state == "fighting" and Run.round % 5 == 0:
			sub += "   ·   UPGRADE AFTER THIS ROUND"
		_round_sub.text = sub
	else:
		_round_label.text = ""
		_round_sub.text = ""

	# style
	var r: int = style.rank()
	_rank_label.text = style.RANKS[r]
	_rank_label.add_theme_color_override("font_color", style.RANK_COLORS[r])
	_rank_name.text = style.RANK_NAMES[r]
	_rank_bar.size.x = 252.0 * style.rank_progress()
	_rank_bar.color = style.RANK_COLORS[r]
	_style_bg.visible = style.points > 0.0 or (_fresh_label.visible and _fresh_label.text != "FRESH")
	for i in _feed_labels.size():
		if i < style.feed.size():
			var f: Dictionary = style.feed[i]
			_feed_labels[i].text = f["text"]
			_feed_labels[i].modulate.a = clampf(3.0 - f["time"], 0.0, 1.0)
			_feed_labels[i].add_theme_color_override("font_color", Color(1, 1, 1).lerp(Color(0.6, 0.6, 0.6), 1.0 - f["fresh"]))
		else:
			_feed_labels[i].text = ""

	# weapon (generic: driven by weapons.hud_state())
	var ws: Dictionary = player.weapons.hud_state()
	_weapon_label.text = ws.get("label", "")
	_weapon_label.add_theme_color_override("font_color", ws.get("color", Color.WHITE).lerp(Color.WHITE, 0.5))
	var bars: Array = ws.get("bars", [])
	var bar: Dictionary = bars[0] if bars.size() > 0 else {}
	var segs: int = bar.get("segments", 0)
	var val: float = clampf(bar.get("value", 0.0), 0.0, 1.0)
	var col: Color = bar.get("color", Color.WHITE)
	_set_segments(segs)
	if segs > 0:
		var sw := minf(26.0, (306.0 - (segs - 1) * 6.0) / segs)
		for i in segs:
			var f := clampf(val * segs - i, 0.0, 1.0)
			_seg_pips[i].position = Vector2(12 + i * (sw + 6.0), 40)
			_seg_pips[i].size.x = sw * f
			_seg_pips[i].color = col if f >= 1.0 else col.darkened(0.5)
	_cont_bar_bg.visible = segs == 0 and not bar.is_empty()
	_cont_bar.size.x = 306.0 * val
	_cont_bar.color = col if val >= 1.0 else col.darkened(0.4)
	_rebuild_slots(ws.get("slots", []))

	# effects
	_vignette.color.a = maxf(0.0, _vignette.color.a - delta * 1.2)
	_heal_flash.color.a = maxf(0.0, _heal_flash.color.a - delta * 0.8)
	_hit_marker = maxf(0.0, _hit_marker - delta * 6.0)
	_kill_marker = maxf(0.0, _kill_marker - delta * 3.0)
	_crosshair.queue_redraw()
	var ch = player.weapons.get("charge")
	var chf: float = ch if ch != null else 0.0
	_charge_bar.size.x = 60.0 * chf
	_charge_bar.visible = chf > 0.0
	# messages
	_msg_time -= delta
	_msg.modulate.a = clampf(_msg_time * 2.0, 0.0, 1.0)
	_info.text = "%d FPS   SPEED %.1f m/s%s%s" % [Engine.get_frames_per_second(), player.horizontal_speed(),
		"   GOD" if Game.god_mode else "", "   SLOWMO" if Game.slowmo else ""]

# ------------------------------------------------------------------ 0.3.0 additions
static func setting(key: String, default_value: Variant) -> Variant:
	var v = Settings.get_value(key, default_value) if Settings.has_method("get_value") else null
	return default_value if v == null else v

func _build_030() -> void:
	fx = load("res://scripts/fx/fx_director.gd").new()
	fx.name = "FxDirector"
	add_child(fx)

	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_overlay)
	_root.move_child(_overlay, 3)   # above the screen tints, below the panels
	_overlay.draw.connect(_draw_overlay)

	# speedometer (bottom centre-left of the crosshair column)
	_speed_label = _label("0", 30)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_speed_label.size = Vector2(90, 40)
	_speed_unit = _label("m/s", 14)
	_speed_unit.modulate = Color(1, 1, 1, 0.7)
	_speed_bar_bg = _rect(Color(0, 0, 0, 0.5), Vector2(150, 6))
	_speed_bar = _rect(Color.WHITE, Vector2(0, 6), _speed_bar_bg)

	# weapon freshness (above the weapon panel, right side)
	_fresh_label = _label("FRESH", 16, _style_bg)
	_fresh_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fresh_label.size = Vector2(120, 22)
	_fresh_label.position = Vector2(146, 8)
	_fresh_bar_bg = _rect(Color(0.1, 0.1, 0.1, 0.8), Vector2(120, 4), _style_bg)
	_fresh_bar_bg.position = Vector2(146, 30)
	_fresh_bar = _rect(Color.WHITE, Vector2(120, 4), _fresh_bar_bg)

	# boss bar (top centre, under the round text)
	_boss_bg = _rect(Color(0, 0, 0, 0.65), Vector2(BOSS_W + 8, 22))
	_boss_fill = _rect(Color(0.85, 0.1, 0.08), Vector2(BOSS_W, 14), _boss_bg)
	_boss_fill.position = Vector2(4, 4)
	_boss_shield = _rect(Color(0.4, 0.75, 1.0, 0.85), Vector2(0, 5), _boss_bg)
	_boss_shield.position = Vector2(4, 4)
	_boss_name = _label("", 22)
	_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_name.size = Vector2(BOSS_W, 28)
	_boss_name.add_theme_color_override("font_color", Color(1.0, 0.85, 0.75))
	_boss_bg.visible = false
	_boss_name.visible = false

	Events.boss_spawned.connect(show_boss)
	Events.boss_defeated.connect(func(_b): _hide_boss())
	Events.player_damaged_from.connect(_on_player_damaged_from)

func show_boss(b: Node) -> void:
	boss = b
	_boss_shown_hp = 1.0
	var bname := ""
	if b != null and is_instance_valid(b):
		var n = b.get("boss_name")
		bname = str(n) if n != null and str(n) != "" else str(b.get("enemy_id")).replace("_", " ").to_upper()
	_boss_name.text = bname
	_boss_bg.visible = true
	_boss_name.visible = true

func _hide_boss() -> void:
	boss = null
	_boss_bg.visible = false
	_boss_name.visible = false

func boss_bar_visible() -> bool:
	return _boss_bg.visible

func _on_enemy_hit(e: Node, info: Dictionary) -> void:
	_hit_marker = 1.0
	if e != null and is_instance_valid(e):
		_last_hit[e.get_instance_id()] = _t
	if not info.has("final") or not EnemyBase.is_player_source(info.get("source", "")):
		return
	var amount: float = info["final"]
	# don't show overkill: cap at the health the enemy actually had
	if is_instance_valid(e) and e.hp < 0.0:
		amount += e.hp
	if amount <= 0.0 or not setting("damage_numbers", true):
		return
	var head: bool = info.get("head", false)
	var col := Color(1, 1, 1)
	var sc := 1.0
	if head:
		col = Color(1.0, 0.85, 0.2)
		sc = 1.25
	elif amount >= 3.0:
		col = Color(1.0, 0.5, 0.15)
		sc = 1.35
	var pos: Vector3 = info.get("point", e.global_position + Vector3.UP if is_instance_valid(e) else Vector3.ZERO)
	var txt := str(int(round(amount * 10.0))) + ("!" if head else "")
	numbers.append({"pos": pos, "text": txt, "color": col, "t": 0.0, "scale": sc,
		"drift": Vector2(randf_range(-45, 45), randf_range(-25, 5)), "off": Vector2(randf_range(-12, 12), randf_range(-14, 6))})
	while numbers.size() > MAX_NUMBERS:
		numbers.pop_front()

## Angle (radians) of a world point relative to where the camera looks; 0 = straight ahead, + = right.
func _view_angle(world_pos: Vector3) -> float:
	var cam: Camera3D = player.camera
	var local := cam.global_basis.inverse() * (world_pos - cam.global_position)
	return atan2(local.x, -local.z)

func _on_player_damaged_from(amount: float, from_pos: Vector3, _source: String) -> void:
	if player == null or not is_instance_valid(player) or from_pos == Vector3.ZERO:
		return
	if from_pos.distance_to(player.global_position) < 0.3:
		return
	damage_arcs.append({"angle": _view_angle(from_pos), "t": 0.0, "strength": clampf(amount / 30.0, 0.4, 1.0)})
	while damage_arcs.size() > 8:
		damage_arcs.pop_front()

func _offscreen(cam: Camera3D, pos: Vector3, vp: Vector2) -> bool:
	if cam.is_position_behind(pos):
		return true
	var sp := cam.unproject_position(pos)
	return sp.x < 0.0 or sp.y < 0.0 or sp.x > vp.x or sp.y > vp.y

func _process_030(delta: float, vp: Vector2) -> void:
	_t += delta
	_warn_cd -= delta
	# speedometer
	var show_speed: bool = setting("show_speedometer", true)
	var spd := player.horizontal_speed()
	for c in [_speed_label, _speed_unit, _speed_bar_bg]:
		c.visible = show_speed
	if show_speed:
		_speed_label.text = str(int(round(spd)))
		var sc := Color(1, 1, 1)
		if spd > Tuning.walk_speed * 1.4:
			sc = Color(1.0, 0.75, 0.3)
		if spd > 35.0:
			sc = Color(1.0, 0.35, 0.25)
		_speed_label.add_theme_color_override("font_color", sc)
		_speed_bar.size.x = 150.0 * clampf(spd / 45.0, 0.0, 1.0)
		_speed_bar.color = sc
		_speed_label.position = Vector2(vp.x * 0.5 - 200, vp.y - 82)
		_speed_unit.position = Vector2(vp.x * 0.5 - 106, vp.y - 66)
		_speed_bar_bg.position = Vector2(vp.x * 0.5 - 215, vp.y - 40)
	# freshness tag
	var fs: Dictionary = style.weapon_freshness_state() if style != null and style.has_method("weapon_freshness_state") else {}
	_fresh_label.visible = not fs.is_empty()
	_fresh_bar_bg.visible = not fs.is_empty()
	if not fs.is_empty():
		_fresh_label.text = fs["label"]
		_fresh_label.add_theme_color_override("font_color", fs["color"])
		_fresh_bar.size.x = 120.0 * clampf(fs["value"], 0.0, 1.0)
		_fresh_bar.color = fs["color"]

	# boss bar
	if _boss_bg.visible and (boss == null or not is_instance_valid(boss) or boss.dead):
		_hide_boss()
	if _boss_bg.visible:
		var frac := clampf(boss.hp / maxf(boss.max_hp, 0.01), 0.0, 1.0)
		_boss_shown_hp = lerpf(_boss_shown_hp, frac, 1.0 - exp(-8.0 * delta))
		_boss_fill.size.x = BOSS_W * _boss_shown_hp
		var sh: float = boss.shield_hp
		_boss_shield.visible = sh > 0.0
		_boss_shield.size.x = BOSS_W * clampf(sh / maxf(boss.max_hp, 0.01), 0.0, 1.0)
		_boss_bg.position = Vector2(vp.x * 0.5 - BOSS_W * 0.5 - 4, 108)
		_boss_name.position = Vector2(vp.x * 0.5 - BOSS_W * 0.5, 78)
	# damage numbers / arcs age
	for n in numbers:
		n["t"] += delta
	numbers = numbers.filter(func(n): return n["t"] < 0.8)
	for a in damage_arcs:
		a["t"] += delta
	damage_arcs = damage_arcs.filter(func(a): return a["t"] < 1.3)
	# threats: incoming projectiles + winding-up enemies outside the view
	threats.clear()
	var cam: Camera3D = player.camera
	var eye := cam.global_position
	var seen := {}
	for p in get_tree().get_nodes_in_group("enemy_projectile"):
		if not is_instance_valid(p):
			continue
		var v = p.get("velocity")
		if v == null or v.length() < 0.1:
			continue
		var to_eye: Vector3 = eye - p.global_position
		if to_eye.length() > 35.0 or (v as Vector3).normalized().dot(to_eye.normalized()) < 0.75:
			continue
		if _offscreen(cam, p.global_position, vp):
			threats.append({"angle": _view_angle(p.global_position), "kind": "projectile"})
			var id := p.get_instance_id()
			seen[id] = true
			if not _known_threats.has(id) and _warn_cd <= 0.0:
				_warn_cd = 1.2
				if Sfx.has_sound("offscreen_warning"):
					Sfx.play("offscreen_warning", -6.0, 0.0)
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead:
			continue
		var st: String = e.state
		if not (st.ends_with("windup") or st == "aim" or st == "charge"):
			continue
		var c: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
		if c.distance_to(eye) < 25.0 and _offscreen(cam, c, vp):
			threats.append({"angle": _view_angle(c), "kind": "windup"})
	_known_threats = seen
	_overlay.queue_redraw()

func _draw_overlay() -> void:
	if player == null or not is_instance_valid(player):
		return
	var cam: Camera3D = player.camera
	var vp := get_viewport().get_visible_rect().size
	var center := vp * 0.5
	var font := ThemeDB.fallback_font
	# --- world health bars (elites + recently hit), not bosses (they have the top bar)
	if setting("health_bars", true):
		var space := player.get_world_3d().direct_space_state
		var drawn := 0
		for e in get_tree().get_nodes_in_group("enemy"):
			if drawn >= 24 or not is_instance_valid(e) or e.dead or e.is_boss:
				continue
			var recent: bool = _t - float(_last_hit.get(e.get_instance_id(), -99.0)) < 4.0
			if e.elite_mods.is_empty() and not recent:
				continue
			# above the elite name tag (Label3D at body_height + 0.45)
			var top: Vector3 = e.global_position + Vector3.UP * (e.body_height + (0.85 if not e.elite_mods.is_empty() else 0.3))
			if cam.is_position_behind(top):
				continue
			var dist := cam.global_position.distance_to(top)
			if dist > 60.0:
				continue
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, top, Mk.LAYER_WORLD)
			if not space.intersect_ray(q).is_empty():
				continue
			var sp := cam.unproject_position(top)
			var w := clampf(900.0 / maxf(dist, 1.0), 36.0, 110.0) * clampf(e.size_mult, 0.8, 1.6)
			var h := 6.0
			var r := Rect2(sp - Vector2(w * 0.5, h + 2.0), Vector2(w, h))
			_overlay.draw_rect(r.grow(1.5), Color(0, 0, 0, 0.75))
			var frac := clampf(e.hp / maxf(e.max_hp, 0.01), 0.0, 1.0)
			var col := Color(0.9, 0.15, 0.1) if e.elite_mods.is_empty() else Color(1.0, 0.55, 0.1)
			_overlay.draw_rect(Rect2(r.position, Vector2(w * frac, h)), col)
			if e.shield_hp > 0.0:
				var sf := clampf(e.shield_hp / maxf(e.max_hp, 0.01), 0.0, 1.0)
				_overlay.draw_rect(Rect2(r.position + Vector2(0, -3), Vector2(w * sf, 2.5)), Color(0.45, 0.8, 1.0))
			drawn += 1
	# --- floating damage numbers
	for n in numbers:
		var pos: Vector3 = n["pos"]
		if cam.is_position_behind(pos):
			continue
		var t: float = n["t"]
		var sp: Vector2 = cam.unproject_position(pos) + n["off"] + Vector2(0, -40.0 * t) + n["drift"] * t
		var size := int(20.0 * n["scale"] * (1.0 + maxf(0.0, 0.15 - t) * 3.0))
		var a := clampf((0.8 - t) * 3.0, 0.0, 1.0)
		var c: Color = n["color"]
		c.a = a
		_overlay.draw_string_outline(font, sp, n["text"], HORIZONTAL_ALIGNMENT_CENTER, -1, size, 5, Color(0, 0, 0, a * 0.9))
		_overlay.draw_string(font, sp, n["text"], HORIZONTAL_ALIGNMENT_CENTER, -1, size, c)
	# --- damage direction arcs around the crosshair
	for d in damage_arcs:
		var ang: float = d["angle"] - PI * 0.5
		var a: float = clampf(1.0 - d["t"] / 1.3, 0.0, 1.0) * d["strength"]
		_overlay.draw_arc(center, 120.0, ang - 0.32, ang + 0.32, 24, Color(1.0, 0.12, 0.08, a), 9.0, true)
		_overlay.draw_arc(center, 132.0, ang - 0.18, ang + 0.18, 16, Color(1.0, 0.4, 0.3, a * 0.6), 3.0, true)
	# --- off-screen threat arrows
	var pulse := 0.65 + 0.35 * sin(_t * 14.0)
	for th in threats:
		var ang: float = th["angle"]
		var dir := Vector2(sin(ang), -cos(ang))
		var tip := center + dir * 175.0
		var side := Vector2(-dir.y, dir.x)
		var col := Color(1.0, 0.25, 0.15, pulse) if th["kind"] == "projectile" else Color(1.0, 0.7, 0.15, pulse)
		var pts := PackedVector2Array([tip + dir * 16.0, tip - dir * 6.0 + side * 12.0, tip - dir * 6.0 - side * 12.0])
		_overlay.draw_colored_polygon(pts, col)
		_overlay.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[0]]), Color(0, 0, 0, pulse * 0.8), 2.0)

func _draw_crosshair() -> void:
	# shared with the settings preview (MENUS): style / colour / size / gap from Settings
	UiTheme.draw_crosshair(_crosshair, Vector2.ZERO)
	var k: float = float(setting("crosshair_size", 1.0))
	var g: float = float(setting("crosshair_gap", 5.0)) * k
	if _hit_marker > 0.0 or _kill_marker > 0.0:
		var col := Color(1, 0.2, 0.1, _kill_marker) if _kill_marker > 0.0 else Color(1, 1, 1, _hit_marker)
		var s := (14.0 + 6.0 * _kill_marker) * k
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_crosshair.draw_line(d.normalized() * (g + 3.0), d.normalized() * (g + s), col, 2.5)
