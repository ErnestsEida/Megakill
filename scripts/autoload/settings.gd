extends Node
## Player settings, persisted in user://settings.cfg and applied on startup / on every change.
## CONTRACT: get_value(key, default), set_value(key, v), apply(), save().
## Keys (see dev-docs/CONTRACTS_0.3.md):
##   gameplay: mouse_sens, fov, screen_shake (0..1.5), damage_numbers, show_speedometer, health_bars, difficulty (0..4, last pick)
##   audio:    master_volume, music_volume, sfx_volume (0..1)
##   crosshair: crosshair_style (0 cross, 1 dot, 2 circle, 3 cross+dot), crosshair_color (html), crosshair_size (0.5..2), crosshair_gap (0..20 px)
##   multiplayer: player_name (String, max 16 chars), player_color (html)
##   video:    fullscreen, vsync, shadows (0 off, 1 low, 2 high), ssao, glow, fog, render_scale (0.5..1), fps_cap (0 = off)
## Key bindings: REBINDABLE actions; saved in the [bindings] section, applied on top of Game's defaults.
##   get_bindings(action) -> Array[InputEvent], set_binding(action, slot, event) (swaps conflicts),
##   clear_binding(action, slot), reset_bindings(), event_label(event) -> String, action_label(action) -> String
## Graphics are applied live to every WorldEnvironment / DirectionalLight3D in the scene and to new ones as they appear.

signal changed(key: String, value: Variant)
signal bindings_changed

const PATH := "user://settings.cfg"
const SECTION := "settings"
const BIND_SECTION := "bindings"
const DEFAULTS := {
	"mouse_sens": 0.10,
	"fov": 105.0,
	"screen_shake": 1.0,
	"damage_numbers": true,
	"show_speedometer": true,
	"health_bars": true,
	"difficulty": 2,
	"master_volume": 0.8,
	"music_volume": 0.7,
	"sfx_volume": 0.9,
	"crosshair_style": 0,
	"crosshair_color": "#ffffff",
	"crosshair_size": 1.0,
	"crosshair_gap": 5.0,
	"fullscreen": false,
	"vsync": true,
	"shadows": 2,
	"ssao": true,
	"glow": true,
	"fog": true,
	"render_scale": 1.0,
	"fps_cap": 0,
	"player_name": "",           # empty = auto (OS user name or PLAYER)
	"player_color": "#e0201a",   # html colour of the player's visor / name tag
	"last_ip": "",               # last direct-IP join
}
const BUSES := {"master_volume": "Master", "music_volume": "Music", "sfx_volume": "SFX"}
const GRAPHICS_KEYS := ["shadows", "ssao", "glow", "fog", "render_scale", "fps_cap"]

## Rebindable actions in display order: [action, label, group]
const REBINDABLE := [
	["move_forward", "MOVE FORWARD", "MOVEMENT"],
	["move_back", "MOVE BACK", "MOVEMENT"],
	["move_left", "MOVE LEFT", "MOVEMENT"],
	["move_right", "MOVE RIGHT", "MOVEMENT"],
	["jump", "JUMP", "MOVEMENT"],
	["dash", "DASH", "MOVEMENT"],
	["slide", "SLIDE / SLAM", "MOVEMENT"],
	["fire", "FIRE", "COMBAT"],
	["alt_fire", "ALT FIRE", "COMBAT"],
	["punch", "PUNCH / PARRY", "COMBAT"],
	["grapple", "GRAPPLE", "COMBAT"],
	["switch_arm", "SWITCH ARM", "COMBAT"],
	["weapon_1", "REVOLVER", "WEAPONS"],
	["weapon_2", "SHOTGUN", "WEAPONS"],
	["weapon_3", "NAILGUN", "WEAPONS"],
	["weapon_4", "RAILCANNON", "WEAPONS"],
	["weapon_5", "ROCKET LAUNCHER", "WEAPONS"],
	["weapon_next", "NEXT WEAPON", "WEAPONS"],
	["weapon_prev", "PREVIOUS WEAPON", "WEAPONS"],
	["restart", "RESTART", "SYSTEM"],
	["pause", "PAUSE", "SYSTEM"],
]
const SLOTS := 2

var values := {}
var _default_bindings := {}   # action -> Array[String] descriptors, captured from Game's defaults
var _bindings := {}           # action -> Array[String] descriptors (always SLOTS long, "" = empty)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_capture_default_bindings()
	load_settings()
	apply()
	apply_bindings()
	# buses may be created by other autoloads (Music) during the same frame - apply again once all are ready
	apply.call_deferred()
	get_tree().node_added.connect(_on_node_added)

func get_value(key: String, default: Variant = null) -> Variant:
	if values.has(key):
		return values[key]
	return DEFAULTS.get(key, default)

func set_value(key: String, value: Variant, save_now := true) -> void:
	values[key] = value
	apply()
	if key in GRAPHICS_KEYS:
		apply_graphics()
	if save_now:
		save()
	changed.emit(key, value)

