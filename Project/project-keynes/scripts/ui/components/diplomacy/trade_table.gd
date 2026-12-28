extends Control
class_name DiplomacyTradeTable

## 外交双边交易桌：全屏压暗居中模态纸卷。
## 顶部双国徽对峙与精炼关系胶囊；中部上区左右筹码台、下区分段筹码库；
## 底部可视化成交天平与落印提议条。打开期间自动请求暂停，关闭后恢复。

signal submitted(target_handle: int, items: Array, source_button: Button)
signal closed
signal session_pause_changed(active: bool)
signal locate_cell_requested(cell: int)
signal map_pick_requested(payload: Dictionary)

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")
const CountryCrestScript = preload("res://scripts/ui/components/diplomacy/crest.gd")
const CountryRowScript = preload("res://scripts/ui/components/diplomacy/country_row.gd")

const MONEY_SCALE := 10000
const MAX_ITEMS := 16
const CARD_MAX_WIDTH := 860.0
const CARD_MIN_WIDTH := 540.0
const CARD_MAX_HEIGHT := 620.0
const CARD_MIN_HEIGHT := 460.0
const CARD_PORTRAIT_MAX_HEIGHT := 920.0
const CARD_COMPACT_WIDTH := 700.0
const CARD_ULTRA_NARROW_WIDTH := 420.0
const CRAMPED_HEIGHT := 540.0

const TAB_SPECS := [
	{"id": "cash", "label": "现金", "icon": &"metric.treasury"},
	{"id": "cells", "label": "地块", "icon": &"metric.territory"},
	{"id": "treaties", "label": "条约", "icon": &"country.diplomacy"},
	{"id": "policy", "label": "政策", "icon": &"tax.tariff"},
]

var _vm = null
var _sheet: Dictionary = {}
var _items: Array = [] # Array[Dictionary]
var _last_eval: Dictionary = {}
var _active_tab := "cash" # cash | cells | treaties | policy
var _cell_side := 0 # 0 = our cells (give), 1 = their cells (want)
var _district_filter := ""
var _our_cells: Array = []
var _their_cells: Array = []
var _session_active := false
var _anim_tween: Tween = null
var _compact_layout := false
var _ultra_narrow := false
var _cramped_height := false
var _card_size := Vector2(CARD_MAX_WIDTH, CARD_MAX_HEIGHT)

var _backdrop: ColorRect
var _center: CenterContainer
var _card: PanelContainer
var _card_margin: MarginContainer
var _root_col: VBoxContainer
var _header_box: VBoxContainer
var _header_top: HBoxContainer
var _header_pills_row: HFlowContainer
var _header_meta: HBoxContainer
var _header_pills_inline: HBoxContainer
var _our_crest: Control
var _our_name_label: Label
var _their_crest: Control
var _their_name_label: Label
var _opinion_pill: PanelContainer
var _opinion_label: Label
var _rep_pill: PanelContainer
var _rep_label: Label

var _body_scroll: ScrollContainer
var _body_col: VBoxContainer
var _offer_columns: BoxContainer
var _give_panel: PanelContainer
var _give_accent: ColorRect
var _give_total_label: Label
var _give_box: VBoxContainer
var _want_panel: PanelContainer
var _want_accent: ColorRect
var _want_total_label: Label
var _want_box: VBoxContainer

var _palette_bar: BoxContainer
var _tabs_row: HBoxContainer
var _palette_bar_spacer: Control
var _tab_buttons: Dictionary = {}
var _palette_context_box: HFlowContainer
var _palette_frame: PanelContainer
var _palette_pad: MarginContainer
var _palette_scroll: ScrollContainer
var _palette_box: VBoxContainer

var _footer_box: BoxContainer
var _top_readout: BoxContainer
var _meter_bar: _TradeMeterBar
var _eval_status_label: Label
var _eval_delta_pill: PanelContainer
var _eval_delta_label: Label
var _eval_numbers_label: Label
var _eval_ratio_label: Label
var _meter_spacer: Control
var _footer_actions_inline: HBoxContainer
var _footer_actions_wrap: HFlowContainer
var _balance_button: Button
var _clear_button: Button
var _submit_button: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()
	resized.connect(_update_card_size)


func _exit_tree() -> void:
	_set_session_active(false)


func open_for(vm, sheet_data: Dictionary, items: Array = [], cash_to_balance: int = 0) -> void:
	_vm = vm
	_sheet = sheet_data.duplicate(true)
	_items = items.duplicate(true)
	if not items.is_empty():
		_active_tab = "treaties"
	if cash_to_balance > 0:
		_items.append({"kind": "cash", "side": 0, "amount": cash_to_balance / MONEY_SCALE})
	_last_eval = {}
	_district_filter = ""
	_reload_cells()
	_populate_header()
	_set_session_active(true)
	_show_modal()
	_select_tab(_active_tab)
	_refresh_trade()


func close() -> void:
	var was_visible := visible
	var was_session := _session_active
	if not was_visible and not was_session:
		return
	_kill_tween()
	visible = false
	_set_session_active(false)
	closed.emit()


## 地图直选模式返回：同步某一方选中的地块列表并重新打开交易桌。
func apply_map_picked_cells(side: int, picked_cells: Array) -> void:
	_items = _items.filter(func(it): return not (String(it.get("kind", "")) == "cell" and int(it.get("side", 0)) == side))
	for cell_v in picked_cells:
		var cell := int(cell_v)
		if cell >= 0 and _items.size() < MAX_ITEMS:
			_items.append({"kind": "cell", "side": side, "cell": cell})
	_cell_side = side
	_show_modal()
	_select_tab("cells")
	_refresh_trade()


## 从地图直选模式取消返回交易桌（不修改已选地块）。
func resume_from_map_pick() -> void:
	if not _session_active:
		return
	_show_modal()
	_refresh_trade()


func is_session_active() -> bool:
	return _session_active


func current_items() -> Array:
	return _items.duplicate(true)


func target_handle() -> int:
	return int(_sheet.get("handle", 0))


func _set_session_active(active: bool) -> void:
	if _session_active == active:
		return
	_session_active = active
	session_pause_changed.emit(active)


func _show_modal() -> void:
	_kill_tween()
	visible = true
	_update_card_size()
	if UIAnimation.reduced_motion() or not is_inside_tree():
		_backdrop.modulate.a = 1.0
		_card.modulate.a = 1.0
		_card.scale = Vector2.ONE
		return
	_backdrop.modulate.a = 0.0
	_card.modulate.a = 0.0
	_card.pivot_offset = _card.custom_minimum_size * 0.5
	_card.scale = Vector2(0.97, 0.97)
	_anim_tween = create_tween().set_parallel(true)
	_anim_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_anim_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_anim_tween.tween_property(_backdrop, "modulate:a", 1.0, UITokens.ANIM_FAST)
	_anim_tween.tween_property(_card, "modulate:a", 1.0, UITokens.ANIM_MED)
	_anim_tween.tween_property(_card, "scale", Vector2.ONE, UITokens.ANIM_MED)


func _kill_tween() -> void:
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	_anim_tween = null


