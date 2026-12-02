extends WeaponBase
## Railcannon: one huge instant beam that pierces every enemy in a line. Long recharge.
## Big recoil pushes the player back (stronger in the air). Variants (press 4 again):
##   STANDARD : pure piercing beam
##   TESLA (card) : the beam arcs lightning from every enemy it hits to enemies nearby (chains)
## The beam detonates every core / rocket / coin it passes through.

const DAMAGE := 6.0
const RECHARGE := 4.0
const PLAYER_PUSH := 9.0

var recharge := 0.0          # seconds left
var _coil_mats: Array[StandardMaterial3D] = []
var _core_mat: StandardMaterial3D
var _meter: MeshInstance3D
var _ready_played := true
var _hum := 0.0
var _tesla_kit: Node3D
const VARIANT_NAMES := ["STANDARD", "TESLA"]
const VARIANT_COLORS := [Color(0.4, 1.0, 0.9), Color(0.6, 0.5, 1.0)]
const ARC_RANGE := 9.0
const ARC_DAMAGE := 2.5
const ARC_MAX := 6

func _init() -> void:
	id = "railcannon"
	display_name = "RAILCANNON"
	rest = Vector3(0.25, -0.26, -0.5)
	flash_color = Color(0.4, 1.0, 0.9)
	variant_names = VARIANT_NAMES
	variant_colors = VARIANT_COLORS

func build() -> void:
	var gm := VM.gunmetal()
	var st := VM.steel()
	var dk := VM.dark()
	var white := VM.paint(Color(0.82, 0.83, 0.85))
	# body
	VM.box(self, Vector3(0.08, 0.09, 0.34), white, Vector3(0, 0.03, -0.08))
	VM.box(self, Vector3(0.084, 0.025, 0.3), dk, Vector3(0, -0.02, -0.08))
	VM.box(self, Vector3(0.05, 0.03, 0.12), gm, Vector3(0, 0.09, 0.0))             # top housing
	VM.box(self, Vector3(0.03, 0.022, 0.06), VM.glow(Color(0.4, 1.0, 0.9), 2.0), Vector3(0, 0.1, -0.06))  # sight lens
	# rails (prongs) with a gap
	VM.box(self, Vector3(0.05, 0.022, 0.38), st, Vector3(0, 0.085, -0.38))
	VM.box(self, Vector3(0.05, 0.022, 0.38), st, Vector3(0, -0.02, -0.38))
	VM.box(self, Vector3(0.012, 0.13, 0.04), gm, Vector3(0.028, 0.032, -0.56))
	VM.box(self, Vector3(0.012, 0.13, 0.04), gm, Vector3(-0.028, 0.032, -0.56))
	# coils along the rails
	for i in 5:
		var m := VM.glow(Color(0.4, 1.0, 0.9), 2.0)
		_coil_mats.append(m)
		VM.ringz(self, 0.05, 0.064, m, Vector3(0, 0.032, -0.25 - i * 0.065))
		VM.box(self, Vector3(0.016, 0.12, 0.016), gm, Vector3(0, 0.032, -0.25 - i * 0.065))
	# energy core (glass tube) at the back
	_core_mat = VM.glow(Color(0.4, 1.0, 0.9), 1.5)
	VM.cylx(self, 0.022, 0.07, _core_mat, Vector3(0, 0.035, 0.11), 16)
	VM.cylx(self, 0.028, 0.01, dk, Vector3(0.04, 0.035, 0.11), 16)
	VM.cylx(self, 0.028, 0.01, dk, Vector3(-0.04, 0.035, 0.11), 16)
	VM.box(self, Vector3(0.012, 0.05, 0.08), gm, Vector3(0.0, 0.035, 0.11))
	# side charge meter
	var meter_bg := VM.box(self, Vector3(0.004, 0.02, 0.2), dk, Vector3(0.042, 0.04, -0.08))
	meter_bg.name = "MeterBg"
	_meter = VM.box(self, Vector3(0.006, 0.014, 0.19), VM.glow(Color(0.4, 1.0, 0.9), 3.0), Vector3(0.043, 0.04, -0.08))
	# vents
	for i in 4:
		VM.box(self, Vector3(0.086, 0.008, 0.02), dk, Vector3(0, 0.0, 0.02 + i * 0.03))
	# grip + stock
	VM.box(self, Vector3(0.045, 0.12, 0.055), VM.rubber(), Vector3(0, -0.08, 0.06), Vector3(18, 0, 0))
	var guard := VM.ringz(self, 0.024, 0.03, gm, Vector3(0, -0.04, -0.01))
	guard.rotation_degrees = Vector3(0, 90, 0)
	VM.box(self, Vector3(0.04, 0.05, 0.16), white, Vector3(0, 0.0, 0.25))
	VM.box(self, Vector3(0.05, 0.11, 0.03), VM.rubber(), Vector3(0, -0.01, 0.34))
	muzzle = Node3D.new()
	muzzle.position = Vector3(0, 0.032, -0.6)
	add_child(muzzle)
	flash = VM.muzzle_flash(muzzle, Vector3.ZERO, flash_color, 0.18)
	# tesla kit: two prongs + coil spheres
	_tesla_kit = Node3D.new()
	add_child(_tesla_kit)
	var tm := VM.glow(VARIANT_COLORS[1], 2.5)
	for side in [-1, 1]:
		VM.box(_tesla_kit, Vector3(0.012, 0.012, 0.16), VM.steel(), Vector3(side * 0.04, 0.03, -0.55))
		VM.sphere(_tesla_kit, 0.018, tm, Vector3(side * 0.04, 0.03, -0.63))
	VM.sphere(_tesla_kit, 0.035, tm, Vector3(0, 0.1, -0.05))
	on_variant_changed()

