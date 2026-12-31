extends Control
class_name FamilyFoundingDialog

## Centered register above the atlas. Collapsing preserves the offer and map selection.

signal choice_requested(offer_id: int, generation: int, choice_index: int)
signal locate_cell_requested(cell_index: int)
signal collapsed_changed(collapsed: bool)

const FoundingFx = preload("res://scripts/ui/components/family_founding_fx.gd")
const DossierContent = preload("res://scripts/ui/components/family_founding_dossier_content.gd")
const UIAudioFeedbackScript = preload("res://scripts/ui/ui_audio_feedback.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")

const _PATH_COLUMN := "ArchiveSurface/Frame/Margin/Column"
const _PATH_BODY := _PATH_COLUMN + "/Body"
const _PATH_HEADER_ACTIONS := _PATH_COLUMN + "/Header/HeaderActions"
const _THREE_COLUMN_MIN_WIDTH := 700.0
const _COMPACT_STAGE_BREAKPOINT := 860.0
const _CONFIRM_FX_MIN_MS := 460

func _resolve_ui(unique_name: String, fallback_path: String) -> Node:
	var node := get_node_or_null(NodePath("%" + unique_name))
	if node != null:
		return node
	node = get_node_or_null(NodePath(fallback_path))
	if node == null:
		push_warning("[FamilyFoundingDialog] missing UI node '%s' (fallback '%s')" % [unique_name, fallback_path])
	return node

@onready var _collapsed_entry: Button = _resolve_ui("CollapsedEntry", "CollapsedEntry") as Button
@onready var _grid: GridContainer = _resolve_ui("CardGrid", _PATH_BODY + "/CardsScroll/CardGrid") as GridContainer
@onready var _cards_scroll: ScrollContainer = _resolve_ui("CardsScroll", _PATH_BODY + "/CardsScroll") as ScrollContainer
@onready var _shared_details_panel: PanelContainer = _resolve_ui("SharedDetailsPanel", _PATH_BODY + "/SharedDetailsPanel") as PanelContainer
@onready var _shared_details_scroll: ScrollContainer = _resolve_ui("SharedDetailsScroll", _PATH_BODY + "/SharedDetailsPanel/DetailsMargin/SharedDetailsScroll") as ScrollContainer
@onready var _shared_details_content: VBoxContainer = _resolve_ui("SharedDetailsContent", _PATH_BODY + "/SharedDetailsPanel/DetailsMargin/SharedDetailsScroll/SharedDetailsContent") as VBoxContainer
@onready var _status: Label = _resolve_ui("Status", _PATH_BODY + "/Status") as Label
@onready var _archive_surface: ArchivalSurface = get_node_or_null("ArchiveSurface") as ArchivalSurface
@onready var _frame: PanelContainer = get_node_or_null("ArchiveSurface/Frame") as PanelContainer
@onready var _header: Control = get_node_or_null(_PATH_COLUMN + "/Header") as Control
@onready var _rule: CanvasItem = get_node_or_null(_PATH_COLUMN + "/Rule") as CanvasItem
@onready var _body: Control = get_node_or_null(_PATH_BODY) as Control
@onready var _prompt_box: Control = get_node_or_null(_PATH_BODY + "/Prompt") as Control
@onready var _prompt: Label = get_node_or_null(_PATH_BODY + "/Prompt/Margin/Text") as Label
@onready var _queue_badge: PanelContainer = _resolve_ui("QueueBadge", _PATH_HEADER_ACTIONS + "/QueueBadge") as PanelContainer
@onready var _queue_label: Label = _resolve_ui("QueueLabel", _PATH_HEADER_ACTIONS + "/QueueBadge/QueueLabel") as Label
@onready var _locate_button: Button = _resolve_ui("LocateButton", _PATH_HEADER_ACTIONS + "/LocateButton") as Button
@onready var _collapse_button: Button = _resolve_ui("CollapseButton", _PATH_HEADER_ACTIONS + "/CollapseButton") as Button

var dawn_starter := false
var _offer_id := 0
var _generation := 0
var _cell_index := -1
var _settlement_name := "本地"
var _is_split := false
var _collapsed := false
var _manual_collapsed := false
var _inspector_obscures := false
var _above_existing_inspector := false
var _expanded_index := -1
var _pending := false
var _offer_open := false
var _close_revision := 0
var _stage_delay: Tween

