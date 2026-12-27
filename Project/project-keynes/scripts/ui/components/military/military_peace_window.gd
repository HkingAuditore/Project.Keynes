extends Control
class_name MilitaryPeaceWindow

## Dedicated peace-negotiation window (design §12.3 / §14.3).
##
## It is deliberately NOT a modal: the panel docks on the left, the map stays
## visible and every map click becomes a cession pick while the window is open.
## This mirrors ColonizationPlannerPanel's "map-first editing surface" contract:
## the panel consumes map clicks, Esc leaves, the right mouse button stays a
## camera pan, and no dimmer / no pause is introduced.
##
## Everything the window draws comes from MilitaryPeaceViewModel (read-only).
## This script owns only the UI draft (which terms are ticked, which cells are
## picked) and turns it into `peace.propose` terms — it never mutates game state.
## All controls live in military_peace_window.tscn; runtime code only writes
## values (see tests/ui/ui_scene_structure_test.gd).

const PeaceViewModelScript = preload("res://scripts/ui/military_peace_view_model.gd")
const MilitaryViewModelScript = preload("res://scripts/ui/military_view_model.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchValueFieldScript = preload("res://scripts/ui/components/touch_value_field.gd")
const TouchInspectable = preload("res://scripts/ui/components/touch_inspectable.gd")
const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const MapWorkModePillScene := preload("res://scenes/ui/mobile/map_work_mode_pill.tscn")

signal closed()
signal submit_requested(payload: Dictionary)
signal offer_response_requested(payload: Dictionary)
signal draft_changed(cells: PackedInt32Array)
signal locate_cell_requested(cell: int)

const REFRESH_INTERVAL_MSEC := 200
const PANEL_MIN_WIDTH := 560.0
const PANEL_MAX_WIDTH := 760.0
## Below this panel width (~620px content width), the 4×150px KPI band stacks 2×2.
const NARROW_WIDTH := 720.0
const CEDE_ROW_HEIGHT := 22.0
const CEDE_LIST_MIN := 48.0
## Keep the scroll viewport a little taller than the rows it shows: the last row's
## descenders otherwise land exactly on the clip line and read as cut off.
const CEDE_LIST_PAD := 8.0
## Four rows are enough to read the draft; the map is the real picker.
const CEDE_LIST_MAX := 104.0
## Native refuses a repeat proposal for 30 days after a rejection
## (military_core_war.cpp: `day - last_rejected_offer < 30`). Until the snapshot
## exports that day, the window keeps the same window locally from the submit day.
const PEACE_COOLDOWN_DAYS := 30

var _war_id := 0
var _auto_block_text := ""
var _model: Dictionary = {}
var _pvm = PeaceViewModelScript.new()
var _controller = null
var _draft: Dictionary = {}
var _data: Dictionary = {}
var _ready_done := false
var _last_refresh_ms := -REFRESH_INTERVAL_MSEC
var _refresh_pending := false
var _refresh_timer: Timer
var _submitted_day := -1
var _cooldown_until := -1
var _offer_responded_id := 0
var _status_text := ""
var _status_danger := false
var _narrow := false
var _kpis: Array = []
var _logs: Array = []
var _map_pick_mode := false
var _map_pick_button: Button
var _map_pick_pill: Control

@onready var _peace_icon: IconBadge = %PeaceIcon
@onready var _title: Label = %PeaceTitle
@onready var _close: Button = %CloseButton
@onready var _subtitle: Label = %Subtitle
@onready var _status: Label = %Status
@onready var _scroll: ScrollContainer = %Scroll
@onready var _kpi_grid: GridContainer = %KpiGrid
@onready var _kpi0: Control = %Kpi0
@onready var _kpi1: Control = %Kpi1
@onready var _kpi2: Control = %Kpi2
@onready var _kpi3: Control = %Kpi3
@onready var _losses: Label = %Losses
@onready var _parts: DossierBarList = %PartsList
@onready var _log0: Label = %Log0
@onready var _log1: Label = %Log1
@onready var _log2: Label = %Log2
@onready var _incoming_note: PanelContainer = %IncomingOfferNote
@onready var _incoming_meta: Label = %IncomingMeta
@onready var _incoming_summary: Label = %IncomingSummary
@onready var _accept_offer: Button = %AcceptOfferButton
@onready var _reject_offer: Button = %RejectOfferButton
@onready var _terms_kicker: Label = %TermsKicker
@onready var _terms_price: Label = %TermsPrice
@onready var _white: CheckBox = %PeaceWhite
@onready var _cede_count: Label = %CedeCount
@onready var _cede_scroll: ScrollContainer = %CedeScroll
@onready var _ceding_list: MilitaryToggleList = %CedingList
@onready var _cede_caption: Label = %CedeCaption
@onready var _lump: CheckBox = %PeaceLump
@onready var _lump_label: Label = %LumpLabel
@onready var _lump_icon: Control = %LumpIcon
@onready var _lump_amount: SpinBox = %LumpAmount
@onready var _install: CheckBox = %PeaceInstall
@onready var _install_label: Label = %InstallLabel
@onready var _install_icon: Control = %InstallIcon
@onready var _install_amount: SpinBox = %InstallAmount
@onready var _install_count_row: HBoxContainer = %InstallCountRow
@onready var _install_count: SpinBox = %InstallCount
@onready var _install_total: Label = %InstallTotal
@onready var _annex: CheckBox = %PeaceAnnex
@onready var _annex_hint: Label = %AnnexHint
@onready var _footer_readout: Label = %FooterReadout
@onready var _footer_band: Label = %FooterBand
@onready var _submit: Button = %Submit


func _ready() -> void:
	if _ready_done:
		return
	_ready_done = true
	_peace_icon.set_semantic(&"military.war.peace", UITokens.DOSSIER_OXBLOOD)
	IconButton.apply(_close, &"action.close", IconButton.SMALL, "关闭议和")
	IconButton.apply_with_text(_submit, &"military.war.peace", "递交", IconButton.SMALL,
		"递交当前和约草案")
	IconButton.apply_with_text(_white, &"military.war.truce", "白和平", IconButton.SMALL,
		"双方维持现状", true)
	IconButton.apply_with_text(_lump, &"metric.treasury", "一次赔款", IconButton.SMALL,
		"一次性支付赔款", true)
	IconButton.apply_with_text(_install, &"metric.treasury", "分期赔款", IconButton.SMALL,
		"按期支付赔款", true)
	IconButton.apply_with_text(_annex, &"military.war.score", "吞并", IconButton.SMALL,
		"割让对方剩余领土", true)
	for button in [_close, _submit, _accept_offer, _reject_offer, _white, _lump, _install, _annex]:
		button.focus_mode = Control.FOCUS_ALL
		button.custom_minimum_size = Vector2(button.custom_minimum_size.x,
			maxf(button.custom_minimum_size.y, 44.0))
		UIAnimation.bind_tactile_button(button)
	_submit.focus_neighbor_left = _submit.get_path_to(_close)
	_close.focus_neighbor_right = _close.get_path_to(_submit)
	_kpis = [_kpi0, _kpi1, _kpi2, _kpi3]
	for card in _kpis:
		var kpi := card as DossierKpiCard
		kpi.dense = true
		kpi.show_divider = false
	_logs = [_log0, _log1, _log2]
	for label in _logs:
		(label as Label).visible = false
	_parts.diverging = true
	_parts.row_height = CEDE_ROW_HEIGHT
	_parts.label_width = 64.0
	_parts.value_width = 44.0
	_parts.visible = false
	_ceding_list.row_toggled.connect(_on_row_toggled)
	_white.toggled.connect(_on_white_toggled)
	_lump.toggled.connect(_on_term_toggled.bind("lump"))
	_install.toggled.connect(_on_term_toggled.bind("install"))
	_annex.toggled.connect(_on_term_toggled.bind("annex"))
	for spin in [_lump_amount, _install_amount, _install_count]:
		(spin as SpinBox).value_changed.connect(_on_amount_changed)
	if TouchUI.is_touch():
		for pair in [[_lump_amount, "一次赔款金额"], [_install_amount, "每期赔款金额"], [_install_count, "分期期数"]]:
			var sp := pair[0] as SpinBox
			var field := TouchValueFieldScript.new()
			field.attach(sp, {
				"title": String(pair[1]),
				"show_modes": false,
				"allow_negative": false,
				"commit": func(text: String, _m: int) -> void:
					if text.is_valid_int() or text.is_valid_float():
						sp.value = clampf(text.to_float(), sp.min_value, sp.max_value),
			})
		TouchInspectable.bind_disabled_reason(_submit, "暂不可递交和约",
			func() -> String: return _blocked_reason())
	_close.pressed.connect(close_panel)
	_submit.pressed.connect(_on_submit)
	_accept_offer.pressed.connect(_on_offer_response.bind(true))
	_reject_offer.pressed.connect(_on_offer_response.bind(false))
	_ensure_map_pick_button()
	_refresh_timer = Timer.new()
	_refresh_timer.one_shot = true
	add_child(_refresh_timer)
	_refresh_timer.timeout.connect(_flush_pending_refresh)
	_draft = PeaceViewModelScript.empty_draft()
	if is_inside_tree() and get_viewport() != null:
		get_viewport().size_changed.connect(_layout)
	visible = false


# ── shell API ────────────────────────────────────────────────────────────

func set_player_controller(controller) -> void:
	_controller = controller


func is_open() -> bool:
	return visible


func open(war_id: int, model: Dictionary) -> void:
	if not _ready_done:
		_ready()
	_war_id = int(war_id)
	_model = model if model != null else {}
	_pvm.configure(_model)
	_draft = _pvm.opening_draft(_war_id)
	_lump_amount.set_value_no_signal(_draft.amount)
	_install_amount.set_value_no_signal(_draft.install_amount)
	_install_count.set_value_no_signal(_draft.install_count)
	_data = {}
	_submitted_day = -1
	_cooldown_until = -1
	_offer_responded_id = 0
	_status_text = ""
	_status_danger = false
	_auto_block_text = ""
	_set_map_pick_mode(false)
	visible = true
	_layout()
	_refresh_now()
	UIAnimation.fade_slide_in(self, Vector2(-24.0, 0.0), UITokens.ANIM_MED)


## Daily / command-settle refresh: 200 ms coalescing, same contract as the
## military workspace. Values are rewritten, nodes are never rebuilt.
func refresh_model(model: Dictionary) -> void:
	if not visible or not _ready_done:
		return
	_model = model if model != null else {}
	_pvm.configure(_model)
	var now := Time.get_ticks_msec()
	if now - _last_refresh_ms < REFRESH_INTERVAL_MSEC:
		# The old stamp must stop authorizing submission before the deferred repaint.
		var quote: Dictionary = _data.get("terms", {})
		if (quote.get("ok", false) or quote.get("pending", false)) and not _pvm.quote_matches(quote, _war_id, _draft):
			_data.terms = {"ok": false, "pending": true, "reason": ""}
			_fill_readout(_data)
		if not _refresh_pending:
			_refresh_pending = true
			_refresh_timer.start(
				float(REFRESH_INTERVAL_MSEC - (now - _last_refresh_ms)) / 1000.0)
		return
	_refresh_now()


func close_panel() -> void:
	if not visible:
		return
	_set_map_pick_mode(false)
	visible = false
	if _refresh_timer != null:
		_refresh_timer.stop()
	_refresh_pending = false
	_clear_highlights()
	closed.emit()


func is_map_pick_mode() -> bool: return visible and _map_pick_mode

func exit_map_pick_mode() -> void: _set_map_pick_mode(false)

func _exit_tree() -> void:
	if _map_pick_pill != null and is_instance_valid(_map_pick_pill):
		_map_pick_pill.queue_free()
		_map_pick_pill = null

func _ensure_map_pick_button() -> void:
	if _map_pick_button != null or _cede_count == null or _cede_count.get_parent() == null:
		return
	_map_pick_button = UIControlParts.button()
	_map_pick_button.name = "MapPickCedeButton"
	_map_pick_button.text = "地图选地"
	preload("res://scripts/ui/components/military/military_kit.gd").illustrate(_map_pick_button, &"military.plan.target")
	_map_pick_button.theme_type_variation = &"PKHUDButton"
	_map_pick_button.custom_minimum_size = Vector2(96.0, maxf(32.0, TouchUI.dense_units()))
	_map_pick_button.visible = false
	_map_pick_button.pressed.connect(func() -> void: _set_map_pick_mode(true))
	_cede_count.get_parent().add_child(_map_pick_button)


func _set_map_pick_mode(active: bool) -> void:
	_map_pick_mode = active
	for child in get_children():
		if child is CanvasItem:
			(child as CanvasItem).visible = not active
	self_modulate = Color(1.0, 1.0, 1.0, 0.0) if active else Color.WHITE
	mouse_filter = Control.MOUSE_FILTER_IGNORE if active else Control.MOUSE_FILTER_STOP
	if active:
		size = Vector2.ZERO
		var pill := _ensure_map_pick_pill()
		if pill != null:
			pill.call("present", {
				"id": &"peace_cede_pick",
				"icon_key": &"military.war.peace",
				"prompt": _map_pick_prompt(),
				"return_label": "回到议和",
				"show_cancel": false,
				"on_return": func() -> void: _set_map_pick_mode(false),
			})
	else:
		if _map_pick_pill != null and is_instance_valid(_map_pick_pill):
			_map_pick_pill.call("dismiss", &"peace_cede_pick")
		if visible and _ready_done:
			_layout()


func _ensure_map_pick_pill() -> Control:
	if _map_pick_pill != null and is_instance_valid(_map_pick_pill):
		return _map_pick_pill
	var host: Node = ViewportProfile.modal_host_for(self)
	if host == null:
		host = get_parent()
	if host == null:
		return null
	_map_pick_pill = MapWorkModePillScene.instantiate() as Control
	_map_pick_pill.name = "PeaceMapPickPill"
	host.add_child(_map_pick_pill)
	return _map_pick_pill


func _map_pick_prompt() -> String:
	var quote: Dictionary = _data.get("terms", {})
	var prefix := "割地 %d 格" % draft_cells().size()
	if quote.get("pending", false):
		return prefix + "　评估中…"
	if not quote.get("ok", false):
		return prefix + "　" + String(quote.get("reason", ""))
	var margin := float(quote.willing) - float(quote.price)
	var verdict := "可接受" if margin >= 0 else "差 %s 分" % _compact(-margin)
	return "%s　总价 %s　意愿 %s　%s" % [prefix, _compact(quote.price), _compact(quote.willing), verdict]


func _update_pick_prompt(text := "") -> void:
	if _map_pick_mode and is_instance_valid(_map_pick_pill):
		_map_pick_pill.call("update_prompt", text if text else _map_pick_prompt())


func set_command_result(result: Dictionary) -> void:
	var ok := bool(result.get("ok", false))
	if ok:
		_submitted_day = maxi(_submitted_day, _current_day())
		_set_status("", false)
	else:
		_offer_responded_id = 0
		_set_status(String(result.get("message", "议和未递交，请稍后重试。")), true)
	_refresh_now()


## The map click entry. Returns true when the click was consumed by the draft,
## false only when the window is not the active surface.
func handle_map_cell(cell: int) -> bool:
	if not visible or cell < 0:
		return false
	if _refresh_pending:
		_refresh_now()
	if not _data.get("ok", false):
		return true
	if cell in candidate_cells() or cell in draft_cells():
		_toggle_cell(cell)
	else:
		_set_status("此格不可割让。", true)
		_update_pick_prompt("此格不可割让　·　" + _map_pick_prompt())
	return true


func draft_terms() -> Array: return PeaceViewModelScript.peace_terms(_draft)

func draft_cells() -> PackedInt32Array: return PeaceViewModelScript.selected_cells(_draft)

func candidate_cells() -> PackedInt32Array:
	return _data.get("cession", {}).get("candidates", PackedInt32Array())


func debug_snapshot() -> Dictionary:
	return {
		"war_id": _war_id,
		"day": _current_day(),
		"draft": _draft.duplicate(true),
		"terms": draft_terms(),
		"candidates": candidate_cells(),
		"selected": draft_cells(),
		"incoming_offer": _data.get("incoming_offer", {}),
		"submitted_day": _submitted_day,
		"cooldown_until": _cooldown_until,
		"submit_blocked": _blocked_reason(),
		"status": _status_text,
	}


# ── layout ───────────────────────────────────────────────────────────────

func _layout() -> void:
	if not is_inside_tree() or not _ready_done:
		return
	if _map_pick_mode:
		if _map_pick_pill != null and is_instance_valid(_map_pick_pill):
			_map_pick_pill.call("layout_in_host", ViewportProfile.safe_size_for(self))
		return
	var parent_ctrl := get_parent() as Control
	var host_size := parent_ctrl.size if parent_ctrl != null and parent_ctrl.size.x > 1.0 and parent_ctrl.size.y > 1.0 else get_viewport().get_visible_rect().size
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	# While the open tween runs it owns `position`; writing the resting offset here
	# would cancel the slide halfway (same guard the inspector uses).
	var touch := TouchUI.is_touch()
	var is_portrait := ViewportProfile.is_portrait_size(host_size)
	var width := 0.0
	if is_portrait:
		width = maxf(280.0, host_size.x - 16.0)
		var height := maxf(240.0, roundf(host_size.y * 0.52) - 8.0)
		if not has_meta("_ui_active_tween"):
			position = Vector2(8.0, host_size.y - height - 8.0)
		size = Vector2(width, height)
	else:
		var top_y := (PlayerTopBar.BAR_HEIGHT + 4.0) if host_size.y >= 540.0 else 8.0
		if not has_meta("_ui_active_tween"):
			position = Vector2(UITokens.ARCHIVE_EDGE_INSET, top_y)
		width = roundf(host_size.x * (0.46 if touch else 0.42))
		width = clampf(width, 460.0 if touch else PANEL_MIN_WIDTH, PANEL_MAX_WIDTH)
		width = minf(width, maxf(300.0, host_size.x - UITokens.ARCHIVE_EDGE_INSET * 2.0))
		var bottom_reserve := UITokens.ARCHIVE_EDGE_INSET if touch \
			else (CountryActionBar.BAR_HEIGHT + UITokens.ARCHIVE_EDGE_INSET)
		size = Vector2(width, maxf(200.0, host_size.y - top_y - bottom_reserve))
	# 720p docking only leaves ~380 px for the scroll; two KPIs in one row keep the
	# whole terms block above the fold, the other two numbers move into the
	# 战况 header line.
	_narrow = width < NARROW_WIDTH
	var columns := 2 if _narrow else 4
	if _kpi_grid.columns != columns:
		_kpi_grid.columns = columns


# ── refresh ──────────────────────────────────────────────────────────────

func _flush_pending_refresh() -> void:
	_refresh_timer.stop()
	if not visible or not _ready_done:
		return
	if _refresh_pending:
		_refresh_now()
	elif _data.get("terms", {}).get("pending", false):
		_data.terms = _pvm.poll_quote(_war_id, _draft)
		_fill_readout(_data)


func _refresh_now() -> void:
	if not visible or not _ready_done:
		return
	_refresh_pending = false
	_refresh_timer.stop()
	_last_refresh_ms = Time.get_ticks_msec()
	_layout()
	var data: Dictionary = _pvm.peace_model(_war_id, _draft)
	var previous := candidate_cells()
	var selected: PackedInt32Array = _data.get("cession", {}).get("cells", PackedInt32Array())
	var opening := _data.is_empty()
	_data = data
	if not bool(data.get("ok", false)):
		_show_ended(String(data.get("reason", "该战争已经结束。")))
		return
	if opening or previous != candidate_cells():
		_paint_candidates()
	if opening or selected != draft_cells():
		_paint_draft_highlights()
	_map_pick_button.visible = not candidate_cells().is_empty()
	_fill_war(data)
	_fill_incoming_offer(data)
	_fill_terms(data)
	_fill_readout(data)
	_track_cooldown(data)


func _fill_war(data: Dictionary) -> void:
	var war: Dictionary = data.get("war", {})
	var situation: Dictionary = data.get("situation", {})
	_title.text = "与%s议和" % String(war.get("enemy_name", "敌国"))
	_subtitle.text = "战争分 %s · 已战 %d 日 · %s · 伤亡 %s : %s" % [
		String(war.get("score_text", "0")),
		int(situation.get("days", 0)), String(war.get("role", "")),
		_compact(float(war.get("our_losses", 0))),
		_compact(float(war.get("enemy_losses", 0)))]
	var kpis: Array = situation.get("kpis", [])
	var shown := 2 if _narrow else kpis.size()
	for index in range(_kpis.size()):
		var card := _kpis[index] as DossierKpiCard
		card.visible = index < shown
		if card.visible:
			card.set_metric(kpis[index])
	var enemy_owned := int(situation.get("enemy_owned", -1))
	var front_count := int(situation.get("front_count", 0))
	var tail := "全境沦陷" if bool(situation.get("fully_occupied", false)) \
		else "%d 处战线" % front_count
	if not String(war.get("separate_note", "")).is_empty():
		tail += "\n" + String(war.separate_note)
	_losses.text = "敌土 %d 格 · %s" % [enemy_owned, tail] if enemy_owned >= 0 else tail
	var parts: Array = situation.get("parts", [])
	_parts.visible = not parts.is_empty()
	if _parts.visible:
		_parts.set_rows(parts)
	_paint_log(situation.get("log", []))


func _paint_log(rows: Array) -> void:
	for index in range(_logs.size()):
		var label := _logs[index] as Label
		label.visible = index < rows.size()
		if label.visible:
			var row: Dictionary = rows[index]
			label.text = "%s · %s · %s" % [WorldClock.date_text_for_day(int(row.get("day", 0))),
				String(row.get("kind", "战事")), String(row.get("text", ""))]


func _fill_terms(data: Dictionary) -> void:
	var cession: Dictionary = data.get("cession", {})
	var annex: Dictionary = data.get("annex", {})
	var day := int(data.get("day", -1))
	var total := int(cession.get("total", 0))
	var checked := int(cession.get("checked", 0))
	_white.set_pressed_no_signal(bool(_draft.get("white", false)))
	_lump.set_pressed_no_signal(bool(_draft.get("lump", false)))
	_install.set_pressed_no_signal(bool(_draft.get("install", false)))
	_annex.set_pressed_no_signal(bool(_draft.get("annex", false)))
	var lump_on := bool(_draft.get("lump", false))
	var install_on := bool(_draft.get("install", false))
	_lump_label.visible = lump_on
	_lump_icon.visible = lump_on
	_lump_amount.editable = lump_on
	_lump_amount.visible = lump_on
	_install_label.visible = install_on
	_install_icon.visible = install_on
	_install_amount.editable = install_on
	_install_amount.visible = install_on
	_install_count_row.visible = install_on
	_install_count.editable = install_on
	_install_count.visible = install_on
	_install_total.visible = install_on
	_install_total.text = _compact(
		_install_amount.value * _install_count.value) if install_on else ""
	_annex.disabled = not bool(annex.get("can", false))
	_annex_hint.text = "" if bool(annex.get("can", false)) else (
		"需对方全境沦陷且由我方独占" if not bool(annex.get("fully_occupied", false))
		else "需我方独占其全部领土")
	_annex.tooltip_text = _annex_hint.text
	_cede_count.text = "已选 %d / %d 格" % [checked - int(cession.get("invalid", 0)), total] if total > 0 else "无可割让地块"
	_cede_caption.text = _cede_caption_text(cession)
	_cede_caption.remove_theme_color_override("font_color")
	if total > 0 and checked == 0:
		_cede_caption.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	var checked_map := {}
	for cell in cession.get("cells", PackedInt32Array()):
		checked_map[int(cell)] = true
	_ceding_list.set_rows(cession.get("rows", []), checked_map)
	_cede_scroll.custom_minimum_size.y = clampf(
		CEDE_ROW_HEIGHT * float(cession.get("rows", []).size()) + CEDE_LIST_PAD,
		CEDE_LIST_MIN, CEDE_LIST_MAX)
	_install_count.tooltip_text = "每 30 日一期，共 2–12 期" if day >= 0 else ""


func _cede_caption_text(cession: Dictionary) -> String:
	if cession.get("invalid", 0):
		return "已失效 %d 格 · 取消勾选后可重新估价" % cession.invalid
	var total := int(cession.get("total", 0))
	if total <= 0:
		return ""
	if bool(cession.get("capped", false)):
		return "列出前 %d 格及其他已选地块" % PeaceViewModelScript.MAX_LIST_CELLS
	return ""


func _fill_readout(data: Dictionary) -> void:
	var terms: Dictionary = data.get("terms", {})
	_update_pick_prompt()
	var band := int(terms.get("band", -1))
	_footer_readout.text = ""
	if terms.get("pending", false):
		_terms_price.text = "评估中…"
		_refresh_timer.start(float(REFRESH_INTERVAL_MSEC) / 1000.0)
	elif not terms.get("ok", false):
		_terms_price.text = ""
	else:
		var price := float(terms.price)
		var willing_v := float(terms.willing)
		_terms_price.text = "条款总价 %s 分" % _compact(price)
		var margin := willing_v - price
		var verdict := "余 %s 分" % _compact(margin) if margin >= 0.0 \
			else "尚差 %s 分" % _compact(-margin)
		_footer_readout.text = "意愿 %s　%s" % [_compact(willing_v), verdict]
	_footer_band.visible = band >= 0
	if band < 0:
		_footer_band.text = ""
	else:
		_footer_band.text = MilitaryViewModelScript.BAND_LABELS[band]
		_footer_band.add_theme_color_override("font_color",
			[UITokens.DOSSIER_OXBLOOD, UITokens.DOSSIER_BRASS, UITokens.DOSSIER_VERDIGRIS][band])
	var blocked := _blocked_reason()
	_submit.disabled = blocked != "" or _is_waiting_submission()
	_submit.tooltip_text = blocked
	# 禁用原因常显；只接管自己写过的状态文字，避免盖住「递交中 / 冷却」等回执，
	# 也避免 _set_status() 回写 _status_text 后旧的禁用原因清不掉。
	if not blocked.is_empty() and not terms.get("pending", false):
		if _status_text.is_empty() or _status_text == _auto_block_text:
			_auto_block_text = blocked
			_set_status(blocked, true)
		else:
			_set_status(_status_text, _status_danger)
	elif _status_text == _auto_block_text and not _auto_block_text.is_empty():
		_auto_block_text = ""
		_set_status("", false)
	else:
		_set_status(_status_text, _status_danger)


func _track_cooldown(data: Dictionary) -> void:
	var day := int(data.get("day", -1))
	if _submitted_day < 0 or day <= _submitted_day:
		return
	if _cooldown_until <= day:
		_cooldown_until = _submitted_day + PEACE_COOLDOWN_DAYS
		_set_status("对方未接受这次和议：%s之后可再次提出。" % WorldClock.date_text_for_day(_cooldown_until), true)


func _is_waiting_submission() -> bool:
	var terms: Dictionary = _data.get("terms", {})
	if terms.get("pending", false):
		return true
	var day := _current_day()
	return _submitted_day >= 0 and day <= _submitted_day


func _blocked_reason() -> String:
	if _war_id <= 0:
		return "没有选中的战争。"
	if not _data.is_empty() and not bool(_data.get("ok", true)):
		return String(_data.get("reason", "该战争已经结束。"))
	var terms: Dictionary = _data.get("terms", {})
	if terms.get("pending", false):
		return ""
	if not terms.get("ok", false):
		return String(terms.get("reason", "")) if terms.get("reason", "") else "条款尚未估价。"
	if not _pvm.quote_matches(terms, _war_id, _draft):
		return "条款已变化，请重新评估。"
	var day := _current_day()
	if _submitted_day >= 0 and day <= _submitted_day:
		return ""
	if _submitted_day >= 0 and _cooldown_until > day:
		return "对方已拒绝：%s之后可再次提出。" % WorldClock.date_text_for_day(_cooldown_until)
	if _controller == null:
		return "暂时无法议和，请稍后重试。"
	return ""


func _fill_incoming_offer(data: Dictionary) -> void:
	var incoming: Dictionary = data.get("incoming_offer", {})
	var present := bool(incoming.get("present", false))
	_incoming_note.visible = present
	_terms_kicker.text = "我方还价条款" if present else "议和条款"
	_submit.text = "递交还价" if present else "递交"
	if not present:
		return
	var pid := int(incoming.get("proposal_id", 0))
	var pending := _offer_responded_id == pid or _is_waiting_submission()
	_incoming_meta.text = String(incoming.get("meta_text", "待我方答复"))
	_incoming_summary.text = String(incoming.get("summary_text", ""))
	_accept_offer.disabled = pending or _controller == null
	_reject_offer.disabled = pending or _controller == null


func _on_offer_response(accept: bool) -> void:
	var incoming: Dictionary = _data.get("incoming_offer", {})
	var pid := int(incoming.get("proposal_id", 0))
	if not visible or not bool(incoming.get("present", false)) or pid <= 0 or _controller == null:
		return
	_offer_responded_id = pid
	_set_status("正在递交%s…" % ("接受和约" if accept else "拒绝提案"), false)
	_fill_incoming_offer(_data)
	offer_response_requested.emit({"war_id": _war_id, "proposal_id": pid, "accept": accept})


func _show_ended(reason: String) -> void:
	if _map_pick_mode:
		_set_map_pick_mode(false)
	_map_pick_button.hide()
	_incoming_note.visible = false
	_title.text = "议和"
	_subtitle.text = reason
	for card in _kpis:
		(card as Control).visible = false
	_losses.text = ""
	_parts.visible = false
	for label in _logs:
		(label as Label).visible = false
	_ceding_list.set_rows([], {})
	_cede_count.text = ""
	_cede_caption.text = ""
	_terms_price.text = ""
	_footer_readout.text = ""
	_footer_band.visible = false
	_submit.disabled = true
	_submit.tooltip_text = reason
	if _submitted_day >= 0:
		_set_status("和约已生效，战争结束。", false)
	else:
		_set_status(reason, true)
	_clear_highlights()


# ── draft ────────────────────────────────────────────────────────────────

func _on_white_toggled(on: bool) -> void:
	_draft["white"] = on
	if on:
		_draft["annex"] = false
		_draft["lump"] = false
		_draft["install"] = false
		_draft["ceding"] = {}
	_draft_touched()


func _on_term_toggled(on: bool, key: String) -> void:
	_draft[key] = on
	if on:
		_draft["white"] = false
	_draft_touched()


func _on_amount_changed(_value: float) -> void:
	_draft["amount"] = _lump_amount.value
	_draft["install_amount"] = _install_amount.value
	_draft["install_count"] = int(_install_count.value)
	_draft_touched()


func _on_row_toggled(row_id: Variant, checked: bool) -> void:
	var ceding := _draft.get("ceding", {}) as Dictionary
	if checked:
		ceding[int(row_id)] = true
		_draft["white"] = false
	else:
		ceding.erase(int(row_id))
	_draft["ceding"] = ceding
	_draft_touched()


func _toggle_cell(cell: int) -> void:
	var ceding := _draft.get("ceding", {}) as Dictionary
	if ceding.has(cell):
		ceding.erase(cell)
	else:
		ceding[cell] = true
		_draft["white"] = false
	_draft["ceding"] = ceding
	_draft_touched()


func _draft_touched() -> void:
	if _status_text == "此格不可割让。":
		_set_status("", false)
	_refresh_now()
	draft_changed.emit(draft_cells())


# ── map highlights ───────────────────────────────────────────────────────

func _paint_candidates() -> void:
	if _controller != null and _controller.has_method("highlight_peace_candidates"): _controller.call("highlight_peace_candidates", candidate_cells())

func _paint_draft_highlights() -> void:
	if _controller != null and _controller.has_method("highlight_peace_draft"): _controller.call("highlight_peace_draft", draft_cells())

func _clear_highlights() -> void:
	if _controller != null and _controller.has_method("clear_peace_highlights"): _controller.call("clear_peace_highlights")


# ── submit ───────────────────────────────────────────────────────────────

func _on_submit() -> void:
	if not visible or _is_waiting_submission():
		return
	var blocked := _blocked_reason()
	if not blocked.is_empty():
		_set_status(blocked, true)
		UIAnimation.reject_shake(self)
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"close")
		return
	var terms := draft_terms()
	if terms.is_empty():
		return
	_set_status("", false)
	UIAnimation.stamp_confirm(self)
	var audio := get_node_or_null("/root/GameAudio")
	if audio != null and audio.has_method("play_event_cue"):
		audio.play_event_cue(&"peace_treaty")
	else:
		preload("res://scripts/ui/ui_audio_feedback.gd").play_for(self, &"confirm")
	submit_requested.emit({"war_id": _war_id, "terms": terms})


func _set_status(text: String, danger: bool) -> void:
	_status_text = text
	_status_danger = danger
	if _status == null:
		return
	_status.text = text
	_status.visible = not text.is_empty()
	_status.theme_type_variation = &"PKDangerText" if danger else &"PKDossierCaption"


func _current_day() -> int:
	return int(_data.get("day", _model.get("current_day", -1)))


static func _compact(value: float) -> String:
	return UITokens.format_compact_number_cn(value, 0 if absf(value) >= 100.0 else 1)
