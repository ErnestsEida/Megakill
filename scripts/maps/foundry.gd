extends MapBase
## Map 1 "FOUNDRY" - industrial hall (96 x 96 m). Central furnace tower with ramps, catwalks along both
## long walls joined by an overhead bridge, smelting room to the north, loading bay to the south
## (both through doorways), a wall-jump shaft to a sniper perch, jump pads up to the catwalks.
## 0.3.0: a grid of hydraulic pillars in the main hall rises/sinks between rounds, molten vents open in
## the smelting room (layouts: FLAT, PILLAR FIELD, STAIRWAY, FORGE).

const W := 48.0          # half size
const CAT_Y := 8.0       # catwalk height
const FURNACE_Y := 5.0
const P_SIZE := 4.0      # pillar footprint
const P_H := 7.0         # pillar body height (max raise 6 m)
const P_FLUSH := -0.03   # top just under the floor when lowered

var _pillars: Array[Dictionary] = []   # {idx, gx, gz, pos}

var m_plate: StandardMaterial3D
var m_brick: StandardMaterial3D
var m_rust: StandardMaterial3D
var m_hazard: StandardMaterial3D
var m_dark: StandardMaterial3D
var m_molten: StandardMaterial3D

func _init() -> void:
	map_name = "FOUNDRY"
	music_track = "combat_1"
	sun_color = Color(1.0, 0.78, 0.6)
	sun_energy = 1.0
	sun_rotation = Vector3(-58, 30, 0)

func make_environment() -> Environment:
	var env := themed_environment(Color(0.13, 0.11, 0.11), Color(0.62, 0.36, 0.22), Color(0.36, 0.27, 0.22), 0.0045, 0.5, 0.55)
	return env

func _make_materials() -> void:
	super._make_materials()
	mat_floor = tex_mat("plate", Color(0.36, 0.36, 0.38), Color(0.25, 0.25, 0.27), 0.25, 0.5, 0.65)
	mat_wall = tex_mat("brick", Color(0.36, 0.23, 0.18), Color(0.22, 0.15, 0.12), 0.35)
	mat_prop = tex_mat("plate", Color(0.42, 0.4, 0.38), Color(0.3, 0.28, 0.27), 0.4, 0.4, 0.7)
	m_rust = tex_mat("stone", Color(0.5, 0.26, 0.12), Color(0.3, 0.16, 0.1), 0.3, 0.5, 0.8)
	m_hazard = tex_mat("hazard", Color(0.95, 0.72, 0.1), Color(0.1, 0.1, 0.1), 0.5)
	m_dark = tex_mat("plate", Color(0.2, 0.2, 0.22), Color(0.14, 0.14, 0.15), 0.4, 0.6, 0.6)
	m_molten = Mk.mat(Color(1.0, 0.45, 0.08), 4.0)
	mat_accent = Mk.mat(Color(1.0, 0.5, 0.15), 1.1)

func build() -> void:
	# ---------------------------------------------------------------- shell
	platform(Vector3(0, 0, 0), Vector2(W * 2 + 4, W * 2 + 4), 1.0, mat_floor)
	box(Vector3(-W - 1, 15, 0), Vector3(2, 30, W * 2 + 4))
	box(Vector3(W + 1, 15, 0), Vector3(2, 30, W * 2 + 4))
	box(Vector3(0, 15, -W - 1), Vector3(W * 2 + 4, 30, 2))
	box(Vector3(0, 15, W + 1), Vector3(W * 2 + 4, 30, 2))
	invisible_box(Vector3(0, 30.5, 0), Vector3(W * 2 + 4, 1, W * 2 + 4))
	# wall decoration: pipes + buttresses
	for side: float in [-1.0, 1.0]:
		deco_cyl(Vector3(side * (W - 0.6), 16, 0), 0.5, W * 2, m_rust, Vector3(90, 0, 0))
		deco_cyl(Vector3(side * (W - 0.6), 17.4, 0), 0.3, W * 2, m_dark, Vector3(90, 0, 0))
		deco_cyl(Vector3(0, 20, side * (W - 0.6)), 0.6, W * 2, m_rust, Vector3(0, 0, 90))
		for z in range(-40, 41, 16):
			deco_box(Vector3(side * (W - 0.8), 15, z), Vector3(1.6, 30, 2.0), mat_wall)

	# ---------------------------------------------------------------- inner walls -> north smelting room / south loading bay
	wall_x(-30, -W, W, 10, 1.5, [[-28, 8, 6], [0, 10, 7], [28, 8, 6]], mat_wall)
	wall_x(30, -W, W, 10, 1.5, [[-28, 8, 6], [0, 12, 8], [28, 8, 6]], mat_wall)
	for z: float in [-30.0, 30.0]:
		trim(Vector3(0, 10.05, z), Vector3(W * 2, 0.1, 1.6), Color(1.0, 0.5, 0.15), 0.8)

	_build_furnace()
	_build_catwalks()
	_build_north_room()
	_build_south_room()
	_build_shaft()
	_build_cover()
	_build_lights()
	_build_movers()

