extends DossierPage

## 产业：选中建筑的营收去向与运营诊断 + 就地税补与选址营造 + 全部建筑类型账簿（按部门筛选），
## 下方接投资风向（资本流向 / 受阻原因 / 在建项目）——两者共用同一份经济快照。

signal target_cells_requested(cells: PackedInt32Array)

const InlinePolicy = preload("res://scripts/ui/components/dossier/dossier_inline_policy.gd")

const COLUMNS := [
	{"id": "name", "label": "建筑", "kind": "text", "expand": true, "min_width": 128.0},
	{"id": "units", "label": "数量", "kind": "number", "width": 72.0},
	{"id": "utilization", "label": "利用率", "kind": "bar", "width": 104.0},
	{"id": "margin", "label": "利润率", "kind": "diverging", "width": 112.0},
	{"id": "revenue", "label": "座均营收/日", "short_label": "座均营收", "kind": "money", "width": 102.0,
		"tooltip": "平均每座建筑每日营收"},
	{"id": "mix", "label": "营收去向", "kind": "stacked", "width": 116.0, "optional": true,
		"sortable": false, "tooltip": "原料 / 工资 / 维护与税 / 利润"},
	{"id": "fill", "label": "岗位填充", "kind": "bar", "width": 112.0, "optional": true},
	{"id": "arrears", "label": "欠薪", "kind": "number", "width": 58.0, "optional": true},
	{"id": "blocker", "label": "扩产卡点", "kind": "text", "width": 112.0, "optional": true},
]
const TouchUI := preload("res://scripts/ui/touch_ui.gd")
const MIX_COLORS := [Color(0.55, 0.47, 0.36), UITokens.FAMILY_GREEN, UITokens.FAMILY_OXBLOOD,
	UITokens.FAMILY_BRASS]

var _selected := -1
var _technology_subject := ""
var _subject: Resource
var _mobile_subtab := "operations"
var _has_built_rows := true
var _player_controller = null
var _last_vm: EconomyDossierViewModel = null
var _selected_row: Dictionary = {}
var _pending_tax: Dictionary = {}
var _current_tax_bp := 0
var _armed_build_type := -1
var _armed_build_cell := -1
var _armed_build_cost := 0.0
var _quote_request := 0
var _quote_loading := false
var _armed_build_name := ""
var _last_scope_key := ""

@onready var _mobile_tabs: HBoxContainer = %MobileSectionTabs
@onready var _tab_operations: Button = %TabOperations
@onready var _tab_investment: Button = %TabInvestment
@onready var _detail_panel: Control = %Detail
@onready var _table_header: Control = %TableHeader
@onready var _detail_grid: GridContainer = %DetailGrid
@onready var _detail_title: Label = %DetailTitle
@onready var _detail_meta: Label = %DetailMeta
@onready var _mix_bar: DossierStackedBar = %MixBar
@onready var _advice: Label = %AdviceLabel
@onready var _policy_rule: Control = get_node_or_null("%PolicyRule") as Control
@onready var _policy_row: Control = get_node_or_null("%PolicyRow") as Control
@onready var _tax_label: Label = get_node_or_null("%TaxLabel") as Label
@onready var _btn_tax_sub5: Button = get_node_or_null("%BtnTaxSub5") as Button
@onready var _btn_tax_zero: Button = get_node_or_null("%BtnTaxZero") as Button
@onready var _btn_tax_plus5: Button = get_node_or_null("%BtnTaxPlus5") as Button
@onready var _btn_tax_inherit: Button = get_node_or_null("%BtnTaxInherit") as Button
@onready var _btn_map_sites: Button = get_node_or_null("%BtnMapSites") as Button
@onready var _btn_ignite_build: Button = get_node_or_null("%BtnIgniteBuild") as Button
@onready var _inline_feedback: Label = get_node_or_null("%InlineFeedback") as Label
@onready var _count_label: Label = %CountLabel
@onready var _table: DossierLedgerTable = %BuildingTable
@onready var _empty: Label = %EmptyLabel
@onready var _invest: DossierPage = %InvestmentSection
@onready var _invest_kicker: Label = %InvestmentKicker


