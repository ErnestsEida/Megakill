class_name EnemyRegistry
## Every enemy type. The round director spawns from this list; scripts that don't exist yet are skipped.
##   id, path, cost (round budget points), first (first round it can appear), weight (spawn preference),
##   flying (spawns from air points), max_per_round (0 = unlimited; scales +1 per 8 rounds)

const TYPES := [
	{"id": "husk",         "path": "res://scripts/enemies/husk.gd",         "cost": 1, "first": 1, "weight": 5.0, "flying": false, "max": 0},
	{"id": "swarmer",      "path": "res://scripts/enemies/swarmer.gd",      "cost": 1, "first": 2, "weight": 2.0, "flying": true,  "max": 0},
	{"id": "spitter",      "path": "res://scripts/enemies/spitter.gd",      "cost": 2, "first": 2, "weight": 2.5, "flying": false, "max": 0},
	{"id": "leaper",       "path": "res://scripts/enemies/leaper.gd",       "cost": 2, "first": 3, "weight": 2.0, "flying": false, "max": 0},
	{"id": "drone",        "path": "res://scripts/enemies/drone.gd",        "cost": 2, "first": 3, "weight": 2.0, "flying": true,  "max": 0},
	{"id": "gunner",       "path": "res://scripts/enemies/gunner.gd",       "cost": 3, "first": 4, "weight": 1.8, "flying": false, "max": 0},
	{"id": "bloater",      "path": "res://scripts/enemies/bloater.gd",      "cost": 2, "first": 4, "weight": 1.5, "flying": false, "max": 0},
	{"id": "brute",        "path": "res://scripts/enemies/brute.gd",        "cost": 6, "first": 5, "weight": 1.0, "flying": false, "max": 1},
	{"id": "shieldbearer", "path": "res://scripts/enemies/shieldbearer.gd", "cost": 4, "first": 6, "weight": 1.2, "flying": false, "max": 2},
	{"id": "sentry",       "path": "res://scripts/enemies/sentry.gd",       "cost": 4, "first": 7, "weight": 1.0, "flying": false, "max": 2},
	{"id": "phantom",      "path": "res://scripts/enemies/phantom.gd",      "cost": 4, "first": 8, "weight": 1.0, "flying": false, "max": 2},
	{"id": "mortar",       "path": "res://scripts/enemies/mortar.gd",       "cost": 4, "first": 9, "weight": 1.0, "flying": false, "max": 2},
	{"id": "summoner",     "path": "res://scripts/enemies/summoner.gd",     "cost": 5, "first": 10, "weight": 0.8, "flying": false, "max": 1},
]

static func available() -> Array:
	var out: Array = []
	for t in TYPES:
		if ResourceLoader.exists(t["path"]):
			out.append(t)
	return out

static func by_id(id: String) -> Dictionary:
	for t in TYPES:
		if t["id"] == id:
			return t
	return {}

static func script_of(id: String) -> Script:
	var t := by_id(id)
	return load(t["path"]) if not t.is_empty() and ResourceLoader.exists(t["path"]) else null

## Bosses: one spawns on every 5th round (with that round's normal wave), cycling through the list.
const BOSSES := [
	{"id": "mirror", "path": "res://scripts/enemies/bosses/mirror.gd", "name": "THE MIRROR"},
	{"id": "brute_king", "path": "res://scripts/enemies/bosses/brute_king.gd", "name": "THE BRUTE KING"},
	{"id": "high_priest", "path": "res://scripts/enemies/bosses/high_priest.gd", "name": "THE HIGH PRIEST"},
]

static func bosses_available() -> Array:
	return BOSSES.filter(func(b): return ResourceLoader.exists(b["path"]))

## Boss for a given round (every 5th round), or {} if none.
static func boss_for_round(n: int) -> Dictionary:
	if n % 5 != 0:
		return {}
	var list := bosses_available()
	if list.is_empty():
		return {}
	return list[(n / 5 - 1) % list.size()]
