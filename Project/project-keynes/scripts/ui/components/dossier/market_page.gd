extends DossierPage

## 市场：按类别排列的供需热力网格 + 选中物资的供需、库存、价格、外贸与就地税补调控，
## 下方接全国进出口（贸易差额 / 伙伴 / 物资账簿）——市场按范围取数，贸易恒为全国口径。
## 价格走势只在本页打开期间按结算日采样，保存在页面本地，不进存档。

signal target_cells_requested(cells: PackedInt32Array)
signal good_chain_requested(good_id: String, context: Dictionary)

const InlinePolicy = preload("res://scripts/ui/components/dossier/dossier_inline_policy.gd")
const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const PRICE_CAPACITY := 120

var _selected := ""
var _mobile_subtab := "supply"
var _has_market_cells := true
var _price_history: Dictionary = {}
var _history_scope := -3
var _history_day := -1
var _player_controller = null
var _last_vm: EconomyDossierViewModel = null
var _selected_cell: Dictionary = {}
var _tax_kind := "consumption"
var _current_tax_bp := 0
var _pending_tax: Dictionary = {}
var _top_producer_type_id := -1

@onready var _mobile_tabs: HBoxContainer = %MobileSectionTabs
@onready var _tab_supply: Button = %TabSupply
@onready var _tab_trade: Button = %TabTrade
@onready var _header: Control = %Header
@onready var _body: GridContainer = %Body
@onready var _count_label: Label = %CountLabel
@onready var _grid: DossierHeatGrid = %HeatGrid
@onready var _empty: Label = %EmptyLabel
@onready var _detail_title: Label = %DetailTitle
@onready var _btn_good_chain: Button = get_node_or_null("%BtnGoodChain") as Button
@onready var _detail_meta: Label = %DetailMeta
@onready var _supply_bar: DossierDivergingBar = %SupplyBar
@onready var _stats: DossierBarList = %StatsList
@onready var _trade_bar: DossierDivergingBar = %TradeBar
@onready var _price_card: DossierKpiCard = %PriceCard
@onready var _policy_rule: Control = get_node_or_null("%PolicyRule") as Control
@onready var _policy_box: Control = get_node_or_null("%PolicyBox") as Control
@onready var _good_tax_label: Label = get_node_or_null("%GoodTaxLabel") as Label
@onready var _btn_kind_consumption: Button = get_node_or_null("%BtnKindConsumption") as Button
@onready var _btn_kind_import: Button = get_node_or_null("%BtnKindImport") as Button
@onready var _stepper_row: Control = get_node_or_null("%StepperRow") as Control
@onready var _btn_tax_sub5: Button = get_node_or_null("%BtnGoodTaxSub5") as Button
@onready var _btn_tax_zero: Button = get_node_or_null("%BtnGoodTaxZero") as Button
@onready var _btn_tax_plus5: Button = get_node_or_null("%BtnGoodTaxPlus5") as Button
@onready var _btn_tax_inherit: Button = get_node_or_null("%BtnGoodTaxInherit") as Button
@onready var _btn_jump_producer: Button = get_node_or_null("%BtnJumpProducer") as Button
@onready var _btn_map_hotspots: Button = get_node_or_null("%BtnMapHotspots") as Button
@onready var _good_feedback: Label = get_node_or_null("%GoodFeedback") as Label
@onready var _trade: DossierPage = %TradeSection
@onready var _trade_kicker: Label = %TradeSectionKicker


func _ready() -> void:
	_grid.cell_selected.connect(_on_cell_selected)
	_stats.label_width = 72.0
	_stats.value_width = 76.0
	_price_card.show_divider = false
	if _tab_supply != null:
		_tab_supply.pressed.connect(_set_mobile_subtab.bind("supply"))
	if _tab_trade != null:
		_tab_trade.pressed.connect(_set_mobile_subtab.bind("trade"))
	if _btn_kind_consumption != null:
		_btn_kind_consumption.pressed.connect(_set_tax_kind.bind("consumption"))
	if _btn_kind_import != null:
		_btn_kind_import.pressed.connect(_set_tax_kind.bind("import"))
	if _btn_tax_sub5 != null:
		_btn_tax_sub5.pressed.connect(func() -> void: _step_good_tax(-500))
	if _btn_tax_zero != null:
		_btn_tax_zero.pressed.connect(func() -> void: _set_good_tax(0, false))
	if _btn_tax_plus5 != null:
		_btn_tax_plus5.pressed.connect(func() -> void: _step_good_tax(500))
	if _btn_tax_inherit != null:
		_btn_tax_inherit.pressed.connect(func() -> void: _set_good_tax(0, true))
	if _btn_jump_producer != null:
		_btn_jump_producer.pressed.connect(_on_jump_producer_pressed)
	if _btn_map_hotspots != null:
		_btn_map_hotspots.pressed.connect(_on_map_hotspots_pressed)
	if _btn_good_chain != null:
		IconButton.apply(_btn_good_chain, &"system.unknown", IconButton.SMALL, "查看物资产出与产业链")
		_btn_good_chain.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_btn_good_chain.pressed.connect(_on_good_chain_pressed)
		UIAnimation.bind_tactile_button(_btn_good_chain)
	for btn in [_btn_kind_consumption, _btn_kind_import, _btn_tax_sub5, _btn_tax_zero,
			_btn_tax_plus5, _btn_tax_inherit, _btn_jump_producer, _btn_map_hotspots]:
		if btn != null:
			UIAnimation.bind_tactile_button(btn)
	_sync_mobile_subtabs()


