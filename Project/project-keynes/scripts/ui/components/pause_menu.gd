class_name PauseMenu
extends Control

const MenuButtonScene := preload("res://scenes/ui/pause_menu_button.tscn")
const SettingsFormScene := preload("res://scenes/ui/game_settings_form.tscn")
const AiSettingsFormScene := preload("res://scenes/ui/pause_ai_settings_form.tscn")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const UIAudioFeedback = preload("res://scripts/ui/ui_audio_feedback.gd")
const SaveShare = preload("res://scripts/game/save_share_service.gd")

signal continue_requested()
signal return_menu_requested()
signal exit_requested()
signal visibility_requested(open: bool)

var _panel: VBoxContainer
var _rows: VBoxContainer
var _title_label: Label
var _status: Label
var _frame: PanelContainer
var _center: CenterContainer
var _rows_scroll: ScrollContainer
var _footer: HBoxContainer
var _desired_width := 390.0
var _current_page := "main"
var _pending_destructive_action: String = ""
var _panel_generation := 0
var _active_settings_form: Control = null
var event_pause_reader: Callable


func _ready() -> void:
	_panel = get_node_or_null("Center/Frame/Panel") as VBoxContainer
	_title_label = get_node_or_null("Center/Frame/Panel/Title") as Label
	_rows = get_node_or_null("Center/Frame/Panel/Rows") as VBoxContainer
	_status = get_node_or_null("Center/Frame/Panel/Status") as Label
	_frame = get_node_or_null("Center/Frame") as PanelContainer
	_center = get_node_or_null("Center") as CenterContainer
	if _panel == null or _title_label == null or _rows == null or _status == null:
		push_error("PauseMenu 必须通过 pause_menu.tscn 实例化。")
	_setup_active_rows.call_deferred()


func _setup_active_rows() -> void:
	if is_inside_tree():
		_ensure_rows_scroll()


## 存档列表、设置与主菜单共用滚动区，页眉、状态和吸底操作栏始终留在视口内。
func _ensure_rows_scroll() -> void:
	if _rows_scroll != null or _frame == null or _center == null or _panel == null:
		return
	_rows_scroll = UIControlParts.scroll_container()
	_rows_scroll.name = "RowsScroll"
	_rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows_scroll.follow_focus = true
	_rows_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows.get_parent().remove_child(_rows)
	_rows_scroll.add_child(_rows)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.add_child(_rows_scroll)
	_panel.move_child(_rows_scroll, 2)
	_footer = UIControlParts.h_box_container()
	_footer.name = "StickyFooter"
	_footer.visible = false
	_footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_theme_constant_override("separation", 8)
	_panel.add_child(_footer)
	TouchUI.widen_scrollbars(_rows_scroll)
	resized.connect(_fit_scrolled_panel)
	_fit_scrolled_panel()


func _fit_scrolled_panel() -> void:
	if _frame == null:
		return
	var host_w := size.x if size.x > 1.0 else get_viewport_rect().size.x
	var host_h := size.y if size.y > 1.0 else get_viewport_rect().size.y
	var safe_x := 0.0
	var safe_y := 0.0
	var settings_service := get_node_or_null("/root/GameSettings")
	if settings_service != null and settings_service.has_method("ui_scaling"):
		var scaling = settings_service.call("ui_scaling")
		if scaling != null and scaling.has_method("safe_insets"):
			var insets: Dictionary = scaling.call("safe_insets")
			safe_x = float(insets.get("left", 0.0)) + float(insets.get("right", 0.0))
			safe_y = float(insets.get("top", 0.0)) + float(insets.get("bottom", 0.0))
	var avail_w := maxf(280.0, host_w - safe_x - 24.0)
	var avail_h := maxf(220.0, host_h - safe_y - 24.0)
	if _current_page == "settings" and is_instance_valid(_active_settings_form):
		# 宽屏横屏走双列卡片，与主菜单设置一致；竖屏、窄窗或移动端高缩放档自动切单列。
		var stacked := avail_w < 840.0 or host_h > host_w
		if _active_settings_form.has_method("set_stacked"):
			_active_settings_form.call("set_stacked", stacked)
		if host_w > 0.0:
			var target_w := 560.0 if stacked else 1080.0
			_frame.custom_minimum_size.x = minf(target_w, avail_w)
		if host_h > 0.0:
			_frame.custom_minimum_size.y = minf(780.0, avail_h)
		return
	if host_w > 0.0:
		_frame.custom_minimum_size.x = minf(_desired_width, avail_w)
	if host_h > 0.0:
		var max_h := 760.0 if host_h > host_w else 540.0
		_frame.custom_minimum_size.y = minf(max_h, avail_h)


