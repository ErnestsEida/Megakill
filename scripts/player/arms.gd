extends Node3D
## The player's arms. Child of the player camera, sibling of Weapons. Accessible as player.arms.
##   F  punch with the current arm
##        FEEDBACKER (blue): fast punch, PARRIES projectiles + glowing melee wind-ups (heals), punches coins,
##                           PROJECTILE BOOST = punch right after a shotgun blast -> huge boosted blast
##        KNUCKLEBLASTER (red): slow heavy punch + short blast wave: big damage, launches enemies up,
##                           breaks Shieldbearer guards, deletes enemy projectiles in the blast (no parry/heal)
##   G  switch arm
##   E  grappling hook (whiplash): light enemies are yanked to you, you are yanked to heavy enemies and walls
##
## API: current_arm (0 feedbacker, 1 knuckleblaster), arm_name(), switch_arm(i), punch_anim(t),
##      grapple_state ("idle" | "flying" | "pull_enemy" | "pull_player" | "retract"), grapple_cd, try_punch_now()

const VIEW_LAYER := 2
const VIEW_SCALE := 0.8
const ARM_NAMES := ["FEEDBACKER", "KNUCKLEBLASTER"]

# --- tuning (local to the arms; not in Tuning on purpose: the file is frozen)
const BOOST_WINDOW := 0.22          # seconds after a shotgun blast in which a punch boosts it
const BOOST_PELLETS := 14
const BOOST_PELLET_DAMAGE := 1.05   # vs 0.35 for a plain pellet -> ~3x
const BOOST_SPREAD := 4.0
const KNUCKLE_COOLDOWN := 0.8
const KNUCKLE_WINDUP := 0.12
const KNUCKLE_DAMAGE := 3.0
const KNUCKLE_RADIUS := 3.6
const KNUCKLE_REACH := 2.2
const GRAPPLE_RANGE := 40.0
const GRAPPLE_SPEED := 140.0        # hook travel speed
const GRAPPLE_COOLDOWN := 1.0
const PULL_ENEMY_SPEED := 38.0
const HEAVY_IDS := ["brute", "shieldbearer", "sentry", "summoner", "mortar", "phantom"]

var player: Player
var current_arm := 0
var grapple_state := "idle"
var grapple_cd := 0.0

var _punch_cd := 0.0
var _punch_active := 0.0
var _knuckle_cd := 0.0
var _knuckle_pending := -1.0      # >= 0: time until the knuckle impact
var _arm: Node3D                  # feedbacker
var _knuckle: Node3D              # knuckleblaster
var _arm_rest := Vector3(-0.36, -0.36, -0.46)
var _kb_rest := Vector3(-0.33, -0.31, -0.5)
var _arm_t := 1.0
var _switch_t := 1.0
var _knuckle_mat: StandardMaterial3D
var _kb_glow: StandardMaterial3D
var _kb_pistons: Array[Node3D] = []
var _last_shotgun_time := -10.0
var _last_shotgun_dir := Vector3.FORWARD

# grapple runtime
var _hook_target := Vector3.ZERO
var _hook_pos := Vector3.ZERO
var _hook_enemy: Node3D = null
var _hook_kind := ""              # "enemy_light" | "enemy_heavy" | "world" | "miss"
var _pull_time := 0.0
var _rope: MeshInstance3D
var _rope_mat: StandardMaterial3D
var _hook_mesh: MeshInstance3D
var _launcher: Node3D             # little hook launcher on the wrist (viewmodel)

func _ready() -> void:
	_build_arm()
	_build_knuckle()
	_set_layers(self)
	_knuckle.visible = false
	_build_rope()
	Events.player_fired.connect(_on_player_fired)

func _set_layers(n: Node) -> void:
	for c in n.get_children():
		if c is VisualInstance3D:
			c.layers = VIEW_LAYER
		_set_layers(c)

func arm_name() -> String:
	return ARM_NAMES[current_arm]

## Small arm flick (coin toss etc). t = 0 full punch, 0.3 = flick.
func punch_anim(t: float) -> void:
	_arm_t = t

