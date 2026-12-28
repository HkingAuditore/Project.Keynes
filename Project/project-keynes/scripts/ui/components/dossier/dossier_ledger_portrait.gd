extends RefCounted

## Two-line self-drawn stacked card layout for DossierLedgerTable when portrait
## or narrow containers cannot comfortably fit wide multi-column ledgers.
## Pure CanvasItem drawing (zero runtime Control instantiation).

const CARD_MODE_MAX_WIDTH := 590.0
const CARD_ROW_HEIGHT := 58.0
const CARD_HEADER_HEIGHT := 34.0
const CARD_PAD_X := 8.0


static func should_use_card_mode(available_width: float, columns: Array) -> bool:
	if not is_finite(available_width) or available_width <= 0.0:
		return false
	if columns.size() <= 2:
		return false
	if available_width < CARD_MODE_MAX_WIDTH:
		var mandatory_count := 0
		var mandatory_span := 0.0
		for col in columns:
			if not bool((col as Dictionary).get("optional", false)):
				mandatory_count += 1
				mandatory_span += float((col as Dictionary).get("min_width", 120.0)) \
					if bool((col as Dictionary).get("expand", false)) \
					else float((col as Dictionary).get("width", 80.0))
		if mandatory_count >= 4 or mandatory_span > available_width * 1.05:
			return true
	return false


static func effective_row_height(card_mode: bool, base_row_height: float) -> float:
	return maxf(CARD_ROW_HEIGHT, base_row_height) if card_mode else base_row_height


static func effective_header_height(card_mode: bool, base_header_height: float) -> float:
	return maxf(CARD_HEADER_HEIGHT, base_header_height) if card_mode else base_header_height


static func sortable_columns(columns: Array) -> Array:
	var out: Array = []
	for col in columns:
		var c := col as Dictionary
		if bool(c.get("sortable", true)) and String(c.get("kind", "text")) != "actions":
			out.append(c)
	return out


static func next_sort_column(columns: Array, current_id: String) -> Dictionary:
	var list := sortable_columns(columns)
	if list.is_empty():
		return {}
	for i in range(list.size()):
		if String(list[i].id) == current_id:
			return list[(i + 1) % list.size()]
	return list[0]


static func card_action_rects(table, row: Dictionary, top: float, row_h: float) -> Array:
	var rects: Array = []
	var has_actions := false
	for col in table._columns:
		if String((col as Dictionary).get("kind", "")) == "actions":
			has_actions = true
			break
	if not has_actions:
		return rects
	var actions: Array = row.get("actions", [])
	var act_size: float = table._action_size()
	var x: float = table.size.x - 8.0
	for i in range(actions.size() - 1, -1, -1):
		x -= act_size
		rects.append({
			"id": String(actions[i].id),
			"rect": Rect2(Vector2(x, top + 6.0), Vector2(act_size, act_size)),
			"icon": StringName(actions[i].icon),
			"tooltip": String(actions[i].get("tooltip", "")),
		})
		x -= 4.0
	return rects


static func draw_card_header(table, y: float, hh: float, w: float) -> void:
	table.draw_rect(Rect2(Vector2(0.0, y), Vector2(w, hh)), UITokens.DOSSIER_PAPER_DEEP)
	table.draw_line(Vector2(0.0, y + hh - 0.5), Vector2(w, y + hh - 0.5),
		UITokens.DOSSIER_RULE_STRONG, 1.0)
	var sort_label := "默认顺序"
	for col in table._columns:
		if String((col as Dictionary).get("id", "")) == table.sort_column:
			var arrow := " ↓" if table.sort_descending else " ↑"
			sort_label = "按 %s%s" % [String((col as Dictionary).get("label", "")), arrow]
			break
	var title_col := _primary_column(table._columns)
	var left_text := String(title_col.get("label", "项目"))
	var base_y := y + hh * 0.5 + 5.0
	table._text(Vector2(CARD_PAD_X, base_y), left_text, 13,
		UITokens.DOSSIER_INK_MUTED, "sans_strong")
	var pill_text := "%s  ▾" % sort_label
	var pill_w: float = table._text_width(pill_text, 13, "sans_strong")
	var color: Color = UITokens.DOSSIER_OXBLOOD if table._hover_header >= 0 else UITokens.DOSSIER_INK
	table._text(Vector2(maxf(CARD_PAD_X + 80.0, w - CARD_PAD_X - pill_w), base_y),
		pill_text, 13, color, "sans_strong")


