extends Node
## Spawns rounds of enemies from the map's spawn points.
## Round clear -> breather -> next round. Every 5th clear -> upgrade screen, then a portal to the next map.
## Enemy types come from EnemyRegistry; elite modifiers from Elites.roll() (scale forever with the round).

const HUSK := preload("res://scripts/enemies/husk.gd")
const SPITTER := preload("res://scripts/enemies/spitter.gd")
const DRONE := preload("res://scripts/enemies/drone.gd")
const BRUTE := preload("res://scripts/enemies/brute.gd")
const UPGRADE_SCREEN := preload("res://scripts/run/upgrade_screen.gd")
const PORTAL := preload("res://scripts/run/portal.gd")
const SHOP := preload("res://scripts/run/shop_kiosk.gd")

const UPGRADE_EVERY := 5
const MAP_EVERY := 5

const BREATHER := 3.0
const SPAWN_INTERVAL := 0.35
const FIRST_DELAY := 2.0

var map: Node
var player: Node
var state := "idle"        # idle | breather | fighting | upgrade | portal | over
var queue: Array = []      # scripts waiting to spawn
var spawned_this_round := 0
var breather_left := 0.0
var _spawn_timer := 0.0
var upgrade_screen: Node = null
var portal: Node = null
var shop: Node = null
var paused_by_test := false
var _clear_frames := 0

func _ready() -> void:
	Events.run_ended.connect(func(_s): state = "over")

## Called by main.gd once map + player exist.
func begin() -> void:
	state = "breather"
	breather_left = FIRST_DELAY
	var next := Run.round + 1
	Events.hud_message.emit("%s\nROUND %d" % [map.map_name if map else "", next], FIRST_DELAY)

func alive_count() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(e) and not e.dead:
			n += 1
	return n

func remaining() -> int:
	return alive_count() + queue.size()

func max_alive() -> int:
	return mini(8 + Run.round / 2 + Run.loop * 2, 18)

func round_budget(n: int) -> float:
	return 4.0 + n * 2.2 + pow(n, 1.25) * 0.3 + Run.loop * 10.0

func _physics_process(delta: float) -> void:
	if paused_by_test or player == null or not is_instance_valid(player) or player.dead:
		return
	match state:
		"breather":
			breather_left -= delta
			if breather_left <= 0.0:
				start_round(Run.round + 1)
		"fighting":
			_spawn_timer -= delta
			if queue.size() > 0 and _spawn_timer <= 0.0 and alive_count() < max_alive():
				_spawn_timer = SPAWN_INTERVAL
				_spawn_next()
			# require 3 quiet frames (split children / deferred spawns may still be arriving)
			if queue.is_empty() and alive_count() == 0:
				_clear_frames += 1
				if _clear_frames >= 3:
					_clear_frames = 0
					_round_cleared()
			else:
				_clear_frames = 0

# ------------------------------------------------------------------ rounds
func start_round(n: int) -> void:
	Run.round = n
	# gentle scaling per round + strong per loop
	Tuning.enemy_hp_mult = 1.0 + (n - 1) * 0.035 + Run.loop * 0.6
	Tuning.enemy_speed_mult = 1.0 + minf((n - 1) * 0.008, 0.15) + Run.loop * 0.06
	# outgoing enemy damage grows forever (gently)
	Tuning.enemy_damage_mult = 1.0 + (n - 1) * 0.02 + Run.loop * 0.3
	# difficulty on top
	Tuning.enemy_hp_mult *= float(Run.diff("hp"))
	Tuning.enemy_speed_mult *= float(Run.diff("speed"))
	Tuning.enemy_damage_mult *= float(Run.diff("dmg"))
	if Run.daily:
		Run.rng.seed = Run.seed_value + n * 104729
		seed(Run.seed_value + n * 7919)   # same elite rolls / AI randomness per round for everyone today
	if map and map.has_method("on_round_start"):
		map.on_round_start(n)
	queue = compose_round(n)
	var boss := EnemyRegistry.boss_for_round(n)
	if not boss.is_empty():
		queue.push_front(boss.merged({"cost": 10, "flying": false, "boss": true}))
	spawned_this_round = 0
	_spawn_timer = 0.0
	state = "fighting"
	Game.timer_running = true
	Sfx.play("round_start", 0.0, 0.0)
	Events.round_started.emit(n)
	Events.hud_message.emit("ROUND %d" % n, 1.5)

## Budget-based composition from EnemyRegistry, shuffled. Entries: registry dicts.
func compose_round(n: int) -> Array:
	var budget := round_budget(n)
	var out := []
	var counts := {}
	var safety := 0
	var types := EnemyRegistry.available()
	while budget >= 1.0 and safety < 300:
		safety += 1
		var options := []
		var total := 0.0
		for t in types:
			var eff_first: int = maxi(1, int(t["first"]) - Run.loop * 10)
			if n < eff_first or t["cost"] > budget:
				continue
			var cap: int = t["max"]
			if cap > 0 and counts.get(t["id"], 0) >= cap + n / 8 + Run.loop:
				continue
			options.append(t)
			# brand-new types show up a bit more often in their debut rounds
			total += t["weight"] * (1.5 if n - eff_first < 2 else 1.0)
		if options.is_empty():
			break
		var r := Run.rng.randf() * total
		var pick: Dictionary = options[0]
		for t in options:
			r -= t["weight"] * (1.5 if n - maxi(1, int(t["first"]) - Run.loop * 10) < 2 else 1.0)
			if r <= 0.0:
				pick = t
				break
		out.append(pick)
		counts[pick["id"]] = counts.get(pick["id"], 0) + 1
		budget -= pick["cost"]
	for i in range(out.size() - 1, 0, -1):   # seeded shuffle
		var j := Run.rng.randi() % (i + 1)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	if out.is_empty():
		out.append(EnemyRegistry.by_id("husk"))
	return out

