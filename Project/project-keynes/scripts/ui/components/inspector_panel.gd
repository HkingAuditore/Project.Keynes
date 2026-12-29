class_name InspectorPanel
extends PanelContainer
@warning_ignore_start("unused_private_class_variable")
const InspectorPanelState = preload("res://scripts/ui/components/inspector_panel_state.gd")
var _state := InspectorPanelState.new()

const DetailWorkspaces = preload("res://scripts/ui/components/inspector_details.gd")
const TaxPanel = preload("res://scripts/ui/components/inspector_tax.gd")
const CategoryContent = preload("res://scripts/ui/components/inspector_categories.gd")
const LivePresentation = preload("res://scripts/ui/components/inspector_live_presentation.gd")
const SettlementRename = preload("res://scenes/ui/settlement_rename.tscn")
const SceneBindings = preload("res://scripts/ui/components/inspector_scene_bindings.gd")
const InspectorTaxDrafts = preload("res://scripts/ui/components/inspector_tax_drafts.gd")
const InspectorStructure = preload("res://scripts/ui/components/inspector_structure.gd")
const InspectorCategoryPatch = preload("res://scripts/ui/components/inspector_category_patch.gd")
const InspectorListSort = preload("res://scripts/ui/components/dossier/inspector_list_sort.gd")
const InspectorMobileStack = preload("res://scripts/ui/components/inspector_mobile_stack.gd")
const InspectorDistrictCard = preload("res://scripts/ui/components/inspector_district_card.gd")


const ResourceListScene := preload("res://scenes/ui/resource_list.tscn")
const FamilyListScene := preload("res://scenes/ui/family_list.tscn")
const MarketListScene := preload("res://scenes/ui/market_list.tscn")
const CohortListScene := preload("res://scenes/ui/cohort_list.tscn")
const BuildingListScene := preload("res://scenes/ui/building_list.tscn")
const ConstructionEntryScene := preload("res://scenes/ui/construction_entry.tscn")
const BadgeRowScene := preload("res://scenes/ui/badge_row.tscn")
const FactGridScene := preload("res://scenes/ui/inspector_fact_grid.tscn")
const MeterListScene := preload("res://scenes/ui/inspector_meter_list.tscn")
const NoteListScene := preload("res://scenes/ui/inspector_note_list.tscn")
const ColumnHeaderScene := preload("res://scenes/ui/inspector_column_header.tscn")
const CollapsibleSectionScene := preload("res://scenes/ui/inspector_collapsible_section.tscn")
const CollapsibleSection = preload("res://scripts/ui/components/inspector_collapsible_section.gd")
const TaxSectionScene := preload("res://scenes/ui/object_tax_section.tscn")
const TaxLaneScene := preload("res://scenes/ui/object_tax_lane.tscn")
const ActionButtonScene := preload("res://scenes/ui/object_action_button.tscn")
const MilitaryCellLedgerScene := preload("res://scenes/ui/military_cell_ledger.tscn")

const TAX_KIND_IDS := {"income": 0, "consumption": 1, "business": 2,
	"import": 3, "export": 4}
const SPLIT_DETAIL_MIN_WIDTH := 800.0
## 档案列低于此高度时 KPI 条改为单行，给正文多留约 34px。
const DENSE_KPI_MAX_HEIGHT := 500.0
## 标题字号区间：地名越长越降，最低 18px；不靠省略号截断。
const TITLE_FONT_BASE := 34
const TITLE_FONT_MIN := 18
const ROW_LIST_KEYS = InspectorStructure.ROW_LIST_KEYS