func on_variant_changed() -> void:
	if _tesla_kit:
		_tesla_kit.visible = variant == 1
	var c: Color = VARIANT_COLORS[variant]
	flash_color = c
	for m in _coil_mats:
		m.albedo_color = c
		m.emission = c
	if _core_mat:
		_core_mat.albedo_color = c
		_core_mat.emission = c

func recharge_time() -> float:
	return cd(RECHARGE) / (1.0 + 0.25 * WeaponUpgrades.lv("rc_capacitor"))

func label() -> String:
	return super.label() + ("  (READY)" if recharge <= 0.0 else "")

func hud_bars() -> Array:
	return [{"value": 1.0 - clampf(recharge / recharge_time(), 0.0, 1.0), "color": VARIANT_COLORS[variant], "segments": 0}]

func background_tick(delta: float) -> void:
	recharge = maxf(0.0, recharge - delta)

func physics_tick(_delta: float, can_fire: bool) -> void:
	if recharge <= 0.0 and not _ready_played:
		_ready_played = true
		Sfx.play("rail_charge", -4.0, 0.0)
	if can_fire and Input.is_action_just_pressed("fire") and recharge <= 0.0:
		_fire()

func visual_tick(delta: float) -> void:
	update_flash(delta)
	var ratio := 1.0 - clampf(recharge / recharge_time(), 0.0, 1.0)
	_hum += delta
	var ready := recharge <= 0.0
	for i in _coil_mats.size():
		var lit := ratio * _coil_mats.size() > i
		var e := 0.15
		if ready:
			e = 2.5 + sin(_hum * 6.0 + i) * 0.8
		elif lit:
			e = 1.2
		_coil_mats[i].emission_energy_multiplier = e
	_core_mat.emission_energy_multiplier = 0.3 + ratio * 1.5
	_meter.scale = Vector3(1, 1, maxf(ratio, 0.01))
	_meter.position.z = -0.08 + 0.095 * (1.0 - ratio)

