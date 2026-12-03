extends BossBase
## THE MIRROR: a rival that moves like the player. Circle-strafes, dashes, jumps and wall-jumps,
## shoots a revolver (fast parryable bolts), does a coin trick (tosses a coin, shoots it, the shot
## ricochets at you from the coin) and blasts a shotgun up close. Phase 2: slide-kicks (parry it!)
## and dashes more. Phase 3: double coins, faster everything.

const RUN_SPEED := 12.0
const DASH_SPEED := 36.0
const DASH_TIME := 0.18
const SLIDE_SPEED := 24.0
const SHOT_SPEED := 55.0
const SHOT_DAMAGE := 14.0
const RICO_SPEED := 70.0
const RICO_DAMAGE := 16.0
const PELLET_SPEED := 42.0
const PELLET_DAMAGE := 6.0
const KICK_DAMAGE := 22.0

var _strafe := 1.0
var _strafe_t := 2.0
var _dash_cd := 2.5
var _jump_cd := 3.0
var _attack_cd := 1.2
var _mv := Vector3.ZERO          # momentum from dashes / wall jumps (decays)
var _dash_left := 0.0
var _wall_jumps := 2
var _coins: Array = []           # [{node, vel}]
var _kick_hit := false
var _kick_dir := Vector3.FORWARD
var _muzzle: Node3D
var _revolver: Node3D
var _shotgun: Node3D
var _coin_hand: Node3D
var _trail_t := 0.0
var _wing_mat: StandardMaterial3D
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO

func _init() -> void:
	super._init()
	enemy_id = "mirror"
	boss_name = "THE MIRROR"
	max_hp = 50.0
	body_height = 2.08
	head_radius = 0.24
	body_radius = 0.42
	hit_radius = 0.5
	move_speed = RUN_SPEED
	body_color = Color(0.75, 0.78, 0.85)
	head_color = Color(0.95, 0.25, 0.2)
	phase_thresholds = [0.6, 0.25]