signal close_requested()
signal population_discontent_changed(cell_index: int, discontent: Dictionary)
signal tab_data_requested(tab_id: String)
signal object_details_requested(request: Dictionary)
signal detail_visibility_changed(open: bool)
signal list_wing_visibility_changed(open: bool)
signal family_registry_requested
signal family_colonization_requested(family_handle: int, source_cell: int)
signal construction_page_requested(sector: String, search: String, sort: String, offset: int)
signal construction_requested(request: Dictionary)
signal macro_construction_requested(building_id: String, count: int, building_name: String)
## 折叠卡展开/收起：交给宿主切换视图模型的展开状态并重算本页。
signal construction_fold_action_requested(action: Dictionary)
signal colonization_requested(request: Dictionary)
signal trade_orders_page_requested(offset: int)
signal trade_order_locate_requested(cell_idx: int)
signal good_chain_requested(good_id: String, context: Dictionary)
## 左侧边槽「军事」工作区打开/换格时请求地块军事台账。
signal military_cell_requested()
## 军事页签的官营建筑请求：{cell, role, op, building}。接收方（GameUIManager）翻成正式命令。
signal military_state_building_requested(request: Dictionary)
signal military_corps_roster_requested(request: Dictionary)
## 军事页签里点了一支部队：接收方按 handle 打开军务档案。
signal military_army_selected(handle: int)
## 军务档案（部队 / 战线页）的动作与换页请求。接收方是 GameUIManager。
signal military_dossier_action_requested(action: StringName, payload: Dictionary)
signal military_dossier_army_selected(handle: int)
signal tax_paint_mode_requested(profile: Dictionary)
signal admin_district_add_requested(center_cell: int)
signal admin_district_remove_requested(district_id: int, center_cell: int)
signal admin_district_preview_requested(center_cell: int, active: bool)
signal open_country_district_tax_requested(district_id: int)
signal open_country_business_tax_requested(district_id: int)
signal open_country_regime_requested()
signal open_country_district_politics_requested(district_id: int)
signal open_country_district_boundary_requested(district_id: int)
signal open_country_diplomacy_requested(country_handle: int, country_slot: int)
signal portrait_sheet_drag_delta(dy: float)
signal portrait_sheet_drag_finished(total_dy: float)
signal portrait_sheet_detent_toggled()

var _model: Dictionary = {}
var _current_tab := "geography"
var _cell_index := -1

var _kicker_label: Label
var _title_label: Label
var _subtitle_label: Label
var _summary_band: Control
var _kpi_cards: Array = []
var _chapter_nav: DossierChapterNav
var _scroll: ScrollContainer
var _content_box: VBoxContainer
var _list_scroll: ScrollContainer
var _list_content: VBoxContainer
var _inspector_root: VBoxContainer
var _detail_shell: PanelContainer
var _object_detail_dialog: ObjectDetailDialog
var _family_workspace: FamilyWorkspace
var _military_dossier: MilitaryDossier
var _military_workspace: Control
## 没有选中地块时（只开着军务档案），目录列必须收起，否则会露出空档案。
var _directory_available := true
var _construction_workspace: BuildingWorkspace
var _construction_entry_hint: Label
var _construction_feedback := ""
var _construction_ok := true
var _reset_tax_button: Button
var _clear_tax_confirmation: ConfirmationDialog

## 以下控件表都按“块 id”（根块为 "_root"，其余为 section id）索引，
## 每日补丁按 id 改值，不增删节点。
var _note_controls: Dictionary = {}
var _metric_controls: Dictionary = {}
var _gauge_controls: Dictionary = {}
var _list_caption_controls: Dictionary = {}
var _section_refs: Dictionary = {}
var _chart_controls: Dictionary = {}
var _badge_row: BadgeRow
## 军事页的撕纸台账（一张纸承载驻军/部队/训练/三行官营建筑）。
var _military_ledger
var _resource_list: ResourceList
var _cohort_list
var _building_list
var _market_list
var _family_list
var _pinned_cells := {}

var _kpi_values: Dictionary = {}
var _player_controller = null
var _settlement_rename: VBoxContainer
var _build_button: Button
var _military_button: Button
var _colonization_button: Button
var _diplomacy_button: Button
var _tax_context: Dictionary = {}
## 页尾税务节所属地块：给「全部」分组轴查国家税快照用。
var _tax_editors: Dictionary = {}
var _page_tax_editors: Array = []
var _page_tax_lane_summaries: Dictionary = {}
var _page_tax_section: Control = null
var _pending_tax: Dictionary = {}
var _draft_tax: Dictionary = {}
var _section_collapsed: Dictionary = {}
var _mobile_stack = InspectorMobileStack.new()


