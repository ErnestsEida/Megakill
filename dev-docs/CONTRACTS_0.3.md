# Megakill 0.3.0 — parallel work contracts

Baseline: git commit "0.3.0 scaffold" in /home/claude/megakill. Godot: /home/claude/godot/godot (4.7.2).
Work in your OWN COPY (`cp -r /home/claude/megakill /home/claude/work/<agent>`), edit ONLY files you own, and at the end
copy ONLY your owned files back into /home/claude/megakill (new files under your owned paths included).
Need a change elsewhere? Put it under "REQUESTS FOR INTEGRATOR" in your final report. Read dev-docs/CONTRACTS_0.2.md too.
Run the full suite in your copy before finishing: `tools/run_tests.sh /home/claude/godot/godot` (all must pass, or explain).
Add your own test file `scripts/tests/test_<agent>.gd` (Node with `var main` + async `run() -> int`), suite name = suffix.
Screenshots: xvfb-run (see CONTRACTS_0.2.md) and LOOK at them with Read for anything visual. Keep it fun, readable, Ultrakill-like.

## Features (user picked): 1 grapple, 4 speedometer + speed style, 5 second arm, 7 projectile boost, 8 weapon interactions,
9 weapon freshness, 10 weapon variants, 11 weapon-specific upgrade cards, 12 bosses every 5 rounds, 13 sandy elites (DONE),
14 enemy health bars + damage numbers, 15 damage-direction + off-screen warnings, 16 arenas that reshape between rounds,
17 shop at the portal, 19 difficulty, 20 high scores + daily seed run, 21 persistent blood + dismemberment,
23 style announcer + rising hit pitch, 24 more impact, 25 key rebinding + crosshair options, 26 graphics settings, 27 practice room.

