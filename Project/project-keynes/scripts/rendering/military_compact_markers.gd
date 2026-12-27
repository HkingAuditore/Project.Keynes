extends RefCounted

## Screen-space corps markers share their geometry with picking and hover.
const Lod := preload("res://scripts/rendering/military_token_lod.gd")
const RADIUS := 22.0
const DELAY := 0.2
var hovered := {}
var elapsed := 0.0
var card_visible := false
var paths: Array[Vector2] = []
var targets: Array[Vector2] = []
var area: Array[Vector2] = []
var _previous_cursor := Input.CURSOR_ARROW
var _owns_cursor := false


func clear_geometry() -> void:
	paths.clear()
	targets.clear()
	area.clear()


func orders(layer, manager, index: int) -> void:
	var groups: Dictionary = layer._groups
	var seen := {}
	for k in range(groups.offsets[index], groups.offsets[index + 1]):
		var handle: int = groups.members[k]
		if manager._layer_visibility.route:
			var start: int = layer._tokens[handle]
			for dest in groups.get("routes", {}).get(handle, []):
				var edge := Vector2i(start, dest)
				if not seen.has(edge):
					layer._link(manager, start, dest, paths)
					seen[edge] = true
				start = dest
		if groups.id[index] != layer.selected or not manager._layer_visibility.area:
			continue
		for cell in groups.get("scouting_areas", {}).get(handle, []):
			var point: Vector2 = layer._cell(manager, cell)
			if point.is_finite() and layer._view.has_point(point):
				area.append(point)
		var target: Vector2 = layer._cell(manager, groups.get("scouting_targets", {}).get(handle, -1))
		if target.is_finite():
			targets.append(target)


func draw_orders(layer) -> void:
	for point in area:
		layer.draw_circle(point, 8, Color("52c8b486"), true, -1, true)
	for point in targets:
		layer.draw_circle(point, 13, Color("ffda71"), false, 3, true)
	for k in range(0, paths.size(), 2):
		var start := paths[k]
		var end := paths[k + 1]
		layer.draw_dashed_line(start, end, Color("ffda71"), 2.5, 6)
		var tip := start.lerp(end, 0.65)
		for angle in [-0.55, 0.55]:
			layer.draw_line(tip, tip - start.direction_to(end).rotated(angle) * 8, Color("ffda71"), 2.5, true)


func place(layer, pos: Vector2, pick: Dictionary, index: int, heads: int, task: String) -> void:
	if not layer._view.has_point(pos):
		return
	var distant: bool = layer.lod == Lod.LOD_AGGREGATE
	var focus: bool = layer.selected == pick.id or pick.id in layer.additional
	var center := pos if distant else pos + Vector2(30, -26)
	var safe: Rect2 = layer._view.grow(-24)
	var nearest := {}
	var offsets := [Vector2.ZERO, Vector2(-48, 0), Vector2(0, 48), Vector2(-48, 48), Vector2(48, 0), Vector2(0, -48)]
	for offset in offsets:
		var pin := (center + Vector2(offset)).clamp(safe.position, safe.end).round()
		var free := true
		for other in layer.labels:
			if other.bounds.grow(RADIUS).has_point(pin):
				if nearest.is_empty():
					nearest = other
				if distant and not focus and not other.focus and other.has("compact") and other.pick.id != pick.id:
					other.stack.append(pick)
					return
				free = false
				break
		if not free:
			continue
		var box := Rect2(pin - Vector2.ONE * RADIUS, Vector2.ONE * RADIUS * 2)
		layer.labels.append({"compact": true, "command_pin": pin, "anchor": pos, "rect": box,
			"bounds": box, "pick": pick, "focus": focus, "flag": false, "index": index,
			"heads": heads, "task": task, "stack": [pick]})
		return
	if not nearest.is_empty():
		nearest.stack.append(pick)


func at(layer, screen: Vector2) -> Dictionary:
	if layer.detailed or not layer.is_visible_in_tree():
		return {}
	for item in layer.labels:
		if item.has("compact") and item.rect.has_point(screen):
			return item
	return {}


func hover(layer, screen: Vector2, delta: float) -> void:
	var item := at(layer, screen) if screen.is_finite() else {}
	var pick: Dictionary = item.get("pick", {})
	if hovered != pick:
		hovered = pick
		elapsed = 0.0
		card_visible = false
		layer._paper_layer.queue_redraw()
		if pick.is_empty():
			release_cursor()
		elif not _owns_cursor:
			_previous_cursor = Input.get_current_cursor_shape()
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
			_owns_cursor = true
	if not pick.is_empty() and not card_visible:
		elapsed += delta
		if elapsed >= DELAY:
			card_visible = true
			layer._paper_layer.queue_redraw()


