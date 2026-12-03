extends EnemyBase
## Phantom: spectral teleporter. Drifts around the player, blinks to a new spot near them,
## raises its claws (glow + sound) and releases two slow HOMING orbs. Orbs are parryable.
## Sometimes blinks away right after being hit.

const WINDUP := 0.8
const ORB_SPEED := 9.0
const ORB_DAMAGE := 20.0
const BLINK_MIN := 8.0
const BLINK_MAX := 14.0

## Slow orb that steers toward the player for a while (still a normal parryable projectile).
const HomingOrb := preload("res://scripts/enemies/homing_orb.gd")

var _blink_cd := 2.0
var _evade_cd := 0.0
var _drift_dir := 1.0
var _idle_t := 4.0
var _fade := 1.0

func _init() -> void:
	enemy_id = "phantom"
	max_hp = 3.5
	body_height = 2.0
	head_radius = 0.24
	body_radius = 0.4
	hit_radius = 0.45
	move_speed = 5.0
	body_color = Color(0.55, 0.65, 0.9, 0.7)
	head_color = Color(0.92, 0.95, 1.0)

func _ready() -> void:
	super._ready()
	_body_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_body_mat.emission = Color(0.6, 0.8, 1.0)
	_head_mat.emission = Color(0.5, 0.9, 1.0)
	_blink_cd = randf_range(1.5, 2.5)
	_drift_dir = 1.0 if randf() > 0.5 else -1.0

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.12, 0.12, 0.2))
	var bone := Mk.mat(Color(0.85, 0.85, 0.9))
	rig.part("pelvis", "", Vector3(0, 0.95, 0))
	# robe: a cone hanging from the waist, plus tattered strips
	var robe := Mk.cylinder(0.25, 1.05, bm, Vector3(0, -0.45, 0))
	(robe.mesh as CylinderMesh).bottom_radius = 0.55
	rig.attach("pelvis", robe)
	for i in 5:
		var nm := "rag_%d" % i
		var ang := (i / 5.0) * TAU
		rig.part(nm, "pelvis", Vector3(sin(ang) * 0.42, -0.85, cos(ang) * 0.42), Vector3(0, rad_to_deg(ang), 0))
		rig.attach(nm, Mk.box(Vector3(0.18, 0.45, 0.03), bm, Vector3(0, -0.22, 0)))
	rig.part("spine", "pelvis", Vector3(0, 0.05, 0))
	rig.attach("spine", Mk.box(Vector3(0.36, 0.3, 0.24), bm, Vector3(0, 0.15, 0)))
	rig.part("chest", "spine", Vector3(0, 0.3, 0))
	rig.attach("chest", Mk.box(Vector3(0.52, 0.42, 0.3), bm, Vector3(0, 0.2, 0)))
	rig.attach("chest", Mk.box(Vector3(0.1, 0.36, 0.05), dark, Vector3(0, 0.2, -0.16)))   # sash
	rig.part("collar", "chest", Vector3(0, 0.38, 0))
	var col := Mk.cylinder(0.3, 0.14, dark, Vector3(0, 0.02, 0))
	(col.mesh as CylinderMesh).top_radius = 0.18
	rig.attach("collar", col)
	rig.part("neck", "chest", Vector3(0, 0.42, 0))
	rig.part("head", "neck", Vector3(0, 0.02, 0))
	rig.attach("head", Mk.sphere(0.2, dark, Vector3(0, 0.22, 0.03)))                    # hood
	var mask := Mk.box(Vector3(0.26, 0.3, 0.06), hm, Vector3(0, 0.2, -0.17))            # glowing mask
	rig.attach("head", mask)
	rig.attach("head", Mk.box(Vector3(0.06, 0.03, 0.02), dark, Vector3(-0.06, 0.25, -0.21)))
	rig.attach("head", Mk.box(Vector3(0.06, 0.03, 0.02), dark, Vector3(0.06, 0.25, -0.21)))
	rig.part("jaw", "head", Vector3(0, 0.1, -0.16))
	rig.attach("jaw", Mk.box(Vector3(0.2, 0.08, 0.05), hm, Vector3(0, -0.04, -0.01)))
	var halo := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.2
	tm.outer_radius = 0.25
	halo.mesh = tm
	halo.material_override = hm
	halo.position = Vector3(0, 0.5, 0.05)
	halo.rotation_degrees.x = 15.0
	rig.attach("head", halo)
	for side in [-1, 1]:
		var s := "_l" if side < 0 else "_r"
		rig.part("shoulder" + s, "chest", Vector3(side * 0.3, 0.38, 0))
		rig.attach("shoulder" + s, Mk.box(Vector3(0.12, 0.45, 0.12), bm, Vector3(0, -0.22, 0)))
		rig.part("elbow" + s, "shoulder" + s, Vector3(0, -0.45, 0))
		rig.attach("elbow" + s, Mk.box(Vector3(0.09, 0.42, 0.09), bone, Vector3(0, -0.21, 0)))
		rig.part("hand" + s, "elbow" + s, Vector3(0, -0.42, 0))
		rig.attach("hand" + s, Mk.sphere(0.07, hm, Vector3(0, -0.04, 0)))               # glowing palm
		for f in 3:
			var fx := (f - 1) * 0.045
			var claw := Mk.box(Vector3(0.025, 0.22, 0.025), bone, Vector3(fx, -0.16, -0.02))
			claw.rotation_degrees.x = -12.0
			rig.attach("hand" + s, claw)

