class_name Rig
extends Node3D
## Procedural animation rig: a hierarchy of named pivot nodes (parts) with meshes attached.
## Every frame:  rig.begin()  ->  rig.walk()/idle()/pose()/... (offsets accumulate)  ->  rig.apply(delta)
## apply() smooths current rotations toward the accumulated targets and adds flinch / bob.
## rig.auto_locomotion(delta, speed, ref_speed) does begin + walk + idle + apply in one call.
##
## Standard biped part names (Rig.build_biped):
##   pelvis > spine > chest > neck > head ;  chest > shoulder_l/r > elbow_l/r > hand_l/r
##   pelvis > hip_l/r > knee_l/r > foot_l/r
## Rotations are in degrees, local to each pivot: X = pitch (positive swings a limb FORWARD for legs/arms
## because limbs hang down -Y), Y = yaw, Z = roll.

signal step(side: int)

var parts := {}          # name -> Node3D pivot
var _rest_rot := {}      # name -> Vector3 (deg)
var _rest_pos := {}      # name -> Vector3
var _target := {}        # name -> Vector3 (deg offset, accumulated this frame)
var _target_pos := {}    # name -> Vector3 (position offset, accumulated this frame)
var _cur := {}           # name -> Vector3 (deg offset, smoothed)
var _cur_pos := {}       # name -> Vector3
var smooth := 16.0
var windup := 0.0        # 0..1 set by EnemyBase (for wind-up poses)
var walk_phase := 0.0
var _flinch := Vector3.ZERO
var _last_step_sign := 1.0
var _t := 0.0

