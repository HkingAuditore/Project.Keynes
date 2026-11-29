extends SceneTree
## 凭证定价纯规则自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_equity_pricing.gd

const P = preload("res://scripts/economy/equity/equity_pricing.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== equity_pricing verify ===")
	_test_init_and_bounds()
	_test_rate_and_war()
	_test_ema()
	_test_subscribe_redeem()
	_test_never_negative()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_init_and_bounds() -> void:
	# 首次重估：asset=100000，倍数 = 100% - 风险溢价250bp = 97.5% → 97500。
	var r: Dictionary = P.revalue({"asset_value": 100000, "prev_nav": 0})
	_eq("init/nav", int(r["nav"]), 97500)
	_eq("init/reason", String(r["reason"]), "init")
	# 目标价翻倍但受 ±8% 限制。
	var r2: Dictionary = P.revalue({"asset_value": 400000, "prev_nav": 100000})
	_eq("bound/up", int(r2["nav"]), 108000)
	_eq("bound/reason", String(r2["reason"]), "bounded")
	_ok("bound/target_higher", int(r2["target"]) > int(r2["nav"]))
	# 目标价暴跌也受 -8% 限制。
	var r3: Dictionary = P.revalue({"asset_value": 1000, "prev_nav": 100000})
	_eq("bound/down", int(r3["nav"]), 92000)


func _test_rate_and_war() -> void:
	var base: Dictionary = P.revalue({"asset_value": 100000, "prev_nav": 0, "rate_bp": 400})
	var high: Dictionary = P.revalue({"asset_value": 100000, "prev_nav": 0, "rate_bp": 1000})
	_ok("rate/higher_rate_lower_nav", int(high["nav"]) < int(base["nav"]))
	var war: Dictionary = P.revalue({"asset_value": 100000, "prev_nav": 0, "war": true})
	_ok("war/lower_nav", int(war["nav"]) < int(base["nav"]))
	# 无国债：rate_bp 缺失用基准利率，与显式 400 一致。
	var missing: Dictionary = P.revalue({"asset_value": 100000, "prev_nav": 0})
	_eq("rate/default", int(missing["nav"]), int(base["nav"]))


func _test_ema() -> void:
	_eq("ema/first", P.ema(0, 1000), 1000)
	var e := P.ema(1000, 2000)
	_ok("ema/between", e > 1000 and e < 2000)
	_ok("ema/negative_clamped", P.ema(1000, -5) >= 0 and P.ema(1000, -5) <= 1000)


func _test_subscribe_redeem() -> void:
	_eq("sub/cap", P.subscribe_cap(1000000, 1000), 100000)
	_eq("sub/zero", P.subscribe_cap(0), 0)
	_eq("redeem/value", P.redeem_value(1000, 10, 500), 9500)
	_eq("redeem/no_penalty", P.redeem_value(1000, 10, 0), 10000)


func _test_never_negative() -> void:
	var r: Dictionary = P.revalue({"asset_value": 0, "prev_nav": 0})
	_ok("nonnegative/zero_asset", int(r["nav"]) >= 1)
	var r2: Dictionary = P.revalue({"asset_value": -5000, "prev_nav": 100})
	_ok("nonnegative/negative_asset", int(r2["nav"]) >= 1)
	_eq("nonnegative/redeem", P.redeem_value(-1, 10), 0)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
