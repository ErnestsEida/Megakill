extends Node
## Headless smoke + feel test. Run:  godot --headless -- --autotest
## Drives the real input actions and checks movement / combat / arena flow numbers.

var main: Node3D
var p: Player
var results: Array[String] = []
var failures := 0
var _events := {}

var suite := "core"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--suite="):
			suite = a.substr(8)
	for s in ["enemy_killed", "parried", "arena_started", "arena_cleared", "level_finished", "wave_started", "style_event"]:
		_events[s] = 0
		_events["style:" + s] = 0
	Events.style_event.connect(func(label, _pts): _events["style:" + label.split(" ")[0]] = _events.get("style:" + label.split(" ")[0], 0) + 1)
	for s in ["enemy_killed", "parried", "arena_started", "arena_cleared", "level_finished", "wave_started"]:
		_events[s] = 0
		Events.connect(s, _count.bind(s))
	_dispatch.call_deferred()

## Suites: core (this file, needs --map=res://scripts/tests/test_range_map.gd --no-rounds),
## or any scripts/tests/test_<suite>.gd module exposing `var main` + `run() -> int` (-1 = scene changed).
func _dispatch() -> void:
	if suite == "core":
		_run()
		return
	var t: Node = load("res://scripts/tests/test_%s.gd" % suite).new()
	t.main = main
	add_child(t)
	var f: int = await t.run()
	if f == -1:
		return   # scene changed; the new scene's runner continues
	print("\n==== SUITE %s: %d failed ====" % [suite, f])
	Music.stop(0.0)
	get_tree().quit(1 if f > 0 else 0)

func _count(a = null, b = null, name := "") -> void:
	# signals have 0-2 args; the bound name is always last
	var key: String = name
	if key == "":
		key = b if b is String else a
	_events[key] += 1

func _check(label: String, ok: bool, detail := "") -> void:
	var line := ("PASS " if ok else "FAIL ") + label + ("  (" + detail + ")" if detail != "" else "")
	results.append(line)
	print(line)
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

func _release_all() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "jump", "dash", "slide", "fire", "alt_fire", "punch"]:
		Input.action_release(a)

func _place(pos: Vector3, yaw := 0.0) -> void:
	_release_all()
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(yaw)
	await _frames(30)

func _hspeed() -> float:
	return p.horizontal_speed()

