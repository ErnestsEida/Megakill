extends EnemyBase
## Totem: stationary pillar with a crystal on top (weak point). Shields the priest while alive.
## Standalone script so the host can replicate it like any enemy (0.4.0 co-op).

var priest: Node = null
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _rise := 0.0

func _init() -> void:
	enemy_id = "totem"
	max_hp = 5.0
	body_height = 3.0
	head_radius = 0.45
	body_radius = 0.5
	hit_radius = 0.55
	move_speed = 0.0
	stagger_immune = true
	body_color = Color(0.3, 0.25, 0.35)
	head_color = Color(0.7, 0.4, 1.0)

func _ready() -> void:
	super._ready()
	if priest == null:   # co-op puppet: find the (puppet) priest and register with it so its shield shows
		for b in get_tree().get_nodes_in_group("enemy"):
			if b.has_method("on_totem_destroyed"):
				priest = b
				b.totems.append(self)
				b.on_totem_raised()
				break
	_head_mat.emission = Color(0.75, 0.45, 1.0)
	_head_mat.emission_energy_multiplier = 2.0
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.albedo_color = Color(0.75, 0.45, 1.0, 0.55)
	_beam_mat.emission_enabled = true
	_beam_mat.emission = Color(0.75, 0.45, 1.0)
	_beam_mat.emission_energy_multiplier = 3.0
	_beam = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.08, 0.08, 1.0)
	_beam.mesh = bm
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(_beam)

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var stone := Mk.mat(Color(0.25, 0.22, 0.28))
	visual.add_child(Mk.box(Vector3(1.1, 0.3, 1.1), stone, Vector3(0, 0.15, 0)))
	visual.add_child(Mk.box(Vector3(0.6, 2.2, 0.6), bm, Vector3(0, 1.35, 0)))
	for i in 4:
		var r := Mk.box(Vector3(0.75, 0.08, 0.75), Mk.mat(Color(0.6, 0.35, 0.9), 1.5), Vector3(0, 0.6 + i * 0.5, 0))
		r.rotation_degrees.y = i * 22.5
		visual.add_child(r)
	var crystal := Mk.sphere(0.42, hm, Vector3(0, body_height - head_radius, 0))
	crystal.scale = Vector3(0.8, 1.4, 0.8)
	visual.add_child(crystal)

func knock_scale() -> float:
	return 0.0

func _ai(_delta: float, _to_p: Vector3, _dist: float) -> Vector3:
	return Vector3.ZERO

func _process(delta: float) -> void:
	super._process(delta)
	_rise = minf(1.0, _rise + delta * 1.5)   # every peer (puppets have no _ai)
	if visual:
		visual.position.y = -2.5 * (1.0 - _rise)
	if is_instance_valid(priest) and not priest.dead and _beam != null:
		var a := global_position + Vector3.UP * (body_height - head_radius)
		var b: Vector3 = priest.global_position + Vector3.UP * priest.body_height * 0.5
		_beam.visible = true
		_beam.global_position = (a + b) * 0.5
		if a.distance_to(b) > 0.1:
			_beam.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.99 else Vector3.RIGHT)
		_beam.scale = Vector3(1.0 + 0.3 * sin(Time.get_ticks_msec() * 0.01), 1.0, a.distance_to(b))
	elif _beam != null:
		_beam.visible = false

func die(info: Dictionary) -> void:
	if is_instance_valid(_beam):
		_beam.queue_free()
	var p := priest
	super.die(info)
	if is_instance_valid(p) and p.has_method("on_totem_destroyed"):
		p.on_totem_destroyed()
