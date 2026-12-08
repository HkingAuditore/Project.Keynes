extends SceneTree
## 平准仓纯规则自检：不需要世界、不需要原生扩展。
## 运行：Godot --headless --script res://tools/verify_stabilization_rule.gd

const Rule = preload("res://scripts/economy/stabilization/stabilization_rule.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== stabilization_rule verify ===")
	_test_deadband()
	_test_buy()
	_test_sell()
	_test_not_storable()
	_test_buy_constraints()
	_test_spread_is_lossy()
	_test_decay()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _view(price: int, ceiling: int, stock: int, held: int,
		capacity: int, budget: int, impact: int, storable: bool = true) -> Dictionary:
	return {
		"price": price, "ceiling": ceiling, "stock": stock, "held": held,
		"capacity": capacity, "budget_left": budget, "impact_cap": impact,
		"storable": storable,
	}


func _test_deadband() -> void:
	# ceiling=1000 → 买点 600、卖点 950。700 处于死区。
	var r := Rule.decide(_view(700, 1000, 500, 0, 1000, 100000, 500))
	_eq("deadband/action", String(r.get("action", "")), "none")
	_eq("deadband/reason", String(r.get("reason", "")), "deadband")


func _test_buy() -> void:
	var r := Rule.decide(_view(500, 1000, 500, 0, 1000, 100000, 500))
	_eq("buy/action", String(r.get("action", "")), "buy")
	_eq("buy/reason", String(r.get("reason", "")), "cheap")
	_eq("buy/quantity", int(r.get("quantity", 0)), 500)
	_ok("buy/unit_above_price", int(r.get("unit_price", 0)) > 500)
	_ok("buy/unit_within_impact", int(r.get("unit_price", 0)) <= 1020)


func _test_sell() -> void:
	var r := Rule.decide(_view(980, 1000, 500, 300, 1000, 100000, 500))
	_eq("sell/action", String(r.get("action", "")), "sell")
	_eq("sell/reason", String(r.get("reason", "")), "dear")
	_eq("sell/quantity", int(r.get("quantity", 0)), 300)
	_ok("sell/unit_below_price", int(r.get("unit_price", 0)) < 980)


func _test_not_storable() -> void:
	var r := Rule.decide(_view(500, 1000, 500, 0, 1000, 100000, 500, false))
	_eq("flow/action", String(r.get("action", "")), "none")
	_eq("flow/reason", String(r.get("reason", "")), "not_storable")


func _test_buy_constraints() -> void:
	# 持仓已满 → 不买。
	var full := Rule.decide(_view(500, 1000, 500, 1000, 1000, 100000, 500))
	_eq("buy/full", String(full.get("reason", "")), "full_or_capped")
	# 冲击上限更小 → 受冲击限制。
	var capped := Rule.decide(_view(500, 1000, 500, 0, 1000, 100000, 100))
	_eq("buy/impact_quantity", int(capped.get("quantity", 0)), 100)
	# 预算不足 → 受预算限制（unit≈515，预算 1 → 10000/515≈19）。
	var poor := Rule.decide(_view(500, 1000, 500, 0, 1000, 1, 500))
	_eq("buy/poor", String(poor.get("reason", "")), "cheap")
	_ok("buy/poor_quantity_small", int(poor.get("quantity", 0)) > 0 and int(poor.get("quantity", 0)) < 500)
	# 市场库存为 0 → 不买。
	var empty := Rule.decide(_view(500, 1000, 0, 0, 1000, 100000, 500))
	_eq("buy/empty", String(empty.get("reason", "")), "full_or_capped")


func _test_spread_is_lossy() -> void:
	for price in [300, 500, 700, 900, 980]:
		_ok("spread/%d" % price, Rule.spread_is_lossy(price, 1000))
	# 同一价买价恒高于卖价（spread_is_lossy 已逐价验证）。
	# 注：卖只在 >=SELL_BP 触发，低价位无法用 decide 构造同价买卖，
	# 因此防套利用 spread_is_lossy 直接断言，不在这里重复。


func _test_decay() -> void:
	_eq("decay/zero_days", Rule.decay(1000, 0, 100), 1000)
	_eq("decay/one_day", Rule.decay(1000, 1, 100), 990)
	_eq("decay/two_days", Rule.decay(1000, 2, 100), 980)
	_eq("decay/full_rate", Rule.decay(1000, 1, 10000), 0)
	_eq("decay/never_negative", Rule.decay(1, 100, 100), 0)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
