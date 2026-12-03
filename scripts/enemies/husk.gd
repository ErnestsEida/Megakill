extends EnemyBase
## Husk: melee fodder. A hunched, long-armed ghoul. Chases, crouches into a wind-up
## (head glows + jaw opens = parry it!), lunges claws-first and bites.

const ATTACK_RANGE := 2.8
const WINDUP := 0.45
const LUNGE_TIME := 0.22
const LUNGE_SPEED := 15.0
const RECOVER := 0.6
const DAMAGE := 25.0

var _hit_done := false
var _lunge_dir := Vector3.FORWARD
var _idle_t := 3.0

func _init() -> void:
	enemy_id = "husk"
	max_hp = 2.0
	body_height = 1.7
	head_radius = 0.28
	move_speed = Tuning.husk_speed
	body_color = Color(0.45, 0.12, 0.1)
	head_color = Color(0.78, 0.72, 0.6)

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var bone := Mk.mat(Color(0.82, 0.76, 0.62))
	var dark := Mk.mat(Color(0.18, 0.05, 0.05))
	var gore := Mk.mat(Color(0.55, 0.03, 0.04))
	rig = Rig.new()
	visual.add_child(rig)
	Rig.build_biped(rig, {"height": 1.75, "shoulder_w": 0.3, "hip_w": 0.14, "torso": Vector3(0.52, 0.42, 0.32),
		"limb": 0.12, "head_r": 0.2, "body": bm, "head": hm, "accent": dark, "hunch": 30.0})
	# exposed ribs + spine ridge
	for i in 3:
		rig.attach("chest", Mk.box(Vector3(0.56, 0.035, 0.05), bone, Vector3(0, 0.1 + i * 0.1, -0.165)))
	for i in 4:
		rig.attach("chest", Mk.box(Vector3(0.05, 0.07, 0.08), bone, Vector3(0, 0.05 + i * 0.1, 0.18)))
	rig.attach("spine", Mk.box(Vector3(0.5, 0.06, 0.3), gore, Vector3(0, 0.12, 0)))
	# jaw (opens on wind-up) + teeth + eyes
	rig.part("jaw", "head", Vector3(0, 0.12, -0.08))
	rig.attach("jaw", Mk.box(Vector3(0.26, 0.06, 0.22), hm, Vector3(0, -0.03, -0.1)))
	for x in [-0.08, 0.0, 0.08]:
		rig.attach("jaw", Mk.box(Vector3(0.03, 0.05, 0.03), bone, Vector3(x, 0.02, -0.19)))
		rig.attach("head", Mk.box(Vector3(0.03, 0.05, 0.03), bone, Vector3(x, 0.12, -0.19)))
	for x in [-0.08, 0.08]:
		rig.attach("head", Mk.sphere(0.035, Mk.mat(Color(1.0, 0.3, 0.1), 3.0), Vector3(x, 0.24, -0.17)))
	# claws: three long bone fingers per hand
	for side in ["_l", "_r"]:
		for i in 3:
			var c := Mk.box(Vector3(0.025, 0.22, 0.025), bone, Vector3((i - 1) * 0.045, -0.2, -0.03))
			c.rotation_degrees.x = 18.0
			rig.attach("hand" + side, c)
		rig.attach("elbow" + side, Mk.box(Vector3(0.05, 0.12, 0.05), bone, Vector3(0, -0.05, 0.07)))
	rig.step.connect(func(_s): snd("step", -14.0))

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(4.0, 8.0)
		snd("idle", -10.0)
	match state:
		"chase":
			if dist < ATTACK_RANGE and absf(to_p.y) < 2.0:
				_set_state("windup")
				snd("windup", -2.0, "windup")
				return Vector3.ZERO
			return _nav_dir_to(player.global_position, delta) * Tuning.husk_speed
		"windup":
			_windup_glow = state_time / atk(WINDUP)
			if state_time >= atk(WINDUP):
				_set_state("lunge")
				_hit_done = false
				snd("attack", 0.0)
				var flat := Vector3(to_p.x, 0.0, to_p.z)
				_lunge_dir = flat.normalized() if flat.length() > 0.1 else -global_basis.z
			return Vector3.ZERO
		"lunge":
			if not _hit_done and player != null and not player.dead:
				var d := (player.global_position - global_position).length()
				if d < 1.7 * maxf(size_mult, 1.0):
					_hit_done = true
					hurt_player(DAMAGE)
			if state_time >= LUNGE_TIME:
				_set_state("recover")
			return _lunge_dir * LUNGE_SPEED
		"recover":
			if state_time >= atk(RECOVER):
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	rig.begin()
	match state:
		"windup":
			var w := clampf(state_time / atk(WINDUP), 0.0, 1.0)
			rig.offset("pelvis", Vector3(0, -0.22 * w, 0.05 * w))
			rig.pose_pair("hip", Vector3(45 * w, 0, 0))
			rig.pose_pair("knee", Vector3(-80 * w, 0, 0))
			rig.pose_pair("foot", Vector3(35 * w, 0, 0))
			rig.pose("spine", Vector3(-15 * w, 0, 0))
			rig.pose_pair("shoulder", Vector3(-40 * w, 0, 35 * w))
			rig.pose_pair("elbow", Vector3(60 * w, 0, 0))
			rig.pose("head", Vector3(-20 * w, 0, 0))
			rig.pose("jaw", Vector3(35 * w, 0, 0))
		"lunge":
			rig.pose("spine", Vector3(-35, 0, 0))
			rig.pose_pair("shoulder", Vector3(110, 0, 10))
			rig.pose_pair("elbow", Vector3(-15, 0, 0))
			rig.pose_pair("hip", Vector3(-30, 0, 0))
			rig.pose_pair("knee", Vector3(-20, 0, 0))
			rig.pose("jaw", Vector3(45, 0, 0))
			rig.pose("head", Vector3(-25, 0, 0))
		"recover":
			var r := 1.0 - clampf(state_time / atk(RECOVER), 0.0, 1.0)
			rig.pose("spine", Vector3(-25 * r, 0, 0))
			rig.pose_pair("shoulder", Vector3(-20 * r, 0, 0))
			rig.pose("jaw", Vector3(10 * r, 0, 0))
		"stagger":
			rig.pose("spine", Vector3(25, 0, 10))
			rig.pose("head", Vector3(20, 0, 0))
			rig.pose_pair("shoulder", Vector3(-30, 0, 30))
		_:
			rig.walk(delta, spd, Tuning.husk_speed, 1.2)
			rig.idle(1.0 - clampf(spd / Tuning.husk_speed, 0.0, 1.0))
			# arms dangle forward and swing loosely
			var t := Time.get_ticks_msec() * 0.004
			rig.pose_pair("shoulder", Vector3(25, 0, 8 + sin(t) * 4))
			rig.pose_pair("elbow", Vector3(25, 0, 0))
			rig.pose("jaw", Vector3(6 + sin(t * 2.0) * 6, 0, 0))
	rig.apply(delta)

## Parryable for the last part of the windup and the start of the lunge.
func is_parryable() -> bool:
	return (state == "windup" and state_time > atk(WINDUP) * 0.4) or (state == "lunge" and not _hit_done)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
