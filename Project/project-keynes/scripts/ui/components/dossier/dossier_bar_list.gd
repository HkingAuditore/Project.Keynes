extends DossierChart
class_name DossierBarList

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const LEGEND_ROW_HEIGHT := 18.0

## 带标签的横条列表：部门产值、满足率分档、受阻原因、需求压力、城市分布等。
## 每行：[图标] 标签 | 横条（可带刻度标记，或由 segments 组成多色堆叠条） | 数值。整列自绘，可点击。
## diverging = true 时 value 取 -1..1，以中线为零点向两侧生长。

signal row_selected(row_id: Variant)

var row_height := 26.0
var label_width := 96.0
var value_width := 72.0
var diverging := false
var selectable := false
var selected_id: Variant = null

var _rows: Array = []
var _values := PackedFloat32Array()
var _from := PackedFloat32Array()
var _row_tops := PackedFloat32Array()
var _row_heights := PackedFloat32Array()
var _hover := -1
var _touch_press_active := false
var _touch_press_pos := Vector2.ZERO
var _touch_dragged := false
var _segment_style: StyleBoxFlat


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 点在条上必须吃掉点击。穿透时地图会把面板底下的另一格当成新选中地块。
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_rows(rows: Array) -> void:
	_from = _blend_arrays(_from, _values, _blend)
	_rows = rows
	# 只有可点选的横条行才需要长到触摸目标；纯读数的图表保持原行高，
	# 免得把一屏能看完的十行数据撑成需要滚三屏（真机反馈「太大更难用」）。
	if selectable:
		row_height = maxf(row_height, TouchUI.min_units())
	_values = PackedFloat32Array()
	for row in rows:
		var value := float((row as Dictionary).get("value", 0.0))
		if bool((row as Dictionary).get("disabled", false)):
			_values.append(0.0)
		else:
			_values.append(clampf(value, -1.0, 1.0) if diverging else clampf(value, 0.0, 1.0))
	_recompute_layout()
	if _hover >= rows.size():
		_hover = -1
	_start_animation()


func row_count() -> int:
	return _rows.size()


func _gui_input(event: InputEvent) -> void:
	var is_touch_event := TouchUI.is_touch() or event.device == -1
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _touch_press_active and motion.position.distance_to(_touch_press_pos) > 10.0:
			_touch_dragged = true
			_hover = -1
			queue_redraw()
			return
		var index := _row_at(motion.position)
		if index != _hover:
			_hover = index
			tooltip_text = String(_rows[index].get("tooltip", "")) if index >= 0 else ""
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
				if selectable and index >= 0 else Control.CURSOR_ARROW
			if selectable and index >= 0:
				preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(self, &"click", StringName("b_%d" % index))
			queue_redraw()
	elif event is InputEventMouseButton and selectable:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if is_touch_event:
			accept_event()
			if button.pressed:
				_touch_press_active = true
				_touch_press_pos = button.position
				_touch_dragged = false
				_hover = _row_at(button.position)
				queue_redraw()
				return
			if not _touch_press_active:
				return
			var dragged := _touch_dragged or button.position.distance_to(_touch_press_pos) > 10.0
			_touch_press_active = false
			_touch_dragged = false
			var index := _row_at(button.position)
			_hover = -1
			queue_redraw()
			if not dragged and index >= 0:
				row_selected.emit(_rows[index].get("id"))
			return
		if button.pressed:
			accept_event()
			var index := _row_at(button.position)
			if index >= 0:
				_hover = index
				row_selected.emit(_rows[index].get("id"))


func _row_at(point: Vector2) -> int:
	if point.y < 0.0:
		return -1
	if _row_tops.size() == _rows.size() and _row_heights.size() == _rows.size():
		for i in range(_rows.size()):
			if point.y >= _row_tops[i] and point.y < _row_tops[i] + _row_heights[i]:
				return i
		return -1
	var index := int(floor(point.y / maxf(row_height, 1.0)))
	return index if index >= 0 and index < _rows.size() else -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover >= 0:
		_hover = -1
		queue_redraw()
	elif what == NOTIFICATION_RESIZED:
		_recompute_layout()


func _row_segments(row: Dictionary) -> Array:
	var raw: Variant = row.get("segments", [])
	return raw as Array if raw is Array else []


func _row_shows_legend(row: Dictionary) -> bool:
	return not _row_segments(row).is_empty() and bool(row.get("show_segment_legend", true))


func _legend_item_width(segment: Dictionary) -> float:
	var body := "%s %s" % [String(segment.get("label", "")), String(segment.get("text", ""))]
	return 12.0 + _text_width(body, 11) + 14.0


func _legend_origin_x(w: float) -> float:
	return label_width if (w - label_width - 8.0) >= 140.0 else 6.0


