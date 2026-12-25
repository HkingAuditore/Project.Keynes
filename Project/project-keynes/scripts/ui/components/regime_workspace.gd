extends Control
class_name RegimeWorkspace

## 法律页：左栏槽位列表，右栏聚焦当前选中槽位的现行法律与已解锁候选项。
## 工作区只发出玩家意图；Country runtime 是权威，提交结果经政治视图模型回报。
signal regime_change_requested(regime_id: StringName)

const CardScene := preload("res://scenes/ui/regime_charter_card.tscn")
const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")
const STACK_WIDTH := 820.0
const SLOT_PANE_WIDE := 272.0
const SLOT_PANE_MEDIUM := 236.0
const SLOT_ICON_SIZE := Vector2(28, 28)

var _model: Dictionary = {}
var _player_controller = null
var _compact := false
var _selected_slot_id := ""
var _slot_order := PackedStringArray()
var _slot_rows: Dictionary = {}
var _cards: Dictionary = {}
var _card_order := PackedStringArray()
var _pending_by_slot: Dictionary = {}
var _pending_day_by_slot: Dictionary = {}
var _status_text := ""
var _status_error := false

@onready var _split: BoxContainer = $Split
@onready var _slot_pane: PanelContainer = $Split/SlotPane
@onready var _slot_scroll: ScrollContainer = $Split/SlotPane/SlotScroll
@onready var _slot_list: BoxContainer = $Split/SlotPane/SlotScroll/SlotList
@onready var _detail_pane: PanelContainer = $Split/DetailPane
@onready var _cards_host: VBoxContainer = $Split/DetailPane/DetailScroll/Column/Cards
@onready var _status: Label = $Split/DetailPane/DetailScroll/Column/Status
@onready var _empty: Label = $Empty


func _ready() -> void:
	resized.connect(_update_layout)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			for card in _cards.values():
				(card as RegimeCharterCard).disarm())
	if not _model.is_empty():
		_apply_model()
	call_deferred("_focus_initial_action")


func set_player_controller(controller) -> void:
	_player_controller = controller


func set_model(model: Dictionary) -> void:
	_model = model
	if is_node_ready():
		_apply_model()


func refresh_model(model: Dictionary) -> void:
	set_model(model)


func set_compact(compact: bool) -> void:
	_compact = compact
	if is_node_ready():
		_update_layout()


func select_slot(slot_id: String) -> void:
	if _selected_slot_id == slot_id:
		return
	_selected_slot_id = slot_id
	if is_node_ready():
		_apply_model()


func focus_initial_action() -> void:
	_focus_initial_action()


func _regime_model() -> Dictionary:
	var political: Dictionary = _model.get("politics", _model)
	if political.has("regime") and political.get("regime") is Dictionary:
		return political.get("regime", {})
	return political


func _resolved_slots(regime: Dictionary) -> Array:
	var slots: Array = regime.get("slots", [])
	if not slots.is_empty():
		return slots
	var fallback_rows: Array = regime.get("options", regime.get("definitions", []))
	if fallback_rows.is_empty():
		return []
	var current_id := String(regime.get("current_id", regime.get("regime_id", "")))
	var switchable := 0
	for raw in fallback_rows:
		var row: Dictionary = raw
		var rid := String(row.get("id", ""))
		if rid != current_id and bool(row.get("selectable", true)) and not bool(row.get("locked", false)):
			switchable += 1
	return [{
		"id": "default",
		"display_name": "法律",
		"icon_key": &"country.politics",
		"current_id": current_id,
		"current_name": String(regime.get("current_name", current_id)),
		"switchable_count": switchable,
		"options": fallback_rows,
	}]


func _apply_model() -> void:
	var regime := _regime_model()
	var slots := _resolved_slots(regime)
	var available := bool(regime.get("available", not slots.is_empty()))
	_empty.visible = not available or slots.is_empty()
	_empty.text = String(regime.get("reason", ""))
	_split.visible = not _empty.visible
	if _empty.visible:
		return

	var day := int(_model.get("current_day", -1))
	var explicit_pending := String(regime.get("pending_id", ""))
	var order := PackedStringArray()
	var slot_by_id := {}
	for raw_slot in slots:
		var slot_data: Dictionary = raw_slot
		var sid := String(slot_data.get("id", "default"))
		var current_id := String(slot_data.get("current_id", ""))
		var pending_id := String(_pending_by_slot.get(sid, ""))
		if not pending_id.is_empty():
			var pending_day := int(_pending_day_by_slot.get(sid, -1))
			if pending_id == current_id:
				_pending_by_slot.erase(sid)
				_pending_day_by_slot.erase(sid)
				pending_id = ""
				_set_status("", false)
			elif day >= 0 and pending_day >= 0 and day > pending_day + 1:
				_pending_by_slot.erase(sid)
				_pending_day_by_slot.erase(sid)
				pending_id = ""
				_set_status("切换未生效，请重试。", true)
		if not explicit_pending.is_empty():
			for raw_opt in slot_data.get("options", []):
				if String((raw_opt as Dictionary).get("id", "")) == explicit_pending:
					_pending_by_slot[sid] = explicit_pending
					break
		order.append(sid)
		slot_by_id[sid] = slot_data

	if _selected_slot_id.is_empty() or not slot_by_id.has(_selected_slot_id):
		_selected_slot_id = String(order[0])

	if order != _slot_order:
		_rebuild_slot_rows(order)

	for sid in order:
		_update_slot_row(sid, slot_by_id[sid], sid == _selected_slot_id)

	var active_slot: Dictionary = slot_by_id[_selected_slot_id]
	_render_slot_detail(active_slot)
	_update_layout()


