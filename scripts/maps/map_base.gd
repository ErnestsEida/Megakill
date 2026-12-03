class_name MapBase
extends Node3D
## Base class for every map. A map is pure geometry + metadata: it builds its level from code,
## bakes a navmesh and exposes spawn points. Round/wave logic lives in the RoundDirector, NOT here.
##
## CONTRACT (used by RoundDirector / main.gd / tests):
##   map_name, music_track            metadata
##   get_player_spawn() -> Transform3D
##   get_spawn_points() -> Array[Vector3]       ground spawn spots (enemy feet position)
##   get_air_spawn_points() -> Array[Vector3]   drone spawn spots
##   get_portal_position() -> Vector3           where the "next map" portal appears after round 10
##   get_bounds() -> AABB                       playable volume (flying enemies clamp to it)
##   make_environment() -> Environment          sky / fog / ambient theme
##   sun settings via sun_color / sun_energy / sun_rotation
##
## Building helpers (for map scripts): box, platform, ramp, pillar, wall_x / wall_z (with doorways),
## arch, crate, invisible_box, deco_box / deco_cyl / trim / railing (no collision), window_glow,
## jump_pad, hazard (lava / acid floor), omni / spot lights, tex_mat (procedural textures).

const LAVA_COLOR := Color(1.0, 0.35, 0.05)

var map_name := "Unnamed"
var music_track := "combat_1"
var sun_color := Color(1.0, 0.85, 0.7)
var sun_energy := 1.1
var sun_rotation := Vector3(-55, 35, 0)
var sun_shadows := true

var nav_region: NavigationRegion3D
var mat_floor: StandardMaterial3D
var mat_wall: StandardMaterial3D
var mat_prop: StandardMaterial3D
var mat_accent: StandardMaterial3D

var _tex_cache := {}

# --- 0.3.0 reshaping arenas -------------------------------------------------------------
## Static solids recorded while building (AABBs, world space) so movers can be auto-placed in free space.
var _solids: Array[AABB] = []
## Moving solids: {body: AnimatableBody3D, rest: Vector3, size: Vector3, from: Vector3, target: Vector3,
##                 warn: StandardMaterial3D, rising: bool}
var movers: Array[Dictionary] = []
## Moving hazards: id -> {node: Node3D, rest_y: float, target_y: float}
var moving_hazards := {}
var current_layout := 0
var layout_names: Array[String] = ["DEFAULT"]
var reshape_warn_time := 1.0
var reshape_move_time := 2.0
var _reshaping := false
var _baking := false
var _rebake_pending := false
var _round_for_event := 0

func _ready() -> void:
	_make_materials()
	nav_region = NavigationRegion3D.new()
	nav_region.name = "Nav"
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = Mk.LAYER_WORLD
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 46.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.region_min_size = 4.0
	nav_region.navigation_mesh = nm
	add_child(nav_region)
	build()
	nav_region.bake_navigation_mesh(false)
	_build_environment()

# ------------------------------------------------------------------ override these
func build() -> void:
	pass


func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(0, 0.1, 0))

func get_spawn_points() -> Array[Vector3]:
	return [Vector3(10, 0.5, 0), Vector3(-10, 0.5, 0)]

func get_air_spawn_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in get_spawn_points():
		out.append(p + Vector3(0, 6, 0))
	return out

func get_portal_position() -> Vector3:
	return Vector3(0, 0, 0)

func get_bounds() -> AABB:
	return AABB(Vector3(-28, 0, -28), Vector3(56, 20, 56))

func make_environment() -> Environment:
	return themed_environment(Color(0.35, 0.08, 0.06), Color(0.85, 0.35, 0.2), Color(0.6, 0.3, 0.2), 0.004, 0.7)

func _make_materials() -> void:
	mat_floor = grid_mat(Color(0.32, 0.31, 0.3), Color(0.24, 0.23, 0.23), 0.5)
	mat_wall = grid_mat(Color(0.42, 0.4, 0.38), Color(0.34, 0.32, 0.31), 0.25)
	mat_prop = grid_mat(Color(0.5, 0.36, 0.28), Color(0.42, 0.3, 0.23), 0.5)
	mat_accent = Mk.mat(Color(0.9, 0.2, 0.1), 0.8)

# ------------------------------------------------------------------ environment
func _build_environment() -> void:
	var we := WorldEnvironment.new()
	we.environment = make_environment()
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_color = sun_color
	sun.light_energy = sun_energy
	sun.shadow_enabled = sun_shadows
	sun.directional_shadow_max_distance = 140.0
	sun.rotation_degrees = sun_rotation
	add_child(sun)

