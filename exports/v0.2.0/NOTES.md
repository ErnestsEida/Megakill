# Megakill Alpha 0.2.0 (2026-11-29)

Godot 4.7.2, Windows x86_64. Run `Megakill_Alpha_0.2.0.exe`.

## New
- **13 enemy types**, all with animated models: walk cycles, wind-up poses, attacks and flinching when hit. Each has its own sounds (spawn, wind-up, attack, hurt, death, footsteps, idle).
  - Husk, Spitter, Drone, Brute (rebuilt)
  - **Swarmer**: buzzing packs of three that dive-bite.
  - **Leaper**: crouches, then pounces; parry it in the air.
  - **Gunner**: soldier with a laser sight and a 4-shot burst you can parry.
  - **Bloater**: inflates next to you and explodes. Shoot it early to blow up the enemies around it.
  - **Shieldbearer**: blocks shots from the front. Hit it from behind, in the head or with explosives; parry its bash.
  - **Sentry**: turret with a slow sweeping laser; shoot its glowing core.
  - **Phantom**: teleports and fires homing orbs you can parry.
  - **Mortar**: lobs shells and marks where they'll land with a red circle.
  - **Summoner**: raises Husks and shields its allies; kill it first.
- **Elite enemies**: random modifiers that grow with the round number and keep scaling forever.
  - Modifiers: Giant, Tiny, Swift, Armored, Vampiric, Volatile, Regenerating, Shielded, Berserk, Splitting, Frenzied, Burning.
  - Elites glow and show their modifiers above their heads.
  - Every 10 rounds adds an "empowered +N" tier. Enemy health and damage grow every round with no cap.
- **Momentum**:
  - Dash + slide gives a 28 m/s slide.
  - Slides keep the speed you entered them with.
  - Slide-jumps keep your speed plus 10%, so faster means longer jumps.
  - Landing while holding slide continues the slide.
  - Dash still overrides your direction.
- **Ground slam nerf**: it needs at least 4 m of fall to hurt anything, and power grows with fall height. Damage has a 1.2 s cooldown.
- **Rounds**: the upgrade screen and the portal to the next map both come every 5 rounds.
- **Weapons 3–5**: while any weapon is locked, every upgrade screen offers one weapon-unlock card. Pressing a locked slot's key explains how to unlock it.

## Tests
11 automated suites, 353 checks, all passing.
