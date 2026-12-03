extends "res://scripts/tests/test_net_common.gd"
## Sync: player transforms stream to every peer; host enemies appear as puppets with matching ids/positions.

const HUSK := preload("res://scripts/enemies/husk.gd")
const DRONE := preload("res://scripts/enemies/drone.gd")

func scenario(_st: int) -> int:
	hold_director()
	await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	await secs(0.5)
	# --- players: every peer parks its own player at a known spot and reports it
	var me: Node = Game.player
	var spot: Vector3 = me.global_position + Vector3(2.0 * (index + 1 if not is_host() else 0), 0, 3.0)
	me.global_position = spot
	me.velocity = Vector3.ZERO
	await secs(0.6)
	send({"pos": [me.global_position.x, me.global_position.y, me.global_position.z]})
	var reports: Array = await wait_msgs("pos", nclients, 10.0)
	check("got every player's position report", reports.size() >= nclients, str(reports.size()))
	for m in reports:
		var want := Vector3(m["pos"][0], m["pos"][1], m["pos"][2])
		var p: Node = player_of(int(m["_from"]))
		if p == null:
			check("puppet exists for %d" % m["_from"], false)
			continue
		var ok := await wait_until(func(): return p.global_position.distance_to(want) < 1.0, 3.0)
		check("puppet %d tracks its owner" % m["_from"], ok, "off by %.2f m" % p.global_position.distance_to(want))
	# --- puppet moves smoothly: owner walks in a line, observers sample
	if is_host():
		var t0: Vector3 = me.global_position
		for i in 40:
			me.global_position = t0 + Vector3(0.15 * i, 0, 0)
			await get_tree().physics_frame
		send({"walked": [me.global_position.x, me.global_position.z]})
	else:
		var m: Array = await wait_msgs("walked", 1, 10.0)
		var hp: Node = player_of(1)
		if m.size() > 0 and hp:
			var want := Vector3(m[0]["walked"][0], hp.global_position.y, m[0]["walked"][1])
			var ok := await wait_until(func(): return Vector2(hp.global_position.x, hp.global_position.z).distance_to(Vector2(want.x, want.z)) < 0.5, 3.0)
			check("host puppet follows a walk", ok)
	# --- enemies: host spawns, clients must see the same ids at about the same place
	if is_host():
		var base: Vector3 = me.global_position + Vector3(0, 0, -12)
		for i in 4:
			director().spawn_enemy(HUSK, base + Vector3(i * 3.0, 0.5, 0))
		director().spawn_enemy(DRONE, base + Vector3(0, 5, -4))
		await secs(1.0)
		var ids := []
		for e in live_enemies():
			check("host enemy registered", Net.net_id_of(e) > 0)
			ids.append(Net.net_id_of(e))
		send({"enemies": ids})
		await secs(1.0)
		var pos := {}
		for e in live_enemies():
			pos[str(Net.net_id_of(e))] = [e.global_position.x, e.global_position.y, e.global_position.z, e.hp]
		send({"enemy_pos": pos})
	else:
		var m: Array = await wait_msgs("enemies", 1, 15.0)
		check("enemy list received", m.size() > 0)
		if m.size() > 0:
			var want: Array = m[0]["enemies"]
			var ok := await wait_until(func(): return _ids().size() == want.size(), 5.0)
			check("same number of enemies as host", ok, "%d vs %d" % [_ids().size(), want.size()])
			for id in want:
				var e: Node = Net.get_entity(int(id))
				check("puppet %d exists" % id, e != null and is_instance_valid(e) and Net.is_puppet(e))
		var mp: Array = await wait_msgs("enemy_pos", 1, 10.0)
		if mp.size() > 0:
			await secs(0.25)   # interpolation delay
			for id in mp[0]["enemy_pos"]:
				var e: Node = Net.get_entity(int(id))
				var v: Array = mp[0]["enemy_pos"][id]
				if e:
					var d: float = e.global_position.distance_to(Vector3(v[0], v[1], v[2]))
					check("puppet %s near host position" % id, d < 4.0, "%.2f m" % d)
					check("puppet %s hp matches" % id, absf(e.hp - float(v[3])) < 0.01)
		check("no locally simulated enemies on a client", live_enemies().all(func(e): return Net.is_puppet(e)))
	return failures

func _ids() -> Array:
	return live_enemies().map(func(e): return Net.net_id_of(e))
