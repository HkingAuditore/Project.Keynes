extends DossierChart
class_name CellOverviewBoard

## 地块总览的上半：行政区、物价对照表、已经落实的生产效率。
## CPI 和 PPI 放在同一张表里对照，成本 100 是共同基准。
## 生产效率只写当地合计的百分数，例如「农业+4%」。

signal boundary_edit_requested(district_id: int)
signal capital_move_requested(cell: int)

var _model: Dictionary = {}
var _boundary_btn_rect: Rect2 = Rect2()
var _boundary_btn_hovered := false
var _capital_btn_rect: Rect2 = Rect2()
var _capital_btn_hovered := false
var _capital_armed := false
var _capital_sent := false


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_model(model: Dictionary) -> void:
	_model = model
	_capital_armed = false
	_capital_sent = false
	custom_minimum_size = Vector2(0.0, _measure())
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_animation()


func _measure() -> float:
	var height := 6.0
	if _model.has("district"):
		height += 28.0
	var prices: Dictionary = _model.get("prices", {})
	var table := _price_table(prices)
	if not (table.get("columns", []) as Array).is_empty():
		height += 40.0 + float((table.get("rows", []) as Array).size()) * 24.0
	var efficiency: Array = _model.get("efficiency", [])
	if not efficiency.is_empty():
		height += 22.0 + float(_chip_line_count(efficiency)) * 22.0
	var burdens: Array = _model.get("burdens", [])
	if not burdens.is_empty():
		height += 22.0 + float(_chip_line_count(burdens)) * 22.0
	return height


func _draw() -> void:
	var y := 4.0
	if _model.has("district"):
		y = _draw_district(y)
	var prices: Dictionary = _model.get("prices", {})
	if not (prices.get("groups", []) as Array).is_empty():
		y = _draw_prices(y, prices)
	var efficiency: Array = _model.get("efficiency", [])
	if not efficiency.is_empty():
		y = _draw_chips(y, "生产效率", efficiency)
	var burdens: Array = _model.get("burdens", [])
	if not burdens.is_empty():
		_draw_chips(y, "开销", burdens)


func _draw_district(y: float) -> float:
	var district: Dictionary = _model.get("district", {})
	var covered := bool(district.get("covered", false))
	var district_id := int(district.get("district_id", 0))
	var can_edit := bool(district.get("can_edit_boundary", false)) and covered and district_id > 0
	var swatch := UITokens.DOSSIER_INK_MUTED
	if covered and district.get("color") is Color:
		swatch = district.get("color") as Color
	draw_rect(Rect2(8.0, y + 5.0, 10.0, 10.0), swatch)
	_text(Vector2(24.0, y + 15.0), String(district.get("name", "")), 16,
		UITokens.DOSSIER_INK, "sans_strong")
	var right_edge := size.x - 8.0
	if can_edit:
		var btn_label := "调整边界"
		var btn_w := _text_width(btn_label, 12, "sans_strong") + 14.0
		_boundary_btn_rect = Rect2(right_edge - btn_w, y + 1.0, btn_w, 20.0)
		var accent := UITokens.ACCENT
		var fill := Color(accent.r, accent.g, accent.b, 0.22 if _boundary_btn_hovered else 0.10)
		var border := Color(accent.r, accent.g, accent.b, 0.85 if _boundary_btn_hovered else 0.45)
		draw_rect(_boundary_btn_rect, fill, true)
		draw_rect(_boundary_btn_rect, border, false, 1.0)
		_text(Vector2(_boundary_btn_rect.position.x, y + 15.0), btn_label, 12,
			UITokens.DOSSIER_INK, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, btn_w)
		right_edge = _boundary_btn_rect.position.x - 8.0
	else:
		_boundary_btn_rect = Rect2()
	var can_move := bool(district.get("can_move_capital", false))
	if can_move and not _capital_sent:
		var move_label := "确认迁都" if _capital_armed else "迁都"
		var move_w := _text_width(move_label, 12, "sans_strong") + 14.0
		_capital_btn_rect = Rect2(right_edge - move_w, y + 1.0, move_w, 20.0)
		var move_accent := UITokens.ACCENT
		var move_fill := Color(move_accent.r, move_accent.g, move_accent.b, 0.22 if _capital_btn_hovered or _capital_armed else 0.10)
		var move_border := Color(move_accent.r, move_accent.g, move_accent.b, 0.85 if _capital_btn_hovered or _capital_armed else 0.45)
		draw_rect(_capital_btn_rect, move_fill, true)
		draw_rect(_capital_btn_rect, move_border, false, 1.0)
		_text(Vector2(_capital_btn_rect.position.x, y + 15.0), move_label, 12,
			UITokens.DOSSIER_INK, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, move_w)
		right_edge = _capital_btn_rect.position.x - 8.0
	elif _capital_sent:
		var sent_label := "已提交"
		var sent_w := _text_width(sent_label, 12, "sans_strong") + 14.0
		_capital_btn_rect = Rect2()
		_text(Vector2(right_edge - sent_w, y + 15.0), sent_label, 12,
			UITokens.DOSSIER_INK_MUTED, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, sent_w)
		right_edge -= sent_w + 8.0
	else:
		_capital_btn_rect = Rect2()
	var meta := ""
	if bool(district.get("is_center", false)):
		meta = "治所"
	var cells := int(district.get("cell_count", 0))
	if covered and cells > 0:
		meta = "%s · %d 格" % [meta, cells] if not meta.is_empty() else "%d 格" % cells
	if not meta.is_empty():
		_text(Vector2(0.0, y + 15.0), meta, 12, UITokens.DOSSIER_INK_MUTED, "sans",
			HORIZONTAL_ALIGNMENT_RIGHT, right_edge)
	return y + 28.0


