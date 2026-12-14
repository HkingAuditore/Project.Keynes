extends DossierChart
class_name MilitarySupplyPipeline

## 战线补给流可视化：将每类军需的「需求 / 仓发 / 就地 / 实供 / 缺口瓶颈」
## 绘制为紧凑条带与流水线卡片，统一换算为真实物资单位（消除千分之一件漏出）。

const SUPPLY_CLASSES := [
	{"label": "口粮", "icon": &"military.supply.ration"},
	{"label": "饲料", "icon": &"military.supply.fodder"},
	{"label": "弹药", "icon": &"military.good.ammunition"},
	{"label": "燃料", "icon": &"military.good.fuel"},
	{"label": "维护品", "icon": &"military.supply.equipment"},
	{"label": "装备", "icon": &"military.good.body_armor"},
]

const SHORTAGES := {
	"disconnected": "陆路不通",
	"carriers": "缺载运工具",
	"lift": "运力不足",
	"transit": "仓库在途",
	"ordered": "补仓采买中",
	"competition": "他线优先",
	"storage": "仓容不足",
	"funds": "军费不足",
	"market": "货源不足",
	"overload": "超出单日运力",
}

var detailed := false
var _rows: Array[Dictionary] = []

var text: String:
	get:
		var lines := PackedStringArray()
		for row in _rows:
			var cls: Dictionary = _class_meta(int(row.get("class_id", 0)))
			var need := int(row.get("daily_need", 0))
			var met := int(row.get("fulfilled", 0))
			var pct := int(round(100.0 * float(met) / float(maxi(1, need)))) if need > 0 else 100
			var parts := PackedStringArray([cls.label])
			if detailed:
				if int(row.get("requested", 0)) > 0:
					parts.append("申请 %s" % MilitaryPaperStyle.format_goods(int(row.get("requested", 0))))
				if int(row.get("dispatched", 0)) > 0:
					parts.append("仓发 %s" % MilitaryPaperStyle.format_goods(int(row.get("dispatched", 0))))
				if int(row.get("local_orders", 0)) > 0:
					parts.append("就地 %s" % MilitaryPaperStyle.format_goods(int(row.get("local_orders", 0))))
			if need > 0:
				parts.append("实供 %s/%s（%d%%）" % [
					MilitaryPaperStyle.format_goods(met),
					MilitaryPaperStyle.format_goods(need), pct])
			var tags := _reason_tags(row)
			if not tags.is_empty():
				parts.append("瓶颈：" + "、".join(tags))
			lines.append(" · ".join(parts))
		return "\n".join(lines)


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_flows(flows: Array, p_detailed := false) -> void:
	detailed = p_detailed
	var next: Array[Dictionary] = []
	var tips := PackedStringArray()
	for flow_val in flows:
		var flow: Dictionary = flow_val
		var need := int(flow.get("daily_need", 0))
		var req := int(flow.get("requested", 0))
		var disp := int(flow.get("dispatched", 0))
		var loc := int(flow.get("local_orders", 0))
		var rem := int(flow.get("remaining", 0))
		if need <= 0 and req <= 0 and disp <= 0 and loc <= 0 and rem <= 0:
			continue
		next.append(flow)
		var cls := _class_meta(int(flow.get("class_id", 0)))
		var met := int(flow.get("fulfilled", 0))
		var line := "%s：日需 %s · 实供 %s" % [cls.label,
			MilitaryPaperStyle.format_goods(need), MilitaryPaperStyle.format_goods(met)]
		if disp > 0 or loc > 0:
			line += "（仓发 %s，就地 %s）" % [
				MilitaryPaperStyle.format_goods(disp), MilitaryPaperStyle.format_goods(loc)]
		var tags := _reason_tags(flow)
		if not tags.is_empty():
			line += " · 瓶颈：" + "、".join(tags)
		tips.append(line)
	_rows = next
	visible = not _rows.is_empty()
	tooltip_text = "\n".join(tips)
	_update_height()
	queue_redraw()


