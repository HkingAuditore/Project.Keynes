extends SceneTree
## 国债 AI 调度层自检：用替身 service，不需要世界、不需要原生扩展。
## 运行：Godot --headless --script res://tools/verify_bond_ai_runner.gd

const Runner = preload("res://scripts/economy/bonds/bond_ai_runner.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== bond_ai_runner verify ===")
	_test_skips_player_and_decides()
	_test_settle_and_roll()
	_test_disabled()
	_test_no_world_stays_idle()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _make_runner(service, handles: Array):
	var runner := Runner.new()
	root.add_child(runner)
	runner.bind(service, null, null)
	runner.set_handles(handles)
	return runner


func _test_skips_player_and_decides() -> void:
	var service := FakeService.new()
	# 句柄 1 是玩家（必须跳过）；2 缺钱应发行；3 有钱不借；4 冷却中。
	service.views[2] = {"day": 100, "cash": 0, "annual_base": 10_000_000,
		"debt": 0, "cap": 30_000_000, "next_issue_day": -1}
	service.views[3] = {"day": 100, "cash": 9_000_000, "annual_base": 10_000_000,
		"debt": 0, "cap": 30_000_000, "next_issue_day": -1}
	service.views[4] = {"day": 100, "cash": 0, "annual_base": 10_000_000,
		"debt": 0, "cap": 30_000_000, "next_issue_day": 200}
	var runner: Node = _make_runner(service, [1, 2, 3, 4])
	var report: Dictionary = runner.run_cycle(100)
	_eq("cycle/player_not_issued", service.issued.has(1), false)
	_ok("cycle/deficit_issued", service.issued.has(2))
	_eq("cycle/issue_amount", int(service.issued.get(2, 0)), 1_500_000)
	_ok("cycle/funded_skipped", _has_skip(report, 3, "funded"))
	_ok("cycle/cooldown_skipped", _has_skip(report, 4, "cooldown"))
	_eq("cycle/issued_count", (report["issued"] as Array).size(), 1)


func _test_settle_and_roll() -> void:
	var service := FakeService.new()
	service.settle_events[5] = [{"kind": "paid", "amount": 300}]
	service.rolled[5] = [7, 8]
	service.views[5] = {"day": 100, "cash": 5_000_000, "annual_base": 10_000_000,
		"debt": 0, "cap": 30_000_000, "next_issue_day": -1}
	var runner: Node = _make_runner(service, [5])
	var report: Dictionary = runner.run_cycle(100)
	_eq("settle/called", int(service.settle_calls.get(5, 0)), 1)
	_eq("settle/event_forwarded", (report["settled"] as Array).size(), 1)
	_eq("roll/called", int(service.roll_calls.get(5, 0)), 1)
	_eq("roll/forwarded", (report["rolled"] as Array).size(), 2)


func _test_disabled() -> void:
	var service := FakeService.new()
	service.views[2] = {"day": 100, "cash": 0, "annual_base": 10_000_000,
		"debt": 0, "cap": 30_000_000, "next_issue_day": -1}
	var runner: Node = _make_runner(service, [2])
	runner.set("enabled", false)
	var report: Dictionary = runner.run_cycle(100)
	_eq("disabled/no_issue", service.issued.size(), 0)
	_eq("disabled/no_settle", service.settle_calls.size(), 0)
	_eq("disabled/report_ok", bool(report.get("ok", false)), true)


func _test_no_world_stays_idle() -> void:
	var runner := Runner.new()
	root.add_child(runner)
	runner.bind(null, null, null)
	var report: Dictionary = runner.run_cycle(0)
	_eq("unbound/report_not_ok", bool(report.get("ok", true)), false)
	_eq("unbound/no_issue", (report["issued"] as Array).size(), 0)


func _has_skip(report: Dictionary, handle: int, reason: String) -> bool:
	for row in report.get("skipped", []):
		if int(row.get("handle", 0)) == handle and String(row.get("reason", "")) == reason:
			return true
	return false


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)


## 替身 service：只实现 runner 依赖的公开接口。
class FakeService extends RefCounted:
	var views := {}
	var issued := {}
	var settle_events := {}
	var rolled := {}
	var settle_calls := {}
	var roll_calls := {}

	func is_ready() -> bool:
		return true

	func player_handle() -> int:
		return 1

	func ai_view(handle: int) -> Dictionary:
		return views.get(handle, {}).duplicate(true)

	func issue_for(handle: int, principal: int) -> Dictionary:
		issued[handle] = principal
		return {"ok": true, "actual": principal}

	func settle_for(handle: int, _day: int) -> Dictionary:
		settle_calls[handle] = int(settle_calls.get(handle, 0)) + 1
		return {"ok": true, "events": settle_events.get(handle, [])}

	func roll_matured_for(handle: int, _day: int) -> Dictionary:
		roll_calls[handle] = int(roll_calls.get(handle, 0)) + 1
		return {"ok": true, "rolled": rolled.get(handle, [])}
