extends SceneTree


const InspectorPanel = preload("res://scenes/ui/inspector_panel.tscn")
const CountryPanel = preload("res://scenes/ui/country_panel.tscn")


class FakeController extends RefCounted:
	func request_command(_id: StringName, _args: Dictionary = {}) -> Dictionary:
		return {"ok": false, "message": "测试"}


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures := 0
	var expected := IconCatalog.texture_for_key(&"action.rename")
	for panel_scene in [InspectorPanel, CountryPanel]:
		var panel: Control = panel_scene.instantiate()
		root.add_child(panel)
		var is_country_panel: bool = panel_scene == CountryPanel
		var button := panel.get_node_or_null("%SettlementRenameButton") as Button
		if button == null:
			button = panel.get_node_or_null("%CountryRenameButton") as Button
		if button == null or button.icon != expected:
			failures += 1
			push_error("rename button must use the paper catalog artwork")
		var expected_tooltip := "给国家改名，下一个结算日生效" if is_country_panel \
			else "改名，下一个结算日生效"
		if button != null and button.tooltip_text != expected_tooltip:
			failures += 1
			push_error("rename button lost its tooltip")
		if is_country_panel:
			var title := panel.get_node_or_null("%CountryTitle") as Label
			if title == null or not title.text.is_empty() or button.visible:
				failures += 1
				push_error("country title must stay empty until the published name arrives")
			panel.show_section("economy", {
				"available": true, "country_name": "大秦", "territory_count": 1,
			})
			if String(title.text) != "大秦" or not button.visible:
				failures += 1
				push_error("country title and rename button must follow the published name")
			var control: VBoxContainer = panel.get("_country_rename")
			control.set_player_controller(FakeController.new())
			button.pressed.emit()
			var input := control.get_node("CountryRenameRow/CountryRenameInput") as LineEdit
			if String(input.text) != "大秦":
				failures += 1
				push_error("country rename must prefill the published country name")
			var view_model: CountryViewModel = CountryViewModel.new()
			panel.set_country_view_model(view_model)
			panel.refresh_country_name()
			if String(title.text) != "大秦":
				failures += 1
				push_error("unpublished country name must not be replaced by a placeholder")
		panel.queue_free()
	print("=== rename icon %s: checks=9 failures=%d ===" % [
		"PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)
