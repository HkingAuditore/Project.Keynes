extends PanelContainer
class_name DiplomacyBilateralTradePopup

## 双边贸易往来货物明细二级窗口：按发货顺序显示近期往来及分商品汇总。

signal closed

const IconBadgeScene = preload("res://scenes/ui/icon_badge.tscn")
const PaperRule = preload("res://scripts/ui/components/military/military_paper_rule.gd")
const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")

const DEFAULT_WIDTH := 540.0
const MAX_HEIGHT := 520.0
const COMPACT_WIDTH := 460.0

var _return_focus: Control = null
var _compact := false
var _resize_host: Control = null
var _margin: MarginContainer
var _col: VBoxContainer
var _title: Label
var _close_button: Button
var _recent_empty: Label
var _recent_box: VBoxContainer
var _recent_pool: Array = []
var _scroll: ScrollContainer
var _export_empty: Label
var _import_empty: Label
var _export_box: VBoxContainer
var _import_box: VBoxContainer
var _export_pool: Array = []
var _import_pool: Array = []
var _header_slots: Array = []


func _init() -> void:
	visible = false
	z_index = 2
	theme_type_variation = &"PKPaperPopup"
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	_build_ui()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PARENTED or what == NOTIFICATION_ENTER_TREE:
		_bind_resize_host()
	elif what == NOTIFICATION_EXIT_TREE:
		_unbind_resize_host()


func _bind_resize_host() -> void:
	var host := get_parent() as Control
	if host == _resize_host:
		return
	_unbind_resize_host()
	_resize_host = host
	if _resize_host != null and not _resize_host.resized.is_connected(_on_host_resized):
		_resize_host.resized.connect(_on_host_resized)


func _unbind_resize_host() -> void:
	if _resize_host != null and is_instance_valid(_resize_host) and _resize_host.resized.is_connected(_on_host_resized):
		_resize_host.resized.disconnect(_on_host_resized)
	_resize_host = null


func _on_host_resized() -> void:
	if visible:
		_recenter()


func open_for(country_name: String, goods_detail: Dictionary, source: Control) -> void:
	_bind_resize_host()
	_return_focus = source
	_title.text = "与%s的贸易往来明细" % country_name
	_title.tooltip_text = _title.text
	_scroll.scroll_vertical = 0
	_update_details(goods_detail)
	visible = true
	_recenter()
	call_deferred("_recenter")
	UIAnimation.crossfade(self)
	_close_button.grab_focus()


func refresh_details(goods_detail: Dictionary) -> void:
	if visible and goods_detail.get("ok", false):
		_update_details(goods_detail)


func _update_details(goods_detail: Dictionary) -> void:
	_fill_list(_recent_box, _recent_pool, _recent_empty, goods_detail.get("recent", []), "暂无发货记录")
	var exports: Array = goods_detail.get("exports", []) as Array if bool(goods_detail.get("ok", false)) else []
	var imports: Array = goods_detail.get("imports", []) as Array if bool(goods_detail.get("ok", false)) else []
	_fill_list(_export_box, _export_pool, _export_empty, exports, "暂无出口记录")
	_fill_list(_import_box, _import_pool, _import_empty, imports, "暂无进口记录")
	_apply_column_metrics()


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


func _available_size() -> Vector2:
	var host := get_parent() as Control
	if host != null and host.size.x > 1.0 and host.size.y > 1.0:
		return host.size
	var vp := ViewportProfile.safe_size_for(self)
	var safe := TouchUI.safe_insets()
	return Vector2(
		maxf(240.0, vp.x - float(safe.get("left", 0.0)) - float(safe.get("right", 0.0))),
		maxf(220.0, vp.y - float(safe.get("top", 0.0)) - float(safe.get("bottom", 0.0)))
	)


func _recenter() -> void:
	if not visible:
		return
	var avail := _available_size()
	var pad_x := 12.0 if avail.x < 600.0 else 24.0
	var pad_y := 16.0 if avail.y < 540.0 else 24.0
	var w := clampf(DEFAULT_WIDTH, minf(240.0, avail.x - pad_x), maxf(240.0, avail.x - pad_x))
	_compact = w < COMPACT_WIDTH
	var mx := 10 if _compact else 18
	var my := 10 if _compact else 14
	_margin.add_theme_constant_override("margin_left", mx)
	_margin.add_theme_constant_override("margin_right", mx)
	_margin.add_theme_constant_override("margin_top", my)
	_margin.add_theme_constant_override("margin_bottom", my)
	var inner_sb := get_theme_stylebox("panel")
	var sb_x := (inner_sb.get_margin(SIDE_LEFT) + inner_sb.get_margin(SIDE_RIGHT)) if inner_sb != null else 0.0
	var inner_w := maxf(180.0, w - float(mx * 2) - sb_x)
	_col.custom_minimum_size = Vector2(inner_w, 0)
	_scroll.custom_minimum_size = Vector2(inner_w, clampf(avail.y * 0.48, 140.0, 280.0))
	_apply_column_metrics()
	var max_h := maxf(200.0, minf(MAX_HEIGHT, avail.y - pad_y))
	custom_minimum_size = Vector2.ZERO
	var min_sz := get_combined_minimum_size()
	size = Vector2(w, clampf(min_sz.y, minf(220.0, max_h), max_h))
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)