func _build_furnace() -> void:
	# tower platform (top at FURNACE_Y), ramps N + S, chimney with molten slits
	platform(Vector3(0, FURNACE_Y, 0), Vector2(16, 16), FURNACE_Y, m_dark)
	for s: float in [-1.0, 1.0]:
		ramp(Vector3(0, 0, s * 20.0), Vector3(0, 0, -s), 12.0, FURNACE_Y, 5.0, m_hazard)
		trim(Vector3(s * 8.05, FURNACE_Y - 0.3, 0), Vector3(0.1, 0.4, 16), m_hazard)
	trim(Vector3(0, FURNACE_Y - 0.3, 8.05), Vector3(16, 0.4, 0.1), m_hazard)
	trim(Vector3(0, FURNACE_Y - 0.3, -8.05), Vector3(16, 0.4, 0.1), m_hazard)
	box(Vector3(0, FURNACE_Y + 9.0, 0), Vector3(4, 18, 4), m_rust)
	for i in 4:
		var y := FURNACE_Y + 2.0 + i * 3.5
		for d: Vector3 in [Vector3(2.02, 0, 0), Vector3(-2.02, 0, 0), Vector3(0, 0, 2.02), Vector3(0, 0, -2.02)]:
			var sz := Vector3(0.06, 1.2, 2.4) if d.x != 0 else Vector3(2.4, 1.2, 0.06)
			trim(Vector3(0, y, 0) + d, sz, m_molten)
	var crown := omni(Vector3(0, FURNACE_Y + 19.0, 0), Color(1.0, 0.45, 0.1), 3.0, 22.0)
	crown.shadow_enabled = false
	# low guard walls on the tower (cover up top)
	box(Vector3(-5, FURNACE_Y + 0.6, -6.5), Vector3(4, 1.2, 0.6), m_dark)
	box(Vector3(5, FURNACE_Y + 0.6, 6.5), Vector3(4, 1.2, 0.6), m_dark)
	omni(Vector3(0, FURNACE_Y + 3.0, 6), Color(1.0, 0.5, 0.2), 1.5, 12.0)

