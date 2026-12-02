extends Node
## Sound effects player. Streams live in res://audio/<name>.wav, or as variants <name>_1.wav ... <name>_8.wav
## (a random variant is picked each time). Everything plays on the "SFX" bus.
##   Sfx.play(name, volume_db := 0.0, pitch_jitter := 0.08)          non-positional (UI, player, weapons)
##   Sfx.play_at(name, pos, volume_db := 0.0, pitch_jitter := 0.1)   positional 3D in the current scene

const BUS := "SFX"
const POOL_SIZE := 32
const MAX_3D := 48
const MAX_VARIANTS := 8
## The same sound may start at most STACK_LIMIT times inside STACK_WINDOW_USEC (stops 12 pellets = 12 sounds).
const STACK_LIMIT := 2
const STACK_WINDOW_USEC := 30000

## Every sound the game knows (contract list). Unknown names still resolve lazily if a file exists.
const NAMES := ["shoot", "charge_shot", "charge_ready", "punch", "parry", "hit", "headshot",
	"enemy_die", "jump", "dash", "slam", "hurt", "enemy_shoot", "windup", "door", "wave",
	"spawn", "land", "heal", "clear", "shotgun", "coin_toss", "coin_hit", "explosion", "core_throw",
	"brute_slam", "swap", "drone_shoot", "brute_swing",
	"shotgun_pump", "revolver_spin", "nailgun_fire", "nail_hit", "nailgun_alt", "rail_charge", "rail_fire",
	"rocket_fire", "rocket_alt", "footstep", "low_health", "ui_hover", "ui_click", "ui_confirm", "ui_back",
	"upgrade_appear", "upgrade_pick", "round_start", "round_clear", "portal_open", "portal_enter", "run_over",
	"enemy_alert", "brute_roar", "drone_hum"]

var _streams := {}          # name -> Array[AudioStream] (empty array = known missing)
var _recent := {}           # name -> Array[int] start times (usec)
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _live_3d: Array = []

static func ensure_buses() -> void:
	for b in ["Music", "SFX"]:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, b)
			AudioServer.set_bus_send(idx, "Master")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ensure_buses()
	for n in NAMES:
		_resolve(n)
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		add_child(p)
		_pool.append(p)

func _resolve(sound: String) -> Array:
	if _streams.has(sound):
		return _streams[sound]
	var list: Array = []
	for i in range(1, MAX_VARIANTS + 1):
		var vp := "res://audio/%s_%d.wav" % [sound, i]
		if ResourceLoader.exists(vp):
			list.append(load(vp))
		else:
			break
	if list.is_empty():
		var path := "res://audio/%s.wav" % sound
		if ResourceLoader.exists(path):
			list.append(load(path))
	_streams[sound] = list
	return list

func has_sound(sound: String) -> bool:
	return not _resolve(sound).is_empty()

## Returns false if this sound was started too many times in the last few milliseconds.
func _allow(sound: String) -> bool:
	var now := Time.get_ticks_usec()
	var times: Array = _recent.get(sound, [])
	var kept: Array = []
	for t in times:
		if now - int(t) < STACK_WINDOW_USEC:
			kept.append(t)
	if kept.size() >= STACK_LIMIT:
		_recent[sound] = kept
		return false
	kept.append(now)
	_recent[sound] = kept
	return true

func _pick(sound: String) -> AudioStream:
	var list := _resolve(sound)
	if list.is_empty():
		return null
	return list[randi() % list.size()]

## Non-positional sound.
func play(sound: String, volume_db := 0.0, pitch_jitter := 0.08, pitch := 1.0) -> void:
	var stream := _pick(sound)
	if stream == null or not _allow(sound):
		return
	# prefer an idle voice, otherwise steal round-robin
	var p: AudioStreamPlayer = null
	for i in POOL_SIZE:
		var c := _pool[(_next + i) % POOL_SIZE]
		if not c.playing:
			p = c
			_next = (_next + i + 1) % POOL_SIZE
			break
	if p == null:
		p = _pool[_next]
		_next = (_next + 1) % POOL_SIZE
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch + randf_range(-pitch_jitter, pitch_jitter)
	p.play()

## Positional sound, spawned in the current scene.
func play_at(sound: String, pos: Vector3, volume_db := 0.0, pitch_jitter := 0.1) -> void:
	var stream := _pick(sound)
	if stream == null:
		return
	var scene := get_tree().current_scene
	if scene == null or not _allow(sound):
		return
	_live_3d = _live_3d.filter(func(n): return is_instance_valid(n))
	if _live_3d.size() >= MAX_3D:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.bus = BUS
	p.volume_db = volume_db
	p.unit_size = 8.0
	p.max_distance = 90.0
	p.attenuation_filter_cutoff_hz = 9000.0
	p.attenuation_filter_db = -12.0
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	scene.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	_live_3d.append(p)
