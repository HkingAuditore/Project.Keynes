extends SceneTree
## 国债 AI 决策自检：纯规则，不需要世界、不需要原生扩展。
## 运行：Godot --headless --script res://tools/verify_bond_ai.gd

const Ai = preload("res://scripts/economy/bonds/bond_ai.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== bond_ai verify ===")
	_test_warming_up()
	_test_funded()
	_test_deficit()
	_test_cap()
	_test_cooldown()
	_test_floor_and_room()
	_test_deterministic()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _view(day: int, cash: int, base: int, debt: int, cap: int,
		next_day: int = -1) -> Dictionary:
	return {
		"day": day, "cash": cash, "annual_base": base,
		"debt": debt, "cap": cap, "next_issue_day": next_day,
	}


func _test_warming_up() -> void:
	var r := Ai.decide(_view(0, 0, 0, 0, 0))
	_eq("warm/reason", String(r.get("reason", "")), "warming_up")
	_eq("warm/action", String(r.get("action", "")), "none")
	_eq("warm/principal", int(r.get("principal", -1)), 0)


func _test_funded() -> void:
	# 现金 = 年财政收入的一半（阈值 5000bp）；刚达标，不借。
	var r := Ai.decide(_view(10, 500_000, 1_000_000, 0, 3_000_000))
	_eq("funded/reason", String(r.get("reason", "")), "funded")
	_eq("funded/action", String(r.get("action", "")), "none")
	# 略低于阈值，才进入缺钱分支。
	var r2 := Ai.decide(_view(10, 499_999, 1_000_000, 0, 3_000_000))
	_eq("funded/just_below", String(r2.get("reason", "")), "deficit")


func _test_deficit() -> void:
	# 年财政收入 1,000,000；目标 15% = 150,000，高于最低发行额 500,000，
	# 所以应被下限抬到 500,000。
	var r := Ai.decide(_view(10, 100, 1_000_000, 0, 3_000_000))
	_eq("deficit/reason", String(r.get("reason", "")), "deficit")
	_eq("deficit/action", String(r.get("action", "")), "issue")
	_eq("deficit/principal_floor", int(r.get("principal", 0)), 500_000)
	# 大体量财政时按目标比例发行。
	var r2 := Ai.decide(_view(10, 100, 10_000_000, 0, 30_000_000))
	_eq("deficit/principal_target", int(r2.get("principal", 0)), 1_500_000)


func _test_cap() -> void:
	var r := Ai.decide(_view(10, 0, 1_000_000, 3_000_000, 3_000_000))
	_eq("cap/reason", String(r.get("reason", "")), "at_cap")
	_eq("cap/action", String(r.get("action", "")), "none")
	var r2 := Ai.decide(_view(10, 0, 1_000_000, 3_000_001, 3_000_000))
	_eq("cap/over", String(r2.get("reason", "")), "at_cap")


func _test_cooldown() -> void:
	var r := Ai.decide(_view(50, 0, 1_000_000, 0, 3_000_000, 90))
	_eq("cooldown/reason", String(r.get("reason", "")), "cooldown")
	_eq("cooldown/action", String(r.get("action", "")), "none")
	var r2 := Ai.decide(_view(90, 0, 1_000_000, 0, 3_000_000, 90))
	_eq("cooldown/elapsed", String(r2.get("reason", "")), "deficit")


func _test_floor_and_room() -> void:
	# 剩余额度 300,000 低于最小发行额 500,000：不借，不能把下限抬过上限。
	var r := Ai.decide(_view(10, 0, 1_000_000, 2_700_000, 3_000_000))
	_eq("room/reason", String(r.get("reason", "")), "no_room")
	_eq("room/action", String(r.get("action", "")), "none")
	_eq("room/principal", int(r.get("principal", -1)), 0)
	# 剩余额度刚好等于最小发行额：可以借。
	var r2 := Ai.decide(_view(10, 0, 1_000_000, 2_500_000, 3_000_000))
	_eq("room/at_floor", String(r2.get("reason", "")), "deficit")
	_eq("room/at_floor_principal", int(r2.get("principal", 0)), 500_000)


func _test_deterministic() -> void:
	var view := _view(77, 12_345, 9_876_543, 200_000, 4_000_000, 60)
	var a := Ai.decide(view)
	var b := Ai.decide(view)
	_ok("deterministic", JSON.stringify(a) == JSON.stringify(b))


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
