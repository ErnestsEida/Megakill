extends Node
## Dev tool: renders screenshots for visual checks.  godot res://scenes/main.tscn -- --shots
var main: Node3D

func _ready() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shot_%s.png" % name)
	print("saved ", ProjectSettings.globalize_path("user://shot_%s.png" % name))

func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _run() -> void:
	var p: Player = main.player
	Game.god_mode = true
	main.director.paused_by_test = true
	await _wait(10)
	var sp: Transform3D = main.map.get_player_spawn()
	var fwd := -sp.basis.z
	var kinds := ["husk", "brute", "gunner", "shieldbearer", "bloater", "drone", "leaper", "summoner"]
	var mods := [[], ["giant", "burning"], ["armored"], [], ["volatile"], ["swift"], ["tiny", "frenzied"], ["shielded"]]
	for i in kinds.size():
		var sc: Script = EnemyRegistry.script_of(kinds[i])
		var off := sp.basis.x * (i % 4 - 1.5) * 3.5 + fwd * (9 + (i / 4) * 6)
		main.spawn_enemy(sc, sp.origin + off + (Vector3.UP * 4 if kinds[i] == "drone" else Vector3.ZERO), mods[i])
	await _wait(3)
	for e in get_tree().get_nodes_in_group("enemy"):
		e.set_physics_process(false)
	main.style.add("RICOSHOT", 500.0)
	p.weapons.unlock("rocket")
	p.weapons._switch_to(4)
	await _wait(20)
	await _shot("game")
	main.director.open_upgrade_screen()
	await _wait(20)
	await _shot("upgrade")
	get_tree().quit()
