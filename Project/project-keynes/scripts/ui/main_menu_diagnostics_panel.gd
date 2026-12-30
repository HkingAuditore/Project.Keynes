extends RefCounted

const SessionDiagnosticsScript = preload("res://scripts/diagnostics/session_diagnostics.gd")
const LogExportServiceScript = preload("res://scripts/diagnostics/log_export_service.gd")

var _host: Control = null
var _copy_button: Button = null
var _modal_backdrop: Control = null
var _modal_status_label: Label = null
var _modal_copy_button: Button = null


func attach(host: Control) -> void:
	_host = host
	if _host == null:
		return
	_create_corner_button()
	if SessionDiagnosticsScript.has_previous_abnormal_exit():
		SessionDiagnosticsScript.acknowledge_previous_abnormal_exit()
		_show_abnormal_exit_modal()


func apply_layout(side_margin: float, safe_right: float, safe_bottom: float, touch: bool,
		safe_top: float = 0.0, page_key: String = "home") -> void:
	if not is_instance_valid(_copy_button):
		return
	var btn_h := 40.0 if touch else 34.0
	var btn_w := 148.0 if touch else 132.0
	_copy_button.visible = page_key == "home" or page_key == "settings"
	_copy_button.custom_minimum_size = Vector2(btn_w, btn_h)
	_copy_button.offset_right = -(side_margin + safe_right)
	_copy_button.offset_left = _copy_button.offset_right - btn_w
	_copy_button.offset_top = 12.0 + safe_top
	_copy_button.offset_bottom = _copy_button.offset_top + btn_h
	if is_instance_valid(_modal_backdrop) and _host != null:
		var panel := _modal_backdrop.find_child("CrashPanel", true, false) as Control
		var scroll := _modal_backdrop.find_child("CrashScroll", true, false) as Control
		if panel != null:
			var max_w := maxf(280.0, minf(480.0, _host.size.x - 32.0 - safe_right))
			panel.custom_minimum_size.x = max_w
		if scroll != null:
			var max_h := maxf(140.0, _host.size.y - 160.0 - safe_top - safe_bottom)
			scroll.custom_minimum_size.y = minf(260.0, max_h)


func is_modal_open() -> bool:
	return is_instance_valid(_modal_backdrop)


func dismiss_modal() -> bool:
	if not is_instance_valid(_modal_backdrop):
		return false
	_dismiss_modal()
	return true


func _create_corner_button() -> void:
	if is_instance_valid(_copy_button):
		return
	var btn := UIControlParts.button()
	btn.name = "CopyDiagnosticsButton"
	var is_android := LogExportServiceScript.is_android_platform()
	btn.text = "分享日志文件" if is_android else "打开日志文件夹"
	btn.tooltip_text = "导出完整日志并调用系统分享" if is_android else "导出完整日志并打开日志所在文件夹"
	btn.set_meta(&"ui_sound", &"confirm")
	btn.anchor_left = 1.0
	btn.anchor_top = 0.0
	btn.anchor_right = 1.0
	btn.anchor_bottom = 0.0
	btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	btn.grow_vertical = Control.GROW_DIRECTION_END
	btn.pressed.connect(_on_copy_button_pressed)
	_host.add_child(btn)
	_copy_button = btn


func _on_copy_button_pressed() -> void:
	var res := _export_and_present_logs()
	var ok := bool(res.get("ok", false))
	var action := String(res.get("action", ""))
	if is_instance_valid(_copy_button):
		if ok:
			_copy_button.text = "已调起分享" if action == "android_share" else "已打开日志目录"
		else:
			_copy_button.text = "导出失败"
	if _host != null and _host.get("_status_label") is Label:
		(_host.get("_status_label") as Label).text = _format_export_feedback(res)


