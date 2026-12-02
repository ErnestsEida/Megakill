extends MapBase
## Map 3 "HELL PIT" - floating basalt islands over a lava sea (124 x 124 m).
## A central 12-sided island with a raised dais is joined by bridges to six outer islands at
## different heights. Jump pads fling you between neighbouring islands, rock spires rising from
## the lava are wall-jump anchors. Touching lava burns and launches you back up; enemies that fall in die.
## 0.3.0 layouts: ISLES (default), STEPPING STONES (basalt columns rise from the lava between the islands),
## MOLTEN TIDE (the lava sea rises, a few columns become life rafts), SPIRE FIELD (tall columns to wall-jump).

const R_OUT := 42.0        # outer island ring radius
const HALF_OUT := 8.0      # outer island apothem
const HALF_CENTER := 15.0  # central island apothem
const LAVA_Y := -8.0
const HEIGHTS := [0.0, 3.0, 6.0, 0.0, 3.0, 6.0]
const EDGE := 62.0

var m_basalt: StandardMaterial3D
var m_obsidian: StandardMaterial3D
var m_bone: StandardMaterial3D
var m_crack: StandardMaterial3D

var _islands: Array[Vector3] = []   # outer island top centers
var _columns: Array[Dictionary] = []  # {idx, pos: Vector2, half: bool (the +0.25 set)}
const COL_SIZE := 3.6
const COL_H := 16.0
const COL_REST_TOP := LAVA_Y - 1.5
var _dirs: Array[Vector3] = []

func _init() -> void:
	map_name = "HELL PIT"
	music_track = "combat_3"
	sun_color = Color(1.0, 0.7, 0.55)
	sun_energy = 0.8
	sun_rotation = Vector3(-35, 140, 0)
	for i in 6:
		var ang := -PI * 0.5 + TAU * float(i) / 6.0
		var d := Vector3(cos(ang), 0, sin(ang))
		_dirs.append(d)
		_islands.append(d * R_OUT + Vector3.UP * float(HEIGHTS[i]))

func make_environment() -> Environment:
	var env := themed_environment(Color(0.07, 0.01, 0.01), Color(0.6, 0.13, 0.04), Color(0.38, 0.1, 0.04), 0.0055, 0.45, 0.8)
	return env

func _make_materials() -> void:
	super._make_materials()
	m_basalt = tex_mat("stone", Color(0.24, 0.19, 0.18), Color(0.11, 0.09, 0.09), 0.18, 0.0, 0.95)
	m_obsidian = tex_mat("tile", Color(0.26, 0.19, 0.22), Color(0.15, 0.11, 0.13), 0.4, 0.3, 0.4)
	m_bone = tex_mat("brick", Color(0.62, 0.55, 0.47), Color(0.45, 0.4, 0.34), 0.4)
	m_crack = Mk.mat(Color(1.0, 0.35, 0.05), 1.2)
	mat_floor = m_basalt
	mat_wall = m_bone
	mat_prop = m_obsidian
	mat_accent = Mk.mat(Color(1.0, 0.4, 0.1), 1.2)

func build() -> void:
	moving_hazard("lava", Vector3(0, LAVA_Y, 0), Vector2(EDGE * 2 + 40, EDGE * 2 + 40), 35.0, 31.0)
	# containment: invisible walls + lid
	for s: float in [-1.0, 1.0]:
		invisible_box(Vector3(s * (EDGE + 0.5), 16, 0), Vector3(1, 50, EDGE * 2 + 2))
		invisible_box(Vector3(0, 16, s * (EDGE + 0.5)), Vector3(EDGE * 2 + 2, 50, 1))
	invisible_box(Vector3(0, 40.5, 0), Vector3(EDGE * 2 + 2, 1, EDGE * 2 + 2))

	_build_center()
	for i in 6:
		_build_outer(i)
	_build_spires()
	_build_lights()
	_build_movers()

