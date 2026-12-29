extends DossierChart
class_name TechnologyAvailableList

## 可研究清单的自绘画布：研究中 / 可立即研究（按领域）/ 待生效 三段卡片。
## 只有可见集合变化时重排卡片几何；每日进度只重绘可视区域，不创建节点。
## 清单空时仅展示已出现的研究线索，不泄露未知科技名称、效果或成本。

signal technology_selected(index: int)
signal technology_activated(index: int)
signal show_in_tree_requested(index: int)
signal enqueue_requested(index: int)
signal remove_requested(index: int)

const POINT_SCALE := 1000.0
const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const Art := preload("res://scripts/ui/components/technology_tree_art.gd")
const EffectsLayer := preload("res://scripts/ui/components/technology_effects_layer.gd")
const TechnologyEffectTextScript := preload(
	"res://scripts/ui/components/technology_effect_text.gd")
const DRAG_THRESHOLD := 8.0
const CARD_HEIGHT := 84.0
const CARD_GAP := 8.0
const MIN_CARD_WIDTH := 340.0
const MAX_COLUMNS := 3
const SECTION_HEIGHT := 40.0
const GROUP_HEIGHT := 36.0
const PAD := 14.0
const ACTION_WIDTH := 36.0
const ACTION_HEIGHT := 36.0
const TREE_BUTTON := 32.0

var _definitions: Array = []
var _domains: Array = []
var _era_names: Dictionary = {}
var _research_definition_count := 0
var _states := PackedInt32Array()
var _progress := PackedInt64Array()
var _queue_order: Dictionary = {}
var _eta: Dictionary = {}
var _selected := -1
var _signature := ""
var _researchable_count := 0
var _queued_count := 0
var _pending_count := 0
var _sections: Array = []
var _items: Array = []
var _layout_width := -1.0
var _content_height := 0.0
var _hover_item := -1
var _hover_part := ""
var _press_active := false
var _press_pos := Vector2.ZERO
var _press_dragged := false
var _card_style := StyleBoxFlat.new()
var _button_style := StyleBoxFlat.new()
var _effects: Control
var _compass = null
var _endowment_only := false
var _compass_rev := 0
var _clues := {}
var _filtered_count := 0
var _clue_reader := Callable()
var _clue_evidence_key := 0


func set_clue_reader(reader: Callable, evidence_key: int) -> void:
	_clue_reader = reader
	if _clue_evidence_key != evidence_key:
		_clue_evidence_key = evidence_key
		if not _clues.is_empty():
			_signature = ""


func _ready() -> void:
	_effects = EffectsLayer.new()
	_effects.name = "ResearchEffects"
	add_child(_effects)


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_PASS
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_style.set_corner_radius_all(3)
	_card_style.set_border_width_all(1)
	_card_style.anti_aliasing = true
	_button_style.set_corner_radius_all(3)
	_button_style.set_border_width_all(1)
	_button_style.anti_aliasing = true


func set_catalog(definitions: Array, domains: Array, research_definition_count: int,
		era_names: Dictionary) -> void:
	_definitions = definitions
	_domains = domains
	_era_names = era_names
	_research_definition_count = research_definition_count
	_signature = ""


func patch_states(states: PackedInt32Array, progress: PackedInt64Array) -> void:
	_states = states
	_progress = progress
	_rebuild_if_needed()
	queue_redraw()


func set_queue_info(order: Dictionary, eta: Dictionary) -> void:
	var order_changed := order != _queue_order
	_queue_order = order
	_eta = eta
	if order_changed:
		_signature = ""
		_rebuild_if_needed()
	queue_redraw()


func set_compass(compass, endowment_only: bool) -> void:
	var changed: bool = (_compass != compass) or (_endowment_only != endowment_only)
	_compass = compass
	_endowment_only = endowment_only
	_compass_rev += 1
	if changed:
		_signature = ""
		_rebuild_if_needed()
	queue_redraw()


