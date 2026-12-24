extends Control
class_name TechnologyTreeView

const TreeDrawing = preload("res://scripts/ui/components/technology_tree_drawing.gd")

signal technology_selected(index: int)
signal technology_activated(index: int)
signal portal_requested(index: int)

const LayoutScript = preload("res://scripts/ui/technology_tree_layout.gd")
const PinchScript = preload("res://scripts/ui/components/technology_tree_pinch.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const VIEW_PADDING := 34.0
const DRAG_THRESHOLD := 8.0
const WHEEL_SCROLL_STEP := 64.0
const NAME_FONT_SIZE := 20
const NAME_FONT_MIN_SIZE := 17
const NARROW_CARD_WIDTH := 150.0
const ERA_FONT_SIZE := 16
const PORTAL_SIZE := Vector2(26.0, 24.0)
const BAND_PAPER_FOCUS := Color(1.0, 0.985, 0.94, 0.46)
const BAND_PAPER_ADJACENT := Color(0.36, 0.25, 0.13, 0.06)
const CARD_PAPER := Color(0.965, 0.925, 0.82, 0.98)
const CARD_PAPER_DIM := Color(0.89, 0.83, 0.70, 0.96)
const CARD_PAPER_UNKNOWN := Color(0.80, 0.75, 0.65, 0.96)
const SELECTED_WALNUT := Color(0.20, 0.105, 0.052, 0.985)
const Art = preload("res://scripts/ui/components/technology_tree_art.gd")
const EffectsLayer := preload("res://scripts/ui/components/technology_effects_layer.gd")
const EMBLEM_DIAMETER := 22.0
const SEAL_DIAMETER := 20.0
const ERA_SCROLL_HEIGHT := 28.0
const LANE_RIBBON_HEIGHT := 19.0
const THREAD_UNDERLAY := Color(0.99, 0.96, 0.88, 0.70)
const STATE_NAMES := ["未知", "已揭示", "可研究", "研究队列", "即将完成", "已掌握"]
const PRESENTED_MIN_STATE := 2

static func presents_state(state: int) -> bool:
	return state >= PRESENTED_MIN_STATE

static func is_retired_definition(definition: Dictionary) -> bool:
	return bool(definition.get("is_milestone", false))


var _accents: Array[Color] = []
var _definitions: Array = []
var _eras: Array = []
var _domains: Array = []
var _visual_edges: Array = []
var _soft_edges: Array = []
var _id_to_index: Dictionary = {}
var _layout: Dictionary = {}
var _layout_baked := false
var _focus_layout: Dictionary = {}
var _parents: Array = []
var _children: Array = []
var _states := PackedInt32Array()
var _progress := PackedInt64Array()
var _visible_nodes := PackedByteArray()
var _known_nodes := PackedByteArray()
var _retired_nodes := PackedByteArray()
var _selected := -1
var _hovered := -1
var _hovered_portal := -1
var _chain_up := {}
var _chain_down := {}
var _domain_id := ""
var _focus_era := 0
var _offset := Vector2.ZERO
var _pinch := PinchScript.new()
var _panning := false
var _press_active := false
var _press_pos := Vector2.ZERO
var _press_dragged := false
var _card_styles: Dictionary = {}
var _name_font: Font = UITokens.font_with_weight(640)
var _visibility_signature := 0
var _portal_slots: Dictionary = {}
var _canvas_key := Vector2i.ZERO
var _focus_active := false
var _effects: Control
var _effect_routes_dirty := true
var _effect_items_dirty := true
var _unknown_summaries: Dictionary = {}
var _era_index_by_id: Dictionary = {}
var _pending_focus_rebuild := false
var _pending_redraw := false


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_CLICK
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_effects = EffectsLayer.new()
	_effects.name = "ResearchEffects"
	add_child(_effects)
	_effects.visibility_changed.connect(_invalidate_effect_items)


func _invalidate_effect_items() -> void:
	_effect_items_dirty = true
	if _effects.is_visible_in_tree():
		queue_redraw()


func set_catalog(definitions: Array, eras: Array, domains: Array,
		visual_edges: Array = []) -> void:
	if not _definitions.is_empty() or definitions.is_empty():
		return
	_definitions = definitions
	_eras = eras
	_domains = domains
	_visual_edges = visual_edges
	_accents.clear()
	for domain in domains:
		_accents.append((domain as Dictionary).get("accent", UITokens.ACCENT))
	_id_to_index.clear()
	for index in range(definitions.size()):
		_id_to_index[String((definitions[index] as Dictionary).get("id", ""))] = index
	_era_index_by_id.clear()
	for era_cursor in range(eras.size()):
		_era_index_by_id[String((eras[era_cursor] as Dictionary).get("id", ""))] = era_cursor
	_layout = LayoutScript.build_topology(definitions, visual_edges, true)
	_layout_baked = false
	_soft_edges = LayoutScript.index_soft_edges(visual_edges,
		_layout.get("index_by_id", _id_to_index))
	_parents = _layout.get("parents", [])
	_children = _layout.get("children", [])
	_visible_nodes.resize(definitions.size())
	_known_nodes.resize(definitions.size())
	_retired_nodes.resize(definitions.size())
	for index in range(definitions.size()):
		_retired_nodes[index] = 1 if is_retired_definition(
			definitions[index] as Dictionary) else 0
	if not definitions.is_empty():
		_domain_id = String((definitions[0] as Dictionary).get("domain_id", ""))


func ensure_full_layout() -> void:
	if _layout_baked or _definitions.is_empty():
		return
	_layout = LayoutScript.build(_definitions, _eras, _domains, _visual_edges, true)
	_layout_baked = bool(_layout.get("ok", false))
	_parents = _layout.get("parents", [])
	_children = _layout.get("children", [])


func activate_focus_drawing() -> void:
	if _focus_active:
		return
	_focus_active = true
	_rebuild_focus()


func patch_states(states: PackedInt32Array, progress: PackedInt64Array) -> void:
	var state_changed := states != _states
	# Keep the comparison baseline independent of caller-owned packed arrays.
	var old_progress := _progress
	if state_changed:
		_effect_routes_dirty = true
		_states = states.duplicate()
	if progress != _progress:
		_progress = progress.duplicate()
	var vis_dirty := false
	if state_changed:
		var signature := _recompute_visibility()
		if signature != _visibility_signature:
			_visibility_signature = signature
			vis_dirty = _focus_active
	if _selected >= 0 and not _is_visible(_selected) and not _focus_contains(_selected):
		_selected = -1
		_chain_up.clear()
		_chain_down.clear()
	if not _focus_active:
		return
	var needs_draw := vis_dirty or state_changed or _progress_dirty_for_draw(old_progress, progress)
	if not is_visible_in_tree():
		if vis_dirty:
			_pending_focus_rebuild = true
		if needs_draw:
			_effect_items_dirty = true
			_pending_redraw = true
		return
	if vis_dirty:
		_pending_focus_rebuild = false
		_rebuild_focus(false)
	if needs_draw:
		_effect_items_dirty = true
		_pending_redraw = false
		queue_redraw()


func set_unknown_condition_summaries(summaries: Dictionary) -> void:
	if summaries == _unknown_summaries:
		return
	_unknown_summaries = summaries
	if _focus_active:
		queue_redraw()


func unknown_summary_of(index: int) -> Dictionary:
	return _unknown_summaries.get(index, {}) as Dictionary


func visible_node_indices() -> PackedInt32Array:
	var out := PackedInt32Array()
	for index in range(_visible_nodes.size()):
		if _visible_nodes[index] != 0:
			out.append(index)
	return out


func set_focus(domain_id: String, era_index: int, preferred_index: int = -1) -> void:
	var turn_page := domain_id != _domain_id or era_index != _focus_era
	_focus_active = true
	if not domain_id.is_empty():
		_domain_id = domain_id
	_focus_era = clampi(era_index, 0, maxi(0, _eras.size() - 1))
	_rebuild_focus()
	if preferred_index >= 0 and _focus_contains(preferred_index):
		select_technology(preferred_index)
	_center_content()
	queue_redraw()
	if turn_page:
		UIAnimation.reveal_technology_page(self)


func focus_domain() -> String:
	return _domain_id


func focus_lane() -> String:
	return _domain_id


func focus_era() -> int:
	return _focus_era


func focus_report() -> Dictionary:
	if _focus_layout.is_empty() and _focus_active:
		_rebuild_focus(false)
	return _focus_layout


func selected_technology() -> int:
	return _selected


func select_technology(index: int) -> void:
	if index < 0 or index >= _definitions.size():
		return
	if not _is_visible(index) and not _focus_contains(index):
		return
	_selected = index
	_rebuild_chains(index)
	_effect_routes_dirty = true
	if _focus_active:
		queue_redraw()


func frame_frontier() -> void:
	_center_content()


func visibility_report() -> Dictionary:
	var visible_count := 0
	var known_count := 0
	var visible_eras := {}
	for index in range(_visible_nodes.size()):
		if _visible_nodes[index] != 0:
			visible_count += 1
			visible_eras[String((_definitions[index] as Dictionary).get("era_id", ""))] = true
		if _known_nodes[index] != 0:
			known_count += 1
	return {
		"total": _definitions.size(),
		"visible": visible_count,
		"known": known_count,
		"visible_bands": visible_eras.size(),
		"total_bands": _eras.size(),
		"bounds": _focus_layout.get("content_rect", Rect2()),
	}


# Full graph data remains available to the detail card and tests. The focused
# geometry is intentionally exposed separately through focus_report().
func layout_report() -> Dictionary:
	ensure_full_layout()
	return _layout


func topology_report() -> Dictionary:
	return {
		"ok": bool(_layout.get("ok", false)),
		"parents": _parents,
		"children": _children,
		"index_by_id": _id_to_index,
	}


func _progress_dirty_for_draw(old_progress: PackedInt64Array,
		new_progress: PackedInt64Array) -> bool:
	if old_progress.size() != new_progress.size():
		return true
	for node_value in _focus_layout.get("nodes", []) as Array:
		var index := int((node_value as Dictionary).get("index", -1))
		var state := _state_of(index)
		if state < 2 or state >= 5:
			continue
		if index < 0 or index >= new_progress.size():
			continue
		if index >= old_progress.size() or old_progress[index] != new_progress[index]:
			return true
	return false


func _recompute_visibility() -> int:
	return TreeDrawing._recompute_visibility(self)


func _rebuild_focus(recenter: bool = true) -> void:
	if not _focus_active or _definitions.is_empty() or _parents.is_empty():
		return
	var previous_offset := _offset
	var had_focus := not _focus_layout.is_empty()
	var canvas := size if size.x >= 1.0 else Vector2(720.0, 480.0)
	_canvas_key = Vector2i(int(canvas.x), int(canvas.y))
	_focus_layout = LayoutScript.build_focus(_definitions, _eras, _domains,
		_visual_edges, _domain_id, _focus_era, _visible_nodes, {
			"ok": true,
			"parents": _parents,
			"children": _children,
		}, canvas, _soft_edges)
	_portal_slots.clear()
	var side_counts := {}
	for cursor in range((_focus_layout.get("portals", []) as Array).size()):
		var portal: Dictionary = (_focus_layout.get("portals", []) as Array)[cursor]
		var owner := int(portal.owner)
		var owner_era := String((_definitions[owner] as Dictionary).get("era_id", "")) \
			if owner >= 0 and owner < _definitions.size() else ""
		var group := "%s:%s" % [String(portal.direction), owner_era]
		_portal_slots[cursor] = int(side_counts.get(group, 0))
		side_counts[group] = int(side_counts.get(group, 0)) + 1
	if recenter or not had_focus:
		_pinch.reset()
		_center_content()
	else:
		_offset = previous_offset
		_clamp_offset()
	queue_redraw()
	_effect_routes_dirty = true
	_effect_items_dirty = true


func _center_content() -> void:
	var bounds: Rect2 = _focus_layout.get("content_rect", Rect2())
	if bounds.size.x <= 0.0 or size.x <= 0.0:
		return
	var z := maxf(_pinch.zoom, 0.01)
	_offset.x = size.x * 0.5 - (bounds.position.x + bounds.size.x * 0.5) * z
	_offset.y = VIEW_PADDING - bounds.position.y * z
	_clamp_offset()


func _state_of(index: int) -> int:
	return int(_states[index]) if index >= 0 and index < _states.size() else 0


func _is_visible(index: int) -> bool:
	return index >= 0 and index < _visible_nodes.size() and _visible_nodes[index] != 0


func _is_known(index: int) -> bool:
	return index >= 0 and index < _known_nodes.size() and _known_nodes[index] != 0


func _focus_contains(index: int) -> bool:
	for node_value in _focus_layout.get("nodes", []) as Array:
		if int((node_value as Dictionary).get("index", -1)) == index:
			return true
	return false


func _rebuild_chains(index: int) -> void:
	_chain_up.clear()
	_chain_down.clear()
	var frontier: Array[int] = [index]
	while not frontier.is_empty():
		var current: int = frontier.pop_back()
		if current < 0 or current >= _parents.size():
			continue
		for parent in _parents[current]:
			if _chain_up.has(parent):
				continue
			_chain_up[parent] = true
			frontier.append(parent)
	if index >= 0 and index < _children.size():
		for child in _children[index]:
			_chain_down[child] = true


func _gui_input(event: InputEvent) -> void:
	var pinch_res: Dictionary = _pinch.handle_input(self, event, _offset)
	if bool(pinch_res.get("cancel_pan", false)):
		_press_active = false
		_panning = false
	if bool(pinch_res.get("handled", false)):
		_offset = pinch_res.get("offset", _offset)
		_clamp_offset()
		if event is InputEventMouse:
			_update_hover((event as InputEventMouse).position)
		accept_event()
		return
	if event is InputEventMouseButton:
		_handle_button(event as InputEventMouseButton)
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _press_active and not _panning \
				and motion.position.distance_to(_press_pos) >= DRAG_THRESHOLD:
			_panning = true
			_press_dragged = true
		if _panning:
			_offset += motion.relative
			_clamp_offset()
			queue_redraw()
			accept_event()
			return
		_update_hover(motion.position)


func _handle_button(event: InputEventMouseButton) -> void:
	if event.pressed and (event.button_index == MOUSE_BUTTON_WHEEL_UP
			or event.button_index == MOUSE_BUTTON_WHEEL_DOWN
			or event.button_index == MOUSE_BUTTON_WHEEL_LEFT
			or event.button_index == MOUSE_BUTTON_WHEEL_RIGHT):
		var factor := event.factor if event.factor > 0.0 else 1.0
		var step := WHEEL_SCROLL_STEP * factor
		var delta := Vector2.ZERO
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				delta = Vector2(step, 0.0) if event.shift_pressed else Vector2(0.0, step)
			MOUSE_BUTTON_WHEEL_DOWN:
				delta = Vector2(-step, 0.0) if event.shift_pressed else Vector2(0.0, -step)
			MOUSE_BUTTON_WHEEL_LEFT:
				delta = Vector2(step, 0.0)
			MOUSE_BUTTON_WHEEL_RIGHT:
				delta = Vector2(-step, 0.0)
		_offset += delta
		_clamp_offset()
		_update_hover(event.position)
		queue_redraw()
		accept_event()
		return
	if event.button_index == MOUSE_BUTTON_MIDDLE:
		_panning = event.pressed
		accept_event()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if not event.pressed:
		_press_active = false
		_panning = false
		_press_dragged = false
		if TouchUI.is_touch() and (_hovered >= 0 or _hovered_portal >= 0):
			_hovered = -1
			_hovered_portal = -1
			queue_redraw()
		return
	var portal := _portal_at(event.position)
	if portal >= 0:
		portal_requested.emit(int((_focus_layout.get("portals", []) as Array)[portal].target))
		accept_event()
		return
	var hit := _node_at(event.position)
	_press_active = true
	_press_pos = event.position
	_press_dragged = false
	_panning = hit < 0
	if hit < 0:
		accept_event()
		return
	if event.double_click and _is_known(hit):
		technology_activated.emit(hit)
	else:
		select_technology(hit)
		technology_selected.emit(hit)
	accept_event()


func _update_hover(position: Vector2) -> void:
	var portal := _portal_at(position)
	var hit := -1 if portal >= 0 else _node_at(position)
	if hit == _hovered and portal == _hovered_portal:
		return
	_hovered = hit
	_hovered_portal = portal
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
		if hit >= 0 or portal >= 0 else Control.CURSOR_ARROW
	if portal >= 0:
		var target := int((_focus_layout.get("portals", []) as Array)[portal].target)
		tooltip_text = _portal_tooltip(target)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(self, &"page", StringName("p_%d" % portal))
	else:
		tooltip_text = _tooltip_for(hit)
		if hit >= 0:
			preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(self, &"click", StringName("n_%d" % hit))
	queue_redraw()


func _tooltip_for(index: int) -> String:
	if index < 0:
		return ""
	if not _is_known(index):
		return TreeDrawing._unknown_tooltip(self, index)
	var definition: Dictionary = _definitions[index]
	return "%s · %s" % [String(definition.get("display_name", "")),
		STATE_NAMES[clampi(_state_of(index), 0, STATE_NAMES.size() - 1)]]


func _portal_tooltip(index: int) -> String:
	if not _is_known(index):
		return "相邻时代的关联科技"
	return "跳转至相邻时代 · %s" % String((_definitions[index] as Dictionary).get(
		"display_name", ""))


func _node_at(position: Vector2) -> int:
	var content := (position - _offset) / maxf(_pinch.zoom, 0.01)
	var nodes: Array = _focus_layout.get("nodes", [])
	for cursor in range(nodes.size() - 1, -1, -1):
		var node: Dictionary = nodes[cursor]
		if (node.rect as Rect2).has_point(content):
			return int(node.index)
	return -1


func _portal_rect(portal: Dictionary, cursor: int = -1) -> Rect2:
	var owner_rect := Rect2()
	for node_value in _focus_layout.get("nodes", []) as Array:
		var node: Dictionary = node_value
		if int(node.index) == int(portal.owner):
			owner_rect = node.rect
			break
	var incoming := String(portal.direction) == "incoming"
	var slot := int(_portal_slots.get(cursor, 0))
	var x := owner_rect.position.x + owner_rect.size.x * 0.5 - PORTAL_SIZE.x * 0.5 \
		+ float(slot % 3 - 1) * (PORTAL_SIZE.x + 3.0)
	var y := owner_rect.position.y - PORTAL_SIZE.y - 4.0 if incoming \
		else owner_rect.end.y + 4.0
	return Rect2(Vector2(x, y), PORTAL_SIZE)


func _portal_at(position: Vector2) -> int:
	var content := (position - _offset) / maxf(_pinch.zoom, 0.01)
	var portals: Array = _focus_layout.get("portals", [])
	var pad := 8.0 if TouchUI.is_touch() else 4.0
	for cursor in range(portals.size() - 1, -1, -1):
		if not _portal_relevant(portals[cursor] as Dictionary):
			continue
		if _portal_rect(portals[cursor], cursor).grow(pad).has_point(content):
			return cursor
	return -1


func _portal_relevant(portal: Dictionary) -> bool:
	return _selected >= 0 and int(portal.get("owner", -1)) == _selected


func _clamp_offset() -> void:
	var bounds: Rect2 = _focus_layout.get("content_rect", Rect2())
	if bounds.size.x <= 0.0:
		return
	var z := maxf(_pinch.zoom, 0.01)
	var pad_x := 0.0 if bool(_focus_layout.get("fits_canvas", false)) else VIEW_PADDING
	var padded := Rect2(bounds.position - Vector2(pad_x, VIEW_PADDING),
		bounds.size + Vector2(pad_x, VIEW_PADDING) * 2.0)
	if padded.size.x * z <= size.x:
		_offset.x = (size.x - padded.size.x * z) * 0.5 - padded.position.x * z
	else:
		_offset.x = clampf(_offset.x, size.x - padded.end.x * z, -padded.position.x * z)
	if padded.size.y * z <= size.y:
		_offset.y = -padded.position.y * z
	else:
		_offset.y = clampf(_offset.y, size.y - padded.end.y * z, -padded.position.y * z)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		if not _focus_active:
			return
		var key := Vector2i(int(size.x), int(size.y))
		if key != _canvas_key and size.x >= 1.0 and size.y >= 1.0:
			# 视口或抽屉变化时保留用户当前缩放倍率与视线偏移，绝不重置 _pinch.zoom。
			_rebuild_focus(false)
		else:
			_clamp_offset()
			queue_redraw()
	elif what == NOTIFICATION_VISIBILITY_CHANGED:
		if _focus_active and is_visible_in_tree():
			if _pending_focus_rebuild:
				_pending_focus_rebuild = false
				_pending_redraw = false
				_rebuild_focus(false)
				queue_redraw()
			elif _pending_redraw:
				_pending_redraw = false
				queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hovered = -1
		_hovered_portal = -1
		if _focus_active:
			queue_redraw()


func _draw() -> void:
	if not _focus_active or _focus_layout.is_empty():
		return
	_sync_effects()
	var z := maxf(_pinch.zoom, 0.01)
	var view_rect := Rect2(-_offset / z, size / z)
	var cull_rect := view_rect.grow(64.0)
	var cull := size.x > 0.0 and size.y > 0.0
	draw_set_transform(_offset, 0.0, Vector2.ONE * z)
	Art.draw_backdrop(self, view_rect, Vector2.ZERO)
	_draw_bands()
	_draw_edges()
	var portals: Array = _focus_layout.get("portals", [])
	for cursor in range(portals.size()):
		var portal: Dictionary = portals[cursor]
		if _portal_relevant(portal):
			if cull and not cull_rect.intersects(_portal_rect(portal, cursor)):
				continue
			_draw_portal(cursor)
	for node_value in _focus_layout.get("nodes", []) as Array:
		var node: Dictionary = node_value
		if cull and not cull_rect.intersects(node.rect as Rect2):
			continue
		_draw_node(node)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _sync_effects() -> void:
	if _effects == null:
		return
	var z := maxf(_pinch.zoom, 0.01)
	_effects.content_offset = _offset
	_effects.content_zoom = z
	_effects.view_rect = Rect2(-_offset / z, size / z)
	# Translation, zoom and hover only change the view and interaction.
	if _effect_items_dirty:
		_rebuild_effect_items()
		_effect_items_dirty = false
	_effects.set_interaction(_selected, _hovered)
	if _effect_routes_dirty:
		var routes: Array = []
		for value in _focus_layout.get("edges", []) as Array:
			var edge: Dictionary = value
			var from := int(edge.from)
			var to := int(edge.to)
			# Hidden/fogged names and their routes never gain animated emphasis.
			if _selected >= 0 and _is_known(from) and _is_known(to) and (
				from == _selected or to == _selected
				or (_chain_up.has(from) and _chain_up.has(to))
				or (_chain_down.has(from) and _chain_down.has(to))):
				routes.append(edge)
		_effects.set_routes(routes)
		_effect_routes_dirty = false


func _rebuild_effect_items() -> void:
	var items: Array = []
	for value in _focus_layout.get("nodes", []) as Array:
		var node: Dictionary = value
		var index := int(node.index)
		var rect: Rect2 = node.rect
		var definition: Dictionary = _definitions[index]
		var cost := maxf(1.0, float(definition.get("cost_points_scaled",
			int(definition.get("cost_points", 1)) * 1000)))
		items.append({"index": index, "rect": rect, "accent": _accent_for(int(node.domain)),
			"active": _state_of(index) == 3,
			"fraction": float(_progress[index]) / cost if index < _progress.size() else 0.0,
			"track": Rect2(rect.position + Vector2(12.0, rect.size.y - 9.0),
				Vector2(rect.size.x - 24.0, 3.0))})
	_effects.set_items(items)
	_effects.patch_states(_states)


func _draw_bands() -> void:
	TreeDrawing._draw_bands(self)


func _draw_edges() -> void:
	TreeDrawing._draw_edges(self)


func _draw_dashed_polyline(points: PackedVector2Array, colour: Color, width: float,
		dash_length: float, gap_length: float) -> void:
	TreeDrawing._draw_dashed_polyline(self, points, colour, width, dash_length, gap_length)


func _draw_portal(cursor: int) -> void:
	TreeDrawing._draw_portal(self, cursor)


func _draw_node(node: Dictionary) -> void:
	TreeDrawing._draw_node(self, node)


func _draw_card_plate(rect: Rect2, domain: int, state: int, known: bool, emphasis: int,
		is_milestone: bool) -> void:
	TreeDrawing._draw_card_plate(self, rect, domain, state, known, emphasis, is_milestone)


func _draw_progress(index: int, rect: Rect2, accent: Color, dim: bool) -> void:
	TreeDrawing._draw_progress(self, index, rect, accent, dim)


func _draw_glyph(semantic: StringName, baseline: Vector2, glyph_size: int,
		colour: Color) -> void:
	TreeDrawing._draw_glyph(self, semantic, baseline, glyph_size, colour)


func _emphasis_for(index: int) -> int:
	var focus := _selected if _selected >= 0 else _hovered
	if focus < 0:
		return 1
	if index == focus:
		return 2
	if _chain_up.has(index) or _chain_down.has(index):
		return 1
	return 0


func _node_text_colour(emphasis: int, muted: bool = false) -> Color:
	if emphasis == 2:
		return Color(UITokens.ARCHIVE_PAPER, 0.82) if muted else UITokens.ARCHIVE_PAPER_LIGHT
	return UITokens.ARCHIVE_INK_MUTED if muted or emphasis == 0 else UITokens.ARCHIVE_INK


func _ellipsize(label: String, available_width: float, font_size: int) -> String:
	if _name_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			font_size).x <= available_width:
		return label
	var out := label
	while out.length() > 1 and _name_font.get_string_size(out + "…",
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > available_width:
		out = out.substr(0, out.length() - 1)
	return out + "…"


func _fitted_name_size(label: String, available_width: float) -> int:
	var font_size := NAME_FONT_SIZE
	while font_size > NAME_FONT_MIN_SIZE and _name_font.get_string_size(
			label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > available_width:
		font_size -= 1
	return font_size


func _state_colour(state: int) -> Color:
	match state:
		2: return UITokens.ARCHIVE_BRASS
		3: return UITokens.WATER.lerp(UITokens.ARCHIVE_INK, 0.30)
		4: return UITokens.WARN.lerp(UITokens.ARCHIVE_INK, 0.18)
		5: return UITokens.GOOD.lerp(UITokens.ARCHIVE_INK, 0.18)
		_: return UITokens.ARCHIVE_INK_MUTED


func _accent_for(domain: int) -> Color:
	return _accents[domain] if domain >= 0 and domain < _accents.size() else UITokens.ACCENT


func _paper_domain_id() -> String:
	if _selected >= 0 and _selected < _definitions.size():
		return String((_definitions[_selected] as Dictionary).get("domain_id", _domain_id))
	return _domain_id

func _domain_index_of(definition: Dictionary) -> int:
	var domain_id := String(definition.get("domain_id", ""))
	for index in range(_domains.size()):
		if String((_domains[index] as Dictionary).get("id", "")) == domain_id:
			return index
	return 0


func _is_application_definition(definition: Dictionary) -> bool:
	return bool(definition.get("is_application", false)) \
		or String(definition.get("anchor_kind", "")) == "application" \
		or String(definition.get("id", "")).begins_with("app.")


func _card_style(domain: int, state: int, known: bool, emphasis: int,
		is_milestone: bool = false) -> StyleBoxFlat:
	var key := "%d:%d:%d:%d:%d" % [domain, state, 1 if known else 0, emphasis,
		1 if is_milestone else 0]
	if _card_styles.has(key):
		return _card_styles[key]
	var accent := UITokens.BRASS_HIGHLIGHT if is_milestone else _accent_for(domain)
	var style := StyleBoxFlat.new()
	style.corner_radius_top_left = UITokens.RADIUS_SM
	style.corner_radius_top_right = UITokens.RADIUS_SM
	style.corner_radius_bottom_left = UITokens.RADIUS_SM
	style.corner_radius_bottom_right = UITokens.RADIUS_SM
	style.border_width_left = 4 if known or is_milestone else 1
	var bw := 2 if emphasis == 2 else 1
	style.border_width_top = bw
	style.border_width_right = bw
	style.border_width_bottom = bw
	var paper := CARD_PAPER.lerp(accent, 0.06 if not is_milestone else 0.10)
	style.bg_color = SELECTED_WALNUT if emphasis == 2 else (
		CARD_PAPER_DIM if emphasis == 0 else paper)
	style.border_color = Color(accent.r, accent.g, accent.b,
		1.0 if emphasis == 2 else (0.88 if is_milestone else (0.68 if emphasis == 1 else 0.34)))
	if not known and not is_milestone:
		style.bg_color = SELECTED_WALNUT if emphasis == 2 else CARD_PAPER_UNKNOWN
		style.border_color = Color(UITokens.ARCHIVE_RULE, 0.92 if emphasis == 2 else 0.48)
	_card_styles[key] = style
	return style


func _era_name(era_index: int) -> String:
	if era_index < 0 or era_index >= _eras.size():
		return ""
	return String((_eras[era_index] as Dictionary).get("display_name", ""))