func switch_arm(i := -1) -> void:
	var to := (1 - current_arm) if i < 0 else clampi(i, 0, 1)
	if to == current_arm:
		return
	current_arm = to
	_switch_t = 0.0
	_punch_active = 0.0
	_knuckle_pending = -1.0
	Sfx.play("arm_switch" if Sfx.has_sound("arm_switch") else "swap", -3.0)
	Events.hud_message.emit(ARM_NAMES[current_arm], 0.8)

func _on_player_fired(weapon_id: String, _variant: int) -> void:
	if weapon_id == "shotgun":
		_last_shotgun_time = Time.get_ticks_msec() * 0.001
		_last_shotgun_dir = player.aim_forward()

## Weapons may also expose last_fire_id / last_fire_time (seconds, ticks based). Either source works.
func _recent_shotgun() -> bool:
	var now := Time.get_ticks_msec() * 0.001
	if now - _last_shotgun_time <= BOOST_WINDOW:
		return true
	var w: Node = player.weapons
	if w != null and "last_fire_id" in w and "last_fire_time" in w:
		return str(w.last_fire_id) == "shotgun" and now - float(w.last_fire_time) <= BOOST_WINDOW
	return false

# ------------------------------------------------------------------ update
func _physics_process(delta: float) -> void:
	_punch_cd -= delta
	_knuckle_cd -= delta
	grapple_cd -= delta
	if player.dead or get_tree().paused:
		if grapple_state != "idle":
			_release_grapple()
		return
	if Input.is_action_just_pressed("switch_arm"):
		switch_arm()
	if Input.is_action_just_pressed("punch"):
		try_punch_now()
	if _punch_active > 0.0:
		if _try_punch():
			_punch_active = 0.0
		else:
			_punch_active -= delta
	if _knuckle_pending >= 0.0:
		_knuckle_pending -= delta
		if _knuckle_pending < 0.0:
			_knuckle_impact()
	if Input.is_action_just_pressed("grapple") and grapple_state == "idle" and grapple_cd <= 0.0:
		fire_grapple()
	_grapple_tick(delta)

## Punch with the current arm (input or tests).
func try_punch_now() -> void:
	if current_arm == 0:
		if _punch_cd > 0.0 or _switch_t < 0.5:
			return
		_punch_cd = Tuning.punch_cooldown
		_arm_t = 0.0
		Sfx.play("punch", -4.0)
		if _recent_shotgun():
			_projectile_boost()
			return
		_punch_active = Tuning.parry_window
	else:
		if _knuckle_cd > 0.0 or _switch_t < 0.5:
			return
		_knuckle_cd = KNUCKLE_COOLDOWN
		_arm_t = 0.0
		_knuckle_pending = KNUCKLE_WINDUP
		Sfx.play("brute_swing" if Sfx.has_sound("brute_swing") else "punch", -6.0, 0.05)

# ------------------------------------------------------------------ visuals
func _process(delta: float) -> void:
	delta = minf(delta, 0.05)
	var bob: Vector3 = player.weapons.view_bob if player.weapons else Vector3.ZERO
	var sway: Vector2 = player.weapons.view_sway if player.weapons else Vector2.ZERO
	_switch_t = minf(1.0, _switch_t + delta / 0.3)
	var lower := Vector3(0, -0.3, 0.1) * (1.0 - ease(_switch_t, 0.4))
	_arm.visible = current_arm == 0
	_knuckle.visible = current_arm == 1
	var dur := 0.22 if current_arm == 0 else 0.45
	_arm_t = minf(1.0, _arm_t + delta / dur)
	var punch_out := sin(_arm_t * PI)
	var motion := bob * 0.6 + Vector3(sway.x * 0.2, sway.y * 0.2, 0) + lower
	var base := (_arm_rest if current_arm == 0 else _kb_rest) + motion
	if current_arm == 0:
		_arm.position = base + Vector3(0.24, 0.16, -0.42) * punch_out
		_arm.rotation_degrees = Vector3(8.0 * punch_out, -12.0 * punch_out, 0)
		_knuckle_mat.emission_energy_multiplier = 0.8 + punch_out * 4.0
	else:
		# heavy: slight pull back during wind-up, then a slow big thrust
		var wind := clampf(_arm_t / 0.25, 0.0, 1.0) * (1.0 - clampf((_arm_t - 0.25) / 0.1, 0.0, 1.0))
		_knuckle.position = base + Vector3(0, -0.02, 0.1) * wind + Vector3(0.22, 0.14, -0.38) * punch_out
		_knuckle.rotation_degrees = Vector3(6.0 * punch_out - 8.0 * wind, -10.0 * punch_out, -6.0 * punch_out)
		_kb_glow.emission_energy_multiplier = 1.2 + punch_out * 6.0 + (2.0 if _knuckle_cd <= 0.0 else 0.0)
		for i in _kb_pistons.size():
			_kb_pistons[i].position.z = 0.1 - 0.05 * punch_out * (1.0 if i % 2 == 0 else 0.7)
	# hook launcher recoils while the hook is out
	_launcher.position.z = 0.06 + (0.03 if grapple_state != "idle" else 0.0)
	_update_rope()