func _run() -> void:
	p = main.player
	if main.director:
		main.director.paused_by_test = true
	Game.god_mode = false
	await _frames(60)
	_check("player spawned on floor", p.is_on_floor(), str(p.global_position))

	# --- walking (corridor: start z=46, facing -Z)
	await _place(Vector3(0, 0.1, 46))
	var z0 := p.global_position.z
	Input.action_press("move_forward")
	await _secs(0.5)
	var spd := _hspeed()
	Input.action_release("move_forward")
	_check("walk speed ~%.0f" % Tuning.walk_speed, absf(spd - Tuning.walk_speed) < 0.5, "%.2f m/s, moved %.2f m" % [spd, z0 - p.global_position.z])

	# --- jump height
	await _place(Vector3(0, 0.1, 46))
	var y0 := p.global_position.y
	var peak := y0
	Input.action_press("jump")
	for i in 120:
		await get_tree().physics_frame
		peak = maxf(peak, p.global_position.y)
	Input.action_release("jump")
	var expect_h := Tuning.jump_velocity * Tuning.jump_velocity / (2.0 * Tuning.gravity)
	_check("jump height ~%.2f m" % expect_h, absf((peak - y0) - expect_h) < 0.25, "%.2f m" % (peak - y0))

	# --- dash distance + stamina
	await _place(Vector3(0, 0.1, 48))
	await _secs(2.5)
	var st0 := p.stamina
	z0 = p.global_position.z
	await _tap("dash")
	await _secs(0.2)
	var dash_d := z0 - p.global_position.z
	_check("dash moves ~%.0f m" % Tuning.dash_distance, dash_d > Tuning.dash_distance * 0.85 and dash_d < Tuning.dash_distance * 1.6, "%.2f m" % dash_d)
	_check("dash costs 1 stamina", absf((st0 - p.stamina) - 1.0) < 0.35, "%.2f -> %.2f" % [st0, p.stamina])

	# --- slide speed (arena floor, run south->north from z=20)
	await _place(Vector3(-8, 0.1, 26))
	Input.action_press("move_forward")
	Input.action_press("slide")
	await _secs(0.4)
	_check("slide speed ~%.0f" % Tuning.slide_speed, absf(_hspeed() - Tuning.slide_speed) < 1.0, "%.2f m/s state=%s" % [_hspeed(), Player.State.keys()[p.state]])
	# slide-jump keeps momentum
	await _tap("jump")
	await _secs(0.25)
	Input.action_release("slide")
	_check("slide-jump keeps speed in air", not p.is_on_floor() and _hspeed() > Tuning.slide_speed - 1.5, "%.2f m/s airborne=%s" % [_hspeed(), not p.is_on_floor()])
	Input.action_release("move_forward")
	await _secs(1.0)

	# --- dash jump
	await _place(Vector3(-8, 0.1, 26))
	await _secs(2.5)
	Input.action_press("move_forward")
	await _tap("dash")
	await _frames(4)
	await _tap("jump")
	await _secs(0.2)
	_check("dash-jump carries big momentum", _hspeed() > 20.0 and not p.is_on_floor(), "%.2f m/s" % _hspeed())
	Input.action_release("move_forward")
	await _secs(1.5)

	# --- momentum 0.2.0: dash-slide keeps dash speed; slide-jump -> land holding slide keeps speed
	await _place(Vector3(-8, 0.1, 26))
	await _secs(2.5)
	Input.action_press("move_forward")
	await _tap("dash")
	await _frames(3)
	Input.action_press("slide")
	await _frames(6)
	_check("dash-slide keeps dash speed", p.state == Player.State.SLIDE and _hspeed() > Tuning.slide_speed + 4.0, "%.1f m/s %s" % [_hspeed(), Player.State.keys()[p.state]])
	await _tap("jump")
	for i in 200:
		await get_tree().physics_frame
		if p.is_on_floor() and i > 10:
			break
	await _frames(3)
	_check("slide-jump, land holding slide = fast slide", p.state == Player.State.SLIDE and _hspeed() > Tuning.slide_speed + 2.0, "%.1f m/s %s" % [_hspeed(), Player.State.keys()[p.state]])
	Input.action_release("slide")
	Input.action_release("move_forward")
	await _secs(1.0)

	# --- jump distance scales with speed: slide-jump goes further than a walking jump
	var dists := []
	for mode in ["walk", "slide"]:
		await _place(Vector3(-8, 0.1, 26))
		Input.action_press("move_forward")
		if mode == "slide":
			Input.action_press("slide")
		await _secs(0.4)
		var z_take := p.global_position.z
		Input.action_press("jump")
		await _frames(3)
		Input.action_release("jump")
		Input.action_release("slide")
		for i in 200:
			await get_tree().physics_frame
			if p.is_on_floor() and i > 5:
				break
		dists.append(z_take - p.global_position.z)
		Input.action_release("move_forward")
		await _secs(0.5)
	_check("slide-jump travels further than walk-jump", dists[1] > dists[0] * 1.25, "walk %.1f m, slide %.1f m" % dists)

	# --- dash cancels momentum into any direction
	await _place(Vector3(-8, 0.1, 26))
	await _secs(2.5)
	Input.action_press("move_forward")
	await _tap("dash")
	await _frames(4)
	await _tap("jump")
	Input.action_release("move_forward")
	await _frames(10)
	Input.action_press("move_back")
	await _tap("dash")
	await _secs(Tuning.dash_time + 0.05)
	Input.action_release("move_back")
	_check("dash redirects momentum backwards", p.velocity.z > 5.0, "vz %.1f" % p.velocity.z)
	await _secs(1.5)

	# --- slam nerf: tiny hop-slams don't damage, real slams do
	var sh: Node = main.spawn_enemy(main.HUSK, Vector3(-18, 0.1, 18.5))
	await _frames(5)
	sh.set_physics_process(false)
	await _place(Vector3(-18, 0.1, 20))
	var hp0: float = sh.hp
	await _tap("jump")
	await _frames(6)
	await _tap("slide")
	await _secs(0.6)
	_check("short hop-slam does no damage", is_instance_valid(sh) and sh.hp == hp0, "hp %.2f -> %.2f" % [hp0, sh.hp if is_instance_valid(sh) else -1.0])
	await _secs(Tuning.slam_damage_cooldown)
	p.global_position = Vector3(-18, 16.0, 20)
	p.velocity = Vector3.ZERO
	await _frames(20)
	await _tap("slide")
	await _secs(1.0)
	_check("high slam damages nearby enemy", not is_instance_valid(sh) or sh.hp < hp0)
	if is_instance_valid(sh):
		sh.die({"source": "test"})
	await _secs(0.5)

	# --- slam + bounce
	await _place(Vector3(-18, 12.0, 20))
	await _frames(5)
	await _tap("slide")
	var max_fall := 0.0
	for i in 120:
		await get_tree().physics_frame
		max_fall = minf(max_fall, p.velocity.y)
		if p.is_on_floor():
			break
	_check("slam falls at ~%.0f m/s" % Tuning.slam_speed, max_fall < -Tuning.slam_speed * 0.9, "%.1f" % max_fall)
	await _tap("jump")
	y0 = p.global_position.y
	peak = y0
	for i in 160:
		await get_tree().physics_frame
		peak = maxf(peak, p.global_position.y)
	_check("slam-bounce higher than normal jump", peak - y0 > expect_h * 1.5, "%.2f m vs %.2f" % [peak - y0, expect_h])

	# --- wall jump: hug the west arena wall (x=-30) in the air
	await _place(Vector3(-29.4, 6.0, 20), deg_to_rad(90.0))   # facing -X (into the wall)
	await _frames(3)
	var wn := p.wall_normal()
	_check("wall detected", wn.dot(Vector3.RIGHT) > 0.9, str(wn))
	await _tap("jump")
	await _frames(3)
	_check("wall-jump pushes away + up", p.velocity.x > 5.0 and p.velocity.y > 5.0, "%s" % p.velocity)
	await _secs(1.5)

	# --- revolver headshot kills a husk
	await _place(Vector3(-20, 0.1, 25))
	var husk: Node = main.spawn_enemy(main.HUSK, Vector3(-20, 0.1, 15))
	await _frames(20)
	var kills0: int = _events["enemy_killed"]
	var head: Vector3 = husk.global_position + Vector3.UP * (husk.body_height - husk.head_radius)
	p.look_at_point(head)
	await _frames(1)
	await _tap("fire")
	await _frames(5)
	_check("revolver headshot kills husk (hp 2)", _events["enemy_killed"] == kills0 + 1)

	# --- charge shot pierces two spitters
	var s1: Node = main.spawn_enemy(main.SPITTER, Vector3(-20, 0.1, 12))
	var s2: Node = main.spawn_enemy(main.SPITTER, Vector3(-20, 0.1, 6))
	s1.set_physics_process(false)
	s2.set_physics_process(false)
	await _frames(10)
	kills0 = _events["enemy_killed"]
	await _place(Vector3(-20, 0.1, 25))
	p.look_at_point(s1.global_position + Vector3.UP * 1.0)
	Input.action_press("alt_fire")
	await _secs(Tuning.charge_time + 0.1)
	p.look_at_point(s1.global_position + Vector3.UP * 1.0)
	Input.action_release("alt_fire")
	await _frames(5)
	_check("charged shot pierces 2 enemies", _events["enemy_killed"] == kills0 + 2, "killed %d" % (_events["enemy_killed"] - kills0))

	# --- parry a projectile
	await _place(Vector3(-20, 0.1, 25))
	var proj: Node3D = load("res://scripts/combat/projectile.gd").new()
	proj.velocity = Vector3(0, 0, 20)
	proj.position = Vector3(-20, 1.6, 15)
	main.add_child(proj)
	p.look_at_point(Vector3(-20, 1.6, 15))
	var parries0: int = _events["parried"]
	for i in 120:
		await get_tree().physics_frame
		if proj.global_position.distance_to(p.camera.global_position) < 3.0:
			break
	await _tap("punch")
	await _frames(3)
	_check("punch parries projectile", _events["parried"] == parries0 + 1 and is_instance_valid(proj) and proj.player_owned)

	# --- taking damage + hard damage + blood heal
	await _place(Vector3(-20, 0.1, 25))
	p.hp = 100.0
	p.take_damage(40.0)
	_check("hard damage applied", p.hard_damage > 10.0, "hp %.0f hard %.0f" % [p.hp, p.hard_damage])
	var hp_before := p.hp
	var h2: Node = main.spawn_enemy(main.HUSK, Vector3(-20, 0.1, 22.5))
	await _frames(5)
	h2.take_damage({"amount": 1.0, "point": h2.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "test"})
	await _frames(5)
	_check("blood heals when close", p.hp > hp_before, "%.0f -> %.0f" % [hp_before, p.hp])
	_check("heal capped by hard damage", p.hp <= Tuning.max_hp - p.hard_damage + 0.01)
	if is_instance_valid(h2):
		h2.die({"source": "test"})
	p.hp = 100.0
	p.hard_damage = 0.0

	# --- enemy AI actually attacks: husk reaches + damages player
	Game.god_mode = false
	await _place(Vector3(-20, 0.1, 25))
	p.hp = 100.0
	var h3: Node = main.spawn_enemy(main.HUSK, Vector3(-20, 0.1, 12))
	var dmg_seen := false
	for i in 600:
		await get_tree().physics_frame
		if p.hp < 100.0:
			dmg_seen = true
			break
	_check("husk chases and bites", dmg_seen, "hp %.0f" % p.hp)
	if is_instance_valid(h3):
		h3.die({"source": "test"})
	p.hp = 100.0
	p.hard_damage = 0.0

	# spitter shoots
	await _place(Vector3(-20, 0.1, 25))
	var s3: Node = main.spawn_enemy(main.SPITTER, Vector3(-20, 0.1, 10))
	var shot_seen := false
	for i in 900:
		await get_tree().physics_frame
		if get_tree().get_nodes_in_group("enemy_projectile").size() > 0:
			shot_seen = true
			break
	_check("spitter shoots", shot_seen)
	if is_instance_valid(s3):
		s3.die({"source": "test"})
	await _frames(10)
	for pr in get_tree().get_nodes_in_group("enemy_projectile"):
		pr.queue_free()

	# --- navigation: husk on the far side of a pillar reaches the player
	Game.god_mode = true
	await _place(Vector3(-12, 0.1, 16))
	var h4: Node = main.spawn_enemy(main.HUSK, Vector3(-12, 0.1, 6))
	var reached := false
	for i in 900:
		await get_tree().physics_frame
		if is_instance_valid(h4) and h4.global_position.distance_to(p.global_position) < 3.0:
			reached = true
			break
	_check("husk paths around pillar", reached, str(h4.global_position) if is_instance_valid(h4) else "")
	if is_instance_valid(h4):
		h4.die({"source": "test"})

	await _weapons_tests()

	# --- death + restart works
	Game.god_mode = false
	p.take_damage(500.0)
	_check("player can die", p.dead)

	print("\n==== SUITE core: %d checks, %d failed ====" % [results.size(), failures])
	get_tree().quit(1 if failures > 0 else 0)

