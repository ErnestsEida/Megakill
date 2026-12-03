extends WeaponBase
## Revolver. Variants (press its slot key again to swap):
##   PIERCER  : RMB hold = charged piercing beam
##   MARKSMAN : RMB = toss a coin; shoot it to ricochet into enemy heads
##   SHARPSHOOTER (card) : RMB hold = charged beam that bounces off walls (3x) and bends toward heads

const COIN := preload("res://scripts/combat/coin.gd")
const VARIANT_NAMES := ["PIERCER", "MARKSMAN", "SHARPSHOOTER"]
const VARIANT_COLORS := [Color(0.3, 0.9, 1.0), Color(1.0, 0.8, 0.25), Color(1.0, 0.3, 0.45)]
const SHARP_DAMAGE := 2.5
const SHARP_BOUNCES := 3

var coins := 4.0
var charge := 0.0
var charging := false

var _fire_cd := 0.0
var _charge_cd := 0.0
var _charge_ready_played := false

var _cyl: Node3D
var _cyl_target := 0.0
var _hammer: Node3D
var _hammer_t := 1.0
var _accent_mats: Array[StandardMaterial3D] = []
var _charge_glow: MeshInstance3D
var _glow_mat: StandardMaterial3D
var _sharp_kit: Node3D
var _coin_kit: Node3D

func _init() -> void:
	id = "revolver"
	display_name = "REVOLVER"
	rest = Vector3(0.24, -0.22, -0.5)
	flash_color = Color(1.0, 0.8, 0.45)
	variant_names = VARIANT_NAMES
	variant_colors = VARIANT_COLORS
	base_variants = 2

