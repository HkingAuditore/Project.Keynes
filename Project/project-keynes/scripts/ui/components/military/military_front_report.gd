extends VBoxContainer

## A front's two windows are consumption and personnel observations. The
## event list below them is explicitly war-wide and may be truncated.
var _caption := UIControlParts.label()
var _empty := UIControlParts.label()
var _totals := FrontReportChart.new()
var _days := DossierBarList.new()
var _day_rows := []
var _trend := UIControlParts.label()
var _events := UIControlParts.label()
var _toggle := UIControlParts.button()
var _supply := UIControlParts.button()
var _roster := UIControlParts.button()
var _country := 0
var _war := 0
var _front := 0
var _corps := 0
var _log := ""


class FrontReportChart extends DossierChart:
	var _now: Dictionary = {}
	var _prior: Dictionary = {}
	var _quiet := false

	var text: String:
		get:
			if _now.is_empty():
				return ""
			if _quiet:
				return "近期无交战或人员变动。"
			return "控地 %+d 格　归队 %d 人　伤亡 %d 人" % [
				int(_now.get("control", 0)), int(_now.get("arrivals", 0)), int(_now.get("losses", 0))]

	func _init() -> void:
		super()
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_PASS

	func set_periods(now: Dictionary, prior: Dictionary) -> void:
		_now = now
		_prior = prior
		_quiet = not now.is_empty() and int(now.get("control", 0)) == 0 \
			and int(now.get("arrivals", 0)) == 0 and int(now.get("losses", 0)) == 0 \
			and int(now.get("heads", 0)) == 0 and int(now.get("organization_q16", -1)) < 0 \
			and int(now.get("ration_q16", -1)) < 0
		var wanted := 0.0 if now.is_empty() else (30.0 if _quiet else 88.0)
		if absf(custom_minimum_size.y - wanted) > 0.5:
			custom_minimum_size.y = wanted
		queue_redraw()

	func _pct(q: int) -> String:
		if q < 0:
			return "—"
		return "%d%%" % (100 if q >= 65536 else mini(99, roundi(q * 100.0 / 65536.0)))

	func _draw() -> void:
		if _now.is_empty() or size.x < 60.0:
			return
		var w := size.x
		if _quiet:
			var box := Rect2(Vector2.ZERO, Vector2(w, 26.0))
			_rounded_bar(box, Color(UITokens.DOSSIER_PAPER_DEEP, 0.35), 4.0)
			_text(Vector2(0.0, 17.0), "近期无交战或人员变动", 12,
				UITokens.DOSSIER_INK_MUTED, "sans", HORIZONTAL_ALIGNMENT_CENTER, w)
			return
		# 3 KPI tiles: 控地变化 / 归队 / 伤亡
		var gap := 8.0
		var tile_w := (w - gap * 2.0) / 3.0
		var tile_h := 46.0
		var ctrl := int(_now.get("control", 0))
		var arr := int(_now.get("arrivals", 0))
		var loss := int(_now.get("losses", 0))
		var tiles := [
			{
				"label": "控地变化",
				"value": ("%+d 格" % ctrl) if ctrl != 0 else "持平",
				"color": UITokens.DOSSIER_VERDIGRIS if ctrl > 0 else (
					UITokens.DOSSIER_OXBLOOD if ctrl < 0 else UITokens.DOSSIER_INK_MUTED),
			},
			{
				"label": "补员归队",
				"value": ("+%s" % UITokens.format_compact_number_cn(float(arr), 0)) if arr > 0 else "0",
				"color": UITokens.DOSSIER_VERDIGRIS if arr > 0 else UITokens.DOSSIER_INK_MUTED,
			},
			{
				"label": "战线伤亡",
				"value": ("-%s" % UITokens.format_compact_number_cn(float(loss), 0)) if loss > 0 else "0",
				"color": UITokens.DOSSIER_OXBLOOD if loss > 0 else UITokens.DOSSIER_INK_MUTED,
			},
		]
		for i in 3:
			var tx := float(i) * (tile_w + gap)
			var rect := Rect2(Vector2(tx, 0.0), Vector2(tile_w, tile_h))
			_rounded_bar(rect, Color(UITokens.DOSSIER_PAPER_DEEP, 0.42), 4.0)
			draw_rect(rect, Color(UITokens.DOSSIER_RULE, 0.36), false, 1.0)
			var t: Dictionary = tiles[i]
			_text(Vector2(tx + 8.0, 15.0), t.label, 11, UITokens.DOSSIER_INK_MUTED, "sans_strong")
			_text(Vector2(tx + 8.0, 36.0), t.value, 16, t.color, "numeral")

		# Bottom comparison strip: 实员 / 组织度 / 口粮 (prior -> now)
		var strip := Rect2(Vector2(0.0, tile_h + 6.0), Vector2(w, 30.0))
		_rounded_bar(strip, Color(UITokens.DOSSIER_PAPER_DEEP, 0.28), 4.0)
		var items: Array[Dictionary] = []
		var heads_now := int(_now.get("heads", 0))
		var heads_str := UITokens.format_compact_number_cn(float(heads_now), 0)
		var heads_col := UITokens.DOSSIER_INK
		if not _prior.is_empty():
			var hp := int(_prior.get("heads", 0))
			if hp != heads_now:
				heads_str = "%s→%s" % [UITokens.format_compact_number_cn(float(hp), 0), heads_str]
				heads_col = UITokens.DOSSIER_VERDIGRIS if heads_now > hp else UITokens.DOSSIER_OXBLOOD
		items.append({"k": "实员", "v": heads_str, "c": heads_col})

		var org_now := int(_now.get("organization_q16", -1))
		if org_now >= 0:
			var org_str := _pct(org_now)
			var org_col := MilitaryPaperStyle.ratio_ink(float(org_now) / 65536.0)
			if not _prior.is_empty() and int(_prior.get("organization_q16", -1)) >= 0:
				var op := int(_prior.get("organization_q16", -1))
				if _pct(op) != org_str:
					org_str = "%s→%s" % [_pct(op), org_str]
			items.append({"k": "组织度", "v": org_str, "c": org_col})

		var rat_now := int(_now.get("ration_q16", -1))
		if rat_now >= 0:
			var rat_str := _pct(rat_now)
			var rat_col := MilitaryPaperStyle.ratio_ink(float(rat_now) / 65536.0)
			if not _prior.is_empty() and int(_prior.get("ration_q16", -1)) >= 0:
				var rp := int(_prior.get("ration_q16", -1))
				if _pct(rp) != rat_str:
					rat_str = "%s→%s" % [_pct(rp), rat_str]
			items.append({"k": "口粮", "v": rat_str, "c": rat_col})

		var col_w := w / float(maxi(1, items.size()))
		for i in items.size():
			var ix := float(i) * col_w + 8.0
			var it: Dictionary = items[i]
			_text(Vector2(ix, strip.position.y + 19.0), it.k, 11, UITokens.DOSSIER_INK_MUTED, "sans_strong")
			var kw := _text_width(it.k, 11, "sans_strong") + 6.0
			_text(Vector2(ix + kw, strip.position.y + 19.0),
				_fit_text(it.v, 12, maxf(30.0, col_w - kw - 12.0), "numeral"),
				12, it.c, "numeral")


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	var header := UIControlParts.h_flow_container()
	header.add_theme_constant_override("h_separation", 10)
	add_child(header)
	var title := UIControlParts.h_box_container()
	title.add_theme_constant_override("separation", 6)
	header.add_child(title)
	title.add_child(MilitaryPaperStyle.sticker("military.war.front", 28))
	for label in [_caption, _empty]:
		label.theme_type_variation = &"PKDossierKicker"
		title.add_child(label)
	_empty.text = "本期暂无记录"
	_supply.text = "查看后勤"
	_roster.text = "查看军团"
	_toggle.text = "本场战争纪要"
	_toggle.toggle_mode = true
	_toggle.toggled.connect(func(on): _events.visible = on and not _log.is_empty())
	for button in [_supply, _roster, _toggle]:
		MilitaryPaperStyle.ink_link(button)
		header.add_child(button)
	add_child(_totals)
	_days.label_width = 88
	_days.value_width = 76
	_days.row_height = 24
	_days.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_days)
	for label in [_trend, _events]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(label)
	_trend.theme_type_variation = &"PKDossierCaption"
	_events.theme_type_variation = &"PKDossierCaption"
	_events.visible = false
	_totals.tooltip_text = "近两期战线控地、补员、伤亡及实员/组织度/口粮对比。"


