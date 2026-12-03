class_name EnemyNet
## LAN co-op helpers for enemy scripts (0.4.0). Offline every helper behaves exactly like the old local code.
##
## Rules of thumb for enemy scripts:
##  - Anything an enemy CREATES that other players must see goes through here:
##      projectile(props, path)   moving hazards (Net.spawn: every peer gets a copy with the same net_id)
##      explode(...)              one-shot explosions (run locally + broadcast)
##      shockwave(props)          ground rings
##      fx(script, method, args)  any other static one-shot effect (run locally + broadcast)
##    Moving hazards: every peer's copy resolves damage against ITS OWN local player only (Game.player), so
##    dodging feels local. Explosions: host only, hitting every player (see explode()).
##    and nobody is hit twice. Enemy-to-enemy damage only counts on the host (puppets ignore enemy sources).
##  - Melee / beams decided by the host: use hurt_any(e, amount) / players_alive() so every player can be hit,
##    not just the current target.
##  - Visual-only state that puppets can't derive from state/state_time: call host_sync(e, delta, fields) from
##    the enemy's _process (host side, throttled), implement net_extra(d) on the enemy to apply it on puppets.
##    host_sync also carries the host's current target ("tp"), applied to the puppet's `player`.

const PROJECTILE := "res://scripts/combat/projectile.gd"
const SHOCKWAVE := "res://scripts/combat/shockwave.gd"
const EXPLOSION := "res://scripts/combat/explosion.gd"
const SYNC_RATE := 0.1

## True where an enemy's attacks / spawns must be created (host or offline).
static func authority() -> bool:
	return Net.is_authority()

## Create a moving hazard. props are set before add_child (position, velocity, damage, ...).
## Host/offline: returns the node. Clients: returns null (they never create world hazards).
static func projectile(props: Dictionary, path := PROJECTILE) -> Node:
	if Net.is_online():
		return Net.spawn(path, props)
	var n: Node = load(path).new()
	for k in props:
		n.set(k, props[k])
	var tree := Engine.get_main_loop() as SceneTree
	tree.current_scene.add_child(n)
	return n

static func shockwave(props: Dictionary) -> Node:
	return projectile(props, SHOCKWAVE)

## Explosion. Explosion.explode itself is co-op aware (NET-COMBAT): enemy-source blasts run on the host only,
## hit every player (remote ones forward) and broadcast the visual; so this is just a pass-through that is
## safe to call anywhere.
static func explode(pos: Vector3, radius: float, enemy_dmg: float, player_dmg: float, knock: float,
		source := "explosion", color := Color(1.0, 0.55, 0.15)) -> void:
	Explosion.explode(pos, radius, enemy_dmg, player_dmg, knock, source, color)

## Deferred variant (use from inside damage / death callbacks).
static func explode_deferred(pos: Vector3, radius: float, enemy_dmg: float, player_dmg: float, knock: float,
		source := "explosion", color := Color(1.0, 0.55, 0.15)) -> void:
	(func(): explode(pos, radius, enemy_dmg, player_dmg, knock, source, color)).call_deferred()

## Static one-shot effect on every peer.
static func fx(script_path: String, method: String, args := []) -> void:
	Callable(load(script_path), method).callv(args)
	Net.broadcast_static(script_path, method, args)

## Every living player (local + remote puppets).
static func players_alive() -> Array:
	var out := []
	var list: Array = Game.players if not Game.players.is_empty() else ([Game.player] if Game.player else [])
	for p in list:
		if p != null and is_instance_valid(p) and not p.dead:
			out.append(p)
	return out

## Host-decided hit on a specific player (remote players forward to their owner). Elite damage + vampiric.
static func hurt(e: Node, p: Node, amount: float, source := "") -> void:
	if e.net_puppet or p == null or p.dead:
		return
	var before: float = p.hp
	p.take_damage(e.dmg(amount), e.global_position, source if source != "" else e.enemy_id)
	if e.vampiric and not p.is_remote and p.hp < before:
		e.heal_self((before - p.hp) * 0.02 * e.max_hp)
	elif e.vampiric and p.is_remote:
		e.heal_self(e.dmg(amount) * 0.02 * e.max_hp)

## Player node owned by `peer` (or the local player when unknown).
static func player_of_peer(peer: int) -> Node:
	for p in Game.players:
		if p != null and is_instance_valid(p) and int(p.owner_peer) == peer:
			return p
	return Game.player

static func peer_of(p: Node) -> int:
	return int(p.owner_peer) if p != null and is_instance_valid(p) and "owner_peer" in p else 1

## Host side: send visual-only fields (and the current target) to the puppets, throttled + only on change.
static func host_sync(e: Node, delta: float, fields := {}, force := false) -> void:
	if not Net.is_online() or not Net.is_host() or e.net_puppet or e.dead:
		return
	var t: float = float(e.get_meta("_ns_t", 0.0)) - delta
	if t > 0.0 and not force:
		e.set_meta("_ns_t", t)
		return
	e.set_meta("_ns_t", SYNC_RATE)
	fields["tp"] = peer_of(e.player)
	if not force and fields == e.get_meta("_ns_last", {}):
		return
	e.set_meta("_ns_last", fields.duplicate())
	Net.entity_call(e, "net_extra", [fields])

## Puppet side helper: apply the replicated target.
static func apply_target(e: Node, d: Dictionary) -> void:
	if d.has("tp"):
		var p := player_of_peer(int(d["tp"]))
		if p:
			e.player = p

## Host side: an instant event (reliable) to the puppets, e.g. "_net_fx_teleport".
static func event(e: Node, method: String, args := []) -> void:
	if Net.is_online() and Net.is_host() and not e.net_puppet:
		Net.entity_call(e, method, args)

# ---------------------------------------------------------------- sounds
## Sound kinds that enemies only play from host-side AI code; they are mirrored to the puppets.
## (alert/death/step already play on every peer because those code paths run on puppets too.)
const MIRRORED_KINDS := ["windup", "attack", "idle", "hurt"]

## Drop-in for EnemyBase.snd(): plays locally and mirrors AI sounds to the puppets.
static func snd(e: Node, kind: String, volume_db := 0.0, fallback := "") -> void:
	play_snd(e, kind, volume_db, fallback)
	if kind in MIRRORED_KINDS:
		event(e, "_net_snd", [kind, volume_db, fallback])

static func play_snd(e: Node, kind: String, volume_db := 0.0, fallback := "") -> void:
	var name := "%s_%s" % [e.enemy_id, kind]
	var pos: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.6
	if Sfx.has_sound(name):
		Sfx.play_at(name, pos, volume_db)
	elif fallback != "":
		Sfx.play_at(fallback, pos, volume_db)

## Positional sound on every peer (use only from host-side AI code).
static func sound_at(sound: String, pos: Vector3, volume_db := 0.0) -> void:
	_play_at(sound, pos, volume_db)
	if Net.is_online() and Net.is_host():
		Net.broadcast_static("res://scripts/enemies/enemy_net.gd", "_play_at", [sound, pos, volume_db])

static func _play_at(sound: String, pos: Vector3, volume_db: float) -> void:
	if Sfx.has_sound(sound):
		Sfx.play_at(sound, pos, volume_db)