func _fire() -> void:
	fired()
	recharge = recharge_time()
	_ready_played = false
	kick(0.2, 22.0, 5.0)
	player.add_trauma(0.9)
	Game.hitstop(0.05)
	Sfx.play("rail_fire", 2.0, 0.0)
	fire_flash(10.0, 12.0)
	var from := eye()
	var dir := aim()
	var to := from + dir * 400.0
	var exclude: Array[RID] = []
	var hit := {}
	var end := to
	for i in 32:
		var res := ray(from, to, exclude)
		if res.is_empty():
			break
		var col: Object = res["collider"]
		if col.has_meta("enemy"):
			exclude.append(res["rid"])
			var e: Node = col.get_meta("enemy")
			if not hit.has(e) and is_instance_valid(e) and not e.dead:
				hit[e] = true
				e.knockback(dir * 18.0 + Vector3.UP * 4.0)
				e.take_damage({"amount": DAMAGE, "point": res["position"], "dir": dir, "head": col.get_meta("head", false),
					"source": "rail", "stagger": true, "airborne": player.is_airborne()})
			continue
		end = res["position"]
		Mk.burst(scene(), end, Color(0.4, 1.0, 0.9), 24, 10.0, 0.08, 0.5, res["normal"], 70.0)
		Mk.flash_light(scene(), end, Color(0.4, 1.0, 0.9), 6.0, 8.0, 0.3)
		break
	# props along the beam: every one of them goes off
	for n in props_along(from, dir, from.distance_to(end), ["core", "rocket", "coin"]):
		trigger_prop(n, DAMAGE)
	if variant == 1:
		_tesla_arcs(hit.keys())
	if WeaponUpgrades.lv("rc_shrapnel") > 0 and end != to:
		Explosion.explode(end, 4.0, 2.5, 0.0, 10.0, "rail", VARIANT_COLORS[variant])
	if hit.size() >= 3:
		Events.style_event.emit("RAILROADED x%d" % hit.size(), 100.0 * hit.size())
	elif hit.size() == 2:
		Events.style_event.emit("SKEWER x2", 160.0)
	# beam visuals: thick core + wide fading halo + spiral
	var m := muzzle_pos()
	var bc: Color = VARIANT_COLORS[variant]
	Mk.tracer(scene(), m, end, bc.lerp(Color.WHITE, 0.7), 0.09, 0.35)
	Mk.tracer(scene(), m, end, bc, 0.35, 0.5)
	var length := m.distance_to(end)
	var steps := int(clampf(length / 1.5, 4, 80))
	var b := Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT)
	var prev := m
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var ang := t * length * 1.2
		var p := m.lerp(end, t) + (b.x * cos(ang) + b.y * sin(ang)) * 0.22
		Mk.tracer(scene(), prev, p, Color(0.5, 1.0, 1.0), 0.03, 0.4)
		prev = p
	# recoil push
	var push := PLAYER_PUSH * (1.6 if player.is_airborne() else 1.0)
	player.add_impulse(-dir * push)

## TESLA: lightning jumps from each enemy the beam hit to nearby enemies (and onward), up to ARC_MAX.
func _tesla_arcs(sources: Array) -> void:
	var shocked := {}
	for e in sources:
		shocked[e] = true
	var frontier: Array = sources.duplicate()
	var arcs := 0
	while not frontier.is_empty() and arcs < ARC_MAX:
		var src: Node = frontier.pop_front()
		if not is_instance_valid(src):
			continue
		var sp: Vector3 = src.global_position + Vector3.UP * src.body_height * 0.6
		for e in get_tree().get_nodes_in_group("enemy"):
			if arcs >= ARC_MAX:
				break
			if not is_instance_valid(e) or e.dead or shocked.has(e):
				continue
			var ep: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.6
			if sp.distance_to(ep) > ARC_RANGE:
				continue
			shocked[e] = true
			frontier.append(e)
			arcs += 1
			_lightning(sp, ep)
			e.take_damage({"amount": ARC_DAMAGE, "point": ep, "dir": (ep - sp).normalized(),
				"source": "rail", "stagger": true, "airborne": player.is_airborne()})
	if arcs > 0:
		if Sfx.has_sound("rail_electric"):
			Sfx.play("rail_electric", 0.0)
		Events.style_event.emit("CONDUCTOR x%d" % arcs, 60.0 * arcs)

func _lightning(a: Vector3, b: Vector3) -> void:
	var prev := a
	var steps := 6
	var c: Color = VARIANT_COLORS[1]
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var p := a.lerp(b, t)
		if i < steps:
			p += Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), randf_range(-0.4, 0.4))
		Mk.tracer(scene(), prev, p, c.lerp(Color.WHITE, 0.4), 0.05, 0.3)
		prev = p
	Mk.flash_light(scene(), b, c, 3.0, 5.0, 0.2)
