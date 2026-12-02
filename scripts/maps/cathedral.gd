extends MapBase
## Map 2 "CATHEDRAL" - gothic nave (92 x 112 m). Pillar rows split the nave from the side aisles,
## balconies (triforium) run above the aisles, a crypt pit sinks into the middle of the nave,
## side chapels open off the aisles and a raised altar apse with a rose window closes the north end.
## 0.3.0 layouts: NAVE (default), FLOODED CRYPT (acid fills the pit), SEALED CRYPT (the crypt floor
## rises flush with the nave, ramps sink), RELIQUARY (tomb blocks rise in the aisles and nave).

const HX := 31.0        # outer aisle wall x
const HZ := 56.0        # half length
const ROOF := 34.0
const BAL_Y := 9.0      # balcony height
const PIT := 8.0        # pit half size
const PIT_Y := -5.0

var m_stone: StandardMaterial3D
var m_tile: StandardMaterial3D
var m_dark: StandardMaterial3D
var m_gold: StandardMaterial3D
var m_wood: StandardMaterial3D
var m_cloth: StandardMaterial3D

var _lift := -1
var _crypt_ramps: Array[int] = []
var _tombs: Array[Dictionary] = []    # {idx, pos, zone}
const TOMB_H := 4.0

const GLASS := [Color(0.85, 0.15, 0.2), Color(0.25, 0.35, 1.0), Color(0.6, 0.2, 0.9), Color(1.0, 0.7, 0.2)]

func _init() -> void:
	map_name = "CATHEDRAL"
	music_track = "combat_2"
	sun_color = Color(0.6, 0.6, 0.9)
	sun_energy = 0.25
	sun_rotation = Vector3(-70, -20, 0)
	sun_shadows = false

func make_environment() -> Environment:
	var env := themed_environment(Color(0.06, 0.05, 0.12), Color(0.25, 0.2, 0.4), Color(0.22, 0.18, 0.36), 0.009, 0.55, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.25, 0.42)
	env.ambient_light_energy = 1.15
	return env

func _make_materials() -> void:
	super._make_materials()
	m_stone = tex_mat("brick", Color(0.42, 0.4, 0.44), Color(0.3, 0.29, 0.33), 0.3)
	m_tile = tex_mat("tile", Color(0.36, 0.34, 0.38), Color(0.2, 0.18, 0.22), 0.35, 0.1, 0.5)
	m_dark = tex_mat("stone", Color(0.22, 0.21, 0.25), Color(0.13, 0.12, 0.15), 0.25)
	m_gold = Mk.mat(Color(0.9, 0.68, 0.3), 0.5)
	m_wood = tex_mat("plate", Color(0.32, 0.18, 0.1), Color(0.24, 0.13, 0.08), 0.6)
	m_cloth = Mk.mat(Color(0.5, 0.06, 0.08))
	mat_floor = m_tile
	mat_wall = m_stone
	mat_prop = m_dark
	mat_accent = Mk.mat(Color(0.7, 0.55, 1.0), 1.0)

func build() -> void:
	_build_shell()
	_build_nave()
	_build_balconies()
	_build_pit()
	_build_apse()
	_build_chapels()
	_build_lights()
	_build_movers()

