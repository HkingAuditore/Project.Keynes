class_name AdminDistrictsWorkspace
extends VBoxContainer

## 「政务 → 行政区划」剪纸手绘档案、就地粗调与地图停靠规划工作区：
## - 顶栏 4 张 KPI 卡：区划名额、辐射半径、归区率、全国日税；
## - 常驻状态反馈条 + 地图选址/迁治模式：停靠侧边并切出行政区划图，悬停三色分层预览，单击落印；
## - 左栏：可复用节点池的区划纸片卡（悬停联动地图剪纸抬升），快进不重建；
## - 右栏：就地改名、迁治、6 项区划 KPI（含本区日税）、区划税制卡内的粗调抽屉与经济细调、储量条、聚落名录。

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const Cards = preload("res://scripts/ui/components/admin_districts_cards.gd")
const DetailView = preload("res://scripts/ui/components/admin_districts_detail_view.gd")
const InlineControls = preload("res://scripts/ui/components/admin_districts_inline_controls.gd")
const BoundaryEntry = preload("res://scripts/ui/components/admin_districts_boundary_entry.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const UNCOVERED_ID := -100

signal locate_cell_requested(cell_idx: int)
signal target_cells_requested(cells: PackedInt32Array)
signal undock_requested()
signal open_district_tax_requested(district_id: int, tax_page: String)
signal open_district_economy_requested(district_id: int, center_cell: int, chapter: String)
signal district_planning_toggled(active: bool)
signal district_planning_requested(active: bool, moving_district_id: int)
signal district_hover_focus_changed(district_id: int)

var _player_controller = null
var _model: Dictionary = {}
var _dossier: Dictionary = {}
var _selected_id := 0
var _compact := false
var _docked := false
var _planning_active := false
var _planning_moving_id := 0
var _panel_hidden_for_planning := false
var _active_coarse_tax_kind := -1
var _expand_all_resources := false
var _expand_all_industries := false
var _last_signature := ""
var _armed_remove_id := -1
var _armed_reset_tax_id := -1
var _market_row_pools: Dictionary = {"shortages": [], "surpluses": []}

var _pending_day := -1
var _pending_added_count := 0
var _pending_removed_ids: Dictionary = {}
var _pending_moved_by_did: Dictionary = {}
var _pending_name_by_did: Dictionary = {}
var _pending_tax_by_did: Dictionary = {}
var _status_is_pending_hint := false
var _btn_uncovered_plan_new: Button = null

var _list_cards_by_id: Dictionary = {}
var _list_order: Array[int] = []
var _resource_row_pool: Array[HBoxContainer] = []
var _industry_row_pool: Array[HBoxContainer] = []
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
@onready var _plan_title: Label = %PlanTitle
@onready var _btn_exit_plan: Button = %BtnExitPlan
@onready var _plan_preview_title: Label = %PlanPreviewTitle
@onready var _plan_preview_meta: Label = %PlanPreviewMeta

@onready var _status_banner: PanelContainer = %WorkspaceStatusBanner
@onready var _status_icon: IconBadge = %StatusIcon
@onready var _status_banner_text: Label = %StatusBannerText
@onready var _btn_dismiss_status: Button = %BtnDismissStatus

@onready var _main_split: BoxContainer = %MainSplit
@onready var _list_panel: PanelContainer = %ListPanel
@onready var _list_scroll: ScrollContainer = %ListScroll
@onready var _list_icon: IconBadge = %ListIcon
@onready var _list_count: Label = %ListCount
@onready var _btn_plan_new: Button = %BtnPlanNew
@onready var _district_list: VBoxContainer = %DistrictList

@onready var _detail_panel: PanelContainer = %DetailPanel
@onready var _detail_body: VBoxContainer = %DetailBody
@onready var _detail_swatch: ColorRect = %DetailSwatch
@onready var _detail_icon: IconBadge = %DetailIcon
@onready var _detail_title: Label = %DetailTitle
@onready var _btn_rename: Button = %BtnRename
@onready var _detail_tag: Label = %DetailTag
@onready var _rename_row: HBoxContainer = %InlineRenameRow
@onready var _rename_input: LineEdit = %RenameInput
@onready var _btn_rename_save: Button = %BtnRenameSave
@onready var _btn_rename_default: Button = %BtnRenameDefault
@onready var _btn_rename_cancel: Button = %BtnRenameCancel
@onready var _detail_meta: Label = %DetailMeta
@onready var _btn_edit_tax: Button = %BtnEditTax
@onready var _btn_economy_dossier: Button = %BtnEconomyDossier
@onready var _btn_locate: Button = %BtnLocate
@onready var _btn_relocate: Button = %BtnRelocate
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
@onready var _coarse_tax_drawer: PanelContainer = %CoarseTaxDrawer

@onready var _res_ind_split: GridContainer = %ResourceIndustrySplit
@onready var _resource_card: PanelContainer = %ResourceCard
@onready var _resource_icon: IconBadge = %ResourceIcon
@onready var _resource_count: Label = %ResourceCount
@onready var _btn_toggle_resources: Button = %BtnToggleAllResources
@onready var _resource_list: VBoxContainer = %ResourceList

@onready var _industry_card: PanelContainer = %IndustryCard
@onready var _industry_icon: IconBadge = %IndustryIcon
@onready var _btn_go_industry: Button = %BtnGoIndustry
@onready var _btn_go_market: Button = %BtnGoMarket
@onready var _btn_toggle_industries: Button = %BtnToggleAllIndustries
@onready var _sector_bar: DossierStackedBar = %SectorBar
@onready var _market_balance_box: VBoxContainer = %MarketBalanceBox
@onready var _industry_list: VBoxContainer = %IndustryList

@onready var _roster_card: PanelContainer = %RosterCard
@onready var _roster_icon: IconBadge = %RosterIcon
@onready var _roster_summary: Label = %RosterSummary
@onready var _member_list: VBoxContainer = %MemberList


func _ready() -> void:
	_setup_static_icons()
	for i in range(_tax_slots.size()):
		Cards.setup_tax_slot(_tax_slots[i])
	InlineControls.bind_status_banner(_status_banner, _status_icon, _btn_dismiss_status)
	InlineControls.bind_rename_controls(_btn_rename, _rename_row, _rename_input,
		_btn_rename_save, _btn_rename_default, _btn_rename_cancel,
		_on_open_rename, _on_submit_rename, _on_cancel_rename)
	InlineControls.bind_coarse_tax_drawer(_coarse_tax_drawer,
		_on_apply_coarse_tax_pct, _on_reset_single_tax_kind,
		_on_open_fine_tax_page, func() -> void: _select_coarse_tax_kind(-1))

	_btn_plan_new.pressed.connect(_on_plan_new_pressed)
	_btn_exit_plan.pressed.connect(func() -> void: set_planning_mode(false, true))
	_btn_edit_tax.pressed.connect(_on_edit_tax_pressed)
	_btn_economy_dossier.pressed.connect(_on_economy_dossier_pressed.bind("overview"))
	_btn_locate.pressed.connect(_on_locate_pressed)
	_btn_relocate.pressed.connect(_on_relocate_pressed)
	BoundaryEntry.install(self)
	_install_uncovered_plan_button()
	_btn_highlight.pressed.connect(_on_highlight_pressed)
	_btn_remove.pressed.connect(_on_remove_pressed)
	_btn_reset_tax.pressed.connect(_on_reset_tax_pressed)
	_btn_go_industry.pressed.connect(_on_economy_dossier_pressed.bind("industry"))
	_btn_go_market.pressed.connect(_on_economy_dossier_pressed.bind("market"))
	_btn_toggle_resources.pressed.connect(func() -> void:
		_expand_all_resources = not _expand_all_resources
		_refresh_all(true))
	_btn_toggle_industries.pressed.connect(func() -> void:
		_expand_all_industries = not _expand_all_industries
		_refresh_all(true))

	for btn in [_btn_plan_new, _btn_exit_plan, _btn_edit_tax, _btn_economy_dossier,
			_btn_locate, _btn_relocate, _btn_highlight, _btn_remove, _btn_reset_tax]:
		UIAnimation.bind_tactile_button(btn)
	for i in range(_tax_slots.size()):
		_tax_slots[i].pressed.connect(_on_tax_slot_pressed.bind(i))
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
	IconButton.apply_with_text(_btn_edit_tax, &"tax.section", "经济面板细调", IconButton.SMALL,
		"跳转至「经济 → 税收」并锁定本行政区，精细编辑各税种与单项覆写")
	IconButton.apply_with_text(_btn_economy_dossier, &"country.economy", "经济档案", IconButton.SMALL,
		"跳转至「经济 → 总览」并锁定本行政区")
	IconButton.apply_with_text(_btn_locate, &"action.pin", "定位治所", IconButton.SMALL,
		"在地图上居中显示本区治所")
	IconButton.apply_with_text(_btn_relocate, &"action.pin", "迁治", IconButton.SMALL,
		"在地图上重新指定本区治所位置，保留本区特化税率与自定义名称")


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
		_planning_moving_id = 0
		_sync_planning_chrome(true)
	if is_node_ready():
		_apply_layout_mode()
		_sync_highlight_button()


func set_panel_hidden_for_planning(hidden: bool) -> void:
	_panel_hidden_for_planning = hidden


func set_planning_mode(active: bool, notify_host: bool = true, moving_district_id: int = 0) -> void:
	var target_moving := moving_district_id if active else 0
	if _planning_active == active and _planning_moving_id == target_moving:
		if not active:
			_panel_hidden_for_planning = false
		return
	_planning_active = active
	_planning_moving_id = target_moving
	if not active:
		_panel_hidden_for_planning = false
	_disarm_actions()
	if is_node_ready():
		_sync_planning_chrome(true)
		_sync_plan_button()
		_sync_relocate_button()
	if notify_host:
		district_planning_requested.emit(_planning_active, _planning_moving_id)
		district_planning_toggled.emit(_planning_active)


func is_planning_mode() -> bool:
	return _planning_active


func planning_moving_district_id() -> int:
	return _planning_moving_id if _planning_active else 0


func update_planning_preview(info: Dictionary) -> void:
	if not is_node_ready() or not _planning_active:
		return
	DetailView.render_planning_preview(self, info)


func notify_planning_command_result(ok: bool, msg: String, moved_district_id: int = 0,
		new_center_cell: int = -1) -> void:
	_show_status(msg, not ok, ok)
	if ok:
		_sync_pending_epoch()
		if moved_district_id > 0:
			_pending_moved_by_did[moved_district_id] = new_center_cell
			set_planning_mode(false, true)
			_refresh_all(true)
			return
		_pending_added_count += 1
		var count := int(_dossier.get("district_count", 0)) + _pending_added_count
		var limit := int(_dossier.get("district_limit", 1))
		_refresh_all(true)
		if count >= limit:
			set_planning_mode(false, true)


func notify_command_settled(command_id: StringName, result: Dictionary) -> void:
	if bool(result.get("ok", false)):
		return
	var did := int(result.get("district_id", 0))
	match command_id:
		&"country.admin.district.add":
			_pending_added_count = maxi(0, _pending_added_count - 1)
		&"country.admin.district.move":
			if did > 0:
				_pending_moved_by_did.erase(did)
		&"country.admin.district.remove":
			if did > 0:
				_pending_removed_ids.erase(did)
		&"country.admin.district.rename":
			if did > 0:
				_pending_name_by_did.erase(did)
		&"country.admin.district.tax.set_default", &"country.admin.district.tax.clear_default", \
				&"country.admin.district.tax.clear_policy":
			if did > 0:
				_pending_tax_by_did.erase(did)
	var reason_text := String(result.get("message", result.get("code", "指令未生效"))).strip_edges()
	if reason_text.is_empty():
		reason_text = "行政区划指令未能生效"
	_show_status("行政区划指令未能生效：%s" % reason_text, true, false)
	if is_node_ready():
		_refresh_all(true)


func focus_initial_action() -> void:
	if not is_node_ready() or not is_visible_in_tree():
		return
	if _btn_plan_new != null and _btn_plan_new.visible and not _btn_plan_new.disabled:
		_btn_plan_new.grab_focus()
	elif _btn_edit_tax != null and _btn_edit_tax.visible:
		_btn_edit_tax.grab_focus()


func set_model(model: Dictionary) -> void:
	_model = model
	var cur_day := int(model.get("current_day", -1))
	if cur_day >= 0 and _pending_day >= 0 and cur_day > _pending_day:
		_clear_pending_optimistic()
	if is_node_ready():
		_refresh_all(false)


func refresh_model(model: Dictionary) -> void:
	set_model(model)


func select_district(district_id: int) -> void:
	if district_id > 0 or district_id == UNCOVERED_ID:
		var changed := district_id != _selected_id
		_selected_id = district_id
		if changed:
			_rename_row.visible = false
		_disarm_actions()
		if is_node_ready():
			_refresh_all(true)
			if changed:
				UIAnimation.fade_slide_in(_detail_body, Vector2(12.0, 0.0), UITokens.ANIM_FAST, 0.72)
			if _docked and not _planning_active:
				var cells := _selected_district_cells()
				if not cells.is_empty():
					target_cells_requested.emit(cells)
				district_hover_focus_changed.emit(_selected_id if _selected_id > 0 else -1)


func selected_district_id() -> int:
	return _selected_id


func active_coarse_tax_kind() -> int:
	return _active_coarse_tax_kind


func _sync_pending_epoch() -> void:
	var cur_day := int(_model.get("current_day", 0))
	if _pending_day != cur_day:
		_clear_pending_optimistic()
		_pending_day = cur_day


func _clear_pending_optimistic() -> void:
	_pending_added_count = 0
	_pending_removed_ids.clear()
	_pending_moved_by_did.clear()
	_pending_name_by_did.clear()
	_pending_tax_by_did.clear()
	if _status_is_pending_hint:
		_status_is_pending_hint = false
		if _status_banner != null:
			_status_banner.visible = false
		if _status_label != null:
			_status_label.visible = false


func _install_uncovered_plan_button() -> void:
	if _btn_highlight == null or _btn_highlight.get_parent() == null or _btn_uncovered_plan_new != null:
		return
	var btn := Button.new()
	btn.name = "BtnUncoveredPlanNew"
	btn.visible = false
	btn.custom_minimum_size = Vector2(120, 36)
	btn.theme_type_variation = &"PKPrimaryButton"
	btn.pressed.connect(_on_plan_new_pressed)
	var parent := _btn_highlight.get_parent()
	parent.add_child(btn)
	parent.move_child(btn, _btn_highlight.get_index())
	IconButton.apply_with_text(btn, &"action.pin", "规划新治所", IconButton.SMALL,
		"在地图上点选己方陆地格锁定选址并确认设立新行政中心")
	UIAnimation.bind_tactile_button(btn)
	_btn_uncovered_plan_new = btn


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		_disarm_actions()
		district_hover_focus_changed.emit(-1)
		if _planning_active and (not _panel_hidden_for_planning or not visible):
			set_planning_mode(false, true)


func _apply_layout_mode() -> void:
	var stack_vertical := _docked or _compact
	var top_cols := 2 if stack_vertical else 4
	var dist_cols := 2 if stack_vertical else 3
	if _main_split != null:
		_main_split.vertical = stack_vertical
	if _list_panel != null:
		_list_panel.custom_minimum_size.x = 0.0 if stack_vertical else 300.0
		_list_panel.size_flags_vertical = Control.SIZE_FILL if stack_vertical else Control.SIZE_EXPAND_FILL
	if _list_scroll != null:
		_list_scroll.custom_minimum_size.y = 148.0 if stack_vertical else 0.0
	if _top_kpi_row != null:
		_top_kpi_row.columns = top_cols
	if _district_kpi_row != null:
		_district_kpi_row.columns = dist_cols
	if _tax_grid != null:
		_tax_grid.columns = 3 if stack_vertical else 5
	if _res_ind_split != null:
		_res_ind_split.columns = 1 if stack_vertical else 2
	var top_cards: Array[DossierKpiCard] = [_top_kpi_count, _top_kpi_radius, _top_kpi_coverage, _top_kpi_tax]
	for i in range(top_cards.size()):
		if top_cards[i] != null:
			top_cards[i].dense = stack_vertical
			top_cards[i].show_divider = ((i + 1) % top_cols) != 0 and i < top_cards.size() - 1
	var dist_cards: Array[DossierKpiCard] = [_kpi_pop, _kpi_gdp, _kpi_sat, _kpi_tax, _kpi_jobs, _kpi_biz]
	for i in range(dist_cards.size()):
		if dist_cards[i] != null:
			dist_cards[i].dense = stack_vertical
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


func _sync_relocate_button() -> void:
	BoundaryEntry.sync(self)
	if _btn_relocate == null:
		return
	if _planning_active and _planning_moving_id == _selected_id and _selected_id > 0:
		_btn_relocate.text = "取消迁治"
		_btn_relocate.theme_type_variation = &"PKPrimaryButton"
	else:
		_btn_relocate.text = "迁治"
		_btn_relocate.theme_type_variation = &"PKTabButton"


func _sync_planning_chrome(animate: bool) -> void:
	if _planning_wrapper == null or _planning_banner == null:
		return
	# 规划模式下保留右侧区划概览（或垂直堆叠下的下方详情），不再留下大片空白区。
	if _detail_panel != null:
		_detail_panel.visible = true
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
	var count := int(_dossier.get("district_count", 0)) + _pending_added_count
	var limit := int(_dossier.get("district_limit", 1))
	var full := limit > 0 and count >= limit
	if _planning_active and _planning_moving_id == 0:
		_btn_plan_new.disabled = false
		_btn_plan_new.text = "退出选址规划"
		_btn_plan_new.theme_type_variation = &"PKTabButton"
	else:
		_btn_plan_new.disabled = full
		var pend_tag := " · 待设+%d" % _pending_added_count if _pending_added_count > 0 else ""
		_btn_plan_new.text = ("已达区划上限 (%d/%d%s)" % [count, limit, pend_tag]) if full \
			else ("规划新治所 (%d/%d%s)" % [count, limit, pend_tag])
		_btn_plan_new.theme_type_variation = &"PKPrimaryButton"
		_btn_plan_new.tooltip_text = "推进时代或研究行政科技可提升区划名额上限" if full \
			else "停靠地图侧边并开启行政区划图，悬停预览辐射范围，单击锁定候选格后在下方确认设立"
	if _btn_uncovered_plan_new != null:
		_btn_uncovered_plan_new.disabled = _btn_plan_new.disabled
		_btn_uncovered_plan_new.text = _btn_plan_new.text
		_btn_uncovered_plan_new.theme_type_variation = _btn_plan_new.theme_type_variation
		_btn_uncovered_plan_new.tooltip_text = _btn_plan_new.tooltip_text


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

	var sig := DetailView.compute_signature(self, districts, uncovered_count)
	if not force and sig == _last_signature:
		return
	_last_signature = sig

	_sync_plan_button()
	_sync_relocate_button()
	DetailView.render_top_kpis(self)
	DetailView.render_district_list(self, districts, uncovered)
	DetailView.render_selected_detail(self, districts, uncovered)


func _create_list_card(id_val: int) -> Button:
	return Cards.create_list_card(
		func() -> void: select_district(id_val),
		func(entered: bool) -> void:
			if entered and id_val > 0:
				district_hover_focus_changed.emit(id_val)
			else:
				district_hover_focus_changed.emit(_selected_id if (_docked and _selected_id > 0) else -1))


func _effective_district_name(d: Dictionary) -> String:
	var did := int(d.get("district_id", 0))
	if _pending_name_by_did.has(did):
		var p := String(_pending_name_by_did[did])
		if not p.is_empty():
			return p
	return String(d.get("name", "行政区"))


func _find_district(districts: Array, did: int) -> Dictionary:
	for raw in districts:
		if raw is Dictionary and int((raw as Dictionary).get("district_id", 0)) == did:
			return raw as Dictionary
	return {}


func _current_district() -> Dictionary:
	return _find_district(_dossier.get("districts", []), _selected_id)


func _on_plan_new_pressed() -> void:
	if _planning_active and _planning_moving_id == 0:
		set_planning_mode(false, true)
	else:
		set_planning_mode(true, true, 0)


func _on_relocate_pressed() -> void:
	var entry := _current_district()
	if entry.is_empty() or bool(entry.get("is_capital", false)):
		return
	var did := int(entry.get("district_id", 0))
	if _planning_active and _planning_moving_id == did:
		set_planning_mode(false, true)
	else:
		set_planning_mode(true, true, did)


func _on_open_rename() -> void:
	var entry := _current_district()
	if entry.is_empty():
		return
	var cur := String(_pending_name_by_did.get(_selected_id, entry.get("name_override", "")))
	_rename_input.text = cur if not cur.is_empty() else String(entry.get("name", ""))
	_rename_row.visible = true
	_rename_input.grab_focus()
	_rename_input.select_all()


func _on_cancel_rename() -> void:
	_rename_row.visible = false


func _on_submit_rename(new_text: String) -> void:
	_rename_row.visible = false
	if _player_controller == null or _selected_id <= 0:
		return
	var trimmed := new_text.strip_edges()
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.rename", {"district_id": _selected_id, "display_name": trimmed})
	var ok := bool(res.get("ok", false))
	if ok:
		_sync_pending_epoch()
		_pending_name_by_did[_selected_id] = trimmed
		_refresh_all(true)
		_show_status("已提交区划改名指令，次日正式生效。" if not trimmed.is_empty()
			else "已恢复默认区划命名，次日生效。", false)
	else:
		_show_status("改名失败：%s" % String(res.get("reason", "未知原因")), true)


func _on_edit_tax_pressed() -> void:
	if _selected_id > 0:
		var page := "income"
		if _active_coarse_tax_kind >= 0 and _active_coarse_tax_kind < AdminDistrictViewModelScript.TAX_KINDS.size():
			page = String(AdminDistrictViewModelScript.TAX_KINDS[_active_coarse_tax_kind].page)
		open_district_tax_requested.emit(_selected_id, page)


func _on_tax_slot_pressed(kind_idx: int) -> void:
	if _selected_id <= 0:
		return
	_select_coarse_tax_kind(-1 if _active_coarse_tax_kind == kind_idx else kind_idx)


func _select_coarse_tax_kind(kind_idx: int) -> void:
	_active_coarse_tax_kind = kind_idx
	_refresh_all(true)
	if _coarse_tax_drawer != null and _coarse_tax_drawer.visible:
		UIAnimation.fade_slide_in(_coarse_tax_drawer, Vector2(0.0, -6.0), UITokens.ANIM_FAST, 0.65)


func _on_apply_coarse_tax_pct(kind_id: int, rate_pct: int) -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	var bp := clampi(rate_pct * 100, -100000, 10000)
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.tax.set_default",
		{"district_id": _selected_id, "kind": kind_id, "rate_basis_points": bp, "assessment_mode": 0})
	var ok := bool(res.get("ok", false))
	if ok:
		_sync_pending_epoch()
		if not _pending_tax_by_did.has(_selected_id):
			_pending_tax_by_did[_selected_id] = {}
		(_pending_tax_by_did[_selected_id] as Dictionary)[kind_id] = bp
		_refresh_all(true)
		var klabel := String(AdminDistrictViewModelScript.TAX_KINDS[kind_id].label)
		_show_status("已将本区「%s」默认税率设为 %d%%，次日生效。" % [klabel, rate_pct], false)
	else:
		_show_status("调整税率失败：%s" % String(res.get("reason", "未知原因")), true)


