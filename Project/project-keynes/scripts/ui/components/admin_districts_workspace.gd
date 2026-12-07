class_name AdminDistrictsWorkspace
extends VBoxContainer

## 「政务 → 行政区划」羊皮纸档案工作区：
## - 顶栏 4 张 KPI 卡片：区划名额、通行半径 N、领土覆盖率、财政与特化区划概览；
## - 左栏：区划名录（含首都、各区与未覆盖散地），展示人口、GDP、满意度、特化税徽章；
## - 右栏：选中区划详单（6 张核心 KPI、5 税种摘要卡、自然资源储量、产业链与市场动态、
##   辖区城市与地块名录），支持一键跳转「经济 → 税收（锁定本区精细调税）」与「经济档案」，
##   并支持双态「地图高亮辖区 / 恢复全屏视图」。

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const WATER_LABELS := ["仅陆运", "内河航运", "近海航运", "远洋航运"]
const UNCOVERED_ID := -100

signal locate_cell_requested(cell_idx: int)
signal target_cells_requested(cells: PackedInt32Array)
signal undock_requested()
signal open_district_tax_requested(district_id: int, tax_page: String)
signal open_district_economy_requested(district_id: int, center_cell: int, chapter: String)

var _player_controller = null
var _model: Dictionary = {}
var _dossier: Dictionary = {}
var _selected_id := 0
var _compact := false
var _docked := false
var _last_signature := ""

@onready var _top_kpi_row: GridContainer = %TopKpiRow
@onready var _top_kpi_count: DossierKpiCard = %TopKpiCount
@onready var _top_kpi_radius: DossierKpiCard = %TopKpiRadius
@onready var _top_kpi_coverage: DossierKpiCard = %TopKpiCoverage
@onready var _top_kpi_tax: DossierKpiCard = %TopKpiTax
@onready var _main_split: HBoxContainer = %MainSplit
@onready var _list_panel: PanelContainer = %ListPanel
@onready var _list_count: Label = %ListCount
@onready var _district_list: VBoxContainer = %DistrictList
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
@onready var _tax_state_hint: Label = %TaxStateHint
@onready var _btn_reset_tax: Button = %BtnResetTax
@onready var _tax_grid: GridContainer = %TaxGrid
@onready var _tax_slots: Array[Button] = [%TaxSlot0, %TaxSlot1, %TaxSlot2, %TaxSlot3, %TaxSlot4]
@onready var _res_ind_split: HBoxContainer = %ResourceIndustrySplit
@onready var _resource_count: Label = %ResourceCount
@onready var _resource_list: VBoxContainer = %ResourceList
@onready var _industry_card: PanelContainer = %IndustryCard
@onready var _btn_go_industry: Button = %BtnGoIndustry
@onready var _btn_go_market: Button = %BtnGoMarket
@onready var _sector_bar: DossierStackedBar = %SectorBar
@onready var _shortage_alert: Label = %ShortageAlert
@onready var _industry_list: VBoxContainer = %IndustryList
@onready var _roster_summary: Label = %RosterSummary
@onready var _member_list: VBoxContainer = %MemberList


func _ready() -> void:
	_btn_edit_tax.pressed.connect(_on_edit_tax_pressed)
	_btn_economy_dossier.pressed.connect(_on_economy_dossier_pressed.bind("overview"))
	_btn_locate.pressed.connect(_on_locate_pressed)
	_btn_highlight.pressed.connect(_on_highlight_pressed)
	_btn_remove.pressed.connect(_on_remove_pressed)
	_btn_reset_tax.pressed.connect(_on_reset_tax_pressed)
	_btn_go_industry.pressed.connect(_on_economy_dossier_pressed.bind("industry"))
	_btn_go_market.pressed.connect(_on_economy_dossier_pressed.bind("market"))
	for i in range(_tax_slots.size()):
		var page := String(AdminDistrictViewModelScript.TAX_KINDS[i].page)
		_tax_slots[i].pressed.connect(_on_tax_slot_pressed.bind(page))
	for card in [_top_kpi_count, _top_kpi_radius, _top_kpi_coverage, _top_kpi_tax,
			_kpi_pop, _kpi_gdp, _kpi_sat, _kpi_tax, _kpi_jobs, _kpi_biz]:
		if card != null:
			card.dense = false
	_apply_layout_mode()
	_sync_highlight_button()
	if not _model.is_empty():
		_refresh_all(true)