func _ready() -> void:
	super._ready()
	_last_pos = global_position

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	bm.metallic = 0.85
	bm.roughness = 0.25
	var dark := Mk.mat(Color(0.12, 0.12, 0.15))
	var red := Mk.mat(Color(0.9, 0.12, 0.1), 2.2)
	var gold := Mk.mat(Color(1.0, 0.8, 0.25), 1.2)
	_wing_mat = StandardMaterial3D.new()
	_wing_mat.albedo_color = Color(1.0, 0.25, 0.15)
	_wing_mat.emission_enabled = true
	_wing_mat.emission = Color(1.0, 0.25, 0.15)
	_wing_mat.emission_energy_multiplier = 1.5
	rig = Rig.new()
	visual.add_child(rig)
	Rig.build_biped(rig, {"height": 1.95, "shoulder_w": 0.36, "hip_w": 0.15, "torso": Vector3(0.52, 0.5, 0.3),
		"limb": 0.13, "head_r": 0.2, "body": bm, "head": dark, "accent": dark, "hunch": 4.0})
	# sleek armour: chest core, abdomen plates, collar, knee/elbow guards
	rig.attach("chest", Mk.box(Vector3(0.18, 0.18, 0.05), red, Vector3(0, 0.3, -0.17)))           # core light
	rig.attach("chest", Mk.box(Vector3(0.56, 0.08, 0.34), dark, Vector3(0, 0.02, 0)))
	rig.attach("chest", Mk.box(Vector3(0.4, 0.1, 0.1), bm, Vector3(0, 0.52, -0.05)))               # collar
	rig.attach("spine", Mk.box(Vector3(0.38, 0.06, 0.28), dark, Vector3(0, 0.05, 0)))
	rig.attach("spine", Mk.box(Vector3(0.34, 0.05, 0.26), dark, Vector3(0, 0.14, 0)))
	# head: smooth helmet with a red visor and a fin
	rig.attach("head", Mk.box(Vector3(0.3, 0.12, 0.05), hm, Vector3(0, 0.22, -0.18)))             # visor (weak point glow)
	rig.attach("head", Mk.box(Vector3(0.04, 0.16, 0.3), bm, Vector3(0, 0.42, 0.02)))              # fin
	rig.attach("head", Mk.box(Vector3(0.34, 0.28, 0.32), bm, Vector3(0, 0.2, 0.03)))
	for s in ["_l", "_r"]:
		rig.attach("knee" + s, Mk.box(Vector3(0.16, 0.14, 0.12), bm, Vector3(0, 0, -0.08)))
		rig.attach("elbow" + s, Mk.box(Vector3(0.14, 0.12, 0.14), bm, Vector3(0, 0, 0)))
		rig.attach("foot" + s, Mk.box(Vector3(0.12, 0.05, 0.2), red, Vector3(0, 0.02, -0.1)))  # glowing soles
	# wings: three blades each, pivoting from the back
	for s in [-1, 1]:
		var nm := "wing_l" if s < 0 else "wing_r"
		rig.part(nm, "chest", Vector3(s * 0.18, 0.38, 0.17), Vector3(0, 0, s * 20.0))
		for i in 3:
			var blade := Mk.box(Vector3(0.05, 0.62 - i * 0.12, 0.03), _wing_mat, Vector3(s * (0.12 + i * 0.12), -0.15 - i * 0.03, 0.02))
			blade.rotation_degrees.z = s * (55.0 + i * 15.0)
			rig.attach(nm, blade)
		rig.attach(nm, Mk.box(Vector3(0.12, 0.12, 0.08), dark, Vector3(0, 0, 0)))
	# right hand: revolver (default) and a shotgun (shown during shotgun attacks)
	rig.part("gun", "hand_r", Vector3(0, -0.12, -0.02), Vector3(-90, 0, 0))
	_revolver = Node3D.new()
	rig.attach("gun", _revolver)
	_revolver.add_child(Mk.box(Vector3(0.05, 0.06, 0.32), bm, Vector3(0, 0, -0.12)))
	_revolver.add_child(Mk.box(Vector3(0.09, 0.09, 0.1), dark, Vector3(0, 0, 0.04)))
	_revolver.add_child(Mk.box(Vector3(0.05, 0.14, 0.06), dark, Vector3(0, -0.08, 0.08)))
	_revolver.add_child(Mk.box(Vector3(0.02, 0.02, 0.06), red, Vector3(0, 0.045, -0.24)))
	_shotgun = Node3D.new()
	rig.attach("gun", _shotgun)
	_shotgun.add_child(Mk.box(Vector3(0.08, 0.08, 0.55), bm, Vector3(0, 0, -0.2)))
	_shotgun.add_child(Mk.box(Vector3(0.1, 0.09, 0.18), Mk.mat(Color(0.45, 0.22, 0.1)), Vector3(0, -0.04, -0.2)))
	_shotgun.add_child(Mk.box(Vector3(0.08, 0.14, 0.2), dark, Vector3(0, -0.05, 0.12)))
	_shotgun.visible = false
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0, 0, -0.45)
	rig.attach("gun", _muzzle)
	# left hand: a coin between the fingers
	_coin_hand = Mk.cylinder(0.06, 0.015, gold, Vector3(0, -0.12, 0))
	rig.attach("hand_l", _coin_hand)
	rig.step.connect(func(_s): snd("step", -10.0, ""))

# ------------------------------------------------------------------ AI
func _on_phase(n: int) -> void:
	attack_speed_mult *= 1.2
	speed_mult *= 1.1
	_attack_cd = 0.6
	if n >= 3:
		_wing_mat.emission_energy_multiplier = 4.0