func _build_arm() -> void:
	_arm = Node3D.new()
	_arm.position = _arm_rest
	_arm.scale = Vector3.ONE * VIEW_SCALE
	add_child(_arm)
	var plate := VM.metal(Color(0.35, 0.36, 0.4), 0.85, 0.35)
	var dk := VM.dark()
	var skin := VM.matte(Color(0.55, 0.22, 0.17), 0.7)
	_knuckle_mat = VM.glow(Color(0.3, 0.7, 1.0), 0.8)
	VM.cylz(_arm, 0.045, 0.3, skin, Vector3(0, 0, 0.14), 0.04, 12)              # forearm
	VM.cylz(_arm, 0.052, 0.18, plate, Vector3(0, 0, 0.08), 0.048, 12)           # bracer
	VM.ringz(_arm, 0.048, 0.058, dk, Vector3(0, 0, 0.0))
	VM.ringz(_arm, 0.048, 0.058, dk, Vector3(0, 0, 0.16))
	VM.box(_arm, Vector3(0.012, 0.008, 0.12), _knuckle_mat, Vector3(0.03, 0.05, 0.08))   # bracer light strip
	# fist
	VM.box(_arm, Vector3(0.1, 0.085, 0.09), plate, Vector3(0, 0, -0.06))
	for i in 4:
		VM.box(_arm, Vector3(0.022, 0.03, 0.035), dk, Vector3(-0.036 + i * 0.024, 0.015, -0.11))   # knuckles
	VM.box(_arm, Vector3(0.096, 0.01, 0.01), _knuckle_mat, Vector3(0, 0.035, -0.112))            # knuckle glow
	VM.box(_arm, Vector3(0.03, 0.035, 0.06), plate, Vector3(0.055, -0.01, -0.06), Vector3(0, -20, 0))  # thumb
	VM.box(_arm, Vector3(0.09, 0.03, 0.06), dk, Vector3(0, -0.04, -0.07))                         # curled fingers
	# wrist-mounted hook launcher (shared look on both arms: lives on the camera, not on the arm)
	_launcher = Node3D.new()
	_launcher.position = Vector3(-0.3, -0.33, 0.06)
	_launcher.scale = Vector3.ONE * VIEW_SCALE
	add_child(_launcher)
	var steel := VM.steel()
	VM.cylz(_launcher, 0.022, 0.16, dk, Vector3(0, 0, -0.38), 0.018, 10)
	VM.box(_launcher, Vector3(0.05, 0.035, 0.06), steel, Vector3(0, -0.015, -0.32))
	VM.prism(_launcher, Vector3(0.05, 0.03, 0.04), VM.brass(), Vector3(0, 0, -0.47), Vector3(-90, 0, 0))

