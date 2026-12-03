extends "res://scripts/tests/test_net_common.gd"
## Co-op combat from clients, through real weapon input: every weapon kills a host enemy with kill credit,
## coin ricochet, core, rocket jump (owner only, no friendly fire), ghosts of projectiles on other peers,
## parry of a host-spawned enemy projectile, grapple pull, Knuckleblaster launch + guard break, projectile boost.
## Each client works in its own lane; the host runs a service loop (spawns, queries) until every client is done.

const SCRIPTS := {
	"husk": preload("res://scripts/enemies/husk.gd"),
	"shield": preload("res://scripts/enemies/shieldbearer.gd"),
}
const PROJ := "res://scripts/combat/projectile.gd"

var kills := []
var ghosts := {}            # script file names of ghost nodes seen on this peer
var _rq := 0
var base := Vector3.ZERO
var lane := Vector3.ZERO

func scenario(_st: int) -> int:
	hold_director()
	Events.enemy_killed.connect(func(e, info): kills.append({"id": Net.net_id_of(e), "peer": int(info.get("peer", -1))}))
	get_tree().physics_frame.connect(_scan_ghosts)
	await wait_until(func(): return Game.players.size() == nclients + 1, 10.0)
	await secs(0.5)
	if is_host():
		send({"base": Game.player.global_position})
		Game.player.global_position += Vector3(0, 0, 4)
		await _host_loop()
	else:
		var m: Array = await wait_msgs("base", 1, 10.0)
		if m.is_empty():
			check("base received", false)
			return failures
		base = m[0]["base"]
		lane = base + Vector3((index - (nclients - 1) * 0.5) * 7.0, 0.0, 0.0)
		Game.god_mode = true
		await _client_run()
	return failures

func _scan_ghosts() -> void:
	for g in get_tree().get_nodes_in_group("net_ghost"):
		var s: Script = g.get_script()
		if s:
			ghosts[s.resource_path.get_file().get_basename()] = true

# ================================================================ host
func _host_loop() -> void:
	var done := {}
	var shots := {}         # projectile net id -> {"owned": bool, "peer": int}
	var hp0: float = Game.player.hp
	var t := 0.0
	while msgs("done").size() < nclients and t < 150.0:
		for m in inbox():
			if m.has("req") and not done.has(m["req"]):
				done[m["req"]] = true
				_serve(m, shots)
			elif m.has("q") and not done.has(m["q"]):
				done[m["q"]] = true
				_query(m, shots)
		for id in shots:
			var p: Node = Net.get_entity(int(id))
			if p and p.player_owned and not shots[id]["owned"]:
				shots[id] = {"owned": true, "peer": p.owner_peer}
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	check("host player untouched by client explosions", absf(Game.player.hp - hp0) < 0.01, "%.1f -> %.1f" % [hp0, Game.player.hp])
	var seen := ghosts.keys()
	for k in ["rocket", "nail", "coin", "core"]:
		check("host saw a ghost of client %s" % k, ghosts.has(k), str(seen))
	for m in msgs("done"):
		check("client %d reported 0 failures" % int(m["done"]), int(m["fail"]) == 0)
	for e in live_enemies():
		e.die({"source": "test"})

