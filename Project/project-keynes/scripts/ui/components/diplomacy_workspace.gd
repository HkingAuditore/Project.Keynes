extends Control
class_name DiplomacyWorkspace

## 国家事务 · 外交章：左侧名录，右侧单国档案（固定国情头 + 三页签），各自滚动。
## 数据来自 DiplomacyViewModel，命令走 PlayerController；战事在军事章。

signal locate_cell_requested(cell: int)
signal peace_negotiation_requested(war_id: int)
signal war_declare_ceremony_requested(payload: Dictionary)
signal war_details_requested(war_id: int)
signal envoy_requested
signal trade_map_pick_requested(payload: Dictionary)
signal trade_session_pause_changed(active: bool)

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const Commands = preload("res://scripts/ui/components/diplomacy/workspace_commands.gd")
const CountryRow = preload("res://scripts/ui/components/diplomacy/country_row.gd")
const TradeTableScript = preload("res://scripts/ui/components/diplomacy/trade_table.gd")
const GoodTariffPopupScript = preload("res://scripts/ui/components/diplomacy/good_tariff_popup.gd")
const BilateralTradePopupScript = preload("res://scripts/ui/components/diplomacy/bilateral_trade_popup.gd")
const VIEW_MODEL_SCRIPT = preload("res://scripts/ui/diplomacy_view_model.gd")
const LIVE_REFRESH_INTERVAL_MSEC := 200
const DRILL_WIDTH := 720.0
const FILTERS := ["all", "border", "treaty", "hostile"]
const SORTS := {"relation": "按关系", "opinion": "按好感", "gdp": "按GDP", "population": "按人口", "power": "按领土"}
const TABS := ["diplomacy", "market", "power"]

var _vm = VIEW_MODEL_SCRIPT.new()
var _commands := Commands.new(self)
var _model: Dictionary = {}
var _compact := false
var _drill := false
var _detail_open := false
var _player_controller = null
var _last_refresh_ms := -LIVE_REFRESH_INTERVAL_MSEC
var _refresh_timer: Timer
var _selected_country := 0
var _pending_drill := false
var _filter := "all"
var _sort := "relation"
var _active_tab := "diplomacy"
var _directory: Dictionary = {}
var _rows_by_id: Dictionary = {}
var _order: Array = []
var _reason_treaty := ""
var _flash_text := ""

@onready var _status_label: Label = %StatusLabel
@onready var _main_row: HBoxContainer = %MainRow
@onready var _roster_card: Control = %RosterCard
@onready var _roster_caption: Label = %RosterCaption
@onready var _roster_empty: Label = %RosterEmpty
@onready var _roster_rows: VBoxContainer = %RosterRows
@onready var _envoy_button: Button = %EnvoyButton
@onready var _sort_button: Button = %SortButton
@onready var _filters := {"all": %FilterAll, "border": %FilterBorder, "treaty": %FilterTreaty, "hostile": %FilterHostile}
@onready var _sheet_card: Control = %SheetCard
@onready var _back_button: Button = %BackButton
@onready var _crest = %SheetCrest
@onready var _sheet_title: Label = %SheetTitle
@onready var _sheet_note: Label = %SheetNote
@onready var _opinion_tag: Label = %OpinionTag
@onready var _kpi_strip: GridContainer = %KpiStrip
@onready var _attitude = %Attitude
@onready var _tab_buttons := {"diplomacy": %TabDiplomacyBtn, "market": %TabMarketBtn, "power": %TabPowerBtn}
@onready var _tab_pages := {"diplomacy": %TabDiplomacy, "market": %TabMarket, "power": %TabPower}
@onready var _treaty_rows: VBoxContainer = %TreatyRows
@onready var _reason_label: Label = %ReasonLabel
@onready var _trade = %Trade
@onready var _locate_button: Button = %LocateButton
@onready var _gift_button: Button = %GiftButton
@onready var _trade_table_button: Button = %TradeTableButton
@onready var _action_sep: Control = %ActionSep
@onready var _war_note: Label = %WarNote
@onready var _war_button: Button = %WarButton
@onready var _declare_button: Button = %DeclareButton
@onready var _peace_button: Button = %PeaceButton
@onready var _market_prices = %MarketPrices
@onready var _power_panel: VBoxContainer = %PowerPanel
@onready var _confirm = %Confirm
var _good_tariff_popup = null
var _bilateral_trade_popup = null
var _trade_table = null


