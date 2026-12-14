extends DossierChart
class_name MilitaryCorpsRosterList

## 图形化军团名册：每条军团一张紧凑纸卡（名称 + 兵力迷你条 + 驻地/状态胶囊），
## 替代原先只能看名字的原始 ItemList。只读已发布快照。

signal corps_selected(id: int)

const CARD_HEIGHT := 56.0
const TEMPLATE_HEIGHT := 40.0
const GAP := 6.0
const PAD_X := 10.0
const PAD_Y := 7.0
const ICON_SIZE := 18.0
const BAR_HEIGHT := 5.0

var _items: Array[Dictionary] = []
var _rects: Array[Rect2] = []
var _selected_id := 0
var _hover := -1


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_entries(items: Array[Dictionary], selected_id: int) -> void:
	_items = items
	_selected_id = selected_id
	_relayout()


func set_rows(rows: Dictionary, zones: Dictionary, selected_id: int) -> void:
	var cards: Array[Dictionary] = []
	for id in rows:
		var row: Dictionary = rows[id]
		var is_tpl := bool(row.get("template", false))
		var closing := bool(row.get("closing", false))
		var front := int(row.get("front_id", 0))
		var title := String(row.get("name", ""))
		if title.is_empty():
			title = "未命名模板" if is_tpl else "第 %d 军团" % id
		var fill := String(row.get("fill_status", ""))
		var alert := not is_tpl and not closing and (fill == "short" or int(row.get("ration_q16", 65536)) < 32768)
		var tag := "模板" if is_tpl else ("解散中" if closing else (
			String(zones.get(front, "战线")) if front else ("缺编" if fill == "short" else "预备")))
		cards.append({
			"id": id, "name": title, "template": is_tpl, "closing": closing,
			"deployed": front > 0, "alert": alert, "tag": tag,
			"actual": int(row.get("actual_heads", 0)),
			"incoming": int(row.get("incoming_heads", 0)),
			"target": int(row.get("target_heads", 0)),
			"tooltip": title + ("（模板）" if is_tpl else " · %d/%d 人" % [
				int(row.get("actual_heads", 0)), int(row.get("target_heads", 0))]),
		})
	set_entries(cards, selected_id)


func set_selected(id: int) -> void:
	if _selected_id == id:
		return
	_selected_id = id
	queue_redraw()


func item_count() -> int:
	return _items.size()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			_relayout()
		NOTIFICATION_MOUSE_EXIT:
			if _hover >= 0:
				_hover = -1
				tooltip_text = ""
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				queue_redraw()


func _relayout() -> void:
	_rects.clear()
	var y := 0.0
	var width := maxf(180.0, size.x)
	for item in _items:
		var h := TEMPLATE_HEIGHT if bool(item.get("template", false)) else CARD_HEIGHT
		_rects.append(Rect2(Vector2(0.0, y), Vector2(width, h)))
		y += h + GAP
	var total := maxf(44.0, y - GAP) if not _items.is_empty() else 52.0
	if absf(custom_minimum_size.y - total) > 0.5:
		custom_minimum_size.y = total
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var pos := (event as InputEventMouseMotion).position
		var hit := _hit_at(pos)
		if hit != _hover:
			_hover = hit
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if hit >= 0 else Control.CURSOR_ARROW
			tooltip_text = String(_items[hit].get("tooltip", "")) if hit >= 0 else ""
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
			var hit := _hit_at(button.position)
			if hit >= 0:
				corps_selected.emit(int(_items[hit].get("id", 0)))
				accept_event()


func _hit_at(point: Vector2) -> int:
	for i in _rects.size():
		if _rects[i].has_point(point):
			return i
	return -1


func _draw() -> void:
	if _items.is_empty():
		_text(Vector2(0.0, 26.0), "尚无军团", 13, UITokens.DOSSIER_INK_MUTED,
			"sans", HORIZONTAL_ALIGNMENT_CENTER, size.x)
		return
	for i in mini(_items.size(), _rects.size()):
		var r := _rects[i]
		r.size.x = size.x
		_draw_card(i, r, _items[i])


