class_name Player
extends CharacterBody3D
## First-person movement motor: walk, jump, dash, slide, slide-jump, slam, slam-bounce, wall-jump.
## Origin is at the feet.

enum State { NORMAL, DASH, SLIDE, SLAM }

const STAND_HEIGHT := 1.8
const SLIDE_HEIGHT := 0.8
const RADIUS := 0.4
const EYE_STAND := 1.6
const EYE_SLIDE := 0.55

var state: State = State.NORMAL
var hp := 100.0
var hard_damage := 0.0
var stamina := 3.0
var dead := false

var yaw_pivot: Node3D
var pitch_pivot: Node3D
var camera: Camera3D
var weapons: Node3D
var arms: Node3D

var _capsule: CapsuleShape3D
var _col: CollisionShape3D
var _wall_probe := SphereShape3D.new()
var _stand_probe := CapsuleShape3D.new()

var _pitch := 0.0
var _dash_timer := 0.0
var _dash_dir := Vector3.FORWARD
var _slide_dir := Vector3.FORWARD
var _slam_time := 0.0
var _slam_dmg_cd := 0.0
var _slam_start_y := 0.0
var _slam_height := 0.0
var _slide_speed_cur := 20.0
var _slam_bounce_timer := 0.0
var _slam_bounce_power := 0.0
var _coyote := 0.0
var _jump_buffer := 0.0
var _wall_jumps_left := 3
var _hard_timer := 0.0
var _eye := EYE_STAND
var _tilt := 0.0
var _fov_kick := 0.0
var _trauma := 0.0
var _prev_air_vy := 0.0
var _was_on_floor := true
var _invuln := 0.0
var _cam_kick := 0.0

# --- grapple pull (driven by arms.gd): while active, the player flies toward grapple_point
var grapple_active := false
var grapple_point := Vector3.ZERO
var grapple_node: Node3D = null      # follow a moving target (heavy enemy) if set
var _grapple_time := 0.0
var _grapple_speed := 0.0
const GRAPPLE_MAX_SPEED := 52.0
const GRAPPLE_ACCEL := 160.0
const GRAPPLE_MAX_TIME := 1.4
const GRAPPLE_ARRIVE := 2.4

func _ready() -> void:
	Game.player = self
	add_to_group("player")
	collision_layer = Mk.LAYER_PLAYER
	collision_mask = Mk.LAYER_WORLD
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.35
	floor_constant_speed = true
	safe_margin = 0.02

	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_capsule.height = STAND_HEIGHT
	_col = CollisionShape3D.new()
	_col.shape = _capsule
	_col.position.y = STAND_HEIGHT * 0.5
	add_child(_col)

	_wall_probe.radius = RADIUS + 0.4
	_stand_probe.radius = RADIUS - 0.02
	_stand_probe.height = STAND_HEIGHT - 0.05

	yaw_pivot = Node3D.new()
	yaw_pivot.name = "Yaw"
	yaw_pivot.position.y = EYE_STAND
	add_child(yaw_pivot)
	pitch_pivot = Node3D.new()
	pitch_pivot.name = "Pitch"
	yaw_pivot.add_child(pitch_pivot)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.03
	camera.far = 500.0
	camera.keep_aspect = Camera3D.KEEP_WIDTH   # FOV is horizontal, like most PC shooters
	camera.fov = Tuning.fov
	camera.current = true
	pitch_pivot.add_child(camera)

	weapons = preload("res://scripts/player/weapons.gd").new()
	weapons.name = "Weapons"
	weapons.player = self
	camera.add_child(weapons)

	arms = preload("res://scripts/player/arms.gd").new()
	arms.name = "Arms"
	arms.player = self
	camera.add_child(arms)

	hp = Tuning.max_hp
	stamina = Tuning.stamina_max

# ------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not dead:
		var rel: Vector2 = event.screen_relative
		yaw_pivot.rotate_y(deg_to_rad(-rel.x * Tuning.mouse_sens))
		_pitch = clampf(_pitch - rel.y * Tuning.mouse_sens, -89.0, 89.0)
		pitch_pivot.rotation_degrees.x = _pitch