func _ready() -> void:
	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	add_child(_refresh_timer)
	_refresh_timer.timeout.connect(_refresh_now)
	for id in _filters:
		(_filters[id] as Button).pressed.connect(set_filter.bind(id))
	for tab_id in _tab_buttons:
		(_tab_buttons[tab_id] as Button).pressed.connect(select_tab.bind(tab_id))
	_sort_button.pressed.connect(_next_sort)
	_back_button.pressed.connect(func() -> void: pop_mobile_subview())
	_envoy_button.pressed.connect(func() -> void: envoy_requested.emit())
	_locate_button.pressed.connect(_locate)
	_gift_button.pressed.connect(_commands.ask_gift)
	_trade_table_button.pressed.connect(_open_trade_table)
	_market_prices.trade_requested.connect(_open_trade_table)
	_market_prices.trade_details_requested.connect(_open_bilateral_trade_popup)
	_market_prices.good_selected.connect(_open_good_tariff_popup)
	_war_button.pressed.connect(func() -> void: war_details_requested.emit(_war_id()))
	_declare_button.pressed.connect(_commands.declare_war)
	_peace_button.pressed.connect(func() -> void:
		if _war_id() > 0: peace_negotiation_requested.emit(_war_id()))
	_trade.stance_requested.connect(_commands.ask_stance)
	_trade.tariff_default_requested.connect(_commands.set_tariff_default)
	_trade.embargo_toggled.connect(_commands.set_embargo)
	for row in _treaty_rows.get_children():
		row.action_requested.connect(_commands.ask_treaty)
		row.reasons_requested.connect(_toggle_reasons)
	for button in [_declare_button, _peace_button, _gift_button, _trade_table_button, _locate_button, _war_button]:
		UIAnimation.bind_tactile_button(button)
	# 外交弹窗按节点顺序绘制，与触摸命中顺序一致，避免盖住后续的事件和暂停菜单。
	_trade_table = TradeTableScript.new()
	_trade_table.name = "DiplomacyTradeTable"
	_trade_table.submitted.connect(func(target_h: int, items: Array, btn: Button) -> void:
		_commands.submit_trade(target_h, items, btn))
	_trade_table.locate_cell_requested.connect(func(cell: int) -> void: locate_cell_requested.emit(cell))
	_trade_table.map_pick_requested.connect(func(payload: Dictionary) -> void: trade_map_pick_requested.emit(payload))
	_trade_table.session_pause_changed.connect(func(active: bool) -> void: trade_session_pause_changed.emit(active))
	add_child(_trade_table)
	_good_tariff_popup = GoodTariffPopupScript.new()
	_good_tariff_popup.name = "GoodTariffPopup"
	_good_tariff_popup.tariff_requested.connect(_commands.set_good_tariff)
	_good_tariff_popup.closed.connect(func() -> void:
		if not _confirm.visible and (_bilateral_trade_popup == null or not _bilateral_trade_popup.visible):
			%Shade.visible = false)
	add_child(_good_tariff_popup)
	_bilateral_trade_popup = BilateralTradePopupScript.new()
	_bilateral_trade_popup.name = "BilateralTradePopup"
	_bilateral_trade_popup.closed.connect(func() -> void:
		if not _confirm.visible and (_good_tariff_popup == null or not _good_tariff_popup.visible):
			%Shade.visible = false)
	add_child(_bilateral_trade_popup)
	%TradeIcon.set_semantic(&"diplomacy.trade_restrict")
	for bar in [%GdpBar, %PopulationBar, %TerritoryBar, %SoldierBar]:
		bar.show_legend = true
	TouchUI.watch(self)
	set_filter("all")
	select_tab("diplomacy")
	_apply_layout()


# ── 外壳接口（CountryPanel）──────────────────────────────────────────────

func set_model(model: Dictionary) -> void:
	_model = model if model != null else {}
	_vm.configure(_model)
	_refresh_now()
	if is_visible_in_tree() and _order.size() > 0 and not _confirm.visible \
			and get_viewport().gui_get_focus_owner() == null:
		(_rows_by_id.get(_selected_country, _roster_rows.get_child(0)) as Control).grab_focus()


