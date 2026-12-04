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


func apply_layout(side_margin: float, safe_right: float, safe_bottom: float, touch: bool) -> void:
	if not is_instance_valid(_copy_button):
		return
	var btn_h := 44.0 if touch else 34.0
	var btn_w := 148.0 if touch else 132.0
	_copy_button.custom_minimum_size = Vector2(btn_w, btn_h)
	_copy_button.offset_right = -(side_margin + safe_right)
	_copy_button.offset_left = _copy_button.offset_right - btn_w
	_copy_button.offset_bottom = -(12.0 + safe_bottom)
	_copy_button.offset_top = _copy_button.offset_bottom - btn_h


func _create_corner_button() -> void:
	if is_instance_valid(_copy_button):
		return
	var btn := Button.new()
	btn.name = "CopyDiagnosticsButton"
	var is_android := LogExportServiceScript.is_android_platform()
	btn.text = "分享日志文件" if is_android else "打开日志文件夹"
	btn.tooltip_text = "导出完整日志并调用系统分享" if is_android else "导出完整日志并打开日志所在文件夹"
	btn.set_meta(&"ui_sound", &"confirm")
	btn.anchor_left = 1.0
	btn.anchor_top = 1.0
	btn.anchor_right = 1.0
	btn.anchor_bottom = 1.0
	btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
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
	var backdrop := ColorRect.new()
	backdrop.name = "AbnormalExitDiagnosticsModal"
	backdrop.color = Color(0.06, 0.04, 0.03, 0.68)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460.0, 0.0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.95, 0.91, 0.82, 0.98)
	panel_style.border_color = Color(0.45, 0.31, 0.18, 0.95)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(6)
	panel_style.content_margin_left = 24
	panel_style.content_margin_right = 24
	panel_style.content_margin_top = 20
	panel_style.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var title := Label.new()
	title.text = "检测到上次建图异常退出"
	title.add_theme_color_override("font_color", Color(0.32, 0.12, 0.06, 1.0))
	title.add_theme_font_size_override("font_size", 20)
	col.add_child(title)

	var is_android := LogExportServiceScript.is_android_platform()
	var hint := Label.new()
	hint.text = "应用上次在创建或进入地图过程中中断。请点击下方按钮%s，将完整日志文件发送给开发者，以便快速排查机型兼容问题。" % (
		"分享日志文件" if is_android else "打开日志文件夹"
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color(0.18, 0.12, 0.08, 1.0))
	col.add_child(hint)

	var summary_text := SessionDiagnosticsScript.previous_crash_summary_text()
	if not summary_text.is_empty():
		var summary := Label.new()
		summary.text = summary_text
		summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		summary.add_theme_color_override("font_color", Color(0.28, 0.20, 0.13, 1.0))
		summary.add_theme_font_size_override("font_size", 14)
		col.add_child(summary)

	var status := Label.new()
	status.text = ""
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color(0.14, 0.40, 0.18, 1.0))
	col.add_child(status)
	_modal_status_label = status

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	col.add_child(actions)

	var close_btn := Button.new()
	close_btn.text = "关闭"
	close_btn.custom_minimum_size = Vector2(96.0, 42.0)
	close_btn.set_meta(&"ui_sound", &"close")
	close_btn.pressed.connect(_dismiss_modal)
	actions.add_child(close_btn)

	var copy_btn := Button.new()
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
	if action == "android_share":
		return "已生成完整日志文件并调起系统分享：%s" % String(res.get("bundle_path", ""))
	if action == "open_dir":
		return "已导出完整日志并打开文件夹：%s" % String(res.get("log_dir", ""))
	return "诊断日志已复制到剪贴板。"
