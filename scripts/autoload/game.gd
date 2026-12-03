extends Node
## Global game state: input map, time scale (hitstop / slow-mo), restart, debug toggles.
## Run progression (round, map, upgrades) lives in the Run autoload.

var god_mode := false
var slowmo := false
var checkpoint_reached := false
var checkpoint_transform := Transform3D.IDENTITY

# run stats (reset each attempt)
var run_time := 0.0
var kills := 0
var timer_running := false

var player: Node = null       # the LOCAL player
var players: Array = []       # every Player node in the scene (local + remote puppets)
var combo_pitch := 1.0         # hit-sound pitch, raised by the style meter during kill streaks
var map: Node = null          # current MapBase (set by main.gd)
var autotest := false
var autotest_phase := 0

var _hitstop_end_ms := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	autotest = "--autotest" in OS.get_cmdline_user_args()
	_setup_inputs()
	Events.enemy_killed.connect(func(_e, _i): kills += 1)

func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	if Net.is_online():
		# co-op: time must flow at the same rate on every peer (no hitstop / slow-mo / pause)
		Engine.time_scale = 1.0
		if get_tree().paused:
			get_tree().paused = false
		if timer_running:
			run_time += delta
		return
	if now < _hitstop_end_ms:
		Engine.time_scale = 0.02
	else:
		Engine.time_scale = 0.3 if slowmo else 1.0
	if timer_running and not get_tree().paused:
		run_time += delta * Engine.time_scale

func hitstop(seconds: float) -> void:
	if seconds <= 0.0 or autotest or Net.is_online():
		return
	_hitstop_end_ms = max(_hitstop_end_ms, Time.get_ticks_msec() + int(seconds * 1000.0))

## Restart = new run from round 1 on the first map (roguelite semantics).
## Kept for compatibility with the pause menu / old tests.
func restart() -> void:
	_hitstop_end_ms = 0
	Engine.time_scale = 1.0
	run_time = 0.0
	kills = 0
	timer_running = false
	if Run.active:
		Run.restart_run()
	else:
		get_tree().paused = false
		get_tree().reload_current_scene()

func full_restart() -> void:
	checkpoint_reached = false
	restart()

func set_checkpoint(xf: Transform3D) -> void:
	checkpoint_reached = true
	checkpoint_transform = xf

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		if get_tree().paused:
			return   # upgrade screen / menus handle their own keys
		restart()
	elif Net.is_online() and event.is_action_pressed("debug_god"):
		return   # no cheats in co-op
	elif event.is_action_pressed("debug_god"):
		god_mode = not god_mode
		Events.hud_message.emit("GOD MODE " + ("ON" if god_mode else "OFF"), 1.5)
	elif event.is_action_pressed("debug_slowmo") and not Net.is_online():
		slowmo = not slowmo
		Events.hud_message.emit("SLOW-MO " + ("ON" if slowmo else "OFF"), 1.5)

# ---------------------------------------------------------------- input map
func _setup_inputs() -> void:
	_key("move_forward", [KEY_W])
	_key("move_back", [KEY_S])
	_key("move_left", [KEY_A])
	_key("move_right", [KEY_D])
	_key("jump", [KEY_SPACE])
	_key("dash", [KEY_SHIFT])
	_key("slide", [KEY_CTRL, KEY_C])
	_key("punch", [KEY_F])
	_key("grapple", [KEY_E])
	_key("switch_arm", [KEY_G])
	_key("restart", [KEY_R])
	_key("pause", [KEY_ESCAPE])
	_key("debug_overlay", [KEY_F1])
	_key("debug_god", [KEY_F2])
	_key("debug_spawn", [KEY_F3])
	_key("debug_slowmo", [KEY_F4])
	_key("practice_panel", [KEY_TAB])
	_key("weapon_1", [KEY_1])
	_key("weapon_2", [KEY_2])
	_key("weapon_3", [KEY_3])
	_key("weapon_4", [KEY_4])
	_key("weapon_5", [KEY_5])
	_mouse("weapon_next", MOUSE_BUTTON_WHEEL_DOWN)
	_mouse("weapon_prev", MOUSE_BUTTON_WHEEL_UP)
	_mouse("fire", MOUSE_BUTTON_LEFT)
	_mouse("alt_fire", MOUSE_BUTTON_RIGHT)

func _key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)

func _mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
