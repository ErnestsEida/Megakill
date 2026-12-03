extends Node
## Roguelite run state. Survives scene changes (map transitions); reset by start_new_run().
##
## CONTRACT:
##   start_new_run(opts := {})  reset Tuning + run state, load map 0 (scenes/main.tscn).
##                     opts: {"difficulty": 0..4, "daily": bool}. Missing keys keep the last run's choice
##                     (difficulty) / default (daily = false).
##   start_daily(difficulty := 2)  today's seeded run (same enemies/upgrades for everyone that day)
##   start_practice()  practice room: no rounds, Tab panel to spawn anything
##   restart_run()     same options as the current run (R key / pause menu "restart")
##   difficulty, daily, practice, style_points (shop currency), rng (seeded for daily runs)
##   DIFFICULTIES, difficulty_name(d), diff(key) -> current difficulty multiplier
##   load_scores(difficulty) / load_daily_scores() -> Array[Dictionary] (best first), submit_score(stats) -> rank or -1
##   next_map()        advance to the next map (wraps -> loop += 1), keeps upgrades
##   quit_to_menu()    go to scenes/main_menu.tscn
##   round, map_index, loop, active, kills, time, best_rank, upgrades_taken, upgrade_stacks, unlocked_weapons
##   MAPS: map script paths, in order (only existing ones are used - see map_paths())

const MAPS := ["res://scripts/maps/foundry.gd", "res://scripts/maps/cathedral.gd", "res://scripts/maps/hell_pit.gd"]
const MAIN_SCENE := "res://scenes/main.tscn"
const MENU_SCENE := "res://scenes/main_menu.tscn"
const PRACTICE_MAP := "res://scripts/run/practice_map.gd"

## Difficulty table. Multipliers stack on top of the per-round scaling.
##   dmg/speed/hp: enemy damage, move speed, health · heal: blood + kill healing · elite: elite rolls act as
##   if the round were this many rounds later (negative = fewer elites) · score: high-score multiplier
const DIFFICULTIES := [
	{"name": "HARMLESS", "dmg": 0.4, "speed": 0.8, "hp": 0.75, "heal": 1.5, "elite": -6, "score": 0.5, "color": Color(0.5, 0.9, 1.0)},
	{"name": "LENIENT", "dmg": 0.7, "speed": 0.9, "hp": 0.9, "heal": 1.2, "elite": -3, "score": 0.75, "color": Color(0.5, 1.0, 0.5)},
	{"name": "STANDARD", "dmg": 1.0, "speed": 1.0, "hp": 1.0, "heal": 1.0, "elite": 0, "score": 1.0, "color": Color(1.0, 0.85, 0.4)},
	{"name": "VIOLENT", "dmg": 1.35, "speed": 1.1, "hp": 1.15, "heal": 0.85, "elite": 3, "score": 1.4, "color": Color(1.0, 0.5, 0.2)},
	{"name": "BRUTAL", "dmg": 1.8, "speed": 1.2, "hp": 1.35, "heal": 0.7, "elite": 6, "score": 2.0, "color": Color(1.0, 0.15, 0.1)},
]
var SCORES_PATH := "user://scores.cfg"   # tests point this elsewhere
const MAX_SCORES := 10

var round := 0                 # last round that was STARTED (global across maps)
var map_index := 0
var loop := 0                  # how many times all maps were completed
var active := false
var kills := 0
var time := 0.0
var best_rank := 0
var upgrades_taken: Array[String] = []     # ids in pick order (duplicates = stacks)
var upgrade_stacks := {}                   # id -> count
var unlocked_weapons: Array[String] = []   # extra unlocks on top of the defaults
var damage_base := 1.0                     # stat upgrades write here; frenzy multiplies on top
var second_winds := 0
var style: Node = null                     # current scene's style meter (set by main.gd)

