extends Node
## Shared harness for the LAN co-op tests (scripts/tests/test_net_*.gd). Each process of tools/net_test.sh runs
## one scene with:  --autotest --suite=net_<x> --net-role=host|client --net-index=i --net-clients=N --net-port=P
## Stage 0 (offline scene): host() / join() and wait for the lobby, the host calls Net.start_game -> scene reloads.
## Stage 1+ (co-op scene): the subclass's scenario(stage) runs. It returns -1 if it changed the scene itself.
## At the end clients report "done" to the host, and the host waits for every client before exiting.

var main: Node
var failures := 0
var role := "host"
var index := 0
var nclients := 1

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--net-role="):
			role = a.substr(11)
		elif a.begins_with("--net-index="):
			index = int(a.substr(12))
		elif a.begins_with("--net-clients="):
			nclients = int(a.substr(14))

func is_host() -> bool:
	return role == "host"

func tag() -> String:
	return "[host]" if is_host() else "[c%d]" % index

func check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + tag() + " " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func secs(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout

func wait_until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return cond.call()

# ---------------------------------------------------------------- message inbox (survives scene reloads)
func _ready() -> void:
	if not Game.has_meta("net_inbox"):
		Game.set_meta("net_inbox", [])
	Net.test_message.connect(_on_msg)

func _on_msg(from: int, msg: Dictionary) -> void:
	var box: Array = Game.get_meta("net_inbox")
	var m := msg.duplicate()
	m["_from"] = from
	box.append(m)

func inbox() -> Array:
	return Game.get_meta("net_inbox", [])

## Messages that contain key `k`.
func msgs(k: String) -> Array:
	return inbox().filter(func(m): return m.has(k))

func wait_msgs(k: String, count: int, timeout: float) -> Array:
	await wait_until(func(): return msgs(k).size() >= count, timeout)
	return msgs(k)

func send(msg: Dictionary) -> void:
	Net.test_msg(msg)

func stage() -> int:
	return int(Game.get_meta("net_stage", 0))

func set_stage(s: int) -> void:
	Game.set_meta("net_stage", s)

# ---------------------------------------------------------------- entry
func run() -> int:
	if not Net.in_game:
		await _connect_stage()
		return -1
	var st := stage()
	if st == 0:
		st = 1
		set_stage(1)
	var r: int = await scenario(st)
	if r == -1:
		return -1
	await finish()
	return failures

func _connect_stage() -> void:
	Game.set_meta("net_inbox", [])
	set_stage(0)
	if is_host():
		var err := Net.host("Host")
		check("host() opens the server", err == OK, error_string(err))
		var ok := await wait_until(func(): return Net.players.size() == nclients + 1, 30.0)
		check("all %d clients joined the lobby" % nclients, ok, "players=%d" % Net.players.size())
		await secs(0.3)
		Net.start_game({"difficulty": 1})
	else:
		var joined := false
		for attempt in 30:
			if Net.join("127.0.0.1", "Client%d" % index) == OK:
				if await wait_until(func(): return Net.players.has(Net.local_id()), 3.0):
					joined = true
					break
			Net.leave()
			await secs(0.5)
		check("joined the host", joined)
		await wait_until(func(): return Net.in_game, 40.0)
	await secs(30.0)   # the scene change normally frees this node long before; safety net
	check("game started", false, "no scene change")
	get_tree().quit(1)

## Default end: clients report done, the host waits for all of them (so it doesn't drop them mid-test).
func finish() -> void:
	if is_host():
		var ok := await wait_until(func(): return msgs("done").size() >= _expected_done(), 60.0)
		check("all clients finished", ok, "%d/%d" % [msgs("done").size(), _expected_done()])
		await secs(0.3)
	else:
		send({"done": index, "fail": failures})
		await secs(0.5)

func _expected_done() -> int:
	return nclients

## Override.
func scenario(_stage: int) -> int:
	return failures

# ---------------------------------------------------------------- helpers
func remote_players() -> Array:
	return Game.players.filter(func(p): return is_instance_valid(p) and p.is_remote)

func player_of(peer: int) -> Node:
	for p in Game.players:
		if is_instance_valid(p) and p.owner_peer == peer:
			return p
	return null

func live_enemies() -> Array:
	return get_tree().get_nodes_in_group("enemy").filter(func(e): return is_instance_valid(e) and not e.dead)

func director() -> Node:
	return main.director

## Host: stop the round director from spawning on its own (scripted tests).
func hold_director() -> void:
	if is_host():
		director().paused_by_test = true

func kill_all_enemies() -> void:
	for e in live_enemies():
		e.take_damage({"amount": 99999.0, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})
