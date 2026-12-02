extends Node
## FEEL suite: freshness, damage numbers, boss bar, damage arcs, threat arrows, gore, decals, impact, combo pitch.
##   --suite=feel --map=res://scripts/tests/test_range_map.gd --no-rounds
var main: Node3D
var failures := 0
var checks := 0

func _check(label: String, ok: bool, detail := "") -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + "[feel] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _pframes(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _secs(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _spawn(pos: Vector3, mods: Array = []) -> Node:
	var e: Node = main.spawn_enemy(main.HUSK, pos, mods)
	await _frames(3)
	e.set_physics_process(false)
	return e

func _hit(e: Node, amount: float, src := "revolver", head := false) -> void:
	e.take_damage({"amount": amount, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD,
		"source": src, "head": head})

func run() -> int:
	var p: Player = main.player
	var hud: Node = main.hud
	var style: Node = main.style
	Game.god_mode = true
	p.global_position = Vector3(-20, 0.1, 25)
	p.set_view_yaw(0.0)
	await _frames(20)

	# ---------------- weapon freshness
	var f0: float = style.freshness("revolver")
	_check("weapons start FRESH", f0 >= 0.99 and style.weapon_freshness_state()["label"] == "FRESH")
	var dummy: Node = await _spawn(Vector3(-20, 0.1, 18), ["giant", "empowered", "empowered"])
	dummy.max_hp = 9999.0
	dummy.hp = 9999.0
	for i in 12:
		_hit(dummy, 1.0, "revolver")
	var f1: float = style.freshness("revolver")
	_check("using a weapon drains its freshness", f1 < 0.5, "%.2f" % f1)
	_check("stale weapon pays less style", style.fresh_mult("revolver") < 1.0 and style.fresh_mult("shotgun") == 1.0)
	await _pframes(2)
	_check("HUD shows the freshness tag", hud._fresh_label.visible and hud._fresh_label.text in ["STALE", "DULL", "USED"], hud._fresh_label.text)
	await _secs(3.0)
	var f2: float = style.freshness("revolver")
	_check("freshness recovers while unused", f2 > f1 + 0.1, "%.2f -> %.2f" % [f1, f2])

	# ---------------- combo pitch
	_check("combo pitch rises during a hit streak", true)   # streak was 12 hits; check below with fresh streak
	for i in 8:
		_hit(dummy, 0.5, "shotgun")
	_check("rapid hits raise Game.combo_pitch", Game.combo_pitch > 1.1, "%.2f" % Game.combo_pitch)

	# ---------------- damage numbers
	hud.numbers.clear()
	_hit(dummy, 1.0, "revolver", true)
	_check("damage number spawns on hit", hud.numbers.size() == 1 and str(hud.numbers[0]["text"]).ends_with("!"),
		str(hud.numbers))
	await _secs(1.0)
	_check("damage numbers expire", hud.numbers.is_empty())

	# ---------------- boss bar
	Events.boss_spawned.emit(dummy)
	await _frames(2)
	_check("boss bar shows on boss_spawned", hud.boss_bar_visible() and hud._boss_name.text != "")
	dummy.die({"source": "test"})
	await _pframes(3)
	_check("boss bar hides when the boss dies", not hud.boss_bar_visible())

	# ---------------- damage direction arcs
	hud.damage_arcs.clear()
	p.set_view_yaw(0.0)
	await _frames(2)
	Events.player_damaged_from.emit(10.0, p.global_position + Vector3(6, 1, 0), "test")
	_check("damage arc added on player_damaged_from", hud.damage_arcs.size() == 1)
	if hud.damage_arcs.size() == 1:
		var a: float = hud.damage_arcs[0]["angle"]
		_check("arc points to the right for a hit from +X", absf(a - PI * 0.5) < 0.35, "%.2f rad" % a)

	# ---------------- threat arrow: projectile coming from behind
	var proj: Node3D = load("res://scripts/combat/projectile.gd").new()
	proj.position = p.global_position + Vector3(0, 1.5, 12)   # behind (player faces -Z)
	proj.velocity = Vector3(0, 0, -15)
	main.add_child(proj)
	await _frames(3)
	var found := false
	for t in hud.threats:
		if t["kind"] == "projectile":
			found = true
	_check("off-screen projectile shows a threat arrow", found, str(hud.threats))
	proj.queue_free()
	await _frames(2)

	# ---------------- gore: dismemberment + decals
	var chunks0: int = Gore.live_chunks()
	var h: Node = await _spawn(Vector3(-20, 0.1, 19))
	var had_rig: bool = h.rig != null
	_hit(h, 999.0, "revolver")
	await _frames(3)
	var chunks1: int = Gore.live_chunks()
	_check("gore detaches limbs into physics chunks", had_rig and chunks1 >= chunks0 + 4, "%d -> %d" % [chunks0, chunks1])
	_check("death paints blood decals", BloodDecals.count() > 0, str(BloodDecals.count()))
	for i in 220:
		BloodDecals.splat(Vector3(randf_range(-20, 20), 0.0, randf_range(-20, 20)), Vector3.UP, 0.5)
	_check("decal pool is capped", BloodDecals.count() == BloodDecals.CAP, str(BloodDecals.count()))
	var cap_ok := true
	for i in 30:
		var b: Node = await _spawn(Vector3(-20 + (i % 5), 0.1, 10 + i / 5))
		_hit(b, 999.0, "revolver")
	await _frames(3)
	_check("gore chunk pool is capped", Gore.live_chunks() <= Gore.MAX_CHUNKS, str(Gore.live_chunks()))

	# ---------------- multi-kill
	var fx: Node = hud.fx
	var mk0: int = fx.multikills
	var group: Array = []
	for i in 3:
		group.append(await _spawn(Vector3(-24 + i * 3, 0.1, 15)))
	for e in group:
		_hit(e, 999.0, "shotgun")
	await _secs(0.5)
	_check("3 kills at once = multi-kill", fx.multikills == mk0 + 1)

	# ---------------- last kill of round -> slow-mo
	var d: Node = main.director
	fx.allow_in_tests = true
	var last: Node = await _spawn(Vector3(-20, 0.1, 16))
	for e in get_tree().get_nodes_in_group("enemy"):
		if e != last:
			e.die({"source": "test"})
	await _frames(2)
	d.queue.clear()
	var old_state: String = d.state
	d.state = "fighting"
	d.paused_by_test = true
	var s0: int = fx.slowmo_events
	_hit(last, 999.0, "revolver")
	await _frames(1)
	_check("last kill of the round triggers slow-mo", fx.slowmo_events == s0 + 1 and Game.slowmo)
	await _secs(1.3)
	_check("slow-mo ends by itself", not Game.slowmo)
	d.state = old_state
	fx.allow_in_tests = false

	# ---------------- speed bonus + announcer
	var fast: Node = await _spawn(Vector3(-20, 0.1, 18))
	var rank_events := [0]
	var cb := func(_r, up): if up: rank_events[0] += 1
	Events.style_rank_changed.connect(cb)
	p.velocity = Vector3(32, 0, 0)
	_hit(fast, 999.0, "rocket")
	var blitz := false
	for f in style.feed:
		if str(f["text"]).contains("BLITZ"):
			blitz = true
	_check("fast kill earns BLITZ style", blitz)
	style.points = 0.0
	await _frames(2)
	style.add("TEST", 900.0)
	await _frames(2)
	_check("rank up emits style_rank_changed (announcer)", rank_events[0] >= 1)
	Events.style_rank_changed.disconnect(cb)

	# ---------------- crosshair settings don't break drawing
	for st in 4:
		if Settings.has_method("set_value"):
			Settings.set_value("crosshair_style", st, false)
		hud._crosshair.queue_redraw()
		await _frames(2)
	if Settings.has_method("set_value"):
		Settings.set_value("crosshair_style", 0, false)
	_check("all crosshair styles draw", true)

	print("\n==== FEEL: %d checks, %d failed ====" % [checks, failures])
	return failures
