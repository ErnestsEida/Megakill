extends CanvasLayer
## LAN co-op HUD layer (added by hud.gd when Net.in_game):
## - teammate panel (colour, name, hp bar, DOWNED + revive progress, ping)
## - teammate markers: off-screen edge arrows with distance; downed teammates always marked (pulsing)
## - local downed overlay with own revive progress ring
## - revive prompt + ring when standing next to a downed teammate
## - "WAITING FOR N PLAYERS" during the upgrade pick

const REVIVE_RADIUS := 2.5

var player: Player
var _canvas: Control
var _font: Font
var _t := 0.0

func _ready() -> void:
	NetUi.reset()
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = ThemeDB.fallback_font
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.draw.connect(_draw_all)

func _process(delta: float) -> void:
	_t += delta
	if player == null or not is_instance_valid(player):
		player = Game.player
	_canvas.queue_redraw()

func _session() -> Node:
	return Net.session()

func teammates() -> Array:
	var s := _session()
	if s == null:
		return []
	var out := []
	for peer in s.remotes:
		var p: Node = s.remotes[peer]
		if is_instance_valid(p):
			out.append(p)
	out.sort_custom(func(a, b): return Net.slot_of(a.owner_peer) < Net.slot_of(b.owner_peer))
	return out

func revive_of(peer: int) -> float:
	var s := _session()
	return float(s.revive_progress.get(peer, 0.0)) if s else 0.0

## Downed teammate the local player is currently reviving (within range), or null.
func reviving_target() -> Node:
	if player == null or player.dead:
		return null
	for p in teammates():
		if p.dead and p.global_position.distance_to(player.global_position) < REVIVE_RADIUS:
			return p
	return null

func is_downed_overlay_visible() -> bool:
	return player != null and is_instance_valid(player) and player.dead and bool(player.get("downed"))

func waiting_text() -> String:
	var sc := get_tree().current_scene
	var d: Node = sc.get_node_or_null("RoundDirector") if sc else null
	if d == null or d.state != "upgrade" or d.upgrade_screen != null:
		return ""
	var n: int = d.waiting_picks()
	return "" if n <= 0 else "WAITING FOR %d PLAYER%s TO PICK" % [n, "" if n == 1 else "S"]

# ---------------------------------------------------------------- drawing
func _txt(pos: Vector2, s: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	_canvas.draw_string_outline(_font, pos, s, align, width, size, 6, Color(0, 0, 0, 0.85))
	_canvas.draw_string(_font, pos, s, align, width, size, col)

func _ring(c: Vector2, r: float, frac: float, col: Color) -> void:
	_canvas.draw_arc(c, r, 0.0, TAU, 48, Color(0, 0, 0, 0.55), 9.0)
	if frac > 0.0:
		_canvas.draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * clampf(frac, 0.0, 1.0), 48, col, 6.0)