func _build_shell() -> void:
	# floor with a hole for the crypt pit
	var big := Vector2(HX * 2 + 2, HZ * 2 + 2)
	var hole := PIT
	platform(Vector3(0, 0, -(HZ + 1 + hole) * 0.5), Vector2(big.x, HZ + 1 - hole), 1.0, mat_floor)
	platform(Vector3(0, 0, (HZ + 1 + hole) * 0.5), Vector2(big.x, HZ + 1 - hole), 1.0, mat_floor)
	platform(Vector3(-(HX + 1 + hole) * 0.5, 0, 0), Vector2(HX + 1 - hole, hole * 2), 1.0, mat_floor)
	platform(Vector3((HX + 1 + hole) * 0.5, 0, 0), Vector2(HX + 1 - hole, hole * 2), 1.0, mat_floor)
	# outer walls (aisle walls have chapel doorways at z = -18)
	wall_z(-HX - 0.75, -HZ, HZ, ROOF, 1.5, [[-18, 8, 7]], m_stone)
	wall_z(HX + 0.75, -HZ, HZ, ROOF, 1.5, [[-18, 8, 7]], m_stone)
	wall_x(-HZ - 0.75, -HX - 1.5, HX + 1.5, ROOF, 1.5, [], m_stone)
	wall_x(HZ + 0.75, -HX - 1.5, HX + 1.5, ROOF, 1.5, [], m_stone)
	# vaulted roof (visible) + invisible lid
	box(Vector3(0, ROOF + 0.5, 0), Vector3(HX * 2 + 4, 1, HZ * 2 + 4), m_dark, self)
	for z in range(-50, 51, 10):
		deco_box(Vector3(0, ROOF - 0.6, z), Vector3(HX * 2, 0.8, 0.8), m_stone)
	for x: float in [-18.0, 18.0]:
		deco_box(Vector3(x, ROOF - 0.6, 0), Vector3(0.8, 0.8, HZ * 2), m_stone)
	# clerestory windows high on the outer walls + stained glass lights
	var i := 0
	for z in range(-45, 46, 10):
		for s: float in [-1.0, 1.0]:
			var c: Color = GLASS[(i + (1 if s > 0 else 0)) % GLASS.size()]
			window_glow(Vector3(s * (HX - 0.05), 19, z), Vector3(0.2, 9, 3.2), c, Vector3.ZERO)
			deco_box(Vector3(s * (HX - 0.05), 24.2, z), Vector3(0.3, 1.2, 1.6), m_stone)
			var l := omni(Vector3(s * (HX - 4.0), 18, z), c, 1.6, 16.0)
			l.shadow_enabled = false
		i += 1

func _build_nave() -> void:
	# pillar rows between nave and aisles
	for z in range(-40, 41, 10):
		for s: float in [-1.0, 1.0]:
			pillar(Vector3(s * 18.0, 0, z), 1.3, ROOF - 1.0, m_stone)
			trim(Vector3(s * 18.0, BAL_Y + 0.3, z), Vector3(2.9, 0.15, 2.9), m_gold)
	# pews (low cover), centre aisle left open
	for z: float in [-26.0, -22.0, -18.0, 14.0, 18.0, 22.0, 26.0, 30.0, 34.0, 38.0]:
		for s: float in [-1.0, 1.0]:
			box(Vector3(s * 7.5, 0.45, z), Vector3(6, 0.9, 0.7), m_wood)
			deco_box(Vector3(s * 7.5, 1.1, z + 0.3), Vector3(6, 0.5, 0.12), m_wood)
	# carpet runner
	deco_box(Vector3(0, 0.02, 30), Vector3(3, 0.04, 40), m_cloth, false)
	deco_box(Vector3(0, 0.02, -24), Vector3(3, 0.04, 22), m_cloth, false)
	# jump pads up to the balconies
	for s: float in [-1.0, 1.0]:
		jump_pad(Vector3(s * 13.0, 0, 3.0 * s), 27.5, Vector3(s * 7.0, 0, 0), Color(0.6, 0.4, 1.0))
		jump_pad(Vector3(s * 13.0, 0, -35.0), 27.5, Vector3(s * 7.0, 0, 0), Color(0.6, 0.4, 1.0))

func _build_balconies() -> void:
	for s: float in [-1.0, 1.0]:
		var x := s * 25.0
		platform(Vector3(x, BAL_Y, 0), Vector2(11.5, 72), 0.8, m_dark)
		trim(Vector3(s * 19.3, BAL_Y - 0.4, 0), Vector3(0.12, 0.2, 72), m_gold)
		railing(Vector3(s * 19.5, BAL_Y, -36), Vector3(s * 19.5, BAL_Y, -2), 1.1, m_dark)
		railing(Vector3(s * 19.5, BAL_Y, 2), Vector3(s * 19.5, BAL_Y, 36), 1.1, m_dark)
		# balcony cover: stone parapets
		for z: float in [-24.0, 0.0, 24.0]:
			box(Vector3(x, BAL_Y + 0.6, z), Vector3(3, 1.2, 0.8), m_stone)
	# ramps: east balcony from the south end, west balcony from the north end
	ramp(Vector3(25, 0, 52), Vector3(0, 0, -1), 16.0, BAL_Y, 5.0, m_dark)
	ramp(Vector3(-25, 0, -52), Vector3(0, 0, 1), 16.0, BAL_Y, 5.0, m_dark)