## Quick themed environment: procedural sky, fog, glow, filmic tonemap.
func themed_environment(sky_top: Color, horizon: Color, fog_color: Color, fog_density: float,
		ambient := 0.7, glow := 0.6) -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = sky_top
	sm.sky_horizon_color = horizon
	sm.ground_bottom_color = sky_top.darkened(0.7)
	sm.ground_horizon_color = horizon.darkened(0.3)
	sm.sun_angle_max = 20.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = ambient
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = glow
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_light_color = fog_color
	env.fog_density = fog_density
	env.fog_aerial_perspective = 0.3
	env.ssao_enabled = true
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.1
	return env

# ------------------------------------------------------------------ procedural textures
func grid_mat(a: Color, b: Color, scale: float) -> StandardMaterial3D:
	return tex_mat("grid", a, b, scale)

## kind: grid | brick | plate | stone | tile | hazard | lava | glass
func tex_mat(kind: String, a: Color, b: Color, scale := 0.5, metallic := 0.0, roughness := 0.85,
		emission := 0.0) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s|%s|%s|%s" % [kind, a.to_html(), b.to_html(), scale, metallic, roughness, emission]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img := _pattern(kind, a, b)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.metallic = metallic
	m.roughness = roughness
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if emission > 0.0:
		m.emission_enabled = true
		m.emission_texture = m.albedo_texture
		m.emission = Color.WHITE
		m.emission_energy_multiplier = emission
	_tex_cache[key] = m
	return m

func _pattern(kind: String, a: Color, b: Color) -> Image:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.seed = hash(kind) % 1000
	noise.frequency = 0.08
	for y in n:
		for x in n:
			var c := a
			var grain := noise.get_noise_2d(x, y) * 0.06
			match kind:
				"grid":
					c = a if ((x / 32) + (y / 32)) % 2 == 0 else b
					if x % 32 == 0 or y % 32 == 0:
						c = c.darkened(0.25)
				"brick":
					var row := y / 8
					var off := 8 if row % 2 == 0 else 0
					var bx := (x + off) % 16
					c = a.lerp(b, float(hash(Vector2i((x + off) / 16, row)) % 100) / 100.0 * 0.6)
					if y % 8 == 0 or bx == 0:
						c = b.darkened(0.45)
				"plate":
					c = a
					if x % 32 == 0 or y % 32 == 0 or x % 32 == 31 or y % 32 == 31:
						c = b.darkened(0.3)
					elif (x % 32 in [3, 28]) and (y % 32 in [3, 28]):
						c = b.lightened(0.3)   # rivets
					elif ((x + y) % 8) < 1:
						c = a.lerp(b, 0.35)     # tread lines
				"stone":
					var v := noise.get_noise_2d(x * 2.0, y * 2.0) * 0.5 + 0.5
					c = a.lerp(b, v)
					grain *= 2.0
				"tile":
					c = a if ((x / 16) + (y / 16)) % 2 == 0 else b
					if x % 16 == 0 or y % 16 == 0:
						c = c.darkened(0.4)
				"hazard":
					c = a if ((x + y) / 8) % 2 == 0 else b
				"lava":
					var v2 := noise.get_noise_2d(x * 1.5, y * 1.5) * 0.5 + 0.5
					var v3 := noise.get_noise_2d(x * 4.0 + 99.0, y * 4.0) * 0.5 + 0.5
					c = b.lerp(a, clampf(pow(v2, 1.5) + v3 * 0.3, 0.0, 1.0))
					grain = 0.0
				"glass":
					c = a if ((x / 8) + (y / 16)) % 3 != 0 else b
					if x % 8 == 0 or y % 16 == 0:
						c = Color(0.05, 0.04, 0.05)
					grain = 0.0
			c = Color(clampf(c.r + grain, 0, 1), clampf(c.g + grain, 0, 1), clampf(c.b + grain, 0, 1))
			img.set_pixel(x, y, c)
	return img

# ------------------------------------------------------------------ solid geometry (navmesh)
## Static box (part of the navmesh). `pos` = center.
func box(pos: Vector3, size: Vector3, material: Material = null, parent: Node = null) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = Mk.LAYER_WORLD
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	sb.add_child(Mk.box(size, material if material else mat_wall))
	sb.position = pos
	(parent if parent else nav_region).add_child(sb)
	_solids.append(AABB(pos - size * 0.5, size))
	return sb

