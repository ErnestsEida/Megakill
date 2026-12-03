extends "res://scripts/tests/test_net_common.gd"
## Co-op enemies: every enemy type + every boss spawned on the host shows up on each client as the same
## entity (script, elite mods); their projectiles / shells / orbs / shockwaves / explosions / telegraphs and
## boss phases / totems / music replicate; a client player gets hit (projectile on its own machine + a
## host-decided hit) and loses hp; kills replicate.

const D := "res://scripts/enemies/"
const TYPES := ["husk", "spitter", "drone", "brute", "leaper", "gunner", "bloater", "sentry", "phantom",
	"shieldbearer", "swarmer", "summoner", "mortar", "bosses/brute_king", "bosses/high_priest", "bosses/mirror"]

var _added := {}   # script path -> count of nodes added on this peer

func _count(n: Node) -> void:
	var s: Script = n.get_script()
	if s != null and s.resource_path != "":
		_added[s.resource_path] = int(_added.get(s.resource_path, 0)) + 1

func scenario(_st: int) -> int:
	hold_director()
	Game.god_mode = false
	get_tree().node_added.connect(_count)
	await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	await secs(0.5)
	var by_type := {}
	# ---------------------------------------------------------------- roster
	if is_host():
		var base: Vector3 = Game.player.global_position
		var roster := []
		for i in TYPES.size():
			var pos := base + Vector3((i % 8) * 4.5 - 16.0, 0.6, -28.0 - (i / 8) * 6.0)
			var e: Node = director().spawn_enemy(load(D + TYPES[i] + ".gd"), pos, ["volatile"] if TYPES[i] == "husk" else [])
			e.set_physics_process(false)   # frozen AI: the test drives the attacks itself
			by_type[TYPES[i]] = e
		# frozen enemies skip _physics_process, so keep feeding their snapshots by hand
		get_tree().physics_frame.connect(func():
			for e in live_enemies():
				if not e.is_physics_processing():
					e._net_queue_snapshot())
		await secs(1.0)
		for e in live_enemies():
			roster.append([Net.net_id_of(e), e.get_script().resource_path, e.elite_mods])
		send({"roster": roster})
		for t in by_type:
			by_type[t].player = Game.player
	else:
		var m: Array = await wait_msgs("roster", 1, 15.0)
		check("roster received", not m.is_empty())
		if m.is_empty():
			return failures
		var roster: Array = m[0]["roster"]
		await wait_until(func(): return roster.all(func(r): return Net.get_entity(int(r[0])) != null), 8.0)
		var same := 0
		var mods_ok := true
		for r in roster:
			var e := Net.get_entity(int(r[0]))
			if e != null and e.get_script().resource_path == r[1] and e.has_meta("net_puppet"):
				same += 1
				if e.elite_mods != r[2]:
					mods_ok = false
				for t in TYPES:
					if r[1] == D + t + ".gd":
						by_type[t] = e
		check("every host enemy exists here as the same puppet type", same == roster.size(), "%d/%d" % [same, roster.size()])
		check("elite mods replicated", mods_ok)
		check("all 13 enemies + 3 bosses present", by_type.size() == TYPES.size(), str(by_type.keys()))
		# (boss music: BossBase._ready runs on puppets too; autotest mutes it, so check the boss flag/bar path)
		check("bosses are bosses here", TYPES.filter(func(t): return t.begins_with("bosses/")).all(func(t): return by_type.has(t) and by_type[t].is_boss))
		var ex = by_type.get("husk")
		check("elite husk decorated (volatile)", ex != null and "volatile" in ex.elite_mods and ex.volatile)
	# ---------------------------------------------------------------- hazards + telegraphs
	if is_host():
		await wait_msgs("ready_hazards", nclients, 10.0)
		var tgt: Node = remote_players()[0] if not remote_players().is_empty() else Game.player
		for t in ["spitter", "mortar", "phantom", "drone", "gunner"]:
			by_type[t].player = tgt
		by_type["spitter"]._shoot()
		by_type["mortar"]._fire()
		by_type["phantom"]._fire()
		by_type["drone"]._fire()
		by_type["gunner"]._fire()
		by_type["brute"]._slam()
		var ph: Node = by_type["phantom"]
		var to: Vector3 = ph.global_position + Vector3(3.0, 0, 0)
		EnemyNet.event(ph, "_net_blink", [ph.global_position, to])
		ph._net_blink(ph.global_position, to)
		var pr: Node = by_type["bosses/high_priest"]
		pr._set_state("laser_windup")
		pr._start_laser()
		pr._raise_totems(2)
		var bk: Node = by_type["bosses/brute_king"]
		bk.ground_marker(bk.global_position + Vector3(0, 0, 3), 3.0, 2.0)
		bk._set_state("chase")
		bk.hp = bk.max_hp * 0.45
		bk.take_damage({"amount": 0.01, "point": bk.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})
		check("host boss entered phase 2", bk.phase >= 2)
		send({"hazards": true, "blink_to": to, "king_phase": bk.phase})
		await secs(0.5)
		check("totems spawned on host", pr.totems.size() >= 1)
		send({"host_totems": pr.totems.size()})
	else:
		send({"ready_hazards": index})
		var m: Array = await wait_msgs("hazards", 1, 10.0)
		check("hazards fired", not m.is_empty())
		await secs(1.0)
		for path in ["res://scripts/combat/projectile.gd", D + "homing_orb.gd", D + "mortar_shell.gd", "res://scripts/combat/shockwave.gd"]:
			check("replicated hazard: " + path.get_file(), int(_added.get(path, 0)) > 0, str(_added.get(path, 0)))
		if not m.is_empty():
			var ph: Node = by_type["phantom"]
			check("phantom teleport snapped here", ph.global_position.distance_to(m[0]["blink_to"]) < 1.0, str(ph.global_position))
			var pr: Node = by_type["bosses/high_priest"]
			check("priest laser telegraph visible here", pr._lasers != null and pr._lasers.visible, "state=%s inside=%s meshes=%d" % [pr.state, pr._lasers.is_inside_tree() if pr._lasers else false, pr._laser_meshes.size()])
			var ht: Array = await wait_msgs("host_totems", 1, 5.0)
			var want: int = int(ht[0]["host_totems"]) if not ht.is_empty() else 1
			var ok := await wait_until(func(): return pr.totems.size() == want and pr.shielded(), 4.0)
			check("priest totems replicated + shield bubble up", ok, "totems=%d host=%d" % [pr.totems.size(), want])
			var bk: Node = by_type["bosses/brute_king"]
			ok = await wait_until(func(): return bk.phase == int(m[0]["king_phase"]), 4.0)
			check("boss phase change replicated", ok, "%d vs %s" % [bk.phase, m[0]["king_phase"]])
	# ---------------------------------------------------------------- client parries a mortar shell
	if is_host():
		await wait_msgs("ready_parry", nclients, 10.0)
		var mo: Node = by_type["mortar"]
		mo.player = remote_players()[0]
		mo._fire()
		await wait_msgs("parried", 1, 8.0)
		var ok := await wait_until(func(): return get_tree().current_scene.get_children().any(
			func(n): return n.get_script() != null and n.get_script().resource_path == D + "mortar_shell.gd" and n.player_owned), 3.0)
		check("client parry reflected the host's mortar shell", ok)
	else:
		send({"ready_parry": index})
		if index == 0:
			var find := func(): return get_tree().current_scene.get_children().filter(func(n): return n.get_script() != null and n.get_script().resource_path == D + "mortar_shell.gd" and not n.player_owned)
			await wait_until(func(): return not find.call().is_empty(), 6.0)
			var sh: Array = find.call()
			check("mortar shell arrived for parry", not sh.is_empty())
			if not sh.is_empty():
				sh[-1].reflect(Vector3.UP)
			send({"parried": true})
	# ---------------------------------------------------------------- a client player gets hit
	if is_host():
		await wait_msgs("hurt_ready", nclients, 10.0)
		var sp: Node = by_type["spitter"]
		for p in remote_players():
			sp.global_position = p.global_position + Vector3(0, 0.5, -6.0)
			sp.look_at(p.global_position + Vector3(0, 0.5, 0), Vector3.UP)
			sp.player = p
			sp._shoot()
			await secs(0.1)
		await secs(1.5)
		for p in remote_players():
			EnemyNet.hurt(by_type["bosses/brute_king"], p, 10.0, "brute_king")
		send({"hurt_sent": true})
		await secs(1.0)
		send({"boom_ready": true})
		await secs(0.3)
		for p in remote_players():   # enemy explosion (host-simulated) on a remote player
			EnemyNet.explode(p.global_position + Vector3.UP * 0.5, 3.0, 0.0, 15.0, 2.0, "drone_blast")
		var acks: Array = await wait_msgs("hurt", nclients, 8.0)
		check("every client lost hp", acks.size() == nclients and acks.all(func(a): return a["hurt"]), str(acks))
	else:
		Game.player._invuln = 0.0
		var hp0: float = Game.player.hp
		send({"hurt_ready": index})
		var ok := await wait_until(func(): return Game.player.hp < hp0 - 1.0, 6.0)
		check("enemy projectile hit my player on my machine", ok, "%.1f -> %.1f" % [hp0, Game.player.hp])
		var hp1: float = Game.player.hp
		await wait_msgs("hurt_sent", 1, 8.0)
		ok = await wait_until(func(): return Game.player.hp < hp1 - 1.0, 4.0)
		check("host-decided hit landed on my player", ok, "%.1f -> %.1f" % [hp1, Game.player.hp])
		await wait_msgs("boom_ready", 1, 8.0)
		var hp2: float = Game.player.hp
		ok = await wait_until(func(): return Game.player.hp < hp2 - 1.0, 4.0)
		check("host enemy explosion hurt my player", ok, "%.1f -> %.1f" % [hp2, Game.player.hp])
		send({"hurt": Game.player.hp < hp0})
	# ---------------------------------------------------------------- kills replicate
	if is_host():
		await wait_msgs("kill_ready", nclients, 10.0)
		for i in 3:
			kill_all_enemies()
			await secs(0.4)
		send({"killed": true})
	else:
		send({"kill_ready": index})
		await wait_msgs("killed", 1, 10.0)
	var ok2 := await wait_until(func(): return live_enemies().is_empty(), 6.0)
	check("every enemy dead on this peer", ok2, "left=%d" % live_enemies().size())
	return failures
