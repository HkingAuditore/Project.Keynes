extends RefCounted

## Connects `/root/OtaUpdater` signals to a lightweight non-intrusive toast/dialog
## hosted by MainMenu so players see patch-ready and native-update prompts.


static func attach(host: Control) -> void:
	if host == null:
		return
	var updater := host.get_node_or_null("/root/OtaUpdater")
	if updater == null:
		return
	var on_patch := func(info: Dictionary) -> void:
		if is_instance_valid(host):
			_show_dialog(
				host,
				"热更新已就绪（v%s）" % String(info.get("patch_version", "")),
				"%s\n\n重启游戏即可生效。" % String(info.get("release_notes", "已下载最新补丁包。")),
				"立即重启",
				func() -> void: host.get_tree().quit(),
				false
			)
	var on_native := func(info: Dictionary) -> void:
		if is_instance_valid(host):
			var is_force := bool(info.get("force", false))
			var ver := String(info.get("native_version", ""))
			var notes := String(info.get("release_notes", "发现新的客户端版本。"))
			var action_label := "前往更新" if OS.has_feature("ios") else "立即更新"
			_show_dialog(
				host,
				"发现新版本（v%s）" % ver,
				notes,
				action_label,
				func() -> void: updater.call("trigger_native_update", info),
				is_force
			)
	if not updater.is_connected("patch_ready", on_patch):
		updater.connect("patch_ready", on_patch)
	if not updater.is_connected("native_update_available", on_native):
		updater.connect("native_update_available", on_native)


static func _show_dialog(host: Control, title: String, body: String, ok_text: String,
		on_confirm: Callable, force_modal: bool) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = title
	dlg.dialog_text = body
	dlg.ok_button_text = ok_text
	dlg.cancel_button_text = "退出" if force_modal else "稍后"
	dlg.confirmed.connect(func() -> void:
		on_confirm.call()
		dlg.queue_free()
	)
	dlg.canceled.connect(func() -> void:
		dlg.queue_free()
		if force_modal and is_instance_valid(host):
			host.get_tree().quit()
	)
	host.add_child(dlg)
	dlg.popup_centered()
