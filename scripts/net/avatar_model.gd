class_name AvatarModel
extends Node3D
## Third-person model of a (remote) player for LAN co-op. Origin at the feet, ~1.8 m tall, faces -Z.
## Purely visual: the owner (remote Player in puppet mode) sets the node transform and calls
## update_state() every frame with the replicated player state.
##
## API (dev-docs/CONTRACTS_0.4_NET.md):
##   setup(player_name, color)               colours + floating name tag
##   show_name_tag(on)                       hide it for the local player
##   update_state(delta, s: Dictionary)      keys: velocity: Vector3, on_floor: bool, state: int (Player.State),
##                                           pitch: float (deg), weapon_id: String, variant: int, fired: bool (pulse),
##                                           punched: bool (pulse), arm: int (0 Feedbacker, 1 Knuckleblaster),
##                                           grapple_point: Vector3 or null, downed: bool, dead: bool, hp_frac: float,
##                                           reviving: bool (optional: a teammate is reviving this player)
##   muzzle_position() -> Vector3            world position of the held weapon's muzzle
##   hand_position() -> Vector3              world position of the left (grapple / punch) hand
##   set_hit_flash()                         brief white flash (took damage)

const STATE_NORMAL := 0
const STATE_DASH := 1
const STATE_SLIDE := 2
const STATE_SLAM := 3
const WEAPON_IDS := ["revolver", "shotgun", "nailgun", "railcannon", "rocket"]
const VARIANT_TINTS := [Color(0.3, 0.85, 1.0), Color(1.0, 0.78, 0.2), Color(1.0, 0.3, 0.5)]
const RUN_REF_SPEED := 15.0

var player_color := Color(0.9, 0.2, 0.15)
var player_name := "PLAYER"

var rig: Rig
var _weapon_root: Node3D
var _weapons := {}            # id -> Node3D model
var _muzzles := {}            # id -> Node3D muzzle marker
var _flashes := {}            # id -> muzzle flash node
var _tint_mats := {}          # id -> StandardMaterial3D (variant accent)
var _feedbacker: Node3D
var _knuckle: Node3D
var _rope: MeshInstance3D
var _rope_mat: StandardMaterial3D
var _hook: MeshInstance3D
var _trail: Node3D
var _trail_mats: Array[StandardMaterial3D] = []
var _down_ring: MeshInstance3D
var _down_ring_mat: StandardMaterial3D
var _revive_beam: MeshInstance3D
var _tag: Label3D
var _rim: OmniLight3D
var _muzzle_light: OmniLight3D

var _armor_mat: StandardMaterial3D
var _accent_mat: StandardMaterial3D
var _visor_mat: StandardMaterial3D
var _under_mat: StandardMaterial3D
var _flash_mats: Array[StandardMaterial3D] = []

var _weapon_id := ""
var _variant := -1
var _arm := -1
var _fire_t := 1.0            # 0 -> 1 after a shot
var _punch_t := 1.0
var _hit_t := 1.0
var _phase := 0.0
var _t := 0.0
var _down_blend := 0.0
var _dead_blend := 0.0
var _air_blend := 0.0
var _slide_blend := 0.0
var _dash_blend := 0.0
var _slam_blend := 0.0
var _move_fwd := 0.0
var _move_side := 0.0
var _speed := 0.0

func _init() -> void:
	_build()

# ------------------------------------------------------------------ public API
func setup(p_name: String, color: Color) -> void:
	player_name = p_name
	player_color = color
	_apply_colors()
	if _tag:
		_tag.text = p_name
		_tag.modulate = color.lightened(0.35)

func show_name_tag(on: bool) -> void:
	if _tag:
		_tag.visible = on

func muzzle_position() -> Vector3:
	var m: Node3D = _muzzles.get(_weapon_id, null)
	if m and is_inside_tree():
		return m.global_position
	return global_position + global_basis * Vector3(0.3, 1.4, -0.6) if is_inside_tree() else Vector3(0.3, 1.4, -0.6)

func hand_position() -> Vector3:
	if is_inside_tree() and rig.has("hand_l"):
		return rig.parts["hand_l"].global_position
	return global_position + Vector3(-0.3, 1.2, -0.3)

func set_hit_flash() -> void:
	_hit_t = 0.0

