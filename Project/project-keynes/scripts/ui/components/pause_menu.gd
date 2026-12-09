class_name PauseMenu
extends Control

const MenuButtonScene := preload("res://scenes/ui/pause_menu_button.tscn")
const SettingsFormScene := preload("res://scenes/ui/pause_settings_form.tscn")
const AiSettingsFormScene := preload("res://scenes/ui/pause_ai_settings_form.tscn")
const EventPauseOptions := preload("res://scripts/ui/components/event_pause_options.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const UIAudioFeedback = preload("res://scripts/ui/ui_audio_feedback.gd")
const NarrativeAiClientScript = preload("res://scripts/narrative/ai/narrative_ai_client.gd")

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
	_ensure_rows_scroll.call_deferred()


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
	if host_w > 0.0:
		_frame.custom_minimum_size.x = minf(_desired_width, maxf(280.0, host_w - 24.0))
	if host_h > 0.0:
		_frame.custom_minimum_size.y = minf(540.0, maxf(220.0, host_h - 24.0))


func go_back() -> bool:
	if not visible:
		return false
	match _current_page:
		"ai":
			_show_settings()
			return true
		"confirm_overwrite":
			_show_save()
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
	_status.text = "自动存档未完成，可重试或放弃保存。"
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
	_add_button("内容包", "action.add", _show_mods)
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
	_set_desired_width(540.0)
	var settings_service := get_node_or_null("/root/GameSettings")
	var current: Dictionary = settings_service.values() if settings_service != null else {
		"render_quality": "auto", "ui_scale_percent": 100,
		"master_volume": 0.8, "music_volume": 1.0, "sfx_volume": 1.0}
	var form := SettingsFormScene.instantiate() as VBoxContainer
	_ensure_rows_scroll()
	_rows.add_child(form)
	var event_options := EventPauseOptions.new()
	form.add_child(event_options)
	var initial_event_mask := int(event_pause_reader.call()) if event_pause_reader.is_valid() \
		else int(current.get("event_pause_mask", 255))
	event_options.configure(initial_event_mask)
	var graphics := form.get_node("GraphicsQualityOptions")
	graphics.configure(current)
	if visible:
		graphics.call_deferred("focus_preset")
	var scale := form.get_node("Scale") as OptionButton
	scale.clear()
	var layout := form.get_node_or_null("Layout") as OptionButton
	# 与主菜单同一口径：触摸档给「布局档位 + 再缩放」，桌面档只给百分比。
	var layout_active := false
	if settings_service != null and settings_service.has_method("ui_scaling"):
		var scaling = settings_service.call("ui_scaling")
		layout_active = scaling != null and bool(scaling.call("is_touch_profile"))
	if layout != null:
		layout.visible = layout_active
		layout.clear()
	if layout_active:
		for value in [50, 75, 100, 125, 150, 200]:
			scale.add_item("界面缩放 %d%%" % value)
			scale.set_item_metadata(scale.item_count - 1, value)
			if value == int(current.get("ui_layout_scale", 100)):
				scale.select(scale.item_count - 1)
		if layout != null:
			for entry in [{"label": "界面布局 · 完整", "id": "fit"},
					{"label": "界面布局 · 铺满（推荐）", "id": "fill"},
					{"label": "界面布局 · 紧凑", "id": "dense"}]:
				layout.add_item(String(entry.label))
				layout.set_item_metadata(layout.item_count - 1, entry.id)
				if String(entry.id) == String(current.get("ui_layout_mode", "fill")):
					layout.select(layout.item_count - 1)
	else:
		for value in [80, 100, 125, 150]:
			scale.add_item("界面缩放 %d%%" % value)
			scale.set_item_metadata(scale.item_count - 1, value)
			if value == int(current.ui_scale_percent): scale.select(scale.item_count - 1)
	var volume := form.get_node("Volume") as HSlider
	var volume_value := form.get_node_or_null("VolumeHeader/VolumeValueLabel") as Label
	var master_vol := float(current.get("master_volume", 0.8))
	volume.value = master_vol
	if volume_value != null:
		volume_value.text = "%d%%" % int(round(master_vol * 100.0))
		volume.value_changed.connect(func(val: float) -> void:
			volume_value.text = "%d%%" % int(round(val * 100.0)))
	var music_volume := form.get_node("MusicVolume") as HSlider
	var music_value := form.get_node_or_null("MusicVolumeHeader/MusicVolumeValueLabel") as Label
	var music_vol := float(current.get("music_volume", 1.0))
	music_volume.value = music_vol
	if music_value != null:
		music_value.text = "%d%%" % int(round(music_vol * 100.0))
		music_volume.value_changed.connect(func(val: float) -> void:
			music_value.text = "%d%%" % int(round(val * 100.0)))
	var sfx_volume := form.get_node("SfxVolume") as HSlider
	var sfx_value := form.get_node_or_null("SfxVolumeHeader/SfxVolumeValueLabel") as Label
	var sfx_vol := float(current.get("sfx_volume", 1.0))
	sfx_volume.value = sfx_vol
	if sfx_value != null:
		sfx_value.text = "%d%%" % int(round(sfx_vol * 100.0))
		sfx_volume.value_changed.connect(func(val: float) -> void:
			sfx_value.text = "%d%%" % int(round(val * 100.0)))
	var reduce_motion := form.get_node("ReduceMotion") as CheckBox
	reduce_motion.button_pressed = bool(current.get("reduce_motion",false))
	# AI 生成配置从这里进入：它是玩法设置，必须能在没有任何事件时打开。
	_add_button("AI 生成设置", "settings", _show_ai_settings)
	_add_footer_button("返回", "back", _show_main)
	_add_footer_button("应用", "confirm", func() -> void:
		if settings_service != null:
			var picked = scale.get_selected_metadata()
			var payload: Dictionary = graphics.settings_payload()
			if event_options.value() != initial_event_mask:
				payload["event_pause_mask"] = event_options.value()
			payload.merge({"master_volume": volume.value,
				"music_volume": music_volume.value, "sfx_volume": sfx_volume.value,
				"reduce_motion": reduce_motion.button_pressed})
			# 触摸档：Scale 装缩放百分比，Layout 装布局档位。桌面档：只有百分比。
			if layout_active:
				payload["ui_layout_scale"] = picked
				if layout != null:
					payload["ui_layout_mode"] = layout.get_selected_metadata()
			else:
				payload["ui_scale_percent"] = picked
			var result: Dictionary = settings_service.update(payload)
			if not bool(result.get("ok", false)):
				_status.text = String(result.get("message", "无法保存设置。"))
				_status.show()
				return
		_show_main())


## 内容包：列出扫描到的包、允许关掉/启用，并把装载问题摊开给玩家看。
## 开关只是写进 user://mods.cfg，重启后由 ModHost 读取——pck 挂上就卸不掉，只能重启。
func _show_mods() -> void:
	_ensure_rows_scroll()
	_current_page = "mods"
	_clear_panel()
	_title("内容包")
	_set_desired_width(560.0)
	var host := get_node_or_null("/root/ModHost")
	var report: Dictionary = {}
	if host != null and host.has_method("report"):
		report = host.report()
	var order: Array = report.get("order", [])
	if order.is_empty():
		_status.text = "没有发现内容包。\n把包目录（manifest.json + pack.pck）放进 mods 后重启游戏。"
		_status.visible = true
		_add_footer_button("返回", "back", _show_main)
		return

	var names: Dictionary = report.get("names", {})
	var mounted: Array = report.get("mounted", [])
	var settings: Dictionary = host.settings() if host != null else {"disabled": []}
	var disabled: Array = settings.get("disabled", [])
	for i in order.size():
		var pid := str(order[i])
		var name := str(names.get(pid, ""))
		var state := "已挂载"
		if disabled.has(pid):
			state = "已关闭"
		elif not mounted.has(pid):
			state = "未挂载"
		var label := "%s · %s%s" % [state, pid,
			("（%s）" % name) if not name.is_empty() else ""]
		_add_mod_row(pid, label, disabled.has(pid), i, order.size())

	var issues: Array = report.get("issues", [])
	var log_hint := str(host.log_path()) if host != null and host.has_method("log_path") else "mods.log"
	_status.text = "开关与排序都重启后生效。本次装载问题 %d 条，明细见：\n%s" % [
		issues.size(), log_hint]
	_status.visible = true
	_add_footer_button("返回", "back", _show_main)


func _toggle_mod(pid: String) -> void:
	var host := get_node_or_null("/root/ModHost")
	if host == null or not host.has_method("set_disabled"):
		return
	var disabled: Array = host.settings().get("disabled", [])
	host.set_disabled(pid, not disabled.has(pid))
	_show_mods()


## 一行 = 包状态按钮 + 上移 + 下移。排序只影响**彼此没有依赖关系**的包：
## `requires` 是硬约束，玩家怎么挪都不能让包排到自己的依赖前面（装载器会让依赖优先）。
func _add_mod_row(pid: String, label: String, is_off: bool, index: int, total: int) -> void:
	var row := UIControlParts.h_box_container()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	_rows.add_child(row)

	var main := _make_menu_button(label, "action.add", _toggle_mod.bind(pid))
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.tooltip_text = "点击%s这个包（重启后生效）" % ("启用" if is_off else "关闭")
	row.add_child(main)

	# 图标只画箭头，靠 tooltip 说明；首尾各禁掉一个方向，避免点了没反应。
	var up := _make_menu_button("", "up", _move_mod.bind(pid, -1))
	var down := _make_menu_button("", "down", _move_mod.bind(pid, 1))
	for button: Button in [up, down]:
		button.size_flags_horizontal = Control.SIZE_SHRINK_END
		button.custom_minimum_size.x = 44.0
	up.tooltip_text = "上移一位（重启后生效）"
	down.tooltip_text = "下移一位（重启后生效）"
	up.disabled = index <= 0
	down.disabled = index >= total - 1
	row.add_child(up)
	row.add_child(down)


func _move_mod(pid: String, delta: int) -> void:
	var host := get_node_or_null("/root/ModHost")
	if host == null or not host.has_method("move_in_order"):
		return
	host.move_in_order(pid, delta)
	_show_mods()


## AI 生成设置：文本与插画两段，密钥与接口都存本机，不依赖任何事件入口。
func _show_ai_settings() -> void:
	_ensure_rows_scroll()
	_current_page = "ai"
	_clear_panel()
	_title("AI 生成")
	_set_desired_width(540.0)
	var settings_service := get_node_or_null("/root/GameSettings")
	var current: Dictionary = settings_service.values() \
		if settings_service != null and settings_service.has_method("values") else {}
	var keys := NarrativeAiClientScript.load_api_keys()

	var form := AiSettingsFormScene.instantiate() as ScrollContainer
	form.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	form.custom_minimum_size = Vector2.ZERO
	form.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_rows.add_child(form)
	var enabled := form.get_node("Column/Enabled") as CheckButton
	enabled.button_pressed = bool(current.get("ai_narrative_enabled", false))
	var llm_url := _ai_field(form, "LlmUrl", String(current.get("ai_llm_base_url", "")))
	var llm_model := _ai_field(form, "LlmModel", String(current.get("ai_llm_model", "")))
	var llm_key := _ai_field(form, "LlmKey", String(keys.get("llm_api_key", "")))
	var image_enabled := form.get_node("Column/ImageEnabled") as CheckButton
	image_enabled.button_pressed = bool(current.get("ai_image_enabled", false))
	var img_url := _ai_field(form, "ImageUrl", String(current.get("ai_image_base_url", "")))
	var img_model := _ai_field(form, "ImageModel", String(current.get("ai_image_model", "")))
	var img_key := _ai_field(form, "ImageKey", String(keys.get("image_api_key", "")))
	var status := form.get_node("Column/Status") as Label

	_add_footer_button("返回", "back", _show_settings)
	_add_footer_button("保存", "confirm", func() -> void:
		var payload := {
			"ai_narrative_enabled": enabled.button_pressed,
			"ai_llm_base_url": llm_url.text.strip_edges(),
			"ai_llm_model": llm_model.text.strip_edges(),
			"ai_image_enabled": image_enabled.button_pressed,
			"ai_image_base_url": img_url.text.strip_edges(),
			"ai_image_model": img_model.text.strip_edges(),
		}
		var settings_result: Dictionary = {"ok": true}
		if settings_service != null and settings_service.has_method("update"):
			settings_result = settings_service.update(payload, true)
		var keys_result: Dictionary = NarrativeAiClientScript.save_api_keys(
			llm_key.text.strip_edges(), img_key.text.strip_edges())
		var saved_ok := bool(settings_result.get("ok", true)) and bool(keys_result.get("ok", false))
		status.text = "已保存。" if saved_ok else "保存失败，请检查设置文件权限。"
		status.visible = true
	)


## 字段行在 pause_ai_settings_form.tscn 里，一行一个「标签 + 输入框」。
func _ai_field(form: Control, row: String, value: String) -> LineEdit:
	var edit := form.get_node("Column/%s/Edit" % row) as LineEdit
	edit.text = value
	return edit


static func format_slot_label(slot: Dictionary) -> String:
	var slot_id := String(slot.get("slot_id", ""))
	var base_label := "自动存档" if slot_id == "autosave" else "手动存档 %s" % slot_id.trim_prefix("manual_")
	if not bool(slot.get("exists", false)):
		return "%s · 空槽位" % base_label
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
	var saved_at := String(slot.get("saved_at", "")).strip_edges().replace("T", " ")
	if not saved_at.is_empty():
		return "保存时间：%s\n点击将覆盖此槽位。" % saved_at
	return "点击将覆盖此槽位。"


static func _load_slot_tooltip(slot: Dictionary) -> String:
	if not bool(slot.get("loadable", false)):
		return String(slot.get("reason", "存档不可用"))
	var lines: PackedStringArray = []
	var saved_at := String(slot.get("saved_at", "")).strip_edges().replace("T", " ")
	if not saved_at.is_empty():
		lines.append("保存时间：%s" % saved_at)
	if not bool(slot.get("integrity_checked", false)):
		lines.append("载入时将检查存档完整性。")
	return "\n".join(lines)


func _save_slot(slot_id: String) -> void:
	var generation := _panel_generation
	var save_service := get_node_or_null("/root/GameSave")
	var result: Dictionary = await save_service.request_manual_save(slot_id) \
		if save_service != null else {"ok": false, "message": "存档服务不可用。"}
	if generation != _panel_generation or not visible:
		return
	if bool(result.ok):
		_show_save()
	_status.text = "存档完成。" if bool(result.ok) else "存档未完成，请重试。"
	_status.visible = true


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
	var target := _first_focusable(_rows)
	if target != null:
		target.grab_focus()


## 行里可能嵌了容器（内容包页是一行三个按钮），要往下找，不能只看直接子节点。
func _first_focusable(node: Node) -> Button:
	for child in node.get_children():
		if child is Button and not (child as Button).disabled:
			return child as Button
		if child is Container:
			var nested := _first_focusable(child)
			if nested != null:
				return nested
	return null
