extends Node
## Tests for phantom, shieldbearer, swarmer, summoner, mortar.
## Run: godot --headless res://scenes/main.tscn -- --autotest --suite=enemies_new2 --map=res://scripts/tests/test_range_map.gd --no-rounds
## Coordinates: arena floor around (-20, 0, 5..25) of the test range.

const PHANTOM := preload("res://scripts/enemies/phantom.gd")
const SHIELD := preload("res://scripts/enemies/shieldbearer.gd")
const SWARMER := preload("res://scripts/enemies/swarmer.gd")
const SUMMONER := preload("res://scripts/enemies/summoner.gd")
const MORTAR := preload("res://scripts/enemies/mortar.gd")

var main: Node
var p: Player
var failures := 0
var kills := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[enemies_new2] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))

func _tap(action: String) -> void:
	Input.action_press(action)
	await _frames(2)
	Input.action_release(action)

func _place(pos: Vector3, yaw := 0.0) -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "jump", "dash", "slide", "fire", "alt_fire", "punch"]:
		Input.action_release(a)
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(yaw)
	await _frames(20)

func _reset_player() -> void:
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0
	p.dead = false

func _spawn(script: Script, pos: Vector3, mods: Array = []) -> Node:
	var e: Node = main.spawn_enemy(script, pos, mods)
	await _frames(2)
	return e

func _cleanup() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for n in get_tree().get_nodes_in_group("enemy_projectile"):
		n.queue_free()
	await _frames(10)

## Waits until the player's hp drops (returns seconds taken, or -1).
func _wait_hurt(limit: float) -> float:
	var start := p.hp
	var t := 0.0
	while t < limit:
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if p.hp < start:
			return t
	return -1.0

func _kill_check(e: Node, label: String) -> void:
	var k0 := kills
	if is_instance_valid(e) and not e.dead:
		e.take_damage({"amount": 999.0, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD,
			"source": "explosion"})
	await _frames(3)
	_check(label + " dies to enough damage", kills > k0)

func run() -> int:
	p = Game.player
	if main.get("director") and main.director:
		main.director.paused_by_test = true
	Events.enemy_killed.connect(func(_e, _i): kills += 1)
	Game.god_mode = false
	await _frames(30)

	await _test_phantom()
	await _test_shieldbearer()
	await _test_swarmer()
	await _test_summoner()
	await _test_mortar()
	await _test_elites()

	print("==== ENEMIES_NEW2: %d failed ====" % failures)
	return failures

# ------------------------------------------------------------------ phantom
func _test_phantom() -> void:
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	_reset_player()
	var e: Node = await _spawn(PHANTOM, Vector3(-20, 0.1, 13))
	_check("phantom spawns with a rig", is_instance_valid(e) and e.rig != null and e.rig.parts.size() >= 15, "parts %d" % (e.rig.parts.size() if e.rig else 0))
	var before: Vector3 = e.global_position
	var ok: bool = e._blink()
	await _frames(2)
	var after: Vector3 = e.global_position
	var d := Vector2(after.x - p.global_position.x, after.z - p.global_position.z).length()
	_check("phantom teleports near the player", ok and after.distance_to(before) > 1.0 and d > 6.0 and d < 16.0, "dist to player %.1f" % d)
	var t := await _wait_hurt(12.0)
	_check("phantom orbs hurt the player", t >= 0.0, "%.1fs" % t)
	await _cleanup()
	# parry a homing orb
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	var orb: Node3D = PHANTOM.HomingOrb.new()
	orb.velocity = Vector3(0, 0, 9)
	orb.damage = 20.0
	orb.position = Vector3(-20, 1.6, 17)
	get_tree().current_scene.add_child(orb)
	p.look_at_point(Vector3(-20, 1.6, 17))
	for i in 240:
		await get_tree().physics_frame
		if not is_instance_valid(orb) or orb.global_position.distance_to(p.camera.global_position) < 2.8:
			break
	await _tap("punch")
	await _frames(3)
	_check("phantom orb is parryable", is_instance_valid(orb) and orb.player_owned)
	e = await _spawn(PHANTOM, Vector3(-20, 0.1, 13))
	await _kill_check(e, "phantom")

