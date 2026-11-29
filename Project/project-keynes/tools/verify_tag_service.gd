extends SceneTree
## 派生标签服务层自检：替身门面，不需要世界、不需要原生扩展。
## 运行：Godot --headless --script res://tools/verify_tag_service.gd

const Service = preload("res://scripts/economy/tags/country_tag_service.gd")

var _pass := 0
var _fail := 0


class StubEconomy extends RefCounted:
	var overview_ok := true
	var sector_units: Array = [5000, 0, 0, 0, 0, 5000]
	var income := 1000
	var debt_income := 0
	var shares: Array = []
	var cell_ok := true
	func country_economy_overview(_h: int, view: String, _c: int, _f: int, _o: int, _l: int) -> Dictionary:
		if not overview_ok:
			return {"ok": false}
		return {"ok": true, "busy": false, "sector_units": sector_units,
			"output_per_day": 10000, "income_per_day": income,
			"expense_per_day": 800, "net_trade_bp": 100, "trade_open_bp": 0}
	func market_cell_snapshot(_cell: int) -> Dictionary:
		return {"ok": cell_ok, "shortage_q16": [60000, 20000]}


class StubCountry extends RefCounted:
	func fiscal_snapshot(_h: int) -> Dictionary:
		return {"ok": true}
	func treasury_snapshot(_h: int) -> Dictionary:
		return {"ok": true, "cash": 100000}
	func snapshot(_h: int) -> Dictionary:
		return {"ok": true, "cell": 0, "territory_cells": PackedInt32Array([0, 1, 2])}
	func cell_summary(_cell: int) -> Dictionary:
		return {"ok": true, "industry_belt": ""}


class StubGenerator extends RefCounted:
	var economy
	var country
	func get_economy_facade():
		return economy
	func get_country_facade():
		return country
	func get_gameplay_start_context() -> Dictionary:
		return {"country_starts": [{"cell": 0}, {"cell": 1}]}


func _make_service(econ: StubEconomy) -> Node:
	var gen := StubGenerator.new()
	gen.economy = econ
	gen.country = StubCountry.new()
	var s := Service.new()
	root.add_child(s)
	s.bind(gen, null)
	s.set_handles([101, 102])
	return s


func _has(tags: PackedStringArray, tag: String) -> bool:
	for t in tags:
		if String(t) == tag:
			return true
	return false


func _initialize() -> void:
	print("=== tag_service verify ===")
	_test_refresh_and_cache()
	_test_debt_reader_optional()
	_test_unavailable_is_safe()
	_test_zero_save_surface()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_refresh_and_cache() -> void:
	var econ := StubEconomy.new()
	var s := _make_service(econ)
	var r: Dictionary = s.refresh()
	_eq("refresh/countries", int(r.get("countries", -1)), 2)
	_eq("refresh/version", int(s.tags_version()), 1)
	_ok("refresh/agri_tag", s.has_country_tag(101, &"country.agricultural"))
	_eq("refresh/cell_count", int(s.status().get("cells", -1)), 3)
	_ok("refresh/ecostress", s.has_cell_tag(0, &"cell.ecological_stress"))
	# 缓存稳定：同 version 重查结果不变。
	var before: PackedStringArray = s.country_tags(101)
	s.refresh()
	_eq("cache/version_grows", int(s.tags_version()), 2)
	_eq("cache/tags_stable", str(before), str(s.country_tags(101)))
	s.free()


func _test_debt_reader_optional() -> void:
	var econ := StubEconomy.new()
	econ.sector_units = []
	var s := _make_service(econ)
	# 无债务读取器：不产 fiscal.high_debt。
	s.refresh()
	_ok("debt/no_reader", not s.has_country_tag(101, &"fiscal.high_debt"))
	# 注入读取器后刷新：产出高负债标签（250000/(1000*360)=69%）。
	s.set_debt_reader(func(_h: int) -> int: return 250000)
	s.refresh()
	_ok("debt/with_reader", s.has_country_tag(101, &"fiscal.high_debt"))
	s.free()


func _test_unavailable_is_safe() -> void:
	var econ := StubEconomy.new()
	econ.overview_ok = false
	var s := _make_service(econ)
	var r: Dictionary = s.refresh()
	_eq("unavail/countries", int(r.get("countries", -1)), 0)
	_eq("unavail/no_tags", s.country_tags(101).size(), 0)
	s.free()


func _test_zero_save_surface() -> void:
	var s := Service.new()
	root.add_child(s)
	# 零存档段：没有 export_save/import_save 方法。
	_ok("zero_save/no_export", not s.has_method("export_save"))
	_ok("zero_save/no_import", not s.has_method("import_save"))
	s.free()


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
