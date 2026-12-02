extends Node3D
## Weapon manager. Child of the player camera.
## Owns the weapon modules (scripts/weapons/*), slot switching, viewmodel motion
## (sway / bob / recoil spring / swap / wall pull-back). The punch/parry arm lives in arms.gd (player.arms).
##   1 Revolver (press again = PIERCER <-> MARKSMAN)   2 Shotgun   3 Nailgun   4 Railcannon   5 Rocket launcher

enum Weapon { REVOLVER, SHOTGUN, NAILGUN, RAILCANNON, ROCKET }
const WEAPON_IDS := ["revolver", "shotgun", "nailgun", "railcannon", "rocket"]
const WEAPON_SCRIPTS := [
	preload("res://scripts/weapons/revolver.gd"),
	preload("res://scripts/weapons/shotgun.gd"),
	preload("res://scripts/weapons/nailgun.gd"),
	preload("res://scripts/weapons/railcannon.gd"),
	preload("res://scripts/weapons/rocket_launcher.gd"),
]
const VARIANT_NAMES := ["PIERCER", "MARKSMAN", "SHARPSHOOTER"]
const VIEW_SCALE := 0.8

var player: Player
var current: int = Weapon.REVOLVER
var unlocked := {"revolver": true, "shotgun": true}
var last_kill_weapon := ""
var weapons: Array[WeaponBase] = []
var all_variants := false          # practice mode: every variant usable

# --- last shot (ARMS projectile boost / FEEL freshness read these)
var last_fire_id := ""
var last_fire_variant := 0
var last_fire_time := -10.0        # seconds (Time.get_ticks_msec() / 1000)
var last_fire_dir := Vector3.FORWARD

# --- compatibility accessors (HUD / tests / older code)
var revolver_variant: int:
	get: return weapons[0].variant if weapons.size() > 0 else 0
	set(v):
		if weapons.size() > 0 and weapons[0].variant != v:
			weapons[0].set_variant(v)
var coins: float:
	get: return weapons[0].coins if weapons.size() > 0 else 0.0
	set(v):
		if weapons.size() > 0:
			weapons[0].coins = v
var charge: float:
	get: return weapons[0].charge if weapons.size() > 0 and current == Weapon.REVOLVER else 0.0
var charging: bool:
	get: return weapons.size() > 0 and current == Weapon.REVOLVER and weapons[0].charging
var core_cd: float:
	get: return weapons[1].core_cd if weapons.size() > 1 else 0.0

var _holder: Node3D
var _switch_t := 1.0
## Shared viewmodel motion, read by arms.gd so both hands move together.
var view_bob := Vector3.ZERO
var view_sway := Vector2.ZERO

# viewmodel motion
var _rec_pos := 0.0
var _rec_pos_v := 0.0
var _rec_pitch := 0.0
var _rec_pitch_v := 0.0
var _rec_roll := 0.0
var _rec_roll_v := 0.0
var _sway := Vector2.ZERO
var _last_yaw := 0.0
var _last_pitch := 0.0
var _bob_t := 0.0
var _wall_pull := 0.0

func _ready() -> void:
	_ensure_inputs()
	_holder = Node3D.new()
	_holder.name = "Holder"
	add_child(_holder)
	for s in WEAPON_SCRIPTS:
		var w: WeaponBase = s.new()
		w.player = player
		_holder.add_child(w)
		w.setup(self)
		w.position = w.rest
		w.scale = Vector3.ONE * VIEW_SCALE
		w.visible = false
		weapons.append(w)
	_setup_view_lighting()
	_show_weapon()
	Events.enemy_killed.connect(_on_kill)
	_last_yaw = player.yaw_pivot.global_rotation.y
	_last_pitch = player.pitch_pivot.rotation.x

func _ensure_inputs() -> void:
	var keys := {"weapon_1": KEY_1, "weapon_2": KEY_2, "weapon_3": KEY_3, "weapon_4": KEY_4, "weapon_5": KEY_5}
	for a in keys:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
			var ev := InputEventKey.new()
			ev.physical_keycode = keys[a]
			InputMap.action_add_event(a, ev)

