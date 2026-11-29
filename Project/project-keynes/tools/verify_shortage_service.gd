extends SceneTree
## 全国缺口清单服务自检：替身门面，不需要世界。
## 运行：Godot --headless --script res://tools/verify_shortage_service.gd

const Service = preload("res://scripts/economy/overview/shortage_service.gd")

var _pass := 0
var _fail := 0


class StubEconomy extends RefCounted:
	var call_count := 0
	func market_cell_snapshot(cell: int) -> Dictionary:
		call_count += 1
		# 首格首次 pending，重试即 ok（验证服务的重试逻辑）。
		if cell == 0 and call_count == 1:
			return {"ok": false}
		return {
			"ok": true,
			"good_ids": PackedStringArray(["grain"]),
			"shortage_q16": [6554 if cell == 1 else (49152 if cell == 2 else 32768)],
			"demand_ema": [1000.0], "offered_supply_ema": [0.0],
			"realized_withdrawal_ema": [1000.0], "stock": [10000.0],
		}


class StubCountry extends RefCounted:
	func snapshot(_h: int) -> Dictionary:
		return {"ok": true, "territory_cells": PackedInt32Array([0, 1, 2])}


class StubGenerator extends RefCounted:
	var econ
	var country
	func get_economy_facade():
		return econ
	func get_country_facade():
		return country


class StubController extends RefCounted:
	func get_player_country_handle() -> int:
		return 7


func _initialize() -> void:
	print("=== shortage_service verify ===")
	var gen := StubGenerator.new()
	gen.econ = StubEconomy.new()
	gen.country = StubCountry.new()
	var s := Service.new()
	root.add_child(s)
	s.bind(gen, StubController.new(), null)
	_ok("bind/ready", s.is_ready())
	var r: Dictionary = s.refresh()
	_eq("refresh/rows", int(r.get("rows", -1)), 3)
	var list: Array = s.shortage_list()
	_eq("list/top_cell", int(list[0]["cell"]), 2)
	_ok("list/sorted", float(list[0]["urgency"]) > float(list[1]["urgency"]))
	# 零存档段。
	_ok("zero_save", not s.has_method("export_save"))
	s.free()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
