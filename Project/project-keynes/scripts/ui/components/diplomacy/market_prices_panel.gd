extends VBoxContainer
class_name DiplomacyMarketPricesPanel

## 外交档案 · 市场与物价页签。
## 顶部给 CPI/PPI 概览与快捷「发起交易」入口，中段给「最便宜(宜进口) / 最贵(宜出口)」双榜，
## 下段给紧凑双栏商品表；点击任意商品弹出二级面板单独调节对该国此物资的进口税与出口税。

signal trade_requested
signal trade_details_requested(source: Control)
signal good_selected(good: Dictionary, source: Control)

const PaperFrame = preload("res://scripts/ui/components/military/military_frame_panel.gd")
const PaperRule = preload("res://scripts/ui/components/military/military_paper_rule.gd")
const IconBadgeScene = preload("res://scenes/ui/icon_badge.tscn")

const SORTS := [
	{"id": "diff", "label": "按价差"},
	{"id": "anchor", "label": "按溢价"},
	{"id": "shortage", "label": "按紧缺"},
	{"id": "price", "label": "按价格"},
]
const BOARD_SLOTS := 5

var _intel: Dictionary = {}
var _import_tariffs: Dictionary = {}
var _export_tariffs: Dictionary = {}
var _category := ""
var _sort := "diff"
var _compact := false

var _index_label: Label
var _quick_trade_button: Button
var _bilateral_empty_label: Label
var _bilateral_frame: Control
var _bilateral_details_button: Button
var _bilateral_grid: GridContainer
var _bilateral_cells: Array = []
var _empty_label: Label
var _content_box: VBoxContainer
var _boards_grid: GridContainer
var _cheap_rows: Array = []
var _pricey_rows: Array = []
var _category_option: OptionButton
var _toolbar: BoxContainer
var _toolbar_hint: Label
var _sort_row: HBoxContainer
var _sort_buttons: Dictionary = {}
var _table_header_grid: GridContainer
var _table_header_right: Control
var _table_rows_box: GridContainer
var _table_pool: Array = []


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_build_ui()


func set_compact(compact: bool) -> void:
	if _compact == compact:
		return
	_compact = compact
	if _toolbar != null:
		_toolbar.vertical = _compact
		_toolbar.add_theme_constant_override("separation", 6)
	if _sort_row != null:
		_sort_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_FILL
	for id in _sort_buttons:
		var btn := _sort_buttons[id] as Button
		btn.custom_minimum_size = Vector2(0 if _compact else 58, 30)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_FILL
	if _boards_grid != null:
		_boards_grid.columns = 1 if _compact else 2
	if _bilateral_grid != null:
		_bilateral_grid.columns = 2 if _compact else 4
	if _table_header_grid != null:
		_table_header_grid.columns = 1 if _compact else 2
	if _table_header_right != null:
		_table_header_right.visible = not _compact
	if _table_rows_box != null:
		_table_rows_box.columns = 1 if _compact else 2


func set_market_intel(intel: Dictionary, can_trade: bool, trade_disabled: bool,
		import_tariffs: Dictionary = {}, export_tariffs: Dictionary = {}) -> void:
	_intel = intel if intel != null else {}
	_import_tariffs = import_tariffs if import_tariffs != null else {}
	_export_tariffs = export_tariffs if export_tariffs != null else {}
	_quick_trade_button.visible = can_trade
	_quick_trade_button.disabled = trade_disabled
	var ok := bool(_intel.get("ok", false))
	var goods: Array = _intel.get("goods", []) as Array if ok else []
	_empty_label.visible = not ok or goods.is_empty()
	_empty_label.text = String(_intel.get("reason", "暂无该国市场物价记录")) if not ok else "该国市场暂无报价商品"
	_content_box.visible = ok and not goods.is_empty()
	if not _content_box.visible:
		_index_label.text = ""
		return
	_apply_header()
	_apply_bilateral_trade()
	_apply_boards()
	_sync_categories()
	_apply_table()


func set_category(group_id: String) -> void:
	_category = group_id
	_apply_table()


