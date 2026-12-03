class_name NetUi
## Menus/overlays in LAN co-op must never pause the shared world. Offline they pause the tree as before;
## online they only stop the local player's weapons/arms (so clicking UI doesn't shoot) and free the mouse.

static var _locks := 0

## on = a blocking UI opened, off = it closed.
static func block(tree: SceneTree, on: bool) -> void:
	if not Net.in_game:
		tree.paused = on
		return
	_locks = maxi(0, _locks + (1 if on else -1))
	var p: Node = Game.player
	if p == null or not is_instance_valid(p):
		return
	for n in [p.get("weapons"), p.get("arms")]:
		if n != null and is_instance_valid(n):
			n.process_mode = Node.PROCESS_MODE_DISABLED if _locks > 0 else Node.PROCESS_MODE_INHERIT

static func reset() -> void:
	_locks = 0
