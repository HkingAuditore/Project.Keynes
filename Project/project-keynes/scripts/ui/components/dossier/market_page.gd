extends DossierPage

## 市场：按类别排列的供需热力网格 + 选中物资的供需、库存、单价与外贸，
## 下方接全国进出口（贸易差额 / 伙伴 / 物资账簿）——市场按范围取数，贸易恒为全国口径。
## 单价走势只在本页打开期间按结算日采样，保存在页面本地，不进存档。

signal good_chain_requested(good_id: String, context: Dictionary)

const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const PRICE_CAPACITY := 120

var _selected := ""
var _technology_subject := ""
var _subject: Resource
var _mobile_subtab := "supply"
var _has_market_cells := true
var _price_history: Dictionary = {}
var _history_scope := -3
var _history_day := -1
var _selected_cell: Dictionary = {}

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
	if _btn_good_chain != null:
		IconButton.apply(_btn_good_chain, &"system.unknown", IconButton.SMALL, "查看物资产出与产业链")
		_btn_good_chain.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_btn_good_chain.pressed.connect(_on_good_chain_pressed)
		UIAnimation.bind_tactile_button(_btn_good_chain)
	_sync_mobile_subtabs()


func set_player_controller(controller) -> void:
	_trade.set_player_controller(controller)


func _set_mobile_subtab(subtab: String) -> void:
	if _mobile_subtab == subtab:
		return
	_mobile_subtab = subtab
	_sync_mobile_subtabs()


func _sync_mobile_subtabs() -> void:
	var split_tabs := TouchUI.is_phone()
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


func clear_technology_focus() -> void:
	_technology_subject = ""
	_subject = null


func focus_item(item) -> void:
	_technology_subject = String(item.get("technology_subject", "")) if item is Dictionary else ""
	_subject = _subject_profile("res://data/goods", _technology_subject)
	if not _technology_subject.is_empty():
		_mobile_subtab = "supply"
		_sync_mobile_subtabs()
		return
	_mobile_subtab = "supply"
	_sync_mobile_subtabs()
	_selected = String(item)


## 共用的页内锚点：卡点跳转落到「全国进出口」一段时，外壳拿这个偏移去滚动视口。
func section_offset(section: String) -> float:
	if section == "trade":
		if TouchUI.is_phone():
			_set_mobile_subtab("trade")
			return 0.0
		if _trade_kicker != null:
			return _trade_kicker.position.y
	return 0.0


func refresh(vm: EconomyDossierViewModel, filter = null) -> void:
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
	if not _technology_subject.is_empty():
		_selected = _technology_subject
		if not cells.any(func(cell): return String(cell.id) == _technology_subject):
			if _subject != null:
				_has_market_cells = true
				_count_label.text = "物资资料"
				_empty.hide()
				_grid.hide()
				_refresh_detail({"id": _technology_subject, "name": _subject.display_name, "catalog_only": true})
				_sync_mobile_subtabs()
				return
			_has_market_cells = false
			_count_label.text = "未找到目标物资"
			_refresh_detail({})
			_show_empty(_empty, _grid, "当前范围暂无该商品的公开数据")
			return
		clear_technology_focus()
	_has_market_cells = not cells.is_empty()
	_show_empty(_empty, _grid, "")
	_sample_prices(vm, cells)
	var selected: Dictionary = {}
	for cell in cells:
		cell["status"] = _status_text(cell)
		# price 已是当前范围（全国 / 行政区 / 单城）内按需求加权的均价。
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
		series.append(float(cell.price))
		if series.size() > PRICE_CAPACITY:
			series = series.slice(series.size() - PRICE_CAPACITY)
		_price_history[id] = series


func _refresh_detail(cell: Dictionary) -> void:
	var catalog_only := bool(cell.get("catalog_only", false))
	for control in [_supply_bar, _stats, _trade_bar, _price_card, $Body/Detail/DetailBox/SupplyKicker, $Body/Detail/DetailBox/TradeKicker]:
		control.visible = not catalog_only and not cell.is_empty()
	if cell.is_empty():
		_selected_cell = {}
		_detail_title.text = "未选择物资"
		_detail_meta.text = ""
		if _btn_good_chain != null:
			_btn_good_chain.visible = false
		return
	_selected_cell = cell
	_detail_title.text = String(cell.name)
	if _btn_good_chain != null:
		_btn_good_chain.visible = not String(cell.get("id", "")).is_empty()
	if catalog_only:
		_detail_meta.text = "暂无市场记录，可查看产业链了解生产方式。"
		return
	var group_name := EconomyDossierViewModel.good_group_name(String(cell.group))
	_detail_meta.text = "%s · %d 个市场，其中 %d 个短缺" % [group_name, int(cell.market_cells),
		int(cell.shortage_cells)]
	_supply_bar.set_values("需求", float(cell.demand), count(float(cell.demand)),
		"供给", float(cell.supply), count(float(cell.supply)))
	if bool(cell.get("national_market", false)):
		_detail_meta.text = "全国共享库存 %s · 全国价格 %s · 全国需求 %s" % [count(float(cell.stock)), String(cell.price_text), count(float(cell.demand))]
	var period := float(cell.get("flow_days", 0))
	if period > 0:
		_supply_bar.set_values("本地日产", float(cell.local_output) / period, count(float(cell.local_output) / period),
			"本地日耗", float(cell.local_consumption) / period, count(float(cell.local_consumption) / period))
		_detail_meta.text += " · 日净供给 %s" % count(float(cell.local_net) / period)
	_detail_meta.tooltip_text = _detail_meta.text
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
	var cost_anchor := float(cell.get("cost_anchor", 0.0))
	var cost_caption := "成本 %s" % money(cost_anchor) if cost_anchor > 0.0 else "成本 —"
	_price_card.set_metric({"id": "price", "title": "单价", "value": float(cell.price),
		"kind": "money", "positive_good": false, "spark": series, "delta": delta,
		"caption": cost_caption,
		"icon": &"metric.goods"})


func _on_good_chain_pressed() -> void:
	var good_id := String(_selected_cell.get("id", "")).strip_edges()
	if good_id.is_empty():
		return
	if _selected_cell.get("catalog_only", false):
		good_chain_requested.emit(good_id, {})
		return
	var shortage := float(_selected_cell.get("shortage", 0.0))
	var days := float(_selected_cell.get("days_of_stock", 0.0))
	var status_text := _status_text(_selected_cell)
	var status_tone := "warning" if shortage >= 0.02 else ("good" if days >= 15.0 else "neutral")
	good_chain_requested.emit(good_id, {
		"status_text": status_text,
		"status_tone": status_tone,
	})


func _on_cell_selected(id: String) -> void:
	clear_technology_focus()
	_selected = id
	navigate_requested.emit(chapter_id, {})


func _apply_narrow() -> void:
	_body.columns = 1 if _narrow else 2
	if _trade != null:
		_trade.set_narrow(_narrow, _layout_width)