func _boss_ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_update_coins(delta)
	_dash_cd -= delta
	_jump_cd -= delta
	_attack_cd -= delta
	_strafe_t -= delta
	_mv = _mv.move_toward(Vector3.ZERO, 40.0 * delta)
	if is_on_floor():
		_wall_jumps = 2
	var flat := Vector3(to_p.x, 0, to_p.z)
	var dir_p := flat.normalized() if flat.length() > 0.01 else -global_basis.z
	var eye := global_position + Vector3.UP * 1.7
	var los := has_los_to_player(eye)

	match state:
		"chase":
			# --- attacks
			if _attack_cd <= 0.0 and los:
				if dist < 7.0:
					_begin("shotgun_windup")
					return _strafe_move(dir_p, dist, delta) * 0.3
				if phase >= 2 and dist > 4.0 and dist < 13.0 and randf() < 0.35 and is_on_floor():
					_begin("kick_windup")
					return Vector3.ZERO
				if randf() < (0.3 + 0.15 * phase):
					_begin("coin_windup")
				else:
					_begin("shot_windup")
				return _strafe_move(dir_p, dist, delta) * 0.4
			# --- movement tricks
			if _dash_cd <= 0.0:
				_dash_cd = randf_range(1.6, 3.0) / (1.0 + 0.3 * (phase - 1))
				var side := dir_p.cross(Vector3.UP) * (1.0 if randf() > 0.5 else -1.0)
				var d := (side + dir_p * clampf((dist - 11.0) * 0.1, -0.6, 0.6)).normalized()
				_mv = d * DASH_SPEED
				_dash_left = DASH_TIME
				_trail_t = DASH_TIME
				snd("attack", -8.0, "dash")
			if _jump_cd <= 0.0 and is_on_floor():
				_jump_cd = randf_range(2.0, 4.0)
				_knock.y = 12.0
			# wall-jump off walls while airborne
			if not is_on_floor() and is_on_wall() and _wall_jumps > 0 and velocity.y < 2.0:
				_wall_jumps -= 1
				var n := get_wall_normal()
				n.y = 0.0
				_mv = n.normalized() * 16.0 + dir_p * 4.0
				_knock.y = 11.0
				snd("step", -4.0, "jump")
			_unstick(delta, dist)
			var base := _strafe_move(dir_p, dist, delta) if los and dist < 26.0 else _nav_dir_to(player.global_position, delta) * RUN_SPEED
			return base + _mv
		"shot_windup":
			_windup_glow = clampf(state_time / atk(0.45), 0.0, 1.0)
			if state_time >= atk(0.45):
				_fire_revolver(1 if phase < 3 else 2)
				_recover(0.35)
			return _strafe_move(dir_p, dist, delta) * 0.4 + _mv
		"coin_windup":
			# toss the coin(s), then aim at them
			if state_time < 0.05 and _coins.size() == 0:
				_toss_coin(dir_p)
				if phase >= 3:
					_toss_coin(dir_p)
			_windup_glow = clampf(state_time / atk(0.75), 0.0, 1.0)
			if state_time >= atk(0.75):
				_shoot_coins()
				_recover(0.4)
			return _strafe_move(dir_p, dist, delta) * 0.3 + _mv
		"shotgun_windup":
			_shotgun.visible = true
			_revolver.visible = false
			_windup_glow = clampf(state_time / atk(0.55), 0.0, 1.0)
			if state_time >= atk(0.55):
				_fire_shotgun(dir_p)
				# hop back after the blast like a player would
				_mv = -dir_p * 22.0
				_recover(0.5)
			return Vector3.ZERO + _mv
		"kick_windup":
			_windup_glow = clampf(state_time / atk(0.45), 0.0, 1.0)
			_kick_dir = dir_p
			if state_time >= atk(0.45):
				_kick_hit = false
				_set_state("kick")
				snd("attack", 0.0, "dash")
			return Vector3.ZERO
		"kick":
			if not _kick_hit:
				for pl in EnemyNet.players_alive():   # co-op: kicks whichever player it slides into
					if (pl.global_position - global_position).length() < 1.8:
						_kick_hit = true
						EnemyNet.hurt(self, pl, KICK_DAMAGE, "mirror")
						pl.add_impulse(_kick_dir * 14.0 + Vector3.UP * 6.0)
						break
			if state_time > 0.7 or is_on_wall():
				_recover(0.45)
			return _kick_dir * SLIDE_SPEED
		"recover":
			if state_time >= _recover_time:
				_shotgun.visible = false
				_revolver.visible = true
				_attack_cd = atk(randf_range(0.7, 1.4))
				_set_state("chase")
			return _strafe_move(dir_p, dist, delta) * 0.6 + _mv
	return Vector3.ZERO

