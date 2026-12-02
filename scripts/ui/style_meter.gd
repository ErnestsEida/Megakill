extends Node
## Style meter: actions add points, points decay, ranks D..S. Repeating the same trick pays less.
##
## 0.3.0:
##  - WEAPON FRESHNESS (Ultrakill-style): every weapon+variant has a freshness value 0..1 that drops as you deal
##    damage with it and recovers while you use something else. Style earned with a weapon is multiplied by its
##    tier: FRESH x1.0 / USED x0.75 / STALE x0.5 / DULL x0.25. HUD reads `weapon_freshness_state()`.
##  - Speed bonus: kills while moving fast earn "BLITZ".
##  - Announcer: `announce_<rank>` sound + Events.style_rank_changed on rank changes.
##  - Combo pitch: consecutive hits raise Game.combo_pitch (enemy hit sounds use it).

const RANKS := ["D", "C", "B", "A", "S"]
const RANK_NAMES := ["DRAB", "CRUEL", "BLOODY", "ATROCIOUS", "SAVAGE"]
const RANK_COLORS := [Color(0.6, 0.6, 0.6), Color(0.4, 0.8, 1.0), Color(0.5, 1.0, 0.4), Color(1.0, 0.8, 0.2), Color(1.0, 0.25, 0.2)]
const PER_RANK := 400.0

# freshness tiers: [min value, label, style multiplier, color]
const FRESH_TIERS := [
	[0.75, "FRESH", 1.0, Color(0.45, 1.0, 0.5)],
	[0.5, "USED", 0.75, Color(1.0, 0.9, 0.4)],
	[0.25, "STALE", 0.5, Color(1.0, 0.55, 0.2)],
	[0.0, "DULL", 0.25, Color(0.6, 0.6, 0.6)],
]
const FRESH_DRAIN := 0.05        # per damage unit dealt (revolver body shot = 1.0)
const FRESH_RECOVER := 0.1       # per second while not in use
const FRESH_IDLE_DELAY := 1.0    # seconds since last use before a weapon starts recovering

const SOURCE_WEAPON := {
	"revolver": "revolver", "piercer": "revolver", "coin": "revolver", "sharpshooter": "revolver",
	"shotgun": "shotgun", "core_shot": "shotgun", "sawblade": "shotgun", "boost": "shotgun",
	"nail": "nailgun", "nailgun": "nailgun", "magnet": "nailgun",
	"rail": "railcannon", "railcannon": "railcannon", "drill": "railcannon", "electric": "railcannon", "tesla": "railcannon",
	"nail_burn": "nailgun", "ignition": "nailgun",
	"rocket": "rocket", "rocket_blast": "rocket", "cannonball": "rocket", "napalm": "rocket",
	"punch": "arm", "knuckle": "arm", "knuckleblaster": "arm",
}

var points := 0.0
var best_rank := 0
var total_style := 0.0
var feed: Array = []          # [{text, time, fresh}]
var _freshness := {}          # label -> multiplier (recovers over time)
var weapon_fresh := {}        # "weapon:variant" -> 0..1
var _weapon_last_use := {}    # "weapon:variant" -> time (s)
var _t := 0.0
var _last_rank := 0
var _hit_streak := 0
var _last_hit_t := -10.0

func _ready() -> void:
	Events.enemy_killed.connect(_on_kill)
	Events.enemy_hit.connect(_on_hit)
	Events.parried.connect(func(kind): add("PARRY" if kind == "projectile" else "COUNTER", 150.0))
	Events.style_event.connect(func(label, pts): if pts > 0.0: add(label, pts))
	Events.player_damaged.connect(func(amount): points = maxf(0.0, points - amount * 4.0))
	Game.combo_pitch = 1.0

func rank() -> int:
	return mini(int(points / PER_RANK), RANKS.size() - 1)

func rank_progress() -> float:
	if rank() == RANKS.size() - 1:
		return 1.0
	return fmod(points, PER_RANK) / PER_RANK

## `mult` = extra multiplier (weapon freshness).
func add(label: String, pts: float, mult := 1.0) -> void:
	var key := label.split(" ")[0]
	var fresh: float = _freshness.get(key, 1.0)
	var gained := pts * fresh * mult
	_freshness[key] = maxf(0.3, fresh - 0.25)
	points = minf(points + gained, PER_RANK * RANKS.size() - 1.0)
	total_style += gained
	best_rank = maxi(best_rank, rank())
	feed.push_front({"text": "+ " + label, "time": 0.0, "fresh": fresh * mult})
	if feed.size() > 7:
		feed.pop_back()

func _process(delta: float) -> void:
	_t += delta
	var r := rank()
	points = maxf(0.0, points - (30.0 + 35.0 * r) * delta)
	for k in _freshness.keys():
		_freshness[k] = minf(1.0, _freshness[k] + 0.12 * delta)
	for k in weapon_fresh.keys():
		if _t - float(_weapon_last_use.get(k, -99.0)) > FRESH_IDLE_DELAY:
			weapon_fresh[k] = minf(1.0, weapon_fresh[k] + FRESH_RECOVER * delta)
	for f in feed:
		f["time"] += delta
	while feed.size() > 0 and feed[-1]["time"] > 3.0:
		feed.pop_back()
	# rank changes -> announcer
	var now_rank := rank()
	if now_rank != _last_rank:
		var up := now_rank > _last_rank
		Events.style_rank_changed.emit(now_rank, up)
		if up:
			var snd := "announce_" + str(RANKS[now_rank]).to_lower()
			if Sfx.has_sound(snd):
				Sfx.play(snd, 0.0, 0.0)
		_last_rank = now_rank
	# combo pitch relaxes when the streak ends
	if _t - _last_hit_t > 1.0:
		_hit_streak = 0
		Game.combo_pitch = lerpf(Game.combo_pitch, 1.0, 1.0 - exp(-6.0 * delta))

