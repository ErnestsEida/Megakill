extends EnemyBase
## Gunner: rifle soldier. Keeps mid range and strafes; when it aims, a red laser sight locks on you
## (telegraph), then it fires a 4-round burst of fast orange bolts. Each bolt can be parried back.
## When hit it changes strafe direction; below half health it backs off harder.

const PROJECTILE := preload("res://scripts/combat/projectile.gd")
const PREF_MIN := 11.0
const PREF_MAX := 22.0
const AIM := 0.75
const BURST := 4
const BURST_GAP := 0.13
const BOLT_SPEED := 38.0
const BOLT_DAMAGE := 8.0

var _cooldown := 1.8
var _strafe := 1.0
var _strafe_t := 0.0
var _shots_left := 0
var _recoil := 0.0
var _sight: MeshInstance3D
var _sight_mat: StandardMaterial3D
var _muzzle: Node3D
var _step_cd := 0.0

func _init() -> void:
	enemy_id = "gunner"
	max_hp = 3.0
	move_speed = 6.0
	body_height = 1.85
	head_radius = 0.24
	body_radius = 0.42
	hit_radius = 0.48
	body_color = Color(0.28, 0.32, 0.36)
	head_color = Color(0.7, 0.66, 0.6)

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var armor := Mk.mat(Color(0.18, 0.2, 0.22))
	var metal := Mk.mat(Color(0.35, 0.36, 0.4))
	Rig.build_biped(rig, {"height": 1.85, "shoulder_w": 0.36, "hip_w": 0.15, "limb": 0.14, "head_r": 0.2,
		"torso": Vector3(0.56, 0.52, 0.34), "body": bm, "head": hm, "accent": armor, "hunch": 6.0})
	# helmet + glowing visor
	rig.attach("head", Mk.box(Vector3(0.44, 0.2, 0.44), armor, Vector3(0, 0.3, 0.02)))
	rig.attach("head", Mk.box(Vector3(0.34, 0.07, 0.04), Mk.mat(Color(1.0, 0.25, 0.1), 3.0, true), Vector3(0, 0.22, -0.2)))
	# chest plate, backpack, pouches
	rig.attach("chest", Mk.box(Vector3(0.6, 0.36, 0.08), armor, Vector3(0, 0.3, -0.2)))
	rig.attach("chest", Mk.box(Vector3(0.42, 0.44, 0.2), armor, Vector3(0, 0.28, 0.26)))
	rig.attach("chest", Mk.box(Vector3(0.06, 0.3, 0.06), metal, Vector3(0.14, 0.62, 0.3)))   # antenna
	rig.attach("pelvis", Mk.box(Vector3(0.12, 0.12, 0.1), armor, Vector3(-0.22, 0.0, -0.18)))
	rig.attach("pelvis", Mk.box(Vector3(0.12, 0.12, 0.1), armor, Vector3(0.22, 0.0, -0.18)))
	# rifle held in the right hand, pointing forward (-Z)
	var rifle := rig.part("rifle", "hand_r", Vector3(0, -0.1, 0), Vector3(-90, 0, 0))
	rig.attach("rifle", Mk.box(Vector3(0.09, 0.14, 0.62), metal, Vector3(0, 0, -0.15)))
	rig.attach("rifle", Mk.box(Vector3(0.05, 0.05, 0.4), armor, Vector3(0, 0.03, -0.62)))
	rig.attach("rifle", Mk.box(Vector3(0.07, 0.2, 0.08), armor, Vector3(0, -0.14, -0.05)))   # magazine
	rig.attach("rifle", Mk.box(Vector3(0.07, 0.12, 0.2), armor, Vector3(0, -0.02, 0.22)))    # stock
	rig.attach("rifle", Mk.box(Vector3(0.03, 0.03, 0.08), Mk.mat(Color(1.0, 0.2, 0.1), 3.0, true), Vector3(0, 0.1, -0.25)))
	_muzzle = Node3D.new()
	_muzzle.position = Vector3(0, 0.03, -0.85)
	rifle.add_child(_muzzle)
	# laser sight (world-space beam)
	_sight_mat = StandardMaterial3D.new()
	_sight_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sight_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_sight_mat.albedo_color = Color(1.0, 0.1, 0.05, 0.0)
	_sight_mat.emission_enabled = true
	_sight_mat.emission = Color(1.0, 0.1, 0.05)
	_sight_mat.emission_energy_multiplier = 3.0
	_sight = MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(0.025, 0.025, 1.0)
	_sight.mesh = bmesh
	_sight.material_override = _sight_mat
	_sight.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sight.top_level = true
	_sight.visible = false
	add_child(_sight)
	rig.step.connect(func(_s):
		if _step_cd <= 0.0:
			_step_cd = 0.25
			snd("step", -12.0))

func _ready() -> void:
	super._ready()
	_cooldown = randf_range(1.2, 2.4)
	_strafe = 1.0 if randf() > 0.5 else -1.0

