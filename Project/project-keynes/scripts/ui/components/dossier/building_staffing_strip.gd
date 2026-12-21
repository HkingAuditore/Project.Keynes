extends DossierChart
class_name BuildingStaffingStrip

## 建筑行下方的分岗位到岗明细：每行一个岗位（业主 / 各雇员职业），
## 布局为「职业图标 · 岗位名 · 到岗进度条 · 到岗/总岗」。
## 与建筑名称列左对齐（41px），右边缘与利润列对齐（-7px）。
## 数据为空时整条隐藏，高度为 0。

const ROW_HEIGHT := 20.0
const TOP_PAD := 3.0
const BOTTOM_PAD := 4.0
const LEAD_INDENT := 41.0
const RIGHT_INSET := 7.0
const ICON_SIZE := 14.0
const ICON_GAP := 5.0
const BAR_HEIGHT := 5.0
const BAR_GAP := 8.0
const BAR_MAX_WIDTH := 104.0
const BAR_MIN_WIDTH := 24.0
const MIN_LABEL_WIDTH := 118.0
const MIN_VALUE_WIDTH := 44.0
const FONT_PX := 13

var _entries: Array[Dictionary] = []
var _ratios := PackedFloat32Array()
var _from := PackedFloat32Array()


func _init() -> void:
	super()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_jobs(job_rows: Array) -> void:
	_from = _blend_arrays(_from, _ratios, _blend)
	_entries.clear()
	_ratios = PackedFloat32Array()
	for raw in job_rows:
		if not (raw is Dictionary):
			continue
		var job: Dictionary = raw
		var raw_value := String(job.get("value", "")).strip_edges()
		var core_value := raw_value.split("（")[0].strip_edges()
		var slash := core_value.find("/")
		var filled := -1
		var required := -1
		var value_text := core_value
		if slash >= 0:
			var left := core_value.substr(0, slash).strip_edges()
			var right := core_value.substr(slash + 1).strip_edges()
			if left.is_valid_int() and right.is_valid_int():
				filled = left.to_int()
				required = right.to_int()
			value_text = "%s/%s" % [left, right]
		var ratio := float(job.get("ratio", -1.0))
		if ratio < 0.0:
			ratio = float(filled) / float(required) if required > 0 else 0.0
		var clamped := clampf(ratio, 0.0, 1.0)
		var has_demand := required > 0 or (required < 0 and not value_text.is_empty())
		var label := String(job.get("name", "岗位")).strip_edges()
		_entries.append({
			"label": label,
			"icon": StringName(job.get("icon", &"population.profession.worker")),
			"value_text": value_text,
			"ratio": clamped,
			"has_demand": has_demand,
		})
		_ratios.append(clamped if has_demand else 0.0)
	visible = not _entries.is_empty()
	custom_minimum_size.y = total_height()
	if not visible:
		queue_redraw()
		return
	if UIAnimation.reduced_motion():
		_has_grown = true
		_grow = 1.0
		_blend = 1.0
		queue_redraw()
	else:
		_start_animation()


func total_height() -> float:
	if _entries.is_empty():
		return 0.0
	return TOP_PAD + ROW_HEIGHT * float(_entries.size()) + BOTTOM_PAD


func row_count() -> int:
	return _entries.size()


func _draw() -> void:
	if _entries.is_empty():
		return
	var right := size.x - RIGHT_INSET
	var usable := right - LEAD_INDENT
	if usable <= 40.0:
		return
	draw_line(
		Vector2(LEAD_INDENT, 0.5),
		Vector2(right, 0.5),
		Color(UITokens.DOSSIER_RULE, 0.16),
		1.0
	)
	var value_width := MIN_VALUE_WIDTH
	for entry in _entries:
		var measured := _text_width(String(entry.value_text), FONT_PX, "sans_strong")
		if measured > value_width:
			value_width = measured
	var icon_block := ICON_SIZE + ICON_GAP
	var bar_width := clampf(
		usable - icon_block - MIN_LABEL_WIDTH - BAR_GAP - BAR_GAP - value_width,
		0.0,
		BAR_MAX_WIDTH
	)
	var show_bar := bar_width >= BAR_MIN_WIDTH
	var value_left := right - value_width
	var bar_left := value_left - BAR_GAP - bar_width
	var label_right := (bar_left - BAR_GAP) if show_bar else (value_left - BAR_GAP)
	var ratios := _blend_arrays(_from, _ratios, _blend)
	var grow := _grow if _has_grown else 1.0
	for i in range(_entries.size()):
		var entry := _entries[i]
		var top := TOP_PAD + ROW_HEIGHT * float(i)
		var mid := top + ROW_HEIGHT * 0.5
		var baseline := mid + 4.5
		var has_demand := bool(entry.has_demand)
		var target_ratio := float(entry.ratio)
		var fill_color := _ratio_color(target_ratio, has_demand)
		var icon_rect := Rect2(
			Vector2(LEAD_INDENT, mid - ICON_SIZE * 0.5),
			Vector2(ICON_SIZE, ICON_SIZE)
		)
		_icon(StringName(entry.icon), icon_rect, Color(1.0, 1.0, 1.0, 0.9 if has_demand else 0.5))
		var label_x := LEAD_INDENT + icon_block
		var max_label_w := maxf(0.0, label_right - label_x)
		var fitted_label := _fit_text(String(entry.label), FONT_PX, max_label_w, "sans")
		_text(Vector2(label_x, baseline), fitted_label, FONT_PX,
			UITokens.DOSSIER_INK_MUTED, "sans")
		if show_bar:
			var track := Rect2(
				Vector2(bar_left, mid - BAR_HEIGHT * 0.5),
				Vector2(bar_width, BAR_HEIGHT)
			)
			_rounded_bar(track, UITokens.DOSSIER_TRACK, 2.0)
			if has_demand and i < ratios.size():
				var draw_ratio := clampf(ratios[i] * grow, 0.0, 1.0)
				if draw_ratio > 0.005:
					_rounded_bar(
						Rect2(track.position, Vector2(bar_width * draw_ratio, BAR_HEIGHT)),
						fill_color,
						2.0
					)
		_text(
			Vector2(value_left, baseline),
			String(entry.value_text),
			FONT_PX,
			fill_color,
			"sans_strong",
			HORIZONTAL_ALIGNMENT_RIGHT,
			value_width
		)


static func _ratio_color(ratio: float, has_demand: bool) -> Color:
	if not has_demand:
		return UITokens.DOSSIER_INK_MUTED
	if ratio < 0.50:
		return UITokens.DOSSIER_OXBLOOD
	if ratio < 0.99:
		return UITokens.DOSSIER_BRASS
	return UITokens.DOSSIER_VERDIGRIS