func select_technology(index: int) -> void:
	if index == _selected:
		return
	_selected = index
	queue_redraw()


func selected_technology() -> int:
	return _selected


func report() -> Dictionary:
	return {
		"count": _researchable_count,
		"queued_count": _queued_count,
		"pending_count": _pending_count,
		"signature": _signature,
		"selected": _selected,
		"card_count": _items.size(),
		"clue_count": _clues.size(),
		"filtered_count": _filtered_count,
		"content_height": _content_height,
	}


func item_rect(index: int) -> Rect2:
	for item in _items:
		if int((item as Dictionary).index) == index:
			return (item as Dictionary).rect
	return Rect2()


func action_rect(card: Rect2) -> Rect2:
	var gap := 22.0 if TouchUI.is_touch() else 16.0
	var aw := 42.0 if TouchUI.is_touch() else ACTION_WIDTH
	var ah := 42.0 if TouchUI.is_touch() else ACTION_HEIGHT
	var tw := 38.0 if TouchUI.is_touch() else TREE_BUTTON
	return Rect2(card.end.x - aw - tw - gap, card.position.y + 8.0, aw, ah)


func tree_rect(card: Rect2) -> Rect2:
	var tw := 38.0 if TouchUI.is_touch() else TREE_BUTTON
	return Rect2(card.end.x - tw - 8.0, card.position.y + 10.0, tw, tw)


func _rebuild_if_needed() -> void:
	var researchable: Array = []
	var queued: Array = []
	var pending: Array = []
	var clues: Array = []
	var filtered := 0
	for domain in range(_domains.size()):
		researchable.append([])
	var limit := mini(_research_definition_count, mini(_states.size(), _definitions.size()))
	var parts := PackedStringArray(["f1" if _endowment_only else "f0"])
	if _endowment_only:
		parts.append(str(_compass_rev))
	for index in range(limit):
		var state := int(_states[index])
		if state < 1 or state > 4:
			continue
		var definition: Dictionary = _definitions[index]
		if _is_application(definition) or bool(definition.get("is_milestone", false)):
			continue
		match state:
			1:
				if not TechnologyTreeView.is_retired_definition(definition):
					clues.append(index)
			2:
				if _endowment_only and _compass != null and not _compass.matches_endowment_or_build(index):
					filtered += 1
					continue
				var domain := _domain_index(definition)
				if domain >= 0 and domain < researchable.size():
					(researchable[domain] as Array).append(index)
			3:
				queued.append(index)
			4:
				pending.append(index)
		parts.append("%d:%d" % [index, state])
	queued.sort_custom(func(a: int, b: int) -> bool:
		var da := _domain_index(_definitions[a])
		var db := _domain_index(_definitions[b])
		if da != db:
			return da < db
		return int(_queue_order.get(a, 99)) < int(_queue_order.get(b, 99)))
	parts.append("filtered=%d" % filtered)
	var signature := ",".join(parts)
	if signature == _signature and is_equal_approx(_layout_width, _span_width()):
		return
	_signature = signature
	_researchable_count = 0
	for group in researchable:
		_researchable_count += (group as Array).size()
	_queued_count = queued.size()
	_pending_count = pending.size()
	_sections = []
	_clues.clear()
	_filtered_count = filtered
	if not queued.is_empty():
		_sections.append({"title": "研究中", "caption": "",
			"groups": [{"domain": -1, "members": queued}]})
	if _researchable_count > 0:
		var groups: Array = []
		for domain in range(researchable.size()):
			if not (researchable[domain] as Array).is_empty():
				groups.append({"domain": domain, "members": researchable[domain]})
		var cap := "已筛契合本国领土或专精路线" if _endowment_only else "加入队列后按研究投入比例推进"
		_sections.append({"title": "可立即研究", "caption": cap,
			"groups": groups})
	if not pending.is_empty():
		_sections.append({"title": "即将完成", "caption": "",
			"groups": [{"domain": -1, "members": pending}]})
	if _sections.is_empty() and filtered == 0 and not clues.is_empty():
		# Only group the published discovery states. The existing detail panel
		# owns the masked conditions and links to prerequisite nodes.
		var groups: Array = []
		for domain in range(_domains.size()):
			var members: Array = []
			for index in clues:
				var definition: Dictionary = _definitions[index]
				if _domain_index(definition) != domain:
					continue
				var hint := _clue_text(index)
				if hint.is_empty():
					continue
				members.append(index)
				var era := String(_era_names.get(definition.get("era_id", ""), ""))
				_clues[index] = {"title": "%s · %s线索 %d" % [era, _domain_name(domain), members.size()], "hint": hint}
				if members.size() == 3:
					break
			if not members.is_empty():
				groups.append({"domain": domain, "members": members})
		if not groups.is_empty():
			_sections.append({"title": "研究线索", "caption": "暂无可研究项目，选择线索查看条件，点击箭头定位前置", "groups": groups})
	_relayout()


