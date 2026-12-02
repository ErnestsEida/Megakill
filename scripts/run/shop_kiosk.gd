extends Node3D
## Shop terminal that appears next to the portal. Walk into it to open the shop (spend style points).
## Leave its area and come back to reopen.

const SHOP_UI := preload("res://scripts/run/shop_ui.gd")

var _armed := true
var _screen_mat: StandardMaterial3D
var _t := 0.0
var _ui: Node = null

func _ready() -> void:
	add_to_group("shop")
	Run.shop_visits += 1
	_build()
	var a := Area3D.new()
	a.collision_layer = 0
	a.collision_mask = Mk.LAYER_PLAYER
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 1.7
	sh.height = 3.0
	cs.shape = sh
	cs.position.y = 1.5
	a.add_child(cs)
	add_child(a)
	a.body_entered.connect(func(b): if b is Player: _enter())
	a.body_exited.connect(func(b): if b is Player: _armed = true)
	scale = Vector3.ONE * 0.01
	create_tween().tween_property(self, "scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _build() -> void:
	var dark := Mk.mat(Color(0.12, 0.1, 0.1))
	var trim := Mk.mat(Color(0.9, 0.7, 0.2), 1.5)
	add_child(Mk.box(Vector3(1.2, 0.2, 1.0), dark, Vector3(0, 0.1, 0)))           # base
	add_child(Mk.box(Vector3(0.9, 1.5, 0.7), dark, Vector3(0, 0.95, 0)))          # body
	add_child(Mk.box(Vector3(0.95, 0.06, 0.75), trim, Vector3(0, 1.72, 0)))       # trim
	add_child(Mk.box(Vector3(1.0, 0.7, 0.12), dark, Vector3(0, 2.1, -0.1)))       # screen housing
	_screen_mat = StandardMaterial3D.new()
	_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_screen_mat.albedo_color = Color(1.0, 0.75, 0.2)
	_screen_mat.emission_enabled = true
	_screen_mat.emission = Color(1.0, 0.7, 0.15)
	_screen_mat.emission_energy_multiplier = 2.0
	var screen := Mk.box(Vector3(0.85, 0.55, 0.02), _screen_mat, Vector3(0, 2.1, -0.17))
	add_child(screen)
	for side in [-1, 1]:
		add_child(Mk.box(Vector3(0.08, 2.4, 0.08), trim, Vector3(side * 0.6, 1.2, 0.35)))
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.75, 0.3)
	l.light_energy = 2.5
	l.omni_range = 7.0
	l.position = Vector3(0, 2.2, -0.6)
	add_child(l)
	var tag := Label3D.new()
	tag.text = "BLOOD MARKET\nWALK IN"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0011
	tag.font_size = 26
	tag.outline_size = 8
	tag.modulate = Color(1.0, 0.8, 0.3)
	tag.position = Vector3(0, 3.0, 0)
	add_child(tag)

func _process(delta: float) -> void:
	_t += delta
	_screen_mat.emission_energy_multiplier = 1.6 + sin(_t * 4.0) * 0.5
	# face the player
	var p: Node3D = Game.player
	if p != null and is_instance_valid(p):
		var d := p.global_position - global_position
		if Vector2(d.x, d.z).length() > 0.5:
			rotation.y = lerp_angle(rotation.y, atan2(-d.x, -d.z), 1.0 - exp(-4.0 * delta))

func _enter() -> void:
	if not _armed or (_ui != null and is_instance_valid(_ui)):
		return
	_armed = false
	open_ui()

func open_ui() -> Node:
	_ui = SHOP_UI.new()
	get_tree().current_scene.add_child(_ui)
	return _ui
