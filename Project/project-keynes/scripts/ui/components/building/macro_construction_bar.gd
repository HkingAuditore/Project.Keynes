class_name MacroConstructionBar
extends PanelContainer

## PC + 移动端「宏观建造镜头」停靠浮条与可展开「推荐地块榜」。
##
## 只读原生 `construction_map_quotes` 的已发布评估结果，不拥有任何模拟状态。

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const MoneyIconScene := preload("res://scenes/ui/money_icon.tscn")
const BUILD_COUNTS := preload("res://scripts/game/player_command_validation.gd").CONSTRUCTION_COUNTS
const MONEY_SCALE := 10000.0
const MAX_RECOMMENDED_ROWS := 48
const STATUS_AUTO_HIDE_SEC := 2.4

signal count_changed(count: int)
signal build_cell_requested(cell_idx: int)
signal locate_cell_requested(cell_idx: int)
signal return_to_catalog_requested()
signal close_requested()
signal layout_changed()

var _building_id := ""
var _building_name := ""
var _build_count := 1
var _sort_mode := "recommended"
var _district_filter := -1
var _list_expanded := false
var _last_entries: Array[Dictionary] = []
var _pending_cells: Dictionary = {}
var _status_serial := 0

var _root: VBoxContainer
var _list_panel: PanelContainer
var _list_scroll: ScrollContainer
var _list_rows: VBoxContainer
var _list_empty: Label
var _sort_picker: OptionButton
var _district_picker: OptionButton
var _building_icon: IconBadge
var _title_label: Label
var _cash_row: HBoxContainer
var _cash_icon: TextureRect
var _cash_label: Label
var _status_label: Label
var _count_picker: OptionButton
var _toggle_list_btn: Button
var _return_btn: Button
var _close_btn: Button
var _row_pool: Array[HBoxContainer] = []


func _init() -> void:
	visible = false
	theme_type_variation = &"PKArchivePanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_build_ui()


func open_for_building(building_id: String, building_name: String, count: int = 1,
		district_filter: int = -1, icon_key: StringName = &"economy.building") -> void:
	_building_id = building_id
	_building_name = building_name if not building_name.is_empty() else building_id
	_build_count = count
	_district_filter = district_filter
	_pending_cells.clear()
	_sync_count_picker()
	if _building_icon != null:
		_building_icon.set_semantic(icon_key if icon_key != &"" else &"economy.building",
			UITokens.DOSSIER_BRASS)
	_title_label.text = _building_name
	_title_label.tooltip_text = "点击地图高亮地块连续建造「%s」（右键 / Esc 退出）" % _building_name
	_cash_row.visible = false
	clear_status()
	visible = true
	move_to_front()


func close_bar() -> void:
	visible = false
	_list_expanded = false
	_status_serial += 1
	if _list_panel != null:
		_list_panel.visible = false
	if _toggle_list_btn != null:
		_toggle_list_btn.set_pressed_no_signal(false)
	if _status_label != null:
		_status_label.visible = false
	_pending_cells.clear()


func is_open() -> bool:
	return visible


func is_list_expanded() -> bool:
	return _list_expanded


func current_building_id() -> String:
	return _building_id


func current_count() -> int:
	return _build_count


func mark_cell_pending(cell_idx: int) -> void:
	_pending_cells[cell_idx] = true
	_rebuild_recommended_list()


func clear_status() -> void:
	_status_serial += 1
	if _status_label == null:
		return
	var was_visible := _status_label.visible
	_status_label.text = ""
	_status_label.visible = false
	if was_visible:
		call_deferred("_emit_layout_changed")


func set_status(text: String, ok: bool = true, auto_hide: bool = false) -> void:
	if _status_label == null:
		return
	_status_serial += 1
	var clean := text.strip_edges()
	var was_visible := _status_label.visible
	_status_label.text = clean
	_status_label.visible = not clean.is_empty()
	_status_label.add_theme_color_override("font_color",
		UITokens.DOSSIER_VERDIGRIS if ok else UITokens.DOSSIER_UMBER)
	if was_visible != _status_label.visible:
		call_deferred("_emit_layout_changed")
	if auto_hide and _status_label.visible and is_inside_tree():
		var serial := _status_serial
		get_tree().create_timer(STATUS_AUTO_HIDE_SEC).timeout.connect(func() -> void:
			if _status_serial == serial:
				clear_status(), CONNECT_ONE_SHOT)


