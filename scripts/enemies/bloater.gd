extends EnemyBase
## Bloater: slow waddling kamikaze. When it gets close it starts to inflate (swells, glows, wheezes),
## then bursts in a big explosion that also hurts other enemies. It ALWAYS explodes when it dies:
## pop it early near a crowd for a chain reaction, or punch it while it inflates to knock it away.

const TRIGGER_RANGE := 4.0
const FUSE := 1.15
const BLAST_RADIUS := 5.5
const BLAST_PLAYER_DAMAGE := 35.0
const BLAST_ENEMY_DAMAGE := 4.0

var _inflate := 0.0
var _belly: Node3D
var _pustules: Array[MeshInstance3D] = []
var _pus_mat: StandardMaterial3D
var _exploded := false
var _step_cd := 0.0
var _idle_cd := 3.0

func _init() -> void:
	enemy_id = "bloater"
	max_hp = 4.0
	move_speed = 3.6
	body_height = 1.9
	head_radius = 0.22
	body_radius = 0.7
	hit_radius = 0.8
	body_color = Color(0.55, 0.5, 0.25)
	head_color = Color(0.75, 0.68, 0.45)

func _build_visual(bm: StandardMaterial3D, hm: StandardMaterial3D) -> void:
	rig = Rig.new()
	visual.add_child(rig)
	var dark := Mk.mat(Color(0.25, 0.22, 0.12))
	_pus_mat = StandardMaterial3D.new()
	_pus_mat.albedo_color = Color(1.0, 0.85, 0.2)
	_pus_mat.emission_enabled = true
	_pus_mat.emission = Color(1.0, 0.7, 0.1)
	_pus_mat.emission_energy_multiplier = 1.0
	rig.part("pelvis", "", Vector3(0, 0.55, 0))
	rig.part("spine", "pelvis", Vector3(0, 0.1, 0))
	_belly = rig.part("belly", "spine", Vector3(0, 0.55, 0))
	var b := Mk.sphere(0.72, bm)
	b.scale = Vector3(1.0, 0.95, 0.9)
	rig.attach("belly", b)
	# pustules on the belly
	for i in 9:
		var a := i * TAU / 9.0 + 0.3
		var y := sin(i * 1.7) * 0.35
		var r := sqrt(maxf(0.0, 0.72 * 0.72 - y * y))
		var p := Mk.sphere(0.09 + 0.04 * (i % 3), _pus_mat, Vector3(cos(a) * r * 0.95, y, sin(a) * r * 0.85))
		rig.attach("belly", p)
		_pustules.append(p)
	# straps / belly band
	var band := Mk.cylinder(0.7, 0.08, dark, Vector3(0, -0.2, 0))
	band.scale = Vector3(1.0, 1.0, 0.9)
	rig.attach("belly", band)
	# small head on top
	rig.part("neck", "belly", Vector3(0, 0.66, -0.1))
	rig.part("head", "neck", Vector3(0, 0.05, 0))
	rig.attach("head", Mk.sphere(0.22, hm, Vector3(0, 0.18, 0)))
	rig.attach("head", Mk.box(Vector3(0.16, 0.06, 0.04), Mk.mat(Color(0.2, 0.0, 0.0)), Vector3(0, 0.12, -0.2)))
	rig.attach("head", Mk.box(Vector3(0.05, 0.05, 0.03), Mk.mat(Color(1.0, 0.9, 0.3), 2.5, true), Vector3(-0.07, 0.24, -0.19)))
	rig.attach("head", Mk.box(Vector3(0.05, 0.05, 0.03), Mk.mat(Color(1.0, 0.9, 0.3), 2.5, true), Vector3(0.07, 0.24, -0.19)))
	# stubby arms
	for side in [-1, 1]:
		var s := "_l" if side < 0 else "_r"
		rig.part("shoulder" + s, "belly", Vector3(side * 0.68, 0.15, 0))
		rig.attach("shoulder" + s, Mk.box(Vector3(0.14, 0.4, 0.14), bm, Vector3(0, -0.18, 0)))
		rig.part("elbow" + s, "shoulder" + s, Vector3(0, -0.38, 0))
		rig.attach("elbow" + s, Mk.box(Vector3(0.12, 0.3, 0.12), dark, Vector3(0, -0.14, 0)))
		# stubby legs
		rig.part("hip" + s, "pelvis", Vector3(side * 0.3, 0, 0))
		rig.attach("hip" + s, Mk.box(Vector3(0.22, 0.32, 0.22), bm, Vector3(0, -0.14, 0)))
		rig.part("knee" + s, "hip" + s, Vector3(0, -0.3, 0))
		rig.attach("knee" + s, Mk.box(Vector3(0.2, 0.25, 0.2), dark, Vector3(0, -0.12, 0)))
		rig.part("foot" + s, "knee" + s, Vector3(0, -0.25, 0))
		rig.attach("foot" + s, Mk.box(Vector3(0.24, 0.08, 0.34), dark, Vector3(0, 0.0, -0.06)))
	rig.step.connect(func(_s):
		if _step_cd <= 0.0:
			_step_cd = 0.35
			snd("step", -8.0))