func _cancel_stage_delay() -> void:
	if _stage_delay != null and _stage_delay.is_valid(): _stage_delay.kill()
	_stage_delay = null

func _after_stage_delay(seconds: float, callback: Callable) -> void:
	_cancel_stage_delay()
	_stage_delay = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_stage_delay.tween_interval(seconds)
	_stage_delay.tween_callback(callback)

var _layout_revision := 0
var _confirm_fx_until_msec := 0
var _layout_rect := Rect2()
var _has_custom_safe_area := false
var _safe_area := Rect2()
var _stage_columns := 3
var _cards: Array[FamilyFoundingCard] = []
@onready var _veil: ColorRect = $Veil
var _revealed := {}
var _dealing := false
var _paper_burst: FoundingFx.PaperBurstOverlay


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_paper_burst = FoundingFx.PaperBurstOverlay.new()
	_paper_burst.z_index = 6
	add_child(_paper_burst)
	_paper_burst.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _archive_surface != null:
		_archive_surface.configure_header("望族兴起", "择一扶持", &"family.house")
	if _grid != null:
		for child in _grid.get_children():
			if child is FamilyFoundingCard:
				_cards.append(child as FamilyFoundingCard)
	for index in _cards.size():
		_cards[index].selected.connect(_on_card_pressed.bind(index))
		_cards[index].details_requested.connect(_on_details_requested.bind(index))
		_cards[index].hover_state_changed.connect(_on_card_hover_changed.bind(index))
	if _locate_button != null:
		_locate_button.icon = IconCatalog.texture_for_key(&"action.pin")
		_locate_button.add_theme_constant_override("icon_max_width", 18)
		_locate_button.pressed.connect(_on_locate_pressed)
	if _collapse_button != null:
		_collapse_button.text = "收起看图"
		_collapse_button.icon = IconCatalog.texture_for_key(&"action.fit")
		_collapse_button.add_theme_constant_override("icon_max_width", 18)
		_collapse_button.pressed.connect(toggle_collapsed)
	if _collapsed_entry == null:
		return
	_collapsed_entry.add_theme_color_override("font_focus_color", UITokens.ARCHIVE_INK)
	_collapsed_entry.pressed.connect(func() -> void:
		_manual_collapsed = false
		if _inspector_obscures:
			_above_existing_inspector = true
			_sync_collapsed(true)
		else:
			set_collapsed(false))
	get_viewport().size_changed.connect(_update_columns)


func set_safe_area(rect: Rect2) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	_has_custom_safe_area = true
	_safe_area = rect
	_update_columns()


