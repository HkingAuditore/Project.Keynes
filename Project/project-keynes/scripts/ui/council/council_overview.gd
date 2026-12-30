extends Control

## Lightweight Civ6 / Lingbao-style advisor widget:
## 1) Compact circular badge docked beside CountryActionBar (<1% screen area).
## 2) Ephemeral 1-line speech bubble for newly triggered top hints (auto-fades in 6s).
## 3) Non-modal floating popover (~308px wide) listing at most 3 actionable hints.

const Copy = preload("res://scripts/ui/council/council_text.gd")
const Routes = preload("res://scripts/ui/council/council_routes.gd")
const BUBBLE_DURATION := 6.0
const POPOVER_WIDTH := 324.0

var ui: GameUIManager
var player: PlayerController
var session

var entry: Button
var _badge_pill: PanelContainer
var _badge_count: Label
var _bubble: PanelContainer
var _bubble_dot: ColorRect
var _bubble_btn: Button
var _bubble_close: Button
var _bubble_hint: Dictionary = {}
var _bubble_timer := 0.0

var sheet: PanelContainer
var _list: VBoxContainer
var _status: Label
var _bar: Control
var _card_ids: Array = []
var _card_refs: Dictionary = {}
var _layout_key: Array = []
var _settings_service: Node = null


func mount(manager: GameUIManager, controller: PlayerController) -> void:
	ui = manager
	player = controller
	session = player.panel_access.council
	name = "CouncilOverview"

	var hud := ui.get_node("UIRoot/HUDLayer")
	_bar = hud.get_node("CountryActionBar")

	_build_entry(hud)
	_build_bubble(hud)

	hide()
	ui.get_node("UIRoot/PanelLayer").add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Non-modal: never block map pan/zoom/clicks outside the floating card.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_popover()

	resized.connect(_place_all)
	_bind_settings()
	session.published.connect(_on_published)
	_on_published(session.frame)


func _exit_tree() -> void:
	if is_instance_valid(_settings_service) and _settings_service.has_signal("settings_changed"):
		if _settings_service.settings_changed.is_connected(_on_settings_changed):
			_settings_service.settings_changed.disconnect(_on_settings_changed)
	_settings_service = null


func _bind_settings() -> void:
	_settings_service = get_node_or_null("/root/GameSettings")
	if _settings_service != null and _settings_service.has_method("values"):
		session.set_enabled(bool(_settings_service.values().get("advisor_enabled", true)))
	if _settings_service != null and _settings_service.has_signal("settings_changed"):
		if not _settings_service.settings_changed.is_connected(_on_settings_changed):
			_settings_service.settings_changed.connect(_on_settings_changed)


func _on_settings_changed(settings: Dictionary) -> void:
	session.set_enabled(bool(settings.get("advisor_enabled", true)))


func _build_entry(hud: Control) -> void:
	entry = Button.new()
	entry.name = "CouncilEntry"
	entry.focus_mode = Control.FOCUS_NONE
	entry.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	entry.tooltip_text = "顾问提示"
	entry.set_meta(&"ui_sound", &"fold")
	for state in ["normal", "hover", "pressed", "focus"]:
		entry.add_theme_stylebox_override(state, _circle_style(state))
	entry.pressed.connect(_toggle_popover)
	hud.add_child(entry)

	var icon_tex := IconCatalog.texture_for_key(&"hud.country.ideology")
	if icon_tex != null:
		var icon := TextureRect.new()
		icon.texture = icon_tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 10
		icon.offset_top = 10
		icon.offset_right = -10
		icon.offset_bottom = -10
		entry.add_child(icon)
	else:
		entry.text = "策"
		entry.add_theme_font_override("font", UITokens.dossier_font("serif"))
		entry.add_theme_font_size_override("font_size", 20)
		entry.add_theme_color_override("font_color", UITokens.DOSSIER_INK)

	_badge_pill = PanelContainer.new()
	_badge_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_box := StyleBoxFlat.new()
	pill_box.bg_color = UITokens.DOSSIER_OXBLOOD
	pill_box.set_corner_radius_all(9)
	pill_box.set_content_margin_all(2)
	pill_box.content_margin_left = 5
	pill_box.content_margin_right = 5
	_badge_pill.add_theme_stylebox_override("panel", pill_box)
	_badge_pill.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_badge_pill.position = Vector2(-14, -4)
	entry.add_child(_badge_pill)

	_badge_count = Label.new()
	_badge_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_count.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_badge_count.add_theme_font_size_override("font_size", 11)
	_badge_count.add_theme_color_override("font_color", UITokens.DOSSIER_PAPER)
	_badge_pill.add_child(_badge_count)
	_badge_pill.hide()
	entry.hide()