# ------------------------------------------------------------------ building
## Creates a pivot `name` under `parent_name` ("" = rig root) at local `pos`.
func part(name: String, parent_name: String, pos: Vector3, rest_deg := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = name
	n.position = pos
	n.rotation_degrees = rest_deg
	var parent: Node3D = self if parent_name == "" else parts[parent_name]
	parent.add_child(n)
	parts[name] = n
	_rest_rot[name] = rest_deg
	_rest_pos[name] = pos
	_cur[name] = Vector3.ZERO
	_cur_pos[name] = Vector3.ZERO
	return n

## Attaches a mesh (or any Node3D) to a part.
func attach(part_name: String, node: Node3D) -> Node3D:
	parts[part_name].add_child(node)
	if node is GeometryInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return node

## Change a part's rest transform after building (apply() overwrites node transforms every frame).
func set_rest(name: String, pos: Vector3, rot_deg := Vector3.ZERO) -> void:
	_rest_pos[name] = pos
	_rest_rot[name] = rot_deg

func has(name: String) -> bool:
	return parts.has(name)

# ------------------------------------------------------------------ per-frame API
func begin() -> void:
	for k in parts:
		_target[k] = Vector3.ZERO
		_target_pos[k] = Vector3.ZERO

## Adds a rotation offset (degrees) to a part for this frame.
func pose(name: String, deg: Vector3) -> void:
	if parts.has(name):
		_target[name] += deg

## Adds a position offset to a part for this frame.
func offset(name: String, v: Vector3) -> void:
	if parts.has(name):
		_target_pos[name] += v

## Mirrored pose for _l/_r pairs: roll/yaw flipped on the right side.
func pose_pair(base: String, deg: Vector3) -> void:
	pose(base + "_l", deg)
	pose(base + "_r", Vector3(deg.x, -deg.y, -deg.z))

func apply(delta: float) -> void:
	_t += delta
	var k := 1.0 - exp(-smooth * delta)
	_flinch = _flinch.lerp(Vector3.ZERO, 1.0 - exp(-8.0 * delta))
	for name in parts:
		_cur[name] = (_cur[name] as Vector3).lerp(_target[name], k)
		_cur_pos[name] = (_cur_pos[name] as Vector3).lerp(_target_pos[name], k)
		var extra := Vector3.ZERO
		if name == "spine":
			extra = _flinch
		elif name == "head":
			extra = _flinch * 0.6
		parts[name].rotation_degrees = _rest_rot[name] + _cur[name] + extra
		parts[name].position = _rest_pos[name] + _cur_pos[name]

# ------------------------------------------------------------------ animation building blocks
## Biped walk cycle. `amount` 0..1 (usually speed / reference speed). Emits `step` on foot plants.
func walk(delta: float, speed: float, ref_speed: float, stride := 1.0) -> void:
	var amount := clampf(speed / maxf(ref_speed, 0.1), 0.0, 1.3)
	walk_phase += delta * (2.0 + speed * 0.9) * stride
	var s := sin(walk_phase)
	var c := cos(walk_phase)
	var legs := 38.0 * amount
	pose("hip_l", Vector3(s * legs, 0, 0))
	pose("hip_r", Vector3(-s * legs, 0, 0))
	pose("knee_l", Vector3(-maxf(0.0, -c) * 55.0 * amount, 0, 0))
	pose("knee_r", Vector3(-maxf(0.0, c) * 55.0 * amount, 0, 0))
	pose("foot_l", Vector3(maxf(0.0, s) * 15.0 * amount, 0, 0))
	pose("foot_r", Vector3(maxf(0.0, -s) * 15.0 * amount, 0, 0))
	pose("shoulder_l", Vector3(-s * 30.0 * amount, 0, 0))
	pose("shoulder_r", Vector3(s * 30.0 * amount, 0, 0))
	pose("elbow_l", Vector3(20.0 * amount, 0, 0))
	pose("elbow_r", Vector3(20.0 * amount, 0, 0))
	pose("spine", Vector3(-8.0 * amount, s * 6.0 * amount, 0))
	offset("pelvis", Vector3(0, absf(c) * 0.06 * amount, 0))
	if amount > 0.2 and signf(s) != _last_step_sign:
		_last_step_sign = signf(s)
		step.emit(0 if s > 0.0 else 1)

## Subtle breathing / sway when standing.
func idle(intensity := 1.0) -> void:
	var b := sin(_t * 2.2) * intensity
	pose("chest", Vector3(b * 2.5, 0, 0))
	pose("head", Vector3(-b * 2.0, sin(_t * 0.7) * 6.0 * intensity, 0))
	pose_pair("shoulder", Vector3(0, 0, -3.0 - b * 1.5))

## Wind-up lean (uses `windup` 0..1): rear back + raise arms.
func windup_pose(arm_raise := 110.0, lean := 15.0) -> void:
	pose("spine", Vector3(lean * windup, 0, 0))
	pose_pair("shoulder", Vector3(arm_raise * windup, 0, 0))

## Strike pose (call during attack frames): lunge forward, arms out.
func strike_pose(t: float) -> void:
	var a := clampf(t, 0.0, 1.0)
	pose("spine", Vector3(-30.0 * a, 0, 0))
	pose_pair("shoulder", Vector3(80.0 * a, 0, 0))
	pose_pair("elbow", Vector3(-10.0 * a, 0, 0))

## Hit reaction: kicks the spine/head away from `dir` (world direction of the shot).
func flinch(dir: Vector3, amount: float) -> void:
	var local := global_basis.inverse() * dir
	_flinch += Vector3(local.z * 25.0, 0, local.x * 20.0) * clampf(amount + 0.3, 0.3, 1.2)

## Default locomotion: walk when moving, idle otherwise.
func auto_locomotion(delta: float, speed: float, ref_speed: float) -> void:
	begin()
	walk(delta, speed, ref_speed)
	idle(1.0 - clampf(speed / maxf(ref_speed, 0.1), 0.0, 1.0))
	windup_pose()
	apply(delta)

# ------------------------------------------------------------------ biped builder
## Builds a standard humanoid. cfg keys (all optional):
##   height (1.8), shoulder_w (0.42), hip_w (0.18), torso (Vector3 w,h,d of chest), limb (0.16 thickness),
##   head_r (0.25), body (Material), head (Material), accent (Material), hunch (deg forward lean of chest)
static func build_biped(rig: Rig, cfg: Dictionary) -> void:
	var H: float = cfg.get("height", 1.8)
	var sw: float = cfg.get("shoulder_w", 0.42)
	var hw: float = cfg.get("hip_w", 0.18)
	var limb: float = cfg.get("limb", 0.16)
	var head_r: float = cfg.get("head_r", 0.25)
	var torso: Vector3 = cfg.get("torso", Vector3(0.62, 0.55, 0.36))
	var body: Material = cfg.get("body", Mk.mat(Color(0.5, 0.15, 0.12)))
	var head: Material = cfg.get("head", Mk.mat(Color(0.8, 0.75, 0.6)))
	var accent: Material = cfg.get("accent", Mk.mat(Color(0.2, 0.2, 0.22)))
	var hunch: float = cfg.get("hunch", 0.0)
	var leg := H * 0.46
	var thigh := leg * 0.5
	var shin := leg * 0.5
	var spine_len := H * 0.12
	var arm := H * 0.36

	rig.part("pelvis", "", Vector3(0, leg, 0))
	rig.attach("pelvis", Mk.box(Vector3(torso.x * 0.8, 0.18, torso.z * 0.9), accent))
	rig.part("spine", "pelvis", Vector3(0, 0.08, 0), Vector3(-hunch * 0.5, 0, 0))
	rig.attach("spine", Mk.box(Vector3(torso.x * 0.7, spine_len, torso.z * 0.8), body, Vector3(0, spine_len * 0.5, 0)))
	rig.part("chest", "spine", Vector3(0, spine_len, 0), Vector3(-hunch * 0.5, 0, 0))
	rig.attach("chest", Mk.box(torso, body, Vector3(0, torso.y * 0.5, 0)))
	rig.part("neck", "chest", Vector3(0, torso.y, 0))
	rig.attach("neck", Mk.box(Vector3(limb * 0.8, 0.12, limb * 0.8), accent, Vector3(0, 0.06, 0)))
	rig.part("head", "neck", Vector3(0, 0.1, 0), Vector3(hunch * 0.8, 0, 0))
	rig.attach("head", Mk.sphere(head_r, head, Vector3(0, head_r, 0)))
	for side in [-1, 1]:
		var sfx := "_l" if side < 0 else "_r"
		rig.part("shoulder" + sfx, "chest", Vector3(side * (sw + limb * 0.3), torso.y * 0.88, 0))
		rig.attach("shoulder" + sfx, Mk.box(Vector3(limb * 1.4, limb * 1.2, limb * 1.4), accent))
		rig.attach("shoulder" + sfx, Mk.box(Vector3(limb, arm * 0.5, limb), body, Vector3(0, -arm * 0.25, 0)))
		rig.part("elbow" + sfx, "shoulder" + sfx, Vector3(0, -arm * 0.5, 0))
		rig.attach("elbow" + sfx, Mk.box(Vector3(limb * 0.9, arm * 0.45, limb * 0.9), body, Vector3(0, -arm * 0.225, 0)))
		rig.part("hand" + sfx, "elbow" + sfx, Vector3(0, -arm * 0.47, 0))
		rig.attach("hand" + sfx, Mk.box(Vector3(limb * 1.2, limb * 1.2, limb * 1.0), accent, Vector3(0, -limb * 0.5, 0)))
		rig.part("hip" + sfx, "pelvis", Vector3(side * hw, 0, 0))
		rig.attach("hip" + sfx, Mk.box(Vector3(limb * 1.15, thigh, limb * 1.15), body, Vector3(0, -thigh * 0.5, 0)))
		rig.part("knee" + sfx, "hip" + sfx, Vector3(0, -thigh, 0))
		rig.attach("knee" + sfx, Mk.box(Vector3(limb, shin, limb), body, Vector3(0, -shin * 0.5, 0)))
		rig.part("foot" + sfx, "knee" + sfx, Vector3(0, -shin, 0))
		rig.attach("foot" + sfx, Mk.box(Vector3(limb * 1.1, 0.08, limb * 2.0), accent, Vector3(0, 0.04, -limb * 0.4)))
