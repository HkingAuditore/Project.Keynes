extends DossierChart
class_name MilitaryCorpsHistoryChart

## 军团近 30 日图形动态：归队/战损双向柱 + 军饷走势线 + 仅列异动日事件。
## 替代原先把 30 天零变动记录逐行抄成 600px 文本墙的做法。

const PLOT_HEIGHT := 70.0
const HEADER_HEIGHT := 26.0
const EVENT_ROW_HEIGHT := 21.0
const MAX_EVENT_ROWS := 4
const PAD := 10.0

var _days: Array[Dictionary] = []
var _active_events: Array[Dictionary] = []
var _arrived_30 := 0
var _losses_30 := 0
var _payroll_30 := 0
var _hover_idx := -1
var _plot_rect := Rect2()

var text: String:
	get:
		if _days.is_empty():
			return "近 30 日暂无记录。"
		var lines := PackedStringArray()
		for ev in _active_events:
			lines.append("%s · 归队 %d 人 · 战损 %d 人 · 军饷 %s" % [
				WorldClock.date_text_for_day(int(ev.day)), int(ev.arrived),
				int(ev.lost), MilitaryViewModel._money_text(int(ev.payroll))])
		if lines.is_empty():
			var avg := int(round(float(_payroll_30) / maxf(1.0, float(_days.size()))))
			lines.append("近 30 日无人员变动 · 日均军饷 %s" % MilitaryViewModel._money_text(avg))
		return "\n".join(lines)


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_history(row: Dictionary) -> void:
	_arrived_30 = int(row.get("arrived_30", 0))
	_losses_30 = int(row.get("losses_30", 0))
	_payroll_30 = int(row.get("paid_payroll_30", 0))
	var raw: Array = row.get("history", [])
	_days.clear()
	_active_events.clear()
	# Snapshots publish newest-first; chart reads chronologically left-to-right.
	for i in range(raw.size() - 1, -1, -1):
		var ev: Dictionary = raw[i]
		_days.append({
			"day": int(ev.get("day", 0)),
			"arrived": int(ev.get("arrived", 0)),
			"lost": int(ev.get("lost", 0)),
			"payroll": int(ev.get("payroll", 0)),
		})
	for ev in raw:
		var arrived := int(ev.get("arrived", 0))
		var lost := int(ev.get("lost", 0))
		if arrived > 0 or lost > 0:
			_active_events.append({
				"day": int(ev.get("day", 0)),
				"arrived": arrived,
				"lost": lost,
				"payroll": int(ev.get("payroll", 0)),
			})
			if _active_events.size() >= MAX_EVENT_ROWS:
				break
	_hover_idx = -1
	var extra_h := 22.0 if _active_events.is_empty() else (float(_active_events.size()) * EVENT_ROW_HEIGHT + 8.0)
	var wanted := HEADER_HEIGHT + PLOT_HEIGHT + extra_h + PAD
	if absf(custom_minimum_size.y - wanted) > 0.5:
		custom_minimum_size.y = wanted
	tooltip_text = ""
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and _hover_idx >= 0:
		_hover_idx = -1
		tooltip_text = ""
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseMotion or _days.is_empty():
		return
	var pos := (event as InputEventMouseMotion).position
	var hit := -1
	if _plot_rect.has_point(pos) and _plot_rect.size.x > 1.0:
		var t := clampf((pos.x - _plot_rect.position.x) / _plot_rect.size.x, 0.0, 0.999)
		hit = clampi(int(floor(t * float(_days.size()))), 0, _days.size() - 1)
	if hit != _hover_idx:
		_hover_idx = hit
		if hit >= 0:
			var d: Dictionary = _days[hit]
			tooltip_text = "%s\n归队 +%d 人 · 战损 -%d 人\n实付军饷 %s" % [
				WorldClock.date_text_for_day(int(d.day)), int(d.arrived),
				int(d.lost), MilitaryViewModel._money_text(int(d.payroll))]
		else:
			tooltip_text = ""
		queue_redraw()