## Platform with its TOP surface at `top.y`.
func platform(top: Vector3, size_xz: Vector2, thickness := 1.0, material: Material = null) -> StaticBody3D:
	return box(Vector3(top.x, top.y - thickness * 0.5, top.z), Vector3(size_xz.x, thickness, size_xz.y),
		material if material else mat_prop)

## Collision-only box (invisible walls / lids). Not part of the navmesh.
func invisible_box(pos: Vector3, size: Vector3, parent: Node = null) -> StaticBody3D:
	var sb := box(pos, size, null, parent if parent else self)
	sb.get_child(1).queue_free()
	return sb

## Ramp rising along `dir` from `low_end` (bottom-center of the low edge).
func ramp(low_end: Vector3, dir: Vector3, length: float, height: float, width: float, material: Material = null) -> void:
	var angle := atan2(height, length)
	var real_len := sqrt(length * length + height * height)
	var center := low_end + dir * (length * 0.5) + Vector3.UP * (height * 0.5)
	var sb := box(center, Vector3(width, 0.4, real_len), material if material else mat_prop)
	sb.look_at(center + dir, Vector3.UP)
	sb.rotate_object_local(Vector3.RIGHT, angle)
	sb.position -= sb.global_basis.y * 0.2
	var sz := Vector3(width, 0.4, real_len)
	_solids[-1] = sb.transform * AABB(-sz * 0.5, sz)

## Round pillar standing on `base` (bottom center).
func pillar(base: Vector3, radius: float, height: float, material: Material = null, with_caps := true) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_layer = Mk.LAYER_WORLD
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	sb.add_child(cs)
	var m: Material = material if material else mat_wall
	var mi := Mk.cylinder(radius, height, m)
	(mi.mesh as CylinderMesh).radial_segments = 16
	sb.add_child(mi)
	if with_caps:
		sb.add_child(Mk.box(Vector3(radius * 2.6, 0.6, radius * 2.6), m, Vector3(0, -height * 0.5 + 0.3, 0)))
		sb.add_child(Mk.box(Vector3(radius * 2.6, 0.6, radius * 2.6), m, Vector3(0, height * 0.5 - 0.3, 0)))
	sb.position = base + Vector3.UP * height * 0.5
	nav_region.add_child(sb)
	var cap := radius * 1.3 if with_caps else radius
	_solids.append(AABB(base - Vector3(cap, 0, cap), Vector3(cap * 2, height, cap * 2)))
	return sb

## Wall running along X at depth `z`, from x0 to x1, with doorways: [[center_x, width, height], ...].
func wall_x(z: float, x0: float, x1: float, height: float, thickness: float, openings: Array = [],
		material: Material = null, y0 := 0.0) -> void:
	_wall(true, z, x0, x1, height, thickness, openings, material, y0)

## Wall running along Z at `x`, from z0 to z1, with doorways: [[center_z, width, height], ...].
func wall_z(x: float, z0: float, z1: float, height: float, thickness: float, openings: Array = [],
		material: Material = null, y0 := 0.0) -> void:
	_wall(false, x, z0, z1, height, thickness, openings, material, y0)

func _wall(along_x: bool, fixed: float, a0: float, a1: float, height: float, thickness: float,
		openings: Array, material: Material, y0: float) -> void:
	var ops := openings.duplicate()
	ops.sort_custom(func(p, q): return p[0] < q[0])
	var cursor := a0
	var segs: Array = []   # [start, end, bottom, top]
	for o in ops:
		var s: float = o[0] - o[1] * 0.5
		var e: float = o[0] + o[1] * 0.5
		if s > cursor:
			segs.append([cursor, s, y0, y0 + height])
		if o[2] < height:
			segs.append([s, e, y0 + o[2], y0 + height])   # lintel
		cursor = e
	if cursor < a1:
		segs.append([cursor, a1, y0, y0 + height])
	for sg in segs:
		var length: float = sg[1] - sg[0]
		var h: float = sg[3] - sg[2]
		if length <= 0.01 or h <= 0.01:
			continue
		var mid: float = (sg[0] + sg[1]) * 0.5
		var cy: float = (sg[2] + sg[3]) * 0.5
		if along_x:
			box(Vector3(mid, cy, fixed), Vector3(length, h, thickness), material)
		else:
			box(Vector3(fixed, cy, mid), Vector3(thickness, h, length), material)
	# glowing frames around doorways
	for o in ops:
		var w: float = o[1]
		var oh: float = minf(o[2], height)
		var c: float = o[0]
		var col := mat_accent
		if along_x:
			trim(Vector3(c - w * 0.5, y0 + oh * 0.5, fixed), Vector3(0.15, oh, thickness + 0.1), col)
			trim(Vector3(c + w * 0.5, y0 + oh * 0.5, fixed), Vector3(0.15, oh, thickness + 0.1), col)
			trim(Vector3(c, y0 + oh, fixed), Vector3(w + 0.15, 0.15, thickness + 0.1), col)
		else:
			trim(Vector3(fixed, y0 + oh * 0.5, c - w * 0.5), Vector3(thickness + 0.1, oh, 0.15), col)
			trim(Vector3(fixed, y0 + oh * 0.5, c + w * 0.5), Vector3(thickness + 0.1, oh, 0.15), col)
			trim(Vector3(fixed, y0 + oh, c), Vector3(thickness + 0.1, 0.15, w + 0.15), col)

