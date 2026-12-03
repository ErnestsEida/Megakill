extends BossBase
## THE BRUTE KING: a crowned giant with a huge hammer.
##   Hammer combo (close): 2-3 swings, each with a glowing wind-up you can PARRY (staggers him).
##   Leap slam (mid/far): marks your position with a red ring, leaps there, lands with a shockwave
##     (phase 2: a second, then third ring follows - jump each one).
##   Charge: stamps and glows, then barrels straight at you. Dodge it and he slams into the wall
##     and is stunned (takes extra damage).
##   Phase 2 (50%): roars, raises 3 husks, faster combos. Phase 3 (20%): enraged - faster everything.

const HUSK := preload("res://scripts/enemies/husk.gd")
const WALK_SPEED := 4.2
const SWING_RANGE := 5.5
const SWING_DAMAGE := 32.0
const SHOCK_DAMAGE := 28.0
const CHARGE_SPEED := 22.0
const CHARGE_DAMAGE := 34.0

var _combo_left := 0
var _swing_hit := false
var _slam_cd := 4.0
var _charge_cd := 7.0
var _leap_from := Vector3.ZERO
var _leap_to := Vector3.ZERO
var _leap_time := 0.9
var _waves_left := 0
var _charge_dir := Vector3.FORWARD
var _charge_hit := false
var _charge_hits: Array = []
var _hammer: Node3D
var _crown_mat: StandardMaterial3D
var _impact := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO

func _init() -> void:
	super._init()
	enemy_id = "brute_king"
	boss_name = "THE BRUTE KING"
	max_hp = 70.0
	body_height = 4.2
	head_radius = 0.48
	body_radius = 1.0
	hit_radius = 1.2
	move_speed = WALK_SPEED
	body_color = Color(0.3, 0.26, 0.28)
	head_color = Color(0.85, 0.65, 0.4)
	phase_thresholds = [0.5, 0.2]

