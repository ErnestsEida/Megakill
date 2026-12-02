extends Node
## Tests for leaper, gunner, bloater, sentry. Run on the test range:
##   godot --headless res://scenes/main.tscn -- --autotest --suite=enemies_new1 --map=res://scripts/tests/test_range_map.gd --no-rounds
## Arena floor coordinates around (-20, 0, 5..25) on the old Arena_01 layout.

const LEAPER := preload("res://scripts/enemies/leaper.gd")
const GUNNER := preload("res://scripts/enemies/gunner.gd")
const BLOATER := preload("res://scripts/enemies/bloater.gd")
const SENTRY := preload("res://scripts/enemies/sentry.gd")
const HUSK := preload("res://scripts/enemies/husk.gd")

var main: Node
var p: Player
var failures := 0
var _parries := 0
var _styles := {}

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[enemies_new1] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _secs(s: float) -> void:
	await _frames(int(s * Engine.physics_ticks_per_second))

func _release_all() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "jump", "dash", "slide", "fire", "alt_fire", "punch"]:
		Input.action_release(a)

func _place(pos: Vector3) -> void:
	_release_all()
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(0.0)
	await _frames(10)

func _reset_player() -> void:
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0
	p.dead = false

func _spawn(script: Script, pos: Vector3, mods: Array = []) -> Node:
	return main.spawn_enemy(script, pos, mods)