func _draw() -> void:
	var w := size.x
	if w < 60.0:
		return
	# Header legend row
	_text(Vector2(0.0, 15.0), "近 30 日人员与军饷走势", 12, UITokens.DOSSIER_INK_MUTED, "sans_strong")
	var lx := w
	for pair in [
		["军饷", UITokens.DOSSIER_BRASS, true],
		["战损", UITokens.DOSSIER_OXBLOOD, false],
		["归队", UITokens.DOSSIER_VERDIGRIS, false],
	]:
		var label := String(pair[0])
		var tw := _text_width(label, 11)
		lx -= tw
		_text(Vector2(lx, 15.0), label, 11, UITokens.DOSSIER_INK_MUTED)
		lx -= 12.0
		if bool(pair[2]):
			draw_line(Vector2(lx, 11.0), Vector2(lx + 8.0, 11.0), pair[1], 2.0, true)
		else:
			draw_rect(Rect2(Vector2(lx + 1.0, 7.0), Vector2(7.0, 7.0)), pair[1])
		lx -= 10.0

	_plot_rect = Rect2(Vector2(0.0, HEADER_HEIGHT), Vector2(w, PLOT_HEIGHT))
	_rounded_bar(_plot_rect, Color(UITokens.DOSSIER_PAPER_DEEP, 0.42), 4.0)
	draw_rect(_plot_rect, Color(UITokens.DOSSIER_RULE, 0.40), false, 1.0)

	if _days.is_empty():
		_text(Vector2(0.0, _plot_rect.get_center().y + 5.0), "暂无近 30 日记录", 12,
			UITokens.DOSSIER_INK_MUTED, "sans", HORIZONTAL_ALIGNMENT_CENTER, w)
		return

	var mid_y := _plot_rect.position.y + PLOT_HEIGHT * 0.52
	draw_line(Vector2(6.0, mid_y), Vector2(w - 6.0, mid_y), Color(UITokens.DOSSIER_RULE, 0.45), 1.0)

	var max_heads := 1
	var max_pay := 1
	var any_heads := false
	for d in _days:
		var a := int(d.arrived)
		var l := int(d.lost)
		if a > 0 or l > 0:
			any_heads = true
		max_heads = maxi(max_heads, maxi(a, l))
		max_pay = maxi(max_pay, int(d.payroll))

	var count := _days.size()
	var inner_w := maxf(12.0, w - 16.0)
	var step := inner_w / float(maxi(1, count))
	var bar_w := clampf(step * 0.56, 2.0, 12.0)
	var pay_pts := PackedVector2Array()
	var half_span := PLOT_HEIGHT * 0.38

	for i in count:
		var d: Dictionary = _days[i]
		var cx := 8.0 + step * (float(i) + 0.5)
		if i == _hover_idx:
			draw_rect(Rect2(Vector2(cx - step * 0.5, _plot_rect.position.y + 1.0),
				Vector2(step, PLOT_HEIGHT - 2.0)), Color(UITokens.DOSSIER_BRASS, 0.14))
		var arrived := int(d.arrived)
		if arrived > 0:
			var h := maxf(3.0, half_span * float(arrived) / float(max_heads))
			_rounded_bar(Rect2(Vector2(cx - bar_w * 0.5, mid_y - h), Vector2(bar_w, h)),
				UITokens.DOSSIER_VERDIGRIS, 1.5)
		var lost := int(d.lost)
		if lost > 0:
			var h := maxf(3.0, half_span * float(lost) / float(max_heads))
			_rounded_bar(Rect2(Vector2(cx - bar_w * 0.5, mid_y + 1.0), Vector2(bar_w, h)),
				UITokens.DOSSIER_OXBLOOD, 1.5)
		var pay_ratio := float(int(d.payroll)) / float(max_pay)
		var py := _plot_rect.end.y - 10.0 - (PLOT_HEIGHT - 20.0) * pay_ratio
		pay_pts.append(Vector2(cx, py))

	if pay_pts.size() >= 2:
		draw_polyline(pay_pts, Color(UITokens.DOSSIER_BRASS, 0.85), 1.8, true)
	elif pay_pts.size() == 1:
		draw_circle(pay_pts[0], 3.0, UITokens.DOSSIER_BRASS)

	if not any_heads:
		var avg := int(round(float(_payroll_30) / maxf(1.0, float(count))))
		_text(Vector2(0.0, _plot_rect.position.y + 18.0),
			"近 %d 日无人员变动 · 日均军饷 %s" % [count, MilitaryViewModel._money_text(avg)],
			12, UITokens.DOSSIER_INK_MUTED, "sans", HORIZONTAL_ALIGNMENT_CENTER, w)

	var foot_y := _plot_rect.end.y + 16.0
	if _active_events.is_empty():
		_text(Vector2(0.0, foot_y), "仅在发生归队或战损的日期列出明细；悬停上方图表可查看逐日军饷。",
			11, UITokens.DOSSIER_INK_MUTED)
		return
	for i in _active_events.size():
		var ev: Dictionary = _active_events[i]
		var y := foot_y + float(i) * EVENT_ROW_HEIGHT
		var date_str := WorldClock.date_text_for_day(int(ev.day))
		_text(Vector2(2.0, y), date_str, 12, UITokens.DOSSIER_INK_MUTED, "sans_strong")
		var x := 102.0
		if int(ev.arrived) > 0:
			var a_str := "+%s 归队" % UITokens.format_compact_number_cn(float(ev.arrived), 0)
			_text(Vector2(x, y), a_str, 12, UITokens.DOSSIER_VERDIGRIS, "sans_strong")
			x += _text_width(a_str, 12, "sans_strong") + 14.0
		if int(ev.lost) > 0:
			var l_str := "-%s 战损" % UITokens.format_compact_number_cn(float(ev.lost), 0)
			_text(Vector2(x, y), l_str, 12, UITokens.DOSSIER_OXBLOOD, "sans_strong")
		var pay_str := MilitaryViewModel._money_text(int(ev.payroll))
		var pw := _money_width(pay_str, 12, "numeral")
		_money_text(Vector2(w - pw, y), pay_str, 12, UITokens.DOSSIER_INK_SOFT, "numeral")