func _serve(m: Dictionary, shots: Dictionary) -> void:
	if m["kind"] == "shot":
		var from: Vector3 = m["pos"]
		var to: Vector3 = m["at"]
		var p: Node = Net.spawn(PROJ, {"velocity": (to - from).normalized() * 9.0, "damage": 15.0, "position": from}, get_tree().current_scene)
		var id := Net.net_id_of(p)
		shots[id] = {"owned": false, "peer": 0}
		send({"rep": m["req"], "id": id})
		return
	if m["kind"] == "clear":      # leftovers in that client's lane
		for e in live_enemies():
			if absf(e.global_position.x - (m["pos"] as Vector3).x) < 3.5:
				e.die({"source": "test"})
		send({"rep": m["req"]})
		return
	var e: Node = director().spawn_enemy(SCRIPTS[m["kind"]], m["pos"])
	e.set("speed", 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	send({"rep": m["req"], "id": Net.net_id_of(e)})

func _query(m: Dictionary, shots: Dictionary) -> void:
	var r := {"rep": m["q"]}
	var id := int(m["id"])
	if shots.has(id):
		r.merge(shots[id])
	var e: Node = Net.get_entity(id)
	if e:
		r["pos"] = e.global_position
		for k in ["hp", "max_hp", "dead", "_shield_down"]:
			if k in e:
				r[k] = e.get(k)
	send(r)

# ================================================================ client helpers
func _ask(msg: Dictionary) -> Dictionary:
	_rq += 1
	var key := "%d:%d" % [index, _rq]
	msg[("q" if msg.has("id") else "req")] = key
	send(msg)
	await wait_until(func(): return inbox().any(func(m): return m.get("rep") == key), 6.0)
	for m in inbox():
		if m.get("rep") == key:
			return m
	return {}

func _target(kind: String, dist := 11.0) -> Node:
	var r := await _ask({"kind": kind, "pos": lane + Vector3(0, 0.3, -dist)})
	if r.is_empty():
		return null
	await wait_until(func(): return Net.get_entity(int(r["id"])) != null, 4.0)
	return Net.get_entity(int(r["id"]))

func _host_state(e: Node) -> Dictionary:
	return await _ask({"id": Net.net_id_of(e)})

func _place() -> void:
	await _ask({"kind": "clear", "pos": lane})
	var p: Player = Game.player
	for a in ["fire", "alt_fire", "punch"]:
		Input.action_release(a)
	p.global_position = lane
	p.velocity = Vector3.ZERO
	await secs(0.25)

func _aim(e: Node) -> void:
	if is_instance_valid(e):
		Game.player.look_at_point(e.global_position + Vector3.UP * 1.0)

func _killed_by_me(id: int) -> bool:
	return kills.any(func(k): return k["id"] == id and k["peer"] == Net.local_id())

func _tap(action: String) -> void:
	Input.action_press(action)
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release(action)

## Fire `action` at a fresh husk until the host confirms the kill (credited to me).
func _kill_with(label: String, slot: int, variant: int, action: String, hold := false, every := 0.3) -> void:
	await _place()
	var w = Game.player.weapons
	w._switch_to(slot)
	w.weapons[slot].set_variant(variant)
	var e := await _target("husk")
	if e == null:
		check(label + ": target spawned", false)
		return
	var id := Net.net_id_of(e)
	await secs(0.5)
	var t := 0.0
	while t < 8.0 and not _killed_by_me(id):
		_aim(e)
		if hold:
			Input.action_press(action)
		else:
			await _tap(action)
		await secs(every)
		t += every
	Input.action_release(action)
	check(label + " kills a host enemy, credited to me", _killed_by_me(id))

# ================================================================ client scenario
func _client_run() -> void:
	var w = Game.player.weapons
	w.all_variants = true
	for id in ["nailgun", "railcannon", "rocket"]:
		w.unlock(id)
	await _kill_with("revolver", 0, 0, "fire")
	await _kill_with("shotgun", 1, 0, "fire", false, 1.0)
	await _kill_with("nailgun", 2, 0, "fire", true, 0.1)
	await _kill_with("railcannon", 3, 0, "fire", false, 1.0)
	await _kill_with("rocket", 4, 0, "fire", false, 1.0)
	await _kill_with("shotgun core", 1, 0, "alt_fire", false, 1.4)
	await _coin()
	await _rocket_jump()
	await _no_friendly_fire()
	await _parry()
	await _grapple()
	await _knuckle()
	await _boost()

func _coin() -> void:
	await _place()
	var w = Game.player.weapons
	w._switch_to(0)
	w.weapons[0].set_variant(1)
	var e := await _target("husk", 9.0)
	if e == null:
		return
	var id := Net.net_id_of(e)
	await secs(0.5)
	for attempt in 4:
		if _killed_by_me(id):
			break
		_aim(e)
		await _tap("alt_fire")
		await secs(0.3)
		var coins := get_tree().get_nodes_in_group("coin").filter(func(c): return is_instance_valid(c) and not c.used)
		if coins.is_empty():
			continue
		Game.player.look_at_point(coins[0].global_position)
		await _tap("fire")
		await wait_until(func(): return _killed_by_me(id), 1.5)
	check("coin ricochet kills a host enemy, credited to me", _killed_by_me(id))

func _rocket_jump() -> void:
	await _place()
	var w = Game.player.weapons
	w._switch_to(4)
	w.weapons[4].set_variant(0)
	await secs(0.6)
	Game.player.look_at_point(Game.player.global_position + Vector3(0, -5, -0.3))
	var vy := 0.0
	await _tap("fire")
	for i in 30:
		await get_tree().physics_frame
		vy = maxf(vy, Game.player.velocity.y)
	check("rocket jump knocks the shooter", vy > 3.0, "vy %.1f" % vy)

func _no_friendly_fire() -> void:
	var hp: Node = player_of(1)
	if hp == null:
		check("host player visible", false)
		return
	Explosion.explode(hp.global_position, 5.0, 200.0, 40.0, 25.0, "rocket")
	await secs(0.3)

func _parry() -> void:
	await _place()
	Game.player.arms.switch_arm(0)
	var e := await _target("husk", 12.0)
	if e == null:
		return
	var id := Net.net_id_of(e)
	var eye: Vector3 = Game.player.camera.global_position
	var r := await _ask({"kind": "shot", "pos": e.global_position + Vector3(0, 1.2, 2.0), "at": eye})
	var pid := int(r.get("id", 0))
	var ok := await wait_until(func(): return Net.get_entity(pid) != null, 3.0)
	check("enemy projectile replicated to me", ok)
	var punched := false
	var t := 0.0
	while t < 4.0 and not punched:
		var p: Node = Net.get_entity(pid)
		if p == null:
			break
		Game.player.look_at_point(p.global_position)
		if p.global_position.distance_to(Game.player.camera.global_position) < 3.0:
			_aim(e)
			Game.player.arms.try_punch_now()
			await wait_until(func(): return not is_instance_valid(p) or p.player_owned, 0.3)
			punched = is_instance_valid(p) and p.player_owned
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	check("parried the projectile locally", punched)
	await secs(0.3)
	var s := await _ask({"id": pid})
	check("host copy reflected, owned by me", bool(s.get("owned", false)) and int(s.get("peer", 0)) == Net.local_id(), str(s))
	await wait_until(func(): return _killed_by_me(id), 3.0)
	var hs := await _host_state(e) if is_instance_valid(e) else {"dead": true}
	check("reflected shot hurt the target", _killed_by_me(id) or float(hs.get("hp", 1e9)) < float(hs.get("max_hp", 0.0)), str(hs))

func _grapple() -> void:
	await _place()
	var e := await _target("husk", 14.0)
	if e == null:
		return
	await secs(0.4)
	var s0 := await _host_state(e)
	_aim(e)
	Game.player.arms.grapple_cd = 0.0
	Game.player.arms.fire_grapple()
	await secs(1.2)
	var s1 := await _host_state(e)
	var d0: float = (s0.get("pos", Vector3.ZERO) as Vector3).distance_to(lane)
	var d1: float = (s1.get("pos", Vector3.ZERO) as Vector3).distance_to(lane)
	check("grapple pulls the host enemy toward me", d1 < d0 - 3.0, "%.1f -> %.1f" % [d0, d1])

func _knuckle() -> void:
	await _place()
	Game.player.arms.switch_arm(1)
	var e := await _target("husk", 2.2)
	if e == null:
		return
	await secs(0.7)
	var s0 := await _host_state(e)
	_aim(e)
	Game.player.arms.try_punch_now()
	await secs(0.5)
	var s1: Dictionary = await _host_state(e) if is_instance_valid(e) else {"dead": true}
	var moved: bool = s1.has("pos") and (s1["pos"] as Vector3).distance_to(s0["pos"]) > 0.8
	check("knuckleblaster launches/hurts the host enemy", bool(s1.get("dead", false)) or moved
		or float(s1.get("hp", 1e9)) < float(s0.get("hp", 0.0)), "%s -> %s" % [s0, s1])
	# guard break
	await _place()
	var sb := await _target("shield", 2.4)
	if sb == null:
		return
	await secs(1.0)
	_aim(sb)
	Game.player.arms.try_punch_now()
	await secs(0.4)
	var s2: Dictionary = await _host_state(sb) if is_instance_valid(sb) else {"dead": true}
	check("knuckleblaster breaks the host shieldbearer's guard", bool(s2.get("dead", false)) or float(s2.get("_shield_down", 0.0)) > 0.0, str(s2))
	Game.player.arms.switch_arm(0)

func _boost() -> void:
	await _place()
	var w = Game.player.weapons
	w._switch_to(1)
	w.weapons[1].set_variant(0)
	var e := await _target("husk", 7.0)
	if e == null:
		return
	await secs(0.8)
	var s0 := await _host_state(e)
	Game.player.look_at_point(Game.player.global_position + Vector3(0, 30, -5))   # shotgun into the sky
	await _tap("fire")
	_aim(e)
	Game.player.arms.try_punch_now()
	await secs(0.6)
	var s1: Dictionary = await _host_state(e) if is_instance_valid(e) else {"dead": true}
	check("projectile boost hurts the host enemy", bool(s1.get("dead", false)) or float(s1.get("hp", 1e9)) < float(s0.get("hp", 0.0)), "%s -> %s" % [s0.get("hp"), s1.get("hp")])