static func draw_card_row(table, row: Dictionary, top: float, row_h: float, w: float) -> void:
	var cells: Dictionary = row.get("cells", {})
	var muted := bool(row.get("muted", false))
	var primary_col := _primary_column(table._columns)
	var primary_id := String(primary_col.get("id", ""))
	var actions := card_action_rects(table, row, top, row_h)
	var right_limit := w - CARD_PAD_X
	for act in actions:
		var rect: Rect2 = act.rect
		var active: bool = table._hover_action == String(act.id)
		table._icon(act.icon, rect, UITokens.DOSSIER_OXBLOOD if active else UITokens.DOSSIER_INK_MUTED)
		right_limit = minf(right_limit, rect.position.x - 6.0)

	var metrics := _metric_columns(table._columns, primary_id)
	var px := CARD_PAD_X
	var pcell = cells.get(primary_id, {})
	if pcell is Dictionary and pcell.has("icon") and pcell.icon != null:
		var icon_key := IconBadge.normalize_icon(pcell.icon)
		if not icon_key.is_empty():
			table._icon(StringName(icon_key), Rect2(Vector2(px, top + 8.0), Vector2(18.0, 18.0)),
				UITokens.DOSSIER_INK_MUTED if muted else UITokens.DOSSIER_INK)
			px += 22.0
	var hero_col: Dictionary = metrics[0] if not metrics.is_empty() else {}
	var hero_w := 0.0
	var line1_y := top + 22.0
	if not hero_col.is_empty():
		var hero_cell = cells.get(String(hero_col.id), {})
		var hero_text := _cell_display_text(hero_cell)
		var hero_color := _cell_color(hero_cell, muted)
		var hero_budget := maxf(48.0, (right_limit - px) * 0.48)
		if String(hero_col.get("kind", "")) == "money":
			var hero_shown: String = table._fit_text(MoneyDisplay.strip_unit(hero_text), 15,
				maxf(18.0, hero_budget - MoneyDisplay.slot_width(15)), "sans_strong")
			hero_w = table._money_text_right(right_limit, line1_y, hero_shown, 15, hero_color, "sans_strong")
		else:
			var hero_shown: String = table._fit_text(hero_text, 15, hero_budget, "sans_strong")
			hero_w = table._text_width(hero_shown, 15, "sans_strong")
			table._text(Vector2(right_limit - hero_w, line1_y), hero_shown, 15, hero_color, "sans_strong")
		right_limit -= hero_w + 10.0

	var ptext := _cell_display_text(pcell)
	var max_title_w := maxf(40.0, right_limit - px)
	table._text(Vector2(px, line1_y), table._fit_text(ptext, 15, max_title_w, "sans_strong"),
		15, UITokens.DOSSIER_INK_MUTED if muted else UITokens.DOSSIER_INK, "sans_strong")

	# Line 2: compact labeled secondary metrics
	var line2_y := top + row_h - 11.0
	var sub_cols: Array = metrics.slice(1, mini(metrics.size(), 5))
	if sub_cols.is_empty():
		return
	var slot_w := (w - CARD_PAD_X * 2.0) / float(sub_cols.size())
	var sx := CARD_PAD_X
	for raw_col in sub_cols:
		var col := raw_col as Dictionary
		var cid := String(col.get("id", ""))
		var cell = cells.get(cid, {})
		var lbl := String(col.get("label", cid)) + " "
		var val_text := _cell_display_text(cell)
		var lbl_budget := slot_w * 0.40
		var lbl_w: float = table._text_width(lbl, 12, "sans")
		table._text(Vector2(sx, line2_y), table._fit_text(lbl, 12, lbl_budget, "sans"),
			12, UITokens.DOSSIER_INK_MUTED, "sans")
		var vx := sx + minf(lbl_w, lbl_budget)
		var avail_v := maxf(24.0, slot_w - (vx - sx) - 6.0)
		var vcolor := _cell_color(cell, muted)
		if String(col.get("kind", "")) == "money":
			var shown := MoneyDisplay.strip_unit(val_text)
			var fitted: String = table._fit_text(shown, 13, maxf(18.0, avail_v - MoneyDisplay.slot_width(13)), "sans")
			table._money_text(Vector2(vx, line2_y), fitted, 13, vcolor, "sans")
		else:
			table._text(Vector2(vx, line2_y), table._fit_text(val_text, 13, avail_v, "sans"),
				13, vcolor, "sans")
		sx += slot_w


static func _primary_column(columns: Array) -> Dictionary:
	for col in columns:
		if bool((col as Dictionary).get("expand", false)):
			return col as Dictionary
	return columns[0] as Dictionary if not columns.is_empty() else {}


static func _metric_columns(columns: Array, primary_id: String) -> Array:
	var out: Array = []
	for col in columns:
		var c := col as Dictionary
		var cid := String(c.get("id", ""))
		if cid == primary_id or String(c.get("kind", "")) == "actions":
			continue
		out.append(c)
	return out


static func _cell_display_text(cell) -> String:
	if cell is Dictionary:
		return String((cell as Dictionary).get("text", "—"))
	if cell == null:
		return "—"
	return String(cell)


static func _cell_color(cell, muted: bool) -> Color:
	if cell is Dictionary and (cell as Dictionary).has("color"):
		var c: Color = (cell as Dictionary).color
		return Color(c, 0.65) if muted else c
	return UITokens.DOSSIER_INK_MUTED if muted else UITokens.DOSSIER_INK
