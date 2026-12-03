extends EnemyBase
## Spitter: ranged fodder. A tall, gaunt robed cultist with a glowing throat sac.
## Keeps its distance, rears back while the sac swells (wind-up), spits a slow parryable orb.

const PROJECTILE := preload("res://scripts/combat/projectile.gd")
const WINDUP := 0.65
const PREFERRED_MIN := 10.0
const PREFERRED_MAX := 20.0
const DAMAGE := 25.0

var _cooldown := 1.5
var _strafe_sign := 1.0
var _spit_t := 9.0
var _idle_t := 4.0
var _sac: MeshInstance3D
var _sac_mat: StandardMaterial3D
var _robe: Array[Node3D] = []

func _init() -> void:
	enemy_id = "spitter"
	max_hp = 3.0
	body_height = 2.1
	head_radius = 0.3
	move_speed = Tuning.spitter_speed
	body_color = Color(0.3, 0.12, 0.38)
	head_color = Color(0.85, 0.8, 0.7)

func _ready() -> void:
	super._ready()
	_cooldown = randf_range(1.2, 2.2)
	_strafe_sign = 1.0 if randf() > 0.5 else -1.0

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var cloth := Mk.mat(Color(0.16, 0.07, 0.2))
	var trim := Mk.mat(Color(0.75, 0.55, 0.2), 0.4)
	rig = Rig.new()
	visual.add_child(rig)
	Rig.build_biped(rig, {"height": 2.0, "shoulder_w": 0.27, "hip_w": 0.12, "torso": Vector3(0.44, 0.52, 0.28),
		"limb": 0.1, "head_r": 0.22, "body": bm, "head": hm, "accent": cloth, "hunch": 8.0})
	# long neck: an extra pivot between neck and head would change the biped; stretch the neck mesh instead
	rig.attach("neck", Mk.box(Vector3(0.09, 0.22, 0.09), bm, Vector3(0, 0.12, 0)))
	rig._rest_pos["head"] += Vector3(0, 0.12, 0)
	# hood + glowing eyes + mouth slit
	rig.attach("head", Mk.box(Vector3(0.5, 0.36, 0.46), cloth, Vector3(0, 0.26, 0.05)))
	rig.attach("head", Mk.box(Vector3(0.44, 0.06, 0.12), trim, Vector3(0, 0.44, -0.17)))
	for x in [-0.07, 0.07]:
		rig.attach("head", Mk.sphere(0.03, Mk.mat(Color(1.0, 0.35, 0.9), 3.0), Vector3(x, 0.24, -0.2)))
	# throat sac (swells during wind-up)
	_sac_mat = StandardMaterial3D.new()
	_sac_mat.albedo_color = Color(0.9, 0.3, 0.8)
	_sac_mat.emission_enabled = true
	_sac_mat.emission = Color(1.0, 0.35, 0.9)
	_sac_mat.emission_energy_multiplier = 0.8
	_sac = Mk.sphere(0.14, _sac_mat, Vector3(0, 0.42, -0.17))
	rig.attach("chest", _sac)
	# shoulder mantle, trim and robe panels hanging from the pelvis (they sway)
	rig.attach("chest", Mk.box(Vector3(0.72, 0.1, 0.36), cloth, Vector3(0, 0.5, 0)))
	rig.attach("chest", Mk.box(Vector3(0.06, 0.52, 0.02), trim, Vector3(0, 0.26, -0.15)))
	for i in 4:
		var a := i * PI * 0.5 + PI * 0.25
		var pv := rig.part("robe%d" % i, "pelvis", Vector3(sin(a) * 0.17, 0.02, cos(a) * 0.12), Vector3(0, rad_to_deg(a), 0))
		rig.attach("robe%d" % i, Mk.box(Vector3(0.22, 0.75, 0.03), cloth, Vector3(0, -0.36, 0.02)))
		_robe.append(pv)
	# long fingers
	for side in ["_l", "_r"]:
		for i in 4:
			rig.attach("hand" + side, Mk.box(Vector3(0.018, 0.2, 0.018), hm, Vector3((i - 1.5) * 0.03, -0.18, 0)))
	rig.step.connect(func(_s): snd("step", -16.0))