func _draw_card(index: int, rect: Rect2, item: Dictionary) -> void:
	var id := int(item.get("id", 0))
	var selected := id == _selected_id and id != 0
	var hovered := index == _hover
	var is_template := bool(item.get("template", false))
	var closing := bool(item.get("closing", false))
	var alert := bool(item.get("alert", false))
	var accent: Color = UITokens.DOSSIER_SLATE if (is_template or closing) else (
		UITokens.DOSSIER_OXBLOOD if alert else (
			UITokens.DOSSIER_VERDIGRIS if bool(item.get("deployed", false)) else UITokens.DOSSIER_BRASS))
	var bg := Color(UITokens.DOSSIER_OXBLOOD, 0.12) if selected else (
		Color(UITokens.DOSSIER_PAPER_DEEP, 0.62 if hovered else 0.36))
	_rounded_bar(rect, bg, 4.0)
	var border := UITokens.DOSSIER_OXBLOOD if selected else (
		Color(UITokens.DOSSIER_BRASS, 0.72) if hovered else Color(UITokens.DOSSIER_RULE, 0.45))
	draw_rect(rect, border, false, 1.5 if selected else 1.0)
	draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)),
		UITokens.DOSSIER_OXBLOOD if selected else accent)

	var x := rect.position.x + PAD_X
	var right := rect.end.x - PAD_X
	var icon_key: StringName = &"military.plan.share" if is_template else &"military.banner"
	IconCatalog.draw_icon(self, icon_key, Rect2(Vector2(x, rect.position.y + PAD_Y), Vector2(ICON_SIZE, ICON_SIZE)),
		0.72 if (is_template or closing) else 1.0)
	x += ICON_SIZE + 6.0

	var tag := String(item.get("tag", ""))
	var tag_w := 0.0
	if not tag.is_empty():
		tag_w = _text_width(tag, 11, "sans_strong") + 10.0
		var tag_rect := Rect2(Vector2(right - tag_w, rect.position.y + PAD_Y + 1.0), Vector2(tag_w, 17.0))
		var tag_color := UITokens.DOSSIER_OXBLOOD if alert else (
			UITokens.DOSSIER_VERDIGRIS if bool(item.get("deployed", false)) else UITokens.DOSSIER_INK_MUTED)
		_rounded_bar(tag_rect, Color(tag_color, 0.14), 3.0)
		_text(Vector2(tag_rect.position.x, tag_rect.position.y + 12.5), tag, 11,
			tag_color, "sans_strong", HORIZONTAL_ALIGNMENT_CENTER, tag_w)

	var title := String(item.get("name", ""))
	var name_room := maxf(36.0, right - tag_w - x - 6.0)
	_text(Vector2(x, rect.position.y + PAD_Y + 14.0), _fit_text(title, 14, name_room, "sans_strong"),
		14, UITokens.DOSSIER_OXBLOOD if selected else UITokens.DOSSIER_INK, "sans_strong")

	if is_template:
		return
	var row2_y := rect.end.y - 12.0
	var actual := maxi(0, int(item.get("actual", 0)))
	var incoming := maxi(0, int(item.get("incoming", 0)))
	var target := maxi(0, int(item.get("target", 0)))
	var count_text := "%s/%s" % [UITokens.format_compact_number_cn(float(actual), 0),
		UITokens.format_compact_number_cn(float(target), 0)]
	var count_w := _text_width(count_text, 12, "numeral")
	_text(Vector2(right - count_w, row2_y + 3.0), count_text, 12,
		UITokens.DOSSIER_INK_SOFT, "numeral", HORIZONTAL_ALIGNMENT_RIGHT, count_w)

	var bar_x := rect.position.x + PAD_X
	var bar_w := maxf(24.0, right - count_w - bar_x - 8.0)
	var bar_rect := Rect2(Vector2(bar_x, row2_y - 3.0), Vector2(bar_w, BAR_HEIGHT))
	_rounded_bar(bar_rect, UITokens.DOSSIER_TRACK, 2.5)
	if target > 0:
		var fill_a := clampf(float(actual) / float(target), 0.0, 1.0)
		var fill_i := clampf(float(actual + incoming) / float(target), 0.0, 1.0)
		if fill_i > fill_a:
			_rounded_bar(Rect2(bar_rect.position, Vector2(bar_w * fill_i, BAR_HEIGHT)),
				Color(UITokens.DOSSIER_BRASS, 0.72), 2.5)
		if fill_a > 0.0:
			var fill_ink := UITokens.DOSSIER_VERDIGRIS if fill_a >= 0.8 else (
				UITokens.DOSSIER_BRASS if fill_a >= 0.4 else UITokens.DOSSIER_OXBLOOD)
			_rounded_bar(Rect2(bar_rect.position, Vector2(bar_w * fill_a, BAR_HEIGHT)), fill_ink, 2.5)
