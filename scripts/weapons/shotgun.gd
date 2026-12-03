extends WeaponBase
## Shotgun: LMB pellet blast. Variants (press 2 again):
##   CORE EJECT : RMB lob an explosive core (shoot it for a bigger blast)
##   SAWBLADE   (card) : RMB fire a ricocheting sawblade that grinds through enemies

const CORE := preload("res://scripts/combat/core.gd")
const SAW := preload("res://scripts/weapons/sawblade.gd")
const VARIANT_NAMES := ["CORE EJECT", "SAWBLADE"]
const VARIANT_COLORS := [Color(0.3, 1.0, 0.4), Color(1.0, 0.6, 0.15)]

var core_cd := 0.0
var _fire_cd := 0.0
var _pump: Node3D
var _pump_t := 1.0
var _core_light: StandardMaterial3D
var _pump_sound_pending := false
var _saw_kit: Node3D
var _saw_disc: Node3D
var _core_box: MeshInstance3D

func _init() -> void:
	id = "shotgun"
	display_name = "SHOTGUN"
	rest = Vector3(0.25, -0.25, -0.48)
	flash_color = Color(1.0, 0.7, 0.3)
	variant_names = VARIANT_NAMES
	variant_colors = VARIANT_COLORS

func build() -> void:
	var gm := VM.gunmetal()
	var st := VM.steel()
	var dk := VM.dark()
	var poly := VM.matte(Color(0.2, 0.19, 0.18), 0.7)
	# barrel + magazine tube
	VM.cylz(self, 0.026, 0.56, st, Vector3(0, 0.05, -0.3))
	VM.cylz(self, 0.02, 0.42, gm, Vector3(0, 0.005, -0.24))
	VM.ringz(self, 0.022, 0.032, dk, Vector3(0, 0.05, -0.575))          # muzzle ring
	VM.ringz(self, 0.016, 0.024, dk, Vector3(0, 0.005, -0.45))          # mag cap
	VM.box(self, Vector3(0.018, 0.04, 0.04), gm, Vector3(0, 0.028, -0.44))  # barrel clamp
	VM.sphere(self, 0.006, VM.brass(), Vector3(0, 0.08, -0.56))         # bead
	# heat shield with vents
	VM.box(self, Vector3(0.05, 0.018, 0.32), gm, Vector3(0, 0.08, -0.3))
	for i in 5:
		VM.box(self, Vector3(0.052, 0.01, 0.025), dk, Vector3(0, 0.083, -0.18 - i * 0.055))
	# pump (slides)
	_pump = Node3D.new()
	_pump.position = Vector3(0, 0.005, -0.27)
	add_child(_pump)
	VM.cylz(_pump, 0.034, 0.16, poly, Vector3.ZERO, -1.0, 16)
	for i in 4:
		VM.ringz(_pump, 0.03, 0.038, dk, Vector3(0, 0, -0.055 + i * 0.037))
	# receiver
	VM.box(self, Vector3(0.068, 0.1, 0.2), gm, Vector3(0, 0.03, -0.01))
	VM.box(self, Vector3(0.072, 0.03, 0.17), dk, Vector3(0, 0.07, -0.01))        # top cover
	VM.box(self, Vector3(0.071, 0.04, 0.07), dk, Vector3(0.0, 0.035, -0.02))     # ejection port frame
	_core_light = VM.glow(Color(0.3, 1.0, 0.4), 3.0)
	_core_box = VM.box(self, Vector3(0.074, 0.022, 0.05), _core_light, Vector3(0, 0.035, -0.02))
	VM.cylx(self, 0.008, 0.074, st, Vector3(0, -0.005, 0.06))                    # pin
	VM.cylx(self, 0.008, 0.074, st, Vector3(0, -0.005, -0.07))
	# trigger + guard + grip
	var guard := VM.ringz(self, 0.026, 0.033, gm, Vector3(0, -0.04, 0.05))
	guard.rotation_degrees = Vector3(0, 90, 0)
	VM.box(self, Vector3(0.01, 0.035, 0.012), st, Vector3(0, -0.035, 0.05), Vector3(-15, 0, 0))
	var grip := VM.box(self, Vector3(0.045, 0.12, 0.055), poly, Vector3(0, -0.08, 0.12), Vector3(22, 0, 0))
	grip.name = "Grip"
	# stock (skeletal)
	VM.box(self, Vector3(0.03, 0.03, 0.2), gm, Vector3(0, 0.04, 0.19))
	VM.box(self, Vector3(0.03, 0.03, 0.22), gm, Vector3(0, -0.04, 0.2), Vector3(-12, 0, 0))
	VM.box(self, Vector3(0.05, 0.14, 0.03), VM.rubber(), Vector3(0, -0.005, 0.31))
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.05, -0.59)
	add_child(muzzle)
	# sawblade launcher kit: under-barrel spindle with a spinning blade + orange guard
	_saw_kit = Node3D.new()
	add_child(_saw_kit)
	var orange := VM.glow(VARIANT_COLORS[1], 1.8)
	VM.box(_saw_kit, Vector3(0.05, 0.03, 0.18), VM.dark(), Vector3(0, -0.035, -0.2))
	_saw_disc = Node3D.new()
	_saw_disc.position = Vector3(0, -0.055, -0.33)
	_saw_kit.add_child(_saw_disc)
	_saw_disc.rotation_degrees = Vector3(0, 0, 90)
	VM.cyly(_saw_disc, 0.06, 0.008, VM.steel(), Vector3.ZERO, 20)
	for i in 8:
		var a := i * TAU / 8.0
		VM.box(_saw_disc, Vector3(0.018, 0.009, 0.018), VM.steel(), Vector3(cos(a), 0, sin(a)) * 0.064, Vector3(0, rad_to_deg(-a) + 45, 0))
	VM.cyly(_saw_disc, 0.018, 0.014, orange, Vector3.ZERO, 10)
	VM.box(_saw_kit, Vector3(0.074, 0.022, 0.05), orange, Vector3(0, 0.035, -0.02))
	on_variant_changed()

