extends EnemyBase
## Drone: flying, fragile quad-rotor. Orbits the player at range, tilts into its movement,
## aims an articulated gun pod and fires 3-shot bursts of fast parryable bolts.
## Explodes when destroyed (hurts nearby enemies too).

const PROJECTILE := preload("res://scripts/combat/projectile.gd")
const WINDUP := 0.5
const BURST := 3
const BOLT_SPEED := 34.0
const BOLT_DAMAGE := 10.0
const ARENA_MIN := Vector3(-28, 3, -28)
const ARENA_MAX := Vector3(28, 20, 28)

var _cooldown := 2.0
var _orbit := 0.0
var _orbit_dir := 1.0
var _shots_left := 0
var _rotors: Array[Node3D] = []
var _rotor_speed := 30.0
var _barrels: Node3D
var _recoil := 0.0
var _hum_t := 1.0
var _lens_mat: StandardMaterial3D

func _init() -> void:
	enemy_id = "drone"
	max_hp = 1.0
	body_height = 0.9
	head_radius = 0.0
	body_radius = 0.42
	hit_radius = 0.6
	flying = true
	move_speed = Tuning.drone_speed
	body_color = Color(0.25, 0.3, 0.38)
	head_color = Color(0.3, 0.8, 1.0)

func _ready() -> void:
	super._ready()
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_cooldown = randf_range(1.5, 3.0)
	_orbit = randf() * TAU
	_orbit_dir = 1.0 if randf() > 0.5 else -1.0

func _build_hitboxes() -> void:
	# the whole drone is one weak point
	_add_hitbox(true, SphereShape3D.new(), Vector3(0, body_height * 0.5, 0))

func head_position() -> Vector3:
	return global_position + Vector3.UP * body_height * 0.5

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var dark := Mk.mat(Color(0.12, 0.13, 0.15))
	var metal := Mk.mat(Color(0.55, 0.58, 0.62))
	var warn := Mk.mat(Color(1.0, 0.55, 0.1), 0.6)
	rig = Rig.new()
	visual.add_child(rig)
	rig.part("hull", "", Vector3(0, 0.45, 0))
	rig.attach("hull", Mk.box(Vector3(0.62, 0.26, 0.78), bm))
	rig.attach("hull", Mk.box(Vector3(0.48, 0.1, 0.6), dark, Vector3(0, 0.17, 0.02)))
	rig.attach("hull", Mk.cylinder(0.16, 0.1, metal, Vector3(0, 0.24, 0.1)))
	rig.attach("hull", Mk.box(Vector3(0.66, 0.04, 0.12), warn, Vector3(0, 0.0, -0.36)))
	rig.attach("hull", Mk.box(Vector3(0.2, 0.18, 0.12), dark, Vector3(0, 0.02, 0.42)))     # battery pack
	# eye lens (glows on wind-up via head material)
	var lens := Mk.sphere(0.13, hm, Vector3(0, 0.03, -0.4))
	rig.attach("hull", lens)
	_lens_mat = hm
	rig.attach("hull", Mk.cylinder(0.16, 0.05, dark, Vector3(0, 0.03, -0.36)))
	(rig.parts["hull"].get_child(rig.parts["hull"].get_child_count() - 1) as Node3D).rotation_degrees.x = 90.0
	# four arms with motor pods + spinning rotors
	for i in 4:
		var ang := PI * 0.25 + i * PI * 0.5
		var dir := Vector3(sin(ang), 0, cos(ang))
		var arm := rig.part("arm%d" % i, "hull", dir * 0.32 + Vector3(0, 0.06, 0), Vector3(0, rad_to_deg(ang), 0))
		rig.attach("arm%d" % i, Mk.box(Vector3(0.07, 0.06, 0.42), dark, Vector3(0, 0, 0.2)))
		rig.attach("arm%d" % i, Mk.cylinder(0.07, 0.14, metal, Vector3(0, 0.03, 0.42)))
		var rotor := Node3D.new()
		rotor.position = Vector3(0, 0.12, 0.42)
		arm.add_child(rotor)
		rotor.add_child(Mk.box(Vector3(0.5, 0.015, 0.06), dark))
		rotor.add_child(Mk.box(Vector3(0.06, 0.015, 0.5), dark))
		var disc_m := StandardMaterial3D.new()
		disc_m.albedo_color = Color(0.6, 0.65, 0.7, 0.15)
		disc_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		disc_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var disc := Mk.cylinder(0.26, 0.005, disc_m)
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rotor.add_child(disc)
		_rotors.append(rotor)
	# landing skids
	for x in [-0.22, 0.22]:
		rig.attach("hull", Mk.box(Vector3(0.04, 0.16, 0.04), dark, Vector3(x, -0.2, -0.2)))
		rig.attach("hull", Mk.box(Vector3(0.04, 0.16, 0.04), dark, Vector3(x, -0.2, 0.2)))
		rig.attach("hull", Mk.box(Vector3(0.05, 0.04, 0.6), metal, Vector3(x, -0.28, 0)))
	# gun pod: yaw mount under the hull, pitch joint, three barrels that spin on fire
	rig.part("pod_yaw", "hull", Vector3(0, -0.16, -0.12))
	rig.attach("pod_yaw", Mk.cylinder(0.08, 0.08, metal))
	rig.part("pod_pitch", "pod_yaw", Vector3(0, -0.08, 0))
	rig.attach("pod_pitch", Mk.box(Vector3(0.18, 0.14, 0.22), bm))
	_barrels = Node3D.new()
	_barrels.position = Vector3(0, 0, -0.14)
	rig.parts["pod_pitch"].add_child(_barrels)
	for i in 3:
		var a := i * TAU / 3.0
		var b := Mk.cylinder(0.025, 0.3, dark, Vector3(cos(a) * 0.045, sin(a) * 0.045, -0.12))
		b.rotation_degrees.x = 90.0
		_barrels.add_child(b)
	var tip := Mk.sphere(0.04, Mk.mat(Color(0.3, 0.8, 1.0), 2.5), Vector3(0, 0, -0.28))
	_barrels.add_child(tip)

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_hum_t -= delta
	if _hum_t <= 0.0:
		_hum_t = randf_range(2.5, 4.0)
		snd("idle", -14.0)
	var target := _orbit_point(delta)
	var to_t := target - global_position
	var move := to_t.normalized() * minf(Tuning.drone_speed, to_t.length() * 3.0) if to_t.length() > 0.1 else Vector3.ZERO
	move += _separation() * 3.0
	match state:
		"chase":
			_cooldown -= delta
			if _cooldown <= 0.0 and _has_los():
				_set_state("windup")
				snd("windup", -2.0, "windup")
			return move
		"windup":
			_windup_glow = state_time / atk(WINDUP)
			if state_time >= atk(WINDUP):
				_set_state("burst")
				_shots_left = BURST
			return move * 0.3
		"burst":
			var gap := atk(0.13)
			if _shots_left > 0 and state_time >= (BURST - _shots_left) * gap:
				_fire()
				_shots_left -= 1
			if _shots_left <= 0 and state_time > BURST * gap:
				_cooldown = atk(randf_range(2.5, 3.5))
				_set_state("chase")
			return move * 0.3
	return move

