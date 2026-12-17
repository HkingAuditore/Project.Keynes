extends SceneTree

## 「军制与动员」页条例契约（原招募目标滑条已移除，兵力规模由军团编制驱动）。
##
## 验证：
##   1. 招募目标滑条、人数/预算切换与满编按钮已从军制页移除；
##   2. 「征募与换装条例」默认直接展开可见，无需折叠开关；
##   3. 品质策略与三项条例开关点击后会提交命令，并在快照追上前保持乐观状态。

const ControllerScript = preload("res://scripts/game/player_controller.gd")
const FacadeScript = preload("res://scripts/military/military_facade.gd")
const WorkspaceScene = preload("res://scenes/ui/military_workspace.tscn")

var _failures := 0


class NativeStub extends RefCounted:
	var batches: Array = []

	func get_military_country_snapshot(_country: int) -> Dictionary:
		return {"ok": true, "config_share_bp": PackedInt32Array()}

	func submit_military_commands(batch: Array) -> Dictionary:
		batches.append(batch.duplicate(true))
		return {"ok": true, "accepted": batch.size()}


class ControllerStub extends RefCounted:
	var facade

	func request_command(id: StringName, args: Dictionary) -> Dictionary:
		var entry: Dictionary = ControllerScript._military_command_entry(id, args)
		entry["country"] = 42
		var result: Dictionary = facade.submit([entry])
		if bool(result.get("ok", false)):
			result["message"] = "命令已下达"
		return result


func _init() -> void:
	call_deferred("_run")


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures += 1
		push_error(label)


static func _model(quality_policy: int, auto_discharge: bool) -> Dictionary:
	return {
		"country_handle": 42,
		"cell_names": {},
		"military": {
			"available": true,
			"reason": "",
			"facade": null,
			"country_handle": 42,
			"generator": null,
			"map": null,
			"tech_gate_known": false,
			"catalog": {"units": [], "categories": [], "militia_unit": -1,
				"display_names": {}, "category_names": {}},
			"armies": [],
			"snapshot": {
				"ok": true, "has_policy": true, "country_slot": 0,
				"target_mode": 0, "target_value": 0,
				"effective_target": 0, "per_soldier_cost": 5462,
				"daily_wage": 5462, "soldiers_total": 0, "soldiers_training": 0,
				"post_count": 0, "config_share_bp": PackedInt32Array(),
				"barracks": [], "training": [], "quality_policy": quality_policy,
				"auto_retrain": true, "levy_enabled": true, "auto_discharge": auto_discharge,
			},
		},
	}


func _run() -> void:
	var native := NativeStub.new()
	var facade := FacadeScript.new()
	facade._world_ext = native
	facade._configured = true
	facade._catalog = {"units": []}
	var controller := ControllerStub.new()
	controller.facade = facade

	var workspace = WorkspaceScene.instantiate()
	workspace._player_controller = controller
	root.add_child(workspace)
	await process_frame
	workspace.set_model(_model(0, false))
	workspace.select_chapter("forces")
	await process_frame
	_expect("forces chapter mounted", String(workspace.current_chapter()) == "forces")

	# ---- 1. 招募目标控件已移除 ----
	for removed_node in ["%TargetSlider", "%ModeHeadcount", "%ModeBudget", "%TargetFillBarracks", "%PolicyToggle"]:
		_expect("removed node %s is absent" % removed_node, workspace.get_node_or_null(removed_node) == null)

	# ---- 2. 征募与换装条例直接可见 ----
	var policy_row := workspace.get_node_or_null("%PolicyRow") as Control
	_expect("policy row is directly visible", policy_row != null and policy_row.is_visible_in_tree())

	# ---- 3. 条例提交与乐观状态保持 ----
	workspace._quality_cheap.pressed.emit()
	_expect("quality policy submits once", native.batches.size() == 1)
	if native.batches.size() == 1:
		var row: Dictionary = native.batches[0][0]
		_expect("quality commit carries config.set_quality_policy",
			String(row.get("op", "")) == "config.set_quality_policy" and int(row.get("policy", -1)) == 1)
	workspace.set_model(_model(0, false))
	_expect("stale snapshot keeps optimistic quality policy", workspace._quality_cheap.button_pressed)
	workspace.set_model(_model(1, false))
	_expect("committed snapshot preserves quality policy", workspace._quality_cheap.button_pressed)

	workspace._toggle_auto_discharge.button_pressed = true
	_expect("auto discharge submits once", native.batches.size() == 2)
	if native.batches.size() == 2:
		var row2: Dictionary = native.batches[1][0]
		_expect("discharge commit carries force.set_auto_discharge",
			String(row2.get("op", "")) == "force.set_auto_discharge" and int(row2.get("count", -1)) == 1)

	workspace.queue_free()
	await process_frame
	await process_frame
	print("military forces policy: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)
