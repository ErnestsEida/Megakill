extends EnemyBase
## Sentry: stationary laser turret. Rises out of the floor, tracks you, then charges (thin red sight
## line + rising whine) and fires a sweeping beam that turns toward you at a limited rate - outrun it,
## jump it or break line of sight. Armored shell (35% damage); its glowing core on top takes full damage.

const DEPLOY := 1.1
const CHARGE := 1.0
const FIRE := 1.7
const COOLDOWN_MIN := 2.2
const COOLDOWN_MAX := 3.2
const TURN_RATE := 38.0         # deg/s while firing
const TRACK_RATE := 120.0       # deg/s while idle
const BEAM_DAMAGE := 12.0       # per tick
const BEAM_TICK := 0.25
const BEAM_RANGE := 70.0
const SHELL_ARMOR := 0.35

var _aim := Vector3.FORWARD     # world aim direction of the barrel
var _cooldown := 1.0
var _tick := 0.0
var _rise := 0.0
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _spin := 0.0
var _hum_cd := 0.0

func _init() -> void:
	enemy_id = "sentry"
	max_hp = 5.0
	move_speed = 0.0
	body_height = 2.4
	head_radius = 0.3
	body_radius = 0.6
	hit_radius = 0.65
	stagger_immune = true
	body_color = Color(0.32, 0.3, 0.3)
	head_color = Color(1.0, 0.25, 0.15)

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.14, 0.14, 0.16))
	var warn := Mk.mat(Color(0.9, 0.6, 0.1))
	hm.emission = Color(1.0, 0.2, 0.1)
	rig.part("base", "", Vector3(0, 0, 0))
	rig.attach("base", Mk.cylinder(0.75, 0.25, dark, Vector3(0, 0.12, 0)))
	rig.attach("base", Mk.cylinder(0.8, 0.06, warn, Vector3(0, 0.26, 0)))
	# three braced legs
	for i in 3:
		var a := i * TAU / 3.0
		var n := "leg%d" % i
		rig.part(n, "base", Vector3(cos(a) * 0.55, 0.25, sin(a) * 0.55), Vector3(0, -rad_to_deg(a) + 90.0, 0))
		var l := Mk.box(Vector3(0.14, 0.12, 0.7), bm, Vector3(0, -0.12, -0.3))
		l.rotation_degrees.x = -18.0
		rig.attach(n, l)
		rig.attach(n, Mk.box(Vector3(0.22, 0.08, 0.22), dark, Vector3(0, -0.24, -0.62)))
	# telescoping column (rises on deploy)
	rig.part("column", "base", Vector3(0, 0.25, 0))
	rig.attach("column", Mk.cylinder(0.26, 1.1, bm, Vector3(0, 0.55, 0)))
	rig.attach("column", Mk.cylinder(0.32, 0.12, dark, Vector3(0, 0.2, 0)))
	rig.attach("column", Mk.cylinder(0.3, 0.1, warn, Vector3(0, 0.9, 0)))
	# turret head (yaw) + barrel (pitch)
	rig.part("turret", "column", Vector3(0, 1.2, 0))
	rig.attach("turret", Mk.box(Vector3(0.85, 0.45, 0.7), bm, Vector3(0, 0.15, 0)))
	rig.attach("turret", Mk.box(Vector3(0.9, 0.1, 0.75), dark, Vector3(0, -0.1, 0)))
	rig.attach("turret", Mk.box(Vector3(0.12, 0.3, 0.5), dark, Vector3(-0.48, 0.15, 0)))
	rig.attach("turret", Mk.box(Vector3(0.12, 0.3, 0.5), dark, Vector3(0.48, 0.15, 0)))
	rig.part("barrel", "turret", Vector3(0, 0.18, -0.3))
	var bar := Mk.cylinder(0.12, 0.9, dark, Vector3(0, 0, -0.45))
	bar.rotation_degrees.x = 90.0
	rig.attach("barrel", bar)
	rig.part("lens", "barrel", Vector3(0, 0, -0.92))
	var lens := Mk.cylinder(0.15, 0.08, hm)
	lens.rotation_degrees.x = 90.0
	rig.attach("lens", lens)
	# coil rings around the barrel (spin while charging)
	rig.part("coils", "barrel", Vector3(0, 0, 0))
	for i in 3:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.14
		tm.outer_radius = 0.2
		ring.mesh = tm
		ring.material_override = warn
		ring.rotation_degrees.x = 90.0
		ring.position = Vector3(0, 0, -0.25 - i * 0.2)
		rig.attach("coils", ring)
	# weak core on top (head hitbox sits here: y = body_height - head_radius = 2.1)
	rig.part("core", "turret", Vector3(0, 0.62, 0.05))
	rig.attach("core", Mk.sphere(0.27, hm))
	rig.attach("core", Mk.cylinder(0.3, 0.06, dark, Vector3(0, -0.2, 0)))
	# beam (world space)
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.albedo_color = Color(1.0, 0.15, 0.1, 0.5)
	_beam_mat.emission_enabled = true
	_beam_mat.emission = Color(1.0, 0.2, 0.1)
	_beam_mat.emission_energy_multiplier = 4.0
	_beam = MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(1, 1, 1)
	_beam.mesh = bmesh
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.top_level = true
	_beam.visible = false
	add_child(_beam)

