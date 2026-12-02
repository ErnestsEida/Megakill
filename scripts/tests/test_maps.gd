extends Node
## Map validation: for every map in MAPS, check spawn points, portal, bounds and navmesh connectivity.
## Usage: add as a child, set `main` (unused, may be null), then `await run()` -> failure count.

const MAPS := ["res://scripts/maps/foundry.gd", "res://scripts/maps/cathedral.gd", "res://scripts/maps/hell_pit.gd"]

var main: Node
var failures := 0
var checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func run() -> int:
	for path in MAPS:
		if not ResourceLoader.exists(path):
			_check("map exists " + path, false)
			continue
		var nav_map := get_viewport().get_world_3d().navigation_map
		var it0 := NavigationServer3D.map_get_iteration_id(nav_map)
		var t0 := Time.get_ticks_msec()
		var map: Node3D = load(path).new()
		add_child(map)
		# wait for the navigation map to sync the new region
		for i in 240:
			await get_tree().physics_frame
			# synced once the navmesh near the player spawn is queryable
			if NavigationServer3D.map_get_iteration_id(nav_map) > it0 + 1:
				var sp: Vector3 = map.get_player_spawn().origin
				if NavigationServer3D.map_get_closest_point(nav_map, sp).distance_to(sp) < 1.5:
					break
		await _frames(2)
		await _validate(map, Time.get_ticks_msec() - t0)
		map.queue_free()
		await _frames(3)
	await _gameplay_pieces()
	print("==== MAP TESTS: %d checks, %d failed ====" % [checks, failures])
	return failures

func _space() -> PhysicsDirectSpaceState3D:
	return get_viewport().get_world_3d().direct_space_state

func _floor_below(p: Vector3, max_d := 3.0) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.1, p + Vector3.DOWN * max_d, Mk.LAYER_WORLD)
	return not _space().intersect_ray(q).is_empty()

func _free_capsule(feet: Vector3, radius := 0.45, height := 1.7) -> bool:
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = height
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), feet + Vector3.UP * (height * 0.5 + 0.05))
	q.collision_mask = Mk.LAYER_WORLD
	return _space().intersect_shape(q, 1).is_empty()

func _free_sphere(p: Vector3, r: float) -> bool:
	var shape := SphereShape3D.new()
	shape.radius = r
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), p)
	q.collision_mask = Mk.LAYER_WORLD
	return _space().intersect_shape(q, 1).is_empty()

func _validate(map: Node3D, ms: int) -> void:
	var n: String = map.map_name
	_check("%s: builds (%d ms)" % [n, ms], ms < 20000)
	_check("%s: music track set" % n, map.music_track != "")
	var bounds: AABB = map.get_bounds()
	var nav_map := get_viewport().get_world_3d().navigation_map
	_check("%s: navmesh baked" % n, map.nav_region.navigation_mesh.get_polygon_count() > 0,
		"%d polys" % map.nav_region.navigation_mesh.get_polygon_count())

	var ps: Vector3 = map.get_player_spawn().origin
	_check("%s: player spawn on floor + free" % n, _floor_below(ps) and _free_capsule(ps + Vector3.UP * 0.05), str(ps))
	var target := NavigationServer3D.map_get_closest_point(nav_map, ps)
	_check("%s: player spawn on navmesh" % n, target.distance_to(ps) < 1.5, str(target))

	var ground: Array[Vector3] = map.get_spawn_points()
	_check("%s: >= 16 ground spawns" % n, ground.size() >= 16, str(ground.size()))
	var bad_floor := []
	var bad_free := []
	var bad_nav := []
	var bad_bounds := []
	for p in ground:
		var feet := p + Vector3.DOWN * 0.45
		if not _floor_below(p):
			bad_floor.append(p)
		if not _free_capsule(feet):
			bad_free.append(p)
		if not bounds.grow(0.5).has_point(p):
			bad_bounds.append(p)
		var from := NavigationServer3D.map_get_closest_point(nav_map, p)
		var path := NavigationServer3D.map_get_path(nav_map, from, target, true)
		if from.distance_to(p) > 1.5 or path.is_empty() or path[path.size() - 1].distance_to(target) > 1.5:
			bad_nav.append(p)
	_check("%s: ground spawns above floor" % n, bad_floor.is_empty(), str(bad_floor))
	_check("%s: ground spawns not inside geometry" % n, bad_free.is_empty(), str(bad_free))
	_check("%s: ground spawns inside bounds" % n, bad_bounds.is_empty(), str(bad_bounds))
	_check("%s: nav path spawn -> player from every ground spawn" % n, bad_nav.is_empty(), str(bad_nav))

	var air: Array[Vector3] = map.get_air_spawn_points()
	var bad_air := []
	for p in air:
		if not _free_sphere(p, 0.8) or not bounds.has_point(p):
			bad_air.append(p)
	_check("%s: >= 6 air spawns, free + in bounds" % n, air.size() >= 6 and bad_air.is_empty(), "%d, bad %s" % [air.size(), str(bad_air)])

	var portal: Vector3 = map.get_portal_position()
	_check("%s: portal free + floor below" % n, _free_sphere(portal, 1.0) and _floor_below(portal, 3.0), str(portal))
	var pf := NavigationServer3D.map_get_closest_point(nav_map, portal)
	var ppath := NavigationServer3D.map_get_path(nav_map, target, pf, true)
	_check("%s: portal reachable on foot" % n, pf.distance_to(portal) < 2.5 and not ppath.is_empty() and ppath[ppath.size() - 1].distance_to(pf) < 1.5, str(pf))
	_check("%s: bounds sane" % n, bounds.size.x > 60 and bounds.size.z > 60 and bounds.has_point(ps), str(bounds))

## Jump pads + lava with a real player body.
func _gameplay_pieces() -> void:
	var god := Game.god_mode
	Game.god_mode = false
	# jump pad (Foundry east pad at (36, 0, -10))
	var map: Node3D = load(MAPS[0]).new()
	add_child(map)
	await _frames(10)
	var p: CharacterBody3D = load("res://scripts/player/player.gd").new()
	p.position = Vector3(36, 0.3, -10)
	add_child(p)
	var max_vy := 0.0
	for i in 60:
		await get_tree().physics_frame
		max_vy = maxf(max_vy, p.velocity.y)
	_check("jump pad launches player", max_vy > 20.0, "vy %.1f" % max_vy)
	p.queue_free()
	map.queue_free()
	await _frames(3)
	# lava (Hell Pit): falling in hurts and launches back up
	map = load(MAPS[2]).new()
	add_child(map)
	await _frames(10)
	p = load("res://scripts/player/player.gd").new()
	p.position = Vector3(0, -5.0, 30)
	add_child(p)
	max_vy = 0.0
	for i in 90:
		await get_tree().physics_frame
		max_vy = maxf(max_vy, p.velocity.y)
	_check("lava burns + launches player", p.hp < Tuning.max_hp and max_vy > 20.0, "hp %.0f vy %.1f" % [p.hp, max_vy])
	# an enemy dropped into lava dies
	var e: Node3D = load("res://scripts/enemies/husk.gd").new()
	e.position = Vector3(0, -5.0, -30)
	add_child(e)
	var died := false
	for i in 90:
		await get_tree().physics_frame
		if not is_instance_valid(e) or e.dead:
			died = true
			break
	_check("lava kills enemies", died)
	if is_instance_valid(p):
		p.queue_free()
	map.queue_free()
	await _frames(3)
	Game.god_mode = god