var difficulty := 2
var daily := false
var daily_date := ""                       # "YYYY-MM-DD" of the daily run
var practice := false
var seed_value := 0
var rng := RandomNumberGenerator.new()     # run randomness (seeded for daily runs)
var style_points := 0.0                    # shop currency: style earned this run minus spending
var style_earned := 0.0                    # total style earned this run (score)
var shop_visits := 0
var shop_bought := {}                      # item id -> times bought this run
var last_score_rank := -1                  # set by submit_score
var _style_seen: Node = null
var _style_last_total := 0.0
var _forced_seed := -1                     # LAN co-op: the host's seed, used by reset_state

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if Game.autotest:
		SCORES_PATH = "user://scores_autotest.cfg"   # never touch the player's real high scores
	Events.enemy_killed.connect(_on_enemy_killed)
	Events.player_died.connect(_on_player_died)
	Events.player_damaged.connect(_on_player_damaged)

## Only the maps whose scripts exist (lets the game run before every map is authored).
func map_paths() -> Array:
	var out := []
	for p in MAPS:
		if ResourceLoader.exists(p):
			out.append(p)
	return out

func current_map_path() -> String:
	if practice and ResourceLoader.exists(PRACTICE_MAP):
		return PRACTICE_MAP
	var maps := map_paths()
	return maps[map_index % maps.size()]

## Resets everything for a fresh run. Does NOT change scene (see start_new_run).
func reset_state() -> void:
	Tuning.reset()
	# difficulty: healing multipliers live in Tuning (enemy multipliers are applied per round)
	Tuning.blood_heal_per_damage *= diff("heal")
	Tuning.kill_heal *= diff("heal")
	style_points = 0.0
	style_earned = 0.0
	shop_visits = 0
	shop_bought.clear()
	last_score_rank = -1
	_style_seen = null
	_style_last_total = 0.0
	if _forced_seed >= 0:
		seed_value = _forced_seed
		_forced_seed = -1
	elif daily:
		daily_date = Time.get_date_string_from_system()
		seed_value = daily_seed_for(daily_date)
	else:
		seed_value = randi()
	rng.seed = seed_value
	seed(seed_value)
	round = 0
	map_index = 0
	loop = 0
	kills = 0
	time = 0.0
	best_rank = 0
	upgrades_taken.clear()
	upgrade_stacks.clear()
	unlocked_weapons.clear()
	damage_base = 1.0
	second_winds = 0
	active = true
	Game.god_mode = false

func start_new_run(opts: Dictionary = {}) -> void:
	difficulty = clampi(int(opts.get("difficulty", difficulty)), 0, DIFFICULTIES.size() - 1)
	daily = bool(opts.get("daily", false))
	practice = false
	reset_state()
	_change_scene(MAIN_SCENE)

## LAN co-op run (called on every peer by Net.start_game with the host's options).
func start_coop_run(opts: Dictionary) -> void:
	difficulty = clampi(int(opts.get("difficulty", difficulty)), 0, DIFFICULTIES.size() - 1)
	daily = false
	practice = false
	_forced_seed = int(opts.get("seed", randi())) & 0x7fffffff
	reset_state()
	_change_scene(MAIN_SCENE)

func start_daily(diff_level := 2) -> void:
	start_new_run({"difficulty": diff_level, "daily": true})

func start_practice() -> void:
	if Net.is_online():
		return   # practice is single-player only
	practice = true
	daily = false
	reset_state()
	Game.god_mode = false
	_change_scene(MAIN_SCENE)

func restart_run() -> void:
	if Net.in_game:
		if Net.is_host():
			Net.host_restart()
		else:
			Events.hud_message.emit("ONLY THE HOST CAN RESTART", 2.0)
		return
	if practice:
		start_practice()
	else:
		start_new_run({"difficulty": difficulty, "daily": daily})

# ------------------------------------------------------------------ difficulty
func diff(key: String) -> Variant:
	return DIFFICULTIES[clampi(difficulty, 0, DIFFICULTIES.size() - 1)][key]

static func difficulty_name(d: int) -> String:
	return DIFFICULTIES[clampi(d, 0, DIFFICULTIES.size() - 1)]["name"]

static func daily_seed_for(date: String) -> int:
	return absi(hash("megakill-daily-" + date))

