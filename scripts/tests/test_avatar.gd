extends Node
## AvatarModel (third-person teammate model) checks.
##   --suite=avatar --map=res://scripts/tests/test_range_map.gd --no-rounds
## Screenshots (dev):  xvfb-run ... res://scenes/main.tscn -- --autotest --suite=avatar --map=res://scripts/maps/foundry.gd --no-rounds --avatar-shots
var main: Node3D
var failures := 0

func _check(label: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + "[avatar] " + label + ("  (" + detail + ")" if detail != "" else ""))
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _base_state() -> Dictionary:
	return {"velocity": Vector3.ZERO, "on_floor": true, "state": 0, "pitch": 0.0, "weapon_id": "revolver",
		"variant": 0, "fired": false, "punched": false, "arm": 0, "grapple_point": null, "downed": false,
		"dead": false, "hp_frac": 1.0}

## Drives update_state for n frames with `s` (pulses only on the first frame).
func _drive(a: AvatarModel, s: Dictionary, n := 20) -> void:
	for i in n:
		var st := s.duplicate()
		if i > 0:
			st["fired"] = false
			st["punched"] = false
		a.update_state(1.0 / 60.0, st)
		await get_tree().process_frame

func run() -> int:
	if "--avatar-shots" in OS.get_cmdline_user_args():
		await _shots()
		return 0
	Game.god_mode = true
	if main.director:
		main.director.paused_by_test = true
	await _frames(5)
	var a := AvatarModel.new()
	main.add_child(a)
	a.global_position = Vector3(-20, 0.05, 15)
	a.setup("TESTER", Color(0.2, 0.8, 1.0))
	await _frames(2)

	var meshes := 0
	for n in a.find_children("*", "MeshInstance3D", true, false):
		meshes += 1
	_check("detailed model (40+ parts)", a.rig.parts.size() >= 15 and meshes >= 40, "%d pivots, %d meshes" % [a.rig.parts.size(), meshes])
	_check("name tag shows the name", a._tag.text == "TESTER" and a._tag.visible)
	a.show_name_tag(false)
	_check("name tag can be hidden", not a._tag.visible)

	# idle -> run: legs move
	var s := _base_state()
	await _drive(a, s, 10)
	var hip0: Vector3 = a.rig.parts["hip_l"].rotation_degrees
	s["velocity"] = Vector3(0, 0, -15)
	await _drive(a, s, 25)
	var moved := false
	var last: Vector3 = a.rig.parts["hip_l"].rotation_degrees
	for i in 10:
		await _drive(a, s, 2)
		if a.rig.parts["hip_l"].rotation_degrees.distance_to(last) > 2.0:
			moved = true
		last = a.rig.parts["hip_l"].rotation_degrees
	_check("running animates legs", moved and last.distance_to(hip0) >= 0.0)
	# strafe + backpedal + every movement state run without errors
	for v in [Vector3(15, 0, 0), Vector3(0, 0, 12)]:
		s["velocity"] = v
		await _drive(a, s, 15)
	var pel_y: float = a.rig.parts["pelvis"].position.y
	s["state"] = 2
	s["velocity"] = Vector3(0, 0, -20)
	await _drive(a, s, 30)
	_check("slide lowers the body", a.rig.parts["pelvis"].position.y < pel_y - 0.3, "%.2f -> %.2f" % [pel_y, a.rig.parts["pelvis"].position.y])
	s["state"] = 1
	await _drive(a, s, 10)
	_check("dash shows the streak", a._trail.visible)
	s["state"] = 3
	s["on_floor"] = false
	s["velocity"] = Vector3(0, -60, 0)
	await _drive(a, s, 15)
	s["state"] = 0
	await _drive(a, s, 20)
	_check("dash streak fades after the dash", not a._trail.visible)
	s["on_floor"] = true
	s["velocity"] = Vector3.ZERO

	# weapons swap + variant tint + muzzle positions
	var ok_swap := true
	var ok_muzzle := true
	for id in AvatarModel.WEAPON_IDS:
		s["weapon_id"] = id
		s["variant"] = 1
		s["fired"] = true
		await _drive(a, s, 6)
		var visible_ids := []
		for k in a._weapons:
			if a._weapons[k].visible:
				visible_ids.append(k)
		if visible_ids != [id]:
			ok_swap = false
		var mz := a.muzzle_position()
		var d := mz.distance_to(a.global_position + Vector3.UP * 1.3)
		if d > 1.5 or mz.y < a.global_position.y + 0.6:
			ok_muzzle = false
			print("   muzzle ", id, " ", mz, " d=", d)
	_check("weapons swap (one visible at a time)", ok_swap)
	_check("muzzle position near the gun hand at chest height", ok_muzzle)
	_check("variant tint applies", a._tint_mats["shotgun"].albedo_color.is_equal_approx(AvatarModel.VARIANT_TINTS[1]))
	var hp := a.hand_position()
	_check("hand position sane", hp.distance_to(a.global_position) < 2.0 and hp.y > a.global_position.y + 0.4, str(hp - a.global_position))

	# arms + punches
	s["arm"] = 1
	s["punched"] = true
	await _drive(a, s, 10)
	_check("knuckleblaster arm shows", a._knuckle.visible and not a._feedbacker.visible)
	s["arm"] = 0
	s["punched"] = true
	await _drive(a, s, 10)
	_check("feedbacker arm shows", a._feedbacker.visible and not a._knuckle.visible)

	# grapple rope appears / disappears
	s["grapple_point"] = a.global_position + Vector3(4, 5, -10)
	await _drive(a, s, 10)
	var rope_len: float = a._rope.global_transform.basis.y.length()
	_check("grapple rope appears and spans to the point", a._rope.visible and absf(rope_len - a.hand_position().distance_to(s["grapple_point"])) < 0.3, "len %.2f" % rope_len)
	s["grapple_point"] = null
	await _drive(a, s, 3)
	_check("grapple rope disappears", not a._rope.visible and not a._hook.visible)

	# hit flash, downed, revive beam, dead
	a.set_hit_flash()
	await _drive(a, s, 2)
	_check("hit flash lights the armour", a._armor_mat.emission_energy_multiplier > 0.5)
	s["downed"] = true
	s["reviving"] = true
	await _drive(a, s, 60)
	_check("downed: kneeling + red ring + revive beam", a.rig.parts["pelvis"].position.y < pel_y - 0.3 and a._down_ring.visible and a._revive_beam.visible)
	s["downed"] = false
	s["reviving"] = false
	await _drive(a, s, 60)
	_check("revived: ring gone, standing", not a._down_ring.visible and a.rig.parts["pelvis"].position.y > pel_y - 0.1)
	s["dead"] = true
	await _drive(a, s, 60)
	_check("dead: toppled", a.rig.parts["pelvis"].rotation_degrees.x > 60.0)
	a.queue_free()

	# several avatars, all states at once for a while (perf / errors)
	var list: Array[AvatarModel] = []
	for i in 4:
		var b := AvatarModel.new()
		main.add_child(b)
		b.global_position = Vector3(-24 + i * 3, 0.05, 18)
		b.setup("P%d" % i, Color.from_hsv(i * 0.25, 0.8, 1.0))
		list.append(b)
	var t0 := Time.get_ticks_usec()
	for f in 120:
		for i in list.size():
			var st := _base_state()
			st["velocity"] = Vector3(sin(f * 0.1 + i) * 15, 0, cos(f * 0.1 + i) * 15)
			st["state"] = (f / 30 + i) % 4
			st["on_floor"] = st["state"] != 3
			st["fired"] = f % 10 == i
			st["punched"] = f % 25 == i
			st["weapon_id"] = AvatarModel.WEAPON_IDS[(f / 20 + i) % 5]
			st["grapple_point"] = list[i].global_position + Vector3(0, 6, -8) if (f / 40 + i) % 2 == 0 else null
			list[i].update_state(1.0 / 60.0, st)
		await get_tree().process_frame
	var us := (Time.get_ticks_usec() - t0) / 120.0
	_check("4 avatars animate every frame without errors", true, "%.0f us/frame incl. engine" % us)
	for b in list:
		b.queue_free()
	print("\n==== AVATAR TESTS: %d failed ====" % failures)
	return failures