## n-gon island; `alpha` = world xz-angle (atan2(z, x)) of one face normal.
func _island(top: Vector3, half: float, alpha: float, sides := 8) -> void:
	# n-gon footprint from overlapping rotated boxes, rocky cone underneath
	# union of sides/2 rectangles (2a x 2a*tan(pi/n)) rotated by 2pi/n = exact n-gon with apothem `half`
	var depth := 2.0 * half * tan(PI / float(sides))
	for k in sides / 2:
		var sb := platform(top, Vector2(half * 2, depth + 0.02), 3.0, m_basalt)
		sb.rotation.y = -(alpha + TAU * float(k) / float(sides))
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = half * 1.05
	cm.bottom_radius = half * 0.15
	cm.height = 12.0
	cm.radial_segments = sides
	cone.mesh = cm
	cone.material_override = m_basalt
	cone.position = top + Vector3.DOWN * 9.0
	cone.rotation.y = -(alpha + PI / float(sides))
	add_child(cone)
	# glowing cracks along the rim
	for k in sides:
		var a := alpha + TAU * float(k) / float(sides)
		var d := Vector3(cos(a), 0, sin(a))
		var strip := trim(top + d * (half - 0.02) + Vector3.DOWN * 1.6, Vector3(0.1, 0.25, half * 0.7), m_crack)
		strip.look_at(strip.global_position + d.cross(Vector3.UP), Vector3.UP)

func _build_center() -> void:
	_island(Vector3.ZERO, HALF_CENTER, 0.0, 12)
	# dais with ramps north/south
	platform(Vector3(0, 2.5, 0), Vector2(10, 10), 2.5, m_obsidian)
	for s: float in [-1.0, 1.0]:
		ramp(Vector3(0, 0, s * 11.0), Vector3(0, 0, -s), 6.0, 2.5, 4.0, m_obsidian)
	trim(Vector3(0, 2.52, 0), Vector3(6, 0.04, 6), m_crack)
	box(Vector3(0, 2.6, 0), Vector3(2.0, 0.3, 2.0), m_bone, self)   # rune plate (non-nav)
	# broken pillars (cover + wall jumps)
	for p: Vector3 in [Vector3(-9, 0, -9), Vector3(9, 0, -9), Vector3(-9, 0, 9), Vector3(9, 0, 9)]:
		pillar(p, 1.1, 7.0 + absf(p.x + p.z) * 0.15, m_bone)
	# bone cover arcs
	for a: float in [0.0, PI]:
		box(Vector3(cos(a) * 11.0, 0.8, sin(a) * 11.0), Vector3(1.2, 1.6, 5), m_bone)

func _build_outer(i: int) -> void:
	var top := _islands[i]
	var d := _dirs[i]
	_island(top, HALF_OUT, atan2(d.z, d.x), 8)   # one face points back at the centre
	# bridge / ramp from the central island face to this island's inner face
	var start := d * HALF_CENTER
	var length := R_OUT - HALF_OUT - HALF_CENTER
	ramp(start, d, length, top.y, 4.0, m_obsidian)
	trim(start + d * length * 0.5 + Vector3.UP * (top.y * 0.5 - 0.15), Vector3(4.1, 0.06, 0.06), m_crack)
	# small shrine / cover on each island
	var t := Vector3(-d.z, 0, d.x)
	box(top + d * 3.0 + t * 3.5 + Vector3.UP * 0.9, Vector3(1.2, 1.8, 1.2), m_bone)
	box(top + d * 3.0 - t * 3.5 + Vector3.UP * 0.9, Vector3(1.2, 1.8, 1.2), m_bone)
	var l := omni(top + Vector3.UP * 4.0 + d * 3.0, Color(1.0, 0.45, 0.15), 1.6, 14.0)
	l.shadow_enabled = false
	# jump pads toward both neighbours
	for k: int in [1, -1]:
		var other := _islands[(i + k + 6) % 6]
		var n := (other - top)
		n.y = 0.0
		n = n.normalized()
		var dy := other.y - top.y
		jump_pad(top + n * 5.0, 23.0 + maxf(dy, 0.0) * 1.2, n * 21.0, Color(1.0, 0.75, 0.2))

