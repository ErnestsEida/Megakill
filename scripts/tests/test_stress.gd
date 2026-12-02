extends Node
## Late-round stress: every enemy type + stacked elites fighting on a real map, killed in waves.
## --suite=stress --map=res://scripts/maps/foundry.gd
var main: Node3D
var failures := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[stress] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _secs(s: float) -> void:
	for i in int(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame

func run() -> int:
	Game.god_mode = true
	var d: Node = main.director
	d.paused_by_test = true
	await _secs(0.5)
	var seen := {}
	for n in [6, 12, 20, 30, 45]:
		Run.round = n - 1
		d.start_round(n)
		d.paused_by_test = false
		var peak := 0
		var elites := 0
		for t in 8:
			await _secs(1.0)
			for e in get_tree().get_nodes_in_group("enemy"):
				seen[e.enemy_id] = true
				if not e.elite_mods.is_empty():
					elites += 1
			peak = maxi(peak, get_tree().get_nodes_in_group("enemy").size())
		d.paused_by_test = true
		for e in get_tree().get_nodes_in_group("enemy"):
			e.take_damage({"amount": 9999.0, "point": e.global_position, "dir": Vector3.UP, "source": "revolver"})
		await _secs(0.5)
		for e in get_tree().get_nodes_in_group("enemy"):
			e.die({"source": "test"})
		d.queue.clear()
		_check("round %d ran (peak %d alive, %d elite-seconds)" % [n, peak, elites], peak > 0)
	_check("10+ enemy types appeared", seen.size() >= 10, ", ".join(seen.keys()))
	print("\n==== STRESS: %d failed ====" % failures)
	return failures
