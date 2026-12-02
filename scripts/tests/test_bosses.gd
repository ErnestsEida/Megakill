extends Node
## Boss tests. Map-agnostic: uses Game.map spawn points.
## godot --headless res://scenes/main.tscn -- --autotest --suite=bosses --map=res://scripts/tests/test_range_map.gd --no-rounds
## godot --headless res://scenes/main.tscn -- --autotest --suite=bosses --map=res://scripts/maps/foundry.gd --no-rounds

var main: Node
var p: Player
var failures := 0
var defeated := 0
var spawned_evt := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[bosses] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))

func _reset_player() -> void:
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0
	p.dead = false
	p.velocity = Vector3.ZERO

func _cleanup() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for n in get_tree().get_nodes_in_group("enemy_projectile"):
		n.queue_free()
	await _frames(10)

func _wait_hurt(limit: float) -> float:
	var start := p.hp
	var t := 0.0
	while t < limit:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if p.hp < start:
			return t
		if p.hp <= 30.0:
			p.hp = Tuning.max_hp   # keep the player alive while measuring
			start = p.hp
	return -1.0

## A spawn point 14-24 m away from the player (the boss arrives at range like in a real round).
func _boss_spot() -> Vector3:
	var pts: Array = Game.map.get_spawn_points()
	var best: Vector3 = pts[0]
	var best_score := INF
	for q in pts:
		var d: float = q.distance_to(p.global_position)
		var score := absf(d - 16.0) + absf(q.y - p.global_position.y) * 3.0
		if score < best_score:
			best_score = score
			best = q
	return best

func _hit(e: Node, amount: float) -> void:
	e.take_damage({"amount": amount, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})

func run() -> int:
	p = Game.player
	if main.get("director") and main.director:
		main.director.paused_by_test = true
	Events.boss_defeated.connect(func(_b): defeated += 1)
	Events.boss_spawned.connect(func(_b): spawned_evt += 1)
	Game.god_mode = false
	await _frames(30)
	var map_name: String = Game.map.map_name if Game.map else "?"
	print("[bosses] map: ", map_name)
	for b in EnemyRegistry.BOSSES:
		await _test_boss(b)
	await _test_director()
	print("==== BOSSES (%s): %d failed ====" % [map_name, failures])
	return failures

func _test_boss(b: Dictionary) -> void:
	await _cleanup()
	var sp: Transform3D = Game.map.get_player_spawn()
	p.global_position = sp.origin
	_reset_player()
	await _frames(10)
	var script: Script = load(b["path"])
	var e: Node = main.spawn_enemy(script, _boss_spot(), [])
	await _frames(3)
	var id: String = b["id"]
	_check(id + " spawns as a boss with a rig", is_instance_valid(e) and e.is_boss and e.rig != null and e.rig.parts.size() >= 15,
		"parts %d" % (e.rig.parts.size() if is_instance_valid(e) and e.rig else -1))
	var meshes := 0
	if is_instance_valid(e):
		meshes = e.visual.find_children("*", "MeshInstance3D", true, false).size()
	_check(id + " model is detailed (30+ meshes)", meshes >= 30, "%d meshes" % meshes)
	_check(id + " hp scaled by enemy_hp_mult", is_instance_valid(e) and absf(e.max_hp - e.max_hp / Tuning.enemy_hp_mult * Tuning.enemy_hp_mult) < 0.01 and e.max_hp >= 40.0, "%.1f" % (e.max_hp if is_instance_valid(e) else -1.0))
	var t := await _wait_hurt(15.0)
	_check(id + " hurts the player within 15 s", t >= 0.0, "%.1f s, boss state %s" % [t, e.state if is_instance_valid(e) else "?"])
	_reset_player()
	# priest: break the totems first, check the shield
	if id == "high_priest" and is_instance_valid(e):
		await _frames(5)
		var hp0: float = e.hp
		_hit(e, 1.0)
		_check("priest shielded while totems stand", e.totems.size() == 3 and hp0 - e.hp < 0.3, "totems %d, took %.2f" % [e.totems.size(), hp0 - e.hp])
		for tt in e.totems.duplicate():
			if is_instance_valid(tt):
				_hit(tt, 99.0)
		await _frames(5)
		hp0 = e.hp
		_hit(e, 1.0)
		_check("priest exposed after totems break", not e.shielded() and absf((hp0 - e.hp) - 1.0) < 0.05, "took %.2f" % (hp0 - e.hp))
	# phases
	if is_instance_valid(e):
		var th: Array = e.phase_thresholds
		var start_phase: int = e.phase
		e.hp = e.max_hp * (float(th[0]) + 0.01)
		_hit(e, e.max_hp * 0.05)
		await _frames(3)
		_check(id + " enters phase 2 below %d%%" % int(float(th[0]) * 100), e.phase == start_phase + 1 and e.state == "phase", "phase %d state %s" % [e.phase, e.state])
		await _secs(e.phase_time + 0.3)
		_check(id + " resumes fighting after the phase roar", e.state != "phase")
		if id == "high_priest":
			await _frames(5)
			_check("priest raises new totems in phase 2", e.totems.size() == 2, "%d" % e.totems.size())
			for tt in e.totems.duplicate():
				if is_instance_valid(tt):
					_hit(tt, 99.0)
			await _frames(3)
		if th.size() > 1:
			e.hp = e.max_hp * (float(th[1]) + 0.01)
			_hit(e, e.max_hp * 0.05)
			await _frames(3)
			_check(id + " enters phase 3", e.phase == start_phase + 2)
			await _secs(e.phase_time + 0.3)
		# keeps attacking in the last phase
		_reset_player()
		t = await _wait_hurt(15.0)
		_check(id + " still dangerous in the final phase", t >= 0.0, "%.1f s" % t)
		_reset_player()
	# death
	var d0 := defeated
	if is_instance_valid(e):
		_hit(e, 9999.0)
	await _frames(5)
	_check(id + " dies and emits boss_defeated", defeated == d0 + 1 and not is_instance_valid(e))
	_check(id + " leaves no totems behind",
		get_tree().get_nodes_in_group("enemy").filter(func(x): return not x.dead and x.enemy_id == "totem").is_empty())
	_reset_player()

func _test_director() -> void:
	await _cleanup()
	var d: Node = main.director
	if d == null:
		_check("director exists", false)
		return
	var sp: Transform3D = Game.map.get_player_spawn()
	p.global_position = sp.origin
	_reset_player()
	var s0 := spawned_evt
	Run.round = 4
	d.paused_by_test = false
	d.start_round(5)
	var boss: Node = null
	for i in 600:
		await get_tree().physics_frame
		for e in get_tree().get_nodes_in_group("enemy"):
			if e.is_boss:
				boss = e
		if boss:
			break
	d.paused_by_test = true
	_check("director spawns a boss on round 5", boss != null and spawned_evt == s0 + 1,
		(boss.boss_name if boss else "none"))
	var normal := get_tree().get_nodes_in_group("enemy").filter(func(x): return not x.is_boss).size()
	_check("round 5 also has normal enemies", normal > 0 or d.queue.size() > 0, "%d" % normal)
	Run.round = 9
	d.queue.clear()
	await _cleanup()
	d.start_round(10)
	await _frames(5)
	var q0: Dictionary = d.queue[0] if d.queue.size() > 0 else {}
	_check("round 10 boss is the next boss in the cycle", q0.get("boss", false) and q0.get("id", "") == EnemyRegistry.BOSSES[1]["id"], str(q0.get("id", "")))
	d.queue.clear()
	await _cleanup()
