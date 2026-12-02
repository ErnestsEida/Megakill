extends Node
## Weapons test module. Usage: var t = load(this).new(); t.main = main; add_child(t); var fails = await t.run()
## Uses arena floor coordinates around (-20, 0, 10..25) — valid in Foundry / old Arena_01.

const HUSK := preload("res://scripts/enemies/husk.gd")

var main: Node
var p: Player
var w: Node
var failures := 0
var kills := 0
var styles := {}

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[weapons] " + label + ("  (" + detail + ")" if detail != "" else ""))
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

func _place(pos: Vector3) -> void:
	_release_all()
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(0.0)
	await _frames(20)

func _spawn_frozen(pos: Vector3) -> Node:
	var e: Node3D = HUSK.new()
	e.position = pos
	get_tree().current_scene.add_child(e)
	await _frames(3)
	e.set_physics_process(false)
	return e

func _cleanup() -> void:
	_release_all()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for g in ["enemy_projectile", "coin", "core", "rocket", "nail", "magnet"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(5)

func run() -> int:
	p = Game.player
	w = p.weapons
	Game.god_mode = false
	Events.enemy_killed.connect(func(_e, _i): kills += 1)
	Events.style_event.connect(func(l, _p): styles[l.split(" ")[0]] = styles.get(l.split(" ")[0], 0) + 1)
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))

	# --- locks + switching
	var hs: Dictionary = w.hud_state()
	_check("hud_state has 5 slots", hs["slots"].size() == 5)
	_check("only revolver+shotgun unlocked by default", w.is_unlocked("revolver") and w.is_unlocked("shotgun")
		and not w.is_unlocked("nailgun") and not w.is_unlocked("railcannon") and not w.is_unlocked("rocket"))
	await _tap("weapon_1")
	var before: int = w.current
	await _tap("weapon_3")
	_check("locked slot 3 ignored", w.current == before)
	for id in ["nailgun", "railcannon", "rocket"]:
		w.unlock(id)
	await _tap("weapon_3")
	_check("3 selects nailgun after unlock", w.current == 2)
	await _tap("weapon_next")
	_check("wheel next -> railcannon", w.current == 3)
	await _tap("weapon_next")
	await _tap("weapon_next")
	_check("wheel wraps to revolver", w.current == 0, "current %d" % w.current)
	await _tap("weapon_prev")
	_check("wheel prev -> rocket", w.current == 4)
	for i in 5:
		w._switch_to(i)
		var st: Dictionary = w.hud_state()
		_check("hud bars for slot %d" % (i + 1), st["bars"].size() >= 1 and st["label"] != "", st["label"])
	await _secs(0.4)

	# --- nailgun kills a husk
	w._switch_to(2)
	await _secs(0.4)
	var k0 := kills
	var h := await _spawn_frozen(Vector3(-20, 0.1, 16))
	p.look_at_point(h.global_position + Vector3.UP * 1.0)
	Input.action_press("fire")
	for i in 360:
		await get_tree().physics_frame
		if kills > k0:
			break
	Input.action_release("fire")
	_check("nailgun stream kills husk", kills == k0 + 1)
	await _secs(0.3)

	# --- magnet bends nails into orbit
	await _cleanup()
	p.look_at_point(Vector3(-20, 1.0, 12))
	await _tap("alt_fire")
	await _secs(0.6)
	var mags := get_tree().get_nodes_in_group("magnet")
	_check("magnet thrown and stuck", mags.size() == 1 and mags[0].attached, "count %d" % mags.size())
	p.look_at_point(Vector3(-17, 1.5, 12))   # aim beside the magnet
	Input.action_press("fire")
	await _secs(0.5)
	Input.action_release("fire")
	var pulled := 0
	for n in get_tree().get_nodes_in_group("nail"):
		if n.magnetized:
			pulled += 1
	_check("magnet pulls nails", pulled >= 3, "%d magnetized" % pulled)
	for i in 4:
		await _tap("alt_fire")
		await _frames(4)
	await _frames(5)
	_check("max 3 magnets", get_tree().get_nodes_in_group("magnet").size() <= 3)
	await _cleanup()

	# --- railcannon pierces 3 husks + pushes player
	w._switch_to(3)
	await _secs(0.5)
	k0 = kills
	var hs3 := []
	for z in [18.0, 14.0, 10.0]:
		hs3.append(await _spawn_frozen(Vector3(-20, 0.1, z)))
	await _place(Vector3(-20, 0.1, 25))
	p.look_at_point(Vector3(-20, 0.9, 10))
	await _tap("fire")
	await _frames(3)
	_check("railcannon pierces 3 husks", kills == k0 + 3, "killed %d" % (kills - k0))
	_check("railcannon recoil pushes player back", p.velocity.z > 3.0, "vz %.1f" % p.velocity.z)
	_check("railcannon needs recharge", w.weapons[3].recharge > 3.0)
	await _tap("fire")
	await _frames(2)
	_check("railcannon can't fire while recharging", kills == k0 + 3)
	await _cleanup()

	# --- rocket kills husk
	w._switch_to(4)
	await _place(Vector3(-20, 0.1, 25))
	await _secs(0.5)
	k0 = kills
	h = await _spawn_frozen(Vector3(-20, 0.1, 12))
	p.look_at_point(h.global_position + Vector3.UP * 0.8)
	await _tap("fire")
	await _secs(0.6)
	_check("rocket kills husk", kills == k0 + 1)
	await _cleanup()

	# --- rocket jump
	await _place(Vector3(-20, 0.1, 25))
	await _secs(1.0)
	p.hp = 100.0
	p.look_at_point(p.global_position + Vector3(0, 0, -0.8))
	await _tap("fire")
	var max_vy := 0.0
	for i in 60:
		await get_tree().physics_frame
		max_vy = maxf(max_vy, p.velocity.y)
	_check("rocket jump boosts player", max_vy > 10.0, "vy %.1f" % max_vy)
	p.hp = 100.0
	p.hard_damage = 0.0
	await _secs(1.5)

	# --- freeze holds rockets, release lets them go
	await _place(Vector3(-20, 0.1, 25))
	await _secs(1.0)
	p.look_at_point(Vector3(-20, 6.0, -25))
	await _tap("fire")
	await _frames(4)
	Input.action_press("alt_fire")
	await _frames(3)
	var rockets := get_tree().get_nodes_in_group("rocket")
	var r: Node3D = rockets[0] if rockets.size() > 0 else null
	var pos0 := r.global_position if r else Vector3.ZERO
	await _secs(0.5)
	_check("freeze holds rocket in place", r != null and is_instance_valid(r) and r.global_position.distance_to(pos0) < 0.05)
	_check("freeze drains meter", w.weapons[4].freeze_meter < 0.95, "%.2f" % w.weapons[4].freeze_meter)
	Input.action_release("alt_fire")
	await _frames(10)
	_check("release lets rocket fly", r != null and is_instance_valid(r) and r.global_position.distance_to(pos0) > 1.0)

	# --- revolver detonates an airborne rocket
	await _cleanup()
	await _secs(1.0)
	p.look_at_point(Vector3(-20, 8.0, -25))
	await _tap("fire")
	await _frames(3)
	w._switch_to(0)
	if w.revolver_variant != 0:
		w._switch_to(0)
	await _secs(0.3)
	rockets = get_tree().get_nodes_in_group("rocket")
	var d0: int = styles.get("DETONATED", 0)
	if rockets.size() > 0:
		var rk: Node3D = rockets[0]
		p.look_at_point(rk.global_position + rk.velocity * (2.0 / 120.0))
		await _tap("fire")
		await _frames(3)
	_check("revolver detonates rocket", styles.get("DETONATED", 0) == d0 + 1, "rockets in air %d" % rockets.size())

	# --- fire-rate multiplier shortens cooldowns
	Tuning.fire_rate_mult = 2.0
	w._switch_to(3)
	w.weapons[3].recharge = 0.0
	await _secs(0.4)
	p.look_at_point(Vector3(-20, 3, -20))
	await _tap("fire")
	await _frames(2)
	_check("fire_rate_mult halves rail recharge", absf(w.weapons[3].recharge - 2.0) < 0.1, "%.2f" % w.weapons[3].recharge)
	Tuning.fire_rate_mult = 1.0
	await _cleanup()
	w._switch_to(0)
	print("[weapons] done, %d failed" % failures)
	return failures