func _ready() -> void:
	super._ready()
	_aim = -global_basis.z
	_set_state("deploy")
	_cooldown = randf_range(0.6, 1.4)
	snd("alert", 0.0)

func _should_face_player() -> bool:
	return false

func knock_scale() -> float:
	return 0.0

func _eye() -> Vector3:
	# barrel height in world space (scaled with elite size)
	return global_position + Vector3.UP * (1.63 * size_mult)

func _target_dir() -> Vector3:
	return (player.global_position + Vector3.UP * 0.9 - _eye()).normalized()

func _has_los() -> bool:
	var q := PhysicsRayQueryParameters3D.create(_eye(), player.camera.global_position, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _turn(rate_deg: float, delta: float) -> void:
	var want := _target_dir()
	var ang := _aim.angle_to(want)
	if ang < 0.0001:
		return
	var step := minf(1.0, deg_to_rad(rate_deg) * delta / ang)
	_aim = _aim.slerp(want, step).normalized()

func _ai(delta: float, _to_p: Vector3, _dist: float) -> Vector3:
	_hum_cd -= delta
	match state:
		"deploy":
			_rise = clampf(state_time / DEPLOY, 0.0, 1.0)
			if state_time >= DEPLOY:
				_set_state("track")
		"track":
			_turn(TRACK_RATE, delta)
			_cooldown -= delta
			if _hum_cd <= 0.0:
				_hum_cd = randf_range(2.5, 4.0)
				snd("idle", -10.0)
			if _cooldown <= 0.0 and _has_los():
				_set_state("charge_windup")
				if Sfx.has_sound("laser_charge"):
					EnemyNet.sound_at("laser_charge", _eye(), 0.0)
				else:
					snd("windup", 0.0, "windup")
		"charge_windup":
			_windup_glow = clampf(state_time / atk(CHARGE), 0.0, 1.0)
			_turn(TRACK_RATE * 0.6, delta)
			if state_time >= atk(CHARGE):
				_set_state("fire")
				_tick = 0.0
				if Sfx.has_sound("laser_beam"):
					EnemyNet.sound_at("laser_beam", _eye(), 2.0)
				else:
					snd("attack", 2.0, "charge_shot")
		"fire":
			_turn(TURN_RATE * attack_speed_mult, delta)
			_tick -= delta
			if _tick <= 0.0:
				_tick = BEAM_TICK
				_beam_hit()
			if state_time >= FIRE:
				_cooldown = randf_range(COOLDOWN_MIN, COOLDOWN_MAX) / attack_speed_mult
				_set_state("track")
		"chase":
			# base returns here after a stagger (parry)
			_set_state("track")
	return Vector3.ZERO

## Beam end point (first world hit).
func _beam_end() -> Vector3:
	var from := _eye() + _aim * 0.9 * size_mult
	var to := from + _aim * BEAM_RANGE
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD)
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	return res["position"] if not res.is_empty() else to

func _beam_hit() -> void:
	var from := _eye() + _aim * 0.9 * size_mult
	var to := _beam_end()
	for pl in EnemyNet.players_alive():   # co-op: the beam burns anyone standing in it (host decides)
		var a: Vector3 = pl.global_position + Vector3.UP * 0.3
		var b: Vector3 = pl.global_position + Vector3.UP * 1.6
		var c := Geometry3D.get_closest_points_between_segments(from, to, a, b)
		if c[0].distance_to(c[1]) < 0.55 + 0.15 * size_mult:
			EnemyNet.hurt(self, pl, BEAM_DAMAGE, enemy_id)
	Mk.burst(get_tree().current_scene, to, Color(1.0, 0.4, 0.2), 4, 4.0, 0.05, 0.25, -_aim, 60.0, -5.0)