var _recover_time := 0.4

func _begin(s: String) -> void:
	_set_state(s)
	snd("windup", -4.0, "windup")

func _recover(t: float) -> void:
	_recover_time = atk(t)
	_set_state("recover")

func _strafe_move(dir_p: Vector3, dist: float, _delta: float) -> Vector3:
	if _strafe_t <= 0.0:
		_strafe_t = randf_range(1.2, 2.6)
		_strafe *= -1.0
	var lo := 8.0 if phase == 1 else 6.0
	var hi := 16.0 if phase == 1 else 13.0
	var radial := 0.0
	if dist < lo:
		radial = -1.0
	elif dist > hi:
		radial = 1.0
	var side := dir_p.cross(Vector3.UP) * _strafe
	var v := (side + dir_p * radial * 0.8 + _separation()).normalized() * RUN_SPEED
	# don't strafe off ledges: if no floor ahead, flip
	if is_on_floor():
		var ahead := global_position + v.normalized() * 1.5
		var q := PhysicsRayQueryParameters3D.create(ahead + Vector3.UP * 0.5, ahead + Vector3.DOWN * 3.0, Mk.LAYER_WORLD)
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			_strafe *= -1.0
			v = (dir_p * 0.8 - side).normalized() * RUN_SPEED
	return v

## If we haven't moved for a while, jump toward the player (corners, props).
func _unstick(delta: float, dist: float) -> void:
	var moved := global_position.distance_to(_last_pos)
	_last_pos = global_position
	if moved < 0.02 and dist > 4.0:
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	if _stuck_t > 1.0 and is_on_floor():
		_stuck_t = 0.0
		_knock.y = 13.0
		_mv = (player.global_position - global_position).normalized() * 14.0
		_mv.y = 0.0

func _should_face_player() -> bool:
	return state not in ["intro", "kick"]

# ------------------------------------------------------------------ attacks
func _aim_at_player(from: Vector3, speed: float, lead := 0.5) -> Vector3:
	var target := player.global_position + Vector3.UP * 1.0
	var t := from.distance_to(target) / speed
	target += player.velocity * t * lead
	return (target - from).normalized()

func _fire_revolver(count: int) -> void:
	var from := _muzzle.global_position
	for i in count:
		var d := _aim_at_player(from, SHOT_SPEED, 0.5 if i == 0 else 0.0)
		shoot(from, d * SHOT_SPEED, SHOT_DAMAGE, 0.18, Color(1.0, 0.3, 0.2))
	flash(from, Color(1.0, 0.5, 0.3), 3.0, 5.0, 0.06)
	bsnd("shoot", -2.0, "", true)

func _toss_coin(dir_p: Vector3) -> void:
	var pos := global_position + Vector3.UP * 1.5 + dir_p.cross(Vector3.UP) * randf_range(-0.6, 0.6)
	var side := dir_p.cross(Vector3.UP) * randf_range(-3.0, 3.0)
	var vel := Vector3.UP * 9.0 + side + dir_p * 2.0
	EnemyNet.event(self, "_net_coin", [pos, vel])
	_net_coin(pos, vel)
	snd("attack", -10.0, "coin_toss")