## Aim helper (tests / respawn): point the view at a world position.
func look_at_point(target: Vector3) -> void:
	var eye := camera.global_position
	var d := target - eye
	yaw_pivot.global_rotation.y = atan2(-d.x, -d.z)
	_pitch = rad_to_deg(atan2(d.y, Vector2(d.x, d.z).length()))
	pitch_pivot.rotation_degrees.x = _pitch

func set_view_yaw(yaw_rad: float) -> void:
	yaw_pivot.rotation.y = yaw_rad
	_pitch = 0.0
	pitch_pivot.rotation_degrees.x = 0.0

func aim_forward() -> Vector3:
	return -camera.global_basis.z

func _wish_dir() -> Vector3:
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if dead:
		return Vector3.ZERO
	var basis_yaw := Basis(Vector3.UP, yaw_pivot.global_rotation.y)
	var d := basis_yaw * Vector3(iv.x, 0.0, iv.y)
	return d.normalized() if d.length() > 0.01 else Vector3.ZERO

func _flat_forward() -> Vector3:
	return Basis(Vector3.UP, yaw_pivot.global_rotation.y) * Vector3.FORWARD

# ------------------------------------------------------------------ physics
func _physics_process(delta: float) -> void:
	if dead:
		velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
		velocity.y -= Tuning.gravity * delta
		move_and_slide()
		return

	var on_floor := is_on_floor()
	if on_floor:
		_coyote = Tuning.coyote_time
		_wall_jumps_left = Tuning.wall_jumps
	else:
		_coyote -= delta
	if Input.is_action_just_pressed("jump"):
		_jump_buffer = Tuning.jump_buffer
	else:
		_jump_buffer -= delta
	_slam_bounce_timer -= delta
	_slam_dmg_cd -= delta
	_invuln -= delta
	if state != State.DASH:
		stamina = minf(Tuning.stamina_max, stamina + Tuning.stamina_regen * delta)

	var wish := _wish_dir()

	# --- state entry
	if Input.is_action_just_pressed("dash") and stamina >= 1.0:
		_start_dash(wish)
	elif Input.is_action_just_pressed("slide") and state == State.DASH and on_floor:
		# dash-slide: keep (most of) the dash speed in the slide
		state = State.NORMAL
		velocity = _dash_dir * Tuning.dash_jump_speed
		_start_slide(_dash_dir)
	elif Input.is_action_just_pressed("slide") and state != State.DASH:
		if on_floor:
			_start_slide(wish)
		elif state != State.SLAM:
			_start_slam()

	if grapple_active:
		_process_grapple(delta)
	else:
		_match_state(delta, wish, on_floor)

	if not on_floor:
		_prev_air_vy = velocity.y
	move_and_slide()

	var now_floor := is_on_floor()
	if now_floor and not _was_on_floor:
		_on_landed()
	_was_on_floor = now_floor
	_post_physics(delta)

func _match_state(delta: float, wish: Vector3, on_floor: bool) -> void:
	match state:
		State.DASH:
			_process_dash(delta, on_floor)
		State.SLIDE:
			_process_slide(delta, wish, on_floor)
		State.SLAM:
			_process_slam(delta)
		State.NORMAL:
			_process_normal(delta, wish, on_floor)

# ------------------------------------------------------------------ grapple (whiplash) pull
## Start flying toward `point` (or a moving `node`). Momentum is kept when the pull ends.
func start_grapple_pull(point: Vector3, node: Node3D = null) -> void:
	if state == State.SLIDE:
		_set_slide_collider(false)
	state = State.NORMAL
	grapple_active = true
	grapple_point = point
	grapple_node = node
	_grapple_time = 0.0
	_grapple_speed = maxf(velocity.length() * 0.6, 14.0)
	_coyote = 0.0
	_fov_kick = maxf(_fov_kick, 8.0)

func stop_grapple_pull() -> void:
	grapple_active = false
	grapple_node = null