# ------------------------------------------------------------------ shieldbearer
func _test_shieldbearer() -> void:
	await _cleanup()
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	var e: Node = await _spawn(SHIELD, Vector3(-20, 0.1, 15))
	e.set_physics_process(false)
	e.rotation.y = 0.0          # facing -Z ... player is at +Z, so turn around:
	e.rotation.y = PI           # now facing +Z (toward the player)
	await _frames(3)
	var hp0: float = e.hp
	p.look_at_point(e.global_position + Vector3.UP * 1.0)
	p.weapons._switch_to(0)
	await _secs(0.5)
	await _tap("fire")
	await _frames(3)
	_check("shieldbearer blocks a frontal revolver shot", is_instance_valid(e) and is_equal_approx(e.hp, hp0), "hp %.2f -> %.2f" % [hp0, e.hp if is_instance_valid(e) else -1.0])
	# from behind
	await _place(Vector3(-20, 0.1, 6), PI)
	p.look_at_point(e.global_position + Vector3.UP * 1.0)
	await _secs(0.5)
	await _tap("fire")
	await _frames(3)
	_check("shieldbearer takes damage from behind", is_instance_valid(e) and e.hp < hp0, "hp %.2f" % (e.hp if is_instance_valid(e) else -1.0))
	# explosion kills it from the front
	var k0 := kills
	Explosion.explode(e.global_position + Vector3(0, 1, 1.2), 4.0, 99.0, 0.0, 5.0, "explosion")
	await _frames(3)
	_check("shieldbearer dies to an explosion", kills > k0)
	# bash hurts + parry window exists
	await _cleanup()
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	e = await _spawn(SHIELD, Vector3(-20, 0.1, 17))
	var t := await _wait_hurt(10.0)
	_check("shieldbearer bash hurts the player", t >= 0.0, "%.1fs" % t)
	await _cleanup()
	e = await _spawn(SHIELD, Vector3(-20, 0.1, 21.8))
	e.set_physics_process(false)
	e.rotation.y = PI
	e._set_state("windup")
	e.state_time = 0.6
	await _place(Vector3(-20, 0.1, 25))
	p.look_at_point(e.global_position + Vector3.UP * 1.2)
	var counted := [0]
	var cb := func(_k): counted[0] += 1
	Events.parried.connect(cb)
	await _tap("punch")
	await _frames(2)
	Events.parried.disconnect(cb)
	_check("shield bash wind-up is parryable (drops shield)", counted[0] == 1 and is_instance_valid(e) and not e.shield_up())

# ------------------------------------------------------------------ swarmer
func _test_swarmer() -> void:
	await _cleanup()
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	await _spawn(SWARMER, Vector3(-20, 4.0, 15))
	await _frames(10)
	var swarm := get_tree().get_nodes_in_group("enemy").filter(func(x): return x.enemy_id == "swarmer")
	_check("swarmer arrives as a pack of 3", swarm.size() == 3, "got %d" % swarm.size())
	var t := await _wait_hurt(12.0)
	_check("swarmers dive-bite the player", t >= 0.0, "%.1fs" % t)
	var alive := get_tree().get_nodes_in_group("enemy").filter(func(x): return x.enemy_id == "swarmer")
	_check("swarmers stay airborne", alive.all(func(x): return x.global_position.y > 0.8))
	if alive.size() > 0:
		await _kill_check(alive[0], "swarmer")

