extends SceneTree
## 平准仓服务层自检：用替身门面，不需要世界、不需要原生扩展。
## 运行：Godot --headless --script res://tools/verify_stabilization_service.gd

const Service = preload("res://scripts/economy/stabilization/stabilization_service.gd")
const Book = preload("res://scripts/economy/stabilization/stabilization_book.gd")

var _pass := 0
var _fail := 0


## 替身经济门面：提供 good_ids / market_cell_snapshot / _world_ext。
class StubEconomy extends RefCounted:
	var prices: Array = []
	var ceilings: Array = []
	var stocks: Array = []
	var modes: Array = []
	var submitted: Array = []
	var pod_ok := true
	var _world_ext = null

	func good_ids() -> PackedStringArray:
		return PackedStringArray(["grain", "wood"])

	func market_cell_snapshot(_cell: int) -> Dictionary:
		return {
			"ok": true, "price": prices, "price_effective_ceiling": ceilings,
			"stock": stocks, "good_storage_modes": modes,
		}

	func submit_economy_pod_commands(batch: Dictionary) -> Dictionary:
		submitted.append(batch)
		return {"ok": pod_ok, "code": "ok" if pod_ok else "rejected"}


class StubWorldExt extends RefCounted:
	var economy = null
	func submit_economy_pod_commands(batch: Dictionary) -> Dictionary:
		return economy.submit_economy_pod_commands(batch)


class StubCountry extends RefCounted:
	func snapshot(_handle: int) -> Dictionary:
		return {"ok": true, "country_slot": 0,
			"territory_cells": PackedInt32Array([42])}


class StubGenerator extends RefCounted:
	var economy
	var country
	func get_economy_facade():
		return economy
	func get_country_facade():
		return country


class StubController extends RefCounted:
	func get_player_country_handle() -> int:
		return 123


func _make_service(econ: StubEconomy) -> Node:
	var gen := StubGenerator.new()
	var ext := StubWorldExt.new()
	ext.economy = econ
	# service 通过 _economy._world_ext 取；替身里直接挂同名成员。
	econ._world_ext = ext
	gen.economy = econ
	gen.country = StubCountry.new()
	var s := Service.new()
	root.add_child(s)
	s.bind(gen, StubController.new(), null)
	s.configure_sites([{
		"cell": 42, "good_id": "grain", "capacity": 100000,
		"budget": 50000000, "impact_cap": 1000,
	}])
	return s


func _initialize() -> void:
	print("=== stabilization_service verify ===")
	_test_buy_path()
	_test_sell_path()
	_test_deadband()
	_test_pod_rejected_no_book_change()
	_test_save_roundtrip()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _econ(price: int, ceiling: int, stock: int) -> StubEconomy:
	var e := StubEconomy.new()
	e.prices = [price, 100]
	e.ceilings = [ceiling, 100]
	e.stocks = [stock, 100]
	e.modes = [0, 0]
	return e


func _test_buy_path() -> void:
	var e := _econ(500, 1000, 5000)
	var s := _make_service(e)
	var r: Dictionary = s.run_cycle(0)
	_eq("buy/actions", (r.get("actions", []) as Array).size(), 1)
	var action: Dictionary = (r["actions"] as Array)[0]
	_eq("buy/action", String(action.get("action", "")), "buy")
	_eq("buy/qty", int(action.get("quantity", 0)), 1000)
	# POD 字段映射：opcode 13、数量、cell、good_idx、国家句柄。
	_eq("buy/pod_count", e.submitted.size(), 1)
	var batch: Dictionary = e.submitted[0]
	_eq("buy/opcode", int((batch["opcodes"] as PackedInt32Array)[0]), 13)
	_eq("buy/qty_field", int((batch["payload0s"] as PackedInt64Array)[0]), 1000)
	_eq("buy/cell_field", int((batch["target_cells"] as PackedInt32Array)[0]), 42)
	_eq("buy/good_field", int((batch["target_countries"] as PackedInt64Array)[0]), 0)
	_eq("buy/handle_field", int((batch["target_cohorts"] as PackedInt64Array)[0]), 123)
	_eq("buy/held", int(Book.site(s.book_state(), 42, &"grain")["held"]), 1000)
	s.free()


func _test_sell_path() -> void:
	var e := _econ(980, 1000, 5000)
	var s := _make_service(e)
	# 先手工给账本塞持仓，再跑卖出。
	Book.buy(s._book, 42, &"grain", 2000, 500, 0)
	var r: Dictionary = s.run_cycle(1)
	_eq("sell/actions", (r.get("actions", []) as Array).size(), 1)
	var action: Dictionary = (r["actions"] as Array)[0]
	_eq("sell/action", String(action.get("action", "")), "sell")
	var batch: Dictionary = e.submitted[0]
	_eq("sell/opcode", int((batch["opcodes"] as PackedInt32Array)[0]), 12)
	_eq("sell/held_after", int(Book.site(s.book_state(), 42, &"grain")["held"]), 1000)
	s.free()


func _test_deadband() -> void:
	var e := _econ(700, 1000, 5000)
	var s := _make_service(e)
	var r: Dictionary = s.run_cycle(0)
	_eq("deadband/actions", (r.get("actions", []) as Array).size(), 0)
	_eq("deadband/pod", e.submitted.size(), 0)
	s.free()


func _test_pod_rejected_no_book_change() -> void:
	var e := _econ(500, 1000, 5000)
	e.pod_ok = false
	var s := _make_service(e)
	var r: Dictionary = s.run_cycle(0)
	_eq("reject/actions", (r.get("actions", []) as Array).size(), 0)
	_eq("reject/held", int(Book.site(s.book_state(), 42, &"grain")["held"]), 0)
	_ok("reject/error", (r.get("errors", []) as Array).size() > 0)
	s.free()


func _test_save_roundtrip() -> void:
	var e := _econ(500, 1000, 5000)
	var s := _make_service(e)
	s.run_cycle(0)
	var payload: Dictionary = s.export_save()
	_eq("save/schema", int(payload["schema"]), 1)
	var s2 := _make_service(_econ(700, 1000, 5000))
	var r: Dictionary = s2.import_save(payload)
	_ok("save/import_ok", bool(r.get("ok", false)))
	_eq("save/held", int(Book.site(s2.book_state(), 42, &"grain")["held"]), 1000)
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