func note_capital_move(ok: bool) -> void:
	_capital_armed = false
	_capital_sent = ok
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _boundary_btn_rect.size.x <= 0.0 and _capital_btn_rect.size.x <= 0.0:
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var over_boundary := _boundary_btn_rect.has_point(motion.position)
		var over_capital := _capital_btn_rect.has_point(motion.position)
		var cursor := Control.CURSOR_POINTING_HAND if over_boundary or over_capital else Control.CURSOR_ARROW
		if over_boundary != _boundary_btn_hovered or over_capital != _capital_btn_hovered \
				or mouse_default_cursor_shape != cursor:
			_boundary_btn_hovered = over_boundary
			_capital_btn_hovered = over_capital
			mouse_default_cursor_shape = cursor
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return
		if _capital_btn_rect.has_point(mb.position):
			if not _capital_armed:
				_capital_armed = true
				queue_redraw()
			else:
				var cell := int((_model.get("district", {}) as Dictionary).get("cell", -1))
				if cell >= 0:
					capital_move_requested.emit(cell)
			accept_event()
			return
		if _boundary_btn_rect.has_point(mb.position):
			var did := int((_model.get("district", {}) as Dictionary).get("district_id", 0))
			if did > 0:
				boundary_edit_requested.emit(did)
				accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and (_boundary_btn_hovered or _capital_btn_hovered):
		_boundary_btn_hovered = false
		_capital_btn_hovered = false
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		queue_redraw()


func _draw_prices(y: float, prices: Dictionary) -> float:
	var table := _price_table(prices)
	var columns: Array = table.get("columns", [])
	var rows: Array = table.get("rows", [])
	if columns.is_empty() or rows.is_empty():
		return y
	_text(Vector2(8.0, y + 14.0), "物价", 16, UITokens.DOSSIER_INK, "sans_strong")
	_text(Vector2(0.0, y + 14.0), "成本 100", 12, UITokens.DOSSIER_INK_MUTED, "sans",
		HORIZONTAL_ALIGNMENT_RIGHT, size.x - 8.0)
	y += 20.0
	var label_w := 44.0
	var table_w := maxf(48.0, size.x - 16.0 - label_w)
	var col_w := table_w / float(columns.size())
	var spread := maxf(1.0, float(table.get("spread", 1.0)))
	for index in columns.size():
		var column: Dictionary = columns[index]
		_text(Vector2(8.0 + label_w + col_w * float(index), y + 14.0),
			String(column.get("label", "")), 12, UITokens.DOSSIER_INK, "sans_strong",
			HORIZONTAL_ALIGNMENT_CENTER, col_w)
	y += 18.0
	var muted := UITokens.DOSSIER_INK_MUTED
	var rule := Color(muted.r, muted.g, muted.b, 0.35)
	draw_line(Vector2(8.0, y), Vector2(size.x - 8.0, y), rule, 1.0)
	for raw in rows:
		var row: Dictionary = raw
		var cells: Dictionary = row.get("cells", {})
		_text(Vector2(8.0, y + 16.0), String(row.get("label", "")), 12,
			UITokens.DOSSIER_INK)
		for index in columns.size():
			var column: Dictionary = columns[index]
			var cell: Dictionary = cells.get(String(column.get("id", "")), {})
			if cell.is_empty():
				continue
			var index_value := float(cell.get("index", 100.0))
			var cell_rect := Rect2(8.0 + label_w + col_w * float(index) + 3.0, y + 3.0,
				col_w - 6.0, 18.0)
			var wash := _price_wash(index_value, spread)
			draw_rect(cell_rect, wash)
			_text(Vector2(cell_rect.position.x, y + 16.0), String(cell.get("text", "")),
				13, _price_ink(index_value), "sans_strong",
				HORIZONTAL_ALIGNMENT_CENTER, cell_rect.size.x)
		y += 24.0
	return y + 4.0