func set_sort(sort_id: String) -> void:
	_sort = sort_id
	for id in _sort_buttons:
		(_sort_buttons[id] as Button).set_pressed_no_signal(id == _sort)
	_apply_table()


func visible_good_ids() -> Array:
	var out: Array = []
	for slot in _table_pool:
		if (slot.button as Control).visible:
			out.append(String(slot.good_id))
	return out


func good_row_button(good_id: String) -> Button:
	for slot in _table_pool:
		if (slot.button as Control).visible and String(slot.good_id) == good_id:
			return slot.button as Button
	return null


func bilateral_details_button() -> Button:
	return _bilateral_details_button


func _build_ui() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	add_child(top)

	_index_label = Label.new()
	_index_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_index_label.theme_type_variation = &"PKDossierCaption"
	_index_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(_index_label)

	_quick_trade_button = Button.new()
	_quick_trade_button.custom_minimum_size = Vector2(88, 32)
	_quick_trade_button.theme_type_variation = &"PKSlipButton"
	_quick_trade_button.text = "发起交易"
	_quick_trade_button.tooltip_text = "打开双边交易桌"
	_quick_trade_button.pressed.connect(func() -> void: trade_requested.emit())
	UIAnimation.bind_tactile_button(_quick_trade_button)
	top.add_child(_quick_trade_button)

	_empty_label = Label.new()
	_empty_label.theme_type_variation = &"PKDossierCaption"
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_label.visible = false
	add_child(_empty_label)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 8)
	add_child(_content_box)

	_build_bilateral_trade(_content_box)

	_boards_grid = GridContainer.new()
	_boards_grid.columns = 2
	_boards_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boards_grid.add_theme_constant_override("h_separation", 10)
	_boards_grid.add_theme_constant_override("v_separation", 8)
	_content_box.add_child(_boards_grid)

	_cheap_rows = _build_board(_boards_grid, "最便宜 · 宜进口", UITokens.DOSSIER_VERDIGRIS)
	_pricey_rows = _build_board(_boards_grid, "最贵 · 宜出口", UITokens.DOSSIER_OXBLOOD)

	var rule := PaperRule.new()
	rule.seed_value = 43
	_content_box.add_child(rule)

	_toolbar = BoxContainer.new()
	_toolbar.vertical = _compact
	_toolbar.add_theme_constant_override("separation", 6)
	_content_box.add_child(_toolbar)

	var top_filter := HBoxContainer.new()
	top_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_filter.add_theme_constant_override("separation", 6)
	_toolbar.add_child(top_filter)

	_category_option = OptionButton.new()
	_category_option.custom_minimum_size = Vector2(118, 30)
	_category_option.theme_type_variation = &"PKSlipButton"
	_category_option.item_selected.connect(_on_category_selected)
	top_filter.add_child(_category_option)

	_toolbar_hint = Label.new()
	_toolbar_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toolbar_hint.theme_type_variation = &"PKDossierCaption"
	_toolbar_hint.text = "点击物资可单独调进出口税"
	_toolbar_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_toolbar_hint.clip_text = true
	top_filter.add_child(_toolbar_hint)

	_sort_row = HBoxContainer.new()
	_sort_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_FILL
	_sort_row.add_theme_constant_override("separation", 4)
	_toolbar.add_child(_sort_row)

	for spec in SORTS:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0 if _compact else 58, 30)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_FILL
		btn.toggle_mode = true
		btn.theme_type_variation = &"PKDossierChip"
		btn.text = String(spec.label)
		var sid := String(spec.id)
		btn.set_pressed_no_signal(sid == _sort)
		btn.pressed.connect(set_sort.bind(sid))
		_sort_buttons[sid] = btn
		_sort_row.add_child(btn)

	_table_header_grid = GridContainer.new()
	_table_header_grid.columns = 1 if _compact else 2
	_table_header_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_header_grid.add_theme_constant_override("h_separation", 24)
	_table_header_grid.add_child(_make_table_header())
	_table_header_right = _make_table_header()
	_table_header_right.visible = not _compact
	_table_header_grid.add_child(_table_header_right)
	_content_box.add_child(_table_header_grid)

	_table_rows_box = GridContainer.new()
	_table_rows_box.columns = 1 if _compact else 2
	_table_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_rows_box.add_theme_constant_override("h_separation", 24)
	_table_rows_box.add_theme_constant_override("v_separation", 2)
	_content_box.add_child(_table_rows_box)


