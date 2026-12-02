class_name VM
## Viewmodel building helpers: materials and primitive parts. All parts are shadowless.
## Convention: weapon models point down -Z, origin at the grip/trigger area.

static var _cache := {}

static func metal(color: Color, metallic := 0.85, roughness := 0.32) -> StandardMaterial3D:
	var key := "m%s%s%s" % [color.to_html(), metallic, roughness]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	m.metallic_specular = 0.6
	_cache[key] = m
	return m

static func matte(color: Color, roughness := 0.75) -> StandardMaterial3D:
	return metal(color, 0.0, roughness)

static func glow(color: Color, energy := 2.5) -> StandardMaterial3D:
	## Unique instance (callers often animate emission).
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.roughness = 0.4
	return m

static func flash_mat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

# Common palette
static func gunmetal() -> StandardMaterial3D: return metal(Color(0.42, 0.43, 0.47), 0.55, 0.38)
static func steel() -> StandardMaterial3D: return metal(Color(0.72, 0.73, 0.76), 0.65, 0.28)
static func dark() -> StandardMaterial3D: return metal(Color(0.13, 0.13, 0.14), 0.4, 0.5)
static func brass() -> StandardMaterial3D: return metal(Color(0.9, 0.68, 0.3), 0.7, 0.3)
static func wood() -> StandardMaterial3D: return matte(Color(0.42, 0.22, 0.1), 0.6)
static func rubber() -> StandardMaterial3D: return matte(Color(0.12, 0.11, 0.11), 0.9)
static func paint(c: Color) -> StandardMaterial3D: return metal(c, 0.3, 0.45)

static func _add(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

static func box(parent: Node3D, size: Vector3, mat: Material, pos := Vector3.ZERO, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _add(parent, m, mat, pos, rot_deg)

## Cylinder along the Z axis (barrels, tubes). r_front = radius at -Z end (cones).
static func cylz(parent: Node3D, r: float, length: float, mat: Material, pos := Vector3.ZERO, r_front := -1.0, seg := 18) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r if r_front < 0.0 else r_front   # +Y maps to -Z (front) after rotating
	m.bottom_radius = r
	m.height = length
	m.radial_segments = seg
	m.rings = 1
	return _add(parent, m, mat, pos, Vector3(-90, 0, 0))

## Cylinder along the X axis (pins, drums).
static func cylx(parent: Node3D, r: float, length: float, mat: Material, pos := Vector3.ZERO, seg := 18) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.bottom_radius = r
	m.top_radius = r
	m.height = length
	m.radial_segments = seg
	m.rings = 1
	return _add(parent, m, mat, pos, Vector3(0, 0, 90))

## Cylinder along Y.
static func cyly(parent: Node3D, r: float, length: float, mat: Material, pos := Vector3.ZERO, seg := 16) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.bottom_radius = r
	m.top_radius = r
	m.height = length
	m.radial_segments = seg
	m.rings = 1
	return _add(parent, m, mat, pos, Vector3.ZERO)

## Ring around the Z axis.
static func ringz(parent: Node3D, inner: float, outer: float, mat: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 24
	m.ring_segments = 8
	return _add(parent, m, mat, pos, Vector3(90, 0, 0))

static func sphere(parent: Node3D, r: float, mat: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 14
	m.rings = 8
	return _add(parent, m, mat, pos, Vector3.ZERO)

static func prism(parent: Node3D, size: Vector3, mat: Material, pos := Vector3.ZERO, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var m := PrismMesh.new()
	m.size = size
	return _add(parent, m, mat, pos, rot_deg)

## Muzzle flash: additive star (3 crossed quads) + core sphere. Returns the root (hidden).
static func muzzle_flash(parent: Node3D, pos: Vector3, color: Color, size := 0.12) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.visible = false
	parent.add_child(root)
	var mat := flash_mat(color)
	for i in 3:
		var q := QuadMesh.new()
		q.size = Vector2(size * 0.35, size * 2.6)
		_add(root, q, mat, Vector3(0, 0, -size * 0.3), Vector3(0, 0, i * 60.0 + 15.0))
	# side plume (visible from the side): quad in the YZ plane
	var plume := QuadMesh.new()
	plume.size = Vector2(size * 2.4, size * 0.6)
	_add(root, plume, mat, Vector3(0, 0, -size * 1.0), Vector3(0, 90, 0))
	var core_q := QuadMesh.new()
	core_q.size = Vector2(size * 1.6, size * 1.6)
	_add(root, core_q, mat, Vector3.ZERO, Vector3.ZERO)
	sphere(root, size * 0.35, mat, Vector3(0, 0, -size * 0.2))
	return root