func present_offer(offer: Dictionary) -> void:
	if _offer_open and _offer_id == int(offer.get("offer_id", 0)) and _generation == int(offer.get("generation", 0)):
		if _collapsed:
			_manual_collapsed = false
			if _inspector_obscures:
				_above_existing_inspector = true
				_sync_collapsed(true)
			else:
				set_collapsed(false)
		return
	_cancel_stage_delay()
	_close_revision += 1
	_confirm_fx_until_msec = 0
	_offer_open = true
	_pending = false
	_expanded_index = -1
	if _paper_burst != null:
		_paper_burst.clear()
	UIAnimation.cancel(_archive_surface)
	_offer_id = int(offer.get("offer_id", 0))
	_generation = int(offer.get("generation", 0))
	_cell_index = int(offer.get("cell", -1))
	var settlement := String(offer.get("settlement_name", "")).strip_edges()
	if settlement.is_empty():
		settlement = "地块 #%d" % _cell_index if _cell_index >= 0 else "本地"
	_settlement_name = settlement
	var population := int(offer.get("milestone_population", 0))
	var cell_pop := int(offer.get("cell_population", population))
	var remaining := int(offer.get("queue_remaining", 0))
	var starter := bool(offer.get("starter", false)) or \
		String(offer.get("kind", "FOUNDING")) == "STARTER"
	var split := String(offer.get("kind", "FOUNDING")) == "SPLIT"
	_is_split = split
	if _archive_surface != null:
		_archive_surface.configure_header("%s · %s" % [settlement,
			"分支立族" if split else ("开局立族" if starter else "望族兴起")],
			"择定家风 · 三策择一" if split or starter else
			"人口 %s · 三户择一扶持" % UITokens.format_compact_number_cn(float(cell_pop), 0), &"family.house")
	if _queue_badge != null and _queue_label != null:
		_queue_badge.visible = remaining > 0
		_queue_label.text = "另有 %d 处待决" % remaining
	if _locate_button != null:
		_locate_button.text = "定位城市"
		_locate_button.tooltip_text = "定位%s并查看详情" % settlement
	if _prompt != null:
		if split:
			_prompt.text = "%s在%s的本地整支可独立立族，保留原姓氏并择定新家风，原家族仍在其他城市继续存在。" % [
				String(offer.get("source_family_name", "原家族")), settlement]
		elif starter and dawn_starter:
			_prompt.text = "母城临河。比较省粮、雨天助农和分家时的收益。点“收起看图”可查地形。选定后其余两户离开。"
		elif starter:
			_prompt.text = "为%s选择一户家族。先比较家风的生效条件，再看哪户适合当地产业。其余两户不会出现。" % settlement
		else:
			_prompt.text = "%s人口已达 %s。择一户扶持，其余两户将不再出现。" % [
				settlement, UITokens.format_compact_number_cn(float(population), 0)]
		if int(offer.get("district_id", 0)) > 0:
			var district := String(offer.get("district_name", "")).strip_edges()
			if district.is_empty(): district = "地方辖区"
			_prompt.text += " %s · 已有 %d/%d 家，本次预占一席。" % [district, offer.family_count, offer.family_limit]
	_collapsed_entry.text = "%s · %s    展开" % [settlement,
		"待定家风" if split else ("待择开局家族" if starter else "待择族")]
	_status.text = ""
	_status.visible = false
	_status.modulate = UITokens.ARCHIVE_INK_MUTED
	var candidates: Array = offer.get("candidates", [])
	for index in _cards.size():
		var candidate: Dictionary = candidates[index] if index < candidates.size() else {}
		_cards[index].set_candidate(candidate, index)
		# Prefer the alternate engraving when two candidates would look identical.
		if index > 0 and not candidate.is_empty():
			for prev in index:
				if _cards[prev]._scene_art.texture == _cards[index]._scene_art.texture:
					var path := _cards[index]._scene_art.texture.resource_path
					var number := int(path.get_file().get_basename().trim_prefix("scene_"))
					_cards[index]._scene_art.texture = load(path.get_base_dir() + "/scene_%02d.webp" % [number ^ 1])
					break
	_refresh_shared_details()
	_manual_collapsed = false
	# Explicit marker clicks take priority over details already open. A later
	# inspector opening can still fold the cards without losing their state.
	_above_existing_inspector = _inspector_obscures
	_collapsed = false
	_cards_scroll.scroll_vertical = 0
	_apply_collapsed_visuals(false)
	_update_columns()
	visible = true
	move_to_front()
	var reveal_key := "%d/%d/%d" % [_offer_id, _generation, _cell_index]
	_dealing = not _collapsed and not UIAnimation.reduced_motion() and not _revealed.has(reveal_key)
	if _dealing:
		_revealed[reveal_key] = true
		_veil.modulate.a = 0.0
		create_tween().tween_property(_veil, "modulate:a", 1.0, 0.18)
		for card in _cards:
			card.prepare_deal_reveal()
		if _archive_surface != null:
			UIAnimation.refresh_rest_position(_archive_surface)
			UIAnimation.fade_slide_in(_archive_surface, Vector2(-14.0, 0.0), UITokens.ANIM_MED)
			UIAudioFeedbackScript.play_for(self, &"open")
		call_deferred("_begin_deal_reveal", _close_revision)
	else:
		for card in _cards:
			card.reset_stage_motion()
	_grab_first_card_focus()


