class_name Explosion
## Area damage + knockback. Hurts enemies and (if close) the player, which allows rocket-jumps.

static func explode(pos: Vector3, radius: float, damage: float, player_damage: float, knock: float,
		source := "explosion", color := Color(1.0, 0.55, 0.15)) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var scene := tree.current_scene
	if scene == null:
		return
	# visual: expanding fading sphere + light + debris
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(color.r, color.g, color.b, 0.8)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 3.0
	var ball := Mk.sphere(1.0, m)
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ball.scale = Vector3.ONE * 0.2
	ball.position = pos
	scene.add_child(ball)
	var tw := ball.create_tween()
	tw.tween_property(ball, "scale", Vector3.ONE * radius, 0.15).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.35)
	tw.tween_callback(ball.queue_free)
	Mk.flash_light(scene, pos, color, 8.0, radius * 3.0, 0.3)
	Mk.burst(scene, pos, color, 30, radius * 3.0, 0.15, 0.6, Vector3.UP, 180.0, -10.0)
	Sfx.play_at("explosion", pos, 2.0)

	for e in tree.get_nodes_in_group("enemy"):
		if not is_instance_valid(e) or e.dead:
			continue
		var c: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
		var d := c.distance_to(pos)
		if d > radius + 0.5:
			continue
		var falloff := 1.0 - clampf(d / (radius + 0.5), 0.0, 1.0) * 0.5
		var dir := (c - pos).normalized() if d > 0.05 else Vector3.UP
		e.knockback(dir * knock * 0.5 * falloff + Vector3.UP * 4.0)
		e.take_damage({"amount": damage * falloff, "point": c, "dir": dir, "source": source,
			"stagger": true, "airborne": Game.player != null and Game.player.is_airborne()})

	var p: Player = Game.player
	if p != null and not p.dead:
		var pc := p.global_position + Vector3.UP * 0.9
		var d := pc.distance_to(pos)
		var shake := clampf(1.0 - d / (radius * 4.0), 0.0, 1.0)
		p.add_trauma(0.6 * shake)
		if d < radius:
			var falloff := 1.0 - clampf(d / radius, 0.0, 1.0) * 0.6
			var dir := (pc - pos).normalized() if d > 0.05 else Vector3.UP
			dir = (dir + Vector3.UP * 0.6).normalized()
			p.add_impulse(dir * knock * falloff)
			if player_damage > 0.0:
				p.take_damage(player_damage * falloff, pos, "explosion")