func set_player_controller(controller) -> void:
	_player_controller = controller


func set_compact(compact: bool) -> void:
	_compact = compact
	if is_node_ready():
		_apply_layout_mode()


func set_docked_state(docked: bool) -> void:
	_docked = docked
	if is_node_ready():
		_sync_highlight_button()


func set_model(model: Dictionary) -> void:
	_model = model
	if is_node_ready():
		_refresh_all(false)


func refresh_model(model: Dictionary) -> void:
	set_model(model)


func select_district(district_id: int) -> void:
	if district_id > 0 or district_id == UNCOVERED_ID:
		_selected_id = district_id
		if is_node_ready():
			_refresh_all(true)


func selected_district_id() -> int:
	return _selected_id


func _apply_layout_mode() -> void:
	if _top_kpi_row != null:
		_top_kpi_row.columns = 2 if _compact else 4
	if _district_kpi_row != null:
		_district_kpi_row.columns = 2 if _compact else 3
	if _tax_grid != null:
		_tax_grid.columns = 2 if _compact else 5
	if _list_panel != null:
		_list_panel.custom_minimum_size.x = 200.0 if _compact else 288.0
	for card in [_top_kpi_count, _top_kpi_radius, _top_kpi_coverage, _top_kpi_tax,
			_kpi_pop, _kpi_gdp, _kpi_sat, _kpi_tax, _kpi_jobs, _kpi_biz]:
		if card != null:
			card.dense = _compact


func _sync_highlight_button() -> void:
	if _btn_highlight == null:
		return
	if _docked:
		_btn_highlight.text = "恢复全屏视图"
		_btn_highlight.theme_type_variation = &"PKPrimaryButton"
	else:
		_btn_highlight.text = "地图高亮辖区"
		_btn_highlight.theme_type_variation = &"PKTabButton"


func _resolve_dossier() -> Dictionary:
	var dossier = _model.get("districts_dossier", {})
	if dossier is Dictionary and bool((dossier as Dictionary).get("ok", false)):
		return dossier as Dictionary
	var politics = _model.get("politics", {})
	if politics is Dictionary:
		var nested = (politics as Dictionary).get("districts_dossier", {})
		if nested is Dictionary and bool((nested as Dictionary).get("ok", false)):
			return nested as Dictionary
	# Fallback for tests or partial models providing only raw districts snapshot.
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
		_detail_title.text = "行政区划暂不可用"
		_detail_tag.text = ""
		_detail_meta.text = String(_dossier.get("reason", "尚未载入已提交行政区划数据"))
		return
	var districts: Array = _dossier.get("districts", [])
	var uncovered: Dictionary = _dossier.get("uncovered", {})
	var uncovered_count := int(uncovered.get("cell_count", 0))

	# Validate selected id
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

	_render_top_kpis()
	_render_district_list(districts, uncovered)
	_render_selected_detail(districts, uncovered)