func _build_catwalks() -> void:
	# east + west catwalks along the long walls, overhead bridge at z = -20
	for s: float in [-1.0, 1.0]:
		var x: float = s * (W - 3.0)
		platform(Vector3(x, CAT_Y, 0), Vector2(6, 58), 0.6, m_dark)
		trim(Vector3(x - s * 3.0, CAT_Y - 0.15, 0), Vector3(0.12, 0.3, 58), m_hazard)
		var gap: float = 5.0 * s   # where the ramp landing joins the catwalk
		railing(Vector3(x - s * 3.0, CAT_Y, -29), Vector3(x - s * 3.0, CAT_Y, gap - 4.0), 1.1)
		railing(Vector3(x - s * 3.0, CAT_Y, gap + 4.0), Vector3(x - s * 3.0, CAT_Y, 29), 1.1)
		# supports
		for z in range(-26, 27, 13):
			deco_box(Vector3(x - s * 2.6, CAT_Y * 0.5 - 0.3, z), Vector3(0.4, CAT_Y - 0.6, 0.4), m_rust)
		# jump pad from the floor up to the catwalk
		jump_pad(Vector3(s * 36.0, 0, s * -10.0), 27.0, Vector3(s * 6.0, 0, 0), Color(1.0, 0.65, 0.2))
	# ramps: east one climbs northwards from the south, west one climbs southwards from the north
	ramp(Vector3(39.5, 0, 26), Vector3(0, 0, -1), 18.0, CAT_Y, 4.0, m_hazard)
	platform(Vector3(40.0, CAT_Y, 5.0), Vector2(5, 6), 0.6, m_dark)
	ramp(Vector3(-39.5, 0, -26), Vector3(0, 0, 1), 18.0, CAT_Y, 4.0, m_hazard)
	platform(Vector3(-40.0, CAT_Y, -5.0), Vector2(5, 6), 0.6, m_dark)
	# overhead bridge
	platform(Vector3(0, CAT_Y, -20), Vector2(W * 2 - 12, 4), 0.6, m_dark)
	trim(Vector3(0, CAT_Y - 0.15, -22.05), Vector3(W * 2 - 12, 0.3, 0.1), m_hazard)
	trim(Vector3(0, CAT_Y - 0.15, -17.95), Vector3(W * 2 - 12, 0.3, 0.1), m_hazard)
	box(Vector3(0, CAT_Y + 0.7, -20), Vector3(3, 1.4, 1.0), m_rust)   # cover on the bridge
	for x: float in [-24.0, 24.0]:
		pillar(Vector3(x, 0, -20), 0.6, CAT_Y - 0.6, m_rust, false)

func _build_north_room() -> void:
	# smelting room: crucibles of molten metal, raised pouring platform at the back
	platform(Vector3(0, 2.5, -43), Vector2(40, 8), 2.5, m_dark)
	ramp(Vector3(-24, 0, -43), Vector3(1, 0, 0), 4.0, 2.5, 6.0, m_hazard)
	ramp(Vector3(24, 0, -43), Vector3(-1, 0, 0), 4.0, 2.5, 6.0, m_hazard)
	for x: float in [-36.0, 36.0]:
		box(Vector3(x, 1.5, -40), Vector3(5, 3, 5), m_rust)          # crucible body
		trim(Vector3(x, 3.05, -40), Vector3(4.2, 0.1, 4.2), m_molten)  # molten top
		var l := omni(Vector3(x, 5, -40), Color(1.0, 0.45, 0.1), 3.0, 16.0)
		l.shadow_enabled = false
	# hanging ladle / chain deco
	for x: float in [-12.0, 12.0]:
		deco_box(Vector3(x, 18, -43), Vector3(0.15, 16, 0.15), m_dark)
		deco_box(Vector3(x, 9.5, -43), Vector3(2.2, 1.4, 2.2), m_rust)
	# molten channel along the back wall (visual)
	trim(Vector3(0, 2.52, -47.3), Vector3(40, 0.05, 1.0), m_molten)
	for x: float in [-14.0, 14.0]:
		crate(Vector3(x, 0, -34), Vector3(3, 1.6, 2))

func _build_south_room() -> void:
	# loading bay: container stacks, shutter decoration, spawn zone for the player
	for x: float in [-38.0, 38.0]:
		crate(Vector3(x, 0, 40), Vector3(6, 2.6, 3), m_rust)
		crate(Vector3(x + signf(x) * -0.5, 2.6, 40), Vector3(4, 2.0, 3), mat_prop)
	for x: float in [-18.0, 18.0]:
		crate(Vector3(x, 0, 44), Vector3(3, 1.4, 3))
	for x in range(-40, 41, 10):
		deco_box(Vector3(x, 5, W - 0.2), Vector3(8, 8, 0.3), m_dark)
		trim(Vector3(x, 9.2, W - 0.3), Vector3(8, 0.2, 0.2), Color(1.0, 0.6, 0.2), 1.5)

