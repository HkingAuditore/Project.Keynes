extends Node2D

## A map label is a hit target only when it actually fits. Store screen-space
## rectangles once for drawing and picking; the camera never writes to a frame.
const Lod := preload("res://scripts/rendering/military_token_lod.gd")
const Layout := preload("res://scripts/rendering/military_marker_layout.gd")
const ORDERS := ["固守", "有限推进", "全面推进", "撤回"]
const ACTIVITY := ["待命", "集结", "固守", "推进", "恢复", "失联", "无路", "撤回", "规划", "交战", "补员", "无驻地"]
const GOODS := ["口粮", "饲料", "弹药", "燃料", "维护品", "装备"]
const CAP := 80
const COMMAND_RADIUS := 22.0
const SCOUT_INK := Color("22665f")
const PAPER := Color("f7edd7")
const INK := Color("29231e")
const OXBLOOD := Color("8e3025")
const BRASS := Color("a67d41")
static var _vacancy_walls := [
	PackedVector2Array([Vector2(18, 22), Vector2(16, 16), Vector2(18, 13), Vector2(17, 7),
		Vector2(14, 6), Vector2(14, 10), Vector2(11, 10), Vector2(11, 6), Vector2(7, 5), Vector2(8, 22)]),
	PackedVector2Array([Vector2(28, 22), Vector2(30, 16), Vector2(28, 13), Vector2(29, 7),
		Vector2(32, 6), Vector2(32, 10), Vector2(35, 10), Vector2(35, 6), Vector2(39, 5), Vector2(38, 22)]),
]
var labels: Array[Dictionary] = []
var selected := 0
var detailed := false
var markers := preload("res://scripts/rendering/military_compact_markers.gd").new()
var lod := -1
var layouts := 0
var _owner_slot := -1
var _stamp := []
var _source := {}
var _tokens := {}
var _groups := {}
var _fronts := {}
var _line_order := PackedInt32Array()
var _anchors: Array[Vector2] = []
var _ribbon: Array[Vector2] = []
var _links: Array[Vector2] = []
var _shipments: Array[Vector2] = []
var _network := {}
var _view := Rect2()
var _transform := Transform2D.IDENTITY
var _reference := 0.0
var _wrap := 0.0
var _frame := -1
var covered := {}
var single_heads := {}
var _titles := {}
var _details := {}
var text_measures := 0
var _sole := {}
var _placed := {}
var _exhausted := {}
var _paper_layer := Node2D.new()
var _paper := MilitaryPaperStyle.leaf(Color.WHITE, 16)
var _shadow := MilitaryPaperStyle.leaf(Color(0.13, 0.08, 0.04, 0.38), 16)


func _ready() -> void:
	z_index = 11
	z_as_relative = false
	# FogOfWarLayer and FogBlit both composite at 12. Only the observer's
	# private paper labels are UI; anchors, flags and routes stay in the world.
	_paper_layer.z_as_relative = false
	_paper_layer.z_index = 14
	_paper_layer.draw.connect(_draw_paper)
	add_child(_paper_layer)
	UITokens.UI_FONT_BOLD.changed.connect(_invalidate_text)
	UITokens.UI_FONT.changed.connect(_invalidate_text)


func _invalidate_text() -> void:
	_titles.clear()
	_details.clear()
	_stamp.clear()


func _exit_tree() -> void:
	markers.release_cursor()


func reset() -> void:
	markers.clear_geometry()
	markers.hover(self, Vector2.INF, 0.0)
	_invalidate_text()
	_source = {}
	_network = {}
	_links.clear()
	_shipments.clear()
	covered = {}
	single_heads = {}
	_placed.clear()
	_exhausted.clear()
	_tokens = {}
	_fronts = {}
	_groups = {}
	_frame = -1
	selected = 0
	labels.clear()
	_anchors.clear()
	_ribbon.clear()
	queue_redraw()
	_paper_layer.queue_redraw()


