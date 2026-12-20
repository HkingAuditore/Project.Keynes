extends RefCounted

## Visual GM sandbox operations tab: treasury, goods, era/tech, settlement tier, and local buildings.
## Front end only reads published snapshots via host._main.call("get_gm_snapshot", ...)
## and dispatches requests through host._run_gm_visual_command(...).

var _host: Control
var _skip_confirm_check: CheckBox
var _prosper_era_spin: SpinBox
var _prosper_spread_spin: SpinBox
var _prosper_population_spin: SpinBox
var _prosper_population_spread_spin: SpinBox
var _status_label: Label
var _country_option: OptionButton
var _selected_cell_label: Label
var _cash_info_label: Label
var _cash_spin: SpinBox

var _good_target_option: OptionButton
var _good_search: LineEdit
var _good_option: OptionButton
var _good_stock_label: Label
var _good_spin: SpinBox

var _era_info_label: Label
var _era_option: OptionButton
var _era_include_current_check: CheckBox
var _tech_search: LineEdit
var _tech_option: OptionButton

var _city_info_label: Label
var _tier_option: OptionButton
var _pop_spin: SpinBox

var _building_search: LineEdit
var _building_option: OptionButton
var _building_spin: SpinBox
var _existing_buildings_box: HFlowContainer

var _catalog: Dictionary = {}
var _snapshot: Dictionary = {}
var _filtered_goods: Array[Dictionary] = []
var _filtered_techs: Array[Dictionary] = []
var _filtered_buildings: Array[Dictionary] = []
var _country_handles: Array[int] = []
var _selected_country_handle: int = 0
var _suppress_signals: bool = false


func build(host: Control, page: VBoxContainer) -> void:
	_host = host
	var scroll := UIControlParts.scroll_container()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var body := UIControlParts.v_box_container()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", UITokens.SPACE_SM)
	scroll.add_child(body)

	_build_target_section(body)
	body.add_child(UIControlParts.h_separator())
	_build_treasury_section(body)
	body.add_child(UIControlParts.h_separator())
	_build_goods_section(body)
	body.add_child(UIControlParts.h_separator())
	_build_era_section(body)
	body.add_child(UIControlParts.h_separator())
	_build_city_section(body)
	body.add_child(UIControlParts.h_separator())
	_build_building_section(body)


func skip_confirmation_enabled() -> bool:
	return _skip_confirm_check != null and _skip_confirm_check.button_pressed