func _build_knuckle() -> void:
	_knuckle = Node3D.new()
	_knuckle.position = _arm_rest
	_knuckle.scale = Vector3.ONE * VIEW_SCALE
	add_child(_knuckle)
	var red := VM.paint(Color(0.55, 0.09, 0.06))
	var dk := VM.dark()
	var steel := VM.steel()
	var brass := VM.brass()
	_kb_glow = VM.glow(Color(1.0, 0.35, 0.1), 1.2)
	# big armoured forearm
	VM.cylz(_knuckle, 0.068, 0.32, red, Vector3(0, 0, 0.13), 0.06, 14)
	VM.ringz(_knuckle, 0.066, 0.078, dk, Vector3(0, 0, -0.01))
	VM.ringz(_knuckle, 0.066, 0.078, dk, Vector3(0, 0, 0.12))
	VM.ringz(_knuckle, 0.066, 0.078, dk, Vector3(0, 0, 0.25))
	VM.box(_knuckle, Vector3(0.05, 0.03, 0.26), dk, Vector3(0, 0.07, 0.12))               # spine plate
	VM.box(_knuckle, Vector3(0.016, 0.01, 0.22), _kb_glow, Vector3(0, 0.088, 0.12))       # glowing vent
	# pistons on both sides
	for side in [-1, 1]:
		var piston := Node3D.new()
		piston.position = Vector3(side * 0.075, 0.0, 0.1)
		_knuckle.add_child(piston)
		VM.cylz(piston, 0.014, 0.2, steel, Vector3(0, 0, 0.0))
		VM.cylz(piston, 0.02, 0.08, brass, Vector3(0, 0, 0.09))
		_kb_pistons.append(piston)
	# huge fist with spiked knuckle duster
	VM.box(_knuckle, Vector3(0.15, 0.12, 0.12), red, Vector3(0, 0, -0.08))
	VM.box(_knuckle, Vector3(0.16, 0.05, 0.05), dk, Vector3(0, 0.02, -0.15))
	for i in 4:
		VM.prism(_knuckle, Vector3(0.026, 0.04, 0.03), steel, Vector3(-0.054 + i * 0.036, 0.02, -0.19), Vector3(-90, 0, 0))
	VM.box(_knuckle, Vector3(0.14, 0.014, 0.012), _kb_glow, Vector3(0, -0.012, -0.176))
	VM.box(_knuckle, Vector3(0.045, 0.05, 0.08), red, Vector3(0.085, -0.02, -0.08), Vector3(0, -18, 0))  # thumb
	VM.cyly(_knuckle, 0.03, 0.03, dk, Vector3(0, 0.07, -0.06), 10)                           # exhaust
	VM.sphere(_knuckle, 0.018, _kb_glow, Vector3(0, 0.09, -0.06))

func _build_rope() -> void:
	_rope_mat = StandardMaterial3D.new()
	_rope_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rope_mat.albedo_color = Color(0.62, 0.55, 0.45)
	_rope_mat.emission_enabled = true
	_rope_mat.emission = Color(1.0, 0.6, 0.25)
	_rope_mat.emission_energy_multiplier = 0.3
	_rope = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.008
	cm.bottom_radius = 0.008
	cm.height = 1.0
	cm.radial_segments = 6
	cm.rings = 1
	_rope.mesh = cm
	_rope.material_override = _rope_mat
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rope.top_level = true
	_rope.visible = false
	add_child(_rope)
	_hook_mesh = MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.18, 0.26, 0.12)
	_hook_mesh.mesh = pm
	_hook_mesh.material_override = VM.brass()
	_hook_mesh.top_level = true
	_hook_mesh.visible = false
	add_child(_hook_mesh)

## World-space point the rope starts from (left wrist, a bit below the view).
func _rope_origin() -> Vector3:
	var b := player.camera.global_basis
	return player.camera.global_position + b.x * -0.3 + b.y * -0.32 + b.z * -0.36

func _update_rope() -> void:
	var on := grapple_state != "idle"
	_rope.visible = on
	_hook_mesh.visible = on
	if not on:
		return
	var a := _rope_origin()
	var b := _hook_pos
	var len := a.distance_to(b)
	if len < 0.05:
		_rope.visible = false
		return
	_rope.global_position = (a + b) * 0.5
	var dir := (b - a) / len
	var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
	_rope.global_basis = Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, PI * 0.5)
	_rope.scale = Vector3(1, len, 1)
	_hook_mesh.global_position = b
	_hook_mesh.global_basis = Basis.looking_at(dir, up) * Basis(Vector3.RIGHT, -PI * 0.5)