func _build_bubble(hud: Control) -> void:
	_bubble = PanelContainer.new()
	_bubble.name = "CouncilBubble"
	_bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	_bubble.add_theme_stylebox_override("panel", _card_style(8, 1, 10))
	hud.add_child(_bubble)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_bubble.add_child(row)

	_bubble_dot = ColorRect.new()
	_bubble_dot.custom_minimum_size = Vector2(8, 8)
	_bubble_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bubble_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_bubble_dot)

	_bubble_btn = Button.new()
	_bubble_btn.flat = true
	_bubble_btn.focus_mode = Control.FOCUS_NONE
	_bubble_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bubble_btn.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_bubble_btn.add_theme_font_size_override("font_size", 13)
	_bubble_btn.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	_bubble_btn.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	_bubble_btn.pressed.connect(_on_bubble_clicked)
	row.add_child(_bubble_btn)

	_bubble_close = Button.new()
	_bubble_close.flat = true
	_bubble_close.text = "×"
	_bubble_close.focus_mode = Control.FOCUS_NONE
	_bubble_close.custom_minimum_size = Vector2(22, 22)
	_bubble_close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bubble_close.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_bubble_close.add_theme_font_size_override("font_size", 14)
	_bubble_close.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	_bubble_close.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	_bubble_close.pressed.connect(_on_bubble_dismissed)
	row.add_child(_bubble_close)
	_bubble.hide()


func _build_popover() -> void:
	sheet = PanelContainer.new()
	sheet.name = "CouncilPopover"
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	sheet.add_theme_stylebox_override("panel", _card_style(12, 2, 10))
	add_child(sheet)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	sheet.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	root.add_child(header)

	var heading := Label.new()
	heading.text = "顾问提示"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_font_override("font", UITokens.dossier_font("serif"))
	heading.add_theme_font_size_override("font_size", 17)
	heading.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	header.add_child(heading)

	var close_btn := Button.new()
	close_btn.flat = true
	close_btn.text = "×"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(26, 26)
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	close_btn.add_theme_font_size_override("font_size", 16)
	close_btn.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	close_btn.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_override("font", UITokens.dossier_font("sans"))
	_status.add_theme_font_size_override("font_size", 12)
	_status.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	_status.hide()
	root.add_child(_status)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	root.add_child(_list)


