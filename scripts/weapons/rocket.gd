extends Node3D
## Player rocket. Explodes on impact (world or enemy). Can be frozen in place by the launcher's
## alt-fire, and detonated early by shooting it (bigger blast).

const SPEED := 40.0
const DAMAGE := 3.5

var velocity := Vector3.ZERO
var life := 6.0
var frozen := false
var _done := false
var _trail: CPUParticles3D
var _flame: MeshInstance3D
var _light: OmniLight3D
var _body: Node3D

func _ready() -> void:
	add_to_group("rocket")
	_body = Node3D.new()
	add_child(_body)
	VM.cylz(_body, 0.045, 0.32, VM.paint(Color(0.75, 0.75, 0.72)), Vector3(0, 0, 0.0), -1.0, 12)
	VM.cylz(_body, 0.045, 0.12, VM.paint(Color(0.8, 0.15, 0.1)), Vector3(0, 0, -0.22), 0.0, 12)   # nose cone
	for i in 4:
		VM.box(_body, Vector3(0.006, 0.08, 0.08), VM.dark(), Vector3(0, 0, 0.13), Vector3(0, 0, i * 45.0))
	_flame = VM.sphere(_body, 0.05, VM.flash_mat(Color(1.0, 0.6, 0.2)), Vector3(0, 0, 0.2))
	_flame.scale = Vector3(1, 1, 2.5)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.6, 0.25)
	_light.light_energy = 1.5
	_light.omni_range = 4.0
	_light.position = Vector3(0, 0, 0.25)
	add_child(_light)
	_trail = CPUParticles3D.new()
	_trail.amount = 40
	_trail.lifetime = 0.6
	_trail.local_coords = false
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.12
	_trail.mesh = bm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.6, 0.6, 0.6, 0.5)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail.material_override = sm
	_trail.direction = Vector3(0, 0, 1)
	_trail.spread = 15.0
	_trail.initial_velocity_min = 1.0
	_trail.initial_velocity_max = 2.0
	_trail.gravity = Vector3(0, 1.0, 0)
	_trail.scale_amount_min = 0.5
	_trail.scale_amount_max = 1.5
	_trail.position = Vector3(0, 0, 0.22)
	add_child(_trail)
	_orient()

func _orient() -> void:
	if velocity.length() < 0.1:
		return
	var up := Vector3.UP if absf(velocity.normalized().y) < 0.98 else Vector3.RIGHT
	look_at(global_position + velocity, up)

func set_frozen(f: bool) -> void:
	frozen = f
	_flame.visible = not f
	_trail.emitting = not f
	_light.light_color = Color(0.4, 0.8, 1.0) if f else Color(1.0, 0.6, 0.25)

func _physics_process(delta: float) -> void:
	if _done:
		return
	if frozen:
		_body.rotate_z(3.0 * delta)
		return
	life -= delta
	if life <= 0.0:
		detonate(false)
		return
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to + velocity.normalized() * 0.2, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	var res := get_world_3d().direct_space_state.intersect_ray(q)
	if not res.is_empty():
		global_position = res["position"] - velocity.normalized() * 0.15
		var col: Object = res["collider"]
		if col.has_meta("enemy"):
			var e: Node = col.get_meta("enemy")
			if is_instance_valid(e) and not e.dead:
				e.take_damage({"amount": 1.0, "point": res["position"], "dir": velocity.normalized(),
					"source": "explosion", "stagger": true,
					"airborne": Game.player != null and Game.player.is_airborne()})
		detonate(false)
		return
	global_position = to

## shot = detonated by a hitscan shot (bigger blast).
func detonate(shot: bool) -> void:
	if _done:
		return
	_done = true
	var lv := WeaponUpgrades.lv("rk_payload")
	var mult := (Tuning.core_shot_mult if shot else 1.0) * (1.0 + 0.3 * lv)
	if shot:
		Events.style_event.emit("DETONATED", 120.0)
	Explosion.explode(global_position, Tuning.explosion_radius * (1.0 + 0.15 * lv) * (1.0 + ((Tuning.core_shot_mult if shot else 1.0) - 1.0) * 0.5),
		DAMAGE * mult, Tuning.explosion_self_damage, Tuning.explosion_knockback,
		"explosion", Color(1.0, 0.5, 0.15) if not shot else Color(1.0, 0.9, 0.3))
	queue_free()
