extends DossierChart

## 军团兵力与战备仪表盘：堆叠兵力条 + 状态胶囊 + 双圆环核心战力（组织度/士气）
## + 三色后勤保障条（保障/口粮/军饷）。所有指标按健康度动态着色。

const METRICS := [
	["organization_q16", "组织度", "military.army.organization"],
	["morale_q16", "士气", "military.army.morale"],
	["supply_q16", "保障", "military.army.supply"],
	["ration_q16", "口粮", "military.supply.ration"],
	["pay_ratio_q16", "军饷满足", "military.army.pay"],
]
const UNIT_INKS := [UITokens.DOSSIER_OXBLOOD, UITokens.DOSSIER_VERDIGRIS,
	UITokens.DOSSIER_SLATE, UITokens.DOSSIER_UMBER]


static func build_pills(row: Dictionary, place: String, activity_text: String, fill_text: String) -> Array[Dictionary]:
	var front := int(row.get("front_id", 0))
	var activity := int(row.get("activity", 0))
	var fill_key := String(row.get("fill_status", ""))
	var fill_color := UITokens.DOSSIER_VERDIGRIS if fill_key == "full" else (
		UITokens.DOSSIER_OXBLOOD if fill_key in ["short", "unplanned"] else (
			UITokens.DOSSIER_BRASS if fill_key in ["marching", "settling"] else UITokens.DOSSIER_SLATE))
	return [
		{"text": place, "color": UITokens.DOSSIER_VERDIGRIS if front else UITokens.DOSSIER_SLATE},
		{"text": activity_text, "color": UITokens.DOSSIER_OXBLOOD if activity == 2 else UITokens.DOSSIER_BRASS},
		{"text": fill_text, "color": fill_color},
	]


static func apply_composition(bar: DossierStackedBar, row: Dictionary, unit_names: Dictionary) -> void:
	var pairs: PackedInt32Array = row.get("int_pairs", PackedInt32Array())
	if row.is_empty() or row.get("closing", false) or pairs.size() < 2:
		bar.visible = false
		return
	var segments: Array = []
	var total := 0
	for i in range(0, pairs.size(), 2):
		var unit_id := int(pairs[i])
		var qty := int(pairs[i + 1])
		if qty <= 0:
			continue
		total += qty
		segments.append({
			"id": str(unit_id),
			"label": String(unit_names.get(unit_id, "兵种 %d" % unit_id)),
			"value": float(qty),
			"text": UITokens.format_compact_number_cn(float(qty), 0),
			"color": UNIT_INKS[unit_id % UNIT_INKS.size()],
		})
	bar.visible = not segments.is_empty()
	if bar.visible:
		bar.set_segments("编制兵种构成", segments,
			"%s 人" % UITokens.format_compact_number_cn(float(total), 0))

var _counts := PackedInt64Array()
var _levels := PackedInt32Array()
var _route := ""
var _pills: Array[Dictionary] = []
var _values_text: PackedStringArray = PackedStringArray()
var _has_metrics := false

var text: String:
	get:
		var parts := PackedStringArray([_route])
		if _has_metrics:
			for i in mini(_values_text.size(), METRICS.size()):
				parts.append(METRICS[i][1] + " " + _values_text[i])
		return "　".join(parts)


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS
	_levels.resize(METRICS.size())
	_levels.fill(-1)
	_values_text.resize(METRICS.size())
	_values_text.fill("—")


func display(row: Dictionary, route: String, format: Callable, pills: Array[Dictionary] = []) -> void:
	_route = route
	_pills = pills
	var counts := PackedInt64Array([
		int(row.get("actual_heads", 0)),
		int(row.get("incoming_heads", 0)),
		int(row.get("unassigned_heads", 0)),
	])
	var any := false
	for i in METRICS.size():
		var level := int(row.get(METRICS[i][0], -1))
		any = any or level >= 0
		_levels[i] = level
		_values_text[i] = format.call(level)
	_counts = counts
	_has_metrics = any
	var has_bar := (counts[0] + counts[1] + counts[2]) > 0
	var top_h := (24.0 if has_bar else 0.0) + 26.0
	var gauges_h := 94.0 if any else 0.0
	var wanted := top_h + gauges_h + 6.0
	if absf(custom_minimum_size.y - wanted) > 0.5:
		custom_minimum_size.y = wanted
	tooltip_text = "实到 %d · 在途 %d · 待补 %d\n青绿 ≥80%%，黄铜 50–79%%，朱红 <50%%" % [
		counts[0], counts[1], counts[2]]
	queue_redraw()