# ------------------------------------------------------------------ AI
func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_evade_cd -= delta
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(5.0, 9.0)
		snd("idle", -10.0)
	match state:
		"chase":
			_blink_cd -= delta
			if _blink_cd <= 0.0:
				_blink()
				_set_state("windup")
				snd("windup", -2.0, "windup")
				return Vector3.ZERO
			# drift sideways around the player, keeping ~10 m
			var flat := Vector3(to_p.x, 0, to_p.z).normalized()
			var side := flat.cross(Vector3.UP) * _drift_dir
			var radial := flat * clampf((dist - 10.0) * 0.3, -1.0, 1.0)
			if state_time > 2.5:
				_drift_dir *= -1.0
				state_time = 0.0
			return (side + radial + _separation()).normalized() * move_speed * 0.6
		"windup":
			_windup_glow = clampf(state_time / atk(WINDUP), 0.0, 1.0)
			if state_time >= atk(WINDUP):
				_fire()
				_set_state("recover")
			return Vector3.ZERO
		"recover":
			if state_time > atk(0.6):
				_blink_cd = atk(randf_range(2.8, 4.2))
				_set_state("chase")
			return Vector3.ZERO
	return Vector3.ZERO

func _fire() -> void:
	var from := head_position() + Vector3.UP * 0.1 - global_basis.z * 0.4
	var target := player.global_position + Vector3.UP * 1.0
	var base_dir := (target - from).normalized()
	for a in [-22.0, 22.0]:
		EnemyNet.projectile({"velocity": base_dir.rotated(Vector3.UP, deg_to_rad(a)) * ORB_SPEED,
			"damage": dmg(ORB_DAMAGE), "radius": 0.3, "color": Color(0.45, 0.85, 1.0), "position": from,
			"target_peer": EnemyNet.peer_of(player)}, "res://scripts/enemies/homing_orb.gd")
	snd("attack", 0.0, "enemy_shoot")