func _ready() -> void:
	_table.set_columns(COLUMNS, "revenue")
	_table.row_selected.connect(_on_row_selected)
	if _tab_operations != null:
		_tab_operations.pressed.connect(_set_mobile_subtab.bind("operations"))
	if _tab_investment != null:
		_tab_investment.pressed.connect(_set_mobile_subtab.bind("investment"))
	if _btn_tax_sub5 != null:
		_btn_tax_sub5.pressed.connect(func() -> void: _step_business_tax(-500))
	if _btn_tax_zero != null:
		_btn_tax_zero.pressed.connect(func() -> void: _set_business_tax(0, false))
	if _btn_tax_plus5 != null:
		_btn_tax_plus5.pressed.connect(func() -> void: _step_business_tax(500))
	if _btn_tax_inherit != null:
		_btn_tax_inherit.pressed.connect(func() -> void: _set_business_tax(0, true))
	if _btn_map_sites != null:
		_btn_map_sites.pressed.connect(_on_map_sites_pressed)
	if _btn_ignite_build != null:
		_btn_ignite_build.pressed.connect(_on_ignite_build_pressed)
	for btn in [_btn_tax_sub5, _btn_tax_zero, _btn_tax_plus5, _btn_tax_inherit, _btn_map_sites, _btn_ignite_build]:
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
		if _detail_panel != null:
			_detail_panel.visible = _has_built_rows
		if _table_header != null:
			_table_header.visible = true
		_table.visible = _has_built_rows
		_invest_kicker.visible = true
		_invest.visible = true
		return
	var show_ops := _mobile_subtab != "investment"
	if _tab_operations != null:
		_tab_operations.theme_type_variation = &"PKPrimaryButton" if show_ops else &"PKIconButton"
	if _tab_investment != null:
		_tab_investment.theme_type_variation = &"PKPrimaryButton" if not show_ops else &"PKIconButton"
	if _detail_panel != null:
		_detail_panel.visible = show_ops and _has_built_rows
	if _table_header != null:
		_table_header.visible = show_ops
	_table.visible = show_ops and _has_built_rows
	_empty.visible = show_ops and not _has_built_rows
	_invest_kicker.visible = not show_ops
	_invest.visible = not show_ops


func clear_technology_focus() -> void:
	_technology_subject = ""
	_subject = null


func focus_item(item) -> void:
	_technology_subject = String(item.get("technology_subject", "")) if item is Dictionary else ""
	_subject = _subject_profile(EconomyCatalog.BUILDING_DIR, _technology_subject)
	if not _technology_subject.is_empty():
		_mobile_subtab = "operations"
		_sync_mobile_subtabs()
		return
	# 合并章：建筑 id 是整数，投资风向的卡点类别是字符串，按类型分流。
	if item is String and _invest != null:
		_mobile_subtab = "investment"
		_sync_mobile_subtabs()
		_invest.focus_item(item)
		return
	_mobile_subtab = "operations"
	_sync_mobile_subtabs()
	_selected = int(item)


## 共用的页内锚点：卡点跳转落到「资本与在建」这一段时，外壳拿这个偏移去滚动视口。
func section_offset(section: String) -> float:
	if section == "investment":
		if TouchUI.is_phone_landscape():
			_set_mobile_subtab("investment")
			return 0.0
		if _invest_kicker != null:
			return _invest_kicker.position.y
	return 0.0


func refresh(vm: EconomyDossierViewModel, filter = null) -> void:
	_last_vm = vm
	var scope_key := "%d|%d" % [vm.scope_district, vm.scope_cell] if vm != null else ""
	if scope_key != _last_scope_key:
		_last_scope_key = scope_key
		_disarm_build(true)
	_refresh_industry(vm, filter)
	# 投资风向与建筑台账共用同一份经济快照，这里只是把模型再喂一遍，
	# investment_model() 走的是同一轮 memo，不产生额外原生查询。
	if _invest != null:
		_invest.refresh(vm, filter)