# ------------------------------------------------------------------ grapple
func _is_heavy(e: Node) -> bool:
	if e.get("is_boss"):
		return true
	var sm: float = e.get("size_mult") if e.get("size_mult") != null else 1.0
	if sm >= 1.4:
		return true
	if sm <= 0.7:
		return false
	return str(e.get("enemy_id")) in HEAVY_IDS

## Fires the hook along the aim. Returns the kind of target found.
func fire_grapple() -> String:
	grapple_cd = GRAPPLE_COOLDOWN
	var eye := player.camera.global_position
	var fwd := player.aim_forward()
	var q := PhysicsRayQueryParameters3D.create(eye, eye + fwd * GRAPPLE_RANGE, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	var res := player.get_world_3d().direct_space_state.intersect_ray(q)
	var enemy: Node3D = null
	var point := eye + fwd * GRAPPLE_RANGE
	if not res.is_empty():
		point = res["position"]
		var col: Object = res["collider"]
		if col.has_meta("enemy"):
			enemy = col.get_meta("enemy")
	if enemy == null:
		# generous aim assist: closest enemy near the aim line
		var best_d := 1.6
		var max_t := eye.distance_to(point) + 0.5
		for e in get_tree().get_nodes_in_group("enemy"):
			if not is_instance_valid(e) or e.dead:
				continue
			var c: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
			var t := (c - eye).dot(fwd)
			if t <= 0.5 or t > max_t:
				continue
			var off := (eye + fwd * t).distance_to(c)
			if off < best_d + e.hit_radius:
				best_d = off
				enemy = e
				point = c
	_hook_pos = _rope_origin()
	_hook_enemy = enemy
	if enemy != null:
		_hook_kind = "enemy_heavy" if _is_heavy(enemy) else "enemy_light"
	elif not res.is_empty():
		_hook_kind = "world"
	else:
		_hook_kind = "miss"
	_hook_target = point
	grapple_state = "flying"
	Sfx.play("grapple_fire" if Sfx.has_sound("grapple_fire") else "core_throw", -2.0)
	punch_anim(0.35)
	return _hook_kind

func _grapple_tick(delta: float) -> void:
	match grapple_state:
		"idle":
			return
		"flying":
			if _hook_enemy != null:
				if not is_instance_valid(_hook_enemy) or _hook_enemy.dead:
					_hook_enemy = null
					_hook_kind = "miss"
				else:
					_hook_target = _hook_enemy.global_position + Vector3.UP * _hook_enemy.body_height * 0.5
			var to := _hook_target - _hook_pos
			var step := GRAPPLE_SPEED * delta
			if to.length() <= step:
				_hook_pos = _hook_target
				_attach()
			else:
				_hook_pos += to.normalized() * step
		"pull_enemy":
			_pull_time += delta
			if _hook_enemy == null or not is_instance_valid(_hook_enemy) or _hook_enemy.dead:
				_release_grapple()
				return
			var e := _hook_enemy
			var dest := player.global_position + Vector3(player.aim_forward().x, 0, player.aim_forward().z).normalized() * 2.4
			dest.y = player.global_position.y + (1.2 if e.flying else 0.3)
			var to2: Vector3 = dest - e.global_position
			var stp := PULL_ENEMY_SPEED * delta
			if to2.length() <= stp or _pull_time > 1.2:
				e.global_position = e.global_position + to2.limit_length(stp)
				e.velocity = Vector3.ZERO
				e._set_state("stagger")
				_release_grapple()
				return
			e.global_position += to2.normalized() * stp
			e.velocity = Vector3.ZERO
			if e.state != "stagger":
				e._set_state("stagger")
			e.state_time = 0.0
			_hook_pos = e.global_position + Vector3.UP * e.body_height * 0.5
		"pull_player":
			if _hook_enemy != null and is_instance_valid(_hook_enemy) and not _hook_enemy.dead:
				_hook_pos = _hook_enemy.global_position + Vector3.UP * _hook_enemy.body_height * 0.5
			if not player.grapple_active:
				_release_grapple()
		"retract":
			var to3 := _rope_origin() - _hook_pos
			var stp3 := GRAPPLE_SPEED * 1.3 * delta
			if to3.length() <= stp3:
				_release_grapple()
			else:
				_hook_pos += to3.normalized() * stp3

func _attach() -> void:
	match _hook_kind:
		"enemy_light":
			grapple_state = "pull_enemy"
			_pull_time = 0.0
			if Net.is_puppet(_hook_enemy):
				_net_pull_puppet(_hook_enemy)
			Sfx.play("grapple_hit" if Sfx.has_sound("grapple_hit") else "hit", -2.0)
			Sfx.play("grapple_pull" if Sfx.has_sound("grapple_pull") else "dash", -6.0)
			Events.style_event.emit("HOOKED", 40.0)
		"enemy_heavy":
			grapple_state = "pull_player"
			player.start_grapple_pull(_hook_target, _hook_enemy)
			Sfx.play("grapple_hit" if Sfx.has_sound("grapple_hit") else "hit", -2.0)
			Sfx.play("grapple_pull" if Sfx.has_sound("grapple_pull") else "dash", -4.0)
		"world":
			grapple_state = "pull_player"
			player.start_grapple_pull(_hook_target, null)
			WeaponNet.burst(_hook_target, Color(1.0, 0.8, 0.5), 6, 4.0, 0.04, 0.25)
			Sfx.play("grapple_hit" if Sfx.has_sound("grapple_hit") else "land", -4.0)
			Sfx.play("grapple_pull" if Sfx.has_sound("grapple_pull") else "dash", -4.0)
		_:
			grapple_state = "retract"
			Sfx.play("grapple_miss" if Sfx.has_sound("grapple_miss") else "swap", -6.0)

## Co-op: a client can't move a puppet enemy itself; ask the host with one knockback impulse whose
## (decaying) travel lands the enemy just in front of us, plus a stagger.
func _net_pull_puppet(e: Node) -> void:
	var dest := player.global_position + Vector3(player.aim_forward().x, 0, player.aim_forward().z).normalized() * 2.4
	var to: Vector3 = dest - e.global_position
	var decay := 30.0 if e.flying else 25.0
	var v := sqrt(2.0 * decay * maxf(to.length(), 0.1)) / maxf(e.knock_scale(), 0.05)
	var dir := to.normalized()
	if not e.flying:
		dir = Vector3(dir.x, 0.0, dir.z).normalized()
		v *= 1.0 if absf(to.y) < 1.0 else 1.1
	e.knockback(dir * minf(v, 60.0) + (Vector3.UP * 3.0 if not e.flying else Vector3.ZERO))
	Net.request_call(e, "_set_state", ["stagger"])
	_release_grapple()

func _release_grapple() -> void:
	if player.grapple_active:
		player.stop_grapple_pull()
	grapple_state = "idle"
	_hook_enemy = null

# ------------------------------------------------------------------ feedbacker punch / parry
func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD | Mk.LAYER_HITBOX)
	q.collide_with_areas = true
	return player.get_world_3d().direct_space_state.intersect_ray(q)