func refresh_model(model: Dictionary) -> void:
	var was_available := _vm.available()
	_model = model if model != null else {}
	_vm.configure(_model)
	var wait := LIVE_REFRESH_INTERVAL_MSEC - (Time.get_ticks_msec() - _last_refresh_ms)
	if was_available and wait > 0:
		if _refresh_timer.is_stopped():
			_refresh_timer.start(wait / 1000.0)
		return
	_refresh_now()


func set_compact(compact: bool) -> void:
	_compact = compact
	_apply_layout()


func set_player_controller(controller) -> void:
	_player_controller = controller
	_vm.set_player_controller(controller)


func player_controller(): return _player_controller
func view_model(): return _vm
func selected_country() -> int: return _selected_country
func current_tab() -> String: return _active_tab
func sheet() -> Dictionary: return _directory.get("sheet", {})
func session_bound() -> bool: return _vm.available()
func current_chapter() -> String: return "countries"


func select_chapter(_chapter_id: String) -> void:
	_refresh_now()


func select_tab(tab_id: String) -> void:
	if not TABS.has(tab_id):
		return
	_active_tab = tab_id
	for id in _tab_buttons:
		(_tab_buttons[id] as Button).set_pressed_no_signal(id == _active_tab)
		(_tab_pages[id] as Control).visible = id == _active_tab
	if _active_tab == "market" and bool(sheet().get("ok", false)):
		_apply_market(sheet())


func select_country(row_id: int) -> void:
	if row_id != _selected_country:
		_confirm.close()
		if _good_tariff_popup != null:
			_good_tariff_popup.close()
		if _bilateral_trade_popup != null:
			_bilateral_trade_popup.close()
		_reason_treaty = ""
	_selected_country = row_id
	_refresh_now()


func focus_country(country_handle: int, country_slot: int = -1) -> void:
	var row_id := country_handle if country_handle != 0 else (-1 - country_slot if country_slot >= 0 else 0)
	_pending_drill = row_id != 0
	if row_id != 0:
		set_filter("all")
		select_country(row_id)


func has_mobile_subview() -> bool:
	return (_trade_table != null and _trade_table.visible) \
		or (_good_tariff_popup != null and _good_tariff_popup.visible) \
		or (_bilateral_trade_popup != null and _bilateral_trade_popup.visible) \
		or _confirm.visible or (_drill and _detail_open)


func pop_mobile_subview() -> bool:
	if _trade_table != null and _trade_table.visible:
		_trade_table.close()
		return true
	if _good_tariff_popup != null and _good_tariff_popup.visible:
		_good_tariff_popup.close()
		return true
	if _bilateral_trade_popup != null and _bilateral_trade_popup.visible:
		_bilateral_trade_popup.close()
		return true
	if _confirm.visible:
		_confirm.close()
		return true
	if not (_drill and _detail_open):
		return false
	_detail_open = false
	_apply_layout()
	if _rows_by_id.has(_selected_country):
		(_rows_by_id[_selected_country] as Control).grab_focus()
	return true


func mount_trade_table_in(modal_layer: Control, before_node: Node = null) -> void:
	if _trade_table == null or modal_layer == null or not is_instance_valid(modal_layer):
		return
	if _trade_table.get_parent() != modal_layer:
		if _trade_table.get_parent() != null:
			_trade_table.get_parent().remove_child(_trade_table)
		modal_layer.add_child(_trade_table)
		_trade_table.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if before_node != null and before_node.get_parent() == modal_layer:
		modal_layer.move_child(_trade_table, maxi(0, before_node.get_index()))


func is_trade_table_open() -> bool:
	return _trade_table != null and is_instance_valid(_trade_table) and _trade_table.visible


func close_trade_table() -> void:
	if _trade_table != null and is_instance_valid(_trade_table):
		_trade_table.close()


func apply_trade_map_pick(side: int, picked_cells: Array) -> void:
	if _trade_table == null:
		return
	_trade_table.apply_map_picked_cells(side, picked_cells)


func _open_trade_table(items: Array = [], cash_to_balance: int = 0) -> void:
	var data := sheet()
	if _trade_table == null or not bool(data.get("ok", false)):
		return
	_trade_table.open_for(_vm, data, items, cash_to_balance)


func apply_command_settled(id: StringName, result: Dictionary) -> void:
	_commands.settled(id, result)


func mark_war_declaration_submitted(slot: int) -> void:
	_commands.mark_war(slot)