func build() -> void:
	coins = Tuning.coin_max
	var gm := VM.gunmetal()
	var st := VM.steel()
	var dk := VM.dark()
	# barrel assembly
	VM.cylz(self, 0.021, 0.27, st, Vector3(0, 0.045, -0.2))
	VM.box(self, Vector3(0.03, 0.022, 0.27), gm, Vector3(0, 0.066, -0.2))                # top rib
	VM.box(self, Vector3(0.036, 0.03, 0.2), gm, Vector3(0, 0.02, -0.17))                 # ejector housing
	VM.cylz(self, 0.009, 0.2, st, Vector3(0, 0.012, -0.18))                              # ejector rod
	VM.ringz(self, 0.019, 0.028, dk, Vector3(0, 0.045, -0.335))                          # muzzle crown
	VM.prism(self, Vector3(0.008, 0.022, 0.03), dk, Vector3(0, 0.086, -0.31))            # front sight
	# frame
	VM.box(self, Vector3(0.05, 0.085, 0.13), gm, Vector3(0, 0.03, -0.01))
	VM.box(self, Vector3(0.042, 0.02, 0.15), gm, Vector3(0, 0.083, 0.0))                 # top strap
	VM.box(self, Vector3(0.04, 0.012, 0.02), dk, Vector3(0, 0.096, 0.065))               # rear notch
	VM.box(self, Vector3(0.052, 0.03, 0.06), gm, Vector3(0, -0.02, 0.07))                # grip frame
	# cylinder (spins)
	_cyl = Node3D.new()
	_cyl.position = Vector3(0, 0.038, -0.01)
	add_child(_cyl)
	VM.cylz(_cyl, 0.044, 0.085, st, Vector3.ZERO, -1.0, 24)
	for i in 6:
		var a := i * TAU / 6.0
		var off := Vector3(cos(a), sin(a), 0) * 0.044
		VM.box(_cyl, Vector3(0.012, 0.012, 0.07), dk, off, Vector3(0, 0, rad_to_deg(a)))   # flutes
		var am := VM.glow(VARIANT_COLORS[0], 1.2)
		_accent_mats.append(am)
		VM.cylz(_cyl, 0.008, 0.004, am, Vector3(cos(a + 0.52), sin(a + 0.52), 0) * 0.027 + Vector3(0, 0, -0.044), -1.0, 8)
	VM.cylz(_cyl, 0.012, 0.1, dk, Vector3.ZERO, -1.0, 10)                                  # axle
	# hammer (pivots back)
	_hammer = Node3D.new()
	_hammer.position = Vector3(0, 0.075, 0.06)
	add_child(_hammer)
	VM.box(_hammer, Vector3(0.014, 0.045, 0.018), dk, Vector3(0, 0.018, 0.0))
	VM.box(_hammer, Vector3(0.02, 0.01, 0.026), st, Vector3(0, 0.04, 0.008))
	# trigger + guard
	var guard := VM.ringz(self, 0.024, 0.03, gm, Vector3(0, -0.035, 0.02))
	guard.rotation_degrees = Vector3(0, 90, 0)
	VM.box(self, Vector3(0.008, 0.03, 0.01), st, Vector3(0, -0.03, 0.02), Vector3(-15, 0, 0))
	# grip
	var grip := Node3D.new()
	grip.position = Vector3(0, -0.075, 0.095)
	grip.rotation_degrees = Vector3(18, 0, 0)
	add_child(grip)
	VM.box(grip, Vector3(0.044, 0.12, 0.05), VM.wood(), Vector3.ZERO)
	VM.box(grip, Vector3(0.048, 0.08, 0.035), VM.matte(Color(0.3, 0.15, 0.07), 0.5), Vector3(0, 0.0, 0.0))
	VM.box(grip, Vector3(0.046, 0.016, 0.054), st, Vector3(0, -0.066, 0.0))               # butt cap
	VM.cylx(grip, 0.006, 0.05, st, Vector3(0, 0.02, 0.0))                                  # grip screw
	# accent strip along barrel (variant colour)
	var strip := VM.glow(VARIANT_COLORS[0], 1.5)
	_accent_mats.append(strip)
	VM.box(self, Vector3(0.052, 0.006, 0.12), strip, Vector3(0, 0.0, -0.13))
	# sharpshooter: prism scope + barrel shroud (only visible for that variant)
	_sharp_kit = Node3D.new()
	add_child(_sharp_kit)
	var sk := VM.glow(VARIANT_COLORS[2], 2.0)
	VM.box(_sharp_kit, Vector3(0.034, 0.03, 0.09), VM.dark(), Vector3(0, 0.108, -0.02))
	VM.cylz(_sharp_kit, 0.013, 0.1, sk, Vector3(0, 0.108, -0.02), -1.0, 10)
	VM.ringz(_sharp_kit, 0.026, 0.034, VM.dark(), Vector3(0, 0.045, -0.29))
	VM.box(_sharp_kit, Vector3(0.006, 0.05, 0.16), sk, Vector3(0.024, 0.045, -0.22))
	VM.box(_sharp_kit, Vector3(0.006, 0.05, 0.16), sk, Vector3(-0.024, 0.045, -0.22))
	# marksman: coin pouch on the side
	_coin_kit = Node3D.new()
	add_child(_coin_kit)
	for i in 3:
		VM.cylx(_coin_kit, 0.016, 0.006, VM.brass(), Vector3(-0.032 - i * 0.007, -0.0, 0.02))
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.045, -0.345)
	add_child(muzzle)
	# piercer charge glow
	_glow_mat = VM.flash_mat(Color(0.3, 0.9, 1.0, 0.0))
	_charge_glow = VM.sphere(muzzle, 0.03, _glow_mat)
	_set_variant_colors()

func _set_variant_colors() -> void:
	var c: Color = VARIANT_COLORS[variant]
	for m in _accent_mats:
		m.albedo_color = c
		m.emission = c
	if _glow_mat:
		_glow_mat.albedo_color = Color(c.r, c.g, c.b, _glow_mat.albedo_color.a)
		_glow_mat.emission = c
	if _sharp_kit:
		_sharp_kit.visible = variant == 2
		_coin_kit.visible = variant == 1

## Legacy: cycle to the next unlocked variant.
func swap_variant() -> void:
	cycle_variant()

func on_variant_changed() -> void:
	charging = false
	charge = 0.0
	_set_variant_colors()
	_cyl_target += TAU / 3.0
	Sfx.play("revolver_spin", -6.0, 0.05)

func hud_bars() -> Array:
	if variant == 1:
		return [{"value": coins / Tuning.coin_max, "color": VARIANT_COLORS[1], "segments": int(Tuning.coin_max)}]
	var v := charge if charging else (1.0 if _charge_cd <= 0.0 else 1.0 - clampf(_charge_cd / cd(Tuning.charge_cooldown), 0.0, 1.0))
	return [{"value": v, "color": VARIANT_COLORS[variant], "segments": 0}]

