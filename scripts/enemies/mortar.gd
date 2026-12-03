extends EnemyBase
## Mortar: artillery. Keeps 16-30 m away, tilts its back-mounted tube up (glow + sound), and lobs
## a shell at where you're going to be. A red ring marks the landing zone for the whole flight.
## Shells can be parried (punch them when they get close) and become your own explosive shot.

const WINDUP := 0.9
const KEEP_MIN := 15.0
const KEEP_MAX := 30.0
const SHELL_DAMAGE := 28.0
const BLAST_RADIUS := 3.2

const Shell := preload("res://scripts/enemies/mortar_shell.gd")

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
	EnemyNet.projectile({"start": from, "target": target, "flight": flight, "apex": 6.0 + d * 0.15,
		"damage": dmg(SHELL_DAMAGE), "radius": BLAST_RADIUS}, "res://scripts/enemies/mortar_shell.gd")
	snd("attack", 2.0, "core_throw")
	EnemyNet.event(self, "_fire_fx")
	_fire_fx()

func _fire_fx() -> void:
	var from := _muzzle()
	_recoil = 1.0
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

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