func _legend_row_count(segments: Array, available_width: float) -> int:
	if segments.is_empty():
		return 0
	var rows := 1
	var x := 0.0
	var avail := maxf(120.0, available_width)
	for raw in segments:
		if not (raw is Dictionary):
			continue
		var item_w := _legend_item_width(raw as Dictionary)
		if x > 0.0 and x + item_w > avail:
			rows += 1
			x = 0.0
		x += item_w
	return rows


func _recompute_layout() -> void:
	_row_tops.resize(_rows.size())
	_row_heights.resize(_rows.size())
	var w := size.x if size.x > 1.0 else 360.0
	var legend_avail := w - _legend_origin_x(w) - 8.0
	var cursor := 0.0
	for i in range(_rows.size()):
		var row: Dictionary = _rows[i]
		_row_tops[i] = cursor
		var h := row_height
		if _row_shows_legend(row):
			var lrows := _legend_row_count(_row_segments(row), legend_avail)
			h += LEGEND_ROW_HEIGHT * float(lrows) + 2.0
		_row_heights[i] = h
		cursor += h
	if absf(custom_minimum_size.y - cursor) > 0.5 or _rows.is_empty():
		custom_minimum_size.y = cursor


func _rounded_segment_bar(rect: Rect2, color: Color, radius_left: float, radius_right: float) -> void:
	if rect.size.x <= 0.5 or rect.size.y <= 0.5:
		return
	if _segment_style == null:
		_segment_style = StyleBoxFlat.new()
		_segment_style.anti_aliasing = true
	_segment_style.bg_color = color
	var rl := int(minf(radius_left, rect.size.y * 0.5))
	var rr := int(minf(radius_right, rect.size.y * 0.5))
	_segment_style.corner_radius_top_left = rl
	_segment_style.corner_radius_bottom_left = rl
	_segment_style.corner_radius_top_right = rr
	_segment_style.corner_radius_bottom_right = rr
	draw_style_box(_segment_style, rect)


func _draw_segmented_bar(bar_left: float, bar_y: float, fill_width: float, segments: Array) -> void:
	if fill_width <= 0.5:
		return
	var active: Array[Dictionary] = []
	var total := 0.0
	for raw in segments:
		if not (raw is Dictionary):
			continue
		var seg := raw as Dictionary
		var v := maxf(0.0, float(seg.get("value", 0.0)))
		if v > 0.0:
			active.append(seg)
			total += v
	if active.is_empty() or total <= 0.0:
		return
	var widths := PackedFloat32Array()
	widths.resize(active.size())
	for i in range(active.size()):
		widths[i] = fill_width * maxf(0.0, float(active[i].get("value", 0.0))) / total
	# 多段共存时给极小占比段保底可见宽度，并从最宽段扣除以保持总长精确。
	if active.size() > 1:
		var min_px := minf(2.5, fill_width * 0.25)
		var deficit := 0.0
		var widest_idx := 0
		for i in range(active.size()):
			if widths[i] > widths[widest_idx]:
				widest_idx = i
			if widths[i] < min_px:
				deficit += min_px - widths[i]
				widths[i] = min_px
		if deficit > 0.0 and widths[widest_idx] > min_px + deficit:
			widths[widest_idx] -= deficit
	var x := bar_left
	for i in range(active.size()):
		var seg_w := widths[i]
		if seg_w <= 0.2:
			continue
		var seg_color: Color = active[i].get("color", UITokens.DOSSIER_BRASS)
		var rl := 2.0 if i == 0 else 0.0
		var rr := 2.0 if i == active.size() - 1 else 0.0
		_rounded_segment_bar(Rect2(Vector2(x, bar_y), Vector2(seg_w, 8.0)), seg_color, rl, rr)
		if i > 0:
			draw_line(Vector2(x, bar_y), Vector2(x, bar_y + 8.0), UITokens.DOSSIER_PAPER, 1.0)
		x += seg_w


func _draw_segment_legend(w: float, top_y: float, segments: Array) -> void:
	var start_x := _legend_origin_x(w)
	var lx := start_x
	var ly := top_y
	for raw in segments:
		if not (raw is Dictionary):
			continue
		var seg := raw as Dictionary
		var item_w := _legend_item_width(seg)
		if lx > start_x and lx + item_w > w - 6.0:
			lx = start_x
			ly += LEGEND_ROW_HEIGHT
		var seg_color: Color = seg.get("color", UITokens.DOSSIER_BRASS)
		draw_rect(Rect2(Vector2(lx, ly + 4.0), Vector2(8.0, 8.0)), seg_color)
		var val_text := String(seg.get("text", ""))
		var val_w := _text_width(val_text, 11, "sans_strong")
		var max_lbl_w := maxf(20.0, w - lx - 12.0 - val_w - 8.0)
		var lbl := _fit_text(String(seg.get("label", "")), 11, max_lbl_w)
		_text(Vector2(lx + 12.0, ly + 12.0), lbl, 11, UITokens.DOSSIER_INK_MUTED)
		var value_x := lx + 12.0 + _text_width(lbl + " ", 11)
		_text(Vector2(value_x, ly + 12.0), _fit_text(val_text, 11, maxf(20.0, w - value_x - 4.0), "sans_strong"),
			11, UITokens.DOSSIER_INK, "sans_strong")
		lx += item_w