func _update_card_size() -> void:
	if _card == null:
		return
	var vp := size
	if vp.x <= 1.0 or vp.y <= 1.0:
		var rect := get_viewport_rect()
		vp = rect.size if rect.size.x > 1.0 else Vector2(1280.0, 720.0)
	var safe := TouchUI.safe_insets()
	var safe_l := maxf(0.0, float(safe.get("left", 0.0)))
	var safe_r := maxf(0.0, float(safe.get("right", 0.0)))
	var safe_t := maxf(0.0, float(safe.get("top", 0.0)))
	var safe_b := maxf(0.0, float(safe.get("bottom", 0.0)))
	if _center != null:
		_center.offset_left = safe_l
		_center.offset_top = safe_t
		_center.offset_right = -safe_r
		_center.offset_bottom = -safe_b
	var avail_w := maxf(240.0, vp.x - safe_l - safe_r)
	var avail_h := maxf(240.0, vp.y - safe_t - safe_b)
	var portrait := ViewportProfile.is_portrait_size(Vector2(avail_w, avail_h))
	var tight_x := portrait or avail_w < 740.0
	var pad_x := 24.0 if tight_x else 64.0
	var pad_y := 24.0 if avail_h < CRAMPED_HEIGHT else (32.0 if portrait else 56.0)
	var w := clampf(avail_w - pad_x, minf(320.0 if tight_x else CARD_MIN_WIDTH, avail_w - 16.0), CARD_MAX_WIDTH)
	var max_h := minf(avail_h - 16.0, CARD_PORTRAIT_MAX_HEIGHT) if portrait else CARD_MAX_HEIGHT
	var h := clampf(avail_h - pad_y, minf(220.0 if avail_h < CRAMPED_HEIGHT else CARD_MIN_HEIGHT, avail_h - 16.0), max_h)
	_card_size = Vector2(w, h)
	_card.custom_minimum_size = _card_size
	var next_compact := w < CARD_COMPACT_WIDTH
	var next_ultra := w < CARD_ULTRA_NARROW_WIDTH
	var next_cramped := avail_h < CRAMPED_HEIGHT
	var layout_changed := next_compact != _compact_layout or next_ultra != _ultra_narrow or next_cramped != _cramped_height
	_compact_layout = next_compact
	_ultra_narrow = next_ultra
	_cramped_height = next_cramped
	_apply_responsive_layout()
	if layout_changed and visible and not _sheet.is_empty():
		_rebuild_palette()
		_refresh_trade()


func _apply_responsive_layout() -> void:
	if _card_margin == null:
		return
	var mx := 10 if _ultra_narrow else (14 if _compact_layout else 22)
	var my := 10 if (_cramped_height or _ultra_narrow) else (12 if _compact_layout else 16)
	_card_margin.add_theme_constant_override("margin_left", mx)
	_card_margin.add_theme_constant_override("margin_right", mx)
	_card_margin.add_theme_constant_override("margin_top", my)
	_card_margin.add_theme_constant_override("margin_bottom", my)
	if _root_col != null:
		_root_col.add_theme_constant_override("separation", 6 if _cramped_height else (8 if _compact_layout else 12))

	if _header_pills_inline != null and _header_pills_row != null and _opinion_pill != null and _rep_pill != null:
		var target_parent: Control = _header_pills_row if _compact_layout else _header_pills_inline
		for pill in [_opinion_pill, _rep_pill]:
			if pill.get_parent() != target_parent:
				if pill.get_parent() != null:
					pill.get_parent().remove_child(pill)
				target_parent.add_child(pill)
		_header_pills_inline.visible = not _compact_layout
		_header_pills_row.visible = _compact_layout
	if _our_name_label != null and _their_name_label != null:
		var name_flags := Control.SIZE_EXPAND_FILL if _compact_layout else Control.SIZE_FILL
		_our_name_label.size_flags_horizontal = name_flags
		_their_name_label.size_flags_horizontal = name_flags
		_our_name_label.clip_text = _compact_layout
		_their_name_label.clip_text = _compact_layout
		_our_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if _compact_layout else TextServer.OVERRUN_NO_TRIMMING
		_their_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if _compact_layout else TextServer.OVERRUN_NO_TRIMMING
		var name_font := 15 if _ultra_narrow else (17 if _compact_layout else 20)
		if _compact_layout:
			_our_name_label.add_theme_font_size_override("font_size", name_font)
			_their_name_label.add_theme_font_size_override("font_size", name_font)
		else:
			_our_name_label.remove_theme_font_size_override("font_size")
			_their_name_label.remove_theme_font_size_override("font_size")
	if _our_crest != null and _their_crest != null:
		var crest_sz := Vector2(26, 26) if _ultra_narrow else (Vector2(30, 30) if _compact_layout else Vector2(34, 34))
		_our_crest.custom_minimum_size = crest_sz
		_their_crest.custom_minimum_size = crest_sz

	if _body_scroll != null:
		var allow_body_scroll := _cramped_height or (_compact_layout and _card_size.y < 600.0)
		_body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if allow_body_scroll else ScrollContainer.SCROLL_MODE_DISABLED
	if _body_col != null:
		_body_col.add_theme_constant_override("separation", 6 if _cramped_height else (8 if _compact_layout else 12))

	if _offer_columns != null:
		_offer_columns.vertical = _compact_layout
		_offer_columns.add_theme_constant_override("separation", 6 if _cramped_height else (8 if _compact_layout else 12))
		var offer_h := 162.0
		if _compact_layout:
			offer_h = 152.0 if _cramped_height else clampf(_card_size.y * 0.27, 156.0, 240.0)
		elif _cramped_height:
			offer_h = 108.0
		_offer_columns.custom_minimum_size = Vector2(0, offer_h)
		for side_panel in [_give_panel, _want_panel]:
			if side_panel != null:
				side_panel.custom_minimum_size = Vector2(0, 72 if _compact_layout else 0)

	if _palette_bar != null:
		_palette_bar.vertical = _compact_layout
		_palette_bar.add_theme_constant_override("separation", 6 if _compact_layout else 6)
	if _palette_bar_spacer != null:
		_palette_bar_spacer.visible = not _compact_layout
	if _tabs_row != null:
		_tabs_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact_layout else Control.SIZE_FILL
	for k in _tab_buttons:
		var tbtn := _tab_buttons[k] as Button
		tbtn.custom_minimum_size = Vector2(0 if _compact_layout else 84, 34 if TouchUI.is_touch() else 32)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact_layout else Control.SIZE_FILL
		tbtn.clip_text = _compact_layout and not _ultra_narrow
		if _ultra_narrow:
			tbtn.add_theme_font_size_override("font_size", 13)
			tbtn.add_theme_constant_override("h_separation", 2)
			for s_name in [&"normal", &"hover", &"pressed", &"focus"]:
				ViewportProfile.apply_compact_stylebox_margins(tbtn, s_name, true, 5.0, 4.0, 5.0, 4.0)
			for spec in TAB_SPECS:
				if String(spec.id) == String(k):
					tbtn.icon = null
					tbtn.text = String(spec.label)
					break
		else:
			tbtn.remove_theme_font_size_override("font_size")
			tbtn.remove_theme_constant_override("h_separation")
			for s_name in [&"normal", &"hover", &"pressed", &"focus"]:
				ViewportProfile.apply_compact_stylebox_margins(tbtn, s_name, false, 0.0, 0.0, 0.0, 0.0)
			for spec in TAB_SPECS:
				if String(spec.id) == String(k):
					IconButton.apply_with_text(tbtn, StringName(spec.icon), String(spec.label), IconButton.SMALL)
					break
	if _palette_frame != null:
		_palette_frame.custom_minimum_size = Vector2(0, 140 if (_cramped_height or (_compact_layout and _card_size.y < 600.0)) else 0)
	if _palette_pad != null:
		var p_pad := 8 if _compact_layout else 10
		_palette_pad.add_theme_constant_override("margin_left", p_pad)
		_palette_pad.add_theme_constant_override("margin_right", p_pad)
		_palette_pad.add_theme_constant_override("margin_top", p_pad)
		_palette_pad.add_theme_constant_override("margin_bottom", p_pad)

	if _footer_box != null:
		_footer_box.vertical = _compact_layout
		_footer_box.add_theme_constant_override("separation", 8 if _compact_layout else 14)
	if _meter_spacer != null:
		_meter_spacer.visible = not _compact_layout
	if _top_readout != null:
		_top_readout.vertical = _compact_layout
		_top_readout.add_theme_constant_override("separation", 2 if _compact_layout else 8)
	if _footer_actions_inline != null and _footer_actions_wrap != null:
		var action_parent: Control = _footer_actions_wrap if _compact_layout else _footer_actions_inline
		for btn in [_balance_button, _clear_button, _submit_button]:
			if btn != null and btn.get_parent() != action_parent:
				if btn.get_parent() != null:
					btn.get_parent().remove_child(btn)
				action_parent.add_child(btn)
		_footer_actions_inline.visible = not _compact_layout
		_footer_actions_wrap.visible = _compact_layout
	if _eval_status_label != null:
		_eval_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact_layout else Control.SIZE_FILL
		_eval_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if _compact_layout else TextServer.OVERRUN_NO_TRIMMING
		_eval_status_label.clip_text = _compact_layout
	if _submit_button != null:
		_submit_button.custom_minimum_size = Vector2(104 if _ultra_narrow else 118, 38 if TouchUI.is_touch() else 36)
	if _balance_button != null:
		_balance_button.custom_minimum_size = Vector2(0, 38 if TouchUI.is_touch() else 36)
	if _clear_button != null:
		_clear_button.custom_minimum_size = Vector2(56 if _ultra_narrow else 64, 38 if TouchUI.is_touch() else 36)