## Elite rolls act as if the round were offset by the difficulty.
func elite_round(n: int) -> int:
	return maxi(0, n + int(diff("elite")))

# ------------------------------------------------------------------ scores
func score_of(stats: Dictionary) -> int:
	var base := int(stats.get("round", 0)) * 1000 + int(stats.get("kills", 0)) * 10 + int(stats.get("style", 0.0) / 10.0)
	base += int(stats.get("loop", 0)) * 5000
	return int(base * float(DIFFICULTIES[clampi(int(stats.get("difficulty", 2)), 0, 4)]["score"]))

func _section(d: int, is_daily: bool) -> String:
	return ("daily_d%d" % d) if is_daily else ("d%d" % d)

func _read_list(section: String) -> Array:
	var cf := ConfigFile.new()
	if cf.load(SCORES_PATH) != OK:
		return []
	var list: Array = cf.get_value(section, "list", [])
	return list

## Best first. Regular runs per difficulty.
func load_scores(d: int) -> Array:
	return _read_list(_section(d, false))

## Daily runs of today (any older days are dropped on submit). Best first.
func load_daily_scores(d := 2) -> Array:
	var today := Time.get_date_string_from_system()
	return _read_list(_section(d, true)).filter(func(e): return e.get("date", "") == today)

## Stores a finished run. Returns its rank (0 = new best) or -1 if it didn't make the board.
func submit_score(stats: Dictionary) -> int:
	if practice:
		return -1
	var entry := {
		"score": score_of(stats), "round": stats.get("round", 0), "kills": stats.get("kills", 0),
		"time": stats.get("time", 0.0), "style": int(stats.get("style", 0.0)), "best_rank": stats.get("best_rank", 0),
		"map": stats.get("map", ""), "loop": stats.get("loop", 0), "difficulty": stats.get("difficulty", difficulty),
		"daily": stats.get("daily", daily), "date": Time.get_date_string_from_system(),
		"datetime": Time.get_datetime_string_from_system(false, true),
		"coop": int(stats.get("coop", 1)),   # >1 = LAN co-op run with that many players
	}
	var cf := ConfigFile.new()
	cf.load(SCORES_PATH)
	var section := _section(int(entry["difficulty"]), bool(entry["daily"]))
	var list: Array = cf.get_value(section, "list", [])
	if entry["daily"]:
		list = list.filter(func(e): return e.get("date", "") == entry["date"])
	list.append(entry)
	list.sort_custom(func(a, b): return int(a["score"]) > int(b["score"]))
	var rank := list.find(entry)
	list = list.slice(0, MAX_SCORES)
	cf.set_value(section, "list", list)
	cf.save(SCORES_PATH)
	last_score_rank = rank if rank < MAX_SCORES else -1
	return last_score_rank

func next_map() -> void:
	if Net.in_game:
		Net.request_portal()   # the host decides when everybody moves on
		return
	_next_map_local()

func _next_map_local() -> void:
	map_index += 1
	if map_index >= map_paths().size():
		map_index = 0
		loop += 1
	_change_scene(MAIN_SCENE)

func quit_to_menu() -> void:
	active = false
	if Net.is_online():
		Net.leave()
	if ResourceLoader.exists(MENU_SCENE):
		_change_scene(MENU_SCENE)
	else:
		get_tree().quit()

func _change_scene(path: String) -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Game.slowmo = false
	get_tree().change_scene_to_file.call_deferred(path)

# ------------------------------------------------------------------ upgrades
func stacks(id: String) -> int:
	return upgrade_stacks.get(id, 0)

func add_upgrade(id: String) -> void:
	upgrades_taken.append(id)
	upgrade_stacks[id] = stacks(id) + 1

## Re-applies per-player state to a freshly spawned player (map change / restart).
func apply_to_player(player: Node) -> void:
	if player == null:
		return
	for id in unlocked_weapons:
		if player.weapons and player.weapons.has_method("unlock"):
			player.weapons.unlock(id)
	player.hp = Tuning.max_hp
	player.stamina = Tuning.stamina_max

