class_name BloodDecals
## Persistent blood splats on floors / walls. Pooled: at most CAP decals per scene, the oldest is recycled.
##   BloodDecals.splat(pos, normal, size)          place one on a surface
##   BloodDecals.splat_ray(from, dir, size, dist)   ray into the world and splat where it hits
##   BloodDecals.count()                           live decals (tests)

const CAP := 150

static var _pool: Array = []
static var _scene: Node = null
static var _textures: Array = []

static func _tex(i: int) -> Texture2D:
	if _textures.is_empty():
		for v in 4:
			_textures.append(_make_texture(v))
	return _textures[i % _textures.size()]

static func _make_texture(seed_v: int) -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337 + seed_v * 97
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# blobs: one big core + satellites, alpha from summed falloff (metaball-ish)
	var blobs := [[Vector2(0.5, 0.5), rng.randf_range(0.18, 0.26)]]
	for i in rng.randi_range(5, 11):
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.12, 0.42)
		blobs.append([Vector2(0.5, 0.5) + Vector2(cos(a), sin(a)) * d, rng.randf_range(0.015, 0.07)])
	for y in n:
		for x in n:
			var p := Vector2(x, y) / n
			var f := 0.0
			for b in blobs:
				var r: float = b[1]
				var dd: float = p.distance_squared_to(b[0])
				f += (r * r) / maxf(dd, 0.00001)
			if f > 1.0:
				var a2 := clampf((f - 1.0) * 2.5, 0.0, 1.0)
				var dark := clampf(f * 0.08, 0.0, 0.35)
				img.set_pixel(x, y, Color(0.42 - dark, 0.01, 0.02, a2 * 0.92))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _current_scene() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.current_scene if tree else null

static func count() -> int:
	_validate()
	return _pool.size()

static func _validate() -> void:
	var sc := _current_scene()
	if sc != _scene:
		_scene = sc
		_pool.clear()
	_pool = _pool.filter(func(d): return is_instance_valid(d))

static func splat(pos: Vector3, normal: Vector3, size := 0.8) -> void:
	_validate()
	if _scene == null:
		return
	var d: Decal
	if _pool.size() < CAP:
		d = Decal.new()
		d.cull_mask = 1
		d.albedo_mix = 1.0
		d.upper_fade = 0.3
		d.lower_fade = 0.3
		d.normal_fade = 0.4
		_scene.add_child(d)
	else:
		d = _pool.pop_front()
	_pool.append(d)
	d.texture_albedo = _tex(randi())
	d.modulate = Color(randf_range(0.8, 1.0), 1, 1, 1)
	var s := clampf(size, 0.2, 3.0)
	d.size = Vector3(s, 0.8, s)
	var y := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	var b := Basis(x, y, z).rotated(y, randf() * TAU)
	d.global_transform = Transform3D(b, pos + y * 0.05)

## Cast from `from` along `dir`; splat where it hits world geometry. Returns true on hit.
static func splat_ray(from: Vector3, dir: Vector3, size := 0.8, dist := 6.0) -> bool:
	var sc := _current_scene()
	if sc == null or not (sc is Node3D) or dir.length() < 0.01:
		return false
	var space := (sc as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * dist, Mk.LAYER_WORLD)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	splat(hit["position"], hit["normal"], size)
	return true