func debug_snapshot() -> Dictionary:
	return {"selected_country": _selected_country, "rows": _order.size(), "drill": _drill,
		"tab": _active_tab,
		"declare_enabled": _declare_button.visible and not _declare_button.disabled,
		"war_note": _war_note.text, "status": _status_label.text, "confirm": _confirm.visible}


# ── 布局 ────────────────────────────────────────────────────────────────

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_layout()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree() and not is_visible_in_tree():
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null and is_ancestor_of(focus):
			focus.release_focus()
		if _trade_table != null and is_instance_valid(_trade_table) and _trade_table.visible:
			_trade_table.close()
	elif what == NOTIFICATION_EXIT_TREE:
		if _trade_table != null and is_instance_valid(_trade_table) and _trade_table.get_parent() != self:
			_trade_table.close()
			_trade_table.queue_free()


func _apply_layout() -> void:
	if not is_node_ready():
		return
	_drill = (size.x > 1.0 and size.x < DRILL_WIDTH) or ViewportProfile.is_portrait(self)
	_roster_card.visible = not _drill or not _detail_open
	_sheet_card.visible = not _drill or _detail_open
	_back_button.visible = _drill
	_roster_card.custom_minimum_size.x = 0.0 if _drill else 300.0
	_roster_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _drill else Control.SIZE_FILL
	if _sheet_card.get("content_margin") != null:
		_sheet_card.content_margin = Vector4(12, 10, 12, 10) if _drill else Vector4(20, 14, 20, 12)
	_main_row.add_theme_constant_override("separation", 0 if _drill else (10 if size.x < 860.0 else 18))
	var tight_header := _drill and size.x < 460.0
	_crest.custom_minimum_size = Vector2(36, 36) if tight_header else Vector2(46, 46)
	_locate_button.custom_minimum_size = Vector2(64, 32) if tight_header else Vector2(76, 32)
	_opinion_tag.add_theme_font_size_override("font_size", 15 if tight_header else 19)
	_kpi_strip.columns = 3 if (_drill or size.x < 920.0) else 6
	%TariffGrid.columns = 1 if (_drill or size.x < 920.0) else 2
	_market_prices.set_compact(_drill or size.x < 920.0)
	_sheet_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _drill else TextServer.AUTOWRAP_OFF
	_war_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if _drill else TextServer.AUTOWRAP_OFF


# ── 名录 ────────────────────────────────────────────────────────────────

func set_filter(id: String) -> void:
	if not FILTERS.has(id):
		return
	_filter = id
	for key in _filters:
		(_filters[key] as Button).set_pressed_no_signal(key == id)
	_apply_rows()


func set_sort(id: String) -> void:
	if not SORTS.has(id):
		return
	_sort = id
	_sort_button.text = SORTS[_sort]
	_apply_rows()


func _next_sort() -> void:
	var ids := SORTS.keys()
	set_sort(String(ids[(ids.find(_sort) + 1) % ids.size()]))


func visible_country_ids() -> Array:
	return _order.duplicate()


func _refresh_now() -> void:
	if not is_node_ready():
		return
	_last_refresh_ms = Time.get_ticks_msec()
	_refresh_timer.stop()
	_main_row.visible = _vm.available()
	if not _vm.available():
		_show_status(_vm.reason(), false)
		return
	if _flash_text.is_empty():
		_status_label.visible = false
	_commands.advance(_vm.day())
	_directory = _vm.directory(_selected_country)
	if _pending_drill and not (_directory.rows as Array).is_empty():
		_pending_drill = false
		_detail_open = true
	var empty := (_directory.rows as Array).is_empty()
	if _bilateral_trade_popup.visible and (empty or int(_directory.selected) != _selected_country):
		_bilateral_trade_popup.close()
	if not empty:
		_selected_country = int(_directory.selected)
	_apply_layout()
	_apply_rows()
	_apply_sheet()