func set_player_controller(controller) -> void:
	_player_controller = controller


func _set_mobile_subtab(subtab: String) -> void:
	if _mobile_subtab == subtab:
		return
	_mobile_subtab = subtab
	_sync_mobile_subtabs()


func _sync_mobile_subtabs() -> void:
	var split_tabs := TouchUI.is_phone_landscape()
	if _mobile_tabs != null:
		_mobile_tabs.visible = split_tabs
	if not split_tabs:
		if _header != null:
			_header.visible = true
		_body.visible = _has_market_cells
		_trade_kicker.visible = true
		_trade.visible = true
		return
	var show_supply := _mobile_subtab != "trade"
	if _tab_supply != null:
		_tab_supply.theme_type_variation = &"PKPrimaryButton" if show_supply else &"PKIconButton"
	if _tab_trade != null:
		_tab_trade.theme_type_variation = &"PKPrimaryButton" if not show_supply else &"PKIconButton"
	if _header != null:
		_header.visible = show_supply
	_body.visible = show_supply and _has_market_cells
	_empty.visible = show_supply and not _has_market_cells
	_trade_kicker.visible = not show_supply
	_trade.visible = not show_supply


func focus_item(item) -> void:
	_mobile_subtab = "supply"
	_sync_mobile_subtabs()
	_selected = String(item)


## 共用的页内锚点：卡点跳转落到「全国进出口」一段时，外壳拿这个偏移去滚动视口。
func section_offset(section: String) -> float:
	if section == "trade":
		if TouchUI.is_phone_landscape():
			_set_mobile_subtab("trade")
			return 0.0
		if _trade_kicker != null:
			return _trade_kicker.position.y
	return 0.0


func refresh(vm: EconomyDossierViewModel, filter = null) -> void:
	_last_vm = vm
	_refresh_market(vm, filter)
	# 贸易不响应范围与类别筛选，这里只是顺带把它的账簿刷新一次。
	if _trade != null:
		_trade.refresh(vm, filter)


func _refresh_market(vm: EconomyDossierViewModel, filter = null) -> void:
	var model := vm.market_model(String(filter) if filter != null else "")
	if not bool(model.get("ok", false)):
		_show_empty(_empty, _grid, String(model.get("reason", "")))
		return
	var cells: Array = model.cells
	_has_market_cells = not cells.is_empty()
	_show_empty(_empty, _grid, "")
	_sample_prices(vm, cells)
	var selected: Dictionary = {}
	for cell in cells:
		cell["status"] = _status_text(cell)
		# price 已是当前范围（全国 / 行政区共同市场 / 单城）内按需求加权的均价。
		cell["price_text"] = money(float(cell.price))
		cell["tooltip"] = "%s\n需求 %s · 供给 %s\n均价 %s · 价格指数 %.2f" % [cell.name,
			count(float(cell.demand)), count(float(cell.supply)),
			String(cell.price_text), float(cell.price_index)]
		if String(cell.id) == _selected:
			selected = cell
	if selected.is_empty() and not cells.is_empty():
		selected = cells[0]
		for cell in cells:
			if _attention(cell) > _attention(selected):
				selected = cell
		_selected = String(selected.id)
	_count_label.text = "%d 种物资" % cells.size()
	_grid.selected_id = _selected
	_grid.set_cells(model.groups, cells)
	_refresh_detail(selected)
	_sync_mobile_subtabs()


## 默认选中最值得关注的物资：短缺优先，其次是积压。
static func _attention(cell: Dictionary) -> float:
	var heat := float(cell.heat)
	return heat if heat > 0.0 else -heat * 0.5