func _mouth() -> Vector3:
	return global_position + Vector3.UP * (body_height - head_radius) - global_basis.z * 0.45 * size_mult

func _has_los() -> bool:
	var q := PhysicsRayQueryParameters3D.create(_mouth(), player.camera.global_position, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_spit_t += delta
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(5.0, 9.0)
		snd("idle", -10.0)
	match state:
		"chase":
			_cooldown -= delta
			var los := _has_los()
			if _cooldown <= 0.0 and los and dist < 45.0:
				_set_state("windup")
				snd("windup", -2.0, "windup")
				return Vector3.ZERO
			var flat := Vector3(to_p.x, 0.0, to_p.z).normalized()
			if not los or dist > PREFERRED_MAX:
				return _nav_dir_to(player.global_position, delta) * Tuning.spitter_speed
			if dist < PREFERRED_MIN:
				return (-flat + _separation()).normalized() * Tuning.spitter_speed
			var side := flat.cross(Vector3.UP) * _strafe_sign
			if state_time > 2.0:
				_strafe_sign *= -1.0
				state_time = 0.0
			return (side + _separation()).normalized() * Tuning.spitter_speed * 0.5
		"windup":
			_windup_glow = state_time / atk(WINDUP)
			if state_time >= atk(WINDUP):
				_shoot()
				_cooldown = atk(randf_range(2.2, 3.2))
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _shoot() -> void:
	var from := _mouth()
	var target := player.global_position + Vector3.UP * 1.0
	var t := from.distance_to(target) / Tuning.projectile_speed
	target += player.velocity * t * 0.5
	EnemyNet.projectile({"velocity": (target - from).normalized() * Tuning.projectile_speed,
		"damage": dmg(DAMAGE), "position": from})
	_spit_t = 0.0
	EnemyNet.event(self, "_net_spit")
	snd("attack", 0.0, "enemy_shoot")

func _net_spit() -> void:
	_spit_t = 0.0

func _animate(delta: float) -> void:
	if rig == null:
		return
	if net_puppet:
		_spit_t += delta
	var spd := Vector2(velocity.x, velocity.z).length()
	rig.begin()
	rig.walk(delta, spd, Tuning.spitter_speed, 0.8)
	rig.idle(1.0 - clampf(spd / Tuning.spitter_speed, 0.0, 1.0))
	var t := Time.get_ticks_msec() * 0.003
	var sac := 1.0
	if state == "windup":
		var w := clampf(state_time / atk(WINDUP), 0.0, 1.0)
		rig.pose("spine", Vector3(18 * w, 0, 0))
		rig.pose("chest", Vector3(10 * w, 0, 0))
		rig.pose("head", Vector3(25 * w, 0, 0))
		rig.pose_pair("shoulder", Vector3(-20 * w, 0, 45 * w))
		rig.pose_pair("elbow", Vector3(70 * w, 0, 0))
		sac = 1.0 + w * 1.4 + sin(t * 30.0) * 0.1 * w
	elif state == "stagger":
		rig.pose("spine", Vector3(20, 0, -12))
		rig.pose("head", Vector3(15, 0, 0))
	else:
		# hands held in front, fingers twitching
		rig.pose_pair("shoulder", Vector3(35, 0, 6))
		rig.pose_pair("elbow", Vector3(55 + sin(t * 3.0) * 6, 0, 0))
		sac = 1.0 + sin(t * 2.0) * 0.08
	# spit recoil: snap forward right after firing
	var snap := clampf(1.0 - _spit_t / 0.3, 0.0, 1.0)
	if snap > 0.0:
		rig.pose("spine", Vector3(-25 * snap, 0, 0))
		rig.pose("head", Vector3(-30 * snap, 0, 0))
		sac = 1.0 - snap * 0.4
	for i in _robe.size():
		rig.pose("robe%d" % i, Vector3(sin(rig.walk_phase + i) * 8.0 * clampf(spd / 3.0, 0.2, 1.0), 0, 0))
	rig.apply(delta)
	_sac.scale = Vector3.ONE * sac
	_sac_mat.emission_energy_multiplier = 0.8 + _windup_glow * 4.0

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
