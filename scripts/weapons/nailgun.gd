extends WeaponBase
## Nailgun: hold LMB for a stream of nails (barrels spin up). Variants (press 3 again):
##   MAGNET   : RMB throws a magnet (max 3) that bends nearby nails into an orbit around it
##   OVERHEAT (card) : firing builds heat; RMB vents it as a blazing burst of burning nails

const NAIL := preload("res://scripts/weapons/nail.gd")
const MAGNET := preload("res://scripts/weapons/magnet.gd")
const FIRE_INTERVAL := 0.055
const SPREAD_DEG := 2.2
const DAMAGE := 0.14
const MAGNET_MAX := 3
const MAGNET_REGEN := 4.0     # seconds per magnet charge

var magnets := 3.0
var _fire_cd := 0.0
var _spin := 0.0          # 0..1 barrel spin-up
var _spin_angle := 0.0
var _barrels: Node3D
var _coil_mats: Array[StandardMaterial3D] = []
var _thrown: Array = []
var _barrel_index := 0
var heat := 0.0            # OVERHEAT: 0..1
var vent_time := 0.0       # OVERHEAT: seconds of burst left
var _heat_kit: Node3D
var _heat_mats: Array[StandardMaterial3D] = []
var _magnet_kit: Node3D
const VARIANT_NAMES := ["MAGNET", "OVERHEAT"]
const VARIANT_COLORS := [Color(0.3, 0.7, 1.0), Color(1.0, 0.4, 0.1)]
const HEAT_PER_SEC := 0.3
const MIN_VENT := 0.25

func _init() -> void:
	id = "nailgun"
	display_name = "NAILGUN"
	rest = Vector3(0.25, -0.24, -0.5)
	flash_color = Color(1.0, 0.6, 0.25)
	variant_names = VARIANT_NAMES
	variant_colors = VARIANT_COLORS

func build() -> void:
	var gm := VM.gunmetal()
	var st := VM.steel()
	var dk := VM.dark()
	var paint := VM.paint(Color(0.18, 0.32, 0.55))
	# main housing
	VM.box(self, Vector3(0.085, 0.1, 0.26), paint, Vector3(0, 0.03, -0.06))
	VM.box(self, Vector3(0.09, 0.03, 0.22), gm, Vector3(0, 0.09, -0.06))           # top plate
	VM.box(self, Vector3(0.02, 0.02, 0.2), dk, Vector3(0, 0.112, -0.06))           # rail
	for i in 4:
		VM.box(self, Vector3(0.026, 0.008, 0.012), gm, Vector3(0, 0.124, -0.13 + i * 0.045))
	VM.box(self, Vector3(0.092, 0.05, 0.08), dk, Vector3(0, 0.02, 0.08))           # rear block
	# side drum magazine
	var drum := VM.cylx(self, 0.055, 0.05, gm, Vector3(-0.07, 0.03, -0.03), 22)
	drum.name = "Drum"
	VM.cylx(self, 0.058, 0.012, VM.glow(Color(0.3, 0.7, 1.0), 2.0), Vector3(-0.07, 0.03, -0.03), 22)
	VM.cylx(self, 0.02, 0.06, st, Vector3(-0.07, 0.03, -0.03), 10)
	# barrel cluster (spins)
	_barrels = Node3D.new()
	_barrels.position = Vector3(0, 0.035, -0.26)
	add_child(_barrels)
	for i in 6:
		var a := i * TAU / 6.0
		VM.cylz(_barrels, 0.009, 0.2, st, Vector3(cos(a), sin(a), 0) * 0.028 + Vector3(0, 0, -0.07), -1.0, 8)
	VM.cylz(_barrels, 0.012, 0.22, dk, Vector3(0, 0, -0.07), -1.0, 8)
	VM.ringz(_barrels, 0.03, 0.045, gm, Vector3(0, 0, -0.165))
	VM.ringz(_barrels, 0.03, 0.045, gm, Vector3(0, 0, 0.0))
	# coils around barrel base (glow with spin)
	for i in 3:
		var m := VM.glow(Color(0.3, 0.7, 1.0), 0.5)
		_coil_mats.append(m)
		VM.ringz(self, 0.044, 0.054, m, Vector3(0, 0.035, -0.2 + i * 0.03))
	# magnet launcher under barrel
	_magnet_kit = Node3D.new()
	add_child(_magnet_kit)
	VM.box(_magnet_kit, Vector3(0.05, 0.04, 0.12), dk, Vector3(0, -0.035, -0.2))
	VM.cylz(_magnet_kit, 0.016, 0.03, VM.glow(Color(1.0, 0.25, 0.2), 2.5), Vector3(0, -0.035, -0.265), -1.0, 10)
	# overheat kit: radiator fins on both sides + vent nozzle
	_heat_kit = Node3D.new()
	add_child(_heat_kit)
	for side in [-1, 1]:
		for i in 5:
			var hm := VM.glow(Color(1.0, 0.35, 0.05), 0.2)
			_heat_mats.append(hm)
			VM.box(_heat_kit, Vector3(0.012, 0.07, 0.022), hm, Vector3(side * 0.052, 0.035, -0.15 + i * 0.03))
	VM.cylz(_heat_kit, 0.02, 0.06, VM.dark(), Vector3(0, -0.03, -0.22), -1.0, 10)
	VM.ringz(_heat_kit, 0.02, 0.028, VM.glow(Color(1.0, 0.4, 0.1), 1.5), Vector3(0, -0.03, -0.25))
	# grip + guard
	VM.box(self, Vector3(0.045, 0.12, 0.055), VM.rubber(), Vector3(0, -0.07, 0.07), Vector3(18, 0, 0))
	var guard := VM.ringz(self, 0.024, 0.03, gm, Vector3(0, -0.035, 0.0))
	guard.rotation_degrees = Vector3(0, 90, 0)
	VM.box(self, Vector3(0.008, 0.03, 0.01), st, Vector3(0, -0.03, 0.0), Vector3(-15, 0, 0))
	# exhaust vents
	for i in 3:
		VM.box(self, Vector3(0.088, 0.006, 0.03), dk, Vector3(0, 0.0 + i * 0.022, 0.03))
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.035, -0.45)
	add_child(muzzle)
	flash = VM.muzzle_flash(muzzle, Vector3.ZERO, flash_color, 0.07)
	on_variant_changed()

