extends BossBase
## THE HIGH PRIEST: a floating four-armed caster.
##   Raises 3 TOTEMS on entry: while any totem stands, the priest is shielded (takes 15% damage)
##     and a beam links them. Break the totems (glowing crystal on top = weak point).
##   Orb barrage: a ring of slow orbs + homing orbs (all parryable).
##   Laser cross: red guide lines on the floor, then 4 rotating beams at waist height - jump them.
##   Judgement (phase 2+): red rings under you, then pillars of light.
##   Phase 2 (50%): raises 2 new totems. Phase 3 (20%): faster barrages and lasers.

const PHANTOM := preload("res://scripts/enemies/phantom.gd")
const HOVER := 5.5
const ORB_SPEED := 10.0
const ORB_DAMAGE := 14.0
const LASER_DAMAGE := 9.0
const PILLAR_DAMAGE := 22.0

const Totem := preload("res://scripts/enemies/bosses/priest_totem.gd")

var totems: Array = []
var _barrage_cd := 2.5
var _laser_cd := 6.0
var _pillar_cd := 5.0
var _blink_cd := 7.0
var _orbit := 0.0
var _orbit_dir := 1.0
var _lasers: Node3D
var _laser_meshes: Array = []
var _laser_mats: Array = []
var _laser_angle := 0.0
var _laser_center := Vector3.ZERO
var _laser_tick := 0.0
var _laser_speed := 22.0
var _pillars: Array = []          # [{pos, t}]
var _shield: MeshInstance3D
var _halo: Node3D

func _init() -> void:
	super._init()
	enemy_id = "high_priest"
	boss_name = "THE HIGH PRIEST"
	max_hp = 50.0
	body_height = 3.2
	head_radius = 0.32
	body_radius = 0.7
	hit_radius = 0.85
	move_speed = 7.0
	flying = true
	body_color = Color(0.35, 0.12, 0.4)
	head_color = Color(0.95, 0.85, 0.6)
	phase_thresholds = [0.5, 0.2]

func _ready() -> void:
	super._ready()
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_mask = Mk.LAYER_WORLD
	_orbit = randf() * TAU
	_build_lasers()
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0.75, 0.45, 1.0, 0.18)
	sm.emission_enabled = true
	sm.emission = Color(0.75, 0.45, 1.0)
	sm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield = Mk.sphere(2.3, sm, Vector3(0, body_height * 0.5, 0))
	_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shield)
	_raise_totems.call_deferred(3)

