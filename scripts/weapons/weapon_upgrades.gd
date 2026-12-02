class_name WeaponUpgrades
## Weapon-specific upgrade cards (merged into the upgrade pool by Upgrades.all_defs()).
## State lives in Run (Run.stacks(id)), so it survives the player being rebuilt on every map.
## Weapons read their levels live with WeaponUpgrades.lv(id).
## Variant unlock cards are "var_<weapon id>_<variant index>" (see WeaponBase.variant_unlocked).

const DEFS := {
	# ---- variant unlocks
	"var_revolver_2": {"name": "Sharpshooter", "desc": "New REVOLVER variant (press 1 to cycle): charged beam that bounces off walls up to 3 times and homes onto heads.", "rarity": "rare", "max": 1, "abbr": "SS", "requires_weapon": "revolver"},
	"var_shotgun_1": {"name": "Sawblade Launcher", "desc": "New SHOTGUN variant (press 2 to cycle): RMB fires a ricocheting sawblade that grinds through enemies.", "rarity": "rare", "max": 1, "abbr": "SB", "requires_weapon": "shotgun"},
	"var_nailgun_1": {"name": "Overheat Core", "desc": "New NAILGUN variant (press 3 to cycle): firing builds heat; RMB vents it as a blazing burst of burning nails.", "rarity": "rare", "max": 1, "abbr": "OH", "requires_weapon": "nailgun"},
	"var_railcannon_1": {"name": "Tesla Rail", "desc": "New RAILCANNON variant (press 4 to cycle): the beam arcs lightning to every enemy near the ones it hits.", "rarity": "rare", "max": 1, "abbr": "TR", "requires_weapon": "railcannon"},
	"var_rocket_1": {"name": "Cannonball", "desc": "New ROCKET LAUNCHER variant (press 5 to cycle): hold RMB to charge a heavy cannonball. Punch it in flight for a devastating return.", "rarity": "rare", "max": 1, "abbr": "CB", "requires_weapon": "rocket"},
	# ---- revolver
	"rev_quickdraw": {"name": "Quickdraw", "desc": "Revolver fires 20% faster.", "rarity": "common", "max": 3, "abbr": "QD", "requires_weapon": "revolver"},
	"rev_splitcoin": {"name": "Split Coins", "desc": "Coin ricochets split and also hit the next-nearest enemy.", "rarity": "epic", "max": 1, "abbr": "SC", "requires_weapon": "revolver"},
	"rev_bankshot": {"name": "Bankshot", "desc": "Sharpshooter beams bounce +2 more times and deal +25% damage.", "rarity": "rare", "max": 2, "abbr": "BK", "requires_weapon": "revolver"},
	# ---- shotgun
	"sg_ricochet": {"name": "Ricochet Pellets", "desc": "Pellets that hit walls bounce once for half damage.", "rarity": "rare", "max": 1, "abbr": "RP", "requires_weapon": "shotgun"},
	"sg_bigcore": {"name": "Overloaded Core", "desc": "Cores and sawblades +30% damage, cores +20% blast radius.", "rarity": "common", "max": 3, "abbr": "OC", "requires_weapon": "shotgun"},
	"sg_choke": {"name": "Slug Choke", "desc": "Shotgun spread -35%, pellet damage +15%.", "rarity": "common", "max": 1, "abbr": "CH", "requires_weapon": "shotgun"},
	# ---- nailgun
	"ng_hollow": {"name": "Hollow Nails", "desc": "Nails deal +25% damage.", "rarity": "common", "max": 3, "abbr": "HN", "requires_weapon": "nailgun"},
	"ng_magnets": {"name": "Extra Magnets", "desc": "+1 magnet charge and magnets last 50% longer.", "rarity": "rare", "max": 2, "abbr": "XM", "requires_weapon": "nailgun"},
	# ---- railcannon
	"rc_capacitor": {"name": "Capacitor Bank", "desc": "Railcannon recharges 25% faster.", "rarity": "rare", "max": 2, "abbr": "CP", "requires_weapon": "railcannon"},
	"rc_shrapnel": {"name": "Rail Shrapnel", "desc": "Where the rail beam ends, it explodes.", "rarity": "epic", "max": 1, "abbr": "RS", "requires_weapon": "railcannon"},
	# ---- rocket launcher
	"rk_payload": {"name": "Bigger Payload", "desc": "Rockets and cannonballs +30% damage, +15% blast radius.", "rarity": "common", "max": 3, "abbr": "PL", "requires_weapon": "rocket"},
	"rk_autoloader": {"name": "Autoloader", "desc": "Rocket launcher fires 30% faster.", "rarity": "rare", "max": 2, "abbr": "AL", "requires_weapon": "rocket"},
	"rk_cryo": {"name": "Cryo Tank", "desc": "Rocket freeze meter drains 40% slower.", "rarity": "common", "max": 1, "abbr": "CT", "requires_weapon": "rocket"},
}

## Stacks owned of a weapon card (0 when Run isn't available).
static func lv(id: String) -> int:
	return Run.stacks(id) if Run != null else 0

## Called by Upgrades.apply after Run.add_upgrade(id). Everything is read live via lv(),
## so there is nothing to mutate here except immediate feedback.
static func apply(id: String, player: Node) -> bool:
	if not DEFS.has(id):
		return false
	if id.begins_with("var_") and player != null and player.weapons != null:
		var parts := id.split("_")
		var wid := parts[1]
		var idx := int(parts[2])
		var i: int = player.weapons.WEAPON_IDS.find(wid)
		if i >= 0:
			Events.hud_message.emit("%s UNLOCKED\nPRESS %d TO CYCLE VARIANTS" % [DEFS[id]["name"].to_upper(), i + 1], 2.5)
	return true