func _refresh_industry(vm: EconomyDossierViewModel, filter = null) -> void:
	var model := vm.industry_model(int(filter) if filter != null else -1)
	if not bool(model.get("ok", false)):
		_detail_grid.visible = false
		_show_empty(_empty, null, String(model.get("reason", "")))
		return
	var source: Array = model.rows
	var built: Array = source.filter(func(r): return float(r.units) > 0.0 or float(r.pending) > 0.0)
	if not _technology_subject.is_empty():
		var found := false
		for row in source:
			if String(row.stable_id) == _technology_subject:
				_selected = int(row.id)
				if not built.has(row):
					built.append(row)
				found = true
				break
		if not found and _subject != null:
			_refresh_detail({})
			_selected_row = {"stable_id": _technology_subject, "catalog_only": true}
			_detail_title.text = _subject.display_name
			_detail_meta.text = "暂无经营记录"
			_detail_grid.visible = true
			_detail_grid.get_node("MixColumn").hide()
			_detail_grid.get_node("AdviceColumn").hide()
			var products := PackedStringArray()
			for good_id in _subject.output_good_ids:
				products.append(TechnologyEffectText.NetworkPresentation.content_effect_name({"kind": "good", "id": good_id}))
			if not products.is_empty():
				_detail_meta.text += " · 产出 " + "、".join(products)
			_has_built_rows = true
			_count_label.text = "建筑资料"
			_table.set_rows([])
			_empty.hide()
			_sync_mobile_subtabs()
			return
		if not found:
			_has_built_rows = false
			_count_label.text = "未找到目标建筑"
			_refresh_detail({})
			_table.set_rows([])
			_empty.visible = true
			_empty.text = "当前范围暂无该建筑的公开数据"
			return
	_has_built_rows = not built.is_empty()
	_empty.visible = not _has_built_rows
	if not _has_built_rows:
		_empty.text = "暂无建筑"
	_count_label.text = "%d 类建筑 · 共 %s 座" % [built.size(),
		count(built.reduce(func(acc, r): return acc + float(r.units), 0.0))]
	var selected: Dictionary = {}
	var rows: Array = []
	for row in built:
		if int(row.id) == _selected:
			selected = row
		rows.append(_ledger_row(row))
	if selected.is_empty() and not built.is_empty():
		selected = built[0]
		for row in built:
			if float(row.revenue) > float(selected.revenue):
				selected = row
		_selected = int(selected.id)
	_table.selected_id = _selected
	_table.set_rows(rows)
	_refresh_detail(selected)
	_sync_mobile_subtabs()


func _ledger_row(row: Dictionary) -> Dictionary:
	var units := float(row.units)
	var revenue := float(row.revenue)
	var avg_revenue := revenue / units if units > 0.0 else 0.0
	var idle := units <= 0.0
	var is_service := bool(row.get("is_service", false))
	var service_no_book := is_service and revenue <= 0.0
	return {"id": int(row.id), "muted": idle or float(row.suspended) >= units,
		"tooltip": "%s · %s\n%s 座（停业 %d，在建 %d），分布于 %d 处%s" % [row.name, row.sector_name,
			count(units), int(row.suspended), int(row.pending), int(row.cells),
			"\n按商业服务池结算，无实物营业收入" if is_service else ""],
		"cells": {
			"name": {"text": String(row.name), "dot": row.color,
				"sub": "在建 %d" % int(row.pending) if float(row.pending) > 0.0 else ""},
			"units": {"text": count(units), "value": units,
				"color": UITokens.DOSSIER_OXBLOOD if float(row.suspended) > 0.0 else UITokens.DOSSIER_INK},
			"utilization": {"value": float(row.utilization),
				"text": percent(float(row.utilization)) if not service_no_book else "在岗 %s" % percent(float(row.fill_rate)),
				"bar_color": satisfaction_color(float(row.utilization) if not service_no_book else float(row.fill_rate))},
			"margin": {"value": 0.0 if service_no_book else float(row.margin),
				"text": "服务池" if service_no_book else percent(float(row.margin))},
			"revenue": {"text": "—" if service_no_book else money(avg_revenue),
				"value": 0.0 if service_no_book else avg_revenue},
			"mix": {"segments": _mix_segments(row), "sort": revenue},
			"fill": {"value": float(row.fill_rate), "text": percent(float(row.fill_rate)),
				"bar_color": satisfaction_color(float(row.fill_rate)),
				"sort": float(row.fill_rate) if float(row.jobs_required) > 0.0 else 2.0},
			"arrears": {"text": percent(float(row.arrears_rate)) if float(row.arrears_rate) > 0.0 else "无",
				"value": float(row.arrears_rate),
				"color": UITokens.DOSSIER_OXBLOOD if float(row.arrears_rate) > 0.0 else UITokens.DOSSIER_INK_MUTED},
			"blocker": {"text": String(row.blocker) if not String(row.blocker).is_empty() else "—",
				"color": UITokens.DOSSIER_OXBLOOD if not String(row.blocker).is_empty() else UITokens.DOSSIER_INK_MUTED},
		}}


