extends CanvasLayer
## Practice room panel (Tab). Spawn any enemy or boss with any elite modifiers, toggle god mode,
## freeze enemies, unlock weapons, start a specific round, clear, reset position.

var main: Node   # the game scene (main.gd)
var _root: Control
var _mods := {}          # mod id -> CheckBox
var _count: SpinBox
var _empowered: SpinBox
var _round: SpinBox
var _god: CheckBox
var _freeze: CheckBox
var _open := false

func _ready() -> void:
	layer = 18
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	Events.hud_message.emit("PRACTICE ROOM\n[TAB] SPAWN PANEL", 4.0)

func is_open() -> bool:
	return _open

func toggle(on: bool) -> void:
	_open = on
	_root.visible = on
	get_tree().paused = on
	if not Game.autotest:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED
	Sfx.play("ui_click" if on else "ui_back", -6.0, 0.0)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("practice_panel"):
		toggle(not _open)
		get_viewport().set_input_as_handled()
	elif _open and event.is_action_pressed("pause"):
		toggle(false)
		get_viewport().set_input_as_handled()

# ------------------------------------------------------------------ actions (also used by tests)
func selected_mods() -> Array:
	var out := []
	for id in _mods:
		if _mods[id].button_pressed:
			out.append(id)
	for i in int(_empowered.value):
		out.append("empowered")
	return out

## Spawns `count` of an enemy (registry id or boss id) in front of the player. Returns the spawned nodes.
func spawn(id: String, count := -1, mods: Array = []) -> Array:
	if count < 0:
		count = int(_count.value)
	if mods.is_empty():
		mods = selected_mods()
	var t := EnemyRegistry.by_id(id)
	var boss := false
	if t.is_empty():
		for b in EnemyRegistry.bosses_available():
			if b["id"] == id:
				t = b
				boss = true
	if t.is_empty() or not ResourceLoader.exists(t["path"]):
		return []
	var script: Script = load(t["path"])
	var p: Player = main.player
	var fwd := -p.yaw_pivot.global_basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var out := []
	for i in count:
		var side := p.yaw_pivot.global_basis.x * (i - (count - 1) * 0.5) * 2.5
		var pos := p.global_position + fwd * (12.0 if not boss else 16.0) + side
		pos = _floor_at(pos) + Vector3.UP * (5.0 if t.get("flying", false) else 0.3)
		var e: Node = main.spawn_enemy(script, pos, [] if boss else mods)
		if boss:
			e.is_boss = true
			Events.boss_spawned.emit(e)
		if _freeze.button_pressed:
			e.set_physics_process.call_deferred(false)
		out.append(e)
	Sfx.play("practice_spawn" if Sfx.has_sound("practice_spawn") else "spawn", -4.0, 0.0)
	return out

func _floor_at(pos: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = main.player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 6.0, pos + Vector3.DOWN * 20.0, Mk.LAYER_WORLD)
	var hit := space.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else pos

func clear_enemies() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e) and not e.dead:
			e.die({"source": "test"})
	for g in ["enemy_projectile"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	if main.director:
		main.director.queue.clear()
		main.director.state = "idle"

func reset_position() -> void:
	var p: Player = main.player
	var sp: Transform3D = main.map.get_player_spawn()
	p.global_position = sp.origin
	p.velocity = Vector3.ZERO
	p.set_view_yaw(sp.basis.get_euler().y)
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0

func set_freeze(on: bool) -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e):
			e.set_physics_process(not on)

func unlock_all() -> void:
	var w: Node = main.player.weapons
	for id in w.WEAPON_IDS:
		w.unlock(id)
		if id not in Run.unlocked_weapons:
			Run.unlocked_weapons.append(id)
	Events.hud_message.emit("ALL WEAPONS UNLOCKED", 1.5)

func start_round(n: int) -> void:
	clear_enemies()
	Run.round = n - 1
	main.director.start_round(n)
	toggle(false)

# ------------------------------------------------------------------ UI
func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.08, 0.985)
	sb.border_color = Color(0.4, 0.7, 1.0)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	v.add_child(_lbl("PRACTICE ROOM", 34, Color(0.6, 0.85, 1.0)))

	v.add_child(_lbl("ENEMIES  (click to spawn)", 16, Color(1, 1, 1, 0.6)))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for t in EnemyRegistry.available():
		grid.add_child(_btn(str(t["id"]).to_upper(), spawn.bind(t["id"], -1, [])))
	for b in EnemyRegistry.bosses_available():
		var bb := _btn(str(b["name"]), spawn.bind(b["id"], 1, []))
		bb.modulate = Color(1, 0.6, 0.5)
		grid.add_child(bb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	row.add_child(_lbl("COUNT", 16, Color.WHITE))
	_count = _spin(1, 10, 1)
	row.add_child(_count)
	row.add_child(_lbl("EMPOWERED TIERS", 16, Color.WHITE))
	_empowered = _spin(0, 10, 0)
	row.add_child(_empowered)

	v.add_child(_lbl("ELITE MODIFIERS", 16, Color(1, 1, 1, 0.6)))
	var mg := GridContainer.new()
	mg.columns = 5
	v.add_child(mg)
	for id in Elites.MODS:
		var cb := CheckBox.new()
		cb.text = Elites.MODS[id]["name"]
		cb.add_theme_color_override("font_color", Elites.MODS[id]["color"])
		cb.focus_mode = Control.FOCUS_NONE
		mg.add_child(cb)
		_mods[id] = cb

	v.add_child(HSeparator.new())
	var opts := HBoxContainer.new()
	opts.add_theme_constant_override("separation", 14)
	v.add_child(opts)
	_god = CheckBox.new()
	_god.text = "GOD MODE"
	_god.focus_mode = Control.FOCUS_NONE
	_god.button_pressed = Game.god_mode
	_god.toggled.connect(func(on): Game.god_mode = on)
	opts.add_child(_god)
	_freeze = CheckBox.new()
	_freeze.text = "FREEZE ENEMIES"
	_freeze.focus_mode = Control.FOCUS_NONE
	_freeze.toggled.connect(set_freeze)
	opts.add_child(_freeze)
	opts.add_child(_btn("UNLOCK ALL WEAPONS", unlock_all))

	var rr := HBoxContainer.new()
	rr.add_theme_constant_override("separation", 10)
	v.add_child(rr)
	rr.add_child(_lbl("TEST ROUND", 16, Color.WHITE))
	_round = _spin(1, 99, 5)
	rr.add_child(_round)
	rr.add_child(_btn("START ROUND", func(): start_round(int(_round.value))))

	var act := HBoxContainer.new()
	act.add_theme_constant_override("separation", 10)
	v.add_child(act)
	act.add_child(_btn("CLEAR ENEMIES", clear_enemies))
	act.add_child(_btn("RESET POSITION", reset_position))
	act.add_child(_btn("CLOSE  [TAB]", func(): toggle(false)))
	act.add_child(_btn("MAIN MENU", Run.quit_to_menu))

func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 36)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	b.mouse_entered.connect(func(): Sfx.play("ui_hover", -12.0, 0.05))
	return b

func _spin(lo: int, hi: int, val: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = val
	s.step = 1
	return s

func _lbl(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