func _on_reset_single_tax_kind(kind_id: int) -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.tax.clear_default", {"district_id": _selected_id, "kind": kind_id})
	var ok := bool(res.get("ok", false))
	if ok:
		_sync_pending_epoch()
		if not _pending_tax_by_did.has(_selected_id):
			_pending_tax_by_did[_selected_id] = {}
		(_pending_tax_by_did[_selected_id] as Dictionary)[kind_id] = -888888
		_refresh_all(true)
		var klabel := String(AdminDistrictViewModelScript.TAX_KINDS[kind_id].label)
		_show_status("已将本区「%s」恢复继承全国默认税率，次日生效。" % klabel, false)
	else:
		_show_status("恢复默认税率失败：%s" % String(res.get("reason", "未知原因")), true)


func _on_open_fine_tax_page(tax_page: String) -> void:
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
		district_hover_focus_changed.emit(-1)
		undock_requested.emit()
		return
	var cells := _selected_district_cells()
	if not cells.is_empty():
		target_cells_requested.emit(cells)
	if _selected_id > 0:
		district_hover_focus_changed.emit(_selected_id)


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
			_effective_district_name(entry), int(entry.get("cell_count", 0))], false)
		return
	var target_did := _selected_id
	_armed_remove_id = -1
	_sync_remove_button()
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.remove", {"district_id": target_did})
	var ok := bool(res.get("ok", false))
	if ok:
		_sync_pending_epoch()
		_pending_removed_ids[target_did] = true
		_refresh_all(true)
	_show_status("已提交撤销区划指令，次日生效。" if ok
		else "撤销失败：%s" % String(res.get("reason", "未知原因")), not ok)


func _on_reset_tax_pressed() -> void:
	if _player_controller == null or _selected_id <= 0:
		return
	if _armed_reset_tax_id != _selected_id:
		_armed_reset_tax_id = _selected_id
		_sync_reset_tax_button()
		_show_status("再次点击确认清除本区全部特化税率与覆写，恢复沿用全国默认税制。", false)
		return
	var target_did := _selected_id
	_armed_reset_tax_id = -1
	_sync_reset_tax_button()
	var res: Dictionary = _player_controller.request_command(
		&"country.admin.district.tax.clear_policy", {"district_id": target_did})
	var ok := bool(res.get("ok", false))
	if ok:
		_sync_pending_epoch()
		_pending_tax_by_did.erase(target_did)
		_refresh_all(true)
	_show_status("已提交重置区划税率指令，次日起沿用全国默认税制。" if ok
		else "重置失败：%s" % String(res.get("reason", "未知原因")), not ok)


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


func _show_status(msg: String, is_error: bool = false, is_pending_hint: bool = false) -> void:
	_status_is_pending_hint = is_pending_hint and not is_error
	InlineControls.show_status(_status_banner, _status_banner_text, _status_label, msg, is_error)
