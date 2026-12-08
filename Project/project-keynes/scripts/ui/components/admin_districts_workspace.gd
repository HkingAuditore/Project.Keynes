class_name AdminDistrictsWorkspace
extends VBoxContainer

## 「政务 → 行政区划」剪纸手绘档案与地图停靠规划工作区：
## - 顶栏 4 张 KPI 卡：区划名额、辐射范围、归区率、国家日税；
## - 地图规划新治所模式：停靠侧边并自动切出行政区划图，悬停地图实时预览覆盖范围与收益，单击落印；
## - 左栏：可复用节点池的区划纸片卡（区划色带 + 纸贴图标 + 状态签），快进不重建；
## - 右栏：选中区划详单（6 KPI、5 税种纸签卡、自然资源、产业与市场、辖区聚落），高危操作二次确认。

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const Cards = preload("res://scripts/ui/components/admin_districts_cards.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const WATER_LABELS := ["仅陆运", "内河航运", "近海航运", "远洋航运"]
const UNCOVERED_ID := -100

signal locate_cell_requested(cell_idx: int)
signal target_cells_requested(cells: PackedInt32Array)
signal undock_requested()
signal open_district_tax_requested(district_id: int, tax_page: String)
signal open_district_economy_requested(district_id: int, center_cell: int, chapter: String)
signal district_planning_toggled(active: bool)

var _player_controller = null
var _model: Dictionary = {}
var _dossier: Dictionary = {}
var _selected_id := 0
var _compact := false
var _docked := false
var _planning_active := false
var _last_signature := ""
var _armed_remove_id := -1
var _armed_reset_tax_id := -1
var _shortage_was_ref: Array = [false]

var _list_cards_by_id: Dictionary = {}
var _list_order: Array[int] = []
var _resource_row_pool: Array[HBoxContainer] = []
var _resource_more_ref: Array = [null]
var _industry_row_pool: Array[HBoxContainer] = []
var _industry_more_ref: Array = [null]
var _member_row_pool: Array[HBoxContainer] = []

@onready var _top_kpi_band: PanelContainer = %TopKpiBand
@onready var _top_kpi_row: GridContainer = %TopKpiRow
@onready var _top_kpi_count: DossierKpiCard = %TopKpiCount
@onready var _top_kpi_radius: DossierKpiCard = %TopKpiRadius
@onready var _top_kpi_coverage: DossierKpiCard = %TopKpiCoverage
@onready var _top_kpi_tax: DossierKpiCard = %TopKpiTax

@onready var _planning_wrapper: Control = %PlanningWrapper
@onready var _planning_banner: PanelContainer = %PlanningBanner
@onready var _plan_icon: IconBadge = %PlanIcon
@onready var _btn_exit_plan: Button = %BtnExitPlan
@onready var _plan_preview_title: Label = %PlanPreviewTitle
@onready var _plan_preview_meta: Label = %PlanPreviewMeta

@onready var _main_split: HBoxContainer = %MainSplit
@onready var _list_panel: PanelContainer = %ListPanel
@onready var _list_icon: IconBadge = %ListIcon
@onready var _list_count: Label = %ListCount
@onready var _btn_plan_new: Button = %BtnPlanNew
@onready var _district_list: VBoxContainer = %DistrictList

@onready var _detail_panel: PanelContainer = %DetailPanel
@onready var _detail_scroll: ScrollContainer = %DetailScroll
@onready var _detail_body: VBoxContainer = %DetailBody
@onready var _detail_swatch: ColorRect = %DetailSwatch
@onready var _detail_icon: IconBadge = %DetailIcon
@onready var _detail_title: Label = %DetailTitle
@onready var _detail_tag: Label = %DetailTag
@onready var _detail_meta: Label = %DetailMeta
@onready var _btn_edit_tax: Button = %BtnEditTax
@onready var _btn_economy_dossier: Button = %BtnEconomyDossier
@onready var _btn_locate: Button = %BtnLocate
@onready var _btn_highlight: Button = %BtnHighlight
@onready var _btn_remove: Button = %BtnRemove
@onready var _status_label: Label = %StatusLabel
@onready var _district_kpi_band: PanelContainer = %DistrictKpiBand
@onready var _district_kpi_row: GridContainer = %DistrictKpiRow
@onready var _kpi_pop: DossierKpiCard = %KpiPop
@onready var _kpi_gdp: DossierKpiCard = %KpiGdp
@onready var _kpi_sat: DossierKpiCard = %KpiSat
@onready var _kpi_tax: DossierKpiCard = %KpiTax
@onready var _kpi_jobs: DossierKpiCard = %KpiJobs
@onready var _kpi_biz: DossierKpiCard = %KpiBiz

@onready var _tax_card: PanelContainer = %TaxCard
@onready var _tax_icon: IconBadge = %TaxIcon
@onready var _tax_state_hint: Label = %TaxStateHint
@onready var _btn_reset_tax: Button = %BtnResetTax
@onready var _tax_grid: GridContainer = %TaxGrid
@onready var _tax_slots: Array[Button] = [%TaxSlot0, %TaxSlot1, %TaxSlot2, %TaxSlot3, %TaxSlot4]

@onready var _res_ind_split: GridContainer = %ResourceIndustrySplit
@onready var _resource_card: PanelContainer = %ResourceCard
@onready var _resource_icon: IconBadge = %ResourceIcon
@onready var _resource_count: Label = %ResourceCount
@onready var _resource_list: VBoxContainer = %ResourceList

@onready var _industry_card: PanelContainer = %IndustryCard
@onready var _industry_icon: IconBadge = %IndustryIcon
@onready var _btn_go_industry: Button = %BtnGoIndustry
@onready var _btn_go_market: Button = %BtnGoMarket
@onready var _sector_bar: DossierStackedBar = %SectorBar
@onready var _shortage_alert: Label = %ShortageAlert
@onready var _industry_list: VBoxContainer = %IndustryList

@onready var _roster_card: PanelContainer = %RosterCard
@onready var _roster_icon: IconBadge = %RosterIcon
@onready var _roster_summary: Label = %RosterSummary
@onready var _member_list: VBoxContainer = %MemberList


func _ready() -> void:
	_setup_static_icons()
	_setup_tax_slot_interiors()
	_btn_plan_new.pressed.connect(_on_plan_new_pressed)
	_btn_exit_plan.pressed.connect(func() -> void: set_planning_mode(false, true))
	_btn_edit_tax.pressed.connect(_on_edit_tax_pressed)
	_btn_economy_dossier.pressed.connect(_on_economy_dossier_pressed.bind("overview"))
	_btn_locate.pressed.connect(_on_locate_pressed)
	_btn_highlight.pressed.connect(_on_highlight_pressed)
	_btn_remove.pressed.connect(_on_remove_pressed)
	_btn_reset_tax.pressed.connect(_on_reset_tax_pressed)
	_btn_go_industry.pressed.connect(_on_economy_dossier_pressed.bind("industry"))
	_btn_go_market.pressed.connect(_on_economy_dossier_pressed.bind("market"))
	for btn in [_btn_plan_new, _btn_exit_plan, _btn_edit_tax, _btn_economy_dossier,
			_btn_locate, _btn_highlight, _btn_remove, _btn_reset_tax]:
		UIAnimation.bind_tactile_button(btn)
	for i in range(_tax_slots.size()):
		var page := String(AdminDistrictViewModelScript.TAX_KINDS[i].page)
		_tax_slots[i].pressed.connect(_on_tax_slot_pressed.bind(page))
		UIAnimation.bind_tactile_button(_tax_slots[i])
	visibility_changed.connect(_on_visibility_changed)
	TouchUI.watch(self)
	_apply_layout_mode()
	_sync_highlight_button()
	_sync_planning_chrome(false)
	if not _model.is_empty():
		_refresh_all(true)


func _setup_static_icons() -> void:
	_plan_icon.set_semantic(&"action.pin", UITokens.ACCENT)
	_list_icon.set_semantic(&"metric.territory", UITokens.ARCHIVE_INK)
	_tax_icon.set_semantic(&"tax.section", UITokens.ARCHIVE_INK)
	_resource_icon.set_semantic(&"hud.overlay.resources", UITokens.RESOURCE)
	_industry_icon.set_semantic(&"economy.building.factory", UITokens.ARCHIVE_INK)
	_roster_icon.set_semantic(&"family.workspace.people", UITokens.ARCHIVE_INK)
	IconButton.apply_with_text(_btn_plan_new, &"action.pin", "规划新治所", IconButton.SMALL,
		"停靠地图侧边并开启行政区划图，悬停任意己方陆地格实时预览辐射范围，单击落印设治所")
	IconButton.apply_with_text(_btn_edit_tax, &"tax.section", "调整区划税率", IconButton.SMALL,
		"跳转至「经济 → 税收」并锁定本行政区，精细编辑各税种与单项覆写")
	IconButton.apply_with_text(_btn_economy_dossier, &"country.economy", "经济档案", IconButton.SMALL,
		"跳转至「经济 → 总览」并锁定本行政区")
	IconButton.apply_with_text(_btn_locate, &"action.pin", "定位治所", IconButton.SMALL,
		"在地图上居中显示本区治所")


func _setup_tax_slot_interiors() -> void:
	for i in range(_tax_slots.size()):
		Cards.setup_tax_slot(_tax_slots[i])


func set_player_controller(controller) -> void:
	_player_controller = controller


func set_compact(compact: bool) -> void:
	_compact = compact
	if is_node_ready():
		_apply_layout_mode()


func set_docked_state(docked: bool) -> void:
	_docked = docked
	if not docked and _planning_active:
		_planning_active = false
		_sync_planning_chrome(true)
	if is_node_ready():
		_sync_highlight_button()


func set_planning_mode(active: bool, notify_host: bool = true) -> void:
	if _planning_active == active:
		return
	_planning_active = active
	_disarm_actions()
	if is_node_ready():
		_sync_planning_chrome(true)
		_sync_plan_button()
	if notify_host:
		district_planning_toggled.emit(_planning_active)


func is_planning_mode() -> bool:
	return _planning_active


func update_planning_preview(info: Dictionary) -> void:
	if not is_node_ready() or not _planning_active:
		return
	if info.is_empty():
		_plan_preview_title.text = "移动鼠标至地图上己方陆地格，实时预览辐射范围；单击即落印设立。"
		_plan_preview_meta.visible = false
		return
	var valid := bool(info.get("valid", false))
	var cell_name := String(info.get("name", "己方领土"))
	if valid:
		var covered := int(info.get("covered_count", 0))
		var newly := int(info.get("newly_covered_count", 0))
		var reassigned := int(info.get("reassigned_count", 0))
		var pop := float(info.get("covered_population", 0.0))
		_plan_preview_title.text = "落印选址：%s · 预计管辖 %d 格" % [cell_name, covered]
		var extra := " · 改划邻区 %d 格" % reassigned if reassigned > 0 else ""
		_plan_preview_meta.text = "新归区散地 %d 格%s · 覆盖人口 %s · 单击落印" % [
			newly, extra, UITokens.format_compact_number_cn(pop)]
		_plan_preview_meta.theme_type_variation = &"PKDossierCaption"
		_plan_preview_meta.visible = true
	else:
		_plan_preview_title.text = "%s — 无法在此设立治所" % cell_name
		_plan_preview_meta.text = String(info.get("reason", "请选择己方陆地地块"))
		_plan_preview_meta.theme_type_variation = &"PKDangerText"
		_plan_preview_meta.visible = true
	if _planning_wrapper.visible:
		_planning_wrapper.custom_minimum_size.y = _planning_banner.get_combined_minimum_size().y


func notify_planning_command_result(ok: bool, msg: String) -> void:
	_show_status(msg, not ok)
	if ok:
		var count := int(_dossier.get("district_count", 0))
		var limit := int(_dossier.get("district_limit", 1))
		if count + 1 >= limit:
			set_planning_mode(false, true)


func focus_initial_action() -> void:
	if not is_node_ready() or not is_visible_in_tree():
		return
	if _btn_plan_new != null and _btn_plan_new.visible and not _btn_plan_new.disabled:
		_btn_plan_new.grab_focus()
	elif _btn_edit_tax != null and _btn_edit_tax.visible:
		_btn_edit_tax.grab_focus()


func set_model(model: Dictionary) -> void:
	_model = model
	if is_node_ready():
		_refresh_all(false)


func refresh_model(model: Dictionary) -> void:
	set_model(model)


func select_district(district_id: int) -> void:
	if district_id > 0 or district_id == UNCOVERED_ID:
		var changed := district_id != _selected_id
		_selected_id = district_id
		_disarm_actions()
		if is_node_ready():
			_refresh_all(true)
			if changed:
				UIAnimation.fade_slide_in(_detail_body, Vector2(12.0, 0.0), UITokens.ANIM_FAST, 0.72)
			if _docked and not _planning_active:
				var cells := _selected_district_cells()
				if not cells.is_empty():
					target_cells_requested.emit(cells)


func selected_district_id() -> int:
	return _selected_id


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_disarm_actions()
		if _planning_active:
			set_planning_mode(false, true)


func _apply_layout_mode() -> void:
	var top_cols := 2 if _compact else 4
	var dist_cols := 2 if _compact else 3
	if _top_kpi_row != null:
		_top_kpi_row.columns = top_cols
	if _district_kpi_row != null:
		_district_kpi_row.columns = dist_cols
	if _tax_grid != null:
		_tax_grid.columns = 2 if _compact else 5
	if _res_ind_split != null:
		_res_ind_split.columns = 1 if _compact else 2
	if _list_panel != null:
		_list_panel.custom_minimum_size.x = 208.0 if _compact else 304.0
	var top_cards: Array[DossierKpiCard] = [_top_kpi_count, _top_kpi_radius, _top_kpi_coverage, _top_kpi_tax]
	for i in range(top_cards.size()):
		if top_cards[i] != null:
			top_cards[i].dense = _compact
			top_cards[i].show_divider = ((i + 1) % top_cols) != 0 and i < top_cards.size() - 1
	var dist_cards: Array[DossierKpiCard] = [_kpi_pop, _kpi_gdp, _kpi_sat, _kpi_tax, _kpi_jobs, _kpi_biz]
	for i in range(dist_cards.size()):
		if dist_cards[i] != null:
			dist_cards[i].dense = _compact
			dist_cards[i].show_divider = ((i + 1) % dist_cols) != 0 and i < dist_cards.size() - 1


func _sync_highlight_button() -> void:
	if _btn_highlight == null:
		return
	if _docked:
		_btn_highlight.text = "恢复全屏视图"
		_btn_highlight.theme_type_variation = &"PKPrimaryButton"
	else:
		_btn_highlight.text = "地图高亮辖区"
		_btn_highlight.theme_type_variation = &"PKTabButton"


func _sync_planning_chrome(animate: bool) -> void:
	if _planning_wrapper == null or _planning_banner == null:
		return
	if _detail_panel != null:
		_detail_panel.visible = not _planning_active
	if animate:
		UIAnimation.reveal_vertical(_planning_wrapper, _planning_banner, _planning_active)
	else:
		_planning_wrapper.visible = _planning_active
		_planning_wrapper.custom_minimum_size.y = _planning_banner.get_combined_minimum_size().y if _planning_active else 0.0
	if _planning_active:
		update_planning_preview({})


func _sync_plan_button() -> void:
	if _btn_plan_new == null:
		return
	var count := int(_dossier.get("district_count", 0))
	var limit := int(_dossier.get("district_limit", 1))
	var full := limit > 0 and count >= limit
	if _planning_active:
		_btn_plan_new.disabled = false
		_btn_plan_new.text = "退出选址规划"
		_btn_plan_new.theme_type_variation = &"PKTabButton"
	else:
		_btn_plan_new.disabled = full
		_btn_plan_new.text = "已达区划上限 (%d/%d)" % [count, limit] if full else "规划新治所 (%d/%d)" % [count, limit]
		_btn_plan_new.theme_type_variation = &"PKPrimaryButton"
		_btn_plan_new.tooltip_text = "推进时代或研究行政科技可提升区划名额上限" if full \
			else "停靠地图侧边并开启行政区划图，悬停己方陆地格实时预览覆盖范围，单击落印设治所"


func _resolve_dossier() -> Dictionary:
	var dossier = _model.get("districts_dossier", {})
	if dossier is Dictionary and bool((dossier as Dictionary).get("ok", false)):
		return dossier as Dictionary
	var politics = _model.get("politics", {})
	if politics is Dictionary:
		var nested = (politics as Dictionary).get("districts_dossier", {})
		if nested is Dictionary and bool((nested as Dictionary).get("ok", false)):
			return nested as Dictionary
	var raw = _model.get("districts", {})
	if not (raw is Dictionary and bool((raw as Dictionary).get("ok", false))):
		if politics is Dictionary and politics.get("districts", null) is Dictionary:
			raw = politics.get("districts", {})
	if not (raw is Dictionary and bool((raw as Dictionary).get("ok", false))):
		if _player_controller != null and _player_controller.has_method("get_country_districts_snapshot"):
			raw = _player_controller.get_country_districts_snapshot()
	if raw is Dictionary and bool((raw as Dictionary).get("ok", false)):
		return AdminDistrictViewModelScript.build(
			int(_model.get("country_handle", 0)), null, null, null,
			raw as Dictionary, _model.get("tax_policy", {}), _model.get("fiscal", {}),
			PackedStringArray())
	return {}


func _refresh_all(force: bool) -> void:
	_dossier = _resolve_dossier()
	if not bool(_dossier.get("ok", false)):
		_top_kpi_band.visible = false
		_detail_title.text = "行政区划暂不可用"
		_detail_tag.text = ""
		_detail_meta.text = String(_dossier.get("reason", "尚未载入已提交行政区划数据"))
		_district_kpi_band.visible = false
		_tax_card.visible = false
		_res_ind_split.visible = false
		_roster_card.visible = false
		return
	_top_kpi_band.visible = true
	var districts: Array = _dossier.get("districts", [])
	var uncovered: Dictionary = _dossier.get("uncovered", {})
	var uncovered_count := int(uncovered.get("cell_count", 0))

	var valid_selection := (_selected_id == UNCOVERED_ID and uncovered_count > 0)
	if not valid_selection:
		for d in districts:
			if int((d as Dictionary).get("district_id", 0)) == _selected_id:
				valid_selection = true
				break
	if not valid_selection and not districts.is_empty():
		_selected_id = int((districts[0] as Dictionary).get("district_id", 0))

	var sig := _compute_signature(districts, uncovered_count)
	if not force and sig == _last_signature:
		return
	_last_signature = sig

	_sync_plan_button()
	_render_top_kpis()
	_render_district_list(districts, uncovered)
	_render_selected_detail(districts, uncovered)


func _compute_signature(districts: Array, uncovered_count: int) -> String:
	var parts := PackedStringArray([
		str(_selected_id), str(int(_docked)), str(int(_planning_active)),
		str(int(_dossier.get("district_limit", 0))),
		str(int(_dossier.get("district_radius_cost", 0))),
		str(int(_dossier.get("total_owned_land_cells", 0))),
		str(uncovered_count),
		str(int(round(float(_dossier.get("total_collected_daily", 0.0)) * 10.0))),
	])
	for raw in districts:
		var d: Dictionary = raw
		var ts: Dictionary = d.get("tax_summary", {})
		parts.append("%d:%d:%d:%d:%d:%d" % [
			int(d.get("district_id", 0)),
			int(d.get("cell_count", 0)),
			int(round(float(d.get("population", 0.0)))),
			int(round(float(d.get("daily_income", 0.0)) * 10.0)),
			int(bool(d.get("has_custom_tax", false))),
			int(ts.get("override_count", 0)) + int(ts.get("custom_default_count", 0)) * 100,
		])
	return "|".join(parts)


func _render_top_kpis() -> void:
	var count := int(_dossier.get("district_count", 0))
	var limit := int(_dossier.get("district_limit", 1))
	var radius := int(_dossier.get("district_radius_cost", 45))
	var water_cap := clampi(int(_dossier.get("water_capability", 0)), 0, WATER_LABELS.size() - 1)
	var covered := int(_dossier.get("covered_cell_count", 0))
	var total := int(_dossier.get("total_owned_land_cells", 0))
	var uncovered := int(_dossier.get("uncovered_cell_count", 0))
	var cov_ratio := float(_dossier.get("coverage_ratio", 0.0))
	var custom_cnt := int(_dossier.get("custom_tax_district_count", 0))
	var daily_tax := float(_dossier.get("total_collected_daily", 0.0))

	_top_kpi_count.set_metric({
		"id": "dist_count", "title": "已设行政区", "icon": &"metric.territory",
		"kind": "text", "text": "%d / %d" % [count, limit],
		"caption": "剩余 %d 个名额" % maxi(0, limit - count) if count < limit else "名额已满 · 随时代提升",
	})
	_top_kpi_radius.set_metric({
		"id": "dist_radius", "title": "辐射半径", "icon": &"metric.trade",
		"kind": "text", "text": "%.1f 格" % (float(radius) / 10.0),
		"caption": "平原折算 · %s" % WATER_LABELS[water_cap],
	})
	_top_kpi_coverage.set_metric({
		"id": "dist_cov", "title": "领土归区率", "icon": &"summary.overview",
		"kind": "text", "text": "%d%%" % int(round(cov_ratio * 100.0)),
		"caption": "归区 %d / %d 格 · 散地 %d" % [covered, total, uncovered],
		"tone": "warn" if uncovered > 0 else "",
	})
	_top_kpi_tax.set_metric({
		"id": "dist_tax", "title": "全国日税", "icon": &"tax.section",
		"kind": "money", "value": daily_tax, "decimals": 1,
		"caption": "%d / %d 区启用特化税" % [custom_cnt, count],
	})


func _render_district_list(districts: Array, uncovered: Dictionary) -> void:
	_list_count.text = "%d 区" % districts.size()
	var wanted_order: Array[int] = []
	for raw in districts:
		wanted_order.append(int((raw as Dictionary).get("district_id", 0)))
	var unc_count := int(uncovered.get("cell_count", 0))
	if unc_count > 0:
		wanted_order.append(UNCOVERED_ID)

	# 仅当区划列表成员变化时增删节点，日常数值更新原地补丁，避免快进时按钮失焦或跳动。
	if wanted_order != _list_order:
		for old_id in _list_cards_by_id.keys():
			if not wanted_order.has(int(old_id)):
				var dead: Control = _list_cards_by_id[old_id]
				_district_list.remove_child(dead)
				dead.queue_free()
				_list_cards_by_id.erase(old_id)
		for idx in range(wanted_order.size()):
			var id_val := wanted_order[idx]
			if not _list_cards_by_id.has(id_val):
				var card := _create_list_card(id_val)
				_district_list.add_child(card)
				_list_cards_by_id[id_val] = card
			_district_list.move_child(_list_cards_by_id[id_val], idx)
		_list_order = wanted_order

	for raw in districts:
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		var card: Button = _list_cards_by_id.get(did, null)
		if card == null:
			continue
		var is_cap := bool(d.get("is_capital", false))
		var has_custom := bool(d.get("has_custom_tax", false))
		var tag := "首都 · 特化税" if (is_cap and has_custom) else ("首都" if is_cap else ("特化税" if has_custom else ""))
		var swatch: Color = d.get("color", UITokens.ACCENT)
		var sub := "%d 格 · 人口 %s · 满意 %d%%" % [
			int(d.get("cell_count", 0)),
			UITokens.format_compact_number_cn(float(d.get("population", 0.0))),
			int(round(float(d.get("satisfaction", 0.0)) * 100.0)),
		]
		_patch_list_card(card, String(d.get("name", "行政区")), tag, sub, swatch,
			&"action.pin" if is_cap else (&"tax.section" if has_custom else &"metric.territory"),
			did == _selected_id)

	if unc_count > 0:
		var ucard: Button = _list_cards_by_id.get(UNCOVERED_ID, null)
		if ucard != null:
			var sub := "%d 格 · 人口 %s · 单格市场" % [
				unc_count,
				UITokens.format_compact_number_cn(float(uncovered.get("population", 0.0))),
			]
			_patch_list_card(ucard, "独立散地", "未归区", sub, UITokens.ARCHIVE_INK_MUTED,
				&"summary.overview", _selected_id == UNCOVERED_ID)


func _create_list_card(id_val: int) -> Button:
	return Cards.create_list_card(func() -> void: select_district(id_val))


func _patch_list_card(btn: Button, title_text: String, badge_text: String, sub_text: String,
		swatch_color: Color, icon_key: StringName, selected: bool) -> void:
	Cards.patch_list_card(btn, title_text, badge_text, sub_text, swatch_color, icon_key, selected)


func _render_selected_detail(districts: Array, uncovered: Dictionary) -> void:
	if _selected_id == UNCOVERED_ID:
		_render_uncovered_detail(uncovered)
		return
	var entry := _find_district(districts, _selected_id)
	if entry.is_empty():
		return

	var is_cap := bool(entry.get("is_capital", false))
	var has_custom := bool(entry.get("has_custom_tax", false))
	var swatch: Color = entry.get("color", UITokens.ACCENT)
	var tax_summary: Dictionary = entry.get("tax_summary", {})
	var ov_count := int(tax_summary.get("override_count", 0))
	var cdef_count := int(tax_summary.get("custom_default_count", 0))

	_detail_swatch.color = swatch
	_detail_icon.set_semantic(&"action.pin" if is_cap else &"metric.territory", swatch)
	_detail_title.text = String(entry.get("name", "行政区"))
	_detail_tag.text = "首都直辖" if is_cap else ("特化税区" if has_custom else "常规行政区")
	_detail_meta.text = "治所 %s · 管辖 %d 格（占全国 %d%%，含 %d 处聚落）· 共同市场内零运费流通" % [
		String(entry.get("center_name", "")),
		int(entry.get("cell_count", 0)),
		int(round(float(entry.get("coverage_share", 0.0)) * 100.0)),
		int(entry.get("settled_count", 0)),
	]

	_btn_edit_tax.visible = true
	_btn_economy_dossier.visible = true
	_btn_locate.visible = int(entry.get("center_cell", -1)) >= 0
	_btn_highlight.visible = not (entry.get("cells", PackedInt32Array()) as PackedInt32Array).is_empty()
	_btn_remove.visible = not is_cap
	_sync_remove_button()
	_tax_card.visible = true
	_district_kpi_band.visible = true
	_sync_highlight_button()

	# 6 District KPIs
	var pop := float(entry.get("population", 0.0))
	var daily_inc := float(entry.get("daily_income", 0.0))
	var annual_gdp := float(entry.get("annual_gdp", 0.0))
	var per_cap := float(entry.get("per_capita_income", 0.0))
	var sat := float(entry.get("satisfaction", 0.0))
	var surv := float(entry.get("survival", 0.0))
	var inc_share := float(entry.get("income_share", 0.0))
	var filled := float(entry.get("jobs_filled", 0.0))
	var req := float(entry.get("jobs_required", 0.0))
	var unemp := float(entry.get("unemployed", 0.0))
	var bcnt := float(entry.get("building_count", 0.0))
	var inact := float(entry.get("inactive_buildings", 0.0))
	var profit := float(entry.get("daily_profit", 0.0))

	_kpi_pop.set_metric({
		"id": "pop", "title": "区划人口", "icon": &"family.workspace.people",
		"kind": "count", "value": pop,
		"caption": "%d 处定居点" % int(entry.get("settled_count", 0)),
	})
	_kpi_gdp.set_metric({
		"id": "gdp", "title": "估算年 GDP", "icon": &"metric.treasury",
		"kind": "money", "value": annual_gdp, "decimals": 0,
		"caption": "日产 %s · 人均 %.2f" % [UITokens.format_compact_number_cn(daily_inc), per_cap],
	})
	_kpi_sat.set_metric({
		"id": "sat", "title": "民众满意度", "icon": &"population.heart",
		"kind": "text", "text": "%d%%" % int(round(sat * 100.0)),
		"caption": "生存满足 %d%%" % int(round(surv * 100.0)),
		"tone": "risk" if sat < 0.45 else ("warn" if sat < 0.65 else ""),
	})
	_kpi_tax.set_metric({
		"id": "share", "title": "全国产值占比", "icon": &"tax.section",
		"kind": "text", "text": "%d%%" % int(round(inc_share * 100.0)),
		"caption": "%d 税种特化 · %d 覆写" % [cdef_count, ov_count] if has_custom else "沿用全国默认税制",
	})
	var fill_pct := int(round((filled / maxf(1.0, req)) * 100.0)) if req > 0.0 else 100
	_kpi_jobs.set_metric({
		"id": "jobs", "title": "岗位填充", "icon": &"population.profession.worker",
		"kind": "text", "text": "%d%%" % fill_pct,
		"caption": "在岗 %s / %s · 失业 %s" % [
			UITokens.format_compact_number_cn(filled),
			UITokens.format_compact_number_cn(req),
			UITokens.format_compact_number_cn(unemp),
		],
	})
	_kpi_biz.set_metric({
		"id": "biz", "title": "企业日利润", "icon": &"economy.building.factory",
		"kind": "money", "value": profit, "decimals": 1,
		"caption": "活跃 %d / %d 座" % [int(round(bcnt - inact)), int(round(bcnt))],
		"tone": "risk" if profit < 0.0 else ("warn" if inact > 0.0 else ""),
	})

	_tax_state_hint.text = (
		"本区特化税制（%d 项默认改写 · %d 项覆写）" % [cdef_count, ov_count]
		if has_custom else "沿用全国默认 · 点击任意税种定制")
	_btn_reset_tax.visible = has_custom
	_sync_reset_tax_button()
	Cards.patch_tax_slots(_tax_slots, tax_summary.get("kinds", []))

	var has_res := Cards.render_resources(_resource_card, _resource_count, _resource_list,
		_resource_row_pool, _resource_more_ref, entry.get("resources", []), int(entry.get("total_resource_count", 0)))
	var has_ind := Cards.render_industries(_industry_card, _sector_bar, _shortage_alert, _industry_list,
		_industry_row_pool, _industry_more_ref, _shortage_was_ref, entry)
	_res_ind_split.visible = has_res or has_ind
	Cards.render_members(_roster_card, _roster_summary, _member_list, _member_row_pool,
		entry.get("members", []), int(entry.get("settled_count", 0)), int(entry.get("unsettled_count", 0)),
		int(entry.get("district_id", 0)),
		func(did: int, cell: int) -> void: open_district_economy_requested.emit(did, cell, "overview"),
		func(cell: int) -> void: locate_cell_requested.emit(cell))


func _render_uncovered_detail(uncovered: Dictionary) -> void:
	var cnt := int(uncovered.get("cell_count", 0))
	var settled := int(uncovered.get("settled_count", 0))
	_detail_swatch.color = UITokens.ARCHIVE_INK_MUTED
	_detail_icon.set_semantic(&"summary.overview", UITokens.ARCHIVE_INK_MUTED)
	_detail_title.text = "独立散地"
	_detail_tag.text = "单格本地市场"
	_detail_meta.text = "共 %d 格不在任何治所辐射内（含 %d 处聚落），各自作为独立市场并沿用全国税制；点击左侧「规划新治所」可归并成区。" % [cnt, settled]
	_btn_edit_tax.visible = false
	_btn_economy_dossier.visible = false
	_btn_locate.visible = false
	_btn_highlight.visible = cnt > 0
	_btn_remove.visible = false
	_district_kpi_band.visible = false
	_tax_card.visible = false
	_industry_card.visible = false
	_sync_highlight_button()
	var has_res := Cards.render_resources(_resource_card, _resource_count, _resource_list,
		_resource_row_pool, _resource_more_ref, uncovered.get("resources", []), int(uncovered.get("total_resource_count", 0)))
	_res_ind_split.visible = has_res
	Cards.render_members(_roster_card, _roster_summary, _member_list, _member_row_pool,
		uncovered.get("members", []), settled, maxi(0, cnt - settled), -1,
		func(did: int, cell: int) -> void: open_district_economy_requested.emit(did, cell, "overview"),
		func(cell: int) -> void: locate_cell_requested.emit(cell))


func _find_district(districts: Array, did: int) -> Dictionary:
	for raw in districts:
		if raw is Dictionary and int((raw as Dictionary).get("district_id", 0)) == did:
			return raw as Dictionary
	return {}


func _current_district() -> Dictionary:
	return _find_district(_dossier.get("districts", []), _selected_id)


func _on_plan_new_pressed() -> void:
	set_planning_mode(not _planning_active, true)


func _on_edit_tax_pressed() -> void:
	if _selected_id > 0:
		open_district_tax_requested.emit(_selected_id, "income")


func _on_tax_slot_pressed(tax_page: String) -> void:
	if _selected_id > 0:
		open_district_tax_requested.emit(_selected_id, tax_page)


func _on_economy_dossier_pressed(chapter: String) -> void:
	var entry := _current_district()
	if not entry.is_empty():
		open_district_economy_requested.emit(
			int(entry.get("district_id", 0)), int(entry.get("center_cell", -1)), chapter)


func _on_locate_pressed() -> void:
	var entry := _current_district()
	var center := int(entry.get("center_cell", -1))
	if center >= 0:
		locate_cell_requested.emit(center)


func _selected_district_cells() -> PackedInt32Array:
	if _selected_id == UNCOVERED_ID:
		return (_dossier.get("uncovered", {}) as Dictionary).get("cells", PackedInt32Array())
	return _current_district().get("cells", PackedInt32Array())


func _on_highlight_pressed() -> void:
	if _docked:
		if _planning_active:
			set_planning_mode(false, true)
		undock_requested.emit()
		return
	var cells := _selected_district_cells()
	if not cells.is_empty():
		target_cells_requested.emit(cells)


func _on_remove_pressed() -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	var entry := _current_district()
	if entry.is_empty() or bool(entry.get("is_capital", false)):
		return
	if _armed_remove_id != _selected_id:
		_armed_remove_id = _selected_id
		_sync_remove_button()
		_show_status("再次点击确认撤销「%s」：管辖的 %d 格将就近并入邻区或退回独立散地。" % [
			String(entry.get("name", "该区划")), int(entry.get("cell_count", 0))], false)
		return
	_armed_remove_id = -1
	_sync_remove_button()
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.remove", {"district_id": _selected_id})
	_show_status("已提交撤销区划指令，次日生效。" if bool(res.get("ok", false))
		else "撤销失败：%s" % String(res.get("reason", "未知原因")), not bool(res.get("ok", false)))


func _on_reset_tax_pressed() -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	if _armed_reset_tax_id != _selected_id:
		_armed_reset_tax_id = _selected_id
		_sync_reset_tax_button()
		_show_status("再次点击确认清除本区全部特化税率与覆写，恢复沿用全国默认税制。", false)
		return
	_armed_reset_tax_id = -1
	_sync_reset_tax_button()
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.tax.clear_policy", {"district_id": _selected_id})
	_show_status("已提交重置区划税率指令，次日起沿用全国默认税制。" if bool(res.get("ok", false))
		else "重置失败：%s" % String(res.get("reason", "未知原因")), not bool(res.get("ok", false)))


func _disarm_actions() -> void:
	_armed_remove_id = -1
	_armed_reset_tax_id = -1
	_sync_remove_button()
	_sync_reset_tax_button()


func _sync_remove_button() -> void:
	if _btn_remove == null:
		return
	if _armed_remove_id == _selected_id and _selected_id > 0:
		_btn_remove.text = "确认撤销？"
		_btn_remove.theme_type_variation = &"PKPrimaryButton"
	else:
		_btn_remove.text = "撤销区划"
		_btn_remove.theme_type_variation = &"PKTabButton"


func _sync_reset_tax_button() -> void:
	if _btn_reset_tax == null:
		return
	_btn_reset_tax.text = "确认重置？" if (_armed_reset_tax_id == _selected_id and _selected_id > 0) else "重置为全国默认"


func _show_status(msg: String, is_error: bool = false) -> void:
	if _status_label == null:
		return
	_status_label.text = msg
	_status_label.theme_type_variation = &"PKDangerText" if is_error else &"PKDossierCaption"
	var was_visible := _status_label.visible
	_status_label.visible = not msg.is_empty()
	if _status_label.visible and not was_visible:
		UIAnimation.fade_slide_in(_status_label, Vector2(0.0, -4.0), UITokens.ANIM_FAST, 0.5)