func _columns(data: Dictionary, keys: Array, count: int) -> bool:
	for key in keys:
		if not data.get(key) is PackedInt32Array or data[key].size() != count:
			return false
	return true


func _unpack(feed) -> void:
	_tokens = {}
	_groups = {}
	_fronts = {}
	_network = {}
	var g: Dictionary = feed.corps_map
	var f: Dictionary = feed.front_map
	if not g.get("id") is PackedInt64Array or not f.get("id") is PackedInt64Array:
		return
	var n: int = g.id.size()
	var m: int = f.id.size()
	if not _columns(g, ["cell", "activity", "organization_q16", "supply_q16"], n) \
			or not _columns(f, ["war", "edge", "order", "objective", "priority", "assigned", "staff_alert", "supply_alert"], m) \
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
	if m > 0:
		for i in feed.front_ids.size():
			edges[feed.front_edge_key[i]] = i
	for i in m:
		var index: int = edges.get(f.edge[i], -1)
		if index < 0 or f.id[i] <= 0 or seen.has(f.id[i]) or f.id[i] != feed.front_ids[index] \
				or f.war[i] != feed.front_wars[index] or f.order[i] < 0 or f.order[i] >= ORDERS.size():
			return
		if f.staff_alert[i] < 0 or f.staff_alert[i] > 2 or f.supply_alert[i] < 0 or f.supply_alert[i] > 2:
			return
		seen[f.id[i]] = true
	_line_order.clear()
	for level in [2, 1, 0]:
		for i in m:
			if maxi(f.staff_alert[i], f.supply_alert[i]) == level:
				_line_order.append(i)
	_tokens = known
	_sole.clear()
	for i in n:
		var line: int = g.front[i]
		if line:
			_sole[line] = -1 if _sole.has(line) else i
	_groups = g
	_fronts = f
	var net: Dictionary = feed.logistics_map
	if not net.get("cell") is PackedInt32Array or not net.get("from_cell") is PackedInt32Array:
		return
	if not _columns(net, ["depot", "warnings"], net.cell.size()) or not _columns(net, ["to_cell"], net.from_cell.size()) \
			or not _columns(f, ["focus_class"], m):
		return
	for key in ["storage", "handling", "receiving", "capacity", "allocated"]:
		if not net.get(key) is PackedInt64Array or net[key].size() != net.cell.size():
			return
	for key in ["daily", "fulfilled"]:
		if not f.get(key) is PackedInt64Array or f[key].size() != m * GOODS.size():
			return
	for i in m:
		var cls: int = f.focus_class[i]
		if cls < -1 or cls >= GOODS.size() or (cls >= 0 and f.daily[i * GOODS.size() + cls] <= 0):
			return
	_network = net