# ------------------------------------------------------------------ model
func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	var gold := Mk.mat(Color(1.0, 0.8, 0.3), 1.0)
	var bone := Mk.mat(Color(0.85, 0.8, 0.7))
	var cloth := Mk.mat(Color(0.18, 0.05, 0.22))
	var eye := Mk.mat(Color(1.0, 0.3, 0.9), 3.0)
	rig = Rig.new()
	visual.add_child(rig)
	# floating torso (no legs): robe cone, chest, head with a tall mitre
	rig.part("pelvis", "", Vector3(0, 1.0, 0))
	var robe := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 0.95
	cm.height = 1.6
	cm.radial_segments = 10
	robe.mesh = cm
	robe.material_override = bm
	robe.position = Vector3(0, -0.3, 0)
	rig.attach("pelvis", robe)
	for i in 6:
		rig.part("tatter_%d" % i, "pelvis", Vector3(cos(TAU * i / 6) * 0.8, -1.05, sin(TAU * i / 6) * 0.8))
		rig.attach("tatter_%d" % i, Mk.box(Vector3(0.3, 0.6, 0.04), cloth, Vector3(0, -0.3, 0)))
	rig.part("spine", "pelvis", Vector3(0, 0.5, 0))
	rig.attach("spine", Mk.box(Vector3(0.75, 0.7, 0.5), bm, Vector3(0, 0.35, 0)))
	rig.attach("spine", Mk.box(Vector3(0.8, 0.12, 0.55), gold, Vector3(0, 0.1, 0)))
	rig.part("chest", "spine", Vector3(0, 0.7, 0))
	rig.attach("chest", Mk.box(Vector3(1.0, 0.55, 0.6), bm, Vector3(0, 0.2, 0)))
	rig.attach("chest", Mk.box(Vector3(0.3, 0.3, 0.06), eye, Vector3(0, 0.25, -0.32)))          # sigil
	rig.attach("chest", Mk.box(Vector3(1.2, 0.15, 0.7), gold, Vector3(0, 0.48, 0)))           # mantle
	rig.part("head", "chest", Vector3(0, 0.55, 0))
	rig.attach("head", Mk.sphere(head_radius, hm, Vector3(0, head_radius, 0)))
	rig.attach("head", Mk.box(Vector3(0.24, 0.05, 0.05), eye, Vector3(0, head_radius + 0.05, -head_radius + 0.02)))
	var mitre := MeshInstance3D.new()
	var mm := CylinderMesh.new()
	mm.top_radius = 0.05
	mm.bottom_radius = 0.3
	mm.height = 0.85
	mm.radial_segments = 4
	mitre.mesh = mm
	mitre.material_override = gold
	mitre.position = Vector3(0, head_radius * 2.0 + 0.35, 0)
	rig.attach("head", mitre)
	# halo ring behind the head
	rig.part("halo", "head", Vector3(0, 0.5, 0.35))
	_halo = rig.parts["halo"]
	for i in 12:
		var a := TAU * i / 12.0
		rig.attach("halo", Mk.box(Vector3(0.1, 0.1, 0.1), eye, Vector3(cos(a) * 0.7, sin(a) * 0.7, 0)))
	# four arms: two upper (casting), two lower (staff + open palm)
	var arms := [["ua_l", -0.55, 0.45], ["ua_r", 0.55, 0.45], ["la_l", -0.45, 0.05], ["la_r", 0.45, 0.05]]
	for a in arms:
		var nm: String = a[0]
		rig.part(nm, "chest", Vector3(a[1], a[2], 0))
		rig.attach(nm, Mk.box(Vector3(0.16, 0.6, 0.16), bm, Vector3(0, -0.3, 0)))
		rig.part(nm + "_f", nm, Vector3(0, -0.6, 0))
		rig.attach(nm + "_f", Mk.box(Vector3(0.13, 0.55, 0.13), bone, Vector3(0, -0.27, 0)))
		rig.attach(nm + "_f", Mk.sphere(0.1, eye, Vector3(0, -0.58, 0)))
	# staff in lower right hand
	rig.part("staff", "la_r_f", Vector3(0, -0.55, 0), Vector3(80, 0, 0))
	rig.attach("staff", Mk.box(Vector3(0.07, 2.6, 0.07), gold, Vector3(0, 0.3, 0)))
	rig.attach("staff", Mk.sphere(0.2, eye, Vector3(0, 1.65, 0)))
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.22
	tm.outer_radius = 0.3
	ring.mesh = tm
	ring.material_override = gold
	ring.position = Vector3(0, 1.65, 0)
	ring.rotation_degrees.x = 90
	rig.attach("staff", ring)

# ------------------------------------------------------------------ totems / shield
func _raise_totems(count: int) -> void:
	if dead or player == null or net_puppet:
		return   # co-op: the host raises totems; they replicate and register with the puppet priest
	var scene := get_tree().current_scene
	var pts: Array = []
	if Game.map != null and Game.map.has_method("get_spawn_points"):
		pts = Game.map.get_spawn_points().duplicate()
	if pts.is_empty():
		for i in count:
			pts.append(player.global_position + Vector3(cos(TAU * i / count) * 10.0, 0.5, sin(TAU * i / count) * 10.0))
	# prefer spots 6-26 m from the player (fall back to the nearest ones), spread apart
	var pp := player.global_position
	var near := pts.filter(func(q): return q.distance_to(pp) > 6.0 and q.distance_to(pp) < 26.0)
	if near.size() >= count:
		pts = near
		pts.shuffle()
	else:
		pts.sort_custom(func(a, b): return a.distance_to(pp) < b.distance_to(pp))
		pts = pts.filter(func(q): return q.distance_to(pp) > 5.0)
	var chosen: Array = []
	for p in pts:
		if chosen.all(func(c): return c.distance_to(p) > 7.0):
			chosen.append(p)
		if chosen.size() >= count:
			break
	for p in chosen:
		var t := Totem.new()
		t.priest = self
		t.position = p
		scene.add_child(t)
		totems.append(t)
	bsnd("summon", 0.0, "spawn")
	Events.hud_message.emit("BREAK THE TOTEMS", 1.8)
	_update_shield()

## Puppet priest: a replicated totem appeared.
func on_totem_raised() -> void:
	_update_shield()

func on_totem_destroyed() -> void:
	totems = totems.filter(func(t): return is_instance_valid(t) and not t.dead)
	_update_shield()
	if totems.is_empty():
		bsnd("shield_break", 2.0, "parry")
		Events.hud_message.emit("THE PRIEST IS EXPOSED", 1.5)

func shielded() -> bool:
	return totems.any(func(t): return is_instance_valid(t) and not t.dead)

