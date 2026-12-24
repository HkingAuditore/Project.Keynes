extends RefCounted

const SaveShare = preload("res://scripts/game/save_share_service.gd")


static func bind_slot_row(menu: Node, row: Control, slot: Dictionary, save_service) -> void:
	var slot_id := String(slot.get("slot_id", ""))
	var exists := bool(slot.get("exists", false))
	var loadable := bool(slot.get("loadable", false))
	var export_button := row.get_node_or_null("%ExportButton") as Button
	if export_button != null:
		export_button.visible = exists and loadable
		if export_button.visible:
			menu._configure_button(export_button, "导出", "save",
				func() -> void: _on_export_pressed(menu, save_service, slot_id), 14)
			export_button.tooltip_text = "将%s导出为 .pksv 文件分享给他人" % SaveShare.slot_display_name(slot_id)
	var import_button := row.get_node_or_null("%ImportButton") as Button
	if import_button != null:
		import_button.visible = SaveShare.is_manual_slot(slot_id)
		if import_button.visible:
			menu._configure_button(import_button, "导入", "add",
				func() -> void: _on_import_pressed(menu, save_service, slot_id, exists, import_button), 14)
			import_button.tooltip_text = "导入 .pksv 存档到此槽位（将覆盖现有存档）" \
				if exists else "导入 .pksv 存档到此空槽位"


static func _on_export_pressed(menu: Node, save_service, slot_id: String) -> void:
	if menu == null or not menu.is_inside_tree():
		return
	menu._status_label.text = "正在导出%s…" % SaveShare.slot_display_name(slot_id)
	var result: Dictionary = await SaveShare.export_slot_interactive(menu, save_service, slot_id)
	if not is_instance_valid(menu):
		return
	if bool(result.get("cancelled", false)):
		menu._status_label.text = ""
		return
	menu._status_label.text = String(result.get("message",
		"存档已导出。" if bool(result.get("ok", false)) else "存档导出失败。"))


static func _on_import_pressed(menu: Node, save_service, slot_id: String,
		occupied: bool, button: Button) -> void:
	if menu == null or not menu.is_inside_tree():
		return
	if occupied and not bool(button.get_meta("_pk_import_armed", false)):
		button.set_meta("_pk_import_armed", true)
		var label := button.get_node_or_null("Content/Row/Label") as Label
		if label != null:
			label.text = "确认覆盖"
		menu._status_label.text = "再次点击「确认覆盖」，选择 .pksv 文件覆盖%s。" % SaveShare.slot_display_name(slot_id)
		return
	button.set_meta("_pk_import_armed", false)
	menu._status_label.text = "正在选择要导入的存档文件…"
	var result: Dictionary = await SaveShare.import_slot_interactive(menu, save_service, slot_id)
	if not is_instance_valid(menu):
		return
	if bool(result.get("cancelled", false)):
		var label := button.get_node_or_null("Content/Row/Label") as Label
		if label != null:
			label.text = "导入"
		menu._status_label.text = ""
		return
	var message := String(result.get("message",
		"存档导入成功。" if bool(result.get("ok", false)) else "存档导入失败。"))
	if bool(result.get("ok", false)):
		menu._show_load_game()
	menu._status_label.text = message