func _build_pit() -> void:
	# crypt: sunken floor, walls, two ramps, sarcophagi, eerie blue light
	# crypt floor is a lift (0.3.0): it can rise flush with the nave and seal the crypt
	_lift = mover_box(Vector3(0, PIT_Y - 0.5, 0), Vector3(PIT * 2, 1.0, PIT * 2), m_dark, Color(0.4, 0.6, 1.0))
	box(Vector3(0, PIT_Y - 1.5, 0), Vector3(PIT * 2 + 2, 1.0, PIT * 2 + 2), m_dark)   # sub-floor under the lift
	var depth := -PIT_Y
	for s: float in [-1.0, 1.0]:
		box(Vector3(s * (PIT + 0.5), PIT_Y * 0.5 - 0.5, 0), Vector3(1, depth + 1, PIT * 2 + 2), m_stone)
		box(Vector3(0, PIT_Y * 0.5 - 0.5, s * (PIT + 0.5)), Vector3(PIT * 2, depth + 1, 1), m_stone)
	_crypt_ramps.append(mover_ramp(Vector3(-4, PIT_Y, 4), Vector3(0, 0, -1), 12.0, depth, 5.0, m_dark, Color(0.4, 0.6, 1.0)))
	_crypt_ramps.append(mover_ramp(Vector3(4, PIT_Y, -4), Vector3(0, 0, 1), 12.0, depth, 5.0, m_dark, Color(0.4, 0.6, 1.0)))
	# acid that floods the crypt (rests under the sub-floor)
	moving_hazard("acid", Vector3(0, PIT_Y - 2.2, 0), Vector2(PIT * 2, PIT * 2), 20.0, 22.0, Color(0.35, 1.0, 0.25))
	for p: Vector3 in [Vector3(-5, PIT_Y, 6.5), Vector3(5, PIT_Y, -6.5)]:
		crate(p, Vector3(2.4, 1.1, 1.2), m_stone)
		trim(p + Vector3(0, 1.12, 0), Vector3(1.6, 0.05, 0.4), m_gold)
	# rim glow + crypt light
	for s: float in [-1.0, 1.0]:
		trim(Vector3(s * PIT, 0.03, 0), Vector3(0.15, 0.06, PIT * 2), Color(0.4, 0.6, 1.0), 2.0)
		trim(Vector3(0, 0.03, s * PIT), Vector3(PIT * 2, 0.06, 0.15), Color(0.4, 0.6, 1.0), 2.0)
	var l := omni(Vector3(0, PIT_Y + 3.0, 0), Color(0.35, 0.55, 1.0), 4.0, 16.0)
	l.shadow_enabled = false

