extends Node
## META tests: difficulty, style points, portal shop, high scores, daily seed, practice room.
## --suite=meta (runs on the normal game scene; changes scenes, phase kept in Game meta).

var main: Node3D
var failures := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[meta] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))

func _leave(next_phase: int) -> int:
	Game.set_meta("test_meta_phase", next_phase)
	Game.set_meta("test_meta_failures", failures)
	return -1

func run() -> int:
	var phase: int = Game.get_meta("test_meta_phase", 0)
	failures = Game.get_meta("test_meta_failures", 0)
	Game.god_mode = true
	await _frames(20)
	match phase:
		0: return await _phase_run()
		1: return await _phase_practice()
		2: return await _phase_daily()
		3: return await _phase_new_run()
	return failures

# ------------------------------------------------------------------ phase 0
func _phase_run() -> int:
	var d: Node = main.director
	d.paused_by_test = true
	_check("scores go to a test file under autotest", Run.SCORES_PATH != "user://scores.cfg", Run.SCORES_PATH)
	_check("5 difficulties", Run.DIFFICULTIES.size() == 5 and Run.difficulty_name(0) == "HARMLESS" and Run.difficulty_name(4) == "BRUTAL")
	_check("standard is the default", Run.difficulty == 2 and float(Run.diff("dmg")) == 1.0)
	Run.difficulty = 4
	d.start_round(3)
	d.queue.clear()
	var want := (1.0 + 2 * 0.02) * 1.8
	_check("brutal multiplies enemy damage", absf(Tuning.enemy_damage_mult - want) < 0.001, "%.3f vs %.3f" % [Tuning.enemy_damage_mult, want])
	_check("brutal raises enemy hp/speed", Tuning.enemy_hp_mult > 1.07 * 1.3 and Tuning.enemy_speed_mult > 1.0 * 1.19)
	_check("brutal elites act 6 rounds later", Run.elite_round(3) == 9)
	Run.difficulty = 0
	_check("harmless elites act 6 rounds earlier (clamped)", Run.elite_round(3) == 0)
	Run.difficulty = 2
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	d.state = "idle"

	# style points
	var sp0 := Run.style_points
	main.style.add("TEST", 500.0)
	await _frames(3)
	_check("style earned becomes shop currency", Run.style_points >= sp0 + 499.0, "%.0f -> %.0f" % [sp0, Run.style_points])

	# shop kiosk + UI
	d.open_shop()
	await _frames(5)
	var kiosks := get_tree().get_nodes_in_group("shop")
	_check("shop kiosk spawns near the portal spot", kiosks.size() == 1 and kiosks[0].global_position.distance_to(main.map.get_portal_position()) < 10.0)
	var kiosk: Node = kiosks[0] if kiosks.size() > 0 else null
	var floor_ok := false
	if kiosk:
		var q := PhysicsRayQueryParameters3D.create(kiosk.global_position + Vector3.UP, kiosk.global_position + Vector3.DOWN, Mk.LAYER_WORLD)
		floor_ok = not main.player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	_check("kiosk stands on the floor", floor_ok)
	var p: Player = main.player
	p.take_damage(0.0)
	p.hp = 40.0
	p.hard_damage = 20.0
	Run.style_points = 0.0
	var ui: Node = kiosk.open_ui() if kiosk else null
	await _frames(2)
	_check("shop pauses the game", get_tree().paused)
	_check("can't buy without points", ui != null and not ui.buy("patch") and p.hp == 40.0)
	Run.style_points = 100000.0
	_check("patch up heals + clears hard damage", ui.buy("patch") and p.hp == Tuning.max_hp and p.hard_damage == 0.0)
	var price0: int = ui.price("vitality")
	var mhp := Tuning.max_hp
	_check("vitality raises max HP", ui.buy("vitality") and Tuning.max_hp == mhp + 15.0)
	_check("prices rise after buying", ui.price("vitality") > price0, "%d -> %d" % [price0, ui.price("vitality")])
	var sw := Run.second_winds
	_check("second wind can be bought", ui.buy("secondwind") and Run.second_winds == sw + 1)
	var ups := Run.upgrades_taken.size()
	_check("arms dealer gives a weapon card", ui.buy("arms") and Run.upgrades_taken.size() == ups + 1)
	var pts := Run.style_points
	_check("extra upgrade opens the card screen", ui.buy("upgrade") and Run.style_points < pts)
	await _frames(3)
	var us: Node = null
	for c in main.get_children():
		if c.has_method("pick") and "offers" in c:
			us = c
	_check("upgrade screen is open over the shop", us != null)
	if us:
		us.pick(0)
	await _frames(3)
	_check("shop returns (paused) after picking", get_tree().paused and is_instance_valid(ui) and ui._root.visible)
	var visits := Run.shop_visits
	Run.shop_visits = visits + 2
	_check("later visits cost more", ui.price("patch") > ShopPriceProbe.price_at(visits))
	Run.shop_visits = visits
	ui.close()
	await _frames(2)
	_check("leaving the shop unpauses", not get_tree().paused)

	# high scores
	var path := Run.SCORES_PATH
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check("no scores yet", Run.load_scores(2).is_empty())
	var r1 := Run.submit_score({"round": 5, "kills": 40, "style": 3000.0, "difficulty": 2, "daily": false})
	var r2 := Run.submit_score({"round": 9, "kills": 80, "style": 8000.0, "difficulty": 2, "daily": false})
	var r3 := Run.submit_score({"round": 2, "kills": 10, "style": 500.0, "difficulty": 2, "daily": false})
	var list := Run.load_scores(2)
	_check("scores sorted best first", list.size() == 3 and int(list[0]["round"]) == 9 and int(list[2]["round"]) == 2)
	_check("submit returns rank", r1 == 0 and r2 == 0 and r3 == 2, "%d %d %d" % [r1, r2, r3])
	for i in 12:
		Run.submit_score({"round": 1, "kills": i, "style": 0.0, "difficulty": 2, "daily": false})
	_check("board keeps top 10", Run.load_scores(2).size() == 10)
	_check("difficulties have separate boards", Run.load_scores(4).is_empty())
	_check("brutal scores more than harmless", Run.score_of({"round": 5, "difficulty": 4}) > Run.score_of({"round": 5, "difficulty": 0}))
	Run.submit_score({"round": 3, "kills": 5, "style": 0.0, "difficulty": 2, "daily": true})
	_check("daily board is separate (today only)", Run.load_daily_scores(2).size() == 1)

	# seeded composition
	Run.rng.seed = 12345
	var a: Array = d.compose_round(8).map(func(t): return t["id"])
	Run.rng.seed = 12345
	var b: Array = d.compose_round(8).map(func(t): return t["id"])
	_check("same seed -> same round composition", a == b and a.size() > 0)
	_check("daily seed is stable per date", Run.daily_seed_for("2026-12-01") == Run.daily_seed_for("2026-12-01")
		and Run.daily_seed_for("2026-12-01") != Run.daily_seed_for("2026-12-02"))

	# death -> run over with score + rank
	Game.god_mode = false
	Run.second_winds = 0
	var got := [{}]
	Events.run_ended.connect(func(s): got[0] = s, CONNECT_ONE_SHOT)
	p.take_damage(9999.0, Vector3.ZERO, "test")
	await _secs(1.4)
	_check("run end stats carry score + board rank", got[0].has("score") and got[0].has("rank") and int(got[0]["score"]) > 0, str(got[0].get("score", "?")))
	var ro := false
	for c in main.get_children():
		if c.get_script() == main.RUN_OVER:
			ro = true
	_check("run-over screen shown", ro)
	Run.start_practice()
	return _leave(1)