# ------------------------------------------------------------------ multiplayer identity
const NAME_MAX := 16
const PLAYER_COLORS := ["#e0201a", "#ff8a1e", "#ffd23a", "#4ce06a", "#2fd6e0", "#3a7bff", "#b45cff", "#ff5cc8"]

## Cleaned player name: settings value, else the OS user name, else "PLAYER".
func player_name() -> String:
	var n := clean_name(str(get_value("player_name", "")))
	if n == "":
		n = clean_name(OS.get_environment("USERNAME"))
	if n == "":
		n = clean_name(OS.get_environment("USER"))
	return n if n != "" else "PLAYER"

static func clean_name(n: String) -> String:
	var out := ""
	for ch in n.strip_edges():
		if ch.unicode_at(0) >= 32 and ch not in ["[", "]", "{", "}", "\\", "\""]:
			out += ch
	return out.substr(0, NAME_MAX).strip_edges()

func player_color() -> Color:
	return Color.from_string(str(get_value("player_color", "#e0201a")), Color(0.88, 0.13, 0.1))

func reset_to_defaults() -> void:
	values = DEFAULTS.duplicate()
	apply()
	apply_graphics()
	save()
	for k in DEFAULTS:
		changed.emit(k, values[k])

func load_settings() -> void:
	values = DEFAULTS.duplicate()
	_bindings = {}
	for a in _default_bindings:
		_bindings[a] = (_default_bindings[a] as Array).duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for k in DEFAULTS:
		if cfg.has_section_key(SECTION, k):
			var v: Variant = cfg.get_value(SECTION, k)
			# keep types sane if the file was hand-edited
			var dt := typeof(DEFAULTS[k])
			if typeof(v) == dt:
				values[k] = v
			elif dt == TYPE_FLOAT and typeof(v) == TYPE_INT:
				values[k] = float(v)
			elif dt == TYPE_INT and typeof(v) == TYPE_FLOAT:
				values[k] = int(v)
	if cfg.has_section(BIND_SECTION):
		for a in cfg.get_section_keys(BIND_SECTION):
			if not _default_bindings.has(a):
				continue
			var arr: Variant = cfg.get_value(BIND_SECTION, a)
			if arr is Array or arr is PackedStringArray:
				var list: Array = []
				for d in arr:
					list.append(str(d))
				while list.size() < SLOTS:
					list.append("")
				_bindings[a] = list.slice(0, SLOTS)

func save() -> void:
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value(SECTION, k, values[k])
	for a in _bindings:
		if _bindings[a] != _default_bindings.get(a):
			cfg.set_value(BIND_SECTION, a, _bindings[a])
	cfg.save(PATH)

func apply() -> void:
	Tuning.mouse_sens = float(get_value("mouse_sens"))
	Tuning.fov = float(get_value("fov"))
	for key in BUSES:
		var idx := AudioServer.get_bus_index(BUSES[key])
		if idx == -1:
			continue
		var lin := clampf(float(get_value(key)), 0.0, 1.0)
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(lin, 0.0001)))
		AudioServer.set_bus_mute(idx, lin <= 0.001)
	Engine.max_fps = int(get_value("fps_cap"))
	var root := get_tree().root if get_tree() else null
	if root:
		root.scaling_3d_scale = clampf(float(get_value("render_scale")), 0.25, 1.0)
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if float(get_value("render_scale")) >= 0.999 else Viewport.SCALING_3D_MODE_FSR
	if DisplayServer.get_name() == "headless":
		return
	var want_fs: bool = get_value("fullscreen")
	var mode := DisplayServer.window_get_mode()
	var is_fs := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if want_fs != is_fs:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if want_fs else DisplayServer.WINDOW_MODE_WINDOWED)
	var want_vs := DisplayServer.VSYNC_ENABLED if get_value("vsync") else DisplayServer.VSYNC_DISABLED
	if DisplayServer.window_get_vsync_mode() != want_vs:
		DisplayServer.window_set_vsync_mode(want_vs)

# ------------------------------------------------------------------ graphics
## Applies shadows / SSAO / glow / fog to everything in the current scene. Maps keep their own design:
## a setting can only switch an effect OFF; "on" restores whatever the map originally used.
func apply_graphics() -> void:
	var size := 4096 if int(get_value("shadows")) >= 2 else 2048
	RenderingServer.directional_shadow_atlas_set_size(size, true)
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	_apply_graphics_to(tree.root)

func _apply_graphics_to(n: Node) -> void:
	_apply_graphics_node(n)
	for c in n.get_children():
		_apply_graphics_to(c)

