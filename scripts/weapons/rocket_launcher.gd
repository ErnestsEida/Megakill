extends WeaponBase
## Rocket launcher: LMB fires a rocket (explodes on impact, rocket-jump capable).
## Variants (press 5 again):
##   FREEZE : hold RMB to freeze every airborne rocket in place (limited meter); release to let them fly
##   CANNONBALL (card) : hold RMB to charge, release to lob a heavy cannonball (punch it mid-air to parry it)

const ROCKET := preload("res://scripts/weapons/rocket.gd")
const CANNONBALL := preload("res://scripts/weapons/cannonball.gd")
const VARIANT_NAMES := ["FREEZE", "CANNONBALL"]
const VARIANT_COLORS := [Color(0.4, 0.85, 1.0), Color(1.0, 0.5, 0.15)]
const BALL_CHARGE := 1.0
const BALL_COOLDOWN := 2.5
const FIRE_INTERVAL := 0.9
const FREEZE_DRAIN := 0.3       # meter per second while frozen
const FREEZE_REGEN := 0.18

var freeze_meter := 1.0
var freezing := false
var _fire_cd := 0.0
var _loaded: Node3D         # visible rocket in the tube
var _load_t := 1.0
var _tube: Node3D
var _band_mat: StandardMaterial3D
var ball_charge := 0.0
var ball_charging := false
var ball_cd := 0.0
var _ball_kit: Node3D

func _init() -> void:
	id = "rocket"
	display_name = "ROCKET LAUNCHER"
	rest = Vector3(0.26, -0.26, -0.62)
	flash_color = Color(1.0, 0.55, 0.2)
	variant_names = VARIANT_NAMES
	variant_colors = VARIANT_COLORS

func build() -> void:
	var gm := VM.gunmetal()
	var st := VM.steel()
	var dk := VM.dark()
	var olive := VM.paint(Color(0.3, 0.33, 0.22))
	_tube = Node3D.new()
	add_child(_tube)
	# tube
	VM.cylz(_tube, 0.055, 0.56, olive, Vector3(0, 0.06, -0.22), -1.0, 22)
	VM.cylz(_tube, 0.05, 0.02, dk, Vector3(0, 0.06, -0.505), -1.0, 22)              # bore (dark face)
	VM.ringz(_tube, 0.058, 0.074, gm, Vector3(0, 0.06, -0.5))                       # front ring
	VM.ringz(_tube, 0.052, 0.066, gm, Vector3(0, 0.06, 0.05))                       # rear ring
	VM.cylz(_tube, 0.062, 0.04, dk, Vector3(0, 0.06, 0.07), 0.055, 22)             # exhaust bell
	for i in 3:
		VM.ringz(_tube, 0.061, 0.068, dk, Vector3(0, 0.06, -0.38 + i * 0.16))
	_band_mat = VM.glow(Color(0.4, 0.85, 1.0), 2.0)
	VM.ringz(_tube, 0.062, 0.067, _band_mat, Vector3(0, 0.06, -0.08))
	# sight
	VM.box(_tube, Vector3(0.03, 0.045, 0.09), gm, Vector3(-0.055, 0.12, -0.12))
	VM.cylz(_tube, 0.016, 0.1, dk, Vector3(-0.055, 0.15, -0.12), -1.0, 10)
	VM.cylz(_tube, 0.013, 0.004, VM.glow(Color(1.0, 0.3, 0.2), 3.0), Vector3(-0.055, 0.15, -0.172), -1.0, 10)
	# loaded rocket peeking out of the tube
	_loaded = Node3D.new()
	_loaded.position = Vector3(0, 0.06, -0.5)
	_tube.add_child(_loaded)
	VM.cylz(_loaded, 0.042, 0.1, VM.paint(Color(0.75, 0.75, 0.72)), Vector3(0, 0, 0.03), -1.0, 12)
	VM.cylz(_loaded, 0.042, 0.1, VM.paint(Color(0.8, 0.15, 0.1)), Vector3(0, 0, -0.07), 0.0, 12)
	# underside: grip, trigger housing, fore grip
	VM.box(self, Vector3(0.05, 0.05, 0.16), gm, Vector3(0, -0.005, -0.02))
	VM.box(self, Vector3(0.045, 0.12, 0.055), VM.rubber(), Vector3(0, -0.08, 0.02), Vector3(15, 0, 0))
	var guard := VM.ringz(self, 0.024, 0.03, gm, Vector3(0, -0.035, -0.05))
	guard.rotation_degrees = Vector3(0, 90, 0)
	VM.box(self, Vector3(0.008, 0.03, 0.01), st, Vector3(0, -0.03, -0.05), Vector3(-15, 0, 0))
	VM.box(self, Vector3(0.04, 0.09, 0.04), VM.rubber(), Vector3(0, -0.04, -0.28), Vector3(-10, 0, 0))
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.06, -0.55)
	add_child(muzzle)
	# cannonball kit: under-slung second barrel with an iron ball + charge ring
	_ball_kit = Node3D.new()
	add_child(_ball_kit)
	VM.cylz(_ball_kit, 0.045, 0.3, VM.dark(), Vector3(0, -0.06, -0.33), -1.0, 18)
	VM.ringz(_ball_kit, 0.045, 0.058, VM.glow(VARIANT_COLORS[1], 2.0), Vector3(0, -0.06, -0.48))
	VM.sphere(_ball_kit, 0.04, VM.metal(Color(0.12, 0.12, 0.13), 0.9, 0.35), Vector3(0, -0.06, -0.47))
	on_variant_changed()