## Gothic-ish arch: two posts + lintel + a pointed cap. `along_x` = the opening faces Z.
func arch(center: Vector3, width: float, height: float, depth: float, post := 1.2, material: Material = null, along_x := true) -> void:
	var m: Material = material if material else mat_wall
	var half := width * 0.5 + post * 0.5
	if along_x:
		box(center + Vector3(-half, height * 0.5, 0), Vector3(post, height, depth), m)
		box(center + Vector3(half, height * 0.5, 0), Vector3(post, height, depth), m)
		box(center + Vector3(0, height + 0.6, 0), Vector3(width + post * 2.0, 1.2, depth), m)
		var cap := deco_box(center + Vector3(0, height + 1.2, 0), Vector3(width * 0.72, width * 0.72, depth * 0.9), m)
		cap.rotation_degrees.z = 45.0
		cap.scale.y = 0.6
	else:
		box(center + Vector3(0, height * 0.5, -half), Vector3(depth, height, post), m)
		box(center + Vector3(0, height * 0.5, half), Vector3(depth, height, post), m)
		box(center + Vector3(0, height + 0.6, 0), Vector3(depth, 1.2, width + post * 2.0), m)
		var cap2 := deco_box(center + Vector3(0, height + 1.2, 0), Vector3(depth * 0.9, width * 0.72, width * 0.72), m)
		cap2.rotation_degrees.x = 45.0
		cap2.scale.y = 0.6

## Colliding crate / cover block sitting on `floor_pos`.
func crate(floor_pos: Vector3, size := Vector3(2, 2, 2), material: Material = null) -> StaticBody3D:
	return box(floor_pos + Vector3.UP * size.y * 0.5, size, material if material else mat_prop)

