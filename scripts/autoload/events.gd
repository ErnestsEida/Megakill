extends Node
## Global event bus. Gameplay emits, UI/style/audio listen.

signal enemy_hit(enemy: Node, info: Dictionary)
signal enemy_killed(enemy: Node, info: Dictionary)
signal parried(kind: String)
signal player_damaged(amount: float)
signal player_healed(amount: float)
signal player_died
signal style_event(label: String, points: float)
signal arena_started
signal wave_started(index: int, total: int)
signal arena_cleared
signal level_finished
signal hud_message(text: String, duration: float)

# --- run / rounds (0.1.0)
signal round_started(n: int)
signal round_cleared(n: int)
signal upgrade_offered(ids: Array)
signal upgrade_picked(id: String)
signal portal_opened
signal map_loaded(map_name: String)
signal player_revived
signal run_ended(stats: Dictionary)

# --- 0.3.0 (frozen list; ask the integrator for more)
signal player_damaged_from(amount: float, from_pos: Vector3, source: String)
signal player_fired(weapon_id: String, variant: int)     # every player shot (weapons emit)
signal player_punched(arm_id: String, hit: bool)         # arms emit
signal style_rank_changed(rank: int, went_up: bool)      # style meter emits
signal boss_spawned(boss: Node)
signal boss_defeated(boss: Node)
signal shop_opened
signal shop_closed
signal arena_reshaped(round_n: int)                      # map changed its layout for this round