## Returns true if the punch connected with something.
func _try_punch() -> bool:
	var eye := player.camera.global_position
	var fwd := player.aim_forward()
	# 1) projectiles -> parry
	for p in get_tree().get_nodes_in_group("enemy_projectile"):
		if not is_instance_valid(p):
			continue
		var to_p: Vector3 = p.global_position - eye
		if to_p.length() < Tuning.punch_range + 0.8 and fwd.dot(to_p.normalized()) > 0.25:
			var aim_point := _aim_point(eye, fwd)
			p.reflect((aim_point - p.global_position).normalized())
			_on_parry("projectile")
			return true
	# 2) coins -> punched coin flies forward and ricochets
	for c in get_tree().get_nodes_in_group("coin"):
		if not is_instance_valid(c) or c.used:
			continue
		var to_c: Vector3 = c.global_position - eye
		if to_c.length() < Tuning.punch_range + 1.0 and fwd.dot(to_c.normalized()) > 0.3:
			_punch_coin(c, fwd)
			return true
	# 3) enemies -> melee parry or plain punch
	var best: Node = null
	var best_d := INF
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead:
			continue
		var c: Vector3 = e.global_position + Vector3.UP * minf(1.0, e.body_height * 0.5)
		var to_e := c - eye
		var d: float = to_e.length() - (e.body_radius - 0.45)
		if d < Tuning.punch_range + 0.6 and fwd.dot(to_e.normalized()) > 0.45 and d < best_d:
			best = e
			best_d = d
	if best != null:
		if best.is_parryable():
			best.parried(fwd)
			_on_parry("melee")
		else:
			best.knockback(fwd * 10.0 + Vector3.UP * 3.0)
			best.take_damage({"amount": Tuning.punch_damage, "point": best.global_position + Vector3.UP,
				"dir": fwd, "source": "punch", "stagger": true, "airborne": player.is_airborne()})
			player.add_trauma(0.15)
			Sfx.play("hit", 0.0)
		Events.player_punched.emit("feedbacker", true)
		return true
	return false