func _ready() -> void:
	super._ready()
	_last_pos = global_position

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var iron := Mk.mat(Color(0.2, 0.2, 0.23))
	var rust := Mk.mat(Color(0.45, 0.24, 0.13))
	var cloth := Mk.mat(Color(0.45, 0.05, 0.06))
	var glow := Mk.mat(Color(1.0, 0.45, 0.1), 3.0)
	_crown_mat = StandardMaterial3D.new()
	_crown_mat.albedo_color = Color(1.0, 0.78, 0.2)
	_crown_mat.metallic = 0.9
	_crown_mat.roughness = 0.3
	_crown_mat.emission_enabled = true
	_crown_mat.emission = Color(1.0, 0.6, 0.1)
	_crown_mat.emission_energy_multiplier = 0.6
	rig = Rig.new()
	visual.add_child(rig)
	Rig.build_biped(rig, {"height": 3.9, "shoulder_w": 0.95, "hip_w": 0.45, "torso": Vector3(1.9, 1.25, 1.15),
		"limb": 0.44, "head_r": 0.36, "body": bm, "head": hm, "accent": iron, "hunch": 16.0})
	# armour: breastplate with a glowing furnace core, ribbed belly, belt, spiked pauldrons
	rig.attach("chest", Mk.box(Vector3(1.6, 0.85, 0.16), iron, Vector3(0, 0.6, -0.6)))
	rig.attach("chest", Mk.box(Vector3(0.45, 0.35, 0.1), glow, Vector3(0, 0.62, -0.7)))
	for i in 3:
		rig.attach("chest", Mk.box(Vector3(1.4 - i * 0.1, 0.06, 0.14), rust, Vector3(0, 0.15 + i * 0.12, -0.62)))
	rig.attach("chest", Mk.box(Vector3(1.4, 0.7, 0.5), bm, Vector3(0, 1.05, 0.5)))           # back hump
	rig.attach("spine", Mk.box(Vector3(1.5, 0.26, 1.05), Mk.mat(Color(0.25, 0.15, 0.08)), Vector3(0, 0.12, 0)))
	rig.attach("spine", Mk.box(Vector3(0.36, 0.3, 0.1), _crown_mat, Vector3(0, 0.12, -0.56)))   # gold buckle
	for s in ["_l", "_r"]:
		rig.attach("shoulder" + s, Mk.box(Vector3(0.95, 0.32, 0.95), iron, Vector3(0, 0.18, 0)))
		for i in 4:
			rig.attach("shoulder" + s, Mk.box(Vector3(0.1, 0.42, 0.1), rust, Vector3((i - 1.5) * 0.22, 0.5, 0)))
		rig.attach("elbow" + s, Mk.box(Vector3(0.55, 0.22, 0.55), iron, Vector3(0, -0.08, 0)))
		rig.attach("knee" + s, Mk.box(Vector3(0.55, 0.32, 0.3), iron, Vector3(0, -0.02, -0.26)))
		rig.attach("hand" + s, Mk.box(Vector3(0.55, 0.16, 0.5), iron, Vector3(0, 0, 0)))
		rig.attach("foot" + s, Mk.box(Vector3(0.5, 0.14, 0.7), iron, Vector3(0, 0.06, -0.12)))
	# cape hanging from the shoulders
	rig.part("cape", "chest", Vector3(0, 1.2, 0.62), Vector3(8, 0, 0))
	rig.attach("cape", Mk.box(Vector3(1.8, 2.3, 0.06), cloth, Vector3(0, -1.15, 0)))
	# head: iron helm with glowing slit, beard of chains, and a crown
	rig.attach("head", Mk.box(Vector3(0.72, 0.6, 0.72), iron, Vector3(0, 0.36, 0.02)))
	rig.attach("head", Mk.box(Vector3(0.52, 0.07, 0.05), glow, Vector3(0, 0.4, -0.35)))
	for i in 5:
		rig.attach("head", Mk.box(Vector3(0.05, 0.3, 0.05), rust, Vector3((i - 2) * 0.12, 0.0, -0.32)))
	rig.attach("head", Mk.box(Vector3(0.8, 0.14, 0.8), _crown_mat, Vector3(0, 0.72, 0)))
	for i in 6:
		var a := TAU * i / 6.0
		rig.attach("head", Mk.box(Vector3(0.1, 0.28, 0.1), _crown_mat, Vector3(cos(a) * 0.35, 0.9, sin(a) * 0.35)))
	# the hammer
	rig.part("hammer", "hand_r", Vector3(0, -0.15, 0), Vector3(70, 0, 0))
	_hammer = rig.parts["hammer"]
	rig.attach("hammer", Mk.box(Vector3(0.16, 2.6, 0.16), Mk.mat(Color(0.25, 0.15, 0.08)), Vector3(0, -0.9, 0)))
	rig.attach("hammer", Mk.box(Vector3(1.05, 0.75, 0.75), iron, Vector3(0, -2.3, 0)))
	rig.attach("hammer", Mk.box(Vector3(1.1, 0.12, 0.8), rust, Vector3(0, -2.0, 0)))
	rig.attach("hammer", Mk.box(Vector3(1.1, 0.12, 0.8), rust, Vector3(0, -2.6, 0)))
	rig.attach("hammer", Mk.box(Vector3(1.08, 0.18, 0.78), glow, Vector3(0, -2.3, 0)))
	rig.attach("hammer", Mk.box(Vector3(0.24, 0.24, 0.24), _crown_mat, Vector3(0, 0.38, 0)))
	rig.step.connect(_on_step)

func _on_step(_s: int) -> void:
	snd("step", -2.0, "")
	bsnd("land", -6.0, "")
	var lp: Node = Game.player   # runs on every peer (puppets animate too)
	if lp != null and is_instance_valid(lp):
		var d: float = lp.global_position.distance_to(global_position)
		if d < 16.0:
			lp.add_trauma(0.08 * (1.0 - d / 16.0))

## Impact feedback on every peer: sound, burst, and camera shake for the local player.
func _quake(at: Vector3, vol: float, trauma: float, burst := 0, dir := Vector3.UP, spread := 80.0) -> void:
	if not net_puppet:
		EnemyNet.event(self, "_quake", [at, vol, trauma, burst, dir, spread])
	_impact = 1.0
	bsnd("boss_slam", vol, "brute_slam")
	if burst > 0:
		Mk.burst(get_tree().current_scene, at, Color(0.8, 0.7, 0.6), burst, 10.0 + burst * 0.08, 0.15, 0.6, dir, spread)
	var lp: Node = Game.player
	if trauma > 0.0 and lp != null and is_instance_valid(lp):
		var d: float = (lp.global_position - global_position).length()
		lp.add_trauma(trauma if trauma < 0.5 else clampf(1.0 - d / 35.0, 0.0, 1.0) * trauma)

# ------------------------------------------------------------------ AI
func _on_phase(n: int) -> void:
	attack_speed_mult *= 1.2 if n == 2 else 1.25
	speed_mult *= 1.15
	if n == 2:
		_raise_husks(3)
	_crown_mat.emission_energy_multiplier = 2.0 * n