func _mix_segments(row: Dictionary) -> Array:
	var values := [float(row.input_cost), float(row.wages), float(row.maintenance),
		maxf(0.0, float(row.profit))]
	var labels := ["原料", "工资", "维护与税", "利润"]
	var segments: Array = []
	for i in range(values.size()):
		segments.append({"label": labels[i], "value": values[i], "color": MIX_COLORS[i],
			"text": money(values[i])})
	return segments


func _refresh_detail(row: Dictionary) -> void:
	_detail_grid.get_node("MixColumn").show()
	_detail_grid.get_node("AdviceColumn").show()
	if row.is_empty():
		_selected_row = {}
		_detail_grid.visible = false
		if _policy_rule != null:
			_policy_rule.visible = false
		if _policy_row != null:
			_policy_row.visible = false
		_disarm_build(true)
		return
	if int(row.get("id", -1)) != int(_selected_row.get("id", -2)):
		_disarm_build(true)
	_selected_row = row
	_detail_grid.visible = true
	_detail_title.text = String(row.name)
	_detail_meta.text = "%s · %s 座 · %d 处 · %s" % [row.sector_name, count(float(row.units)),
		int(row.cells), "商业服务池结算（按在岗覆盖）" if bool(row.get("is_service", false)) and float(row.revenue) <= 0.0 else "利用率 %s" % percent(float(row.utilization))]
	var loss := minf(0.0, float(row.profit))
	var support := float(row.get("support", 0.0))
	var mix_summary := "商业服务池结算 · 无实物营业收入" if bool(row.get("is_service", false)) and float(row.revenue) <= 0.0 else "营收 %s%s%s" % [
		money(float(row.revenue)),
		" + 扶持 %s" % money(support) if support > 0.0 else "",
		" · 亏损 %s" % money(-loss) if loss < 0.0 else ""]
	_mix_bar.set_segments("每日收入去向（未扣业主生计）" if not bool(row.get("is_service", false)) else "每日收入去向",
		_mix_segments(row), mix_summary)
	_advice.text = "\n".join(diagnose(row))
	if _player_controller is PlayerController and not _player_controller.clan_guide.dawn and _last_vm != null:
		var note: String = _player_controller.panel_access.council.industry_note(_last_vm.scope_cell, int(row.id))
		if not note.is_empty(): _advice.text = note + "\n" + _advice.text
	_refresh_inline_policy(row)


