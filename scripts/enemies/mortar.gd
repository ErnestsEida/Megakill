extends EnemyBase
## Mortar: artillery. Keeps 16-30 m away, tilts its back-mounted tube up (glow + sound), and lobs
## a shell at where you're going to be. A red ring marks the landing zone for the whole flight.
## Shells can be parried (punch them when they get close) and become your own explosive shot.

const WINDUP := 0.9
const KEEP_MIN := 15.0
const KEEP_MAX := 30.0
const SHELL_DAMAGE := 28.0
const BLAST_RADIUS := 3.2

## Arcing shell + ground telegraph. In "enemy_projectile" so the punch can parry it.
class Shell extends Node3D:
	var start := Vector3.ZERO
	var target := Vector3.ZERO
	var flight := 1.4
	var apex := 7.0
	var damage := 28.0
	var radius := 3.2
	var player_owned := false
	var velocity := Vector3.ZERO
	var _t := 0.0
	var _prev := Vector3.ZERO
	var _decal: MeshInstance3D
	var _decal_inner: MeshInstance3D
	var _decal_mat: StandardMaterial3D

	func _ready() -> void:
		add_to_group("enemy_projectile")
		var body := Mk.sphere(0.22, Mk.mat(Color(0.25, 0.22, 0.2)))
		add_child(body)
		var tip := Mk.sphere(0.12, Mk.mat(Color(1.0, 0.4, 0.1), 3.0, true), Vector3(0, 0, -0.15))
		add_child(tip)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.45, 0.1)
		l.light_energy = 1.5
		l.omni_range = 4.0
		add_child(l)
		# landing telegraph on the ground
		_decal_mat = StandardMaterial3D.new()
		_decal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_decal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_decal_mat.albedo_color = Color(1.0, 0.1, 0.05, 0.25)
		_decal_mat.no_depth_test = false
		_decal = Mk.cylinder(radius, 0.04, _decal_mat)
		_decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var inner_mat := Mk.mat(Color(1.0, 0.25, 0.05), 2.0, true)
		_decal_inner = Mk.cylinder(radius, 0.05, inner_mat)
		_decal_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var scene := get_tree().current_scene
		scene.add_child(_decal)
		scene.add_child(_decal_inner)
		_decal.global_position = target + Vector3.UP * 0.06
		_decal_inner.global_position = target + Vector3.UP * 0.07
		_decal_inner.scale = Vector3(0.01, 1, 0.01)
		global_position = start
		_prev = start

	func reflect(dir: Vector3) -> void:
		player_owned = true
		remove_from_group("enemy_projectile")
		velocity = dir.normalized() * 50.0
		_clear_decal()

	func _physics_process(delta: float) -> void:
		var space := get_world_3d().direct_space_state
		if player_owned:
			var to := global_position + velocity * delta
			var q := PhysicsRayQueryParameters3D.create(global_position, to, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
			q.collide_with_areas = true
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				_explode(hit["position"], true)
				return
			global_position = to
			_t += delta
			if _t > 4.0:
				_explode(global_position, true)
			return
		_t += delta
		var u := clampf(_t / flight, 0.0, 1.0)
		var pos := start.lerp(target, u) + Vector3.UP * (4.0 * apex * u * (1.0 - u))
		# early impact with walls/ceilings on the way
		var q2 := PhysicsRayQueryParameters3D.create(_prev, pos, Mk.LAYER_WORLD)
		var hit2 := space.intersect_ray(q2)
		if not hit2.is_empty() and u < 0.97:
			_explode(hit2["position"], false)
			return
		global_position = pos
		if (pos - _prev).length() > 0.001:
			look_at(pos + (pos - _prev), Vector3.UP if absf((pos - _prev).normalized().y) < 0.99 else Vector3.RIGHT)
		_prev = pos
		if _decal:
			_decal_mat.albedo_color.a = 0.2 + 0.25 * absf(sin(_t * 10.0))
			_decal_inner.scale = Vector3(u, 1, u)
		if u >= 1.0:
			_explode(target, false)

	func _explode(at: Vector3, parried: bool) -> void:
		_clear_decal()
		if parried:
			Explosion.explode(at, radius + 0.5, 4.0, 0.0, 12.0, "parry", Color(1.0, 0.9, 0.3))
		else:
			Explosion.explode(at, radius, 1.5, damage, 10.0, "mortar", Color(1.0, 0.45, 0.1))
			if Sfx.has_sound("mortar_impact"):
				Sfx.play_at("mortar_impact", at, 2.0)
		queue_free()

	func _clear_decal() -> void:
		if is_instance_valid(_decal):
			_decal.queue_free()
		if is_instance_valid(_decal_inner):
			_decal_inner.queue_free()
		_decal = null

	func _exit_tree() -> void:
		_clear_decal()

var _fire_cd := 2.0
var _idle_t := 5.0
var _recoil := 0.0

func _init() -> void:
	enemy_id = "mortar"
	max_hp = 4.5
	body_height = 1.9
	head_radius = 0.22
	body_radius = 0.55
	hit_radius = 0.6
	move_speed = 3.5
	body_color = Color(0.35, 0.32, 0.18)
	head_color = Color(1.0, 0.5, 0.15)

func _ready() -> void:
	super._ready()
	_head_mat.emission = Color(1.0, 0.45, 0.1)
	_fire_cd = randf_range(1.8, 2.8)
	rig.step.connect(func(_s): snd("step", -11.0, "footstep"))

func knock_scale() -> float:
	return 0.6 * super.knock_scale()

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.12, 0.12, 0.12))
	var metal := Mk.mat(Color(0.45, 0.45, 0.48))
	Rig.build_biped(rig, {"height": 1.9, "shoulder_w": 0.48, "hip_w": 0.22, "torso": Vector3(0.9, 0.55, 0.55),
		"limb": 0.2, "head_r": 0.18, "body": bm, "head": dark, "accent": dark, "hunch": 25.0})
	# goggles (glow on wind-up) + gas mask
	rig.attach("head", Mk.box(Vector3(0.3, 0.08, 0.06), hm, Vector3(0, 0.22, -0.17)))
	rig.attach("head", Mk.cylinder(0.07, 0.14, metal, Vector3(0, 0.1, -0.2)))
	# ammo belt + back plate
	rig.attach("chest", Mk.box(Vector3(0.95, 0.12, 0.6), Mk.mat(Color(0.6, 0.45, 0.15)), Vector3(0, 0.15, 0)))
	rig.attach("chest", Mk.box(Vector3(0.7, 0.5, 0.15), metal, Vector3(0, 0.3, 0.32)))
	# mortar tube on the back
	rig.part("barrel", "chest", Vector3(0.0, 0.45, 0.35), Vector3(-35, 0, 0))
	rig.attach("barrel", Mk.cylinder(0.2, 0.2, dark, Vector3(0, 0, 0)))                     # mount
	rig.attach("barrel", Mk.cylinder(0.17, 1.25, metal, Vector3(0, 0.62, 0)))              # tube
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.16
	tm.outer_radius = 0.24
	ring.mesh = tm
	ring.material_override = dark
	ring.position = Vector3(0, 1.2, 0)
	rig.attach("barrel", ring)
	rig.attach("barrel", Mk.sphere(0.12, hm, Vector3(0, 1.22, 0)))                        # glowing muzzle
	# shell drum on the hip
	rig.attach("pelvis", Mk.cylinder(0.16, 0.32, metal, Vector3(0.38, 0.0, 0.1)))

