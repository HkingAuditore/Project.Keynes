extends SceneTree

## 国家名与城市名改名控件：只提交请求、按归属显示、在结算后读出被拒绝的原因。

const SettlementRename = preload("res://scenes/ui/settlement_rename.tscn")
const CountryRename = preload("res://scenes/ui/country_rename.tscn")

var _checks := 0
var _failures := 0


class FakeController extends RefCounted:
	var player_handle := 7
	var submitted: Array = []
	var next_result := {"ok": true, "sequence": 41}
	var settled := {}

	func get_player_country_handle() -> int:
		return player_handle

	func request_command(id: StringName, args: Dictionary = {}) -> Dictionary:
		submitted.append({"id": id, "args": args})
		return next_result

	func settlement_rename_result(_sequence: int) -> Dictionary:
		return settled


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_settlement_rename()
	_check_country_rename()
	print("=== rename controls %s: checks=%d failures=%d ===" % [
		"PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_settlement_rename() -> void:
	var controller := FakeController.new()
	var control: VBoxContainer = SettlementRename.instantiate()
	root.add_child(control)
	var button := Button.new()
	root.add_child(button)
	control.bind_button(button)
	control.set_player_controller(controller)
	control.apply_header({})
	_expect("没有城市名的地块不显示改名", not button.visible)
	control.apply_header({"cell": 3, "name": "长安", "owner_handle": 99})
	_expect("别国城市不显示改名", not button.visible)
	control.apply_header({"cell": 3, "name": "长安", "owner_handle": 7})
	_expect("本国城市显示改名", button.visible)
	button.pressed.emit()
	var row: Control = control.get_node("RenameRow")
	var input: LineEdit = control.get_node("RenameRow/RenameInput")
	_expect("点击改名打开输入框并预填当前名", row.visible and input.text == "长安")
	input.text = "  新长安  "
	control.get_node("RenameRow/RenameOk").pressed.emit()
	_expect("提交走 economy.settlement.rename 命令",
		controller.submitted.size() == 1
		and controller.submitted[0].id == &"economy.settlement.rename"
		and int(controller.submitted[0].args.cell) == 3
		and String(controller.submitted[0].args.display_name) == "新长安")
	_expect("改名后收起输入框且不显示回执",
		not row.visible and not control.get_node("RenameStatus").visible)
	# 后台在生效日拒绝：下一次刷新读到原因。
	controller.settled = {"code": "settlement_rename_duplicate"}
	control.apply_header({"cell": 3, "name": "长安", "owner_handle": 7})
	_expect("被拒绝时显示原因",
		control.get_node("RenameStatus").visible
		and String(control.get_node("RenameStatus").text).contains("同名"))
	# 后台接受：提示消失。
	controller.next_result = {"ok": true, "sequence": 42}
	controller.settled = {}
	button.pressed.emit()
	input.text = "新长安"
	control.get_node("RenameRow/RenameOk").pressed.emit()
	controller.settled = {"code": "settlement_renamed"}
	control.apply_header({"cell": 3, "name": "新长安", "owner_handle": 7})
	_expect("改名成功后清除提示", not control.get_node("RenameStatus").visible)
	# 命令层拒绝（例如空名）：直接给出原因，不留“已提交”。
	controller.next_result = {"ok": false, "reason": "invalid_args", "message": "城市名不能为空。"}
	button.pressed.emit()
	input.text = ""
	control.get_node("RenameRow/RenameOk").pressed.emit()
	_expect("命令被拒绝时显示原因",
		String(control.get_node("RenameStatus").text).contains("不能为空"))
	# 换地块：上一块的提示和输入框作废。
	control.apply_header({"cell": 4, "name": "洛阳", "owner_handle": 7})
	_expect("换地块清除提示", not control.get_node("RenameStatus").visible and not row.visible)
	control.queue_free()
	button.queue_free()


func _check_country_rename() -> void:
	var controller := FakeController.new()
	var control: VBoxContainer = CountryRename.instantiate()
	root.add_child(control)
	var button := Button.new()
	root.add_child(button)
	control.bind_button(button)
	control.set_player_controller(controller)
	control.set_current_name("罗马")
	button.pressed.emit()
	var input: LineEdit = control.get_node("CountryRenameRow/CountryRenameInput")
	_expect("国家改名预填当前国名", input.text == "罗马")
	input.text = "新罗马"
	input.text_submitted.emit("新罗马")
	_expect("国家改名走 country.rename 命令",
		controller.submitted.size() == 1
		and controller.submitted[0].id == &"country.rename"
		and String(controller.submitted[0].args.display_name) == "新罗马")
	controller.next_result = {"ok": false, "message": "国家名不能为空。"}
	button.pressed.emit()
	input.text_submitted.emit("")
	_expect("国家改名被拒绝时显示原因",
		String(control.get_node("CountryRenameStatus").text).contains("不能为空")
		and control.get_node("CountryRenameRow").visible)
	control.close()
	_expect("关闭面板收起输入框和提示",
		not control.get_node("CountryRenameRow").visible
		and not control.get_node("CountryRenameStatus").visible)
	control.queue_free()


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