func _apply_rows() -> void:
	var rows: Array = (_directory.get("rows", []) as Array).filter(_matches)
	match _sort:
		"opinion":
			rows.sort_custom(func(a, b): return _opinion(a) > _opinion(b) if _opinion(a) != _opinion(b) else a.slot < b.slot)
		"gdp":
			rows.sort_custom(func(a, b): return int(a.gdp_annual) > int(b.gdp_annual) if int(a.gdp_annual) != int(b.gdp_annual) else a.slot < b.slot)
		"population":
			rows.sort_custom(func(a, b): return int(a.population) > int(b.population) if int(a.population) != int(b.population) else a.slot < b.slot)
		"power":
			rows.sort_custom(func(a, b): return a.cells > b.cells if a.cells != b.cells else a.slot < b.slot)
	var order := rows.map(func(row): return int(row.id))
	for index in rows.size():
		var row: Dictionary = rows[index]
		var control = _rows_by_id.get(int(row.id))
		if control == null:
			control = CountryRow.new()
			control.pressed.connect(_on_row_pressed.bind(int(row.id)))
			control.focus_entered.connect(_on_row_focused.bind(int(row.id)))
			_rows_by_id[int(row.id)] = control
			_roster_rows.add_child(control)
		control.visible = true
		control.set_row(_row_data(row))
		control.set_pressed_no_signal(int(row.id) == _selected_country)
		if order != _order:
			_roster_rows.move_child(control, index)
	for id in _rows_by_id:
		if not order.has(id):
			_rows_by_id[id].visible = false
	_order = order
	var total: int = (_directory.get("rows", []) as Array).size()
	_roster_caption.text = "" if total == 0 else ("%d 国" % total if rows.size() == total else "%d / %d 国" % [rows.size(), total])
	_roster_empty.text = String(_directory.get("empty", "")) if total == 0 else "没有符合的国家"
	_roster_empty.visible = rows.is_empty() and _vm.available()
	var envoys := 0
	for row in _directory.get("rows", []):
		envoys += int(row.diplomacy.get("envoys", 0))
	_envoy_button.visible = envoys > 0
	_envoy_button.text = "来使等候 %d" % envoys


func _matches(row: Dictionary) -> bool:
	var dip: Dictionary = row.diplomacy
	match _filter:
		"border": return bool(row.adjacent)
		"treaty": return bool(dip.get("alliance", false)) or bool(dip.get("defensive_pact", false)) or bool(dip.get("trade_agreement", false)) or bool(dip.get("non_aggression", false)) or bool(dip.get("open_borders", false))
		"hostile": return String(row.relation.state) == "war" or _opinion(row) <= -20 or bool(dip.get("embargo_by_us", false)) or bool(dip.get("embargo_by_them", false))
	return true


static func _opinion(row: Dictionary) -> int:
	return int(row.diplomacy.get("opinion", 0))


func _row_data(row: Dictionary) -> Dictionary:
	var sub_parts := PackedStringArray([String(row.era_label)])
	if bool(row.get("has_economy", false)):
		sub_parts.append("人口 %s" % DiplomacyViewModel._count(int(row.population)))
		sub_parts.append("GDP %s" % DiplomacyViewModel._money_text(int(row.gdp_annual)))
	else:
		sub_parts.append("%d 格" % int(row.cells))
	var subtitle := " · ".join(sub_parts)
	var tips: PackedStringArray = ["%s · %s · %d 格" % [row.name, subtitle, int(row.cells)]]
	for badge in row.badges:
		tips.append(String(badge.label))
	return {"id": int(row.id), "name": String(row.name), "subtitle": subtitle, "color": row.color,
		"badges": row.badges, "opinion": _opinion(row),
		"has_opinion": bool(row.diplomacy.get("available", false)), "tooltip": "\n".join(tips)}


func _on_row_focused(row_id: int) -> void:
	if not _drill and row_id != _selected_country \
			and (Input.is_action_pressed(&"ui_up") or Input.is_action_pressed(&"ui_down")):
		select_country(row_id)


func _on_row_pressed(row_id: int) -> void:
	_detail_open = true
	select_country(row_id)
	if _drill:
		%SheetScroll.scroll_vertical = 0
		_back_button.grab_focus()


# ── 档案 ────────────────────────────────────────────────────────────────

