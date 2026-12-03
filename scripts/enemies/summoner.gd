extends EnemyBase
## Summoner: support caster. Keeps its distance and channels with its staff raised (orb glows, sound):
##  - raises 2 Husks from the ground (max 3 of its own, 6 summoned on the map), or
##  - when the summon cap is reached, wards nearby enemies with a shield.
## Any stagger (punch, explosion...) interrupts the channel. Priority target.

const HUSK := preload("res://scripts/enemies/husk.gd")
const CHANNEL := 1.3
const KEEP_MIN := 13.0
const KEEP_MAX := 22.0
const MAX_OWN := 3
const MAX_GLOBAL := 6
const WARD_RADIUS := 14.0

var _cast_cd := 2.5
var _own: Array = []
var _idle_t := 4.0
var _channel_fx: CPUParticles3D

func _init() -> void:
	enemy_id = "summoner"
	max_hp = 5.0
	body_height = 2.3
	head_radius = 0.24
	body_radius = 0.45
	hit_radius = 0.5
	move_speed = 4.5
	body_color = Color(0.3, 0.08, 0.2)
	head_color = Color(0.7, 1.0, 0.5)

func _ready() -> void:
	super._ready()
	_head_mat.emission = Color(0.5, 1.0, 0.4)
	_cast_cd = randf_range(2.0, 3.0)
	rig.step.connect(func(_s): snd("step", -14.0, "footstep"))
	_channel_fx = CPUParticles3D.new()
	_channel_fx.amount = 24
	_channel_fx.lifetime = 0.8
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.06
	_channel_fx.mesh = bm
	_channel_fx.material_override = Mk.mat(Color(0.5, 1.0, 0.4), 2.5, true)
	_channel_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_channel_fx.emission_ring_axis = Vector3.UP
	_channel_fx.emission_ring_radius = 1.2 * size_mult
	_channel_fx.emission_ring_inner_radius = 1.0 * size_mult
	_channel_fx.emission_ring_height = 0.05
	_channel_fx.direction = Vector3.UP
	_channel_fx.spread = 5.0
	_channel_fx.gravity = Vector3(0, 3.0, 0)
	_channel_fx.initial_velocity_min = 1.0
	_channel_fx.initial_velocity_max = 2.0
	_channel_fx.emitting = false
	_channel_fx.position = Vector3(0, 0.1, 0)
	add_child(_channel_fx)

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.1, 0.06, 0.08))
	var bone := Mk.mat(Color(0.82, 0.78, 0.68))
	var gold := Mk.mat(Color(0.8, 0.6, 0.2), 0.3)
	Rig.build_biped(rig, {"height": 2.3, "shoulder_w": 0.32, "hip_w": 0.14, "torso": Vector3(0.5, 0.6, 0.32),
		"limb": 0.12, "head_r": 0.2, "body": bm, "head": bone, "accent": dark, "hunch": 22.0})
	# robe skirt over the legs
	var robe := Mk.cylinder(0.26, 0.95, bm, Vector3(0, -0.45, 0))
	(robe.mesh as CylinderMesh).bottom_radius = 0.5
	rig.attach("pelvis", robe)
	# hood + horns + glowing eyes
	rig.attach("head", Mk.box(Vector3(0.4, 0.32, 0.42), bm, Vector3(0, 0.3, 0.05)))
	for side in [-1, 1]:
		var horn := Mk.cylinder(0.06, 0.45, bone, Vector3(side * 0.18, 0.5, 0.08))
		(horn.mesh as CylinderMesh).top_radius = 0.0
		horn.rotation_degrees = Vector3(-20, 0, -side * 35)
		rig.attach("head", horn)
		rig.attach("head", Mk.box(Vector3(0.06, 0.03, 0.02), hm, Vector3(side * 0.07, 0.2, -0.2)))
		rig.attach("shoulder" + ("_l" if side < 0 else "_r"), Mk.box(Vector3(0.26, 0.1, 0.3), gold, Vector3(0, 0.1, 0)))
	# staff in the right hand: shaft, crescent, glowing orb
	rig.part("staff", "hand_r", Vector3(0, -0.12, 0))
	rig.attach("staff", Mk.cylinder(0.035, 2.1, dark, Vector3(0, 0.35, 0)))
	var cres := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.16
	tm.outer_radius = 0.21
	cres.mesh = tm
	cres.material_override = gold
	cres.position = Vector3(0, 1.45, 0)
	cres.rotation_degrees.x = 90.0
	rig.attach("staff", cres)
	rig.attach("staff", Mk.sphere(0.12, hm, Vector3(0, 1.45, 0)))
	# chest sigil
	rig.attach("chest", Mk.box(Vector3(0.14, 0.14, 0.03), hm, Vector3(0, 0.35, -0.17)))

