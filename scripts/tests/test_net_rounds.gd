extends "res://scripts/tests/test_net_common.gd"
## Rounds: the host's director drives rounds 1-5 (host kills everything fast); clients mirror round start/clear,
## everyone picks an upgrade (host waits for all), the portal moves every peer to map 2, round 6 starts everywhere.

func scenario(st: int) -> int:
	if not Game.has_meta("net_rounds_seen"):
		Game.set_meta("net_rounds_seen", [])
	Events.round_started.connect(func(n): (Game.get_meta("net_rounds_seen") as Array).append(n))
	if st == 1:
		return await _stage_map1()
	return await _stage_map2()

func _killer() -> void:
	while is_inside_tree():
		if is_host() and director().state == "fighting":
			kill_all_enemies()
		await secs(0.25)

func _stage_map1() -> int:
	check("director idle on clients until the host says so", is_host() or director().state in ["idle", "breather"])
	_killer()
	var ok := await wait_until(func(): return director().state == "upgrade", 150.0)
	check("reached the round-5 upgrade", ok, "round %d state %s" % [Run.round, director().state])
	check("round is 5", Run.round == 5, str(Run.round))
	var seen: Array = Game.get_meta("net_rounds_seen")
	check("saw round_started 1..5", seen == [1, 2, 3, 4, 5], str(seen))
	if not is_host():
		check("client never spawned enemies itself", live_enemies().all(func(e): return Net.is_puppet(e)))
	ok = await wait_until(func(): return director().upgrade_screen != null, 5.0)
	check("upgrade screen opened", ok)
	if is_host():
		director().upgrade_screen.pick(0)
		await secs(0.6)
		check("host waits for teammates' picks", director().state == "upgrade", director().state)
	else:
		await secs(1.5)
		if director().upgrade_screen:
			director().upgrade_screen.pick(0)
	ok = await wait_until(func(): return director().state == "portal", 10.0)
	check("portal opened after everyone picked", ok, director().state)
	check("every peer took one upgrade", Run.upgrades_taken.size() == 1, str(Run.upgrades_taken))
	set_stage(2)
	if is_host():
		await secs(0.5)
		var portal: Node = director().portal
		check("portal exists on host", portal != null)
		if portal and portal.has_method("enter"):
			portal.enter()
		else:
			Run.next_map()
	await secs(30.0)
	check("map change happened", false)
	return failures

func _stage_map2() -> int:
	check("now on map 2", Run.map_index == 1, str(Run.map_index))
	check("still in the co-op game", Net.in_game and Net.is_online())
	var ok := await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	check("every player rebuilt on the new map", ok, str(Game.players.size()))
	ok = await wait_until(func(): return Run.round == 6 and director().state == "fighting", 20.0)
	check("round 6 started after the map change", ok, "round %d %s" % [Run.round, director().state])
	if is_host():
		send({"enemies_q": director().remaining()})
	else:
		var m: Array = await wait_msgs("enemies_q", 1, 5.0)
		check("client knows how many enemies remain", m.size() > 0 and director().remaining() > 0, str(director().remaining()))
	kill_all_enemies()
	return failures
