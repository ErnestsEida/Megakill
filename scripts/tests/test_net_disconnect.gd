extends "res://scripts/tests/test_net_common.gd"
## Disconnect: (3+ players) the last client leaves mid-game -> everyone drops its player, the run goes on.
## Then the host leaves -> every client gets session_ended("host_left") and stays alive.

var end_reason := ""

func scenario(_st: int) -> int:
	Net.session_ended.connect(func(r): end_reason = r)
	await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	await secs(0.5)
	var leaver := nclients - 1 if nclients >= 2 else -1
	if leaver >= 0:
		if not is_host() and index == leaver:
			send({"leaving": Net.local_id()})
			await secs(0.3)
			Net.leave()
			check("left cleanly", not Net.is_online() and not Net.in_game)
			check("leaving is silent", end_reason == "" and Net.last_end_reason == "left", end_reason)
			return failures
		var m: Array = await wait_msgs("leaving", 1, 10.0)
		var gone := int(m[0]["leaving"]) if m.size() > 0 else -1
		var ok := await wait_until(func(): return player_of(gone) == null and not Net.players.has(gone), 8.0)
		check("the leaver's player was removed", ok)
		check("player list shrank", Game.players.size() == nclients, str(Game.players.size()))
		check("still in the game", Net.in_game and Run.active)
		if is_host():
			# the game goes on: enemies still find targets
			var e: Node = director().spawn_enemy(load("res://scripts/enemies/husk.gd"), Game.player.global_position + Vector3(0, 0.5, -10))
			await secs(1.5)
			check("enemies target a remaining player", is_instance_valid(e.get("player")) and e.get("player") in Game.players)
	# --- host leaves
	if is_host():
		var expected := nclients - (1 if leaver >= 0 else 0)
		await wait_msgs("ready_for_host_leave", expected, 10.0)
		await secs(0.3)
		Net.leave()
		await secs(0.5)
		return failures
	send({"ready_for_host_leave": true})
	var ok2 := await wait_until(func(): return end_reason != "", 15.0)
	check("client got session_ended", ok2)
	check("reason is host_left", end_reason == "host_left", end_reason)
	check("client is offline again", not Net.is_online() and not Net.in_game)
	await secs(0.5)
	check("client process still alive", is_inside_tree())
	return failures

func finish() -> void:
	pass