## Teleport to a free floor spot 8-14 m from the player with line of sight.
func _blink() -> bool:
	if player == null:
		return false
	var space := get_world_3d().direct_space_state
	var bounds: AABB = Game.map.get_bounds() if Game.map != null and Game.map.has_method("get_bounds") else AABB(Vector3(-28, -5, -28), Vector3(56, 30, 56))
	for attempt in 14:
		var ang := randf() * TAU
		var r := randf_range(BLINK_MIN, BLINK_MAX)
		var cand := player.global_position + Vector3(cos(ang) * r, 0, sin(ang) * r)
		cand.x = clampf(cand.x, bounds.position.x + 2.0, bounds.end.x - 2.0)
		cand.z = clampf(cand.z, bounds.position.z + 2.0, bounds.end.z - 2.0)
		var q := PhysicsRayQueryParameters3D.create(cand + Vector3.UP * 5.0, cand + Vector3.DOWN * 8.0, Mk.LAYER_WORLD)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		if n.y < 0.7:
			continue
		var pos: Vector3 = hit["position"] + Vector3.UP * 0.1
		# room to stand?
		var sq := PhysicsShapeQueryParameters3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = body_radius
		cap.height = maxf(body_height, body_radius * 2.0)
		sq.shape = cap
		sq.transform = Transform3D(Basis(), pos + Vector3.UP * (cap.height * 0.5 + 0.05))
		sq.collision_mask = Mk.LAYER_WORLD
		if not space.intersect_shape(sq, 1).is_empty():
			continue
		# must see the player (no blinking behind walls)
		var los := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.6, player.camera.global_position, Mk.LAYER_WORLD)
		if not space.intersect_ray(los).is_empty():
			continue
		EnemyNet.event(self, "_net_blink", [global_position, pos])
		_net_blink(global_position, pos)
		return true
	return false

## Teleport (host decides, puppets mirror it so the move snaps instead of sliding).
func _net_blink(from: Vector3, to: Vector3) -> void:
	_blink_fx(from)
	global_position = to
	velocity = Vector3.ZERO
	_net_buf.clear()
	_blink_fx(to)
	_fade = 0.0

func _blink_fx(at: Vector3) -> void:
	Mk.burst(get_tree().current_scene, at + Vector3.UP * body_height * 0.5, Color(0.5, 0.85, 1.0), 22, 5.0, 0.07, 0.45, Vector3.UP, 180.0, 0.0)
	Mk.flash_light(get_tree().current_scene, at + Vector3.UP, Color(0.5, 0.85, 1.0), 3.0, 6.0, 0.2)
	if Sfx.has_sound("teleport"):
		Sfx.play_at("teleport", at + Vector3.UP, -2.0)
	else:
		snd("alert", -4.0)

func take_damage(info: Dictionary) -> void:
	super.take_damage(info)
	# evasive blink after taking a hit (not mid-windup so the attack stays punishable)
	if not dead and not net_puppet and state == "chase" and _evade_cd <= 0.0 and randf() < 0.35:
		_evade_cd = 4.0
		_blink()

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	_fade = minf(1.0, _fade + delta * 2.5)
	_body_mat.albedo_color.a = 0.25 + 0.5 * _fade
	var t := Time.get_ticks_msec() * 0.001
	rig.begin()
	rig.offset("pelvis", Vector3(0, 0.12 + sin(t * 2.0) * 0.08, 0))     # hovering
	for i in 5:
		rig.pose("rag_%d" % i, Vector3(sin(t * 3.0 + i) * 15.0 + Vector2(velocity.x, velocity.z).length() * 4.0, 0, sin(t * 2.0 + i * 2.0) * 8.0))
	rig.idle(1.0)
	var lean := clampf(Vector2(velocity.x, velocity.z).length() / move_speed, 0.0, 1.0)
	rig.pose("spine", Vector3(-10.0 * lean, 0, 0))
	rig.pose("collar", Vector3(0, sin(t * 1.1) * 5.0, 0))
	# arms float loosely, claws forward
	rig.pose_pair("shoulder", Vector3(25.0 + sin(t * 1.6) * 8.0, 0, -12.0))
	rig.pose_pair("elbow", Vector3(35.0, 0, 0))
	if state == "windup":
		var w := _windup_glow
		rig.pose_pair("shoulder", Vector3(90.0 * w, 0, -25.0 * w))
		rig.pose_pair("elbow", Vector3(-30.0 * w, 0, 0))
		rig.pose("spine", Vector3(12.0 * w, 0, 0))
		rig.pose("head", Vector3(-15.0 * w, 0, 0))
		rig.pose("jaw", Vector3(35.0 * w, 0, 0))
	elif state == "recover":
		var k := 1.0 - clampf(state_time / 0.4, 0.0, 1.0)
		rig.pose_pair("shoulder", Vector3(110.0 * k, 0, 10.0 * k))
		rig.pose("spine", Vector3(-15.0 * k, 0, 0))
	rig.apply(delta)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