func on_variant_changed() -> void:
	if _saw_kit:
		_saw_kit.visible = variant == 1
		_core_box.visible = variant == 0

func hud_bars() -> Array:
	var total := cd(Tuning.core_cooldown)
	return [{"value": 1.0 - clampf(core_cd / total, 0.0, 1.0), "color": VARIANT_COLORS[variant], "segments": 0}]

func background_tick(delta: float) -> void:
	_fire_cd -= delta
	core_cd -= delta

func physics_tick(_delta: float, can_fire: bool) -> void:
	if can_fire and Input.is_action_just_pressed("fire") and _fire_cd <= 0.0:
		_fire()
	if can_fire and Input.is_action_just_pressed("alt_fire") and core_cd <= 0.0:
		if variant == 1:
			_fire_saw()
		else:
			_throw_core()

func visual_tick(delta: float) -> void:
	update_flash(delta)
	# pump: wait, slide back, slide forward
	_pump_t = minf(1.0, _pump_t + delta / maxf(cd(Tuning.shotgun_rate) * 0.8, 0.1))
	var back := 0.0
	if _pump_t > 0.25 and _pump_t < 1.0:
		var t := (_pump_t - 0.25) / 0.75
		back = sin(t * PI)
		if _pump_sound_pending and t > 0.1:
			_pump_sound_pending = false
			Sfx.play("shotgun_pump", -6.0, 0.05)
	_pump.position.z = -0.27 + back * 0.09
	var ready := core_cd <= 0.0
	_core_light.emission_energy_multiplier = 3.0 if ready else 0.4
	_core_light.emission = Color(0.3, 1.0, 0.4) if ready else Color(0.15, 0.4, 0.2)
	if variant == 1:
		_saw_disc.rotate_object_local(Vector3.UP, (30.0 if ready else 4.0) * delta)

