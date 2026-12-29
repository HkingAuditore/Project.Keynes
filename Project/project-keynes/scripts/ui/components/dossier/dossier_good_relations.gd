extends DossierChart
class_name DossierGoodRelations

## 物资「替代与品级」自绘羊皮纸卡片内容：
## - 上半部：居民消费替代组（按满足品级从低到高横排档位卡，当前物资绯红框高亮）
## - 下半部：工业生产替代角色（按质量等级与效率从低到高紧凑列行）
## 所有价格读数均复用 DossierChart._money_text / _money_text_right，保证左侧带手绘金币图标。
## 点击任意其他替代品会发出 good_selected(good_id) 以便原地切换物资卷宗。

signal good_selected(good_id: String)

const SECTION_GAP := 12.0
const HEADER_H := 22.0
const CARD_H := 62.0
const CARD_GAP := 6.0
const CARD_MIN_W := 102.0
const NOTE_H := 20.0
const ROLE_ROW_H := 26.0
const ROLE_GAP := 2.0
const TOGGLE_H := 22.0
const MAX_COLLAPSED_CARDS := 5

var _model: Dictionary = {}
var _expanded_needs: Dictionary = {}
var _hit_rects: Array[Dictionary] = [] # {rect: Rect2, kind: "good"|"toggle", id: String, tooltip: String, selectable: bool}
var _hover_idx := -1
var _cached_width := -1.0


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_on_resized)


func set_model(model: Dictionary) -> void:
	_model = model if model is Dictionary else {}
	_hover_idx = -1
	_cached_width = -1.0
	_rebuild_layout(maxf(size.x, 300.0))
	queue_redraw()


func has_content() -> bool:
	var cg: Array = _model.get("consumer_groups", [])
	var pr: Array = _model.get("production_roles", [])
	return not cg.is_empty() or not pr.is_empty()


func _on_resized() -> void:
	if absf(size.x - _cached_width) > 1.0:
		_rebuild_layout(maxf(size.x, 300.0))
		queue_redraw()


func _visible_consumer_items(group: Dictionary) -> Dictionary:
	var nid := String(group.get("need_id", ""))
	var items: Array = group.get("items", [])
	var expanded := bool(_expanded_needs.get(nid, false))
	if expanded or items.size() <= MAX_COLLAPSED_CARDS:
		return {"items": items, "can_toggle": items.size() > MAX_COLLAPSED_CARDS, "expanded": expanded, "hidden_count": 0}
	var current_idx := -1
	for i in range(items.size()):
		if bool((items[i] as Dictionary).get("is_current", false)):
			current_idx = i
			break
	var keep := {}
	keep[0] = true
	keep[items.size() - 1] = true
	if current_idx >= 0:
		keep[current_idx] = true
		if current_idx - 1 >= 0:
			keep[current_idx - 1] = true
		if current_idx + 1 < items.size():
			keep[current_idx + 1] = true
	var indices: Array[int] = []
	for k in keep.keys():
		indices.append(int(k))
	indices.sort()
	var shown := []
	for idx in indices:
		shown.append(items[idx])
	return {
		"items": shown,
		"can_toggle": true,
		"expanded": false,
		"hidden_count": maxi(0, items.size() - shown.size()),
	}


func _cards_per_row(width: float) -> int:
	return clampi(int(floor((width + CARD_GAP) / (CARD_MIN_W + CARD_GAP))), 2, 4)


