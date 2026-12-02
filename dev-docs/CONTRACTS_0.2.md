# Megakill 0.2.0 — enemy work contracts

Baseline: git commit "0.2.0 enemy framework" in /home/claude/megakill. Godot: /home/claude/godot/godot (4.7.2).
Work in your OWN COPY (`cp -r /home/claude/megakill /home/claude/work/<agent>`), edit ONLY files you own,
copy only your owned files back at the end. Requests for other files → final report "REQUESTS FOR INTEGRATOR".

## Framework (read these first; integrator-owned, do not edit)
- `scripts/enemies/enemy_base.gd` — subclass contract in its header. Key points:
  - `_init()`: set `enemy_id` (= registry id, used for sounds), `max_hp`, `body_height`, `head_radius`,
    `body_radius`, `hit_radius`, `move_speed` (used as walk-anim reference), colors, `flying`, `stagger_immune`.
  - `_build_visual(body_mat, head_mat)`: build under `visual` (auto-scaled by elite size). Use a `Rig`:
    `rig = Rig.new(); visual.add_child(rig); Rig.build_biped(rig, {...})` or custom `rig.part()/attach()`.
    Use `body_mat` / `head_mat` for the main surfaces so hit-flash + wind-up glow work.
  - `_ai(delta, to_player, dist) -> Vector3` velocity (walkers: horizontal; flyers: 3D). Base multiplies by speed mults.
  - `_animate(delta)`: drive the rig every frame (`rig.begin()`, `rig.walk()`, `rig.pose()`…, `rig.apply(delta)`).
    `rig.windup` is set from `_windup_glow` automatically. Connect `rig.step` to play `snd("step")`.
  - Damage OUT: melee → `hurt_player(amount)`; projectiles → `damage = dmg(amount)`; wind-ups/cooldowns → `atk(seconds)`.
  - Sounds: `snd("alert"|"windup"|"attack"|"hurt"|"death"|"step"|"idle")` plays `<enemy_id>_<kind>` if it exists.
  - `is_parryable()`, `parried(dir)`, `stagger_time()`, `knock_scale()`, `_should_face_player()`, `_on_death(info)`, `head_position()`.
  - States: `_set_state(name)`; names ending in "windup" keep the glow. `state == "stagger"` is handled by base.
- `scripts/enemies/rig.gd` — procedural animation rig (biped builder, walk/idle/windup/strike/flinch helpers).
- `scripts/enemies/elites.gd` — elite modifiers applied before spawn (size, hp, damage, speed, shield…). Your enemy
  must work at size 0.65–2.25 and with attack_speed_mult up to ~2.5 (always use atk()/dmg()).
- `scripts/enemies/registry.gd` — all 13 ids + paths + costs. Your script path must match it.
- Projectiles: `scripts/combat/projectile.gd` (Node3D; set velocity, damage, radius, color before add_child;
  group "enemy_projectile" = parryable by punch). Explosions: `Explosion.explode(pos, radius, enemy_dmg, player_dmg, knock, source, color)`
  (source = your enemy_id so it doesn't count as player damage). Shockwave: `scripts/combat/shockwave.gd`.
- Player API: `Game.player` (`global_position`, `camera.global_position`, `velocity`, `take_damage`, `add_impulse`, `is_airborne()`, `dead`).
- Map API: `Game.map.get_bounds()` (AABB) for flyers / teleporters.

## Ownership
| Agent | Owns |
|---|---|
| ENEMY-REWORK | scripts/enemies/husk.gd, spitter.gd, drone.gd, brute.gd, scripts/tests/test_enemies_old.gd |
| ENEMY-NEW-1 | scripts/enemies/leaper.gd, gunner.gd, bloater.gd, sentry.gd, scripts/tests/test_enemies_new1.gd |
| ENEMY-NEW-2 | scripts/enemies/phantom.gd, shieldbearer.gd, swarmer.gd, summoner.gd, mortar.gd, scripts/tests/test_enemies_new2.gd |
| ENEMY-AUDIO | audio/** (add new files only; don't delete existing), tools/gen_enemy_sfx.py (new) |

## Enemy roster (registry id → design)
| id | role | notes |
|---|---|---|
| husk | melee fodder | lunge bite, parryable windup |
| spitter | ranged fodder | parryable orb |
| drone | flyer | 3-bolt burst, explodes on death |
| brute | heavy | swing (counter), leap-slam shockwave |
| leaper | fast melee | crouch windup then pounce arc at player (parryable mid-air → knocked down), low hp |
| gunner | ranged soldier | strafes, telegraphed 4-shot burst of fast bolts (parryable), takes cover |
| bloater | kamikaze | slow waddle, inflates when near, explodes (big AoE, hurts enemies too); shoot it early = chain explosion |
| sentry | stationary turret | telescopes out of the ground, sweeping laser line telegraph → beam damage while sweeping; weak glowing core = head |
| phantom | teleporter | blinks around the player (map bounds), fires 2 slow homing orbs (parryable), semi-transparent |
| shieldbearer | tank | front shield blocks shots from the front (hits from front do 0 + spark), shield bash charge (parryable); weak from back/explosives/head |
| swarmer | tiny flyer | packs; erratic darting, dive-bite, 0.5 hp; registry spawns 1 per pick → you spawn 2 extra pack mates on _ready (mark them so they don't recurse) |
| summoner | support | keeps distance, channels: buffs nearby enemies (speed/shield) or raises 2 husks (max 6 alive summoned); priority target, glowing staff |
| mortar | artillery | lobs arcing shells at the player's predicted position, red ground decal telegraph ~1 s, explosion on landing |

## Sound names (ENEMY-AUDIO provides; enemies use via snd(kind))
For each id in the roster: `<id>_alert, <id>_windup, <id>_attack, <id>_hurt, <id>_death, <id>_step, <id>_idle`
(flyers/sentry: step may be a mechanical whirr). Extra: `shield_break, shield_block, laser_charge, laser_beam,
teleport, summon, mortar_whistle, mortar_impact, bloater_inflate, swarm_buzz, elite_spawn`.

## Quality bar
- Real moving models: articulated limbs/parts animated every frame (walk cycles, idle breathing, wind-up poses that
  read clearly as telegraphs, attack strikes, hit flinch). Distinct silhouettes and colours per type.
- Readable telegraphs: every damaging attack has a visible + audible wind-up (glow via _windup_glow, pose, sound).
- Fair: projectiles parryable where noted; no unavoidable instant damage.
- Tests: your test file is a Node with `var main` and async `run() -> int` (failure count). Run in your copy with
  `godot --headless res://scenes/main.tscn -- --autotest --suite=<file suffix> --map=res://scripts/tests/test_range_map.gd --no-rounds`
  (suite name = part after test_, e.g. `enemies_new1`). Test each enemy: spawns w/o errors, reaches/attacks the player
  (hp drops within N s), dies to enough damage, parry interactions where relevant, works as giant + tiny elite
  (`main.spawn_enemy(script, pos, ["giant"])`).
- Screenshots: `xvfb-run -a -s "-screen 0 1600x900x24" godot --resolution 1600x900 res://scenes/main.tscn -- --shots`
  (you may write your own shots script in your copy, e.g. pose enemies mid-walk / mid-windup), LOOK at them with Read, iterate.
