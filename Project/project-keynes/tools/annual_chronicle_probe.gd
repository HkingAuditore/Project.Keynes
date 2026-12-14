extends SceneTree

## 使用测试年度快照验证实际公文提示词。传入 -- --live 时才调用已配置的模型并消耗额度。
const Scribe = preload("res://scripts/annual/annual_chronicle_scribe.gd")
const Client = preload("res://scripts/narrative/ai/narrative_ai_client.gd")
const Model = preload("res://scripts/ui/annual_report_view_model.gd")
const Fixture = preload("res://tests/ui/annual_report_test.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var model := Model.build(Fixture.fixture())
	var messages := Scribe.build_messages(model)
	print(model.full_text.get_slice("附录", 0))
	if "--live" not in OS.get_cmdline_user_args():
		quit()
		return
	var client := Client.new()
	root.add_child(client)
	if not client.can_polish_annual_report():
		print("[probe] AI 未启用或未配置")
		quit(1)
		return
	client.request_text(messages, {}, 0.35, 40.0, func(result: Dictionary) -> void:
		var body := Scribe.validate(result.get("text", ""), model.draft)
		if body.is_empty():
			print("[probe] 润色失败或未通过校验")
			quit(1)
			return
		Model.apply_body(model, body)
		print(model.full_text.get_slice("附录", 0))
		quit())
