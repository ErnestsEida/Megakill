class_name BossBase
extends EnemyBase
## Shared boss behaviour: intro roar, HP-threshold phases with a short armoured "phase" roar,
## knockback/stagger resistance (only parries stagger), big death, projectile + sound helpers.
## Subclasses implement _boss_ai(delta, to_player, dist) and optionally _on_phase(n).

const PROJECTILE := preload("res://scripts/combat/projectile.gd")
const SHOCKWAVE := preload("res://scripts/combat/shockwave.gd")

var boss_name := "BOSS"
var phase := 1
## Fractions of max HP at which phase 2, 3, ... begin.
var phase_thresholds: Array = [0.6, 0.25]
var intro_time := 1.6
var phase_time := 1.4
var _base_dtm := 1.0
var _idle_snd_t := 6.0

func _init() -> void:
	is_boss = true
	stagger_immune = true

func _ready() -> void:
	super._ready()
	_base_dtm = damage_taken_mult
	_set_state("intro")
	if not Game.autotest:
		Music.play("boss", 1.0)
	bsnd("boss_intro", 2.0, "brute_slam")
	Mk.burst(get_tree().current_scene, global_position + Vector3.UP * body_height * 0.5, body_color.lightened(0.3),
		40, 10.0, 0.14, 0.8, Vector3.UP, 180.0, -6.0)
	if player != null:
		player.add_trauma(0.35)

func knock_scale() -> float:
	return 0.08

func stagger_time() -> float:
	return 0.8

## Never wears elite modifiers.
func _should_face_player() -> bool:
	return state not in ["intro"]

# ------------------------------------------------------------------ AI frame
func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_idle_snd_t -= delta
	if _idle_snd_t <= 0.0:
		_idle_snd_t = randf_range(6.0, 10.0)
		bsnd("boss_roar", -10.0, "", true)
	match state:
		"intro":
			_windup_glow = 0.5 + 0.5 * sin(state_time * 12.0)
			if state_time >= intro_time:
				_windup_glow = 0.0
				_set_state("chase")
			return Vector3.ZERO
		"phase":
			_windup_glow = 0.5 + 0.5 * sin(state_time * 16.0)
			if state_time >= phase_time:
				damage_taken_mult = _base_dtm
				_windup_glow = 0.0
				_set_state("chase")
			return Vector3.ZERO
	return _boss_ai(delta, to_p, dist)

## Override.
func _boss_ai(_delta: float, _to_p: Vector3, _dist: float) -> Vector3:
	return Vector3.ZERO

## Override: called once when phase n (2, 3...) begins.
func _on_phase(_n: int) -> void:
	pass

func take_damage(info: Dictionary) -> void:
	super.take_damage(info)
	if dead or net_puppet:
		return   # co-op: phases are decided by the host and mirrored (_net_phase)
	var f := hp / maxf(max_hp, 0.001)
	while phase - 1 < phase_thresholds.size() and f <= float(phase_thresholds[phase - 1]):
		phase += 1
		_enter_phase(phase)

func _enter_phase(n: int) -> void:
	_set_state("phase")
	damage_taken_mult = _base_dtm * 0.25
	EnemyNet.event(self, "_net_phase", [n])
	_phase_fx(n)
	if not net_puppet:
		_on_phase(n)   # summons / totems etc. are host-side (they replicate themselves)

## Puppets: the host entered a new phase.
func _net_phase(n: int) -> void:
	phase = n
	_set_state("phase")
	_phase_fx(n)

## Visuals + the local player's shove; runs on every peer.
func _phase_fx(n: int) -> void:
	bsnd("boss_phase", 4.0, "brute_slam")
	bsnd("boss_roar", 2.0, "")
	var c := global_position + Vector3.UP * body_height * 0.5
	Mk.burst(get_tree().current_scene, c, Color(1.0, 0.3, 0.1), 50, 14.0, 0.15, 0.8, Vector3.UP, 180.0, -8.0)
	Mk.flash_light(get_tree().current_scene, c, Color(1.0, 0.4, 0.2), 8.0, 20.0, 0.5)
	var lp: Node = Game.player   # each peer shoves its own player (co-op)
	if lp != null and is_instance_valid(lp) and not lp.dead:
		lp.add_trauma(0.5)
		# shove the player back a bit so the roar reads as a power moment
		var away: Vector3 = lp.global_position - global_position
		away.y = 0.0
		if away.length() < 8.0 and away.length() > 0.01:
			lp.add_impulse(away.normalized() * 12.0 + Vector3.UP * 4.0)
	Events.hud_message.emit("%s ENRAGES" % boss_name if n >= 3 else "%s - PHASE %d" % [boss_name, n], 1.6)