func _orbit_point(delta: float) -> Vector3:
	_orbit += _orbit_dir * 0.5 * delta
	var p := player.global_position
	var r := 13.0
	var t := p + Vector3(cos(_orbit) * r, 6.0 + sin(_orbit * 2.3) * 1.5, sin(_orbit) * r)
	var lo := ARENA_MIN
	var hi := ARENA_MAX
	if Game.map != null and Game.map.has_method("get_bounds"):
		var b: AABB = Game.map.get_bounds()
		lo = b.position + Vector3(1, 3, 1)
		hi = b.end - Vector3(1, 1, 1)
	return t.clamp(lo, hi)

func _has_los() -> bool:
	var q := PhysicsRayQueryParameters3D.create(head_position(), player.camera.global_position, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _muzzle() -> Vector3:
	if _barrels and _barrels.is_inside_tree():
		return _barrels.global_position - _barrels.global_basis.z * 0.3 * size_mult
	return head_position() - global_basis.z * 0.5

func _fire() -> void:
	var from := _muzzle()
	var target := player.global_position + Vector3.UP * 1.0
	EnemyNet.projectile({"velocity": (target - from).normalized() * BOLT_SPEED, "damage": dmg(BOLT_DAMAGE),
		"radius": 0.18, "color": Color(0.3, 0.8, 1.0), "position": from})
	_recoil = 1.0
	EnemyNet.event(self, "_net_recoil")
	snd("attack", 0.0, "drone_shoot")

func _net_recoil() -> void:
	_recoil = 1.0

func _animate(delta: float) -> void:
	if rig == null:
		return
	var t := Time.get_ticks_msec() * 0.001
	rig.begin()
	# tilt into the movement direction (local space), gentle hover bob
	var local_v := global_basis.inverse() * velocity
	rig.pose("hull", Vector3(clampf(local_v.z * 2.5, -25, 25), 0, clampf(-local_v.x * 2.5, -25, 25)))
	rig.offset("hull", Vector3(0, sin(t * 3.1) * 0.06, 0))
	# arms flex slightly with the tilt
	for i in 4:
		rig.pose("arm%d" % i, Vector3(sin(t * 6.0 + i) * 3.0, 0, 0))
	# gun pod tracks the player's head (pitch only; the body yaws toward the player already)
	if player != null and is_instance_valid(player):
		var d := player.camera.global_position - head_position()
		var pitch := rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length()))
		rig.pose("pod_pitch", Vector3(clampf(pitch, -70, 30), 0, 0))
	_recoil = maxf(0.0, _recoil - delta * 8.0)
	rig.offset("pod_pitch", Vector3(0, 0, 0.06 * _recoil))
	if state == "stagger":
		rig.pose("hull", Vector3(sin(t * 40.0) * 15.0, 0, 30.0))
	rig.apply(delta)
	# rotors spin faster during wind-up / burst; barrels spin up before firing
	var target_speed := 30.0 + (25.0 if state in ["windup", "burst"] else 0.0)
	_rotor_speed = lerpf(_rotor_speed, target_speed, 1.0 - exp(-5.0 * delta))
	for i in _rotors.size():
		_rotors[i].rotate_y(_rotor_speed * delta * (1.0 if i % 2 == 0 else -1.0))
	if _barrels and state in ["windup", "burst"]:
		_barrels.rotate_z(delta * (8.0 + 25.0 * _windup_glow))

func _on_death(info: Dictionary) -> void:
	if info.get("source", "") in ["void", "test"]:
		return
	var pos := head_position()
	# deferred so we don't recurse into enemy damage while iterating
	EnemyNet.explode_deferred(pos, 3.5 * size_mult, 2.0, dmg(15.0), 14.0, "drone_blast", Color(0.3, 0.8, 1.0))

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
