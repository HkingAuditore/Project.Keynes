extends DossierChart
class_name InspectorColumnHeader

## 卷宗名录列头：左侧名目，右侧若干固定宽列，与行场景右侧固定宽列对齐，
## 让行里的裸数字（人口、人均财富、利润……）有名可查。
## 列项带 "id" 字段时即可点击排序，视觉与交互与经济面板 DossierLedgerTable 一致。

signal sort_changed(sort_id: String, descending: bool)

const HEIGHT := 30.0
const ARROW_RESERVE := 11.0

var lead := ""
var lead_sort_id := ""
var lead_default_desc := false
var lead_tooltip := ""
## [{"text": String, "width": float, "id"?: String, "default_desc"?: bool, "tooltip"?: String}]
## 从左到右排列，右对齐贴在行尾。
var columns: Array = []
var lead_indent := 51.0
var right_inset := 7.0
var column_gap := 8.0

var sort_column := ""
var sort_descending := true

var _hover_id := ""
var _hitboxes: Array = []


func _init() -> void:
	super()
	custom_minimum_size = Vector2(0.0, HEIGHT)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_columns(p_lead: String, p_columns: Array) -> void:
	lead = p_lead
	columns = p_columns.duplicate()
	_sync_mouse_filter()
	queue_redraw()


func set_sort(p_sort_column: String, p_sort_descending: bool) -> void:
	sort_column = p_sort_column
	sort_descending = p_sort_descending
	queue_redraw()


func configure_lead_sort(p_sort_id: String, p_default_desc: bool = false,
		p_tooltip: String = "") -> void:
	lead_sort_id = p_sort_id
	lead_default_desc = p_default_desc
	lead_tooltip = p_tooltip
	_sync_mouse_filter()
	queue_redraw()


func has_sortable_columns() -> bool:
	if not lead_sort_id.is_empty():
		return true
	for raw in columns:
		if raw is Dictionary:
			var col: Dictionary = raw
			if not String(col.get("id", "")).is_empty() and bool(col.get("sortable", true)):
				return true
	return false


func _sync_mouse_filter() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP if has_sortable_columns() \
		else Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		if not _hover_id.is_empty():
			_hover_id = ""
			tooltip_text = ""
			mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not has_sortable_columns():
		return
	if event is InputEventMouseMotion:
		_update_hover((event as InputEventMouseMotion).position)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_update_hover(mb.position)
			if not _hover_id.is_empty():
				_toggle_sort(_hover_id)
				accept_event()


func _toggle_sort(sort_id: String) -> void:
	if sort_column == sort_id:
		sort_descending = not sort_descending
	else:
		sort_column = sort_id
		sort_descending = _default_desc_for(sort_id)
	sort_changed.emit(sort_column, sort_descending)
	queue_redraw()


func _default_desc_for(sort_id: String) -> bool:
	if sort_id == lead_sort_id:
		return lead_default_desc
	for raw in columns:
		if raw is Dictionary:
			var col: Dictionary = raw
			if String(col.get("id", "")) == sort_id:
				return bool(col.get("default_desc", true))
	return true


func _update_hover(point: Vector2) -> void:
	var hit_id := ""
	var hit_tip := ""
	for entry in _hitboxes:
		var rect: Rect2 = entry["rect"]
		if rect.has_point(point):
			hit_id = String(entry["id"])
			hit_tip = String(entry["tooltip"])
			break
	if hit_id != _hover_id:
		_hover_id = hit_id
		tooltip_text = hit_tip
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
			if not hit_id.is_empty() else Control.CURSOR_ARROW
		if not hit_id.is_empty():
			preload("res://scripts/ui/ui_audio_feedback.gd").play_hover(
				self, &"click", StringName("col_%s" % hit_id))
		queue_redraw()


func _draw() -> void:
	_hitboxes.clear()
	var baseline := HEIGHT - 7.0
	var tri_y := HEIGHT * 0.5 + 0.5
	var right := size.x - right_inset
	for i in range(columns.size() - 1, -1, -1):
		var column: Dictionary = columns[i]
		var width := float(column.get("width", 60.0))
		var col_id := String(column.get("id", ""))
		var sortable := not col_id.is_empty() and bool(column.get("sortable", true))
		var active := sortable and col_id == sort_column
		var x := right - width
		if sortable:
			var hit_rect := Rect2(Vector2(x - 3.0, 0.0), Vector2(width + 6.0, HEIGHT - 1.0))
			_hitboxes.append({
				"id": col_id,
				"rect": hit_rect,
				"tooltip": String(column.get("tooltip", "")),
			})
			if col_id == _hover_id:
				draw_rect(hit_rect, UITokens.DOSSIER_HOVER)
		var color := UITokens.DOSSIER_OXBLOOD if active else UITokens.DOSSIER_INK_MUTED
		var text_width := width - (ARROW_RESERVE if active else 0.0)
		var label := _fit_text(String(column.get("text", "")), 14, text_width)
		_text(Vector2(x, baseline), label, 14, color,
			"sans_strong" if active else "sans", HORIZONTAL_ALIGNMENT_RIGHT, text_width)
		if active:
			_draw_sort_arrow(Vector2(right - 4.0, tri_y), sort_descending, color)
		right -= width + column_gap
	var lead_width := maxf(0.0, right - lead_indent)
	var lead_sortable := not lead_sort_id.is_empty()
	var lead_active := lead_sortable and lead_sort_id == sort_column
	if lead_sortable and lead_width > 0.0:
		var lead_rect := Rect2(Vector2(lead_indent - 3.0, 0.0), Vector2(lead_width + 6.0, HEIGHT - 1.0))
		_hitboxes.append({
			"id": lead_sort_id,
			"rect": lead_rect,
			"tooltip": lead_tooltip,
		})
		if lead_sort_id == _hover_id:
			draw_rect(lead_rect, UITokens.DOSSIER_HOVER)
	var lead_color := UITokens.DOSSIER_OXBLOOD if lead_active else UITokens.DOSSIER_INK_MUTED
	var lead_font := "sans_strong" if lead_active else "sans"
	var lead_text_width := lead_width - (ARROW_RESERVE if lead_active else 0.0)
	var fitted_lead := _fit_text(lead, 14, maxf(0.0, lead_text_width))
	_text(Vector2(lead_indent, baseline), fitted_lead, 14, lead_color, lead_font)
	if lead_active:
		var ax := lead_indent + _text_width(fitted_lead, 14, lead_font) + 7.0
		_draw_sort_arrow(Vector2(ax, tri_y), sort_descending, lead_color)
	draw_line(Vector2(0.0, HEIGHT - 0.5), Vector2(size.x, HEIGHT - 0.5),
		UITokens.DOSSIER_RULE_STRONG, 1.0)


func _draw_sort_arrow(center: Vector2, descending: bool, color: Color) -> void:
	var tri := PackedVector2Array([
		Vector2(center.x - 4.0, center.y - 2.0),
		Vector2(center.x + 4.0, center.y - 2.0),
		Vector2(center.x, center.y + 3.0),
	]) if descending else PackedVector2Array([
		Vector2(center.x - 4.0, center.y + 3.0),
		Vector2(center.x + 4.0, center.y + 3.0),
		Vector2(center.x, center.y - 2.0),
	])
	draw_colored_polygon(tri, color)