func apply_quotes(model: Dictionary) -> void:
	var bname := String(model.get("building_name", ""))
	if not bname.is_empty():
		_building_name = bname
		_title_label.text = _building_name
		_title_label.tooltip_text = "点击地图高亮地块连续建造「%s」（右键 / Esc 退出）" % _building_name
	if bool(model.get("clear_pending", false)):
		_pending_cells.clear()
	var available_cash := float(model.get("available_cash", 0)) / MONEY_SCALE
	_cash_label.text = UITokens.format_compact_number_cn(available_cash)
	_cash_row.visible = true

	var entries: Array[Dictionary] = []
	var raw_entries: Variant = model.get("entries", [])
	if raw_entries is Array:
		for item in raw_entries:
			if item is Dictionary:
				entries.append(item)
	_last_entries = entries

	var district_names: Dictionary = {}
	for entry in entries:
		var did := int(entry.get("district_id", -1))
		if did > 0:
			district_names[did] = String(entry.get("district_name", "区划 #%d" % did))
	_sync_district_picker(district_names)
	_rebuild_recommended_list()


func _emit_layout_changed() -> void:
	layout_changed.emit()


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	_root = VBoxContainer.new()
	_root.add_theme_constant_override("separation", 6)
	margin.add_child(_root)

	# 可折叠的「推荐地块榜」抽屉（位于浮条上方）
	_list_panel = PanelContainer.new()
	_list_panel.theme_type_variation = &"PKPaperCard"
	_list_panel.visible = false
	_list_panel.custom_minimum_size = Vector2(0.0, 220.0)
	_root.add_child(_list_panel)

	var list_margin := MarginContainer.new()
	list_margin.add_theme_constant_override("margin_left", 10)
	list_margin.add_theme_constant_override("margin_right", 10)
	list_margin.add_theme_constant_override("margin_top", 8)
	list_margin.add_theme_constant_override("margin_bottom", 8)
	_list_panel.add_child(list_margin)

	var list_box := VBoxContainer.new()
	list_box.add_theme_constant_override("separation", 6)
	list_margin.add_child(list_box)

	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 8)
	list_box.add_child(filter_row)

	var list_title := Label.new()
	list_title.text = "推荐地块"
	list_title.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	list_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_row.add_child(list_title)

	_district_picker = OptionButton.new()
	_district_picker.focus_mode = Control.FOCUS_NONE
	_district_picker.add_item("全部区划", -1)
	_district_picker.item_selected.connect(func(idx: int) -> void:
		_district_filter = _district_picker.get_item_id(idx)
		_rebuild_recommended_list())
	filter_row.add_child(_district_picker)

	_sort_picker = OptionButton.new()
	_sort_picker.focus_mode = Control.FOCUS_NONE
	_sort_picker.add_item("综合推荐", 0)
	_sort_picker.add_item("失业人口", 1)
	_sort_picker.add_item("资源储量", 2)
	_sort_picker.add_item("最低造价", 3)
	_sort_picker.item_selected.connect(func(idx: int) -> void:
		const MODES := ["recommended", "labor", "resource", "cost"]
		_sort_mode = MODES[clampi(idx, 0, MODES.size() - 1)]
		_rebuild_recommended_list())
	filter_row.add_child(_sort_picker)

	_list_scroll = ScrollContainer.new()
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list_scroll.custom_minimum_size = Vector2(0.0, 176.0)
	list_box.add_child(_list_scroll)

	_list_rows = VBoxContainer.new()
	_list_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_rows.add_theme_constant_override("separation", 4)
	_list_scroll.add_child(_list_rows)

	_list_empty = Label.new()
	_list_empty.text = "当前筛选下暂无可建造地块。"
	_list_empty.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	_list_empty.visible = false
	list_box.add_child(_list_empty)

	# 主操作行：建筑图标 + 建筑名 + 数量 + 可用国库（带金币图标）+ 图标动作组
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	_root.add_child(top_row)

	_building_icon = IconBadge.new()
	_building_icon.custom_minimum_size = Vector2(22.0, 22.0)
	_building_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_building_icon.set_semantic(&"economy.building", UITokens.DOSSIER_BRASS)
	top_row.add_child(_building_icon)

	_title_label = Label.new()
	_title_label.text = ""
	_title_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_title_label.add_theme_font_size_override("font_size", 15)
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(_title_label)

	var title_gap := Control.new()
	title_gap.custom_minimum_size = Vector2(6.0, 0.0)
	title_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(title_gap)

	_count_picker = OptionButton.new()
	_count_picker.focus_mode = Control.FOCUS_NONE
	_count_picker.custom_minimum_size = Vector2(72.0, 30.0)
	_count_picker.tooltip_text = "单次点击建造数量"
	for c in BUILD_COUNTS:
		_count_picker.add_item("×%d" % int(c), int(c))
	_count_picker.item_selected.connect(func(idx: int) -> void:
		_build_count = _count_picker.get_item_id(idx)
		count_changed.emit(_build_count))
	top_row.add_child(_count_picker)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	_cash_row = HBoxContainer.new()
	_cash_row.add_theme_constant_override("separation", 4)
	_cash_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_cash_row.tooltip_text = "可用国库（已扣除待建队列占用）"
	_cash_row.visible = false
	top_row.add_child(_cash_row)

	_cash_icon = MoneyIconScene.instantiate() as TextureRect
	MoneyDisplay.apply_icon(_cash_icon, 15)
	_cash_row.add_child(_cash_icon)

	_cash_label = Label.new()
	_cash_label.text = ""
	_cash_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_cash_label.add_theme_font_size_override("font_size", 15)
	_cash_row.add_child(_cash_label)

	_toggle_list_btn = Button.new()
	_toggle_list_btn.focus_mode = Control.FOCUS_NONE
	_toggle_list_btn.custom_minimum_size = Vector2(30.0, 30.0)
	IconButton.apply(_toggle_list_btn, &"summary.overview", IconButton.SMALL,
		"展开/收起推荐地块列表", true, false)
	_toggle_list_btn.toggled.connect(func(pressed: bool) -> void:
		_list_expanded = pressed
		_list_panel.visible = pressed
		if pressed:
			_rebuild_recommended_list()
		call_deferred("_emit_layout_changed"))
	top_row.add_child(_toggle_list_btn)

	_return_btn = Button.new()
	_return_btn.focus_mode = Control.FOCUS_NONE
	_return_btn.custom_minimum_size = Vector2(30.0, 30.0)
	IconButton.apply(_return_btn, &"economy.building", IconButton.SMALL,
		"切换建筑（返回建造目录）")
	_return_btn.pressed.connect(func() -> void: return_to_catalog_requested.emit())
	top_row.add_child(_return_btn)

	_close_btn = Button.new()
	_close_btn.focus_mode = Control.FOCUS_NONE
	_close_btn.custom_minimum_size = Vector2(30.0, 30.0)
	IconButton.apply(_close_btn, &"action.close", IconButton.SMALL,
		"退出建造模式（右键 / Esc）")
	_close_btn.pressed.connect(func() -> void: close_requested.emit())
	top_row.add_child(_close_btn)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.visible = false
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	_root.add_child(_status_label)

	if TouchUI.is_touch():
		for btn: Control in [_count_picker, _toggle_list_btn, _return_btn, _close_btn]:
			btn.custom_minimum_size = Vector2(maxf(btn.custom_minimum_size.x, 42.0), 42.0)