func _raise_husks(count: int) -> void:
	var scene := get_tree().current_scene
	for i in count:
		var a := TAU * i / count + randf() * 0.5
		var pos := global_position + Vector3(cos(a) * 4.5, 0.3, sin(a) * 4.5)
		var h: Node
		if scene.has_method("spawn_enemy"):
			h = scene.spawn_enemy(HUSK, pos, [])
		else:
			h = HUSK.new()
			h.position = pos
			scene.add_child(h)
		EnemyNet.event(self, "_summon_fx", [pos])
		_summon_fx(pos)

func _summon_fx(pos: Vector3) -> void:
	Mk.burst(get_tree().current_scene, pos + Vector3.UP, Color(1.0, 0.4, 0.1), 20, 6.0, 0.1, 0.5, Vector3.UP, 120.0, -5.0)

func _boss_ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_slam_cd -= delta
	_charge_cd -= delta
	var flat := Vector3(to_p.x, 0, to_p.z)
	var dir_p := flat.normalized() if flat.length() > 0.01 else -global_basis.z
	match state:
		"chase":
			if dist < SWING_RANGE and absf(to_p.y) < 3.5:
				_combo_left = 2 if phase == 1 else 3
				_start_swing()
				return Vector3.ZERO
			if _charge_cd <= 0.0 and dist > 8.0 and dist < 30.0 and is_on_floor() and has_los_to_player(global_position + Vector3.UP * 2.0):
				_set_state("charge_windup")
				snd("windup", 4.0, "windup")
				return Vector3.ZERO
			if _slam_cd <= 0.0 and dist > 6.0 and is_on_floor():
				_waves_left = phase
				_start_leap()
				return Vector3.ZERO
			# stuck on geometry for a while -> leap at the player
			var moved := global_position.distance_to(_last_pos)
			_last_pos = global_position
			_stuck_t = _stuck_t + delta if moved < 0.01 else 0.0
			if _stuck_t > 1.2 and is_on_floor():
				_stuck_t = 0.0
				_waves_left = 1
				_start_leap()
				return Vector3.ZERO
			return _nav_dir_to(player.global_position, delta) * WALK_SPEED
		"swing_windup":
			var wt := atk(0.7 if _combo_left > 1 else 0.85)
			_windup_glow = clampf(state_time / wt, 0.0, 1.0)
			if state_time >= wt:
				_set_state("swing")
				_swing_hit = false
				snd("attack", 4.0, "brute_swing")
			# creep toward the player during the wind-up
			return dir_p * WALK_SPEED * 0.35
		"swing":
			if not _swing_hit and state_time > 0.08:
				_swing_hit = true
				var fwd := -global_basis.z
				for pl in EnemyNet.players_alive():   # co-op: the swing hits whoever is in front
					var tp: Vector3 = pl.global_position - global_position
					if tp.length() < SWING_RANGE + 1.0 and fwd.dot(Vector3(tp.x, 0, tp.z).normalized()) > 0.1 and absf(tp.y) < 3.5:
						EnemyNet.hurt(self, pl, SWING_DAMAGE, "brute_king")
						pl.add_impulse(fwd * 14.0 + Vector3.UP * 6.0)
				if _combo_left <= 1:
					# combo finisher: overhead smash makes a small shockwave
					_shockwave(global_position + fwd * 2.5, 14.0)
				_quake(global_position, -2.0, 0.25)
			if state_time > atk(0.45):
				_combo_left -= 1
				if _combo_left > 0:
					_start_swing()
				else:
					_slam_cd = maxf(_slam_cd, 1.5)
					_set_state("recover")
			return Vector3.ZERO
		"leap_windup":
			_windup_glow = clampf(state_time / atk(0.7), 0.0, 1.0)
			if state_time >= atk(0.7):
				_leap_from = global_position
				_set_state("leap")
				_knock.y = Tuning.gravity * _leap_time * 0.5
			return Vector3.ZERO
		"leap":
			var h := _leap_to - _leap_from
			h.y = 0.0
			if state_time > 0.15 and is_on_floor():
				_land()
				return Vector3.ZERO
			if state_time > 2.0:
				_land()
				return Vector3.ZERO
			return h / _leap_time
		"leap_recover":
			if state_time > atk(0.55):
				if _waves_left > 0:
					_waves_left -= 1
					_shockwave(global_position, 30.0)
					_quake(global_position, 0.0, 0.0)
					state_time = 0.0
				else:
					_slam_cd = randf_range(5.0, 7.0) / (1.0 + 0.25 * (phase - 1))
					_set_state("recover")
			return Vector3.ZERO
		"charge_windup":
			_windup_glow = clampf(state_time / atk(0.9), 0.0, 1.0)
			_charge_dir = dir_p
			if state_time >= atk(0.9):
				_charge_hit = false
				_charge_hits.clear()
				_set_state("charge")
				bsnd("boss_roar", 0.0, "brute_swing", true)
			return Vector3.ZERO
		"charge":
			for pl in EnemyNet.players_alive():   # co-op: trample every player in the path (once each)
				if pl in _charge_hits:
					continue
				var tp: Vector3 = pl.global_position - global_position
				if Vector2(tp.x, tp.z).length() < 2.2 and absf(tp.y) < 3.0:
					_charge_hit = true
					_charge_hits.append(pl)
					EnemyNet.hurt(self, pl, CHARGE_DAMAGE, "brute_king")
					pl.add_impulse(_charge_dir * 20.0 + Vector3.UP * 8.0)
			if state_time > 0.15 and is_on_wall():
				# slammed into a wall: dazed and vulnerable
				_quake(global_position + Vector3.UP * 2.0 + _charge_dir * 1.2, 2.0, 0.4, 40, -_charge_dir, 70.0)
				damage_taken_mult = _base_dtm * 1.5
				_set_state("dazed")
				return Vector3.ZERO
			if state_time > 1.4:
				_charge_cd = randf_range(7.0, 10.0)
				_set_state("recover")
				return Vector3.ZERO
			return _charge_dir * CHARGE_SPEED
		"dazed":
			_windup_glow = 0.0
			if state_time > 2.0:
				damage_taken_mult = _base_dtm
				_charge_cd = randf_range(7.0, 10.0)
				_set_state("chase")
			return Vector3.ZERO
		"recover":
			if state_time > atk(0.7):
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _start_swing() -> void:
	_set_state("swing_windup")
	snd("windup", 2.0, "windup")