func _build_apse() -> void:
	# raised sanctuary with altar, reached by two ramps
	platform(Vector3(0, 3, -48), Vector2(28, 13), 3.0, m_dark)
	for s: float in [-1.0, 1.0]:
		ramp(Vector3(s * 8.0, 0, -29.5), Vector3(0, 0, -1), 12.0, 3.0, 6.0, m_tile)
	trim(Vector3(0, 2.8, -41.45), Vector3(28, 0.2, 0.1), m_gold)
	box(Vector3(0, 3.8, -52), Vector3(7, 1.6, 2.4), m_stone)          # altar
	deco_box(Vector3(0, 4.65, -52), Vector3(7.4, 0.1, 2.8), m_cloth)
	for x: float in [-2.5, 2.5]:
		deco_cyl(Vector3(x, 5.0, -52), 0.08, 0.8, Mk.mat(Color(0.9, 0.85, 0.7)))
		trim(Vector3(x, 5.5, -52), Vector3(0.12, 0.2, 0.12), Color(1.0, 0.7, 0.3), 5.0)
	# rose window (diamond of glowing glass) + tall lancets
	for i in 5:
		var w := 10.0 - absf(i - 2) * 3.0
		window_glow(Vector3(0, 16 + i * 2.2, -HZ + 0.05), Vector3(w, 2.2, 0.2), GLASS[i % GLASS.size()])
	for x: float in [-10.0, 10.0]:
		window_glow(Vector3(x, 14, -HZ + 0.05), Vector3(2.4, 10, 0.2), GLASS[2 if x < 0 else 1])
	var rose := omni(Vector3(0, 18, -48), Color(0.9, 0.45, 0.8), 3.5, 30.0)
	rose.shadow_enabled = false
	omni(Vector3(0, 7, -50), Color(1.0, 0.7, 0.35), 2.0, 14.0)
	# narthex (south): entrance doors decoration
	window_glow(Vector3(0, 7, HZ - 0.05), Vector3(8, 12, 0.2), Color(0.95, 0.8, 0.5))
	for x: float in [-14.0, 14.0]:
		crate(Vector3(x, 0, 48), Vector3(3, 2.2, 3), m_stone)

func _build_chapels() -> void:
	# side chapels off the aisles at z = -18
	for s: float in [-1.0, 1.0]:
		var cx := s * 38.5
		platform(Vector3(cx, 0, -18), Vector2(14, 18), 1.0, m_tile)
		wall_z(s * 46.0, -27.5, -8.5, 16, 1.0, [], m_stone)
		wall_x(-27.0, minf(s * 32.0, s * 46.5), maxf(s * 32.0, s * 46.5), 16, 1.0, [], m_stone)
		wall_x(-9.0, minf(s * 32.0, s * 46.5), maxf(s * 32.0, s * 46.5), 16, 1.0, [], m_stone)
		box(Vector3(cx, 16.5, -18), Vector3(15, 1, 19), m_dark, self)
		box(Vector3(s * 43.5, 1.0, -18), Vector3(2, 2, 4), m_stone)   # chapel altar
		trim(Vector3(s * 43.5, 2.05, -18), Vector3(1.6, 0.1, 3.4), m_gold)
		var c: Color = GLASS[0 if s < 0 else 1]
		window_glow(Vector3(s * 45.45, 8, -18), Vector3(0.2, 7, 2.6), c)
		var l := omni(Vector3(s * 40.0, 6, -18), c, 2.5, 16.0)
		l.shadow_enabled = false
		for z: float in [-24.0, -12.0]:
			box(Vector3(cx - s * 2.0, 0.45, z), Vector3(4, 0.9, 0.7), m_wood)

func _build_lights() -> void:
	# chandeliers down the nave
	for z: float in [-30.0, -10.0, 20.0, 40.0]:
		deco_box(Vector3(0, ROOF - 6, z), Vector3(0.1, 11, 0.1), m_dark)
		var ring := deco_cyl(Vector3(0, ROOF - 11.5, z), 2.2, 0.25, m_gold)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var l := omni(Vector3(0, ROOF - 13, z), Color(1.0, 0.75, 0.45), 2.6, 26.0)
		l.shadow_enabled = false
	# aisle lamps under the balconies
	for z: float in [-30.0, 0.0, 30.0]:
		for s: float in [-1.0, 1.0]:
			var l2 := omni(Vector3(s * 25.0, 6, z), Color(1.0, 0.6, 0.35), 1.6, 13.0)
			l2.shadow_enabled = false
			trim(Vector3(s * (HX - 0.1), 6, z), Vector3(0.15, 0.6, 0.4), Color(1.0, 0.7, 0.4), 4.0)

