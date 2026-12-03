extends Node3D
## Game scene: builds the current map from Run state, spawns the player, HUD, style meter, menus
## and the RoundDirector. Loaded once per map (Run.next_map() reloads this scene).

const PLAYER := preload("res://scripts/player/player.gd")
const HUD := preload("res://scripts/ui/hud.gd")
const STYLE := preload("res://scripts/ui/style_meter.gd")
const MENUS := preload("res://scripts/ui/menus.gd")
const DIRECTOR := preload("res://scripts/run/round_director.gd")
const RUN_OVER := preload("res://scripts/run/run_over.gd")
const PRACTICE_PANEL := preload("res://scripts/run/practice_panel.gd")
const HUSK := preload("res://scripts/enemies/husk.gd")
const SPITTER := preload("res://scripts/enemies/spitter.gd")
const BRUTE := preload("res://scripts/enemies/brute.gd")
const DRONE := preload("res://scripts/enemies/drone.gd")
const NET_SESSION := preload("res://scripts/net/net_session.gd")

var map: Node3D
var level: Node3D            # alias of `map` for older code/tests
var player: Player
var style: Node
var hud: CanvasLayer
var director: Node
var practice_panel: Node = null
var net_session: Node = null   # LAN co-op only

func _ready() -> void:
	# Launched directly (F5 in the editor, autotest, --shots): start a run in place.
	if not Run.active:
		Run.reset_state()

	var map_path: String = Run.current_map_path()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			map_path = a.substr(6)   # dev/test override
	map = load(map_path).new()
	map.name = "Map"
	add_child(map)
	level = map
	Game.map = map

	player = PLAYER.new()
	player.name = "Player"
	var spawn: Transform3D = map.get_player_spawn()
	player.position = spawn.origin
	if Net.in_game:
		player.owner_peer = Net.local_id()
		player.player_name = Net.local_name
		player.position = NET_SESSION.spawn_offset(spawn, Net.slot_of(Net.local_id()))
	add_child(player)
	player.set_view_yaw(spawn.basis.get_euler().y)
	Run.apply_to_player(player)

	style = STYLE.new()
	style.name = "Style"
	add_child(style)
	Run.style = style

	director = DIRECTOR.new()
	director.name = "RoundDirector"
	director.map = map
	director.player = player
	add_child(director)

	hud = HUD.new()
	hud.player = player
	hud.style = style
	hud.director = director
	add_child(hud)

	var menus := MENUS.new()
	add_child(menus)

	if Net.in_game:
		net_session = NET_SESSION.new()
		net_session.main = self
		add_child(net_session)   # builds the remote players

	Events.run_ended.connect(_on_run_ended)
	Music.play(map.music_track, 1.5)
	Events.map_loaded.emit(map.map_name)
	if Run.practice:
		practice_panel = PRACTICE_PANEL.new()
		practice_panel.main = self
		add_child(practice_panel)
	elif Net.in_game:
		Net.report_scene_ready()
		if Net.is_host():
			net_session.start_when_ready(director)   # clients mirror the host's director
	elif "--no-rounds" not in OS.get_cmdline_user_args():
		director.begin()

	if "--shots" in OS.get_cmdline_user_args():
		var sh: Node = load("res://scripts/tests/shots.gd").new()
		sh.main = self
		add_child(sh)
	if Game.autotest:
		var t: Node = load("res://scripts/tests/autotest.gd").new()
		t.main = self
		add_child(t)

## Compatibility helper for tests / debug: spawns an enemy script at `pos` and returns it.
func spawn_enemy(script: Script, pos: Vector3, mods: Array = []) -> Node:
	return director.spawn_enemy(script, pos, mods)

func _on_run_ended(stats: Dictionary) -> void:
	await get_tree().create_timer(1.0).timeout
	if not is_inside_tree():
		return
	var ro := RUN_OVER.new()
	ro.stats = stats
	add_child(ro)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_spawn") and player != null:
		var pos := player.global_position - player.yaw_pivot.global_basis.z * 8.0 + Vector3.UP * 0.5
		var types := EnemyRegistry.available()
		var t: Dictionary = types.pick_random()
		spawn_enemy(load(t["path"]), pos + (Vector3.UP * 4.0 if t["flying"] else Vector3.ZERO))