func go_back() -> bool:
	if not visible:
		return false
	match _current_page:
		"ai":
			_show_settings()
			return true
		"confirm_overwrite", "export":
			_show_save()
			return true
		"import":
			_show_load()
			return true
		"confirm_import":
			_show_import()
			return true
		"save", "load", "settings":
			_show_main()
			return true
		_:
			close()
			return true


func open() -> void:
	visible = true
	_show_main()
	_fit_scrolled_panel()
	if _frame != null and is_inside_tree():
		# _frame 由 CenterContainer 托管位置，只做透明度渐入避免覆盖居中排布。
		UIAnimation.crossfade(_frame, UITokens.ANIM_FAST)
		UIAudioFeedback.play_for(self, &"open")
	call_deferred("_grab_first_focus")
	visibility_requested.emit(true)


func close() -> void:
	_panel_generation += 1
	if visible and is_inside_tree():
		UIAudioFeedback.play_for(self, &"close")
	visible = false
	_pending_destructive_action = ""
	visibility_requested.emit(false)
	continue_requested.emit()


func toggle() -> void:
	if visible: close()
	else: open()


func show_save_failure(action: String, result: Dictionary) -> void:
	_pending_destructive_action = action
	_clear_panel()
	_title("自动存档失败")
	_status.text = _save_failure_message("autosave", result)
	_status.visible = true
	_add_button("重试", "regenerate", func() -> void: _retry_pending_action())
	_add_button("放弃保存", "warning", func() -> void: _finish_pending_action())
	_add_button("取消", "close", _show_main)


func _show_main() -> void:
	_pending_destructive_action = ""
	_current_page = "main"
	_clear_panel()
	_title("游戏已暂停")
	_add_button("继续", "play", close)
	_add_button("保存游戏", "confirm", _show_save)
	_add_button("加载游戏", "history", _show_load)
	_add_button("设置", "settings", _show_settings)
	_add_button("返回主菜单", "back", func() -> void: return_menu_requested.emit())
	_add_button("退出", "close", func() -> void: exit_requested.emit())
	_status.visible = false


func _show_save() -> void:
	_ensure_rows_scroll()
	_current_page = "save"
	_clear_panel()
	_title("保存游戏")
	_set_desired_width(540.0)
	var save_service := get_node_or_null("/root/GameSave")
	var slots_by_id := {}
	if save_service != null and save_service.has_method("list_slots"):
		for slot in save_service.list_slots():
			slots_by_id[String(slot.get("slot_id", ""))] = slot
	for slot_id in ["manual_1", "manual_2", "manual_3"]:
		var slot: Dictionary = slots_by_id.get(slot_id, {"slot_id": slot_id, "exists": false})
		var occupied := bool(slot.get("exists", false))
		var button := _add_button(format_slot_label(slot), "confirm",
			func() -> void:
				if occupied:
					_show_overwrite_confirm(slot_id, slot)
				else:
					_save_slot(slot_id))
		button.tooltip_text = _save_slot_tooltip(slot)
	_add_footer_button("返回", "back", _show_main)
	_add_footer_button("导出存档", "save", _show_export)
	_status.visible = false


func _show_overwrite_confirm(slot_id: String, slot: Dictionary) -> void:
	_ensure_rows_scroll()
	_current_page = "confirm_overwrite"
	_clear_panel()
	_title("确认覆盖存档")
	_set_desired_width(480.0)
	_status.text = "即将覆盖：%s\n%s" % [format_slot_label(slot), _save_slot_tooltip(slot)]
	_status.visible = true
	_add_footer_button("取消", "back", _show_save)
	_add_footer_button("确认覆盖", "confirm", func() -> void: _save_slot(slot_id))