func _build_bilateral_trade(parent: Control) -> void:
	_bilateral_empty_label = Label.new()
	_bilateral_empty_label.theme_type_variation = &"PKDossierCaption"
	_bilateral_empty_label.text = "双边贸易往来：尚无商队往来记录"
	_bilateral_empty_label.visible = false
	parent.add_child(_bilateral_empty_label)

	var frame := PaperFrame.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.content_margin = Vector4(12, 8, 12, 8)
	frame.visible = false
	parent.add_child(frame)
	_bilateral_frame = frame

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	frame.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)

	var title := Label.new()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.theme_type_variation = &"PKDossierKicker"
	title.text = "双边贸易往来"
	head.add_child(title)

	_bilateral_details_button = Button.new()
	_bilateral_details_button.custom_minimum_size = Vector2(76, 26)
	_bilateral_details_button.theme_type_variation = &"PKSlipButton"
	_bilateral_details_button.text = "查看明细"
	_bilateral_details_button.tooltip_text = "查看与该国当前在途商队的逐货物出口与进口明细"
	_bilateral_details_button.pressed.connect(func() -> void: trade_details_requested.emit(_bilateral_details_button))
	UIAnimation.bind_tactile_button(_bilateral_details_button)
	head.add_child(_bilateral_details_button)

	_bilateral_grid = GridContainer.new()
	_bilateral_grid.columns = 2 if _compact else 4
	_bilateral_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bilateral_grid.add_theme_constant_override("h_separation", 12)
	_bilateral_grid.add_theme_constant_override("v_separation", 4)
	col.add_child(_bilateral_grid)

	_bilateral_cells = []
	for label_text in ["我方出口", "我方进口", "贸易差额", "商队往来"]:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 0)
		var kicker := Label.new()
		kicker.theme_type_variation = &"PKDossierCaption"
		kicker.text = label_text
		var value := Label.new()
		value.theme_type_variation = &"PKDossierValue"
		value.add_theme_font_size_override("font_size", 15)
		var sub := Label.new()
		sub.theme_type_variation = &"PKDossierCaption"
		cell.add_child(kicker)
		cell.add_child(value)
		cell.add_child(sub)
		_bilateral_grid.add_child(cell)
		_bilateral_cells.append({"value": value, "sub": sub})


func _apply_bilateral_trade() -> void:
	var pt: Dictionary = _intel.get("partner_trade", {}) as Dictionary
	var has_trade := bool(pt.get("available", false)) and (
		int(pt.get("cumulative_order_count", 0)) > 0
		or int(pt.get("order_count", 0)) > 0
		or int(pt.get("cumulative_import_base", 0)) > 0
		or int(pt.get("cumulative_export_base", 0)) > 0)
	_bilateral_empty_label.visible = not has_trade
	_bilateral_frame.visible = has_trade
	if not has_trade:
		return
	var exp_now := int(pt.get("export_base", 0))
	var imp_now := int(pt.get("import_base", 0))
	var bal_now := exp_now - imp_now
	var ord_now := int(pt.get("order_count", 0))
	var exp_cum := int(pt.get("cumulative_export_base", 0))
	var imp_cum := int(pt.get("cumulative_import_base", 0))
	var bal_cum := exp_cum - imp_cum
	var ord_cum := int(pt.get("cumulative_order_count", 0))

	(_bilateral_cells[0].value as Label).text = _money_text(exp_now)
	(_bilateral_cells[0].sub as Label).text = "累计 %s" % _money_text(exp_cum)
	(_bilateral_cells[1].value as Label).text = _money_text(imp_now)
	(_bilateral_cells[1].sub as Label).text = "累计 %s" % _money_text(imp_cum)

	var bal_lbl := _bilateral_cells[2].value as Label
	bal_lbl.text = _balance_text(bal_now)
	if bal_now > 0:
		bal_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	elif bal_now < 0:
		bal_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	else:
		bal_lbl.remove_theme_color_override("font_color")
	(_bilateral_cells[2].sub as Label).text = "累计 %s" % _balance_text(bal_cum)

	(_bilateral_cells[3].value as Label).text = "%d 单" % ord_now
	(_bilateral_cells[3].sub as Label).text = "累计 %d 单" % ord_cum