func _punch_coin(c: Node, fwd: Vector3) -> void:
	Sfx.play("coin_punch" if Sfx.has_sound("coin_punch") else "coin_hit", 0.0)
	player.add_trauma(0.15)
	if c.has_method("punch"):
		c.punch(fwd)
	else:
		# fallback: an instant ricochet with punch power (1.5x a revolver shot)
		c.hit(Tuning.revolver_damage * 1.5)
	Events.style_event.emit("COIN PUNCH", 80.0)
	Events.player_punched.emit("feedbacker", true)

func _aim_point(eye: Vector3, fwd: Vector3) -> Vector3:
	var res := _ray(eye, eye + fwd * 200.0)
	return res["position"] if not res.is_empty() else eye + fwd * 200.0

func _on_parry(kind: String) -> void:
	player.heal(Tuning.parry_heal)
	player.add_trauma(0.5)
	player.kick_camera(4.0)
	Game.hitstop(Tuning.hitstop_parry)
	Sfx.play("parry", 2.0, 0.0)
	WeaponNet.flash(player.camera.global_position + player.aim_forward() * 1.5, Color(1, 1, 0.6), 6.0, 6.0, 0.15)
	Events.parried.emit(kind)
	Events.player_punched.emit("feedbacker", true)

# ------------------------------------------------------------------ projectile boost
## Punching your own shotgun blast right after firing: a tight, much stronger second blast.
func _projectile_boost() -> void:
	_last_shotgun_time = -10.0
	var eye := player.camera.global_position
	var fwd := player.aim_forward()
	var cam_basis := player.camera.global_basis
	var per_enemy := {}
	var scene := get_tree().current_scene
	for i in BOOST_PELLETS:
		var a := deg_to_rad(BOOST_SPREAD) * sqrt(randf())
		var ang := randf() * TAU
		var dir := (fwd + cam_basis.x * tan(a) * cos(ang) + cam_basis.y * tan(a) * sin(ang)).normalized()
		var res := _ray(eye, eye + dir * 120.0)
		var end := eye + dir * 120.0
		if not res.is_empty():
			end = res["position"]
			var col: Object = res["collider"]
			if col.has_meta("enemy"):
				var e: Node = col.get_meta("enemy")
				if is_instance_valid(e) and not e.dead:
					if not per_enemy.has(e):
						per_enemy[e] = [0.0, end, dir]
					per_enemy[e][0] += BOOST_PELLET_DAMAGE
		if i % 2 == 0:
			WeaponNet.tracer(eye + fwd * 0.6 + cam_basis.y * -0.15, end, Color(1.0, 0.95, 0.5), 0.05, 0.12)
	for e in per_enemy:
		if not is_instance_valid(e) or e.dead:
			continue
		var total: float = per_enemy[e][0]
		var d: Vector3 = per_enemy[e][2]
		e.knockback(d * (10.0 + total * 4.0) + Vector3.UP * 4.0)
		e.take_damage({"amount": total, "point": per_enemy[e][1], "dir": d, "source": "shotgun",
			"stagger": true, "boost": true, "airborne": player.is_airborne()})
	WeaponNet.flash(eye + fwd * 1.2, Color(1.0, 0.9, 0.4), 8.0, 8.0, 0.12)
	Sfx.play("boost_punch" if Sfx.has_sound("boost_punch") else "shotgun", 2.0, 0.02)
	player.add_trauma(0.45)
	player.kick_camera(3.0)
	Game.hitstop(0.05)
	Events.style_event.emit("PROJECTILE BOOST", 150.0)
	Events.player_punched.emit("feedbacker", true)