func _apply_column_metrics() -> void:
	var sep := 4 if _compact else 6
	var icon_sz := Vector2(18, 18) if _compact else Vector2(22, 22)
	var qty_w := 44.0 if _compact else 66.0
	var val_w := 50.0 if _compact else 70.0
	var tax_w := 56.0 if _compact else 78.0
	var ord_w := 28.0 if _compact else 44.0
	for h in _header_slots:
		var row := h.row as HBoxContainer
		row.add_theme_constant_override("separation", sep)
		(h.qty as Label).custom_minimum_size.x = qty_w
		(h.val as Label).custom_minimum_size.x = val_w
		(h.tax as Label).text = "税/补" if _compact else "关税/补贴"
		(h.tax as Label).custom_minimum_size.x = tax_w
		if h.orders != null:
			(h.orders as Label).text = "单" if _compact else "单数"
			(h.orders as Label).custom_minimum_size.x = ord_w
	for pool in [_recent_pool, _export_pool, _import_pool]:
		for slot in pool:
			(slot.row as HBoxContainer).add_theme_constant_override("separation", sep)
			(slot.icon as Control).custom_minimum_size = icon_sz
			(slot.qty as Label).custom_minimum_size.x = qty_w
			(slot.val as Label).custom_minimum_size.x = val_w
			(slot.tax as Label).custom_minimum_size.x = tax_w
			if slot.orders != null:
				(slot.orders as Label).custom_minimum_size.x = ord_w


func _build_ui() -> void:
	_margin = MarginContainer.new()
	_margin.add_theme_constant_override("margin_left", 18)
	_margin.add_theme_constant_override("margin_top", 14)
	_margin.add_theme_constant_override("margin_right", 18)
	_margin.add_theme_constant_override("margin_bottom", 14)
	add_child(_margin)

	_col = VBoxContainer.new()
	_col.add_theme_constant_override("separation", 8)
	_margin.add_child(_col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	_col.add_child(head)

	_title = Label.new()
	_title.theme_type_variation = &"PKDossierHeading"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.clip_text = true
	head.add_child(_title)

	_close_button = Button.new()
	_close_button.custom_minimum_size = Vector2(64, 32)
	_close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_button.theme_type_variation = &"PKSlipButton"
	_close_button.text = "关闭"
	_close_button.pressed.connect(close)
	UIAnimation.bind_tactile_button(_close_button)
	head.add_child(_close_button)

	var r1 := PaperRule.new()
	r1.seed_value = 71
	_col.add_child(r1)

	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(0, 220)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_col.add_child(_scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	_scroll.add_child(body)

	body.add_child(_make_header(true))
	_recent_empty = _make_empty_label()
	body.add_child(_recent_empty)
	_recent_box = VBoxContainer.new()
	_recent_box.add_theme_constant_override("separation", 2)
	body.add_child(_recent_box)
	body.add_child(PaperRule.new())

	var exp_title := Label.new()
	exp_title.theme_type_variation = &"PKDossierKicker"
	exp_title.text = "出口汇总"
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
	imp_title.text = "进口汇总"
	imp_title.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS.darkened(0.2))
	body.add_child(imp_title)
	body.add_child(_make_header())
	_import_empty = _make_empty_label()
	body.add_child(_import_empty)
	_import_box = VBoxContainer.new()
	_import_box.add_theme_constant_override("separation", 2)
	body.add_child(_import_box)


func _make_header(recent := false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4 if _compact else 6)
	var name_lbl := Label.new()
	name_lbl.theme_type_variation = &"PKDossierCaption"
	name_lbl.text = "方向 · 商品" if recent else "商品"
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.clip_text = true
	row.add_child(name_lbl)

	var qty_lbl := Label.new()
	qty_lbl.theme_type_variation = &"PKDossierCaption"
	qty_lbl.text = "数量"
	qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	qty_lbl.custom_minimum_size = Vector2(44 if _compact else 66, 0)
	row.add_child(qty_lbl)

	var val_lbl := Label.new()
	val_lbl.theme_type_variation = &"PKDossierCaption"
	val_lbl.text = "货值"
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.custom_minimum_size = Vector2(50 if _compact else 70, 0)
	row.add_child(val_lbl)

	var tax_lbl := Label.new()
	tax_lbl.theme_type_variation = &"PKDossierCaption"
	tax_lbl.text = "税/补" if _compact else "关税/补贴"
	tax_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tax_lbl.custom_minimum_size = Vector2(56 if _compact else 78, 0)
	row.add_child(tax_lbl)

	var ord_lbl: Label = null
	if not recent:
		ord_lbl = Label.new()
		ord_lbl.theme_type_variation = &"PKDossierCaption"
		ord_lbl.text = "单" if _compact else "单数"
		ord_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ord_lbl.custom_minimum_size = Vector2(28 if _compact else 44, 0)
		row.add_child(ord_lbl)
	_header_slots.append({"row": row, "qty": qty_lbl, "val": val_lbl, "tax": tax_lbl, "orders": ord_lbl})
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
		var good_name := String(item.get("name", sid))
		if box == _recent_box:
			var direction := "出口" if int(item.direction) == 1 else "进口"
			good_name = "%s · %s" % [direction, good_name]
		else:
			(slot.orders as Label).text = "%d" % int(item.get("orders", 0))
		(slot.name as Label).text = good_name
		(slot.name as Label).tooltip_text = good_name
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
	name_lbl.clip_text = true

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

	row.add_child(icon)
	row.add_child(name_lbl)
	row.add_child(qty_lbl)
	row.add_child(val_lbl)
	row.add_child(tax_lbl)
	var ord_lbl: Label
	if box != _recent_box:
		ord_lbl = Label.new()
		ord_lbl.custom_minimum_size = Vector2(44, 0)
		ord_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ord_lbl.theme_type_variation = &"PKDossierCaption"
		row.add_child(ord_lbl)
	box.add_child(row)
	return {"row": row, "icon": icon, "name": name_lbl, "qty": qty_lbl,
		"val": val_lbl, "tax": tax_lbl, "orders": ord_lbl}


static func _money(raw: int) -> String:
	return UITokens.format_compact_number_cn(float(raw) / 10000.0, 2)
