extends EnemyBase
## Brute: slow armored heavy with a sledgehammer. Close: raises the hammer overhead and smashes
## (parry it during the glow). Mid range: crouches, leaps and slams, sending a ground shockwave
## you have to jump over. Only parries stagger it.

const SHOCKWAVE := preload("res://scripts/combat/shockwave.gd")
const SWING_RANGE := 4.0
const SWING_WINDUP := 0.7
const SWING_DAMAGE := 35.0
const SLAM_WINDUP := 0.9
const SLAM_RANGE_MIN := 6.0
const SLAM_RANGE_MAX := 28.0
const SHOCK_DAMAGE := 30.0

var _slam_cd := 3.0
var _swing_hit := false
var _weapon: Node3D
var _idle_t := 3.0
var _impact := 0.0

func _init() -> void:
	enemy_id = "brute"
	max_hp = 10.0
	body_height = 2.8
	head_radius = 0.4
	body_radius = 0.7
	hit_radius = 0.85
	stagger_immune = true
	move_speed = Tuning.brute_speed
	body_color = Color(0.35, 0.3, 0.32)
	head_color = Color(0.85, 0.7, 0.55)

func _ready() -> void:
	super._ready()
	_slam_cd = randf_range(2.5, 4.0)

func knock_scale() -> float:
	return 0.25 / maxf(size_mult, 0.5)

func stagger_time() -> float:
	return 0.9

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var iron := Mk.mat(Color(0.22, 0.22, 0.25))
	var rust := Mk.mat(Color(0.45, 0.25, 0.15))
	var leather := Mk.mat(Color(0.28, 0.17, 0.1))
	var glow := Mk.mat(Color(1.0, 0.45, 0.1), 2.5)
	rig = Rig.new()
	visual.add_child(rig)
	Rig.build_biped(rig, {"height": 2.6, "shoulder_w": 0.62, "hip_w": 0.3, "torso": Vector3(1.25, 0.85, 0.8),
		"limb": 0.3, "head_r": 0.27, "body": bm, "head": hm, "accent": iron, "hunch": 18.0})
	# armor: chest plate, belly band, belt + buckle, back hump, shoulder pauldrons with spikes
	rig.attach("chest", Mk.box(Vector3(1.0, 0.55, 0.12), iron, Vector3(0, 0.45, -0.42)))
	rig.attach("chest", Mk.box(Vector3(0.7, 0.08, 0.14), rust, Vector3(0, 0.62, -0.47)))
	rig.attach("chest", Mk.box(Vector3(0.9, 0.5, 0.35), bm, Vector3(0, 0.75, 0.35)))
	rig.attach("spine", Mk.box(Vector3(1.0, 0.18, 0.75), leather, Vector3(0, 0.1, 0)))
	rig.attach("spine", Mk.box(Vector3(0.22, 0.16, 0.06), rust, Vector3(0, 0.1, -0.39)))
	for side in ["_l", "_r"]:
		rig.attach("shoulder" + side, Mk.box(Vector3(0.62, 0.22, 0.62), iron, Vector3(0, 0.12, 0)))
		for i in 3:
			var sp := Mk.box(Vector3(0.07, 0.24, 0.07), rust, Vector3((i - 1) * 0.17, 0.32, 0))
			rig.attach("shoulder" + side, sp)
		rig.attach("elbow" + side, Mk.box(Vector3(0.38, 0.14, 0.38), iron, Vector3(0, -0.05, 0)))
		rig.attach("knee" + side, Mk.box(Vector3(0.36, 0.2, 0.2), iron, Vector3(0, -0.02, -0.17)))
		rig.attach("hand" + side, Mk.box(Vector3(0.36, 0.1, 0.32), leather, Vector3(0, 0.0, 0)))
	# small head sunk between the shoulders: iron mask with a glowing visor slit
	rig.attach("head", Mk.box(Vector3(0.5, 0.36, 0.5), iron, Vector3(0, 0.27, 0.02)))
	rig.attach("head", Mk.box(Vector3(0.36, 0.05, 0.04), glow, Vector3(0, 0.3, -0.25)))
	rig.attach("head", Mk.box(Vector3(0.06, 0.18, 0.06), rust, Vector3(0, 0.52, 0)))
	# sledgehammer held in the right hand
	rig.part("hammer", "hand_r", Vector3(0, -0.12, 0), Vector3(70, 0, 0))
	_weapon = rig.parts["hammer"]
	rig.attach("hammer", Mk.box(Vector3(0.11, 1.6, 0.11), leather, Vector3(0, -0.55, 0)))
	rig.attach("hammer", Mk.box(Vector3(0.62, 0.42, 0.42), iron, Vector3(0, -1.38, 0)))
	rig.attach("hammer", Mk.box(Vector3(0.66, 0.08, 0.46), rust, Vector3(0, -1.2, 0)))
	rig.attach("hammer", Mk.box(Vector3(0.66, 0.08, 0.46), rust, Vector3(0, -1.56, 0)))
	rig.attach("hammer", Mk.box(Vector3(0.64, 0.1, 0.44), glow, Vector3(0, -1.38, 0)))
	rig.attach("hammer", Mk.box(Vector3(0.16, 0.12, 0.16), rust, Vector3(0, 0.22, 0)))
	rig.step.connect(_on_step)

