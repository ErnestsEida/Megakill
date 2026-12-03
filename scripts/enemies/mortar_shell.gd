extends Node3D
## Arcing shell + ground telegraph. In "enemy_projectile" so the punch can parry it.
## Standalone so Net.spawn can replicate it (0.4.0 co-op).

var start := Vector3.ZERO
var target := Vector3.ZERO
var flight := 1.4
var apex := 7.0
var damage := 28.0
var radius := 3.2
var player_owned := false
var velocity := Vector3.ZERO
var _t := 0.0
var _prev := Vector3.ZERO
var _decal: MeshInstance3D
var _decal_inner: MeshInstance3D
var _decal_mat: StandardMaterial3D

func _ready() -> void:
	add_to_group("enemy_projectile")
	var body := Mk.sphere(0.22, Mk.mat(Color(0.25, 0.22, 0.2)))
	add_child(body)
	var tip := Mk.sphere(0.12, Mk.mat(Color(1.0, 0.4, 0.1), 3.0, true), Vector3(0, 0, -0.15))
	add_child(tip)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.45, 0.1)
	l.light_energy = 1.5
	l.omni_range = 4.0
	add_child(l)
	# landing telegraph on the ground
	_decal_mat = StandardMaterial3D.new()
	_decal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_decal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_decal_mat.albedo_color = Color(1.0, 0.1, 0.05, 0.25)
	_decal_mat.no_depth_test = false
	_decal = Mk.cylinder(radius, 0.04, _decal_mat)
	_decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var inner_mat := Mk.mat(Color(1.0, 0.25, 0.05), 2.0, true)
	_decal_inner = Mk.cylinder(radius, 0.05, inner_mat)
	_decal_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var scene := get_tree().current_scene
	scene.add_child(_decal)
	scene.add_child(_decal_inner)
	_decal.global_position = target + Vector3.UP * 0.06
	_decal_inner.global_position = target + Vector3.UP * 0.07
	_decal_inner.scale = Vector3(0.01, 1, 0.01)
	global_position = start
	_prev = start

var owner_peer := 0   # who parried it (co-op)

## Punch-parry (arms.gd). Co-op: a client's parry asks the host to reflect the real shell; the host's
## reflection is mirrored to every copy (same pattern as projectile.gd).
func reflect(dir: Vector3, peer := -1) -> void:
	if player_owned:
		return
	if peer < 0:
		peer = Net.local_id()
	if Net.is_puppet(self):
		Net.request_call(self, "reflect", [dir, peer])
	elif Net.is_online():
		Net.entity_call(self, "_net_reflected", [dir, global_position, peer])
	owner_peer = peer
	_apply_reflect(dir)

func _net_reflected(dir: Vector3, pos: Vector3, peer: int) -> void:
	owner_peer = peer
	if player_owned:
		return   # the parrying client already reflected its copy
	global_position = pos
	_apply_reflect(dir)

func _apply_reflect(dir: Vector3) -> void:
	player_owned = true
	remove_from_group("enemy_projectile")
	velocity = dir.normalized() * 50.0
	_clear_decal()

func _physics_process(delta: float) -> void:
	var space := get_world_3d().direct_space_state
	if player_owned:
		var to := global_position + velocity * delta
		var q := PhysicsRayQueryParameters3D.create(global_position, to, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
		q.collide_with_areas = true
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			_explode(hit["position"], true)
			return
		global_position = to
		_t += delta
		if _t > 4.0:
			_explode(global_position, true)
		return
	_t += delta
	var u := clampf(_t / flight, 0.0, 1.0)
	var pos := start.lerp(target, u) + Vector3.UP * (4.0 * apex * u * (1.0 - u))
	# early impact with walls/ceilings on the way
	var q2 := PhysicsRayQueryParameters3D.create(_prev, pos, Mk.LAYER_WORLD)
	var hit2 := space.intersect_ray(q2)
	if not hit2.is_empty() and u < 0.97:
		_explode(hit2["position"], false)
		return
	global_position = pos
	if (pos - _prev).length() > 0.001:
		look_at(pos + (pos - _prev), Vector3.UP if absf((pos - _prev).normalized().y) < 0.99 else Vector3.RIGHT)
	_prev = pos
	if _decal:
		_decal_mat.albedo_color.a = 0.2 + 0.25 * absf(sin(_t * 10.0))
		_decal_inner.scale = Vector3(u, 1, u)
	if u >= 1.0:
		_explode(target, false)

func _explode(at: Vector3, parried: bool) -> void:
	_clear_decal()
	# co-op: every peer flies its own copy (same start/target/flight); only the host's copy explodes
	# (Explosion hits every player and broadcasts the visual), puppet copies just vanish.
	if not Net.is_puppet(self):
		if parried:
			Explosion.explode(at, radius + 0.5, 4.0, 0.0, 12.0, "parry", Color(1.0, 0.9, 0.3))
		else:
			Explosion.explode(at, radius, 1.5, damage, 10.0, "mortar", Color(1.0, 0.45, 0.1))
	if not parried:
		if Sfx.has_sound("mortar_impact"):
			Sfx.play_at("mortar_impact", at, 2.0)
	queue_free()

func _clear_decal() -> void:
	if is_instance_valid(_decal):
		_decal.queue_free()
	if is_instance_valid(_decal_inner):
		_decal_inner.queue_free()
	_decal = null

func _exit_tree() -> void:
	_clear_decal()
