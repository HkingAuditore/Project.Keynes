extends DossierChart
class_name ColonizationDetailRows

## 开拓面板右侧的家风/偏好/效果读数：一条一行「标题 —— 读数」，下面跟一句自动换行的说明，
## 需要时再补一条强度条。只画后台已发布的内容，排序与折叠都在调用方算好。

const TITLE_SIZE := 15
const VALUE_SIZE := 14
const DETAIL_SIZE := 13
const HEAD_HEIGHT := 21.0
const BAR_HEIGHT := 5.0
const BAR_GAP := 6.0
const ROW_GAP := 10.0
const PAD_X := 2.0

var _rows: Array = []
var _paragraphs: Array = []
var _layout_width := -1.0


func _init() -> void:
	super()
	custom_minimum_size = Vector2(0.0, 1.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func set_rows(rows: Array) -> void:
	_rows = rows.duplicate(true)
	_layout_width = -1.0
	_relayout()
	if not _rows.is_empty():
		_start_animation()
	queue_redraw()


func row_count() -> int:
	return _rows.size()


func row_titles() -> PackedStringArray:
	var out := PackedStringArray()
	for raw in _rows:
		out.append(String((raw as Dictionary).get("title", "")))
	return out


func row_details() -> PackedStringArray:
	var out := PackedStringArray()
	for raw in _rows:
		out.append(String((raw as Dictionary).get("detail", "")))
	return out


func row_values() -> PackedStringArray:
	var out := PackedStringArray()
	for raw in _rows:
		out.append(String((raw as Dictionary).get("value", "")))
	return out


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and absf(size.x - _layout_width) > 0.5:
		_relayout()


func _relayout() -> void:
	_paragraphs.clear()
	var width := maxf(60.0, (size.x if size.x > 1.0 else 520.0) - PAD_X * 2.0)
	_layout_width = size.x
	var total := 0.0
	for raw in _rows:
		var row: Dictionary = raw
		var detail := String(row.get("detail", "")).strip_edges()
		var paragraph: TextParagraph = null
		if not detail.is_empty():
			paragraph = TextParagraph.new()
			paragraph.width = width
			paragraph.add_string(detail, _font("sans"), DETAIL_SIZE)
		_paragraphs.append(paragraph)
		total += _row_height(row, paragraph) + ROW_GAP
	custom_minimum_size.y = maxf(1.0, total - ROW_GAP if not _rows.is_empty() else 1.0)


static func _row_height(row: Dictionary, paragraph: TextParagraph) -> float:
	var height := HEAD_HEIGHT
	if float(row.get("bar_ratio", -1.0)) >= 0.0:
		height += BAR_HEIGHT + BAR_GAP
	if paragraph != null:
		height += paragraph.get_size().y
	return height


func _draw() -> void:
	var count := mini(_rows.size(), _paragraphs.size())
	var y := 0.0
	for index in range(count):
		var row: Dictionary = _rows[index]
		var accent: Color = row.get("accent", UITokens.DOSSIER_OXBLOOD)
		var appear := clampf(_grow * float(count + 1) - float(index), 0.0, 1.0) \
			if _has_grown else 1.0
		var value := String(row.get("value", "")).strip_edges()
		var value_width := 0.0 if value.is_empty() \
			else _text_width(value, VALUE_SIZE, "sans_strong")
		var title_room := maxf(40.0, size.x - PAD_X * 2.0 - value_width - 12.0)
		_text(Vector2(PAD_X + (1.0 - appear) * 6.0, y + 15.0),
			_fit_text(String(row.get("title", "")), TITLE_SIZE, title_room, "sans_strong"),
			TITLE_SIZE, Color(UITokens.DOSSIER_INK, appear), "sans_strong")
		if not value.is_empty():
			_text(Vector2(size.x - PAD_X - value_width, y + 15.0), value, VALUE_SIZE,
				Color(accent, appear), "sans_strong", HORIZONTAL_ALIGNMENT_RIGHT,
				value_width)
		y += HEAD_HEIGHT
		var ratio := float(row.get("bar_ratio", -1.0))
		if ratio >= 0.0:
			var track := Rect2(Vector2(PAD_X, y), Vector2(size.x - PAD_X * 2.0, BAR_HEIGHT))
			_rounded_bar(track, Color(UITokens.DOSSIER_TRACK, appear), 3.0)
			_rounded_bar(Rect2(track.position,
				Vector2(track.size.x * clampf(ratio, 0.0, 1.0) * appear, track.size.y)),
				Color(accent, appear), 3.0)
			y += BAR_HEIGHT + BAR_GAP
		var paragraph := _paragraphs[index] as TextParagraph
		if paragraph != null:
			paragraph.draw(get_canvas_item(), Vector2(PAD_X, y),
				Color(UITokens.DOSSIER_INK_SOFT, appear))
			y += paragraph.get_size().y
		y += ROW_GAP
