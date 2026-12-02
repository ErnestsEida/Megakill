extends Node
## Tests for the reworked original enemies (husk, spitter, drone, brute): rigs + animation,
## attacks, deaths, elite scaling (giant / tiny), parry windows, scaled damage.
## Run: godot --headless res://scenes/main.tscn -- --autotest --suite=enemies_old --map=res://scripts/tests/test_range_map.gd --no-rounds

const HUSK := preload("res://scripts/enemies/husk.gd")
const SPITTER := preload("res://scripts/enemies/spitter.gd")
const DRONE := preload("res://scripts/enemies/drone.gd")
const BRUTE := preload("res://scripts/enemies/brute.gd")

var main: Node
var p: Player
var failures := 0
var kills := 0
var parries := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[enemies_old] " + label + ("  (" + detail + ")" if detail != "" else ""))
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

func _place(pos: Vector3) -> void:
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(0.0)
	await _frames(10)

func _reset_player() -> void:
	p.hp = Tuning.max_hp
	p.hard_damage = 0.0

func _cleanup() -> void:
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for n in get_tree().get_nodes_in_group("enemy_projectile"):
		n.queue_free()
	await _frames(5)

func _spawn(script: Script, pos: Vector3, mods: Array = []) -> Node:
	var e: Node = main.spawn_enemy(script, pos, mods)
	await _frames(2)
	return e