static func _money_text(raw: int) -> String:
	return UITokens.format_compact_number_cn(float(raw) / 10000.0, 2)


static func _balance_text(raw: int) -> String:
	if raw > 0:
		return "顺差 +%s" % _money_text(raw)
	if raw < 0:
		return "逆差 -%s" % _money_text(-raw)
	return "持平"


func _build_board(parent: Control, title: String, accent: Color) -> Array:
	var frame := PaperFrame.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.content_margin = Vector4(12, 8, 12, 8)
	parent.add_child(frame)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 3)
	frame.add_child(col)

	var heading := Label.new()
	heading.theme_type_variation = &"PKDossierKicker"
	heading.text = title
	heading.add_theme_color_override("font_color", accent)
	col.add_child(heading)

	var empty_lbl := Label.new()
	empty_lbl.theme_type_variation = &"PKDossierCaption"
	empty_lbl.text = "暂无明显低价商品" if accent == UITokens.DOSSIER_VERDIGRIS else "暂无明显高价商品"
	empty_lbl.visible = false
	col.add_child(empty_lbl)

	var slots: Array = []
	for _i in range(BOARD_SLOTS):
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 26)
		btn.theme_type_variation = &"PKDossierRowButton"
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		btn.add_child(row)

		var icon: IconBadge = IconBadgeScene.instantiate()
		icon.custom_minimum_size = Vector2(20, 20)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.theme_type_variation = &"PKDossierBody"
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var price_lbl := Label.new()
		price_lbl.custom_minimum_size = Vector2(54, 0)
		price_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		price_lbl.theme_type_variation = &"PKDossierCaption"
		price_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var diff_lbl := Label.new()
		diff_lbl.custom_minimum_size = Vector2(58, 0)
		diff_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		diff_lbl.theme_type_variation = &"PKDossierBody"
		diff_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)
		row.add_child(name_lbl)
		row.add_child(price_lbl)
		row.add_child(diff_lbl)
		col.add_child(btn)
		var slot := {"button": btn, "good": {}, "icon": icon, "name": name_lbl,
			"price": price_lbl, "diff": diff_lbl, "empty": empty_lbl}
		btn.pressed.connect(func() -> void:
			if not (slot.good as Dictionary).is_empty():
				good_selected.emit(slot.good, btn))
		slots.append(slot)
	return slots


func _make_table_header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	for spec in [
		{"text": "商品", "expand": true, "width": 0, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"text": "对方价", "expand": false, "width": 60, "align": HORIZONTAL_ALIGNMENT_RIGHT},
		{"text": "本国价", "expand": false, "width": 60, "align": HORIZONTAL_ALIGNMENT_RIGHT},
	]:
		var lbl := Label.new()
		lbl.theme_type_variation = &"PKDossierCaption"
		lbl.text = String(spec.text)
		lbl.horizontal_alignment = int(spec.align)
		if bool(spec.expand):
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			lbl.custom_minimum_size = Vector2(float(spec.width), 0)
		row.add_child(lbl)
	return row


func _apply_header() -> void:
	var parts := PackedStringArray()
	if bool(_intel.get("cpi_valid", false)):
		parts.append("消费物价 %d%%" % roundi(float(_intel.get("cpi_ratio", 1.0)) * 100.0))
	if bool(_intel.get("ppi_valid", false)):
		parts.append("生产物价 %d%%" % roundi(float(_intel.get("ppi_ratio", 1.0)) * 100.0))
	var basis := "对比本国市场均价" if bool(_intel.get("has_player_compare", false)) else "对比成本基准价"
	parts.append(basis)
	_index_label.text = " · ".join(parts)