func _build_shaft() -> void:
	# wall-jump shaft (two parallel walls 4 m apart) leading to a sniper perch at y = 7
	box(Vector3(-30, 6, 18), Vector3(1, 12, 8), m_rust)
	box(Vector3(-25, 6, 18), Vector3(1, 12, 8), m_rust)
	platform(Vector3(-27.5, 7.0, 24), Vector2(10, 4), 0.6, m_dark)
	trim(Vector3(-27.5, 6.85, 21.95), Vector3(10, 0.3, 0.1), m_hazard)
	for y: float in [3.0, 6.0, 9.0]:
		trim(Vector3(-29.45, y, 18), Vector3(0.1, 0.12, 6), Color(1.0, 0.6, 0.2), 2.0)
		trim(Vector3(-25.55, y, 18), Vector3(0.1, 0.12, 6), Color(1.0, 0.6, 0.2), 2.0)

func _build_cover() -> void:
	# scattered crates / barriers on the main floor
	var spots := [
		[Vector3(-16, 0, -8), Vector3(3, 1.4, 1.4)], [Vector3(16, 0, 8), Vector3(3, 1.4, 1.4)],
		[Vector3(-22, 0, 8), Vector3(2, 2, 2)], [Vector3(22, 0, -8), Vector3(2, 2, 2)],
		[Vector3(-10, 0, 24), Vector3(4, 1.2, 1.2)], [Vector3(10, 0, -25), Vector3(4, 1.2, 1.2)],
		[Vector3(30, 0, 18), Vector3(2.4, 2.4, 2.4)], [Vector3(-30, 0, -14), Vector3(2.4, 2.4, 2.4)],
		[Vector3(28, 0, -24), Vector3(1.6, 1.2, 4)], [Vector3(-12, 0, -26), Vector3(1.6, 1.2, 3)],
	]
	for s in spots:
		crate(s[0], s[1])
	# horizontal pipes you can slide under / jump over
	for z: float in [12.0, -12.0]:
		box(Vector3((-24.0 if z > 0 else 24.0), 1.9, z), Vector3(10, 0.6, 0.6), m_rust)

func _build_lights() -> void:
	for p: Vector3 in [Vector3(-24, 14, -10), Vector3(24, 14, -10), Vector3(-24, 14, 14), Vector3(24, 14, 14),
			Vector3(0, 14, -38), Vector3(0, 14, 40)]:
		var l := omni(p, Color(1.0, 0.68, 0.42), 2.2, 34.0)
		l.shadow_enabled = false
	for p: Vector3 in [Vector3(-44, 10, -26), Vector3(44, 10, 26), Vector3(-44, 10, 26), Vector3(44, 10, -26)]:
		omni(p, Color(1.0, 0.5, 0.2), 1.6, 14.0)

# ------------------------------------------------------------------ reshaping (0.3.0)
func _build_movers() -> void:
	layout_names = ["FLAT", "PILLAR FIELD", "STAIRWAY", "FORGE"]
	var portal := get_portal_position()
	var gx := 0
	for x in range(-36, 37, 6):
		var gz := 0
		for z in range(-14, 27, 6):
			var c := Vector2(x, z)
			if c.distance_to(Vector2(portal.x, portal.z)) < 6.0:
				gz += 1
				continue
			if area_free(c, Vector2(P_SIZE, P_SIZE) * 0.5, 0.05, 6.0 + 2.6, 0.8):
				var rest := Vector3(x, P_FLUSH - P_H * 0.5, z)
				var idx := mover_box(rest, Vector3(P_SIZE, P_H, P_SIZE), m_dark, Color(1.0, 0.45, 0.1))
				_pillars.append({"idx": idx, "gx": gx, "gz": gz, "pos": Vector2(x, z)})
			gz += 1
		gx += 1
	# molten vents in the smelting room floor (below the floor = off)
	for s: float in [-1.0, 1.0]:
		moving_hazard("vent_%d" % int(s), Vector3(s * 24.0, -1.2, -35.0), Vector2(10, 4), 25.0, 24.0, Color(1.0, 0.4, 0.05))
		# hazard-striped frame around the vent grate
		for e in [[Vector3(0, 0, 2.3), Vector3(10.8, 0.04, 0.5)], [Vector3(0, 0, -2.3), Vector3(10.8, 0.04, 0.5)],
				[Vector3(5.3, 0, 0), Vector3(0.5, 0.04, 4.1)], [Vector3(-5.3, 0, 0), Vector3(0.5, 0.04, 4.1)]]:
			trim(Vector3(s * 24.0, 0.02, -35.0) + e[0], e[1], m_hazard, 0.6)