func _draw() -> void:
	var w := size.x
	if w < 60.0:
		return
	var y := 0.0
	var total := (_counts[0] + _counts[1] + _counts[2]) if _counts.size() == 3 else 0
	if total > 0:
		var bar_h := 11.0
		var bar_rect := Rect2(Vector2(0.0, y + 3.0), Vector2(w, bar_h))
		_rounded_bar(bar_rect, UITokens.DOSSIER_TRACK, 4.0)
		var w_actual := w * float(_counts[0]) / float(total)
		var w_inc := w * float(_counts[1]) / float(total)
		if _counts[2] > 0:
			var rem_x := w_actual + w_inc
			var rem_w := maxf(0.0, w - rem_x)
			if rem_w > 1.0:
				_rounded_bar(Rect2(Vector2(rem_x, bar_rect.position.y), Vector2(rem_w, bar_h)),
					Color(UITokens.DOSSIER_OXBLOOD, 0.24), 3.0)
		if w_inc > 0.5:
			var inc_rect := Rect2(Vector2(w_actual, bar_rect.position.y), Vector2(w_inc, bar_h))
			_rounded_bar(inc_rect, UITokens.DOSSIER_BRASS, 3.0)
			for mark in range(ceili(inc_rect.position.x) + 3, floori(inc_rect.end.x) - 4, 8):
				draw_line(Vector2(mark, inc_rect.end.y - 1.0), Vector2(mark + 4, inc_rect.position.y + 1.0),
					Color(1.0, 0.95, 0.82, 0.7), 1.6, true)
		if w_actual > 0.5:
			_rounded_bar(Rect2(bar_rect.position, Vector2(w_actual, bar_h)), UITokens.DOSSIER_VERDIGRIS, 4.0)
		y += 22.0

	# Status pills row
	if not _pills.is_empty():
		var px := 0.0
		for pill in _pills:
			var label := String(pill.get("text", ""))
			if label.is_empty():
				continue
			var accent: Color = pill.get("color", UITokens.DOSSIER_INK_SOFT)
			var pw := _text_width(label, 12, "sans_strong") + 16.0
			if px + pw > w and px > 0.0:
				break
			var pill_rect := Rect2(Vector2(px, y), Vector2(pw, 21.0))
			_rounded_bar(pill_rect, Color(accent, 0.13), 4.0)
			draw_rect(pill_rect, Color(accent, 0.32), false, 1.0)
			_text(Vector2(px, y + 15.0), label, 12, accent, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, pw)
			px += pw + 6.0
	else:
		_text(Vector2(0.0, y + 15.0), _fit_text(_route, 12, w), 12, UITokens.DOSSIER_INK_MUTED)
	y += 28.0

	if not _has_metrics:
		return

	# Readiness dashboard: 2 circular rings (org, morale) + 3 horizontal bars (supply, ration, pay)
	var box := Rect2(Vector2(0.0, y), Vector2(w, 86.0))
	_rounded_bar(box, Color(UITokens.DOSSIER_PAPER_DEEP, 0.36), 5.0)
	draw_rect(box, Color(UITokens.DOSSIER_RULE, 0.35), false, 1.0)

	var left_w := clampf(w * 0.42, 168.0, 232.0)
	var ring_slot := left_w * 0.5
	for i in 2:
		var ratio := clampf(float(_levels[i]) / 65536.0, 0.0, 1.0) if _levels[i] >= 0 else -1.0
		var ink := UITokens.DOSSIER_INK_MUTED if ratio < 0.0 else MilitaryPaperStyle.ratio_ink(ratio)
		var cx := box.position.x + ring_slot * (float(i) + 0.5)
		var cy := box.position.y + 34.0
		var radius := 22.0
		draw_arc(Vector2(cx, cy), radius, 0.0, TAU, 36, UITokens.DOSSIER_TRACK, 5.0, true)
		if ratio > 0.001:
			draw_arc(Vector2(cx, cy), radius, -PI * 0.5, -PI * 0.5 + TAU * ratio, 36, ink, 5.0, true)
		var val := _values_text[i]
		_text(Vector2(cx - 24.0, cy + 5.0), val, 13, UITokens.DOSSIER_INK, "numeral",
			HORIZONTAL_ALIGNMENT_CENTER, 48.0)
		var lbl := String(METRICS[i][1])
		_text(Vector2(cx - ring_slot * 0.45, box.end.y - 10.0), lbl, 12,
			UITokens.DOSSIER_INK_MUTED, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, ring_slot * 0.9)

	var sep_x := box.position.x + left_w
	draw_line(Vector2(sep_x, box.position.y + 10.0), Vector2(sep_x, box.end.y - 10.0),
		Color(UITokens.DOSSIER_RULE, 0.45), 1.0)

	var rx := sep_x + 14.0
	var rw := maxf(80.0, box.end.x - rx - 14.0)
	var row_step := 25.0
	for k in 3:
		var idx := k + 2
		var ry := box.position.y + 13.0 + float(k) * row_step
		var ratio := clampf(float(_levels[idx]) / 65536.0, 0.0, 1.0) if _levels[idx] >= 0 else -1.0
		var ink := UITokens.DOSSIER_INK_MUTED if ratio < 0.0 else MilitaryPaperStyle.ratio_ink(ratio)
		IconCatalog.draw_icon(self, StringName(METRICS[idx][2]), Rect2(Vector2(rx, ry - 2.0), Vector2(16.0, 16.0)))
		var lbl := "军饷" if idx == 4 else String(METRICS[idx][1])
		_text(Vector2(rx + 22.0, ry + 11.0), lbl, 12, UITokens.DOSSIER_INK_SOFT, "sans_strong")
		var val := _values_text[idx]
		var val_w := 38.0
		_text(Vector2(rx + rw - val_w, ry + 11.0), val, 13,
			ink if ratio >= 0.0 and ratio < 0.8 else UITokens.DOSSIER_INK, "numeral",
			HORIZONTAL_ALIGNMENT_RIGHT, val_w)
		var track_x := rx + 62.0
		var track_w := maxf(24.0, rw - 62.0 - val_w - 8.0)
		var track := Rect2(Vector2(track_x, ry + 3.0), Vector2(track_w, 7.0))
		_rounded_bar(track, UITokens.DOSSIER_TRACK, 3.5)
		if ratio > 0.001:
			_rounded_bar(Rect2(track.position, Vector2(track_w * ratio, 7.0)), ink, 3.5)
