extends "res://scripts/combat/projectile.gd"
## Phantom / High Priest homing orb (standalone so Net.spawn can replicate it, 0.4.0 co-op).
## Homes on the player of `target_peer` on every peer, so all copies fly the same path; each copy only
## hurts its own peer's player (projectile rules).

var turn_rate := 1.8
var homing_time := 2.6
var target_peer := 0

func _physics_process(delta: float) -> void:
	if not player_owned and homing_time > 0.0:
		var tp: Node = EnemyNet.player_of_peer(target_peer)
		if tp != null and is_instance_valid(tp) and not tp.dead:
			homing_time -= delta
			var target: Vector3 = tp.global_position + Vector3.UP * 1.0
			var desired: Vector3 = (target - global_position).normalized() * velocity.length()
			velocity = velocity.lerp(desired, clampf(turn_rate * delta, 0.0, 1.0))
	super._physics_process(delta)