func set_pinned_cells(cells: Dictionary) -> void:
	_pinned_cells = cells
	_family_workspace.set_pinned_cells(cells)
	if is_instance_valid(_family_list): _family_list.set_pinned_cells(cells)

func _ready() -> void:
	if _content_box != null:
		return
	var close_button := SceneBindings.bind(self)
	if close_button == null:
		return
	IconButton.apply(close_button, &"action.close", IconButton.SMALL, "关闭")
	close_button.pressed.connect(func() -> void:
		if family_workspace_open():
			close_detail(false)
			close_requested.emit()
		elif detail_open():
			close_detail()
		else:
			close_requested.emit())
	if _build_button != null:
		_build_button.pressed.connect(func() -> void: DetailWorkspaces.toggle_building_workspace(self))
		_build_button.mouse_entered.connect(func() -> void: DetailWorkspaces.sync_build_dock(self, true))
		_build_button.mouse_exited.connect(func() -> void: DetailWorkspaces.sync_build_dock(self, false))
	if _military_button != null:
		_military_button.pressed.connect(func() -> void: DetailWorkspaces.toggle_military_workspace(self))
		_military_button.mouse_entered.connect(func() -> void:
			_state.military_button_hovered = true
			DetailWorkspaces.sync_build_dock(self))
		_military_button.mouse_exited.connect(func() -> void:
			_state.military_button_hovered = false
			DetailWorkspaces.sync_build_dock(self))
	if _state.military_close_button != null:
		_state.military_close_button.pressed.connect(func() -> void: close_detail())
	item_rect_changed.connect(func() -> void: DetailWorkspaces.sync_build_dock(self))
	visibility_changed.connect(func() -> void: DetailWorkspaces.sync_build_dock(self))
	_colonization_button.pressed.connect(func() -> void:
		colonization_requested.emit(_model.get("colonization_action", {})))
	if _diplomacy_button != null:
		_diplomacy_button.pressed.connect(func() -> void:
			var action: Dictionary = _model.get("diplomacy_action", {})
			if bool(action.get("available", false)):
				open_country_diplomacy_requested.emit(
					int(action.get("country_handle", 0)),
					int(action.get("country_slot", -1))))
	_clear_tax_confirmation.confirmed.connect(_on_category_tax_reset_confirmed)
	_object_detail_dialog.set_embedded(true)
	_object_detail_dialog.closed.connect(_on_detail_closed)
	_object_detail_dialog.construction_requested.connect(construction_requested.emit)
	_object_detail_dialog.colonization_requested.connect(
		func(family_handle: int, source_cell: int) -> void:
			family_colonization_requested.emit(family_handle, source_cell))
	_object_detail_dialog.tax_override_requested.connect(_on_tax_override_requested)
	_object_detail_dialog.tax_reset_requested.connect(_on_tax_reset_requested)
	_object_detail_dialog.tax_editing_finished.connect(
		_on_object_tax_editing_finished)
	_object_detail_dialog.trade_orders_page_requested.connect(
		func(offset: int) -> void: trade_orders_page_requested.emit(offset))
	_object_detail_dialog.trade_order_locate_requested.connect(
		func(cell_idx: int) -> void: trade_order_locate_requested.emit(cell_idx))
	_object_detail_dialog.good_chain_requested.connect(
		func(good_id: String, context: Dictionary) -> void:
			good_chain_requested.emit(good_id, context))
	_object_detail_dialog.good_detail_requested.connect(
		func(good_id: String) -> void:
			object_details_requested.emit({"kind": "good", "row_id": "market_%s" % good_id}))
	_family_workspace.closed.connect(_on_detail_closed)
	_family_workspace.colonization_requested.connect(
		func(family_handle: int, source_cell: int) -> void:
			family_colonization_requested.emit(family_handle, source_cell))
	if _military_dossier != null:
		_military_dossier.closed.connect(_on_detail_closed)
		_military_dossier.action_requested.connect(
			func(action: StringName, payload: Dictionary) -> void:
				military_dossier_action_requested.emit(action, payload))
		_military_dossier.army_selected.connect(
			func(handle: int) -> void: military_dossier_army_selected.emit(handle))
	_construction_workspace.closed.connect(func() -> void: close_detail())
	_construction_workspace.page_requested.connect(
		func(sector: String, search: String, sort: String, offset: int) -> void:
			DetailWorkspaces.on_construction_page_requested(self, sector, search, sort, offset))
	_construction_workspace.build_requested.connect(
		func(request: Dictionary) -> void: construction_requested.emit(request))
	_construction_workspace.macro_build_requested.connect(
		func(bid: String, cnt: int, bname: String) -> void:
			macro_construction_requested.emit(bid, cnt, bname))
	_construction_workspace.fold_action_requested.connect(
		func(action: Dictionary) -> void: construction_fold_action_requested.emit(action))
	(_kpi_cards[_kpi_cards.size() - 1] as DossierKpiCard).show_divider = false
	_chapter_nav.custom_minimum_size = Vector2(0.0, DossierChapterNav.HEIGHT)
	_chapter_nav.chapter_selected.connect(_on_tab_selected)
	resized.connect(_on_inspector_resized)
	_inspector_root.resized.connect(_sync_kpi_density)
	_inspector_root.visibility_changed.connect(_emit_population_discontent)
	_title_label.resized.connect(_fit_title_font)
	_settlement_rename = SettlementRename.instantiate()
	var rename_host: Node = _state.titles_box if _state.titles_box != null else _subtitle_label.get_parent()
	rename_host.add_child(_settlement_rename)
	var rename_button := _title_label.get_parent().get_node("SettlementRenameButton") as Button
	IconButton.apply(rename_button, &"action.rename", IconButton.SMALL, "改名，下一个结算日生效")
	_settlement_rename.bind_button(rename_button)
	_settlement_rename.set_player_controller(_player_controller)
	_sync_split_layout()


