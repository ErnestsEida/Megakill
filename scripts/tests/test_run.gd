extends Node
## RUN module tests: rounds, upgrades, portal/map change, death -> run over, second wind, restart.
## Usage: var t = load(this).new(); t.main = main; add_child(t); var f: int = await t.run()
## Returns failure count, or -1 when it triggered a scene change (the suite continues in the new scene;
## state is carried in Game meta "test_run_phase" / "test_run_failures").

var main: Node3D
var failures := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[run] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))

func _kill_all() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e) and not e.dead:
			e.die({"source": "test"})

## Kill everything until the round is no longer "fighting" (handles queued spawns).
func _clear_round(timeout := 30.0) -> void:
	var d: Node = main.director
	var t := 0.0
	while d.state == "fighting" and t < timeout:
		_kill_all()
		await _frames(6)
		t += 6.0 / Engine.physics_ticks_per_second

func _wait_state(st: String, timeout := 6.0) -> bool:
	var t := 0.0
	while main.director.state != st and t < timeout:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
	return main.director.state == st

func run() -> int:
	var phase: int = Game.get_meta("test_run_phase", 0)
	failures = Game.get_meta("test_run_failures", 0)
	Game.god_mode = true
	await _frames(20)
	match phase:
		0:
			return await _phase_rounds()
		1:
			return await _phase_after_portal()
		2:
			return await _phase_after_restart()
	return failures

func _leave(next_phase: int) -> int:
	Game.set_meta("test_run_phase", next_phase)
	Game.set_meta("test_run_failures", failures)
	return -1

# ------------------------------------------------------------------ phase 0
func _phase_rounds() -> int:
	var d: Node = main.director
	_check("run is active on direct load", Run.active and Game.map != null and Run.round == 0)
	_check("map has spawn points", main.map.get_spawn_points().size() > 0)
	_check("director waits before round 1", d.state == "breather")
	_check("round 1 starts", await _wait_state("fighting", 4.0) and Run.round == 1)
	await _secs(1.5)
	_check("round 1 spawns enemies", d.alive_count() > 0, "alive %d queued %d" % [d.alive_count(), d.queue.size()])
	var far_ok := true
	for e in get_tree().get_nodes_in_group("enemy"):
		if e.global_position.distance_to(main.player.global_position) < 5.0:
			far_ok = false
	_check("enemies don't spawn on top of the player", far_ok)
	var cleared := [0]
	Events.round_cleared.connect(func(_n): cleared[0] += 1)
	await _clear_round()
	_check("killing everything clears the round", cleared[0] == 1 and d.state == "breather")
	_check("round 2 follows after breather", await _wait_state("fighting", 5.0) and Run.round == 2)

	# composition scales
	var c1: Array = d.compose_round(1)
	var c12: Array = d.compose_round(12)
	_check("later rounds are bigger", c12.size() > c1.size(), "%d vs %d" % [c1.size(), c12.size()])
	var has_brute := false
	for i in 20:
		if d.compose_round(8).any(func(t): return t["id"] == "brute"):
			has_brute = true
	_check("brutes appear by round 8", has_brute)
	var early_brute := false
	for i in 20:
		if d.compose_round(2).any(func(t): return t["id"] == "brute"):
			early_brute = true
	_check("no brutes in round 2", not early_brute)

	# ---- round 5 -> upgrade screen
	await _clear_round()
	Run.round = 4
	d.breather_left = 0.0
	await _wait_state("fighting", 2.0)
	_check("jumped to round 5", Run.round == 5)
	_check("enemy hp scales with rounds", Tuning.enemy_hp_mult > 1.1, "%.2f" % Tuning.enemy_hp_mult)
	await _clear_round()
	await _secs(0.3)
	_check("round 5 clear opens upgrade screen", d.upgrade_screen != null and get_tree().paused)
	var offers: Array = d.upgrade_screen.offers if d.upgrade_screen else []
	var distinct := {}
	for o in offers:
		distinct[o] = true
	_check("3 distinct upgrade offers", offers.size() == 3 and distinct.size() == 3, str(offers))
	var picked_id: String = offers[0] if offers.size() > 0 else ""
	if d.upgrade_screen:
		d.upgrade_screen.pick(0)
	await get_tree().process_frame
	await _frames(2)
	_check("picking unpauses and records upgrade", not get_tree().paused and Run.stacks(picked_id) == 1, picked_id)
	_check("round 5: after upgrade -> portal opens", d.state == "portal" and get_tree().get_nodes_in_group("portal").size() == 1)
	_check("upgrade offers include a weapon unlock while weapons are locked",
		offers.any(func(o): return str(o).begins_with("unlock_")), str(offers))

	# upgrade effects
	var dmg0 := Run.damage_base
	Upgrades.apply("damage", main.player)
	await _frames(2)
	_check("Hollow Points raises damage", absf(Run.damage_base - dmg0 * 1.15) < 0.001 and Tuning.player_damage_mult >= dmg0 * 1.15 - 0.001,
		"%.3f" % Tuning.player_damage_mult)
	var hp0 := Tuning.max_hp
	Upgrades.apply("maxhp", main.player)
	_check("Iron Heart raises max HP", Tuning.max_hp == hp0 + 20.0)
	var st0 := Tuning.stamina_max
	Upgrades.apply("stamina", main.player)
	_check("Extra Gear adds a stamina pip", Tuning.stamina_max == st0 + 1.0 and main.player.stamina == Tuning.stamina_max)
	_check("weapon unlock offered only if weapon exists",
		Upgrades.is_eligible("unlock_nailgun", main.player) == ("nailgun" in main.player.weapons.WEAPON_IDS and not main.player.weapons.is_unlocked("nailgun")))
	for i in 3:
		Upgrades.apply("damage", main.player)
	Upgrades.apply("damage", main.player)
	_check("max stacks respected", not Upgrades.is_eligible("damage", main.player))
	var many := true
	for i in 30:
		var r: Array = Upgrades.roll(main.player, 3)
		if "damage" in r:
			many = false
	_check("maxed upgrades are never offered", many)
	_check("25+ upgrades defined", Upgrades.DEFS.size() >= 25, str(Upgrades.DEFS.size()))

	# ---- second wind
	Upgrades.apply("secondwind", main.player)
	Game.god_mode = false
	var ended := [0]
	Events.run_ended.connect(func(_s): ended[0] += 1)
	main.player.take_damage(9999.0, Vector3.ZERO, "test")
	await _frames(5)
	_check("second wind revives the player", not main.player.dead and main.player.hp > 0.0 and ended[0] == 0,
		"hp %.0f" % main.player.hp)
	Game.god_mode = true

	# ---- portal (opened after the round-5 upgrade)
	await _frames(5)
	var portals := get_tree().get_nodes_in_group("portal")
	_check("portal still open", portals.size() == 1 and d.state == "portal")
	_check("portal is at the map's portal position", portals.size() == 1 and portals[0].global_position.distance_to(main.map.get_portal_position()) < 0.1)
	Game.set_meta("test_run_upgrades", Run.upgrades_taken.size())
	Game.set_meta("test_run_dmg", Run.damage_base)
	if portals.size() == 1:
		_leave(1)   # the scene change frees this node mid-walk, so record the phase first
		# walk into it for real
		main.player.global_position = portals[0].global_position + Vector3(0, 0.2, 3.0)
		main.player.velocity = Vector3.ZERO
		main.player.look_at_point(portals[0].global_position + Vector3.UP * 1.8)
		Input.action_press("move_forward")
		await _secs(1.0)
		Input.action_release("move_forward")
		return _leave(1)
	return failures

