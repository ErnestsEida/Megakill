extends "res://scripts/tests/test_net_common.gd"
## Combat: client hits reach the host (premultiplied, credited), deaths replicate with kill credit everywhere,
## and enemy hits on a remote player land on that player's own machine.

const HUSK := preload("res://scripts/enemies/husk.gd")

var kills := []

func scenario(_st: int) -> int:
	hold_director()
	Events.enemy_killed.connect(func(e, info): kills.append({"id": Net.net_id_of(e), "peer": int(info.get("peer", -1)), "local": bool(info.get("local", false))}))
	await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	await secs(0.5)
	# host spawns one target per client, far from everyone
	if is_host():
		var ids := []
		for i in nclients:
			var e: Node = director().spawn_enemy(HUSK, Game.player.global_position + Vector3(i * 4.0 - 4.0, 0.5, -15))
			e.set("speed", 0.0)
			ids.append(0)
		await secs(0.6)
		ids = live_enemies().map(func(e): return Net.net_id_of(e))
		send({"targets": ids})
	var targets: Array = []
	if is_host():
		targets = live_enemies().map(func(e): return Net.net_id_of(e))
	else:
		var m: Array = await wait_msgs("targets", 1, 10.0)
		check("targets received", m.size() > 0)
		if m.is_empty():
			return failures
		targets = m[0]["targets"]
		await wait_until(func(): return targets.all(func(id): return Net.get_entity(int(id)) != null), 5.0)
	# --- partial hit from each client on its own target
	if not is_host():
		var e: Node = Net.get_entity(int(targets[index]))
		check("own target exists", e != null)
		if e == null:
			return failures
		var hp0: float = e.max_hp
		e.take_damage({"amount": hp0 * 0.25, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})
		check("client predicts the hit locally", e.hp < hp0)
		send({"hit": int(targets[index]), "hp0": hp0})
		var ok := await wait_until(func(): return msgs("host_hp").any(func(m): return int(m["id"]) == int(targets[index])), 5.0)
		check("host confirmed damage", ok)
		if ok:
			var hm: Dictionary = msgs("host_hp").filter(func(m): return int(m["id"]) == int(targets[index]))[0]
			check("host hp dropped by the client's hit", float(hm["hp"]) < hp0 and float(hm["hp"]) > 0.0, "%s/%s" % [hm["hp"], hp0])
			await secs(0.4)
			check("puppet hp converges to host hp", absf(e.hp - float(hm["hp"])) < 1.0, "%.1f vs %s" % [e.hp, hm["hp"]])
		# --- kill it
		e.take_damage({"amount": 99999.0, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})
		ok = await wait_until(func(): return kills.any(func(k): return k["id"] == int(targets[index])), 5.0)
		check("own kill replicated back", ok)
		if ok:
			var k: Dictionary = kills.filter(func(k): return k["id"] == int(targets[index]))[0]
			check("kill credited to me", k["peer"] == Net.local_id(), str(k))
			check("kill marked local", k["local"])
	else:
		var hits: Array = await wait_msgs("hit", nclients, 10.0)
		await secs(0.3)
		for m in hits:
			var e: Node = Net.get_entity(int(m["hit"]))
			send({"host_hp": true, "id": int(m["hit"]), "hp": e.hp if e else -1.0})
	# everyone: every target died exactly once, credited to the right peer
	var ok2 := await wait_until(func(): return targets.all(func(id): return kills.any(func(k): return k["id"] == int(id))), 10.0)
	check("every kill seen on this peer", ok2, "%d/%d" % [kills.size(), targets.size()])
	var credited := kills.filter(func(k): return k["peer"] > 1).size()
	check("kills credited to clients", credited == targets.size(), str(kills))
	check("no double kill events", kills.size() == targets.size())
	if is_host():
		check("kills are not local on the host", kills.all(func(k): return not k["local"]))
	await secs(0.5)
	check("no enemies left", live_enemies().is_empty())
	# --- enemy damage to a remote player goes to its owner
	if is_host():
		await wait_msgs("hurt_ready", nclients, 10.0)
		for p in remote_players():
			p.take_damage(20.0)
		var acks: Array = await wait_msgs("hurt", nclients, 5.0)
		check("every client took the forwarded damage", acks.size() == nclients and acks.all(func(m): return m["hurt"]))
	else:
		var hp0: float = Game.player.hp
		send({"hurt_ready": true})
		var ok := await wait_until(func(): return Game.player.hp < hp0 - 5.0, 5.0)
		check("damage from host landed on my player", ok, "%.1f -> %.1f" % [hp0, Game.player.hp])
		send({"hurt": ok})
	return failures