func set_model(model: Dictionary, _rebuild_visible: bool = true) -> void:
	LivePresentation.set_model(self, model, _rebuild_visible)


func set_player_controller(controller) -> void:
	LivePresentation.set_player_controller(self, controller)


func set_model_for_selection(model: Dictionary) -> void:
	LivePresentation.set_model_for_selection(self, model)


func apply_live_patch(patch: Dictionary) -> void:
	LivePresentation.apply_live_patch(self, patch)


func apply_published_gdp(gdp_kpi: Dictionary) -> void:
	LivePresentation.apply_published_gdp(self, gdp_kpi)


func set_tab_category(tab_id: String, category: Dictionary) -> void:
	LivePresentation.set_tab_category(self, tab_id, category)


func current_tab() -> String:
	return _current_tab


func select_tab(tab_id: String) -> void:
	if tab_id == _current_tab or not _has_tab(_model.get("tabs", []), tab_id):
		return
	_on_tab_selected(tab_id)


func economy_segment() -> String:
	return String(_state.economy_segment)


func select_economy_segment(segment_id: String) -> void:
	if segment_id not in ["population", "market", "buildings"]:
		return
	if _current_tab == "economy" and _state.economy_segment == segment_id:
		return
	_state.economy_segment = segment_id
	_state.economy_focus_row = ""
	_state.economy_focus_kind = ""
	_state.economy_focus_open = false
	_state.economy_focus_armed = false
	_open_economy_segment()


func focus_economy(segment_id: String, row_id: String, kind: String) -> void:
	if segment_id not in ["population", "market", "buildings"]:
		return
	_state.economy_segment = segment_id
	_state.economy_focus_row = row_id
	_state.economy_focus_kind = kind
	_state.economy_focus_open = true
	_state.economy_focus_armed = true
	_open_economy_segment()