# ------------------------------------------------------------------ knuckleblaster
func _knuckle_impact() -> void:
	var eye := player.camera.global_position
	var fwd := player.aim_forward()
	var center := eye + fwd * KNUCKLE_REACH
	# stop at walls
	var wall := _ray(eye, center)
	if not wall.is_empty() and not (wall["collider"] as Object).has_meta("enemy"):
		center = wall["position"] - fwd * 0.3
	var scene := get_tree().current_scene
	var hit_any := false
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead:
			continue
		var c: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
		var d: float = c.distance_to(center) - e.hit_radius
		if d > KNUCKLE_RADIUS:
			continue
		hit_any = true
		var falloff := 1.0 - clampf(d / KNUCKLE_RADIUS, 0.0, 1.0) * 0.5
		# guard break (Shieldbearer and anything else exposing a guard timer)
		if "_shield_down" in e:
			if Net.is_puppet(e):
				Net.request_call(e, "set", ["_shield_down", 2.5])
			else:
				e._shield_down = maxf(e._shield_down, 2.5)
		var flat := Vector3(fwd.x, 0, fwd.z).normalized()
		e.knockback(flat * 9.0 * falloff + Vector3.UP * 14.0 * falloff)
		e.take_damage({"amount": KNUCKLE_DAMAGE * falloff, "point": c, "dir": fwd, "source": "knuckle",
			"stagger": true, "airborne": player.is_airborne()})
	# the blast wave also erases enemy projectiles (no reflect, no heal)
	for p in get_tree().get_nodes_in_group("enemy_projectile"):
		if is_instance_valid(p) and p.global_position.distance_to(center) < KNUCKLE_RADIUS + 0.5:
			WeaponNet.burst(p.global_position, Color(1.0, 0.5, 0.2), 8, 5.0, 0.05, 0.25)
			if Net.is_puppet(p) and p.has_method("net_erase"):
				Net.request_call(p, "net_erase")
			p.queue_free()
	_blast_fx(center)
	player.add_impulse(-fwd * 6.0 + Vector3.UP * (2.0 if not player.is_on_floor() else 0.0))
	player.add_trauma(0.5 if hit_any else 0.3)
	player.kick_camera(3.5)
	if hit_any:
		Game.hitstop(0.06)
	Sfx.play("knuckle_blast" if Sfx.has_sound("knuckle_blast") else "explosion", -2.0 if hit_any else -6.0, 0.05)
	Events.player_punched.emit("knuckleblaster", hit_any)

func _blast_fx(pos: Vector3) -> void:
	var scene := get_tree().current_scene
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1.0, 0.45, 0.15, 0.6)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.4, 0.1)
	m.emission_energy_multiplier = 3.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.85
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 6
	ring.mesh = tm
	ring.material_override = m
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(ring)
	ring.global_position = pos
	ring.global_basis = Basis.looking_at(player.aim_forward(), Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
	ring.scale = Vector3.ONE * 0.3
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector3.ONE * KNUCKLE_RADIUS, 0.18).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.3)
	tw.tween_callback(ring.queue_free)
	WeaponNet.burst(pos, Color(1.0, 0.55, 0.2), 22, 9.0, 0.08, 0.4, player.aim_forward(), 70.0, -5.0)
	WeaponNet.flash(pos, Color(1.0, 0.5, 0.2), 6.0, 7.0, 0.15)
