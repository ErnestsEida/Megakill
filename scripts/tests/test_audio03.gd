extends Node
var main
func run() -> int:
	var names := "grapple_fire grapple_hit grapple_pull grapple_miss knuckle_punch knuckle_blast arm_switch boost_punch coin_punch sharpshooter_fire ricochet sawblade_fire sawblade_hit nail_overheat rail_drill rail_electric cannonball_fire napalm_spray weapon_variant_swap freshness_stale announce_d announce_c announce_b announce_a announce_s damage_warning offscreen_warning boss_intro boss_roar boss_phase boss_death boss_laser boss_slam arena_shift shop_open shop_buy shop_deny highscore daily_start practice_spawn limb_tear blood_splat slowmo_in slowmo_out".split(" ")
	var f := 0
	for n in names:
		if not Sfx.has_sound(n):
			print("FAIL missing ", n); f += 1
		else:
			Sfx.play(n, -40.0)
	if load("res://audio/music/boss.ogg") == null:
		print("FAIL boss.ogg"); f += 1
	Music.play("boss", 0.1)
	await get_tree().create_timer(0.4).timeout
	if Music.current_track != "boss":
		print("FAIL music boss"); f += 1
	Music.stop(0.0)
	print("checked %d names, %d failed" % [names.size(), f])
	return f