func _show_load() -> void:
	_ensure_rows_scroll()
	_current_page = "load"
	_clear_panel()
	_title("加载游戏")
	_set_desired_width(540.0)
	var save_service := get_node_or_null("/root/GameSave")
	var flow_service := get_node_or_null("/root/GameFlow")
	var generation := _panel_generation
	var slots: Array = save_service.list_slots() if save_service != null else []
	var buttons := {}
	for slot in slots:
		var slot_id := String(slot.slot_id)
		var button := _add_button(format_slot_label(slot), "history", func() -> void:
			if flow_service != null:
				flow_service.begin_load_game(slot_id))
		buttons[slot_id] = button
		button.disabled = true
		button.tooltip_text = "正在检查存档…" if bool(slot.loadable) else String(slot.reason)
	_add_footer_button("返回", "back", _show_main)
	_add_footer_button("导入存档", "add", _show_import)
	if save_service == null:
		return
	var verified: Array = await save_service.list_slots_verified()
	if generation != _panel_generation:
		return
	for slot in verified:
		var button: Button = buttons.get(String(slot.slot_id))
		if not is_instance_valid(button):
			continue
		var label_node := button.get_node_or_null("Row/Label") as Label
		if label_node != null:
			label_node.text = format_slot_label(slot)
		button.disabled = not bool(slot.loadable)
		button.tooltip_text = _load_slot_tooltip(slot)


func _show_settings() -> void:
	_ensure_rows_scroll()
	_current_page = "settings"
	_clear_panel()
	_title("设置")
	var settings_service := get_node_or_null("/root/GameSettings")
	var current: Dictionary = settings_service.values() if settings_service != null else {
		"render_quality": "auto", "ui_scale_percent": 100,
		"master_volume": 0.8, "music_volume": 1.0, "sfx_volume": 1.0, "ambience_volume": 0.7}
	var layout_active := false
	if settings_service != null and settings_service.has_method("ui_scaling"):
		var scaling = settings_service.call("ui_scaling")
		layout_active = scaling != null and bool(scaling.call("is_touch_profile"))
	var form := SettingsFormScene.instantiate() as BoxContainer
	_active_settings_form = form
	_rows.add_child(form)
	var initial_event_mask := int(event_pause_reader.call()) if event_pause_reader.is_valid() else -1
	form.configure(current, layout_active, initial_event_mask)
	form.ai_settings_requested.connect(_show_ai_settings)
	if visible:
		form.call_deferred("focus_default")
	_fit_scrolled_panel()
	_add_footer_button("返回", "back", _show_main)
	_add_footer_button("应用", "confirm", func() -> void:
		if settings_service != null:
			var payload: Dictionary = form.build_payload()
			var result: Dictionary = settings_service.update(payload)
			if not bool(result.get("ok", false)):
				_status.text = String(result.get("message", "无法保存设置。"))
				_status.show()
				return
		_show_main())


## AI 生成设置：文本与插画两段，密钥与接口都存本机，不依赖任何事件入口。
func _show_ai_settings() -> void:
	_ensure_rows_scroll()
	_current_page = "ai"
	_clear_panel()
	_title("AI 生成")
	_set_desired_width(560.0)
	var settings_service := get_node_or_null("/root/GameSettings")
	var form := AiSettingsFormScene.instantiate() as ScrollContainer
	form.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	form.custom_minimum_size = Vector2.ZERO
	form.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_rows.add_child(form)
	form.load_from_settings(settings_service)
	_add_footer_button("返回", "back", _show_settings)
	_add_footer_button("保存", "confirm", func() -> void:
		form.save_to_settings(settings_service))


static func format_slot_label(slot: Dictionary) -> String:
	var slot_id := String(slot.get("slot_id", ""))
	var base_label := "自动存档" if slot_id == "autosave" else "手动存档 %s" % slot_id.trim_prefix("manual_")
	if not bool(slot.get("exists", false)):
		return "%s · 空槽位" % base_label
	if slot.get("incompatible", false):
		return "%s · 存档不兼容" % base_label
	var level := int(slot.get("difficulty", -1))
	if level >= 0 and level < WorldDifficulty.COUNT:
		base_label += " · " + WorldDifficulty.label_of(level)
	var cname := String(slot.get("country_name", "")).strip_edges()
	var day_num := int(slot.get("day", 0))
	var saved_at := String(slot.get("saved_at", "")).strip_edges()
	if cname.is_empty() and day_num == 0 and saved_at.is_empty() and not bool(slot.get("loadable", false)):
		return "%s · 存档不可用" % base_label
	if cname.is_empty():
		cname = "未知国家"
	return "%s · %s · %s" % [base_label, cname, WorldClock.date_text_for_day(day_num)]