func _update_shield() -> void:
	if state != "phase":
		damage_taken_mult = 0.15 if shielded() else 1.0
	_base_dtm = 0.15 if shielded() else 1.0

func take_damage(info: Dictionary) -> void:
	_update_shield()
	super.take_damage(info)

# ------------------------------------------------------------------ AI
func _on_phase(n: int) -> void:
	attack_speed_mult *= 1.25
	_laser_speed *= 1.3
	if n == 2:
		_raise_totems.call_deferred(2)

func _boss_ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_barrage_cd -= delta
	_laser_cd -= delta
	_pillar_cd -= delta
	_blink_cd -= delta
	_update_pillars(delta)
	var move := _hover_move(delta, dist)
	match state:
		"chase":
			if _barrage_cd <= 0.0 and has_los_to_player(head_position()):
				_set_state("barrage_windup")
				snd("windup", 0.0, "windup")
			elif _laser_cd <= 0.0:
				_set_state("laser_windup")
				_start_laser()
			elif phase >= 2 and _pillar_cd <= 0.0:
				_pillar_cd = atk(randf_range(5.0, 7.0))
				_cast_pillars(3 if phase == 2 else 5)
			elif _blink_cd <= 0.0:
				_blink_cd = randf_range(7.0, 10.0)
				_blink()
			return move
		"barrage_windup":
			_windup_glow = clampf(state_time / atk(0.8), 0.0, 1.0)
			if state_time >= atk(0.8):
				_barrage()
				_barrage_cd = atk(randf_range(3.0, 4.5))
				_set_state("recover")
			return move * 0.3
		"laser_windup":
			_windup_glow = clampf(state_time / atk(1.2), 0.0, 1.0)
			_update_lasers(delta, false)
			if state_time >= atk(1.2):
				_set_state("laser")
				bsnd("boss_laser", 2.0, "laser_beam", true)
			return Vector3.ZERO
		"laser":
			_update_lasers(delta, true)
			if state_time >= 3.0:
				_lasers.visible = false
				_laser_cd = atk(randf_range(7.0, 9.0))
				_set_state("recover")
			return Vector3.ZERO
		"recover":
			if state_time >= atk(0.6):
				_set_state("chase")
			return move * 0.5
	return Vector3.ZERO

## Hover above the floor, circling the player at 12-20 m, inside map bounds.
func _hover_move(delta: float, dist: float) -> Vector3:
	_orbit += _orbit_dir * 0.35 * delta
	var r := clampf(dist, 12.0, 18.0)
	var p := player.global_position
	var target := p + Vector3(cos(_orbit) * r, 0, sin(_orbit) * r)
	var b := bounds()
	target.x = clampf(target.x, b.position.x + 3.0, b.end.x - 3.0)
	target.z = clampf(target.z, b.position.z + 3.0, b.end.z - 3.0)
	target.y = ground_y(target) + HOVER
	target.y = minf(target.y, b.end.y - body_height - 1.0)
	var to_t := target - global_position
	if is_on_wall():
		_orbit_dir *= -1.0
	return to_t.normalized() * minf(move_speed, to_t.length() * 2.0) if to_t.length() > 0.2 else Vector3.ZERO

func _blink() -> void:
	var b := bounds()
	for attempt in 10:
		var ang := randf() * TAU
		var cand := player.global_position + Vector3(cos(ang), 0, sin(ang)) * randf_range(12.0, 18.0)
		cand.x = clampf(cand.x, b.position.x + 3.0, b.end.x - 3.0)
		cand.z = clampf(cand.z, b.position.z + 3.0, b.end.z - 3.0)
		cand.y = ground_y(cand) + HOVER
		if cand.y > b.end.y - body_height - 0.5:
			continue
		var sq := PhysicsShapeQueryParameters3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 1.0
		sq.shape = sph
		sq.transform = Transform3D(Basis(), cand + Vector3.UP * body_height * 0.5)
		sq.collision_mask = Mk.LAYER_WORLD
		if not get_world_3d().direct_space_state.intersect_shape(sq, 1).is_empty():
			continue
		if not has_los_to_player(cand + Vector3.UP * 2.0):
			continue
		EnemyNet.event(self, "_net_blink", [global_position, cand])
		_net_blink(global_position, cand)
		return

func _net_blink(from: Vector3, to: Vector3) -> void:
	Mk.burst(get_tree().current_scene, from + Vector3.UP * 1.5, Color(0.75, 0.45, 1.0), 30, 6.0, 0.08, 0.5, Vector3.UP, 180.0, 0.0)
	global_position = to
	_net_buf.clear()
	Mk.burst(get_tree().current_scene, to + Vector3.UP * 1.5, Color(0.75, 0.45, 1.0), 30, 6.0, 0.08, 0.5, Vector3.UP, 180.0, 0.0)
	bsnd("teleport", -2.0, "spawn")

