extends Node
## Elite modifiers + indefinite scaling.  --suite=elites --map=res://scripts/tests/test_range_map.gd --no-rounds
var main: Node3D
var failures := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[elites] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _spawn(mods: Array, pos := Vector3(-20, 0.1, 15)) -> Node:
	var e: Node = main.spawn_enemy(main.HUSK, pos, mods)
	await _frames(3)
	e.set_physics_process(false)
	return e

func _hit(e: Node, amount: float) -> void:
	e.take_damage({"amount": amount, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})

func run() -> int:
	Game.god_mode = true
	await _frames(10)
	# scaling of the roll
	var early := 0
	var late := 0
	var late_mods := 0
	for i in 300:
		if not Elites.roll(1).is_empty():
			early += 1
		var r: Array = Elites.roll(40)
		if not r.is_empty():
			late += 1
			late_mods += r.size()
	_check("few elites in round 1", early < 40, "%d/300" % early)
	_check("every enemy is elite by round 40", late == 300, "%d/300" % late)
	_check("round 40 elites stack several mods + empowered tiers", late_mods / 300.0 >= 4.0, "avg %.1f" % (late_mods / 300.0))
	_check("giant and tiny never together", range(300).all(func(_i):
		var r: Array = Elites.roll(60)
		return not ("giant" in r and "tiny" in r)))

	var base: Node = await _spawn([])
	var g: Node = await _spawn(["giant"], Vector3(-16, 0.1, 15))
	_check("giant is bigger with more hp", g.size_mult > 1.4 and g.max_hp > base.max_hp * 2.0 and g.body_height > base.body_height * 1.4)
	_check("elite gets a name tag", g._tag != null and "GIANT" in g._tag.text)
	var t: Node = await _spawn(["tiny"], Vector3(-24, 0.1, 15))
	_check("tiny is smaller", t.size_mult < 0.7 and t.body_height < base.body_height)

	var a: Node = await _spawn(["armored"], Vector3(-12, 0.1, 15))
	var hp0: float = a.hp
	_hit(a, 1.0)
	_check("armored takes reduced damage", absf((hp0 - a.hp) - 0.55) < 0.05, "%.2f" % (hp0 - a.hp))

	var sh: Node = await _spawn(["shielded"], Vector3(-28, 0.1, 15))
	var hps: float = sh.hp
	_hit(sh, 0.5)
	_check("shield absorbs first damage", sh.hp == hps and sh.shield_hp > 0.0)

	var k0 := get_tree().get_nodes_in_group("enemy").size()
	var sp: Node = await _spawn(["splitting"], Vector3(-20, 0.1, 10))
	_hit(sp, 99.0)
	await _frames(5)
	var kids := get_tree().get_nodes_in_group("enemy").filter(func(e): return e.is_split_child)
	_check("splitting spawns 2 tiny copies", kids.size() == 2 and kids.all(func(e): return e.size_mult < 0.7))

	var v: Node = await _spawn(["volatile"], Vector3(-20, 0.1, 20))
	main.player.global_position = Vector3(-20, 0.1, 22)
	Game.god_mode = false
	main.player.hp = 100.0
	_hit(v, 99.0)
	await _frames(5)
	_check("volatile explodes on death and hurts the player", main.player.hp < 100.0, "hp %.0f" % main.player.hp)
	Game.god_mode = true

	var em: Node = await _spawn(["empowered", "empowered"], Vector3(-8, 0.1, 15))
	_check("empowered tiers stack hp + damage", em.max_hp > base.max_hp * 1.5 and em.damage_mult > 1.3)

	var b: Node = await _spawn(["berserk"], Vector3(-4, 0.1, 15))
	var s0: float = b.current_speed_mult()
	b.hp = b.max_hp * 0.3
	_check("berserk speeds up under half hp", b.current_speed_mult() > s0 * 1.3)
	print("\n==== ELITE TESTS: %d failed ====" % failures)
	return failures
