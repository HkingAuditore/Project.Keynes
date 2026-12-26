extends PanelContainer
class_name DiplomacyBilateralTradePopup

## 双边贸易往来货物明细二级窗口：展示与该国正在往来（在途/活跃商队）的我方出口与进口货物明细。

signal closed

const IconBadgeScene = preload("res://scenes/ui/icon_badge.tscn")
const PaperRule = preload("res://scripts/ui/components/military/military_paper_rule.gd")

var _return_focus: Control = null
var _title: Label
var _subtitle: Label
var _summary_label: Label
var _close_button: Button
var _export_empty: Label
var _import_empty: Label
var _export_box: VBoxContainer
var _import_box: VBoxContainer
var _export_pool: Array = []
var _import_pool: Array = []


func _init() -> void:
	visible = false
	z_index = 2
	theme_type_variation = &"PKPaperPopup"
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(540, 0)
	_build_ui()


func open_for(country_name: String, partner_trade: Dictionary, goods_detail: Dictionary, source: Control) -> void:
	_return_focus = source
	_title.text = "与%s的贸易往来明细" % country_name
	_subtitle.text = "当前活跃/在途商队逐货物明细（含税负与补贴）"

	var exp_now := int(partner_trade.get("export_base", 0))
	var imp_now := int(partner_trade.get("import_base", 0))
	var exp_cum := int(partner_trade.get("cumulative_export_base", 0))
	var imp_cum := int(partner_trade.get("cumulative_import_base", 0))
	var ord_now := int(partner_trade.get("order_count", 0))
	var ord_cum := int(partner_trade.get("cumulative_order_count", 0))
	_summary_label.text = "本周期：出口 %s · 进口 %s · %d 单　｜　累计：出口 %s · 进口 %s · %d 单" % [
		_money(exp_now), _money(imp_now), ord_now, _money(exp_cum), _money(imp_cum), ord_cum]

	var exports: Array = goods_detail.get("exports", []) as Array if bool(goods_detail.get("ok", false)) else []
	var imports: Array = goods_detail.get("imports", []) as Array if bool(goods_detail.get("ok", false)) else []
	_fill_list(_export_box, _export_pool, _export_empty, exports, "当前暂无在途出口商队货物")
	_fill_list(_import_box, _import_pool, _import_empty, imports, "当前暂无在途进口商队货物")

	visible = true
	_recenter()
	call_deferred("_recenter")
	UIAnimation.crossfade(self)
	_close_button.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()


func export_row_count() -> int:
	var n := 0
	for s in _export_pool:
		if (s.row as Control).visible:
			n += 1
	return n


func import_row_count() -> int:
	var n := 0
	for s in _import_pool:
		if (s.row as Control).visible:
			n += 1
	return n


func _recenter() -> void:
	if not visible:
		return
	var min_sz := get_combined_minimum_size()
	size = Vector2(maxf(540.0, min_sz.x), minf(min_sz.y, 520.0))
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(504, 0)
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)

	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	head.add_child(names)

	_title = Label.new()
	_title.theme_type_variation = &"PKDossierHeading"
	names.add_child(_title)

	_subtitle = Label.new()
	_subtitle.theme_type_variation = &"PKDossierCaption"
	names.add_child(_subtitle)

	_close_button = Button.new()
	_close_button.custom_minimum_size = Vector2(64, 32)
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_button.theme_type_variation = &"PKSlipButton"
	_close_button.text = "关闭"
	_close_button.pressed.connect(close)
	UIAnimation.bind_tactile_button(_close_button)
	head.add_child(_close_button)

	_summary_label = Label.new()
	_summary_label.custom_minimum_size = Vector2(500, 0)
	_summary_label.theme_type_variation = &"PKDossierCaption"
	_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_summary_label)

	var r1 := PaperRule.new()
	r1.seed_value = 71
	col.add_child(r1)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(504, 280)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	var exp_title := Label.new()
	exp_title.theme_type_variation = &"PKDossierKicker"
	exp_title.text = "我方出口货物"
	exp_title.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	body.add_child(exp_title)
	body.add_child(_make_header())
	_export_empty = _make_empty_label()
	body.add_child(_export_empty)
	_export_box = VBoxContainer.new()
	_export_box.add_theme_constant_override("separation", 2)
	body.add_child(_export_box)

	var r2 := PaperRule.new()
	r2.seed_value = 83
	body.add_child(r2)

	var imp_title := Label.new()
	imp_title.theme_type_variation = &"PKDossierKicker"
	imp_title.text = "我方进口货物"
	imp_title.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS.darkened(0.2))
	body.add_child(imp_title)
	body.add_child(_make_header())
	_import_empty = _make_empty_label()
	body.add_child(_import_empty)
	_import_box = VBoxContainer.new()
	_import_box.add_theme_constant_override("separation", 2)
	body.add_child(_import_box)