func _process_grapple(delta: float) -> void:
	_grapple_time += delta
	if grapple_node != null:
		if is_instance_valid(grapple_node) and not grapple_node.get("dead"):
			var h: float = grapple_node.get("body_height") if grapple_node.get("body_height") != null else 1.0
			grapple_point = grapple_node.global_position + Vector3.UP * h * 0.5
		else:
			stop_grapple_pull()
			return
	var center := global_position + Vector3.UP * 0.9
	var to := grapple_point - center
	var d := to.length()
	# jump releases with an upward kick (keeps momentum); arrival / timeout releases too
	if Input.is_action_just_pressed("jump"):
		stop_grapple_pull()
		velocity.y = maxf(velocity.y, 0.0) + Tuning.jump_velocity * 0.9
		Sfx.play("jump", -4.0)
		return
	if d < GRAPPLE_ARRIVE or _grapple_time > GRAPPLE_MAX_TIME:
		var was_enemy := grapple_node != null
		stop_grapple_pull()
		# arriving at an enemy: stop dead-ish in front of it so you can punish; at walls keep some speed
		if not was_enemy:
			velocity *= 0.55
		else:
			velocity = velocity.normalized() * minf(velocity.length(), 12.0) + Vector3.UP * 3.0
		return
	_grapple_speed = minf(GRAPPLE_MAX_SPEED, _grapple_speed + GRAPPLE_ACCEL * delta)
	velocity = to / d * _grapple_speed
	_fov_kick = maxf(_fov_kick, 4.0 + _grapple_speed * 0.12)

## Style multiplier from movement: fast and airborne kills pay more (0.3.0 speed style).
## 1.0 at walking speed, up to ~1.65 when very fast + airborne.
func speed_style_bonus() -> float:
	var over := clampf((horizontal_speed() - Tuning.walk_speed) / 30.0, 0.0, 1.0)
	return 1.0 + over * 0.5 + (0.15 if is_airborne() else 0.0)

## Short upward camera kick (parry, knuckle blast).
func kick_camera(deg: float) -> void:
	_cam_kick = minf(_cam_kick + deg, 12.0)

func _post_physics(delta: float) -> void:
	# safety: fell out of the world
	if global_position.y < -40.0:
		take_damage(9999.0, Vector3.ZERO, "void")

	_update_health(delta)

func _process_normal(delta: float, wish: Vector3, on_floor: bool) -> void:
	var h := Vector3(velocity.x, 0.0, velocity.z)
	if on_floor and not (_jump_buffer > 0.0 and h.length() > Tuning.walk_speed):
		h = h.move_toward(wish * Tuning.walk_speed, Tuning.ground_accel * delta)
	elif not on_floor:
		# Air: steer freely up to air_max_speed, never kill existing momentum.
		var cap := maxf(h.length(), Tuning.air_max_speed)
		h += wish * Tuning.air_accel * delta
		if h.length() > cap:
			h = h.normalized() * cap
	velocity.x = h.x
	velocity.z = h.z

	velocity.y = maxf(velocity.y - Tuning.gravity * delta, -Tuning.max_fall_speed)

	var wall_n := Vector3.ZERO
	if not on_floor:
		wall_n = wall_normal()
		# wall slide: pressing into a wall slows the fall
		if wall_n != Vector3.ZERO and velocity.y < -Tuning.wall_slide_speed and wish.dot(-wall_n) > 0.3:
			velocity.y = -Tuning.wall_slide_speed

	if _jump_buffer > 0.0:
		if _slam_bounce_timer > 0.0:
			_jump_buffer = 0.0
			_slam_bounce_timer = 0.0
			velocity.y = _slam_bounce_power
			Sfx.play("jump", 2.0)
			add_trauma(0.15)
		elif on_floor or _coyote > 0.0:
			_do_jump()
		elif wall_n != Vector3.ZERO and _wall_jumps_left > 0:
			_wall_jump(wall_n)

