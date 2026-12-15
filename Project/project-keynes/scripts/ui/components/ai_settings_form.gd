class_name AiSettingsForm
extends ScrollContainer

## AI 生成设置共享表单（文本与插画两段），主菜单与游戏内暂停菜单共用。

const NarrativeAiClientScript = preload("res://scripts/narrative/ai/narrative_ai_client.gd")


func load_from_settings(settings_service: Node) -> void:
	var current: Dictionary = settings_service.values() \
		if settings_service != null and settings_service.has_method("values") else {}
	var keys := NarrativeAiClientScript.load_api_keys()
	var enabled := get_node("Column/Enabled") as CheckButton
	enabled.button_pressed = bool(current.get("ai_narrative_enabled", false))
	_set_field("LlmUrl", String(current.get("ai_llm_base_url", "")))
	_set_field("LlmModel", String(current.get("ai_llm_model", "")))
	_set_field("LlmKey", String(keys.get("llm_api_key", "")))
	var image_enabled := get_node("Column/ImageEnabled") as CheckButton
	image_enabled.button_pressed = bool(current.get("ai_image_enabled", false))
	_set_field("ImageUrl", String(current.get("ai_image_base_url", "")))
	_set_field("ImageModel", String(current.get("ai_image_model", "")))
	_set_field("ImageKey", String(keys.get("image_api_key", "")))
	var status := get_node("Column/Status") as Label
	status.text = ""
	status.visible = false


func save_to_settings(settings_service: Node) -> bool:
	var enabled := get_node("Column/Enabled") as CheckButton
	var image_enabled := get_node("Column/ImageEnabled") as CheckButton
	var payload := {
		"ai_narrative_enabled": enabled.button_pressed,
		"ai_llm_base_url": _field_text("LlmUrl"),
		"ai_llm_model": _field_text("LlmModel"),
		"ai_image_enabled": image_enabled.button_pressed,
		"ai_image_base_url": _field_text("ImageUrl"),
		"ai_image_model": _field_text("ImageModel"),
	}
	var settings_result: Dictionary = {"ok": true}
	if settings_service != null and settings_service.has_method("update"):
		settings_result = settings_service.update(payload, true)
	var keys_result: Dictionary = NarrativeAiClientScript.save_api_keys(
		_field_text("LlmKey"), _field_text("ImageKey"))
	var saved_ok := bool(settings_result.get("ok", true)) and bool(keys_result.get("ok", false))
	var status := get_node("Column/Status") as Label
	status.text = "已保存。" if saved_ok else "保存失败，请检查设置文件权限。"
	status.visible = true
	return saved_ok


func _set_field(row: String, value: String) -> void:
	var edit := get_node("Column/%s/Edit" % row) as LineEdit
	edit.text = value


func _field_text(row: String) -> String:
	var edit := get_node("Column/%s/Edit" % row) as LineEdit
	return edit.text.strip_edges()