func _make_header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for spec in [
		{"text": "商品", "expand": true, "width": 0, "align": HORIZONTAL_ALIGNMENT_LEFT},
		{"text": "数量", "expand": false, "width": 66, "align": HORIZONTAL_ALIGNMENT_RIGHT},
		{"text": "货值", "expand": false, "width": 70, "align": HORIZONTAL_ALIGNMENT_RIGHT},
		{"text": "关税/补贴", "expand": false, "width": 78, "align": HORIZONTAL_ALIGNMENT_RIGHT},
		{"text": "单数", "expand": false, "width": 44, "align": HORIZONTAL_ALIGNMENT_RIGHT},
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


func _make_empty_label() -> Label:
	var lbl := Label.new()
	lbl.theme_type_variation = &"PKDossierCaption"
	lbl.visible = false
	return lbl


func _fill_list(box: VBoxContainer, pool: Array, empty_lbl: Label, items: Array, empty_text: String) -> void:
	empty_lbl.text = empty_text
	empty_lbl.visible = items.is_empty()
	while pool.size() < items.size():
		pool.append(_create_row(box))
	for i in range(pool.size()):
		var slot: Dictionary = pool[i]
		var vis := i < items.size()
		(slot.row as Control).visible = vis
		if not vis:
			continue
		var item: Dictionary = items[i]
		var sid := String(item.get("id", ""))
		(slot.icon as IconBadge).set_semantic(StringName(sid if sid.begins_with("good.") else "good.%s" % sid))
		(slot.name as Label).text = String(item.get("name", sid))
		(slot.qty as Label).text = UITokens.format_compact_number_cn(float(item.get("quantity", 0.0)), 1)
		(slot.val as Label).text = _money(int(item.get("value", 0)))
		var tax := int(item.get("tariff", 0))
		var tax_lbl := slot.tax as Label
		if tax > 0:
			tax_lbl.text = "税 +%s" % _money(tax)
			tax_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
		elif tax < 0:
			tax_lbl.text = "补 -%s" % _money(-tax)
			tax_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		else:
			tax_lbl.text = "0"
			tax_lbl.remove_theme_color_override("font_color")
		(slot.orders as Label).text = "%d" % int(item.get("orders", 0))


func _create_row(box: VBoxContainer) -> Dictionary:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 26)
	row.add_theme_constant_override("separation", 6)

	var icon: IconBadge = IconBadgeScene.instantiate()
	icon.custom_minimum_size = Vector2(22, 22)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var name_lbl := Label.new()
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.theme_type_variation = &"PKDossierBody"
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	var qty_lbl := Label.new()
	qty_lbl.custom_minimum_size = Vector2(66, 0)
	qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	qty_lbl.theme_type_variation = &"PKDossierCaption"

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(70, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.theme_type_variation = &"PKDossierBody"

	var tax_lbl := Label.new()
	tax_lbl.custom_minimum_size = Vector2(78, 0)
	tax_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tax_lbl.theme_type_variation = &"PKDossierCaption"

	var ord_lbl := Label.new()
	ord_lbl.custom_minimum_size = Vector2(44, 0)
	ord_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ord_lbl.theme_type_variation = &"PKDossierCaption"

	row.add_child(icon)
	row.add_child(name_lbl)
	row.add_child(qty_lbl)
	row.add_child(val_lbl)
	row.add_child(tax_lbl)
	row.add_child(ord_lbl)
	box.add_child(row)
	return {"row": row, "icon": icon, "name": name_lbl, "qty": qty_lbl,
		"val": val_lbl, "tax": tax_lbl, "orders": ord_lbl}


static func _money(raw: int) -> String:
	return UITokens.format_compact_number_cn(float(raw) / 10000.0, 2)