func focus_economy_rank(row_id: String) -> void:
	var category: Dictionary = (_model.get("categories", {}) as Dictionary).get("overview", {})
	for key in ["output_ranks", "shortage_ranks"]:
		for raw in category.get(key, []):
			var row: Dictionary = raw
			if String(row.get("id", "")) != row_id:
				continue
			focus_economy(String(row.get("segment", "")), String(row.get("row_id", "")),
				String(row.get("kind", "")))
			return


func reset_for_world() -> void:
	LivePresentation.reset_for_world(self)


func visible_node_count() -> int:
	return _count_nodes(self)


func _apply_header(header: Dictionary, _live_patch: bool) -> void:
	LivePresentation._apply_header(self, header, _live_patch)


func _fit_title_font() -> void:
	LivePresentation._fit_title_font(self)


func _apply_kpis(kpis: Array, live_patch: bool) -> void:
	LivePresentation._apply_kpis(self, kpis, live_patch)


func _apply_colonization_action(action: Dictionary) -> void:
	LivePresentation._apply_colonization_action(self, action)


func _apply_diplomacy_action(action: Dictionary) -> void:
	LivePresentation._apply_diplomacy_action(self, action)


func _sync_kpi_density() -> void:
	LivePresentation._sync_kpi_density(self)


func _clear_block_controls() -> void:
	_note_controls.clear()
	_metric_controls.clear()
	_gauge_controls.clear()
	_list_caption_controls.clear()
	_section_refs.clear()
	_chart_controls.clear()
	_badge_row = null
	if _military_ledger != _state.military_workspace_ledger:
		_military_ledger = null
	_state.tax_hub = null
	_resource_list = null
	_cohort_list = null
	_building_list = null
	_market_list = null
	_family_list = null


func _render_content(reset_scroll: bool) -> void:
	LivePresentation._render_content(self, reset_scroll)


func _publish_population_discontent(category: Dictionary) -> void:
	LivePresentation._publish_population_discontent(self, category)


func _emit_population_discontent() -> void:
	LivePresentation._emit_population_discontent(self)


func _capture_tax_drafts() -> void:
	InspectorTaxDrafts._capture_tax_drafts(_draft_tax, _tax_editors, _pending_tax)


func _restore_tax_drafts() -> void:
	InspectorTaxDrafts._restore_tax_drafts(_draft_tax, _tax_editors, _pending_tax)


func _build_category_content(data: Dictionary) -> void:
	CategoryContent._build_category_content(self, data)


func _build_category_block(host: Control, data: Dictionary) -> void:
	CategoryContent._build_category_block(self, host, data)


## 军事页台账：节点树只在这里建一次（三个建筑行由组件自己在 _ready 建好），
## 之后的每日补丁只调 set_model 写值。
func _build_military_ledger(host: Control, model: Dictionary) -> void:
	if MilitaryCellLedgerScene == null:
		return
	var ledger := MilitaryCellLedgerScene.instantiate()
	host.add_child(ledger)
	ledger.set_preview_boundary(self)
	ledger.action_requested.connect(func(request: Dictionary) -> void:
		military_state_building_requested.emit(request))
	ledger.corps_roster_requested.connect(func(request: Dictionary) -> void:
		military_corps_roster_requested.emit(request))
	ledger.army_selected.connect(func(handle: int) -> void:
		military_army_selected.emit(handle))
	ledger.set_model(model)
	_military_ledger = ledger