# ------------------------------------------------------------------ per-frame
func _process(delta: float) -> void:
	if not active:
		return
	var p: Node = Game.player
	if not get_tree().paused and p != null and is_instance_valid(p) and not p.dead:
		time += delta * Engine.time_scale
	var rank := 0
	if style != null and is_instance_valid(style):
		rank = style.rank()
		best_rank = maxi(best_rank, style.best_rank)
	# style earned -> shop currency / score (tracks the scene's style meter total)
	if style != null and is_instance_valid(style) and "total_style" in style:
		if style != _style_seen:
			_style_seen = style
			_style_last_total = 0.0
		var t: float = style.total_style
		if t > _style_last_total:
			style_points += t - _style_last_total
			style_earned += t - _style_last_total
		_style_last_total = t
	# Blood Frenzy: +8% damage per style rank per stack
	Tuning.player_damage_mult = damage_base * (1.0 + 0.08 * rank * stacks("frenzy"))

func _on_enemy_killed(_e: Node, info: Dictionary) -> void:
	if not active:
		return
	kills += 1
	var p: Node = Game.player
	if p != null and is_instance_valid(p) and not p.dead and stacks("adrenaline") > 0:
		p.stamina = minf(Tuning.stamina_max, p.stamina + 0.5 * stacks("adrenaline"))

func _on_player_damaged(_amount: float) -> void:
	var n := stacks("spite")
	var p: Node = Game.player
	if n <= 0 or p == null or not is_instance_valid(p):
		return
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e) and not e.dead and e.global_position.distance_to(p.global_position) < 5.0:
			e.take_damage({"amount": 1.5 * n, "point": e.global_position + Vector3.UP, "dir": Vector3.UP,
				"source": "spite", "stagger": true})

func _on_player_died() -> void:
	if not active:
		return
	if practice:
		_revive_practice.call_deferred()
		return
	if second_winds > 0:
		second_winds -= 1
		_revive.call_deferred()
		return
	if Net.in_game:
		Events.hud_message.emit("DOWNED - A TEAMMATE CAN REVIVE YOU", 3.0)
		return   # the host ends the run once everyone is down (Net.host_run_over -> end_run)
	end_run()

## Ends the run: score + run_ended (game-over screen).
func end_run() -> void:
	if not active:
		return
	var stats := run_stats()
	stats["score"] = score_of(stats)
	stats["rank"] = submit_score(stats)
	Events.run_ended.emit(stats)

func _revive() -> void:
	var p: Node = Game.player
	if p == null or not is_instance_valid(p):
		return
	p.dead = false
	p.set("downed", false)
	p.hard_damage = 0.0
	p.hp = Tuning.max_hp * 0.5
	p.set("_invuln", 2.0)
	p.add_trauma(0.8)
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e) and not e.dead and e.global_position.distance_to(p.global_position) < 8.0:
			e.knockback((e.global_position - p.global_position).normalized() * 20.0 + Vector3.UP * 6.0)
	Sfx.play("parry", 4.0, 0.0)
	Events.hud_message.emit("SECOND WIND", 2.0)
	Events.player_revived.emit()

func _revive_practice() -> void:
	var p: Node = Game.player
	if p == null or not is_instance_valid(p):
		return
	p.dead = false
	p.hard_damage = 0.0
	p.hp = Tuning.max_hp
	p.yaw_pivot.position.y = 1.6
	Events.hud_message.emit("PRACTICE: REVIVED", 1.2)

func run_stats() -> Dictionary:
	var map_name := ""
	if Game.map != null and is_instance_valid(Game.map):
		map_name = Game.map.map_name
	return {"round": round, "map": map_name, "map_index": map_index, "loop": loop, "kills": kills,
		"time": time, "best_rank": best_rank, "upgrades": upgrades_taken.duplicate(),
		"style": style_earned, "difficulty": difficulty, "daily": daily, "date": daily_date,
		"coop": Net.player_count() if Net.in_game else 1}