func _rebuild_layout(width: float) -> float:
	_cached_width = width
	_hit_rects.clear()
	var y := 0.0
	var consumer_groups: Array = _model.get("consumer_groups", [])
	var production_roles: Array = _model.get("production_roles", [])

	for g_idx in range(consumer_groups.size()):
		if g_idx > 0:
			y += SECTION_GAP
		var group: Dictionary = consumer_groups[g_idx]
		y += HEADER_H + 4.0
		var vis := _visible_consumer_items(group)
		var items: Array = vis.get("items", [])
		var cols := _cards_per_row(width)
		cols = mini(cols, maxi(1, items.size()))
		var card_w := (width - CARD_GAP * float(cols - 1)) / float(cols)
		var row_count := int(ceil(float(items.size()) / float(cols)))
		for i in range(items.size()):
			var col := i % cols
			var r := i / cols
			var rect := Rect2(
				float(col) * (card_w + CARD_GAP),
				y + float(r) * (CARD_H + CARD_GAP),
				card_w,
				CARD_H
			)
			var item: Dictionary = items[i]
			_hit_rects.append({
				"rect": rect,
				"kind": "good",
				"id": String(item.get("good_id", "")),
				"tooltip": _consumer_tooltip(group, item),
				"selectable": not bool(item.get("is_current", false)),
			})
		y += float(row_count) * CARD_H + float(maxi(0, row_count - 1)) * CARD_GAP

		if bool(vis.get("can_toggle", false)):
			y += 4.0
			var toggle_rect := Rect2(width - 108.0, y, 108.0, TOGGLE_H)
			_hit_rects.append({
				"rect": toggle_rect,
				"kind": "toggle",
				"id": String(group.get("need_id", "")),
				"tooltip": "收起其他替代品" if bool(vis.get("expanded", false)) else "显示该需求组全部替代品",
				"selectable": true,
			})
			y += TOGGLE_H

		var note_text := _consumer_note_text(group)
		if not note_text.is_empty():
			y += 4.0 + NOTE_H

	if not consumer_groups.is_empty() and not production_roles.is_empty():
		y += SECTION_GAP + 1.0 + SECTION_GAP * 0.75

	for r_idx in range(production_roles.size()):
		if r_idx > 0:
			y += SECTION_GAP
		var role: Dictionary = production_roles[r_idx]
		y += HEADER_H + 4.0
		var items: Array = role.get("items", [])
		for i in range(items.size()):
			var item: Dictionary = items[i]
			var rect := Rect2(0.0, y + float(i) * (ROLE_ROW_H + ROLE_GAP), width, ROLE_ROW_H)
			_hit_rects.append({
				"rect": rect,
				"kind": "good",
				"id": String(item.get("good_id", "")),
				"tooltip": _production_tooltip(role, item),
				"selectable": not bool(item.get("is_current", false)),
			})
		y += float(items.size()) * ROLE_ROW_H + float(maxi(0, items.size() - 1)) * ROLE_GAP

	custom_minimum_size.y = maxf(y, 0.0)
	return y