## Viewmodel meshes live on render layer 2 and get a dedicated soft key light, so guns stay
## readable in dark / heavily tinted maps without lighting the world.
const VIEW_LAYER := 2
func _setup_view_lighting() -> void:
	_set_layers(self)
	var key := OmniLight3D.new()
	key.light_cull_mask = VIEW_LAYER
	key.light_color = Color(1.0, 0.95, 0.88)
	key.light_energy = 1.6
	key.omni_range = 2.5
	key.omni_attenuation = 0.6
	key.position = Vector3(-0.35, 0.45, 0.1)
	key.shadow_enabled = false
	add_child(key)
	var rim := OmniLight3D.new()
	rim.light_cull_mask = VIEW_LAYER
	rim.light_color = Color(0.55, 0.7, 1.0)
	rim.light_energy = 0.8
	rim.omni_range = 2.0
	rim.position = Vector3(0.6, -0.1, -0.4)
	add_child(rim)

func _set_layers(n: Node) -> void:
	for c in n.get_children():
		if c is VisualInstance3D:
			c.layers = VIEW_LAYER
		_set_layers(c)

## Small arm flick (coin toss etc). Forwarded to the arm. t = 0 full punch, 0.3 = flick.
func punch_anim(t: float) -> void:
	if player.arms:
		player.arms.punch_anim(t)

# ------------------------------------------------------------------ switching
func _weapon(i: int) -> WeaponBase:
	return weapons[i]

func unlock(id: String) -> void:
	unlocked[id] = true

func is_unlocked(id: String) -> bool:
	return unlocked.get(id, false)

func _show_weapon() -> void:
	for i in weapons.size():
		weapons[i].visible = i == current

func weapon_label() -> String:
	return weapons[current].label()

func _switch_to(w: int) -> void:
	if w >= 0 and w < weapons.size() and not is_unlocked(WEAPON_IDS[w]):
		Events.hud_message.emit("%s LOCKED\nUNLOCK IT FROM AN UPGRADE CARD (EVERY 5 ROUNDS)" % str(WEAPON_IDS[w]).to_upper(), 2.0)
		Sfx.play("ui_back", -6.0)
		return
	if w < 0 or w >= weapons.size() or not is_unlocked(WEAPON_IDS[w]):
		return
	if w == current:
		weapons[w].cycle_variant()
		return
	weapons[current].on_unequip()
	current = w
	_switch_t = 0.0
	_show_weapon()
	weapons[current].on_equip()
	Sfx.play("swap", -4.0)

func _cycle(step: int) -> void:
	for k in range(1, weapons.size() + 1):
		var i := posmod(current + step * k, weapons.size())
		if is_unlocked(WEAPON_IDS[i]):
			if i != current:
				_switch_to(i)
			return

## Everything the HUD needs (see dev-docs/CONTRACTS.md). 0.3.0 adds `variant` (name) and
## `variants` [{name, unlocked, active}] for the current weapon.
func hud_state() -> Dictionary:
	var w := weapons[current]
	var slots := []
	for i in WEAPON_IDS.size():
		slots.append({"id": WEAPON_IDS[i], "key": str(i + 1), "unlocked": is_unlocked(WEAPON_IDS[i]), "active": i == current})
	var vars := []
	for i in w.variant_names.size():
		vars.append({"name": w.variant_names[i], "unlocked": w.variant_unlocked(i), "active": i == w.variant})
	return {"label": w.label(), "color": w.accent_color(), "bars": w.hud_bars(), "slots": slots,
		"variant": w.variant_name(), "variants": vars}

## Called by every weapon shot (WeaponBase.fired()).
func note_fire(id: String, variant: int, dir: Vector3) -> void:
	last_fire_id = id
	last_fire_variant = variant
	last_fire_time = Time.get_ticks_msec() / 1000.0
	last_fire_dir = dir
	Events.player_fired.emit(id, variant)

## Seconds since the last shot of weapon `id` ("" = any weapon).
func since_fire(id := "") -> float:
	if id != "" and id != last_fire_id:
		return 999.0
	return Time.get_ticks_msec() / 1000.0 - last_fire_time

## Id of the currently equipped weapon.
func current_id() -> String:
	return WEAPON_IDS[current]