func sync(manager, armies: bool, fronts: bool, logistics: bool) -> void:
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
		# Publication revision is a read cursor, not geometry. Compare all columns
		# consumed by validation, layout and selection, including the edge identity.
		var source := {"corps_map": feed.corps_map, "front_map": feed.front_map,
			"logistics_map": feed.logistics_map, "strategy_cells": feed.strategy_cells,
			"front_ids": feed.front_ids, "front_edge_key": feed.front_edge_key, "front_wars": feed.front_wars}
		if source != _source:
			_source = source.duplicate(true)
			_unpack(_source)
			_stamp.clear()
	if selected and (_groups.is_empty() or not selected in _groups.id):
		selected = 0
	var transform := get_global_transform_with_canvas()
	var view := get_viewport_rect()
	var mode: int = manager.token_layer._lod_mode
	var stamp := [transform, view, mode, armies, fronts, selected, logistics, manager._wrap, manager._map,
		detailed, manager._layer_visibility.route, manager._layer_visibility.area]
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
	single_heads = {}
	_placed.clear()
	_exhausted.clear()
	_anchors.clear()
	_ribbon.clear()
	queue_redraw()
	_paper_layer.queue_redraw()
	_links.clear()
	_shipments.clear()
	markers.clear_geometry()
	if _groups.is_empty():
		return
	if logistics:
		if not _network.is_empty():
			_logistics(manager)
		return
	fronts = fronts and detailed
	var chosen := 0
	var index: int = _groups.id.find(selected) if armies and selected else -1
	if index >= 0:
		chosen = _groups.front[index]
		for k in range(_groups.offsets[index], _groups.offsets[index + 1]):
			var pos := _cell(manager, _tokens[_groups.members[k]])
			if pos.is_finite() and not pos in _anchors:
				_anchors.append(pos)
	if fronts:
		for i in _line_order:
			if not _fronts.staff_alert[i] and not _fronts.supply_alert[i]:
				break
			_line(manager, i, chosen == _fronts.id[i])
	if index >= 0:
		_group(manager, index)
	if fronts:
		for i in _line_order:
			if not _fronts.staff_alert[i] and not _fronts.supply_alert[i]:
				_line(manager, i, chosen == _fronts.id[i])
		if chosen:
			var neighbors: PackedInt32Array = manager._map.neighbor_indices_packed()
			for i in _source.front_ids.size():
				var key: int = _source.front_edge_key[i]
				if _source.front_ids[i] == chosen and key >= 0 and key < neighbors.size() and key / 6 < neighbors[key]:
					_ribbon.append(_screen(manager.front_edge_anchor_world(key)))
	if armies:
		for i in _groups.id.size():
			if _groups.id[i] != selected:
				_group(manager, i)

	if fronts:
		_finish_lines(manager, chosen)


# Suppress totals only after the alternative label actually fits. Shrinking
# inside the original reservation cannot invalidate another label's hit box.
func _finish_lines(manager, chosen: int) -> void:
	_exhausted.clear() # Shrinking a label can reopen a previously saturated grid.
	for item in labels:
		if not item.has("line_row"):
			continue
		var row: int = item.line_row
		var group: int = _sole.get(_fronts.id[row], -1)
		if _fronts.assigned[row] == 1 and _placed.has(group) and _groups.heads[group] == _fronts.heads[row] \
				and item.anchor.distance_to(_placed[group]) <= 180:
			item.detail = item.issue
			var size := _measure(item.title, item.detail, item.level)
			item.rect = Rect2((item.rect.get_center() - size * 0.5).round(), size)
			item.bounds = Layout.paper(item.rect)
	# One flag per objective cell, not per line. Keep separate line labels and edge picks.
	var targets := {}
	for i in _line_order:
		var cell: int = _fronts.objective[i]
		if cell >= 0 and (not targets.has(cell) or chosen == _fronts.id[i]):
			targets[cell] = i
	for cell in targets:
		var row: int = targets[cell]
		var edge: int = _fronts.edge[row]
		_place(_cell(manager, cell), "战略目标", "", {"kind": "front", "edge": edge, "cell": edge / 6},
			chosen == _fronts.id[row], false, true)


func _link(manager, start: int, end: int, segments: Array[Vector2]) -> void:
	if start == end or start < 0 or end < 0:
		return
	var a := _cell(manager, start)
	var b := _cell(manager, end)
	if not a.is_finite() or not b.is_finite():
		return
	if _wrap > 0:
		var period := _transform.basis_xform(Vector2(_wrap, 0))
		b -= period * roundf((b - a).dot(period) / period.length_squared())
	# Put attachment and shipment on separate tracks when endpoints coincide.
	if is_same(segments, _links):
		var offset := a.direction_to(b).orthogonal() * 5
		a += offset
		b += offset
	if _view.intersects(Rect2(a, b - a).abs().grow(2)):
		segments.append(a)
		segments.append(b)