func _muzzle() -> Vector3:
	if rig and rig.has("barrel"):
		return rig.parts["barrel"].to_global(Vector3(0, 1.3, 0))
	return head_position() + Vector3.UP

# ------------------------------------------------------------------ AI
func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(5.0, 9.0)
		snd("idle", -8.0)
	match state:
		"chase":
			_fire_cd -= delta
			if _fire_cd <= 0.0 and dist < 45.0:
				_set_state("windup")
				snd("windup", 0.0, "windup")
				return Vector3.ZERO
			var flat := Vector3(to_p.x, 0, to_p.z).normalized()
			if dist < KEEP_MIN:
				return (-flat + _separation()).normalized() * move_speed
			if dist > KEEP_MAX:
				return _nav_dir_to(player.global_position, delta) * move_speed
			return _separation() * move_speed
		"windup":
			_windup_glow = clampf(state_time / atk(WINDUP), 0.0, 1.0)
			if state_time >= atk(WINDUP):
				_fire()
				_set_state("recover")
			return Vector3.ZERO
		"recover":
			if state_time > atk(0.6):
				_fire_cd = atk(randf_range(2.8, 3.8))
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _fire() -> void:
	var from := _muzzle()
	var d := from.distance_to(player.global_position)
	var flight := clampf(d / 16.0, 1.1, 2.0)
	var aim := player.global_position + Vector3(player.velocity.x, 0, player.velocity.z) * flight * 0.6
	# drop the aim point to the floor below it
	var q := PhysicsRayQueryParameters3D.create(aim + Vector3.UP * 3.0, aim + Vector3.DOWN * 30.0, Mk.LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var target: Vector3 = hit["position"] if not hit.is_empty() else player.global_position
	var sh := Shell.new()
	sh.start = from
	sh.target = target
	sh.flight = flight
	sh.apex = 6.0 + d * 0.15
	sh.damage = dmg(SHELL_DAMAGE)
	sh.radius = BLAST_RADIUS
	get_tree().current_scene.add_child(sh)
	_recoil = 1.0
	snd("attack", 2.0, "core_throw")
	if Sfx.has_sound("mortar_whistle"):
		Sfx.play_at("mortar_whistle", from, -4.0)
	Mk.burst(get_tree().current_scene, from, Color(0.8, 0.8, 0.8), 14, 4.0, 0.12, 0.6, Vector3.UP, 30.0, 2.0)
	Mk.flash_light(get_tree().current_scene, from, Color(1.0, 0.6, 0.2), 4.0, 5.0, 0.1)

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	_recoil = maxf(0.0, _recoil - delta * 3.0)
	rig.begin()
	rig.walk(delta, spd, move_speed, 0.9)
	rig.idle(1.0 - clampf(spd / move_speed, 0.0, 1.0))
	rig.pose_pair("shoulder", Vector3(10.0, 0, -6.0))
	rig.pose_pair("elbow", Vector3(30.0, 0, 0))
	match state:
		"windup":
			var w := _windup_glow
			rig.pose("barrel", Vector3(-30.0 * w, 0, 0))           # tube swings toward the sky
			rig.pose("spine", Vector3(15.0 * w, 0, 0))
			rig.pose_pair("hip", Vector3(-25.0 * w, 0, 0))         # crouch / brace
			rig.pose_pair("knee", Vector3(-45.0 * w, 0, 0))
			rig.pose_pair("shoulder", Vector3(-30.0 * w, 0, 25.0 * w))
		"recover":
			rig.pose("barrel", Vector3(-30.0, 0, 0))
	rig.offset("barrel", Vector3(0, -0.25 * _recoil, 0.1 * _recoil))
	rig.pose("chest", Vector3(-12.0 * _recoil, 0, 0))
	rig.apply(delta)