func _on_step(_side: int) -> void:
	snd("step", -6.0, "land")
	var lp: Node = Game.player   # every peer shakes its own camera
	if lp != null and is_instance_valid(lp):
		var d: float = lp.global_position.distance_to(global_position)
		if d < 10.0:
			lp.add_trauma(0.04 * (1.0 - d / 10.0) * size_mult)

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_slam_cd -= delta
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(5.0, 9.0)
		snd("idle", -6.0)
	match state:
		"chase":
			if dist < SWING_RANGE * maxf(size_mult, 1.0) and absf(to_p.y) < 2.5:
				_set_state("swing_windup")
				snd("windup", 0.0, "windup")
				return Vector3.ZERO
			if _slam_cd <= 0.0 and dist > SLAM_RANGE_MIN and dist < SLAM_RANGE_MAX and is_on_floor():
				_set_state("slam_windup")
				snd("windup", 2.0, "windup")
				return Vector3.ZERO
			return _nav_dir_to(player.global_position, delta) * Tuning.brute_speed
		"swing_windup":
			_windup_glow = state_time / atk(SWING_WINDUP)
			if state_time >= atk(SWING_WINDUP):
				_set_state("swing")
				_swing_hit = false
				snd("attack", 2.0, "brute_swing")
			return Vector3.ZERO
		"swing":
			if not _swing_hit and state_time > 0.08:
				_swing_hit = true
				_impact = 1.0
				var fwd := -global_basis.z
				var tp := player.global_position - global_position
				var reach := (SWING_RANGE + 0.6) * maxf(size_mult, 1.0)
				if tp.length() < reach and fwd.dot(Vector3(tp.x, 0, tp.z).normalized()) > 0.2 and absf(tp.y) < 2.5:
					hurt_player(SWING_DAMAGE)
					player.add_impulse(fwd * 12.0 + Vector3.UP * 5.0)
			if state_time > atk(0.9):
				_set_state("chase")
			return Vector3.ZERO
		"slam_windup":
			_windup_glow = state_time / atk(SLAM_WINDUP)
			var k := clampf(state_time / atk(SLAM_WINDUP), 0.0, 1.0)
			# crouch for the first 30%, then a leap arc
			visual.position.y = 0.0 if k < 0.3 else sin((k - 0.3) / 0.7 * PI) * 1.5
			if state_time >= atk(SLAM_WINDUP):
				visual.position.y = 0.0
				_slam()
				_set_state("slam_recover")
			return Vector3.ZERO
		"slam_recover":
			if state_time > atk(1.0):
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _slam() -> void:
	_slam_cd = randf_range(4.0, 6.0)
	EnemyNet.shockwave({"damage": dmg(SHOCK_DAMAGE), "position": global_position + Vector3.UP * 0.05})
	EnemyNet.event(self, "_slam_fx")
	_slam_fx()