func _logistics(manager) -> void:
	var f := _fronts
	var net := _network
	var papers := {}
	for i in _line_order:
		var cls: int = f.focus_class[i]
		var detail := "无人覆盖" if f.assigned[i] == 0 else "暂无日需记录"
		var level := maxi(f.staff_alert[i], f.supply_alert[i])
		if cls >= 0:
			var k: int = i * GOODS.size() + cls
			var need: int = f.daily[k]
			var met: int = f.fulfilled[k]
			detail = "%s %s/%s · %d%%" % [GOODS[cls], MilitaryPaperStyle.format_goods(met),
				MilitaryPaperStyle.format_goods(need), met * 100 / need]
		var before := labels.size()
		_place(_screen(manager.front_edge_anchor_world(f.edge[i])), "战线 #%d" % f.id[i], detail,
			{"kind": "supply_front", "edge": f.edge[i]}, false, level > 0, false, level, f.supply_alert[i],
			f.staff_alert[i] == 2 and f.assigned[i] == 0)
		if labels.size() > before:
			papers[f.id[i]] = labels[before]
	for i in net.cell.size():
		var pos := _cell(manager, net.cell[i])
		_link(manager, net.cell[i], net.depot[i], _links)
		var roles := PackedStringArray()
		if net.storage[i]:
			roles.append("仓库")
		if net.handling[i]:
			roles.append("枢纽")
		if net.receiving[i]:
			roles.append("供应站")
		var warning: int = net.warnings[i]
		var title := "·".join(roles)
		for bit in [1, 2, 4, 8]:
			if warning & bit:
				title += " · " + {1: "未接仓", 2: "失修", 4: "缺载运", 8: "满载"}[bit]
		var detail := "装卸 +%d" % net.handling[i] if net.handling[i] else ""
		if net.receiving[i]:
			detail += ("　" if detail else "") + "接收 +%d" % net.receiving[i]
		var capacity: int = net.capacity[i]
		if capacity > 0:
			detail = "运力 %d/%d · %d%%" % [net.allocated[i], capacity, net.allocated[i] * 100 / capacity]
		_place(pos, title, detail, {"kind": "facility"}, false, warning != 0)
	var routes := {}
	for i in net.from_cell.size():
		var route := Vector2i(net.from_cell[i], net.to_cell[i])
		if not routes.has(route):
			routes[route] = true
			_link(manager, route.x, route.y, _shipments)
	for i in _groups.id.size():
		var line: int = _groups.front[i]
		var title: String = _groups.name[i] if _groups.name[i] else "军团 #%d" % _groups.id[i]
		if title.length() > 10:
			title = title.left(9) + "…"
		var detail := "战线 #%d" % line if line else "未派遣"
		detail += " · 补给 %d%%" % (_groups.supply_q16[i] * 100 / 65536)
		var pos := _cell(manager, _groups.cell[i])
		var pick := {"kind": "supply_corps", "id": _groups.id[i]}
		var paired := {}
		if papers.has(line) and pos.is_finite() and _view.has_point(pos) and labels.size() < CAP:
			paired = _beside_front(pos, _measure(title, detail, 0), papers[line])
		_place(pos, title, detail, pick, false, false, false, 0, 0, false, paired)