func _spawn_next() -> void:
	var t: Dictionary = queue.pop_front()
	var script: Script = load(t["path"])
	var pos := pick_spawn_point(t["flying"])
	if t.get("boss", false):
		var b := spawn_enemy(script, pos, [])
		b.is_boss = true
		Events.boss_spawned.emit(b)
		Events.hud_message.emit(str(t.get("name", "BOSS")), 2.5)
	else:
		spawn_enemy(script, pos, Elites.roll(Run.elite_round(Run.round), Run.loop))
		if t["cost"] >= 5:
			Events.hud_message.emit("%s INCOMING" % str(t["id"]).to_upper(), 1.2)
	spawned_this_round += 1

## Prefer points > 12 m away and out of the player's direct line of sight.
func pick_spawn_point(air: bool) -> Vector3:
	var pts: Array = map.get_air_spawn_points() if air else map.get_spawn_points()
	if pts.is_empty():
		return player.global_position + Vector3(10, 1, 0)
	var eye: Vector3 = player.camera.global_position
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var scored := []
	for p in pts:
		var d: float = p.distance_to(player.global_position)
		var score := Run.rng.randf() * 4.0
		if d > 12.0:
			score += 10.0
		elif d < 6.0:
			score -= 20.0
		var q := PhysicsRayQueryParameters3D.create(eye, p + Vector3.UP, Mk.LAYER_WORLD)
		if not space.intersect_ray(q).is_empty():
			score += 6.0   # hidden: nicer to appear from cover
		scored.append([score, p])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	# pick among the best few so enemies come from several directions
	var top := mini(3, scored.size())
	return scored[Run.rng.randi() % top][1]

func spawn_enemy(script: Script, pos: Vector3, mods: Array = []) -> Node:
	var e: Node3D = script.new()
	if not mods.is_empty():
		Elites.prepare(e, mods)
	e.position = pos
	get_tree().current_scene.add_child(e)
	return e

func _round_cleared() -> void:
	var n := Run.round
	Events.round_cleared.emit(n)
	Sfx.play("round_clear", 0.0, 0.0)
	Events.hud_message.emit("ROUND %d CLEAR" % n, 1.5)
	if n % UPGRADE_EVERY == 0:
		state = "upgrade"
		await get_tree().create_timer(0.8 if not Game.autotest else 0.05).timeout
		if state != "upgrade":
			return
		open_upgrade_screen()
	else:
		_after_clear()

func open_upgrade_screen() -> void:
	var offers := Upgrades.roll(player, 3)
	if offers.is_empty():
		_after_upgrade("")
		return
	upgrade_screen = UPGRADE_SCREEN.new()
	upgrade_screen.offers = offers
	upgrade_screen.player = player
	upgrade_screen.picked.connect(_after_upgrade)
	get_tree().current_scene.add_child(upgrade_screen)

func _after_upgrade(_id: String) -> void:
	upgrade_screen = null
	_after_clear()

func _after_clear() -> void:
	if Run.round % MAP_EVERY == 0:
		open_portal()
	else:
		state = "breather"
		breather_left = BREATHER

func open_portal() -> void:
	state = "portal"
	Game.timer_running = false
	portal = PORTAL.new()
	portal.position = map.get_portal_position()
	get_tree().current_scene.add_child(portal)
	Events.portal_opened.emit()
	Events.hud_message.emit("PORTAL OPEN\nENTER TO DESCEND  ·  SHOP NEXT TO IT", 3.0)
	open_shop()

## Shop kiosk next to the portal (spend style points). Placed on free floor near the portal.
func open_shop() -> void:
	if shop != null and is_instance_valid(shop):
		return
	shop = SHOP.new()
	shop.position = find_kiosk_spot(map.get_portal_position())
	get_tree().current_scene.add_child(shop)

func find_kiosk_spot(center: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	for r in [5.0, 6.5, 4.0, 8.0]:
		for i in 8:
			var a := i * TAU / 8.0
			var c := center + Vector3(cos(a) * r, 0, sin(a) * r)
			var q := PhysicsRayQueryParameters3D.create(c + Vector3.UP * 4.0, c + Vector3.DOWN * 6.0, Mk.LAYER_WORLD)
			var hit := space.intersect_ray(q)
			if hit.is_empty() or hit["normal"].y < 0.8:
				continue
			var pos: Vector3 = hit["position"]
			var sq := PhysicsShapeQueryParameters3D.new()
			var b := BoxShape3D.new()
			b.size = Vector3(1.6, 2.2, 1.6)
			sq.shape = b
			sq.transform = Transform3D(Basis(), pos + Vector3.UP * 1.25)
			sq.collision_mask = Mk.LAYER_WORLD
			if not space.intersect_shape(sq, 1).is_empty():
				continue
			return pos
	return center + Vector3(4, 0, 0)