func _begin_deal_reveal(revision: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree() or revision != _close_revision or not _offer_open:
		return
	_fit_dialog_height()
	await get_tree().process_frame
	if not is_inside_tree() or revision != _close_revision or not _offer_open:
		return
	if _collapsed or not _dealing:
		for card in _cards:
			card.reset_stage_motion()
		return
	for index in _cards.size():
		_cards[index].play_deal_reveal(0.18 + float(index) * 0.06, index)
	_after_stage_delay(1.45, func():
		if revision == _close_revision: _dealing = false)


func reveal_all() -> void:
	if not _dealing: return
	_cancel_stage_delay()
	_dealing = false
	_veil.modulate.a = 1.0
	for card in _cards: card.reset_stage_motion()


func _input(event: InputEvent) -> void:
	if not _offer_open or _collapsed or _pending: return
	if event.is_action_pressed("ui_cancel"):
		if _expanded_index >= 0: _close_shared_details()
		else: set_collapsed(true)
		get_viewport().set_input_as_handled()
	elif _dealing and (event.is_action_pressed("ui_accept") or (
		event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)):
		reveal_all()
		get_viewport().set_input_as_handled()


func _on_card_hover_changed(hovered: bool, hovered_index: int) -> void:
	if _pending:
		return
	for index in _cards.size():
		if _cards[index].candidate_empty():
			continue
		var keep_bright := (index == hovered_index) or (index == _expanded_index)
		_cards[index].set_stage_dimmed(hovered and not keep_bright)


func _on_details_requested(index: int) -> void:
	if not _offer_open or index < 0 or index >= _cards.size() or _cards[index].candidate_empty():
		return
	_expanded_index = -1 if _expanded_index == index else index
	for card_index in _cards.size():
		_cards[card_index].set_details_expanded(card_index == _expanded_index)
		_cards[card_index].set_stage_dimmed(false)
	_refresh_shared_details()
	_update_columns()


func _close_shared_details() -> void:
	if _expanded_index < 0:
		return
	_expanded_index = -1
	for card in _cards:
		card.set_details_expanded(false)
		card.set_stage_dimmed(false)
	_refresh_shared_details()
	_update_columns()


func _refresh_shared_details() -> void:
	if _shared_details_panel == null or _shared_details_content == null:
		return
	if _expanded_index < 0 or _expanded_index >= _cards.size() or _cards[_expanded_index].candidate_empty():
		_shared_details_panel.visible = false
		for child in _shared_details_content.get_children():
			_shared_details_content.remove_child(child)
			child.queue_free()
		return
	var card := _cards[_expanded_index]
	var two_col := _stage_columns == 3 and _layout_rect.size.x >= 680.0
	DossierContent.populate_shared_drawer(
		_shared_details_content,
		card.candidate_data(),
		card.lineage_accent(),
		two_col,
		_close_shared_details)
	_shared_details_panel.visible = true
	if _shared_details_scroll != null:
		_shared_details_scroll.scroll_vertical = 0


func _grab_first_card_focus() -> void:
	for card in _cards:
		if not card.candidate_empty():
			card.details_button().grab_focus()
			break


func toggle_collapsed() -> void:
	set_collapsed(not _manual_collapsed)


func set_collapsed(collapsed: bool, animate: bool = true) -> void:
	_manual_collapsed = collapsed
	_sync_collapsed(animate)


func set_inspector_obscures(obscures: bool) -> void:
	if _inspector_obscures == obscures:
		return
	_inspector_obscures = obscures
	_above_existing_inspector = false
	_sync_collapsed(true)


func _sync_collapsed(animate: bool) -> void:
	var collapsed := _manual_collapsed or (_inspector_obscures and not _above_existing_inspector)
	if _collapsed == collapsed:
		return
	_collapsed = collapsed
	UIAnimation.cancel(_archive_surface)
	_archive_surface.position = _layout_rect.position.round()
	UIAnimation.refresh_rest_position(_archive_surface)
	_apply_collapsed_visuals(animate)
	_update_columns()
	if _offer_open:
		if _collapsed:
			var focus_owner := get_viewport().gui_get_focus_owner()
			if focus_owner != null and is_ancestor_of(focus_owner):
				focus_owner.release_focus()
		else:
			_grab_first_card_focus()
	collapsed_changed.emit(_collapsed)


func is_collapsed() -> bool:
	return _collapsed


func _apply_collapsed_visuals(animate: bool) -> void:
	_veil.visible = not _collapsed
	if _collapsed: reveal_all()
	_archive_surface.visible = not _collapsed
	_collapsed_entry.visible = false
	if _body != null:
		_body.visible = not _collapsed
	if _rule != null:
		_rule.visible = not _collapsed
	if animate and _offer_open and not _collapsed:
		UIAnimation.crossfade(_archive_surface, UITokens.ANIM_FAST)


func _on_locate_pressed() -> void:
	locate_cell_requested.emit(_cell_index)


func _on_card_pressed(index: int) -> void:
	if not _offer_open or _pending or index < 0 or index >= _cards.size() or _cards[index].candidate_empty():
		return
	reveal_all()
	_set_pending("等待册封…")
	var stamp_text := ""
	for card_index in _cards.size():
		if _cards[card_index].candidate_empty():
			continue
		if card_index == index:
			_cards[card_index].play_confirm_stamp(stamp_text)
		else:
			_cards[card_index].play_fold_away()
	if _paper_burst != null:
		var origin := _cards[index].get_global_rect().get_center() - global_position
		_paper_burst.burst(origin, _cards[index].lineage_accent(), 26)
	_confirm_fx_until_msec = 0 if UIAnimation.reduced_motion() else (Time.get_ticks_msec() + _CONFIRM_FX_MIN_MS)
	UIAudioFeedbackScript.play_for(self, &"family_seal")
	choice_requested.emit(_offer_id, _generation, index)


func _resolved_safe_area() -> Rect2:
	var parent_ctrl := get_parent() as Control
	var host_size := parent_ctrl.size if parent_ctrl != null and parent_ctrl.size.x > 1.0 and parent_ctrl.size.y > 1.0 else get_viewport_rect().size
	if _has_custom_safe_area and _safe_area.size.x > 0.0 and _safe_area.size.y > 0.0:
		return _safe_area
	var left := 24.0
	var top := 52.0
	var bottom := 48.0
	var right := 24.0
	return Rect2(
		Vector2(left, top),
		Vector2(
			maxf(host_size.x - left - right, 320.0),
			maxf(host_size.y - top - bottom, 260.0)
		)
	)


func _update_columns() -> void:
	# present_offer lays out the cards with the latest safe area before showing them.
	if not _offer_open or _grid == null or _archive_surface == null:
		return
	var safe := _resolved_safe_area()
	var available := maxf(safe.size.x - UITokens.SPACE_LG, 1.0)
	var portrait := ViewportProfile.is_portrait_size(safe.size)
	var stage_columns := 3 if (not portrait and available >= _THREE_COLUMN_MIN_WIDTH) \
		else (2 if available >= 600.0 else 1)
	var width: float
	if stage_columns == 3:
		width = minf(1380.0, available - 12.0)
	elif stage_columns == 2:
		width = minf(UITokens.FAMILY_FOUNDING_STAGE_WIDTH, available)
	else:
		var wide := get_viewport_rect().size.x >= 1440.0
		var preferred_width := UITokens.FAMILY_FOUNDING_WIDE_WIDTH if wide else UITokens.FAMILY_FOUNDING_WIDTH
		width = minf(preferred_width, available)
		if available >= 400.0 + UITokens.FAMILY_FOUNDING_MAP_GAP:
			width = minf(width, available - UITokens.FAMILY_FOUNDING_MAP_GAP)
		width = clampf(width, minf(available, 320.0), available)

	if _header is BoxContainer:
		var stack_header := width < 600.0
		(_header as BoxContainer).vertical = stack_header
		var actions := _header.get_node_or_null("HeaderActions") as Control
		if actions != null:
			actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL if stack_header else Control.SIZE_SHRINK_END

	var prev_cols := _stage_columns
	_stage_columns = stage_columns
	var compact_stage := stage_columns < 3 or width < _COMPACT_STAGE_BREAKPOINT or TouchUI.is_short_viewport()
	_grid.columns = stage_columns
	_grid.add_theme_constant_override("h_separation", 8 if compact_stage else 10)
	_grid.add_theme_constant_override("v_separation", 8 if compact_stage else 10)
	for card in _cards:
		card.set_compact(compact_stage or safe.size.y < 720)
		var art_height := clampf(minf(width * 0.144, safe.size.y * 0.24), 88, 206)
		if stage_columns == 3 and safe.size.y < 600:
			art_height = clampf(safe.size.y - 422, 88, art_height)
		card.set_art_height(art_height if _expanded_index < 0 else clampf(safe.size.y - 636, 48, art_height))
		card.set_stage_stretch(stage_columns == 3)
	_archive_surface.set_compact(compact_stage)
	if prev_cols != stage_columns and _expanded_index >= 0:
		_refresh_shared_details()

	_collapsed_entry.position = (safe.position + Vector2(UITokens.SPACE_SM, UITokens.SPACE_SM)).round()
	_collapsed_entry.size = Vector2(minf(UITokens.FAMILY_FOUNDING_COLLAPSED_WIDTH, available), 44.0)

	# Apply width immediately, then refine height from measured content on next frame.
	var max_height := maxf(safe.size.y - UITokens.SPACE_MD, 220.0)
	if _cards_scroll != null:
		_cards_scroll.custom_minimum_size.y = clampf(max_height * 0.40, 120.0, 180.0)
	var initial_height := _estimate_dialog_height(max_height)
	_apply_surface_rect(safe, width, initial_height, max_height)
	_setup_focus_neighbors()
	_layout_revision += 1
	call_deferred("_deferred_fit_height", _layout_revision)


func _deferred_fit_height(revision: int) -> void:
	if not is_inside_tree() or revision != _layout_revision:
		return
	await get_tree().process_frame
	if not is_inside_tree() or revision != _layout_revision:
		return
	_fit_dialog_height()
	# Wait for wrapped text and the three-column row to settle at the final width.
	# One tall dual-effect card sets the action baseline for all three cards.
	await get_tree().process_frame
	if not is_inside_tree() or revision != _layout_revision or not _offer_open or _stage_columns != 3 or _expanded_index >= 0:
		return
	var overflow := ceilf(_grid.get_combined_minimum_size().y - _cards_scroll.size.y)
	if overflow > 0:
		for card in _cards:
			card.trim_art(overflow)


func _fit_dialog_height() -> void:
	if _archive_surface == null or _grid == null:
		return
	var safe := _resolved_safe_area()
	var max_height := maxf(safe.size.y - UITokens.SPACE_MD, 220.0)
	var width := _layout_rect.size.x
	if width <= 1.0:
		return
	var height := _estimate_dialog_height(max_height)
	_apply_surface_rect(safe, width, height, max_height)


func _estimate_dialog_height(max_height: float) -> float:
	if _stage_columns < 3:
		if _shared_details_panel != null and _shared_details_panel.visible and _shared_details_scroll != null:
			_shared_details_scroll.custom_minimum_size.y = minf(220.0, max_height * 0.36)
		return max_height

	var chrome_h := 56.0 # Frame 9-slice content margins + MarginContainer vertical padding
	if _header != null:
		chrome_h += maxf(_header.get_combined_minimum_size().y, _header.size.y) + 8.0
	if _rule != null and _rule.visible:
		chrome_h += 8.0
	if _prompt_box != null and _prompt_box.visible:
		chrome_h += maxf(_prompt_box.get_combined_minimum_size().y, _prompt_box.size.y) + 8.0
	if _status != null and _status.visible:
		chrome_h += maxf(_status.get_combined_minimum_size().y, 26.0) + 6.0

	var cards_h := 0.0
	for card in _cards:
		if not card.candidate_empty():
			cards_h = maxf(cards_h, card.get_combined_minimum_size().y)
	cards_h = maxf(cards_h, 210.0) + 14.0

	var details_h := 0.0
	if _shared_details_panel != null and _shared_details_panel.visible and _shared_details_content != null:
		var raw_details := _shared_details_content.get_combined_minimum_size().y + 10.0
		# Always keep all three candidate cards & action buttons completely visible first;
		# the bottom shared drawer uses the remaining height and scrolls if needed.
		var budget_for_details := maxf(120.0, max_height - chrome_h - cards_h - 32.0)
		var scroll_h := clampf(raw_details, 110.0, minf(280.0, budget_for_details))
		if _shared_details_scroll != null:
			_shared_details_scroll.custom_minimum_size.y = scroll_h
		details_h = scroll_h + 26.0 + 8.0
	elif _shared_details_scroll != null:
		_shared_details_scroll.custom_minimum_size.y = 0.0

	return clampf(chrome_h + cards_h + details_h, 280.0, max_height)


func _apply_surface_rect(safe: Rect2, width: float, height: float, max_height: float) -> void:
	var clamped_height := clampf(height, minf(220.0, safe.size.y), safe.size.y)
	var max_top := maxf(0.0, safe.size.y - clamped_height)
	var top_offset := minf(float(UITokens.SPACE_SM), max_top)
	if _stage_columns == 3 and max_height > clamped_height + 16.0:
		top_offset = clampf(roundf((safe.size.y - clamped_height) * 0.28),
			minf(float(UITokens.SPACE_SM), max_top), max_top)
	var clamped_width := clampf(width, 1.0, maxf(safe.size.x - UITokens.SPACE_SM, 1.0))
	var rect := Rect2(
		safe.position + Vector2((safe.size.x - clamped_width) * 0.5, max_top * 0.5),
		Vector2(clamped_width, clamped_height))
	if rect != _layout_rect:
		UIAnimation.cancel(_archive_surface)
		_archive_surface.position = rect.position.round()
		_archive_surface.size = rect.size.round()
		_layout_rect = rect
		UIAnimation.refresh_rest_position(_archive_surface)


func _setup_focus_neighbors() -> void:
	var buttons: Array[Button] = [_locate_button, _collapse_button]
	for card in _cards:
		if not card.candidate_empty():
			buttons.append(card.details_button())
			buttons.append(card.choose_button())
	for index in buttons.size():
		var button := buttons[index]
		button.focus_mode = Control.FOCUS_ALL
		var previous := buttons[(index + buttons.size() - 1) % buttons.size()]
		var next := buttons[(index + 1) % buttons.size()]
		button.focus_previous = button.get_path_to(previous)
		button.focus_next = button.get_path_to(next)
		button.focus_neighbor_top = button.focus_previous
		button.focus_neighbor_bottom = button.focus_next
		button.focus_neighbor_left = button.focus_previous
		button.focus_neighbor_right = button.focus_next


func _set_pending(message: String) -> void:
	_pending = true
	for card in _cards:
		card.choose_button().disabled = true
	_status.text = message
	_status.visible = not message.is_empty()
	_status.modulate = UITokens.ARCHIVE_INK_MUTED


func show_error(message: String) -> void:
	_pending = false
	_confirm_fx_until_msec = 0
	if _paper_burst != null:
		_paper_burst.clear()
	for card in _cards:
		card.reset_stage_motion()
		card.choose_button().disabled = card.candidate_empty()
	_status.text = "扶持未完成：%s" % message if not message.is_empty() \
		else "扶持未完成，请重试。"
	_status.visible = true
	_status.modulate = UITokens.RISK


func close_offer() -> void:
	if not _offer_open:
		return
	reveal_all()
	_offer_open = false
	_pending = false
	_cancel_stage_delay()
	_close_revision += 1
	var revision := _close_revision
	_offer_id = 0
	_generation = 0
	_cell_index = -1
	var wait_ms := maxi(0, _confirm_fx_until_msec - Time.get_ticks_msec())
	_confirm_fx_until_msec = 0
	if _collapsed:
		if _paper_burst != null:
			_paper_burst.clear()
		_status.text = ""
		_status.visible = false
		for card in _cards:
			card.reset_stage_motion()
		UIAnimation.cancel(_collapsed_entry)
		visible = false
		return
	if wait_ms > 0 and is_inside_tree():
		_after_stage_delay(float(wait_ms) / 1000.0, _fade_closed.bind(revision))
		return
	_fade_closed(revision)


func _fade_closed(revision: int) -> void:
	if not is_inside_tree() or revision != _close_revision or _offer_open: return
	if _paper_burst != null:
		_paper_burst.clear()
	_status.text = ""
	_status.visible = false
	for card in _cards:
		card.reset_stage_motion()
	UIAnimation.fade_slide_out(_archive_surface, Vector2(-14.0, 0.0), UITokens.ANIM_FAST)
	_after_stage_delay(UITokens.ANIM_FAST, func():
		if revision == _close_revision and not _offer_open: visible = false)


func is_offer_open() -> bool:
	return _offer_open


func is_pending() -> bool:
	return _pending


func current_offer_id() -> int:
	return _offer_id


func current_cell_index() -> int:
	return _cell_index


func shared_details_panel() -> PanelContainer:
	return _shared_details_panel


func map_reserved_right_edge() -> float:
	return 0.0 # The centered stage is not a left-hand camera inset.