# ── UI 构建 ──────────────────────────────────────────────────────────────

func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.name = "TradeBackdrop"
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.055, 0.04, 0.025, 0.68)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	_center = CenterContainer.new()
	_center.name = "TradeCenter"
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_center)

	_card = PanelContainer.new()
	_card.name = "TradeCard"
	_card.theme_type_variation = &"PKPaperPopup"
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_center.add_child(_card)

	_card_margin = MarginContainer.new()
	_card_margin.add_theme_constant_override("margin_left", 22)
	_card_margin.add_theme_constant_override("margin_right", 22)
	_card_margin.add_theme_constant_override("margin_top", 16)
	_card_margin.add_theme_constant_override("margin_bottom", 16)
	_card.add_child(_card_margin)

	_root_col = VBoxContainer.new()
	_root_col.add_theme_constant_override("separation", 12)
	_card_margin.add_child(_root_col)

	_build_header(_root_col)
	_root_col.add_child(_make_rule())

	_body_scroll = ScrollContainer.new()
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_root_col.add_child(_body_scroll)

	_body_col = VBoxContainer.new()
	_body_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_col.add_theme_constant_override("separation", 12)
	_body_scroll.add_child(_body_col)

	_build_offer_columns(_body_col)
	_build_palette_section(_body_col)
	_root_col.add_child(_make_rule())
	_build_footer(_root_col)
	_update_card_size()


func _build_header(parent: VBoxContainer) -> void:
	_header_box = VBoxContainer.new()
	_header_box.add_theme_constant_override("separation", 6)
	parent.add_child(_header_box)

	_header_top = HBoxContainer.new()
	_header_top.add_theme_constant_override("separation", 10)
	_header_top.alignment = BoxContainer.ALIGNMENT_CENTER
	_header_box.add_child(_header_top)

	# 左侧：双国徽对峙
	var parties := HBoxContainer.new()
	parties.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parties.add_theme_constant_override("separation", 6)
	_header_top.add_child(parties)

	_our_crest = CountryCrestScript.new()
	_our_crest.custom_minimum_size = Vector2(34, 34)
	_our_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parties.add_child(_our_crest)

	_our_name_label = Label.new()
	_our_name_label.theme_type_variation = &"PKDossierHeading"
	_our_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_our_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_our_name_label.clip_text = true
	parties.add_child(_our_name_label)

	var handshake := IconBadge.new()
	handshake.custom_minimum_size = Vector2(22, 22)
	handshake.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	handshake.set_semantic(&"country.diplomacy", UITokens.DOSSIER_BRASS)
	parties.add_child(handshake)

	_their_crest = CountryCrestScript.new()
	_their_crest.custom_minimum_size = Vector2(34, 34)
	_their_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parties.add_child(_their_crest)

	_their_name_label = Label.new()
	_their_name_label.theme_type_variation = &"PKDossierHeading"
	_their_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_their_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_their_name_label.clip_text = true
	parties.add_child(_their_name_label)

	# 右侧：精炼关系胶囊 + 图标关闭按钮
	_header_meta = HBoxContainer.new()
	_header_meta.add_theme_constant_override("separation", 8)
	_header_top.add_child(_header_meta)

	_header_pills_inline = HBoxContainer.new()
	_header_pills_inline.add_theme_constant_override("separation", 8)
	_header_meta.add_child(_header_pills_inline)

	var op_pair := _make_pill()
	_opinion_pill = op_pair.panel
	_opinion_label = op_pair.label
	_header_pills_inline.add_child(_opinion_pill)

	var rep_pair := _make_pill()
	_rep_pill = rep_pair.panel
	_rep_label = rep_pair.label
	_header_pills_inline.add_child(_rep_pill)

	var close_btn := Button.new()
	close_btn.custom_minimum_size = Vector2(34, 34)
	close_btn.theme_type_variation = &"PKIconButton"
	IconButton.apply(close_btn, &"action.close", IconButton.SMALL, "关闭双边交易")
	UIAnimation.bind_tactile_button(close_btn)
	close_btn.pressed.connect(close)
	_header_meta.add_child(close_btn)

	_header_pills_row = HFlowContainer.new()
	_header_pills_row.visible = false
	_header_pills_row.add_theme_constant_override("h_separation", 6)
	_header_pills_row.add_theme_constant_override("v_separation", 4)
	_header_box.add_child(_header_pills_row)


func _build_offer_columns(parent: VBoxContainer) -> void:
	_offer_columns = BoxContainer.new()
	_offer_columns.vertical = false
	_offer_columns.custom_minimum_size = Vector2(0, 162)
	_offer_columns.size_flags_vertical = Control.SIZE_FILL
	_offer_columns.add_theme_constant_override("separation", 12)
	parent.add_child(_offer_columns)

	var give_parts := _make_side_column(_offer_columns, "我方提供", UITokens.DOSSIER_BRASS)
	_give_panel = give_parts.panel
	_give_accent = give_parts.accent
	_give_total_label = give_parts.total
	_give_box = give_parts.list

	var want_parts := _make_side_column(_offer_columns, "对方提供", UITokens.DOSSIER_SLATE)
	_want_panel = want_parts.panel
	_want_accent = want_parts.accent
	_want_total_label = want_parts.total
	_want_box = want_parts.list