func _frozen(script: Script, pos: Vector3) -> Node:
	var e: Node = main.spawn_enemy(script, pos)
	await _frames(3)
	e.set_physics_process(false)
	return e

func _cleanup_enemies() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for g in ["enemy_projectile", "coin", "core"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(5)

func _weapons_tests() -> void:
	Game.god_mode = false
	var w: Node = p.weapons
	await _cleanup_enemies()
	# --- switching
	await _place(Vector3(-20, 0.1, 25))
	await _tap("weapon_2")
	_check("2 selects shotgun", w.current == 1)
	await _tap("weapon_1")
	_check("1 selects revolver", w.current == 0 and w.revolver_variant == 0)
	await _tap("weapon_1")
	_check("1 again swaps to Marksman", w.current == 0 and w.revolver_variant == 1)
	await _tap("weapon_next")
	_check("mouse wheel cycles weapon", w.current == 1)
	await _secs(0.4)

	# --- shotgun point blank kills a husk
	var k0: int = _events["enemy_killed"]
	var h: Node = await _frozen(main.HUSK, Vector3(-20, 0.1, 21.5))
	p.look_at_point(h.global_position + Vector3.UP * 1.0)
	await _tap("fire")
	await _frames(3)
	_check("shotgun point blank kills husk", _events["enemy_killed"] == k0 + 1)

	# --- core eject explodes on a husk
	await _secs(Tuning.shotgun_rate)
	k0 = _events["enemy_killed"]
	h = await _frozen(main.HUSK, Vector3(-20, 0.1, 15))
	p.look_at_point(h.global_position + Vector3.UP * 1.5)
	await _tap("alt_fire")
	await _secs(0.8)
	_check("core explosion kills husk", _events["enemy_killed"] == k0 + 1)

	# --- rocket jump: core at your own feet
	await _secs(Tuning.core_cooldown)
	await _place(Vector3(-20, 0.1, 25))
	p.hp = 100.0
	p.look_at_point(p.global_position + Vector3(0, 0, -1.2))
	await _tap("alt_fire")
	var max_vy := 0.0
	for i in 60:
		await get_tree().physics_frame
		max_vy = maxf(max_vy, p.velocity.y)
	_check("core at feet = rocket jump", max_vy > 10.0, "vy %.1f" % max_vy)
	_check("explosion self-damage", p.hp < 100.0, "hp %.0f" % p.hp)
	p.hp = 100.0
	p.hard_damage = 0.0
	await _secs(1.5)

	# --- shoot the core in the air with the revolver -> airburst
	await _place(Vector3(-20, 0.1, 25))
	await _secs(Tuning.core_cooldown)
	p.look_at_point(Vector3(-20, 6.0, 5))
	await _tap("alt_fire")
	await _frames(12)
	var cores := get_tree().get_nodes_in_group("core")
	_check("core in flight", cores.size() == 1)
	var ab0: int = _events.get("style:AIRBURST", 0)
	await _tap("weapon_1")    # back to revolver (marksman)
	await _secs(0.3)
	if cores.size() == 1 and is_instance_valid(cores[0]):
		p.look_at_point(cores[0].global_position + cores[0].velocity * (1.0 / 60.0))
		await _tap("fire")
		await _frames(3)
	_check("revolver detonates core (AIRBURST)", _events.get("style:AIRBURST", 0) == ab0 + 1)

	# --- coin ricochet into a husk that is off-aim
	await _place(Vector3(-20, 0.1, 25))
	await _secs(0.5)
	k0 = _events["enemy_killed"]
	h = await _frozen(main.HUSK, Vector3(-8, 0.1, 18))
	p.look_at_point(Vector3(-20, 3.0, 15))
	await _tap("alt_fire")
	_check("coin tossed", get_tree().get_nodes_in_group("coin").size() == 1, "coins left %.1f" % w.coins)
	await _secs(0.3)
	var coin_list := get_tree().get_nodes_in_group("coin")
	if coin_list.size() > 0:
		var c: Node3D = coin_list[0]
		p.look_at_point(c.global_position + c.velocity * (1.0 / 120.0))
		await _tap("fire")
		await _frames(3)
	_check("shooting coin ricochets into husk head", _events["enemy_killed"] == k0 + 1 and _events.get("style:RICOSHOT", 0) >= 1)

	# --- coin chain: two coins
	await _secs(0.5)
	k0 = _events["enemy_killed"]
	h = await _frozen(main.SPITTER, Vector3(-8, 0.1, 18))
	p.look_at_point(Vector3(-22, 3.0, 15))
	await _tap("alt_fire")
	await _frames(10)
	p.look_at_point(Vector3(-18, 3.0, 15))
	await _tap("alt_fire")
	await _secs(0.25)
	coin_list = get_tree().get_nodes_in_group("coin")
	if coin_list.size() > 0:
		var c: Node3D = coin_list[0]
		p.look_at_point(c.global_position + c.velocity * (1.0 / 120.0))
		await _tap("fire")
		await _frames(3)
	_check("two-coin chain kills spitter (hp 3)", _events["enemy_killed"] == k0 + 1, "coins in chain: %d" % coin_list.size())
	await _cleanup_enemies()

	# --- brute shockwave: hits grounded player, misses airborne player
	await _place(Vector3(-20, 0.1, 25))
	p.hp = 100.0
	var sw: Node3D = load("res://scripts/combat/shockwave.gd").new()
	sw.position = Vector3(-20, 0.05, 15)
	main.add_child(sw)
	await _secs(1.0)
	_check("shockwave hits grounded player", p.hp < 100.0, "hp %.0f" % p.hp)
	p.hp = 100.0
	p.hard_damage = 0.0
	await _place(Vector3(-20, 0.1, 25))
	p.global_position.y = 2.6   # mid-jump
	p.velocity = Vector3(0, 4, 0)
	sw = load("res://scripts/combat/shockwave.gd").new()
	sw.radius = 9.6
	sw.position = Vector3(-20, 0.05, 15)
	main.add_child(sw)
	await _frames(12)
	_check("jumping over shockwave avoids it", p.hp == 100.0, "hp %.0f" % p.hp)
	await _secs(0.8)

	# --- brute parry window
	var b: Node = await _frozen(main.BRUTE, Vector3(-20, 0.1, 21.5))
	await _place(Vector3(-20, 0.1, 25))
	p.look_at_point(b.global_position + Vector3.UP * 1.5)
	b._set_state("swing_windup")
	b.state_time = 0.6
	var par0: int = _events["parried"]
	await _tap("punch")
	await _frames(2)
	_check("punching brute mid-windup = counter", _events["parried"] == par0 + 1 and b.state == "stagger")
	_check("brute survives one counter (hp 10)", is_instance_valid(b) and not b.dead)
	await _cleanup_enemies()

	# --- brute AI attacks within 10s
	await _place(Vector3(-20, 0.1, 25))
	p.hp = 100.0
	b = main.spawn_enemy(main.BRUTE, Vector3(-20, 0.1, 8))
	var hurt := false
	for i in 1200:
		await get_tree().physics_frame
		if p.hp < 100.0:
			hurt = true
			break
	_check("brute attacks player", hurt, "hp %.0f, brute state %s" % [p.hp, b.state if is_instance_valid(b) else "?"])
	await _cleanup_enemies()
	p.hp = 100.0
	p.hard_damage = 0.0

	# --- drone flies, shoots, dies to one revolver shot
	Game.god_mode = true
	await _place(Vector3(-20, 0.1, 25))
	var d: Node = main.spawn_enemy(main.DRONE, Vector3(-20, 6.0, 12))
	var shot := false
	for i in 900:
		await get_tree().physics_frame
		if get_tree().get_nodes_in_group("enemy_projectile").size() > 0:
			shot = true
			break
	_check("drone shoots bolts", shot)
	_check("drone stays airborne", is_instance_valid(d) and d.global_position.y > 2.0, str(d.global_position) if is_instance_valid(d) else "")
	k0 = _events["enemy_killed"]
	d.set_physics_process(false)
	p.look_at_point(d.head_position())
	await _secs(0.4)
	await _tap("fire")
	await _frames(5)
	_check("one revolver shot downs a drone", _events["enemy_killed"] == k0 + 1)
	await _cleanup_enemies()
	Game.god_mode = false
	p.hp = 100.0
	p.hard_damage = 0.0