# Only move the paper, never the published cell. Limit this to nearby
# contacts: distant formations must remain local to their actual position.
func _beside_front(pos: Vector2, size: Vector2, front: Dictionary) -> Dictionary:
	var rect: Rect2 = front.rect
	if pos.distance_squared_to(front.anchor) > 180.0 * 180.0:
		return {}
	var gap := 2 * Layout.BLEED + Layout.SHADOW.x + Layout.PAD + 4
	var left := rect.position.x - size.x - gap
	var right := rect.end.x + gap
	# Opposite flanks keep the two leaders separate at a shared contact.
	for x in ([right, left] if rect.get_center().y < front.anchor.y else [left, right]):
		var origin := Vector2(x, rect.get_center().y - size.y * 0.5)
		var candidate := Layout._try(origin, size, _view, labels, pos, false)
		if candidate.is_empty():
			continue
		var center: Vector2 = candidate.rect.get_center()
		var elbow := Vector2(center.x, pos.y)
		var horizontal := Rect2(pos, elbow - pos).abs().grow(2)
		var vertical := Rect2(elbow, center - elbow).abs().grow(2)
		var distance := center.distance_squared_to(rect.get_center())
		var clear := true
		for other in labels:
			var box: Rect2 = other.bounds
			if box.intersects(horizontal) or box.intersects(vertical) or (
					other.pick.kind == "supply_front" and other.pick.edge != front.pick.edge
					and center.distance_squared_to(other.rect.get_center()) <= distance):
				clear = false
				break
		if clear:
			candidate.elbow = elbow
			return candidate
	return {}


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
	if detailed or g.id[i] == selected:
		markers.orders(self, manager, i)
	var slot: int = g.offsets[i]
	var mission := 0
	if g.has("member_tasks") and slot < g.offsets[i + 1] and g.member_tasks.size() == g.members.size():
		mission = g.member_tasks[slot]
	var task: String = ACTIVITY[g.activity[i]]
	if mission == 3:
		task = "侦查中"
	elif mission == 1 and not g.front[i]:
		task = "行军"
	var pick := {"kind": "corps", "id": g.id[i], "cell": g.cell[i], "scout": mission == 3}
	var pos := _cell(manager, g.cell[i])
	if not pos.is_finite() or g.heads[i] <= 0:
		return
	if not detailed:
		markers.place(self, pos, pick, i, g.heads[i], task)
		for k in range(g.offsets[i], g.offsets[i + 1]):
			covered[g.members[k]] = true
		return
	var title: String = g.name[i] if g.name[i] else "军团 #%d" % g.id[i]
	if title.length() > 8:
		title = title.left(7) + "…"
	var extra := "%s　%d / %d 人" % [task, g.heads[i], g.target[i]]
	if lod == Lod.LOD_AGGREGATE:
		extra = "%s　%d 人" % [task, g.heads[i]]
	else:
		extra += "　补给 %d%%" % (g.supply_q16[i] * 100 / 65536)
	if lod == Lod.LOD_FORMATION:
		title += "　组织度 %d%%" % (g.organization_q16[i] * 100 / 65536)
	var before := labels.size()
	_place(pos, title, extra, pick, g.id[i] == selected, false)
	if labels.size() == before:
		return
	_placed[i] = pos
	if g.offsets[i + 1] == g.offsets[i] + 1:
		single_heads[g.members[g.offsets[i]]] = g.heads[i]
	if lod == Lod.LOD_AGGREGATE or g.has("member_tasks"):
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
	elif f.supply_alert[i] == 2:
		alert = "口粮断供"
	elif f.supply_alert[i] == 1 and not _network.is_empty():
		var cls: int = f.focus_class[i]
		if cls >= 0:
			var k: int = i * GOODS.size() + cls
			alert = "%s实供 %d%%" % [GOODS[cls], f.fulfilled[k] * 100 / f.daily[k]]
	elif f.staff_alert[i] == 1:
		alert = "重度缺编"
	else:
		for cls in GOODS.size():
			var k: int = i * GOODS.size() + cls
			if f.gap[k] > 0:
				alert = "%s缺 %d" % [GOODS[cls], f.gap[k]]
				break
	var title := "战线 #%d　%s" % [f.id[i], ORDERS[f.order[i]]]
	var detail := alert if alert else "%d 个军团" % f.assigned[i]
	if f.heads[i] > 0:
		detail = "%d 人　%s" % [f.heads[i], detail]
	var before := labels.size()
	_place(pos, title, detail, pick, focus, not alert.is_empty(), false, maxi(f.staff_alert[i], f.supply_alert[i]),
		f.supply_alert[i], f.staff_alert[i] == 2 and f.assigned[i] == 0)
	if labels.size() > before:
		labels[before].line_row = i
		labels[before].issue = alert


# Numeric daily flows churn much faster than names. Bound the two fonts
# independently so a run of new quantities cannot evict stable titles.
func _width(cache: Dictionary, font: Font, size: int, text: String) -> float:
	if not cache.has(text):
		if cache.size() >= CAP * 2:
			cache.clear()
		cache[text] = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		text_measures += 1
	return cache[text]


