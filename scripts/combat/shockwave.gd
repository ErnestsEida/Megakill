extends Node3D
## Expanding ground ring (Brute slam). Jump over it.

var radius := 0.5
var max_radius := 28.0
var damage := 30.0
var _hit := false
var _mesh: MeshInstance3D
var _mat: StandardMaterial3D

func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = Color(1.0, 0.45, 0.1, 0.85)
	_mat.emission_enabled = true
	_mat.emission = Color(1.0, 0.45, 0.1)
	_mat.emission_energy_multiplier = 3.0
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tm := TorusMesh.new()
	tm.inner_radius = 0.96
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 6
	_mesh = MeshInstance3D.new()
	_mesh.mesh = tm
	_mesh.material_override = _mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_update_mesh()

func _update_mesh() -> void:
	_mesh.scale = Vector3(radius, 18.0, radius)
	_mesh.position.y = 0.35

func _physics_process(delta: float) -> void:
	radius += Tuning.shockwave_speed * delta
	_mat.albedo_color.a = clampf(1.0 - radius / max_radius, 0.0, 1.0) * 0.85
	_update_mesh()
	if radius >= max_radius:
		queue_free()
		return
	var p: Player = Game.player
	if _hit or p == null or p.dead:
		return
	var d := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z).length()
	var dy := p.global_position.y - global_position.y
	if absf(d - radius) < 0.9 and dy < 0.9 and dy > -1.5:
		_hit = true
		p.take_damage(damage, global_position, "shockwave")
		p.add_impulse((Vector3(p.global_position.x - global_position.x, 0, p.global_position.z - global_position.z).normalized() + Vector3.UP) * 8.0)
