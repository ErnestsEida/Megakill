# REDLINE Alpha 0.4.0 (2026-12-03)

Godot 4.7.2. Downloads: `REDLINE_Windows.zip` (x86_64), `REDLINE_Linux.zip` (x86_64), `REDLINE_macOS.zip` (universal: Intel + Apple Silicon, ad-hoc signed and not notarized, so open it the first time with right-click → Open).

## LAN co-op (up to 4 players)
- Main menu → MULTIPLAYER: host or join. Games are found automatically on the LAN, or you can join by direct IP. The lobby shows names, colours, ready status and ping, and the host can kick players.
- The host runs the world: enemies, bosses, rounds, arena reshapes and shop stock. Your own movement and shooting stay local, so there's no input lag.
- Teammates appear as animated third-person soldiers in their colour.
- Everything is synced:
  - all weapons, arms, coins, rockets, grapple and parries
  - all 13 enemies and 3 bosses, with their projectiles and telegraphs
  - elite effects, blood healing and boss music
- Co-op rules:
  - Enemy numbers and health scale with the player count.
  - Players are downed at 0 HP and revived by a teammate standing close for 3 s. The run ends when everyone is down.
  - Each player picks their own upgrade card and has their own shop wallet.
  - When the first player enters the portal, a 10 s countdown starts, then everyone travels together.
  - No friendly fire; rocket jumps still work.
- Co-op HUD: a teammate panel, off-screen teammate arrows, downed markers, and a revive progress ring. A team run-over screen shows each player's stats, and co-op high scores are kept separately.
- Firewall: allow UDP 24565 (game) and 24566 (LAN discovery).

## Other
- The project is renamed **REDLINE** (it was Megakill).
- Builds for Windows, Linux and macOS.
