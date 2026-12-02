extends Node3D
## Slow enemy orb. Parry (punch) reflects it back as a player-owned, enemy-hurting shot.

var velocity := Vector3.ZERO
var damage := 25.0
var player_owned := false
var life := 6.0
var radius := 0.35
var color := Color(1.0, 0.35, 0.9)

var _mat: StandardMaterial3D
var _light: OmniLight3D

func _ready() -> void:
	add_to_group("enemy_projectile")
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.albedo_color = color
	_mat.emission_enabled = true
	_mat.emission = color
	_mat.emission_energy_multiplier = 3.0
	var core := Mk.sphere(radius, _mat)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.light_energy = 1.5
	_light.omni_range = 4.0
	add_child(_light)

func reflect(dir: Vector3) -> void:
	player_owned = true
	remove_from_group("enemy_projectile")
	velocity = dir.normalized() * maxf(velocity.length() * 2.5, 50.0)
	life = 4.0
	_mat.albedo_color = Color(1.0, 0.95, 0.4)
	_mat.emission = Color(1.0, 0.95, 0.4)
	_light.light_color = Color(1.0, 0.95, 0.4)
	scale = Vector3.ONE * 0.7

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	var from := global_position
	var to := from + velocity * delta
	var space := get_world_3d().direct_space_state
	if player_owned:
		var q := PhysicsRayQueryParameters3D.create(from, to + velocity.normalized() * radius, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
		q.collide_with_areas = true
		var res := space.intersect_ray(q)
		if not res.is_empty():
			var col: Object = res["collider"]
			if col.has_meta("enemy"):
				var e: Node = col.get_meta("enemy")
				if is_instance_valid(e) and not e.dead:
					e.take_damage({"amount": Tuning.parry_projectile_damage, "point": res["position"],
						"dir": velocity.normalized(), "source": "parry", "stagger": true,
						"airborne": Game.player != null and Game.player.is_airborne()})
			_explode(res["position"])
			return
	else:
		var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD)
		var res := space.intersect_ray(q)
		if not res.is_empty():
			_explode(res["position"])
			return
		var p: Player = Game.player
		if p != null and not p.dead:
			# segment vs player capsule (approximate with closest point to body axis)
			var a := p.global_position + Vector3.UP * 0.4
			var b := p.global_position + Vector3.UP * 1.5
			var c := Geometry3D.get_closest_points_between_segments(from, to, a, b)
			if c[0].distance_to(c[1]) < radius + 0.4:
				p.take_damage(damage, from, "projectile")
				_explode(to)
				return
	global_position = to

func _explode(pos: Vector3) -> void:
	var col := _mat.albedo_color
	Mk.burst(get_tree().current_scene, pos, col, 14, 7.0, 0.08, 0.35, Vector3.UP, 180.0, -5.0)
	Mk.flash_light(get_tree().current_scene, pos, col, 4.0, 6.0, 0.15)
	if player_owned:
		Sfx.play_at("slam", pos, -6.0)
		# small splash damage
		for e in get_tree().get_nodes_in_group("enemy"):
			if is_instance_valid(e) and not e.dead and e.global_position.distance_to(pos) < 3.0:
				e.take_damage({"amount": 1.0, "point": e.global_position + Vector3.UP, "dir": Vector3.UP,
					"source": "parry", "stagger": true})
	queue_free()
