extends Node3D
## Nail magnet: thrown, sticks to walls or enemies, pulls nails into an orbit for a few seconds.

var velocity := Vector3.ZERO
var life := 5.0
var attached := false
var _enemy: Node3D = null
var _offset := Vector3.ZERO
var _ring: Node3D
var _ring_mat: StandardMaterial3D

func _ready() -> void:
	add_to_group("magnet")
	VM.cyly(self, 0.09, 0.07, VM.dark(), Vector3.ZERO, 14)
	VM.cyly(self, 0.06, 0.05, VM.metal(Color(0.7, 0.15, 0.12), 0.5, 0.4), Vector3(0, 0.05, 0), 14)
	_ring_mat = VM.glow(Color(1.0, 0.25, 0.2), 3.0)
	_ring = Node3D.new()
	add_child(_ring)
	var t := TorusMesh.new()
	t.inner_radius = 0.16
	t.outer_radius = 0.19
	var mi := MeshInstance3D.new()
	mi.mesh = t
	mi.material_override = _ring_mat
	_ring.add_child(mi)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.3, 0.25)
	l.light_energy = 1.0
	l.omni_range = 3.0
	add_child(l)

func _physics_process(delta: float) -> void:
	life -= delta
	_ring.rotate_x(4.0 * delta)
	_ring.rotate_y(6.0 * delta)
	_ring_mat.emission_energy_multiplier = 2.0 + sin(life * 12.0) * 1.0
	if life <= 0.0:
		Mk.burst(get_tree().current_scene, global_position, Color(1.0, 0.3, 0.25), 8, 4.0, 0.05, 0.3)
		queue_free()
		return
	if attached:
		if _enemy != null:
			if is_instance_valid(_enemy) and not _enemy.dead:
				global_position = _enemy.global_position + _offset
			else:
				_enemy = null
				attached = false
		return
	velocity.y -= 18.0 * delta
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty():
		global_position = to
		return
	var col: Object = res["collider"]
	attached = true
	velocity = Vector3.ZERO
	global_position = res["position"] + res["normal"] * 0.06
	if col.has_meta("enemy"):
		_enemy = col.get_meta("enemy")
		_offset = global_position - _enemy.global_position
	Sfx.play_at("nail_hit", global_position, -4.0)