func _apply_boards() -> void:
	_fill_board(_cheap_rows, _intel.get("cheapest", []) as Array, true)
	_fill_board(_pricey_rows, _intel.get("priciest", []) as Array, false)


func _fill_board(slots: Array, items: Array, is_cheap: bool) -> void:
	if not slots.is_empty():
		(slots[0].empty as Control).visible = items.is_empty()
	for i in range(slots.size()):
		var slot: Dictionary = slots[i]
		var visible_row := i < items.size()
		(slot.button as Control).visible = visible_row
		if not visible_row:
			slot.good = {}
			continue
		var item: Dictionary = items[i]
		slot.good = item
		(slot.icon as IconBadge).set_semantic(_good_icon_key(String(item.id)))
		(slot.name as Label).text = String(item.name)
		(slot.price as Label).text = _price_text(float(item.their_price))
		var pct := float(item.effective_pct)
		var diff_lbl := slot.diff as Label
		diff_lbl.text = _pct_text(pct)
		diff_lbl.add_theme_color_override("font_color", _diff_color(pct, is_cheap))
		(slot.button as Control).tooltip_text = _tooltip_for(item)


func _sync_categories() -> void:
	var groups: Array = _intel.get("groups", []) as Array
	var ids: Array = [""]
	for g in groups:
		ids.append(String(g.id))
	if not ids.has(_category):
		_category = ""
	var total := (_intel.get("goods", []) as Array).size()
	_category_option.clear()
	_category_option.add_item("全部商品 (%d)" % total)
	_category_option.set_item_metadata(0, "")
	var selected_idx := 0
	for i in range(groups.size()):
		var g: Dictionary = groups[i]
		_category_option.add_item("%s (%d)" % [String(g.name), int(g.count)])
		_category_option.set_item_metadata(i + 1, String(g.id))
		if String(g.id) == _category:
			selected_idx = i + 1
	_category_option.select(selected_idx)


func _on_category_selected(index: int) -> void:
	_category = String(_category_option.get_item_metadata(index))
	_apply_table()


func _apply_table() -> void:
	var goods: Array = (_intel.get("goods", []) as Array).filter(func(g: Dictionary) -> bool:
		return _category.is_empty() or String(g.group) == _category)
	match _sort:
		"diff":
			goods.sort_custom(func(a, b):
				var da := absf(float(a.effective_pct))
				var db := absf(float(b.effective_pct))
				return da > db if not is_equal_approx(da, db) else String(a.id) < String(b.id))
		"anchor":
			goods.sort_custom(func(a, b):
				var va := float(a.vs_anchor_pct)
				var vb := float(b.vs_anchor_pct)
				return va > vb if not is_equal_approx(va, vb) else String(a.id) < String(b.id))
		"shortage":
			goods.sort_custom(func(a, b):
				var sa := float(a.shortage)
				var sb := float(b.shortage)
				return sa > sb if not is_equal_approx(sa, sb) else String(a.id) < String(b.id))
		"price":
			goods.sort_custom(func(a, b):
				var pa := float(a.their_price)
				var pb := float(b.their_price)
				return pa > pb if not is_equal_approx(pa, pb) else String(a.id) < String(b.id))

	if _table_header_right != null:
		_table_header_right.visible = not _compact and goods.size() > 1

	while _table_pool.size() < goods.size():
		_table_pool.append(_create_table_row())

	for i in range(_table_pool.size()):
		var slot: Dictionary = _table_pool[i]
		var visible_row := i < goods.size()
		(slot.button as Control).visible = visible_row
		if not visible_row:
			slot.good_id = ""
			slot.good = {}
			continue
		var item: Dictionary = goods[i]
		var good_idx := int(item.get("good_index", -1))
		slot.good_id = String(item.id)
		slot.good = item
		(slot.icon as IconBadge).set_semantic(_good_icon_key(String(item.id)))
		(slot.name as Label).text = String(item.name)
		var has_custom := good_idx >= 0 and (_import_tariffs.has(good_idx) or _export_tariffs.has(good_idx))
		(slot.tag as Control).visible = has_custom
		var pct := float(item.effective_pct) if _sort != "anchor" else float(item.vs_anchor_pct)
		var theirs_lbl := slot.theirs as Label
		theirs_lbl.text = _price_text(float(item.their_price))
		theirs_lbl.add_theme_color_override("font_color", _diff_color(pct, pct < 0.0))
		(slot.ours as Label).text = _price_text(float(item.our_price)) if bool(item.has_ours) else "—"
		(slot.button as Control).tooltip_text = _tooltip_for(item)