func _span_width() -> float:
	var width := size.x
	var scroll := get_parent() as ScrollContainer
	if scroll != null and scroll.size.x > 1.0:
		width = minf(width, scroll.size.x)
	return width


func _get_minimum_size() -> Vector2:
	return Vector2(0.0, _content_height)


func _relayout() -> void:
	_layout_width = _span_width()
	_items.clear()
	var width := maxf(1.0, _layout_width - PAD * 2.0)
	var columns := clampi(int((width + CARD_GAP) / (MIN_CARD_WIDTH + CARD_GAP)), 1, MAX_COLUMNS)
	var card_width := (width - CARD_GAP * float(columns - 1)) / float(columns)
	var y := PAD
	for section_value in _sections:
		var section: Dictionary = section_value
		section["y"] = y
		y += SECTION_HEIGHT
		for group_value in section.groups:
			var group: Dictionary = group_value
			if int(group.domain) >= 0:
				group["y"] = y
				y += GROUP_HEIGHT
			var members: Array = group.members
			for cursor in range(members.size()):
				var column := cursor % columns
				var row := cursor / columns
				var rect := Rect2(PAD + float(column) * (card_width + CARD_GAP),
					y + float(row) * (CARD_HEIGHT + CARD_GAP), card_width, CARD_HEIGHT)
				_items.append({"index": int(members[cursor]), "rect": rect})
			var rows := int(ceil(float(members.size()) / float(columns)))
			y += float(rows) * (CARD_HEIGHT + CARD_GAP)
		y += 6.0
	_content_height = maxf(y + PAD, 120.0)
	if not is_equal_approx(custom_minimum_size.y, _content_height):
		custom_minimum_size = Vector2(0.0, _content_height)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			if not is_equal_approx(_layout_width, _span_width()):
				_relayout()
				queue_redraw()
		NOTIFICATION_MOUSE_EXIT:
			if _hover_item >= 0:
				_hover_item = -1
				_hover_part = ""
				queue_redraw()


