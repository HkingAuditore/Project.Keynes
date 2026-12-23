extends DossierChart
class_name DossierHeatGrid

const TouchUI = preload("res://scripts/ui/touch_ui.gd")

## 物资热力网格：按分组排列的方格，底色深浅表示短缺（暗红）或过剩（铜绿），
## 右下角是当前筛选范围内的均价（金币 + 数字），右上角刻度表示价格相对成本锚的偏离。
## 整张网格自绘，点击方格发出 cell_selected。

signal cell_selected(cell_id: String)

const TILE_MIN_WIDTH := 120.0
const TILE_HEIGHT := 42.0
const GAP := 4.0
const HEADER_HEIGHT := 22.0

## 触摸档下的方格高度。43dp 以上的整块数据网格会把一屏塞满，取 36dp
## （= 72 设计像素 @440dpi）——比现在 42 像素（21dp）大 1.7 倍，仍然一屏能读。
const TOUCH_TILE_DP := 36.0

var selected_id := ""
var _groups: Array = []
var _cells: Array = []
var _layout: Array = []
var _hover := -1
var _tile_height := TILE_HEIGHT
var _touch_press_active := false
var _touch_press_pos := Vector2.ZERO
var _touch_dragged := false


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	_tile_height = maxf(TILE_HEIGHT, TouchUI.dense_units() + 12.0) if TouchUI.is_touch() else TILE_HEIGHT


## groups: [{id, name}]；cells: [{id, name, group, heat(-1..1), price_index, price_text, tooltip}]
func set_cells(groups: Array, cells: Array) -> void:
	_groups = groups
	_cells = cells
	_relayout()
	_start_animation()


func cell_count() -> int:
	return _cells.size()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			_relayout()
		NOTIFICATION_MOUSE_EXIT:
			if _hover >= 0:
				_hover = -1
				queue_redraw()


func _relayout() -> void:
	_tile_height = maxf(TILE_HEIGHT, TouchUI.dense_units() + 12.0) if TouchUI.is_touch() else TILE_HEIGHT
	_layout.clear()
	var width := maxf(TILE_MIN_WIDTH, size.x)
	var columns := maxi(1, int(floor((width + GAP) / (TILE_MIN_WIDTH + GAP))))
	var tile_width := (width - GAP * float(columns - 1)) / float(columns)
	var y := 0.0
	var by_group := {}
	for i in range(_cells.size()):
		var group := String(_cells[i].get("group", ""))
		if not by_group.has(group):
			by_group[group] = []
		(by_group[group] as Array).append(i)
	var headers: Array = []
	for group in _groups:
		var members: Array = by_group.get(String(group.id), [])
		if members.is_empty():
			continue
		headers.append({"y": y, "name": String(group.name), "count": members.size()})
		y += HEADER_HEIGHT
		for k in range(members.size()):
			var column := k % columns
			var row := k / columns
			_layout.append({"index": members[k], "rect": Rect2(
				Vector2(float(column) * (tile_width + GAP), y + float(row) * (_tile_height + GAP)),
				Vector2(tile_width, _tile_height))})
		y += float(ceili(float(members.size()) / float(columns))) * (_tile_height + GAP) + 6.0
	set_meta("headers", headers)
	if absf(custom_minimum_size.y - y) > 0.5:
		custom_minimum_size.y = y
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var is_touch_event := TouchUI.is_touch() or event.device == -1
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _touch_press_active and motion.position.distance_to(_touch_press_pos) > 10.0:
			_touch_dragged = true
			_hover = -1
			queue_redraw()
			return
		var hit := _hit(motion.position)
		if hit != _hover:
			_hover = hit
			tooltip_text = String(_cells[hit].get("tooltip", "")) if hit >= 0 else ""
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hit >= 0 \
				else Control.CURSOR_ARROW
			if hit >= 0:
				preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(self, &"click", StringName("g_%d" % hit))
			queue_redraw()
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if is_touch_event:
			if button.pressed:
				_touch_press_active = true
				_touch_press_pos = button.position
				_touch_dragged = false
				_hover = _hit(button.position)
				queue_redraw()
				return
			if not _touch_press_active:
				return
			var dragged := _touch_dragged or button.position.distance_to(_touch_press_pos) > 10.0
			_touch_press_active = false
			_touch_dragged = false
			var cell := _hit(button.position)
			_hover = -1
			queue_redraw()
			if not dragged and cell >= 0:
				cell_selected.emit(String(_cells[cell].get("id", "")))
			return
		if button.pressed:
			var cell := _hit(button.position)
			if cell >= 0:
				_hover = cell
				cell_selected.emit(String(_cells[cell].get("id", "")))
				accept_event()


