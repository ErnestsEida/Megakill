extends EnemyBase
## Shieldbearer: armoured tank behind a tower shield.
##  - Shots hitting the shield from the FRONT do nothing (sparks + clang). Head, back, explosions,
##    railcannon, slams and parries still work.
##  - Shield bash: braces (shield + visor glow = parry window), then charges. Parrying the bash
##    staggers it and knocks the shield aside for a few seconds.

const BASH_RANGE := 7.5
const WINDUP := 0.7
const CHARGE_TIME := 0.5
const CHARGE_SPEED := 15.0
const BASH_DAMAGE := 30.0
const SHIELD_DOWN_TIME := 2.5
## Sources that ignore the shield.
const BREAKERS := ["knuckle", "explosion", "core_shot", "rocket", "rocket_blast", "volatile", "drone_blast", "rail",
	"railcannon", "parry", "slam", "void", "test", "bloater", "mortar", "lava"]

var _bash_cd := 2.0
var _hit_done := false
var _charge_dir := Vector3.FORWARD
var _shield_down := 0.0
var _idle_t := 5.0

func _init() -> void:
	enemy_id = "shieldbearer"
	max_hp = 6.0
	body_height = 2.2
	head_radius = 0.24
	body_radius = 0.55
	hit_radius = 0.6
	move_speed = 4.5
	body_color = Color(0.32, 0.34, 0.38)
	head_color = Color(1.0, 0.55, 0.15)

func _ready() -> void:
	super._ready()
	_head_mat.emission = Color(1.0, 0.5, 0.1)
	rig.step.connect(func(_s): snd("step", -12.0, "footstep"))

func knock_scale() -> float:
	return 0.4 * super.knock_scale()

func stagger_time() -> float:
	return 1.0

func shield_up() -> bool:
	return _shield_down <= 0.0 and state != "stagger"

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.14, 0.14, 0.16))
	var rust := Mk.mat(Color(0.45, 0.22, 0.12))
	Rig.build_biped(rig, {"height": 2.2, "shoulder_w": 0.5, "hip_w": 0.2, "torso": Vector3(0.82, 0.66, 0.46),
		"limb": 0.2, "head_r": 0.22, "body": bm, "head": dark, "accent": dark, "hunch": 6.0})
	# helmet visor (glows on wind-up) + crest
	rig.attach("head", Mk.box(Vector3(0.3, 0.07, 0.05), hm, Vector3(0, 0.24, -0.2)))
	rig.attach("head", Mk.box(Vector3(0.05, 0.14, 0.36), rust, Vector3(0, 0.46, 0.02)))
	# pauldrons + belt
	rig.attach("shoulder_l", Mk.box(Vector3(0.36, 0.14, 0.4), bm, Vector3(-0.04, 0.12, 0)))
	rig.attach("shoulder_r", Mk.box(Vector3(0.36, 0.14, 0.4), bm, Vector3(0.04, 0.12, 0)))
	rig.attach("pelvis", Mk.box(Vector3(0.7, 0.1, 0.5), rust, Vector3(0, 0.05, 0)))
	# tower shield: its own pivot under the spine so it follows the torso
	rig.part("shield", "spine", Vector3(-0.08, 0.15, -0.62))
	rig.attach("shield", Mk.box(Vector3(1.05, 1.55, 0.12), bm, Vector3(0, 0.25, 0)))
	rig.attach("shield", Mk.box(Vector3(1.15, 0.1, 0.16), rust, Vector3(0, 1.02, 0)))       # rim top
	rig.attach("shield", Mk.box(Vector3(1.15, 0.1, 0.16), rust, Vector3(0, -0.52, 0)))      # rim bottom
	rig.attach("shield", Mk.box(Vector3(0.1, 1.6, 0.16), rust, Vector3(-0.55, 0.25, 0)))
	rig.attach("shield", Mk.box(Vector3(0.1, 1.6, 0.16), rust, Vector3(0.55, 0.25, 0)))
	rig.attach("shield", Mk.box(Vector3(0.36, 0.36, 0.06), hm, Vector3(0, 0.45, -0.08)))   # emblem (glows)
	for i in 3:
		var spike := Mk.cylinder(0.05, 0.3, dark, Vector3((i - 1) * 0.35, -0.1, -0.15))
		(spike.mesh as CylinderMesh).top_radius = 0.0
		spike.rotation_degrees.x = -90.0
		rig.attach("shield", spike)
	# right hand: short mace
	rig.attach("hand_r", Mk.box(Vector3(0.06, 0.55, 0.06), dark, Vector3(0, -0.3, -0.1)))
	rig.attach("hand_r", Mk.box(Vector3(0.18, 0.18, 0.18), rust, Vector3(0, -0.6, -0.1)))