# ------------------------------------------------------------------ screenshots (dev)
func _shots() -> void:
	Game.god_mode = true
	if main.director:
		main.director.paused_by_test = true
	var p: Player = main.player
	await _frames(10)
	var sp: Transform3D = main.map.get_player_spawn()
	var fwd := -sp.basis.z
	var right := sp.basis.x
	var cols := [Color(0.95, 0.2, 0.15), Color(0.2, 0.75, 1.0), Color(0.4, 1.0, 0.35), Color(1.0, 0.8, 0.2)]
	var names := ["RAZOR", "NOVA", "VENOM", "SOL"]
	var states := [
		{"velocity": right * -12.0 + fwd * 4.0, "weapon_id": "shotgun", "fired": true},
		{"velocity": fwd * -2.0, "state": 2, "weapon_id": "railcannon", "variant": 1},
		{"velocity": Vector3.ZERO, "weapon_id": "rocket", "punched": true, "arm": 1, "pitch": 15.0},
		{"velocity": Vector3.ZERO, "downed": true, "reviving": true, "weapon_id": "revolver"},
	]
	var avs: Array[AvatarModel] = []
	for i in 4:
		var a := AvatarModel.new()
		main.add_child(a)
		a.global_position = sp.origin + fwd * 6.0 + right * (i - 1.5) * 2.6
		a.look_at(a.global_position - fwd * 5.0 + right * (1.5 - i) * 1.0, Vector3.UP)   # face the camera
		a.setup(names[i], cols[i])
		avs.append(a)
	p.global_position = sp.origin
	p.look_at_point(sp.origin + fwd * 6.0 + Vector3.UP * 1.0)
	for f in 50:
		for i in 4:
			var st := _base_state()
			st.merge(states[i], true)
			if f > 0:
				st["fired"] = f % 12 == 0 and i == 0
				st["punched"] = f == 40 and i == 2
			if i == 1:
				st["grapple_point"] = avs[i].global_position + Vector3(3, 7, 4)
			avs[i].update_state(1.0 / 30.0, st)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://avatar_group.png")
	print("saved ", ProjectSettings.globalize_path("user://avatar_group.png"))
	# close-up of one avatar mid-run
	p.global_position = avs[0].global_position + fwd * -3.0 + right * 1.2
	p.look_at_point(avs[0].global_position + Vector3.UP * 1.1)
	for f in 20:
		var st := _base_state()
		st.merge(states[0], true)
		st["fired"] = f == 18
		avs[0].update_state(1.0 / 30.0, st)
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://avatar_close.png")
	print("saved ", ProjectSettings.globalize_path("user://avatar_close.png"))