## Coin visual on every peer (the ricochet shots themselves are replicated projectiles).
func _net_coin(pos: Vector3, vel: Vector3) -> void:
	var c := Mk.cylinder(0.12, 0.025, Mk.mat(Color(1.0, 0.82, 0.25), 2.5))
	c.rotation_degrees.x = 90.0
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.85, 0.3)
	l.light_energy = 1.5
	l.omni_range = 3.0
	c.add_child(l)
	get_tree().current_scene.add_child(c)
	c.global_position = pos
	_coins.append({"node": c, "vel": vel})
	bsnd("coin_toss", -4.0, "")

func _update_coins(delta: float) -> void:
	for c in _coins:
		var n: Node3D = c["node"]
		if not is_instance_valid(n):
			continue
		c["vel"] += Vector3.DOWN * 16.0 * delta
		n.global_position += c["vel"] * delta
		n.rotate_y(20.0 * delta)

func _shoot_coins() -> void:
	var from := _muzzle.global_position
	for c in _coins:
		var n: Node3D = c["node"]
		if not is_instance_valid(n):
			continue
		# the ricochet: a fast parryable shot from the coin's position
		var d := _aim_at_player(n.global_position, RICO_SPEED, 0.3)
		shoot(n.global_position, d * RICO_SPEED, RICO_DAMAGE, 0.2, Color(1.0, 0.8, 0.25))
	EnemyNet.event(self, "_net_coins_shot", [from])
	_net_coins_shot(from)

## Every peer: tracers to its own coin copies, then they pop.
func _net_coins_shot(from: Vector3) -> void:
	for c in _coins:
		var n: Node3D = c["node"]
		if not is_instance_valid(n):
			continue
		var cp := n.global_position
		Mk.tracer(get_tree().current_scene, from, cp, Color(1.0, 0.85, 0.3), 0.04, 0.12)
		Mk.flash_light(get_tree().current_scene, cp, Color(1.0, 0.9, 0.4), 5.0, 6.0, 0.15)
		bsnd("coin_hit", 0.0, "parry")
		n.queue_free()
	_coins.clear()

func _fire_shotgun(dir_p: Vector3) -> void:
	var from := _muzzle.global_position
	var base := _aim_at_player(from, PELLET_SPEED, 0.2)
	for i in 7:
		var yaw := deg_to_rad(lerpf(-12.0, 12.0, i / 6.0))
		var pitch := deg_to_rad(randf_range(-3.0, 3.0))
		var d := base.rotated(Vector3.UP, yaw)
		d = d.rotated(dir_p.cross(Vector3.UP).normalized(), pitch)
		shoot(from, d * PELLET_SPEED, PELLET_DAMAGE, 0.15, Color(1.0, 0.55, 0.15))
	flash(from, Color(1.0, 0.6, 0.3), 5.0, 7.0, 0.08)
	bsnd("shotgun", 0.0, "", true)

func is_parryable() -> bool:
	return (state == "kick_windup" and state_time > atk(0.45) * 0.4) or (state == "kick" and not _kick_hit)

func parried(dir: Vector3) -> void:
	_mv = Vector3.ZERO
	super.parried(dir)