func _make_side_column(parent: Control, title: String, accent_color: Color) -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _make_well_style(Color(0.915, 0.86, 0.74, 0.65), 6))
	parent.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 0)
	panel.add_child(outer)

	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(0, 3)
	accent.color = accent_color
	outer.add_child(accent)

	var pad := MarginContainer.new()
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 10)
	pad.add_theme_constant_override("margin_right", 10)
	pad.add_theme_constant_override("margin_top", 7)
	pad.add_theme_constant_override("margin_bottom", 8)
	outer.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	vbox.add_child(head)

	var lbl := Label.new()
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.theme_type_variation = &"PKDossierKicker"
	head.add_child(lbl)

	var total := Label.new()
	total.text = "—"
	total.theme_type_variation = &"PKDossierValue"
	total.add_theme_font_size_override("font_size", 14)
	total.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	head.add_child(total)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	scroll.add_child(list)

	return {"panel": panel, "accent": accent, "total": total, "list": list}


func _build_palette_section(parent: VBoxContainer) -> void:
	# 顶部：紧凑分段标签 + 右侧上下文工具槽
	_palette_bar = BoxContainer.new()
	_palette_bar.vertical = false
	_palette_bar.add_theme_constant_override("separation", 6)
	parent.add_child(_palette_bar)

	_tabs_row = HBoxContainer.new()
	_tabs_row.add_theme_constant_override("separation", 4)
	_palette_bar.add_child(_tabs_row)

	for spec in TAB_SPECS:
		var btn := Button.new()
		btn.toggle_mode = true
		btn.custom_minimum_size = Vector2(84, 32)
		btn.theme_type_variation = &"PKDossierChip"
		IconButton.apply_with_text(btn, StringName(spec.icon), String(spec.label), IconButton.SMALL)
		btn.pressed.connect(_select_tab.bind(String(spec.id)))
		_tabs_row.add_child(btn)
		_tab_buttons[String(spec.id)] = btn

	_palette_bar_spacer = Control.new()
	_palette_bar_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette_bar.add_child(_palette_bar_spacer)

	_palette_context_box = HFlowContainer.new()
	_palette_context_box.add_theme_constant_override("h_separation", 6)
	_palette_context_box.add_theme_constant_override("v_separation", 4)
	_palette_bar.add_child(_palette_context_box)

	# 筹码库内容容器
	_palette_frame = PanelContainer.new()
	_palette_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_frame.add_theme_stylebox_override("panel", _make_well_style(Color(0.955, 0.915, 0.81, 0.55), 6))
	parent.add_child(_palette_frame)

	_palette_pad = MarginContainer.new()
	_palette_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_pad.add_theme_constant_override("margin_left", 10)
	_palette_pad.add_theme_constant_override("margin_right", 10)
	_palette_pad.add_theme_constant_override("margin_top", 10)
	_palette_pad.add_theme_constant_override("margin_bottom", 10)
	_palette_frame.add_child(_palette_pad)

	_palette_scroll = ScrollContainer.new()
	_palette_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_palette_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_palette_pad.add_child(_palette_scroll)

	_palette_box = VBoxContainer.new()
	_palette_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette_box.add_theme_constant_override("separation", 8)
	_palette_scroll.add_child(_palette_box)


func _build_footer(parent: VBoxContainer) -> void:
	_footer_box = BoxContainer.new()
	_footer_box.vertical = false
	_footer_box.add_theme_constant_override("separation", 14)
	parent.add_child(_footer_box)

	# 左侧：可视化成交天平与极简读数
	var meter_col := VBoxContainer.new()
	meter_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meter_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meter_col.add_theme_constant_override("separation", 5)
	_footer_box.add_child(meter_col)

	_top_readout = BoxContainer.new()
	_top_readout.vertical = false
	_top_readout.add_theme_constant_override("separation", 8)
	meter_col.add_child(_top_readout)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 8)
	status_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_readout.add_child(status_row)

	_eval_status_label = Label.new()
	_eval_status_label.theme_type_variation = &"PKDossierBody"
	_eval_status_label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_eval_status_label.add_theme_font_size_override("font_size", 15)
	_eval_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_eval_status_label.clip_text = true
	status_row.add_child(_eval_status_label)

	var delta_pair := _make_pill()
	_eval_delta_pill = delta_pair.panel
	_eval_delta_label = delta_pair.label
	_eval_delta_pill.visible = false
	status_row.add_child(_eval_delta_pill)

	_meter_spacer = Control.new()
	_meter_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_readout.add_child(_meter_spacer)

	var nums_row := HBoxContainer.new()
	nums_row.add_theme_constant_override("separation", 8)
	_top_readout.add_child(nums_row)

	_eval_numbers_label = Label.new()
	_eval_numbers_label.theme_type_variation = &"PKDossierCaption"
	_eval_numbers_label.add_theme_font_override("font", UITokens.dossier_font("numeral"))
	_eval_numbers_label.add_theme_font_size_override("font_size", 13)
	nums_row.add_child(_eval_numbers_label)

	_eval_ratio_label = Label.new()
	_eval_ratio_label.theme_type_variation = &"PKDossierCaption"
	_eval_ratio_label.add_theme_font_size_override("font_size", 13)
	nums_row.add_child(_eval_ratio_label)

	_meter_bar = _TradeMeterBar.new()
	_meter_bar.custom_minimum_size = Vector2(0, 8)
	_meter_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meter_col.add_child(_meter_bar)

	# 右侧：操作按钮（桌面单行，窄屏/竖屏自动换行）
	_footer_actions_inline = HBoxContainer.new()
	_footer_actions_inline.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_footer_actions_inline.add_theme_constant_override("separation", 8)
	_footer_box.add_child(_footer_actions_inline)

	_footer_actions_wrap = HFlowContainer.new()
	_footer_actions_wrap.visible = false
	_footer_actions_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_actions_wrap.alignment = FlowContainer.ALIGNMENT_END
	_footer_actions_wrap.add_theme_constant_override("h_separation", 8)
	_footer_actions_wrap.add_theme_constant_override("v_separation", 6)
	_footer_box.add_child(_footer_actions_wrap)

	_balance_button = Button.new()
	_balance_button.text = "补足配平"
	_balance_button.custom_minimum_size = Vector2(0, 36)
	_balance_button.theme_type_variation = &"PKSlipButton"
	UIAnimation.bind_tactile_button(_balance_button)
	_balance_button.pressed.connect(_apply_balance_cash)
	_footer_actions_inline.add_child(_balance_button)

	_clear_button = Button.new()
	_clear_button.text = "清空"
	_clear_button.custom_minimum_size = Vector2(64, 36)
	_clear_button.theme_type_variation = &"PKSlipButton"
	UIAnimation.bind_tactile_button(_clear_button)
	_clear_button.pressed.connect(func() -> void:
		_items.clear()
		_refresh_trade()
		_rebuild_palette())
	_footer_actions_inline.add_child(_clear_button)

	_submit_button = Button.new()
	_submit_button.custom_minimum_size = Vector2(118, 36)
	_submit_button.theme_type_variation = &"PKSealPrimaryButton"
	IconButton.apply_with_text(_submit_button, &"country.diplomacy", "发送提议", IconButton.SMALL, "递交双边交易提议")
	UIAnimation.bind_tactile_button(_submit_button)
	_submit_button.pressed.connect(_on_submit_pressed)
	_footer_actions_inline.add_child(_submit_button)


