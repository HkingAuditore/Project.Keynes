extends SceneTree

## AI 生成设置必须在「游戏设置」里可达，且不依赖任何事件入口。
## 只验证 UI 结构：不点「保存」，避免测试覆盖玩家本机的 user://ai_credentials.cfg。

const PauseMenuScene := preload("res://scenes/ui/pause_menu.tscn")
const GameSettingsFormScript := preload("res://scripts/ui/components/game_settings_form.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var menu = PauseMenuScene.instantiate()
	root.add_child(menu)

	menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
	menu.size = Vector2(1280, 720)
	menu._show_settings()
	var pause_form := menu.find_child("GameSettingsForm", true, false) as BoxContainer
	_expect("pause settings mounts shared GameSettingsForm",
		pause_form != null and pause_form.get_script() == GameSettingsFormScript)
	_expect("pause settings exposes WindowMode/Resolution/UIShell/Vsync",
		pause_form != null
		and pause_form.find_child("WindowMode", true, false) is OptionButton
		and pause_form.find_child("Resolution", true, false) is OptionButton
		and pause_form.find_child("UIShell", true, false) is OptionButton
		and pause_form.find_child("Vsync", true, false) is CheckBox)
	_expect("pause settings uses dual columns on landscape wide viewport",
		pause_form != null and not pause_form.vertical)
	menu.size = Vector2(540, 960)
	menu._fit_scrolled_panel()
	_expect("pause settings stacks vertically on portrait viewport",
		pause_form != null and pause_form.vertical)
	_expect("settings page exposes an AI generation entry",
		_find_button(menu, "AI 生成设置") != null)

	menu._show_ai_settings()
	var edits: Array = []
	_collect(menu, "LineEdit", edits)
	var toggles: Array = []
	_collect(menu, "CheckButton", toggles)
	_expect("AI page shows three text fields and three image fields", edits.size() == 6)
	_expect("AI page shows both enable toggles", toggles.size() == 2)
	_expect("AI page keeps a save action", _find_button(menu, "保存") != null)
	menu.free()

	var main_menu = (load("res://scenes/main_menu.tscn") as PackedScene).instantiate()
	root.add_child(main_menu)
	main_menu._show_settings()
	var main_form := main_menu.get_node_or_null("%SettingsSpread") as BoxContainer
	_expect("main menu settings mounts the same GameSettingsForm",
		main_form != null and main_form.get_script() == GameSettingsFormScript)
	_expect("main menu settings exposes AI generation entry",
		_find_button(main_form, "AI 生成设置") != null)
	main_menu._show_ai_settings()
	var ai_card := main_menu.get_node_or_null("%AiSettingsCard") as Control
	var main_edits: Array = []
	var main_toggles: Array = []
	if ai_card != null:
		_collect(ai_card, "LineEdit", main_edits)
		_collect(ai_card, "CheckButton", main_toggles)
	_expect("main menu AI subpage shows 6 fields and 2 toggles",
		ai_card != null and ai_card.visible and main_edits.size() == 6 and main_toggles.size() == 2)
	main_menu.free()

	print("pause menu ai settings: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _collect(node: Node, type_name: String, out: Array) -> void:
	if node.is_class(type_name):
		out.append(node)
	for child in node.get_children():
		_collect(child, type_name, out)


func _find_button(node: Node, text_value: String) -> Button:
	if node is Button:
		var button := node as Button
		if button.text == text_value:
			return button
		# pause_menu_button.tscn 把文案放在 Row/Label 子节点上。
		var label := button.get_node_or_null("Row/Label") as Label
		if label != null and label.text == text_value:
			return button
	for child in node.get_children():
		var found := _find_button(child, text_value)
		if found != null:
			return found
	return null


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