func _update_height() -> void:
	var total := 0.0
	for row in _rows:
		var has_tags := not _reason_tags(row).is_empty() or int(row.get("remaining", 0)) > 0
		if detailed:
			total += 72.0 if has_tags else 52.0
		else:
			total += 44.0 if has_tags else 26.0
		total += 6.0
	var wanted := maxf(0.0, total - 6.0)
	if absf(custom_minimum_size.y - wanted) > 0.5:
		custom_minimum_size.y = wanted


func _draw() -> void:
	if _rows.is_empty() or size.x < 60.0:
		return
	var y := 0.0
	for row in _rows:
		if detailed:
			y += _draw_detailed_row(y, row) + 6.0
		else:
			y += _draw_compact_row(y, row) + 6.0


func _draw_compact_row(y: float, row: Dictionary) -> float:
	var w := size.x
	var cls := _class_meta(int(row.get("class_id", 0)))
	var need := int(row.get("daily_need", 0))
	var met := int(row.get("fulfilled", 0))
	var ratio := clampf(float(met) / float(maxi(1, need)), 0.0, 1.0) if need > 0 else 1.0
	var ink := MilitaryPaperStyle.ratio_ink(ratio)
	IconCatalog.draw_icon(self, cls.icon, Rect2(Vector2(0.0, y + 3.0), Vector2(16.0, 16.0)))
	_text(Vector2(22.0, y + 15.0), cls.label, 12, UITokens.DOSSIER_INK_SOFT, "sans_strong")
	var val_str := "%d%%" % roundi(ratio * 100.0) if need > 0 else "充足"
	var detail_str := "%s/%s" % [MilitaryPaperStyle.format_goods(met), MilitaryPaperStyle.format_goods(need)] if need > 0 else ""
	var right_str := "%s  %s" % [detail_str, val_str] if (not detail_str.is_empty() and w >= 280.0) else val_str
	var val_w := maxf(46.0, _text_width(right_str, 12, "numeral") + 4.0)
	_text(Vector2(w - val_w, y + 15.0), right_str, 12,
		ink if ratio < 0.99 else UITokens.DOSSIER_INK, "numeral", HORIZONTAL_ALIGNMENT_RIGHT, val_w)
	var bar_x := 76.0
	var bar_w := maxf(24.0, w - bar_x - val_w - 8.0)
	var track := Rect2(Vector2(bar_x, y + 7.0), Vector2(bar_w, 8.0))
	_rounded_bar(track, UITokens.DOSSIER_TRACK, 4.0)
	if ratio > 0.001:
		_rounded_bar(Rect2(track.position, Vector2(bar_w * ratio, 8.0)), ink, 4.0)
	var tags := _reason_tags(row)
	var rem := int(row.get("remaining", 0))
	if tags.is_empty() and rem <= 0:
		return 26.0
	var py := y + 23.0
	var px := 22.0
	if tags.is_empty() and rem > 0:
		tags.append("尚缺 %s" % MilitaryPaperStyle.format_goods(rem))
	for tag in tags:
		var tw := _text_width(tag, 11, "sans_strong") + 12.0
		if px + tw > w and px > 22.0:
			break
		var pill := Rect2(Vector2(px, py), Vector2(tw, 18.0))
		_rounded_bar(pill, Color(UITokens.DOSSIER_OXBLOOD, 0.12), 3.0)
		draw_rect(pill, Color(UITokens.DOSSIER_OXBLOOD, 0.34), false, 1.0)
		_text(Vector2(px, py + 13.0), tag, 11, UITokens.DOSSIER_OXBLOOD, "sans_strong",
			HORIZONTAL_ALIGNMENT_CENTER, tw)
		px += tw + 5.0
	return 44.0