func _draw() -> void:
	var w := size.x
	var values := _blend_arrays(_from, _values, _blend)
	var bar_left := label_width
	var bar_right := maxf(bar_left + 20.0, w - value_width - 8.0)
	var bar_width := bar_right - bar_left
	if _row_tops.size() != _rows.size() or _row_heights.size() != _rows.size():
		_recompute_layout()
	for i in range(_rows.size()):
		var row: Dictionary = _rows[i]
		var top := _row_tops[i]
		var h := _row_heights[i]
		var is_disabled := bool(row.get("disabled", false))
		var is_selected: bool = selected_id != null and row.get("id") == selected_id \
			and not is_disabled
		if is_selected:
			draw_rect(Rect2(Vector2(0.0, top + 1.0), Vector2(w, h - 2.0)),
				UITokens.DOSSIER_SELECTED)
			draw_rect(Rect2(Vector2(0.0, top + 3.0), Vector2(3.0, h - 6.0)),
				UITokens.DOSSIER_OXBLOOD)
		elif i == _hover and selectable and not is_disabled:
			draw_rect(Rect2(Vector2(0.0, top + 1.0), Vector2(w, h - 2.0)),
				UITokens.DOSSIER_HOVER)
		var ink: Color = UITokens.DOSSIER_INK_MUTED if is_disabled else UITokens.DOSSIER_INK
		var baseline := top + row_height * 0.5 + 5.0
		var x := 6.0
		var icon_key := StringName(row.get("icon", &""))
		if icon_key != &"":
			_icon(icon_key, Rect2(Vector2(x, top + row_height * 0.5 - 8.0), Vector2(16.0, 16.0)),
				row.get("color", UITokens.DOSSIER_INK_SOFT))
			x += 21.0
		_text(Vector2(x, baseline), _fit_text(String(row.get("label", "")), 13,
			bar_left - x - 6.0), 13, ink, "sans")
		var bar_y := top + row_height * 0.5 - 4.0
		var track := Rect2(Vector2(bar_left, bar_y), Vector2(bar_width, 8.0))
		_rounded_bar(track, UITokens.DOSSIER_TRACK, 2.0)
		var color: Color = row.get("color", UITokens.DOSSIER_BRASS)
		var value := values[i] * _grow if i < values.size() else 0.0
		var segments := _row_segments(row)
		if diverging:
			var mid := bar_left + bar_width * 0.5
			var length := bar_width * 0.5 * absf(value)
			var fill_color := UITokens.DOSSIER_VERDIGRIS if value >= 0.0 else UITokens.DOSSIER_OXBLOOD
			if row.has("color"):
				fill_color = color
			_rounded_bar(Rect2(Vector2(mid if value >= 0.0 else mid - length, bar_y),
				Vector2(length, 8.0)), fill_color, 2.0)
			draw_line(Vector2(mid, bar_y - 3.0), Vector2(mid, bar_y + 11.0),
				UITokens.DOSSIER_INK_MUTED, 1.0)
		elif not segments.is_empty():
			_draw_segmented_bar(bar_left, bar_y, bar_width * value, segments)
		else:
			_rounded_bar(Rect2(track.position, Vector2(bar_width * value, 8.0)), color, 2.0)
		var marker := float(row.get("marker", -1.0))
		if marker >= 0.0:
			var mx := bar_left + bar_width * clampf(marker, 0.0, 1.0)
			draw_line(Vector2(mx, bar_y - 4.0), Vector2(mx, bar_y + 12.0),
				UITokens.DOSSIER_INK, 2.0)
		var value_color = UITokens.DOSSIER_INK_MUTED if is_disabled \
			else row.get("text_color", UITokens.DOSSIER_INK)
		_text(Vector2(bar_right + 8.0, baseline), _fit_text(String(row.get("text", "")), 12,
			value_width, "sans_strong"), 12, value_color, "sans_strong",
			HORIZONTAL_ALIGNMENT_RIGHT, value_width)
		if _row_shows_legend(row):
			_draw_segment_legend(w, top + row_height - 2.0, segments)
		if i < _rows.size() - 1:
			draw_line(Vector2(0.0, top + h - 0.5), Vector2(w, top + h - 0.5),
				Color(UITokens.DOSSIER_RULE, 0.18), 1.0)