# ------------------------------------------------------------------ AI
func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_bash_cd -= delta
	_shield_down -= delta
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(5.0, 9.0)
		snd("idle", -8.0)
	match state:
		"chase":
			if _bash_cd <= 0.0 and dist < BASH_RANGE and absf(to_p.y) < 2.0:
				_set_state("windup")
				snd("windup", 0.0, "windup")
				return Vector3.ZERO
			if dist < 2.2 + body_radius:
				return _separation() * move_speed      # hold ground behind the shield
			return _nav_dir_to(player.global_position, delta) * move_speed
		"windup":
			_windup_glow = clampf(state_time / atk(WINDUP), 0.0, 1.0)
			if state_time >= atk(WINDUP):
				var flat := Vector3(to_p.x, 0, to_p.z)
				_charge_dir = flat.normalized() if flat.length() > 0.1 else -global_basis.z
				_hit_done = false
				_set_state("charge")
				snd("attack", 2.0, "brute_swing")
			return Vector3.ZERO
		"charge":
			if not _hit_done and player != null and not player.dead:
				var d := (player.global_position - global_position)
				if Vector2(d.x, d.z).length() < 1.6 + body_radius and absf(d.y) < 2.0:
					_hit_done = true
					hurt_player(BASH_DAMAGE)
					player.add_impulse(_charge_dir * 14.0 + Vector3.UP * 4.0)
					player.add_trauma(0.4)
			if state_time >= CHARGE_TIME or (_hit_done and state_time > 0.15):
				_set_state("recover")
			return _charge_dir * CHARGE_SPEED
		"recover":
			if state_time >= atk(0.9):
				_bash_cd = atk(randf_range(2.5, 4.0))
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _should_face_player() -> bool:
	return state != "charge"

func is_parryable() -> bool:
	return (state == "windup" and state_time > atk(WINDUP) * 0.45) or (state == "charge" and not _hit_done)

func parried(dir: Vector3) -> void:
	_shield_down = SHIELD_DOWN_TIME
	super.parried(dir)

# ------------------------------------------------------------------ shield block
func take_damage(info: Dictionary) -> void:
	if dead:
		return
	var src: String = info.get("source", "")
	if shield_up() and not info.get("head", false) and src not in BREAKERS:
		var dir: Vector3 = info.get("dir", Vector3.ZERO)
		var fwd := -global_basis.z
		var flat_dir := Vector2(dir.x, dir.z)
		# shot travelling against our facing = hit the shield face
		if flat_dir.length() > 0.2 and flat_dir.normalized().dot(Vector2(fwd.x, fwd.z).normalized()) < -0.35:
			_block(info)
			return
	super.take_damage(info)

func _block(info: Dictionary) -> void:
	var point: Vector3 = info.get("point", global_position + Vector3.UP)
	var dir: Vector3 = info.get("dir", Vector3.FORWARD)
	Mk.burst(get_tree().current_scene, point, Color(1.0, 0.85, 0.4), 10, 7.0, 0.05, 0.25, -dir, 50.0, -10.0)
	if Sfx.has_sound("shield_block"):
		EnemyNet.sound_at("shield_block", point, -2.0)
	else:
		EnemyNet.sound_at("coin_hit", point, -10.0)
	if rig:
		rig.flinch(dir, 0.2)
	Events.style_event.emit("BLOCKED", 0.0)

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	rig.begin()
	rig.walk(delta, spd, move_speed * 1.2, 0.8)
	rig.idle(1.0 - clampf(spd / move_speed, 0.0, 1.0))
	# left arm holds the shield in front, right arm cocks the mace
	rig.pose("shoulder_l", Vector3(70.0, 0, 20.0))
	rig.pose("elbow_l", Vector3(-60.0, 0, 0))
	rig.pose("shoulder_r", Vector3(15.0, 0, -10.0))
	rig.pose("elbow_r", Vector3(40.0, 0, 0))
	if not shield_up():
		# shield knocked aside
		rig.pose("shield", Vector3(0, 70.0, 25.0))
		rig.offset("shield", Vector3(-0.5, -0.2, 0.3))
		rig.pose("shoulder_l", Vector3(-50.0, 0, 30.0))
	match state:
		"windup":
			var w := _windup_glow
			rig.pose("spine", Vector3(14.0 * w, 0, 0))
			rig.pose("shield", Vector3(-10.0 * w, 0, 0))
			rig.offset("shield", Vector3(0, -0.05 * w, 0.15 * w))
			rig.pose_pair("hip", Vector3(-15.0 * w, 0, 0))
			rig.pose_pair("knee", Vector3(-30.0 * w, 0, 0))
		"charge":
			rig.pose("spine", Vector3(-25.0, 0, 0))
			rig.offset("shield", Vector3(0, 0, -0.3))
		"recover":
			var k := 1.0 - clampf(state_time / 0.5, 0.0, 1.0)
			rig.pose("spine", Vector3(-15.0 * k, 0, 0))
		"stagger":
			rig.pose("spine", Vector3(20.0, 0, 8.0))
			rig.pose("head", Vector3(15.0, 0, 0))
	rig.apply(delta)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