## Armored shell: only the core (head hitbox) takes full damage. Explosions get through partly.
func take_damage(info: Dictionary) -> void:
	var i := info.duplicate()
	var src: String = i.get("source", "")
	if not i.get("head", false):
		var armor := SHELL_ARMOR
		if src in ["explosion", "core_shot", "rocket", "rocket_blast", "rail", "railcannon"]:
			armor = 0.7
		i["amount"] = float(i.get("amount", 1.0)) * armor
		if src in ["revolver", "nail", "nailgun", "shotgun"]:
			Mk.burst(get_tree().current_scene, i.get("point", global_position + Vector3.UP), Color(1, 0.85, 0.5), 5, 5.0, 0.04, 0.2, -Vector3(i.get("dir", Vector3.UP)), 50.0)
	super.take_damage(i)

var _net_aim := Vector3.ZERO

## Co-op puppet: aim from the host.
func net_extra(d: Dictionary) -> void:
	EnemyNet.apply_target(self, d)
	if d.has("aim"):
		_net_aim = d["aim"]

func _process(delta: float) -> void:
	super._process(delta)
	if net_puppet:
		if _net_aim != Vector3.ZERO:
			_aim = _aim.slerp(_net_aim.normalized(), minf(1.0, delta * 12.0)).normalized()
		if state == "deploy":
			_rise = clampf(state_time / DEPLOY, 0.0, 1.0)
	else:
		EnemyNet.host_sync(self, delta, {"aim": _aim.snapped(Vector3.ONE * 0.02)})
	var show := not dead and (state == "fire" or state == "charge_windup")
	_beam.visible = show
	if show:
		var from := _eye() + _aim * 0.9 * size_mult
		var to := _beam_end()
		if state == "charge_windup" and player != null:
			# targeting line: stop short of the player's eyes so it reads as a line, not a wall
			var eye := player.camera.global_position
			var along := (eye - from).dot(_aim)
			if along > 0.0 and along < from.distance_to(to) and (from + _aim * along).distance_to(eye) < 1.2:
				to = from + _aim * maxf(along - 1.8, 0.5)
		var len := from.distance_to(to)
		if len > 0.05:
			_beam.global_position = (from + to) * 0.5
			_beam.look_at(to, Vector3.UP if absf(_aim.y) < 0.99 else Vector3.RIGHT)
			var w := 0.03 if state == "charge_windup" else 0.22 + sin(Time.get_ticks_msec() * 0.05) * 0.04
			w *= size_mult
			_beam.scale = Vector3(w, w, len)
			_beam_mat.albedo_color.a = (0.3 + 0.5 * _windup_glow) if state == "charge_windup" else 0.75

func _animate(delta: float) -> void:
	rig.begin()
	# deploy: column rises out of the ground, legs unfold
	var rise := _rise if state == "deploy" else 1.0
	rig.offset("column", Vector3(0, -1.1 * (1.0 - rise), 0))
	for i in 3:
		rig.pose("leg%d" % i, Vector3(-40.0 * (1.0 - rise), 0, 0))
	# turret yaw / barrel pitch from the aim vector (rig is local to the body; body never rotates)
	var local := global_basis.inverse() * _aim
	var yaw := rad_to_deg(atan2(-local.x, -local.z))
	var pitch := rad_to_deg(asin(clampf(local.y, -1.0, 1.0)))

	# charging: coil spin + shake; firing: recoil jitter
	var charge := _windup_glow if state == "charge_windup" else (1.0 if state == "fire" else 0.0)
	_spin += delta * (2.0 + charge * 25.0)

	if state == "fire":
		rig.offset("barrel", Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.4) * 0.02)
	rig.offset("core", Vector3(0, sin(Time.get_ticks_msec() * 0.004) * 0.03, 0))
	rig.smooth = 30.0
	rig.apply(delta)
	# aim + spin set directly (no angle smoothing / wrap issues)
	rig.parts["turret"].rotation = Vector3(0, deg_to_rad(yaw), 0)
	rig.parts["barrel"].rotation = Vector3(deg_to_rad(pitch), 0, 0)
	rig.parts["coils"].rotation = Vector3(0, 0, _spin)

func _on_death(_info: Dictionary) -> void:
	_beam.visible = false
	EnemyNet.explode_deferred(_eye(), 2.5 * size_mult, 0.5, 0.0, 6.0, enemy_id, Color(1.0, 0.3, 0.1))

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