func _top(i: Dictionary, h: float) -> Vector3:
	return Vector3(i["pos"].x, P_FLUSH + h - P_H * 0.5, i["pos"].y)

func layout_targets(i: int) -> Dictionary:
	var out := {}
	match i:
		1:   # PILLAR FIELD: checkerboard of 1.5 / 3 / 4.5 m blocks
			for p in _pillars:
				if (p["gx"] + p["gz"]) % 2 == 0:
					out[p["idx"]] = _top(p, 1.5 + 1.5 * float((p["gx"] * 7 + p["gz"] * 3) % 3))
		2:   # STAIRWAY: alternate rows climb toward the catwalks, flush rows stay as corridors
			for p in _pillars:
				if p["gz"] % 2 == 1:
					var h := clampf((absf(p["pos"].x) - 4.0) / 32.0 * 6.0, 0.8, 6.0)
					out[p["idx"]] = _top(p, snappedf(h, 0.6))
		3:   # FORGE: random crusher blocks + vents open
			for p in _pillars:
				if layout_rng.randf() < 0.35:
					out[p["idx"]] = _top(p, layout_rng.randf_range(2.0, 6.0))
	return out

func layout_hazards(i: int) -> Dictionary:
	if i == 3:
		return {"vent_-1": 0.06, "vent_1": 0.06}
	return {}

func _hazard_covers(id: String, p: Vector3) -> bool:
	var cx := 24.0 * (1.0 if id == "vent_1" else -1.0)
	return absf(p.x - cx) < 5.5 and absf(p.z + 35.0) < 2.5

# ------------------------------------------------------------------ contract
func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(0, 0.1, 40))

func get_spawn_points() -> Array[Vector3]:
	return filter_spawns([
		# main hall
		Vector3(-20, 0.5, -14), Vector3(20, 0.5, -14), Vector3(-18, 0.5, 18), Vector3(18, 0.5, 18),
		Vector3(-34, 0.5, 2), Vector3(34, 0.5, -2), Vector3(-8, 0.5, -16), Vector3(8, 0.5, 15),
		# smelting room (north) incl. pouring platform
		Vector3(-30, 0.5, -38), Vector3(-10, 0.5, -36), Vector3(10, 0.5, -36), Vector3(30, 0.5, -38),
		Vector3(-8, 3.0, -44), Vector3(8, 3.0, -44),
		# loading bay corners (south)
		Vector3(-28, 0.5, 44), Vector3(28, 0.5, 44),
		# furnace top
		Vector3(5, FURNACE_Y + 0.5, -4), Vector3(-5, FURNACE_Y + 0.5, 4),
		# catwalks + bridge
		Vector3(45, CAT_Y + 0.5, -24), Vector3(45, CAT_Y + 0.5, 22), Vector3(-45, CAT_Y + 0.5, 24),
		Vector3(-45, CAT_Y + 0.5, -22), Vector3(-16, CAT_Y + 0.5, -20), Vector3(16, CAT_Y + 0.5, -20),
	])

func get_air_spawn_points() -> Array[Vector3]:
	return filter_spawns([
		Vector3(-20, 12, -6), Vector3(20, 12, 6), Vector3(0, 16, -26), Vector3(0, 16, 22),
		Vector3(-30, 14, -40), Vector3(30, 14, -40), Vector3(-30, 13, 24), Vector3(30, 13, -28),
	])

func get_portal_position() -> Vector3:
	return Vector3(-16, 1.5, 22)

func get_bounds() -> AABB:
	return AABB(Vector3(-W, 0, -W), Vector3(W * 2, 30, W * 2))