func on_unequip() -> void:
	charging = false
	charge = 0.0

func background_tick(delta: float) -> void:
	_fire_cd -= delta
	_charge_cd -= delta
	coins = minf(Tuning.coin_max, coins + Tuning.coin_regen * delta)

func physics_tick(delta: float, can_fire: bool) -> void:
	if can_fire and Input.is_action_just_pressed("fire") and _fire_cd <= 0.0 and not charging:
		_fire()
	if variant == 1:
		if Input.is_action_just_pressed("alt_fire") and coins >= 1.0:
			_toss_coin()
	else:
		_update_piercer(delta)

func _update_piercer(delta: float) -> void:
	if Input.is_action_just_pressed("alt_fire") and _charge_cd <= 0.0:
		charging = true
		charge = 0.0
		_charge_ready_played = false
	if charging:
		var ct := Tuning.charge_time * (0.8 if variant == 2 else 1.0)
		charge = minf(1.0, charge + delta / maxf(ct, 0.01))
		if charge >= 1.0 and not _charge_ready_played:
			_charge_ready_played = true
			Sfx.play("charge_ready", -6.0, 0.0)
		if not Input.is_action_pressed("alt_fire"):
			if charge >= 1.0:
				if variant == 2:
					_fire_sharpshooter()
				else:
					_fire_charged()
			charging = false
			charge = 0.0

func visual_tick(delta: float) -> void:
	update_flash(delta)
	_cyl.rotation.z = lerp_angle(_cyl.rotation.z, _cyl_target, 1.0 - exp(-25.0 * delta))
	_hammer_t = minf(1.0, _hammer_t + delta / 0.25)
	_hammer.rotation.x = deg_to_rad(-35.0) * (1.0 - _hammer_t)
	_glow_mat.albedo_color.a = charge * 0.9
	_charge_glow.scale = Vector3.ONE * (0.4 + charge * 1.6)
	if charging:
		_cyl_target += delta * charge * 12.0

func _on_shot_anim() -> void:
	_cyl_target += TAU / 6.0
	_hammer_t = 0.0

func _fire() -> void:
	_fire_cd = cd(Tuning.revolver_rate) / (1.0 + 0.2 * WeaponUpgrades.lv("rev_quickdraw"))
	fired()
	kick(0.06, 9.0, 2.0)
	_on_shot_anim()
	player.add_trauma(0.12)
	Sfx.play("shoot", -3.0)
	fire_flash()
	var from := eye()
	var dir := aim()
	var to := from + dir * 300.0
	var res := ray(from, to)
	var hit_dist := from.distance_to(res["position"]) if not res.is_empty() else 300.0
	var assist := shot_assist(from, dir, hit_dist)
	if not assist.is_empty():
		var end := from + dir * float(assist[1])
		WeaponNet.tracer(muzzle_pos(), end, Color(1.0, 0.85, 0.4), 0.035, 0.08)
		trigger_prop(assist[0], Tuning.revolver_damage)
		return
	var end := to
	if not res.is_empty():
		end = res["position"]
		apply_hit(res, dir, Tuning.revolver_damage, "revolver")
	WeaponNet.tracer(muzzle_pos(), end, Color(1.0, 0.85, 0.4), 0.035, 0.08)

func _fire_charged() -> void:
	fired()
	_charge_cd = cd(Tuning.charge_cooldown)
	_fire_cd = cd(Tuning.revolver_rate)
	kick(0.12, 18.0, 4.0)
	_on_shot_anim()
	player.add_trauma(0.4)
	Sfx.play("charge_shot")
	fire_flash(6.0, 8.0)
	var from := eye()
	var dir := aim()
	var to := from + dir * 300.0
	var exclude: Array[RID] = []
	var hit_enemies := {}
	var end := to
	for i in 16:
		var res := ray(from, to, exclude)
		if res.is_empty():
			break
		var col: Object = res["collider"]
		if col.has_meta("enemy"):
			var e: Node = col.get_meta("enemy")
			exclude.append(res["rid"])
			if not hit_enemies.has(e):
				hit_enemies[e] = true
				apply_hit(res, dir, Tuning.charge_damage, "piercer")
			continue
		end = res["position"]
		apply_hit(res, dir, 0.0, "piercer")
		break
	# the beam detonates every core / rocket it passes through
	for n in props_along(from, dir, from.distance_to(end), ["core", "rocket"]):
		trigger_prop(n, Tuning.charge_damage)
	if hit_enemies.size() >= 2:
		Events.style_event.emit("SKEWER x%d" % hit_enemies.size(), 80.0 * hit_enemies.size())
	WeaponNet.tracer(muzzle_pos(), end, Color(0.3, 0.9, 1.0), 0.14, 0.25)

