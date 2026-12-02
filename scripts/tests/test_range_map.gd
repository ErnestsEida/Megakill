extends MapBase
## Deterministic test range for the automated core tests: the original 0.0.1 Arena_01 layout
## (start corridor z 30..52, 60x60 arena, pillars, central platform, side ledges, exit corridor).
## Not part of the map rotation.

func _init() -> void:
	map_name = "TEST RANGE"
	music_track = "combat_1"

func build() -> void:
	# ---- start corridor (z 30..52)
	box(Vector3(0, -0.5, 41), Vector3(10, 1, 22), mat_floor)
	box(Vector3(-5.5, 4, 41), Vector3(1, 10, 22))
	box(Vector3(5.5, 4, 41), Vector3(1, 10, 22))
	box(Vector3(0, 9.5, 41), Vector3(12, 1, 22))
	box(Vector3(0, 4, 52.5), Vector3(12, 10, 1))

	# ---- arena (x -30..30, z -30..30)
	box(Vector3(0, -0.5, 0), Vector3(62, 1, 62), mat_floor)
	box(Vector3(-31, 12, 0), Vector3(2, 26, 62))
	box(Vector3(31, 12, 0), Vector3(2, 26, 62))
	var ceiling := box(Vector3(0, 25.4, 0), Vector3(62, 1, 62))   # invisible lid keeps players inside
	ceiling.get_child(1).queue_free()
	# south wall with entrance gap (x -5..5, y 0..9)
	box(Vector3(-18, 12, 31), Vector3(26, 26, 2))
	box(Vector3(18, 12, 31), Vector3(26, 26, 2))
	box(Vector3(0, 17, 31), Vector3(10, 16, 2))
	# north wall with exit gap
	box(Vector3(-18, 12, -31), Vector3(26, 26, 2))
	box(Vector3(18, 12, -31), Vector3(26, 26, 2))
	box(Vector3(0, 17, -31), Vector3(10, 16, 2))

	# pillars
	for p in [Vector3(-12, 0, -12), Vector3(12, 0, -12), Vector3(-12, 0, 12), Vector3(12, 0, 12)]:
		box(p + Vector3(0, 7, 0), Vector3(3, 14, 3))
	# central platform with ramps
	box(Vector3(0, 1, 0), Vector3(10, 2, 10), mat_prop)
	ramp(Vector3(0, 0, 11), Vector3(0, 0, -1), 6.0, 2.0, 4.0)
	ramp(Vector3(0, 0, -11), Vector3(0, 0, 1), 6.0, 2.0, 4.0)
	# side ledges (4m high) along east/west walls, reachable by ramps
	box(Vector3(-26.5, 2, 0), Vector3(7, 4, 16), mat_prop)
	box(Vector3(26.5, 2, 0), Vector3(7, 4, 16), mat_prop)
	ramp(Vector3(-26.5, 0, 19), Vector3(0, 0, -1), 11.0, 4.0, 4.0)
	ramp(Vector3(26.5, 0, -19), Vector3(0, 0, 1), 11.0, 4.0, 4.0)
	# low cover
	for c in [Vector3(-6, 0.75, -20), Vector3(6, 0.75, 20), Vector3(-20, 0.75, -4), Vector3(20, 0.75, 4), Vector3(0, 0.75, 22)]:
		box(c, Vector3(4, 1.5, 1.5), mat_prop)
	# tall wall-jump shaft in the north-east corner
	box(Vector3(22, 6, -26), Vector3(1, 12, 6))
	box(Vector3(27, 11.5, -26), Vector3(6, 1, 6), mat_prop)

	# ---- exit corridor (z -30..-52)
	box(Vector3(0, -0.5, -41), Vector3(10, 1, 22), mat_floor)
	box(Vector3(-5.5, 4, -41), Vector3(1, 10, 22))
	box(Vector3(5.5, 4, -41), Vector3(1, 10, 22))
	box(Vector3(0, 9.5, -41), Vector3(12, 1, 22))
	box(Vector3(0, 4, -52.5), Vector3(12, 10, 1))


func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(0, 0.1, 46))

func get_spawn_points() -> Array[Vector3]:
	return [Vector3(-20, 0.5, -20), Vector3(20, 0.5, -20), Vector3(-20, 0.5, 18), Vector3(20, 0.5, 18)]

func get_bounds() -> AABB:
	# arena + both corridors
	return AABB(Vector3(-30, 0, -52), Vector3(60, 24, 104))