func _has_los() -> bool:
	var q := PhysicsRayQueryParameters3D.create(_muzzle.global_position, player.camera.global_position, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_step_cd -= delta
	_recoil = maxf(0.0, _recoil - delta * 8.0)
	var flat := Vector3(to_p.x, 0, to_p.z).normalized()
	match state:
		"chase":
			_cooldown -= delta
			_strafe_t += delta
			if _strafe_t > randf_range(1.6, 2.6):
				_strafe_t = 0.0
				_strafe *= -1.0
			var los := _has_los()
			if _cooldown <= 0.0 and los and dist < 40.0:
				_set_state("aim_windup")
				snd("windup", -2.0, "windup")
				return Vector3.ZERO
			if not los or dist > PREF_MAX:
				return _nav_dir_to(player.global_position, delta) * move_speed
			var back := 1.6 if hp < max_hp * 0.5 else 1.0
			if dist < PREF_MIN:
				return (-flat * back + flat.cross(Vector3.UP) * _strafe * 0.5 + _separation()).normalized() * move_speed
			return (flat.cross(Vector3.UP) * _strafe + _separation()).normalized() * move_speed * 0.7
		"aim_windup":
			_windup_glow = clampf(state_time / atk(AIM), 0.0, 1.0)
			if state_time >= atk(AIM):
				_set_state("burst")
				_shots_left = BURST
			return Vector3.ZERO
		"burst":
			var gap := atk(BURST_GAP)
			if _shots_left > 0 and state_time >= (BURST - _shots_left) * gap:
				_fire()
				_shots_left -= 1
			if _shots_left <= 0 and state_time > BURST * gap + 0.1:
				_cooldown = randf_range(2.2, 3.2) / attack_speed_mult
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _fire() -> void:
	var from := _muzzle.global_position
	var target := player.global_position + Vector3.UP * 1.0 + player.velocity * 0.12
	var spread := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.25
	EnemyNet.projectile({"velocity": ((target + spread) - from).normalized() * BOLT_SPEED,
		"damage": dmg(BOLT_DAMAGE), "radius": 0.15, "color": Color(1.0, 0.55, 0.1), "position": from})
	EnemyNet.event(self, "_net_fire_fx")
	_net_fire_fx()

func _net_fire_fx() -> void:
	_recoil = 1.0
	Mk.flash_light(get_tree().current_scene, _muzzle.global_position, Color(1.0, 0.6, 0.2), 3.0, 4.0, 0.06)
	snd("attack", -2.0, "drone_shoot")

func take_damage(info: Dictionary) -> void:
	super.take_damage(info)
	_strafe *= -1.0

## Co-op puppet: the host's current target (the laser sight points at them).
func net_extra(d: Dictionary) -> void:
	EnemyNet.apply_target(self, d)

func _process(delta: float) -> void:
	super._process(delta)
	EnemyNet.host_sync(self, delta)
	# laser sight while aiming / bursting
	var show := (state == "aim_windup" or state == "burst") and not dead and player != null
	_sight.visible = show
	if show:
		var from := _muzzle.global_position
		var to := player.camera.global_position + Vector3.DOWN * 0.3
		# stop the visible sight short of the player's eyes so it doesn't fill the screen
		to = to.move_toward(from, 1.8)
		var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD)
		var res := get_world_3d().direct_space_state.intersect_ray(q)
		if not res.is_empty():
			to = res["position"]
		var len := from.distance_to(to)
		if len > 0.05:
			_sight.global_position = (from + to) * 0.5
			_sight.look_at(to, Vector3.UP if absf((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
			_sight.scale = Vector3(1.0 + _windup_glow * 0.6, 1.0 + _windup_glow * 0.6, len)
		_sight_mat.albedo_color.a = 0.35 + 0.55 * (_windup_glow if state == "aim_windup" else 1.0)

func _animate(delta: float) -> void:
	rig.begin()
	var spd := Vector2(velocity.x, velocity.z).length()
	var aiming := state == "aim_windup" or state == "burst"
	rig.walk(delta, spd, move_speed)
	if aiming:
		# shoulder the rifle, lean into it, pitch toward the player
		var pitch := 0.0
		if player != null:
			var d := player.camera.global_position - _muzzle.global_position
			pitch = rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length()))
		rig.pose("shoulder_r", Vector3(85.0 + pitch - _recoil * 12.0, 0, 8.0))
		rig.pose("elbow_r", Vector3(5.0, 0, 0))
		rig.pose("shoulder_l", Vector3(75.0 + pitch, 0, -30.0))
		rig.pose("elbow_l", Vector3(30.0, 0, 30.0))
		rig.pose("spine", Vector3(-6.0 + _recoil * 6.0, 10.0, 0))
		rig.pose("head", Vector3(-pitch * 0.4, -10.0, 0))
	else:
		rig.idle(1.0 - clampf(spd / move_speed, 0.0, 1.0))
		rig.pose("shoulder_r", Vector3(40.0, 0, 0))
		rig.pose("elbow_r", Vector3(40.0, 0, 0))
		rig.pose("shoulder_l", Vector3(35.0, 0, -20.0))
		rig.pose("elbow_l", Vector3(50.0, 0, 20.0))
	if state == "stagger":
		rig.pose("spine", Vector3(-20.0, 0, 10.0))
	rig.apply(delta)

func _on_death(_info: Dictionary) -> void:
	if _sight:
		_sight.visible = false

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
