extends Node2D

## A map label is a hit target only when it actually fits. Store screen-space
## rectangles once for drawing and picking; the camera never writes to a frame.
const Lod := preload("res://scripts/rendering/military_token_lod.gd")
const ORDERS := ["固守", "有限推进", "全面推进", "撤回"]
const ACTIVITY := ["待命", "集结", "固守", "推进", "恢复", "失联", "无路", "撤回", "规划", "交战", "补员", "无驻地"]
const GOODS := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
const CAP := 80
const PAPER := Color("f7edd7")
const INK := Color("29231e")
const OXBLOOD := Color("8e3025")
const BRASS := Color("a67d41")
var labels: Array[Dictionary] = []
var selected := 0
var lod := -1
var layouts := 0
var _owner_slot := -1
var _stamp := []
var _tokens := {}
var _groups := {}
var _fronts := {}
var _anchors: Array[Vector2] = []
var _ribbon: Array[Vector2] = []
var _view := Rect2()
var _transform := Transform2D.IDENTITY
var _reference := 0.0
var _wrap := 0.0
var _frame := -1
var covered := {}


func _ready() -> void:
	z_index = 11
	z_as_relative = false


func reset() -> void:
	_stamp.clear()
	covered = {}
	_tokens = {}
	_fronts = {}
	_groups = {}
	_frame = -1
	selected = 0
	labels.clear()
	_anchors.clear()
	_ribbon.clear()
	queue_redraw()


func _columns(data: Dictionary, keys: Array, count: int) -> bool:
	for key in keys:
		if not data.get(key) is PackedInt32Array or data[key].size() != count:
			return false
	return true


func _unpack(feed) -> void:
	covered = {}
	_tokens = {}
	_groups = {}
	_fronts = {}
	var g: Dictionary = feed.corps_map
	var f: Dictionary = feed.front_map
	if not g.get("id") is PackedInt64Array or not f.get("id") is PackedInt64Array:
		return
	var n: int = g.id.size()
	var m: int = f.id.size()
	if not _columns(g, ["cell", "activity", "organization_q16", "supply_q16"], n) \
			or not _columns(f, ["war", "edge", "order", "objective", "priority", "assigned"], m) \
			or not _columns(g, ["offsets"], n + 1) or not g.get("members") is PackedInt64Array \
			or not g.get("name") is PackedStringArray or g.name.size() != n \
			or g.offsets[0] != 0 or g.offsets[n] != g.members.size() or f.get("classes") != GOODS.size():
		return
	for key in ["front", "target", "heads"]:
		if not g.get(key) is PackedInt64Array or g[key].size() != n:
			return
	for key in ["heads", "need", "gap"]:
		if not f.get(key) is PackedInt64Array or f[key].size() != (m if key == "heads" else m * GOODS.size()):
			return
	var known: Dictionary = feed.strategy_cells
	var members := {}
	var seen := {}
	for i in n:
		if g.id[i] <= 0 or seen.has(g.id[i]) or g.activity[i] < 0 or g.activity[i] >= ACTIVITY.size() \
				or g.offsets[i] > g.offsets[i + 1] or g.offsets[i + 1] > g.members.size():
			return
		seen[g.id[i]] = true
		var anchored: bool = g.cell[i] == -1 and g.offsets[i] == g.offsets[i + 1]
		for k in range(g.offsets[i], g.offsets[i + 1]):
			var handle: int = g.members[k]
			if not known.has(handle) or members.has(handle):
				return
			members[handle] = g.id[i]
			anchored = anchored or known[handle] == g.cell[i]
		if not anchored:
			return
	seen.clear()
	var edges := {}
	for i in feed.front_ids.size():
		edges[feed.front_edge_key[i]] = i
	for i in m:
		var index: int = edges.get(f.edge[i], -1)
		if index < 0 or f.id[i] <= 0 or seen.has(f.id[i]) or f.id[i] != feed.front_ids[index] \
				or f.war[i] != feed.front_wars[index] or f.order[i] < 0 or f.order[i] >= ORDERS.size():
			return
		seen[f.id[i]] = true
	_tokens = known
	_groups = g
	_fronts = f


