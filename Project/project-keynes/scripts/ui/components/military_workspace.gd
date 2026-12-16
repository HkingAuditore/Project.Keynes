extends Control
class_name MilitaryWorkspace

const ArmyConflictRows = preload("res://scripts/ui/components/military_army_conflict_rows.gd")
const ForceTarget = preload("res://scripts/ui/components/military_force_target.gd")
const MilitaryTableRows = preload("res://scripts/ui/components/military_table_rows.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchSliderPad = preload("res://scripts/ui/components/touch_slider_pad.gd")
const PlayerControllerScript = preload("res://scripts/game/player_controller.gd")
const VIEW_MODEL_SCRIPT = preload("res://scripts/ui/military_view_model.gd")
const UnitRosterScript = preload("res://scripts/ui/components/military/military_unit_roster.gd")

signal dossier_requested(kind: String, id: int, cell: int)
signal peace_negotiation_requested(war_id: int)
signal locate_cell_requested(cell: int)
signal target_cells_requested(cells: PackedInt32Array)

const LIVE_REFRESH_INTERVAL_MSEC := 200
const TARGET_COMMIT_DELAY_SEC := 0.25
const NARROW_WIDTH := 820.0
const HEADCOUNT_MAX := 50000.0
const BUDGET_MAX := 50000.0
const CHAPTER_NAV_PAD := 22.0
const CHAPTER_NAV_MIN_WIDTH := 330.0
const SMALL_BUTTON := Vector2(0, 28)

var _alerts := preload("res://scripts/ui/components/military/military_alerts.gd").new()
var _mobilization := preload("res://scripts/ui/components/military/military_mobilization_panel.gd").new()
var _reserve := preload("res://scripts/ui/components/military/military_reserve_panel.gd").new()
var _aim := preload("res://scripts/ui/components/military/military_war_aim_panel.gd").new()
var _campaigns := preload("res://scripts/ui/components/military/military_campaign_summary.gd").new()
var _front_command := preload("res://scripts/ui/components/military/military_front_command.gd").new()
var _digest := preload("res://scripts/ui/components/military/military_corps_digest.gd").new()
var _corps_page := preload("res://scripts/ui/components/military/military_corps_page.gd").new()
var _vm = VIEW_MODEL_SCRIPT.new()
var _model: Dictionary = {}
var _chapter := "overview"
var _compact := false
var _narrow := false
var _player_controller = null
var _last_refresh_ms := -LIVE_REFRESH_INTERVAL_MSEC
var _refresh_pending := false
var _pending_model: Dictionary = {}
var _refresh_timer: Timer
var _scroll_by_chapter: Dictionary = {}
var _signatures: Dictionary = {}
var _selected_army := 0
var _selected_war := 0
var _front_scroll: Array[int] = []
var _forces: Dictionary = {}
var _war_data: Dictionary = {}
var _slider_dragging := false
## 目标滑条的待提交值（`_target_pending_mode >= 0` 即视为有），防止快照追上前跳回旧值。
var _target_pending_mode := -1
var _target_pending_value := -1.0
var _pending_forces: Dictionary = {}
var _target_commit_timer: Timer
var _flash_text := ""
var _summoned := false

@onready var _chapter_nav: DossierChapterNav = %ChapterNav
@onready var _status_label: Label = %StatusLabel
@onready var _viewport: ScrollContainer = %PageViewport
@onready var _kpi_strip: PanelContainer = %KpiStrip
@onready var _kpi_row: GridContainer = %KpiRow
@onready var _pages := {
	"overview": %OverviewPage, "forces": %ForcesPage, "armies": %ArmiesPage, "war": %WarPage,
}

@onready var _composition_bar: DossierStackedBar = %CompositionBar
@onready var _deployment_bar: DossierStackedBar = %DeploymentBar
@onready var _spend_bar: DossierStackedBar = %SpendBar
@onready var _overview_insights: InsightList = %OverviewInsights
@onready var _overview_war_banner: PanelContainer = %WarBannerCard
@onready var _overview_war_kicker: Label = %WarKicker
@onready var _overview_war_link: Button = %WarLink

@onready var _mode_headcount: Button = %ModeHeadcount
@onready var _mode_budget: Button = %ModeBudget
@onready var _target_minus: Button = %TargetMinus
@onready var _target_slider: HSlider = %TargetSlider
@onready var _target_plus: Button = %TargetPlus
@onready var _target_fill: Button = %TargetFillBarracks
@onready var _target_value: Label = %TargetValue
@onready var _target_value_icon: TextureRect = %TargetValueIcon
@onready var _cost_caption: Label = %CostCaption
@onready var _cost_icon: TextureRect = %CostIcon
@onready var _cost_value: Label = %CostValue
@onready var _quality_best: Button = %QualityBest
@onready var _quality_cheap: Button = %QualityCheap
@onready var _toggle_auto_retrain: Button = %ToggleAutoRetrain
@onready var _toggle_levy: Button = %ToggleLevy
@onready var _toggle_auto_discharge: Button = %ToggleAutoDischarge
@onready var _share_summary: Label = %ShareSummary
@onready var _clear_shares: Button = %ClearSharesButton
@onready var _share_bar: DossierStackedBar = %ShareBar
@onready var _unit_roster = %UnitRoster
@onready var _barracks_caption: Label = %BarracksCaption
@onready var _barracks_table: DossierLedgerTable = %BarracksTable
@onready var _training_card: PanelContainer = %TrainingCard
@onready var _training_caption: Button = %TrainingCaption
@onready var _training_table: DossierLedgerTable = %TrainingTable

@onready var _army_caption: Button = %ArmyCaption
@onready var _army_table: DossierLedgerTable = %ArmyTable
@onready var _convoy_caption: Label = %ConvoyCaption
@onready var _convoy_table: DossierLedgerTable = %ConvoyTable
@onready var _procurement_label: Label = %ProcurementLabel

@onready var _war_cards: Array = [%WarCard0, %WarCard1, %WarCard2]
@onready var _war_empty: Control = %WarEmpty
@onready var _declare_table: DossierLedgerTable = %DeclareTable
@onready var _declare_empty: Label = %DeclareEmpty
@onready var _declare_caption: Label = %DeclareCaption
@onready var _front_list: DossierBarList = %FrontList
@onready var _front_empty: Label = %FrontEmpty


func _ready() -> void:
	MilitaryPaperStyle.style_workspace(self, _kpi_strip)
	%OverviewPage.add_child(_alerts)
	%OverviewPage.move_child(_alerts, 0)
	_alerts.inspect.connect(_inspect_alert)
	%OverviewGrid.add_child(_digest)
	_digest.corps_requested.connect(open_corps)
	_overview_insights.item_activated.connect(_inspect_readiness)
	_pages["corps"] = %CorpsChapter
	%CorpsChapter.add_child(_corps_page)
	%CorpsChapter.move_child(_corps_page, 0)
	_corps_page.command_requested.connect(func(id: int): dossier_requested.emit("field", id, -1))
	for link: Button in [_army_caption, _training_caption]:
		MilitaryPaperStyle.ink_link(link)
		link.toggled.connect(func(_pressed): _refresh_now())
	var policy_toggle := get_node_or_null("%PolicyToggle") as Button
	if policy_toggle != null:
		MilitaryPaperStyle.ink_link(policy_toggle)
		policy_toggle.toggled.connect(func(on: bool): %PolicyRow.visible = on; policy_toggle.text = ("▾  " if on else "▸  ") + "征募与换装条例")
	_corps_page.submit = _request
	_corps_page.deployment_requested.connect(_deploy_corps)
	_mobilization.submit = _request
	%ForcesPage.add_child(_mobilization)
	%ForcesPage.move_child(_mobilization, 0)
	_reserve.open_front.connect(open_front_command)
	_reserve.submit = _request
	%ArmiesPage.add_child(_reserve)
	%ArmiesPage.move_child(_reserve, 0)
	_front_command.submit = _request
	_front_command.selection_changed.connect(_aim.show_line)
	_front_command._report.bind_workspace(self)
	%WarPage.add_child(_front_command)
	%WarPage.add_child(_campaigns)
	%WarPage.move_child(_campaigns, %WarLowerGrid.get_index())
	%WarPage.move_child(_front_command, %WarGrid.get_index() + 1)
	_front_command.visible = false
	%WarPage.add_child(_aim)
	%WarPage.move_child(_aim, %WarGrid.get_index() + 1)
	_chapter_nav.set_chapters(_chapter_definitions(), _chapter)
	_size_chapter_nav()
	_chapter_nav.chapter_selected.connect(select_chapter)
	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	add_child(_refresh_timer)
	_refresh_timer.timeout.connect(_flush_pending_refresh)
	_target_commit_timer = Timer.new()
	_target_commit_timer.one_shot = true
	_target_commit_timer.wait_time = TARGET_COMMIT_DELAY_SEC
	add_child(_target_commit_timer)
	_target_commit_timer.timeout.connect(_commit_target)
	IconButton.apply_with_text(_overview_war_link, &"military.war.front", "查看战事",
		IconButton.SMALL, "打开战争与战线")
	IconButton.apply_with_text(_mode_headcount, &"military.plan.target", "人数",
		IconButton.MEDIUM, "按目标兵力设置", true)
	IconButton.apply_with_text(_mode_budget, &"metric.treasury", "预算",
		IconButton.MEDIUM, "按每日军费设置", true)
	IconButton.apply_with_text(_quality_best, &"military.plan.quality", "优先",
		IconButton.MEDIUM, "优先采购更高品质装备", true)
	IconButton.apply_with_text(_quality_cheap, &"metric.treasury", "节省",
		IconButton.MEDIUM, "优先采购价格较低的合格装备", true)
	IconButton.apply_with_text(_toggle_auto_retrain, &"military.plan.training", "自动换装",
		IconButton.SMALL, "装备过时时自动改训", true)
	IconButton.apply_with_text(_toggle_levy, &"military.plan.target", "缺员征召",
		IconButton.SMALL, "兵营缺员时强制征召", true)
	IconButton.apply_with_text(_toggle_auto_discharge, &"action.back", "超编退伍",
		IconButton.SMALL, "超过目标时自动退伍", true)
	for button in [_overview_war_link, _mode_headcount, _mode_budget, _quality_best,
			_quality_cheap, _toggle_auto_retrain, _toggle_levy, _toggle_auto_discharge,
			_target_minus, _target_plus, _target_fill, _clear_shares]:
		button.focus_mode = Control.FOCUS_ALL
		button.custom_minimum_size = Vector2(button.custom_minimum_size.x,
			maxf(button.custom_minimum_size.y, 34.0))
		UIAnimation.bind_tactile_button(button)
	_mode_headcount.focus_neighbor_right = _mode_headcount.get_path_to(_mode_budget)
	_mode_budget.focus_neighbor_left = _mode_budget.get_path_to(_mode_headcount)
	_quality_best.focus_neighbor_right = _quality_best.get_path_to(_quality_cheap)
	_quality_cheap.focus_neighbor_left = _quality_cheap.get_path_to(_quality_best)
	_overview_war_link.pressed.connect(select_chapter.bind("war"))
	for card in _war_cards:
		card.set_action("议和")
		card.action_requested.connect(func(war_id: int) -> void: peace_negotiation_requested.emit(war_id))
		card.gui_input.connect(_on_war_card_input.bind(card))
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_target_minus.visible = false
	_target_plus.visible = false
	_bind_forces()
	_bind_armies()
	_bind_war()
	var kpi_targets := ["forces", "forces", "morale", "armies"]
	for card in _kpi_row.get_children():
		var idx := card.get_index()
		(card as DossierKpiCard).dense = true
		(card as DossierKpiCard).show_divider = idx < _kpi_row.get_child_count() - 1
		if idx < kpi_targets.size():
			card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			card.gui_input.connect(_on_kpi_input.bind(kpi_targets[idx]))
	_apply_chapter_visibility()
	if TouchUI.is_short_viewport() or ViewportProfile.is_portrait(self):
		set_compact(true)
	# Themes and container sizes settle one frame later; without this second pass
	# a workspace mounted before the player theme keeps the icon-only tab row.
	call_deferred("_refresh_layout")


func _refresh_layout() -> void:
	if not is_node_ready(): return
	_signatures.erase("__layout_stamp__")
	_apply_layout()
func _bind_forces() -> void:
	_target_slider.drag_started.connect(func() -> void: _slider_dragging = true)
	_target_slider.drag_ended.connect(_on_target_drag_ended)
	_target_slider.value_changed.connect(_on_target_value_changed)
	_target_minus.pressed.connect(func() -> void: ForceTarget.step_target(self, -1))
	_target_plus.pressed.connect(func() -> void: ForceTarget.step_target(self, 1))
	_target_fill.pressed.connect(func() -> void: ForceTarget.set_target_to_barracks(self))
	_clear_shares.pressed.connect(func() -> void: ForceTarget.clear_all_shares(self))
	TouchSliderPad.attach_to(_target_value, _target_slider, {
		"title": func() -> String: return "每日军费预算" if _mode_budget.button_pressed else "目标常备兵力",
		"commit": func(_v: float) -> void: _commit_target(),
	})
	_mode_headcount.pressed.connect(_on_target_mode.bind(0))
	_mode_budget.pressed.connect(_on_target_mode.bind(1))
	_quality_best.pressed.connect(func() -> void: ForceTarget.on_quality_policy(self, 0))
	_quality_cheap.pressed.connect(func() -> void: ForceTarget.on_quality_policy(self, 1))
	_toggle_auto_retrain.toggled.connect(_on_toggle.bind(
		PlayerControllerScript.COMMAND_MILITARY_AUTO_RETRAIN))
	_toggle_levy.toggled.connect(_on_toggle.bind(PlayerControllerScript.COMMAND_MILITARY_LEVY))
	_toggle_auto_discharge.toggled.connect(_on_toggle.bind(
		PlayerControllerScript.COMMAND_MILITARY_AUTO_DISCHARGE))
	_share_bar.set_segments("", [])
	_share_bar.show_legend = false
	_share_bar.segment_clicked = _on_share_bar_clicked
	_unit_roster.empty_text = "暂无已解锁兵种"
	_unit_roster.share_step.connect(_on_roster_step)
	_unit_roster.share_set.connect(func(unit_id: String, bp: int) -> void:
		ForceTarget.set_unit_share(self, unit_id, bp))
	_barracks_table.empty_text = "尚无兵营"
	_barracks_table.row_selected.connect(func(cell) -> void: locate_cell_requested.emit(int(cell)))
	_barracks_table.row_action.connect(_on_barracks_action)
	_barracks_table.set_columns([
		{"id": "name", "label": "驻地", "kind": "text", "expand": true, "min_width": 84.0},
		{"id": "posts", "label": "兵额", "kind": "number", "width": 68.0, "optional": true},
		{"id": "fill", "label": "在驻", "kind": "bar", "width": 124.0},
		{"id": "quota", "label": "配额", "kind": "number", "width": 68.0, "optional": true},
		{"id": "actions", "label": "", "kind": "actions", "width": 40.0, "sortable": false},
	], "fill")
	_training_table.empty_text = ""
	_training_table.row_selected.connect(func(id) -> void: _locate_training(int(id)))
	_training_table.set_columns([
		{"id": "unit", "label": "改训", "kind": "text", "expand": true, "min_width": 96.0},
		{"id": "count", "label": "人数", "kind": "number", "width": 68.0},
		{"id": "progress", "label": "进度", "kind": "bar", "width": 128.0},
	], "progress")


func _bind_armies() -> void:
	_army_table.empty_text = ""
	_army_table.row_selected.connect(func(handle) -> void: _open_army_dossier(int(handle)))
	_army_table.row_action.connect(_on_army_action)
	_army_table.set_columns([
		{"id": "name", "label": "军团", "kind": "text", "expand": true, "min_width": 104.0},
		{"id": "heads", "label": "兵力", "kind": "number", "width": 68.0},
		{"id": "power", "label": "攻 / 防", "kind": "text", "width": 78.0, "optional": true},
		{"id": "morale", "label": "士气", "kind": "bar", "width": 112.0},
		{"id": "supply", "label": "补给", "kind": "bar", "width": 112.0, "optional": true},
		{"id": "actions", "label": "", "kind": "actions", "width": 36.0, "sortable": false},
	], "heads")
	_convoy_table.empty_text = ""
	_convoy_table.row_selected.connect(_on_convoy_selected)
	_convoy_table.set_columns([
		{"id": "route", "label": "路线", "kind": "text", "expand": true, "min_width": 120.0},
		{"id": "goods", "label": "货物", "kind": "text", "width": 90.0, "optional": true},
		{"id": "risk", "label": "被截风险", "kind": "bar", "width": 118.0},
		{"id": "eta", "label": "到达", "kind": "text", "width": 68.0},
	], "risk")


func _bind_war() -> void:
	_declare_table.empty_text = ""
	_declare_table.row_selected.connect(_on_declare_selected)
	_declare_table.row_action.connect(_on_declare_action)
	_declare_table.set_columns([
		{"id": "name", "label": "邻国", "kind": "text", "expand": true, "min_width": 110.0},
		{"id": "capital", "label": "首府", "kind": "text", "width": 96.0, "optional": true},
		{"id": "cells", "label": "边域", "kind": "number", "width": 56.0, "optional": true},
		{"id": "state", "label": "状态", "kind": "text", "width": 104.0},
		{"id": "actions", "label": "", "kind": "actions", "width": 64.0, "sortable": false},
	], "name", false)
	_front_list.row_height = 24.0
	_front_list.label_width = 136.0
	_front_list.value_width = 108.0
	_front_list.selectable = true
	# 点战线 = 打开战线档案，镜头同时落到该扇区。
	_front_list.row_selected.connect(_on_front_selected)
	_front_command.bind_chart(_front_list)


func _chapter_definitions() -> Array:
	var definitions: Array = []
	for chapter in VIEW_MODEL_SCRIPT.CHAPTERS:
		definitions.append({"id": String(chapter.id), "label": String(chapter.label),
			"icon": chapter.icon, "question": ""})
	return definitions


## Width the chapter nav needs for icon + label tabs. DossierChapterNav lays each
## tab out as ICON + 6 + text width + 16 and flips to icon-only the moment the
## row does not fit, so measure with the same font and padding it draws with.
func _chapter_nav_width() -> float:
	var width := 0.0
	for chapter in _chapter_definitions():
		var text_width := UITokens.dossier_font("sans_strong").get_string_size(
			String(chapter.label), HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			DossierChapterNav.FONT_SIZE).x
		width += ceilf(text_width + DossierChapterNav.ICON + CHAPTER_NAV_PAD)
	return minf(maxf(CHAPTER_NAV_MIN_WIDTH, width), maxf(220.0, size.x - 16.0)) if size.x > 1.0 else maxf(CHAPTER_NAV_MIN_WIDTH, width)


func _size_chapter_nav() -> void:
	if _chapter_nav == null:
		return
	# DossierChapterNav's _init fills the row; the military toolbar has nothing to
	# the right of the tabs, so both the scene and the script keep it shrunk.
	_chapter_nav.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var width := _chapter_nav_width()
	if absf(_chapter_nav.custom_minimum_size.x - width) > 0.5:
		_chapter_nav.custom_minimum_size = Vector2(width, DossierChapterNav.HEIGHT)
		_chapter_nav.call_deferred("_relayout")


# ── shell API (CountryPanel) ────────────────────────────────────────────

func set_model(model: Dictionary) -> void:
	if is_node_ready():
		_army_caption.set_pressed_no_signal(false)
		_training_caption.set_pressed_no_signal(false)
	_pending_model = model if model != null else {}
	_refresh_pending = true
	_signatures.clear()
	_flush_pending_refresh()


func refresh_model(model: Dictionary) -> void:
	# Coalesce complete publications. Event handlers keep using the model that
	# produced the visible widgets until the next draw or chapter change.
	_pending_model = model if model != null else {}
	_refresh_pending = true
	var elapsed := Time.get_ticks_msec() - _last_refresh_ms
	if elapsed < LIVE_REFRESH_INTERVAL_MSEC and _refresh_timer != null:
		if _refresh_timer.is_stopped():
			_refresh_timer.start(float(LIVE_REFRESH_INTERVAL_MSEC - elapsed) / 1000.0)
		return
	_flush_pending_refresh()


func set_compact(compact: bool) -> void:
	_compact = compact or TouchUI.is_short_viewport() or ViewportProfile.is_portrait(self)
	_apply_layout()


func set_player_controller(controller) -> void:
	_player_controller = controller
	# The view model names zones and targets through the same session object.
	_vm.set_player_controller(controller)


func player_controller():
	return _player_controller


func current_chapter() -> String:
	return _chapter


func view_model():
	return _vm


func chapter_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for chapter in VIEW_MODEL_SCRIPT.CHAPTERS:
		ids.append(String(chapter.id))
	return ids


func select_chapter(chapter_id: String) -> void:
	if not chapter_ids().has(chapter_id):
		return
	if chapter_id == _chapter:
		_refresh_now()
		return
	_scroll_by_chapter[_chapter] = _viewport.scroll_vertical
	_chapter = chapter_id
	_chapter_nav.select(chapter_id)
	_apply_chapter_visibility()
	_refresh_now()
	UIAnimation.crossfade(_viewport, UITokens.ANIM_FAST)
	_viewport.scroll_vertical = int(_scroll_by_chapter.get(chapter_id, 0))


func open_logistics(front: int) -> bool:
	if not _vm.available():
		return false
	select_chapter("armies")
	_viewport.scroll_vertical = 0
	if front == 0:
		return true
	if not _reserve.focus_front(front):
		return false
	_scroll_to_supply.call_deferred(front)
	return true


func _scroll_to_supply(front: int) -> void:
	if _chapter == "armies" and _reserve.is_visible_in_tree() and _reserve._selected() == front:
		_viewport.ensure_control_visible(_reserve._fronts)


func open_corps(id: int) -> bool:
	for row in _vm.snapshot().get("corps", []):
		if row.id == id and not row.closing:
			select_chapter("corps")
			_corps_page._select(id)
			_viewport.scroll_vertical = 0
			return true
	return false


func _deploy_corps(id: int) -> void:
	_flush_pending_refresh()
	if not _front_command.begin_deployment(_vm, id, _corps_page, open_front_command):
		_flash("当前没有可用战线", true)


func focus_army(army_handle: int) -> void:
	_selected_army = army_handle
	_army_caption.set_pressed_no_signal(true)
	select_chapter("corps")
	_viewport.ensure_control_visible.call_deferred(_army_caption)


func _inspect_readiness(item: Dictionary) -> void:
	match item.id:
		"equipment":
			_training_caption.set_pressed_no_signal(true)
			select_chapter("forces")
			_viewport.ensure_control_visible.call_deferred(_training_caption)
		"morale": focus_army(_selected_army)
		"supply": open_logistics(0)
		_:
			select_chapter("forces")
			_viewport.scroll_vertical = 0


## A map edge is transient. Never silently redirect a vanished front to the
## first line in a war, or to a different war with a similar name.
func open_front_command(war: int, front: int) -> bool:
	if not _vm.available() or war <= 0 or front <= 0:
		return false
	for row in _vm.snapshot().get("fronts", []):
		if row.war_id != war or row.front_id != front:
			continue
		_selected_war = war
		select_chapter("war")
		if _selected_war != war or not _front_command._lines.has(front):
			return false
		_front_command.focus(front)
		# First open can reflow WarGrid after deferred calls. Resolve only the
		# latest selection once, after container sorting, before drawing.
		_front_scroll = [war, front]
		if not RenderingServer.frame_pre_draw.is_connected(_scroll_to_front):
			RenderingServer.frame_pre_draw.connect(_scroll_to_front, CONNECT_ONE_SHOT)
		return true
	return false


func _scroll_to_front() -> void:
	if _chapter == "war" and _front_command.is_visible_in_tree() \
			and _front_scroll == [_selected_war, _front_command._id(_front_command._front)]:
		# Align the command paper, not just the last button of its wrapping row.
		var column := _viewport.get_node("PageColumn") as Control
		var origin := column.get_global_transform().affine_inverse() * _front_command.global_position
		_viewport.scroll_vertical = roundi(origin.y)
	_front_scroll.clear()


## 外壳让面板跳到某场战争（例如从总览点「议和」）：切到战争章节即可。
func open_peace_for(war_id: int) -> void:
	_selected_war = war_id
	select_chapter("war")
	_refresh_now()


# ── refresh ─────────────────────────────────────────────────────────────

func _flush_pending_refresh() -> void:
	if not _refresh_pending:
		return
	_refresh_now()


func _refresh_now() -> void:
	if _refresh_pending:
		if _refresh_timer != null:
			_refresh_timer.stop()
		_refresh_pending = false
		_last_refresh_ms = Time.get_ticks_msec()
		_model = _pending_model
		_pending_model = {}
		_vm.configure(_model)
	if not is_node_ready():
		return
	_apply_layout()
	if not _vm.available():
		_show_status(_vm.reason() if not _vm.reason().is_empty() else "尚无军事机构", true)
		_kpi_strip.visible = false
		for page in _pages.values():
			(page as Control).visible = false
		return
	if _status_label.visible and _flash_text.is_empty():
		_status_label.visible = false
	_apply_chapter_visibility()
	match _chapter:
		"overview":
			_refresh_overview()
		"forces":
			_refresh_forces()
		"corps":
			_corps_page.refresh(_vm)
			_refresh_armies()
		"armies":
			_reserve.refresh(_vm)
			_refresh_armies()
			_reserve.place_convoys(%LogisticsGrid, %ArmiesPage)
		"war":
			_refresh_war()


func _apply_chapter_visibility() -> void:
	for chapter_id in _pages:
		(_pages[chapter_id] as Control).visible = chapter_id == _chapter and _vm.available()
	_kpi_strip.visible = _chapter == "overview" and _vm.available()


func _apply_layout() -> void:
	var narrow := _compact or ViewportProfile.is_portrait(self) or size.x < NARROW_WIDTH
	var kpi_cols := 2 if ((narrow and size.x <= 1.0) or (size.x > 1.0 and size.x < 680.0)) else 4
	var themed := _chapter_nav.has_theme_stylebox("pressed", "PKChapterTab")
	_size_chapter_nav()
	var stamp := "%s|%s|%d" % [narrow, themed, kpi_cols]
	if stamp == String(_signatures.get("__layout_stamp__", "")):
		return
	_signatures["__layout_stamp__"] = stamp
	_narrow = narrow
	var columns := 1 if narrow else 2
	var training: Array = _forces.get("training", [])
	for grid in [%OverviewGrid, %WarGrid]:
		(grid as GridContainer).columns = columns
	(%ForcesGrid as GridContainer).columns = 1 if (narrow or training.is_empty()) else 2
	(%ArmyGrid as GridContainer).columns = 1
	(%WarLowerGrid as GridContainer).columns = 1
	if _kpi_row != null:
		_kpi_row.columns = kpi_cols
		for card in _kpi_row.get_children():
			(card as DossierKpiCard).show_divider = (card.get_index() % kpi_cols) < kpi_cols - 1
	_rescale_type()
	warn_if_unbound()


## The screenshot fixture and unit tests mount the workspace without a live
## session. A real session always has a generator; when it does not, every name
## and target list here would render a placeholder, so say so once.
func warn_if_unbound() -> void:
	if _summoned or _model.is_empty():
		return
	if _vm.session_bound():
		return
	_summoned = true
	push_warning("MilitaryWorkspace: model mounted without generator/player "
		+ "controller; region, country and target names fall back to indexes.")


func session_bound() -> bool:
	return _vm.session_bound()


## Player-facing copy must not grow past its siblings: the KPI value, the target
## value and the war score were 22–30px inside their own bands. Nothing here is
## larger than the 18px value style used by the other dossier workspaces.
func _rescale_type() -> void:
	for label in [_target_value]:
		(label as Label).add_theme_font_size_override("font_size", UITokens.FONT_VALUE)
	for card in _war_cards:
		(card as Control).set_type_scale(UITokens.FONT_VALUE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		_apply_layout()
	# The workspace also lives in galleries and tests that never call
	# set_model; the tab row and the grid columns still have to be laid out.
	if what == NOTIFICATION_POST_ENTER_TREE:
		call_deferred("_refresh_layout")


func _changed(key: String, value) -> bool:
	var signature := var_to_str(value)
	if String(_signatures.get(key, "")) == signature: return false
	_signatures[key] = signature
	return true


# ── overview ────────────────────────────────────────────────────────────

func _inspect_alert(country: int, war: int, front: int, code: String) -> void:
	_flush_pending_refresh() # Revalidate the clicked identity against the newest alert list.
	_alerts.route(self, country, war, front, code)


func _refresh_overview() -> void:
	_alerts.refresh(_vm.snapshot(), _vm.front_rows())
	_digest.refresh(_vm.snapshot())
	var data: Dictionary = _vm.build("overview")
	var kpis: Array = data.get("kpis", [])
	var cards := _kpi_row.get_children()
	for index in range(cards.size()):
		if index < kpis.size():
			(cards[index] as DossierKpiCard).set_metric(kpis[index])
	if _changed("overview_bars", [data.composition, data.training_note, data.deployment, data.deployment_total, data.spend]):
		_composition_bar.set_segments("兵员构成", data.composition, String(data.training_note))
		_deployment_bar.set_segments("部署", data.deployment, String(data.deployment_total))
		_spend_bar.set_segments("军费分项（30 日均）", data.spend, "", true)

	# Dense KPIs show only national totals. Keep actionable exceptions visible.
	var insights: Array = data.insights
	var actions := {"equipment": "查看训练队列", "morale": "查看军团", "supply": "查看后勤"}
	for item in insights:
		item["action"] = actions.get(item.id, "查看动员")
	%InsightNote.visible = not insights.is_empty()
	if _changed("overview_insights", insights):
		_overview_insights.set_items(insights)
	var wars: Array = data.get("wars", [])
	if _overview_war_banner != null:
		_overview_war_banner.visible = not wars.is_empty()
	_overview_war_kicker.visible = not wars.is_empty()
	if not wars.is_empty():
		var lead: Dictionary = wars[0]
		var enemy := String(lead.get("enemy_name", "敌国"))
		var score_text := String(lead.get("score_text", ""))
		_overview_war_kicker.text = "交战中 · 对 %s（战争分 %s）" % [enemy, score_text] \
			if wars.size() == 1 else "进行中的战争 · %d 场（对 %s 等）" % [wars.size(), enemy]
	_overview_war_link.visible = not wars.is_empty()


func _on_kpi_input(event: InputEvent, target_chapter: String) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		if target_chapter == "morale": focus_army(_selected_army)
		elif target_chapter == "armies": open_logistics(0)
		else: select_chapter(target_chapter)


# ── forces ──────────────────────────────────────────────────────────────

func _refresh_forces() -> void:
	_mobilization.refresh(_vm)
	_forces = ForceTarget.apply_pending_forces(self, _vm.build("forces"))
	var snapshot_mode := int(_forces.get("target_mode", 0))
	var raw := float(_forces.get("target_value", 0))
	var snapshot_value := raw if snapshot_mode == 0 \
		else raw / MilitaryViewModel.MONEY_SCALE
	if _target_pending_mode >= 0 and snapshot_mode == _target_pending_mode \
			and is_equal_approx(snapshot_value, _target_pending_value):
		_target_pending_mode = -1
		_target_pending_value = -1.0
	var mode := _target_pending_mode if _target_pending_mode >= 0 else snapshot_mode
	_mode_headcount.set_pressed_no_signal(mode == 0)
	_mode_budget.set_pressed_no_signal(mode == 1)
	var active_value := _target_slider.value if (_slider_dragging or _target_pending_mode >= 0) \
		else snapshot_value
	ForceTarget.sync_target_slider_range(self, mode, active_value)
	if not _slider_dragging and _target_pending_mode < 0:
		_target_slider.set_value_no_signal(snapshot_value)
	var posts := int(_vm.snapshot().get("post_count", 0))
	_target_fill.visible = mode == 0 and posts > 0
	if _target_fill.visible:
		_target_fill.tooltip_text = "设为兵营总兵额（%s 人）" % _count(posts)
	_update_target_readout()
	_mode_quality_sync(int(_forces.get("quality_policy", 0)))
	_toggle_auto_retrain.set_pressed_no_signal(bool(_forces.get("auto_retrain", true)))
	_toggle_levy.set_pressed_no_signal(bool(_forces.get("levy_enabled", true)))
	_toggle_auto_discharge.set_pressed_no_signal(bool(_forces.get("auto_discharge", false)))
	var assigned := int(_forces.get("share_total", 0))
	var remainder := maxi(0, 10000 - assigned)
	_share_summary.text = String(_forces.get("share_summary", "已配 %.0f%% · 民兵 %.0f%%" % [assigned / 100.0, remainder / 100.0]))
	_clear_shares.visible = assigned > 0
	var roster_stamp := [_forces.get("shares", []), assigned, _forces.get("militia_unlocked", true), _forces.get("unlocked_count", 0), _forces.get("gate_known", false), _forces.get("daily_wage", 0.0)]
	if _changed("shares", roster_stamp):
		_share_bar.set_segments("", _forces.shares)
		_apply_unit_roster(_forces)
	_barracks_caption.text = String(_forces.get("barracks_caption", ""))
	if _changed("barracks", _forces.barracks):
		_apply_barracks(_forces.barracks)
	var training: Array = _forces.get("training", [])
	_training_card.visible = not training.is_empty()
	if training.is_empty(): _training_caption.set_pressed_no_signal(false)
	_training_table.visible = _training_caption.button_pressed
	_training_caption.visible = not training.is_empty()
	(%ForcesGrid as GridContainer).columns = 1 if (_narrow or training.is_empty()) else 2
	if not training.is_empty():
		var waiting := training.filter(func(row): return not row.ready).size()
		_training_caption.text = ("▾  " if _training_table.visible else "▸  ") + String(_forces.training_caption) + (
			"　%d 笔待装备" % waiting if waiting else "")
	if _changed("training", _forces.training):
		_apply_training(_forces.training)


func _mode_quality_sync(policy: int) -> void:
	_quality_best.set_pressed_no_signal(policy == 0)
	_quality_cheap.set_pressed_no_signal(policy == 1)


## 名册只列国家现在真的能编成的兵种；民兵作为“剩余份额”的持有者在行尾出现。
func _apply_unit_roster(forces: Dictionary) -> void:
	_unit_roster.empty_text = String(forces.get("roster_empty_text", "尚未解锁兵种"))
	_unit_roster.set_units(forces.get("units", []))


func _apply_barracks(rows: Array) -> void: MilitaryTableRows._apply_barracks(_barracks_table, rows)
func _apply_training(rows: Array) -> void: MilitaryTableRows._apply_training(_training_table, rows)
func _update_target_readout() -> void: ForceTarget._update_target_readout(self)
func _on_target_value_changed(_value: float) -> void: ForceTarget._on_target_value_changed(self, _value)
func _on_target_drag_ended(_changed_value: bool) -> void: ForceTarget._on_target_drag_ended(self, _changed_value)
func _commit_target() -> void: ForceTarget._commit_target(self)
func _on_target_mode(mode: int) -> void: ForceTarget._on_target_mode(self, mode)
func _submit_target(mode: int) -> void: ForceTarget._submit_target(self, mode)
func _on_toggle(enabled: bool, command: StringName) -> void: ForceTarget.on_toggle(self, enabled, command)
func _on_roster_step(unit_id: String, delta_bp: int) -> void: ForceTarget._on_roster_step(self, unit_id, delta_bp)
func _on_share_bar_clicked(unit_id: String, ratio: float) -> void: ForceTarget._on_share_bar_clicked(self, unit_id, ratio)
func _on_barracks_action(cell, action_id: String) -> void: ForceTarget.on_barracks_action(self, int(cell), action_id)


func _locate_training(order_id: int) -> void:
	for row in _forces.get("training", []):
		if int(row.id) == order_id and int(row.cell) >= 0:
			locate_cell_requested.emit(int(row.cell))


func _refresh_armies() -> void: ArmyConflictRows._refresh_armies(self)
func _apply_army_rows(rows: Array) -> void: ArmyConflictRows._apply_army_rows(self, rows)
func _apply_convoys(convoys: Array) -> void: ArmyConflictRows._apply_convoys(self, convoys)
func _on_army_action(handle, action_id: String) -> void: ArmyConflictRows._on_army_action(self, handle, action_id)
func _open_army_dossier(handle: int) -> void: ArmyConflictRows._open_army_dossier(self, handle)
func _army_cell(handle: int) -> int: return ArmyConflictRows._army_cell(self, handle)
func selected_army() -> int: return ArmyConflictRows.selected_army(self)
func set_selected_army(army_handle: int) -> void: ArmyConflictRows.set_selected_army(self, army_handle)
func _on_convoy_selected(convoy_id) -> void: ArmyConflictRows._on_convoy_selected(self, convoy_id)
func _refresh_war() -> void: ArmyConflictRows._refresh_war(self)
func _refresh_declare(data: Dictionary) -> void: ArmyConflictRows._refresh_declare(self, data)
func _on_war_card_input(event: InputEvent, card: Control) -> void: ArmyConflictRows._on_war_card_input(self, event, card)
func _on_declare_selected(row_id) -> void: ArmyConflictRows._on_declare_selected(self, row_id)
func _on_declare_action(row_id, action_id: String) -> void: ArmyConflictRows._on_declare_action(self, row_id, action_id)
func _declare_row(row_id: int) -> Dictionary: return ArmyConflictRows._declare_row(self, row_id)
func _refresh_fronts(data: Dictionary) -> void: ArmyConflictRows._refresh_fronts(self, data)
func _on_front_selected(row_id) -> void: ArmyConflictRows._on_front_selected(self, row_id)
func _request(id: StringName, args: Dictionary) -> Dictionary: return ArmyConflictRows._request(self, id, args)


func _flash(text: String, danger: bool) -> void:
	_flash_text = text
	_show_status(text, danger)
	get_tree().create_timer(4.0).timeout.connect(func() -> void:
		if _flash_text == text:
			_flash_text = ""
			_status_label.visible = false)


func _show_status(text: String, danger: bool) -> void: ArmyConflictRows._show_status(self, text, danger)
static func _count(value) -> String: return MilitaryTableRows._count(value)
static func _compact_count(value) -> String: return MilitaryTableRows._compact_count(value)
static func _percent(value) -> String: return MilitaryTableRows._percent(value)
static func _tone(value: float) -> Color: return MilitaryTableRows._tone(value)