func show_feedback(message: String, is_error: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = message
	_status_label.add_theme_color_override("font_color",
		UITokens.RISK if is_error else UITokens.GOOD)


func apply_capabilities(capabilities: Dictionary) -> void:
	_catalog = capabilities.get("sandbox_catalog", {})
	_populate_era_options()
	_populate_tier_options()
	_rebuild_good_options(_good_search.text if _good_search != null else "")
	_rebuild_tech_options(_tech_search.text if _tech_search != null else "")
	_rebuild_building_options(_building_search.text if _building_search != null else "")


func refresh(main_node: Node) -> void:
	if main_node == null or not main_node.has_method("get_gm_snapshot"):
		return
	var ctx := {}
	if _selected_country_handle != 0:
		ctx["country_handle"] = _selected_country_handle
	var res: Variant = main_node.call("get_gm_snapshot", "sandbox", ctx)
	if not (res is Dictionary) or not bool((res as Dictionary).get("ok", false)):
		return
	_snapshot = (res as Dictionary).get("data", {})
	_sync_country_dropdown()
	_sync_labels()
	_sync_existing_buildings()


func _build_target_section(parent: VBoxContainer) -> void:
	var header: Control = _host._make_section_header("目标对象与快捷模式")
	parent.add_child(header)

	var country_row := UIControlParts.h_box_container()
	country_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	var country_lbl := UIControlParts.label()
	country_lbl.text = "目标国家"
	country_row.add_child(country_lbl)
	_country_option = UIControlParts.option_button()
	_country_option.name = "GMSandboxCountryOption"
	_country_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_country_option.item_selected.connect(_on_country_selected)
	country_row.add_child(_country_option)
	var pick_cell_country := UIControlParts.button()
	pick_cell_country.text = "取选中格国"
	pick_cell_country.tooltip_text = "切换目标国家为当前选中地块所属国"
	pick_cell_country.pressed.connect(_on_pick_selected_cell_country)
	country_row.add_child(pick_cell_country)
	parent.add_child(country_row)

	_selected_cell_label = UIControlParts.label()
	_selected_cell_label.text = "选中地块：未选中（点击地图选择地块）"
	_selected_cell_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selected_cell_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(_selected_cell_label)

	_skip_confirm_check = UIControlParts.check_box()
	_skip_confirm_check.name = "GMSandboxSkipConfirm"
	_skip_confirm_check.text = "跳过二次确认（勾选后点击立即排入下一日队列）"
	_skip_confirm_check.button_pressed = false
	parent.add_child(_skip_confirm_check)

	var prosper_button := UIControlParts.button()
	prosper_button.name = "GMSandboxProsperAllCountries"
	prosper_button.text = "一键繁荣所有国家"
	prosper_button.tooltip_text = "按目标时代和随机范围提升所有国家，并扩张领土和增加建筑"
	prosper_button.custom_minimum_size.y = 40.0
	prosper_button.pressed.connect(func() -> void:
		_host._run_gm_visual_command("economy.prosper_all_countries", {
			"target_era": int(_prosper_era_spin.value) if _prosper_era_spin != null else 6,
			"era_spread": int(_prosper_spread_spin.value) if _prosper_spread_spin != null else 2,
			"target_population": int(_prosper_population_spin.value) if _prosper_population_spin != null else 3000,
			"population_spread": int(_prosper_population_spread_spin.value) if _prosper_population_spread_spin != null else 1500,
		}))
	var prosper_options := UIControlParts.h_box_container()
	prosper_options.add_theme_constant_override("separation", UITokens.SPACE_XS)
	var era_label := UIControlParts.label()
	era_label.text = "目标时代"
	prosper_options.add_child(era_label)
	_prosper_era_spin = SpinBox.new()
	_prosper_era_spin.name = "GMSandboxProsperTargetEra"
	_prosper_era_spin.min_value = 0
	_prosper_era_spin.max_value = 10
	_prosper_era_spin.step = 1
	_prosper_era_spin.value = 6
	prosper_options.add_child(_prosper_era_spin)
	var spread_label := UIControlParts.label()
	spread_label.text = "随机范围 ±"
	prosper_options.add_child(spread_label)
	_prosper_spread_spin = SpinBox.new()
	_prosper_spread_spin.name = "GMSandboxProsperEraSpread"
	_prosper_spread_spin.min_value = 0
	_prosper_spread_spin.max_value = 10
	_prosper_spread_spin.step = 1
	_prosper_spread_spin.value = 2
	prosper_options.add_child(_prosper_spread_spin)
	parent.add_child(prosper_options)
	var population_options := UIControlParts.h_box_container()
	population_options.add_theme_constant_override("separation", UITokens.SPACE_XS)
	var population_label := UIControlParts.label()
	population_label.text = "基准人口"
	population_options.add_child(population_label)
	_prosper_population_spin = SpinBox.new()
	_prosper_population_spin.name = "GMSandboxProsperTargetPopulation"
	_prosper_population_spin.min_value = 0
	_prosper_population_spin.max_value = 1000000
	_prosper_population_spin.step = 100
	_prosper_population_spin.value = 3000
	population_options.add_child(_prosper_population_spin)
	var population_spread_label := UIControlParts.label()
	population_spread_label.text = "人口随机范围 ±"
	population_options.add_child(population_spread_label)
	_prosper_population_spread_spin = SpinBox.new()
	_prosper_population_spread_spin.name = "GMSandboxProsperPopulationSpread"
	_prosper_population_spread_spin.min_value = 0
	_prosper_population_spread_spin.max_value = 1000000
	_prosper_population_spread_spin.step = 100
	_prosper_population_spread_spin.value = 1500
	population_options.add_child(_prosper_population_spread_spin)
	parent.add_child(population_options)
	var population_hint := UIControlParts.label()
	population_hint.text = "人口随机参数仅作录制预设显示，批量繁荣不会直接改写人口，以保持守恒。"
	population_hint.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	population_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(population_hint)
	parent.add_child(prosper_button)

	_status_label = UIControlParts.label()
	_status_label.name = "GMSandboxStatusLabel"
	_status_label.text = "就绪：所有沙盒修改均走后台权威队列，守恒审计有效。"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(_status_label)


func _build_treasury_section(parent: VBoxContainer) -> void:
	parent.add_child(_host._make_section_header("财政（国库资金）"))
	_cash_info_label = UIControlParts.label()
	_cash_info_label.text = "当前国库：-"
	_cash_info_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(_cash_info_label)

	var preset_row := UIControlParts.h_box_container()
	preset_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	for pair in [["+1万", 10000.0], ["+10万", 100000.0], ["+100万", 1000000.0], ["-10万", -100000.0]]:
		var btn := UIControlParts.button()
		btn.text = String(pair[0])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var delta := float(pair[1])
		btn.pressed.connect(func() -> void: _dispatch_treasury_cash(delta, "delta"))
		preset_row.add_child(btn)
	parent.add_child(preset_row)

	var custom_row := UIControlParts.h_box_container()
	custom_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_cash_spin = _make_spin("GMSandboxCashAmount", 0.0, 1000000000.0, 100000.0, 1000.0)
	custom_row.add_child(_cash_spin)
	var add_btn := UIControlParts.button()
	add_btn.text = "增加"
	add_btn.pressed.connect(func() -> void: _dispatch_treasury_cash(_cash_spin.value, "delta"))
	custom_row.add_child(add_btn)
	var set_btn := UIControlParts.button()
	set_btn.text = "设为"
	set_btn.pressed.connect(func() -> void: _dispatch_treasury_cash(_cash_spin.value, "set"))
	custom_row.add_child(set_btn)
	var zero_btn := UIControlParts.button()
	zero_btn.text = "清零"
	zero_btn.pressed.connect(func() -> void: _dispatch_treasury_cash(0.0, "set"))
	custom_row.add_child(zero_btn)
	parent.add_child(custom_row)


func _build_goods_section(parent: VBoxContainer) -> void:
	parent.add_child(_host._make_section_header("物资（国库 / 所属市场）"))
	var target_row := UIControlParts.h_box_container()
	target_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_good_target_option = UIControlParts.option_button()
	_good_target_option.name = "GMSandboxGoodTarget"
	_good_target_option.add_item("目标：国库物资", 0)
	_good_target_option.add_item("目标：选中格市场", 1)
	_good_target_option.item_selected.connect(func(_idx: int) -> void: _sync_good_stock_label())
	target_row.add_child(_good_target_option)
	_good_search = UIControlParts.line_edit()
	_good_search.name = "GMSandboxGoodSearch"
	_good_search.placeholder_text = "搜索物资中文名 / ID…"
	_good_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_good_search.text_changed.connect(_rebuild_good_options)
	target_row.add_child(_good_search)
	parent.add_child(target_row)

	var select_row := UIControlParts.h_box_container()
	select_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_good_option = UIControlParts.option_button()
	_good_option.name = "GMSandboxGoodOption"
	_good_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_good_option.item_selected.connect(func(_idx: int) -> void: _sync_good_stock_label())
	select_row.add_child(_good_option)
	parent.add_child(select_row)

	_good_stock_label = UIControlParts.label()
	_good_stock_label.text = "当前库存：-"
	_good_stock_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(_good_stock_label)

	var qty_row := UIControlParts.h_box_container()
	qty_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_good_spin = _make_spin("GMSandboxGoodAmount", 0.0, 100000000.0, 1000.0, 100.0)
	qty_row.add_child(_good_spin)
	var add_btn := UIControlParts.button()
	add_btn.text = "增加"
	add_btn.pressed.connect(func() -> void: _dispatch_good(_good_spin.value, "delta"))
	qty_row.add_child(add_btn)
	var sub_btn := UIControlParts.button()
	sub_btn.text = "减少"
	sub_btn.pressed.connect(func() -> void: _dispatch_good(-_good_spin.value, "delta"))
	qty_row.add_child(sub_btn)
	var set_btn := UIControlParts.button()
	set_btn.text = "设为"
	set_btn.pressed.connect(func() -> void: _dispatch_good(_good_spin.value, "set"))
	qty_row.add_child(set_btn)
	parent.add_child(qty_row)

	var fill_era_btn := UIControlParts.button()
	fill_era_btn.name = "GMSandboxFillEraGoods"
	fill_era_btn.text = "一键补齐当前时代晋升收购缺口（进国库）"
	fill_era_btn.pressed.connect(_on_fill_era_procurement)
	parent.add_child(fill_era_btn)


func _build_era_section(parent: VBoxContainer) -> void:
	parent.add_child(_host._make_section_header("时代与科技"))
	_era_info_label = UIControlParts.label()
	_era_info_label.text = "当前时代：-"
	_era_info_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(_era_info_label)

	var era_row := UIControlParts.h_box_container()
	era_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_era_option = UIControlParts.option_button()
	_era_option.name = "GMSandboxEraOption"
	_era_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	era_row.add_child(_era_option)
	var era_btn := UIControlParts.button()
	era_btn.name = "GMSandboxApplyEra"
	era_btn.text = "切换时代"
	era_btn.pressed.connect(_on_apply_era)
	era_row.add_child(era_btn)
	parent.add_child(era_row)

	_era_include_current_check = UIControlParts.check_box()
	_era_include_current_check.text = "连带解锁目标时代本身的全部常规科技（默认只解锁前置时代）"
	_era_include_current_check.button_pressed = false
	parent.add_child(_era_include_current_check)

	var tech_row := UIControlParts.h_box_container()
	tech_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_tech_search = UIControlParts.line_edit()
	_tech_search.name = "GMSandboxTechSearch"
	_tech_search.placeholder_text = "搜索单项科技…"
	_tech_search.custom_minimum_size = Vector2(120.0, 0.0)
	_tech_search.text_changed.connect(_rebuild_tech_options)
	tech_row.add_child(_tech_search)
	_tech_option = UIControlParts.option_button()
	_tech_option.name = "GMSandboxTechOption"
	_tech_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_row.add_child(_tech_option)
	parent.add_child(tech_row)

	var tech_act_row := UIControlParts.h_box_container()
	tech_act_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	var grant_btn := UIControlParts.button()
	grant_btn.text = "授予选中科技"
	grant_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grant_btn.pressed.connect(_on_grant_selected_tech)
	tech_act_row.add_child(grant_btn)
	var reveal_btn := UIControlParts.button()
	reveal_btn.text = "揭示全部未来科技"
	reveal_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reveal_btn.pressed.connect(_on_reveal_all_techs)
	tech_act_row.add_child(reveal_btn)
	parent.add_child(tech_act_row)


func _build_city_section(parent: VBoxContainer) -> void:
	parent.add_child(_host._make_section_header("城市规模与人口（当前选中地块）"))
	_city_info_label = UIControlParts.label()
	_city_info_label.text = "选中地块规模：-"
	_city_info_label.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(_city_info_label)

	var tier_row := UIControlParts.h_box_container()
	tier_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_tier_option = UIControlParts.option_button()
	_tier_option.name = "GMSandboxTierOption"
	_tier_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tier_row.add_child(_tier_option)
	var set_tier_btn := UIControlParts.button()
	set_tier_btn.name = "GMSandboxApplyTier"
	set_tier_btn.text = "设规模"
	set_tier_btn.pressed.connect(_on_apply_tier)
	tier_row.add_child(set_tier_btn)
	var up_btn := UIControlParts.button()
	up_btn.text = "+1档"
	up_btn.pressed.connect(func() -> void: _step_tier(1))
	tier_row.add_child(up_btn)
	var down_btn := UIControlParts.button()
	down_btn.text = "-1档"
	down_btn.pressed.connect(func() -> void: _step_tier(-1))
	tier_row.add_child(down_btn)
	parent.add_child(tier_row)

	var pop_row := UIControlParts.h_box_container()
	pop_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_pop_spin = _make_spin("GMSandboxPopAmount", 0.0, 50000000.0, 1000.0, 100.0)
	pop_row.add_child(_pop_spin)
	var add_pop := UIControlParts.button()
	add_pop.text = "增人口"
	add_pop.pressed.connect(func() -> void: _dispatch_population(int(_pop_spin.value), "delta"))
	pop_row.add_child(add_pop)
	var sub_pop := UIControlParts.button()
	sub_pop.text = "减人口"
	sub_pop.pressed.connect(func() -> void: _dispatch_population(-int(_pop_spin.value), "delta"))
	pop_row.add_child(sub_pop)
	var set_pop := UIControlParts.button()
	set_pop.text = "设人口"
	set_pop.pressed.connect(func() -> void: _dispatch_population(int(_pop_spin.value), "set"))
	pop_row.add_child(set_pop)
	parent.add_child(pop_row)


func _build_building_section(parent: VBoxContainer) -> void:
	parent.add_child(_host._make_section_header("当地建筑（当前选中地块，免费即时建造/拆除）"))
	var search_row := UIControlParts.h_box_container()
	search_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_building_search = UIControlParts.line_edit()
	_building_search.name = "GMSandboxBuildingSearch"
	_building_search.placeholder_text = "搜索建筑中文名 / ID…"
	_building_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_building_search.text_changed.connect(_rebuild_building_options)
	search_row.add_child(_building_search)
	parent.add_child(search_row)

	_building_option = UIControlParts.option_button()
	_building_option.name = "GMSandboxBuildingOption"
	_building_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(_building_option)

	var act_row := UIControlParts.h_box_container()
	act_row.add_theme_constant_override("separation", UITokens.SPACE_XS)
	_building_spin = _make_spin("GMSandboxBuildingCount", 0.0, 100000.0, 1.0, 1.0)
	act_row.add_child(_building_spin)
	var add_b := UIControlParts.button()
	add_b.name = "GMSandboxBuildAdd"
	add_b.text = "免费增建"
	add_b.pressed.connect(func() -> void: _dispatch_building(int(_building_spin.value), "delta"))
	act_row.add_child(add_b)
	var del_b := UIControlParts.button()
	del_b.name = "GMSandboxBuildRemove"
	del_b.text = "强制拆除"
	del_b.pressed.connect(func() -> void: _dispatch_building(-int(_building_spin.value), "delta"))
	act_row.add_child(del_b)
	var set_b := UIControlParts.button()
	set_b.text = "设为数量"
	set_b.pressed.connect(func() -> void: _dispatch_building(int(_building_spin.value), "set"))
	act_row.add_child(set_b)
	parent.add_child(act_row)

	var existing_lbl := UIControlParts.label()
	existing_lbl.text = "当地现有建筑（点击可快速选中）："
	existing_lbl.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
	parent.add_child(existing_lbl)
	_existing_buildings_box = UIControlParts.h_flow_container()
	_existing_buildings_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(_existing_buildings_box)


func _make_spin(node_name: String, min_v: float, max_v: float, def_v: float, step_v: float) -> SpinBox:
	var spin := UIControlParts.spin_box()
	spin.name = node_name
	spin.min_value = min_v
	spin.max_value = max_v
	spin.value = def_v
	spin.step = step_v
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spin


func _populate_era_options() -> void:
	if _era_option == null:
		return
	var prev_id := _era_option.get_selected_id() if _era_option.selected >= 0 else 1
	_era_option.clear()
	for raw in _catalog.get("eras", []):
		var row: Dictionary = raw
		var idx := int(row.get("index", 0))
		_era_option.add_item("%d · %s" % [idx, String(row.get("name", ""))], idx)
	if _era_option.item_count > 0:
		var found := _era_option.get_item_index(prev_id)
		_era_option.select(found if found >= 0 else mini(1, _era_option.item_count - 1))


func _populate_tier_options() -> void:
	if _tier_option == null:
		return
	var prev_id := _tier_option.get_selected_id() if _tier_option.selected >= 0 else 3
	_tier_option.clear()
	for raw in _catalog.get("settlement_tiers", []):
		var row: Dictionary = raw
		var tier := int(row.get("tier", 0))
		var threshold := int(row.get("threshold", 0))
		_tier_option.add_item("%d · %s（%s人）" % [
			tier, String(row.get("name", "")),
			UITokens.format_compact_number_cn(float(threshold), 1)], tier)
	if _tier_option.item_count > 0:
		var found := _tier_option.get_item_index(prev_id)
		_tier_option.select(found if found >= 0 else mini(3, _tier_option.item_count - 1))


func _rebuild_good_options(query: String) -> void:
	if _good_option == null:
		return
	var prev_id := _current_good_id()
	_good_option.clear()
	_filtered_goods.clear()
	var needle := query.strip_edges().to_lower()
	for raw in _catalog.get("goods", []):
		var row: Dictionary = raw
		var gid := String(row.get("id", ""))
		var gname := String(row.get("name", gid))
		if needle.is_empty() or gid.to_lower().contains(needle) or gname.to_lower().contains(needle):
			_filtered_goods.append(row)
			_good_option.add_item("%s (%s)" % [gname, gid])
			if gid == prev_id:
				_good_option.select(_good_option.item_count - 1)
	if _good_option.selected < 0 and _good_option.item_count > 0:
		_good_option.select(0)
	_sync_good_stock_label()


func _rebuild_tech_options(query: String) -> void:
	if _tech_option == null:
		return
	var prev_id := _current_tech_id()
	_tech_option.clear()
	_filtered_techs.clear()
	var needle := query.strip_edges().to_lower()
	for raw in _catalog.get("technologies", []):
		var row: Dictionary = raw
		var tid := String(row.get("id", ""))
		var tname := String(row.get("name", tid))
		if needle.is_empty() or tid.to_lower().contains(needle) or tname.to_lower().contains(needle):
			_filtered_techs.append(row)
			var e_idx := int(row.get("era_index", -1))
			var prefix := "E%d · " % e_idx if e_idx >= 0 else ""
			_tech_option.add_item("%s%s (%s)" % [prefix, tname, tid])
			if tid == prev_id:
				_tech_option.select(_tech_option.item_count - 1)
	if _tech_option.selected < 0 and _tech_option.item_count > 0:
		_tech_option.select(0)


func _rebuild_building_options(query: String) -> void:
	if _building_option == null:
		return
	var prev_id := _current_building_id()
	_building_option.clear()
	_filtered_buildings.clear()
	var needle := query.strip_edges().to_lower()
	for raw in _catalog.get("buildings", []):
		var row: Dictionary = raw
		var bid := String(row.get("id", ""))
		var bname := String(row.get("name", bid))
		if needle.is_empty() or bid.to_lower().contains(needle) or bname.to_lower().contains(needle):
			_filtered_buildings.append(row)
			_building_option.add_item("%s (%s)" % [bname, bid])
			if bid == prev_id:
				_building_option.select(_building_option.item_count - 1)
	if _building_option.selected < 0 and _building_option.item_count > 0:
		_building_option.select(0)


func _sync_country_dropdown() -> void:
	if _country_option == null:
		return
	_suppress_signals = true
	var countries: Array = _snapshot.get("countries", [])
	var desired := _selected_country_handle
	if desired == 0:
		desired = int(_snapshot.get("target_country_handle", 0))
	_country_option.clear()
	_country_handles.clear()
	var selected_idx := -1
	for raw in countries:
		var row: Dictionary = raw
		var handle := int(row.get("handle", 0))
		var tag := "[玩家] " if bool(row.get("is_player", false)) else ""
		var label := "%s%s · %s" % [tag, String(row.get("name", "?")), String(row.get("era_name", ""))]
		_country_handles.append(handle)
		_country_option.add_item(label)
		if handle == desired:
			selected_idx = _country_handles.size() - 1
	if selected_idx < 0 and not _country_handles.is_empty():
		selected_idx = 0
		_selected_country_handle = _country_handles[0]
	if selected_idx >= 0:
		_country_option.select(selected_idx)
		_selected_country_handle = _country_handles[selected_idx]
	_suppress_signals = false


func _sync_labels() -> void:
	var target: Dictionary = _snapshot.get("target_country", {})
	if not target.is_empty():
		_cash_info_label.text = "当前国库：%s（%s）" % [
			GMPanelViewModel._money(int(target.get("cash", 0))), String(target.get("name", ""))]
		_era_info_label.text = "当前时代：第 %d 时代 · %s（已解锁 %d 项科技）" % [
			int(target.get("era_index", 0)), String(target.get("era_name", "")),
			int(target.get("technology_count", 0))]
	else:
		_cash_info_label.text = "当前国库：未解析目标国家"
		_era_info_label.text = "当前时代：未解析目标国家"

	var cell: Dictionary = _snapshot.get("selected_cell", {})
	if cell.is_empty():
		_selected_cell_label.text = "选中地块：未选中（点击地图选择地块）"
		_city_info_label.text = "选中地块规模：未选中地块"
	else:
		var sname := String(cell.get("settlement_name", ""))
		var title := sname if not sname.is_empty() else "地块 #%d" % int(cell.get("index", -1))
		_selected_cell_label.text = "选中地块 #%d（%s） · %s · %s人 · 归属：%s" % [
			int(cell.get("index", -1)), title, String(cell.get("tier_name", "无人区")),
			UITokens.format_compact_number_cn(float(cell.get("population", 0)), 1),
			String(cell.get("country_name", "无主之地"))]
		_city_info_label.text = "当前规模：%d 档 · %s（人口 %d）" % [
			int(cell.get("tier", 0)), String(cell.get("tier_name", "无人区")),
			int(cell.get("population", 0))]
	_sync_good_stock_label()


func _sync_good_stock_label() -> void:
	if _good_stock_label == null:
		return
	var gid := _current_good_id()
	if gid.is_empty():
		_good_stock_label.text = "当前库存：-"
		return
	var is_market := _good_target_option != null and _good_target_option.get_selected_id() == 1
	if is_market:
		var cell: Dictionary = _snapshot.get("selected_cell", {})
		if cell.is_empty():
			_good_stock_label.text = "当前所属市场库存：未选中地块"
			return
		var stock_map: Dictionary = cell.get("market_stock", {})
		_good_stock_label.text = "当前所属市场库存：%s" % GMPanelViewModel._goods(int(stock_map.get(gid, 0)))
	else:
		var tr_map: Dictionary = _snapshot.get("target_treasury_goods", {})
		_good_stock_label.text = "当前目标国库库存：%s" % GMPanelViewModel._goods(int(tr_map.get(gid, 0)))


func _sync_existing_buildings() -> void:
	if _existing_buildings_box == null:
		return
	for child in _existing_buildings_box.get_children():
		_existing_buildings_box.remove_child(child)
		child.queue_free()
	var cell: Dictionary = _snapshot.get("selected_cell", {})
	var rows: Array = cell.get("buildings", [])
	if rows.is_empty():
		var empty_lbl := UIControlParts.label()
		empty_lbl.text = "（无建筑或未选中地块）"
		empty_lbl.add_theme_color_override("font_color", UITokens.TEXT_MUTED)
		_existing_buildings_box.add_child(empty_lbl)
		return
	for raw in rows:
		var row: Dictionary = raw
		var bid := String(row.get("id", ""))
		var btn := UIControlParts.button()
		btn.text = "%s ×%d" % [String(row.get("name", bid)), int(row.get("count", 0))]
		btn.pressed.connect(func() -> void: _select_building_by_id(bid))
		_existing_buildings_box.add_child(btn)


func _select_building_by_id(building_id: String) -> void:
	if _building_search != null and not _building_search.text.is_empty():
		_building_search.text = ""
		_rebuild_building_options("")
	for i in range(_filtered_buildings.size()):
		if String(_filtered_buildings[i].get("id", "")) == building_id:
			_building_option.select(i)
			return


func _on_country_selected(index: int) -> void:
	if _suppress_signals or index < 0 or index >= _country_handles.size():
		return
	_selected_country_handle = _country_handles[index]
	if _host != null and _host._main != null:
		refresh(_host._main)


func _on_pick_selected_cell_country() -> void:
	var cell: Dictionary = _snapshot.get("selected_cell", {})
	var handle := int(cell.get("country_handle", 0))
	if handle == 0:
		show_feedback("当前选中地块为无主之地或未选中地块。", true)
		return
	_selected_country_handle = handle
	if _host != null and _host._main != null:
		refresh(_host._main)


func _current_good_id() -> String:
	if _good_option == null or _good_option.selected < 0 or _good_option.selected >= _filtered_goods.size():
		return ""
	return String(_filtered_goods[_good_option.selected].get("id", ""))


func _current_tech_id() -> String:
	if _tech_option == null or _tech_option.selected < 0 or _tech_option.selected >= _filtered_techs.size():
		return ""
	return String(_filtered_techs[_tech_option.selected].get("id", ""))


func _current_building_id() -> String:
	if _building_option == null or _building_option.selected < 0 \
			or _building_option.selected >= _filtered_buildings.size():
		return ""
	return String(_filtered_buildings[_building_option.selected].get("id", ""))


func _current_selected_cell_index() -> int:
	var cell: Dictionary = _snapshot.get("selected_cell", {})
	return int(cell.get("index", -1))


func _dispatch_treasury_cash(amount: float, mode: String) -> void:
	var args := {"amount": amount, "mode": mode}
	if _selected_country_handle != 0:
		args["country_handle"] = _selected_country_handle
	_host._run_gm_visual_command("economy.treasury_cash", args)


func _dispatch_good(quantity: float, mode: String) -> void:
	var gid := _current_good_id()
	if gid.is_empty():
		show_feedback("请先选择一种物资。", true)
		return
	var is_market := _good_target_option != null and _good_target_option.get_selected_id() == 1
	if is_market:
		var cell_idx := _current_selected_cell_index()
		if cell_idx < 0:
			show_feedback("修改所属市场库存需要先选中地块。", true)
			return
		_host._run_gm_visual_command("economy.market_stock", {
			"cell": cell_idx, "good_id": gid, "quantity": quantity, "mode": mode})
	else:
		var args := {"good_id": gid, "quantity": quantity, "mode": mode}
		if _selected_country_handle != 0:
			args["country_handle"] = _selected_country_handle
		_host._run_gm_visual_command("economy.treasury_good", args)


func _on_fill_era_procurement() -> void:
	var args := {}
	if _selected_country_handle != 0:
		args["country_handle"] = _selected_country_handle
	_host._run_gm_visual_command("economy.fill_era_procurement", args)


func _on_apply_era() -> void:
	if _era_option == null or _era_option.selected < 0:
		return
	var args := {
		"era": _era_option.get_selected_id(),
		"include_current_era": "true" if (_era_include_current_check != null and _era_include_current_check.button_pressed) else "false",
	}
	if _selected_country_handle != 0:
		args["country_handle"] = _selected_country_handle
	_host._run_gm_visual_command("country.set_era", args)


func _on_grant_selected_tech() -> void:
	var tid := _current_tech_id()
	if tid.is_empty():
		show_feedback("请先选择一项科技。", true)
		return
	var args := {"technology_id": tid}
	if _selected_country_handle != 0:
		args["country_handle"] = _selected_country_handle
	_host._run_gm_visual_command("country.grant_technology", args)


func _on_reveal_all_techs() -> void:
	var args := {}
	if _selected_country_handle != 0:
		args["country_handle"] = _selected_country_handle
	_host._run_gm_visual_command("country.reveal_all_technologies", args)


func _on_apply_tier() -> void:
	var cell_idx := _current_selected_cell_index()
	if cell_idx < 0 or _tier_option == null or _tier_option.selected < 0:
		show_feedback("设置城市规模需要先选中地块。", true)
		return
	_host._run_gm_visual_command("economy.set_settlement_tier", {
		"cell": cell_idx, "tier": _tier_option.get_selected_id()})


func _step_tier(delta: int) -> void:
	var cell: Dictionary = _snapshot.get("selected_cell", {})
	if cell.is_empty():
		show_feedback("请先选中地块。", true)
		return
	var max_tier := maxi(0, (_catalog.get("settlement_tiers", []) as Array).size() - 1)
	if max_tier <= 0:
		max_tier = 7
	var next_tier := clampi(int(cell.get("tier", 0)) + delta, 0, max_tier)
	_host._run_gm_visual_command("economy.set_settlement_tier", {
		"cell": int(cell.get("index", -1)), "tier": next_tier})


func _dispatch_population(amount: int, mode: String) -> void:
	var cell_idx := _current_selected_cell_index()
	if cell_idx < 0:
		show_feedback("修改人口需要先选中地块。", true)
		return
	_host._run_gm_visual_command("economy.set_cell_population", {
		"cell": cell_idx, "amount": amount, "mode": mode})


func _dispatch_building(count: int, mode: String) -> void:
	var cell_idx := _current_selected_cell_index()
	var bid := _current_building_id()
	if cell_idx < 0 or bid.is_empty():
		show_feedback("修改当地建筑需要先选中地块和建筑类型。", true)
		return
	_host._run_gm_visual_command("economy.adjust_building", {
		"cell": cell_idx, "building_id": bid, "count": count, "mode": mode})