func _toss_coin() -> void:
	coins -= 1.0
	var c: Node3D = COIN.new()
	var fwd := aim()
	c.velocity = fwd * Tuning.coin_toss_speed + Vector3.UP * Tuning.coin_toss_up + player.velocity * 0.6
	c.position = eye() + fwd * 0.6 + Vector3.DOWN * 0.2
	scene().add_child(c)
	WeaponNet.mirror(c, "res://scripts/combat/coin.gd")
	fired()
	mgr.punch_anim(0.3)
	Sfx.play("coin_toss", -4.0)

## SHARPSHOOTER: a beam that pierces enemies and bounces off walls, bending toward the
## nearest visible head after each bounce (Ultrakill-style bank shots).
func _fire_sharpshooter() -> void:
	fired()
	_charge_cd = cd(Tuning.charge_cooldown) * 0.8
	_fire_cd = cd(Tuning.revolver_rate)
	kick(0.1, 16.0, -4.0)
	_on_shot_anim()
	player.add_trauma(0.35)
	Sfx.play("sharpshooter_fire" if Sfx.has_sound("sharpshooter_fire") else "charge_shot", 0.0)
	fire_flash(6.0, 8.0)
	var bonus := WeaponUpgrades.lv("rev_bankshot")
	var bounces := SHARP_BOUNCES + 2 * bonus
	var dmg := SHARP_DAMAGE * (1.0 + 0.25 * bonus)
	var from := eye()
	var dir := aim()
	var draw_from := muzzle_pos()
	var hit_enemies := {}
	var banked := 0
	for seg in bounces + 1:
		var to := from + dir * 250.0
		var exclude: Array[RID] = []
		var end := to
		var wall := {}
		for i in 16:
			var res := ray(from, to, exclude)
			if res.is_empty():
				break
			var col: Object = res["collider"]
			if col.has_meta("enemy"):
				exclude.append(res["rid"])
				var e: Node = col.get_meta("enemy")
				if not hit_enemies.has(e):
					hit_enemies[e] = true
					apply_hit(res, dir, dmg * (1.0 + 0.5 * seg), "sharpshooter", true)
					if seg > 0:
						banked += 1
				continue
			end = res["position"]
			wall = res
			break
		for n in props_along(from, dir, from.distance_to(end), ["core", "rocket", "coin"]):
			trigger_prop(n, dmg)
		var c: Color = VARIANT_COLORS[2].lerp(Color(1, 0.9, 0.9), float(seg) / maxf(bounces, 1))
		WeaponNet.tracer(draw_from, end, c, 0.07 if seg == 0 else 0.05, 0.3)
		if wall.is_empty() or seg == bounces:
			break
		var n: Vector3 = wall["normal"]
		WeaponNet.burst(end, VARIANT_COLORS[2], 8, 6.0, 0.05, 0.25, n, 50.0)
		if Sfx.has_sound("ricochet"):
			Sfx.play_at("ricochet", end, -4.0)
		dir = dir.bounce(n).normalized()
		# bend toward the closest visible head within ~35 degrees
		var best_dot := cos(deg_to_rad(35.0))
		for e in get_tree().get_nodes_in_group("enemy"):
			if not is_instance_valid(e) or e.dead or hit_enemies.has(e):
				continue
			var hp_pos: Vector3 = e.head_position()
			var to_e := (hp_pos - end).normalized()
			var dd := to_e.dot(dir)
			if dd > best_dot and _clear(end + n * 0.05, hp_pos):
				best_dot = dd
				dir = to_e
		from = end + n * 0.05
		draw_from = from
	if banked > 0:
		Events.style_event.emit("BANKSHOT" + (" x%d" % banked if banked > 1 else ""), 90.0 + 50.0 * banked)
	if hit_enemies.size() >= 3:
		Events.style_event.emit("SKEWER x%d" % hit_enemies.size(), 70.0 * hit_enemies.size())

func _clear(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, Mk.LAYER_WORLD)
	return player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