# ------------------------------------------------------------------ reshaping (0.3.0)
func _build_movers() -> void:
	layout_names = ["NAVE", "FLOODED CRYPT", "SEALED CRYPT", "RELIQUARY"]
	var cands: Array = []
	for z: float in [-20.0, -8.0, 8.0, 20.0]:            # aisles (under the balconies, 8 m clearance)
		for s: float in [-1.0, 1.0]:
			cands.append([Vector2(s * 25.0, z), "aisle"])
	for z: float in [-13.0, 10.0]:                       # nave, between the pews and the pit
		for x: float in [-13.0, -4.5, 4.5, 13.0]:
			cands.append([Vector2(x, z), "nave"])
	for c in cands:
		var pos: Vector2 = c[0]
		if area_free(pos, Vector2(1.75, 1.75), 0.05, 3.0 + 2.4, 0.5):
			var idx := mover_box(Vector3(pos.x, -0.03 - TOMB_H * 0.5, pos.y), Vector3(3.5, TOMB_H, 3.5), m_stone, Color(0.7, 0.55, 1.0))
			_tombs.append({"idx": idx, "pos": pos, "zone": c[1]})

func _tomb(t: Dictionary, h: float) -> Vector3:
	return Vector3(t["pos"].x, -0.03 + h - TOMB_H * 0.5, t["pos"].y)

func layout_targets(i: int) -> Dictionary:
	var out := {}
	match i:
		1:   # FLOODED CRYPT: aisle tombs rise as cover
			for t in _tombs:
				if t["zone"] == "aisle":
					out[t["idx"]] = _tomb(t, 2.4)
		2:   # SEALED CRYPT: lift flush with the nave, ramps sink away, nave tombs rise
			out[_lift] = Vector3(0, -0.5, 0)
			for r in _crypt_ramps:
				out[r] = movers[r]["rest"] + Vector3.DOWN * 5.4
			for t in _tombs:
				if t["zone"] == "nave":
					out[t["idx"]] = _tomb(t, 1.6)
		3:   # RELIQUARY: every tomb up, varied heights
			var k := 0
			for t in _tombs:
				out[t["idx"]] = _tomb(t, [1.2, 2.4, 3.0][k % 3])
				k += 1
	return out

func layout_hazards(i: int) -> Dictionary:
	if i == 1:
		return {"acid": PIT_Y + 2.2}
	return {}

func _hazard_covers(_id: String, p: Vector3) -> bool:
	return absf(p.x) < PIT and absf(p.z) < PIT

# ------------------------------------------------------------------ contract
func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(0, 0.1, 50))

func get_spawn_points() -> Array[Vector3]:
	return filter_spawns([
		# nave
		Vector3(-13, 0.5, -12), Vector3(13, 0.5, 12), Vector3(-13, 0.5, 24), Vector3(13, 0.5, -24),
		Vector3(0, 0.5, -14), Vector3(0, 0.5, 12),
		# aisles (under balconies)
		Vector3(-24, 0.5, -30), Vector3(24, 0.5, -30), Vector3(-24, 0.5, 0), Vector3(24, 0.5, 2),
		Vector3(-24, 0.5, 30), Vector3(22, 0.5, 30),
		# balconies
		Vector3(-25, BAL_Y + 0.5, -18), Vector3(25, BAL_Y + 0.5, 18), Vector3(25, BAL_Y + 0.5, -12), Vector3(-25, BAL_Y + 0.5, 12),
		# crypt pit
		Vector3(0, PIT_Y + 0.5, 6), Vector3(0, PIT_Y + 0.5, -6),
		# apse + chapels
		Vector3(-10, 3.5, -46), Vector3(10, 3.5, -46), Vector3(-38, 0.5, -18), Vector3(38, 0.5, -18),
	])

func get_air_spawn_points() -> Array[Vector3]:
	return filter_spawns([
		Vector3(0, 14, -25), Vector3(0, 14, 25), Vector3(-10, 18, 0), Vector3(10, 18, 0),
		Vector3(0, 20, -40), Vector3(0, 16, 40), Vector3(-24, 16, -5), Vector3(24, 16, 5),
	])

func get_portal_position() -> Vector3:
	return Vector3(0, 4.5, -45)

func get_bounds() -> AABB:
	return AABB(Vector3(-46, PIT_Y, -HZ), Vector3(92, ROOF - PIT_Y, HZ * 2))
