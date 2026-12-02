class_name Elites
## Random elite modifiers that scale with the round number, forever.
##   var mods := Elites.roll(round, loop)      # pick modifiers for a new enemy
##   Elites.prepare(enemy, mods)               # BEFORE add_child: sets size/hp/damage/... fields
##   (EnemyBase._ready calls Elites.decorate(self) for aura + name tag, and die() calls Elites.on_death)
##
## Scaling: elite chance and number of modifiers grow with the round. Past round 25 every enemy is
## an elite; each 10 rounds also adds an "EMPOWERED" tier (+25% hp, +15% damage) with no cap.

const MODS := {
	"giant":   {"name": "GIANT",   "color": Color(1.0, 0.55, 0.1), "min_round": 3, "weight": 1.0},
	"tiny":    {"name": "TINY",    "color": Color(0.7, 1.0, 0.4), "min_round": 2, "weight": 1.0},
	"swift":   {"name": "SWIFT",   "color": Color(0.3, 0.9, 1.0), "min_round": 2, "weight": 1.2},
	"armored": {"name": "ARMORED", "color": Color(0.7, 0.75, 0.85), "min_round": 4, "weight": 1.0},
	"vampiric": {"name": "VAMPIRIC", "color": Color(0.8, 0.0, 0.2), "min_round": 5, "weight": 0.8},
	"volatile": {"name": "VOLATILE", "color": Color(1.0, 0.8, 0.1), "min_round": 3, "weight": 1.0},
	"regen":   {"name": "REGENERATING", "color": Color(0.2, 1.0, 0.4), "min_round": 6, "weight": 0.8},
	"shielded": {"name": "SHIELDED", "color": Color(0.4, 0.7, 1.0), "min_round": 5, "weight": 0.9},
	"berserk": {"name": "BERSERK", "color": Color(1.0, 0.15, 0.1), "min_round": 4, "weight": 1.0},
	"splitting": {"name": "SPLITTING", "color": Color(0.9, 0.4, 1.0), "min_round": 7, "weight": 0.7},
	"frenzied": {"name": "FRENZIED", "color": Color(1.0, 0.4, 0.6), "min_round": 5, "weight": 1.0},
	"burning": {"name": "BURNING", "color": Color(1.0, 0.35, 0.0), "min_round": 6, "weight": 0.8},
	"sandy":   {"name": "SANDY",   "color": Color(0.85, 0.75, 0.45), "min_round": 8, "weight": 0.7},
}
const EXCLUSIVE := [["giant", "tiny"]]

## Chance that a fresh enemy is an elite at all.
static func elite_chance(round_n: int, loop := 0) -> float:
	return clampf(0.04 + round_n * 0.035 + loop * 0.25, 0.0, 1.0)

static func roll(round_n: int, loop := 0) -> Array:
	var out: Array = []
	if randf() > elite_chance(round_n, loop):
		return out
	var count := 1
	var eff := round_n + loop * 10
	# extra modifiers become likely as rounds go on (no hard cap except the mod list size)
	var extra_chance := clampf((eff - 8) * 0.04, 0.0, 0.85)
	while count < 5 and randf() < extra_chance:
		count += 1
		extra_chance *= 0.6
	var pool: Array = []
	for id in MODS:
		if MODS[id]["min_round"] <= eff:
			pool.append(id)
	for i in count:
		var pick := _weighted(pool, out)
		if pick == "":
			break
		out.append(pick)
	# empowered tiers stack forever
	var tiers := int(eff / 10)
	for t in tiers:
		out.append("empowered")
	return out

static func _weighted(pool: Array, taken: Array) -> String:
	var cand: Array = []
	var total := 0.0
	for id in pool:
		if id in taken:
			continue
		var blocked := false
		for pair in EXCLUSIVE:
			if id in pair:
				for other in pair:
					if other != id and other in taken:
						blocked = true
		if blocked:
			continue
		cand.append(id)
		total += MODS[id]["weight"]
	if cand.is_empty():
		return ""
	var r := randf() * total
	for id in cand:
		r -= MODS[id]["weight"]
		if r <= 0.0:
			return id
	return cand[-1]