func _apply_sheet() -> void:
	var data := sheet()
	var ok := bool(data.get("ok", false))
	%SheetColumn.visible = ok
	if not ok:
		return
	var dip: Dictionary = data.diplomacy
	var known := bool(data.available)
	var relation: Dictionary = data.relation
	var at_war := String(relation.state) == "war"
	_crest.configure(String(data.name), (data.color as Color).darkened(0.28), false)
	_sheet_title.text = String(data.name)
	var rep_suffix := ""
	if known and int(dip.get("their_reputation", 0)) != 0:
		rep_suffix = " · 信誉 %s" % DiplomacyProjection.reputation_text(int(dip.get("their_reputation", 0)))
	_sheet_note.text = ("%s%s" % [data.note, rep_suffix]) if not at_war else String(data.note)
	_locate_button.disabled = int(data.locate_cell) < 0
	_apply_kpis(data.get("kpis", []) as Array)
	var partners: PackedStringArray = dip.get("partner_lines", PackedStringArray())
	%PartnerTitle.visible = known and dip.has("partner_lines")
	%PartnerTitle.text = "条约国 · %d" % dip.treaty_partners.size() if not partners.is_empty() else "暂无条约国"
	%PartnerList.visible = %PartnerTitle.visible and not partners.is_empty()
	%PartnerList.text = "\n".join(partners)

	for control in [_opinion_tag, _attitude, _treaty_rows, _trade, %TreatyRule, %TradeRule]:
		control.visible = known
	if known:
		var attitude := DiplomacyProjection.attitude(dip)
		_opinion_tag.text = "%s %s" % [attitude.tier, attitude.text]
		_opinion_tag.add_theme_color_override("font_color", CountryRow.ink(int(attitude.opinion)))
		_attitude.set_attitude(attitude)
		var pending := _commands.pending_for(int(data.handle))
		var treaties := DiplomacyProjection.treaties(dip, _vm.day(), pending, _commands.refused_for(int(data.handle)))
		for index in treaties.size():
			_treaty_rows.get_child(index).set_treaty(treaties[index])
		_treaty_rows.visible = not at_war
		%TreatyRule.visible = not at_war
		_apply_reasons(treaties if not at_war else [])
		_trade.set_trade(DiplomacyProjection.trade(dip, int(data.import_bp), pending, int(data.get("export_bp", -1))))
	else:
		_reason_label.visible = false

	var war := DiplomacyProjection.war(dip, data.declare, relation)
	var waiting: bool = _commands.war_pending(int(data.slot))
	_trade_table_button.visible = known and not at_war
	_trade_table_button.disabled = _commands.pending_for(int(data.handle)).has("trade_deal")
	_gift_button.visible = known and not at_war and dip.has("gift_costs")
	_gift_button.disabled = not String(dip.get("gift_reason", "")).is_empty() or _commands.pending_for(int(data.handle)).has("gift")
	_gift_button.tooltip_text = DiplomacyText.reason(String(dip.get("gift_reason", "")))
	_declare_button.visible = war.mode == "declare"
	_declare_button.disabled = not bool(war.enabled) or waiting
	if _declare_button.disabled:
		_declare_button.remove_theme_color_override("font_color")
	else:
		_declare_button.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	_peace_button.visible = war.mode == "peace"
	_peace_button.disabled = not bool(war.enabled)
	_war_button.visible = war.mode == "peace"
	_action_sep.visible = (_trade_table_button.visible or _gift_button.visible) \
		and (_declare_button.visible or _peace_button.visible or _war_button.visible)
	_war_note.text = "" if waiting or at_war else String(war.note)

	var history := PackedStringArray((dip.get("history", []) as Array).map(DiplomacyText.history))
	%HistoryLabel.text = "\n".join(history) if not history.is_empty() else "暂无往来记录"
	_apply_power(data)
	if _active_tab == "market":
		_apply_market(data)
	_apply_layout()


func _apply_kpis(kpis: Array) -> void:
	for i in range(mini(_kpi_strip.get_child_count(), kpis.size())):
		var cell := _kpi_strip.get_child(i)
		var item: Dictionary = kpis[i]
		(cell.get_node("Label") as Label).text = String(item.title)
		(cell.get_node("Value") as Label).text = String(item.value)


func _apply_market(data: Dictionary) -> void:
	var known := bool(data.get("available", false))
	var dip: Dictionary = data.get("diplomacy", {}) as Dictionary
	var at_war := String((data.get("relation", {}) as Dictionary).get("state", "")) == "war"
	var can_trade := known and not at_war
	var trade_disabled := _commands.pending_for(int(data.get("handle", 0))).has("trade_deal")
	var import_tariffs: Dictionary = dip.get("tariff_goods", {}) as Dictionary
	var export_tariffs: Dictionary = dip.get("export_tariff_goods", {}) as Dictionary
	var row_id := int(data.get("id", 0))
	var intel: Dictionary = _vm.market_intel(row_id)
	if _bilateral_trade_popup.visible:
		_bilateral_trade_popup.refresh_details(_vm.partner_trade_goods(row_id))
	_market_prices.set_market_intel(intel,
		can_trade, trade_disabled, import_tariffs, export_tariffs)