static func _save_slot_tooltip(slot: Dictionary) -> String:
	if not bool(slot.get("exists", false)):
		return "空槽位，点击保存到此位置。"
	if slot.get("incompatible", false):
		return "此档无法载入。确认覆盖后，原存档将被替换。"
	var saved_at := String(slot.get("saved_at", "")).strip_edges().replace("T", " ")
	if not saved_at.is_empty():
		return "保存时间：%s\n点击将覆盖此槽位。" % saved_at
	return "点击将覆盖此槽位。"


static func _load_slot_tooltip(slot: Dictionary) -> String:
	if not bool(slot.get("loadable", false)):
		return String(slot.get("reason", "存档不可用"))
	var lines: PackedStringArray = []
	var level := int(slot.get("difficulty", -1))
	if level >= 0 and level < WorldDifficulty.COUNT:
		lines.append(WorldDifficulty.hint_of(level))
	var saved_at := String(slot.get("saved_at", "")).strip_edges().replace("T", " ")
	if not saved_at.is_empty():
		lines.append("保存时间：%s" % saved_at)
	if not bool(slot.get("integrity_checked", false)):
		lines.append("载入时将检查存档完整性。")
	return "\n".join(lines)


func _save_slot(slot_id: String) -> void:
	var generation := _panel_generation
	var save_service := get_node_or_null("/root/GameSave")
	_status.text = "正在保存…"
	_status.visible = true
	var result: Dictionary = await save_service.request_manual_save(slot_id) \
		if save_service != null else {"ok": false, "message": "存档服务不可用。"}
	var message := "存档完成。" if result.ok else _save_failure_message(slot_id, result)
	if generation != _panel_generation or not visible:
		return
	if bool(result.ok):
		_show_save()
	_status.text = message
	_status.visible = true


func _show_export() -> void:
	_ensure_rows_scroll()
	_current_page = "export"
	_clear_panel()
	_title("导出存档分享")
	_set_desired_width(540.0)
	var save_service := get_node_or_null("/root/GameSave")
	var slots: Array = save_service.list_slots() if save_service != null else []
	for slot in slots:
		var slot_id := String(slot.get("slot_id", ""))
		var exportable := bool(slot.get("exists", false)) and bool(slot.get("loadable", false))
		var button := _add_button(format_slot_label(slot), "save",
			func() -> void: _export_slot(slot_id))
		button.disabled = not exportable
		button.tooltip_text = "点击导出为 .pksv 文件分享给他人" if exportable \
			else String(slot.get("reason", "空槽位或存档不可用"))
	_add_footer_button("返回", "back", _show_save)
	_status.visible = false


func _show_import() -> void:
	_ensure_rows_scroll()
	_current_page = "import"
	_clear_panel()
	_title("导入存档到手动槽位")
	_set_desired_width(540.0)
	var save_service := get_node_or_null("/root/GameSave")
	var slots_by_id := {}
	if save_service != null and save_service.has_method("list_slots"):
		for slot in save_service.list_slots():
			slots_by_id[String(slot.get("slot_id", ""))] = slot
	for slot_id in SaveShare.MANUAL_SLOT_IDS:
		var slot: Dictionary = slots_by_id.get(slot_id, {"slot_id": slot_id, "exists": false})
		var occupied := bool(slot.get("exists", false))
		var button := _add_button(format_slot_label(slot), "add",
			func() -> void:
				if occupied:
					_show_import_overwrite_confirm(slot_id, slot)
				else:
					_import_slot(slot_id))
		button.tooltip_text = "点击选择 .pksv 文件并覆盖此槽位。" if occupied \
			else "空槽位，点击选择 .pksv 文件导入。"
	_add_footer_button("返回", "back", _show_load)
	_status.visible = false