func _hit(point: Vector2) -> Array:
	var pad := 6.0 if TouchUI.is_touch() else 2.0
	for item_index in range(_items.size()):
		var rect: Rect2 = (_items[item_index] as Dictionary).rect
		if not rect.has_point(point):
			continue
		var technology := int((_items[item_index] as Dictionary).index)
		var state := int(_states[technology]) if technology < _states.size() else 0
		if state in [2, 3] and action_rect(rect).grow_individual(
				pad, pad, minf(pad, 4.0), pad).has_point(point):
			return [item_index, "action"]
		if tree_rect(rect).grow_individual(
				minf(pad, 4.0), pad, pad, pad).has_point(point):
			return [item_index, "tree"]
		return [item_index, "card"]
	return [-1, ""]


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _press_active and motion.position.distance_to(_press_pos) >= DRAG_THRESHOLD:
			_press_dragged = true
		var hit := _hit(motion.position)
		if int(hit[0]) != _hover_item or String(hit[1]) != _hover_part:
			_hover_item = int(hit[0])
			_hover_part = String(hit[1])
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
				if _hover_item >= 0 else Control.CURSOR_ARROW
			tooltip_text = _tooltip_for(_hover_item, _hover_part)
			if _hover_item >= 0:
				preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(
					self, &"click", StringName("%d_%s" % [_hover_item, _hover_part]))
			queue_redraw()
		return
	if not event is InputEventMouseButton:
		return
	var button := event as InputEventMouseButton
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	if not button.pressed:
		_press_active = false
		_press_dragged = false
		if TouchUI.is_touch() and _hover_item >= 0:
			_hover_item = -1
			_hover_part = ""
			queue_redraw()
		return
	_press_active = true
	_press_pos = button.position
	_press_dragged = false
	var hit := _hit(button.position)
	var item_index := int(hit[0])
	if item_index < 0:
		return
	var technology := int((_items[item_index] as Dictionary).index)
	var state := int(_states[technology]) if technology < _states.size() else 0
	match String(hit[1]):
		"action":
			if state == 2:
				enqueue_requested.emit(technology)
			elif state == 3:
				remove_requested.emit(technology)
		"tree":
			show_in_tree_requested.emit(technology)
		_:
			if button.double_click and state == 1:
				show_in_tree_requested.emit(technology)
			elif button.double_click:
				technology_activated.emit(technology)
			else:
				select_technology(technology)
				technology_selected.emit(technology)
	if not TouchUI.is_touch():
		accept_event()


func _tooltip_for(item_index: int, part: String) -> String:
	if item_index < 0:
		return ""
	var technology := int((_items[item_index] as Dictionary).index)
	var state := int(_states[technology]) if technology < _states.size() else 0
	match part:
		"action":
			return "加入对应领域的研究队列" if state == 2 else "移出研究队列（已投入进度保留）"
		"tree":
			return "在科技树中定位"
	var definition: Dictionary = _definitions[technology]
	if state == 1:
		return String(_clues[technology].hint)
	# 悬停提示也只讲效果：一条一行，不再追加"单击/双击"的操作说明。
	var summary := TechnologyEffectTextScript.summary_text(definition)
	var lines := PackedStringArray()
	if _compass != null:
		var tm: Dictionary = _compass.territory_match(technology)
		if bool(tm.get("territory_known", false)) and bool(tm.get("has_specialization", false)):
			var cnt := int(tm.get("count", 0))
			var focus := String(tm.get("focus_label", "专长地块"))
			lines.append(("· 本国资源分布：%d 格（%s）" if bool(tm.get("resource_only", false))
				else "· 本国契合领土：%d 格（%s）") % [cnt, focus])
		for item in _compass.multiplier_lines(definition, state):
			lines.append("· " + String((item as Dictionary).get("text", "")))
	for chunk in summary.replace("。", "；").split("；", false):
		var text := String(chunk).strip_edges()
		if not text.is_empty():
			lines.append("· " + text)
	var head := String(definition.get("display_name", ""))
	return "%s\n%s" % [head, "\n".join(lines)] if not lines.is_empty() else head


func _visible_rect() -> Rect2:
	var scroll := get_parent() as ScrollContainer
	if scroll == null:
		return Rect2(Vector2.ZERO, size)
	return Rect2(Vector2(0.0, float(scroll.scroll_vertical)), scroll.size)