func _build_row_list(host: Control, data: Dictionary, row_key: String,
		block_id: String) -> void:
	var rows: Array = data.get(row_key, [])
	_state.list_last_rows[row_key] = rows
	var sort_state: Dictionary = _state.list_sort_by_key.get(row_key, {})
	var header_spec: Dictionary = data.get("list_header", {})
	var header: InspectorColumnHeader = null
	if not header_spec.is_empty() and not rows.is_empty():
		header = ColumnHeaderScene.instantiate() as InspectorColumnHeader
		InspectorListSort.setup_header(header, header_spec, sort_state)
		host.add_child(header)
	var list: Control
	match row_key:
		"family_rows":
			_family_list = FamilyListScene.instantiate()
			_family_list.set_pinned_cells(_pinned_cells)
			_family_list.registry_requested.connect(family_registry_requested.emit)
			_family_list.pin_requested.connect(func(model: Dictionary) -> void:
				_family_workspace.pin_requested.emit(model))
			_family_list.dispatch_requested.connect(func(family_handle: int, source_cell: int) -> void:
				family_colonization_requested.emit(family_handle, source_cell))
			list = _family_list
		"cohort_rows":
			_cohort_list = CohortListScene.instantiate() as CohortList
			list = _cohort_list
		"resource_rows":
			_resource_list = ResourceListScene.instantiate() as ResourceList
			list = _resource_list
		"market_rows":
			_market_list = MarketListScene.instantiate()
			list = _market_list
		"building_rows":
			_building_list = BuildingListScene.instantiate() as BuildingList
			list = _building_list
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.connect(&"details_requested", _request_object_detail)
	list.call(&"set_rows", InspectorListSort.sort_rows(row_key, rows,
		String(sort_state.get("column", "")), bool(sort_state.get("descending", true))))
	host.add_child(list)
	InspectorListSort.bind_header(header, list, row_key, _state, rows)
	if data.has("list_caption"):
		var caption := NoteListScene.instantiate() as InspectorNoteList
		host.add_child(caption)
		_set_list_caption(caption, String(data.get("list_caption", "")))
		_list_caption_controls[block_id] = caption


func _set_list_caption(caption: InspectorNoteList, text: String) -> void:
	CategoryContent._set_list_caption(self, caption, text)


func _restore_lane_pending(editor: TaxLaneEditor, lane: Dictionary) -> void:
	TaxPanel._restore_lane_pending(self, editor, lane)


func _rebuild_tax_editor_registry() -> void:
	TaxPanel._rebuild_tax_editor_registry(self)


func _sync_page_tax_visibility() -> void:
	TaxPanel._sync_page_tax_visibility(self)


func _register_tax_editors(editors: Array) -> void:
	TaxPanel._register_tax_editors(self, editors)


func _register_tax_editor(editor: TaxLaneEditor) -> void:
	TaxPanel._register_tax_editor(self, editor)


func _on_tax_override_requested(
		scope: String,
		kind: String,
		item_id: String,
		rate: int,
		mode: int = 0
) -> void:
	TaxPanel._on_tax_override_requested(self, scope, kind, item_id, rate, mode)


func _on_tax_reset_requested(scope: String, kind: String, item_id: String) -> void:
	TaxPanel._on_tax_reset_requested(self, scope, kind, item_id)


func _mark_tax_pending(key: String, rate: int, receipt: Dictionary, op: String,
		mode: int = 0) -> void:
	TaxPanel._mark_tax_pending(self, key, rate, receipt, op, mode)


func show_tax_rejection(result: Dictionary) -> void:
	TaxPanel.show_tax_rejection(self, result)


func _resolve_tax_pending(context: Dictionary, category: Dictionary = {}) -> void:
	TaxPanel._resolve_tax_pending(self, context, category)


func _resolve_tax_editor_key(key: String) -> void:
	TaxPanel._resolve_tax_editor_key(self, key)


func _tax_key(kind: String, item_key: String) -> String:
	return TaxPanel._tax_key(self, kind, item_key)


func _update_reset_tax_button() -> void:
	TaxPanel._update_reset_tax_button(self)


func _request_category_tax_reset() -> void:
	TaxPanel._request_category_tax_reset(self)


func _on_category_tax_reset_confirmed() -> void:
	TaxPanel._on_category_tax_reset_confirmed(self)


func _apply_category_patch(data: Dictionary) -> void:
	CategoryContent._apply_category_patch(self, data)


func _apply_category_block_patch(data: Dictionary) -> void:
	CategoryContent._apply_category_block_patch(self, data)


func _add_collapsible_section(section: Dictionary, host: Control = null) -> VBoxContainer:
	return CollapsibleSection.append(self, section, host)


func _apply_section_texts(refs: Dictionary, section: Dictionary) -> void:
	if section.has("summary"):
		var summary := refs.summary as Label
		summary.text = String(section.get("summary", ""))
		summary.visible = not summary.text.is_empty()
	if section.has("caption"):
		var caption := refs.caption as Label
		caption.text = String(section.get("caption", ""))
		caption.visible = not caption.text.is_empty()