func _measure(title: String, detail: String, level: int) -> Vector2:
	var width := _width(_titles, UITokens.UI_FONT_BOLD, 14, title) + (52 if level else 22)
	if detail:
		width = maxf(width, _width(_details, UITokens.UI_FONT, 13, detail) + 22)
	return Vector2(ceilf(width), 46 if detail else 28)


func _place(pos: Vector2, title: String, detail: String, pick: Dictionary, focus: bool, alert: bool,
		flag := false, level := 0, supply_level := 0, uncovered := false, paired := {}) -> void:
	if not pos.is_finite() or not _view.has_point(pos) or labels.size() >= CAP:
		return
	var item: Dictionary = paired
	if item.is_empty():
		var size := _measure(title, detail, level)
		if pick.kind == "corps":
			size.x = maxf(size.x, ceilf(_width(_titles, UITokens.UI_FONT_BOLD, 14, title)) + 68)
		var margin := 18 if lod == Lod.LOD_AGGREGATE and pick.kind != "corps" else 42
		item = Layout.place(_view, labels, pos, size, margin, flag, pick.kind == "corps",
			level > 0 or (focus and not flag), null, _exhausted)
	if item.is_empty():
		return
	item.merge({"title": title, "detail": detail, "pick": pick, "level": level,
		"alert": alert, "focus": focus, "flag": flag,
		"uncovered": uncovered, "supply_badge": supply_level if supply_level == level else 0})
	if pick.kind == "corps":
		# When formations share a cell, put successive pins along their own leader lines.
		var direction := pos.direction_to(item.rect.get_center())
		for distance in [0.0, 46.0, 92.0]:
			var pin: Vector2 = pos + direction * distance
			if not _view.has_point(pin) or item.bounds.grow(COMMAND_RADIUS).has_point(pin):
				continue
			var free := true
			for other in labels:
				if other.bounds.grow(COMMAND_RADIUS).has_point(pin) or (other.has("command_pin") and pin.distance_to(other.command_pin) < 44.0):
					free = false
					break
			if free:
				item["command_pin"] = pin
				break
	labels.append(item)


func pick_at(world: Vector2) -> Dictionary:
	if not is_visible_in_tree():
		return {}
	var pos := _transform * world
	for item in labels:
		if item.rect.has_point(pos) or (not item.has("compact") and item.pick.kind == "corps" and item.rect.grow(4).has_point(pos)):
			return item.pick
	for item in labels:
		if item.has("command_pin") and pos.distance_to(item.command_pin) <= COMMAND_RADIUS:
			return item.pick
		if item.flag and item.pole.has_point(pos):
			return item.pick
	return {}


# A notched paper pennant, with a light cut edge against dark terrain.
# All ink stays inside Layout.POLE, including the brass pin and the fold.
func _pennant(at: Vector2) -> void:
	draw_line(at + Vector2(0, -1), at + Vector2(0, -19), INK, 3, true)
	draw_line(at + Vector2(-0.5, -2), at + Vector2(-0.5, -18), PAPER, 1, true)
	var face := PackedVector2Array([at + Vector2(1,-19), at + Vector2(7,-18),
		at + Vector2(14,-19), at + Vector2(11,-14), at + Vector2(15,-9),
		at + Vector2(8,-10), at + Vector2(6,-9), at + Vector2(1,-10)])
	draw_colored_polygon(face, OXBLOOD)
	draw_colored_polygon(PackedVector2Array([face[0], face[1], face[7]]), Color("c25536"))
	face.append(face[0])
	draw_polyline(face, PAPER, 1, true)
	draw_circle(at + Vector2(0,-19), 1.5, BRASS, true, -1, true)