func _do_jump() -> void:
	_jump_buffer = 0.0
	_coyote = 0.0
	velocity.y = Tuning.jump_velocity
	Sfx.play("jump", -4.0)

func _wall_jump(n: Vector3) -> void:
	_jump_buffer = 0.0
	_wall_jumps_left -= 1
	var h := Vector3(velocity.x, 0.0, velocity.z)
	var tangential := h - n * h.dot(n)
	h = tangential * 0.8 + n * Tuning.wall_jump_push
	velocity = Vector3(h.x, Tuning.wall_jump_up, h.z)
	Sfx.play("jump", -2.0, 0.15)
	Events.style_event.emit("WALLJUMP", 0.0)

# --- dash
func _start_dash(wish: Vector3) -> void:
	stop_grapple_pull()
	if state == State.SLIDE:
		_set_slide_collider(false)
	stamina -= 1.0
	state = State.DASH
	_dash_timer = Tuning.dash_time
	_dash_dir = wish if wish != Vector3.ZERO else _flat_forward()
	_invuln = Tuning.dash_time + 0.05
	_fov_kick = 14.0
	Sfx.play("dash", -2.0)

func _process_dash(delta: float, on_floor: bool) -> void:
	_dash_timer -= delta
	var spd := Tuning.dash_distance / maxf(Tuning.dash_time, 0.01)
	velocity = _dash_dir * spd
	if _jump_buffer > 0.0:
		if on_floor or _coyote > 0.0:
			# dash-jump: costs an extra pip if available, carries huge momentum
			_jump_buffer = 0.0
			state = State.NORMAL
			var carry := Tuning.dash_jump_speed if stamina >= 1.0 else Tuning.walk_speed * 1.3
			if stamina >= 1.0:
				stamina -= 1.0
			velocity = _dash_dir * carry
			velocity.y = Tuning.jump_velocity
			Sfx.play("jump", -2.0)
			return
		var wn := wall_normal()
		if wn != Vector3.ZERO and _wall_jumps_left > 0:
			state = State.NORMAL
			_wall_jump(wn)
			return
	if _dash_timer <= 0.0:
		state = State.NORMAL
		velocity = _dash_dir * maxf(Tuning.walk_speed, Tuning.air_max_speed)

# --- slide
func _start_slide(wish: Vector3) -> void:
	state = State.SLIDE
	var h := Vector3(velocity.x, 0.0, velocity.z)
	if wish != Vector3.ZERO:
		_slide_dir = wish
	elif h.length() > 1.0:
		_slide_dir = h.normalized()
	else:
		_slide_dir = _flat_forward()
	# momentum: entering a slide faster than slide speed keeps that speed (bleeds off slowly)
	_slide_speed_cur = clampf(h.dot(_slide_dir), Tuning.slide_speed, Tuning.max_momentum)
	_set_slide_collider(true)
	_fov_kick = maxf(_fov_kick, 6.0)
	Sfx.play("dash", -10.0, 0.2)

func _process_slide(delta: float, wish: Vector3, on_floor: bool) -> void:
	if not Input.is_action_pressed("slide") and _can_stand():
		_end_slide()
		_process_normal(delta, wish, on_floor)
		return
	if wish != Vector3.ZERO:
		var ang := _slide_dir.signed_angle_to(wish, Vector3.UP)
		var step := clampf(ang, -Tuning.slide_steer * delta, Tuning.slide_steer * delta)
		_slide_dir = _slide_dir.rotated(Vector3.UP, step).normalized()
	_slide_speed_cur = move_toward(_slide_speed_cur, Tuning.slide_speed, Tuning.slide_decay * delta)
	velocity.x = _slide_dir.x * _slide_speed_cur
	velocity.z = _slide_dir.z * _slide_speed_cur
	if on_floor:
		velocity.y = -1.0
	else:
		velocity.y = maxf(velocity.y - Tuning.gravity * delta, -Tuning.max_fall_speed)
	_fov_kick = maxf(_fov_kick, 6.0)
	if _jump_buffer > 0.0 and (on_floor or _coyote > 0.0):
		# slide-jump keeps (and slightly boosts) the current slide speed -> longer jumps at higher speed
		if _can_stand():
			_end_slide()
		else:
			return
		_do_jump()
		var hv := Vector2(velocity.x, velocity.z) * Tuning.slide_jump_boost
		hv = hv.limit_length(Tuning.max_momentum)
		velocity.x = hv.x
		velocity.z = hv.y
	elif not on_floor and _coyote <= 0.0 and _can_stand():
		# slid off a ledge: keep momentum, stand up
		_end_slide()