func _draw() -> void:
	_sync_effects()
	if _sections.is_empty():
		_draw_empty()
		return
	var view := _visible_rect().grow(CARD_HEIGHT)
	for section_value in _sections:
		var section: Dictionary = section_value
		var y := float(section.get("y", 0.0))
		if y + SECTION_HEIGHT >= view.position.y and y <= view.end.y:
			_text(Vector2(PAD, y + 28.0), String(section.title), 28, UITokens.DOSSIER_INK, "serif")
			var title_width := _text_width(String(section.title), 28, "serif")
			var count := 0
			for group in section.groups:
				count += ((group as Dictionary).members as Array).size()
			var caption := String(section.get("caption", "")).strip_edges()
			var summary := "%d 项" % count
			if not caption.is_empty():
				summary += " · %s" % caption
			_text(Vector2(PAD + title_width + 10.0, y + 25.0),
				_fit_text(summary, 15,
					size.x - PAD * 2.0 - title_width - 10.0), 15, UITokens.DOSSIER_INK_MUTED)
			draw_line(Vector2(PAD, y + SECTION_HEIGHT - 6.0),
				Vector2(size.x - PAD, y + SECTION_HEIGHT - 6.0), UITokens.DOSSIER_RULE_STRONG, 1.0)
		for group_value in section.groups:
			var group: Dictionary = group_value
			var domain := int(group.domain)
			if domain < 0 or not group.has("y"):
				continue
			var gy := float(group.y)
			if gy + GROUP_HEIGHT < view.position.y or gy > view.end.y:
				continue
			var accent := _domain_accent(domain)
			var ink := accent.lerp(UITokens.DOSSIER_INK, 0.5)
			_icon(_domain_icon(domain), Rect2(Vector2(PAD, gy + 3.0), Vector2(28.0, 28.0)), ink)
			var label := "%s · %d" % [_domain_name(domain), (group.members as Array).size()]
			_text(Vector2(PAD + 34.0, gy + 24.0), label, 17, ink, "sans_strong")
	for item_index in range(_items.size()):
		var item: Dictionary = _items[item_index]
		var rect: Rect2 = item.rect
		if rect.end.y < view.position.y or rect.position.y > view.end.y:
			continue
		_draw_card(item_index, int(item.index), rect)


func _sync_effects() -> void:
	if _effects == null:
		return
	var items: Array = []
	var view := _visible_rect()
	for value in _items:
		var item: Dictionary = value
		var rect: Rect2 = item.rect
		if not view.grow(CARD_HEIGHT).intersects(rect):
			continue
		var index := int(item.index)
		var definition: Dictionary = _definitions[index]
		var state := int(_states[index]) if index < _states.size() else 0
		items.append({"index": index, "rect": rect,
			"accent": _domain_accent(_domain_index(definition)),
			"fraction": _fraction(index, definition),
			"active": state == 3 and int(_queue_order.get(index, 0)) == 0,
			"track": Rect2(rect.position.x + 14.0, rect.end.y - 6.5,
				rect.size.x - 26.0, 3.0)})
	_effects.view_rect = view
	_effects.set_items(items)
	_effects.patch_states(_states)
	var hover := int((_items[_hover_item] as Dictionary).index) \
		if _hover_item >= 0 and _hover_item < _items.size() else -1
	_effects.set_interaction(_selected, hover)


