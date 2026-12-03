class_name WeaponNet
extends Node
## Co-op replication for the LOCAL player's weapon/arm actions (0.4.0).
## The shooter simulates everything that does damage (hits on enemy puppets are routed to the host by
## EnemyBase/Net). Everyone else only needs to SEE it:
##   WeaponNet.tracer/flash/burst(...)   cosmetic effects: drawn locally + on every other peer
##   WeaponNet.mirror(node, script_path, props)
##        a projectile the local player owns (rocket, core, coin, nail, magnet, sawblade, cannonball) gets a
##        visual-only "ghost" on every other peer; the ghost follows the owner's position (20 Hz) and
##        disappears when the real one does. Ghosts never collide, damage, or appear in gameplay groups.
## Offline every call is just the local effect (no overhead).

const SELF := "res://scripts/weapons/weapon_net.gd"
const SEND_RATE := 0.05

static var _counter := 0
static var _ticker: WeaponNet = null

var mirrored := {}   # key -> Node3D (local real projectiles)
var ghosts := {}     # key -> {node, pos, vel, t}
var _send_t := 0.0

static func online() -> bool:
	return Net.is_online()

# ---------------------------------------------------------------- cosmetic fx
static func tracer(from: Vector3, to: Vector3, color: Color, width := 0.04, life := 0.08) -> void:
	_fx_tracer(from, to, color, width, life)
	if online():
		Net.broadcast_static(SELF, "_fx_tracer", [from, to, color, width, life])

static func flash(pos: Vector3, color: Color, energy := 4.0, rng := 6.0, life := 0.08) -> void:
	_fx_flash(pos, color, energy, rng, life)
	if online():
		Net.broadcast_static(SELF, "_fx_flash", [pos, color, energy, rng, life])

static func burst(pos: Vector3, color: Color, amount := 16, speed := 6.0, size := 0.08, life := 0.5,
		normal := Vector3.UP, spread := 60.0, gravity := -20.0) -> void:
	_fx_burst(pos, color, amount, speed, size, life, normal, spread, gravity)
	if online():
		Net.broadcast_static(SELF, "_fx_burst", [pos, color, amount, speed, size, life, normal, spread, gravity])

## Sound at a world position, heard by everybody.
static func sound(sound_name: String, pos: Vector3, volume_db := 0.0) -> void:
	if online():
		Net.broadcast_static(SELF, "_fx_sound", [sound_name, pos, volume_db])

static func _scene() -> Node:
	var t := Engine.get_main_loop() as SceneTree
	return t.current_scene if t else null

static func _fx_tracer(from: Vector3, to: Vector3, color: Color, width: float, life: float) -> void:
	var sc := _scene()
	if sc:
		Mk.tracer(sc, from, to, color, width, life)

static func _fx_flash(pos: Vector3, color: Color, energy: float, rng: float, life: float) -> void:
	var sc := _scene()
	if sc:
		Mk.flash_light(sc, pos, color, energy, rng, life)

static func _fx_burst(pos: Vector3, color: Color, amount: int, speed: float, size: float, life: float,
		normal: Vector3, spread: float, gravity: float) -> void:
	var sc := _scene()
	if sc:
		Mk.burst(sc, pos, color, amount, speed, size, life, normal, spread, gravity)

static func _fx_sound(sound_name: String, pos: Vector3, volume_db: float) -> void:
	Sfx.play_at(sound_name, pos, volume_db)

# ---------------------------------------------------------------- projectile ghosts
static func ticker() -> WeaponNet:
	var sc := _scene()
	if sc == null:
		return null
	if _ticker == null or not is_instance_valid(_ticker) or not _ticker.is_inside_tree() or _ticker.get_parent() != sc:
		_ticker = WeaponNet.new()
		_ticker.name = "WeaponNet"
		sc.add_child(_ticker)
	return _ticker

## Call right after adding the local player's projectile to the scene.
static func mirror(node: Node3D, script_path: String, props := {}) -> void:
	if not online() or node == null:
		return
	var tk := ticker()
	if tk == null:
		return
	_counter += 1
	var key := "%d:%d" % [Net.local_id(), _counter]
	tk.mirrored[key] = node
	node.set_meta("net_ghost_key", key)
	var vel = node.get("velocity")
	Net.broadcast_static(SELF, "_ghost_spawn", [key, script_path, props, node.global_position,
		vel if vel is Vector3 else Vector3.ZERO])
	node.tree_exiting.connect(func():
		if tk and is_instance_valid(tk):
			tk.mirrored.erase(key)
		if online():
			Net.broadcast_static(SELF, "_ghost_end", [key, node.global_position]))

static func is_ghost(node: Node) -> bool:
	return node != null and bool(node.get_meta("net_ghost", false))

static func _ghost_spawn(key: String, script_path: String, props: Dictionary, pos: Vector3, vel: Vector3) -> void:
	var tk := ticker()
	if tk == null or not ResourceLoader.exists(script_path) or tk.ghosts.has(key):
		return
	var n: Node3D = load(script_path).new()
	for k in props:
		n.set(k, props[k])
	if "velocity" in n:
		n.set("velocity", vel)
	n.set_meta("net_ghost", true)
	n.position = pos
	tk.get_parent().add_child(n)
	n.set_physics_process(false)     # no collisions / damage / homing on the ghost
	tk.ghosts[key] = {"node": n, "pos": pos, "vel": vel, "t": 0.0}
	tk._strip_groups.call_deferred(n)

func _strip_groups(n: Node) -> void:
	if is_instance_valid(n):
		for g in n.get_groups():
			if not str(g).begins_with("_"):
				n.remove_from_group(g)
		n.add_to_group("net_ghost")

static func _ghost_end(key: String, pos: Vector3) -> void:
	var tk := ticker()
	if tk == null:
		return
	var g: Dictionary = tk.ghosts.get(key, {})
	tk.ghosts.erase(key)
	if g.has("node") and is_instance_valid(g["node"]):
		(g["node"] as Node3D).global_position = pos
		g["node"].queue_free()

static func _ghost_states(states: Dictionary) -> void:
	var tk := ticker()
	if tk == null:
		return
	for key in states:
		if tk.ghosts.has(key):
			var s: Array = states[key]
			tk.ghosts[key]["pos"] = s[0]
			tk.ghosts[key]["vel"] = s[1]
			tk.ghosts[key]["t"] = 0.0

func _physics_process(delta: float) -> void:
	# owner: stream positions of mirrored projectiles
	_send_t -= delta
	if _send_t <= 0.0 and not mirrored.is_empty() and online():
		_send_t = SEND_RATE
		var st := {}
		for key in mirrored.keys():
			var n: Node3D = mirrored[key]
			if not is_instance_valid(n):
				mirrored.erase(key)
				continue
			var v = n.get("velocity")
			st[key] = [n.global_position, v if v is Vector3 else Vector3.ZERO]
		if not st.is_empty():
			Net.broadcast_static(SELF, "_ghost_states", [st])
	# viewers: move ghosts toward the latest known position (+ short extrapolation)
	for key in ghosts.keys():
		var g: Dictionary = ghosts[key]
		var n: Node3D = g["node"]
		if not is_instance_valid(n):
			ghosts.erase(key)
			continue
		g["t"] += delta
		if g["t"] > 6.0:          # owner vanished without an end message
			n.queue_free()
			ghosts.erase(key)
			continue
		var target: Vector3 = g["pos"] + g["vel"] * minf(g["t"], 0.15)
		n.global_position = n.global_position.lerp(target, 1.0 - exp(-20.0 * delta))
