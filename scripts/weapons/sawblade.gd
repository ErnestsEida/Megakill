extends Node3D
## Shotgun SAWBLADE: a spinning blade that ricochets off walls and grinds through enemies,
## sticking briefly in each one it touches. Group "sawblade". Shooting it with a hitscan weapon
## (shot_assist) is not supported; punching it is not needed — it is the bouncy one.

const SPEED := 32.0
const BOUNCES := 4
const GRIND_TIME := 0.6
const IMPACT_DAMAGE := 0.8
const GRIND_TICK := 0.1
const GRIND_DAMAGE := 0.3     # per tick
const RADIUS := 0.35

var velocity := Vector3.ZERO
var damage_mult := 1.0
var life := 4.0
var bounces_left := BOUNCES
var _grind: Node = null
var _grind_t := 0.0
var _tick := 0.0
var _hit := {}
var _blade: Node3D

func _ready() -> void:
	add_to_group("sawblade")
	_blade = Node3D.new()
	add_child(_blade)
	var st := VM.steel()
	var t := VM.cyly(_blade, 0.22, 0.02, st, Vector3.ZERO, 24)
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	VM.cyly(_blade, 0.06, 0.04, VM.glow(Color(1.0, 0.55, 0.1), 2.5), Vector3.ZERO, 12)
	for i in 12:
		var a := i * TAU / 12.0
		VM.prism(_blade, Vector3(0.05, 0.05, 0.02), st, Vector3(cos(a), 0, sin(a)) * 0.24, Vector3(90, rad_to_deg(-a) + 90, 0))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.2)
	l.light_energy = 1.2
	l.omni_range = 3.0
	add_child(l)

func _physics_process(delta: float) -> void:
	life -= delta
	_blade.rotate_y(40.0 * delta)
	if life <= 0.0:
		_shatter()
		return
	for e in _hit.keys():
		_hit[e] -= delta
		if _hit[e] <= 0.0:
			_hit.erase(e)
	if _grind != null:
		if not is_instance_valid(_grind) or _grind.dead:
			_grind = null
		else:
			_grind_t -= delta
			_tick -= delta
			global_position = _grind.global_position + Vector3.UP * _grind.body_height * 0.55
			if _tick <= 0.0:
				_tick = GRIND_TICK
				_grind.take_damage({"amount": GRIND_DAMAGE * damage_mult, "point": global_position,
					"dir": velocity.normalized(), "source": "sawblade", "stagger": false,
					"airborne": Game.player != null and Game.player.is_airborne()})
				if Sfx.has_sound("sawblade_hit"):
					Sfx.play_at("sawblade_hit", global_position, -8.0, 0.2)
			if _grind_t <= 0.0:
				_hit[_grind] = 1.0
				_grind = null
			return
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
			_grind = e
			_grind_t = GRIND_TIME
			_tick = GRIND_TICK
			e.take_damage({"amount": IMPACT_DAMAGE * damage_mult, "point": res["position"], "dir": velocity.normalized(),
				"head": col.get_meta("head", false), "source": "sawblade", "stagger": true,
				"airborne": Game.player != null and Game.player.is_airborne()})
		return
	var n: Vector3 = res["normal"]
	Mk.burst(get_tree().current_scene, res["position"], Color(1.0, 0.8, 0.4), 10, 6.0, 0.03, 0.2, n, 50.0)
	if bounces_left <= 0:
		_shatter()
		return
	bounces_left -= 1
	velocity = velocity.bounce(n)
	global_position = res["position"] + n * (RADIUS * 0.6)
	if Sfx.has_sound("ricochet"):
		Sfx.play_at("ricochet", global_position, -8.0, 0.2)

func _shatter() -> void:
	Mk.burst(get_tree().current_scene, global_position, Color(0.8, 0.8, 0.85), 12, 5.0, 0.04, 0.3, Vector3.UP, 180.0)
	queue_free()
