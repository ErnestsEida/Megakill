# Megakill Alpha 0.1.0 (2026-11-28)

Godot 4.7.2, Windows x86_64. Run `Megakill_Alpha_0.1.0.exe`.

## New
- **Main menu** with an animated 3D background, Settings (sensitivity, FOV, master/music/SFX volume, fullscreen, vsync; saved between sessions) and a Controls page.
- **Pause menu fixed**: it is now centred at any resolution. It has Resume / Restart Run / Settings / Quit to Menu / Quit.
- **Roguelite round mode**: endless rounds that scale up.
  - Every 5 rounds you pick 1 of 3 **upgrades** (30 total: common/rare/epic).
  - Every 10 rounds a **portal** takes you to the next map.
  - Death shows a run summary.
- **3 maps**: Foundry (expanded ~2.5x: furnace tower, catwalks, jump pads, side rooms), **Cathedral** (gothic nave, balconies, crypt pit), **Hell Pit** (floating islands over lava, jump pads).
- **Weapons**: all models rebuilt with moving parts (spinning cylinder, pump, recoil, sway, muzzle flashes, gauntlet). 3 new weapons are unlocked through upgrades:
  - **Nailgun**: rapid nails; the alt-fire throws magnets that pull nails into orbit.
  - **Railcannon**: piercing beam with a 4 s recharge.
  - **Rocket Launcher**: rocket jumps; hold the alt-fire to freeze your rockets in mid-air; shooting a rocket detonates it.
- **Music**: 6 metal/industrial tracks generated from code (menu, one combat track per map, upgrade, game over).
- **Sound**: rebuilt sound set with 77 files and random variants.

## Tests
6 automated suites, about 200 checks, all passing.
