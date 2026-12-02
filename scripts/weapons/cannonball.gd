extends Node3D
## Rocket launcher CANNONBALL: a heavy iron ball on a ballistic arc. Smashes the first enemy it
## hits (huge knockback) and bounces once off the floor. It sits in the "enemy_projectile" group
## while flying so the player's punch-parry works on it: reflect(dir) relaunches it far faster
## and much stronger ("RETURN TO SENDER" for your own cannonball).

const GRAVITY := 22.0
const RADIUS := 0.28

var velocity := Vector3.ZERO
var damage := 4.0
var life := 5.0
var boosted := false
var bounces := 1
var _hit := {}
var _ball: MeshInstance3D
var _light: OmniLight3D

func _ready() -> void:
	add_to_group("cannonball")
	add_to_group("enemy_projectile")   # punch-parryable (arm treats it like a projectile)
	add_to_group("player_parryable")
	_ball = VM.sphere(self, RADIUS, VM.metal(Color(0.12, 0.12, 0.13), 0.9, 0.35))
	VM.ringz(self, RADIUS * 0.9, RADIUS * 1.02, VM.glow(Color(1.0, 0.45, 0.1), 2.0))
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.5, 0.15)
	_light.light_energy = 1.0
	_light.omni_range = 3.0
	add_child(_light)

## Punched by the player: fly where they aim, much faster and harder.
func reflect(dir: Vector3) -> void:
	boosted = true
	velocity = dir.normalized() * maxf(velocity.length() * 2.0, 70.0)
	damage *= 2.5
	life = 3.0
	_hit.clear()
	remove_from_group("enemy_projectile")
	_light.light_color = Color(1.0, 0.9, 0.3)
	_light.light_energy = 3.0
	Events.style_event.emit("CANNON PARRY", 150.0)

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		_smash(global_position)
		return
	if not boosted:
		velocity.y -= GRAVITY * delta
	_ball.rotate_x(velocity.length() * delta)
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to + velocity.normalized() * RADIUS, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if res.is_empty():
		global_position = to
		return
	var col: Object = res["collider"]
	if col.has_meta("enemy"):
		var e: Node = col.get_meta("enemy")
		global_position = to
		if is_instance_valid(e) and not e.dead and not _hit.has(e):
			_hit[e] = true
			e.knockback(velocity.normalized() * (18.0 if boosted else 12.0) + Vector3.UP * 6.0)
			e.take_damage({"amount": damage, "point": res["position"], "dir": velocity.normalized(),
				"head": col.get_meta("head", false), "source": "cannonball", "stagger": true,
				"airborne": Game.player != null and Game.player.is_airborne()})
			Game.hitstop(0.05)
			if Game.player:
				Game.player.add_trauma(0.25)
			if boosted:
				_smash(res["position"])
		return
	var n: Vector3 = res["normal"]
	if bounces > 0 and n.y > 0.5 and not boosted:
		bounces -= 1
		velocity = velocity.bounce(n) * 0.5
		global_position = res["position"] + n * RADIUS
		Mk.burst(get_tree().current_scene, res["position"], Color(0.6, 0.55, 0.5), 10, 5.0, 0.06, 0.3, n, 60.0)
		Sfx.play_at("land", res["position"], 0.0)
		return
	_smash(res["position"] + n * 0.2)

func _smash(pos: Vector3) -> void:
	var r := 3.0 if not boosted else 5.0
	Explosion.explode(pos, r, damage * 0.5, 0.0 if boosted else 8.0, 10.0, "cannonball", Color(1.0, 0.5, 0.15))
	queue_free()
