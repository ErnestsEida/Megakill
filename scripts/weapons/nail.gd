extends Node3D
## Nailgun nail. Sticks into walls. Near a magnet it curves into an orbit and keeps hitting
## enemies around the magnet instead of breaking on the first hit.

const SPEED := 110.0
const ORBIT_SPEED := 55.0
const MAGNET_RANGE := 14.0
const MAGNET_PULL := 1500.0
const HIT_COOLDOWN := 0.2

var velocity := Vector3.ZERO
var damage := 0.14
var life := 2.5
var stuck := false
var magnetized := false
var burning := false      # OVERHEAT vent nails: hotter, ignite explosives they pass
var _hits := {}       # enemy -> time left before it can be hit again
var _mesh: Node3D

func _ready() -> void:
	add_to_group("nail")
	_mesh = Node3D.new()
	add_child(_mesh)
	VM.box(_mesh, Vector3(0.014, 0.014, 0.2), VM.steel(), Vector3(0, 0, 0.05))
	VM.box(_mesh, Vector3(0.03, 0.03, 0.01), VM.steel(), Vector3(0, 0, 0.15))
	VM.box(_mesh, Vector3(0.02, 0.02, 0.05), VM.glow(Color(1.0, 0.55, 0.15), 3.0), Vector3(0, 0, -0.07))
	if burning:
		VM.sphere(_mesh, 0.05, VM.flash_mat(Color(1.0, 0.45, 0.1)), Vector3(0, 0, 0.08)).scale = Vector3(1, 1, 3)
	_orient()

func _orient() -> void:
	if velocity.length() < 0.1:
		return
	var up := Vector3.UP if absf(velocity.normalized().y) < 0.98 else Vector3.RIGHT
	look_at(global_position + velocity, up)

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if stuck:
		return
	for e in _hits.keys():
		_hits[e] -= delta
		if _hits[e] <= 0.0:
			_hits.erase(e)
	# magnet steering
	var best: Node3D = null
	var best_d := MAGNET_RANGE
	for m in get_tree().get_nodes_in_group("magnet"):
		if not is_instance_valid(m):
			continue
		var d: float = global_position.distance_to(m.global_position)
		if d < best_d:
			best = m
			best_d = d
	if best != null:
		if not magnetized:
			magnetized = true
			life = maxf(life, 4.0)
		var to_m := (best.global_position - global_position)
		var spd := move_toward(velocity.length(), ORBIT_SPEED, 300.0 * delta)
		velocity += to_m.normalized() * MAGNET_PULL * delta / maxf(best_d * 0.4, 1.0)
		velocity = velocity.normalized() * spd
	# interaction: magnetized or burning nails set off explosives (cores / rockets) they pass close to
	if magnetized or burning:
		for g in ["core", "rocket"]:
			for x in get_tree().get_nodes_in_group(g):
				if is_instance_valid(x) and x.global_position.distance_to(global_position) < 0.7 and x.has_method("detonate"):
					Events.style_event.emit("IGNITION", 80.0)
					x.detonate(true)
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to + velocity.normalized() * 0.1, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if not res.is_empty():
		var col: Object = res["collider"]
		if col.has_meta("enemy"):
			var e: Node = col.get_meta("enemy")
			if is_instance_valid(e) and not e.dead and not _hits.has(e):
				_hits[e] = HIT_COOLDOWN
				var head: bool = col.get_meta("head", false)
				e.take_damage({"amount": damage * (1.5 if head else 1.0), "point": res["position"],
					"dir": velocity.normalized(), "head": head, "source": "nail",
					"stagger": burning,
					"airborne": Game.player != null and Game.player.is_airborne()})
				if not magnetized:
					queue_free()
					return
			global_position = to
		else:
			if magnetized:
				var n: Vector3 = res["normal"]
				velocity = velocity.bounce(n)
				global_position = res["position"] + n * 0.05
			else:
				global_position = res["position"] - velocity.normalized() * 0.08
				stuck = true
				life = 1.5
				if randf() < 0.3:
					Sfx.play_at("nail_hit", global_position, -10.0, 0.2)
				Mk.burst(get_tree().current_scene, res["position"], Color(1.0, 0.75, 0.4), 2, 3.0, 0.025, 0.15, res["normal"], 30.0)
				return
	else:
		global_position = to
	_orient()