func _draw_card(item_index: int, technology: int, rect: Rect2) -> void:
	var definition: Dictionary = _definitions[technology]
	var state := int(_states[technology]) if technology < _states.size() else 0
	var domain := _domain_index(definition)
	var accent := _domain_accent(domain)
	var selected := technology == _selected
	var hovered := item_index == _hover_item
	_card_style.bg_color = Color(1.0, 0.985, 0.94, 0.62) if not selected \
		else Color(1.0, 0.97, 0.9, 0.9)
	if hovered and not selected:
		_card_style.bg_color = Color(1.0, 0.985, 0.94, 0.85)
	_card_style.border_color = UITokens.DOSSIER_OXBLOOD if selected \
		else (UITokens.DOSSIER_BRASS if hovered else UITokens.DOSSIER_RULE)
	# Reuse the generated paper plates from the atlas for tactile list cards too.
	if not Art.draw_plate(self, Art.CARD_KNOWN, rect,
			Color(1.0, 0.99, 0.94) if hovered or selected else Color.WHITE):
		draw_style_box(_card_style, rect)
	if selected or hovered:
		draw_rect(rect.grow(-1.0), _card_style.border_color, false, 1.0)
	draw_rect(Rect2(rect.position + Vector2(1.0, 1.0), Vector2(3.0, rect.size.y - 2.0)),
		accent.lerp(UITokens.DOSSIER_INK, 0.15))
	var text_left := rect.position.x + 14.0
	var right_limit := action_rect(rect).position.x - 10.0 if state in [2, 3] \
		else tree_rect(rect).position.x - 10.0
	var name := String(_clues[technology].title) if state == 1 else String(definition.get("display_name", ""))
	_text(Vector2(text_left, rect.position.y + 30.0),
		_fit_text(name, 21, right_limit - text_left, "sans_strong"), 21, UITokens.DOSSIER_INK, "sans_strong")
	var fraction := _fraction(technology, definition)
	var meta := String(_clues[technology].hint) if state == 1 else _meta_text(technology, definition, state, fraction)
	_text(Vector2(text_left, rect.position.y + 62.0),
		_fit_text(meta, 16, rect.end.x - 12.0 - text_left), 16,
		UITokens.DOSSIER_OXBLOOD if state == 3 and int(_queue_order.get(technology, -1)) == 0 \
			else UITokens.DOSSIER_INK_MUTED)
	if state == 3 or (state == 2 and fraction > 0.0) or state == 4:
		var track := Rect2(text_left, rect.end.y - 8.0, rect.end.x - 12.0 - text_left, 3.0)
		_rounded_bar(track, UITokens.DOSSIER_TRACK, 1.5)
		var fill := 1.0 if state == 4 else fraction
		if fill > 0.0:
			_rounded_bar(Rect2(track.position, Vector2(track.size.x * fill, track.size.y)),
				UITokens.DOSSIER_VERDIGRIS if state == 4 else accent.lerp(UITokens.DOSSIER_INK, 0.2),
				1.5)
	if state in [2, 3]:
		_draw_action(rect, state, hovered and _hover_part == "action")
	var tree := tree_rect(rect)
	if hovered and _hover_part == "tree":
		draw_rect(tree, UITokens.DOSSIER_HOVER)
	_icon(&"action.chevron_right", tree.grow(-2.0),
		UITokens.DOSSIER_INK_SOFT if hovered else Color(UITokens.DOSSIER_INK_MUTED, 0.6))


func _draw_action(card: Rect2, state: int, hovered: bool) -> void:
	var rect := action_rect(card)
	var enqueue := state == 2
	if enqueue:
		_button_style.bg_color = UITokens.DOSSIER_OXBLOOD if hovered \
			else Color(UITokens.DOSSIER_OXBLOOD, 0.08)
		_button_style.border_color = UITokens.DOSSIER_OXBLOOD
	else:
		_button_style.bg_color = Color(UITokens.DOSSIER_INK, 0.1) if hovered \
			else Color(0.0, 0.0, 0.0, 0.0)
		_button_style.border_color = UITokens.DOSSIER_RULE
	draw_style_box(_button_style, rect)
	var ink := UITokens.DOSSIER_PAPER if enqueue and hovered \
		else (UITokens.DOSSIER_OXBLOOD if enqueue else UITokens.DOSSIER_INK_SOFT)
	_icon(&"action.add" if enqueue else &"action.close",
		rect.grow(-4.0), ink)


func _clue_text(index: int) -> String:
	# Reuse the detail panel's masked text. Never reveal an undiscovered
	# node's production effects or turn an optional route into a requirement.
	if not _clue_reader.is_valid():
		return "查看前置知识与实践条件"
	var fallback := ""
	for item in _clue_reader.call(index, _states):
		if item.get("met", true) or item.get("skip_clue", false):
			continue
		if item.has("target_index"):
			fallback = "点击查看前置知识，沿箭头追踪研究条件"
		elif item.get("source_kind") == "signal":
			return "可调查 · " + String(item.text).get_slice("阻塞：", 1) if "阻塞：" in item.text else String(item.text)
	return fallback


