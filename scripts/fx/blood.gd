extends Node3D
## Blood spray. Heals the player if they are close while it is fresh.

var heal_amount := 0.0
var life := 0.45
var amount := 18
var spray_dir := Vector3.UP

func _ready() -> void:
	Mk.burst(self, global_position, Color(0.75, 0.02, 0.03), amount, 7.0, 0.09, 0.7, spray_dir, 50.0, -18.0)
	get_tree().create_timer(1.5).timeout.connect(queue_free)

func _physics_process(delta: float) -> void:
	if heal_amount <= 0.0:
		return
	if not Net.is_authority():
		heal_amount = 0.0   # co-op: the host's copy of this spray decides who drinks it (Player.heal forwards)
		return
	life -= delta
	for p in (Game.players if not Game.players.is_empty() else [Game.player]):
		if p == null or not is_instance_valid(p) or p.dead:
			continue
		if p.global_position.distance_to(global_position) < Tuning.blood_radius + 1.0:
			p.heal(heal_amount)   # local, or Net.heal_player for a remote player
			if not p.is_remote:
				Sfx.play("heal", -12.0, 0.1)
			heal_amount = 0.0
			break
	if life <= 0.0:
		heal_amount = 0.0

static func spawn(parent: Node, pos: Vector3, dir: Vector3, heal: float, count := 18) -> void:
	var b: Node3D = load("res://scripts/fx/blood.gd").new()
	b.heal_amount = heal
	b.amount = count
	b.spray_dir = dir
	b.position = pos  # parent is the scene root at the origin
	parent.add_child(b)