func _price_table(prices: Dictionary) -> Dictionary:
	var groups: Array = prices.get("groups", [])
	var columns: Array = []
	var order := ["local", "district", "nation"]
	var labels := {"local": "此地", "district": "本区", "nation": "全国"}
	var by_scope: Dictionary = {}
	var peak := 100.0
	for raw in groups:
		var group: Dictionary = raw
		var column_id := String(group.get("id", ""))
		if column_id.is_empty():
			continue
		columns.append({"id": column_id, "label": String(group.get("label", ""))})
		for series_raw in group.get("series", []):
			var series: Dictionary = series_raw
			var scope := String(series.get("id", ""))
			if scope.is_empty():
				continue
			labels[scope] = String(series.get("label", labels.get(scope, scope)))
			var bucket: Dictionary = by_scope.get(scope, {})
			bucket[column_id] = {
				"index": float(series.get("index", 100.0)),
				"text": String(series.get("text", "")),
			}
			by_scope[scope] = bucket
			peak = maxf(peak, float(series.get("index", 100.0)))
	var rows: Array = []
	for scope in order:
		if not by_scope.has(scope):
			continue
		rows.append({"id": scope, "label": String(labels[scope]), "cells": by_scope[scope]})
	return {"columns": columns, "rows": rows, "spread": maxf(25.0, peak - 100.0)}


func _price_ink(index_value: float) -> Color:
	if index_value > 100.5:
		return UITokens.DOSSIER_OXBLOOD
	if index_value < 99.5:
		return UITokens.DOSSIER_VERDIGRIS
	return UITokens.DOSSIER_INK


func _price_wash(index_value: float, spread: float) -> Color:
	var ink := _price_ink(index_value)
	var strength := clampf(absf(index_value - 100.0) / spread, 0.0, 1.0)
	if strength < 0.04:
		var track := UITokens.DOSSIER_TRACK
		return Color(track.r, track.g, track.b, 0.35)
	return Color(ink.r, ink.g, ink.b, 0.10 + 0.22 * strength)


func _chip_line_count(rows: Array) -> int:
	var width := maxf(size.x, 280.0)
	var x := 8.0
	var lines := 1
	for raw in rows:
		var row: Dictionary = raw
		var chip := "%s%s" % [String(row.get("label", "")), String(row.get("percent", ""))]
		var chip_w := _text_width(chip, 14, "sans_strong")
		if x > 8.0 and x + chip_w > width - 8.0:
			lines += 1
			x = 8.0
		x += chip_w + 14.0
	return lines


func _draw_chips(y: float, title: String, rows: Array) -> float:
	_text(Vector2(8.0, y + 14.0), title, 16, UITokens.DOSSIER_INK, "sans_strong")
	y += 22.0
	var width := maxf(size.x, 280.0)
	var x := 8.0
	for raw in rows:
		var row: Dictionary = raw
		var delta := float(row.get("delta", 0.0))
		var chip := "%s%s" % [String(row.get("label", "")), String(row.get("percent", ""))]
		var chip_w := _text_width(chip, 14, "sans_strong")
		if x > 8.0 and x + chip_w > width - 8.0:
			y += 22.0
			x = 8.0
		var favorable := delta <= 0.0 if bool(row.get("cost", false)) else delta >= 0.0
		var color := UITokens.DOSSIER_VERDIGRIS if favorable else UITokens.DOSSIER_OXBLOOD
		_text(Vector2(x, y + 14.0), chip, 14, color, "sans_strong")
		x += chip_w + 14.0
	return y + 22.0