func die(info: Dictionary) -> void:
	for c in _coins:
		if is_instance_valid(c["node"]):
			c["node"].queue_free()
	_coins.clear()
	super.die(info)

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	if net_puppet:   # co-op: derive the host-side AI visuals from replicated state / speed
		_update_coins(delta)
		if spd > DASH_SPEED * 0.6:
			_trail_t = 0.05
		if state == "shotgun_windup":
			_shotgun.visible = true
			_revolver.visible = false
		elif state == "chase":
			_shotgun.visible = false
			_revolver.visible = true
	_trail_t -= delta
	if _trail_t > 0.0:
		_afterimage()
	rig.smooth = 18.0
	rig.begin()
	var aiming := state in ["shot_windup", "coin_windup", "shotgun_windup", "recover"]
	var airborne := not is_on_floor()
	match state:
		"intro", "phase":
			var w := 0.5 + 0.5 * sin(state_time * 10.0)
			rig.pose_pair("shoulder", Vector3(40, 0, 70 + 20 * w))
			rig.pose("spine", Vector3(-20, 0, 0))
			rig.pose("head", Vector3(-25, 0, 0))
			rig.pose("wing_l", Vector3(0, 0, -25 - 15 * w))
			rig.pose("wing_r", Vector3(0, 0, 25 + 15 * w))
		"kick_windup":
			var k := clampf(state_time / atk(0.45), 0.0, 1.0)
			rig.offset("pelvis", Vector3(0, -0.35 * k, 0))
			rig.pose_pair("hip", Vector3(40 * k, 0, 0))
			rig.pose_pair("knee", Vector3(-80 * k, 0, 0))
			rig.pose("spine", Vector3(-15 * k, 0, 0))
		"kick":
			# feet-first slide
			rig.offset("pelvis", Vector3(0, -0.55, 0))
			rig.pose("spine", Vector3(35, 0, 0))
			rig.pose("hip_l", Vector3(80, 0, 0))
			rig.pose("hip_r", Vector3(60, 0, 0))
			rig.pose("knee_r", Vector3(-50, 0, 0))
			rig.pose_pair("shoulder", Vector3(-30, 0, 30))
		"stagger":
			rig.pose("spine", Vector3(25, 0, -10))
			rig.pose("head", Vector3(20, 0, 0))
			rig.pose_pair("shoulder", Vector3(-20, 0, 45))
		_:
			if airborne:
				rig.pose_pair("hip", Vector3(45, 0, 0))
				rig.pose_pair("knee", Vector3(-70, 0, 0))
				rig.pose("shoulder_l", Vector3(30, 0, 40))
				rig.pose("wing_l", Vector3(0, 0, -30))
				rig.pose("wing_r", Vector3(0, 0, 30))
			else:
				rig.walk(delta, spd, RUN_SPEED, 1.0)
				rig.idle(1.0 - clampf(spd / RUN_SPEED, 0.0, 1.0))
			if _trail_t > 0.0:
				rig.pose("spine", Vector3(-25, 0, 0))
				rig.pose("wing_l", Vector3(0, 0, -45))
				rig.pose("wing_r", Vector3(0, 0, 45))
	if aiming:
		# gun arm points at the player, pitch toward the camera height
		var to_eye := player.camera.global_position - (global_position + Vector3.UP * 1.6) if player else Vector3.FORWARD
		var pitch := rad_to_deg(atan2(to_eye.y, Vector2(to_eye.x, to_eye.z).length()))
		var w := 1.0 if state == "recover" else clampf(_windup_glow * 1.5, 0.0, 1.0)
		rig.pose("shoulder_r", Vector3((90.0 + pitch) * w, 0, 0))
		rig.pose("elbow_r", Vector3(-5.0 * w, 0, 0))
		if state == "shotgun_windup":
			rig.pose("shoulder_l", Vector3(80.0 * w, 0, -30.0 * w))   # support hand on the pump
		if state == "coin_windup" and state_time < 0.3:
			rig.pose("shoulder_l", Vector3(140, 0, 0))                # coin flick
	_coin_hand.visible = state != "coin_windup"
	rig.apply(delta)

func _afterimage() -> void:
	if Engine.get_process_frames() % 3 != 0:
		return
	var ghost := Mk.box(Vector3(0.5, body_height * 0.9, 0.3), Mk.mat(Color(1.0, 0.3, 0.2, 0.35), 1.5, true))
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(ghost)
	ghost.global_position = global_position + Vector3.UP * body_height * 0.45
	ghost.global_rotation = global_rotation
	var tw := ghost.create_tween()
	tw.tween_property(ghost, "scale", Vector3(0.2, 1.0, 0.2), 0.25)
	tw.tween_callback(ghost.queue_free)