func _draw_detailed_row(y: float, row: Dictionary) -> float:
	var w := size.x
	var cls := _class_meta(int(row.get("class_id", 0)))
	var need := int(row.get("daily_need", 0))
	var met := int(row.get("fulfilled", 0))
	var req := int(row.get("requested", 0))
	var disp := int(row.get("dispatched", 0))
	var loc := int(row.get("local_orders", 0))
	var rem := int(row.get("remaining", 0))
	var tags := _reason_tags(row)
	var h := 72.0 if (not tags.is_empty() or rem > 0) else 52.0
	var card := Rect2(Vector2(0.0, y), Vector2(w, h))
	_rounded_bar(card, Color(UITokens.DOSSIER_PAPER_DEEP, 0.36), 4.0)
	draw_rect(card, Color(UITokens.DOSSIER_RULE, 0.38), false, 1.0)

	var ratio := clampf(float(met) / float(maxi(1, need)), 0.0, 1.0) if need > 0 else 1.0
	var ink := MilitaryPaperStyle.ratio_ink(ratio)
	IconCatalog.draw_icon(self, cls.icon, Rect2(Vector2(8.0, y + 6.0), Vector2(16.0, 16.0)))
	_text(Vector2(28.0, y + 18.0), cls.label, 13, UITokens.DOSSIER_INK, "sans_strong")
	var pct_text := "%d%%" % roundi(ratio * 100.0) if need > 0 else "充足"
	var pct_w := 44.0
	_text(Vector2(w - pct_w - 8.0, y + 18.0), pct_text, 13, ink, "numeral", HORIZONTAL_ALIGNMENT_RIGHT, pct_w)
	var bar_x := 82.0
	var bar_w := maxf(30.0, w - bar_x - pct_w - 18.0)
	var track := Rect2(Vector2(bar_x, y + 11.0), Vector2(bar_w, 6.0))
	_rounded_bar(track, UITokens.DOSSIER_TRACK, 3.0)
	if ratio > 0.001:
		_rounded_bar(Rect2(track.position, Vector2(bar_w * ratio, 6.0)), ink, 3.0)

	# Stage flow line: 需求 -> 仓发 / 就地 -> 实供
	var stages: Array[Dictionary] = []
	if need > 0:
		stages.append({"label": "日需 " + MilitaryPaperStyle.format_goods(need), "color": UITokens.DOSSIER_INK_SOFT})
	elif req > 0:
		stages.append({"label": "申请 " + MilitaryPaperStyle.format_goods(req), "color": UITokens.DOSSIER_INK_SOFT})
	if disp > 0:
		stages.append({"label": "仓发 " + MilitaryPaperStyle.format_goods(disp), "color": UITokens.DOSSIER_BRASS})
	if loc > 0:
		stages.append({"label": "就地 " + MilitaryPaperStyle.format_goods(loc), "color": UITokens.DOSSIER_SLATE})
	if need > 0:
		stages.append({"label": "实供 " + MilitaryPaperStyle.format_goods(met), "color": ink})
	var sx := 10.0
	var sy := y + 39.0
	for i in stages.size():
		if i > 0:
			_text(Vector2(sx, sy), "→", 11, UITokens.DOSSIER_INK_MUTED)
			sx += 14.0
		var st: Dictionary = stages[i]
		var sw := _text_width(st.label, 11, "sans_strong")
		if sx + sw > w - 8.0:
			break
		_text(Vector2(sx, sy), st.label, 11, st.color, "sans_strong")
		sx += sw + 6.0

	if not tags.is_empty() or rem > 0:
		var px := 10.0
		var py := y + 49.0
		var display_tags := tags.duplicate()
		if display_tags.is_empty() and rem > 0:
			display_tags.append("缺口 %s" % MilitaryPaperStyle.format_goods(rem))
		for tag in display_tags:
			var tw := _text_width(tag, 10, "sans_strong") + 10.0
			if px + tw > w - 8.0 and px > 10.0:
				break
			var pill := Rect2(Vector2(px, py), Vector2(tw, 16.0))
			_rounded_bar(pill, Color(UITokens.DOSSIER_OXBLOOD, 0.12), 3.0)
			_text(Vector2(px, py + 12.0), tag, 10, UITokens.DOSSIER_OXBLOOD, "sans_strong",
				HORIZONTAL_ALIGNMENT_CENTER, tw)
			px += tw + 5.0
	return h


static func _class_meta(class_id: int) -> Dictionary:
	if class_id >= 0 and class_id < SUPPLY_CLASSES.size():
		return SUPPLY_CLASSES[class_id]
	return {"label": "军需", "icon": &"military.army.supply"}


static func _reason_tags(row: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var reasons: Dictionary = row.get("reasons", {})
	for code in SHORTAGES:
		var amt := int(reasons.get(code, 0))
		if amt > 0:
			out.append("%s %s" % [SHORTAGES[code], MilitaryPaperStyle.format_goods(amt)])
	return out