static func _status_text(cell: Dictionary) -> String:
	var shortage := float(cell.shortage)
	if shortage >= 0.02:
		return "缺 " + percent(shortage)
	var days := float(cell.days_of_stock)
	if float(cell.demand) <= 0.0 and float(cell.supply) <= 0.0:
		return "无交易"
	if days >= 999.0:
		return "库存充裕"
	return "库存 %d 日" % int(days)


func _sample_prices(vm: EconomyDossierViewModel, cells: Array) -> void:
	if _history_scope != vm.scope_cell:
		_history_scope = vm.scope_cell
		_price_history.clear()
		_history_day = -1
	var history := vm.history()
	var day := history.latest_day() if history != null else -1
	if day >= 0 and day == _history_day:
		return
	_history_day = day
	for cell in cells:
		var id := String(cell.id)
		var series: PackedFloat32Array = _price_history.get(id, PackedFloat32Array())
		series.append(float(cell.price_index))
		if series.size() > PRICE_CAPACITY:
			series = series.slice(series.size() - PRICE_CAPACITY)
		_price_history[id] = series


func _refresh_detail(cell: Dictionary) -> void:
	if cell.is_empty():
		_selected_cell = {}
		_detail_title.text = "未选择物资"
		_detail_meta.text = ""
		if _btn_good_chain != null:
			_btn_good_chain.visible = false
		if _policy_rule != null:
			_policy_rule.visible = false
		if _policy_box != null:
			_policy_box.visible = false
		return
	if String(cell.get("id", "")) != String(_selected_cell.get("id", "")) and _good_feedback != null:
		_good_feedback.visible = false
	_selected_cell = cell
	_detail_title.text = String(cell.name)
	if _btn_good_chain != null:
		_btn_good_chain.visible = not String(cell.get("id", "")).is_empty()
	var group_name := EconomyDossierViewModel.good_group_name(String(cell.group))
	_detail_meta.text = "%s · %d 个市场，其中 %d 个短缺" % [group_name, int(cell.market_cells),
		int(cell.shortage_cells)]
	_supply_bar.set_values("需求", float(cell.demand), count(float(cell.demand)),
		"供给", float(cell.supply), count(float(cell.supply)))
	var days := float(cell.days_of_stock)
	var price_index := float(cell.price_index)
	_stats.set_rows([
		{"id": "shortage", "label": "短缺率", "value": float(cell.shortage),
			"text": percent(float(cell.shortage)), "color": UITokens.DOSSIER_OXBLOOD},
		{"id": "stock", "label": "库存可用", "value": clampf(days / 120.0, 0.0, 1.0),
			"text": "充裕" if days >= 999.0 else "%d 日" % int(days),
			"color": UITokens.DOSSIER_VERDIGRIS},
		{"id": "price", "label": "价格指数", "value": clampf(price_index / 2.0, 0.0, 1.0),
			"marker": 0.5, "text": "%.2f 倍" % price_index,
			"color": UITokens.DOSSIER_OXBLOOD if price_index > 1.05
				else (UITokens.DOSSIER_VERDIGRIS if price_index < 0.95 else UITokens.DOSSIER_BRASS)},
	])
	_trade_bar.set_values("进口", float(cell["import"]), count(float(cell["import"])),
		"出口", float(cell["export"]), count(float(cell["export"])))
	var series: PackedFloat32Array = _price_history.get(String(cell.id), PackedFloat32Array())
	var delta := NAN
	if series.size() >= 2:
		delta = series[series.size() - 1] - series[maxi(0, series.size() - 8)]
	_price_card.set_metric({"id": "price_index", "title": "价格走势", "value": price_index,
		"kind": "index", "positive_good": false, "spark": series, "delta": delta,
		"caption": "单价 %s · 本次打开期间" % money(float(cell.price)),
		"icon": &"metric.goods"})
	_refresh_inline_policy(cell)


