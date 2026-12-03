class_name Upgrades
## Upgrade card definitions + offer logic. Most upgrades write Tuning (persists across maps,
## reset by Tuning.reset() at a new run). Per-player effects are re-applied via Run.apply_to_player().

const RARITY_COLORS := {
	"common": Color(0.75, 0.75, 0.78),
	"rare": Color(0.3, 0.65, 1.0),
	"epic": Color(0.8, 0.35, 1.0),
	"weapon": Color(1.0, 0.65, 0.15),
}
const RARITY_WEIGHTS := {"common": 60.0, "rare": 28.0, "epic": 10.0, "weapon": 30.0}

## id -> {name, desc, rarity, max, abbr}
const DEFS := {
	# ---- common
	"damage": {"name": "Hollow Points", "desc": "+15% damage with everything.", "rarity": "common", "max": 5, "abbr": "DM"},
	"firerate": {"name": "Hair Trigger", "desc": "+12% fire rate.", "rarity": "common", "max": 5, "abbr": "FR"},
	"maxhp": {"name": "Iron Heart", "desc": "+20 max health.", "rarity": "common", "max": 5, "abbr": "HP"},
	"regen": {"name": "Second Breath", "desc": "+25% stamina (dash) regeneration.", "rarity": "common", "max": 4, "abbr": "SR"},
	"speed": {"name": "Fleet Foot", "desc": "+8% movement speed.", "rarity": "common", "max": 4, "abbr": "MS"},
	"slide": {"name": "Grease", "desc": "+15% slide speed.", "rarity": "common", "max": 3, "abbr": "SL"},
	"jump": {"name": "Spring Heels", "desc": "+12% jump height.", "rarity": "common", "max": 3, "abbr": "JP"},
	"coinregen": {"name": "Loaded Purse", "desc": "+40% coin regeneration (Marksman).", "rarity": "common", "max": 3, "abbr": "CR"},
	"riposte": {"name": "Riposte", "desc": "Parries heal +25 more.", "rarity": "common", "max": 3, "abbr": "RP"},
	"hemophage": {"name": "Hemophage", "desc": "+30% healing from blood.", "rarity": "common", "max": 4, "abbr": "BL"},
	"bang": {"name": "Bigger Bang", "desc": "+20% explosion radius, +15% explosion damage.", "rarity": "common", "max": 3, "abbr": "EX"},
	"thickskin": {"name": "Thick Skin", "desc": "25% less of each hit becomes hard damage.", "rarity": "common", "max": 3, "abbr": "TS"},
	"killheal": {"name": "Leech", "desc": "Kills heal +10 more.", "rarity": "common", "max": 3, "abbr": "LC"},
	# ---- rare
	"stamina": {"name": "Extra Gear", "desc": "+1 stamina pip (one more dash).", "rarity": "rare", "max": 2, "abbr": "+D"},
	"walls": {"name": "Wall Crawler", "desc": "+2 wall jumps per airtime.", "rarity": "rare", "max": 2, "abbr": "WJ"},
	"vampire": {"name": "Vampirism", "desc": "Heal 5% of all damage you deal, anywhere.", "rarity": "rare", "max": 3, "abbr": "VP"},
	"overcharge": {"name": "Overcharge", "desc": "Piercer charges 25% faster and hits +1 harder.", "rarity": "rare", "max": 2, "abbr": "OC"},
	"buckshot": {"name": "Buckshot", "desc": "+4 shotgun pellets.", "rarity": "rare", "max": 3, "abbr": "BS"},
	"blink": {"name": "Blink", "desc": "+30% dash distance.", "rarity": "rare", "max": 2, "abbr": "BK"},
	"spite": {"name": "Spite", "desc": "Getting hit deals 1.5 damage to enemies within 5 m.", "rarity": "rare", "max": 3, "abbr": "SP"},
	"pockets": {"name": "Deep Pockets", "desc": "+1 max coin.", "rarity": "rare", "max": 2, "abbr": "+C"},
	"meteor": {"name": "Meteor", "desc": "+30% slam speed, +25% slam bounce.", "rarity": "rare", "max": 2, "abbr": "MT"},
	"juggernaut": {"name": "Juggernaut", "desc": "Take 15% less damage.", "rarity": "rare", "max": 3, "abbr": "JG"},
	# ---- epic
	"frenzy": {"name": "Blood Frenzy", "desc": "+8% damage per style rank (D=0 ... S=4).", "rarity": "epic", "max": 2, "abbr": "BF"},
	"secondwind": {"name": "Second Wind", "desc": "Once per stack: survive death with 50% health.", "rarity": "epic", "max": 3, "abbr": "2W"},
	"glass": {"name": "Glass Cannon", "desc": "+50% damage, -30 max health.", "rarity": "epic", "max": 1, "abbr": "GC"},
	"adrenaline": {"name": "Adrenaline", "desc": "Kills refund half a stamina pip.", "rarity": "epic", "max": 2, "abbr": "AD"},
	# ---- weapon unlocks (only offered when the weapon exists and is locked)
	"unlock_nailgun": {"name": "Nailgun", "desc": "Unlock the NAILGUN (slot 3). Shreds at full auto.", "rarity": "weapon", "max": 1, "abbr": "NG", "weapon": "nailgun"},
	"unlock_railcannon": {"name": "Railcannon", "desc": "Unlock the RAILCANNON (slot 4). One shot, one hole.", "rarity": "weapon", "max": 1, "abbr": "RC", "weapon": "railcannon"},
	"unlock_rocket": {"name": "Rocket Launcher", "desc": "Unlock the ROCKET LAUNCHER (slot 5). Ride the blast.", "rarity": "weapon", "max": 1, "abbr": "RL", "weapon": "rocket"},
}

