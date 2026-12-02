extends Node3D
## Shotgun core: lobbed explosive. Explodes on contact with the world or an enemy.
## Shooting it with the revolver detonates it early with a bigger blast.

var velocity := Vector3.ZERO
var life := 3.0
var _done := false

func _ready() -> void:
	add_to_group("core")
	var m := Mk.mat(Color(0.3, 1.0, 0.4), 3.0)
	var s := Mk.sphere(0.16, m)
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(s)
	var l := OmniLight3D.new()
	l.light_color = Color(0.3, 1.0, 0.4)
	l.light_energy = 1.2
	l.omni_range = 3.0
	add_child(l)

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		detonate(false)
		return
	velocity.y -= 20.0 * delta
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD)
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if not res.is_empty():
		global_position = res["position"] + res["normal"] * 0.1
		detonate(false)
		return
	global_position = to
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e) and not e.dead:
			var c: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
			if c.distance_to(to) < e.hit_radius + 0.4:
				detonate(false)
				return

func detonate(shot: bool) -> void:
	if _done:
		return
	_done = true
	var lv := WeaponUpgrades.lv("sg_bigcore")
	var mult := (Tuning.core_shot_mult if shot else 1.0) * (1.0 + 0.3 * lv)
	if shot:
		Events.style_event.emit("AIRBURST", 120.0)
	Explosion.explode(global_position, Tuning.explosion_radius * (1.0 + 0.2 * lv) * (1.0 + ((Tuning.core_shot_mult if shot else 1.0) - 1.0) * 0.5),
		Tuning.explosion_damage * mult, Tuning.explosion_self_damage, Tuning.explosion_knockback,
		"core_shot" if shot else "explosion", Color(1.0, 0.55, 0.15) if not shot else Color(1.0, 0.9, 0.3))
	queue_free()