# ------------------------------------------------------------------ decoration (no collision)
func deco_box(pos: Vector3, size: Vector3, material: Material, shadows := true) -> MeshInstance3D:
	var mi := Mk.box(size, material, pos)
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func deco_cyl(pos: Vector3, radius: float, height: float, material: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi := Mk.cylinder(radius, height, material, pos)
	mi.rotation_degrees = rot_deg
	add_child(mi)
	return mi

## Emissive strip (accent lighting / edge markers).
func trim(pos: Vector3, size: Vector3, material_or_color: Variant = null, energy := 2.5) -> MeshInstance3D:
	var m: Material
	if material_or_color is Material:
		m = material_or_color
	elif material_or_color is Color:
		m = Mk.mat(material_or_color, energy)
	else:
		m = mat_accent
	var mi := Mk.box(size, m, pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

## Thin railing between two points (visual only).
func railing(a: Vector3, b: Vector3, height := 1.0, material: Material = null) -> void:
	var m: Material = material if material else Mk.mat(Color(0.25, 0.24, 0.24))
	var d := b - a
	var length := d.length()
	var mid := (a + b) * 0.5
	var top := deco_box(mid + Vector3.UP * height, Vector3(0.08, 0.08, length), m, false)
	top.look_at_from_position(mid + Vector3.UP * height, b + Vector3.UP * height, Vector3.UP)
	var posts := int(length / 2.5) + 1
	for i in posts + 1:
		var p := a.lerp(b, float(i) / float(posts))
		deco_box(p + Vector3.UP * height * 0.5, Vector3(0.08, height, 0.08), m, false)

## Glowing window/panel (+ optional coloured light in front of it, along `facing`).
func window_glow(pos: Vector3, size: Vector3, color: Color, facing := Vector3.ZERO, light_energy := 3.0, light_range := 18.0, glass_energy := 0.3) -> void:
	var m := tex_mat("glass", color, color.darkened(0.5).lerp(Color(1, 0.95, 0.7), 0.25), 0.35, 0.0, 0.5, glass_energy)
	var mi := Mk.box(size, m, pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if facing != Vector3.ZERO:
		omni(pos + facing * 3.0, color, light_energy, light_range)

func omni(pos: Vector3, color: Color, energy := 2.0, rng := 30.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.2
	l.position = pos
	add_child(l)
	return l

func spot(pos: Vector3, target: Vector3, color: Color, energy := 4.0, rng := 30.0, angle := 30.0) -> SpotLight3D:
	var l := SpotLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.spot_range = rng
	l.spot_angle = angle
	add_child(l)
	l.look_at_from_position(pos, target, Vector3.UP if absf((target - pos).normalized().y) < 0.99 else Vector3.RIGHT)
	return l

# ------------------------------------------------------------------ gameplay pieces
## Jump pad: launches the player to `up_speed` vertical velocity plus an optional horizontal push.
## up_speed 28 ≈ 9-10 m of height with default gravity.
func jump_pad(pos: Vector3, up_speed: float, push := Vector3.ZERO, color := Color(0.3, 1.0, 0.6)) -> Area3D:
	_solids.append(AABB(pos - Vector3(1.8, 0, 1.8), Vector3(3.6, 3.0, 3.6)))   # keep movers off jump pads
	var base := Mk.cylinder(1.3, 0.2, Mk.mat(Color(0.15, 0.15, 0.17)), pos + Vector3.UP * 0.1)
	add_child(base)
	var glow := Mk.cylinder(1.0, 0.06, Mk.mat(color, 1.4), pos + Vector3.UP * 0.22)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	if push != Vector3.ZERO:
		var arrow := Mk.box(Vector3(0.3, 0.05, 1.2), Mk.mat(color.lightened(0.4), 1.8), pos + Vector3.UP * 0.27 + push.normalized() * 0.3)
		add_child(arrow)
		arrow.look_at(arrow.global_position + push.normalized(), Vector3.UP)
	var l := omni(pos + Vector3.UP * 1.0, color, 1.5, 6.0)
	l.shadow_enabled = false
	var a := Area3D.new()
	a.collision_layer = 0
	a.collision_mask = Mk.LAYER_PLAYER
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 1.2
	shape.height = 1.2
	cs.shape = shape
	a.add_child(cs)
	a.position = pos + Vector3.UP * 0.6
	add_child(a)
	a.set_meta("cooldown_until", 0)
	a.body_entered.connect(func(b):
		if not b is Player or b.dead:
			return
		var now := Time.get_ticks_msec()
		if now < int(a.get_meta("cooldown_until")):
			return
		a.set_meta("cooldown_until", now + 250)
		var v: Vector3 = b.velocity
		b.add_impulse(Vector3(0, up_speed - v.y, 0) + push)
		Sfx.play("jump", 3.0, 0.0)
		Mk.burst(get_tree().current_scene, pos + Vector3.UP * 0.3, color, 16, 8.0, 0.08, 0.4, Vector3.UP, 25.0, -5.0))
	return a

## Hazard floor (lava / acid). Player: damage + launched back up (cooldown). Enemies: destroyed.
## `top` = center of the surface.
func hazard(top: Vector3, size_xz: Vector2, damage := 30.0, launch := 26.0, color := LAVA_COLOR, parent: Node3D = null) -> Area3D:
	var host: Node3D = parent if parent else self
	var m := tex_mat("lava", color.lightened(0.3), color.darkened(0.6), 0.08, 0.0, 1.0).duplicate()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # self-lit, never blown out by nearby lights
	var plane := Mk.box(Vector3(size_xz.x, 0.2, size_xz.y), m, top + Vector3.DOWN * 0.1)
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(plane)
	var tw := plane.create_tween().set_loops()
	tw.tween_property(m, "uv1_offset", Vector3(1.0, 0.0, 0.5), 30.0).from(Vector3.ZERO)
	var a := Area3D.new()
	a.collision_layer = 0
	a.collision_mask = Mk.LAYER_PLAYER | Mk.LAYER_ENEMY
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(size_xz.x, 4.0, size_xz.y)
	cs.shape = bs
	a.add_child(cs)
	a.position = top + Vector3.DOWN * 1.6
	host.add_child(a)
	a.set_meta("cooldown_until", 0)
	a.body_entered.connect(func(b): _hazard_touch(a, b, damage, launch, color))
	# re-check bodies that stay inside (e.g. god mode)
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	a.add_child(t)
	t.timeout.connect(func():
		for b in a.get_overlapping_bodies():
			_hazard_touch(a, b, damage, launch, color))
	return a

func _hazard_touch(a: Area3D, b: Node, damage: float, launch: float, color: Color) -> void:
	if b is Player:
		if b.dead:
			return
		var now := Time.get_ticks_msec()
		if now < int(a.get_meta("cooldown_until")):
			return
		a.set_meta("cooldown_until", now + 400)
		b.add_impulse(Vector3(0, launch - b.velocity.y, 0))
		b.take_damage(damage, b.global_position, "lava")
		Mk.burst(get_tree().current_scene, b.global_position, color, 24, 9.0, 0.1, 0.5, Vector3.UP, 40.0)
	elif b.is_in_group("enemy") and not b.dead and b.has_method("die"):
		Mk.burst(get_tree().current_scene, b.global_position, color, 24, 9.0, 0.1, 0.5, Vector3.UP, 40.0)
		b.die({"source": "void"})

# ------------------------------------------------------------------ utilities for subclasses
## Spawn points on a ring (y = floor height + 0.5).
static func ring_points(center: Vector3, radius: float, count: int, y_offset := 0.5, phase := 0.0) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in count:
		var ang := phase + TAU * float(i) / float(count)
		out.append(center + Vector3(cos(ang) * radius, y_offset, sin(ang) * radius))
	return out

# ================================================================== 0.3.0 reshaping arenas
## Is the footprint (x/z rect, from y0 up to y1) free of recorded static solids above floor level?
func area_free(center_xz: Vector2, half_xz: Vector2, y0: float, y1: float, margin := 0.6) -> bool:
	var box_aabb := AABB(Vector3(center_xz.x - half_xz.x - margin, y0, center_xz.y - half_xz.y - margin),
		Vector3((half_xz.x + margin) * 2.0, y1 - y0, (half_xz.y + margin) * 2.0))
	for a in _solids:
		if a.end.y <= y0 + 0.05:
			continue   # floors / anything below the footprint
		if a.intersects(box_aabb):
			return false
	return true

## A moving solid (AnimatableBody3D, part of the navmesh). `rest` = center position in the default layout.
## A glowing outline at the top marks it (dim normally, bright during the shift warning).
func mover_box(rest: Vector3, size: Vector3, material: Material = null, glow := Color(1.0, 0.35, 0.1),
		basis := Basis.IDENTITY) -> int:
	var b := AnimatableBody3D.new()
	b.sync_to_physics = true
	b.collision_layer = Mk.LAYER_WORLD
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.add_child(Mk.box(size, material if material else mat_prop))
	var warn := StandardMaterial3D.new()
	warn.albedo_color = glow
	warn.emission_enabled = true
	warn.emission = glow
	warn.emission_energy_multiplier = 0.35
	var top := size.y * 0.5 + 0.035
	var t := 0.12
	for e in [[Vector3(0, top, size.z * 0.5 - t * 0.5), Vector3(size.x, 0.04, t)],
			[Vector3(0, top, -size.z * 0.5 + t * 0.5), Vector3(size.x, 0.04, t)],
			[Vector3(size.x * 0.5 - t * 0.5, top, 0), Vector3(t, 0.04, size.z)],
			[Vector3(-size.x * 0.5 + t * 0.5, top, 0), Vector3(t, 0.04, size.z)]]:
		var m := Mk.box(e[1], warn, e[0])
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.add_child(m)
	b.transform = Transform3D(basis, rest)   # set BEFORE entering the tree (sync_to_physics keeps it)
	nav_region.add_child(b)
	movers.append({"body": b, "rest": rest, "size": size, "from": rest, "target": rest, "warn": warn, "rising": false})
	return movers.size() - 1

## Moving ramp (same geometry as ramp()). Returns the mover index.
func mover_ramp(low_end: Vector3, dir: Vector3, length: float, height: float, width: float, material: Material = null,
		glow := Color(1.0, 0.35, 0.1)) -> int:
	var angle := atan2(height, length)
	var real_len := sqrt(length * length + height * height)
	var center := low_end + dir * (length * 0.5) + Vector3.UP * (height * 0.5)
	var basis := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, angle)
	var pos := center - basis.y * 0.2
	return mover_box(pos, Vector3(width, 0.4, real_len), material if material else mat_prop, glow, basis)

## Hazard plane + damage area that can rise/fall as a unit. `top` = surface center in the default layout.
func moving_hazard(id: String, top: Vector3, size_xz: Vector2, damage := 30.0, launch := 26.0, color := LAVA_COLOR) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Hazard_" + id
	holder.position = Vector3(0, top.y, 0)
	add_child(holder)
	hazard(Vector3(top.x, 0, top.z), size_xz, damage, launch, color, holder)
	moving_hazards[id] = {"node": holder, "rest_y": top.y, "target_y": top.y}
	return holder

## Override: mover index -> target center position for layout `i` (missing = rest position).
func layout_targets(_i: int) -> Dictionary:
	return {}

## Override: hazard id -> target surface height for layout `i` (missing = rest height).
func layout_hazards(_i: int) -> Dictionary:
	return {}

func layout_count() -> int:
	return layout_names.size()

func is_reshaping() -> bool:
	return _reshaping or _baking

## Layout randomness. Seeded from the run seed + round + map so every co-op peer (and every replay of a
## daily seed) builds exactly the same layout. Use layout_rng (not randf) in layout_targets/layout_hazards.
var layout_rng := RandomNumberGenerator.new()

static func layout_seed(n: int) -> int:
	return hash([Run.seed_value, n, Run.map_index, Run.loop]) & 0x7fffffff

## Round hook: from round 2 on, every round switches to a different random layout.
func on_round_start(n: int) -> void:
	_round_for_event = n
	layout_rng.seed = layout_seed(n)
	if layout_count() <= 1 or n <= 1 or _reshaping:
		return
	var choices: Array[int] = []
	for i in layout_count():
		if i != current_layout:
			choices.append(i)
	apply_layout(choices[layout_rng.randi() % choices.size()])

## Compact description of the current layout target (mover target positions). Equal on every co-op peer.
func layout_signature() -> String:
	var parts := [str(current_layout)]
	for m in movers:
		var t: Vector3 = m.get("target", m["rest"])
		parts.append("%.2f,%.2f,%.2f" % [t.x, t.y, t.z])
	return ";".join(parts)

## Switch to layout `i`. Animated (warning + move + navmesh rebake) unless `instant`.
func apply_layout(i: int, instant := false) -> void:
	i = clampi(i, 0, layout_count() - 1)
	current_layout = i
	var targets := layout_targets(i)
	var hz := layout_hazards(i)
	var changed: Array[int] = []
	for k in movers.size():
		var m: Dictionary = movers[k]
		var tgt: Vector3 = targets.get(k, m["rest"])
		m["from"] = m["body"].position
		m["target"] = tgt
		m["rising"] = tgt.y > m["from"].y + 0.01
		if not m["from"].is_equal_approx(tgt):
			changed.append(k)
	var hz_changed: Array[String] = []
	for id in moving_hazards:
		var h: Dictionary = moving_hazards[id]
		h["target_y"] = hz.get(id, h["rest_y"])
		h["from_y"] = h["node"].position.y
		if not is_equal_approx(h["node"].position.y, h["target_y"]):
			hz_changed.append(id)
	if instant or not is_inside_tree():
		for k in changed:
			movers[k]["body"].position = movers[k]["target"]
		for id in hz_changed:
			moving_hazards[id]["node"].position.y = moving_hazards[id]["target_y"]
		_settle_bodies()
		_rebake()
		return
	if changed.is_empty() and hz_changed.is_empty():
		return
	_reshaping = true
	# --- warning: changed movers glow + pulse, alarm sound
	if Sfx.has_sound("arena_shift"):
		Sfx.play("arena_shift", -2.0, 0.0)
	else:
		Sfx.play("door", 0.0, 0.0)
	var t0 := 0.0
	while t0 < reshape_warn_time:
		await get_tree().physics_frame
		if not is_inside_tree():
			return
		t0 += get_physics_process_delta_time()
		var pulse := 1.5 + 3.5 * absf(sin(t0 * TAU * 2.0))
		for k in changed:
			movers[k]["warn"].emission_energy_multiplier = pulse
	# --- move
	for k in changed:
		_dust(movers[k])
	var t := 0.0
	while t < reshape_move_time:
		await get_tree().physics_frame
		if not is_inside_tree():
			return
		t += get_physics_process_delta_time()
		var a := smoothstep(0.0, 1.0, clampf(t / reshape_move_time, 0.0, 1.0))
		for k in changed:
			var m: Dictionary = movers[k]
			m["body"].position = (m["from"] as Vector3).lerp(m["target"], a)
			m["warn"].emission_energy_multiplier = 2.0
		for id in hz_changed:
			var h: Dictionary = moving_hazards[id]
			h["node"].position.y = lerpf(h["from_y"], h["target_y"], a)
		_push_out_bodies(changed)
	for k in changed:
		movers[k]["body"].position = movers[k]["target"]
		movers[k]["warn"].emission_energy_multiplier = 0.35
		_dust(movers[k])
	for id in hz_changed:
		moving_hazards[id]["node"].position.y = moving_hazards[id]["target_y"]
	await get_tree().physics_frame
	_settle_bodies()
	_reshaping = false
	_rebake()

func _dust(m: Dictionary) -> void:
	var b: Node3D = m["body"]
	var size: Vector3 = m["size"]
	var top_y: float = b.position.y + size.y * 0.5
	var scene := get_tree().current_scene if get_tree() else null
	if scene == null:
		return
	var pos := Vector3(b.position.x, maxf(top_y, 0.0) + 0.1, b.position.z)
	Mk.burst(scene, pos, Color(0.55, 0.5, 0.45), 10, 4.0, 0.15, 0.6, Vector3.UP, 70.0, -6.0)
	Mk.burst(scene, pos, (m["warn"] as StandardMaterial3D).albedo_color, 6, 7.0, 0.05, 0.35, Vector3.UP, 50.0, -15.0)

## Characters that can be pushed: the player + walking enemies.
func _pushables() -> Array:
	var out: Array = []
	if Game.player != null and is_instance_valid(Game.player) and not Game.player.dead:
		out.append(Game.player)
	if get_tree():
		for e in get_tree().get_nodes_in_group("enemy"):
			if is_instance_valid(e) and not e.dead and not e.flying:
				out.append(e)
	return out

## While solids rise: anything overlapping a rising mover's footprint and below its top is lifted onto it.
func _push_out_bodies(changed: Array[int]) -> void:
	var bodies := _pushables()
	for k in changed:
		var m: Dictionary = movers[k]
		if not m["rising"]:
			continue
		var b: Node3D = m["body"]
		var half: Vector3 = m["size"] * 0.5
		var top: float = b.position.y + half.y
		for c in bodies:
			var r: float = (c.body_radius if "body_radius" in c else 0.4) * 0.9
			var p: Vector3 = c.global_position
			if absf(p.x - b.position.x) < half.x + r and absf(p.z - b.position.z) < half.z + r \
					and p.y < top - 0.02 and p.y > top - half.y * 2.0 - 0.5:
				c.global_position.y = top + 0.03
				if c.velocity.y < 0.0:
					c.velocity.y = 0.0

## After a move: nothing may be left inside a mover. Lift it on top.
func _settle_bodies() -> void:
	for c in _pushables():
		for m in movers:
			var b: Node3D = m["body"]
			var half: Vector3 = m["size"] * 0.5
			var top: float = b.position.y + half.y
			var r: float = (c.body_radius if "body_radius" in c else 0.4) * 0.9
			var p: Vector3 = c.global_position
			if absf(p.x - b.position.x) < half.x + r and absf(p.z - b.position.z) < half.z + r \
					and p.y < top - 0.02 and p.y > top - half.y * 2.0:
				c.global_position.y = top + 0.03

## Threaded navmesh rebake (no hitch). Coalesces requests while a bake is running.
func _rebake() -> void:
	if not is_inside_tree():
		return
	if _baking:
		_rebake_pending = true
		return
	_baking = true
	if not nav_region.bake_finished.is_connected(_on_bake_finished):
		nav_region.bake_finished.connect(_on_bake_finished)
	nav_region.bake_navigation_mesh(true)

func _on_bake_finished() -> void:
	_baking = false
	if _rebake_pending:
		_rebake_pending = false
		_rebake()
		return
	Events.arena_reshaped.emit(_round_for_event)

## Is a spawn point (enemy feet + 0.5) still usable in the CURRENT target layout?
func spawn_point_ok(p: Vector3) -> bool:
	var feet_y := p.y - 0.5
	for m in movers:
		var tgt: Vector3 = m["target"]
		var half: Vector3 = m["size"] * 0.5
		var top: float = tgt.y + half.y
		var bottom: float = tgt.y - half.y
		# blocked if the mover occupies the spawn's footprint anywhere above the feet (inside it or buried under it)
		if absf(p.x - tgt.x) < half.x + 1.0 and absf(p.z - tgt.z) < half.z + 1.0 \
				and top > feet_y + 0.3 and bottom < feet_y + 40.0:
			return false
	for id in moving_hazards:
		var h: Dictionary = moving_hazards[id]
		if not _hazard_covers(id, p):
			continue
		if h["target_y"] > feet_y - 0.2:
			return false
	return true

## Override: does hazard `id` cover the x/z of point p (default: no)?
func _hazard_covers(_id: String, _p: Vector3) -> bool:
	return false

## Filters a spawn list for the current layout (falls back to the full list if everything is blocked).
func filter_spawns(points: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in points:
		if spawn_point_ok(p):
			out.append(p)
	return out if not out.is_empty() else points