func _populate_header() -> void:
	var our_name := "本国"
	if _vm != null and _vm.has_method("country_name"):
		var resolved := String(_vm.country_name(_vm._player_slot)).strip_edges()
		if not resolved.is_empty():
			our_name = resolved
	var their_name := String(_sheet.get("name", "对方")).strip_edges()
	if their_name.is_empty():
		their_name = "对方"
	var their_color: Color = _sheet.get("color", UITokens.DOSSIER_SLATE)
	if not (their_color is Color):
		their_color = UITokens.DOSSIER_SLATE

	_our_crest.configure(our_name, UITokens.DOSSIER_BRASS, false)
	_our_name_label.text = our_name
	_their_crest.configure(their_name, their_color.darkened(0.28), false)
	_their_name_label.text = their_name
	_want_accent.color = their_color.darkened(0.22)

	var dip: Dictionary = _sheet.get("diplomacy", {})
	var op := int(dip.get("opinion", 0))
	var rep := int(dip.get("reputation", 0))
	var their_rep := int(dip.get("their_reputation", 0))

	_opinion_label.text = "%s %s" % [DiplomacyText.tier(op), DiplomacyText.signed(op)]
	_opinion_label.add_theme_color_override("font_color", CountryRowScript.ink(op))
	var op_bg := UITokens.DOSSIER_BADGE_POSITIVE if op >= 20 else (
		UITokens.DOSSIER_BADGE_NEGATIVE if op <= -20 else UITokens.DOSSIER_BADGE_BG)
	_opinion_pill.add_theme_stylebox_override("panel", _make_pill_style(op_bg))
	_opinion_pill.tooltip_text = "对方好感：%s（%s）" % [DiplomacyText.tier(op), DiplomacyText.signed(op)]

	if rep == 0 and their_rep == 0:
		_rep_label.text = "信誉 平常"
	else:
		_rep_label.text = "信誉 %s / %s" % [DiplomacyText.signed(rep), DiplomacyText.signed(their_rep)]
	_rep_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	_rep_pill.add_theme_stylebox_override("panel", _make_pill_style(UITokens.DOSSIER_BADGE_BG))
	_rep_pill.tooltip_text = "我方信誉：%s\n对方信誉：%s" % [
		DiplomacyProjection.reputation_text(rep), DiplomacyProjection.reputation_text(their_rep)]


# ── 筹码添加分页 ─────────────────────────────────────────────────────────

func _select_tab(tab_id: String) -> void:
	_active_tab = tab_id
	for k in _tab_buttons:
		(_tab_buttons[k] as Button).set_pressed_no_signal(k == tab_id)
	_rebuild_palette()


func _rebuild_palette() -> void:
	for child in _palette_context_box.get_children():
		child.queue_free()
	for child in _palette_box.get_children():
		child.queue_free()
	match _active_tab:
		"cash": _build_cash_palette()
		"cells": _build_cells_palette()
		"treaties": _build_treaties_palette()
		"policy": _build_policy_palette()


func _build_cash_palette() -> void:
	var dip: Dictionary = _sheet.get("diplomacy", {})
	var treasury_units := int(dip.get("treasury", 0)) / MONEY_SCALE

	var treasury_pill := _make_pill()
	treasury_pill.panel.add_theme_stylebox_override("panel", _make_pill_style(UITokens.DOSSIER_BADGE_BG))
	treasury_pill.panel.tooltip_text = "本国可用国库（双方不可同时列出现金）"
	var pill_row := HBoxContainer.new()
	pill_row.add_theme_constant_override("separation", 5)
	treasury_pill.panel.remove_child(treasury_pill.label)
	treasury_pill.panel.add_child(pill_row)
	var coin_icon := IconBadge.new()
	coin_icon.custom_minimum_size = Vector2(16, 16)
	coin_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin_icon.set_semantic(&"metric.treasury", UITokens.DOSSIER_BRASS)
	pill_row.add_child(coin_icon)
	treasury_pill.label.text = "国库 %s" % UITokens.format_compact_number_cn(float(treasury_units), 1)
	treasury_pill.label.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	pill_row.add_child(treasury_pill.label)
	_palette_context_box.add_child(treasury_pill.panel)

	var grid := GridContainer.new()
	grid.columns = 1 if (_compact_layout or _card_size.x < 850.0) else 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	_palette_box.add_child(grid)

	for pair in [[0, "我方支付", UITokens.DOSSIER_BRASS], [1, "要求对方", UITokens.DOSSIER_SLATE]]:
		var side := int(pair[0])
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _make_chip_card_style(false))
		grid.add_child(card)

		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		card.add_child(col)

		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 6)
		col.add_child(head)

		var title := Label.new()
		title.text = String(pair[1])
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.theme_type_variation = &"PKDossierKicker"
		head.add_child(title)

		var cur := _cash_amount(side)
		var amount_lbl := Label.new()
		amount_lbl.text = "%d 金币" % cur if cur > 0 else "0"
		amount_lbl.add_theme_font_override("font", UITokens.dossier_font("numeral"))
		amount_lbl.add_theme_font_size_override("font_size", 16)
		amount_lbl.add_theme_color_override("font_color",
			pair[2] if cur > 0 else UITokens.DOSSIER_INK_MUTED)
		head.add_child(amount_lbl)

		var zero_btn := Button.new()
		zero_btn.custom_minimum_size = Vector2(30, 32 if TouchUI.is_touch() else 30)
		zero_btn.theme_type_variation = &"PKIconButton"
		zero_btn.disabled = cur <= 0
		IconButton.apply(zero_btn, &"action.reset", IconButton.SMALL, "归零")
		zero_btn.pressed.connect(_clear_cash)

		if _ultra_narrow:
			head.add_child(zero_btn)
			var btn_grid := GridContainer.new()
			btn_grid.columns = 2
			btn_grid.add_theme_constant_override("h_separation", 6)
			btn_grid.add_theme_constant_override("v_separation", 5)
			col.add_child(btn_grid)
			for delta in [50, 200, 1000, 5000]:
				var btn := Button.new()
				btn.text = "+%d" % delta
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				btn.custom_minimum_size = Vector2(0, 34 if TouchUI.is_touch() else 32)
				btn.theme_type_variation = &"PKSlipButton"
				btn.pressed.connect(_add_cash.bind(side, int(delta)))
				btn_grid.add_child(btn)
		else:
			var btn_row := HBoxContainer.new()
			btn_row.add_theme_constant_override("separation", 5)
			col.add_child(btn_row)
			for delta in [50, 200, 1000, 5000]:
				var btn := Button.new()
				btn.text = "+%d" % delta
				btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				btn.custom_minimum_size = Vector2(0, 32 if TouchUI.is_touch() else 30)
				btn.theme_type_variation = &"PKSlipButton"
				btn.pressed.connect(_add_cash.bind(side, int(delta)))
				btn_row.add_child(btn)
			btn_row.add_child(zero_btn)


