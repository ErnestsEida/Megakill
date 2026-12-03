extends EnemyBase
## Swarmer: tiny buzzing flyer that comes in packs of 3. Darts erratically around the player,
## buzzes (glowing eyes) and dive-bites, then retreats. 0.5 hp: anything kills it.
## Registry spawns one; it brings 2 pack mates with it (mates never spawn more).

const WINDUP := 0.35
const DIVE_SPEED := 18.0
const DIVE_TIME := 0.6
const BITE_DAMAGE := 8.0
const ORBIT_R := 5.5

static var _spawning_mates := false

var is_pack_mate := false
var _attack_cd := 2.0
var _jitter := Vector3.ZERO
var _jitter_t := 0.0
var _orbit := 0.0
var _orbit_dir := 1.0
var _dive_dir := Vector3.FORWARD
var _hit_done := false
var _buzz_t := 1.0

func _init() -> void:
	enemy_id = "swarmer"
	max_hp = 0.5
	body_height = 0.5
	head_radius = 0.0
	body_radius = 0.25
	hit_radius = 0.45
	move_speed = 11.0
	flying = true
	body_color = Color(0.22, 0.28, 0.12)
	head_color = Color(0.9, 1.0, 0.3)

func _ready() -> void:
	if _spawning_mates:
		is_pack_mate = true
	super._ready()
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	_attack_cd = randf_range(1.2, 2.8)
	_orbit = randf() * TAU
	_orbit_dir = 1.0 if randf() > 0.5 else -1.0
	if not is_pack_mate and not is_split_child:
		_spawn_pack.call_deferred()

func _spawn_pack() -> void:
	if dead or not is_inside_tree() or net_puppet or not EnemyNet.authority():
		return   # co-op: the host spawns the pack; mates replicate like any enemy
	var mods: Array = []
	for m in elite_mods:
		if m != "splitting":
			mods.append(m)
	var scene := get_tree().current_scene
	for i in 2:
		var pos := global_position + Vector3(randf_range(-1.5, 1.5), randf_range(-0.5, 0.8), randf_range(-1.5, 1.5))
		_spawning_mates = true
		if scene.has_method("spawn_enemy"):
			scene.spawn_enemy(get_script(), pos, mods)
		else:
			var m: Node3D = get_script().new()
			if not mods.is_empty():
				Elites.prepare(m, mods)
			m.position = pos
			scene.add_child(m)
		_spawning_mates = false

func _build_hitboxes() -> void:
	_add_hitbox(true, SphereShape3D.new(), Vector3(0, body_height * 0.5, 0))

func head_position() -> Vector3:
	return global_position + Vector3.UP * body_height * 0.5

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var wing := StandardMaterial3D.new()
	wing.albedo_color = Color(0.8, 0.9, 0.7, 0.35)
	wing.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wing.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dark := Mk.mat(Color(0.08, 0.08, 0.06))
	rig.part("body", "", Vector3(0, 0.25, 0))
	rig.attach("body", Mk.sphere(0.16, bm, Vector3(0, 0, 0.02)))                    # thorax
	rig.part("abdomen", "body", Vector3(0, -0.02, 0.12))
	var ab := Mk.sphere(0.15, bm, Vector3(0, -0.03, 0.14))
	ab.scale = Vector3(0.85, 0.8, 1.4)
	rig.attach("abdomen", ab)
	rig.attach("abdomen", Mk.box(Vector3(0.2, 0.03, 0.04), Mk.mat(Color(0.9, 0.8, 0.1)), Vector3(0, 0.07, 0.12)))  # stripe
	var sting := Mk.cylinder(0.035, 0.18, dark, Vector3(0, -0.06, 0.36))
	(sting.mesh as CylinderMesh).top_radius = 0.0
	sting.rotation_degrees.x = 100.0
	rig.attach("abdomen", sting)
	rig.part("head", "body", Vector3(0, 0.02, -0.16))
	rig.attach("head", Mk.sphere(0.11, dark, Vector3(0, 0, -0.05)))
	rig.attach("head", Mk.sphere(0.05, hm, Vector3(-0.06, 0.03, -0.12)))            # eyes (glow)
	rig.attach("head", Mk.sphere(0.05, hm, Vector3(0.06, 0.03, -0.12)))
	rig.part("mandible", "head", Vector3(0, -0.05, -0.13))
	rig.attach("mandible", Mk.box(Vector3(0.12, 0.03, 0.08), dark, Vector3(0, 0, -0.03)))
	for side in [-1, 1]:
		var s := "_l" if side < 0 else "_r"
		rig.part("wing" + s, "body", Vector3(side * 0.08, 0.12, 0.0))
		rig.attach("wing" + s, Mk.box(Vector3(0.45, 0.01, 0.16), wing, Vector3(side * 0.23, 0, 0.04)))
		rig.part("leg" + s, "body", Vector3(side * 0.08, -0.1, -0.02))
		rig.attach("leg" + s, Mk.box(Vector3(0.025, 0.18, 0.025), dark, Vector3(0, -0.09, 0)))

