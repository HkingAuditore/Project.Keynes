extends SceneTree
## 凭证服务层自检：替身门面，不需要世界。
## 运行：Godot --headless --script res://tools/verify_equity_service.gd

const Service = preload("res://scripts/economy/equity/equity_service.gd")

var _pass := 0
var _fail := 0


class StubWorldExt extends RefCounted:
	var submitted: Array = []
	func submit_economy_pod_commands(batch: Dictionary) -> Dictionary:
		submitted.append(batch)
		return {"ok": true, "code": "ok"}


class StubEconomy extends RefCounted:
	var _world_ext = null
	var family_asset := 100000
	func good_ids() -> PackedStringArray:
		return PackedStringArray(["grain"])
	func family_cell_snapshot(_cell: int, _off: int, _lim: int) -> Dictionary:
		return {"ok": true, "family_handles": PackedInt64Array([9001, 9002])}
	func family_snapshot(_h: int) -> Dictionary:
		return {"ok": true, "cash_claim": family_asset / 2,
			"productive_asset_value": family_asset / 3,
			"building_asset_value": family_asset / 6}
	func submit_economy_pod_commands(batch: Dictionary) -> Dictionary:
		return _world_ext.submit_economy_pod_commands(batch)


class StubCountry extends RefCounted:
	func snapshot(_h: int) -> Dictionary:
		return {"ok": true, "territory_cells": PackedInt32Array([5])}


class StubGenerator extends RefCounted:
	var econ
	func get_economy_facade():
		return econ
	func get_country_facade():
		return StubCountry.new()


class StubController extends RefCounted:
	func get_player_country_handle() -> int:
		return 77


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
	print("=== equity_service verify ===")
	_test_register_and_revalue()
	_test_subscribe_redeem_pod()
	_test_dividend()
	_test_no_rate_reader()
	_test_save_roundtrip()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_register_and_revalue() -> void:
	var s := _make_service()
	_eq("register/count", (s.status()["symbols"] as Array).size(), 2)
	var r: Dictionary = s.run_cycle(0)
	_ok("revalue/has_symbol", (r["revalued"] as Array).size() >= 1)
	_ok("revalue/nav_positive", int((s.status()["symbols"] as Array)[0]["nav"]) > 0)
	s.free()


func _test_subscribe_redeem_pod() -> void:
	var s := _make_service()
	s.run_cycle(0)
	var seq0 := int(s._sequence)
	var sub: Dictionary = s.subscribe("fam0", 10)
	_ok("sub/ok", bool(sub.get("ok", false)))
	_ok("sub/pod", int(sub.get("cost", 0)) > 0)
	_eq("sub/shares", int((s.status()["symbols"] as Array)[0]["shares_held"]), 10)
	_ok("sub/seq", int(s._sequence) > seq0)
	var red: Dictionary = s.redeem("fam0", 4)
	_ok("red/ok", bool(red.get("ok", false)))
	_eq("red/shares", int((s.status()["symbols"] as Array)[0]["shares_held"]), 6)
	# POD opcode：认购 1、赎回 9。
	var ext: StubWorldExt = s._economy._world_ext
	_eq("pod/count", ext.submitted.size(), 2)
	_eq("pod/sub_opcode", int(((ext.submitted[0] as Dictionary)["opcodes"] as PackedInt32Array)[0]), 1)
	_eq("pod/red_opcode", int(((ext.submitted[1] as Dictionary)["opcodes"] as PackedInt32Array)[0]), 9)
	s.free()


func _test_dividend() -> void:
	var s := _make_service()
	s.run_cycle(0)
	s.subscribe("fam0", 10)
	var d: Dictionary = s.pay_dividend("fam0", 100)
	_eq("div/total", int(d["total"]), 1000)
	_eq("div/book_total", int(s.status()["total_dividends"]), 1000)
	s.free()


func _test_no_rate_reader() -> void:
	var s := _make_service()
	# 无国债：rate_reader 无效，定价用基准利率，不报错。
	var r: Dictionary = s.run_cycle(0)
	_eq("no_rate/ok", bool(r.get("ok", false)), true)
	s.free()


func _test_save_roundtrip() -> void:
	var s := _make_service()
	s.run_cycle(0)
	s.subscribe("fam0", 10)
	var payload: Dictionary = s.export_save()
	_eq("save/schema", int(payload["schema"]), 1)
	var s2 := _make_service()
	_ok("save/import", bool(s2.import_save(payload).get("ok", false)))
	_eq("save/shares", int((s2.status()["symbols"] as Array)[0]["shares_held"]), 10)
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
