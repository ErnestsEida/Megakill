extends EnemyBase
## Leaper: fast, fragile melee. Sprints in, crouches (glows + hiss = telegraph), then pounces in an arc at
## where you will be. Punch it mid-air (parry) to swat it down; it lies stunned for a moment.
## Dodge the pounce (dash/strafe) and it crash-lands, briefly helpless.

const POUNCE_RANGE_MIN := 3.0
const POUNCE_RANGE_MAX := 11.0
const CROUCH := 0.55
const POUNCE_SPEED := 17.0
const RECOVER := 0.75
const DAMAGE := 20.0
const CLAW_RANGE := 1.5

var _pounce_dir := Vector3.FORWARD
var _pounce_speed := POUNCE_SPEED
var _hit_done := false
var _knocked := false
var _cooldown := 0.6
var _step_cd := 0.0

func _init() -> void:
	enemy_id = "leaper"
	max_hp = 1.5
	move_speed = 11.0
	body_height = 1.35
	head_radius = 0.24
	body_radius = 0.38
	hit_radius = 0.45
	body_color = Color(0.32, 0.36, 0.2)
	head_color = Color(0.85, 0.8, 0.45)

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.12, 0.13, 0.08))
	var claw := Mk.mat(Color(0.9, 0.88, 0.75))
	Rig.build_biped(rig, {"height": 1.45, "shoulder_w": 0.26, "hip_w": 0.15, "limb": 0.11, "head_r": 0.2,
		"torso": Vector3(0.45, 0.4, 0.3), "body": bm, "head": hm, "accent": dark, "hunch": 50.0})
	# long claws on both hands
	for side in ["_l", "_r"]:
		for i in 3:
			var c := Mk.box(Vector3(0.025, 0.025, 0.2), claw, Vector3((i - 1) * 0.045, -0.12, -0.1))
			c.rotation_degrees.x = 25.0
			rig.attach("hand" + side, c)
	# spine ridge
	for i in 4:
		var spike := Mk.box(Vector3(0.05, 0.12, 0.06), dark, Vector3(0, 0.38 - i * 0.07, 0.16 - i * 0.02))
		spike.rotation_degrees.x = -30.0
		rig.attach("chest", spike)
	# glowing eyes + jaw
	var eye := Mk.mat(Color(1.0, 0.9, 0.2), 3.0, true)
	rig.attach("head", Mk.box(Vector3(0.06, 0.04, 0.03), eye, Vector3(-0.08, 0.24, -0.18)))
	rig.attach("head", Mk.box(Vector3(0.06, 0.04, 0.03), eye, Vector3(0.08, 0.24, -0.18)))
	rig.part("jaw", "head", Vector3(0, 0.12, -0.1))
	rig.attach("jaw", Mk.box(Vector3(0.2, 0.05, 0.18), dark, Vector3(0, -0.02, -0.08)))
	# tail
	rig.part("tail", "pelvis", Vector3(0, 0.02, 0.15), Vector3(-60, 0, 0))
	rig.attach("tail", Mk.box(Vector3(0.07, 0.45, 0.07), bm, Vector3(0, -0.22, 0)))
	rig.part("tail2", "tail", Vector3(0, -0.45, 0))
	rig.attach("tail2", Mk.box(Vector3(0.05, 0.35, 0.05), dark, Vector3(0, -0.17, 0)))
	rig.step.connect(func(_s): _footstep())

func _footstep() -> void:
	if _step_cd <= 0.0:
		_step_cd = 0.18
		snd("step", -12.0)