func release_cursor() -> void:
	if _owns_cursor:
		Input.set_default_cursor_shape(_previous_cursor)
		_owns_cursor = false


func draw(layer) -> void:
	var canvas: Node2D = layer._paper_layer
	var active := {}
	for item in layer.labels:
		if not item.has("compact"):
			continue
		var pin: Vector2 = item.command_pin
		var scout: bool = item.pick.scout
		var color: Color = layer.SCOUT_INK if scout else layer.OXBLOOD
		var distant: bool = layer.lod == Lod.LOD_AGGREGATE
		var radius := 13 if distant else 16
		var hot: bool = item.pick == hovered
		if hot:
			active = item
		canvas.draw_circle(pin + Vector2(1, 2), radius + 1, Color("251a1288"), true, -1, true)
		if item.focus or hot:
			canvas.draw_circle(pin, radius + 3, Color("ffcf62"), true, -1, true)
		canvas.draw_circle(pin, radius, color, true, -1, true)
		canvas.draw_circle(pin, radius - 2, layer.PAPER, true, -1, true)
		var extent := Vector2.ONE * (radius - 4)
		IconCatalog.draw_icon(canvas, &"map.expedition" if scout else &"military.banner", Rect2(pin - extent, extent * 2))
		if not distant or item.stack.size() > 1:
			var text := "×%d" % item.stack.size() if item.stack.size() > 1 else UITokens.format_compact_number_cn(item.heads, 1)
			var width := maxf(22, UITokens.UI_FONT_BOLD.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 8)
			var badge := Rect2(pin + Vector2(-width / 2, 8), Vector2(width, 14))
			canvas.draw_rect(badge, color)
			canvas.draw_string(UITokens.UI_FONT_BOLD, badge.position + Vector2(0, 11), text, HORIZONTAL_ALIGNMENT_CENTER, width, 12, layer.PAPER)
		if layer.lod == Lod.LOD_FORMATION:
			var supply: int = layer._groups.supply_q16[item.index]
			if supply >= 0 and supply < 32768:
				canvas.draw_circle(pin + Vector2(13, -11), 8, Color("ffbd43"), true, -1, true)
				canvas.draw_string(UITokens.UI_FONT_BOLD, pin + Vector2(10, -6), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, layer.INK)
			elif item.task == "行军":
				var arrow := pin + Vector2(13, -11)
				canvas.draw_circle(arrow, 8, layer.PAPER, true, -1, true)
				canvas.draw_line(arrow + Vector2.LEFT * 5, arrow + Vector2.RIGHT * 5, color, 2, true)
				for y in [-4, 4]:
					canvas.draw_line(arrow + Vector2.RIGHT * 5, arrow + Vector2(0, y), color, 2, true)
	if card_visible and not active.is_empty():
		_card(layer, active)


func _card(layer, item: Dictionary) -> void:
	var g: Dictionary = layer._groups
	var i: int = item.index
	var name: String = g.name[i] if g.name[i] else "军团 #%d" % g.id[i]
	var lines := [name.left(12), "兵力 %d / %d 人" % [g.heads[i], g.target[i]],
		"组织度 %d%%" % roundi(g.organization_q16[i] * 100.0 / 65536),
		"补给 %d%%　%s" % [roundi(g.supply_q16[i] * 100.0 / 65536), "侦查中" if item.pick.scout else item.task]]
	if g.get("morale_q16", []).size() == g.id.size():
		lines[2] += "　士气 %d%%" % roundi(g.morale_q16[i] * 100.0 / 65536)
	if item.stack.size() > 1:
		lines.append("附近共 %d 个标记，放大查看" % item.stack.size())
	var size := Vector2(238, 17 + lines.size() * 21)
	var pin: Vector2 = item.command_pin
	var pos := pin + Vector2(32, -size.y / 2)
	if pos.x + size.x + 10 > layer._view.end.x:
		pos.x = pin.x - size.x - 32
	pos = pos.clamp(layer._view.position + Vector2.ONE * 10, layer._view.end - size - Vector2.ONE * 10)
	var canvas: Node2D = layer._paper_layer
	canvas.draw_style_box(layer._shadow, Rect2(pos + Vector2(2, 3), size).grow(9))
	canvas.draw_style_box(layer._paper, Rect2(pos, size).grow(9))
	for n in lines.size():
		canvas.draw_string(UITokens.UI_FONT_BOLD if n == 0 else UITokens.UI_FONT, pos + Vector2(12, 23 + n * 21),
			lines[n], HORIZONTAL_ALIGNMENT_LEFT, size.x - 24, 14, layer.OXBLOOD if n == 0 else layer.INK)
