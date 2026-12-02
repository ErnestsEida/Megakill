class_name WeaponBase
extends Node3D
## One weapon = model (this node) + firing logic. Owned and positioned by the manager (weapons.gd).

var id := ""
var display_name := ""
var mgr: Node3D           # scripts/player/weapons.gd
var player: Player
var rest := Vector3(0.27, -0.25, -0.55)   # viewmodel position relative to the camera
var muzzle: Node3D
var flash: Node3D
var flash_color := Color(1.0, 0.8, 0.4)
var _flash_t := 0.0

# --- variants (0.3.0). Press the weapon's slot key again to cycle unlocked variants.
var variant := 0
var variant_names: Array = ["STANDARD"]
var variant_colors: Array = [Color(1, 1, 1)]
var base_variants := 1        # variants [0, base_variants) are unlocked from the start

func setup(manager: Node3D) -> void:
	mgr = manager
	player = manager.player
	build()
	if flash == null and muzzle != null:
		flash = VM.muzzle_flash(muzzle, Vector3.ZERO, flash_color)

# ------------------------------------------------------------------ variants
## Variant i of this weapon is unlocked: base variants always; others via the weapon card
## "var_<id>_<i>" (Run.stacks, survives map changes) or the manager's practice override.
func variant_unlocked(i: int) -> bool:
	if i < 0 or i >= variant_names.size():
		return false
	if i < base_variants:
		return true
	if mgr != null and mgr.all_variants:
		return true
	return Run.stacks("var_%s_%d" % [id, i]) > 0

func unlocked_variant_count() -> int:
	var n := 0
	for i in variant_names.size():
		if variant_unlocked(i):
			n += 1
	return n

## Cycle to the next unlocked variant. Returns false (and hints) if there is nothing to cycle to.
func cycle_variant() -> bool:
	for k in range(1, variant_names.size() + 1):
		var i := (variant + k) % variant_names.size()
		if variant_unlocked(i):
			if i == variant:
				break
			set_variant(i)
			return true
	if variant_names.size() > 1:
		Events.hud_message.emit("%s: MORE VARIANTS UNLOCK FROM WEAPON CARDS" % display_name, 1.6)
	return false

func set_variant(i: int) -> void:
	if i == variant or i < 0 or i >= variant_names.size():
		return
	on_unequip()
	variant = i
	on_variant_changed()
	if Sfx.has_sound("weapon_variant_swap"):
		Sfx.play("weapon_variant_swap", -5.0, 0.05)
	else:
		Sfx.play("swap", -6.0)
	kick(0.03, -6.0, 6.0)

## Override: update viewmodel attachments / colours for the new variant.
func on_variant_changed() -> void:
	pass

func variant_name() -> String:
	return variant_names[variant]

func variant_color() -> Color:
	return variant_colors[variant]

## Report a shot to the manager (projectile boost / freshness / feel hooks).
func fired() -> void:
	if mgr != null:
		mgr.note_fire(id, variant, aim())

# ------------------------------------------------------------------ virtuals
func build() -> void:
	pass

## Called every physics frame while equipped. can_fire = swap animation finished.
func physics_tick(_delta: float, _can_fire: bool) -> void:
	pass

## Called every physics frame even when NOT equipped (cooldowns / regen).
func background_tick(_delta: float) -> void:
	pass

## Called every frame while equipped (part animations).
func visual_tick(_delta: float) -> void:
	pass

func label() -> String:
	if variant_names.size() > 1:
		return display_name + "  -  " + variant_name()
	return display_name

func accent_color() -> Color:
	return variant_color()

## [{value 0..1, color, segments}]
func hud_bars() -> Array:
	return []

func on_equip() -> void:
	pass

func on_unequip() -> void:
	pass

# ------------------------------------------------------------------ helpers
func cd(seconds: float) -> float:
	return seconds / maxf(Tuning.fire_rate_mult, 0.05)

func scene() -> Node:
	return get_tree().current_scene

func eye() -> Vector3:
	return player.camera.global_position

func aim() -> Vector3:
	return player.aim_forward()

func ray(from: Vector3, to: Vector3, exclude: Array[RID] = []) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, Mk.LAYER_WORLD | Mk.LAYER_HITBOX, exclude)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	return player.get_world_3d().direct_space_state.intersect_ray(q)

## Closest shootable prop (coin / core / rocket) the shot passes near, before max_dist. [node, dist] or [].
func shot_assist(from: Vector3, dir: Vector3, max_dist: float, groups := ["coin", "core", "rocket"]) -> Array:
	var best: Node3D = null
	var best_t := max_dist
	for group in groups:
		for n in get_tree().get_nodes_in_group(group):
			if not is_instance_valid(n) or (group == "coin" and n.used):
				continue
			var to_n: Vector3 = n.global_position - from
			var t := to_n.dot(dir)
			if t <= 0.5 or t >= best_t:
				continue
			var closest := from + dir * t
			var r := Tuning.coin_aim_assist if group == "coin" else 0.8
			if closest.distance_to(n.global_position) < r:
				best = n
				best_t = t
	return [best, best_t] if best != null else []

## Every shootable prop within `radius` of the segment from -> from + dir * dist (beams detonate all of them).
func props_along(from: Vector3, dir: Vector3, dist: float, groups := ["core", "rocket", "coin"], radius := 0.9) -> Array:
	var out: Array = []
	for group in groups:
		for n in get_tree().get_nodes_in_group(group):
			if not is_instance_valid(n) or (group == "coin" and n.used):
				continue
			var t: float = (n.global_position - from).dot(dir)
			if t <= 0.3 or t >= dist:
				continue
			if (from + dir * t).distance_to(n.global_position) < radius:
				out.append(n)
	return out

## Trigger the shootable prop found by shot_assist.
func trigger_prop(n: Node, damage: float) -> void:
	if n.is_in_group("coin"):
		n.hit(damage)
	elif n.has_method("detonate"):
		n.detonate(true)

func apply_hit(res: Dictionary, dir: Vector3, damage: float, source: String, stagger := false) -> void:
	var col: Object = res["collider"]
	var point: Vector3 = res["position"]
	var normal: Vector3 = res["normal"]
	if col.has_meta("enemy"):
		var e: Node = col.get_meta("enemy")
		if is_instance_valid(e) and not e.dead and damage > 0.0:
			var head: bool = col.get_meta("head", false)
			var amount := damage * (Tuning.head_mult if head else 1.0)
			e.take_damage({"amount": amount, "point": point, "dir": dir, "head": head,
				"source": source, "stagger": stagger, "airborne": player.is_airborne()})
	else:
		Mk.burst(scene(), point, Color(1.0, 0.8, 0.5), 6, 5.0, 0.04, 0.25, normal, 40.0)

func muzzle_pos() -> Vector3:
	return muzzle.global_position if muzzle else eye()

func fire_flash(light_energy := 3.0, rng := 5.0) -> void:
	_flash_t = 0.05
	if flash:
		flash.visible = true
		flash.rotation.z = randf() * TAU
		flash.scale = Vector3.ONE * randf_range(0.85, 1.25)
	Mk.flash_light(scene(), muzzle_pos(), flash_color, light_energy, rng, 0.07)

func update_flash(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0 and flash:
			flash.visible = false

## Ask the manager for recoil: back = meters, up = degrees pitch, roll = degrees.
func kick(back: float, up: float, roll := 0.0) -> void:
	mgr.add_recoil(back, up, roll)
