extends MapBase
## Near-empty map for suites that build their own levels (maps suite): a small floor far below the origin.

func _init() -> void:
	map_name = "EMPTY"

func build() -> void:
	box(Vector3(0, -501, 0), Vector3(10, 1, 10), null, self)   # not in the navmesh

func get_player_spawn() -> Transform3D:
	return Transform3D(Basis(), Vector3(0, -500, 0))

func get_spawn_points() -> Array[Vector3]:
	return [Vector3(3, -499.5, 3)]