func _fire() -> void:
	fired()
	_fire_cd = cd(Tuning.shotgun_rate)
	_pump_t = 0.0
	_pump_sound_pending = true
	kick(0.12, 14.0, -3.0)
	player.add_trauma(0.3)
	Sfx.play("shotgun", -1.0)
	fire_flash(5.0, 7.0)
	var from := eye()
	var fwd := aim()
	var cam_basis := player.camera.global_basis
	var per_enemy := {}   # enemy -> [total damage, last point, dir]
	var choke := WeaponUpgrades.lv("sg_choke") > 0
	var spread := Tuning.shotgun_spread * (0.65 if choke else 1.0)
	var pellet := Tuning.shotgun_pellet_damage * (1.15 if choke else 1.0)
	var ricochet := WeaponUpgrades.lv("sg_ricochet") > 0
	for i in Tuning.shotgun_pellets:
		var a := deg_to_rad(spread) * sqrt(randf())
		var ang := randf() * TAU
		var dir := (fwd + cam_basis.x * tan(a) * cos(ang) + cam_basis.y * tan(a) * sin(ang)).normalized()
		var res := ray(from, from + dir * 120.0)
		var end := from + dir * 120.0
		if not res.is_empty():
			end = res["position"]
			var col: Object = res["collider"]
			if col.has_meta("enemy"):
				var e: Node = col.get_meta("enemy")
				if is_instance_valid(e) and not e.dead:
					if not per_enemy.has(e):
						per_enemy[e] = [0.0, end, dir]
					per_enemy[e][0] += pellet
					per_enemy[e][1] = end
			else:
				if i % 3 == 0:
					WeaponNet.burst(end, Color(1.0, 0.8, 0.5), 3, 4.0, 0.035, 0.2, res["normal"], 40.0)
				if ricochet:
					var n: Vector3 = res["normal"]
					var d2 := dir.bounce(n).normalized()
					var p0: Vector3 = end + n * 0.05
					var r2 := ray(p0, p0 + d2 * 40.0)
					var e2p: Vector3 = r2["position"] if not r2.is_empty() else p0 + d2 * 40.0
					if not r2.is_empty() and r2["collider"].has_meta("enemy"):
						var e2: Node = r2["collider"].get_meta("enemy")
						if is_instance_valid(e2) and not e2.dead:
							if not per_enemy.has(e2):
								per_enemy[e2] = [0.0, e2p, d2]
							per_enemy[e2][0] += pellet * 0.5
					if i % 2 == 0:
						WeaponNet.tracer(p0, e2p, Color(1.0, 0.6, 0.3), 0.015, 0.06)
		if i % 2 == 0:
			WeaponNet.tracer(muzzle_pos(), end, Color(1.0, 0.75, 0.35), 0.02, 0.06)
	for e in per_enemy:
		if not is_instance_valid(e) or e.dead:
			continue
		var total: float = per_enemy[e][0]
		var d: Vector3 = per_enemy[e][2]
		e.knockback(d * (4.0 + total * 6.0) + Vector3.UP * 2.0)
		e.take_damage({"amount": total, "point": per_enemy[e][1], "dir": d, "source": "shotgun",
			"stagger": total >= 1.5, "airborne": player.is_airborne()})

func _throw_core() -> void:
	fired()
	core_cd = cd(Tuning.core_cooldown)
	kick(0.05, 6.0)
	var c: Node3D = CORE.new()
	var fwd := aim()
	c.velocity = fwd * Tuning.core_speed + Vector3.UP * 3.0 + player.velocity * 0.5
	c.position = muzzle_pos()
	scene().add_child(c)
	WeaponNet.mirror(c, "res://scripts/combat/core.gd")
	Sfx.play("core_throw", -2.0)

func _fire_saw() -> void:
	fired()
	core_cd = cd(Tuning.core_cooldown) * 0.8
	kick(0.07, 8.0, 3.0)
	player.add_trauma(0.15)
	var from := eye()
	var dir := aim()
	var res := ray(from, from + dir * 200.0)
	var target: Vector3 = res["position"] if not res.is_empty() else from + dir * 200.0
	var start := muzzle_pos() + Vector3.DOWN * 0.05
	if from.distance_to(target) < 2.0:
		start = from + dir * 0.3
	var s: Node3D = SAW.new()
	s.velocity = (target - start).normalized() * SAW.SPEED
	s.damage_mult = 1.0 + 0.3 * WeaponUpgrades.lv("sg_bigcore")
	s.position = start
	scene().add_child(s)
	WeaponNet.mirror(s, "res://scripts/weapons/sawblade.gd")
	Sfx.play("sawblade_fire" if Sfx.has_sound("sawblade_fire") else "core_throw", -2.0)