# ------------------------------------------------------------------ weapon freshness
## Weapon id for a damage source ("" = not a weapon: arm, slam, explosions of unknown origin...).
static func weapon_of(source: String) -> String:
	if SOURCE_WEAPON.has(source):
		return SOURCE_WEAPON[source]
	if source == "explosion":
		return "rocket"   # generic player blasts: rockets / cores count as explosive
	return ""

func _variant_of(weapon_id: String) -> int:
	var p: Node = Game.player
	if p == null or not is_instance_valid(p) or p.weapons == null:
		return 0
	var w: Node = p.weapons
	if "WEAPON_IDS" in w and "weapons" in w:
		var idx: int = w.WEAPON_IDS.find(weapon_id)
		if idx >= 0 and idx < w.weapons.size():
			var v = w.weapons[idx].get("variant")
			return int(v) if v != null else 0
	return 0

func _wkey(weapon_id: String) -> String:
	return "%s:%d" % [weapon_id, _variant_of(weapon_id)]

func freshness(weapon_id: String) -> float:
	return weapon_fresh.get(_wkey(weapon_id), 1.0)

static func tier_of(value: float) -> Array:
	for t in FRESH_TIERS:
		if value >= t[0]:
			return t
	return FRESH_TIERS[-1]

## Style multiplier for points earned with this weapon.
func fresh_mult(weapon_id: String) -> float:
	if weapon_id == "":
		return 1.0
	return tier_of(freshness(weapon_id))[2]

## For the HUD: freshness of the currently held weapon {label, value, color}.
func weapon_freshness_state() -> Dictionary:
	var p: Node = Game.player
	if p == null or not is_instance_valid(p) or p.weapons == null or not ("WEAPON_IDS" in p.weapons):
		return {}
	var id: String = p.weapons.WEAPON_IDS[p.weapons.current]
	var v := freshness(id)
	var t := tier_of(v)
	return {"label": t[1], "value": v, "color": t[3]}

func _use_weapon(weapon_id: String, amount: float) -> void:
	if weapon_id == "":
		return
	var k := _wkey(weapon_id)
	var before: float = weapon_fresh.get(k, 1.0)
	var after := maxf(0.0, before - amount * FRESH_DRAIN)
	weapon_fresh[k] = after
	_weapon_last_use[k] = _t
	if tier_of(before)[1] != tier_of(after)[1] and after < before and tier_of(after)[1] in ["STALE", "DULL"]:
		if Sfx.has_sound("freshness_stale"):
			Sfx.play("freshness_stale", -6.0, 0.0)

# ------------------------------------------------------------------ events
func _on_hit(_e: Node, info: Dictionary) -> void:
	var src: String = info.get("source", "")
	if not EnemyBase.is_player_source(src):
		return
	var amount: float = info.get("final", info.get("amount", 1.0))
	_use_weapon(weapon_of(src), amount)
	# rising hit pitch during a streak
	if _t - _last_hit_t < 1.0:
		_hit_streak += 1
	else:
		_hit_streak = 1
	_last_hit_t = _t
	Game.combo_pitch = 1.0 + minf(_hit_streak - 1, 15) * 0.03
	if info.get("head", false) and is_instance_valid(_e) and not _e.dead and _e.hp > 0.0:
		add("HEADSHOT", 40.0, fresh_mult(weapon_of(src)))

func _on_kill(_e: Node, info: Dictionary) -> void:
	var src: String = info.get("source", "")
	if src != "void" and src in EnemyBase.ENEMY_SOURCES:
		return   # enemy killed by another enemy's own attack: no style credit
	if src == "void":
		add("BANISHED", 60.0)
		return
	if src == "test":
		add("KILL", 90.0)
		return
	var m := fresh_mult(weapon_of(src))
	if info.get("head", false):
		add("HEADSHOT KILL", 120.0, m)
	elif src == "parry":
		add("RETURN TO SENDER", 180.0)
	elif src == "punch":
		add("KNOCKOUT", 150.0, m)
	elif src in ["knuckle", "knuckleblaster", "blast"]:
		add("KNUCKLED", 150.0, m)
	elif src == "slam":
		add("GROUND POUND", 150.0)
	elif src == "sharpshooter":
		add("BANKSHOT", 130.0, m)
	elif src == "sawblade":
		add("SAWED", 120.0, m)
	elif src == "piercer":
		add("PIERCED", 110.0, m)
	elif src == "coin":
		add("RICOSHOT KILL", 140.0, m)
	elif src in ["explosion", "core_shot"]:
		add("EXPLODED", 120.0, m)
	elif src == "drone_blast":
		add("CHAIN REACTION", 160.0)
	elif src in ["shotgun", "boost"]:
		add("SHREDDED", 100.0, m)
	elif src in ["nailgun", "nail", "magnet", "nail_burn", "ignition"]:
		add("NAILED", 90.0, m)
	elif src in ["railcannon", "rail", "drill", "electric", "tesla"]:
		add("RAILED", 140.0, m)
	elif src in ["rocket", "rocket_blast", "cannonball", "napalm"]:
		add("ROCKETED", 120.0, m)
	elif src == "spite":
		add("SPITEFUL", 130.0)
	else:
		add("KILL", 90.0, m)
	if info.get("airborne", false):
		add("AIRBORNE", 70.0)
	# speed bonus: kills while moving well above walk speed
	var p: Node = Game.player
	if p != null and is_instance_valid(p) and not p.dead:
		var spd: float = p.horizontal_speed()
		var fast := Tuning.walk_speed * 1.4
		if spd > fast:
			add("BLITZ", 60.0 + (spd - fast) * 4.0)