func _hit(point: Vector2) -> int:
	for entry in _layout:
		if (entry.rect as Rect2).has_point(point):
			return int(entry.index)
	return -1


func _draw() -> void:
	for header in get_meta("headers", []):
		var y := float(header.y)
		_text(Vector2(0.0, y + 15.0), "%s · %d" % [String(header.name), int(header.count)], 12,
			UITokens.DOSSIER_INK_SOFT, "sans_strong")
		draw_line(Vector2(0.0, y + HEADER_HEIGHT - 3.0), Vector2(size.x, y + HEADER_HEIGHT - 3.0),
			UITokens.DOSSIER_RULE, 1.0)
	for entry in _layout:
		var index := int(entry.index)
		var cell: Dictionary = _cells[index]
		var rect: Rect2 = entry.rect
		var heat := clampf(float(cell.get("heat", 0.0)), -1.0, 1.0) * _grow
		draw_rect(rect, UITokens.DOSSIER_PAPER_DEEP)
		if absf(heat) > 0.01:
			var tone := UITokens.DOSSIER_OXBLOOD if heat > 0.0 else UITokens.DOSSIER_VERDIGRIS
			draw_rect(rect, Color(tone, 0.12 + 0.62 * absf(heat)))
		var strong := absf(heat) > 0.55
		var ink := UITokens.DOSSIER_PAPER if strong else UITokens.DOSSIER_INK
		var muted := Color(UITokens.DOSSIER_PAPER, 0.85) if strong else UITokens.DOSSIER_INK_MUTED
		var icon_key := IconCatalog.good_semantic(String(cell.get("id", "")))
		var top_pad := maxf(5.0, (rect.size.y - 36.0) * 0.5)
		var icon_rect := Rect2(rect.position + Vector2(5.0, top_pad), Vector2(18.0, 18.0))
		if icon_key != &"system.unknown":
			IconCatalog.draw_icon(self, icon_key, icon_rect)
		var name_left := 28.0 if icon_key != &"system.unknown" else 6.0
		var price_index := float(cell.get("price_index", 1.0))
		var deviation := clampf(price_index - 1.0, -1.0, 1.0)
		var right_pad := 16.0 if absf(deviation) >= 0.05 else 4.0
		_text(rect.position + Vector2(name_left, top_pad + 13.0), _fit_text(String(cell.get("name", "")), 12,
			rect.size.x - name_left - right_pad), 12, ink, "sans_strong")
		var status := String(cell.get("status", ""))
		var price_text := String(cell.get("price_text", ""))
		var price_width := _money_width(price_text, 11, "sans_strong") if not price_text.is_empty() else 0.0
		var status_width := rect.size.x - 10.0
		if price_width > 0.0:
			status_width = maxf(0.0, rect.size.x - price_width - 14.0)
		_text(rect.position + Vector2(6.0, top_pad + 30.0), _fit_text(status, 11, status_width), 11, muted)
		if price_width > 0.0:
			_money_text_right(rect.end.x - 4.0, rect.position.y + top_pad + 30.0,
				price_text, 11, ink, "sans_strong")
		if absf(deviation) >= 0.05:
			var corner := rect.position + Vector2(rect.size.x - 6.0, 6.0)
			var tri := PackedVector2Array([corner, corner + Vector2(-8.0, 0.0), corner + Vector2(0.0, 8.0)]) \
				if deviation > 0.0 else PackedVector2Array([corner + Vector2(0.0, 8.0),
					corner + Vector2(-8.0, 8.0), corner + Vector2(0.0, 0.0)])
			draw_colored_polygon(tri, ink)
		var outline := UITokens.DOSSIER_RULE
		var width := 1.0
		if String(cell.get("id", "")) == selected_id:
			outline = UITokens.DOSSIER_INK
			width = 2.0
		elif index == _hover:
			outline = UITokens.DOSSIER_BRASS
			width = 2.0
		draw_rect(rect, outline, false, width)
