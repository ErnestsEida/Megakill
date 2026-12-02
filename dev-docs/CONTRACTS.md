# Megakill 0.1.0 — parallel work contracts

Baseline = git commit in /home/claude/megakill ("scaffold 0.1.0"). Godot binary: /home/claude/godot/godot (4.7.2).
Each agent works in its OWN COPY: `cp -r /home/claude/megakill /home/claude/work/<agent>` and only edits the files it OWNS.
When done, copy ONLY your owned files back into /home/claude/megakill (rsync the owned paths). Never edit another agent's files;
if you need a change there, write it in your final report under "REQUESTS FOR INTEGRATOR".

## Game design (target 0.1.0)
Roguelite round-survival. Main menu → Play → Run starts on map 0.
- Rounds: enemies spawn per round (budget grows each round). Round clear → short breather (3 s) → next round.
- Every 5 rounds (5, 10, 15, ...): **upgrade screen** (pause, pick 1 of 3 cards; Vampire Survivors / Risk of Rain style).
- Every 10 rounds: after the upgrade pick, a **portal** opens at map.get_portal_position(); entering it loads the next map
  (Run.map_index + 1, wraps around with harder scaling). Round counter is global (map 2 starts at round 11).
- Death → run-over screen (round reached, kills, time, best style) → [R] new run / [Esc] main menu.
- Weapons: revolver + shotgun unlocked at start; nailgun, railcannon, rocket launcher are unlocked via upgrade cards.

## Ownership
| Agent | Owns (create/edit freely) |
|---|---|
| WEAPONS | scripts/player/weapons.gd, scripts/weapons/** (new), scripts/combat/coin.gd, core.gd, projectile.gd (player-side only, keep enemy API), explosion.gd |
| MAPS | scripts/maps/** (map_base.gd + foundry.gd + new maps) |
| AUDIO | audio/**, tools/gen_sfx.py, tools/gen_music.py (new), scripts/autoload/sfx.gd, scripts/autoload/music.gd |
| RUN | scripts/autoload/run.gd, scripts/run/** (new: round_director, upgrades, portal, upgrade_screen, run_over), scripts/main.gd, scripts/ui/hud.gd, scripts/ui/style_meter.gd, scripts/autoload/game.gd, scripts/autoload/events.gd (add signals only) |
| MENUS | scripts/autoload/settings.gd, scripts/ui/menus.gd (pause + F1 tuning), scripts/ui/main_menu.gd (new), scenes/main_menu.tscn (new), project.godot `run/main_scene` line ONLY |
| INTEGRATOR (me) | everything else: scripts/enemies/**, scripts/player/player.gd, tuning.gd, scripts/tests/**, scripts/arena/level.gd (to be deleted), export |

## Interfaces (already exist as stubs / code at baseline)
- **Game**: `Game.player`, `Game.map` (current MapBase), `Game.hitstop(s)`, `Game.god_mode`, `Game.autotest`.
- **Tuning** (frozen file; read/write existing fields only): run multipliers `player_damage_mult, fire_rate_mult,
  enemy_hp_mult, enemy_speed_mult, lifesteal, enemy_damage_mult` + all weapon/movement fields. `Tuning.reset()` restores defaults.
  Need a new tunable? Put it as a var in your own file (e.g. `scripts/weapons/weapon_stats.gd`) and mention it in your report.
- **MapBase** (scripts/maps/map_base.gd): `map_name, music_track, get_player_spawn(), get_spawn_points(), get_air_spawn_points(),
  get_portal_position(), get_bounds(), make_environment()`; builds its own WorldEnvironment + sun.
- **Run** autoload: `start_new_run(), quit_to_menu(), round, map_index, active, upgrades_taken, MAPS`.
- **Music** autoload: `play(track, fade:=1.0), stop(fade:=1.0), current_track`. Tracks: menu, combat_1, combat_2, combat_3, upgrade, game_over.
  Audio buses "Music" and "SFX" exist after autoloads are ready (Music._ready creates them).
- **Sfx** autoload: `play(name, volume_db:=0, pitch_jitter:=0.08)`, `play_at(name, pos, volume_db:=0, pitch_jitter:=0.1)`.
  If `audio/<name>_1.wav, _2.wav…` exist, a random variant is chosen. All SFX go to bus "SFX".
- **Settings** autoload: `get_value(key)`, `set_value(key, v)`, `apply()`, `save()`. Keys: mouse_sens, fov, master_volume, music_volume, sfx_volume (0..1), fullscreen, vsync.
- **Weapons** (player.weapons): `WEAPON_IDS` (slot order), `unlock(id)`, `is_unlocked(id)`, `hud_state()` →
  `{label, color, bars:[{value 0..1, color, segments}], slots:[{id,key,unlocked,active}]}`. HUD draws only from hud_state().
  Weapon ids: revolver, shotgun, nailgun, railcannon, rocket.
- **Enemies**: `EnemyBase.take_damage({amount, point, dir, head, source, stagger, airborne})`, `knockback(v)`, `head_position()`,
  `body_height, body_radius, hit_radius, dead`, group "enemy". Player sources multiply by Tuning.player_damage_mult centrally.
  Enemy scripts: scripts/enemies/husk.gd, spitter.gd, drone.gd, brute.gd (spawn with `Script.new()`, set position, add to current_scene).

## Sound names (AUDIO must provide all; others may only use these)
Existing: shoot, charge_shot, charge_ready, punch, parry, hit, headshot, enemy_die, jump, dash, slam, hurt, enemy_shoot, windup,
door, wave, spawn, land, heal, clear, shotgun, coin_toss, coin_hit, explosion, core_throw, brute_slam, swap, drone_shoot, brute_swing
New: shotgun_pump, revolver_spin, nailgun_fire, nail_hit, nailgun_alt, rail_charge, rail_fire, rocket_fire, rocket_alt,
footstep, low_health, ui_hover, ui_click, ui_confirm, ui_back, upgrade_appear, upgrade_pick, round_start, round_clear,
portal_open, portal_enter, run_over, enemy_alert, brute_roar, drone_hum

## Testing
Headless: `cd <copy> && /home/claude/godot/godot --headless -- --autotest` (existing suite, uses old level until integration).
Screenshots: `xvfb-run -a -s "-screen 0 1600x900x24" /home/claude/godot/godot --resolution 1600x900 -- --shots` → ~/.local/share/godot/app_userdata/Megakill/shot_*.png.
Write your own focused test as `scripts/tests/test_<agent>.gd` (a Node with `var main` and an async `run()` that prints PASS/FAIL lines
and returns the failure count) — the integrator will wire it into the suite. Make sure your code parses with no SCRIPT ERRORs.
