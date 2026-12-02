extends Node
## 0.3.0 reshaping arenas: every map goes through every layout; nav, spawns and crush-safety per layout.
## Suite: --suite=maps3 --map=res://scripts/tests/empty_map.gd --no-rounds

const MAPS := ["res://scripts/maps/foundry.gd", "res://scripts/maps/cathedral.gd", "res://scripts/maps/hell_pit.gd"]

var main: Node
var failures := 0
var checks := 0
var _reshaped := 0

func _check(label: String, ok: bool, detail := "") -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + "[maps3] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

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

## Waits for the reshape + threaded rebake + nav map sync.
func _wait_reshape(map: Node, timeout := 12.0) -> bool:
	var t := 0.0
	await _frames(2)
	while map.is_reshaping() and t < timeout:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	await _frames(6)   # nav map sync
	return not map.is_reshaping()

func run() -> int:
	Events.arena_reshaped.connect(func(_n): _reshaped += 1)
	var p: Player = null   # fresh player bodies are spawned per test (the suite's own player sits in the void)
	for path in MAPS:
		var map: Node3D = load(path).new()
		add_child(map)
		Game.map = map
		await _frames(30)
		await _wait_reshape(map)
		var n: String = map.map_name
		_check("%s: has 3+ layouts" % n, map.layout_count() >= 3, str(map.layout_names))
		_check("%s: has movers" % n, map.movers.size() >= 8, "%d movers" % map.movers.size())
		map.reshape_warn_time = 0.3
		map.reshape_move_time = 0.8
		var order: Array = range(1, map.layout_count())
		order.append(0)
		for li in order:
			var before := _reshaped
			map.apply_layout(li)
			var done: bool = await _wait_reshape(map)
			var lname: String = map.layout_names[li]
			_check("%s/%s: reshape finishes + emits arena_reshaped" % [n, lname], done and _reshaped > before)
			var at_target := true
			for m in map.movers:
				if m["body"].position.distance_to(m["target"]) > 0.01:
					at_target = false
			_check("%s/%s: movers reached targets" % [n, lname], at_target)
			await _validate_layout(map, "%s/%s" % [n, lname])
		# round hook: picks a different layout from round 2 on
		var cur: int = map.current_layout
		map.on_round_start(2)
		await _wait_reshape(map)
		_check("%s: on_round_start(2) switches layout" % n, map.current_layout != cur, "%d -> %d" % [cur, map.current_layout])
		map.apply_layout(0, true)
		await _wait_reshape(map)
		if n == "FOUNDRY":
			p = _new_player(Vector3(0, 0.1, 40))
			await _carry_test(map, p)
			p.queue_free()
		if n == "CATHEDRAL":
			p = _new_player(Vector3(0, 0.1, 50))
			await _flood_test(map, p)
			p.queue_free()
		map.queue_free()
		Game.map = null
		await _frames(5)
	print("==== MAPS3: %d checks, %d failed ====" % [checks, failures])
	return failures

func _new_player(pos: Vector3) -> Player:
	var pl: Player = load("res://scripts/player/player.gd").new()
	pl.position = pos
	add_child(pl)
	return pl

func _validate_layout(map: Node3D, label: String) -> void:
	var nav_map := get_viewport().get_world_3d().navigation_map
	var ps: Vector3 = map.get_player_spawn().origin
	var target := NavigationServer3D.map_get_closest_point(nav_map, ps)
	_check("%s: player spawn still on floor/navmesh" % label, _floor_below(ps) and target.distance_to(ps) < 1.5, str(target))
	var ground: Array[Vector3] = map.get_spawn_points()
	var bad := []
	var bad_nav := []
	for sp in ground:
		if not map.spawn_point_ok(sp):
			bad.append(["filtered-but-returned", sp])
		elif not _floor_below(sp) or not _free_capsule(sp + Vector3.DOWN * 0.45):
			bad.append(sp)
		var from := NavigationServer3D.map_get_closest_point(nav_map, sp)
		var path := NavigationServer3D.map_get_path(nav_map, from, target, true)
		if from.distance_to(sp) > 1.5 or path.is_empty() or path[path.size() - 1].distance_to(target) > 1.5:
			bad_nav.append(sp)
	_check("%s: >= 10 valid ground spawns" % label, ground.size() >= 10 and bad.is_empty(), "%d, bad %s" % [ground.size(), str(bad)])
	_check("%s: nav path from every ground spawn" % label, bad_nav.is_empty(), str(bad_nav))
	var air: Array[Vector3] = map.get_air_spawn_points()
	var bad_air := []
	for a in air:
		if not _free_sphere(a, 0.8):
			bad_air.append(a)
	_check("%s: air spawns free" % label, air.size() >= 4 and bad_air.is_empty(), str(bad_air))
	var portal: Vector3 = map.get_portal_position()
	_check("%s: portal free" % label, _free_sphere(portal, 1.0), str(portal))