func on_variant_changed() -> void:
	if _ball_kit:
		_ball_kit.visible = variant == 1
	var c: Color = VARIANT_COLORS[variant]
	if _band_mat:
		_band_mat.albedo_color = c
		_band_mat.emission = c
	flash = VM.muzzle_flash(muzzle, Vector3.ZERO, flash_color, 0.16)

func label() -> String:
	return super.label() + (" (ON)" if freezing else "")

func hud_bars() -> Array:
	if variant == 1:
		var v := ball_charge if ball_charging else 1.0 - clampf(ball_cd / cd(BALL_COOLDOWN), 0.0, 1.0)
		return [{"value": v, "color": VARIANT_COLORS[1], "segments": 0}]
	return [{"value": freeze_meter, "color": VARIANT_COLORS[0], "segments": 0}]

func _rockets() -> Array:
	return get_tree().get_nodes_in_group("rocket")

func background_tick(delta: float) -> void:
	_fire_cd -= delta
	ball_cd -= delta
	if not freezing:
		freeze_meter = minf(1.0, freeze_meter + FREEZE_REGEN * delta)

func on_unequip() -> void:
	_set_freeze(false)
	ball_charging = false
	ball_charge = 0.0

func physics_tick(delta: float, can_fire: bool) -> void:
	if can_fire and Input.is_action_just_pressed("fire") and _fire_cd <= 0.0:
		_fire()
	if variant == 1:
		_update_cannonball(delta, can_fire)
		return
	var want := Input.is_action_pressed("alt_fire") and freeze_meter > 0.0
	if want != freezing:
		_set_freeze(want)
	if freezing:
		freeze_meter = maxf(0.0, freeze_meter - FREEZE_DRAIN * delta * (0.6 if WeaponUpgrades.lv("rk_cryo") > 0 else 1.0))
		for r in _rockets():
			if not r.frozen:
				r.set_frozen(true)   # rockets fired while frozen also hang

func _set_freeze(f: bool) -> void:
	if f == freezing:
		return
	freezing = f
	if f:
		Sfx.play("rocket_alt", -4.0, 0.0)
	for r in _rockets():
		if is_instance_valid(r):
			r.set_frozen(f)

func visual_tick(delta: float) -> void:
	update_flash(delta)
	_load_t = minf(1.0, _load_t + delta / maxf(cd(FIRE_INTERVAL) * 0.8 / (1.0 + 0.3 * WeaponUpgrades.lv("rk_autoloader")), 0.1))
	var t := clampf((_load_t - 0.4) / 0.6, 0.0, 1.0)
	_loaded.visible = _load_t > 0.4
	_loaded.position.z = -0.5 + (1.0 - ease(t, 0.3)) * 0.25
	if variant == 1:
		_band_mat.emission_energy_multiplier = 0.5 + ball_charge * 5.0
		_ball_kit.position = Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.003 * ball_charge
	else:
		_band_mat.emission_energy_multiplier = 0.5 + freeze_meter * 2.5 + (2.0 if freezing else 0.0)

func _fire() -> void:
	fired()
	_fire_cd = cd(FIRE_INTERVAL) / (1.0 + 0.3 * WeaponUpgrades.lv("rk_autoloader"))
	_load_t = 0.0
	kick(0.14, 10.0, -2.0)
	player.add_trauma(0.25)
	Sfx.play("rocket_fire", -1.0)
	fire_flash(5.0, 6.0)
	var from := eye()
	var dir := aim()
	var res := ray(from, from + dir * 300.0)
	var target: Vector3 = res["position"] if not res.is_empty() else from + dir * 300.0
	var start := muzzle_pos()
	# point-blank (e.g. aiming at your feet): spawn on the view ray so the rocket can't clip past the wall
	if from.distance_to(target) < 2.5:
		start = from + dir * 0.3
	var r: Node3D = ROCKET.new()
	r.velocity = (target - start).normalized() * ROCKET.SPEED
	r.position = start
	scene().add_child(r)
	WeaponNet.mirror(r, "res://scripts/weapons/rocket.gd")
	if freezing:
		r.call_deferred("set_frozen", true)

func _update_cannonball(delta: float, can_fire: bool) -> void:
	if can_fire and Input.is_action_just_pressed("alt_fire") and ball_cd <= 0.0:
		ball_charging = true
		ball_charge = 0.0
	if ball_charging:
		ball_charge = minf(1.0, ball_charge + delta / BALL_CHARGE)
		if not Input.is_action_pressed("alt_fire"):
			ball_charging = false
			_fire_ball(ball_charge)
			ball_charge = 0.0

func _fire_ball(power: float) -> void:
	fired()
	ball_cd = cd(BALL_COOLDOWN)
	kick(0.18, 14.0, 3.0)
	player.add_trauma(0.3 + power * 0.2)
	Sfx.play("cannonball_fire" if Sfx.has_sound("cannonball_fire") else "rocket_fire", 0.0)
	fire_flash(5.0, 6.0)
	var dir := aim()
	var b: Node3D = CANNONBALL.new()
	b.velocity = dir * lerpf(22.0, 48.0, power) + Vector3.UP * 3.0 + player.velocity * 0.3
	b.damage = lerpf(3.0, 7.0, power) * (1.0 + 0.3 * WeaponUpgrades.lv("rk_payload"))
	b.position = eye() + dir * 0.8 + Vector3.DOWN * 0.15
	scene().add_child(b)
	WeaponNet.mirror(b, "res://scripts/weapons/cannonball.gd")
	# recoil push (lets you cannon-jump a little)
	player.add_impulse(-dir * (4.0 + power * 6.0))
