extends Node
## 0.3.0 weapons: variants, weapon cards, interactions, fire hooks.
## --suite=weapons3 --map=res://scripts/tests/test_range_map.gd --no-rounds

const HUSK := preload("res://scripts/enemies/husk.gd")
const SPITTER := preload("res://scripts/enemies/spitter.gd")

var main: Node
var p: Player
var w: Node
var failures := 0
var kills := 0
var styles := {}
var fired_events := []

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[weapons3] " + label + ("  (" + detail + ")" if detail != "" else ""))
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

func _hold(action: String, s: float) -> void:
	Input.action_press(action)
	await _secs(s)
	Input.action_release(action)

func _release_all() -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right", "jump", "dash", "slide", "fire", "alt_fire", "punch"]:
		Input.action_release(a)

func _place(pos: Vector3) -> void:
	_release_all()
	p.global_position = pos
	p.velocity = Vector3.ZERO
	p.set_view_yaw(0.0)
	p.hp = 100.0
	p.hard_damage = 0.0
	await _frames(20)

func _spawn(script: Script, pos: Vector3, freeze := true) -> Node:
	var e: Node3D = script.new()
	e.position = pos
	get_tree().current_scene.add_child(e)
	await _frames(3)
	if freeze:
		e.set_physics_process(false)
	return e

