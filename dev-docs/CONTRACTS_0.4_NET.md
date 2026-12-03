# Megakill 0.4.0 — LAN co-op contracts

Goal: FLAWLESS LAN co-op for up to 4 players (host + 3 clients). PvP is out of scope.
Baseline: git commit "0.4.0 net scaffold" in /home/claude/megakill. Godot: /home/claude/godot/godot (4.7.2).
Work in your OWN COPY (`cp -r /home/claude/megakill /home/claude/work/<agent>`), edit ONLY files you own, copy ONLY those
back at the end. Needs elsewhere → "REQUESTS FOR INTEGRATOR" in your report. Read CONTRACTS_0.2.md / 0.3.md for the game APIs.
Single-player must keep working exactly as before: the full suite (`tools/run_tests.sh /home/claude/godot/godot`) must pass.

## Architecture (all agents)
- Godot high-level multiplayer: `ENetMultiplayerPeer`, game port UDP 24565, LAN discovery UDP broadcast 24566. Host is the
  server AND a player. Max 4 peers. Version handshake (`Net.PROTOCOL_VERSION`), name + colour per player.
- **Host-authoritative world**: RoundDirector, enemy AI/HP/death, bosses, enemy projectiles/shockwaves/explosions, map reshapes,
  run state (round, upgrade offers, portal, shop stock, difficulty, seed), blood-heal pickups (host decides, heals by RPC).
- **Each client owns its own Player** (movement/aim/firing are local = zero input latency). It streams its state ~30 Hz
  (unreliable_ordered) to everyone; other peers show it as a **remote Player** (same `Player` class in puppet mode:
  `player.is_remote == true`, no input, no camera, interpolated ~100 ms behind, shows AvatarModel instead of viewmodels).
  Enemy code keeps using the `Player` API on remote players: `take_damage/heal/add_impulse` on a remote player send an RPC to its
  owner; `hp`, `dead`, `velocity`, `camera.global_position` (eye stand-in), `is_airborne()` are replicated/approximated.
- **Enemies on clients are puppets**: same scripts, but `_ai()` is not run; transform/velocity/state/state_time/hp/windup come from
  host snapshots (~20 Hz) and are interpolated; rigs animate from that. Every replicated entity has a `net_id` (host-assigned int).
- **Damage routing**: a client's weapon hit applies instant local feedback (blood, hit sound, numbers) and sends
  `request_damage(net_id, info)` to the host with `info.premultiplied = true` (the client already applied its own upgrade
  multipliers — host must NOT apply its own player_damage_mult again). Host applies, replicates hp/death/kill credit (`info.peer`).
- **Targets**: enemies pick a target among `Game.players` (all Player nodes, local + remote, not downed) — nearest / sticky with
  random retarget; `Game.player` stays = the LOCAL player (HUD, camera, etc.).
- **Spawns**: anything the host's enemies create that others must see (projectiles, shockwaves, explosions, summons) goes through
  `Net` replicated-spawn helpers so every peer gets the same object with the same net_id; despawn/explode/reflect are replicated.
- **Co-op rules**: enemy budget & HP scale with player count; players are DOWNED (not dead) at 0 hp, a teammate revives by
  standing within 2.5 m for 3 s; run over when everyone is down; each player picks their own upgrade (game waits for all);
  per-player shop; portal: when one player enters, 10 s countdown, everyone is pulled through; style/score per player.
- **Offline = authority**: `Net.is_authority()` is true offline, so single-player code paths stay unchanged.

## Net autoload API (scripts/autoload/net.gd — stub at baseline, NET-CORE implements)
`is_online(), is_host(), is_authority(), local_id(), player_count()`, `players {peer_id: {name, color, ready, slot}}`,
`host(name) -> Error`, `join(ip, name) -> Error`, `leave()`, `start_discovery()/stop_discovery()` + `servers_found(list)`
(list items `{ip, name, players, max, version, in_game}`), `start_game(opts)` (host: all peers load the game with the same Run
options + seed), signals `peer_joined(id), peer_left(id), lobby_updated, session_started, session_ended(reason)`.
NET-CORE adds (document in net.gd): replicated spawn helpers, entity registry (`register(node) -> net_id`, `get_entity(id)`),
RPC helpers for damage/heal/impulse, snapshot system, ping per peer, host-migration NOT required (host leaving ends session
gracefully for clients → back to menu with message).

## Ownership — Phase 1 (parallel)
| Agent | Owns |
|---|---|
| NET-CORE | scripts/autoload/net.gd, scripts/net/** (except avatar_model.gd, discovery.gd), scripts/player/player.gd, scripts/enemies/enemy_base.gd, scripts/run/round_director.gd, scripts/autoload/run.gd, scripts/autoload/game.gd, scripts/main.gd, tools/net_test.sh (new), scripts/tests/test_net_*.gd |
| NET-LOBBY | scripts/ui/main_menu.gd, scripts/ui/lobby.gd (new), scripts/ui/ui_theme.gd, scripts/autoload/settings.gd (adds player_name, player_color keys), scripts/net/discovery.gd (UDP broadcast discovery: host advertises 1 Hz while in lobby/game, clients listen; Net.start_discovery delegates to it), scripts/tests/test_lobby.gd |
| AVATAR | scripts/net/avatar_model.gd, scripts/tests/test_avatar.gd |

### AvatarModel API (AVATAR implements, NET-CORE uses)
`class_name AvatarModel extends Node3D` — third-person armoured player model built with `Rig` (40+ parts: helmet with visor in the
player's colour, gauntlet arms, legs, the currently held weapon as a small model per weapon id + variant colour, Feedbacker/
Knuckleblaster arm, grapple launcher), origin at feet, 1.8 m tall, faces -Z.
- `setup(player_name: String, color: Color)` — colours + floating name tag (Label3D, billboard, hidden for the local player).
- `update_state(delta: float, s: Dictionary)` with keys: `velocity: Vector3, on_floor: bool, state: int (Player.State),
  pitch: float (deg, aim up/down), weapon_id: String, variant: int, fired: bool (pulse), punched: bool (pulse), arm: int,
  grapple_point: Variant (Vector3 or null — draws rope from the hand), downed: bool, dead: bool, hp_frac: float`.
  Animations: run/strafe/back-pedal blend, airborne, slide (low lean), dash streak, slam pose, wall-cling, fire recoil, punch,
  grapple pull, downed (kneeling, blinking red), revive beam receiving.
- `muzzle_position() -> Vector3`, `hand_position() -> Vector3` (for tracers/rope), `set_hit_flash()`.

## Phase 2 (after Phase 1 lands; separate briefs): NET-COMBAT (weapons/arms/projectiles/coins/explosions), NET-ENEMIES
(13 enemies + 3 bosses spawns/attacks), NET-RUN (upgrade sync, shop, portal, revive/downed, HUD teammates, deterministic reshapes).
Phase 3: NET-QA (multi-client soak, desync hunt).

## Multi-process tests (NET-CORE builds the harness; everyone uses it)
`tools/net_test.sh <scenario> [clients=1]` launches 1 headless host + N headless clients on localhost (different user dirs),
each running `res://scenes/main.tscn -- --autotest --suite=net_<scenario> --net-role=host|client --net-index=i`, collects their
logs, fails if any peer reports FAIL / SCRIPT ERROR or times out. Scenarios coordinate via RPCs/barriers inside the game.