func _barrage() -> void:
	var from := head_position() + Vector3.UP * 0.2
	var n := 10 if phase < 3 else 14
	var off := randf() * TAU
	for i in n:
		var a := off + TAU * i / n
		var d := Vector3(cos(a), -0.15, sin(a)).normalized()
		shoot(from, d * ORB_SPEED, ORB_DAMAGE, 0.3, Color(0.85, 0.4, 1.0))
	var homing := 2 if phase < 3 else 3
	var base_dir := (player.global_position + Vector3.UP - from).normalized()
	for i in homing:
		EnemyNet.projectile({"velocity": base_dir.rotated(Vector3.UP, deg_to_rad(lerpf(-30.0, 30.0, i / maxf(homing - 1, 1)))) * ORB_SPEED,
			"damage": dmg(ORB_DAMAGE), "radius": 0.35, "color": Color(1.0, 0.5, 0.9), "position": from,
			"target_peer": EnemyNet.peer_of(player)}, "res://scripts/enemies/homing_orb.gd")
	snd("attack", 0.0, "enemy_shoot")
	flash(from, Color(0.85, 0.4, 1.0), 6.0, 10.0, 0.2)

# ------------------------------------------------------------------ laser cross
func _build_lasers() -> void:
	_lasers = Node3D.new()
	_lasers.visible = false
	get_tree().current_scene.add_child.call_deferred(_lasers)
	for i in 4:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1.0, 0.1, 0.1, 0.35)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.15, 0.1)
		m.emission_energy_multiplier = 3.0
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1, 1, 1)
		mi.mesh = bm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lasers.add_child(mi)
		_laser_meshes.append(mi)
		_laser_mats.append(m)

func _start_laser() -> void:
	_laser_center = global_position
	_laser_center.y = ground_y(global_position)
	_laser_angle = randf() * TAU
	EnemyNet.event(self, "_net_laser", [_laser_center, _laser_angle, _laser_speed])
	_lasers.visible = true
	snd("windup", 2.0, "laser_charge")
	bsnd("laser_charge", 0.0, "", true)

## Puppets: the host started a laser cross (geometry is then driven from state in _animate).
func _net_laser(center: Vector3, angle: float, speed: float) -> void:
	_laser_center = center
	_laser_angle = angle
	_laser_speed = speed
	_lasers.visible = true

func _update_lasers(delta: float, active: bool) -> void:
	if active:
		_laser_angle += deg_to_rad(_laser_speed) * delta
	var length := 40.0
	for i in 4:
		var a := _laser_angle + i * PI * 0.5
		var dir := Vector3(cos(a), 0, sin(a))
		var mi: MeshInstance3D = _laser_meshes[i]
		var thick := 0.5 if active else 0.06
		mi.scale = Vector3(thick, thick if active else 0.02, length)
		mi.global_position = _laser_center + Vector3.UP * (0.9 if active else 0.08) + dir * length * 0.5
		mi.look_at(mi.global_position + dir, Vector3.UP)
		(_laser_mats[i] as StandardMaterial3D).albedo_color.a = 0.85 if active else 0.3 + 0.3 * _windup_glow
	if not active or net_puppet:
		return
	_laser_tick -= delta
	if _laser_tick > 0.0:
		return
	for pl in EnemyNet.players_alive():   # co-op: the beams sweep every player (host decides hits)
		if _laser_hits(pl, length):
			_laser_tick = 0.25
			EnemyNet.hurt(self, pl, LASER_DAMAGE, "high_priest")

func _laser_hits(pl: Node, length: float) -> bool:
	var pp: Vector3 = pl.global_position
	var rel := Vector3(pp.x - _laser_center.x, 0, pp.z - _laser_center.z)
	var h := pp.y - _laser_center.y
	if h > 1.6 or h < -1.0:
		return false    # jumped over (or below)
	for i in 4:
		var a := _laser_angle + i * PI * 0.5
		var dir := Vector3(cos(a), 0, sin(a))
		var along := rel.dot(dir)
		if along < 0.0 or along > length:
			continue
		if (rel - dir * along).length() < 0.9:
			# walls block the beam
			var q := PhysicsRayQueryParameters3D.create(_laser_center + Vector3.UP * 0.9, pp + Vector3.UP * 0.9, Mk.LAYER_WORLD)
			if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				return true
	return false