## Slam feedback on every peer (each shakes its own player's camera).
func _slam_fx() -> void:
	_impact = 1.0
	Sfx.play_at("brute_slam", global_position, 4.0)
	Mk.burst(get_tree().current_scene, global_position + Vector3.UP * 0.2, Color(0.8, 0.7, 0.6), 30, 10.0, 0.15, 0.5, Vector3.UP, 80.0)
	var lp: Node = Game.player
	if lp != null and is_instance_valid(lp):
		var d: float = lp.global_position.distance_to(global_position)
		lp.add_trauma(clampf(1.0 - d / 30.0, 0.0, 1.0) * 0.5)

func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	_impact = maxf(0.0, _impact - delta * 2.5)
	rig.smooth = 16.0
	rig.begin()
	match state:
		"swing_windup":
			var w := clampf(state_time / atk(SWING_WINDUP), 0.0, 1.0)
			rig.pose("spine", Vector3(22 * w, -20 * w, 0))
			rig.pose("shoulder_r", Vector3(185 * w, 0, -10 * w))
			rig.pose("elbow_r", Vector3(35 * w, 0, 0))
			rig.pose("shoulder_l", Vector3(40 * w, 0, 25 * w))
			rig.pose_pair("hip", Vector3(15 * w, 0, 0))
			rig.pose_pair("knee", Vector3(-25 * w, 0, 0))
			rig.offset("pelvis", Vector3(0, -0.1 * w, 0))
		"swing":
			rig.smooth = 40.0
			rig.pose("spine", Vector3(-30, 15, 0))
			rig.pose("shoulder_r", Vector3(55, 0, 0))
			rig.pose("elbow_r", Vector3(-5, 0, 0))
			rig.pose("shoulder_l", Vector3(-20, 0, 20))
			rig.pose_pair("hip", Vector3(25, 0, 0))
			rig.pose_pair("knee", Vector3(-40, 0, 0))
			rig.offset("pelvis", Vector3(0, -0.2, 0))
		"slam_windup":
			var k := clampf(state_time / atk(SLAM_WINDUP), 0.0, 1.0)
			if k < 0.3:
				var c := k / 0.3
				rig.offset("pelvis", Vector3(0, -0.35 * c, 0))
				rig.pose_pair("hip", Vector3(55 * c, 0, 0))
				rig.pose_pair("knee", Vector3(-95 * c, 0, 0))
				rig.pose_pair("foot", Vector3(40 * c, 0, 0))
				rig.pose("spine", Vector3(-20 * c, 0, 0))
			else:
				rig.pose_pair("shoulder", Vector3(175, 0, 5))
				rig.pose_pair("elbow", Vector3(20, 0, 0))
				rig.pose("spine", Vector3(15, 0, 0))
				rig.pose_pair("knee", Vector3(-35, 0, 0))
		"slam_recover":
			var r := 1.0 - clampf(state_time / atk(1.0), 0.0, 1.0)
			rig.offset("pelvis", Vector3(0, -0.3 * r, 0))
			rig.pose_pair("hip", Vector3(45 * r, 0, 0))
			rig.pose_pair("knee", Vector3(-80 * r, 0, 0))
			rig.pose_pair("shoulder", Vector3(60 * r, 0, 0))
			rig.pose("spine", Vector3(-35 * r, 0, 0))
		"stagger":
			rig.pose("spine", Vector3(30, 0, -15))
			rig.pose("head", Vector3(25, 0, 0))
			rig.pose_pair("shoulder", Vector3(-25, 0, 40))
			rig.offset("pelvis", Vector3(0, -0.1, 0.1))
		_:
			rig.walk(delta, spd, Tuning.brute_speed, 0.7)
			rig.idle(1.0 - clampf(spd / Tuning.brute_speed, 0.0, 1.0))
			# heavy shoulders roll, hammer hangs low in the right hand
			rig.pose("shoulder_r", Vector3(10, 0, 8))
			rig.pose("shoulder_l", Vector3(0, 0, -6))
			rig.pose("chest", Vector3(0, sin(rig.walk_phase) * 8.0 * clampf(spd, 0.0, 1.0), 0))
	rig.apply(delta)

## Counter window: late swing windup.
func is_parryable() -> bool:
	return state == "swing_windup" and state_time > atk(SWING_WINDUP) * 0.45

func parried(dir: Vector3) -> void:
	visual.position.y = 0.0
	super.parried(dir)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