## Extra card definitions from other systems (0.3.0: weapon-specific cards live in
## scripts/weapons/weapon_upgrades.gd as `const DEFS` + `static func apply(id, player) -> bool`).
static var EXTRA_SOURCES := ["res://scripts/weapons/weapon_upgrades.gd"]

static func all_defs() -> Dictionary:
	var d := DEFS.duplicate()
	for path in EXTRA_SOURCES:
		if ResourceLoader.exists(path):
			d.merge(load(path).DEFS)
	return d

static func def(id: String) -> Dictionary:
	return all_defs().get(id, {})

static func color(id: String) -> Color:
	return RARITY_COLORS.get(def(id).get("rarity", "common"), Color.WHITE)

static func is_eligible(id: String, player: Node) -> bool:
	var d := def(id)
	if d.is_empty() or Run.stacks(id) >= int(d["max"]):
		return false
	if d.has("weapon"):
		var w: Node = player.weapons if player != null else null
		if w == null or not ("WEAPON_IDS" in w):
			return false
		var wid: String = d["weapon"]
		return wid in w.WEAPON_IDS and not w.is_unlocked(wid)
	if d.has("requires_weapon"):
		var w2: Node = player.weapons if player != null else null
		if w2 == null or not w2.is_unlocked(d["requires_weapon"]):
			return false
	if id == "glass" and Tuning.max_hp <= 60.0:
		return false
	return true

## Weighted random, `count` distinct eligible ids.
## Card RNG. Single-player: the run RNG (daily runs stay reproducible). LAN co-op: a per-player stream
## (run seed + round + peer) so every teammate gets their own offers.
static func card_rng() -> RandomNumberGenerator:
	if not Net.in_game:
		return Run.rng
	var r := RandomNumberGenerator.new()
	r.seed = hash([Run.seed_value, Run.round, Net.local_id(), Run.upgrades_taken.size(), Run.shop_visits])
	return r

static func roll(player: Node, count := 3) -> Array:
	var rr := card_rng()
	var pool := []
	for id in all_defs():
		if is_eligible(id, player):
			pool.append(id)
	var out := []
	# while any weapon is still locked, one card is always a weapon unlock
	var weapon_cards := pool.filter(func(id): return def(id)["rarity"] == "weapon")
	if not weapon_cards.is_empty() and count > 0:
		var w: String = weapon_cards[rr.randi() % weapon_cards.size()]
		out.append(w)
		pool.erase(w)
	for i in count - out.size():
		if pool.is_empty():
			break
		var total := 0.0
		for id in pool:
			total += RARITY_WEIGHTS[def(id)["rarity"]]
		var r := rr.randf() * total
		var pick: String = pool[0]
		for id in pool:
			r -= RARITY_WEIGHTS[def(id)["rarity"]]
			if r <= 0.0:
				pick = id
				break
		out.append(pick)
		pool.erase(pick)
	return out

## Applies one stack of an upgrade and records it in Run.
static func apply(id: String, player: Node) -> void:
	Run.add_upgrade(id)
	for path in EXTRA_SOURCES:
		if ResourceLoader.exists(path) and load(path).DEFS.has(id):
			load(path).apply(id, player)
			return
	match id:
		"damage":
			Run.damage_base *= 1.15
		"firerate":
			Tuning.fire_rate_mult *= 1.12
		"maxhp":
			Tuning.max_hp += 20.0
			if player: player.heal(20.0)
		"regen":
			Tuning.stamina_regen *= 1.25
		"speed":
			Tuning.walk_speed *= 1.08
			Tuning.air_max_speed *= 1.08
		"slide":
			Tuning.slide_speed *= 1.15
		"jump":
			Tuning.jump_velocity *= 1.06   # height ~ v^2 -> ~ +12%
		"coinregen":
			Tuning.coin_regen *= 1.4
		"riposte":
			Tuning.parry_heal += 25.0
		"hemophage":
			Tuning.blood_heal_per_damage *= 1.3
		"bang":
			Tuning.explosion_radius *= 1.2
			Tuning.explosion_damage *= 1.15
		"thickskin":
			Tuning.hard_ratio *= 0.75
		"killheal":
			Tuning.kill_heal += 10.0
		"stamina":
			Tuning.stamina_max += 1.0
			if player: player.stamina = Tuning.stamina_max
		"walls":
			Tuning.wall_jumps += 2
		"vampire":
			Tuning.lifesteal += 0.05
		"overcharge":
			Tuning.charge_time *= 0.75
			Tuning.charge_damage += 1.0
		"buckshot":
			Tuning.shotgun_pellets += 4
		"blink":
			Tuning.dash_distance *= 1.3
		"spite":
			pass   # handled by Run._on_player_damaged
		"pockets":
			Tuning.coin_max += 1.0
		"meteor":
			Tuning.slam_speed *= 1.3
			Tuning.slam_jump_per_sec *= 1.25
			Tuning.slam_jump_max *= 1.25
		"juggernaut":
			Tuning.enemy_damage_mult *= 0.85
		"frenzy":
			pass   # handled by Run._process
		"secondwind":
			Run.second_winds += 1
		"glass":
			Run.damage_base *= 1.5
			Tuning.max_hp -= 30.0
			if player: player.hp = minf(player.hp, Tuning.max_hp)
		"adrenaline":
			pass   # handled by Run._on_enemy_killed
		_:
			var d := def(id)
			if d.has("weapon"):
				var wid: String = d["weapon"]
				if wid not in Run.unlocked_weapons:
					Run.unlocked_weapons.append(wid)
				if player and player.weapons and player.weapons.has_method("unlock"):
					player.weapons.unlock(wid)
	Events.upgrade_picked.emit(id)
