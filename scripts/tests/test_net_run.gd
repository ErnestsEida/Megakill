extends "res://scripts/tests/test_net_common.gd"
## Full co-op run loop: round-5 upgrade (per-player offers, everyone picks, "waiting for N"), shop purchase on a
## client (own currency, world not paused), matching arena layouts, portal countdown -> map 2 for everyone at
## distinct spawns, downed + revive through the co-op HUD, team wipe -> run-over with the team table everywhere.

const RUN_OVER := preload("res://scripts/run/run_over.gd")

func scenario(st: int) -> int:
	hold_director()
	if st == 1:
		return await _stage1()
	return await _stage2()

func _coop_hud() -> Node:
	return get_tree().root.find_child("CoopHud", true, false)

func _killer() -> void:
	while is_inside_tree():
		if is_host():
			kill_all_enemies()
		await secs(0.2)

func _stage1() -> int:
	await wait_until(func(): return Game.players.size() == nclients + 1, 15.0)
	check("co-op HUD present", _coop_hud() != null)
	check("practice is disabled online", (func(): Run.start_practice(); return not Run.practice).call())
	# ---- round 5 -> upgrade for everyone
	if is_host():
		await secs(0.5)
		Run.round = 4
		director().start_round(5)
		await secs(0.4)
		kill_all_enemies()
		await secs(0.2)
		director()._round_cleared()
	var ok := await wait_until(func(): return director().upgrade_screen != null, 15.0)
	check("upgrade screen opened", ok, director().state)
	await secs(0.5)
	var my_lay := {"layout5": Game.map.layout_signature() if Game.map.has_method("layout_signature") else ""}
	var my_off := {"offers": str(director().upgrade_screen.offers) if director().upgrade_screen else ""}
	send(my_lay)
	send(my_off)
	if not is_host():
		director().upgrade_screen.pick(0)
		ok = await wait_until(func(): return director().waiting_picks() >= 1, 5.0)
		check("client sees the host still picking", ok, str(director().waiting_picks()))
		await secs(0.3)
		var hud := _coop_hud()
		check("waiting text shown", hud != null and hud.waiting_text().begins_with("WAITING FOR"), hud.waiting_text() if hud else "")
		check("host has not moved on", director().state == "upgrade", director().state)
		send({"picked": index})
	else:
		var m := await wait_msgs("picked", nclients, 15.0)
		check("all clients picked", m.size() == nclients)
		check("host was still in upgrade", director().state == "upgrade" and director().waiting_picks() == 1, str(director().waiting_picks()))
		var offers: Array = (await wait_msgs("offers", nclients, 5.0)) + [my_off]
		var distinct := {}
		for o in offers:
			distinct[o["offers"]] = true
		check("upgrade offers rolled per player", distinct.size() > 1, str(distinct.keys()))
		var lay: Array = (await wait_msgs("layout5", nclients, 5.0)) + [my_lay]
		check("arena layout identical on every peer", lay.all(func(x): return x["layout5"] == lay[0]["layout5"]), str(lay.map(func(x): return x["layout5"])))
		director().upgrade_screen.pick(0)
	ok = await wait_until(func(): return director().state == "portal", 10.0)
	check("portal opened after everyone picked", ok, director().state)
	check("one upgrade taken", Run.upgrades_taken.size() == 1, str(Run.upgrades_taken))
	# ---- shop on a client: own currency, world keeps running
	ok = await wait_until(func(): return director().shop != null and is_instance_valid(director().shop), 5.0)
	check("shop kiosk on every peer", ok)
	if is_host():
		Run.style_points = 5000
		send({"host_pts": true})
		await wait_msgs("bought", 1, 15.0)
		check("host currency untouched by client purchase", Run.style_points == 5000, str(Run.style_points))
	elif index == 0:
		await wait_msgs("host_pts", 1, 10.0)
		Run.style_points = 100000
		var ui: Node = director().shop.open_ui()
		await secs(0.3)
		check("shop does not pause the world online", not get_tree().paused)
		var item := ""
		for it in ui.ITEMS:
			if ui.blocked_reason(it["id"]) == "" and it["id"] != "upgrade":
				item = it["id"]
				break
		var before := Run.style_points
		check("bought " + item, item != "" and ui.buy(item))
		check("own style points spent", Run.style_points < before, "%d -> %d" % [before, Run.style_points])
		ui.close()
		await secs(0.2)
		check("weapons re-enabled after shop", Game.player.weapons.process_mode != Node.PROCESS_MODE_DISABLED)
		send({"bought": item})
	# ---- portal: a client walks in -> countdown on everyone -> map 2
	var countdown := [false]
	Events.hud_message.connect(func(t, _d): if str(t).begins_with("PORTAL CLOSES"): countdown[0] = true)
	Game.set_meta("net_run_cd", countdown)
	await wait_msgs("bought", 1, 15.0)
	set_stage(2)
	if not is_host() and index == 0:
		Net.request_portal()
	await secs(30.0)
	check("map change happened", false)
	return failures

func _stage2() -> int:
	check("now on map 2", Run.map_index == 1, str(Run.map_index))
	var ok := await wait_until(func(): return Game.players.size() == nclients + 1, 15.0)
	check("everyone rebuilt on map 2", ok)
	_killer()
	await secs(1.0)
	var pos := Game.players.map(func(p): return p.global_position)
	var distinct := true
	for i in pos.size():
		for j in range(i + 1, pos.size()):
			if pos[i].distance_to(pos[j]) < 0.8:
				distinct = false
	check("players spawned at distinct points", distinct, str(pos))
	# ---- downed + revive through the HUD
	var hud := _coop_hud()
	check("co-op HUD on map 2", hud != null)
	if index == 0 and not is_host():
		Game.player.take_damage(99999.0, Vector3.ZERO, "void")
		await secs(0.2)
		check("downed overlay shown", hud.is_downed_overlay_visible())
		send({"downed": Net.local_id()})
		var saw := [false]
		ok = await wait_until(func():
			if hud.revive_of(Net.local_id()) > 0.0: saw[0] = true
			return not Game.player.dead, 15.0)
		check("victim saw revive progress", saw[0])
		check("revived by teammate", ok)
		check("downed overlay gone", not hud.is_downed_overlay_visible())
	elif is_host():
		var m := await wait_msgs("downed", 1, 10.0)
		if m.size() > 0:
			var v: Node = player_of(int(m[0]["downed"]))
			await wait_until(func(): return v.dead, 3.0)
			check("teammate panel lists the downed player", hud.teammates().has(v) and v.dead)
			Game.player.global_position = v.global_position + Vector3(1.0, 0, 0)
			Game.player.velocity = Vector3.ZERO
			await secs(0.3)
			check("HUD shows reviving target", hud.reviving_target() == v)
			ok = await wait_until(func(): return not v.dead, 8.0)
			check("host revived the teammate", ok)
		else:
			check("downed report", false)
	# ---- team wipe -> run over with team table everywhere
	await secs(1.5)
	if is_host():
		send({"all_die": true})
	else:
		await wait_msgs("all_die", 1, 15.0)
	await secs(0.3)
	Game.player.take_damage(99999.0, Vector3.ZERO, "void")
	ok = await wait_until(func(): return RUN_OVER.current != null and is_instance_valid(RUN_OVER.current), 10.0)
	check("run-over screen shown", ok)
	ok = await wait_until(func(): return RUN_OVER.team.size() == nclients + 1, 10.0)
	check("team table has every player", ok, str(RUN_OVER.team.size()))
	check("score marked co-op", int(Run.run_stats().get("coop", 1)) == nclients + 1)
	return failures