func _cleanup() -> void:
	_release_all()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for g in ["enemy_projectile"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(5)
	_reset_player()

## Waits until the player loses hp (or timeout). Returns true if hurt.
func _wait_hurt(seconds: float) -> bool:
	var hp0 := p.hp
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if p.hp < hp0:
			return true
	return false

func _kill(e: Node, amount := 999.0) -> bool:
	if not is_instance_valid(e) or e.dead:
		return true
	e.take_damage({"amount": amount, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver", "head": true})
	await _frames(3)
	return not is_instance_valid(e) or e.dead

func run() -> int:
	p = Game.player
	if main.director:
		main.director.paused_by_test = true
	Events.parried.connect(func(_k): _parries += 1)
	Events.style_event.connect(func(label, _pts): _styles[label.split(" ")[0]] = _styles.get(label.split(" ")[0], 0) + 1)
	Game.god_mode = false
	await _frames(30)
	await _test_leaper()
	await _test_gunner()
	await _test_bloater()
	await _test_sentry()
	await _test_elites()
	await _cleanup()
	return failures

# ------------------------------------------------------------------ leaper
func _test_leaper() -> void:
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	var l: Node = _spawn(LEAPER, Vector3(-20, 0.5, 15))
	await _frames(5)
	_check("leaper spawns with a rig", is_instance_valid(l) and l.rig != null and l.rig.parts.size() >= 15, "parts %d" % (l.rig.parts.size() if l.rig else 0))
	var saw_crouch := false
	var saw_air := false
	var hurt := false
	var hp0 := p.hp
	for i in 6 * 120:
		await get_tree().physics_frame
		if not is_instance_valid(l):
			break
		if OS.get_environment("DBG") != "" and i % 12 == 0:
			print("dbg ", l.state, " ", l.global_position, " floor=", l.is_on_floor(), " vy=", l.velocity.y)
		if l.state == "crouch_windup":
			saw_crouch = true
		if l.state == "pounce" and not l.is_on_floor():
			saw_air = true
		if p.hp < hp0:
			hurt = true
			break
	_check("leaper crouches (telegraph) then pounces airborne", saw_crouch and saw_air)
	_check("leaper pounce damages player", hurt, "hp %.0f" % p.hp)
	await _cleanup()

	# parry mid-pounce: force a pounce from 7 m and punch it as it arrives
	await _place(Vector3(-20, 0.1, 25))
	l = _spawn(LEAPER, Vector3(-20, 0.5, 18))
	await _frames(20)
	var par0 := _parries
	var parried := false
	for i in 6 * 120:
		await get_tree().physics_frame
		if not is_instance_valid(l):
			break
		p.look_at_point(l.global_position + Vector3.UP * 0.7)
		if l.state == "pounce" and l.global_position.distance_to(p.global_position) < 3.2:
			Input.action_press("punch")
			await _frames(2)
			Input.action_release("punch")
			await _frames(2)
			parried = _parries > par0
			break
	_check("punching a pouncing leaper = parry", parried)
	_check("parried leaper is killed or knocked down (long stagger)", not is_instance_valid(l) or l.dead or (l.state == "stagger" and l.stagger_time() > 1.0),
		l.state if is_instance_valid(l) else "dead")
	if is_instance_valid(l):
		_check("leaper dies to damage", await _kill(l))
	await _cleanup()

# ------------------------------------------------------------------ gunner
func _test_gunner() -> void:
	await _place(Vector3(-20, 0.1, 25))
	var g: Node = _spawn(GUNNER, Vector3(-20, 0.5, 10))
	var shot := false
	var bolt: Node = null
	for i in 6 * 120:
		await get_tree().physics_frame
		var ps := get_tree().get_nodes_in_group("enemy_projectile")
		if ps.size() > 0:
			shot = true
			bolt = ps[0]
			break
	_check("gunner aims (laser) and fires bolts", shot)
	_check("gunner bolts are parryable projectiles", bolt != null and bolt.has_method("reflect"))
	# count a full burst
	await _secs(0.6)
	var hurt := p.hp < Tuning.max_hp or await _wait_hurt(6.0)
	_check("gunner burst damages player", hurt, "hp %.0f" % p.hp)
	await _cleanup()
	# parry a gunner bolt
	await _place(Vector3(-20, 0.1, 25))
	g = _spawn(GUNNER, Vector3(-20, 0.5, 12))
	var par0 := _parries
	for i in 8 * 120:
		await get_tree().physics_frame
		var ps := get_tree().get_nodes_in_group("enemy_projectile")
		if ps.size() > 0:
			var b: Node3D = ps[0]
			p.look_at_point(b.global_position)
			if b.global_position.distance_to(p.camera.global_position) < 3.0:
				Input.action_press("punch")
				await _frames(2)
				Input.action_release("punch")
				await _frames(2)
				break
	_check("gunner bolt parried", _parries > par0)
	_check("gunner dies to damage", await _kill(g))
	await _cleanup()

# ------------------------------------------------------------------ bloater
func _test_bloater() -> void:
	await _place(Vector3(-20, 0.1, 25))
	Game.god_mode = false
	var b: Node = _spawn(BLOATER, Vector3(-20, 0.5, 17))
	var inflated := false
	var hurt := false
	var hp0 := p.hp
	for i in 10 * 120:
		await get_tree().physics_frame
		if is_instance_valid(b) and b.state == "inflate_windup":
			inflated = true
		if p.hp < hp0:
			hurt = true
			break
	_check("bloater inflates near the player", inflated)
	_check("bloater explosion damages player", hurt, "hp %.0f" % p.hp)
	_check("bloater is gone after exploding", not is_instance_valid(b) or b.dead)
	await _cleanup()
	# popped early: blast kills nearby husks (chain reaction), credited to the player
	await _place(Vector3(-20, 0.1, 28))
	b = _spawn(BLOATER, Vector3(-20, 0.5, 10))
	var h1: Node = _spawn(HUSK, Vector3(-18.5, 0.5, 10))
	var h2: Node = _spawn(HUSK, Vector3(-21.5, 0.5, 10.5))
	await _frames(6)
	for e in [b, h1, h2]:
		e.set_physics_process(false)
	await _kill(b, 99.0)
	await _frames(10)
	_check("popped bloater blast kills nearby husks", (not is_instance_valid(h1) or h1.dead) and (not is_instance_valid(h2) or h2.dead))
	_check("popped bloater counts as player explosion (POPPED style)", _styles.get("POPPED", 0) >= 1)
	_check("far player not hurt by distant blast", p.hp >= Tuning.max_hp - 0.01, "hp %.0f" % p.hp)
	await _cleanup()

# ------------------------------------------------------------------ sentry
func _test_sentry() -> void:
	await _place(Vector3(-20, 0.1, 25))
	var s: Node = _spawn(SENTRY, Vector3(-20, 0.1, 12))
	await _frames(3)
	_check("sentry deploys", is_instance_valid(s) and s.state == "deploy")
	var fired := false
	var hurt := false
	var hp0 := p.hp
	for i in 7 * 120:
		await get_tree().physics_frame
		if is_instance_valid(s) and s.state == "fire":
			fired = true
		if p.hp < hp0:
			hurt = true
			break
	_check("sentry charges and fires laser", fired)
	_check("sentry laser hits a grounded, standing player", hurt, "hp %.0f" % p.hp)
	_check("sentry does not move", is_instance_valid(s) and Vector2(s.global_position.x + 20, s.global_position.z - 12).length() < 0.3)
	# armor: body shots weak, core full damage
	var hp_before: float = s.hp
	s.take_damage({"amount": 1.0, "point": s.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver", "head": false})
	var body_loss: float = hp_before - s.hp
	hp_before = s.hp
	s.take_damage({"amount": 1.0, "point": s.head_position(), "dir": Vector3.FORWARD, "source": "revolver", "head": true})
	var core_loss: float = hp_before - s.hp
	_check("sentry shell is armored, core takes full damage", body_loss < core_loss * 0.5 and core_loss > 0.9, "body %.2f core %.2f" % [body_loss, core_loss])
	# revolver headshot on the core from the player
	await _place(Vector3(-20, 0.1, 25))
	var k0 := 0
	Events.enemy_killed.connect(func(_e, _i): k0 += 1)
	var shots := 0
	while is_instance_valid(s) and not s.dead and shots < 8:
		p.look_at_point(s.head_position())
		await _frames(1)
		Input.action_press("fire")
		await _frames(2)
		Input.action_release("fire")
		shots += 1
		await _secs(Tuning.revolver_rate + 0.05)
	_check("sentry destroyed by shooting its core", not is_instance_valid(s) or s.dead, "shots %d" % shots)
	await _cleanup()

# ------------------------------------------------------------------ elites
func _test_elites() -> void:
	for script in [LEAPER, GUNNER, BLOATER, SENTRY]:
		for mods in [["giant"], ["tiny"]]:
			await _place(Vector3(-20, 0.1, 25))
			var e: Node = _spawn(script, Vector3(-20, 0.5, 14), mods)
			await _secs(1.5)
			var ok: bool = is_instance_valid(e) and not e.dead and absf(e.size_mult - (1.5 if mods[0] == "giant" else 0.65)) < 0.01
			_check("%s as %s works" % [e.enemy_id if is_instance_valid(e) else "?", mods[0]], ok,
				"pos %s" % (str(e.global_position) if is_instance_valid(e) else "-"))
			await _cleanup()
	# frenzied giant leaper still attacks
	await _place(Vector3(-20, 0.1, 25))
	var gl: Node = _spawn(LEAPER, Vector3(-20, 0.5, 15), ["giant", "frenzied"])
	_check("giant frenzied leaper hurts player", await _wait_hurt(8.0))
	await _cleanup()