func _open_good_tariff_popup(good: Dictionary, source: Control) -> void:
	var data := sheet()
	if _good_tariff_popup == null or not bool(data.get("ok", false)):
		return
	var known := bool(data.get("available", false))
	var dip: Dictionary = data.get("diplomacy", {}) as Dictionary
	var at_war := String((data.get("relation", {}) as Dictionary).get("state", "")) == "war"
	var embargoed := bool(dip.get("embargo_by_us", false)) or bool(dip.get("embargo_by_them", false))
	var can_tariff := known and not at_war and not embargoed
	var block_tip := "交战中不可调整税率" if at_war else ("禁运中，双边贸易已停" if embargoed else "暂不可调整税率")
	var good_idx := int(good.get("good_index", -1))
	var import_tariffs: Dictionary = dip.get("tariff_goods", {}) as Dictionary
	var export_tariffs: Dictionary = dip.get("export_tariff_goods", {}) as Dictionary
	var imp_ov := int(import_tariffs.get(good_idx, -1)) if import_tariffs.has(good_idx) else -1
	var exp_ov := int(export_tariffs.get(good_idx, -1)) if export_tariffs.has(good_idx) else -1
	var def_imp := int(dip.get("tariff_default_bp", 10000))
	var def_exp := int(dip.get("export_tariff_default_bp", def_imp))
	%Shade.visible = true
	_good_tariff_popup.open_for(good, String(data.name), imp_ov, exp_ov,
		int(data.get("import_bp", -1)), int(data.get("export_bp", -1)),
		def_imp, def_exp, can_tariff, block_tip, source)


func _open_bilateral_trade_popup(source: Control) -> void:
	var data := sheet()
	if _bilateral_trade_popup == null or not bool(data.get("ok", false)):
		return
	var row_id := int(data.get("id", 0))
	var goods_detail: Dictionary = _vm.partner_trade_goods(row_id)
	%Shade.visible = true
	_bilateral_trade_popup.open_for(String(data.name), goods_detail, source)


func _toggle_reasons(treaty_id: String) -> void:
	_reason_treaty = "" if _reason_treaty == treaty_id else treaty_id
	_apply_sheet()


func _apply_reasons(treaties: Array) -> void:
	var text := ""
	for treaty in treaties:
		if treaty.id == _reason_treaty:
			text = "%s意愿：%s" % [treaty.label, "　".join((treaty.factors as Array).map(
				func(f): return "%s %s" % [f.label, DiplomacyText.signed(f.delta)]))]
	_reason_label.text = text
	_reason_label.visible = not text.is_empty()


func _apply_power(data: Dictionary) -> void:
	var bars := {}
	for bar in data.compare:
		bars[bar.id] = bar
	for pair in [["gdp", %GdpBar], ["population", %PopulationBar], ["territory", %TerritoryBar], ["soldiers", %SoldierBar]]:
		pair[1].visible = bars.has(pair[0])
		if bars.has(pair[0]):
			var bar: Dictionary = bars[pair[0]]
			pair[1].set_segments(String(bar.title), bar.segments, String(bar.total))
	%SheetFacts.set_facts((data.facts as Array).filter(func(f): return not f.id in ["territory", "soldiers", "era"]))


func _locate() -> void:
	if int(sheet().get("locate_cell", -1)) >= 0:
		locate_cell_requested.emit(int(sheet().locate_cell))


func _war_id() -> int:
	return int((sheet().get("relation", {}) as Dictionary).get("war_id", 0))


func flash(text: String, danger: bool) -> void:
	_flash_text = text
	_show_status(text, danger)
	if not is_inside_tree() or text.is_empty():
		return
	get_tree().create_timer(6.0).timeout.connect(func() -> void:
		if _flash_text == text:
			_flash_text = ""
			_status_label.visible = false)


func _show_status(text: String, danger: bool) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()
	_status_label.theme_type_variation = &"PKDangerText" if danger else &"PKDossierCaption"