func _build_cells_palette() -> void:
	for pair in [[0, "我方"], [1, "对方"]]:
		var btn := Button.new()
		btn.text = String(pair[1])
		btn.toggle_mode = true
		btn.set_pressed_no_signal(_cell_side == int(pair[0]))
		btn.custom_minimum_size = Vector2(58, 30)
		btn.theme_type_variation = &"PKDossierChip"
		btn.tooltip_text = "转让本国地块" if int(pair[0]) == 0 else "求购对方地块"
		btn.pressed.connect(func() -> void:
			_cell_side = int(pair[0])
			_district_filter = ""
			_rebuild_palette())
		_palette_context_box.add_child(btn)

	var map_btn := Button.new()
	map_btn.custom_minimum_size = Vector2(96, 30)
	map_btn.theme_type_variation = &"PKPrimaryButton"
	IconButton.apply_with_text(map_btn, &"action.pin", "地图选地", IconButton.SMALL, "在地图上点选可交易地块")
	map_btn.pressed.connect(_request_map_pick)
	_palette_context_box.add_child(map_btn)

	var source_cells: Array = _our_cells if _cell_side == 0 else _their_cells
	if source_cells.is_empty():
		var empty := _make_empty_note("无可交易地块", "首都、交战中或被占领地块不可交易")
		_palette_box.add_child(empty)
		return

	# 行政区划筛选条（多于 1 个区划时才显示）
	var districts: Array = []
	for c in source_cells:
		var d := String(c.district)
		if not d.is_empty() and not districts.has(d):
			districts.append(d)
	if districts.size() > 1:
		var filter_row := HFlowContainer.new()
		filter_row.add_theme_constant_override("h_separation", 5)
		filter_row.add_theme_constant_override("v_separation", 4)
		_palette_box.add_child(filter_row)

		var all_btn := Button.new()
		all_btn.text = "全部 (%d)" % source_cells.size()
		all_btn.toggle_mode = true
		all_btn.set_pressed_no_signal(_district_filter.is_empty())
		all_btn.custom_minimum_size = Vector2(0, 26)
		all_btn.theme_type_variation = &"PKDossierChip"
		all_btn.pressed.connect(func() -> void:
			_district_filter = ""
			_rebuild_palette())
		filter_row.add_child(all_btn)

		for d in districts.slice(0, 8):
			var dbtn := Button.new()
			dbtn.text = String(d)
			dbtn.toggle_mode = true
			dbtn.set_pressed_no_signal(_district_filter == String(d))
			dbtn.custom_minimum_size = Vector2(0, 26)
			dbtn.theme_type_variation = &"PKDossierChip"
			dbtn.pressed.connect(func() -> void:
				_district_filter = String(d)
				_rebuild_palette())
			filter_row.add_child(dbtn)

	# 地块网格：桌面 2 列，窄屏/竖屏 1 列
	var grid := GridContainer.new()
	grid.columns = 1 if _compact_layout else 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	_palette_box.add_child(grid)

	for c in source_cells:
		if not _district_filter.is_empty() and String(c.district) != _district_filter:
			continue
		var cell_id := int(c.cell)
		var selected := _has_cell_item(_cell_side, cell_id)
		var est_val := int(c.buyer_value) if _cell_side == 0 else int(c.owner_value)

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _make_chip_card_style(selected))
		grid.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		card.add_child(row)

		var name_col := VBoxContainer.new()
		name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_col.add_theme_constant_override("separation", 0)
		row.add_child(name_col)

		var name_lbl := Label.new()
		name_lbl.text = String(c.name)
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.theme_type_variation = &"PKDossierBody"
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_col.add_child(name_lbl)

		var dist_lbl := Label.new()
		dist_lbl.text = String(c.district)
		dist_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		dist_lbl.theme_type_variation = &"PKDossierCaption"
		dist_lbl.add_theme_font_size_override("font_size", 11)
		name_col.add_child(dist_lbl)

		var val_lbl := Label.new()
		val_lbl.text = "%d" % est_val
		val_lbl.tooltip_text = "对方估值约 %d 点" % est_val
		val_lbl.add_theme_font_override("font", UITokens.dossier_font("numeral"))
		val_lbl.add_theme_font_size_override("font_size", 13)
		val_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
		row.add_child(val_lbl)

		var loc := Button.new()
		loc.custom_minimum_size = Vector2(26, 26)
		loc.theme_type_variation = &"PKIconButton"
		IconButton.apply(loc, &"action.pin", IconButton.SMALL, "定位到该地块")
		loc.pressed.connect(func() -> void: locate_cell_requested.emit(cell_id))
		row.add_child(loc)

		var toggle := Button.new()
		toggle.text = "已选" if selected else "加入"
		toggle.custom_minimum_size = Vector2(52, 26)
		toggle.theme_type_variation = &"PKDossierChip" if selected else &"PKSlipButton"
		toggle.toggle_mode = true
		toggle.set_pressed_no_signal(selected)
		toggle.pressed.connect(_toggle_cell_item.bind(_cell_side, cell_id))
		row.add_child(toggle)


func _build_treaties_palette() -> void:
	var dip: Dictionary = _sheet.get("diplomacy", {})
	var grid := GridContainer.new()
	grid.columns = 1 if _compact_layout else 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	_palette_box.add_child(grid)

	for spec in DiplomacyProjection.TREATIES:
		var id := String(spec.id)
		var kind := int(spec.kind)
		var acceptance: Dictionary = dip.get(spec.accept, {})
		var renewal := bool(acceptance.get("renew", false))
		var active := bool(dip.get(id, false)) and not renewal
		var chosen := _has_treaty_item(kind)

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _make_chip_card_style(chosen))
		grid.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var icon := IconBadge.new()
		icon.custom_minimum_size = Vector2(18, 18)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.set_semantic(&"country.diplomacy",
			UITokens.DOSSIER_VERDIGRIS if active else UITokens.DOSSIER_BRASS)
		row.add_child(icon)

		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lbl.theme_type_variation = &"PKDossierBody"
		lbl.add_theme_font_size_override("font_size", 14)
		lbl.text = String(spec.label)
		if active:
			lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
		row.add_child(lbl)

		var btn := Button.new()
		btn.text = "已生效" if active else ("已选" if chosen else ("续签" if renewal else "加入"))
		btn.disabled = active
		btn.toggle_mode = not active
		btn.set_pressed_no_signal(chosen)
		btn.custom_minimum_size = Vector2(62, 28)
		btn.theme_type_variation = &"PKDossierChip" if chosen else &"PKSlipButton"
		btn.pressed.connect(_toggle_treaty_item.bind(kind))
		row.add_child(btn)


func _build_policy_palette() -> void:
	var dip: Dictionary = _sheet.get("diplomacy", {})
	var cols := GridContainer.new()
	cols.columns = 1 if _compact_layout else 2
	cols.add_theme_constant_override("h_separation", 12)
	cols.add_theme_constant_override("v_separation", 8)
	_palette_box.add_child(cols)

	var groups := [
		{
			"title": "我方让步",
			"items": [
				{"kind": "lift_embargo", "side": 0, "label": "解除禁运", "tag": "5年",
					"enabled": bool(dip.get("embargo_by_us", false)),
					"tip": "解除我方对对方的禁运并锁定 5 年"},
				{"kind": "tariff_cap", "side": 0, "mult_bp": 5000, "label": "关税上限 50%", "tag": "5年",
					"enabled": int(dip.get("tariff_default_bp", 10000)) > 5000,
					"tip": "将我方对对方关税上限降至 50% 并锁定 5 年"},
			],
		},
		{
			"title": "要求对方",
			"items": [
				{"kind": "lift_embargo", "side": 1, "label": "解除禁运", "tag": "5年",
					"enabled": bool(dip.get("embargo_by_them", false)),
					"tip": "要求对方解除对我国的禁运并锁定 5 年"},
				{"kind": "tariff_cap", "side": 1, "mult_bp": 5000, "label": "关税上限 50%", "tag": "5年",
					"enabled": int(dip.get("their_tariff_default_bp", 10000)) > 5000,
					"tip": "要求对方将对我国关税上限降至 50% 并锁定 5 年"},
			],
		},
	]

	for group in groups:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)
		cols.add_child(col)

		var heading := Label.new()
		heading.text = String(group.title)
		heading.theme_type_variation = &"PKDossierKicker"
		col.add_child(heading)

		for p in group.items:
			var chosen := _has_policy_item(String(p.kind), int(p.side))
			var enabled := bool(p.enabled) or chosen
			var card := PanelContainer.new()
			card.tooltip_text = String(p.tip)
			card.add_theme_stylebox_override("panel", _make_chip_card_style(chosen))
			col.add_child(card)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			card.add_child(row)

			var lbl := Label.new()
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			lbl.theme_type_variation = &"PKDossierBody"
			lbl.add_theme_font_size_override("font_size", 14)
			lbl.text = String(p.label)
			if not enabled:
				lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
			row.add_child(lbl)

			var tag := Label.new()
			tag.text = String(p.tag)
			tag.theme_type_variation = &"PKDossierCaption"
			tag.add_theme_font_size_override("font_size", 12)
			row.add_child(tag)

			var btn := Button.new()
			btn.text = "已选" if chosen else "加入"
			btn.disabled = not enabled
			btn.toggle_mode = true
			btn.set_pressed_no_signal(chosen)
			btn.custom_minimum_size = Vector2(56, 28)
			btn.theme_type_variation = &"PKDossierChip" if chosen else &"PKSlipButton"
			btn.pressed.connect(_toggle_policy_item.bind(p))
			row.add_child(btn)