func _ai(delta: float, to_p: Vector3, dist: float) -> Vector3:
	_step_cd -= delta
	_idle_cd -= delta
	if _idle_cd <= 0.0:
		_idle_cd = randf_range(3.0, 6.0)
		snd("idle", -10.0)
	match state:
		"chase":
			if dist < TRIGGER_RANGE * maxf(size_mult, 1.0) and absf(to_p.y) < 3.0:
				_set_state("inflate_windup")
				if Sfx.has_sound("bloater_inflate"):
					EnemyNet.sound_at("bloater_inflate", global_position + Vector3.UP, 0.0)
				else:
					snd("windup", 0.0, "windup")
				return Vector3.ZERO
			return _nav_dir_to(player.global_position, delta) * move_speed
		"inflate_windup":
			_inflate = clampf(state_time / atk(FUSE), 0.0, 1.0)
			_windup_glow = _inflate
			if state_time >= atk(FUSE):
				_burst()
			# keeps shuffling toward you while it swells
			return _nav_dir_to(player.global_position, delta) * move_speed * 0.4
	return Vector3.ZERO

func _burst() -> void:
	if _exploded or dead:
		return
	die({"source": enemy_id, "point": global_position + Vector3.UP, "dir": Vector3.UP})

## Punch it while it swells: knocks it away (it still blows up where it lands).
func is_parryable() -> bool:
	return state == "inflate_windup"

func parried(dir: Vector3) -> void:
	knockback(dir * 22.0 + Vector3.UP * 9.0)
	Events.style_event.emit("SPIKED", 90.0)
	# keep the fuse running (don't reset inflate)

func take_damage(info: Dictionary) -> void:
	super.take_damage(info)
	# getting hit while inflating does not reset the fuse; staggering would cancel it, so resume
	if not dead and state == "stagger" and _inflate > 0.0:
		var t := _inflate * atk(FUSE)
		_set_state("inflate_windup")
		state_time = t

func _on_death(info: Dictionary) -> void:
	if _exploded:
		return
	_exploded = true
	var pos := global_position + Vector3.UP * body_height * 0.5
	var mult := 1.0 + _inflate * 0.3
	var src: String = info.get("source", "")
	# popped by the player before it went off: credit the blast to the player (chain reactions, style)
	var blast_src := "explosion" if EnemyBase.is_player_source(src) else enemy_id
	var pdmg := dmg(BLAST_PLAYER_DAMAGE) * mult
	EnemyNet.explode_deferred(pos, BLAST_RADIUS * size_mult * (0.8 + _inflate * 0.2), BLAST_ENEMY_DAMAGE * mult,
		pdmg, 18.0, blast_src, Color(0.9, 0.85, 0.2))
	Mk.burst(get_tree().current_scene, pos, Color(0.6, 0.55, 0.1), 30, 10.0, 0.14, 0.8, Vector3.UP, 180.0, -15.0)
	if EnemyBase.is_player_source(src):
		Events.style_event.emit("POPPED", 80.0)

func knock_scale() -> float:
	return 0.7 / maxf(size_mult * size_mult, 0.5)

func _animate(delta: float) -> void:
	rig.begin()
	if net_puppet:   # co-op: the swell follows the replicated fuse
		if state == "inflate_windup":
			_inflate = clampf(state_time / atk(FUSE), 0.0, 1.0)
		elif state == "chase":
			_inflate = 0.0
	var spd := Vector2(velocity.x, velocity.z).length()
	var t := Time.get_ticks_msec() * 0.001
	rig.walk(delta, spd, move_speed, 0.8)
	# waddle: whole body rolls side to side with the steps
	rig.pose("pelvis", Vector3(0, 0, sin(rig.walk_phase) * 10.0 * clampf(spd / move_speed, 0.0, 1.0)))
	rig.pose_pair("shoulder", Vector3(0, 0, -35.0))
	var breathe := 1.0 + sin(t * 2.0) * 0.03
	var swell := 1.0 + _inflate * 0.55 + (sin(t * 45.0) * 0.04 * _inflate)
	_belly.scale = Vector3.ONE * breathe * swell
	_pus_mat.emission_energy_multiplier = 1.0 + _inflate * 6.0 + sin(t * (4.0 + _inflate * 30.0)) * 0.5
	if state == "inflate_windup":
		rig.pose_pair("shoulder", Vector3(0, 0, -50.0 * _inflate))
		rig.pose("head", Vector3(-25.0 * _inflate, sin(t * 30.0) * 10.0 * _inflate, 0))
		rig.offset("pelvis", Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 0.03 * _inflate)
	else:
		rig.idle(1.0 - clampf(spd / move_speed, 0.0, 1.0))
	rig.apply(delta)

# ---------------------------------------------------------------- LAN co-op (0.4.0)
func snd(kind: String, volume_db := 0.0, fallback := "") -> void:
	EnemyNet.snd(self, kind, volume_db, fallback)

func _net_snd(kind: String, volume_db: float, fallback: String) -> void:
	EnemyNet.play_snd(self, kind, volume_db, fallback)