func sync(manager, armies: bool, fronts: bool) -> void:
	var feed = manager._feed
	if feed == null or not feed.ok or feed.player_slot < 0:
		if _frame != -1:
			reset()
		return
	if _owner_slot != feed.player_slot:
		reset()
		_owner_slot = feed.player_slot
	if _frame != feed.revision:
		_frame = feed.revision
		_unpack(feed)
		if selected and (_groups.is_empty() or not selected in _groups.id):
		selected = 0
	var transform := get_global_transform_with_canvas()
	var view := get_viewport_rect()
	var mode: int = manager.token_layer._lod_mode
	var stamp := [_frame, transform, view, mode, armies, fronts, selected]
	if _stamp == stamp:
		return
	_stamp = stamp
	layouts += 1
	_transform = transform
	_view = view.grow(-4)
	_reference = (transform.affine_inverse() * view.get_center()).x
	_wrap = manager._wrap
	lod = mode
	labels = []
	covered = {}
	_anchors.clear()
	_ribbon.clear()
	queue_redraw()
	if _groups.is_empty():
		return
	var chosen := 0
	if armies and selected:
		var index: int = _groups.id.find(selected)
		chosen = _groups.front[index]
		_group(manager, index)
		for k in range(_groups.offsets[index], _groups.offsets[index + 1]):
			var pos := _cell(manager, _tokens[_groups.members[k]])
			if pos.is_finite() and not pos in _anchors:
				_anchors.append(pos)
	if fronts:
		for i in _fronts.id.size():
			_line(manager, i, chosen == _fronts.id[i])
		if chosen:
			var neighbors: PackedInt32Array = manager._map.neighbor_indices_packed()
			for i in feed.front_ids.size():
				var key: int = feed.front_edge_key[i]
				if feed.front_ids[i] == chosen and key >= 0 and key < neighbors.size() and key / 6 < neighbors[key]:
					_ribbon.append(_screen(manager.front_edge_anchor_world(key)))
	if armies:
		for i in _groups.id.size():
			if _groups.id[i] != selected:
				_group(manager, i)


func _screen(point: Vector2) -> Vector2:
	if _wrap > 0.0 and point.is_finite():
		point = HexUtils.nearest_display_world(point, _reference, _wrap)
	return _transform * point


func _cell(manager, cell: int) -> Vector2:
	if cell < 0 or cell >= manager._map.cell_count():
		return Vector2(NAN, NAN)
	return _screen(manager.token_layer._cell_world(cell, _reference))


func _group(manager, i: int) -> void:
	var g := _groups
	var pos := _cell(manager, g.cell[i])
	if not pos.is_finite() or g.heads[i] <= 0:
		return
	var title: String = g.name[i] if g.name[i] else "军团 #%d" % g.id[i]
	if title.length() > 8:
		title = title.left(7) + "…"
	var extra := "%s　%d / %d 人" % [ACTIVITY[g.activity[i]], g.heads[i], g.target[i]]
	if lod == Lod.LOD_AGGREGATE:
		extra = "%s　%d 人" % [ACTIVITY[g.activity[i]], g.heads[i]]
	else:
		extra += "　补给 %d%%" % (g.supply_q16[i] * 100 / 65536)
	if lod == Lod.LOD_FORMATION:
		title += "　组织度 %d%%" % (g.organization_q16[i] * 100 / 65536)
	var before := labels.size()
	_place(pos, title, extra, {"kind": "corps", "id": g.id[i], "cell": g.cell[i]}, g.id[i] == selected, false)
	if lod == Lod.LOD_AGGREGATE and labels.size() > before:
		for k in range(g.offsets[i], g.offsets[i + 1]):
			covered[g.members[k]] = true


