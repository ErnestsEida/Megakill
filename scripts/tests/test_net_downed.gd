extends "res://scripts/tests/test_net_common.gd"
## Downed: a dead client is downed (not game over), a teammate standing next to them revives them;
## once every player is down the run ends on every peer.

var ended := 0

func scenario(_st: int) -> int:
	hold_director()
	Events.run_ended.connect(func(_s): ended += 1)
	await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	await secs(0.5)
	var victim_peer := 0
	if index == 0 and not is_host():
		Game.player.take_damage(99999.0, Vector3.ZERO, "void")
		await secs(0.2)
		check("I am downed", Game.player.dead and Game.player.downed)
		check("the run did not end", ended == 0 and Run.active)
		send({"downed": Net.local_id()})
		var ok := await wait_until(func(): return not Game.player.dead, 10.0)
		check("teammate revived me", ok)
		check("revived with health", Game.player.hp > 0.0, str(Game.player.hp))
		check("no longer downed", not Game.player.downed)
	elif is_host():
		var m: Array = await wait_msgs("downed", 1, 10.0)
		check("victim reported", m.size() > 0)
		if m.size() > 0:
			victim_peer = int(m[0]["downed"])
			var v: Node = player_of(victim_peer)
			var ok := await wait_until(func(): return v.dead and v.downed, 3.0)
			check("host sees the teammate downed", ok)
			await secs(1.0)
			check("not revived from far away", v.dead)
			Game.player.global_position = v.global_position + Vector3(1.0, 0, 0)
			Game.player.velocity = Vector3.ZERO
			ok = await wait_until(func(): return not v.dead, 6.0)
			check("standing next to them revives them", ok)
	else:
		var ok := await wait_until(func(): return msgs("downed").size() > 0, 10.0)
		check("saw a downed teammate report", ok)
	# --- everyone goes down -> run over everywhere
	await secs(1.5)
	if is_host():
		send({"all_die": true})
	else:
		await wait_msgs("all_die", 1, 15.0)
	await secs(0.3)
	Game.player.take_damage(99999.0, Vector3.ZERO, "void")
	var ok2 := await wait_until(func(): return ended > 0, 10.0)
	check("run ended on this peer once everyone was down", ok2)
	check("run_ended fired once", ended == 1, str(ended))
	return failures
