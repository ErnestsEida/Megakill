extends MapBase
## Practice room: open training hall with cover, a raised platform, a wall-jump shaft and ramps.
## No rounds; the practice panel (Tab) spawns anything.

func _init() -> void:
	map_name = "PRACTICE ROOM"
	music_track = "menu"
	sun_color = Color(0.85, 0.9, 1.0)
	sun_energy = 1.0

func build() -> void:
	var accent := tex_mat_safe(Color(0.25, 0.3, 0.38), Color(0.2, 0.24, 0.3))
	box(Vector3(0, -0.5, 0), Vector3(72, 1, 72), mat_floor)
	for w in [[Vector3(-36, 8, 0), Vector3(2, 18, 72)], [Vector3(36, 8, 0), Vector3(2, 18, 72)],
			[Vector3(0, 8, -36), Vector3(72, 18, 2)], [Vector3(0, 8, 36), Vector3(72, 18, 2)]]:
		box(w[0], w[1], mat_wall)
	invisible_box(Vector3(0, 17.5, 0), Vector3(72, 1, 72))
	# central platform + ramps
	box(Vector3(0, 1.5, -8), Vector3(12, 3, 10), accent)
	ramp(Vector3(0, 0, 4), Vector3(0, 0, -1), 7.0, 3.0, 4.0)
	ramp(Vector3(0, 0, -20), Vector3(0, 0, 1), 7.0, 3.0, 4.0)
	# cover blocks
	for c in [Vector3(-14, 1, 6), Vector3(14, 1, 6), Vector3(-20, 1, -14), Vector3(20, 1, -14), Vector3(0, 1, 16)]:
		box(c, Vector3(4, 2, 1.5), mat_prop)
	# pillars
	for pp in [Vector3(-24, 0, 20), Vector3(24, 0, 20), Vector3(-24, 0, -24), Vector3(24, 0, -24)]:
		box(pp + Vector3(0, 6, 0), Vector3(2.5, 12, 2.5))
	# wall-jump shaft + high ledge
	box(Vector3(30, 5, -30), Vector3(1, 10, 6))
	box(Vector3(33.5, 9.5, -30), Vector3(3, 1, 8), accent)
	# side balcony with ramp
	box(Vector3(-31, 2, 0), Vector3(8, 4, 20), mat_prop)
	ramp(Vector3(-31, 0, 22), Vector3(0, 0, -1), 12.0, 4.0, 4.0)
	for lp in [Vector3(-18, 14, -18), Vector3(18, 14, -18), Vector3(-18, 14, 18), Vector3(18, 14, 18)]:
		omni(lp, Color(0.9, 0.95, 1.0), 1.8, 30.0)

func tex_mat_safe(a: Color, b: Color) -> StandardMaterial3D:
	return grid_mat(a, b, 0.5)

func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(0, 0.1, 26))

func get_spawn_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in 12:
		var a := i * TAU / 12.0
		out.append(Vector3(cos(a) * 24.0, 0.5, sin(a) * 24.0 - 4.0))
	return out

func get_portal_position() -> Vector3:
	return Vector3(0, 3.0, -8)

func get_bounds() -> AABB:
	return AABB(Vector3(-34, 0, -34), Vector3(68, 16, 68))

func make_environment() -> Environment:
	var env := super.make_environment()
	var sm: ProceduralSkyMaterial = env.sky.sky_material
	sm.sky_top_color = Color(0.15, 0.2, 0.32)
	sm.sky_horizon_color = Color(0.45, 0.5, 0.6)
	sm.ground_horizon_color = Color(0.3, 0.32, 0.38)
	env.fog_light_color = Color(0.4, 0.45, 0.55)
	return env