# ── 筹码增删与估值刷新 ────────────────────────────────────────────────────

func _cash_amount(side: int) -> int:
	for it in _items:
		if String(it.get("kind", "")) == "cash" and int(it.get("side", 0)) == side:
			return int(it.get("amount", 0))
	return 0


func _add_cash(side: int, delta_units: int) -> void:
	var existing_units := _cash_amount(side)
	_items = _items.filter(func(it): return String(it.get("kind", "")) != "cash")
	var total := maxi(0, existing_units + delta_units)
	if total > 0:
		_items.append({"kind": "cash", "side": side, "amount": total})
	_refresh_trade()
	if _active_tab == "cash":
		_rebuild_palette()


func _clear_cash() -> void:
	_items = _items.filter(func(it): return String(it.get("kind", "")) != "cash")
	_refresh_trade()
	if _active_tab == "cash":
		_rebuild_palette()


func _apply_balance_cash() -> void:
	var need_scaled := int(_last_eval.get("cash_to_balance", -1))
	if need_scaled <= 0:
		return
	var add_units := ceili(float(need_scaled) / float(MONEY_SCALE))
	_add_cash(0, add_units)


func _has_cell_item(side: int, cell: int) -> bool:
	for it in _items:
		if String(it.get("kind", "")) == "cell" and int(it.get("side", 0)) == side and int(it.get("cell", -1)) == cell:
			return true
	return false


func _toggle_cell_item(side: int, cell: int) -> void:
	if _has_cell_item(side, cell):
		_items = _items.filter(func(it): return not (String(it.get("kind", "")) == "cell" and int(it.get("side", 0)) == side and int(it.get("cell", -1)) == cell))
	elif _items.size() < MAX_ITEMS:
		_items.append({"kind": "cell", "side": side, "cell": cell})
	_refresh_trade()
	_rebuild_palette()


func _has_treaty_item(treaty_kind: int) -> bool:
	for it in _items:
		if String(it.get("kind", "")) == "treaty" and int(it.get("treaty", 0)) == treaty_kind:
			return true
	return false


func _toggle_treaty_item(treaty_kind: int) -> void:
	if _has_treaty_item(treaty_kind):
		_items = _items.filter(func(it): return not (String(it.get("kind", "")) == "treaty" and int(it.get("treaty", 0)) == treaty_kind))
	elif _items.size() < MAX_ITEMS:
		_items.append({"kind": "treaty", "side": 0, "treaty": treaty_kind})
	_refresh_trade()
	_rebuild_palette()


func _has_policy_item(kind: String, side: int) -> bool:
	for it in _items:
		if String(it.get("kind", "")) == kind and int(it.get("side", 0)) == side:
			return true
	return false


func _toggle_policy_item(spec: Dictionary) -> void:
	var kind := String(spec.kind)
	var side := int(spec.side)
	if _has_policy_item(kind, side):
		_items = _items.filter(func(it): return not (String(it.get("kind", "")) == kind and int(it.get("side", 0)) == side))
	elif _items.size() < MAX_ITEMS:
		var entry := {"kind": kind, "side": side}
		if spec.has("mult_bp"):
			entry["mult_bp"] = int(spec.mult_bp)
		_items.append(entry)
	_refresh_trade()
	_rebuild_palette()


func _reload_cells() -> void:
	_our_cells = []
	_their_cells = []
	if _vm == null:
		return
	var us := int(_vm.country_handle())
	var them := target_handle()
	if us != 0 and them != 0:
		_our_cells = _vm.tradeable_cells(us, them)
		_their_cells = _vm.tradeable_cells(them, us)


func _request_map_pick() -> void:
	var source_cells: Array = _our_cells if _cell_side == 0 else _their_cells
	var allowed: PackedInt32Array = PackedInt32Array()
	for c in source_cells:
		allowed.append(int(c.cell))
	var selected: PackedInt32Array = PackedInt32Array()
	for it in _items:
		if String(it.get("kind", "")) == "cell" and int(it.get("side", 0)) == _cell_side:
			selected.append(int(it.get("cell", -1)))
	visible = false
	map_pick_requested.emit({
		"side": _cell_side,
		"target_handle": target_handle(),
		"target_name": String(_sheet.get("name", "")),
		"allowed_cells": allowed,
		"selected_cells": selected,
	})