func _rebuild_slot_rows(order: PackedStringArray) -> void:
	for child in _slot_list.get_children():
		_slot_list.remove_child(child)
		child.queue_free()
	_slot_rows.clear()
	for sid in order:
		var card := PanelContainer.new()
		card.name = "Slot_%s" % sid
		card.theme_type_variation = &"PKPaperCard"
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.focus_mode = Control.FOCUS_ALL
		card.custom_minimum_size = Vector2(0, 56)

		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var stripe := ColorRect.new()
		stripe.name = "Stripe"
		stripe.custom_minimum_size = Vector2(4, 0)
		stripe.size_flags_vertical = Control.SIZE_EXPAND_FILL
		stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(stripe)

		var icon := IconBadgeScene.instantiate() as IconBadge
		icon.name = "Icon"
		icon.custom_minimum_size = SLOT_ICON_SIZE
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(icon)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		texts.add_theme_constant_override("separation", 1)
		texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(texts)

		var slot_label := UIControlParts.label()
		slot_label.name = "SlotName"
		slot_label.theme_type_variation = &"PKDossierKicker"
		slot_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		slot_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		slot_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texts.add_child(slot_label)

		var current_label := UIControlParts.label()
		current_label.name = "CurrentLaw"
		current_label.theme_type_variation = &"PKDossierRowText"
		current_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		current_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		current_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		texts.add_child(current_label)

		var badge := UIControlParts.label()
		badge.name = "Badge"
		badge.theme_type_variation = &"PKDossierChip"
		badge.autowrap_mode = TextServer.AUTOWRAP_OFF
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(badge)

		card.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
					and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				select_slot(sid)
			elif event.is_action_pressed("ui_accept"):
				select_slot(sid))

		_slot_list.add_child(card)
		_slot_rows[sid] = {
			"card": card,
			"stripe": stripe,
			"icon": icon,
			"slot_name": slot_label,
			"current_law": current_label,
			"badge": badge,
		}
	_slot_order = order


func _update_slot_row(sid: String, slot_data: Dictionary, selected: bool) -> void:
	var refs: Dictionary = _slot_rows.get(sid, {})
	if refs.is_empty():
		return
	var stripe := refs["stripe"] as ColorRect
	stripe.color = UITokens.DOSSIER_OXBLOOD if selected else Color(0, 0, 0, 0)
	var icon := refs["icon"] as IconBadge
	icon.set_semantic(StringName(slot_data.get("icon_key", RegimePresenter.slot_icon(sid))),
		UITokens.DOSSIER_OXBLOOD if selected else UITokens.DOSSIER_INK_SOFT)
	var slot_label := refs["slot_name"] as Label
	slot_label.text = String(slot_data.get("display_name", sid))
	slot_label.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if selected else UITokens.DOSSIER_INK_MUTED)
	var current_label := refs["current_law"] as Label
	current_label.text = String(slot_data.get("current_name", ""))
	var badge := refs["badge"] as Label
	var pending_id := String(_pending_by_slot.get(sid, ""))
	var switchable := int(slot_data.get("switchable_count", 0))
	if not pending_id.is_empty():
		badge.visible = true
		badge.text = "待生效"
		badge.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS)
	elif switchable > 0:
		badge.visible = true
		badge.text = "+%d" % switchable
		badge.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	else:
		badge.visible = false
	var card := refs["card"] as Control
	card.self_modulate = Color(1, 1, 1, 1) if selected else Color(1, 1, 1, 0.88)


