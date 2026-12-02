extends Node3D
## Exit portal that appears after every 10th round. Walk in -> fade -> Run.next_map().

var _rings: Array[Node3D] = []
var _used := false
var _fade: ColorRect
var _t := 0.0

func _ready() -> void:
	add_to_group("portal")
	var colors := [Color(0.7, 0.2, 1.0), Color(1.0, 0.3, 0.6), Color(0.4, 0.6, 1.0)]
	for i in 3:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = colors[i]
		m.emission_enabled = true
		m.emission = colors[i]
		m.emission_energy_multiplier = 4.0
		var tm := TorusMesh.new()
		tm.inner_radius = 1.6 - i * 0.35
		tm.outer_radius = 1.75 - i * 0.35
		tm.rings = 48
		tm.ring_segments = 8
		var mi := MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pivot := Node3D.new()
		pivot.position.y = 1.8
		pivot.add_child(mi)
		mi.rotation_degrees.x = 90.0
		add_child(pivot)
		_rings.append(pivot)
	# swirling core
	var core_m := StandardMaterial3D.new()
	core_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	core_m.albedo_color = Color(0.9, 0.6, 1.0, 0.35)
	core_m.emission_enabled = true
	core_m.emission = Color(0.8, 0.4, 1.0)
	core_m.emission_energy_multiplier = 2.0
	var core := Mk.sphere(1.2, core_m, Vector3(0, 1.8, 0))
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)
	var l := OmniLight3D.new()
	l.light_color = Color(0.8, 0.4, 1.0)
	l.light_energy = 4.0
	l.omni_range = 14.0
	l.position.y = 1.8
	add_child(l)
	# beacon pillar so it can be found from anywhere
	var beam_m := StandardMaterial3D.new()
	beam_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_m.albedo_color = Color(0.8, 0.4, 1.0, 0.25)
	var beam := Mk.cylinder(0.4, 60.0, beam_m, Vector3(0, 30.0, 0))
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)

	var a := Area3D.new()
	a.collision_layer = 0
	a.collision_mask = Mk.LAYER_PLAYER
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 2.0
	cs.shape = sh
	cs.position.y = 1.8
	a.add_child(cs)
	add_child(a)
	a.body_entered.connect(func(b): if b is Player: enter())

	scale = Vector3.ONE * 0.01
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Sfx.play_at("portal_open", global_position + Vector3.UP * 1.8, 4.0, 0.0)

func _process(delta: float) -> void:
	_t += delta
	for i in _rings.size():
		_rings[i].rotation.y += delta * (1.5 + i * 0.8) * (1.0 if i % 2 == 0 else -1.0)
		_rings[i].rotation.z = sin(_t * 1.3 + i) * 0.25

func enter() -> void:
	if _used:
		return
	_used = true
	Sfx.play("portal_enter", 2.0, 0.0)
	if Game.autotest:
		Run.next_map()
		return
	var cl := CanvasLayer.new()
	cl.layer = 50
	_fade = ColorRect.new()
	_fade.color = Color(0.6, 0.3, 1.0, 0.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	cl.add_child(_fade)
	get_tree().current_scene.add_child(cl)
	var tw := _fade.create_tween()
	tw.tween_property(_fade, "color", Color(0, 0, 0, 1), 0.5)
	tw.tween_callback(Run.next_map)