func _apply_section_chevron(chevron: IconBadge, collapsed: bool) -> void:
	chevron.set_semantic(
		&"action.chevron_right" if collapsed else &"action.chevron_down",
		UITokens.DOSSIER_INK_SOFT
	)


func _chapter_spec(tabs: Array) -> Array:
	var chapters := []
	for raw in tabs:
		var tab: Dictionary = raw
		chapters.append({
			"id": String(tab.get("id", "")),
			"label": String(tab.get("label", "")),
			"icon": IconBadge.normalize_icon(tab.get("icon", "")),
			"question": String(tab.get("tooltip", "")),
		})
	return chapters


func can_go_back_mobile_step() -> bool:
	return _mobile_stack.can_go_back(self)


func go_back_mobile_step() -> bool:
	return _mobile_stack.go_back(self)


func is_mobile_hierarchical() -> bool:
	return _mobile_stack.is_active(self)


func _on_inspector_resized() -> void:
	_sync_split_layout()
	_mobile_stack.sync(self)


func _animate_content_in() -> void:
	LivePresentation._animate_content_in(self)


func set_construction_model(model: Dictionary) -> void:
	DetailWorkspaces.set_construction_model(self, model)


func set_construction_feedback(message: String, ok: bool, building_id: String = "") -> void:
	DetailWorkspaces.set_construction_feedback(self, message, ok, building_id)


func building_workspace_open() -> bool:
	return DetailWorkspaces.building_workspace_open(self)


func military_workspace_open() -> bool:
	return DetailWorkspaces.military_workspace_open(self)


func set_military_cell_model(category: Dictionary) -> void:
	DetailWorkspaces.set_military_cell_model(self, category)


func toggle_military_workspace() -> bool:
	return DetailWorkspaces.toggle_military_workspace(self)


func open_military_workspace() -> void:
	DetailWorkspaces.open_military_workspace(self)


func release_military_ledger_busy() -> void:
	DetailWorkspaces.release_military_ledger_busy(self)


func set_military_ledger_feedback(message: String, ok: bool) -> void:
	DetailWorkspaces.set_military_ledger_feedback(self, message, ok)


func set_military_army_feedback(message: String, ok: bool) -> void:
	DetailWorkspaces.set_military_army_feedback(self, message, ok)


func request_construction_refresh() -> void:
	DetailWorkspaces.request_construction_refresh(self)


func open_construction_for_building(sector_id: String, search: String) -> void:
	DetailWorkspaces.open_construction_for_building(self, sector_id, search)


func show_military_dossier(payload: Dictionary) -> void:
	DetailWorkspaces.show_military_dossier(self, payload)


func refresh_military_dossier(payload: Dictionary) -> void:
	DetailWorkspaces.refresh_military_dossier(self, payload)


func military_dossier_open() -> bool:
	return DetailWorkspaces.military_dossier_open(self)


func military_dossier_identity() -> String:
	return DetailWorkspaces.military_dossier_identity(self)


func update_military_arm_order(state: Dictionary) -> void:
	DetailWorkspaces.update_military_arm_order(self, state)


func set_military_dossier_feedback(message: String, ok: bool) -> void:
	DetailWorkspaces.set_military_dossier_feedback(self, message, ok)


func set_directory_available(available: bool) -> void:
	DetailWorkspaces.set_directory_available(self, available)


func show_object_detail(payload: Dictionary) -> void:
	DetailWorkspaces.show_object_detail(self, payload)


func show_family_workspace(payload: Dictionary, animate: bool = true) -> void:
	DetailWorkspaces.show_family_workspace(self, payload, animate)


func refresh_family_workspace(payload: Dictionary) -> void:
	DetailWorkspaces.refresh_family_workspace(self, payload)


func family_workspace_open() -> bool:
	return DetailWorkspaces.family_workspace_open(self)