func _sync_count_picker() -> void:
	if _count_picker == null:
		return
	for i in range(_count_picker.item_count):
		if _count_picker.get_item_id(i) == _build_count:
			_count_picker.select(i)
			return
	_count_picker.select(0)


func _sync_district_picker(district_names: Dictionary) -> void:
	if _district_picker == null:
		return
	var current_id := _district_filter
	_district_picker.clear()
	_district_picker.add_item("全部区划", -1)
	var ids: Array = district_names.keys()
	ids.sort()
	var selected_idx := 0
	for did in ids:
		_district_picker.add_item(String(district_names[did]), int(did))
		if int(did) == current_id:
			selected_idx = _district_picker.item_count - 1
	_district_picker.select(selected_idx)
	_district_filter = _district_picker.get_item_id(selected_idx)


func _rebuild_recommended_list() -> void:
	if not _list_expanded or _list_rows == null:
		return
	var filtered: Array[Dictionary] = []
	for entry in _last_entries:
		if not bool(entry.get("eligible", false)):
			continue
		if _district_filter > 0 and int(entry.get("district_id", -1)) != _district_filter:
			continue
		filtered.append(entry)

	filtered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		match _sort_mode:
			"labor":
				var la := int(a.get("free_labor", 0))
				var lb := int(b.get("free_labor", 0))
				if la != lb: return la > lb
			"resource":
				var ra := int(a.get("resource_reserve", 0))
				var rb := int(b.get("resource_reserve", 0))
				if ra != rb: return ra > rb
			"cost":
				var ca := int(a.get("cash_required", 0))
				var cb := int(b.get("cash_required", 0))
				if ca != cb: return ca < cb
		var sa := int(a.get("score_q16", 0))
		var sb := int(b.get("score_q16", 0))
		if sa != sb:
			return sa > sb
		return int(a.get("cell", 0)) < int(b.get("cell", 0))
	)

	var show_count := mini(filtered.size(), MAX_RECOMMENDED_ROWS)
	_list_empty.visible = show_count == 0
	while _row_pool.size() < show_count:
		var row := _create_row_widget()
		_list_rows.add_child(row)
		_row_pool.append(row)

	for i in range(_row_pool.size()):
		var row := _row_pool[i]
		if i >= show_count:
			row.visible = false
			continue
		row.visible = true
		var entry := filtered[i]
		var cell_idx := int(entry.get("cell", -1))
		var name_lbl := row.get_node("Name") as Label
		var existing_lbl := row.get_node("Existing") as Label
		var labor_lbl := row.get_node("Labor") as Label
		var reserve_lbl := row.get_node("Reserve") as Label
		var cost_row := row.get_node("CostRow") as Control
		var cost_lbl := row.get_node("CostRow/Cost") as Label
		var locate_btn := row.get_node("Locate") as Button
		var build_btn := row.get_node("Build") as Button

		var dname := String(entry.get("district_name", ""))
		var cell_label := String(entry.get("cell_name", "地块 #%d" % cell_idx))
		name_lbl.text = "%s%s" % [cell_label, (" · %s" % dname) if not dname.is_empty() else ""]
		var labor := int(entry.get("free_labor", 0))
		var reserve := int(entry.get("resource_reserve", 0))
		var cost_gold := float(entry.get("cash_required", 0)) / MONEY_SCALE
		var existing := int(entry.get("existing_count", 0))
		existing_lbl.text = "已有 %d" % existing
		labor_lbl.text = "失业 %s人" % UITokens.format_compact_number_cn(labor, 0)
		labor_lbl.add_theme_color_override("font_color",
			UITokens.DOSSIER_VERDIGRIS if labor > 0 else UITokens.DOSSIER_UMBER)
		reserve_lbl.visible = reserve > 0
		if reserve > 0:
			reserve_lbl.text = "储量 %s" % UITokens.format_compact_number_cn(reserve)
		cost_row.visible = cost_gold > 0.0
		cost_lbl.text = UITokens.format_compact_number_cn(cost_gold)

		locate_btn.set_meta(&"cell_idx", cell_idx)
		build_btn.set_meta(&"cell_idx", cell_idx)
		var pending := _pending_cells.has(cell_idx)
		build_btn.disabled = pending
		var btn_label := "排队中" if pending else ("建造" if _build_count <= 1 else ("建×%d" % _build_count))
		build_btn.text = btn_label