# ------------------------------------------------------------------ phase 1 (new map)
func _phase_after_portal() -> int:
	var d: Node = main.director
	var n_maps := Run.map_paths().size()
	if n_maps > 1:
		_check("portal loads the next map", Run.map_index == 1 and Run.loop == 0, "map %d loop %d" % [Run.map_index, Run.loop])
	else:
		_check("portal wraps to map 0 with loop+1 (only 1 map exists)", Run.map_index == 0 and Run.loop == 1)
	_check("upgrades persist across maps", Run.upgrades_taken.size() == Game.get_meta("test_run_upgrades", -1)
		and absf(Run.damage_base - Game.get_meta("test_run_dmg", 0.0)) < 0.001)
	_check("new player gets boosted max HP", main.player.hp == Tuning.max_hp and Tuning.max_hp > 100.0, "%.0f" % main.player.hp)
	_check("next round is 6", await _wait_state("fighting", 4.0) and Run.round == 6)
	await _secs(1.0)
	_check("round 6 spawns enemies", d.remaining() > 0)

	# ---- death -> run over
	Game.god_mode = false
	Run.second_winds = 0
	main.player.take_damage(9999.0, Vector3.ZERO, "test")
	await _secs(1.5)
	var ro := false
	for c in main.get_children():
		if c.get_script() == main.RUN_OVER:
			ro = true
	_check("death shows the run-over screen", ro and main.player.dead)
	# R -> new run
	_leave(2)
	var ev := InputEventAction.new()
	ev.action = "restart"
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(3)
	return _leave(2)

# ------------------------------------------------------------------ phase 2 (fresh run)
func _phase_after_restart() -> int:
	_check("R on run-over starts a fresh run", Run.round <= 1 and Run.map_index == 0 and Run.loop == 0
		and Run.upgrades_taken.is_empty() and Tuning.max_hp == 100.0 and Run.damage_base == 1.0)
	_check("fresh run state is active", Run.active and not main.player.dead)
	Game.remove_meta("test_run_phase")
	return failures