func _refresh_inline_policy(cell: Dictionary) -> void:
	if _policy_box == null:
		return
	var good_id := String(cell.get("id", ""))
	_policy_box.visible = true
	if _policy_rule != null:
		_policy_rule.visible = true
	if _btn_kind_consumption != null:
		_btn_kind_consumption.theme_type_variation = &"PKPrimaryButton" if _tax_kind == "consumption" else &"PKIconButton"
	if _btn_kind_import != null:
		_btn_kind_import.theme_type_variation = &"PKPrimaryButton" if _tax_kind == "import" else &"PKIconButton"
	var kind_title := "进口税" if _tax_kind == "import" else "交易税"
	var tax_info := InlinePolicy.resolve_item_tax(_last_vm, _tax_kind, good_id, _pending_tax)
	var tax_ok := bool(tax_info.get("available", false)) and _player_controller != null
	if tax_ok:
		_current_tax_bp = int(tax_info.get("rate_bp", 0))
		var pending_suffix := " · 待次日生效" if bool(tax_info.get("pending", false)) else ""
		_good_tax_label.text = "%s（%s）：%s%s" % [
			kind_title,
			String(tax_info.get("scope_label", "全国")),
			InlinePolicy.format_rate_bp(_current_tax_bp),
			pending_suffix,
		]
		if _btn_tax_inherit != null:
			_btn_tax_inherit.visible = bool(tax_info.get("has_override", false))
	else:
		_good_tax_label.text = "%s：只读" % kind_title
		if _btn_tax_inherit != null:
			_btn_tax_inherit.visible = false
	if _stepper_row != null:
		_stepper_row.visible = tax_ok
	var producers := InlinePolicy.find_good_producers(_last_vm, good_id)
	if producers.is_empty():
		_top_producer_type_id = -1
		if _btn_jump_producer != null:
			_btn_jump_producer.visible = false
	else:
		_top_producer_type_id = int(producers[0].get("type_id", -1))
		if _btn_jump_producer != null:
			_btn_jump_producer.visible = _top_producer_type_id >= 0
			_btn_jump_producer.text = "产自：%s" % String(producers[0].get("name", ""))
	if _btn_map_hotspots != null:
		var is_short := float(cell.get("shortage", 0.0)) >= 0.02
		_btn_map_hotspots.text = "地图短缺地" if is_short else "地图产地"
		_btn_map_hotspots.disabled = int(cell.get("market_cells", 0)) <= 0


func _set_tax_kind(kind: String) -> void:
	if _tax_kind == kind:
		return
	_tax_kind = kind
	if not _selected_cell.is_empty():
		_refresh_inline_policy(_selected_cell)


func _step_good_tax(delta_bp: int) -> void:
	_set_good_tax(clampi(_current_tax_bp + delta_bp, InlinePolicy.TAX_MIN_BP, InlinePolicy.TAX_MAX_BP), false)


func _set_good_tax(target_bp: int, clear_override: bool) -> void:
	var good_id := String(_selected_cell.get("id", ""))
	if good_id.is_empty() or _last_vm == null or _player_controller == null:
		return
	var kind_title := "进口税" if _tax_kind == "import" else "交易税"
	var res := InlinePolicy.submit_item_tax(_player_controller, _last_vm, _tax_kind,
		good_id, target_bp, clear_override, _pending_tax)
	if bool(res.get("ok", false)):
		_show_feedback("已提交%s%s调整，次日生效。" % [String(_selected_cell.get("name", "")), kind_title], false)
		_refresh_inline_policy(_selected_cell)
	else:
		_show_feedback("无法调整%s：%s" % [kind_title, String(res.get("reason", "条件不满足"))], true)


func _on_jump_producer_pressed() -> void:
	if _top_producer_type_id < 0:
		return
	navigate_requested.emit("industry", {"focus": _top_producer_type_id})


func _on_good_chain_pressed() -> void:
	var good_id := String(_selected_cell.get("id", "")).strip_edges()
	if good_id.is_empty():
		return
	var shortage := float(_selected_cell.get("shortage", 0.0))
	var days := float(_selected_cell.get("days_of_stock", 0.0))
	var status_text := _status_text(_selected_cell)
	var status_tone := "warning" if shortage >= 0.02 else ("good" if days >= 15.0 else "neutral")
	good_chain_requested.emit(good_id, {
		"status_text": status_text,
		"status_tone": status_tone,
	})


func _on_map_hotspots_pressed() -> void:
	if _last_vm == null or _selected_cell.is_empty():
		return
	var is_short := float(_selected_cell.get("shortage", 0.0)) >= 0.02
	var cells := InlinePolicy.find_good_hotspot_cells(_last_vm, String(_selected_cell.get("id", "")), is_short)
	if cells.is_empty():
		_show_feedback("当前范围内未找到相关交易地块。", true)
		return
	target_cells_requested.emit(cells)
	_show_feedback("已在左侧地图高亮 %d 处%s地块。" % [
		cells.size(), "短缺" if is_short else "供应"], false)


func _show_feedback(msg: String, is_warn: bool) -> void:
	if _good_feedback == null:
		return
	_good_feedback.visible = not msg.is_empty()
	_good_feedback.text = msg
	_good_feedback.theme_type_variation = &"PKDangerText" if is_warn else &"PKDossierCaption"


func _on_cell_selected(id: String) -> void:
	_selected = id
	navigate_requested.emit(chapter_id, {})


func _apply_narrow() -> void:
	_body.columns = 1 if _narrow else 2
	if _trade != null:
		_trade.set_narrow(_narrow, _layout_width)
