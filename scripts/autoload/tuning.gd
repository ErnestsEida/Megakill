extends Node
## Every gameplay number lives here so it can be tuned live (F1 overlay).

# Camera / input
var mouse_sens := 0.10        # degrees per pixel
var fov := 105.0          # horizontal

# Ground / air
var walk_speed := 15.0
var ground_accel := 140.0
var air_accel := 45.0
var air_max_speed := 15.0
var gravity := 40.0
var max_fall_speed := 70.0
var jump_velocity := 12.0
var coyote_time := 0.1
var jump_buffer := 0.1

# Dash
var dash_distance := 8.0
var dash_time := 0.15
var dash_jump_speed := 28.0
var stamina_max := 3.0
var stamina_regen := 1.4      # pips per second

# Slide / slam
var slide_speed := 20.0
var slide_steer := 3.0        # how fast slide direction follows input (rad/s)
var slam_speed := 60.0
var slam_min_height := 4.0     # meters of slam fall before the landing shockwave does anything
var slam_full_height := 14.0   # fall height for full shockwave power
var slam_damage_max := 1.5
var slam_damage_cooldown := 1.2
var slide_decay := 5.0         # m/s per second that extra entry speed bleeds off while sliding
var slide_jump_boost := 1.1    # horizontal multiplier on slide-jump
var max_momentum := 45.0       # cap for chained slide/dash momentum
var slam_jump_base := 14.0
var slam_jump_per_sec := 16.0 # extra bounce per second of slam fall
var slam_jump_max := 32.0
var slam_bounce_window := 0.2

# Walls
var wall_jumps := 3
var wall_jump_push := 13.0
var wall_jump_up := 12.0
var wall_slide_speed := 4.0

# Health
var max_hp := 100.0
var hard_ratio := 0.35
var hard_delay := 1.5
var hard_decay := 12.0        # hp per second
var blood_radius := 4.0
var blood_heal_per_damage := 10.0
var kill_heal := 15.0

# Revolver
var revolver_damage := 1.0
var head_mult := 2.0
var revolver_rate := 0.35
var charge_time := 0.8
var charge_damage := 3.0
var charge_cooldown := 1.0

# Revolver: Marksman variant (coins)
var coin_max := 4.0
var coin_regen := 0.6          # coins per second
var coin_toss_speed := 11.0
var coin_toss_up := 7.0
var coin_damage_mult := 2.0    # ricochet damage = revolver damage x this
var coin_chain_bonus := 0.5    # +50% per extra coin in the chain
var coin_aim_assist := 0.75    # meters: shots this close to a coin count as hits

# Shotgun
var shotgun_pellets := 12
var shotgun_spread := 7.0      # degrees
var shotgun_pellet_damage := 0.35
var shotgun_rate := 0.85
var core_speed := 26.0
var core_cooldown := 1.6

# Explosions
var explosion_radius := 5.0
var explosion_damage := 3.0
var explosion_self_damage := 15.0
var explosion_knockback := 22.0
var core_shot_mult := 1.6      # shooting a core makes a bigger blast

# Punch / parry
var punch_cooldown := 0.4
var punch_range := 3.0
var punch_damage := 0.5
var parry_window := 0.15
var parry_heal := 50.0
var parry_projectile_damage := 4.0
var parry_melee_damage := 4.0

# Feel
var hitstop_kill := 0.04
var hitstop_parry := 0.12

# Run-wide multipliers (upgrades + round scaling write these; reset() restores defaults)
var player_damage_mult := 1.0  # applied centrally in EnemyBase.take_damage for player-caused damage
var fire_rate_mult := 1.0      # weapons divide their cooldowns by this
var enemy_hp_mult := 1.0       # applied when an enemy spawns
var enemy_speed_mult := 1.0    # enemies multiply their move speed by this
var lifesteal := 0.0           # fraction of damage dealt healed directly

# Enemies
var enemy_damage_mult := 1.0
var husk_speed := 8.0
var spitter_speed := 6.0
var projectile_speed := 20.0
var brute_speed := 4.5
var drone_speed := 10.0
var shockwave_speed := 16.0

var _defaults := {}

func _ready() -> void:
	for p in get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not str(p["name"]).begins_with("_"):
			_defaults[p["name"]] = get(p["name"])

## Restore every tuning value to its default (start of a new run). Keeps mouse/fov settings.
func reset() -> void:
	for k in _defaults:
		if k in ["mouse_sens", "fov"]:
			continue
		set(k, _defaults[k])

## Exposed in the F1 overlay: [property, min, max, step]
const TUNABLES := [
	["mouse_sens", 0.01, 0.5, 0.01],
	["fov", 70.0, 130.0, 1.0],
	["walk_speed", 5.0, 40.0, 0.5],
	["ground_accel", 20.0, 400.0, 5.0],
	["air_accel", 0.0, 200.0, 1.0],
	["gravity", 10.0, 100.0, 1.0],
	["jump_velocity", 4.0, 30.0, 0.5],
	["dash_distance", 2.0, 20.0, 0.5],
	["dash_time", 0.05, 0.5, 0.01],
	["dash_jump_speed", 10.0, 60.0, 1.0],
	["stamina_regen", 0.2, 5.0, 0.1],
	["slide_speed", 5.0, 50.0, 0.5],
	["slam_speed", 20.0, 150.0, 1.0],
	["slam_jump_per_sec", 0.0, 50.0, 1.0],
	["wall_jump_push", 2.0, 30.0, 0.5],
	["wall_jump_up", 2.0, 30.0, 0.5],
	["hard_ratio", 0.0, 1.0, 0.05],
	["blood_heal_per_damage", 0.0, 40.0, 1.0],
	["revolver_rate", 0.05, 1.5, 0.01],
	["charge_time", 0.1, 3.0, 0.05],
	["parry_window", 0.05, 0.5, 0.01],
	["hitstop_parry", 0.0, 0.5, 0.01],
	["enemy_damage_mult", 0.0, 3.0, 0.1],
	["husk_speed", 1.0, 20.0, 0.5],
	["spitter_speed", 1.0, 20.0, 0.5],
	["projectile_speed", 5.0, 60.0, 1.0],
	["coin_regen", 0.1, 3.0, 0.05],
	["coin_aim_assist", 0.1, 2.0, 0.05],
	["shotgun_pellets", 1, 30, 1],
	["shotgun_spread", 1.0, 20.0, 0.5],
	["shotgun_pellet_damage", 0.05, 2.0, 0.05],
	["shotgun_rate", 0.2, 2.0, 0.05],
	["core_cooldown", 0.2, 5.0, 0.1],
	["explosion_radius", 1.0, 12.0, 0.25],
	["explosion_self_damage", 0.0, 60.0, 1.0],
	["explosion_knockback", 0.0, 60.0, 1.0],
	["brute_speed", 1.0, 12.0, 0.5],
	["drone_speed", 2.0, 25.0, 0.5],
	["shockwave_speed", 4.0, 40.0, 1.0],
]