# ------------------------------------------------------------------ summoner
func _test_summoner() -> void:
	await _cleanup()
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	var e: Node = await _spawn(SUMMONER, Vector3(-20, 0.1, 8))
	e._cast_cd = 0.0
	await _secs(2.6)
	var raised := get_tree().get_nodes_in_group("summoned").filter(func(x): return is_instance_valid(x) and not x.dead)
	_check("summoner raises 2 husks", raised.size() == 2, "got %d" % raised.size())
	_check("raised husks are in the enemy group", raised.all(func(x): return x.is_in_group("enemy")))
	# cap reached -> ward instead
	for x in raised:
		x.set_physics_process(false)
	e._own = raised.duplicate()
	e._own.append(raised[0] if raised.size() > 0 else e)
	e._set_state("chase")
	e._cast_cd = 0.0
	await _secs(2.6)
	var shielded := raised.filter(func(x): return is_instance_valid(x) and x.shield_hp > 0.0)
	_check("summoner wards allies when at its summon cap", shielded.size() >= 1, "%d shielded" % shielded.size())
	# interrupt: stagger mid-channel
	e._set_state("windup")
	e.take_damage({"amount": 0.1, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "punch", "stagger": true})
	_check("stagger interrupts the channel", e.state == "stagger")
	await _kill_check(e, "summoner")

# ------------------------------------------------------------------ mortar
func _test_mortar() -> void:
	await _cleanup()
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	var e: Node = await _spawn(MORTAR, Vector3(-20, 0.1, 5))
	e.set_physics_process(false)
	await _frames(5)
	e._fire()
	await _frames(2)
	var shells := get_tree().get_nodes_in_group("enemy_projectile").filter(func(x): return x.get("target") != null)
	_check("mortar fires a shell", shells.size() == 1)
	if shells.size() == 1:
		var sh: Node3D = shells[0]
		_check("shell aims at the player's spot", Vector2(sh.target.x - p.global_position.x, sh.target.z - p.global_position.z).length() < 2.0, str(sh.target))
		_check("landing telegraph is shown", is_instance_valid(sh._decal))
		var hp0 := p.hp
		await _secs(sh.flight + 0.3)
		_check("shell explodes on landing and hurts the player", p.hp < hp0, "hp %.0f -> %.0f" % [hp0, p.hp])
	# full AI loop fires on its own
	_reset_player()
	e.set_physics_process(true)
	var t := await _wait_hurt(10.0)
	_check("mortar AI shells the player", t >= 0.0, "%.1fs" % t)
	# parry a shell
	await _cleanup()
	_reset_player()
	await _place(Vector3(-20, 0.1, 25))
	e = await _spawn(MORTAR, Vector3(-20, 0.1, 5))
	e.set_physics_process(false)
	await _frames(3)
	e._fire()
	var sh2: Node3D = get_tree().get_nodes_in_group("enemy_projectile")[0]
	for i in 600:
		await get_tree().physics_frame
		if not is_instance_valid(sh2) or sh2.global_position.distance_to(p.camera.global_position) < 3.2:
			break
	if is_instance_valid(sh2):
		p.look_at_point(sh2.global_position)
		await _tap("punch")
		await _frames(2)
	_check("mortar shell is parryable", is_instance_valid(sh2) and sh2.player_owned)
	await _kill_check(e, "mortar")

# ------------------------------------------------------------------ elites
func _test_elites() -> void:
	await _cleanup()
	_reset_player()
	Game.god_mode = true
	await _place(Vector3(-20, 0.1, 25))
	var x := -26.0
	for s in [PHANTOM, SHIELD, SUMMONER, MORTAR, SWARMER]:
		for mods in [["giant"], ["tiny"], ["frenzied", "shielded", "swift"]]:
			var e: Node = await _spawn(s, Vector3(x, 0.1 + (4.0 if s == SWARMER else 0.0), 12), mods)
			_check("%s spawns as %s" % [e.enemy_id if is_instance_valid(e) else "?", "+".join(mods)],
				is_instance_valid(e) and not e.dead and absf(e.size_mult - (1.5 if "giant" in mods else (0.65 if "tiny" in mods else 1.0))) < 0.01)
			x += 2.0
	await _secs(3.0)
	_check("elite variants run their AI for 3 s without dying", get_tree().get_nodes_in_group("enemy").size() >= 15)
	await _cleanup()
	Game.god_mode = false
