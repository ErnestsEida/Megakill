class_name Gore
## Enemy death gore (EnemyBase.die() calls Gore.on_enemy_death when this file exists).
## Detaches the rig's limbs (head, arms, legs; any parts for non-humanoid rigs) and the remaining body into
## RigidBody3D chunks that tumble, bleed and fade. Falls back to the enemy's own gibs when it has no rig.
## Also paints persistent blood decals around the corpse.

const MAX_CHUNKS := 60
const LIMB_ORDER := ["head", "shoulder_l", "shoulder_r", "hip_l", "hip_r", "jaw", "tail", "elbow_l", "elbow_r"]
const CHUNK_LIFE := 4.5

static var _chunks: Array = []

static func live_chunks() -> int:
	_chunks = _chunks.filter(func(c): return is_instance_valid(c))
	return _chunks.size()

static func on_enemy_death(e: Node, info: Dictionary) -> void:
	var tree := e.get_tree()
	var scene := tree.current_scene
	var dir: Vector3 = info.get("dir", Vector3.UP)
	var center: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
	var rig: Node3D = e.get("rig")
	if rig != null and is_instance_valid(rig) and rig.get("parts") != null and not rig.parts.is_empty():
		_dismember(e, rig, scene, dir)
	else:
		e._spawn_gibs(scene, center, dir)
	if Sfx.has_sound("limb_tear"):
		Sfx.play_at("limb_tear", center, -2.0)
	# blood on the floor + walls around the corpse
	var s: float = e.size_mult
	BloodDecals.splat_ray(center, Vector3.DOWN, 1.4 * s, 6.0)
	for i in 3:
		var d := Vector3(randf_range(-1, 1), randf_range(-0.6, 0.2), randf_range(-1, 1)) + dir * 0.6
		BloodDecals.splat_ray(center, d, randf_range(0.6, 1.1) * s, 5.0)

static func _dismember(e: Node, rig: Node3D, scene: Node, dir: Vector3) -> void:
	var picked: Array = []
	for n in LIMB_ORDER:
		if rig.parts.has(n) and picked.size() < 4:
			picked.append(n)
	if picked.is_empty():
		# non-humanoid: a few random parts that carry meshes
		var names: Array = rig.parts.keys()
		names.shuffle()
		for n in names:
			if picked.size() >= 3:
				break
			if _has_mesh(rig.parts[n]) and rig.parts[n] != rig:
				picked.append(n)
	var power: float = clampf(info_power(e), 1.0, 2.5)
	for n in picked:
		var pivot: Node3D = rig.parts[n]
		if not is_instance_valid(pivot) or not pivot.is_inside_tree():
			continue
		_make_chunk(pivot, scene, dir, power, e.size_mult, true)
	# the rest of the body (torso etc.) drops as one heavy chunk
	if _has_mesh(rig):
		_make_chunk(rig, scene, dir * 0.4, 0.6, e.size_mult, false)

static func info_power(e: Node) -> float:
	return 1.0 + e.size_mult * 0.3

static func _has_mesh(n: Node) -> bool:
	for c in n.get_children():
		if c is MeshInstance3D or _has_mesh(c):
			return true
	return false

static func _make_chunk(node: Node3D, scene: Node, dir: Vector3, power: float, size_mult: float, bleed: bool) -> void:
	_chunks = _chunks.filter(func(c): return is_instance_valid(c))
	while _chunks.size() >= MAX_CHUNKS:
		var old: Node = _chunks.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var xf := node.global_transform
	var rb := RigidBody3D.new()
	rb.collision_layer = Mk.LAYER_DEBRIS
	rb.collision_mask = Mk.LAYER_WORLD
	rb.mass = 0.5 * size_mult
	scene.add_child(rb)
	rb.global_position = xf.origin
	node.reparent(rb, true)
	# collider from the meshes' bounds (in the body's space)
	var aabb := _bounds(node, rb.global_transform.affine_inverse())
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = aabb.size.clamp(Vector3.ONE * 0.12, Vector3.ONE * 3.0)
	cs.shape = bs
	cs.position = aabb.get_center()
	rb.add_child(cs)
	rb.linear_velocity = dir.normalized() * randf_range(4.0, 8.0) * power + Vector3(randf_range(-3, 3), randf_range(3, 7), randf_range(-3, 3))
	rb.angular_velocity = Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-12, 12))
	if bleed:
		var p := CPUParticles3D.new()
		p.amount = 18
		p.lifetime = 0.6
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * 0.06
		p.mesh = bm
		p.material_override = Mk.mat(Color(0.6, 0.02, 0.03), 0.6)
		p.direction = Vector3.UP
		p.spread = 60.0
		p.initial_velocity_min = 0.5
		p.initial_velocity_max = 2.0
		p.gravity = Vector3(0, -15, 0)
		p.local_coords = false
		rb.add_child(p)
		p.position = cs.position
		p.emitting = true
		var tw0 := p.create_tween()
		tw0.tween_interval(1.4)
		tw0.tween_callback(func(): p.emitting = false)
	_chunks.append(rb)
	var tw := rb.create_tween()
	tw.tween_interval(CHUNK_LIFE + randf() * 1.5)
	tw.tween_property(node, "scale", node.scale * 0.01, 0.6)
	tw.tween_callback(rb.queue_free)

static func _bounds(n: Node, inv: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D and c.mesh != null:
			var a: AABB = inv * c.global_transform * c.get_aabb()
			if first:
				out = a
				first = false
			else:
				out = out.merge(a)
		for k in c.get_children():
			stack.append(k)
	if first:
		return AABB(Vector3(-0.15, -0.15, -0.15), Vector3(0.3, 0.3, 0.3))
	return out