func _refresh_inline_policy(row: Dictionary) -> void:
	if _policy_row == null:
		return
	var stable_id := String(row.get("stable_id", ""))
	var tax_info := InlinePolicy.resolve_item_tax(_last_vm, "business", stable_id, _pending_tax)
	var tax_ok := bool(tax_info.get("available", false)) and _player_controller != null
	_policy_row.visible = true
	if _policy_rule != null:
		_policy_rule.visible = true
	if tax_ok:
		_current_tax_bp = int(tax_info.get("rate_bp", 0))
		var pending_suffix := " · 待次日生效" if bool(tax_info.get("pending", false)) else ""
		_tax_label.text = "营业税（%s）：%s%s" % [
			String(tax_info.get("scope_label", "全国")),
			InlinePolicy.format_rate_bp(_current_tax_bp),
			pending_suffix,
		]
		if _btn_tax_inherit != null:
			_btn_tax_inherit.visible = bool(tax_info.get("has_override", false))
	else:
		_tax_label.text = "营业税：只读"
		if _btn_tax_inherit != null:
			_btn_tax_inherit.visible = false
	for btn in [_btn_tax_sub5, _btn_tax_zero, _btn_tax_plus5]:
		if btn != null:
			btn.visible = tax_ok
	if _btn_map_sites != null:
		_btn_map_sites.disabled = int(row.get("cells", 0)) <= 0
	if _btn_ignite_build != null:
		_btn_ignite_build.visible = _player_controller != null and not stable_id.is_empty()
		if _armed_build_type == int(row.get("id", -1)) and _armed_build_cell >= 0:
			_btn_ignite_build.text = "确认建造 · %s" % _armed_build_name
		else:
			_btn_ignite_build.text = "选址建造"


func _step_business_tax(delta_bp: int) -> void:
	_set_business_tax(clampi(_current_tax_bp + delta_bp, InlinePolicy.TAX_MIN_BP, InlinePolicy.TAX_MAX_BP), false)


func _set_business_tax(target_bp: int, clear_override: bool) -> void:
	var stable_id := String(_selected_row.get("stable_id", ""))
	if stable_id.is_empty() or _last_vm == null or _player_controller == null:
		return
	var res := InlinePolicy.submit_item_tax(_player_controller, _last_vm, "business",
		stable_id, target_bp, clear_override, _pending_tax)
	if bool(res.get("ok", false)):
		_show_feedback("", false)
		_refresh_inline_policy(_selected_row)
	else:
		_show_feedback("无法调整营业税：%s" % String(res.get("reason", "条件不满足")), true)


func _on_map_sites_pressed() -> void:
	if _last_vm == null or _selected_row.is_empty():
		return
	var cells := InlinePolicy.find_building_operating_cells(
		_last_vm, int(_selected_row.get("id", -1)), String(_selected_row.get("stable_id", "")))
	if cells.is_empty():
		_show_feedback("当前范围内未找到该建筑在营地块。", true)
		return
	target_cells_requested.emit(cells)
	_show_feedback("已在左侧地图高亮 %d 处在营地块。" % cells.size(), false)


func _on_ignite_build_pressed() -> void:
	if _last_vm == null or _player_controller == null or _selected_row.is_empty() or _quote_loading:
		return
	var type_id := int(_selected_row.get("id", -1))
	var stable_id := String(_selected_row.get("stable_id", ""))
	var request := _quote_request
	var eval := InlinePolicy.evaluate_construction_sites(_last_vm, type_id)
	var was_pending := bool(eval.get("pending", false))
	if was_pending:
		_quote_loading = true
		_show_feedback("正在等待建造报价…", false)
		while eval.get("pending", false):
			if not is_inside_tree() or not is_visible_in_tree():
				_disarm_build(true)
				return
			await get_tree().process_frame
			if request != _quote_request: return
			if not is_visible_in_tree() or _last_vm == null or int(_selected_row.get("id", -1)) != type_id:
				_disarm_build(true)
				return
			eval = InlinePolicy.evaluate_construction_sites(_last_vm, type_id)
		_quote_loading = false
	if not bool(eval.get("ok", false)):
		_disarm_build(false)
		_show_feedback("当前无法国库建造。%s" % String(eval.get("reason", "条件不满足")), true)
		return
	var cash_cost := float(eval.cash_cost)
	if not was_pending and _armed_build_type == type_id and _armed_build_cell == int(eval.best_cell) \
			and _armed_build_cell >= 0 and not stable_id.is_empty() and _armed_build_cost == cash_cost:
		var target_cell := _armed_build_cell
		_disarm_build(false)
		var res: Dictionary = _player_controller.request_command(
			PlayerController.COMMAND_CONSTRUCTION_BUILD,
			{"cell_idx": target_cell, "building_id": StringName(stable_id),
			"ownership_policy": &"treasury_sponsored_private"})
		if bool(res.get("ok", false)):
			_show_feedback("", false)
		else:
			_show_feedback("无法建造：%s" % String(res.get("message", res.get("reason", "条件不满足"))), true)
		_refresh_inline_policy(_selected_row)
		return
	var eligible: PackedInt32Array = eval.get("eligible_cells", PackedInt32Array())
	var changed := _armed_build_cell >= 0
	_armed_build_cost = cash_cost
	_armed_build_type = type_id
	_armed_build_cell = int(eval.get("best_cell", -1))
	_armed_build_name = String(eval.get("best_cell_name", "地块 #%d" % _armed_build_cell))
	if not eligible.is_empty():
		target_cells_requested.emit(eligible)
	var cost_txt := " · 需国库现金 %s" % money(cash_cost) if cash_cost > 0.0 else ""
	_show_feedback("%s地图已标出 %d 处可建地块。再次点击将在 %s 建造%s。" % [
		"报价已更新。" if changed else "", eligible.size(), _armed_build_name, cost_txt], false)
	_refresh_inline_policy(_selected_row)