func _start_leap() -> void:
	_set_state("leap_windup")
	snd("windup", 4.0, "windup")
	# land where the player is now (clamped so we don't leap off the map)
	var b := bounds()
	_leap_to = player.global_position
	_leap_to.x = clampf(_leap_to.x, b.position.x + 2.0, b.end.x - 2.0)
	_leap_to.z = clampf(_leap_to.z, b.position.z + 2.0, b.end.z - 2.0)
	_leap_to.y = ground_y(_leap_to)
	var d := Vector2(_leap_to.x - global_position.x, _leap_to.z - global_position.z).length()
	_leap_time = clampf(d / 22.0, 0.6, 1.1)
	ground_marker(_leap_to, 3.0, atk(0.7) + _leap_time, Color(1.0, 0.2, 0.05))

func _land() -> void:
	_shockwave(global_position, 30.0)
	_quake(global_position + Vector3.UP * 0.3, 4.0, 0.7, 50)
	for pl in EnemyNet.players_alive():   # co-op: landing on anyone hurts them
		var tp: Vector3 = pl.global_position - global_position
		if Vector2(tp.x, tp.z).length() < 3.2 and absf(tp.y) < 2.5:
			EnemyNet.hurt(self, pl, SHOCK_DAMAGE, "brute_king")
	_set_state("leap_recover")

func _shockwave(pos: Vector3, max_r: float) -> void:
	EnemyNet.shockwave({"damage": dmg(SHOCK_DAMAGE), "max_radius": max_r,
		"position": Vector3(pos.x, ground_y(pos) + 0.05, pos.z)})

func is_parryable() -> bool:
	return state == "swing_windup" and state_time > atk(0.7 if _combo_left > 1 else 0.85) * 0.45

func parried(dir: Vector3) -> void:
	_combo_left = 0
	visual.position.y = 0.0
	super.parried(dir)