func _circle_style(state: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.DOSSIER_PAPER if state == "normal" else UITokens.DOSSIER_PAPER.lightened(0.05)
	if state == "pressed":
		box.bg_color = UITokens.DOSSIER_PAPER.darkened(0.06)
	box.border_color = UITokens.DOSSIER_OXBLOOD if state in ["hover", "pressed"] else UITokens.DOSSIER_BRASS
	box.set_border_width_all(2)
	box.set_corner_radius_all(24)
	box.shadow_size = 5
	box.shadow_color = Color(0.12, 0.06, 0.02, 0.24)
	return box


func _card_style(padding: int, border: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.DOSSIER_PAPER
	box.border_color = UITokens.DOSSIER_BRASS
	box.set_border_width_all(border)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(padding)
	box.shadow_size = 6
	box.shadow_color = Color(0.12, 0.06, 0.02, 0.26)
	return box


func _available() -> bool:
	return (is_instance_valid(player) and session.enabled and ui._map != null and _bar.is_visible_in_tree()
		and not ui._loading_overlay.visible and not player.clan_guide.dawn
		and not ui.is_player_workspace_open() and not Routes.editing_dispatch(ui)
		and not ui.is_narrative_event_modal_open() and not ui.is_era_ceremony_playing()
		and not ui.is_family_founding_modal_open() and not player.family_founding_locked()
		and player.player_confirmation_reason().is_empty())


func _process(delta: float) -> void:
	var available := _available()
	if not available:
		if visible:
			close()
		entry.hide()
		_bubble.hide()
		return
	entry.show()
	if _bubble.visible:
		_bubble_timer -= delta
		if _bubble_timer <= 0.0 or visible:
			_bubble.hide()
			_bubble_hint = {}
	_place_if_needed()


func _right_panel_left() -> float:
	if not (is_instance_valid(ui) and is_instance_valid(ui._right_panel) and ui._right_panel.visible):
		return -1.0
	var rp = ui._right_panel
	var left: float = rp.position.x
	if rp.has_method("build_dock_left_edge"):
		left = minf(left, float(rp.call("build_dock_left_edge")))
	if rp.has_method("build_dock_reserved_width") and not (size.y > size.x or size.x < 720.0):
		var dock_w := float(rp.call("build_dock_reserved_width"))
		if dock_w > 0.0:
			left = minf(left, rp.position.x - dock_w)
	return left


func _place_if_needed() -> void:
	if not is_instance_valid(_bar) or not entry.visible:
		return
	var rp_left := _right_panel_left()
	var key := [size, _bar.position, _bar.size, rp_left >= 0.0, rp_left, visible, _bubble.visible]
	if key == _layout_key:
		return
	_layout_key = key
	_place_all()


func _place_all() -> void:
	if not is_instance_valid(_bar) or not entry.visible:
		return
	var compact := size.y > size.x or size.x < 720.0
	var badge_dim := 44.0 if compact else 48.0
	var margin := 12.0 if compact else 18.0
	entry.size = Vector2(badge_dim, badge_dim)

	var right_edge := size.x - margin
	var rp_left := _right_panel_left()
	if rp_left >= 0.0:
		right_edge = minf(right_edge, rp_left - 12.0)
	var x := maxf(8.0, right_edge - badge_dim)
	var y := size.y - badge_dim - margin
	var bar_rect := Rect2(_bar.position, _bar.size)
	if Rect2(Vector2(x, y), Vector2(badge_dim, badge_dim)).intersects(bar_rect.grow(6.0)):
		y = maxf(8.0, bar_rect.position.y - badge_dim - 10.0)
	entry.position = Vector2(x, clampf(y, 8.0, maxf(8.0, size.y - badge_dim - 8.0)))
	_badge_pill.position = Vector2(badge_dim - 14.0, -4.0)

	if _bubble.visible:
		var bmin := _bubble.get_combined_minimum_size()
		var bw := clampf(bmin.x, 150.0, minf(310.0, size.x - 16.0))
		var bh := maxf(34.0, bmin.y)
		var bx := clampf(entry.position.x + badge_dim - bw, 8.0, maxf(8.0, right_edge - bw))
		var by := maxf(8.0, entry.position.y - bh - 8.0)
		_bubble.position = Vector2(bx, by)
		_bubble.size = Vector2(bw, bh)

	if visible:
		_layout_popover()


func _layout_popover() -> void:
	if not visible or not is_instance_valid(sheet):
		return
	var compact := size.y > size.x or size.x < 720.0
	var badge_dim := 44.0 if compact else 48.0
	var margin := 12.0 if compact else 18.0
	var right_edge := size.x - margin
	var rp_left := _right_panel_left()
	if rp_left >= 0.0:
		right_edge = minf(right_edge, rp_left - 12.0)
	var pw := minf(POPOVER_WIDTH, size.x - 16.0)
	sheet.custom_minimum_size.x = pw
	var ph := minf(sheet.get_combined_minimum_size().y, size.y * 0.65)
	var px := clampf(entry.position.x + badge_dim - pw, 8.0, maxf(8.0, right_edge - pw))
	var py := maxf(8.0, entry.position.y - ph - 10.0)
	sheet.position = Vector2(px, py)
	sheet.size = Vector2(pw, ph)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
		return
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		var pos: Vector2 = event.position
		if not sheet.get_rect().has_point(pos) and not entry.get_rect().has_point(pos):
			close()


func _toggle_popover() -> void:
	if visible:
		close()
	else:
		open()


func open() -> void:
	if not _available():
		return
	_bubble.hide()
	_bubble_hint = {}
	_status.hide()
	show()
	_refresh_popover(true)
	_layout_key.clear()
	_place_all()
	call_deferred("_layout_popover")


func close() -> void:
	hide()
	_status.hide()


func _on_published(_frame: Dictionary) -> void:
	if not session.enabled:
		if visible:
			close()
		entry.hide()
		_bubble.hide()
		_bubble_hint = {}
		_badge_pill.hide()
		return
	var hints: Array = session.active_hints()
	var count := hints.size()
	_badge_pill.visible = count > 0
	_badge_count.text = str(count)
	entry.tooltip_text = "顾问提示（%d 条）" % count if count > 0 else "顾问提示 · 暂无急务"

	if not visible and _available():
		var fresh: Dictionary = session.pop_new_bubble_hint()
		if not fresh.is_empty():
			_show_bubble(fresh)
	if visible:
		_refresh_popover(false)


func _show_bubble(hint: Dictionary) -> void:
	_bubble_hint = hint
	_bubble_dot.color = Copy.accent_for(hint)
	_bubble_btn.text = Copy.bubble(player, hint)
	_bubble_timer = BUBBLE_DURATION
	_bubble.show()
	_place_all()


func _on_bubble_clicked() -> void:
	var hint := _bubble_hint
	_bubble.hide()
	_bubble_hint = {}
	if not hint.is_empty():
		_activate_hint(hint)


func _on_bubble_dismissed() -> void:
	var id := String(_bubble_hint.get("id", ""))
	_bubble.hide()
	_bubble_hint = {}
	if not id.is_empty():
		session.dismiss(id)


func _refresh_popover(force: bool) -> void:
	var hints: Array = session.active_hints()
	var ids: Array = []
	for h in hints:
		ids.append(String(h.get("id", "")))
	# When the card list structure is unchanged, update labels in place to avoid flicker.
	if not force and ids == _card_ids and not ids.is_empty():
		for h in hints:
			var id := String(h.get("id", ""))
			var refs: Dictionary = _card_refs.get(id, {})
			if refs.is_empty():
				continue
			refs.title.text = Copy.title(player, h)
			refs.desc.text = Copy.reason(player, h)
			var sp_text := Copy.speaker_label(player, h)
			refs.speaker.text = sp_text
			refs.speaker.tooltip_text = sp_text
			refs.go_btn.text = Copy.action_label(h)
			refs.hint_box[0] = h
		return

	_card_ids = ids
	_card_refs.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	if hints.is_empty():
		var quiet := Label.new()
		quiet.text = "城里安安稳稳的，眼下没什么急事要操心。"
		quiet.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quiet.add_theme_font_override("font", UITokens.dossier_font("sans"))
		quiet.add_theme_font_size_override("font_size", 14)
		quiet.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
		_list.add_child(quiet)
		call_deferred("_layout_popover")
		return

	for hint in hints:
		_list.add_child(_build_hint_card(hint))
	call_deferred("_layout_popover")


func _build_hint_card(hint: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.set_meta("hint_id", String(hint.get("id", "")))
	var box := StyleBoxFlat.new()
	box.bg_color = UITokens.DOSSIER_PAPER.darkened(0.03)
	box.border_color = UITokens.DOSSIER_BRASS.darkened(0.1)
	box.set_border_width_all(1)
	box.border_width_left = 4
	box.border_color = Copy.accent_for(hint)
	box.set_corner_radius_all(6)
	box.set_content_margin_all(8)
	card.add_theme_stylebox_override("panel", box)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	vbox.add_child(top)

	var tex := IconCatalog.texture_for_key(Copy.icon_for(hint))
	if tex != null:
		var icon := TextureRect.new()
		icon.texture = tex
		icon.custom_minimum_size = Vector2(18, 18)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(icon)

	var title_lbl := Label.new()
	title_lbl.text = Copy.title(player, hint)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	title_lbl.add_theme_font_size_override("font_size", 14)
	title_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	top.add_child(title_lbl)

	var dismiss_btn := Button.new()
	dismiss_btn.flat = true
	dismiss_btn.text = "×"
	dismiss_btn.focus_mode = Control.FOCUS_NONE
	dismiss_btn.custom_minimum_size = Vector2(22, 22)
	dismiss_btn.tooltip_text = "暂不提醒"
	dismiss_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	dismiss_btn.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	dismiss_btn.add_theme_font_size_override("font_size", 13)
	dismiss_btn.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	dismiss_btn.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	dismiss_btn.pressed.connect(session.dismiss.bind(String(hint.get("id", ""))))
	top.add_child(dismiss_btn)

	var speaker_lbl := Label.new()
	var speaker_text := Copy.speaker_label(player, hint)
	speaker_lbl.text = speaker_text
	speaker_lbl.tooltip_text = speaker_text
	speaker_lbl.clip_text = true
	speaker_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	speaker_lbl.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	speaker_lbl.add_theme_font_size_override("font_size", 12)
	speaker_lbl.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
	vbox.add_child(speaker_lbl)

	var desc := Label.new()
	desc.text = Copy.reason(player, hint)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_override("font", UITokens.dossier_font("sans"))
	desc.add_theme_font_size_override("font_size", 13)
	desc.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	vbox.add_child(desc)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(footer)

	var go_btn := Button.new()
	go_btn.text = Copy.action_label(hint)
	go_btn.focus_mode = Control.FOCUS_NONE
	go_btn.custom_minimum_size = Vector2(68, 28)
	go_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	go_btn.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	go_btn.add_theme_font_size_override("font_size", 12)
	go_btn.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	go_btn.add_theme_color_override("font_hover_color", UITokens.DOSSIER_PAPER)
	for state in ["normal", "hover", "pressed", "focus"]:
		go_btn.add_theme_stylebox_override(state, UITokens.chronicle_button_style(state))
	var hint_box := [hint]
	go_btn.set_meta("route", String(hint.get("action", "")))
	go_btn.set_meta("subject", int(hint.get("subject", -1)))
	go_btn.pressed.connect(func() -> void: _activate_hint(hint_box[0]))
	footer.add_child(go_btn)

	_card_refs[String(hint.get("id", ""))] = {"title": title_lbl, "desc": desc, "speaker": speaker_lbl, "go_btn": go_btn, "hint_box": hint_box}
	return card


func _activate_hint(hint: Dictionary) -> void:
	var action := String(hint.get("action", ""))
	var cell := int(hint.get("cell", -1))
	var subject := int(hint.get("subject", -1))
	if action == "site":
		var disc: Dictionary = session.frame.get("resource_discovery", {})
		var valid_frontier: bool = session.frame.get("frontier", []).any(func(site): return int(site.get("cell", -1)) == cell)
		var valid_resource: bool = not disc.is_empty() and not bool(disc.get("owned", false)) and int(disc.get("cell", -1)) == cell
		if not valid_frontier and not valid_resource:
			_status.text = "该地点的条件已变化，请查看最新建议。"
			_status.show()
			return
	var err := Routes.locate(ui, player, action, cell, subject)
	if not err.is_empty():
		_status.text = err
		_status.show()
	else:
		close()