func _draw() -> void:
	if not has_content():
		return
	var width := maxf(size.x, 300.0)
	if absf(width - _cached_width) > 1.0:
		_rebuild_layout(width)
	var y := 0.0
	var consumer_groups: Array = _model.get("consumer_groups", [])
	var production_roles: Array = _model.get("production_roles", [])

	var ink := UITokens.DOSSIER_INK
	var muted := UITokens.DOSSIER_INK_MUTED
	var oxblood := UITokens.DOSSIER_OXBLOOD
	var brass := UITokens.DOSSIER_BRASS
	var hit_cursor := 0

	for g_idx in range(consumer_groups.size()):
		if g_idx > 0:
			y += SECTION_GAP
		var group: Dictionary = consumer_groups[g_idx]
		var need_name := String(group.get("need_name", ""))
		_draw_section_header(width, y, &"population.heart", "所属需求：%s" % need_name, "品级阶梯 →", ink, muted)
		y += HEADER_H + 4.0

		var vis := _visible_consumer_items(group)
		var items: Array = vis.get("items", [])
		var current_grade := int(group.get("current_grade_pct", 0))
		var cols := mini(_cards_per_row(width), maxi(1, items.size()))
		var row_count := int(ceil(float(items.size()) / float(cols)))

		for i in range(items.size()):
			var entry: Dictionary = _hit_rects[hit_cursor]
			var hovered := (hit_cursor == _hover_idx)
			hit_cursor += 1
			_draw_consumer_card(entry.rect, items[i], current_grade, hovered, ink, muted, oxblood, brass)

		y += float(row_count) * CARD_H + float(maxi(0, row_count - 1)) * CARD_GAP

		if bool(vis.get("can_toggle", false)):
			y += 4.0
			var t_entry: Dictionary = _hit_rects[hit_cursor]
			var t_hovered := (hit_cursor == _hover_idx)
			hit_cursor += 1
			var t_label := "收起 ▴" if bool(vis.get("expanded", false)) else "展开全部 (%d) ▾" % int(group.get("total_tiers", 0))
			var t_color := oxblood if t_hovered else muted
			_text(Vector2(t_entry.rect.position.x, t_entry.rect.position.y + 15.0), t_label, 11, t_color, "sans", HORIZONTAL_ALIGNMENT_RIGHT, t_entry.rect.size.x)
			y += TOGGLE_H

		var note_text := _consumer_note_text(group)
		if not note_text.is_empty():
			y += 4.0
			_draw_consumer_note(width, y, group, note_text, muted, brass)
			y += NOTE_H

	if not consumer_groups.is_empty() and not production_roles.is_empty():
		y += SECTION_GAP
		var line_color := Color(UITokens.DOSSIER_RULE, 0.28)
		draw_line(Vector2(0.0, y), Vector2(width, y), line_color, 1.0)
		y += 1.0 + SECTION_GAP * 0.75

	for r_idx in range(production_roles.size()):
		if r_idx > 0:
			y += SECTION_GAP
		var role: Dictionary = production_roles[r_idx]
		var role_name := String(role.get("role_name", ""))
		var cur_q := int(role.get("current_quality", 0))
		var is_mil := bool(role.get("is_military_gear", false))
		var hdr_left := ("装备替代类别：%s" if is_mil else "原料替代角色：%s") % role_name
		var hdr_right := ("当前代际 Lv.%d" if is_mil else "当前质量 Lv.%d") % cur_q
		_draw_section_header(width, y, &"economy.building.factory", hdr_left, hdr_right, ink, muted)
		y += HEADER_H + 4.0

		var items: Array = role.get("items", [])
		for i in range(items.size()):
			var entry: Dictionary = _hit_rects[hit_cursor]
			var hovered := (hit_cursor == _hover_idx)
			hit_cursor += 1
			_draw_production_row(entry.rect, items[i], cur_q, hovered, ink, muted, oxblood, brass)
		y += float(items.size()) * ROLE_ROW_H + float(maxi(0, items.size() - 1)) * ROLE_GAP


func _draw_section_header(width: float, y: float, icon_key: StringName, left_text: String, right_text: String, ink: Color, muted: Color) -> void:
	_icon(icon_key, Rect2(0.0, y + 3.0, 15.0, 15.0), ink)
	var tx := 20.0
	var right_w := _text_width(right_text, 11, "sans")
	_text(Vector2(tx, y + 15.0), _fit_text(left_text, 12, maxf(40.0, width - tx - right_w - 8.0), "sans"), 12, ink, "sans")
	_text(Vector2(width - right_w, y + 15.0), right_text, 11, muted, "sans")


