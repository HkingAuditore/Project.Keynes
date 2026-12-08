extends SceneTree
## 全国缺口清单纯规则自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_shortage_board.gd

const Board = preload("res://scripts/economy/overview/shortage_board.gd")

var _pass := 0
var _fail := 0


func _snap(shortages: Array, demand: float, stock: float, withdrawal: float) -> Dictionary:
	return {
		"ok": true, "busy": false,
		"good_ids": PackedStringArray(["grain", "wood"]),
		"shortage_q16": shortages,
		"demand_ema": [demand, demand],
		"offered_supply_ema": [0.0, 0.0],
		"realized_withdrawal_ema": [withdrawal, withdrawal],
		"stock": [stock, stock],
	}


func _initialize() -> void:
	print("=== shortage_board verify ===")
	_test_rank_and_filter()
	_test_urgent_weight()
	_test_deterministic()
	_test_limit_and_bad_input()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_rank_and_filter() -> void:
	# cell 1 缺口 0.1；cell 2 缺口 0.3（更急）。
	var cells := [
		{"cell": 1, "snapshot": _snap([6554, 0], 1000.0, 10000.0, 1000.0)},
		{"cell": 2, "snapshot": _snap([19661, 0], 1000.0, 10000.0, 1000.0)},
	]
	var rows: Array = Board.rank(cells, 10)
	_eq("rank/count", rows.size(), 2)
	_eq("rank/top_cell", int(rows[0]["cell"]), 2)
	_eq("rank/top_good", String(rows[0]["good_id"]), "grain")
	# 缺口低于 2% 的不进清单。
	var quiet := [{"cell": 3, "snapshot": _snap([327, 0], 1000.0, 10000.0, 1000.0)}]
	_eq("rank/filter_low", Board.rank(quiet, 10).size(), 0)


func _test_urgent_weight() -> void:
	# 同样缺口，覆盖天数少的（库存少）应更紧急。
	var ample := {"cell": 1, "snapshot": _snap([6554, 0], 1000.0, 100000.0, 100.0)}
	var scarce := {"cell": 2, "snapshot": _snap([6554, 0], 1000.0, 100.0, 100.0)}
	var rows: Array = Board.rank([ample, scarce], 10)
	_eq("urgent/top_is_scarce", int(rows[0]["cell"]), 2)
	_ok("urgent/cover_days", float(rows[1]["cover_days"]) > float(rows[0]["cover_days"]))


func _test_deterministic() -> void:
	var cells := [
		{"cell": 5, "snapshot": _snap([6554, 0], 1000.0, 10000.0, 1000.0)},
		{"cell": 2, "snapshot": _snap([6554, 0], 1000.0, 10000.0, 1000.0)},
	]
	var a: Array = Board.rank(cells, 10)
	var b: Array = Board.rank(cells, 10)
	_eq("deterministic/same", JSON.stringify(a), JSON.stringify(b))
	_eq("deterministic/tie_by_cell", int(a[0]["cell"]), 2)


func _test_limit_and_bad_input() -> void:
	var cells := [
		{"cell": 1, "snapshot": _snap([6554, 0], 1000.0, 10000.0, 1000.0)},
		{"cell": 2, "snapshot": _snap([6554, 0], 1000.0, 10000.0, 1000.0)},
	]
	_eq("limit/one", Board.rank(cells, 1).size(), 1)
	_eq("limit/zero", Board.rank(cells, 0).size(), 0)
	var bad := [
		{"cell": -1, "snapshot": _snap([6554, 0], 1000.0, 10000.0, 1000.0)},
		{"cell": 3, "snapshot": {"ok": false}},
		"garbage",
	]
	_eq("bad/ignored", Board.rank(bad, 10).size(), 0)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