# ------------------------------------------------------------------ AI
func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_buzz_t -= delta
	if _buzz_t <= 0.0:
		_buzz_t = randf_range(2.0, 4.0)
		if Sfx.has_sound("swarm_buzz"):
			EnemyNet.sound_at("swarm_buzz", global_position, -12.0)
		else:
			snd("idle", -12.0)
	var target_p := player.global_position + Vector3.UP * 1.0
	match state:
		"chase":
			_attack_cd -= delta
			_jitter_t -= delta
			if _jitter_t <= 0.0:
				_jitter_t = randf_range(0.25, 0.5)
				_jitter = Vector3(randf_range(-1, 1), randf_range(-0.6, 0.6), randf_range(-1, 1)) * 2.5
			_orbit += _orbit_dir * 1.2 * delta
			var goal := player.global_position + Vector3(cos(_orbit) * ORBIT_R, 2.5 + sin(_orbit * 3.0) * 0.8, sin(_orbit) * ORBIT_R) + _jitter
			goal = _clamp_bounds(goal)
			var to_g := goal - global_position
			if _attack_cd <= 0.0 and global_position.distance_to(target_p) < 10.0:
				_set_state("windup")
				snd("windup", -6.0)
				return Vector3.ZERO
			return to_g.normalized() * minf(move_speed, to_g.length() * 4.0) + _separation() * 2.0
		"windup":
			_windup_glow = clampf(state_time / atk(WINDUP), 0.0, 1.0)
			if state_time >= atk(WINDUP):
				_dive_dir = (target_p - global_position).normalized()
				_hit_done = false
				_set_state("dive")
				snd("attack", -4.0)
			# shake in place while buzzing
			return Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 2.0
		"dive":
			if not _hit_done and global_position.distance_to(target_p) < 1.1:
				_hit_done = true
				hurt_player(BITE_DAMAGE)
				_set_state("retreat")
				return Vector3.ZERO
			if state_time >= DIVE_TIME:
				_set_state("retreat")
			return _dive_dir * DIVE_SPEED
		"retreat":
			if state_time >= 0.6:
				_attack_cd = atk(randf_range(1.5, 3.0))
				_set_state("chase")
			var away := (global_position - target_p).normalized()
			return (away + Vector3.UP * 0.8).normalized() * move_speed
	return Vector3.ZERO

func _clamp_bounds(p: Vector3) -> Vector3:
	if Game.map != null and Game.map.has_method("get_bounds"):
		var b: AABB = Game.map.get_bounds()
		return p.clamp(b.position + Vector3(1, 1.5, 1), b.end - Vector3(1, 1, 1))
	return p

func _should_face_player() -> bool:
	return state != "dive"

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	var t := Time.get_ticks_msec() * 0.001
	var flap := sin(t * (90.0 if state == "windup" else 60.0)) * 45.0
	rig.begin()
	rig.pose("wing_l", Vector3(0, 0, flap))
	rig.pose("wing_r", Vector3(0, 0, -flap))
	rig.pose_pair("leg", Vector3(sin(t * 7.0) * 15.0, 0, 10.0))
	rig.pose("abdomen", Vector3(sin(t * 5.0) * 10.0, 0, 0))
	rig.pose("mandible", Vector3(absf(sin(t * 20.0)) * 25.0 * (1.0 if state != "chase" else 0.3), 0, 0))
	match state:
		"windup":
			rig.pose("abdomen", Vector3(-40.0 * _windup_glow, 0, 0))   # stinger curls forward
			rig.pose("body", Vector3(10.0 * _windup_glow, 0, 0))
		"dive":
			rig.pose("body", Vector3(-35.0, 0, 0))
			rig.pose("abdomen", Vector3(-50.0, 0, 0))
	rig.apply(delta)
	# lean into horizontal motion
	var v := global_basis.inverse() * velocity
	visual.rotation_degrees = Vector3(clampf(v.z * 2.0, -25, 25), 0, clampf(-v.x * 2.0, -25, 25))

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
