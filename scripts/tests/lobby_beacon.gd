extends SceneTree
## Helper for test_lobby.gd: a separate process that advertises a fake host for a few seconds.
##   godot --headless --script res://scripts/tests/lobby_beacon.gd -- <name> <seconds>
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var host_name := args[0] if args.size() > 0 else "BEACON-PROC"
	var secs := float(args[1]) if args.size() > 1 else 6.0
	var d: Node = load("res://scripts/net/discovery.gd").new()
	root.add_child(d)
	d.advertise({"name": host_name, "players": 2, "max": 4, "version": "test-proc", "in_game": false, "port": 24565})
	create_timer(secs).timeout.connect(quit)