## Ownership
| Agent | Owns | Features |
|---|---|---|
| ARMS | scripts/player/player.gd, scripts/player/arms.gd, scripts/player/arms/** (new) | 1 grapple (E), 5 second arm "Knuckleblaster" (G switches arm; heavy slow punch + shockwave blast, launches enemies upward, breaks Shieldbearer guard), 7 projectile boost (punch right after a shotgun blast: big boosted pellet cone; read `player.weapons.last_fire_id/last_fire_time`), punch a coin (8) → `coin.punch(dir)`, 24 parry camera kick, 4 speedometer DATA (`player.speed_style_bonus()` helper optional) |
| WEAPONS | scripts/player/weapons.gd, scripts/weapons/**, scripts/combat/coin.gd, core.gd, explosion.gd, projectile.gd | 10 one extra variant for EVERY weapon (revolver gets a 3rd: SHARPSHOOTER bouncing beam), press weapon key again cycles variants, variants unlocked via weapon cards; 11 weapon-specific upgrade cards in scripts/weapons/weapon_upgrades.gd (`const DEFS` like upgrades.gd entries + `"requires_weapon": id`; `static func apply(id, player) -> bool`; state persists via `Run.stacks(id)` because the player is rebuilt each map); 8 interactions: rail/piercer detonate rockets+cores along the beam, nails attracted by magnets ignite/explode near explosives, `coin.punch(dir)` (coin flies forward and ricochets on impact), shotgun boost hook: expose `last_fire_id`, `last_fire_time`, `last_fire_dir`; emit `Events.player_fired(id, variant)` on every shot |
| FEEL | scripts/ui/hud.gd, scripts/ui/style_meter.gd, scripts/fx/** (blood.gd, mk.gd, new gore.gd, decals, enemy_bars.gd, damage_numbers.gd, impact.gd …) | 4 speedometer on HUD + speed/air style bonus, 9 weapon freshness (per weapon/variant; stale weapons pay less style; HUD shows FRESH/USED/STALE; map kill sources → weapon ids), 14 health bars over elites + bosses (big boss bar at top of HUD), damage numbers (toggle `Settings.get_value("damage_numbers")`), 15 damage-direction indicator (Events.player_damaged_from) + off-screen threat arrows (group "enemy_projectile" heading at player, enemies in windup state), 21 gore.gd `static func on_enemy_death(e, info)` (detach rig limbs as rigid bodies + blood, call `e._spawn_gibs` style fallback when no rig) + persistent blood decals on floor/walls (Decal nodes, capped & pooled), 23 style announcer (`Sfx.play("announce_<rank letter lower>")` on rank up, emit Events.style_rank_changed) + `Game.combo_pitch` rising with kill streak, 24 slow-mo on the last kill of a round (current_scene.director.remaining() == 1 when killing), bigger hitstop on big kills. Crosshair drawing reads Settings keys below. |
| BOSSES | scripts/enemies/bosses/** | 12 three bosses (registry ids/paths fixed): `mirror.gd` (V2-like rival: dashes, slides, wall-jumps, shoots revolver/shotgun-like attacks, parryable shots, ~60 hp), `brute_king.gd` (giant armoured brute: hammer combos, double shockwaves, summons husks at 50% hp, ~90 hp), `high_priest.gd` (floating caster: orb barrages, laser cross, shields itself until pillars/totems are destroyed, ~70 hp). Each extends EnemyBase, `is_boss` set by director, phases, intro roar, big telegraphs, rig animation, boss music optional via `Music.play("boss")` if exists. |
| MAPS | scripts/maps/** | 16 `on_round_start(n)`: each map reshapes between rounds (pillars/platforms rise/sink via AnimatableBody3D tweens over ~2 s, hazards toggle); keep spawn points valid; re-bake navmesh after moving (bake on a thread or `bake_navigation_mesh(true)`), emit Events.arena_reshaped. Never trap/crush the player (check overlap before raising). |
| META | scripts/autoload/run.gd, scripts/run/**, scripts/main.gd, scripts/autoload/game.gd | 17 shop at the portal (open with E/use when near; currency = style points earned this run, `Run.style_points`; items: heal, max HP, reroll an upgrade offer, buy a random weapon card, buy a variant unlock, remove hard damage), 19 difficulty (`Run.difficulty` 0..4 HARMLESS/LENIENT/STANDARD/VIOLENT/BRUTAL: enemy damage/speed/hp + healing multipliers, chosen before run), 20 local high scores (user://scores.cfg, top 10 per difficulty: round, kills, time, style, date) + daily seed run (`Run.start_new_run({"daily": true})` seeds RNG from date; all randomness through `Run.rng` where practical) , 27 practice room (`Run.start_practice()`: test map, no rounds, F-keys/practice panel to spawn any enemy/boss with chosen elite mods, toggle god/infinite ammo, reset). |
| MENUS | scripts/autoload/settings.gd, scripts/ui/menus.gd, main_menu.gd, settings_panel.gd, ui_theme.gd, scripts/ui/keybind_panel.gd (new), scenes/main_menu.tscn | 25 key rebinding UI (all actions in InputMap: move_*, jump, dash, slide, punch, grapple, switch_arm, fire, alt_fire, weapon_1..5, restart, pause; saved in settings.cfg, applied after Game sets defaults; conflict handling; reset), crosshair options (keys below), 26 graphics settings (shadows on/off+quality, SSAO, glow, fog, render scale (viewport scaling_3d_scale), FPS cap, vsync, fullscreen; apply to every WorldEnvironment/DirectionalLight in the current scene on scene change), main menu: difficulty picker before Play, "DAILY RUN" button, "HIGH SCORES" screen (reads META's API `Run.load_scores(difficulty) -> Array[Dictionary]`), "PRACTICE" button (`Run.start_practice()`) |
| AUDIO | audio/**, tools/gen_*.py, scripts/autoload/sfx.gd, scripts/autoload/music.gd | every sound name below (WAV) + `audio/music/boss.ogg` (intense boss track ~2 min, loopable) + announcer voice lines. |
| INTEGRATOR | enemy_base.gd, elites.gd, registry.gd, rig.gd, tuning.gd, events.gd (frozen), project.godot, tests runner, docs | |

## Settings keys (MENUS writes, others read via `Settings.get_value(key, default)`)
crosshair_style (0 cross, 1 dot, 2 circle, 3 cross+dot), crosshair_color (html string), crosshair_size (0.5–2.0),
crosshair_gap (0–20 px), damage_numbers (bool, default true), show_speedometer (bool, default true),
health_bars (bool, default true), screen_shake (0–1.5, default 1.0 — player.gd multiplies trauma by it),
graphics: shadows (0 off, 1 low, 2 high), ssao (bool), glow (bool), fog (bool), render_scale (0.5–1.0), fps_cap (0 = off, 60, 120, 144, 240).

## Shared hooks already in place (baseline)
- `player.arms` (scripts/player/arms.gd: the punch/parry arm, moved out of weapons.gd). `weapons.view_bob / view_sway` for arm motion. Input actions `grapple` (E) and `switch_arm` (G) exist.
- Events (frozen; see events.gd bottom): player_damaged_from, player_fired, player_punched, style_rank_changed, boss_spawned, boss_defeated, shop_opened, shop_closed, arena_reshaped.
- `Sfx.play(name, vol, jitter, pitch)`; `Game.combo_pitch` (enemy hit sounds use it).
- EnemyBase: `is_boss`, `sandy`, `info["final"]` (actual damage after armor/shield) in enemy_hit, gore hook (`scripts/fx/gore.gd` static `on_enemy_death(e, info)` replaces gibs when that file exists).
- EnemyRegistry.BOSSES + `boss_for_round(n)`; RoundDirector spawns the boss at the front of every 5th round's queue and emits boss_spawned.
- MapBase.on_round_start(n) called by the director at each round start.
- Upgrades.all_defs() merges scripts/weapons/weapon_upgrades.gd DEFS (+ apply), `requires_weapon` key respected.

## Sound names (AUDIO provides; others use with `Sfx.has_sound()` fallback-safe calls)
grapple_fire, grapple_hit, grapple_pull, grapple_miss, knuckle_punch, knuckle_blast, arm_switch, boost_punch,
coin_punch, sharpshooter_fire, ricochet, sawblade_fire, sawblade_hit, nail_overheat, rail_drill, rail_electric,
cannonball_fire, napalm_spray, weapon_variant_swap, freshness_stale, announce_d, announce_c, announce_b, announce_a, announce_s,
damage_warning, offscreen_warning, boss_intro, boss_roar, boss_phase, boss_death, boss_laser, boss_slam,
arena_shift, shop_open, shop_buy, shop_deny, highscore, daily_start, practice_spawn, limb_tear, blood_splat, slowmo_in, slowmo_out
Music: boss (loop).