# ------------------------------------------------------------------ building
func _build() -> void:
	_armor_mat = VM.metal(Color(0.32, 0.33, 0.37), 0.75, 0.38).duplicate()
	_under_mat = VM.matte(Color(0.12, 0.12, 0.14), 0.8).duplicate()
	_accent_mat = VM.glow(player_color, 0.6)
	_accent_mat.metallic = 0.5
	_visor_mat = VM.glow(player_color, 3.0)
	for m in [_armor_mat, _under_mat]:
		m.emission_enabled = true
		m.emission = Color.WHITE
		m.emission_energy_multiplier = 0.0
		_flash_mats.append(m)
	var dk := VM.dark()
	var steel := VM.steel()

	rig = Rig.new()
	rig.name = "Rig"
	rig.smooth = 14.0
	add_child(rig)
	var H := 1.8
	var leg := H * 0.47
	var thigh := leg * 0.5
	var shin := leg * 0.5
	var arm_len := H * 0.34

	# pelvis / waist
	rig.part("pelvis", "", Vector3(0, leg, 0))
	VM.box(rig.parts["pelvis"], Vector3(0.36, 0.16, 0.22), _under_mat)
	VM.box(rig.parts["pelvis"], Vector3(0.38, 0.05, 0.24), _accent_mat, Vector3(0, 0.07, 0))            # belt stripe
	VM.box(rig.parts["pelvis"], Vector3(0.12, 0.1, 0.06), _armor_mat, Vector3(0, -0.02, -0.12))         # buckle plate
	# spine + chest
	rig.part("spine", "pelvis", Vector3(0, 0.08, 0))
	VM.box(rig.parts["spine"], Vector3(0.3, 0.2, 0.2), _under_mat, Vector3(0, 0.1, 0))
	rig.part("chest", "spine", Vector3(0, 0.2, 0))
	var chest: Node3D = rig.parts["chest"]
	VM.box(chest, Vector3(0.46, 0.34, 0.26), _armor_mat, Vector3(0, 0.17, 0))                          # chest plate
	VM.box(chest, Vector3(0.3, 0.2, 0.05), _armor_mat, Vector3(0, 0.2, -0.14), Vector3(-8, 0, 0))       # sternum plate
	VM.box(chest, Vector3(0.04, 0.16, 0.02), _accent_mat, Vector3(-0.1, 0.2, -0.17))                   # chest light L
	VM.box(chest, Vector3(0.04, 0.16, 0.02), _accent_mat, Vector3(0.1, 0.2, -0.17))                    # chest light R
	VM.box(chest, Vector3(0.36, 0.3, 0.14), dk, Vector3(0, 0.16, 0.18))                               # backpack
	VM.cyly(chest, 0.035, 0.32, steel, Vector3(-0.1, 0.2, 0.27))                                       # thruster L
	VM.cyly(chest, 0.035, 0.32, steel, Vector3(0.1, 0.2, 0.27))                                        # thruster R
	VM.box(chest, Vector3(0.2, 0.04, 0.02), _accent_mat, Vector3(0, 0.3, 0.255))                       # back stripe
	# neck + head
	rig.part("neck", "chest", Vector3(0, 0.34, 0))
	VM.cyly(rig.parts["neck"], 0.06, 0.1, _under_mat, Vector3(0, 0.05, 0))
	rig.part("head", "neck", Vector3(0, 0.08, 0))
	var head: Node3D = rig.parts["head"]
	VM.box(head, Vector3(0.24, 0.26, 0.27), _armor_mat, Vector3(0, 0.13, 0))                           # helmet
	VM.box(head, Vector3(0.2, 0.07, 0.04), _visor_mat, Vector3(0, 0.15, -0.14))                        # visor
	VM.box(head, Vector3(0.26, 0.04, 0.29), _accent_mat, Vector3(0, 0.27, 0))                          # crest band
	VM.prism(head, Vector3(0.05, 0.1, 0.2), _armor_mat, Vector3(0, 0.31, 0.02), Vector3(90, 0, 0))      # crest fin
	VM.box(head, Vector3(0.05, 0.1, 0.1), dk, Vector3(-0.135, 0.12, 0.0))                              # ear L
	VM.box(head, Vector3(0.05, 0.1, 0.1), dk, Vector3(0.135, 0.12, 0.0))                               # ear R
	VM.box(head, Vector3(0.18, 0.06, 0.06), dk, Vector3(0, 0.03, -0.12))                               # jaw guard

	for side in [-1, 1]:
		var sfx := "_l" if side < 0 else "_r"
		# arms
		rig.part("shoulder" + sfx, "chest", Vector3(side * 0.29, 0.3, 0))
		var sh: Node3D = rig.parts["shoulder" + sfx]
		VM.box(sh, Vector3(0.18, 0.14, 0.2), _armor_mat, Vector3(side * 0.02, 0.02, 0))                 # pauldron
		VM.box(sh, Vector3(0.19, 0.03, 0.21), _accent_mat, Vector3(side * 0.02, 0.1, 0))               # pauldron trim
		VM.box(sh, Vector3(0.1, arm_len * 0.5, 0.1), _under_mat, Vector3(0, -arm_len * 0.25, 0))       # upper arm
		rig.part("elbow" + sfx, "shoulder" + sfx, Vector3(0, -arm_len * 0.5, 0))
		var el: Node3D = rig.parts["elbow" + sfx]
		VM.box(el, Vector3(0.12, arm_len * 0.46, 0.12), _armor_mat, Vector3(0, -arm_len * 0.23, 0))    # vambrace
		rig.part("hand" + sfx, "elbow" + sfx, Vector3(0, -arm_len * 0.48, 0))
		# legs
		rig.part("hip" + sfx, "pelvis", Vector3(side * 0.11, -0.04, 0))
		var hp: Node3D = rig.parts["hip" + sfx]
		VM.box(hp, Vector3(0.15, thigh, 0.16), _under_mat, Vector3(0, -thigh * 0.5, 0))
		VM.box(hp, Vector3(0.16, thigh * 0.6, 0.06), _armor_mat, Vector3(0, -thigh * 0.4, -0.09))     # thigh plate
		rig.part("knee" + sfx, "hip" + sfx, Vector3(0, -thigh, 0))
		var kn: Node3D = rig.parts["knee" + sfx]
		VM.box(kn, Vector3(0.13, shin, 0.14), _armor_mat, Vector3(0, -shin * 0.5, 0))                 # greave
		VM.box(kn, Vector3(0.14, 0.09, 0.07), _accent_mat, Vector3(0, -0.02, -0.08))                  # knee pad light
		rig.part("foot" + sfx, "knee" + sfx, Vector3(0, -shin, 0))
		VM.box(rig.parts["foot" + sfx], Vector3(0.14, 0.08, 0.28), dk, Vector3(0, 0.04, -0.06))       # boot
		VM.box(rig.parts["foot" + sfx], Vector3(0.15, 0.025, 0.12), _accent_mat, Vector3(0, 0.08, 0.04))

	# right hand: fist + weapon holder
	var hr: Node3D = rig.parts["hand_r"]
	VM.box(hr, Vector3(0.1, 0.1, 0.1), dk, Vector3(0, -0.04, 0))
	_weapon_root = Node3D.new()
	_weapon_root.name = "WeaponRoot"
	_weapon_root.position = Vector3(0, -0.06, -0.02)
	_weapon_root.rotation_degrees = Vector3(-90, 0, 0)    # gun points along the forearm direction
	hr.add_child(_weapon_root)
	_build_weapons()

	# left hand: Feedbacker (blue) / Knuckleblaster (red, bulky) + grapple launcher on the wrist
	var hl: Node3D = rig.parts["hand_l"]
	_feedbacker = Node3D.new()
	hl.add_child(_feedbacker)
	VM.box(_feedbacker, Vector3(0.12, 0.12, 0.12), VM.metal(Color(0.35, 0.36, 0.4)), Vector3(0, -0.05, 0))
	VM.box(_feedbacker, Vector3(0.11, 0.02, 0.04), VM.glow(Color(0.3, 0.7, 1.0), 2.5), Vector3(0, -0.1, -0.05))
	_knuckle = Node3D.new()
	hl.add_child(_knuckle)
	VM.box(_knuckle, Vector3(0.2, 0.2, 0.2), VM.paint(Color(0.75, 0.1, 0.08)), Vector3(0, -0.07, 0))
	VM.box(_knuckle, Vector3(0.16, 0.05, 0.05), VM.glow(Color(1.0, 0.75, 0.2), 2.5), Vector3(0, -0.17, -0.06))
	VM.cylz(_knuckle, 0.05, 0.18, VM.dark(), Vector3(0.09, 0.0, 0.05))
	var elb_l: Node3D = rig.parts["elbow_l"]
	VM.cylz(elb_l, 0.035, 0.16, steel, Vector3(-0.07, -arm_len * 0.3, -0.02))                         # grapple launcher
	VM.box(elb_l, Vector3(0.03, 0.03, 0.05), VM.glow(Color(0.4, 1.0, 0.6), 2.0), Vector3(-0.07, -arm_len * 0.3, -0.11))

	# grapple rope (top-level so it can span to any world point)
	_rope_mat = VM.glow(Color(0.85, 0.8, 0.7), 1.2)
	_rope = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.018
	rm.bottom_radius = 0.018
	rm.height = 1.0
	rm.radial_segments = 6
	_rope.mesh = rm
	_rope.material_override = _rope_mat
	_rope.top_level = true
	_rope.visible = false
	_rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rope)
	_hook = MeshInstance3D.new()
	var hm := SphereMesh.new()
	hm.radius = 0.07
	hm.height = 0.14
	_hook.mesh = hm
	_hook.material_override = VM.glow(Color(0.4, 1.0, 0.6), 2.5)
	_hook.top_level = true
	_hook.visible = false
	add_child(_hook)

	# dash streak: three fading ghost slabs behind the body
	_trail = Node3D.new()
	_trail.position = Vector3(0, 1.0, 0)
	add_child(_trail)
	for i in 3:
		var tm := StandardMaterial3D.new()
		tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		tm.albedo_color = Color(player_color.r, player_color.g, player_color.b, 0.0)
		tm.cull_mode = BaseMaterial3D.CULL_DISABLED
		_trail_mats.append(tm)
		var slab := VM.box(_trail, Vector3(0.5 - i * 0.08, 1.5 - i * 0.2, 0.06), tm, Vector3(0, 0, 0.45 + i * 0.45))
		slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail.visible = false

	# downed ring + revive beam
	_down_ring_mat = StandardMaterial3D.new()
	_down_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_down_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_down_ring_mat.albedo_color = Color(1.0, 0.1, 0.1, 0.6)
	_down_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_down_ring = MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 0.95
	tor.outer_radius = 1.05
	tor.rings = 32
	tor.ring_segments = 4
	_down_ring.mesh = tor
	_down_ring.material_override = _down_ring_mat
	_down_ring.scale = Vector3(1.2, 0.3, 1.2)
	_down_ring.position.y = 0.05
	_down_ring.visible = false
	_down_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_down_ring)
	_revive_beam = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.5
	bm.bottom_radius = 0.7
	bm.height = 3.0
	_revive_beam.mesh = bm
	var beam_mat := StandardMaterial3D.new()
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.albedo_color = Color(0.3, 1.0, 0.5, 0.18)
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_revive_beam.material_override = beam_mat
	_revive_beam.position.y = 1.5
	_revive_beam.visible = false
	_revive_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_revive_beam)

	# readability: soft rim light in the player's colour + muzzle light
	_rim = OmniLight3D.new()
	_rim.light_color = player_color
	_rim.light_energy = 0.7
	_rim.omni_range = 2.6
	_rim.position = Vector3(0, 1.5, 0.45)
	_rim.shadow_enabled = false
	add_child(_rim)
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.light_color = Color(1.0, 0.8, 0.4)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 4.0
	_muzzle_light.top_level = true
	add_child(_muzzle_light)

	# name tag
	_tag = Label3D.new()
	_tag.text = player_name
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.fixed_size = true
	_tag.pixel_size = 0.0011
	_tag.font_size = 24
	_tag.outline_size = 10
	_tag.position = Vector3(0, 2.25, 0)
	add_child(_tag)

	_set_shadows(rig)
	_set_weapon("revolver", 0)
	_set_arm(0)
	_apply_colors()