func _draw_empty() -> void:
	var center := Vector2(size.x * 0.5, minf(size.y * 0.42, 180.0))
	_icon(&"technology.state.locked", Rect2(center - Vector2(14.0, 46.0), Vector2(28.0, 28.0)),
		UITokens.DOSSIER_INK_MUTED)
	var note := "关闭「契合本国禀赋」可查看其余 %d 项" % _filtered_count if _filtered_count > 0 else "暂无研究线索，派队实地调查或通过贸易接触新物资"
	_text(Vector2(PAD, center.y), _fit_text(note, 15, size.x - PAD * 2.0), 15,
		UITokens.DOSSIER_INK_MUTED, "sans", HORIZONTAL_ALIGNMENT_CENTER, size.x - PAD * 2.0)


func _fraction(technology: int, definition: Dictionary) -> float:
	var cost := maxf(1.0, float(definition.get("cost_points_scaled",
		int(definition.get("cost_points", 1)) * POINT_SCALE)))
	var earned := float(_progress[technology]) if technology < _progress.size() else 0.0
	return clampf(earned / cost, 0.0, 1.0)


func _meta_text(technology: int, definition: Dictionary, state: int, fraction: float) -> String:
	# 卡片正文只讲效果：不加时代、成本、路线标签，也不加"作为必要支撑"之类的说明。
	# 成本与路线留在详情面板；这里的空间只够一行，堆得越多截断越难看。
	var summary := TechnologyEffectTextScript.summary_text(definition)
	var parts := PackedStringArray()
	if _compass != null and state == 2:
		var tm: Dictionary = _compass.territory_match(technology)
		if bool(tm.get("territory_known", false)) and bool(tm.get("has_specialization", false)):
			var cnt := int(tm.get("count", 0))
			var resource_only := bool(tm.get("resource_only", false))
			parts.append(("分布 %d 格" % cnt if resource_only else "契合 %d 格" % cnt)
				if cnt > 0 else "本国 0 格")
	match state:
		3:
			var position := int(_queue_order.get(technology, -1))
			var eta := String(_eta.get(technology, ""))
			if position >= 0:
				parts.append("队列第 %d 位" % (position + 1))
			parts.append("%d%%" % int(floor(fraction * 100.0)))
			if not eta.is_empty():
				parts.append(eta)
		4:
			parts.append("已完成")
	if not summary.is_empty():
		parts.append(_compact_effects(summary))
	return " · ".join(parts)


## 卡片只有一行；效果多于两条时只显示前两条，其余交给悬停提示与详情面板。
func _compact_effects(summary: String) -> String:
	var chunks := summary.replace("。", "；").split("；", false)
	var kept := PackedStringArray()
	for chunk in chunks:
		var text := String(chunk).strip_edges()
		if text.is_empty():
			continue
		kept.append(text)
		if kept.size() >= 2:
			break
	var text := "；".join(kept)
	if chunks.size() > kept.size():
		text += "…"
	return text


func _domain_index(definition: Dictionary) -> int:
	var domain_id := String(definition.get("domain_id", ""))
	for index in range(_domains.size()):
		if String((_domains[index] as Dictionary).get("id", "")) == domain_id:
			return index
	return int(definition.get("domain_index", 0))


func _domain_name(domain: int) -> String:
	if domain >= 0 and domain < _domains.size():
		return String((_domains[domain] as Dictionary).get("display_name", ""))
	return ""


func _domain_accent(domain: int) -> Color:
	if domain >= 0 and domain < _domains.size():
		return (_domains[domain] as Dictionary).get("accent", UITokens.DOSSIER_UMBER)
	return UITokens.DOSSIER_UMBER


func _domain_icon(domain: int) -> StringName:
	if domain >= 0 and domain < _domains.size():
		return IconCatalog.technology_domain_semantic(
			String((_domains[domain] as Dictionary).get("id", "")))
	return &""


func _is_application(definition: Dictionary) -> bool:
	return bool(definition.get("is_application", false)) \
		or String(definition.get("anchor_kind", "")) == "application" \
		or String(definition.get("id", "")).begins_with("app.")