func _line(manager, i: int, focus: bool) -> void:
	var f := _fronts
	var pos := _screen(manager.front_edge_anchor_world(f.edge[i]))
	var pick := {"kind": "front", "edge": f.edge[i], "cell": f.edge[i] / 6}
	var alert := ""
	if f.assigned[i] == 0:
		alert = "无人覆盖"
	elif f.heads[i] == 0:
		alert = "等待兵员"
	else:
		for cls in GOODS.size():
			var k := i * GOODS.size() + cls
			if f.gap[k] > 0:
				alert = "%s缺 %d" % [GOODS[cls], f.gap[k]]
				break
	var title := "战线 #%d　%s" % [f.id[i], ORDERS[f.order[i]]]
	var detail := "%d 人　%s" % [f.heads[i], alert if alert else "%d 个军团" % f.assigned[i]]
	_place(pos, title, detail, pick, focus, not alert.is_empty())
	if f.objective[i] >= 0:
		_place(_cell(manager, f.objective[i]), "目标 · 战线 #%d" % f.id[i], "地标 #%d" % f.objective[i], pick, focus, false, true)


func _place(pos: Vector2, title: String, detail: String, pick: Dictionary, focus: bool, alert: bool, flag := false) -> void:
	if not pos.is_finite() or not _view.has_point(pos) or labels.size() >= CAP or _view.size.x < 218:
		return
	var size := Vector2(164 if lod == Lod.LOD_AGGREGATE else 218, 44)
	var margin := 18 if lod == Lod.LOD_AGGREGATE else 42
	var gap := size.y + 7
	var left := -size.x / 2
	var top := -size.y - margin
	var shifts := [Vector2(left, top), Vector2(left, margin), Vector2(left, top - gap),
		Vector2(left, margin + gap), Vector2(left, top - gap * 2), Vector2(left, margin + gap * 2)]
	if flag:
		shifts.push_front(Vector2(28, top))
		shifts.push_front(Vector2(28, margin))
	elif pick.kind == "corps":
		shifts.push_front(Vector2(-size.x - 28, margin))
	for shift in shifts:
		var origin: Vector2 = pos + shift
		origin.x = clampf(origin.x, _view.position.x, maxf(_view.position.x, _view.end.x - size.x))
		var rect := Rect2(origin.round(), size)
		if not _view.encloses(rect):
			continue
		var overlaps := false
		for other in labels:
			if rect.grow(3).intersects(other.rect):
				overlaps = true
				break
		if not overlaps:
			labels.append({"rect": rect, "anchor": pos, "title": title, "detail": detail,
				"pick": pick, "alert": alert, "focus": focus, "flag": flag})
			return


func pick_at(world: Vector2) -> Dictionary:
	if not is_visible_in_tree():
		return {}
	var pos := _transform * world
	for item in labels:
		if item.rect.has_point(pos):
			return item.pick
	return {}


func _draw() -> void:
	if labels.is_empty() and _anchors.is_empty() and _ribbon.is_empty():
		return
	draw_set_transform_matrix(_transform.affine_inverse())
	for point in _ribbon:
		draw_circle(point, 4, BRASS)
	for point in _anchors:
		draw_circle(point, 13, PAPER, false, 3.0, true)
		draw_circle(point, 15, OXBLOOD, false, 1.5, true)
	for item in labels:
		var rect: Rect2 = item.rect
		var anchor: Vector2 = item.anchor
		var color := OXBLOOD if item.alert or item.focus else BRASS
		draw_line(anchor, rect.get_center(), color, 1.5, true)
		if item.flag:
			draw_line(anchor, anchor - Vector2(0, 19), INK, 2)
			draw_colored_polygon(PackedVector2Array([anchor + Vector2(0,-19), anchor + Vector2(14,-15), anchor + Vector2(0,-10)]), OXBLOOD)
		else:
			draw_circle(anchor, 3.5, color)
	for item in labels:
		var rect: Rect2 = item.rect
		var color := OXBLOOD if item.alert or item.focus else BRASS
		draw_rect(Rect2(rect.position + Vector2(2, 3), rect.size), Color(0.08, 0.05, 0.02, 0.35))
		draw_rect(rect, PAPER)
		draw_rect(rect, color, false, 2 if item.focus else 1)
		draw_rect(Rect2(rect.position, Vector2(4, rect.size.y)), color)
		draw_string(UITokens.UI_FONT_BOLD, rect.position + Vector2(10, 17), item.title,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16, 14, INK)
		draw_string(UITokens.UI_FONT, rect.position + Vector2(10, 36), item.detail,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16, 13, OXBLOOD if item.alert else INK)
	draw_set_transform_matrix(Transform2D.IDENTITY)