func _create_row_widget() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var name_lbl := Label.new()
	name_lbl.name = "Name"
	name_lbl.custom_minimum_size = Vector2(128.0, 0.0)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_lbl.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	row.add_child(name_lbl)

	var existing_lbl := Label.new()
	existing_lbl.name = "Existing"
	existing_lbl.custom_minimum_size = Vector2(68.0, 0.0)
	existing_lbl.add_theme_font_size_override("font_size", 13)
	existing_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	row.add_child(existing_lbl)

	var labor_lbl := Label.new()
	labor_lbl.name = "Labor"
	labor_lbl.custom_minimum_size = Vector2(82.0, 0.0)
	labor_lbl.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	labor_lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(labor_lbl)

	var reserve_lbl := Label.new()
	reserve_lbl.name = "Reserve"
	reserve_lbl.custom_minimum_size = Vector2(88.0, 0.0)
	reserve_lbl.add_theme_font_size_override("font_size", 13)
	reserve_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	row.add_child(reserve_lbl)

	var cost_row := HBoxContainer.new()
	cost_row.name = "CostRow"
	cost_row.add_theme_constant_override("separation", 3)
	cost_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cost_icon := MoneyIconScene.instantiate() as TextureRect
	MoneyDisplay.apply_icon(cost_icon, 13)
	cost_row.add_child(cost_icon)
	var cost_lbl := Label.new()
	cost_lbl.name = "Cost"
	cost_lbl.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	cost_lbl.add_theme_font_size_override("font_size", 13)
	cost_row.add_child(cost_lbl)
	row.add_child(cost_row)

	var locate_btn := Button.new()
	locate_btn.name = "Locate"
	locate_btn.focus_mode = Control.FOCUS_NONE
	locate_btn.custom_minimum_size = Vector2(28.0, 28.0)
	IconButton.apply(locate_btn, &"action.fit", IconButton.SMALL, "定位到此地块")
	locate_btn.pressed.connect(func() -> void:
		locate_cell_requested.emit(int(locate_btn.get_meta(&"cell_idx", -1))))
	row.add_child(locate_btn)

	var build_btn := Button.new()
	build_btn.name = "Build"
	build_btn.theme_type_variation = &"PKPrimaryButton"
	build_btn.focus_mode = Control.FOCUS_NONE
	build_btn.custom_minimum_size = Vector2(76.0, 28.0)
	IconButton.apply_with_text(build_btn, &"action.add", "建造", IconButton.SMALL, "在此地块下单建造")
	build_btn.pressed.connect(func() -> void:
		build_cell_requested.emit(int(build_btn.get_meta(&"cell_idx", -1))))
	row.add_child(build_btn)
	return row
