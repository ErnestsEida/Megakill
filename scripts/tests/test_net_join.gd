extends "res://scripts/tests/test_net_common.gd"
## Join: every peer is in the game with the same seed/map, sees every other player, pings flow.

func scenario(_st: int) -> int:
	var total := nclients + 1
	check("in_game on every peer", Net.in_game and Net.is_online())
	var ok := await wait_until(func(): return Game.players.size() == total, 10.0)
	check("Game.players has every player", ok, "%d/%d" % [Game.players.size(), total])
	check("exactly one local player", Game.players.filter(func(p): return not p.is_remote).size() == 1)
	check("local player is Game.player", Game.player != null and not Game.player.is_remote and Game.player.owner_peer == Net.local_id())
	var peers := {}
	for p in Game.players:
		peers[p.owner_peer] = true
	check("one player per peer", peers.size() == total and peers.has(1))
	for p in remote_players():
		var has_body: bool = p.avatar != null and is_instance_valid(p.avatar)
		check("remote %d has an avatar/placeholder" % p.owner_peer, has_body)
		check("remote %d is not collidable" % p.owner_peer, p.collision_layer == 0)
	# distinct slots / colours
	var slots := {}
	for id in Net.players:
		slots[Net.slot_of(id)] = true
	check("distinct slots", slots.size() == total)
	# same run on every peer
	if is_host():
		send({"seed": Run.seed_value, "map": Run.map_index, "diff": Run.difficulty})
	else:
		var m: Array = await wait_msgs("seed", 1, 10.0)
		check("host seed received", m.size() > 0)
		if m.size() > 0:
			check("same seed as host", int(m[0]["seed"]) == Run.seed_value, "%s vs %d" % [m[0]["seed"], Run.seed_value])
			check("same map as host", int(m[0]["map"]) == Run.map_index)
			check("same difficulty as host", int(m[0]["diff"]) == Run.difficulty)
	var probe: int = Net.local_id() if not is_host() else Net.players.keys().filter(func(k): return k != 1)[0]
	ok = await wait_until(func(): return Net.ping_ms(probe) >= 0.0, 5.0)
	check("ping measured", ok)
	check("game is never paused online", not get_tree().paused and Engine.time_scale == 1.0)
	return failures