func _build_spires() -> void:
	# rock spires rising out of the lava between the bridges
	for i in 6:
		var ang := -PI * 0.5 + TAU * (float(i) + 0.5) / 6.0
		var p := Vector3(cos(ang), 0, sin(ang)) * 27.0
		pillar(p + Vector3.UP * LAVA_Y, 1.8, 22.0 - (i % 2) * 6.0 - LAVA_Y, m_basalt, false)
		trim(p + Vector3.UP * (12.0 - (i % 2) * 6.0), Vector3(3.8, 0.2, 3.8), m_crack)
	# floating rock chunks (decoration)
	for i in 10:
		var ang := TAU * float(i) / 10.0 + 0.3
		var r := 30.0 + float(i % 3) * 12.0
		var chunk := deco_box(Vector3(cos(ang) * r, 18.0 + float(i % 4) * 4.0, sin(ang) * r),
			Vector3(3 + i % 3, 2 + i % 2, 3), m_basalt)
		chunk.rotation = Vector3(0.3 * i, 0.7 * i, 0.2 * i)

func _build_lights() -> void:
	for x in range(-50, 51, 33):
		for z in range(-50, 51, 33):
			var l := omni(Vector3(x, LAVA_Y + 7.0, z), Color(1.0, 0.4, 0.1), 1.6, 26.0)
			l.shadow_enabled = false
	var c := omni(Vector3(0, 9, 0), Color(1.0, 0.55, 0.3), 2.0, 26.0)
	c.shadow_enabled = false

# ------------------------------------------------------------------ reshaping (0.3.0)
func _build_movers() -> void:
	layout_names = ["ISLES", "STEPPING STONES", "MOLTEN TIDE", "SPIRE FIELD"]
	for i in 6:
		for off: float in [0.25, 0.75]:
			var ang := -PI * 0.5 + TAU * (float(i) + off) / 6.0
			for r: float in [24.0, 32.0]:
				var pos := Vector2(cos(ang), sin(ang)) * r
				var idx := mover_box(Vector3(pos.x, COL_REST_TOP - COL_H * 0.5, pos.y), Vector3(COL_SIZE, COL_H, COL_SIZE),
					m_basalt, Color(1.0, 0.4, 0.08))
				_columns.append({"idx": idx, "pos": pos, "a": off < 0.5, "outer": r > 28.0})

func _col(c: Dictionary, top: float) -> Vector3:
	return Vector3(c["pos"].x, top - COL_H * 0.5, c["pos"].y)

func layout_targets(i: int) -> Dictionary:
	var out := {}
	match i:
		1:   # STEPPING STONES: every column breaks the surface, inner ring lower than outer
			for c in _columns:
				out[c["idx"]] = _col(c, 1.5 if c["outer"] else 0.0)
		2:   # MOLTEN TIDE: lava rises; the inner ring becomes life rafts
			for c in _columns:
				if not c["outer"]:
					out[c["idx"]] = _col(c, 0.8)
		3:   # SPIRE FIELD: one set shoots up as tall spires, the other as low stepping stones
			for c in _columns:
				out[c["idx"]] = _col(c, (8.0 if c["outer"] else 5.0) if c["a"] else 0.5)
	return out

func layout_hazards(i: int) -> Dictionary:
	if i == 2:
		return {"lava": LAVA_Y + 5.5}
	return {}

func _hazard_covers(_id: String, _p: Vector3) -> bool:
	return true

# ------------------------------------------------------------------ contract
func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(5, 0.1, 12))

func get_spawn_points() -> Array[Vector3]:
	var out: Array[Vector3] = [
		Vector3(-11, 0.5, -4), Vector3(11, 0.5, 4), Vector3(-6, 0.5, -12), Vector3(6, 0.5, -12),
		Vector3(-3, 3.0, -3), Vector3(3, 3.0, 3),
	]
	for i in 6:
		var top := _islands[i]
		var d := _dirs[i]
		out.append(top + d * 4.5 + Vector3.UP * 0.5)
		out.append(top - d * 3.0 + Vector3.UP * 0.5)
	return filter_spawns(out)

func get_air_spawn_points() -> Array[Vector3]:
	var out: Array[Vector3] = [Vector3(0, 12, -18), Vector3(0, 12, 18)]
	for i in 6:
		out.append(_islands[i] + Vector3.UP * 8.0)
	return filter_spawns(out)

func get_portal_position() -> Vector3:
	return Vector3(0, 4.0, 0)

func get_bounds() -> AABB:
	return AABB(Vector3(-EDGE, LAVA_Y, -EDGE), Vector3(EDGE * 2, 40.0 - LAVA_Y, EDGE * 2))
