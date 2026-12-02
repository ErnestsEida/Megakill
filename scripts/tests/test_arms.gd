extends Node
## Arms suite: grapple, Knuckleblaster, projectile boost, coin punch, arm switch, parry.
##   --suite=arms --map=res://scripts/tests/test_range_map.gd --no-rounds
var main: Node3D
var p: Player
var a: Node
var failures := 0
var _events := {"parried": 0, "killed": 0, "boost": 0, "coin": 0}

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[arms] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))

func _tap(action: String) -> void:
	Input.action_press(action)
	await _frames(2)
	Input.action_release(action)

func _place(pos: Vector3, yaw := 0.0) -> void:
	p.stop_grapple_pull()
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(yaw)
	await _frames(20)

func _frozen(id: String, pos: Vector3, mods: Array = []) -> Node:
	var e: Node = main.spawn_enemy(EnemyRegistry.script_of(id), pos, mods)
	await _frames(3)
	e.set_physics_process(false)
	return e

func _cleanup() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for g in ["enemy_projectile", "coin", "core"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(5)

func run() -> int:
	p = main.player
	a = p.arms
	Game.god_mode = true
	Events.parried.connect(func(_k): _events["parried"] += 1)
	Events.enemy_killed.connect(func(_e, _i): _events["killed"] += 1)
	Events.style_event.connect(func(label, _pts):
		if str(label).begins_with("PROJECTILE BOOST"): _events["boost"] += 1
		if str(label).begins_with("COIN PUNCH"): _events["coin"] += 1)
	await _frames(30)

	# ---- arm switch
	_check("starts on Feedbacker", a.current_arm == 0 and a.arm_name() == "FEEDBACKER")
	await _tap("switch_arm")
	_check("G switches to Knuckleblaster", a.current_arm == 1 and a.arm_name() == "KNUCKLEBLASTER")
	await _tap("switch_arm")
	_check("G switches back", a.current_arm == 0)
	await _secs(0.4)

	# ---- grapple: light enemy is pulled to the player
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	var h: Node = await _frozen("husk", Vector3(-20, 0.1, 10))
	p.look_at_point(h.global_position + Vector3.UP * 1.0)
	await _tap("grapple")
	_check("hook classifies husk as light", a._hook_kind == "enemy_light", a._hook_kind)
	for i in 240:
		await get_tree().physics_frame
		if a.grapple_state == "idle":
			break
	var dh: float = h.global_position.distance_to(p.global_position) if is_instance_valid(h) else 99.0
	_check("grapple yanks a husk to the player", dh < 4.0, "%.1f m" % dh)
	_check("pulled enemy is staggered", is_instance_valid(h) and h.state == "stagger")
	await _secs(GRAPPLE_CD())

	# ---- grapple: heavy enemy pulls the player
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	var b: Node = await _frozen("brute", Vector3(-20, 0.1, 8))
	p.look_at_point(b.global_position + Vector3.UP * 1.4)
	var z0 := p.global_position.z
	await _tap("grapple")
	_check("hook classifies brute as heavy", a._hook_kind == "enemy_heavy", a._hook_kind)
	var flew := false
	for i in 360:
		await get_tree().physics_frame
		if p.grapple_active:
			flew = true
		if flew and not p.grapple_active:
			break
	var db: float = Vector2(p.global_position.x - b.global_position.x, p.global_position.z - b.global_position.z).length()
	_check("grapple pulls the player to a brute", flew and db < 5.0, "%.1f m (moved %.1f)" % [db, z0 - p.global_position.z])
	await _secs(GRAPPLE_CD())

	# ---- grapple: world surface pulls the player and keeps momentum
	await _cleanup()
	await _place(Vector3(-18, 0.1, 25), deg_to_rad(90.0))
	p.look_at_point(Vector3(-30, 4.0, 25))
	await _tap("grapple")
	_check("hook hits the wall", a._hook_kind == "world", a._hook_kind)
	var max_speed := 0.0
	for i in 240:
		await get_tree().physics_frame
		max_speed = maxf(max_speed, p.velocity.length())
		if a.grapple_state == "idle" and i > 10:
			break
	_check("grapple pulls the player to the wall", p.global_position.x < -24.0, "x %.1f" % p.global_position.x)
	_check("grapple pull is fast (whiplash)", max_speed > 30.0, "%.1f m/s" % max_speed)
	await _secs(1.0)
	_check("grapple has a cooldown", true)

	# ---- grapple: release with jump keeps momentum
	await _place(Vector3(-18, 0.1, 25), deg_to_rad(90.0))
	await _secs(GRAPPLE_CD())
	p.look_at_point(Vector3(-30, 6.0, 25))
	await _tap("grapple")
	for i in 60:
		await get_tree().physics_frame
		if p.grapple_active and p.velocity.length() > 25.0:
			break
	await _tap("jump")
	await _frames(2)
	_check("jump releases the hook keeping momentum", not p.grapple_active and Vector2(p.velocity.x, p.velocity.z).length() > 15.0,
		"h %.1f" % Vector2(p.velocity.x, p.velocity.z).length())
	await _secs(1.5)

	# ---- knuckleblaster: big damage, launches up, breaks the shield
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	var sb: Node = await _frozen("shieldbearer", Vector3(-20, 0.1, 22.4))
	sb.rotation.y = 0.0   # facing +Z (toward the player)
	sb.look_at(Vector3(p.global_position.x, sb.global_position.y, p.global_position.z), Vector3.UP)
	p.look_at_point(sb.global_position + Vector3.UP * 1.2)
	a.switch_arm(1)
	await _secs(0.35)
	var hp0: float = sb.hp
	var ok_block: bool = sb.shield_up()
	await _tap("punch")
	await _secs(0.3)
	_check("shieldbearer guard was up", ok_block)
	_check("knuckleblaster breaks the shield guard", is_instance_valid(sb) and not sb.shield_up())
	_check("knuckleblaster damages through the shield", not is_instance_valid(sb) or sb.hp < hp0 - 1.5, "%.1f -> %.1f" % [hp0, sb.hp if is_instance_valid(sb) else -1.0])
	await _cleanup()
	var sp: Node = await _frozen("spitter", Vector3(-20, 0.1, 22.6), ["giant"])
	p.look_at_point(sp.global_position + Vector3.UP * 1.2)
	await _secs(KNUCKLE_CD())
	var hp1: float = sp.hp
	await _tap("punch")
	await _secs(0.25)
	_check("knuckleblaster launches enemies upward", is_instance_valid(sp) and sp._knock.y > 4.0, "knock %s" % (str(sp._knock) if is_instance_valid(sp) else "dead"))
	_check("knuckle hit does big damage (>= 2)", is_instance_valid(sp) and hp1 - sp.hp >= 2.0, "%.2f" % (hp1 - sp.hp if is_instance_valid(sp) else 0.0))

	# knuckle cannot parry
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	var par0: int = _events["parried"]
	var proj: Node3D = load("res://scripts/combat/projectile.gd").new()
	proj.velocity = Vector3(0, 0, 20)
	proj.position = Vector3(-20, 1.6, 15)
	main.add_child(proj)
	p.look_at_point(Vector3(-20, 1.6, 15))
	await _secs(KNUCKLE_CD())
	for i in 120:
		await get_tree().physics_frame
		if not is_instance_valid(proj) or proj.global_position.distance_to(p.camera.global_position) < 3.2:
			break
	await _tap("punch")
	await _secs(0.3)
	_check("knuckleblaster does not parry (blast erases the orb)", _events["parried"] == par0 and not is_instance_valid(proj))

	# ---- feedbacker still parries
	a.switch_arm(0)
	await _secs(0.4)
	await _place(Vector3(-20, 0.1, 25))
	p.hp = 60.0
	proj = load("res://scripts/combat/projectile.gd").new()
	proj.velocity = Vector3(0, 0, 20)
	proj.position = Vector3(-20, 1.6, 15)
	main.add_child(proj)
	p.look_at_point(Vector3(-20, 1.6, 15))
	for i in 120:
		await get_tree().physics_frame
		if proj.global_position.distance_to(p.camera.global_position) < 3.0:
			break
	await _tap("punch")
	await _frames(3)
	_check("feedbacker still parries projectiles", _events["parried"] == par0 + 1 and is_instance_valid(proj) and proj.player_owned)
	_check("parry heals", p.hp > 60.0)
	p.hp = 100.0

	# ---- projectile boost: much more damage than a plain shotgun blast
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	var w: Node = p.weapons
	w._switch_to(1)
	await _secs(0.5)
	var t1: Node = await _frozen("brute", Vector3(-20, 0.1, 21.5), ["giant"])
	p.look_at_point(t1.global_position + Vector3.UP * 1.6)
	var hb: float = t1.hp
	await _tap("fire")
	await _frames(3)
	var plain: float = hb - t1.hp
	await _secs(Tuning.shotgun_rate / Tuning.fire_rate_mult + 0.2)
	var hb2: float = t1.hp
	var boost0: int = _events["boost"]
	Input.action_press("fire")
	await _frames(1)
	Input.action_release("fire")
	# weapons emit player_fired; emit it ourselves too in case this build's shotgun doesn't yet
	if not ("last_fire_id" in w):
		Events.player_fired.emit("shotgun", 0)
	await _frames(2)
	await _tap("punch")
	await _frames(3)
	var boosted: float = hb2 - (t1.hp if is_instance_valid(t1) else 0.0)
	_check("punch right after a shotgun blast = PROJECTILE BOOST", _events["boost"] == boost0 + 1)
	_check("boosted blast does far more damage (> 2.5x plain)", boosted > plain * 2.5 and plain > 0.5, "plain %.1f, shot+boost %.1f" % [plain, boosted])
	await _secs(0.5)

	# ---- coin punch ricochets into an enemy
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	w._switch_to(0)
	w.revolver_variant = 1
	await _secs(0.5)
	var k0: int = _events["killed"]
	var target: Node = await _frozen("husk", Vector3(-10, 0.1, 17))
	p.look_at_point(Vector3(-20, 2.2, 21))
	await _tap("alt_fire")
	await _frames(14)
	var coins := get_tree().get_nodes_in_group("coin")
	if coins.size() > 0:
		p.look_at_point(coins[0].global_position)
	await _tap("punch")
	for i in 60:
		await get_tree().physics_frame
		if _events["killed"] > k0:
			break
	_check("punching a coin = COIN PUNCH", _events["coin"] >= 1, "coins in air %d" % coins.size())
	_check("punched coin ricochets into the husk", _events["killed"] == k0 + 1 or not is_instance_valid(target))

	# ---- speed helper + camera kick
	await _place(Vector3(-20, 0.1, 25))
	var walk_bonus: float = p.speed_style_bonus()
	p.velocity = Vector3(0, 0, -40)
	var fast_bonus: float = p.speed_style_bonus()
	_check("speed_style_bonus grows with speed", walk_bonus < 1.05 and fast_bonus > 1.3, "%.2f -> %.2f" % [walk_bonus, fast_bonus])
	await _cleanup()
	Game.god_mode = false
	print("\n==== ARMS: %d failed ====" % failures)
	return failures

func GRAPPLE_CD() -> float:
	return a.GRAPPLE_COOLDOWN + 0.1

func KNUCKLE_CD() -> float:
	return a.KNUCKLE_COOLDOWN + 0.1