# Two torn ramparts with a paper-wide breach, not the narrow crack of a crate.
func _draw_vacancy_badge(pin: Vector2) -> void:
	var screen := _transform.affine_inverse()
	_paper_layer.draw_set_transform_matrix(screen.translated_local(pin))
	for wall in _vacancy_walls:
		_paper_layer.draw_colored_polygon(wall, OXBLOOD)
		MilitaryPaperStyle.wobble_line(_paper_layer, wall[0], wall[9], INK, 1.5, 4, 0.4)
	_paper_layer.draw_set_transform_matrix(screen)


# Use the existing seal footprint. A chipped lid still holds together; a
# ration outage splits the box through the lid and base, even without color.
func _draw_supply_badge(pin: Vector2, level: int) -> void:
	if level == 2:
		_paper_layer.draw_colored_polygon(PackedVector2Array([pin + Vector2(8, 6), pin + Vector2(22, 5),
			pin + Vector2(18, 12), pin + Vector2(21, 14), pin + Vector2(17, 23),
			pin + Vector2(9, 21)]), OXBLOOD)
		_paper_layer.draw_colored_polygon(PackedVector2Array([pin + Vector2(29, 5), pin + Vector2(38, 6),
			pin + Vector2(37, 22), pin + Vector2(23, 23), pin + Vector2(28, 13),
			pin + Vector2(25, 11)]), OXBLOOD)
		MilitaryPaperStyle.wobble_line(_paper_layer, pin + Vector2(11, 11), pin + Vector2(16, 19), PAPER, 1.6, 1, 0.3)
		MilitaryPaperStyle.wobble_line(_paper_layer, pin + Vector2(30, 19), pin + Vector2(35, 11), PAPER, 1.6, 2, 0.3)
	else:
		_paper_layer.draw_colored_polygon(PackedVector2Array([pin + Vector2(8, 6), pin + Vector2(27, 5),
			pin + Vector2(30, 10), pin + Vector2(34, 6), pin + Vector2(38, 6),
			pin + Vector2(37, 22), pin + Vector2(9, 23)]), Color("96620e"))
		MilitaryPaperStyle.wobble_line(_paper_layer, pin + Vector2(12, 11), pin + Vector2(23, 20), PAPER, 1.6)
		MilitaryPaperStyle.wobble_line(_paper_layer, pin + Vector2(23, 20), pin + Vector2(34, 11), PAPER, 1.6)
	MilitaryPaperStyle.wobble_line(_paper_layer, pin + Vector2(9, 9), pin + Vector2(37, 9), PAPER, 1.5, 3, 0.35)


func _draw() -> void:
	if labels.is_empty() and _anchors.is_empty() and _ribbon.is_empty() and _links.is_empty() and _shipments.is_empty() and markers.paths.is_empty() and markers.area.is_empty():
		return
	draw_set_transform_matrix(_transform.affine_inverse())
	markers.draw_orders(self)
	for i in range(0, _links.size(), 2):
		draw_dashed_line(_links[i], _links[i + 1], BRASS, 2, 5)
	for i in range(0, _shipments.size(), 2):
		var a := _shipments[i]
		var b := _shipments[i + 1]
		var dir := a.direction_to(b)
		var mid := (a + b) * 0.5
		draw_line(a, b, Color("22665f"), 2.5, true)
		for side in [-0.55, 0.55]:
			draw_line(mid, mid - dir.rotated(side) * 9, Color("22665f"), 2.5, true)
	for point in _ribbon:
		draw_circle(point, 4, BRASS)
	if not detailed and (labels.is_empty() or labels[0].has("compact")):
		draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	for point in _anchors:
		draw_circle(point, 13, PAPER, false, 3.0, true)
		draw_circle(point, 15, OXBLOOD, false, 1.5, true)
	for item in labels:
		var rect: Rect2 = item.rect
		var anchor: Vector2 = item.anchor
		var color := OXBLOOD if item.alert or item.focus else BRASS
		var bend: Vector2 = item.get("elbow", anchor)
		if bend != anchor:
			MilitaryPaperStyle.wobble_line(self, anchor, bend, color, 1.5)
		MilitaryPaperStyle.wobble_line(self, bend, bend.clamp(rect.position, rect.end), color, 1.5)
		if item.flag:
			if item.target != anchor:
				draw_line(item.target, anchor, color, 1.5, true)
			_pennant(anchor)
		else:
			draw_circle(anchor, 3.5, color)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_command_pin(pin: Vector2, scout: bool, focus: bool) -> void:
	var ink := SCOUT_INK if scout else OXBLOOD
	_paper_layer.draw_circle(pin + Vector2(1, 3), 20, Color(0.12, 0.07, 0.02, 0.55), true, -1, true)
	_paper_layer.draw_circle(pin, 20, Color("ffcf62") if focus else BRASS, true, -1, true)
	_paper_layer.draw_circle(pin, 18, ink, true, -1, true)
	_paper_layer.draw_circle(pin, 15, PAPER, true, -1, true)
	IconCatalog.draw_icon(_paper_layer, &"map.expedition" if scout else &"military.banner", Rect2(pin - Vector2(13, 13), Vector2(26, 26)))