func _show_import_overwrite_confirm(slot_id: String, slot: Dictionary) -> void:
	_ensure_rows_scroll()
	_current_page = "confirm_import"
	_clear_panel()
	_title("确认导入覆盖")
	_set_desired_width(480.0)
	_status.text = "导入的新存档将覆盖：%s\n%s" % [format_slot_label(slot), _save_slot_tooltip(slot)]
	_status.visible = true
	_add_footer_button("取消", "back", _show_import)
	_add_footer_button("选择文件并覆盖", "add", func() -> void: _import_slot(slot_id))


func _export_slot(slot_id: String) -> void:
	var generation := _panel_generation
	var save_service := get_node_or_null("/root/GameSave")
	_status.text = "正在导出存档…"
	_status.visible = true
	var result: Dictionary = await SaveShare.export_slot_interactive(self, save_service, slot_id)
	if generation != _panel_generation or not visible:
		return
	if bool(result.get("cancelled", false)):
		_status.visible = false
		return
	_status.text = String(result.get("message",
		"存档已导出。" if bool(result.get("ok", false)) else "存档导出失败。"))
	_status.visible = true


func _import_slot(slot_id: String) -> void:
	var generation := _panel_generation
	var save_service := get_node_or_null("/root/GameSave")
	_status.text = "正在选择要导入的存档文件…"
	_status.visible = true
	var result: Dictionary = await SaveShare.import_slot_interactive(self, save_service, slot_id)
	if generation != _panel_generation or not visible:
		return
	if bool(result.get("cancelled", false)):
		_status.visible = false
		return
	var message := String(result.get("message",
		"存档导入成功。" if bool(result.get("ok", false)) else "存档导入失败。"))
	if bool(result.get("ok", false)):
		_show_load()
	_status.text = message
	_status.visible = true


static func _save_failure_message(slot_id: String, result: Dictionary) -> String:
	var message := String(result.get("message", "")).strip_edges()
	var code := String(result.get("code", "unknown"))
	push_warning("[save] slot=%s code=%s message=%s" % [slot_id, code, message])
	return message if not message.is_empty() else "存档未完成（%s）。" % code


func _retry_pending_action() -> void:
	if _pending_destructive_action == "menu": return_menu_requested.emit()
	elif _pending_destructive_action == "exit": exit_requested.emit()


func _finish_pending_action() -> void:
	var flow_service := get_node_or_null("/root/GameFlow")
	if flow_service == null:
		return
	if _pending_destructive_action == "menu": flow_service.return_to_main_menu()
	elif _pending_destructive_action == "exit": flow_service.quit_game()


func _set_desired_width(width: float) -> void:
	_desired_width = width
	_fit_scrolled_panel()


func _clear_panel() -> void:
	_panel_generation += 1
	_active_settings_form = null
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if _footer != null:
		for child in _footer.get_children():
			_footer.remove_child(child)
			child.queue_free()
		_footer.visible = false
	if _rows_scroll != null:
		_rows_scroll.scroll_vertical = 0
	_status.visible = false
	# 回到主页面时恢复原宽度并按视口安全夹紧。
	_set_desired_width(390.0)


func _title(text_value: String) -> void:
	_title_label.text = text_value


func _add_button(text_value: String, icon: String, callback: Callable) -> Button:
	var button := _make_menu_button(text_value, icon, callback)
	_rows.add_child(button)
	return button


func _add_footer_button(text_value: String, icon: String, callback: Callable) -> Button:
	if _footer == null:
		return _add_button(text_value, icon, callback)
	var button := _make_menu_button(text_value, icon, callback)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer.add_child(button)
	_footer.visible = true
	return button


func _make_menu_button(text_value: String, icon: String, callback: Callable) -> Button:
	var button := MenuButtonScene.instantiate() as Button
	preload("res://scripts/ui/ui_audio_feedback.gd").tag_icon(button, StringName(icon))
	var icon_label := button.get_node("Row/Icon") as Label
	IconButton.apply_to_label(icon_label, StringName(icon), 15)
	var text_label := button.get_node("Row/Label") as Label
	text_label.text = text_value
	button.pressed.connect(callback)
	return button


func _grab_first_focus() -> void:
	if not visible or _rows == null:
		return
	for child in _rows.get_children():
		if child is Button and not (child as Button).disabled:
			(child as Button).grab_focus()
			return