# ------------------------------------------------------------------ update
func _physics_process(delta: float) -> void:
	for w in weapons:
		w.background_tick(delta)
	if player.dead or get_tree().paused:
		weapons[current].on_unequip()
		return

	for i in WEAPON_IDS.size():
		if Input.is_action_just_pressed("weapon_%d" % (i + 1)):
			_switch_to(i)
	if Input.is_action_just_pressed("weapon_next"):
		_cycle(1)
	elif Input.is_action_just_pressed("weapon_prev"):
		_cycle(-1)

	weapons[current].physics_tick(delta, _switch_t >= 0.6)

func add_recoil(back: float, up_deg: float, roll_deg := 0.0) -> void:
	_rec_pos_v += back * 32.0
	_rec_pitch_v += up_deg * 32.0
	_rec_roll_v += roll_deg * 32.0

func _spring(x: float, v: float, delta: float, k := 380.0, c := 26.0) -> Vector2:
	var a := -k * x - c * v
	v += a * delta
	x += v * delta
	return Vector2(x, v)

func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	_switch_t = minf(1.0, _switch_t + delta / 0.25)
	weapons[current].visual_tick(delta)

	# recoil springs
	var s := _spring(_rec_pos, _rec_pos_v, delta)
	_rec_pos = s.x; _rec_pos_v = s.y
	s = _spring(_rec_pitch, _rec_pitch_v, delta)
	_rec_pitch = s.x; _rec_pitch_v = s.y
	s = _spring(_rec_roll, _rec_roll_v, delta)
	_rec_roll = s.x; _rec_roll_v = s.y

	# mouse-look sway (lag behind the camera)
	var yaw := player.yaw_pivot.global_rotation.y
	var pitch := player.pitch_pivot.rotation.x
	var dyaw := wrapf(yaw - _last_yaw, -PI, PI)
	var dpitch := pitch - _last_pitch
	_last_yaw = yaw
	_last_pitch = pitch
	var target := Vector2(clampf(-dyaw * 0.9, -0.08, 0.08), clampf(-dpitch * 0.9, -0.08, 0.08)) if delta > 0.0 else Vector2.ZERO
	_sway = _sway.lerp(target, 1.0 - exp(-10.0 * delta))

	# walk bob
	var bob := Vector3.ZERO
	var grounded := player.is_on_floor()
	var speed := player.horizontal_speed()
	if grounded and speed > 2.0 and player.state == Player.State.NORMAL:
		_bob_t += delta * speed * 0.75
		bob = Vector3(sin(_bob_t) * 0.012, -absf(cos(_bob_t)) * 0.012, 0)
	var air := clampf(-player.velocity.y * 0.0012, -0.03, 0.03) if not grounded else 0.0
	var slide_roll := 10.0 if player.state == Player.State.SLIDE else 0.0

	# pull the gun back when hugging a wall so it doesn't clip
	var q := PhysicsRayQueryParameters3D.create(player.camera.global_position,
		player.camera.global_position + player.aim_forward() * 1.0, Mk.LAYER_WORLD)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	var want_pull := 0.0
	if not hit.is_empty():
		want_pull = clampf(1.0 - player.camera.global_position.distance_to(hit["position"]), 0.0, 0.6)
	_wall_pull = lerpf(_wall_pull, want_pull, 1.0 - exp(-15.0 * delta))

	var lower := (1.0 - ease(_switch_t, 0.4))
	view_bob = bob
	view_sway = _sway
	_holder.position = bob + Vector3(_sway.x * 0.25, _sway.y * 0.25 + air, _rec_pos + _wall_pull * 0.35) \
		+ Vector3(0, -0.28, 0.08) * lower
	_holder.rotation_degrees = Vector3(_rec_pitch + rad_to_deg(_sway.y) * 0.6 + lower * -35.0 + _wall_pull * 25.0,
		rad_to_deg(_sway.x) * 0.6, _rec_roll + slide_roll)

func _on_kill(_e: Node, info: Dictionary) -> void:
	var src: String = info.get("source", "")
	var w := ""
	match src:
		"revolver", "piercer", "coin": w = "revolver"
		"shotgun", "core_shot": w = "shotgun"
		"nail": w = "nailgun"
		"rail": w = "railcannon"
		"explosion": w = "explosive"
		"punch", "parry", "slam": w = "arm"
	if w != "" and last_kill_weapon != "" and w != last_kill_weapon:
		Events.style_event.emit("ARSENAL", 60.0)
	if w != "":
		last_kill_weapon = w