func _cleanup() -> void:
	_release_all()
	for e in get_tree().get_nodes_in_group("enemy"):
		e.die({"source": "test"})
	for g in ["enemy_projectile", "coin", "core", "rocket", "nail", "magnet", "sawblade", "cannonball"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	await _frames(5)

func _equip(i: int, variant: int) -> void:
	w._switch_to(i)
	await _secs(0.3)
	w.weapons[i].set_variant(variant)
	await _secs(0.1)

func _unlock_card(id: String) -> void:
	Run.upgrade_stacks[id] = Run.stacks(id) + 1

func run() -> int:
	p = Game.player
	w = p.weapons
	Game.god_mode = true
	Events.enemy_killed.connect(func(_e, _i): kills += 1)
	Events.style_event.connect(func(label, _pts): styles[label.split(" ")[0]] = styles.get(label.split(" ")[0], 0) + 1)
	Events.player_fired.connect(func(id, v): fired_events.append([id, v]))
	for id in w.WEAPON_IDS:
		w.unlock(id)
	await _frames(10)

	# ---------------------------------------------------------------- variant cycling + locks
	await _place(Vector3(-20, 0.1, 25))
	w._switch_to(0)
	await _secs(0.3)
	w.weapons[0].set_variant(0)
	await _tap("weapon_1")
	_check("revolver: 1 again -> MARKSMAN (base variant)", w.revolver_variant == 1)
	await _tap("weapon_1")
	_check("revolver: SHARPSHOOTER locked without its card -> back to PIERCER", w.revolver_variant == 0)
	_unlock_card("var_revolver_2")
	await _tap("weapon_1")
	await _tap("weapon_1")
	_check("revolver: card unlocks SHARPSHOOTER (3rd in the cycle)", w.revolver_variant == 2, w.weapon_label())
	_check("label shows variant", "SHARPSHOOTER" in w.weapon_label())
	var hs: Dictionary = w.hud_state()
	_check("hud_state lists variants", hs.get("variants", []).size() == 3 and hs.get("variant", "") == "SHARPSHOOTER")
	w._switch_to(1)
	await _secs(0.3)
	var v0: int = w.weapons[1].variant
	await _tap("weapon_2")
	_check("shotgun: SAWBLADE locked by default", w.weapons[1].variant == v0)
	for id in ["var_shotgun_1", "var_nailgun_1", "var_railcannon_1", "var_rocket_1"]:
		_unlock_card(id)
	await _tap("weapon_2")
	_check("shotgun: card unlocks SAWBLADE", w.weapons[1].variant == 1, w.weapon_label())

	# ---------------------------------------------------------------- fire hooks
	fired_events.clear()
	await _equip(0, 0)
	await _tap("fire")
	await _frames(2)
	_check("player_fired emitted with weapon id", fired_events.size() >= 1 and fired_events[-1][0] == "revolver")
	_check("last_fire_* exposed", w.last_fire_id == "revolver" and w.since_fire("revolver") < 0.5 and w.last_fire_dir.length() > 0.9)

	# ---------------------------------------------------------------- sharpshooter bounce
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(0, 2)
	# husk hidden behind the west wall corner: aim at the side wall so the bounce finds it
	var h: Node = await _spawn(SPITTER, Vector3(-27, 0.1, 15))
	var k0 := kills
	var hp0: float = h.hp
	p.look_at_point(Vector3(-30.0, 1.4, 20.5))
	await _hold("alt_fire", Tuning.charge_time * 0.8 + 0.15)
	await _frames(4)
	_check("sharpshooter beam bounces off a wall into an enemy", kills > k0 or (is_instance_valid(h) and h.hp < hp0), "hp %.1f" % (h.hp if is_instance_valid(h) else -1.0))

	# ---------------------------------------------------------------- sawblade
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(1, 1)
	h = await _spawn(HUSK, Vector3(-20, 0.1, 15))
	k0 = kills
	p.look_at_point(h.global_position + Vector3.UP * 1.0)
	await _tap("alt_fire")
	await _frames(3)
	_check("sawblade launched", get_tree().get_nodes_in_group("sawblade").size() == 1)
	await _secs(1.2)
	_check("sawblade grinds a husk to death", kills > k0)

	# ---------------------------------------------------------------- overheat
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(2, 1)
	var ng: Node = w.weapons[2]
	p.look_at_point(Vector3(-20, 1.5, 5))
	await _hold("fire", 2.0)
	_check("overheat: firing builds heat", ng.heat > 0.3, "heat %.2f" % ng.heat)
	h = await _spawn(HUSK, Vector3(-20, 0.1, 15))
	k0 = kills
	p.look_at_point(h.global_position + Vector3.UP * 1.0)
	await _tap("alt_fire")
	_check("overheat: RMB vents into a burst", ng.vent_time > 0.0 and ng.heat == 0.0)
	await _secs(0.8)
	_check("overheat burst kills a husk", kills > k0)

	# ---------------------------------------------------------------- tesla rail
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(3, 1)
	w.weapons[3].recharge = 0.0
	var a: Node = await _spawn(SPITTER, Vector3(-20, 0.1, 15))
	var b1: Node = await _spawn(SPITTER, Vector3(-14, 0.1, 13))
	var b2: Node = await _spawn(SPITTER, Vector3(-26, 0.1, 13))
	var hb1: float = b1.hp
	var hb2: float = b2.hp
	p.look_at_point(a.global_position + Vector3.UP * 1.0)
	await _tap("fire")
	await _frames(3)
	var arced: bool = (not is_instance_valid(b1) or b1.hp < hb1) and (not is_instance_valid(b2) or b2.hp < hb2)
	_check("tesla rail arcs to enemies off the beam line", arced)

	# ---------------------------------------------------------------- cannonball + parry
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(4, 1)
	h = await _spawn(HUSK, Vector3(-20, 0.1, 13))
	k0 = kills
	p.look_at_point(h.global_position + Vector3.UP * 1.2)
	await _hold("alt_fire", 1.1)
	await _frames(2)
	_check("cannonball fired", get_tree().get_nodes_in_group("cannonball").size() == 1)
	await _secs(1.0)
	_check("charged cannonball smashes a husk", kills > k0)
	# punch it right out of the barrel -> parried (boosted)
	await _secs(2.6)
	p.look_at_point(Vector3(-20, 1.5, 5))
	await _hold("alt_fire", 0.3)
	await _frames(1)
	var balls := get_tree().get_nodes_in_group("cannonball")
	var ball: Node = balls[0] if balls.size() > 0 else null
	await _tap("punch")
	await _frames(3)
	_check("punching your cannonball boosts it", ball != null and is_instance_valid(ball) and ball.boosted)

	# ---------------------------------------------------------------- interactions
	# rail detonates EVERY rocket along the beam
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(4, 0)
	var rockets := []
	for i in 2:
		p.look_at_point(Vector3(-20, 1.6, 0))
		await _secs(1.0)
		Input.action_press("alt_fire")      # freeze
		await _tap("fire")
		await _secs(0.12 + i * 0.12)
		rockets = get_tree().get_nodes_in_group("rocket")
	Input.action_press("alt_fire")
	await _frames(3)
	var before := get_tree().get_nodes_in_group("rocket").size()
	Input.action_release("alt_fire")
	for r in get_tree().get_nodes_in_group("rocket"):
		r.set_frozen(true)
	w._switch_to(3)
	await _secs(0.3)
	w.weapons[3].set_variant(0)
	w.weapons[3].recharge = 0.0
	p.look_at_point(Vector3(-20, 1.6, 0))
	await _frames(2)
	var styles0: int = styles.get("DETONATED", 0)
	await _tap("fire")
	await _frames(3)
	_check("rail beam detonates every frozen rocket on its line", before >= 2 and get_tree().get_nodes_in_group("rocket").is_empty() and styles.get("DETONATED", 0) - styles0 >= 2, "rockets before %d" % before)

	# magnetized nails ignite a core
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	w.weapons[2].set_variant(0)
	var core: Node3D = load("res://scripts/combat/core.gd").new()
	core.position = Vector3(-20, 1.6, 18)
	main.add_child(core)
	core.set_physics_process(false)
	var nail: Node3D = load("res://scripts/weapons/nail.gd").new()
	nail.velocity = Vector3(0, 0, -60)
	nail.burning = true
	nail.position = Vector3(-20, 1.6, 20)
	main.add_child(nail)
	var ig0: int = styles.get("IGNITION", 0)
	await _frames(10)
	_check("burning nail ignites a core it passes", not is_instance_valid(core) and styles.get("IGNITION", 0) > ig0)

	# coin punch
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	h = await _spawn(SPITTER, Vector3(-20, 0.1, 12))
	var coin: Node3D = load("res://scripts/combat/coin.gd").new()
	coin.position = Vector3(-20, 1.5, 23)
	main.add_child(coin)
	coin.set_physics_process(false)
	hp0 = h.hp
	coin.set_physics_process(true)
	coin.punch((h.head_position() - coin.global_position).normalized())
	await _frames(30)
	_check("punched coin flies into an enemy and hurts it", not is_instance_valid(h) or h.hp < hp0)

	# ---------------------------------------------------------------- weapon cards
	var defs: Dictionary = Upgrades.all_defs()
	_check("weapon cards are merged into the upgrade pool", defs.has("rev_quickdraw") and defs.has("var_rocket_1") and defs.size() >= 45, "total %d" % defs.size())
	var wcount := 0
	for id in WeaponUpgrades.DEFS:
		wcount += 1
		var d: Dictionary = WeaponUpgrades.DEFS[id]
		if not (d.has("requires_weapon") and d.has("abbr") and d["rarity"] in ["common", "rare", "epic"]):
			_check("card %s well-formed" % id, false)
	_check("~15+ weapon cards", wcount >= 15, str(wcount))
	# quickdraw changes revolver cadence
	await _cleanup()
	await _place(Vector3(-20, 0.1, 25))
	await _equip(0, 0)
	await _secs(0.5)
	await _tap("fire")
	var cd_plain: float = w.weapons[0]._fire_cd
	_unlock_card("rev_quickdraw")
	await _secs(0.6)
	await _tap("fire")
	var cd_quick: float = w.weapons[0]._fire_cd
	_check("Quickdraw shortens revolver cooldown", cd_quick < cd_plain * 0.9, "%.3f -> %.3f" % [cd_plain, cd_quick])
	# eligibility: a railcannon card isn't offered while the railcannon is locked
	w.unlocked.erase("railcannon")
	_check("rail cards need the railcannon", not Upgrades.is_eligible("rc_capacitor", p))
	w.unlock("railcannon")
	_check("rail cards offered once unlocked", Upgrades.is_eligible("rc_capacitor", p))

	await _cleanup()
	Game.god_mode = false
	print("\n==== WEAPONS3: %d failed ====" % failures)
	return failures