func _staff_tip() -> Vector3:
	if rig and rig.has("staff"):
		return rig.parts["staff"].to_global(Vector3(0, 1.45, 0))
	return head_position() + Vector3.UP

# ------------------------------------------------------------------ AI
func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_idle_t -= delta
	if _idle_t <= 0.0:
		_idle_t = randf_range(5.0, 9.0)
		snd("idle", -8.0)
	_own = _own.filter(func(e): return is_instance_valid(e) and not e.dead)
	match state:
		"chase":
			_channel_fx.emitting = false
			_cast_cd -= delta
			if _cast_cd <= 0.0:
				_set_state("windup")
				snd("windup", 0.0, "windup")
				return Vector3.ZERO
			var flat := Vector3(to_p.x, 0, to_p.z).normalized()
			if dist < KEEP_MIN:
				return (-flat + _separation()).normalized() * move_speed
			if dist > KEEP_MAX:
				return _nav_dir_to(player.global_position, delta) * move_speed
			var side := flat.cross(Vector3.UP)
			return (side * sin(Time.get_ticks_msec() * 0.0007 + get_instance_id()) + _separation()).normalized() * move_speed * 0.4
		"windup":
			_channel_fx.emitting = true
			_windup_glow = clampf(state_time / atk(CHANNEL), 0.0, 1.0)
			if state_time >= atk(CHANNEL):
				_channel_fx.emitting = false
				_cast()
				_set_state("recover")
			return Vector3.ZERO
		"recover":
			if state_time > atk(0.8):
				_cast_cd = atk(randf_range(4.5, 6.5))
				_set_state("chase")
			return Vector3.ZERO
	_channel_fx.emitting = false
	return Vector3.ZERO

func _cast() -> void:
	var summoned := get_tree().get_nodes_in_group("summoned").filter(func(e): return is_instance_valid(e) and not e.dead)
	if _own.size() < MAX_OWN and summoned.size() < MAX_GLOBAL:
		_raise_husks()
	else:
		_ward_allies()
	EnemyNet.event(self, "_cast_flash")
	_cast_flash()

func _cast_flash() -> void:
	Mk.flash_light(get_tree().current_scene, _staff_tip(), Color(0.5, 1.0, 0.4), 6.0, 8.0, 0.3)

func _raise_husks() -> void:
	if Sfx.has_sound("summon"):
		EnemyNet.sound_at("summon", global_position + Vector3.UP, 0.0)
	else:
		snd("attack", 0.0, "spawn")
	var scene := get_tree().current_scene
	var fwd := -global_basis.z
	var side := fwd.cross(Vector3.UP)
	for s in [-1.0, 1.0]:
		var pos: Vector3 = global_position + side * s * 2.2 + fwd * 1.2 + Vector3.UP * 0.3
		# keep the spawn on solid floor
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2.0, pos + Vector3.DOWN * 4.0, Mk.LAYER_WORLD)
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			pos = global_position + Vector3.UP * 0.3
		else:
			pos = hit["position"] + Vector3.UP * 0.2
		var e: Node
		if scene.has_method("spawn_enemy"):
			e = scene.spawn_enemy(HUSK, pos)
		else:
			e = HUSK.new()
			e.position = pos
			scene.add_child(e)
		if e == null:
			continue
		e.add_to_group("summoned")
		_own.append(e)
		EnemyNet.event(self, "_summon_fx", [pos])
		_summon_fx(pos)