# ------------------------------------------------------------------ phase 1: practice
func _phase_practice() -> int:
	_check("practice flag set", Run.practice and Run.active)
	_check("practice map loaded", main.map.map_name == "PRACTICE ROOM")
	await _secs(3.0)
	_check("no rounds in practice", main.director.state == "idle" and get_tree().get_nodes_in_group("enemy").is_empty())
	var pp: Node = main.practice_panel
	_check("practice panel exists", pp != null)
	pp.toggle(true)
	_check("panel pauses the game", get_tree().paused)
	pp.toggle(false)
	var es: Array = pp.spawn("husk", 2, ["giant"])
	await _frames(5)
	_check("panel spawns enemies with elite mods", es.size() == 2 and es.all(func(e): return is_instance_valid(e) and "giant" in e.elite_mods))
	var bosses := EnemyRegistry.bosses_available()
	if bosses.size() > 0:
		var bs: Array = pp.spawn(bosses[0]["id"], 1, [])
		await _frames(5)
		_check("panel spawns bosses", bs.size() == 1 and is_instance_valid(bs[0]) and bs[0].is_boss)
	pp.clear_enemies()
	await _frames(5)
	_check("clear removes all enemies", get_tree().get_nodes_in_group("enemy").is_empty())
	pp.unlock_all()
	_check("unlock all weapons", main.player.weapons.WEAPON_IDS.all(func(id): return main.player.weapons.is_unlocked(id)))
	Game.god_mode = false
	main.player.take_damage(9999.0, Vector3.ZERO, "test")
	await _secs(1.5)
	_check("practice death revives (no run over)", not main.player.dead and main.player.hp == Tuning.max_hp)
	pp.start_round(3)
	await _frames(5)
	_check("practice can start a test round", main.director.state == "fighting" and Run.round == 3)
	pp.clear_enemies()
	Run.start_daily(2)
	return _leave(2)

# ------------------------------------------------------------------ phase 2: daily
func _phase_daily() -> int:
	_check("daily run active", Run.daily and not Run.practice and Run.active)
	_check("daily seed = today's seed", Run.seed_value == Run.daily_seed_for(Time.get_date_string_from_system()))
	_check("daily uses standard difficulty", Run.difficulty == 2)
	_check("daily run on the first map with rounds", main.map.map_name != "PRACTICE ROOM" and main.director.state != "idle")
	Run.start_new_run({"difficulty": 3})
	return _leave(3)

func _phase_new_run() -> int:
	_check("start_new_run picks the difficulty", Run.difficulty == 3 and not Run.daily and not Run.practice)
	_check("violent heals less", Tuning.blood_heal_per_damage < 10.0 * 0.9)
	Run.difficulty = 2
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Run.SCORES_PATH))
	Game.set_meta("test_meta_phase", 0)
	print("\n==== META TESTS: %d failed ====" % failures)
	return failures

class ShopPriceProbe:
	static func price_at(visits: int) -> int:
		var keep := Run.shop_visits
		Run.shop_visits = visits
		var p := preload("res://scripts/run/shop_ui.gd").price("patch")
		Run.shop_visits = keep
		return p