func _draw_paper() -> void:
	if labels.is_empty():
		return
	_paper_layer.draw_set_transform_matrix(_transform.affine_inverse())
	if labels[0].has("compact"):
		markers.draw(self)
		_paper_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
		return
	for item in labels:
		if item.has("command_pin"):
			_draw_command_pin(item.command_pin, item.pick.get("scout", false), item.focus)
	for item in labels:
		var rect: Rect2 = item.rect
		var color := OXBLOOD if item.alert or item.focus else BRASS
		_paper_layer.draw_style_box(_shadow, Rect2(rect.position + Layout.SHADOW, rect.size).grow(Layout.BLEED))
		_paper_layer.draw_style_box(_paper, rect.grow(Layout.BLEED))
		if item.focus:
			MilitaryPaperStyle.wobble_line(_paper_layer, rect.position + Vector2(5, 4), Vector2(rect.end.x - 5, rect.position.y + 4), color, 2)
		var inset := 10
		if item.pick.kind == "corps":
			var action := Rect2(rect.end.x - 45, rect.position.y + 3, 40, 20)
			var ink := SCOUT_INK if item.pick.get("scout", false) else OXBLOOD
			MilitaryPaperStyle.paper_bar(_paper_layer, action, ink, 0, 3)
			_paper_layer.draw_string(UITokens.UI_FONT_BOLD, action.position + Vector2(0, 15), "指挥",
				HORIZONTAL_ALIGNMENT_CENTER, action.size.x, 13, PAPER)
		elif item.uncovered:
			_draw_vacancy_badge(rect.position)
			inset = 42
		elif item.supply_badge:
			_draw_supply_badge(rect.position, item.supply_badge)
			inset = 42
		elif item.level:
			var badge := OXBLOOD if item.level == 2 else Color("855810")
			var pin := rect.position
			_paper_layer.draw_colored_polygon(PackedVector2Array([pin + Vector2(7, 5), pin + Vector2(39, 4),
				pin + Vector2(38, 11), pin + Vector2(39, 21), pin + Vector2(24, 23),
				pin + Vector2(17, 22), pin + Vector2(7, 23), pin + Vector2(8, 15)]), badge)
			_paper_layer.draw_string(UITokens.UI_FONT_BOLD, rect.position + Vector2(10, 18), "严重" if item.level == 2 else "警告",
				HORIZONTAL_ALIGNMENT_LEFT, 28, 12, PAPER)
			inset = 42
		_paper_layer.draw_string(UITokens.UI_FONT_BOLD, rect.position + Vector2(inset, 19), item.title,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - inset - 6, 14, INK)
		if not item.detail:
			continue
		_paper_layer.draw_string(UITokens.UI_FONT, rect.position + Vector2(10, 36), item.detail,
			HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16, 13, OXBLOOD if item.alert else INK)
	_paper_layer.draw_set_transform_matrix(Transform2D.IDENTITY)