func _end_slide() -> void:
	state = State.NORMAL
	_set_slide_collider(false)

func _set_slide_collider(sliding: bool) -> void:
	var h := SLIDE_HEIGHT if sliding else STAND_HEIGHT
	_capsule.height = h
	_col.position.y = h * 0.5

func _can_stand() -> bool:
	if _capsule.height >= STAND_HEIGHT:
		return true
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _stand_probe
	q.transform = Transform3D(Basis(), global_position + Vector3(0, STAND_HEIGHT * 0.5 + 0.03, 0))
	q.collision_mask = Mk.LAYER_WORLD
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

# --- slam
func _start_slam() -> void:
	stop_grapple_pull()
	state = State.SLAM
	_slam_time = 0.0
	_slam_start_y = global_position.y
	Sfx.play("dash", -6.0, 0.05)

func _process_slam(delta: float) -> void:
	_slam_time += delta
	velocity = Vector3(0.0, -Tuning.slam_speed, 0.0)

## External push (explosions, shockwaves). Cancels slide/slam so the push carries.
func add_impulse(v: Vector3) -> void:
	stop_grapple_pull()
	if state == State.SLIDE:
		_set_slide_collider(false)
	state = State.NORMAL
	velocity += v
	if v.y > 0.0:
		_coyote = 0.0

func _on_landed() -> void:
	if state == State.SLAM:
		state = State.NORMAL
		_slam_bounce_power = clampf(Tuning.slam_jump_base + _slam_time * Tuning.slam_jump_per_sec,
				Tuning.slam_jump_base, Tuning.slam_jump_max)
		_slam_bounce_timer = Tuning.slam_bounce_window
		add_trauma(0.35 + minf(_slam_time, 1.0) * 0.3)
		Sfx.play("slam")
		Mk.burst(get_tree().current_scene, global_position + Vector3.UP * 0.1, Color(0.9, 0.85, 0.7), 24, 9.0, 0.12, 0.4, Vector3.UP, 80.0)
		_slam_height = _slam_start_y - global_position.y
		if _slam_height >= Tuning.slam_min_height and _slam_dmg_cd <= 0.0:
			_slam_dmg_cd = Tuning.slam_damage_cooldown
			_slam_shockwave()
		velocity = Vector3.ZERO
		if Input.is_action_pressed("slide"):
			_start_slide(_wish_dir())
	elif Input.is_action_pressed("slide") and state == State.NORMAL:
		# landing while holding slide flows straight into a slide, keeping momentum
		_start_slide(_wish_dir())
	elif _prev_air_vy < -20.0:
		add_trauma(0.12)
		Sfx.play("land", -6.0)
	elif _prev_air_vy < -6.0:
		Sfx.play("land", -14.0)

func _slam_shockwave() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead:
			continue
		# scales with how long you fell: tiny hop-slams do almost nothing
		var power := clampf((_slam_height - Tuning.slam_min_height) / maxf(Tuning.slam_full_height - Tuning.slam_min_height, 0.1), 0.0, 1.0)
		var radius := 2.5 + power * 2.0
		var d: float = e.global_position.distance_to(global_position)
		if d < radius:
			e.knockback((e.global_position - global_position).normalized() * 4.0 + Vector3.UP * (3.0 + power * 5.0))
			e.take_damage({"amount": lerpf(0.2, Tuning.slam_damage_max, power), "point": e.global_position + Vector3.UP,
				"dir": Vector3.UP, "source": "slam", "stagger": power >= 0.4})