## Apply stat changes. Call BEFORE add_child (sizes feed collision + hitbox creation).
static func prepare(e: Node, mods: Array) -> void:
	e.elite_mods = mods.duplicate()
	for m in mods:
		match m:
			"giant":
				e.size_mult *= 1.5
				e.max_hp *= 2.5
				e.damage_mult *= 1.4
				e.speed_mult *= 0.85
				e.stagger_immune = true
			"tiny":
				e.size_mult *= 0.65
				e.max_hp *= 0.6
				e.speed_mult *= 1.35
			"swift":
				e.speed_mult *= 1.5
				e.attack_speed_mult *= 1.2
			"armored":
				e.damage_taken_mult *= 0.55
			"vampiric":
				e.vampiric = true
			"volatile":
				e.volatile = true
			"regen":
				e.regen_per_sec += 0.06
			"shielded":
				e.shield_hp += e.max_hp * 0.6 * Tuning.enemy_hp_mult
			"berserk":
				e.berserk = true
			"splitting":
				e.splitting = true
			"frenzied":
				e.attack_speed_mult *= 1.6
			"burning":
				e.burning = true
			"sandy":
				e.sandy = true
			"empowered":
				e.max_hp *= 1.25
				e.damage_mult *= 1.15

## Visuals for elites: tinted glow light, rising particles, shield bubble, floating name tag.
static func decorate(e: Node) -> void:
	var mods: Array = e.elite_mods
	var named: Array = []
	var tiers := 0
	for m in mods:
		if m == "empowered":
			tiers += 1
		elif MODS.has(m):
			named.append(m)
	if named.is_empty() and tiers == 0:
		return
	var col: Color = MODS[named[0]]["color"] if not named.is_empty() else Color(1, 0.9, 0.5)
	var h: float = e.body_height
	var light := OmniLight3D.new()
	light.light_color = col
	light.light_energy = 1.6
	light.omni_range = 3.0 + h
	light.position = Vector3(0, h * 0.5, 0)
	e.add_child(light)
	var p := CPUParticles3D.new()
	p.amount = 16
	p.lifetime = 0.9
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.06
	p.mesh = bm
	p.material_override = Mk.mat(col, 2.5, true)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = e.body_radius + 0.1
	p.direction = Vector3.UP
	p.spread = 15.0
	p.gravity = Vector3(0, 2.0, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.5
	p.position = Vector3(0, h * 0.4, 0)
	e.add_child(p)
	if e.shield_hp > 0.0:
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.albedo_color = Color(0.4, 0.7, 1.0, 0.22)
		sm.emission_enabled = true
		sm.emission = Color(0.4, 0.7, 1.0)
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var bubble := Mk.sphere(maxf(h * 0.6, e.body_radius + 0.4), sm, Vector3(0, h * 0.5, 0))
		bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.add_child(bubble)
		e._shield_mesh = bubble
	var tag := Label3D.new()
	var words: Array = []
	for m in named:
		words.append(MODS[m]["name"])
	if tiers > 0:
		words.append("+%d" % tiers)
	tag.text = " · ".join(words)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0009
	tag.font_size = 22
	tag.outline_size = 8
	tag.modulate = col
	tag.position = Vector3(0, h + 0.45, 0)
	e.add_child(tag)
	e._tag = tag

static func on_death(e: Node, info: Dictionary) -> void:
	if info.get("source", "") in ["void", "test"]:
		return
	var pos: Vector3 = e.global_position + Vector3.UP * e.body_height * 0.5
	if e.volatile:
		Explosion.explode.call_deferred(pos, 3.5 * e.size_mult, 2.0, 20.0 * e.damage_mult, 12.0, "volatile", Color(1.0, 0.8, 0.1))
	if e.splitting and not e.is_split_child and e.size_mult >= 0.9:
		var scene: Node = e.get_tree().current_scene
		for i in 2:
			var child: Node3D = e.get_script().new()
			var mods: Array = []
			for m in e.elite_mods:
				if m not in ["splitting", "giant"]:
					mods.append(m)
			if "tiny" not in mods:
				mods.append("tiny")
			prepare(child, mods)
			child.is_split_child = true
			child.position = e.global_position + Vector3(randf_range(-1, 1), 0.3, randf_range(-1, 1))
			scene.add_child.call_deferred(child)
			if scene.has_method("on_extra_enemy"):
				scene.on_extra_enemy.call_deferred(child)
		Events.style_event.emit("MITOSIS", 0.0)