func _apply_graphics_node(n: Node) -> void:
	if n is WorldEnvironment and n.environment != null:
		var env: Environment = n.environment
		if not n.has_meta("orig_gfx"):
			n.set_meta("orig_gfx", {"ssao": env.ssao_enabled, "glow": env.glow_enabled, "fog": env.fog_enabled})
		var o: Dictionary = n.get_meta("orig_gfx")
		env.ssao_enabled = o["ssao"] and bool(get_value("ssao"))
		env.glow_enabled = o["glow"] and bool(get_value("glow"))
		env.fog_enabled = o["fog"] and bool(get_value("fog"))
	elif n is DirectionalLight3D:
		if not n.has_meta("orig_shadow"):
			n.set_meta("orig_shadow", n.shadow_enabled)
		var q := int(get_value("shadows"))
		n.shadow_enabled = bool(n.get_meta("orig_shadow")) and q > 0
		if q == 1:
			n.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			n.directional_shadow_max_distance = 60.0
		elif q >= 2:
			n.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			n.directional_shadow_max_distance = 120.0

func _on_node_added(n: Node) -> void:
	if n is WorldEnvironment or n is DirectionalLight3D:
		# wait until the creator has finished configuring it (environment assigned, shadows set)
		_apply_graphics_node.call_deferred(n)

# ------------------------------------------------------------------ key bindings
static func describe(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		return "k:%d" % k
	if ev is InputEventMouseButton:
		return "m:%d" % ev.button_index
	return ""

static func event_from(desc: String) -> InputEvent:
	if desc.begins_with("k:"):
		var e := InputEventKey.new()
		e.physical_keycode = int(desc.substr(2))
		return e
	if desc.begins_with("m:"):
		var m := InputEventMouseButton.new()
		m.button_index = int(desc.substr(2))
		return m
	return null

static func desc_label(desc: String) -> String:
	if desc == "":
		return "—"
	if desc.begins_with("m:"):
		match int(desc.substr(2)):
			MOUSE_BUTTON_LEFT: return "LMB"
			MOUSE_BUTTON_RIGHT: return "RMB"
			MOUSE_BUTTON_MIDDLE: return "MMB"
			MOUSE_BUTTON_WHEEL_UP: return "WHEEL UP"
			MOUSE_BUTTON_WHEEL_DOWN: return "WHEEL DOWN"
			MOUSE_BUTTON_WHEEL_LEFT: return "WHEEL LEFT"
			MOUSE_BUTTON_WHEEL_RIGHT: return "WHEEL RIGHT"
			MOUSE_BUTTON_XBUTTON1: return "MOUSE 4"
			MOUSE_BUTTON_XBUTTON2: return "MOUSE 5"
			var b: return "MOUSE %d" % b
	if desc.begins_with("k:"):
		var k := int(desc.substr(2))
		var s := OS.get_keycode_string(k)
		return s.to_upper() if s != "" else "KEY %d" % k
	return desc

static func event_label(ev: InputEvent) -> String:
	return desc_label(describe(ev))

static func action_label(action: String) -> String:
	for r in REBINDABLE:
		if r[0] == action:
			return r[1]
	return action.to_upper()

func _capture_default_bindings() -> void:
	for r in REBINDABLE:
		var a: String = r[0]
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		var list: Array = []
		for ev in InputMap.action_get_events(a):
			var d := describe(ev)
			if d != "" and list.size() < SLOTS:
				list.append(d)
		while list.size() < SLOTS:
			list.append("")
		_default_bindings[a] = list

## Descriptor strings for an action (SLOTS long, "" = empty slot).
func get_binding_descs(action: String) -> Array:
	return (_bindings.get(action, ["", ""]) as Array).duplicate()

func get_bindings(action: String) -> Array[InputEvent]:
	var out: Array[InputEvent] = []
	for d in get_binding_descs(action):
		var e := event_from(d)
		if e:
			out.append(e)
	return out

## Binds `ev` to (action, slot). If another rebindable action already uses it, the two swap.
## Returns the action that was swapped with ("" if none).
func set_binding(action: String, slot: int, ev: InputEvent) -> String:
	var d := describe(ev)
	if d == "" or not _bindings.has(action):
		return ""
	var old: String = _bindings[action][slot]
	var swapped := ""
	for a in _bindings:
		for s in SLOTS:
			if (a != action or s != slot) and _bindings[a][s] == d:
				_bindings[a][s] = old
				swapped = a
	_bindings[action][slot] = d
	apply_bindings()
	save()
	bindings_changed.emit()
	return swapped

func clear_binding(action: String, slot: int) -> void:
	if not _bindings.has(action):
		return
	_bindings[action][slot] = ""
	apply_bindings()
	save()
	bindings_changed.emit()

func reset_bindings() -> void:
	for a in _default_bindings:
		_bindings[a] = (_default_bindings[a] as Array).duplicate()
	apply_bindings()
	save()
	bindings_changed.emit()

## Pushes the current bindings into the InputMap (only rebindable actions are touched).
func apply_bindings() -> void:
	for a in _bindings:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		InputMap.action_erase_events(a)
		for d in _bindings[a]:
			var e := event_from(d)
			if e:
				InputMap.action_add_event(a, e)

## Short "E / Q" style label of an action's current keys (for HUD hints / controls lists).
func binding_text(action: String) -> String:
	var parts: Array = []
	for d in get_binding_descs(action):
		if d != "":
			parts.append(desc_label(d))
	return " / ".join(parts) if not parts.is_empty() else "UNBOUND"