func bind_workspace(workspace) -> void:
	_supply.pressed.connect(_navigate.bind(workspace, false))
	_roster.pressed.connect(_navigate.bind(workspace, true))


func _navigate(workspace, roster: bool) -> void:
	var snap: Dictionary = workspace._vm.snapshot()
	if workspace.current_chapter() != "war" or not workspace._vm.available() or snap.get("country") != _country:
		return
	for line in snap.get("fronts", []):
		if line.war_id != _war or line.front_id != _front:
			continue
		if not roster:
			workspace.open_logistics(_front)
			return
		for group in snap.get("corps", []):
			if group.id == _corps and group.front_id == _front and not group.closing:
				workspace.open_corps(_corps)
				return


func set_war(vm, war: int) -> void:
	var country := int(vm.snapshot().get("country", 0))
	if _war != war or _country != country:
		_toggle.button_pressed = false
	_country = country
	_war = war
	var rows := PackedStringArray()
	for event in vm.war_log(war):
		rows.append("%s · %s　%s" % [WorldClock.date_text_for_day(int(event.day)), event.kind, event.text])
	_log = "\n".join(rows)
	_events.text = _log
	_toggle.visible = not rows.is_empty()
	_events.visible = _toggle.button_pressed and not rows.is_empty()


func _show_days(now: Dictionary) -> void:
	var rows := []
	if not now.is_empty() and int(now.get("ration_days", 0)) > 0 and int(now.get("short_days", 0)) > 0:
		rows.append({
			"icon": &"military.supply.ration",
			"label": "口粮短缺",
			"value": float(now.short_days) / float(now.ration_days),
			"color": UITokens.DOSSIER_OXBLOOD,
			"text": "%d / %d 日" % [now.short_days, now.ration_days],
			"tooltip": "本期内口粮未足额供应的天数。",
		})
	_days.visible = not rows.is_empty()
	if rows != _day_rows:
		_day_rows = rows
		_days.set_rows(rows)


func show_line(line: Dictionary, selected: Dictionary) -> void:
	_front = line.front_id
	_corps = int(selected.get("id", 0)) if selected.get("front_id", 0) == _front else 0
	_roster.visible = _corps != 0
	_roster.tooltip_text = "查看军团：" + String(selected.get("name", ""))
	var periods: Array = line.get("periods", [])
	var window := int(line.get("period_days", 14))
	var now: Dictionary = periods[0] if periods.size() == 2 and periods[0].samples > 0 else {}
	var prior: Dictionary = periods[1] if periods.size() == 2 and periods[1].samples > 0 else {}
	_caption.text = "近 %d 日战况" % window
	_caption.visible = not now.is_empty()
	_empty.visible = now.is_empty()
	_totals.set_periods(now, prior)
	_totals.visible = not now.is_empty()
	_show_days(now)
	if not now.is_empty():
		_trend.text = "统计截至 %s" % WorldClock.date_text_for_day(int(now.last))
		_trend.visible = true
	else:
		_trend.text = ""
		_trend.visible = false
