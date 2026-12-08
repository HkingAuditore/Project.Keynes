extends SceneTree
## 国家订单服务层自检：替身门面，不需要世界。
## 运行：Godot --headless --script res://tools/verify_state_order_service.gd

const Service = preload("res://scripts/economy/orders/state_order_service.gd")
const Book = preload("res://scripts/economy/orders/state_order_book.gd")

var _pass := 0
var _fail := 0


class StubWorldExt extends RefCounted:
	var submitted: Array = []
	func submit_economy_pod_commands(batch: Dictionary) -> Dictionary:
		submitted.append(batch)
		return {"ok": true, "code": "ok"}


class StubEconomy extends RefCounted:
	var _world_ext = null
	func good_ids() -> PackedStringArray:
		return PackedStringArray(["grain", "wood"])
	func submit_economy_pod_commands(batch: Dictionary) -> Dictionary:
		return _world_ext.submit_economy_pod_commands(batch)


class StubGenerator extends RefCounted:
	var econ
	func get_economy_facade():
		return econ


class StubController extends RefCounted:
	func get_player_country_handle() -> int:
		return 55


func _make_service() -> Node:
	var ext := StubWorldExt.new()
	var econ := StubEconomy.new()
	econ._world_ext = ext
	var gen := StubGenerator.new()
	gen.econ = econ
	var s := Service.new()
	root.add_child(s)
	s.bind(gen, StubController.new(), null)
	return s


func _initialize() -> void:
	print("=== state_order_service verify ===")
	_test_due_execution()
	_test_save_roundtrip()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_due_execution() -> void:
	var s := _make_service()
	var r: Dictionary = s.place(10, &"grain", 1000, 30)
	_ok("place/ok", bool(r.get("ok", false)))
	var report: Dictionary = s.run_cycle(30)
	_eq("cycle/executed", (report.get("executed", []) as Array).size(), 1)
	var ext: StubWorldExt = s._economy._world_ext
	_eq("pod/count", ext.submitted.size(), 1)
	var batch: Dictionary = ext.submitted[0]
	_eq("pod/opcode", int((batch["opcodes"] as PackedInt32Array)[0]), 13)
	_eq("pod/qty", int((batch["payload0s"] as PackedInt64Array)[0]), 1000)
	_eq("pod/cell", int((batch["target_cells"] as PackedInt32Array)[0]), 10)
	_eq("pod/good", int((batch["target_countries"] as PackedInt64Array)[0]), 0)
	_eq("pod/handle", int((batch["target_cohorts"] as PackedInt64Array)[0]), 55)
	_eq("record/spent", int((s.status()["orders"] as Array)[0]["spent"]), 1000)
	# 未到期不再执行。
	_eq("cycle/idle", s.run_cycle(31)["executed"].size(), 0)
	s.free()


func _test_save_roundtrip() -> void:
	var s := _make_service()
	s.place(10, &"grain", 1000, 30)
	s.run_cycle(30)
	var payload: Dictionary = s.export_save()
	_eq("save/schema", int(payload["schema"]), 1)
	var s2 := _make_service()
	_ok("save/import", bool(s2.import_save(payload).get("ok", false)))
	var orders: Array = s2.status()["orders"]
	_eq("save/order_count", orders.size(), 1)
	_eq("save/spent", int(orders[0]["spent"]), 1000)
	s.free()
	s2.free()


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
