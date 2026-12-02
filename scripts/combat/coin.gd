extends Node3D
## Marksman coin. Shoot it with the revolver to ricochet: it chains to other airborne coins,
## then snaps to the nearest enemy's head for bonus damage.
## punch(dir): the arm can punch a coin; it flies straight and ricochets on whatever it hits.

var velocity := Vector3.ZERO
var life := 4.0
var used := false
var _mesh: MeshInstance3D
var _age := 0.0
var punched := false
const PUNCH_SPEED := 45.0

func _ready() -> void:
	add_to_group("coin")
	_mesh = Mk.cylinder(0.12, 0.025, Mk.mat(Color(1.0, 0.82, 0.25), 1.2))
	_mesh.rotation_degrees.x = 90.0
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.85, 0.3)
	l.light_energy = 0.8
	l.omni_range = 2.5
	add_child(l)

func _physics_process(delta: float) -> void:
	_age += delta
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if punched:
		_punched_tick(delta)
		return
	velocity.y -= 22.0 * delta
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		Mk.burst(get_tree().current_scene, from, Color(1.0, 0.8, 0.3), 5, 3.0, 0.04, 0.2)
		queue_free()
		return
	global_position = to
	_mesh.rotate_y(25.0 * delta)

## Punched by the player's arm: fly straight along `dir`, then ricochet on impact.
func punch(dir: Vector3) -> void:
	if used or punched:
		return
	punched = true
	life = 2.0
	# a punched coin seeks the best enemy head inside a wide cone in front of the punch
	var d := dir.normalized()
	var best: Node = null
	var best_score := -INF
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead:
			continue
		var hp: Vector3 = e.head_position()
		var to_e := hp - global_position
		var dist := to_e.length()
		var cosang := d.dot(to_e / maxf(dist, 0.01))
		if dist > 70.0 or cosang < 0.3 or not _los(global_position, hp):
			continue
		var score := cosang * 2.0 - dist / 40.0
		if score > best_score:
			best_score = score
			best = e
	if best != null:
		d = (best.head_position() - global_position).normalized()
	velocity = d * PUNCH_SPEED
	if Sfx.has_sound("coin_punch"):
		Sfx.play_at("coin_punch", global_position, 0.0)
	else:
		Sfx.play_at("coin_hit", global_position, -4.0)
	Events.style_event.emit("COIN PUNCH", 60.0)

func _punched_tick(delta: float) -> void:
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	Mk.tracer(get_tree().current_scene, from, to, Color(1.0, 0.85, 0.3), 0.04, 0.12)
	if res.is_empty():
		global_position = to
		_mesh.rotate_y(40.0 * delta)
		return
	global_position = res["position"] - velocity.normalized() * 0.1
	var col: Object = res["collider"]
	if col.has_meta("enemy"):
		var e: Node = col.get_meta("enemy")
		if is_instance_valid(e) and not e.dead:
			e.take_damage({"amount": Tuning.revolver_damage * Tuning.coin_damage_mult * 1.25, "point": res["position"],
				"dir": velocity.normalized(), "head": col.get_meta("head", false), "source": "coin", "stagger": true,
				"airborne": Game.player != null and Game.player.is_airborne()})
		# then ricochet onward from the impact point (ignoring the enemy just hit)
		_skip = e
	hit(Tuning.revolver_damage)

var _skip: Node = null

## Called when a revolver shot hits this coin. `damage` = damage the incoming shot would have done.
func hit(damage: float, chain := 0) -> void:
	if used:
		return
	used = true
	var scene := get_tree().current_scene
	var origin := global_position
	Sfx.play_at("coin_hit", origin, 2.0, 0.05 + chain * 0.0)
	Mk.flash_light(scene, origin, Color(1.0, 0.9, 0.4), 5.0, 5.0, 0.12)
	Game.hitstop(0.03)

	# 1) chain to another airborne coin
	var next_coin: Node3D = null
	var best := INF
	for c in get_tree().get_nodes_in_group("coin"):
		if c == self or c.used or not is_instance_valid(c):
			continue
		var d := origin.distance_to(c.global_position)
		if d < 40.0 and d < best and _los(origin, c.global_position):
			best = d
			next_coin = c
	if next_coin != null:
		Mk.tracer(scene, origin, next_coin.global_position, Color(1.0, 0.85, 0.3), 0.05, 0.15)
		next_coin.hit(damage, chain + 1)
		queue_free()
		return

	# 2) nearest visible enemy head
	var target: Node = null
	best = INF
	var second: Node = null
	var best2 := INF
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead or e == _skip:
			continue
		var hp_pos: Vector3 = e.head_position()
		var d := origin.distance_to(hp_pos)
		if d < 80.0 and _los(origin, hp_pos):
			if d < best:
				second = target
				best2 = best
				best = d
				target = e
			elif d < best2:
				best2 = d
				second = e
	if target != null:
		var hp_pos: Vector3 = target.head_position()
		Mk.tracer(scene, origin, hp_pos, Color(1.0, 0.85, 0.3), 0.06, 0.18)
		var amount := damage * Tuning.coin_damage_mult * (1.0 + Tuning.coin_chain_bonus * chain)
		Events.style_event.emit("RICOSHOT" + (" x%d" % (chain + 1) if chain > 0 else ""), 90.0 + 60.0 * chain)
		target.take_damage({"amount": amount, "point": hp_pos, "dir": (hp_pos - origin).normalized(),
			"head": true, "source": "coin", "stagger": true,
			"airborne": Game.player != null and Game.player.is_airborne()})
		# weapon card "Split Coins": also strike the next-nearest enemy
		if second != null and is_instance_valid(second) and not second.dead and WeaponUpgrades.lv("rev_splitcoin") > 0:
			var h2: Vector3 = second.head_position()
			Mk.tracer(scene, origin, h2, Color(1.0, 0.85, 0.3), 0.05, 0.18)
			second.take_damage({"amount": amount * 0.75, "point": h2, "dir": (h2 - origin).normalized(),
				"head": true, "source": "coin", "stagger": true,
				"airborne": Game.player != null and Game.player.is_airborne()})
	else:
		Mk.tracer(scene, origin, origin + Vector3.UP * 30.0, Color(1.0, 0.85, 0.3), 0.05, 0.15)
	queue_free()

func _los(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()