# ------------------------------------------------------------------ judgement pillars
func _cast_pillars(count: int) -> void:
	bsnd("boss_phase", -4.0, "windup")
	for i in count:
		var p := player.global_position
		if i > 0:
			p += player.velocity * 0.6 * i + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
		p.y = ground_y(p)
		ground_marker(p, 1.8, atk(1.1), Color(1.0, 0.85, 0.3))
		_pillars.append({"pos": p, "t": atk(1.1)})

func _update_pillars(delta: float) -> void:
	for pl in _pillars:
		pl["t"] -= delta
		if pl["t"] <= 0.0 and not pl.get("done", false):
			pl["done"] = true
			var pos: Vector3 = pl["pos"]
			EnemyNet.event(self, "_pillar_fx", [pos])
			_pillar_fx(pos)
			for pp in EnemyNet.players_alive():
				var d := Vector2(pp.global_position.x - pos.x, pp.global_position.z - pos.z).length()
				if d < 1.8 and pp.global_position.y - pos.y < 10.0:
					EnemyNet.hurt(self, pp, PILLAR_DAMAGE, "high_priest")
	_pillars = _pillars.filter(func(pl): return not pl.get("done", false))

func _pillar_fx(pos: Vector3) -> void:
	var m := Mk.mat(Color(1.0, 0.9, 0.5, 0.7), 4.0, true)
	var col := Mk.cylinder(1.6, 14.0, m, pos + Vector3.UP * 7.0)
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	get_tree().current_scene.add_child(col)
	var tw := col.create_tween()
	tw.tween_property(col, "scale", Vector3(0.1, 1.0, 0.1), 0.4)
	tw.tween_callback(col.queue_free)
	bsnd("boss_laser", -2.0, "explosion")

func die(info: Dictionary) -> void:
	for t in totems:
		if is_instance_valid(t) and not t.dead:
			t.die({"source": "void"})
	totems.clear()
	if is_instance_valid(_lasers):
		_lasers.queue_free()
	super.die(info)

func _exit_tree() -> void:
	if is_instance_valid(_lasers):
		_lasers.queue_free()

# ------------------------------------------------------------------ animation
func _animate(delta: float) -> void:
	if rig == null:
		return
	if net_puppet and is_instance_valid(_lasers) and not _laser_meshes.is_empty():
		_lasers.visible = state in ["laser_windup", "laser"]
		if _lasers.visible:
			_update_lasers(delta, state == "laser")
	if _shield:
		_shield.visible = shielded()
		_shield.rotate_y(delta * 0.5)
	if _halo:
		_halo.rotate_z(delta * (1.0 + 3.0 * _windup_glow))
	var t := Time.get_ticks_msec() * 0.001
	rig.begin()
	rig.offset("pelvis", Vector3(0, sin(t * 1.6) * 0.15, 0))
	for i in 6:
		rig.pose("tatter_%d" % i, Vector3(sin(t * 2.5 + i) * 15.0, 0, cos(t * 2.0 + i) * 10.0))
	rig.pose("ua_l", Vector3(20, 0, -25 + sin(t) * 5))
	rig.pose("ua_r", Vector3(20, 0, 25 - sin(t) * 5))
	rig.pose("la_l", Vector3(35, 0, -15))
	rig.pose("la_r", Vector3(40, 0, 12))
	rig.pose("ua_l_f", Vector3(40, 0, 0))
	rig.pose("ua_r_f", Vector3(40, 0, 0))
	match state:
		"intro", "phase":
			var w := 0.5 + 0.5 * sin(state_time * 8.0)
			rig.pose("ua_l", Vector3(140, 0, -40 - 10 * w))
			rig.pose("ua_r", Vector3(140, 0, 40 + 10 * w))
			rig.pose("la_l", Vector3(60, 0, -50))
			rig.pose("spine", Vector3(-15, 0, 0))
			rig.pose("head", Vector3(-25, 0, 0))
		"barrage_windup":
			var w := _windup_glow
			rig.pose("ua_l", Vector3(150 * w, 0, -50 * w))
			rig.pose("ua_r", Vector3(150 * w, 0, 50 * w))
			rig.pose("la_r", Vector3(100 * w, 0, 0))
			rig.pose("spine", Vector3(-10 * w, 0, 0))
		"laser_windup", "laser":
			rig.pose("ua_l", Vector3(90, 0, -80))
			rig.pose("ua_r", Vector3(90, 0, 80))
			rig.pose("la_l", Vector3(90, 0, -60))
			rig.pose("la_r", Vector3(90, 0, 60))
			rig.pose("spine", Vector3(0, sin(t * 3.0) * 10.0, 0))
		"stagger":
			rig.pose("spine", Vector3(30, 0, -15))
			rig.pose("head", Vector3(25, 0, 0))
	rig.apply(delta)