func _draw_all() -> void:
	if player == null or not is_instance_valid(player):
		return
	var vp := _canvas.get_viewport_rect().size
	_draw_panel(vp)
	_draw_markers(vp)
	var center := vp * 0.5
	if is_downed_overlay_visible():
		_canvas.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.35, 0.0, 0.0, 0.35 + 0.08 * sin(_t * 4.0)))
		_txt(Vector2(0, center.y - 90), "DOWNED", 64, Color(1, 0.25, 0.2), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
		var any_up := teammates().any(func(p): return not p.dead)
		var sub := "A TEAMMATE CAN REVIVE YOU: THEY HAVE TO STAND NEXT TO YOU" if any_up else "EVERYONE IS DOWN"
		_txt(Vector2(0, center.y - 50), sub, 22, Color(1, 0.85, 0.8), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
		var f := revive_of(Net.local_id())
		_ring(center + Vector2(0, 40), 46, f, Color(0.3, 1.0, 0.45))
		if f > 0.0:
			_txt(Vector2(0, center.y + 48), "%d%%" % int(f * 100.0), 22, Color(0.6, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
	else:
		var tgt := reviving_target()
		if tgt != null:
			var f := revive_of(tgt.owner_peer)
			_ring(center, 40, f, Color(0.3, 1.0, 0.45))
			_txt(Vector2(0, center.y + 72), "REVIVING %s  -  STAY CLOSE" % tgt.player_name.to_upper(), 24, Color(0.6, 1, 0.7), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
		else:
			for p in teammates():
				if p.dead and p.global_position.distance_to(player.global_position) < 12.0:
					_txt(Vector2(0, center.y + 72), "%s IS DOWN  -  STAND NEXT TO THEM TO REVIVE" % p.player_name.to_upper(), 22, Color(1, 0.6, 0.5), HORIZONTAL_ALIGNMENT_CENTER, vp.x)
					break
	var w := waiting_text()
	if w != "":
		_txt(Vector2(0, center.y - 160), w, 30, Color(1, 0.9, 0.5), HORIZONTAL_ALIGNMENT_CENTER, vp.x)

func _draw_panel(vp: Vector2) -> void:
	var mates := teammates()
	var y := 70.0
	for p in mates:
		var peer: int = p.owner_peer
		var col := Net.color_of(peer)
		var hp_frac := clampf(float(p.hp) / maxf(Tuning.max_hp, 1.0), 0.0, 1.0)
		_canvas.draw_rect(Rect2(14, y - 18, 250, 40), Color(0, 0, 0, 0.5))
		_canvas.draw_rect(Rect2(14, y - 18, 5, 40), col)
		var label: String = p.player_name
		if p.dead:
			label += "  DOWNED" if bool(p.get("downed")) else "  DEAD"
		_txt(Vector2(26, y - 1), label, 18, Color(1, 0.4, 0.35) if p.dead else Color.WHITE)
		var ping := Net.get_ping(peer)
		if ping >= 0.0:
			_txt(Vector2(200, y - 1), "%d ms" % int(ping), 13, Color(0.7, 0.7, 0.7))
		_canvas.draw_rect(Rect2(26, y + 7, 228, 8), Color(0.15, 0.15, 0.15, 0.9))
		if p.dead:
			var f := revive_of(peer)
			_canvas.draw_rect(Rect2(26, y + 7, 228 * f, 8), Color(0.3, 1.0, 0.45))
		else:
			_canvas.draw_rect(Rect2(26, y + 7, 228 * hp_frac, 8), col.lerp(Color(0.85, 0.15, 0.1), 0.35))
		y += 48.0

func _draw_markers(vp: Vector2) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var margin := 40.0
	for p in teammates():
		var col := Net.color_of(p.owner_peer)
		var world: Vector3 = p.global_position + Vector3.UP * 2.2
		var dist := cam.global_position.distance_to(world)
		var local := cam.global_transform.affine_inverse() * world
		var behind := local.z > -0.1
		var sp := Vector2(local.x, -local.y) * 1000.0 + vp * 0.5 if behind else cam.unproject_position(world)
		var on_screen := not behind and Rect2(Vector2.ZERO, vp).grow(-margin).has_point(sp)
		if p.dead:
			var pulse := 0.6 + 0.4 * sin(_t * 6.0)
			col = Color(1, 0.2, 0.15, pulse)
		if on_screen:
			if p.dead:   # downed teammates are always marked, even through walls
				_canvas.draw_circle(sp, 13.0, Color(0, 0, 0, 0.6))
				_canvas.draw_rect(Rect2(sp - Vector2(3, 9), Vector2(6, 18)), col)
				_canvas.draw_rect(Rect2(sp - Vector2(9, 3), Vector2(18, 6)), col)
				_txt(sp + Vector2(-60, 30), "%s  %dm" % [p.player_name, int(dist)], 15, col, HORIZONTAL_ALIGNMENT_CENTER, 120)
			continue
		# edge arrow
		var c := vp * 0.5
		var dir := (sp - c)
		if dir.length() < 0.01:
			dir = Vector2.DOWN
		dir = dir.normalized()
		var half := c - Vector2(margin, margin)
		var k := minf(absf(half.x / dir.x) if absf(dir.x) > 0.001 else INF, absf(half.y / dir.y) if absf(dir.y) > 0.001 else INF)
		var pos := c + dir * k
		var perp := Vector2(-dir.y, dir.x)
		_canvas.draw_colored_polygon(PackedVector2Array([pos + dir * 16, pos - dir * 8 + perp * 11, pos - dir * 8 - perp * 11]), col)
		_txt(pos - dir * 30 + Vector2(-50, 5), "%s %dm" % [p.player_name, int(dist)], 14, col, HORIZONTAL_ALIGNMENT_CENTER, 100)