func _summon_fx(pos: Vector3) -> void:
	Mk.burst(get_tree().current_scene, pos + Vector3.UP * 0.2, Color(0.5, 1.0, 0.4), 26, 6.0, 0.09, 0.6, Vector3.UP, 30.0, -6.0)

func _ward_allies() -> void:
	if Sfx.has_sound("summon"):
		EnemyNet.sound_at("summon", global_position + Vector3.UP, -2.0)
	var ids: Array = []
	for e in get_tree().get_nodes_in_group("enemy"):
		if e == self or not is_instance_valid(e) or e.dead:
			continue
		if e.global_position.distance_to(global_position) > WARD_RADIUS:
			continue
		e.shield_hp = minf(e.shield_hp + e.max_hp * 0.35, e.max_hp)
		_ward_fx(e)
		ids.append(Net.net_id_of(e))
	EnemyNet.event(self, "_net_ward", [ids])

## Puppets: bubbles + tracers on the warded allies (shield_hp itself rides the snapshots).
func _net_ward(ids: Array) -> void:
	for id in ids:
		var e := Net.get_entity(int(id))
		if e != null and is_instance_valid(e) and not e.dead:
			_ward_fx(e)

func _ward_fx(e: Node) -> void:
	if e._shield_mesh == null:
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.albedo_color = Color(0.5, 1.0, 0.4, 0.2)
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var bubble := Mk.sphere(maxf(e.body_height * 0.6, e.body_radius + 0.4), sm, Vector3(0, e.body_height * 0.5, 0))
		bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.add_child(bubble)
		e._shield_mesh = bubble
	Mk.tracer(get_tree().current_scene, _staff_tip(), e.global_position + Vector3.UP * e.body_height * 0.5, Color(0.5, 1.0, 0.4), 0.05, 0.3)

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	var spd := Vector2(velocity.x, velocity.z).length()
	var t := Time.get_ticks_msec() * 0.001
	if _channel_fx:
		_channel_fx.emitting = state == "windup"
	rig.begin()
	rig.walk(delta, spd, move_speed, 0.7)
	rig.idle(1.0)
	# staff held upright at the side
	rig.pose("shoulder_r", Vector3(20.0, 0, -8.0))
	rig.pose("elbow_r", Vector3(60.0, 0, 0))
	rig.pose("staff", Vector3(-70.0, 0, 0))
	rig.pose("shoulder_l", Vector3(10.0 + sin(t * 1.3) * 5.0, 0, 10.0))
	match state:
		"windup":
			var w := _windup_glow
			# arm straight overhead, staff held vertical above the head (total pitch along the chain ~0)
			rig.pose("shoulder_r", Vector3(150.0 * w, 0, 8.0 * w))
			rig.pose("elbow_r", Vector3(-60.0 * w, 0, 0))
			rig.pose("staff", Vector3(-100.0 * w, 0, 0))
			rig.pose("shoulder_l", Vector3(80.0 * w, 0, 30.0 * w))
			rig.pose("spine", Vector3(-15.0 * w, 0, 0))
			rig.pose("head", Vector3(-25.0 * w, sin(t * 12.0) * 4.0 * w, 0))
			rig.offset("pelvis", Vector3(0, 0.25 * w, 0))          # levitates while channeling
		"recover":
			var k := 1.0 - clampf(state_time / 0.4, 0.0, 1.0)
			rig.pose("shoulder_r", Vector3(150.0 * k, 0, 0))
			rig.pose("elbow_r", Vector3(-60.0 * k, 0, 0))
			rig.pose("staff", Vector3(-100.0 * k, 0, 0))
			rig.pose("spine", Vector3(20.0 * k, 0, 0))
		"stagger":
			rig.pose("spine", Vector3(25.0, 0, -10.0))
	rig.apply(delta)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