func _ready() -> void:
	super._ready()
	_cooldown = randf_range(0.1, 0.35)

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_step_cd -= delta
	match state:
		"chase":
			_cooldown -= delta
			if _cooldown <= 0.0 and dist > POUNCE_RANGE_MIN * size_mult and dist < POUNCE_RANGE_MAX and absf(to_p.y) < 4.0 and is_on_floor() and _has_los():
				_set_state("crouch_windup")
				snd("windup", -2.0, "windup")
				return Vector3.ZERO
			if dist < POUNCE_RANGE_MIN * size_mult and _cooldown <= 0.0 and is_on_floor():
				# too close for a pounce: quick claw swipe instead (same telegraph, shorter)
				_set_state("swipe_windup")
				snd("windup", -4.0, "windup")
				return Vector3.ZERO
			return _nav_dir_to(player.global_position, delta) * move_speed
		"crouch_windup":
			_windup_glow = clampf(state_time / atk(CROUCH), 0.0, 1.0)
			if state_time >= atk(CROUCH):
				_start_pounce(to_p)
			return Vector3.ZERO
		"pounce":
			if not _hit_done and player != null and not player.dead:
				var c := global_position + Vector3.UP * body_height * 0.5
				var pc := player.global_position + Vector3.UP * 0.9
				if c.distance_to(pc) < CLAW_RANGE * maxf(size_mult, 1.0):
					_hit_done = true
					hurt_player(DAMAGE, enemy_id)
					player.add_impulse(_pounce_dir * 6.0 + Vector3.UP * 3.0)
			if state_time > 0.15 and is_on_floor():
				_set_state("recover")
				_cooldown = randf_range(1.2, 2.0) / attack_speed_mult
				return Vector3.ZERO
			if state_time > 2.0:
				_set_state("recover")
			return _pounce_dir * _pounce_speed
		"swipe_windup":
			_windup_glow = clampf(state_time / atk(0.35), 0.0, 1.0)
			if state_time >= atk(0.35):
				_set_state("swipe")
				_hit_done = false
				snd("attack", 0.0, "brute_swing")
			return Vector3.ZERO
		"swipe":
			if not _hit_done and state_time > 0.06:
				_hit_done = true
				var flat := Vector3(to_p.x, 0, to_p.z)
				if flat.length() < CLAW_RANGE * 1.4 * size_mult and absf(to_p.y) < 1.8:
					hurt_player(DAMAGE * 0.6, enemy_id)
			if state_time > 0.3:
				_set_state("recover")
				_cooldown = randf_range(0.8, 1.4) / attack_speed_mult
			return -global_basis.z * 4.0
		"recover":
			if state_time >= atk(RECOVER):
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _start_pounce(to_p: Vector3) -> void:
	var target := player.global_position + player.velocity * 0.35
	var d := target - global_position
	var flat := Vector3(d.x, 0, d.z)
	var horiz := flat.length()
	_pounce_dir = flat.normalized() if horiz > 0.1 else -global_basis.z
	_pounce_speed = clampf(horiz / 0.6, 8.0, POUNCE_SPEED * 1.2)
	var t := horiz / _pounce_speed
	t = maxf(t, 0.35)
	velocity.y = (d.y + 0.5 * Tuning.gravity * t * t) / t
	velocity.y = clampf(velocity.y, 6.0, 22.0)
	_hit_done = false
	_set_state("pounce")
	snd("attack", 2.0, "brute_swing")

func _has_los() -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * body_height * 0.7,
		player.camera.global_position, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _should_face_player() -> bool:
	return state != "pounce"

## Mid-air = parryable (punch it out of the air). Late crouch too.
func is_parryable() -> bool:
	return (state == "pounce" and not _hit_done) or (state == "crouch_windup" and state_time > atk(CROUCH) * 0.6) \
		or state == "swipe_windup"

func parried(dir: Vector3) -> void:
	_knocked = true
	velocity.y = 4.0
	super.parried(dir)

func stagger_time() -> float:
	if _knocked:
		return 1.3
	return 0.4

func _set_state(s: String) -> void:
	if s != "stagger":
		_knocked = _knocked and s == "stagger"
	super._set_state(s)

func _animate(delta: float) -> void:
	rig.begin()
	var spd := Vector2(velocity.x, velocity.z).length()
	match state:
		"crouch_windup":
			var w := _windup_glow
			rig.offset("pelvis", Vector3(0, -0.28 * w, 0.05 * w))
			rig.pose_pair("hip", Vector3(70.0 * w, 0, 0))
			rig.pose_pair("knee", Vector3(-110.0 * w, 0, 0))
			rig.pose_pair("foot", Vector3(40.0 * w, 0, 0))
			rig.pose_pair("shoulder", Vector3(-30.0 * w, 0, -25.0 * w))
			rig.pose("spine", Vector3(20.0 * w, 0, 0))
			rig.pose("jaw", Vector3(35.0 * w, 0, 0))
			rig.pose("tail", Vector3(40.0 * w, sin(state_time * 40.0) * 15.0 * w, 0))
		"pounce":
			rig.pose_pair("shoulder", Vector3(150.0, 0, -20.0))
			rig.pose_pair("elbow", Vector3(-20.0, 0, 0))
			rig.pose_pair("hip", Vector3(-30.0, 0, 0))
			rig.pose_pair("knee", Vector3(-60.0, 0, 0))
			rig.pose("jaw", Vector3(45.0, 0, 0))
			rig.pose("tail", Vector3(-30.0, 0, 0))
			rig.pose("spine", Vector3(-15.0, 0, 0))
		"swipe_windup":
			var w := _windup_glow
			rig.pose("shoulder_r", Vector3(120.0 * w, 0, -40.0 * w))
			rig.pose("spine", Vector3(0, 30.0 * w, 0))
			rig.pose("jaw", Vector3(25.0 * w, 0, 0))
		"swipe":
			rig.pose("shoulder_r", Vector3(60.0, 0, 30.0))
			rig.pose("spine", Vector3(-10.0, -35.0, 0))
		"stagger":
			if _knocked:
				rig.offset("pelvis", Vector3(0, -0.4, 0))
				rig.pose("spine", Vector3(-60.0, 0, 20.0))
				rig.pose_pair("hip", Vector3(80.0, 0, 20.0))
				rig.pose_pair("knee", Vector3(-90.0, 0, 0))
			else:
				rig.pose("spine", Vector3(-25.0, 0, 0))
		_:
			rig.walk(delta, spd, move_speed, 1.3)
			rig.idle(1.0 - clampf(spd / move_speed, 0.0, 1.0))
			rig.pose("tail", Vector3(sin(Time.get_ticks_msec() * 0.008) * 12.0, sin(Time.get_ticks_msec() * 0.005) * 20.0, 0))
			rig.pose_pair("shoulder", Vector3(20.0, 0, 0))
	rig.apply(delta)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
