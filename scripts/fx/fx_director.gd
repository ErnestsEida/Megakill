extends Node
## Scene-level "juice" coordinator (created by the HUD):
##  - blood decals on walls/floors from hits
##  - multi-kill hitstop, boss-kill hitstop + slow-mo
##  - slow-mo on the last kill of a round
## Slow-mo uses Game.slowmo for a short real-time window (skipped during autotests unless allow_in_tests).

const MULTI_WINDOW := 0.25
const LAST_KILL_SLOWMO := 0.9
const BOSS_SLOWMO := 1.6

var allow_in_tests := false
var slowmo_events := 0          # for tests
var multikills := 0             # for tests
var _kill_times: Array = []
var _multi_pending := 0
var _multi_t := 0.0
var _slowmo_ours := false
var _t := 0.0

func _ready() -> void:
	Events.enemy_hit.connect(_on_hit)
	Events.enemy_killed.connect(_on_kill)
	Events.boss_defeated.connect(_on_boss_dead)

func _process(delta: float) -> void:
	_t += delta
	if _multi_pending >= 2 and _t - _multi_t > MULTI_WINDOW:
		_resolve_multi()
	elif _multi_pending == 1 and _t - _multi_t > MULTI_WINDOW:
		_multi_pending = 0

func _on_hit(_e: Node, info: Dictionary) -> void:
	if not EnemyBase.is_player_source(info.get("source", "")):
		return
	var amount: float = info.get("final", info.get("amount", 1.0))
	if amount <= 0.0 or randf() > 0.6:
		return
	var point: Vector3 = info.get("point", Vector3.ZERO)
	var dir: Vector3 = info.get("dir", Vector3.ZERO)
	if dir.length() < 0.1:
		dir = Vector3.DOWN
	# spray continues through the target onto whatever is behind it, else drips to the floor
	if not BloodDecals.splat_ray(point, dir + Vector3.DOWN * 0.25, clampf(0.35 + amount * 0.25, 0.35, 1.3), 6.0):
		BloodDecals.splat_ray(point, Vector3.DOWN, clampf(0.3 + amount * 0.2, 0.3, 1.0), 4.0)

func _on_kill(e: Node, info: Dictionary) -> void:
	var src: String = info.get("source", "")
	if src in ["void", "test"] or not EnemyBase.is_player_source(src):
		return
	if Sfx.has_sound("blood_splat"):
		Sfx.play_at("blood_splat", e.global_position + Vector3.UP, -4.0)
	# multi-kill: kills landing within MULTI_WINDOW of each other
	if _t - _multi_t <= MULTI_WINDOW:
		_multi_pending += 1
	else:
		_multi_pending = 1
	_multi_t = _t
	# last kill of the round
	var d: Node = _director()
	if d != null and d.state == "fighting" and d.remaining() == 0:
		_slowmo(LAST_KILL_SLOWMO)

func _resolve_multi() -> void:
	var n := _multi_pending
	_multi_pending = 0
	multikills += 1
	Game.hitstop(minf(0.05 + 0.03 * n, 0.16))
	Events.style_event.emit("MULTIKILL x%d" % n, 70.0 * n)
	if Game.player != null and is_instance_valid(Game.player):
		Game.player.add_trauma(0.2 + 0.08 * n)

func _on_boss_dead(_b: Node) -> void:
	Game.hitstop(0.22)
	_slowmo(BOSS_SLOWMO)
	if Game.player != null and is_instance_valid(Game.player):
		Game.player.add_trauma(0.8)

func _director() -> Node:
	var sc := get_tree().current_scene
	if sc == null:
		return null
	var d = sc.get("director")
	return d if d != null and is_instance_valid(d) else null

func _slowmo(seconds: float) -> void:
	slowmo_events += 1
	if Game.autotest and not allow_in_tests:
		return
	if Game.slowmo:
		return   # already slow (debug toggle or another slow-mo)
	Game.slowmo = true
	_slowmo_ours = true
	if Sfx.has_sound("slowmo_in"):
		Sfx.play("slowmo_in", -4.0, 0.0)
	get_tree().create_timer(seconds, true, false, true).timeout.connect(func():
		if _slowmo_ours:
			Game.slowmo = false
			_slowmo_ours = false
			if Sfx.has_sound("slowmo_out"):
				Sfx.play("slowmo_out", -6.0, 0.0))

func _exit_tree() -> void:
	if _slowmo_ours:
		Game.slowmo = false