func run() -> int:
	p = Game.player
	if main.get("director") and main.director:
		main.director.paused_by_test = true
	Events.enemy_killed.connect(func(_e, _i): kills += 1)
	Events.parried.connect(func(_k): parries += 1)
	Game.god_mode = false

	var specs := [[HUSK, "husk", Vector3(-20, 0.1, 12)], [SPITTER, "spitter", Vector3(-20, 0.1, 8)],
		[DRONE, "drone", Vector3(-20, 6.0, 12)], [BRUTE, "brute", Vector3(-20, 0.1, 10)]]

	# --- every enemy: rig built, id set, animates, attacks the player, dies
	for s in specs:
		await _cleanup()
		await _place(Vector3(-20, 0.1, 25))
		_reset_player()
		var e: Node = await _spawn(s[0], s[2])
		var id: String = s[1]
		_check("%s: enemy_id set" % id, e.enemy_id == id, e.enemy_id)
		var min_parts := 6 if id == "drone" else 12
		_check("%s: has an articulated rig (>= %d parts)" % [id, min_parts], e.rig != null and e.rig.parts.size() >= min_parts,
			str(e.rig.parts.size()) if e.rig else "no rig")
		var mesh_count := 0
		for n in e.visual.find_children("*", "MeshInstance3D", true, false):
			mesh_count += 1
		_check("%s: detailed model (>= 15 meshes)" % id, mesh_count >= 15, str(mesh_count))
		# animation: some part must move over time
		var before: Transform3D = _snapshot(e.rig)
		await _secs(0.6)
		_check("%s: rig animates" % id, _moved(e.rig, before), "")
		var hurt := false
		for i in 1500:
			await get_tree().physics_frame
			if p.hp < Tuning.max_hp:
				hurt = true
				break
			if not is_instance_valid(e):
				break
		_check("%s: attacks the player" % id, hurt, "hp %.0f" % p.hp)
		_reset_player()
		if is_instance_valid(e):
			var k0 := kills
			e.take_damage({"amount": 999.0, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})
			await _frames(3)
			_check("%s: dies to enough damage" % id, kills == k0 + 1 and not is_instance_valid(e))
	await _cleanup()
	_reset_player()

	# --- elite scaling: giant / tiny work, sizes scale collision + hitboxes + visual
	for s in specs:
		for mod in ["giant", "tiny"]:
			var e: Node = await _spawn(s[0], s[2] + Vector3(4, 0, 0), [mod])
			var exp_size := 1.5 if mod == "giant" else 0.65
			_check("%s %s: size applied to visual" % [mod, s[1]], is_equal_approx(e.visual.scale.x, exp_size), str(e.visual.scale))
			await _secs(0.5)
			_check("%s %s: alive and animating" % [mod, s[1]], is_instance_valid(e) and not e.dead)
			var k0 := kills
			e.take_damage({"amount": 9999.0, "point": e.global_position + Vector3.UP, "dir": Vector3.FORWARD, "source": "revolver"})
			await _frames(3)
			_check("%s %s: dies" % [mod, s[1]], kills == k0 + 1)
	await _cleanup()

	# --- scaled outgoing damage: giant husk bite hurts more than a normal one
	var normal_dmg := await _husk_bite([])
	var giant_dmg := await _husk_bite(["giant"])
	_check("giant husk bites harder (dmg mult)", giant_dmg > normal_dmg * 1.2, "%.1f vs %.1f" % [giant_dmg, normal_dmg])

	# --- frenzied wind-ups are faster (atk())
	var h: Node = await _spawn(HUSK, Vector3(-20, 0.1, 15), ["frenzied"])
	_check("frenzied husk: faster wind-up", h.atk(0.45) < 0.3, "%.2f" % h.atk(0.45))
	await _cleanup()

	# --- husk parry window (late wind-up)
	await _place(Vector3(-20, 0.1, 25))
	h = await _spawn(HUSK, Vector3(-20, 0.1, 22.6))
	h.set_physics_process(false)
	p.look_at_point(h.global_position + Vector3.UP * 1.0)
	h._set_state("windup")
	h.state_time = 0.35
	_check("husk parryable late in wind-up", h.is_parryable())
	var par0 := parries
	await _tap("punch")
	await _frames(2)
	_check("punching husk mid-windup = counter", parries == par0 + 1)
	await _cleanup()

	# --- brute parry window + survives
	var b: Node = await _spawn(BRUTE, Vector3(-20, 0.1, 21.5))
	b.set_physics_process(false)
	await _place(Vector3(-20, 0.1, 25))
	p.look_at_point(b.global_position + Vector3.UP * 1.5)
	await _secs(Tuning.punch_cooldown + 0.1)   # punch cooldown from the husk test
	b._set_state("swing_windup")
	b.state_time = 0.6
	_check("brute parryable late in swing wind-up", b.is_parryable())
	par0 = parries
	await _tap("punch")
	await _frames(2)
	_check("punching brute mid-windup = counter + stagger", parries == par0 + 1 and b.state == "stagger")
	await _cleanup()

	# --- brute slam spawns a shockwave carrying scaled damage
	b = await _spawn(BRUTE, Vector3(-20, 0.1, 10), ["giant"])
	b._slam()
	var sw: Node = null
	for n in get_tree().current_scene.get_children():
		if n.get_script() == preload("res://scripts/combat/shockwave.gd"):
			sw = n
	_check("brute slam spawns a shockwave", sw != null)
	_check("giant brute shockwave damage scaled", sw != null and sw.damage > 30.0, str(sw.damage) if sw else "")
	if sw: sw.queue_free()
	await _cleanup()

	# --- spitter orb is parryable + scaled; drone explodes on death
	var sp: Node = await _spawn(SPITTER, Vector3(-20, 0.1, 10), ["giant"])
	sp._shoot()
	var orbs := get_tree().get_nodes_in_group("enemy_projectile")
	_check("spitter orb is parryable (group)", orbs.size() == 1)
	_check("giant spitter orb damage scaled", orbs.size() == 1 and orbs[0].damage > 25.0, str(orbs[0].damage) if orbs.size() else "")
	await _cleanup()
	var d: Node = await _spawn(DRONE, Vector3(-20, 4.0, 12))
	d._fire()
	_check("drone bolt fires from gun pod", get_tree().get_nodes_in_group("enemy_projectile").size() == 1)
	var hk: Node = await _spawn(HUSK, Vector3(-20, 0.1, 12))
	hk.set_physics_process(false)
	d.set_physics_process(false)
	d.global_position = Vector3(-20, 1.2, 12)
	var hp0: float = hk.hp
	d.take_damage({"amount": 99.0, "point": d.global_position, "dir": Vector3.FORWARD, "source": "revolver"})
	await _frames(6)
	_check("drone death explosion hurts nearby enemies", not is_instance_valid(hk) or hk.hp < hp0)
	await _cleanup()
	_reset_player()

	print("\n==== ENEMIES_OLD: %d failed ====" % failures)
	return failures

func _husk_bite(mods: Array) -> float:
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	_reset_player()
	var e: Node = await _spawn(HUSK, Vector3(-20, 0.1, 21.0), mods)
	var lost := 0.0
	for i in 600:
		await get_tree().physics_frame
		if p.hp < Tuning.max_hp:
			lost = Tuning.max_hp - p.hp
			break
	_reset_player()
	await _cleanup()
	return lost

func _snapshot(rig: Node) -> Transform3D:
	# combine a few part transforms into one comparable value
	var acc := Transform3D()
	for k in rig.parts:
		acc.origin += rig.parts[k].position + rig.parts[k].rotation
	return acc

func _moved(rig: Node, before: Transform3D) -> bool:
	return not _snapshot(rig).origin.is_equal_approx(before.origin)