func _render_slot_detail(slot_data: Dictionary) -> void:
	var sid := String(slot_data.get("id", "default"))
	var current_id := String(slot_data.get("current_id", ""))
	var pending_id := String(_pending_by_slot.get(sid, ""))
	var rows: Array = slot_data.get("options", [])
	var ordered: Array = []
	var incompatible_rows: Array = []
	var current_row: Dictionary = {}
	for raw in rows:
		var row: Dictionary = raw
		var rid := String(row.get("id", ""))
		if rid != current_id and bool(row.get("locked", false)):
			continue
		if rid == current_id:
			current_row = row
			ordered.push_front(row)
		elif bool(row.get("incompatible", false)):
			incompatible_rows.append(row)
		else:
			ordered.append(row)
	for row in incompatible_rows:
		ordered.append(row)

	var order := PackedStringArray()
	for raw in ordered:
		order.append(String((raw as Dictionary).get("id", "")))
	if order != _card_order:
		_rebuild_cards(order)

	for raw in ordered:
		var row: Dictionary = raw
		var id := String(row.get("id", ""))
		var is_incompat := bool(row.get("incompatible", false))
		var state := "current" if id == current_id else (
			"pending" if id == pending_id else (
			"incompatible" if is_incompat else (
			"locked" if not pending_id.is_empty()
			else "available")))
		(_cards[id] as RegimeCharterCard).set_data(row, state,
			_switch_summary(current_row, row))


func _rebuild_cards(order: PackedStringArray) -> void:
	for child in _cards_host.get_children():
		_cards_host.remove_child(child)
		child.queue_free()
	_cards.clear()
	for id in order:
		var card := CardScene.instantiate() as RegimeCharterCard
		_cards_host.add_child(card)
		card.change_requested.connect(_on_change_requested)
		card.armed.connect(_on_card_armed)
		_cards[id] = card
	_card_order = order


func _switch_summary(current: Dictionary, target: Dictionary) -> String:
	var lost := PackedStringArray()
	var gained := PackedStringArray()
	var now := {}
	for raw in current.get("powers", []):
		now[String((raw as Dictionary).get("key", ""))] = bool((raw as Dictionary).get("granted", false))
	for raw in target.get("powers", []):
		var power: Dictionary = raw
		var had := bool(now.get(String(power.get("key", "")), false))
		if had and not bool(power.get("granted", false)):
			lost.append(String(power.get("label", "")))
		elif not had and bool(power.get("granted", false)):
			gained.append(String(power.get("label", "")))
	var parts := PackedStringArray()
	if not lost.is_empty():
		parts.append("失去%s" % "、".join(lost))
	if not gained.is_empty():
		parts.append("获得%s" % "、".join(gained))
	var unhappy := PackedStringArray()
	for raw in target.get("opponents", []):
		unhappy.append(String((raw as Dictionary).get("name", "")))
	if not unhappy.is_empty():
		parts.append("%s不满" % "、".join(unhappy))
	return "；".join(parts)


func _on_card_armed(regime_id: StringName) -> void:
	for id in _cards.keys():
		if String(id) != String(regime_id):
			(_cards[id] as RegimeCharterCard).disarm()


func _on_change_requested(regime_id: StringName) -> void:
	regime_change_requested.emit(regime_id)
	if _player_controller == null or not _player_controller.has_method("request_command"):
		return
	var result: Dictionary = _player_controller.request_command(&"politics.regime.set", {
		"regime_id": regime_id,
	})
	var key := String(regime_id)
	var sid := _selected_slot_id if not _selected_slot_id.is_empty() else "default"
	if bool(result.get("ok", false)):
		_pending_by_slot[sid] = key
		_pending_day_by_slot[sid] = int(_model.get("current_day", -1))
		_set_status("", false)
	else:
		_set_status(String(result.get("message", "切换未被接受。")), true)
	_apply_model()


func _set_status(text: String, is_error: bool) -> void:
	_status_text = text
	_status_error = is_error
	if _status == null:
		return
	_status.text = text
	_status.visible = not text.is_empty()
	_status.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if is_error else UITokens.DOSSIER_INK_MUTED)


func _update_layout() -> void:
	if _split == null or _slot_pane == null:
		return
	var stacked := size.x < STACK_WIDTH or ViewportProfile.is_portrait(self)
	_split.vertical = stacked
	_slot_list.vertical = not stacked
	if stacked:
		_slot_pane.custom_minimum_size = Vector2(0, 74)
		_slot_pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_slot_pane.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_slot_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_slot_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	else:
		var pane_w := SLOT_PANE_WIDE if size.x >= 1100.0 else SLOT_PANE_MEDIUM
		_slot_pane.custom_minimum_size = Vector2(pane_w, 0)
		_slot_pane.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_slot_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_slot_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_slot_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	for raw_refs in _slot_rows.values():
		var card := (raw_refs as Dictionary).get("card") as Control
		if card != null:
			card.custom_minimum_size = Vector2(180 if stacked else 0, 56)


func _focus_initial_action() -> void:
	if not is_visible_in_tree():
		return
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and is_ancestor_of(owner):
		return
	for id in _card_order:
		var button := (_cards[id] as RegimeCharterCard).action_button()
		if button.visible and not button.disabled:
			button.grab_focus()
			return
	if not _slot_order.is_empty():
		var first_card := (_slot_rows.get(String(_slot_order[0]), {}) as Dictionary).get("card") as Control
		if first_card != null:
			first_card.grab_focus()