func _should_face_player() -> bool:
	return state not in ["intro", "charge", "leap", "dazed"]

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	_impact = maxf(0.0, _impact - delta * 2.5)
	rig.smooth = 14.0
	rig.begin()
	match state:
		"intro", "phase":
			var w := 0.5 + 0.5 * sin(state_time * 9.0)
			rig.pose("spine", Vector3(-25, 0, 0))
			rig.pose("head", Vector3(-30, 0, 0))
			rig.pose_pair("shoulder", Vector3(30, 0, 60 + 15 * w))
			rig.pose_pair("elbow", Vector3(40, 0, 0))
			rig.pose("cape", Vector3(-15 * w, 0, 0))
		"swing_windup":
			var wt := atk(0.7 if _combo_left > 1 else 0.85)
			var w := clampf(state_time / wt, 0.0, 1.0)
			var alt := _combo_left % 2 == 0
			rig.pose("spine", Vector3(20 * w, (-25 if alt else 25) * w, 0))
			rig.pose("shoulder_r", Vector3(185 * w, 0, (-15 if alt else 15) * w))
			rig.pose("elbow_r", Vector3(30 * w, 0, 0))
			rig.pose("shoulder_l", Vector3(50 * w, 0, 25 * w))
			rig.pose_pair("knee", Vector3(-25 * w, 0, 0))
			rig.offset("pelvis", Vector3(0, -0.15 * w, 0))
		"swing":
			rig.smooth = 40.0
			rig.pose("spine", Vector3(-35, 10, 0))
			rig.pose("shoulder_r", Vector3(50, 0, 0))
			rig.pose("shoulder_l", Vector3(-20, 0, 20))
			rig.pose_pair("hip", Vector3(25, 0, 0))
			rig.pose_pair("knee", Vector3(-40, 0, 0))
			rig.offset("pelvis", Vector3(0, -0.3, 0))
		"leap_windup":
			var c := clampf(state_time / atk(0.7), 0.0, 1.0)
			rig.offset("pelvis", Vector3(0, -0.6 * c, 0))
			rig.pose_pair("hip", Vector3(55 * c, 0, 0))
			rig.pose_pair("knee", Vector3(-100 * c, 0, 0))
			rig.pose_pair("foot", Vector3(40 * c, 0, 0))
			rig.pose_pair("shoulder", Vector3(-30 * c, 0, 20 * c))
		"leap":
			rig.pose_pair("shoulder", Vector3(175, 0, 5))
			rig.pose_pair("elbow", Vector3(25, 0, 0))
			rig.pose("spine", Vector3(20, 0, 0))
			rig.pose_pair("knee", Vector3(-45, 0, 0))
			rig.pose("cape", Vector3(-40, 0, 0))
		"leap_recover", "recover":
			var r := 1.0 - clampf(state_time / atk(0.6), 0.0, 1.0)
			rig.offset("pelvis", Vector3(0, -0.45 * r, 0))
			rig.pose_pair("hip", Vector3(45 * r, 0, 0))
			rig.pose_pair("knee", Vector3(-80 * r, 0, 0))
			rig.pose_pair("shoulder", Vector3(60 * r, 0, 0))
			rig.pose("spine", Vector3(-35 * r, 0, 0))
		"charge_windup":
			var c := clampf(state_time / atk(0.9), 0.0, 1.0)
			# stamping in place, head down, hammer dragged behind
			rig.pose("spine", Vector3(-35 * c, 0, 0))
			rig.pose("head", Vector3(-20 * c, 0, 0))
			rig.pose("shoulder_r", Vector3(-40 * c, 0, 20))
			rig.pose("shoulder_l", Vector3(60 * c, 0, -30))
			rig.pose("hip_l", Vector3(sin(state_time * 18.0) * 25.0 * c, 0, 0))
		"charge":
			rig.walk(delta, CHARGE_SPEED, CHARGE_SPEED, 1.4)
			rig.pose("spine", Vector3(-40, 0, 0))
			rig.pose("head", Vector3(-15, 0, 0))
			rig.pose("shoulder_l", Vector3(70, 0, -40))
			rig.pose("cape", Vector3(-50, 0, 0))
		"dazed":
			var wob := sin(state_time * 6.0)
			rig.pose("spine", Vector3(30, wob * 15, wob * 10))
			rig.pose("head", Vector3(30, wob * 25, 0))
			rig.pose_pair("shoulder", Vector3(-20, 0, 35))
			rig.offset("pelvis", Vector3(0, -0.3, 0.2))
		"stagger":
			rig.pose("spine", Vector3(30, 0, -15))
			rig.pose("head", Vector3(25, 0, 0))
			rig.pose_pair("shoulder", Vector3(-25, 0, 40))
		_:
			rig.walk(delta, spd, WALK_SPEED, 0.6)
			rig.idle(1.0 - clampf(spd / WALK_SPEED, 0.0, 1.0))
			rig.pose("shoulder_r", Vector3(10, 0, 8))
			rig.pose("cape", Vector3(-spd * 2.0 + sin(Time.get_ticks_msec() * 0.002) * 4.0, 0, 0))
	rig.offset("pelvis", Vector3(0, -0.15 * _impact, 0))
	rig.apply(delta)