func _draw_consumer_card(rect: Rect2, item: Dictionary, current_grade: int, hovered: bool, ink: Color, muted: Color, oxblood: Color, brass: Color) -> void:
	var is_current := bool(item.get("is_current", false))
	var grade_pct := int(item.get("grade_pct", 0))
	var rank := int(item.get("tier_rank", 1))
	var service_mult := float(item.get("service_mult", 1.0))
	var in_stock := bool(item.get("in_stock", false))
	var has_market := bool(item.get("has_market", false))
	var has_price := bool(item.get("has_price", false))
	var price_text := String(item.get("price_text", ""))
	var is_higher := not is_current and grade_pct > current_grade

	var bg: Color
	var border: Color
	var border_w := 1.0
	if is_current:
		bg = UITokens.DOSSIER_SELECTED
		border = oxblood
		border_w = 1.6
	elif hovered:
		bg = UITokens.DOSSIER_HOVER
		border = Color(brass.r, brass.g, brass.b, 0.85)
		border_w = 1.2
	elif is_higher:
		bg = Color(0.95, 0.92, 0.86, 0.85)
		border = Color(brass.r, brass.g, brass.b, 0.45)
	else:
		bg = Color(0.93, 0.90, 0.84, 0.72)
		border = Color(UITokens.DOSSIER_RULE, 0.30)

	_draw_round_box(rect, bg, border, border_w, 4.0)

	var inner_x := rect.position.x + 8.0
	var inner_w := rect.size.x - 16.0
	var text_alpha := 1.0 if (is_current or in_stock or not has_market) else 0.62

	# Line 1: good icon + good name + right-aligned tier status glyph
	var is_equal := not is_current and grade_pct == current_grade
	var glyph := "★" if is_current else ("◆" if is_higher else ("＝" if is_equal else "●"))
	var glyph_color := oxblood if is_current else (brass if is_higher else muted)
	glyph_color.a *= text_alpha
	var glyph_w := _text_width(glyph, 10, "sans")
	_text(Vector2(inner_x + inner_w - glyph_w, rect.position.y + 18.0), glyph, 10, glyph_color, "sans")

	var icon_key := StringName(item.get("icon_key", &""))
	var name_x := inner_x
	if icon_key != &"":
		_icon(icon_key, Rect2(inner_x, rect.position.y + 6.0, 15.0, 15.0), Color(1.0, 1.0, 1.0, text_alpha))
		name_x += 19.0
	var gname := String(item.get("name", ""))
	if bool(item.get("is_composite", false)):
		gname = "%s 等" % gname
	var name_color := Color(ink.r, ink.g, ink.b, text_alpha)
	var fitted_name := _fit_text(gname, 12, maxf(24.0, inner_x + inner_w - glyph_w - 4.0 - name_x), "sans")
	_text(Vector2(name_x, rect.position.y + 18.0), fitted_name, 12, name_color, "sans")

	# Line 2: tier rank + grade % (+ service yield if != 1.0)
	var meta_text := "%d档·%d%%" % [rank, grade_pct]
	if absf(service_mult - 1.0) >= 0.05 and inner_w >= 88.0:
		meta_text += " · %.1f×" % service_mult
	var meta_color := Color(muted.r, muted.g, muted.b, text_alpha)
	_text(Vector2(inner_x, rect.position.y + 35.0), _fit_text(meta_text, 10, inner_w, "sans"), 10, meta_color, "sans")

	# Line 3: gold coin + price (or shortage status)
	var base_y := rect.position.y + 53.0
	if has_market and not in_stock:
		if is_current and has_price:
			var label_w := _text_width("缺货 ", 10, "sans")
			_text(Vector2(inner_x, base_y), "缺货", 10, oxblood, "sans")
			_money_text(Vector2(inner_x + label_w, base_y), price_text, 11, Color(oxblood.r, oxblood.g, oxblood.b, 0.9), "sans")
		else:
			_text(Vector2(inner_x, base_y), "缺货", 10, Color(oxblood.r, oxblood.g, oxblood.b, 0.85), "sans")
	elif has_price:
		var price_color := oxblood if is_current else Color(ink.r, ink.g, ink.b, 0.88)
		_money_text(Vector2(inner_x, base_y), price_text, 11, price_color, "sans")
	elif has_market:
		_text(Vector2(inner_x, base_y), "无货", 10, Color(muted.r, muted.g, muted.b, 0.8), "sans")
	else:
		_text(Vector2(inner_x, base_y), "未入市", 10, Color(muted.r, muted.g, muted.b, 0.7), "sans")


func _draw_consumer_note(width: float, y: float, _group: Dictionary, note_text: String, muted: Color, brass: Color) -> void:
	var has_bonus := note_text.contains("附带")
	var accent := brass if has_bonus else muted
	_text(Vector2(2.0, y + 14.0), _fit_text(note_text, 11, width - 4.0, "sans"), 11, accent, "sans")


