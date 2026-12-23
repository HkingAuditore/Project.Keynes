extends DossierChart
class_name TechnologyOverviewView

## 科技总览：领域 × 时代的掌握度账表。每格只统计已呈现（state ≥ 2）的科技，
## 用堆叠条区分已掌握 / 研究中 / 可研究，未发现的科技不计入、不泄露数量。

signal cell_activated(domain_id: String, era_index: int, technology_index: int)

const Art = preload("res://scripts/ui/components/technology_tree_art.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTapGuard = preload("res://scripts/ui/components/touch_tap_guard.gd")
const HEADER_HEIGHT := 36.0
const MIN_ROW_HEIGHT := 44.0
const MAX_ROW_HEIGHT := 64.0
const MIN_LABEL_WIDTH := 112.0
const MAX_LABEL_WIDTH := 180.0
const MIN_CELL_WIDTH := 64.0
const CELL_GAP := 4.0
const BAR_HEIGHT := 6.0
const EMBLEM_DIAMETER := 28.0

var _definitions: Array = []
var _eras: Array = []
var _domains: Array = []
var _states := PackedInt32Array()
var _cells: Array[Dictionary] = []
var _visible_eras: Array[int] = []
var _row_totals: Array = []
var _hovered := -1
var _reveal_signature := 0
var _state_signature := 0
var _cell_style: StyleBoxFlat
var _scroll_x := 0.0
var _pressing := false
var _press_pos := Vector2.ZERO
var _press_scroll_x := 0.0
var _dragged := false
var _press_hit := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	focus_mode = Control.FOCUS_CLICK
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_END
	_fit_content_height()


func set_catalog(definitions: Array, eras: Array, domains: Array) -> void:
	if not _definitions.is_empty():
		return
	_definitions = definitions
	_eras = eras
	_domains = domains
	_fit_content_height()
	queue_redraw()


func _fit_content_height() -> void:
	var rows := maxi(1, _domains.size())
	custom_minimum_size.y = HEADER_HEIGHT + float(rows) * MAX_ROW_HEIGHT + 8.0


func patch_states(states: PackedInt32Array) -> void:
	var state_signature := hash(states)
	if state_signature == _state_signature and not _cells.is_empty():
		return
	_state_signature = state_signature
	_states = states
	var signature := 17
	for state in states:
		signature = int((signature * 31 + (1 if TechnologyTreeView.presents_state(int(state)) else 0)) & 0x7fffffff)
	if signature != _reveal_signature:
		_reveal_signature = signature
		_rebuild_cells()
	else:
		_recount()
	_scroll_x = clampf(_scroll_x, 0.0, _max_scroll_x())
	queue_redraw()


func overview_report() -> Dictionary:
	var visible_domains := {}
	var visible_eras := {}
	for cell in _cells:
		visible_domains[String(cell.domain_id)] = true
		visible_eras[int(cell.era_index)] = true
	return {
		"cells": _cells.size(),
		"visible_domains": visible_domains.size(),
		"visible_lanes": visible_domains.size(),
		"visible_eras": visible_eras.size(),
	}


## 测试用：某格的统计 {owned, active, available, total}。
func cell_counts(domain_id: String, era_index: int) -> Dictionary:
	for cell in _cells:
		if String(cell.domain_id) == domain_id and int(cell.era_index) == era_index:
			return (cell.counts as Dictionary).duplicate()
	return {}


func _label_width() -> float:
	return clampf(size.x * 0.16, MIN_LABEL_WIDTH, MAX_LABEL_WIDTH)


func _row_height() -> float:
	var rows := maxf(1.0, float(_domains.size()))
	return clampf((size.y - HEADER_HEIGHT - 4.0) / rows, MIN_ROW_HEIGHT, MAX_ROW_HEIGHT)


func _cell_width() -> float:
	return maxf(MIN_CELL_WIDTH,
		(size.x - _label_width()) / maxf(1.0, float(_visible_eras.size())))


func _max_scroll_x() -> float:
	var content_width := float(_visible_eras.size()) * _cell_width()
	var viewport_width := maxf(1.0, size.x - _label_width())
	return maxf(0.0, content_width - viewport_width)


func _set_scroll_x(value: float) -> void:
	var clamped := clampf(value, 0.0, _max_scroll_x())
	if absf(clamped - _scroll_x) > 0.25:
		_scroll_x = clamped
		queue_redraw()


func _rebuild_cells() -> void:
	_cells.clear()
	_visible_eras.clear()
	var era_lookup := {}
	for index in range(_eras.size()):
		era_lookup[String((_eras[index] as Dictionary).get("id", ""))] = index
	var buckets := {}
	for technology in range(_definitions.size()):
		if not TechnologyTreeView.presents_state(_state_of(technology)):
			continue
		var definition: Dictionary = _definitions[technology]
		# Retired era milestones are internal tokens; they never count as research.
		if TechnologyTreeView.is_retired_definition(definition):
			continue
		var era_index := int(era_lookup.get(String(definition.get("era_id", "")), -1))
		if era_index < 0:
			continue
		if era_index not in _visible_eras:
			_visible_eras.append(era_index)
		var key := "%s|%d" % [String(definition.get("domain_id", "")), era_index]
		if not buckets.has(key):
			var bucket: Array[int] = []
			buckets[key] = bucket
		(buckets[key] as Array[int]).append(technology)
	_visible_eras.sort()
	var label_width := _label_width()
	var row_height := _row_height()
	var cell_width := _cell_width()
	for row in range(_domains.size()):
		var domain_id := String((_domains[row] as Dictionary).get("id", ""))
		for era_column in range(_visible_eras.size()):
			var era_index := _visible_eras[era_column]
			var key := "%s|%d" % [domain_id, era_index]
			if not buckets.has(key):
				continue
			var candidates: Array[int] = buckets[key]
			_cells.append({
				"domain_id": domain_id,
				"domain_row": row,
				"era_index": era_index,
				"era_column": era_column,
				"technologies": candidates,
				"technology": candidates[0],
				"counts": {},
				"rect": Rect2(Vector2(label_width + era_column * cell_width,
					HEADER_HEIGHT + row * row_height),
					Vector2(cell_width - CELL_GAP, row_height - CELL_GAP)),
			})
	_recount()
	_scroll_x = clampf(_scroll_x, 0.0, _max_scroll_x())


func _recount() -> void:
	_row_totals.clear()
	for _row in range(_domains.size()):
		_row_totals.append({"owned": 0, "total": 0})
	for cell in _cells:
		var counts := {"owned": 0, "active": 0, "available": 0, "total": 0}
		for technology in cell.technologies:
			match _state_of(int(technology)):
				5: counts.owned += 1
				3, 4: counts.active += 1
				2: counts.available += 1
			counts.total += 1
		cell.counts = counts
		cell.technology = _preferred(cell.technologies)
		var totals: Dictionary = _row_totals[int(cell.domain_row)]
		totals.owned += int(counts.owned)
		totals.total += int(counts.total)


func _preferred(candidates: Array[int]) -> int:
	var best := candidates[0]
	for technology in candidates:
		var state := _state_of(technology)
		var best_state := _state_of(best)
		if _priority(state) > _priority(best_state) \
				or (_priority(state) == _priority(best_state) and technology < best):
			best = technology
	return best


func _priority(state: int) -> int:
	match state:
		3, 4: return 4
		2: return 3
		1: return 2
		5: return 1
		_: return 0


func _state_of(index: int) -> int:
	return int(_states[index]) if index >= 0 and index < _states.size() else 0


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _pressing and _max_scroll_x() > 0.5:
			var delta_x := motion.position.x - _press_pos.x
			if absf(delta_x) >= TouchTapGuard.drag_threshold_px() or _dragged:
				_dragged = true
				_set_scroll_x(_press_scroll_x - delta_x)
				accept_event()
				return
		var hit := _cell_at(motion.position)
		if hit != _hovered:
			_hovered = hit
			tooltip_text = _tooltip_for(hit)
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hit >= 0 \
				else Control.CURSOR_ARROW
			if hit >= 0:
				preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(self, &"click", StringName("ov_%d" % hit))
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.pressed and _max_scroll_x() > 0.5:
			if button.button_index == MOUSE_BUTTON_WHEEL_RIGHT or button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_set_scroll_x(_scroll_x + _cell_width() * 0.75)
				accept_event()
				return
			if button.button_index == MOUSE_BUTTON_WHEEL_LEFT or button.button_index == MOUSE_BUTTON_WHEEL_UP:
				_set_scroll_x(_scroll_x - _cell_width() * 0.75)
				accept_event()
				return
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		var use_release_tap := TouchUI.is_touch() or _max_scroll_x() > 0.5
		if button.pressed:
			var hit := _cell_at(button.position)
			if not use_release_tap:
				if hit < 0:
					return
				var cell: Dictionary = _cells[hit]
				cell_activated.emit(String(cell.domain_id), int(cell.era_index), int(cell.technology))
				accept_event()
				return
			_pressing = true
			_press_pos = button.position
			_press_scroll_x = _scroll_x
			_dragged = false
			_press_hit = hit
			if hit >= 0:
				_hovered = hit
				queue_redraw()
			return
		var was_tap := _pressing and not _dragged
		var target_hit := _press_hit
		_pressing = false
		_dragged = false
		_press_hit = -1
		if TouchUI.is_touch() and _hovered >= 0:
			_hovered = -1
			queue_redraw()
		if use_release_tap and was_tap and target_hit >= 0 and target_hit < _cells.size():
			var cell: Dictionary = _cells[target_hit]
			cell_activated.emit(String(cell.domain_id), int(cell.era_index), int(cell.technology))
			accept_event()


func _cell_at(position: Vector2) -> int:
	if position.x < _label_width():
		return -1
	var content_pos := position + Vector2(_scroll_x, 0.0)
	for index in range(_cells.size() - 1, -1, -1):
		if (_cells[index].rect as Rect2).has_point(content_pos):
			return index
	return -1


func _tooltip_for(index: int) -> String:
	if index < 0:
		return ""
	var cell: Dictionary = _cells[index]
	var counts: Dictionary = cell.counts
	var domain: Dictionary = _domains[int(cell.domain_row)]
	var era: Dictionary = _eras[int(cell.era_index)]
	var lines := PackedStringArray([
		"%s · %s" % [String(domain.get("display_name", "")), String(era.get("display_name", ""))],
		"已掌握 %d · 研究中 %d · 可研究 %d" % [int(counts.owned), int(counts.active),
			int(counts.available)],
		"点击在科技树中查看「%s」" % String((_definitions[int(cell.technology)] as Dictionary).get(
			"display_name", "")),
	])
	return "\n".join(lines)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_rebuild_cells()
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		if _hovered >= 0:
			_hovered = -1
			queue_redraw()


func _draw() -> void:
	if _definitions.is_empty():
		return
	var label_width := _label_width()
	var row_height := _row_height()
	var cell_width := _cell_width()
	var grid_bottom := HEADER_HEIGHT + row_height * float(_domains.size())
	Art.draw_backdrop(self, Rect2(Vector2.ZERO, size), Vector2.ZERO)
	# Era columns: each title on its own small handscroll, current-era column
	# (latest visible) emphasised so the frontier reads at a glance.
	var frontier_column := _visible_eras.size() - 1
	for era_column in range(_visible_eras.size()):
		var era_index := _visible_eras[era_column]
		var x := label_width + era_column * cell_width - _scroll_x
		if x + cell_width < label_width or x > size.x:
			continue
		var frontier := era_column == frontier_column
		var title := _fit_text(String((_eras[era_index] as Dictionary).get(
			"display_name", "")), 13, cell_width - 24.0, "sans_strong")
		var scroll := Rect2(Vector2(x, 3.0), Vector2(cell_width - CELL_GAP, 26.0))
		var scrolled := Art.draw_plate(self, Art.ERA_SCROLL, scroll,
			Color.WHITE if frontier else Color(0.93, 0.90, 0.83, 0.85), false)
		var title_w := _text_width(title, 13, "sans_strong")
		_text(Vector2(scroll.position.x + scroll.size.x * 0.5 - title_w * 0.5, 21.0)
			if scrolled else Vector2(x + 6.0, 20.0), title, 13,
			UITokens.DOSSIER_INK if frontier else UITokens.DOSSIER_INK_SOFT, "sans_strong")
		if era_column > 0 and x - CELL_GAP * 0.5 >= label_width:
			draw_line(Vector2(x - CELL_GAP * 0.5, HEADER_HEIGHT - 2.0),
				Vector2(x - CELL_GAP * 0.5, grid_bottom), UITokens.DOSSIER_RULE, 1.0)
	for index in range(_cells.size()):
		_draw_cell(index, label_width)
	# Paint sticky left domain column over any horizontally scrolled era cells.
	Art.draw_backdrop(self, Rect2(Vector2.ZERO, Vector2(label_width, size.y)), Vector2.ZERO)
	draw_line(Vector2(label_width - 1.0, 0.0), Vector2(label_width - 1.0, grid_bottom),
		UITokens.DOSSIER_RULE_STRONG if _scroll_x > 1.0 else UITokens.DOSSIER_RULE, 1.0)
	draw_line(Vector2(0.0, HEADER_HEIGHT - 4.0), Vector2(size.x, HEADER_HEIGHT - 4.0),
		UITokens.DOSSIER_RULE_STRONG, 1.0)
	if _max_scroll_x() > 1.0:
		var track_w := maxf(24.0, size.x - label_width - 12.0)
		var thumb_ratio := clampf((size.x - label_width) / maxf(1.0, float(_visible_eras.size()) * cell_width), 0.12, 1.0)
		var thumb_w := track_w * thumb_ratio
		var thumb_x := label_width + 6.0 + (track_w - thumb_w) * (_scroll_x / _max_scroll_x())
		draw_rect(Rect2(label_width + 6.0, size.y - 6.0, track_w, 3.0), UITokens.DOSSIER_TRACK, true)
		draw_rect(Rect2(thumb_x, size.y - 6.0, thumb_w, 3.0), UITokens.DOSSIER_BRASS, true)
	for row in range(_domains.size()):
		var domain: Dictionary = _domains[row]
		var accent: Color = domain.get("accent", UITokens.DOSSIER_INK_SOFT)
		var y := HEADER_HEIGHT + float(row) * row_height
		var emblem_center := Vector2(4.0 + EMBLEM_DIAMETER * 0.5, y + row_height * 0.5 - 1.0)
		var text_x := 6.0 + EMBLEM_DIAMETER + 6.0
		if not Art.draw_icon(self, Art.domain_emblem(String(domain.get("id", ""))),
				emblem_center, EMBLEM_DIAMETER):
			_icon(IconCatalog.technology_domain_semantic(String(domain.get("id", ""))),
				Rect2(Vector2(6.0, y + row_height * 0.5 - 17.0), Vector2(16.0, 16.0)),
				accent.lerp(UITokens.DOSSIER_INK, 0.35))
			text_x = 28.0
		_text(Vector2(text_x, y + row_height * 0.5 - 4.0), _fit_text(String(domain.get(
			"display_name", domain.get("id", ""))), 15, label_width - text_x - 8.0, "sans_strong"), 15,
			accent.lerp(UITokens.DOSSIER_INK, 0.6), "sans_strong")
		if row < _row_totals.size():
			var totals: Dictionary = _row_totals[row]
			_text(Vector2(text_x, y + row_height * 0.5 + 12.0), _fit_text("已掌握 %d / %d" % [
				int(totals.owned), int(totals.total)], 11, label_width - text_x - 8.0), 11,
				UITokens.DOSSIER_INK_MUTED)
			# Row mastery as a thin ink rule under the label (whole-domain share).
			var share := float(totals.owned) / maxf(1.0, float(totals.total))
			var track := Rect2(Vector2(text_x, y + row_height * 0.5 + 17.0),
				Vector2(maxf(0.0, label_width - text_x - 14.0), 2.0))
			draw_rect(track, UITokens.DOSSIER_TRACK, true)
			draw_rect(Rect2(track.position, Vector2(track.size.x * share, track.size.y)),
				Color(accent.lerp(UITokens.DOSSIER_INK, 0.25), 0.9), true)
		draw_line(Vector2(0.0, y + row_height - CELL_GAP * 0.5),
			Vector2(size.x, y + row_height - CELL_GAP * 0.5), UITokens.DOSSIER_RULE, 1.0)


func _draw_cell(index: int, label_width: float) -> void:
	var cell: Dictionary = _cells[index]
	var rect: Rect2 = cell.rect
	rect.position.x -= _scroll_x
	if rect.end.x <= label_width or rect.position.x >= size.x:
		return
	var counts: Dictionary = cell.counts
	var hover := index == _hovered
	var domain: Dictionary = _domains[int(cell.domain_row)]
	var accent: Color = domain.get("accent", UITokens.DOSSIER_INK_SOFT)
	var total := maxi(1, int(counts.total))
	var mastered := int(counts.owned) == int(counts.total)
	# Paper plate: bright for live work, settled tan once the cell is mastered,
	# brass milestone frame on hover.
	var plate := Art.CARD_MILESTONE if hover else Art.CARD_KNOWN
	var tint := Color(0.94, 0.90, 0.82) if mastered and not hover else Color.WHITE
	if not Art.draw_plate(self, plate, rect, tint, false):
		if _cell_style == null:
			_cell_style = StyleBoxFlat.new()
			_cell_style.anti_aliasing = true
			_cell_style.set_corner_radius_all(3)
			_cell_style.set_border_width_all(1)
		_cell_style.bg_color = UITokens.DOSSIER_HOVER if hover \
			else (Color(UITokens.DOSSIER_PAPER_DEEP, 0.55) if mastered else UITokens.DOSSIER_PAPER)
		_cell_style.border_color = UITokens.DOSSIER_BRASS if hover else UITokens.DOSSIER_RULE
		draw_style_box(_cell_style, rect)
	draw_rect(Rect2(rect.position + Vector2(5.0, 7.0), Vector2(3.0, rect.size.y - 14.0)),
		Color(accent, 0.90 if int(counts.active) > 0 else 0.50))
	var inner_x := rect.position.x + 13.0
	var inner_w := rect.size.x - 24.0
	var compact := rect.size.x < 96.0
	var head := ("%d/%d" if compact else "已掌握 %d / %d") % [int(counts.owned), int(counts.total)]
	_text(Vector2(inner_x, rect.position.y + 18.0), _fit_text(head, 12, inner_w, "sans_strong"),
		12, UITokens.DOSSIER_INK if not mastered else UITokens.DOSSIER_INK_SOFT, "sans_strong")
	if mastered and not compact:
		# Seal stays in the top-right corner, clear of the bottom progress bar.
		if not Art.draw_icon(self, Art.state_seal(5), Vector2(rect.end.x - 18.0,
				rect.position.y + 15.0), 20.0):
			_icon(&"technology.state.completed", Rect2(Vector2(rect.end.x - 22.0,
				rect.position.y + 6.0), Vector2(14.0, 14.0)), UITokens.DOSSIER_VERDIGRIS)
	elif int(counts.active) > 0 and not compact:
		Art.draw_icon(self, Art.state_seal(3), Vector2(rect.end.x - 18.0,
			rect.position.y + 15.0), 18.0)
	var bar := Rect2(Vector2(inner_x, rect.end.y - BAR_HEIGHT - 8.0), Vector2(inner_w, BAR_HEIGHT))
	_rounded_bar(bar, UITokens.DOSSIER_TRACK, 3.0)
	var x := bar.position.x
	for part in [[int(counts.owned), UITokens.DOSSIER_VERDIGRIS],
			[int(counts.active), UITokens.DOSSIER_SLATE],
			[int(counts.available), UITokens.DOSSIER_BRASS]]:
		var width := bar.size.x * float(part[0]) / float(total)
		if width > 0.5:
			draw_rect(Rect2(Vector2(x, bar.position.y), Vector2(width, bar.size.y)), part[1])
		x += width
	if int(counts.active) > 0 and rect.size.y >= 48.0 and not compact:
		_text(Vector2(inner_x, rect.position.y + 33.0), _fit_text("研究中 %d" % int(counts.active),
			11, inner_w), 11, UITokens.DOSSIER_SLATE)
	elif int(counts.available) > 0 and rect.size.y >= 48.0 and not compact:
		_text(Vector2(inner_x, rect.position.y + 33.0), _fit_text("可研究 %d" % int(counts.available),
			11, inner_w), 11, UITokens.DOSSIER_BRASS.lerp(UITokens.DOSSIER_INK, 0.3))
