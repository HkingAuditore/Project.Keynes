extends VBoxContainer

## Published counts, not the editable quota. No simulated readiness thresholds.
const METRICS := [
	["organization_q16", "组织度", "military.army.organization"],
	["morale_q16", "士气", "military.army.morale"],
	["supply_q16", "保障", "military.army.supply"],
	["ration_q16", "口粮", "military.supply.ration"],
	["pay_ratio_q16", "军饷满足", "military.army.pay"],
]
const INKS := [UITokens.DOSSIER_VERDIGRIS, UITokens.DOSSIER_BRASS, UITokens.DOSSIER_OXBLOOD]
var _counts := PackedInt64Array()
var _band := Control.new()
var _route := Label.new()
var _gauges := HBoxContainer.new()
var _values: Array[Label] = []
var _tracks: Array[Control] = []
var _levels := PackedInt32Array()
var text: String:
	get:
		var parts := PackedStringArray([_route.text])
		if _gauges.visible:
			for i in _values.size(): parts.append(METRICS[i][1] + " " + _values[i].text)
		return "　".join(parts)


func _ready() -> void:
	_band.custom_minimum_size.y = 16
	_band.draw.connect(_draw_strength)
	_band.tooltip_text = "青绿为实到，赭黄斜线为在途，朱红为待补。条长按三项人数之和分配。"
	add_child(_band)
	_route.theme_type_variation = &"PKDossierCaption"
	_route.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_route)
	add_child(_gauges)
	_gauges.add_theme_constant_override("separation", 12)
	_levels.resize(METRICS.size())
	_levels.fill(-1)
	for i in METRICS.size():
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		_gauges.add_child(cell)
		var top := HBoxContainer.new()
		top.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.add_child(top)
		top.add_child(MilitaryPaperStyle.sticker(METRICS[i][2], 27))
		var value := Label.new()
		value.add_theme_font_size_override("font_size", 17)
		top.add_child(value)
		_values.append(value)
		var meter := Control.new()
		meter.custom_minimum_size.y = 10
		meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meter.draw.connect(_draw_level.bind(meter, i))
		_tracks.append(meter)
		cell.add_child(meter)
		var caption := Label.new()
		caption.text = METRICS[i][1]
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.theme_type_variation = &"PKDossierCaption"
		cell.add_child(caption)


func display(row: Dictionary, route: String, format: Callable) -> void:
	_route.text = route
	var counts := PackedInt64Array([row.actual_heads, row.get("incoming_heads", 0), row.get("unassigned_heads", 0)])
	if counts != _counts:
		_counts = counts
		_band.visible = counts[0] + counts[1] + counts[2] > 0
		_band.queue_redraw()
	var any := false
	for i in METRICS.size():
		var level := int(row.get(METRICS[i][0], -1))
		any = any or level >= 0
		if level == _levels[i] and not _values[i].text.is_empty(): continue
		_levels[i] = level
		_values[i].text = format.call(level)
		_tracks[i].queue_redraw()
	_gauges.visible = any
	tooltip_text = text + "\n按实到人员加权。保障和口粮取近三日，军饷取近三十日。预计满编日随路线变化。"


func _draw_strength() -> void:
	if _counts.size() != 3: return
	var total := _counts[0] + _counts[1] + _counts[2]
	if total <= 0: return
	var x := 0.0
	for i in 3:
		var end := x + _band.size.x * _counts[i] / total
		if end > x:
			MilitaryPaperStyle.wobble_line(_band, Vector2(x, 8), Vector2(end, 8), INKS[i], 11, 47 + i)
			MilitaryPaperStyle.wobble_line(_band, Vector2(x, 3), Vector2(end, 2), Color(INKS[i], 0.6), 2, i)
			if i == 1:
				for mark in range(ceili(x) + 2, floori(end) - 5, 8):
					_band.draw_line(Vector2(mark, 13), Vector2(mark + 5, 3), Color(1, 0.94, 0.78, 0.8), 2, true)
		x = end


func _draw_level(meter: Control, i: int) -> void:
	var start := Vector2(2, 5)
	var span := Vector2(meter.size.x - 4, 0)
	MilitaryPaperStyle.wobble_line(meter, start, start + span, UITokens.DOSSIER_TRACK, 5, i)
	if _levels[i] <= 0: return
	var end := start + span * clampf(_levels[i] / 65536.0, 0, 1)
	MilitaryPaperStyle.wobble_line(meter, start, end, UITokens.DOSSIER_VERDIGRIS, 5, i)
	MilitaryPaperStyle.wobble_line(meter, start + Vector2(0, 3), end, UITokens.DOSSIER_SLATE, 1, i + 23)