## Player standing on a lowered pillar is carried up when it rises (not crushed), and stays sane at an edge.
func _carry_test(map: Node3D, p: Player) -> void:
	if p == null:
		return
	Game.god_mode = false
	p.hp = Tuning.max_hp
	map.reshape_warn_time = 1.0
	map.reshape_move_time = 2.0
	var targets: Dictionary = map.layout_targets(1)
	var idx := -1
	var best := 0.0
	for k in targets:
		var h: float = targets[k].y - map.movers[k]["rest"].y
		if h > best:
			best = h
			idx = k
	_check("FOUNDRY: a pillar rises in PILLAR FIELD", idx >= 0)
	if idx < 0:
		return
	var m: Dictionary = map.movers[idx]
	var c: Vector3 = m["rest"]
	p.global_position = Vector3(c.x, 0.05, c.z)
	p.velocity = Vector3.ZERO
	await _frames(20)
	map.apply_layout(1)
	await _wait_reshape(map)
	var top: float = m["body"].position.y + m["size"].y * 0.5
	_check("FOUNDRY: player carried up on a rising pillar", absf(p.global_position.y - top) < 0.4,
		"player y %.2f, pillar top %.2f" % [p.global_position.y, top])
	_check("FOUNDRY: carried player unharmed + not inside geometry", not p.dead and p.hp == Tuning.max_hp and _free_capsule(p.global_position + Vector3.UP * 0.05, 0.38))
	# edge case: half on the pillar footprint while it rises
	map.apply_layout(0)
	await _wait_reshape(map)
	await _frames(30)
	p.global_position = Vector3(c.x + m["size"].x * 0.5 - 0.1, 0.05, c.z)
	p.velocity = Vector3.ZERO
	await _frames(10)
	map.apply_layout(1)
	await _wait_reshape(map)
	await _frames(10)
	_check("FOUNDRY: player at a pillar edge is not trapped inside it", not p.dead and _free_capsule(p.global_position + Vector3.UP * 0.05, 0.38),
		str(p.global_position))
	map.apply_layout(0, true)
	await _wait_reshape(map)
	# vents (FORGE) hurt a player standing on them
	p.global_position = Vector3(-24, 0.1, -35)
	p.velocity = Vector3.ZERO
	p.hp = Tuning.max_hp
	await _frames(10)
	map.apply_layout(3)
	await _wait_reshape(map)
	await _frames(40)
	_check("FOUNDRY: open molten vent burns the player", p.hp < Tuning.max_hp, "hp %.0f" % p.hp)
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0
	map.apply_layout(0, true)
	await _wait_reshape(map)
	Game.god_mode = true

## Cathedral: flooding the crypt hurts a player inside; sealing it lifts the player to the nave.
func _flood_test(map: Node3D, p: Player) -> void:
	if p == null:
		return
	Game.god_mode = false
	map.reshape_warn_time = 0.5
	map.reshape_move_time = 1.5
	p.global_position = Vector3(0, -4.9, 0)
	p.velocity = Vector3.ZERO
	p.hp = Tuning.max_hp
	await _frames(20)
	map.apply_layout(1)
	await _wait_reshape(map)
	await _frames(30)
	_check("CATHEDRAL: flooded crypt burns + launches the player", p.hp < Tuning.max_hp, "hp %.0f" % p.hp)
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0
	map.apply_layout(0, true)
	await _wait_reshape(map)
	p.global_position = Vector3(2, -4.9, 2)
	p.velocity = Vector3.ZERO
	await _frames(30)
	map.apply_layout(2)
	await _wait_reshape(map)
	await _frames(10)
	_check("CATHEDRAL: sealing the crypt lifts the player to the nave floor", p.global_position.y > -0.3 and not p.dead and _free_capsule(p.global_position + Vector3.UP * 0.05, 0.38),
		str(p.global_position))
	map.apply_layout(0, true)
	await _wait_reshape(map)
	p.hp = Tuning.max_hp
	Game.god_mode = true