func _draw_production_row(rect: Rect2, item: Dictionary, current_quality: int, hovered: bool, ink: Color, muted: Color, oxblood: Color, brass: Color) -> void:
	var is_current := bool(item.get("is_current", false))
	var quality := int(item.get("quality_level", 0))
	var eff_pct := int(item.get("efficiency_pct", 100))
	var in_stock := bool(item.get("in_stock", false))
	var has_market := bool(item.get("has_market", false))
	var has_price := bool(item.get("has_price", false))
	var price_text := String(item.get("price_text", ""))
	var is_higher := not is_current and quality > current_quality

	if is_current:
		_draw_round_box(rect, UITokens.DOSSIER_SELECTED, Color(oxblood.r, oxblood.g, oxblood.b, 0.55), 1.0, 3.0)
	elif hovered:
		_draw_round_box(rect, UITokens.DOSSIER_HOVER, Color(brass.r, brass.g, brass.b, 0.45), 1.0, 3.0)

	var base_y := rect.position.y + 17.5
	var left_x := rect.position.x + 6.0
	var right_x := rect.end.x - 6.0
	var is_equal := not is_current and quality == current_quality
	var glyph := "★" if is_current else ("◆" if is_higher else ("＝" if is_equal else "●"))
	var glyph_color := oxblood if is_current else (brass if is_higher else muted)
	var text_alpha := 1.0 if (is_current or in_stock or not has_market) else 0.65
	_text(Vector2(left_x, base_y), glyph, 10, glyph_color, "sans")

	var icon_key := StringName(item.get("icon_key", &""))
	var name_x := left_x + 13.0
	if icon_key != &"":
		_icon(icon_key, Rect2(name_x, rect.position.y + 5.5, 15.0, 15.0), Color(1.0, 1.0, 1.0, text_alpha))
		name_x += 19.0

	# Right side: gold coin + price OR status
	var right_reserved := 0.0
	if is_current:
		var cur_tag := "当前"
		right_reserved = _text_width(cur_tag, 11, "sans") + 8.0
		_text(Vector2(right_x - right_reserved + 8.0, base_y), cur_tag, 11, oxblood, "sans")
	elif has_market and not in_stock:
		var out_tag := "缺货 ›"
		right_reserved = _text_width(out_tag, 11, "sans") + 8.0
		_text(Vector2(right_x - right_reserved + 8.0, base_y), out_tag, 11, Color(oxblood.r, oxblood.g, oxblood.b, 0.85), "sans")
	elif has_price:
		var w := _money_width(price_text, 11, "sans")
		var chevron_w := _text_width(" ›", 11, "sans")
		right_reserved = w + chevron_w + 8.0
		_money_text_right(right_x - chevron_w, base_y, price_text, 11, ink, "sans")
		_text(Vector2(right_x - chevron_w, base_y), " ›", 11, muted, "sans")
	else:
		var idle_tag := "未入市 ›"
		right_reserved = _text_width(idle_tag, 11, "sans") + 8.0
		_text(Vector2(right_x - right_reserved + 8.0, base_y), idle_tag, 11, muted, "sans")

	# Middle column: Lv.X · Y% 效率 (or 代际 Lv.X · 军事装备 for military gear)
	var is_mil := bool(item.get("is_military_gear", false))
	var mid_text := ("代际 Lv.%d · 军事装备" % quality) if is_mil else ("Lv.%d · %d%% 效率" % [quality, eff_pct])
	var mid_w := _text_width(mid_text, 11, "sans")
	var mid_x := right_x - right_reserved - mid_w - 8.0
	if mid_x > left_x + 76.0:
		_text(Vector2(mid_x, base_y), mid_text, 11, muted, "sans")

	# Name
	var max_name_w := maxf(40.0, (mid_x - 8.0 if mid_x > left_x + 90.0 else right_x - right_reserved - 8.0) - name_x)
	var fitted := _fit_text(String(item.get("name", "")), 12, max_name_w, "sans")
	_text(Vector2(name_x, base_y), fitted, 12, Color(ink.r, ink.g, ink.b, text_alpha), "sans")