func _disarm_build(hide_note: bool) -> void:
	_quote_request += 1
	_quote_loading = false
	_armed_build_type = -1
	_armed_build_cell = -1
	_armed_build_name = ""
	if hide_note and _inline_feedback != null:
		_inline_feedback.visible = false
	if _btn_ignite_build != null:
		_btn_ignite_build.text = "选址建造"


func _show_feedback(msg: String, is_warn: bool) -> void:
	if _inline_feedback == null:
		return
	_inline_feedback.visible = not msg.is_empty()
	_inline_feedback.text = msg
	_inline_feedback.theme_type_variation = &"PKDangerText" if is_warn else &"PKDossierCaption"


static func diagnose(row: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if float(row.suspended) > 0.0:
		lines.append("· %d 座因亏损停业" % int(row.suspended))
	if bool(row.get("is_service", false)) and float(row.revenue) <= 0.0:
		lines.append("· 按商业服务池分配收益，不记实物营业收入")
	elif float(row.profit) < 0.0:
		lines.append("· 营收不抵成本，每日亏损 %s" % money(-float(row.profit)))
	if float(row.units) > 0.0 and not bool(row.get("is_service", false)) and float(row.utilization) < 0.6:
		lines.append("· 产能利用仅 %s" % percent(float(row.utilization)))
	if float(row.jobs_required) > 0.0 and float(row.fill_rate) < 0.9:
		lines.append("· 岗位空缺 %s，劳动力不足" % percent(1.0 - float(row.fill_rate)))
	if float(row.arrears_rate) > 0.0:
		lines.append("· 欠薪 %s，资金周转困难" % percent(float(row.arrears_rate)))
	if float(row.discard_rate) > 0.05:
		lines.append("· %s 的产出因卖不出去被丢弃" % percent(float(row.discard_rate)))
	if String(row.blocker) == "不足以覆盖业主生计":
		lines.append("· 注：账面利润未扣业主生计，投资准入须先覆盖业主生活成本")
	var category := String(row.blocker_category)
	if not category.is_empty():
		var meta: Dictionary = EconomyDossierViewModel.BOTTLENECK_META.get(category, {})
		lines.append("· 扩产受阻：%s（%s）" % [row.blocker, meta.get("advice", "")])
	if lines.is_empty():
		lines.append("· 运营正常")
	return lines


func _on_row_selected(id) -> void:
	clear_technology_focus()
	_selected = int(id)
	navigate_requested.emit(chapter_id, {})


func _apply_narrow() -> void:
	_detail_grid.columns = 1 if _narrow else 3
	if _invest != null:
		_invest.set_narrow(_narrow, _layout_width)