func _set_shadows(n: Node) -> void:
	for c in n.get_children():
		if c is GeometryInstance3D:
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_set_shadows(c)

func _apply_colors() -> void:
	_accent_mat.albedo_color = player_color
	_accent_mat.emission = player_color
	_visor_mat.albedo_color = player_color.lightened(0.3)
	_visor_mat.emission = player_color.lightened(0.3)
	if _rim:
		_rim.light_color = player_color
	for tm in _trail_mats:
		tm.albedo_color = Color(player_color.r, player_color.g, player_color.b, tm.albedo_color.a)

# ------------------------------------------------------------------ weapon models (held, ~0.6x real size)
func _new_weapon(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = id
	_weapon_root.add_child(root)
	_weapons[id] = root
	var tint := VM.glow(VARIANT_TINTS[0], 2.0)
	_tint_mats[id] = tint
	return root

func _add_muzzle(id: String, root: Node3D, z: float, y := 0.02, color := Color(1.0, 0.8, 0.4)) -> void:
	var m := Node3D.new()
	m.position = Vector3(0, y, z)
	root.add_child(m)
	_muzzles[id] = m
	_flashes[id] = VM.muzzle_flash(root, Vector3(0, y, z), color, 0.12)

func _build_weapons() -> void:
	var gm := VM.gunmetal()
	var dk := VM.dark()
	var st := VM.steel()
	# revolver
	var r := _new_weapon("revolver")
	VM.cylz(r, 0.022, 0.22, st, Vector3(0, 0.03, -0.12))
	VM.cylz(r, 0.045, 0.08, gm, Vector3(0, 0.02, 0.0))
	VM.box(r, Vector3(0.04, 0.11, 0.06), VM.wood(), Vector3(0, -0.05, 0.06), Vector3(15, 0, 0))
	VM.box(r, Vector3(0.012, 0.02, 0.03), _tint_mats["revolver"], Vector3(0, 0.06, -0.2))
	_add_muzzle("revolver", r, -0.24, 0.03)
	# shotgun
	var s := _new_weapon("shotgun")
	VM.cylz(s, 0.026, 0.46, st, Vector3(-0.02, 0.03, -0.18))
	VM.cylz(s, 0.026, 0.46, st, Vector3(0.02, 0.03, -0.18))
	VM.box(s, Vector3(0.07, 0.06, 0.14), VM.wood(), Vector3(0, -0.01, -0.14))
	VM.box(s, Vector3(0.07, 0.08, 0.12), gm, Vector3(0, 0.02, 0.04))
	VM.box(s, Vector3(0.05, 0.1, 0.16), VM.wood(), Vector3(0, -0.03, 0.16), Vector3(-12, 0, 0))
	VM.box(s, Vector3(0.03, 0.02, 0.06), _tint_mats["shotgun"], Vector3(0, 0.065, 0.04))
	_add_muzzle("shotgun", s, -0.42, 0.03)
	# nailgun
	var n := _new_weapon("nailgun")
	VM.box(n, Vector3(0.09, 0.1, 0.22), gm, Vector3(0, 0.02, -0.02))
	for i in 3:
		var a := i * TAU / 3.0
		VM.cylz(n, 0.014, 0.24, st, Vector3(cos(a) * 0.028, 0.03 + sin(a) * 0.028, -0.2))
	VM.cyly(n, 0.04, 0.12, dk, Vector3(0, -0.08, 0.02))                  # drum
	VM.box(n, Vector3(0.02, 0.06, 0.12), _tint_mats["nailgun"], Vector3(0.05, 0.03, -0.02))
	_add_muzzle("nailgun", n, -0.33, 0.03, Color(0.6, 0.9, 1.0))
	# railcannon
	var rc := _new_weapon("railcannon")
	VM.box(rc, Vector3(0.08, 0.09, 0.5), gm, Vector3(0, 0.02, -0.15))
	for i in 3:
		VM.ringz(rc, 0.045, 0.06, _tint_mats["railcannon"], Vector3(0, 0.02, -0.08 - i * 0.12))
	VM.box(rc, Vector3(0.05, 0.11, 0.12), dk, Vector3(0, -0.05, 0.08))
	_add_muzzle("railcannon", rc, -0.42, 0.02, Color(0.4, 1.0, 0.8))
	# rocket launcher
	var rl := _new_weapon("rocket")
	VM.cylz(rl, 0.065, 0.55, VM.paint(Color(0.3, 0.32, 0.28)), Vector3(0, 0.05, -0.1))
	VM.ringz(rl, 0.06, 0.075, dk, Vector3(0, 0.05, -0.37))
	VM.ringz(rl, 0.06, 0.075, dk, Vector3(0, 0.05, 0.17))
	VM.box(rl, Vector3(0.05, 0.1, 0.08), dk, Vector3(0, -0.04, -0.02))
	VM.box(rl, Vector3(0.03, 0.03, 0.12), _tint_mats["rocket"], Vector3(0, 0.13, -0.05))
	_add_muzzle("rocket", rl, -0.4, 0.05, Color(1.0, 0.6, 0.25))

func _set_weapon(id: String, variant: int) -> void:
	if not _weapons.has(id):
		id = "revolver"
	if id != _weapon_id:
		for k in _weapons:
			_weapons[k].visible = k == id
		_weapon_id = id
	if variant != _variant:
		_variant = variant
		var c: Color = VARIANT_TINTS[clampi(variant, 0, VARIANT_TINTS.size() - 1)]
		for k in _tint_mats:
			_tint_mats[k].albedo_color = c
			_tint_mats[k].emission = c

func _set_arm(arm: int) -> void:
	if arm == _arm:
		return
	_arm = arm
	_feedbacker.visible = arm != 1
	_knuckle.visible = arm == 1

# ------------------------------------------------------------------ animation
func update_state(delta: float, s: Dictionary) -> void:
	delta = minf(delta, 0.1)
	_t += delta
	var vel: Vector3 = s.get("velocity", Vector3.ZERO)
	var on_floor: bool = s.get("on_floor", true)
	var st: int = s.get("state", STATE_NORMAL)
	var pitch: float = clampf(s.get("pitch", 0.0), -80.0, 80.0)
	var downed: bool = s.get("downed", false)
	var dead: bool = s.get("dead", false)
	_set_weapon(str(s.get("weapon_id", "revolver")), int(s.get("variant", 0)))
	_set_arm(int(s.get("arm", 0)))
	if s.get("fired", false):
		_fire_t = 0.0
		var fl: Node3D = _flashes.get(_weapon_id, null)
		if fl:
			fl.visible = true
			fl.rotation_degrees.z = randf() * 360.0
		_muzzle_light.global_position = muzzle_position() if is_inside_tree() else Vector3.ZERO
		_muzzle_light.light_energy = 3.0
	if s.get("punched", false):
		_punch_t = 0.0

	# local-space movement (model faces -Z)
	var local_v: Vector3 = (global_basis.inverse() * vel) if is_inside_tree() else vel
	var hv := Vector2(local_v.x, local_v.z)
	_speed = hv.length()
	var k := 1.0 - exp(-10.0 * delta)
	_move_fwd = lerpf(_move_fwd, -local_v.z / RUN_REF_SPEED, k)
	_move_side = lerpf(_move_side, local_v.x / RUN_REF_SPEED, k)
	_air_blend = lerpf(_air_blend, 0.0 if on_floor or st == STATE_SLIDE else 1.0, k)
	_slide_blend = lerpf(_slide_blend, 1.0 if st == STATE_SLIDE else 0.0, 1.0 - exp(-16.0 * delta))
	_dash_blend = lerpf(_dash_blend, 1.0 if st == STATE_DASH else 0.0, 1.0 - exp(-20.0 * delta))
	_slam_blend = lerpf(_slam_blend, 1.0 if st == STATE_SLAM else 0.0, 1.0 - exp(-18.0 * delta))
	_down_blend = lerpf(_down_blend, 1.0 if downed and not dead else 0.0, 1.0 - exp(-6.0 * delta))
	_dead_blend = lerpf(_dead_blend, 1.0 if dead else 0.0, 1.0 - exp(-5.0 * delta))
	_fire_t = minf(1.0, _fire_t + delta / 0.18)
	_punch_t = minf(1.0, _punch_t + delta / (0.45 if _arm == 1 else 0.25))
	_hit_t = minf(1.0, _hit_t + delta / 0.15)

	rig.begin()
	var ground := (1.0 - _air_blend) * (1.0 - _slide_blend) * (1.0 - _down_blend) * (1.0 - _dead_blend)

	# --- locomotion: run / strafe / backpedal
	var amt := clampf(Vector2(_move_fwd, _move_side).length(), 0.0, 1.3) * ground
	if amt > 0.02:
		_phase += delta * (3.0 + _speed * 0.75)
	var sn := sin(_phase)
	var cs := cos(_phase)
	var dir_fwd := clampf(_move_fwd / maxf(amt, 0.01), -1.0, 1.0) if amt > 0.02 else 1.0
	var dir_side := clampf(_move_side / maxf(amt, 0.01), -1.0, 1.0) if amt > 0.02 else 0.0
	var swing := 40.0 * amt
	rig.pose("hip_l", Vector3(sn * swing * dir_fwd, 0, -sn * 14.0 * amt * dir_side))
	rig.pose("hip_r", Vector3(-sn * swing * dir_fwd, 0, sn * 14.0 * amt * dir_side))
	rig.pose("knee_l", Vector3(-maxf(0.0, -cs) * 60.0 * amt, 0, 0))
	rig.pose("knee_r", Vector3(-maxf(0.0, cs) * 60.0 * amt, 0, 0))
	rig.pose("foot_l", Vector3(maxf(0.0, sn) * 18.0 * amt, 0, 0))
	rig.pose("foot_r", Vector3(maxf(0.0, -sn) * 18.0 * amt, 0, 0))
	rig.pose("spine", Vector3(-10.0 * amt * maxf(dir_fwd, 0.0), sn * 5.0 * amt, -dir_side * 6.0 * amt))
	rig.offset("pelvis", Vector3(0, absf(cs) * 0.05 * amt, 0))
	rig.pose("shoulder_l", Vector3(-sn * 30.0 * amt, 0, 0))
	# idle breathing
	var idle := (1.0 - clampf(amt, 0.0, 1.0)) * ground
	rig.pose("chest", Vector3(sin(_t * 2.2) * 2.0 * idle, 0, 0))

	# --- airborne: legs tucked, arms out a bit
	if _air_blend > 0.01:
		var a := _air_blend
		rig.pose("hip_l", Vector3(35.0 * a, 0, -6.0 * a))
		rig.pose("hip_r", Vector3(15.0 * a, 0, 6.0 * a))
		rig.pose("knee_l", Vector3(-60.0 * a, 0, 0))
		rig.pose("knee_r", Vector3(-30.0 * a, 0, 0))
		rig.pose("shoulder_l", Vector3(20.0 * a, 0, -25.0 * a))

	# --- slide: low, leaning back, lead leg forward
	if _slide_blend > 0.01:
		var sl := _slide_blend
		rig.offset("pelvis", Vector3(0, -0.5 * sl, 0))
		rig.pose("spine", Vector3(28.0 * sl, 0, 0))
		rig.pose("hip_r", Vector3(80.0 * sl, 0, 0))
		rig.pose("knee_r", Vector3(-5.0 * sl, 0, 0))
		rig.pose("hip_l", Vector3(50.0 * sl, 0, -10.0 * sl))
		rig.pose("knee_l", Vector3(-90.0 * sl, 0, 0))
		rig.pose("shoulder_l", Vector3(-30.0 * sl, 0, -40.0 * sl))

	# --- dash: lunge forward, arms swept back, ghost trail
	if _dash_blend > 0.01:
		var d := _dash_blend
		rig.pose("spine", Vector3(-25.0 * d, 0, 0))
		rig.pose("shoulder_l", Vector3(-50.0 * d, 0, -15.0 * d))
		rig.pose("hip_l", Vector3(-20.0 * d, 0, 0))
		rig.pose("hip_r", Vector3(25.0 * d, 0, 0))
	_trail.visible = _dash_blend > 0.05
	for i in _trail_mats.size():
		_trail_mats[i].albedo_color.a = _dash_blend * (0.35 - i * 0.1)

	# --- slam: cannonball pose
	if _slam_blend > 0.01:
		var sm := _slam_blend
		rig.pose("spine", Vector3(-20.0 * sm, 0, 0))
		rig.pose_pair("hip", Vector3(55.0 * sm, 0, 0))
		rig.pose_pair("knee", Vector3(-95.0 * sm, 0, 0))
		rig.pose("shoulder_l", Vector3(140.0 * sm, 0, -20.0 * sm))

	# --- aiming: right arm holds the gun along the aim line, chest + head follow pitch
	var aim_w := (1.0 - _down_blend * 0.7) * (1.0 - _dead_blend)
	var recoil := (1.0 - _fire_t) * _recoil_amount()
	rig.pose("shoulder_r", Vector3((88.0 + pitch * 0.85 - recoil * 25.0) * aim_w, 16.0 * aim_w, 0))
	rig.pose("elbow_r", Vector3(recoil * 20.0 * aim_w, 0, 0))
	rig.pose("chest", Vector3(-pitch * 0.25 * aim_w + recoil * 6.0, 0, 0))
	rig.pose("head", Vector3(-pitch * 0.45 * aim_w, 0, 0))
	if _fire_t >= 1.0:
		for k2 in _flashes:
			_flashes[k2].visible = false
	_muzzle_light.light_energy = maxf(0.0, _muzzle_light.light_energy - delta * 30.0)

	# --- punch (left arm); Knuckleblaster is a slower, bigger haymaker
	if _punch_t < 1.0:
		var p := sin(_punch_t * PI)
		var reach := 95.0 if _arm != 1 else 110.0
		rig.pose("shoulder_l", Vector3((reach + pitch * 0.6) * p, 0, 10.0 * p))
		rig.pose("elbow_l", Vector3(-10.0 * p, 0, 0))
		rig.pose("chest", Vector3(0, 18.0 * p, 0))

	# --- grapple: left arm points at the hook, rope from hand to point
	var gp = s.get("grapple_point", null)
	if gp is Vector3 and is_inside_tree() and not dead:
		var hand := hand_position()
		var target: Vector3 = gp
		var to_t := target - hand
		var lt: Vector3 = global_basis.inverse() * to_t.normalized()
		var arm_pitch := rad_to_deg(atan2(lt.y, Vector2(lt.x, lt.z).length()))
		var arm_yaw := rad_to_deg(atan2(-lt.x, -lt.z))
		rig.pose("shoulder_l", Vector3(90.0 + arm_pitch, arm_yaw * 0.5, -arm_yaw * 0.4))
		rig.pose("elbow_l", Vector3(-5.0, 0, 0))
		var length := to_t.length()
		if length > 0.05:
			_rope.visible = true
			_hook.visible = true
			var mid := hand + to_t * 0.5
			var up := to_t / length
			var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
			var x := up.cross(ref).normalized()
			var z := x.cross(up).normalized()
			_rope.global_transform = Transform3D(Basis(x, up * length, z), mid)
			_hook.global_position = target
		else:
			_rope.visible = false
			_hook.visible = false
	else:
		_rope.visible = false
		_hook.visible = false

	# --- downed: kneel on one knee, slumped, pulsing red
	if _down_blend > 0.01:
		var dn := _down_blend
		rig.offset("pelvis", Vector3(0, -0.5 * dn, 0))
		rig.pose("hip_l", Vector3(85.0 * dn, 0, 0))
		rig.pose("knee_l", Vector3(-85.0 * dn, 0, 0))
		rig.pose("hip_r", Vector3(-10.0 * dn, 0, 0))
		rig.pose("knee_r", Vector3(-110.0 * dn, 0, 0))
		rig.pose("spine", Vector3(-25.0 * dn, 0, 0))
		rig.pose("head", Vector3(-30.0 * dn, 0, 0))
		rig.pose("shoulder_l", Vector3(-10.0 * dn, 0, -10.0 * dn))
	var pulse := (0.5 + 0.5 * sin(_t * 7.0)) * _down_blend
	_down_ring.visible = _down_blend > 0.05
	_down_ring_mat.albedo_color.a = 0.25 + 0.45 * pulse
	_down_ring.scale = Vector3(1.2 + pulse * 0.15, 0.3, 1.2 + pulse * 0.15)
	_revive_beam.visible = _down_blend > 0.05 and s.get("reviving", false)

	# --- dead: topple backwards
	if _dead_blend > 0.01:
		var dd := _dead_blend
		rig.offset("pelvis", Vector3(0, -0.75 * dd, 0.2 * dd))
		rig.pose("pelvis", Vector3(85.0 * dd, 0, 0))
		rig.pose_pair("shoulder", Vector3(40.0 * dd, 0, -50.0 * dd))
		rig.pose("hip_l", Vector3(10.0 * dd, 0, 0))
		rig.pose("knee_l", Vector3(-20.0 * dd, 0, 0))

	rig.apply(delta)

	# --- colours: hit flash, downed red pulse, low-hp visor flicker
	var hp_frac: float = clampf(s.get("hp_frac", 1.0), 0.0, 1.0)
	var flash := 1.0 - _hit_t
	for m in _flash_mats:
		m.emission = Color(1.0, 0.2, 0.15) if pulse > 0.01 else Color.WHITE
		m.emission_energy_multiplier = maxf(flash * 2.0, pulse * 1.2)
	var vis_col := player_color.lightened(0.3)
	if hp_frac < 0.3 and not downed and not dead:
		vis_col = vis_col.lerp(Color(1.0, 0.15, 0.1), 0.5 + 0.5 * sin(_t * 10.0))
	if dead:
		vis_col = Color(0.15, 0.15, 0.15)
	_visor_mat.emission = vis_col
	_visor_mat.emission_energy_multiplier = 0.4 if dead else 3.0
	_rim.light_energy = 0.0 if dead else 0.7
	if _tag:
		_tag.modulate.a = 0.4 if dead else 1.0

func _recoil_amount() -> float:
	match _weapon_id:
		"shotgun": return 1.4
		"railcannon": return 1.8
		"rocket": return 1.3
		"nailgun": return 0.35
	return 0.9