func _compute_signature(districts: Array, uncovered_count: int) -> String:
	var parts := PackedStringArray([
		str(_selected_id), str(int(_docked)),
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
	var radius := int(_dossier.get("district_radius_cost", 15))
	var water_cap := clampi(int(_dossier.get("water_capability", 0)), 0, WATER_LABELS.size() - 1)
	var covered := int(_dossier.get("covered_cell_count", 0))
	var total := int(_dossier.get("total_owned_land_cells", 0))
	var uncovered := int(_dossier.get("uncovered_cell_count", 0))
	var cov_ratio := float(_dossier.get("coverage_ratio", 0.0))
	var custom_cnt := int(_dossier.get("custom_tax_district_count", 0))
	var daily_tax := float(_dossier.get("total_collected_daily", 0.0))

	_top_kpi_count.show_divider = false
	_top_kpi_count.set_metric({
		"id": "dist_count", "title": "已设行政区", "icon": &"metric.territory",
		"text": "%d / %d" % [count, limit],
		"caption": "受时代与科技上限约束",
	})
	_top_kpi_radius.set_metric({
		"id": "dist_radius", "title": "行政辐射半径", "icon": &"metric.trade",
		"text": "N = %d" % radius,
		"caption": "约 %.1f 平原格 · %s" % [float(radius) / 10.0, WATER_LABELS[water_cap]],
	})
	_top_kpi_coverage.set_metric({
		"id": "dist_cov", "title": "领土归区率", "icon": &"summary.overview",
		"text": "%d%%" % int(round(cov_ratio * 100.0)),
		"caption": "已归区 %d / %d 格 · 散地 %d 格" % [covered, total, uncovered],
		"tone": "warn" if uncovered > 0 else "",
	})
	_top_kpi_tax.set_metric({
		"id": "dist_tax", "title": "国家日税 / 特化区", "icon": &"tax.section",
		"kind": "money", "value": daily_tax, "decimals": 1,
		"caption": "%d / %d 个区划启用特化税率" % [custom_cnt, count],
	})


func _render_district_list(districts: Array, uncovered: Dictionary) -> void:
	_clear_children(_district_list)
	_list_count.text = "%d 个区划" % districts.size()
	for raw in districts:
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		var is_cap := bool(d.get("is_capital", false))
		var has_custom := bool(d.get("has_custom_tax", false))
		var selected := (did == _selected_id)
		var badge := "[首都]" if is_cap else ("特化税" if has_custom else "默认税")
		if is_cap and has_custom:
			badge = "[首都·特化税]"
		var line1 := "%s  %s" % [String(d.get("name", "行政区")), badge]
		var line2 := "治所 %s · %d 格 · 人口 %s · 年GDP %s · 满意 %d%%" % [
			String(d.get("center_name", "")),
			int(d.get("cell_count", 0)),
			UITokens.format_compact_number_cn(float(d.get("population", 0.0))),
			UITokens.format_compact_number_cn(float(d.get("annual_gdp", 0.0))),
			int(round(float(d.get("satisfaction", 0.0)) * 100.0)),
		]
		var btn := _make_list_card(line1, line2, selected, func() -> void:
			_selected_id = did
			_refresh_all(true))
		_district_list.add_child(btn)

	var unc_count := int(uncovered.get("cell_count", 0))
	if unc_count > 0:
		var line1 := "未归区独立散地  [%d 格]" % unc_count
		var line2 := "人口 %s · 年GDP %s · 各自为独立市场，沿用全国税率" % [
			UITokens.format_compact_number_cn(float(uncovered.get("population", 0.0))),
			UITokens.format_compact_number_cn(float(uncovered.get("annual_gdp", 0.0))),
		]
		var btn := _make_list_card(line1, line2, _selected_id == UNCOVERED_ID, func() -> void:
			_selected_id = UNCOVERED_ID
			_refresh_all(true))
		_district_list.add_child(btn)


func _render_selected_detail(districts: Array, uncovered: Dictionary) -> void:
	if _selected_id == UNCOVERED_ID:
		_render_uncovered_detail(uncovered)
		return
	var entry := _find_district(districts, _selected_id)
	if entry.is_empty():
		return

	var is_cap := bool(entry.get("is_capital", false))
	var has_custom := bool(entry.get("has_custom_tax", false))
	var tax_summary: Dictionary = entry.get("tax_summary", {})
	var ov_count := int(tax_summary.get("override_count", 0))
	var cdef_count := int(tax_summary.get("custom_default_count", 0))

	_detail_title.text = String(entry.get("name", "行政区"))
	_detail_tag.text = "首都直辖" if is_cap else ("特化税区" if has_custom else "普通行政区")
	_detail_meta.text = "治所：%s (#%d)  ·  管辖 %d 格（占全国 %d%%，含 %d 个聚落、%d 格空地）  ·  共同市场内零运费流通" % [
		String(entry.get("center_name", "")),
		int(entry.get("center_cell", -1)),
		int(entry.get("cell_count", 0)),
		int(round(float(entry.get("coverage_share", 0.0)) * 100.0)),
		int(entry.get("settled_count", 0)),
		int(entry.get("unsettled_count", 0)),
	]

	_btn_edit_tax.visible = true
	_btn_economy_dossier.visible = true
	_btn_locate.visible = int(entry.get("center_cell", -1)) >= 0
	_btn_highlight.visible = not (entry.get("cells", PackedInt32Array()) as PackedInt32Array).is_empty()
	_btn_remove.visible = not is_cap
	_tax_card.visible = true
	_industry_card.visible = true
	_district_kpi_band.visible = true
	_sync_highlight_button()

	# 6 District KPIs
	var pop := float(entry.get("population", 0.0))
	var daily_inc := float(entry.get("daily_income", 0.0))
	var annual_gdp := float(entry.get("annual_gdp", 0.0))
	var per_cap := float(entry.get("per_capita_income", 0.0))
	var sat := float(entry.get("satisfaction", 0.0))
	var surv := float(entry.get("survival", 0.0))
	var est_tax := float(entry.get("estimated_daily_tax", 0.0))
	var inc_share := float(entry.get("income_share", 0.0))
	var filled := float(entry.get("jobs_filled", 0.0))
	var req := float(entry.get("jobs_required", 0.0))
	var unemp := float(entry.get("unemployed", 0.0))
	var bcnt := float(entry.get("building_count", 0.0))
	var inact := float(entry.get("inactive_buildings", 0.0))
	var profit := float(entry.get("daily_profit", 0.0))

	_kpi_pop.show_divider = false
	_kpi_pop.set_metric({
		"id": "pop", "title": "区划总人口", "icon": &"population.heart",
		"value": pop, "caption": "分布于 %d 处定居点" % int(entry.get("settled_count", 0)),
	})
	_kpi_gdp.set_metric({
		"id": "gdp", "title": "估算年 GDP", "icon": &"metric.treasury",
		"kind": "money", "value": annual_gdp, "decimals": 0,
		"caption": "日产值 %s · 人均 %.2f/日" % [UITokens.format_compact_number_cn(daily_inc), per_cap],
	})
	_kpi_sat.set_metric({
		"id": "sat", "title": "民众满意度", "icon": &"population.heart",
		"text": "%d%%" % int(round(sat * 100.0)),
		"caption": "生存满足 %d%%" % int(round(surv * 100.0)),
		"tone": "risk" if sat < 0.45 else ("warn" if sat < 0.65 else ""),
	})
	_kpi_tax.show_divider = false
	_kpi_tax.set_metric({
		"id": "tax", "title": "估算日税收", "icon": &"tax.section",
		"kind": "money", "value": est_tax, "decimals": 2,
		"caption": "占全国产值 %d%% · %s" % [
			int(round(inc_share * 100.0)),
			"%d 税种特化 / %d 细目覆写" % [cdef_count, ov_count] if has_custom else "沿用国家默认",
		],
	})
	var fill_pct := int(round((filled / maxf(1.0, req)) * 100.0)) if req > 0.0 else 100
	_kpi_jobs.set_metric({
		"id": "jobs", "title": "就业与岗位", "icon": &"population.profession.worker",
		"text": "%d%%" % fill_pct,
		"caption": "在岗 %s / %s · 失业 %s" % [
			UITokens.format_compact_number_cn(filled),
			UITokens.format_compact_number_cn(req),
			UITokens.format_compact_number_cn(unemp),
		],
	})
	_kpi_biz.set_metric({
		"id": "biz", "title": "企业与日利润", "icon": &"economy.building.factory",
		"kind": "money", "value": profit, "decimals": 1,
		"caption": "活跃 %d / 共 %d 座建筑" % [int(round(bcnt - inact)), int(round(bcnt))],
		"tone": "risk" if profit < 0.0 else ("warn" if inact > 0.0 else ""),
	})

	# 5 Tax Kind Summary Buttons
	_tax_state_hint.text = (
		"已启用本区特化税制（%d 项默认改写，%d 项细目覆写）· 点击任意税种直达精细编辑" % [cdef_count, ov_count]
		if has_custom else "当前沿用全国默认税率 · 点击任意税种可前往经济面板为本区定制税率与覆写")
	_btn_reset_tax.visible = has_custom
	var kinds: Array = tax_summary.get("kinds", [])
	for i in range(mini(_tax_slots.size(), kinds.size())):
		var k: Dictionary = kinds[i]
		var slot_btn := _tax_slots[i]
		var k_ov := int(k.get("override_count", 0))
		var badge_txt := "特化" if bool(k.get("is_custom_default", false)) else "继承"
		if k_ov > 0:
			badge_txt += "+%d项" % k_ov
		slot_btn.text = "%s\n%s (%s)" % [
			String(k.get("label", "")), String(k.get("rate_text", "0%")), badge_txt]
		slot_btn.tooltip_text = "点击前往「经济 → 税收」精细调节本行政区的%s与单项覆写" % String(k.get("label", ""))

	_render_resources(entry.get("resources", []))
	_render_industries(entry)
	_render_members(entry.get("members", []), int(entry.get("settled_count", 0)),
		int(entry.get("unsettled_count", 0)), int(entry.get("district_id", 0)))


func _render_uncovered_detail(uncovered: Dictionary) -> void:
	var cnt := int(uncovered.get("cell_count", 0))
	var settled := int(uncovered.get("settled_count", 0))
	_detail_title.text = "未归区独立散地"
	_detail_tag.text = "独立单格市场"
	_detail_meta.text = "共 %d 格不在任何行政中心辐射半径内（含 %d 处聚落）。这些地块各自作为单格本地市场运行，沿用国家默认税制；可在地图点击其中任意陆地地块设为新行政中心以归并成区。" % [cnt, settled]
	_btn_edit_tax.visible = false
	_btn_economy_dossier.visible = false
	_btn_locate.visible = false
	_btn_highlight.visible = cnt > 0
	_btn_remove.visible = false
	_district_kpi_band.visible = false
	_tax_card.visible = false
	_industry_card.visible = false
	_sync_highlight_button()
	_render_resources(uncovered.get("resources", []))
	_render_members(uncovered.get("members", []), settled, maxi(0, cnt - settled), -1)


func _render_resources(resources: Array) -> void:
	_clear_children(_resource_list)
	_resource_count.text = "%d 种" % resources.size()
	if resources.is_empty():
		var empty := Label.new()
		empty.text = "当前辖区暂未发现可采自然资源，或对应勘探科技尚未解锁。"
		empty.theme_type_variation = &"PKDossierMuted"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_resource_list.add_child(empty)
		return
	for raw in resources:
		var r: Dictionary = raw
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text = String(r.get("name", ""))
		name_lbl.theme_type_variation = &"PKBodyLabel"
		row.add_child(name_lbl)
		var val_lbl := Label.new()
		val_lbl.text = "储量 %s · %d 格" % [
			UITokens.format_compact_number_cn(float(r.get("reserve", 0.0))),
			int(r.get("cell_hits", 0)),
		]
		val_lbl.theme_type_variation = &"PKDossierMuted"
		row.add_child(val_lbl)
		_resource_list.add_child(row)


func _render_industries(entry: Dictionary) -> void:
	var sectors: Array = entry.get("sectors", [])
	var total_units := float(entry.get("total_building_units", 0.0))
	var segments: Array = []
	for raw in sectors:
		var s: Dictionary = raw
		var u := float(s.get("units", 0.0))
		if u <= 0.0:
			continue
		segments.append({
			"id": str(int(s.get("id", 0))),
			"label": String(s.get("name", "")),
			"value": u,
			"color": s.get("color", UITokens.ACCENT),
		})
	if segments.is_empty():
		_sector_bar.set_segments("产业部门构成", [{"id": "empty", "label": "暂无建筑", "value": 1.0,
			"color": UITokens.ARCHIVE_INK_MUTED}], "0 座")
	else:
		_sector_bar.set_segments("产业部门构成", segments, "%d 座" % int(round(total_units)))

	var sh := float(entry.get("shortage_ratio", 0.0))
	var sgood := String(entry.get("shortage_good", ""))
	if sh >= 0.15 and not sgood.is_empty():
		_shortage_alert.visible = true
		_shortage_alert.text = "市场短缺预警：%s 缺口 %d%%（建议前往经济·市场排查或降税/扩产）" % [
			sgood, int(round(sh * 100.0))]
	else:
		_shortage_alert.visible = false

	_clear_children(_industry_list)
	var top_buildings: Array = entry.get("top_buildings", [])
	if top_buildings.is_empty():
		var empty := Label.new()
		empty.text = "区内暂无已建成生产建筑。"
		empty.theme_type_variation = &"PKDossierMuted"
		_industry_list.add_child(empty)
		return
	for raw in top_buildings:
		var b: Dictionary = raw
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var name_lbl := Label.new()
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text = String(b.get("name", ""))
		row.add_child(name_lbl)
		var val_lbl := Label.new()
		val_lbl.text = "%d 座 · %d 处" % [int(round(float(b.get("units", 0.0)))), int(b.get("cells", 0))]
		val_lbl.theme_type_variation = &"PKDossierMuted"
		row.add_child(val_lbl)
		_industry_list.add_child(row)


func _render_members(members: Array, settled_count: int, unsettled_count: int, district_id: int) -> void:
	_clear_children(_member_list)
	_roster_summary.text = "%d 处聚落 · %d 格无居民领土" % [settled_count, unsettled_count]
	if members.is_empty():
		var empty := Label.new()
		empty.text = "本区划范围内暂无常住聚落。"
		empty.theme_type_variation = &"PKDossierMuted"
		_member_list.add_child(empty)
		return
	for raw in members:
		var m: Dictionary = raw
		var cell := int(m.get("cell", -1))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)

		var title := Label.new()
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var center_tag := " [治所]" if bool(m.get("is_center", false)) else ""
		var tier := String(m.get("prosperity", ""))
		var tier_tag := (" · %s" % tier) if not tier.is_empty() else ""
		title.text = "%s%s%s  (#%d)" % [String(m.get("name", "聚落")), center_tag, tier_tag, cell]
		row.add_child(title)

		var metrics := Label.new()
		var sh := float(m.get("shortage_ratio", 0.0))
		var sh_txt := " · 缺%s" % String(m.get("shortage_good", "")) if sh >= 0.20 and not String(m.get("shortage_good", "")).is_empty() else ""
		metrics.text = "人口 %s · 日产 %s · 满意 %d%% · %d 建%s" % [
			UITokens.format_compact_number_cn(float(m.get("population", 0.0))),
			UITokens.format_compact_number_cn(float(m.get("daily_income", 0.0))),
			int(round(float(m.get("satisfaction", 0.0)) * 100.0)),
			int(round(float(m.get("building_count", 0.0)))),
			sh_txt,
		]
		metrics.theme_type_variation = &"PKDossierMuted"
		row.add_child(metrics)

		var btn_eco := Button.new()
		btn_eco.focus_mode = Control.FOCUS_NONE
		btn_eco.text = "经济"
		btn_eco.theme_type_variation = &"PKDossierLink"
		btn_eco.pressed.connect(func() -> void:
			open_district_economy_requested.emit(district_id if bool(m.get("is_center", false)) and district_id > 0 else -1, cell, "overview"))
		row.add_child(btn_eco)

		var btn_loc := Button.new()
		btn_loc.focus_mode = Control.FOCUS_NONE
		btn_loc.text = "定位"
		btn_loc.theme_type_variation = &"PKDossierLink"
		btn_loc.pressed.connect(func() -> void:
			locate_cell_requested.emit(cell))
		row.add_child(btn_loc)
		_member_list.add_child(row)


func _make_list_card(title_text: String, sub_text: String, selected: bool,
		handler: Callable) -> Button:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.toggle_mode = true
	btn.button_pressed = selected
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(0.0, 56.0)
	btn.theme_type_variation = &"PKPrimaryButton" if selected else &"PKTabButton"
	btn.text = "%s\n%s" % [title_text, sub_text]
	btn.pressed.connect(handler)
	return btn


func _find_district(districts: Array, did: int) -> Dictionary:
	for raw in districts:
		if raw is Dictionary and int((raw as Dictionary).get("district_id", 0)) == did:
			return raw as Dictionary
	return {}


func _current_district() -> Dictionary:
	return _find_district(_dossier.get("districts", []), _selected_id)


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


func _on_highlight_pressed() -> void:
	if _docked:
		undock_requested.emit()
		return
	var cells := PackedInt32Array()
	if _selected_id == UNCOVERED_ID:
		cells = (_dossier.get("uncovered", {}) as Dictionary).get("cells", PackedInt32Array())
	else:
		cells = _current_district().get("cells", PackedInt32Array())
	if not cells.is_empty():
		target_cells_requested.emit(cells)


func _on_remove_pressed() -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	var entry := _current_district()
	if entry.is_empty() or bool(entry.get("is_capital", false)):
		return
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.remove", {"district_id": _selected_id})
	_show_status("已提交撤销区划指令，次日生效。" if bool(res.get("ok", false))
		else "撤销失败：%s" % String(res.get("reason", "未知原因")))


func _on_reset_tax_pressed() -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.tax.clear_policy", {"district_id": _selected_id})
	_show_status("已提交重置区划税率指令，次日起沿用全国默认税制。" if bool(res.get("ok", false))
		else "重置失败：%s" % String(res.get("reason", "未知原因")))


func _show_status(msg: String) -> void:
	if _status_label == null:
		return
	_status_label.text = msg
	_status_label.visible = not msg.is_empty()


static func _clear_children(node: Node) -> void:
	if node == null:
		return
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
