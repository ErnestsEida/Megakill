# REDLINE — Alpha 0.4.0

> The project was called **Megakill** until 2026-12-02 and is now **REDLINE**. Older builds in `exports/` keep the old name.

Fast arena FPS built with **Godot 4.7.2** (GDScript). It's greybox only: the early alphas answer "do moving and killing feel good?"

## Play
- **`Play latest.bat`**: runs the newest exported build. Every version is kept in `exports/vX.Y.Z/` with its notes.
- **`Open in Godot.bat`**: opens the project in the bundled Godot editor (`tools/godot/`). Press **F5** in the editor to play.
- **`Run from source.bat`**: runs the game from source without opening the editor.

## LAN co-op (up to 4 players)
1. Everyone on the same network: main menu → **MULTIPLAYER**, set your name and colour.
2. One player picks **HOST** (choose difficulty) → **CREATE LOBBY**.
3. The others pick **JOIN**: the game appears in the LAN list automatically (or type the host's IP, shown in the lobby).
4. Clients press **READY**, the host presses **START**.
- Allow REDLINE through your firewall: UDP **24565** (game) and **24566** (LAN discovery).
- The host runs the world (enemies, rounds, bosses, shop stock); your own movement and shooting are local, so there's no input lag.
- Co-op rules: enemies scale with player count; at 0 HP you're **downed** — a teammate revives you by standing next to you for 3 s; the run ends when everyone is down. Everyone picks their own upgrade card; each player has their own Blood Market wallet; the portal starts a 10 s countdown when the first player enters, then everyone travels together. No friendly fire (rocket jumps still work).

## How a run works
Main menu → **Play** (pick a difficulty), **Daily Run** (same seed for everyone today) or **Practice** (Tab = spawn panel). You fight endless **rounds** of enemies on a map that reshapes between rounds.
- Every **5 rounds**: pick **1 of 3 upgrades** (30 upgrades). While a weapon is still locked, one card is always a weapon unlock (Nailgun, Railcannon, Rocket Launcher). A **boss** shows up every 5th round. Then a **portal** opens (with the **Blood Market** shop next to it, paid in style points) to the next map: **Foundry → Cathedral → Hell Pit**, looping harder.
- **13 enemy types** join over the first 10 rounds. **Elites** with random modifiers (Giant, Swift, Armored, Volatile, Splitting, ...) become more common every round; health and damage scale forever.
- Die → run-over screen. **R** = new run, **Esc** = main menu.

## Controls
| Key | Action |
|---|---|
| WASD / Space | Move / jump (wall-jump up to 3 times in the air) |
| Shift | Dash (stamina pips, brief invulnerability). Dash + Space on the ground = dash-jump |
| Ctrl / C | Slide on the ground (keeps your speed; dash + slide = fast slide) · slam in the air (needs some height to hurt; Space right after landing = slam-bounce) |
| 1–5 / wheel | Revolver · Shotgun · Nailgun · Railcannon · Rocket Launcher (locked ones need an upgrade). Press a weapon's key again = next variant |
| LMB / RMB | Fire / alt-fire (Piercer charge · Marksman coins · Shotgun core · Nail magnet · Rocket freeze) |
| F | Punch with the current arm. Feedbacker: parry orbs/bolts, counter glowing attacks, punch coins, punch right after a shotgun blast = projectile boost. Knuckleblaster: heavy blast that launches enemies |
| E / G | Grappling hook (pull light enemies in, pull yourself to heavy ones and walls) / switch arm |
| Esc | Pause (settings, restart, main menu) · F1 live tuning · F2 god · F3 spawn · F4 slow-mo |

## Mechanics
- **Hard damage** (grey bar) can't be healed for a while. **Blood heals**: stay close to what you hit.
- **Style** D → S: varied kills, ricochets, parries, airborne kills, speed. **Weapon freshness**: a weapon you keep using pays less (FRESH → DULL); switch it up. Getting hit drains it.
- **Explosions** hurt you too: rocket/core at your feet = rocket jump. **Brute shockwaves**: jump them. **Lava** (Hell Pit) burns and bounces you.

## Project layout
```
scenes/main_menu.tscn     entry scene (main menu)
scenes/main.tscn          game scene (map + player + round director, built from code)
scripts/autoload/         Events, Tuning (all numbers), Game, Sfx, Music, Settings, Run (run state)
scripts/player/           player.gd (movement motor), weapons.gd (weapon manager + punch/parry)
scripts/enemies/          enemy_base, rig (procedural animation), elites, registry + 13 enemy scripts
scripts/combat/           projectile.gd, coin.gd, core.gd, explosion.gd, shockwave.gd
scripts/maps/             map_base.gd + foundry, cathedral, hell_pit
scripts/run/              round_director, upgrades, upgrade_screen, portal, run_over
scripts/weapons/          one script per weapon + viewmodel helpers
scripts/ui/               hud, style_meter, menus (pause/F1), main_menu, settings_panel, ui_theme
scripts/tests/            autotest.gd (suite runner + core tests), test_*.gd suites, shots.gd (screenshots)
tools/run_tests.sh        runs all suites (Linux/CI)
tools/gen_sfx.py, gen_music.py   regenerate all sound effects / music in audio/
```

## Testing
`Run tests.bat` runs all 18 headless suites (movement, weapons, arms, enemies, bosses, maps, run/meta, menus, feel, audio): 657 checks.

## Editor setup
- `tools/godot/` holds the Godot 4.7.2 editor in **self-contained mode** (the `_sc_` file), so its settings stay in that folder. It's ignored by git.
- VS Code: install the recommended *godot-tools* extension. `.vscode/settings.json` already points it at the bundled editor.

## Export
Project → Export → "Windows Desktop". The first time, click **Manage Export Templates → Download and Install** (about 1.3 GB, one time).