func _draw_round_box(rect: Rect2, bg: Color, border: Color, border_w: float, radius: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(int(ceil(border_w)))
	sb.set_corner_radius_all(int(round(radius)))
	draw_style_box(sb, rect)


func _consumer_note_text(group: Dictionary) -> String:
	var items: Array = group.get("items", [])
	for raw in items:
		var item: Dictionary = raw
		if not bool(item.get("is_current", false)):
			continue
		var parts := PackedStringArray()
		var service_mult := float(item.get("service_mult", 1.0))
		if absf(service_mult - 1.0) >= 0.01:
			parts.append("服务折算 %.2f×" % service_mult)
		parts.append("满足品级 %d%%" % int(item.get("grade_pct", 0)))
		var b_name := String(item.get("bonus_need_name", "")).strip_edges()
		var b_ratio := int(item.get("bonus_ratio_pct", 0))
		if not b_name.is_empty() and b_ratio > 0:
			parts.append("附带 · %s +%d%%" % [b_name, b_ratio])
		return "▸ " + " · ".join(parts)
	return ""


func _consumer_tooltip(group: Dictionary, item: Dictionary) -> String:
	var lines := PackedStringArray()
	var gname := String(item.get("name", ""))
	if bool(item.get("is_current", false)):
		lines.append("%s（当前查看）" % gname)
	else:
		lines.append("%s（点击切换查看）" % gname)
	lines.append("所属需求：%s · 第 %d/%d 档" % [String(group.get("need_name", "")), int(item.get("tier_rank", 1)), int(item.get("tier_total", 1))])
	lines.append("满足品级：%d%%" % int(item.get("grade_pct", 0)))
	var service_mult := float(item.get("service_mult", 1.0))
	if absf(service_mult - 1.0) >= 0.01:
		lines.append("服务折算：1 单位等效 %.2f 单位需求" % service_mult)
	var b_name := String(item.get("bonus_need_name", "")).strip_edges()
	var b_ratio := int(item.get("bonus_ratio_pct", 0))
	if not b_name.is_empty() and b_ratio > 0:
		lines.append("跨需求外溢：额外满足 %s +%d%%（品级 %d%%）" % [b_name, b_ratio, int(item.get("bonus_grade_pct", 0))])
	if bool(item.get("has_market", false)):
		if bool(item.get("in_stock", false)):
			lines.append("本地库存：%s 单位" % UITokens.format_compact_number_cn(float(item.get("stock_units", 0.0)), 1))
		else:
			lines.append("本地状态：缺货")
	return "\n".join(lines)


func _production_tooltip(role: Dictionary, item: Dictionary) -> String:
	var lines := PackedStringArray()
	var gname := String(item.get("name", ""))
	if bool(item.get("is_current", false)):
		lines.append("%s（当前查看）" % gname)
	else:
		lines.append("%s（点击切换查看）" % gname)
	var is_mil := bool(item.get("is_military_gear", false))
	if is_mil:
		lines.append("装备类别：%s" % String(role.get("role_name", "")))
		lines.append("装备代际：Lv.%d" % int(item.get("quality_level", 0)))
		lines.append("战力数值由军事装备目录决定，不按工业投入效率折算")
	else:
		lines.append("原料角色：%s" % String(role.get("role_name", "")))
		lines.append("质量等级：Lv.%d（低于配方门槛的替代品不可用）" % int(item.get("quality_level", 0)))
		lines.append("投入效率：%d%%" % int(item.get("efficiency_pct", 100)))
	if bool(item.get("has_market", false)):
		if bool(item.get("in_stock", false)):
			lines.append("本地库存：%s 单位" % UITokens.format_compact_number_cn(float(item.get("stock_units", 0.0)), 1))
		else:
			lines.append("本地状态：缺货")
	return "\n".join(lines)


func _hit_at(pos: Vector2) -> int:
	for i in range(_hit_rects.size()):
		if (_hit_rects[i].rect as Rect2).has_point(pos):
			return i
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var idx := _hit_at((event as InputEventMouseMotion).position)
		if idx != _hover_idx:
			_hover_idx = idx
			if idx >= 0:
				var entry: Dictionary = _hit_rects[idx]
				tooltip_text = String(entry.get("tooltip", ""))
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if bool(entry.get("selectable", false)) else Control.CURSOR_ARROW
			else:
				tooltip_text = ""
				mouse_default_cursor_shape = Control.CURSOR_ARROW
			queue_redraw()
	elif event is InputEventMouseButton:
		var btn := event as InputEventMouseButton
		if btn.button_index != MOUSE_BUTTON_LEFT or not btn.pressed:
			return
		var idx := _hit_at(btn.position)
		if idx < 0:
			return
		var entry: Dictionary = _hit_rects[idx]
		if not bool(entry.get("selectable", false)):
			return
		accept_event()
		var kind := String(entry.get("kind", ""))
		var target_id := String(entry.get("id", ""))
		if kind == "toggle":
			_expanded_needs[target_id] = not bool(_expanded_needs.get(target_id, false))
			_hover_idx = -1
			_rebuild_layout(maxf(size.x, 300.0))
			queue_redraw()
		elif kind == "good" and not target_id.is_empty():
			good_selected.emit(target_id)