## Returns horizontal normal of a nearby wall, or ZERO.
func wall_normal() -> Vector3:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _wall_probe
	q.transform = Transform3D(Basis(), global_position + Vector3(0, 0.95, 0))
	q.collision_mask = Mk.LAYER_WORLD
	q.exclude = [get_rid()]
	var info := get_world_3d().direct_space_state.get_rest_info(q)
	if info.is_empty():
		return Vector3.ZERO
	var n: Vector3 = info["normal"]
	if absf(n.y) > 0.35:
		return Vector3.ZERO
	n.y = 0.0
	return n.normalized()

# ------------------------------------------------------------------ health
func take_damage(amount: float, from_pos := Vector3.ZERO, source := "") -> void:
	if dead:
		return
	if source != "void":
		if _invuln > 0.0 or Game.god_mode:
			return
		amount *= Tuning.enemy_damage_mult
	hp -= amount
	hard_damage = minf(hard_damage + amount * Tuning.hard_ratio, Tuning.max_hp - 1.0)
	_hard_timer = Tuning.hard_delay
	_invuln = 0.15
	add_trauma(0.4)
	Sfx.play("hurt")
	Events.player_damaged.emit(amount)
	Events.player_damaged_from.emit(amount, from_pos, source)
	if hp <= 0.0:
		die()

func heal(amount: float) -> void:
	if dead or amount <= 0.0:
		return
	var cap := Tuning.max_hp - hard_damage
	var before := hp
	hp = minf(hp + amount, cap)
	if hp > before:
		Events.player_healed.emit(hp - before)

func die() -> void:
	dead = true
	hp = 0.0
	_end_slide_if_needed()
	Events.player_died.emit()
	var tw := create_tween()
	tw.tween_property(yaw_pivot, "position:y", 0.3, 0.4).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

func _end_slide_if_needed() -> void:
	if state == State.SLIDE:
		_set_slide_collider(false)
	state = State.NORMAL

func _update_health(delta: float) -> void:
	_hard_timer -= delta
	if _hard_timer <= 0.0 and hard_damage > 0.0:
		hard_damage = maxf(0.0, hard_damage - Tuning.hard_decay * delta)

func is_airborne() -> bool:
	return not is_on_floor()

func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()

# ------------------------------------------------------------------ camera feel
func add_trauma(amount: float) -> void:
	var shake_setting: Variant = Settings.get_value("screen_shake") if Settings.has_method("get_value") else 1.0
	var mult: float = float(shake_setting) if shake_setting != null else 1.0
	_trauma = minf(1.0, _trauma + amount * mult)

func _process(delta: float) -> void:
	var target_eye := EYE_SLIDE if state == State.SLIDE else EYE_STAND
	if dead:
		target_eye = yaw_pivot.position.y
	_eye = lerpf(_eye, target_eye, 1.0 - exp(-20.0 * delta))
	if not dead:
		yaw_pivot.position.y = _eye

	# tilt: slide lean + strafe roll
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var target_tilt := -iv.x * 1.5
	if state == State.SLIDE:
		target_tilt += 4.0
	_tilt = lerpf(_tilt, target_tilt, 1.0 - exp(-12.0 * delta))

	_fov_kick = lerpf(_fov_kick, 0.0, 1.0 - exp(-6.0 * delta))
	camera.fov = Tuning.fov + _fov_kick

	_trauma = maxf(0.0, _trauma - 1.6 * delta)
	var s := _trauma * _trauma
	var t := Time.get_ticks_msec() * 0.05
	camera.h_offset = s * 0.12 * sin(t * 1.7)
	camera.v_offset = s * 0.12 * sin(t * 2.3 + 1.0)
	camera.rotation_degrees.z = _tilt + s * 3.0 * sin(t * 1.3 + 2.0)
	_cam_kick = lerpf(_cam_kick, 0.0, 1.0 - exp(-10.0 * delta))
	camera.rotation_degrees.x = _cam_kick