func _show_abnormal_exit_modal() -> void:
	if _host == null or is_instance_valid(_modal_backdrop):
		return
	var backdrop := UIControlParts.color_rect()
	backdrop.name = "AbnormalExitDiagnosticsModal"
	backdrop.color = Color(0.06, 0.04, 0.03, 0.68)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := UIControlParts.center_container()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel := UIControlParts.panel_container()
	panel.name = "CrashPanel"
	var max_w := maxf(280.0, minf(480.0, _host.size.x - 32.0)) if _host.size.x > 0.0 else 460.0
	panel.custom_minimum_size = Vector2(max_w, 0.0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.95, 0.91, 0.82, 0.98)
	panel_style.border_color = Color(0.45, 0.31, 0.18, 0.95)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(6)
	panel_style.content_margin_left = 20
	panel_style.content_margin_right = 20
	panel_style.content_margin_top = 16
	panel_style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var col := UIControlParts.v_box_container()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var title := UIControlParts.label()
	title.text = "检测到上次建图异常退出"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_color_override("font_color", Color(0.32, 0.12, 0.06, 1.0))
	title.add_theme_font_size_override("font_size", 20)
	col.add_child(title)

	var scroll := UIControlParts.scroll_container()
	scroll.name = "CrashScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0.0, minf(220.0, maxf(120.0, _host.size.y - 180.0)))
	col.add_child(scroll)

	var body := UIControlParts.v_box_container()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	var is_android := LogExportServiceScript.is_android_platform()
	var hint := UIControlParts.label()
	hint.text = "应用上次在创建或进入地图过程中中断。请点击下方按钮%s，将完整日志文件发送给开发者，以便快速排查机型兼容问题。" % (
		"分享日志文件" if is_android else "打开日志文件夹"
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color(0.18, 0.12, 0.08, 1.0))
	body.add_child(hint)

	var summary_text := SessionDiagnosticsScript.previous_crash_summary_text()
	if not summary_text.is_empty():
		var summary := UIControlParts.label()
		summary.text = summary_text
		summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		summary.add_theme_color_override("font_color", Color(0.28, 0.20, 0.13, 1.0))
		summary.add_theme_font_size_override("font_size", 14)
		body.add_child(summary)

	var status := UIControlParts.label()
	status.text = ""
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color(0.14, 0.40, 0.18, 1.0))
	body.add_child(status)
	_modal_status_label = status

	var actions := UIControlParts.h_box_container()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	col.add_child(actions)

	var close_btn := UIControlParts.button()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(96.0, 42.0)
	close_btn.set_meta(&"ui_sound", &"close")
	close_btn.pressed.connect(_dismiss_modal)
	actions.add_child(close_btn)

	var copy_btn := UIControlParts.button()
	copy_btn.text = "一键分享日志文件" if is_android else "打开日志文件夹"
	copy_btn.custom_minimum_size = Vector2(168.0, 42.0)
	copy_btn.set_meta(&"ui_sound", &"confirm")
	copy_btn.pressed.connect(_on_modal_copy_pressed)
	actions.add_child(copy_btn)
	_modal_copy_button = copy_btn

	_host.add_child(backdrop)
	_modal_backdrop = backdrop


func _on_modal_copy_pressed() -> void:
	var res := _export_and_present_logs()
	var ok := bool(res.get("ok", false))
	var action := String(res.get("action", ""))
	if is_instance_valid(_modal_copy_button):
		if ok:
			_modal_copy_button.text = "已调起系统分享" if action == "android_share" else "已打开日志文件夹"
		else:
			_modal_copy_button.text = "导出日志失败"
	if is_instance_valid(_modal_status_label):
		_modal_status_label.text = _format_export_feedback(res)


func _dismiss_modal() -> void:
	if is_instance_valid(_modal_backdrop):
		_modal_backdrop.queue_free()
	_modal_backdrop = null
	_modal_status_label = null
	_modal_copy_button = null


func _export_and_present_logs() -> Dictionary:
	return LogExportServiceScript.export_and_present_logs()


func _format_export_feedback(res: Dictionary) -> String:
	if not bool(res.get("ok", false)):
		return String(res.get("error", "导出日志失败。"))
	var action := String(res.get("action", ""))
	var incident_count := int(res.get("incident_count", 0))
	var suffix := ("（含 %d 个事故包）" % incident_count) if incident_count > 0 else ""
	if action == "android_share":
		return "已生成完整诊断包%s并调起系统分享：%s" % [suffix, String(res.get("bundle_path", ""))]
	if action == "open_dir":
		return "已导出完整诊断日志%s并打开文件夹：%s" % [suffix, String(res.get("log_dir", ""))]
	return "诊断日志已复制到剪贴板。"