func die(info: Dictionary) -> void:
	if dead:
		return
	# lava / falling out of the map: bosses get dragged back to the arena instead of a cheap death
	if info.get("source", "") == "void" and hp > max_hp * 0.1:
		_rescue()
		return
	var c := global_position + Vector3.UP * body_height * 0.5
	_restore_music()
	if info.get("source", "") not in ["void", "test"]:
		bsnd("boss_death", 4.0, "enemy_die")
		var scene := get_tree().current_scene
		for i in 3:
			Mk.burst(scene, c + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * body_height * 0.3,
				[Color(1, 0.3, 0.1), Color(0.8, 0.02, 0.02), body_color][i], 40, 14.0, 0.18, 1.0, Vector3.UP, 180.0, -12.0)
		Mk.flash_light(scene, c, Color(1.0, 0.6, 0.3), 12.0, 30.0, 0.8)
		if player != null:
			player.add_trauma(0.8)
		Game.hitstop(0.25)
	super.die(info)

func _restore_music() -> void:
	if Game.autotest:
		return
	# another boss still alive? keep the boss track
	for e in get_tree().get_nodes_in_group("enemy"):
		if e != self and is_instance_valid(e) and e.is_boss and not e.dead:
			return
	if Game.map != null and "music_track" in Game.map:
		Music.play(Game.map.music_track, 2.0)

func _rescue() -> void:
	var pts: Array = Game.map.get_spawn_points() if Game.map != null and Game.map.has_method("get_spawn_points") else []
	var best := global_position + Vector3.UP * 5.0
	if not pts.is_empty() and player != null:
		pts.sort_custom(func(a, b): return a.distance_to(player.global_position) < b.distance_to(player.global_position))
		best = pts[mini(2, pts.size() - 1)]
	Mk.burst(get_tree().current_scene, global_position, Color(1, 0.5, 0.1), 30, 8.0, 0.12, 0.6, Vector3.UP, 120.0)
	hp -= max_hp * 0.1
	global_position = best + Vector3.UP * 0.5
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO
	Mk.burst(get_tree().current_scene, global_position + Vector3.UP, body_color.lightened(0.3), 30, 8.0, 0.12, 0.6, Vector3.UP, 180.0)
	bsnd("teleport", 0.0, "spawn", true)

# ------------------------------------------------------------------ helpers
## Boss sound with fallback (Sfx.has_sound-safe).
## Light flash seen by every peer.
func flash(pos: Vector3, color: Color, energy: float, rng: float, time: float) -> void:
	EnemyNet.event(self, "_net_flash", [pos, color, energy, rng, time])
	_net_flash(pos, color, energy, rng, time)

func _net_flash(pos: Vector3, color: Color, energy: float, rng: float, time: float) -> void:
	Mk.flash_light(get_tree().current_scene, pos, color, energy, rng, time)

func bsnd(name: String, vol := 0.0, fallback := "", mirror := false) -> void:
	if mirror:
		EnemyNet.event(self, "_net_bsnd", [name, vol, fallback])
	_net_bsnd(name, vol, fallback)

func _net_bsnd(name: String, vol: float, fallback: String) -> void:
	var pos := global_position + Vector3.UP * body_height * 0.6
	if Sfx.has_sound(name):
		Sfx.play_at(name, pos, vol, 0.05)
	elif fallback != "" and Sfx.has_sound(fallback):
		Sfx.play_at(fallback, pos, vol)

## Spawns a parryable enemy projectile.
func shoot(from: Vector3, vel: Vector3, damage: float, radius := 0.25, color := Color(1, 0.3, 0.3)) -> Node3D:
	return EnemyNet.projectile({"velocity": vel, "damage": dmg(damage), "radius": radius, "color": color,
		"position": from})

## Ground height under a point (or the point's own y).
func ground_y(at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.0, at + Vector3.DOWN * 40.0, Mk.LAYER_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else at.y

func has_los_to_player(from: Vector3) -> bool:
	if player == null:
		return false
	var q := PhysicsRayQueryParameters3D.create(from, player.camera.global_position, Mk.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func bounds() -> AABB:
	if Game.map != null and Game.map.has_method("get_bounds"):
		return Game.map.get_bounds()
	return AABB(Vector3(-28, 0, -28), Vector3(56, 20, 56))

## Flat red/orange ground ring telegraph that fills up over `time`, then frees itself.
func ground_marker(pos: Vector3, radius: float, time: float, color := Color(1.0, 0.15, 0.05)) -> Node3D:
	EnemyNet.event(self, "ground_marker", [pos, radius, time, color])
	var root := Node3D.new()
	root.position = pos + Vector3.UP * 0.06
	get_tree().current_scene.add_child(root)
	var ring_m := StandardMaterial3D.new()
	ring_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_m.albedo_color = Color(color.r, color.g, color.b, 0.85)
	ring_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 40
	tm.ring_segments = 4
	var ring := MeshInstance3D.new()
	ring.mesh = tm
	ring.material_override = ring_m
	ring.scale = Vector3(radius, 3.0, radius)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	var fill_m := ring_m.duplicate()
	fill_m.albedo_color = Color(color.r, color.g, color.b, 0.35)
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.02
	cm.radial_segments = 32
	disc.mesh = cm
	disc.material_override = fill_m
	disc.scale = Vector3(0.05, 1, 0.05)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)
	var tw := root.create_tween()
	tw.tween_property(disc, "scale", Vector3(radius, 1, radius), time)
	tw.tween_callback(root.queue_free)
	return root

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
