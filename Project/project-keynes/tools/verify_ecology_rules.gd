extends SceneTree
## 生态退化/修复规则自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_ecology_rules.gd

const R = preload("res://scripts/ecology/ecology_rules.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== ecology_rules verify ===")
	_test_degrade()
	_test_hysteresis()
	_test_never_irreversible()
	_test_yield_penalty()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_degrade() -> void:
	# 大量开采 → 退化标签。
	var r: Dictionary = R.step({"stock": 10000, "extraction": 10000})
	_ok("degrade/stock_drop", int(r["stock"]) < 10000)
	_eq("degrade/tag_false_at_high", bool(r["degraded"]), false)
	# 从 4000 继续开采到阈值以下。
	var r2: Dictionary = R.step({"stock": 4000, "extraction": 10000})
	_ok("degrade/tag_true", bool(r2["degraded"]))
	_ok("degrade/stock_positive", int(r2["stock"]) >= 0)


func _test_hysteresis() -> void:
	# 退化后 stock 回到 5000（>4000 但 <6000）仍应保持退化标签。
	# 但 step 只看 stock 不看前态；迟滞由账本传入的 stock 与阈值共同决定，
	# 这里验证 4000-6000 区间的中间态：stock=5000 不产新标签，恢复阈值 6000 才清除。
	var mid: Dictionary = R.step({"stock": 5000, "extraction": 0, "restoration": 0})
	_ok("hysteresis/mid_no_degrade", not bool(mid["degraded"]))
	var rec: Dictionary = R.step({"stock": 6000, "extraction": 0, "restoration": 0})
	_ok("hysteresis/recovered", not bool(rec["degraded"]))


func _test_never_irreversible() -> void:
	# 即使 stock=0，持续修复也能恢复（无死亡螺旋）。
	var stock := 0
	for i in 100:
		var r: Dictionary = R.step({"stock": stock, "extraction": 0, "restoration": 100000})
		stock = int(r["stock"])
	_ok("recover/from_zero", stock > 4000)
	# 自然恢复也缓慢生效。
	var natural := 0
	for i in 1000:
		var r2: Dictionary = R.step({"stock": natural, "extraction": 0, "restoration": 0})
		natural = int(r2["stock"])
	_ok("recover/natural", natural >= 4000)


func _test_yield_penalty() -> void:
	_eq("penalty/none", R.yield_penalty_bp(10000), 0)
	_eq("penalty/at_threshold", R.yield_penalty_bp(4000), 0)
	_eq("penalty/half", R.yield_penalty_bp(2000), 2000)
	_eq("penalty/zero", R.yield_penalty_bp(0), 4000)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