func on_variant_changed() -> void:
	if _heat_kit:
		_heat_kit.visible = variant == 1
		_magnet_kit.visible = variant == 0
	var c: Color = VARIANT_COLORS[variant]
	for m in _coil_mats:
		m.albedo_color = c
		m.emission = c

func magnet_max() -> int:
	return MAGNET_MAX + WeaponUpgrades.lv("ng_magnets")

func hud_bars() -> Array:
	if variant == 1:
		return [{"value": heat if vent_time <= 0.0 else vent_time / 2.0, "color": VARIANT_COLORS[1], "segments": 0}]
	return [{"value": magnets / magnet_max(), "color": Color(1.0, 0.3, 0.25), "segments": magnet_max()}]

func background_tick(delta: float) -> void:
	_fire_cd -= delta
	magnets = minf(magnet_max(), magnets + delta / MAGNET_REGEN)
	if vent_time > 0.0:
		vent_time -= delta
	elif not (visible and Input.is_action_pressed("fire")):
		heat = maxf(0.0, heat - 0.08 * delta)
	_thrown = _thrown.filter(func(m): return is_instance_valid(m))

func on_unequip() -> void:
	_spin = 0.0

func physics_tick(delta: float, can_fire: bool) -> void:
	var holding := can_fire and Input.is_action_pressed("fire")
	_spin = clampf(_spin + (delta * 4.0 if holding else -delta * 2.0), 0.0, 1.0)
	var venting := variant == 1 and vent_time > 0.0
	if venting:
		_spin = 1.0
	if (holding or venting) and _fire_cd <= 0.0:
		# spin-up: starts at half rate; venting fires 3x faster burning nails
		var interval := cd(FIRE_INTERVAL) * lerpf(2.0, 1.0, _spin)
		if venting:
			interval /= 3.0
		_fire_cd = interval
		_fire_nail(venting)
		if variant == 1 and not venting:
			heat = minf(1.0, heat + HEAT_PER_SEC * interval)
	if can_fire and Input.is_action_just_pressed("alt_fire"):
		if variant == 0 and magnets >= 1.0:
			_throw_magnet()
		elif variant == 1 and vent_time <= 0.0:
			if heat >= MIN_VENT:
				vent_time = 0.4 + heat * 1.6
				heat = 0.0
				kick(0.05, 6.0)
				Sfx.play("nail_overheat" if Sfx.has_sound("nail_overheat") else "nailgun_alt", 0.0)
				Events.style_event.emit("MELTDOWN", 0.0)
			else:
				Events.hud_message.emit("NOT ENOUGH HEAT", 0.8)

func visual_tick(delta: float) -> void:
	update_flash(delta)
	_spin_angle += _spin * 40.0 * delta
	_barrels.rotation.z = _spin_angle
	for m in _coil_mats:
		m.emission_energy_multiplier = 0.4 + _spin * 4.0
	if variant == 1:
		var h := 1.0 if vent_time > 0.0 else heat
		for m in _heat_mats:
			m.emission_energy_multiplier = 0.1 + h * 5.0 + (sin(Time.get_ticks_msec() * 0.03) * 1.5 if vent_time > 0.0 else 0.0)

func _fire_nail(burning := false) -> void:
	fired()
	kick(0.012, 1.2, randf_range(-0.6, 0.6))
	player.add_trauma(0.03)
	Sfx.play("nailgun_fire", -8.0, 0.12)
	fire_flash(1.5, 3.0)
	var from := eye()
	var fwd := aim()
	var b := player.camera.global_basis
	var a := deg_to_rad(SPREAD_DEG) * sqrt(randf())
	var ang := randf() * TAU
	var dir := (fwd + b.x * tan(a) * cos(ang) + b.y * tan(a) * sin(ang)).normalized()
	# aim correction: travel from the muzzle toward where the crosshair ray lands
	var res := ray(from, from + dir * 200.0)
	var target: Vector3 = res["position"] if not res.is_empty() else from + dir * 200.0
	var start := muzzle_pos()
	if from.distance_to(target) < 2.0:
		start = from
	var n: Node3D = NAIL.new()
	n.velocity = (target - start).normalized() * NAIL.SPEED
	n.damage = DAMAGE * (1.0 + 0.25 * WeaponUpgrades.lv("ng_hollow")) * (1.6 if burning else 1.0)
	n.burning = burning
	n.position = start
	scene().add_child(n)
	WeaponNet.mirror(n, "res://scripts/weapons/nail.gd", {"burning": burning})
	_barrel_index += 1

func _throw_magnet() -> void:
	fired()
	magnets -= 1.0
	if _thrown.size() >= magnet_max():
		var old = _thrown.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var m: Node3D = MAGNET.new()
	var fwd := aim()
	m.velocity = fwd * 24.0 + Vector3.UP * 3.0 + player.velocity * 0.5
	m.position = eye() + fwd * 0.6
	m.life *= 1.0 + 0.5 * WeaponUpgrades.lv("ng_magnets")
	scene().add_child(m)
	WeaponNet.mirror(m, "res://scripts/weapons/magnet.gd")
	_thrown.append(m)
	kick(0.03, 4.0)
	Sfx.play("nailgun_alt", -3.0)
