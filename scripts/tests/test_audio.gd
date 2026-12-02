extends Node
## Audio checks: every contract sound resolves, every music track loads/loops, crossfade + stacking work.
var main: Node

func _check(label: String, ok: bool, detail := "") -> int:
	print(("PASS " if ok else "FAIL ") + label + ("  (" + detail + ")" if detail != "" else ""))
	return 0 if ok else 1

func run() -> int:
	var fails := 0
	fails += _check("buses Music + SFX exist", AudioServer.get_bus_index("Music") != -1 and AudioServer.get_bus_index("SFX") != -1)
	var missing: Array = []
	for n in Sfx.NAMES:
		if not Sfx.has_sound(n):
			missing.append(n)
	fails += _check("all %d contract sounds resolve" % Sfx.NAMES.size(), missing.is_empty(), str(missing))
	var variants: int = Sfx._resolve("shoot").size()
	fails += _check("shoot has variants", variants >= 3, str(variants))
	for t in ["menu", "combat_1", "combat_2", "combat_3", "upgrade", "game_over"]:
		var s: AudioStream = Music._load(t)
		var ok := s != null and s.get_length() > 5.0
		if ok and t != "game_over":
			ok = s.loop
		fails += _check("music '%s' loads (%.0fs)%s" % [t, s.get_length() if s else 0.0, " and loops" if t != "game_over" else ""], ok)
	Music.stop(0.0)   # the game scene may already be fading its own track in
	await get_tree().create_timer(0.1).timeout
	Music.play("combat_1", 0.3)
	await get_tree().create_timer(0.5).timeout
	var a: AudioStreamPlayer = Music._players[Music._active]
	fails += _check("music plays on bus Music at base level", a.playing and a.bus == "Music" and absf(a.volume_db - Music.BASE_DB) < 0.5, "%s %.1f dB" % [a.bus, a.volume_db])
	Music.play("combat_2", 0.3)
	await get_tree().create_timer(0.5).timeout
	var old: AudioStreamPlayer = Music._players[1 - Music._active]
	fails += _check("crossfade switches track and stops the old one", Music.current_track == "combat_2" and not old.playing)
	Music.duck(10.0, 0.4)
	fails += _check("duck lowers music", Music._players[Music._active].volume_db < Music.BASE_DB - 5.0)
	Music.stop(0.2)
	await get_tree().create_timer(0.4).timeout
	fails += _check("stop silences music", not Music._players[0].playing and not Music._players[1].playing)
	# stacking limit: 12 shotgun pellets in one frame -> at most STACK_LIMIT voices
	var before := 0
	for p in Sfx._pool:
		if p.playing:
			before += 1
	for i in 12:
		Sfx.play("hit")
	var after := 0
	for p in Sfx._pool:
		if p.playing:
			after += 1
	fails += _check("same-frame stacking capped", after - before <= Sfx.STACK_LIMIT, "%d new voices" % (after - before))
	Sfx.play_at("explosion", Vector3.ZERO)
	fails += _check("positional sound uses SFX bus", Sfx._live_3d.size() > 0 and Sfx._live_3d[-1].bus == "SFX")
	return fails