func _refresh_trade() -> void:
	for box in [_give_box, _want_box]:
		for child in box.get_children():
			child.queue_free()

	_clear_button.disabled = _items.is_empty()

	if _items.is_empty():
		_last_eval = {}
		_give_box.add_child(_make_empty_note("暂无筹码"))
		_want_box.add_child(_make_empty_note("暂无筹码"))
		_give_total_label.text = "—"
		_want_total_label.text = "—"
		_eval_status_label.text = "选择筹码开始拟定"
		_eval_status_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
		_eval_delta_pill.visible = false
		_eval_numbers_label.text = ""
		_eval_ratio_label.text = ""
		_meter_bar.configure(0.0, _TradeMeterBar.STATE_IDLE)
		_balance_button.visible = false
		_submit_button.disabled = true
		return

	_last_eval = _vm.evaluate_trade(target_handle(), _items) if _vm != null else {}
	var eval_items: Array = _last_eval.get("items", []) if _last_eval is Dictionary else []
	var give_count := 0
	var want_count := 0

	for idx in _items.size():
		var it: Dictionary = _items[idx]
		var val := int(eval_items[idx].get("value", 0)) if idx < eval_items.size() else 0
		var side := int(it.get("side", 0))
		var target_box := _give_box if side == 0 else _want_box
		if side == 0:
			give_count += 1
		else:
			want_count += 1
		target_box.add_child(_make_offer_chip(it, val, idx))

	if give_count == 0:
		_give_box.add_child(_make_empty_note("暂无筹码"))
	if want_count == 0:
		_want_box.add_child(_make_empty_note("暂无筹码"))

	var valid := bool(_last_eval.get("valid", false))
	var accepted := bool(_last_eval.get("accepted", false))
	var give_v := int(_last_eval.get("give_value", 0))
	var want_v := int(_last_eval.get("want_value", 0))
	var ratio_bp := int(_last_eval.get("required_ratio_bp", 10000))
	var net := int(_last_eval.get("net_score", 0))
	var reason := String(_last_eval.get("reason", ""))
	var cash_bal := int(_last_eval.get("cash_to_balance", -1))

	_give_total_label.text = "%d 点" % give_v if give_count > 0 else "—"
	_want_total_label.text = "%d 点" % want_v if want_count > 0 else "—"
	_eval_numbers_label.text = "%d ⇄ %d" % [give_v, want_v]
	_eval_numbers_label.tooltip_text = "我方提供估值 %d 点 · 对方付出估值 %d 点" % [give_v, want_v]
	var ratio := float(ratio_bp) / 10000.0
	_eval_ratio_label.text = "×%.2f" % ratio
	_eval_ratio_label.tooltip_text = "好感与信誉要求倍率：%.2fx" % ratio

	var required := maxf(1.0, float(want_v) * ratio)
	var fill_ratio := clampf(float(give_v) / required, 0.0, 1.0) if want_v > 0 else (1.0 if accepted else 0.0)

	if not valid:
		var reason_cn := DiplomacyText.reason(reason)
		_eval_status_label.text = reason_cn if not reason_cn.is_empty() else "不可提交"
		_eval_status_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		_eval_delta_pill.visible = false
		_meter_bar.configure(0.0, _TradeMeterBar.STATE_INVALID)
	elif accepted:
		_eval_status_label.text = "对方愿意成交"
		_eval_status_label.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		_eval_delta_pill.visible = true
		_eval_delta_label.text = "+%d" % net
		_eval_delta_label.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
		_eval_delta_pill.add_theme_stylebox_override("panel", _make_pill_style(UITokens.DOSSIER_BADGE_POSITIVE))
		_eval_delta_pill.tooltip_text = "净余量 +%d 点" % net
		_meter_bar.configure(1.0, _TradeMeterBar.STATE_ACCEPTED)
	else:
		_eval_status_label.text = "对方暂不接受"
		_eval_status_label.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS.darkened(0.18))
		_eval_delta_pill.visible = true
		_eval_delta_label.text = "%d" % net
		_eval_delta_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
		_eval_delta_pill.add_theme_stylebox_override("panel", _make_pill_style(UITokens.DOSSIER_BADGE_NEGATIVE))
		var reason_cn := DiplomacyText.reason(reason)
		_eval_delta_pill.tooltip_text = "差额 %d 点%s" % [net, " · " + reason_cn if not reason_cn.is_empty() else ""]
		_meter_bar.configure(fill_ratio, _TradeMeterBar.STATE_SHORT)

	_balance_button.visible = valid and not accepted and cash_bal > 0
	if _balance_button.visible:
		_balance_button.text = "补足 %d 金币" % ceili(float(cash_bal) / float(MONEY_SCALE))
	_submit_button.disabled = not valid


func _make_offer_chip(it: Dictionary, val: int, idx: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_chip_card_style(false))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	card.add_child(row)

	var icon := IconBadge.new()
	icon.custom_minimum_size = Vector2(16, 16)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_semantic(_item_icon(it), UITokens.DOSSIER_BRASS)
	row.add_child(icon)

	var lbl := Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.theme_type_variation = &"PKDossierBody"
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.text = _describe_item(it)
	row.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.text = "%d" % val
	val_lbl.tooltip_text = "估值 %d 点" % val
	val_lbl.add_theme_font_override("font", UITokens.dossier_font("numeral"))
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	row.add_child(val_lbl)

	var rm := Button.new()
	rm.custom_minimum_size = Vector2(24, 24)
	rm.theme_type_variation = &"PKIconButton"
	IconButton.apply(rm, &"action.close", IconButton.SMALL, "移除此筹码")
	rm.pressed.connect(func() -> void:
		if idx >= 0 and idx < _items.size():
			_items.remove_at(idx)
			_refresh_trade()
			_rebuild_palette())
	row.add_child(rm)
	return card


func _item_icon(it: Dictionary) -> StringName:
	match String(it.get("kind", "")):
		"cash": return &"metric.treasury"
		"cell": return &"metric.territory"
		"treaty": return &"country.diplomacy"
		"lift_embargo", "tariff_cap": return &"tax.tariff"
	return &"country.diplomacy"


func _describe_item(it: Dictionary) -> String:
	match String(it.get("kind", "")):
		"cash":
			return "%d 金币" % int(it.get("amount", 0))
		"cell":
			var cell := int(it.get("cell", -1))
			return _vm.cell_name(cell) if _vm != null else "#%d" % cell
		"treaty":
			return String(DiplomacyText.TREATY.get(int(it.get("treaty", 0)), "条约"))
		"lift_embargo":
			return "解除禁运 · 5年"
		"tariff_cap":
			return "关税 ≤%d%% · 5年" % (int(it.get("mult_bp", 5000)) / 100)
	return "筹码"


func _on_submit_pressed() -> void:
	if _submit_button.disabled or _items.is_empty() or not bool(_last_eval.get("valid", false)):
		return
	submitted.emit(target_handle(), _items.duplicate(true), _submit_button)
	close()


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			accept_event()
			close()


# ── 纸本样式辅助 ─────────────────────────────────────────────────────────

static func _make_rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 1)
	rule.color = UITokens.DOSSIER_RULE
	return rule


static func _make_pill() -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _make_pill_style(UITokens.DOSSIER_BADGE_BG))
	var label := Label.new()
	label.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	panel.add_child(label)
	return {"panel": panel, "label": label}


static func _make_pill_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(10)
	sb.set_border_width_all(1)
	sb.border_color = UITokens.DOSSIER_RULE
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


static func _make_well_style(bg: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(1)
	sb.border_color = UITokens.DOSSIER_RULE
	return sb


static func _make_chip_card_style(selected: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.98, 0.94, 0.84, 0.95) if selected else Color(0.97, 0.935, 0.84, 0.86)
	sb.set_corner_radius_all(5)
	sb.set_border_width_all(1)
	sb.border_color = UITokens.DOSSIER_OXBLOOD if selected else UITokens.DOSSIER_RULE
	sb.content_margin_left = 9
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func _make_empty_note(text: String, tip: String = "") -> CenterContainer:
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.custom_minimum_size = Vector2(0, 56)
	var lbl := Label.new()
	lbl.text = text
	lbl.tooltip_text = tip
	lbl.theme_type_variation = &"PKDossierCaption"
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	center.add_child(lbl)
	return center


class _TradeMeterBar extends Control:
	const STATE_IDLE := 0
	const STATE_SHORT := 1
	const STATE_ACCEPTED := 2
	const STATE_INVALID := 3

	var _ratio := 0.0
	var _state := STATE_IDLE

	func configure(ratio: float, state: int) -> void:
		_ratio = clampf(ratio, 0.0, 1.0)
		_state = state
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		if rect.size.x <= 1.0 or rect.size.y <= 1.0:
			return
		draw_rect(rect, UITokens.DOSSIER_TRACK)
		if _state == STATE_IDLE:
			return
		var fill_color: Color
		match _state:
			STATE_ACCEPTED:
				fill_color = UITokens.DOSSIER_VERDIGRIS
			STATE_SHORT:
				fill_color = UITokens.DOSSIER_BRASS
			_:
				fill_color = UITokens.DOSSIER_OXBLOOD
		var fill_w := rect.size.x * _ratio if _state != STATE_INVALID else rect.size.x
		if fill_w > 0.5:
			draw_rect(Rect2(rect.position, Vector2(fill_w, rect.size.y)), fill_color)
		# 细框线
		draw_rect(rect, UITokens.DOSSIER_RULE, false, 1.0)