func refresh_object_detail(payload: Dictionary) -> void:
	DetailWorkspaces.refresh_object_detail(self, payload)


func _on_object_tax_editing_finished() -> void:
	DetailWorkspaces._on_object_tax_editing_finished(self)


func _apply_deferred_object_detail_refresh() -> void:
	DetailWorkspaces._apply_deferred_object_detail_refresh(self)


func _request_object_detail(request: Dictionary) -> void:
	DetailWorkspaces._request_object_detail(self, request)


func close_detail(notify: bool = true) -> void:
	DetailWorkspaces.close_detail(self, notify)


func detail_open() -> bool:
	return DetailWorkspaces.detail_open(self)


func set_compact_detail_mode(compact: bool) -> void:
	DetailWorkspaces.set_compact_detail_mode(self, compact)


func set_list_wing_enabled(enabled: bool) -> void:
	DetailWorkspaces.set_list_wing_enabled(self, enabled)


func has_list_wing() -> bool:
	return DetailWorkspaces.has_list_wing(self)


func list_wing_open() -> bool:
	return DetailWorkspaces.list_wing_open(self)


func _notify_list_wing_changed() -> void:
	DetailWorkspaces._notify_list_wing_changed(self)


func _unhandled_key_input(event: InputEvent) -> void:
	if military_dossier_open() and _military_dossier.handle_order_key(event):
		get_viewport().set_input_as_handled()
		return
	if not visible or not detail_open() or not (event is InputEventKey) \
			or not event.pressed or event.echo or event.keycode != KEY_ESCAPE:
		return
	close_detail()
	get_viewport().set_input_as_handled()


func _build_construction_entry(host: Control, entry_data: Dictionary) -> void:
	DetailWorkspaces._build_construction_entry(self, host, entry_data)
func _open_building_workspace() -> void:
	DetailWorkspaces._open_building_workspace(self)
func toggle_building_workspace() -> bool:
	return DetailWorkspaces.toggle_building_workspace(self)
func build_dock_left_edge() -> float:
	return DetailWorkspaces.build_dock_left_edge(self)
func build_dock_reserved_width() -> float:
	return DetailWorkspaces.build_dock_reserved_width(self)
func build_dock_portrait_top_reserve() -> float:
	return DetailWorkspaces.build_dock_portrait_top_reserve(self)
func set_build_dock_bottom_clearance(clearance: float) -> void:
	DetailWorkspaces.set_build_dock_bottom_clearance(self, clearance)
func _show_detail_shell() -> void:
	DetailWorkspaces._show_detail_shell(self)
func _on_detail_closed() -> void:
	DetailWorkspaces._on_detail_closed(self)
func _set_family_chrome(active: bool) -> void:
	DetailWorkspaces._set_family_chrome(self, active)
func _sync_split_layout() -> void:
	DetailWorkspaces._sync_split_layout(self)
func _open_economy_segment() -> void:
	LivePresentation._open_economy_segment(self)
func _on_tab_selected(tab_id: String) -> void:
	LivePresentation._on_tab_selected(self, tab_id)
func _restore_tab_scroll(tab_id: String) -> void:
	LivePresentation._restore_tab_scroll(self, tab_id)
func _request_tab_data_if_missing(tab_id: String) -> void:
	LivePresentation._request_tab_data_if_missing(self, tab_id)
func _category_structure(data: Dictionary) -> String:
	return LivePresentation._category_structure(self, data)
func _tabs_signature(tabs: Array) -> String:
	return LivePresentation._tabs_signature(self, tabs)
func _has_tab(tabs: Array, tab_id: String) -> bool:
	return LivePresentation._has_tab(self, tabs, tab_id)


func _count_nodes(node: Node) -> int:
	var count := 1
	for child in node.get_children():
		count += _count_nodes(child)
	return count


func _build_admin_district_section(host: Control, info: Dictionary) -> void:
	InspectorDistrictCard.build(self, host, info)

func sync_portrait_sheet_handle(active: bool, detent_id: StringName) -> void:
	_mobile_stack.sync_portrait_sheet_handle(self, active, detent_id)