func _create_table_row() -> Dictionary:
	var btn := Button.new()
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 28)
	btn.theme_type_variation = &"PKDossierRowButton"
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	btn.add_child(row)

	var icon: IconBadge = IconBadgeScene.instantiate()
	icon.custom_minimum_size = Vector2(22, 22)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_lbl := Label.new()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.theme_type_variation = &"PKDossierBody"
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var tag_lbl := Label.new()
	tag_lbl.theme_type_variation = &"PKDossierCaption"
	tag_lbl.text = "定税"
	tag_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS.darkened(0.22))
	tag_lbl.visible = false
	tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var theirs_lbl := Label.new()
	theirs_lbl.custom_minimum_size = Vector2(60, 0)
	theirs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	theirs_lbl.theme_type_variation = &"PKDossierBody"
	theirs_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var ours_lbl := Label.new()
	ours_lbl.custom_minimum_size = Vector2(60, 0)
	ours_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ours_lbl.theme_type_variation = &"PKDossierCaption"
	ours_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	row.add_child(icon)
	row.add_child(name_lbl)
	row.add_child(tag_lbl)
	row.add_child(theirs_lbl)
	row.add_child(ours_lbl)
	_table_rows_box.add_child(btn)
	var slot := {"button": btn, "good_id": "", "good": {}, "icon": icon, "name": name_lbl,
		"tag": tag_lbl, "theirs": theirs_lbl, "ours": ours_lbl}
	btn.pressed.connect(func() -> void:
		if not (slot.good as Dictionary).is_empty():
			good_selected.emit(slot.good, btn))
	return slot


static func _good_icon_key(stable_id: String) -> StringName:
	if stable_id.begins_with("good."):
		return StringName(stable_id)
	return StringName("good.%s" % stable_id)


static func _price_text(value: float) -> String:
	if value >= 100.0:
		return "%.0f" % value
	if value >= 10.0:
		return "%.1f" % value
	return "%.2f" % value


static func _pct_text(pct: float) -> String:
	var rounded := roundi(pct)
	if rounded > 0:
		return "+%d%%" % rounded
	return "%d%%" % rounded


static func _diff_color(pct: float, prefer_cheap: bool) -> Color:
	if absf(pct) < 5.0:
		return UITokens.DOSSIER_INK_SOFT
	if pct < 0.0:
		return UITokens.DOSSIER_VERDIGRIS if prefer_cheap else UITokens.DOSSIER_VERDIGRIS
	return UITokens.DOSSIER_OXBLOOD


static func _tooltip_for(item: Dictionary) -> String:
	var lines := PackedStringArray([
		"%s（点击调整进出口税）" % String(item.name),
		"对方均价：%s" % _price_text(float(item.their_price)),
	])
	if bool(item.has_ours):
		lines.append("本国均价：%s（价差 %s）" % [_price_text(float(item.our_price)), _pct_text(float(item.vs_ours_pct))])
	if float(item.cost_anchor) > 0.0:
		lines.append("成本基准：%s（溢价 %s）" % [_price_text(float(item.cost_anchor)), _pct_text(float(item.vs_anchor_pct))])
	lines.append("市场库存：%s · 紧缺度 %d%%" % [
		UITokens.format_compact_number_cn(float(item.stock), 1),
		roundi(float(item.shortage) * 100.0),
	])
	return "\n".join(lines)
