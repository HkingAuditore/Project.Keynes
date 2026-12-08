extends SceneTree
## 平准仓账本自检 + 防套利验收：不需要世界。
## 运行：Godot --headless --script res://tools/verify_stabilization_book.gd

const Book = preload("res://scripts/economy/stabilization/stabilization_book.gd")
const Rule = preload("res://scripts/economy/stabilization/stabilization_rule.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== stabilization_book verify ===")
	_test_budget_reset()
	_test_buy_sell()
	_test_over_budget()
	_test_decay()
	_test_roundtrip()
	_test_no_arbitrage_100_days()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_budget_reset() -> void:
	var book := Book.empty_book()
	Book.reset_budget(book, 3, &"grain", 10, 1000)
	_eq("budget/day10", int(Book.site(book, 3, &"grain")["budget"]), 1000)
	var cost: Dictionary = Book.buy(book, 3, &"grain", 100, 5, 10)
	_ok("budget/buy_ok", bool(cost.get("ok", false)))
	_eq("budget/spent", int(Book.site(book, 3, &"grain")["spent"]), 500)
	# 同日再买，预算不重置。
	Book.buy(book, 3, &"grain", 100, 5, 10)
	_eq("budget/same_day", int(Book.site(book, 3, &"grain")["spent"]), 1000)
	# 次日重置。
	Book.reset_budget(book, 3, &"grain", 11, 1000)
	_eq("budget/next_day", int(Book.site(book, 3, &"grain")["spent"]), 0)


func _test_buy_sell() -> void:
	var book := Book.empty_book()
	Book.buy(book, 3, &"grain", 500, 10, 0)
	_eq("trade/held", int(Book.site(book, 3, &"grain")["held"]), 500)
	var sold: Dictionary = Book.sell(book, 3, &"grain", 200, 9, 0)
	_ok("trade/sell_ok", bool(sold.get("ok", false)))
	_eq("trade/held_after", int(Book.site(book, 3, &"grain")["held"]), 300)
	_eq("trade/cash_in", int((book["totals"] as Dictionary)["cash_in"]), 1800)
	_eq("trade/cash_out", int((book["totals"] as Dictionary)["cash_out"]), 5000)
	_eq("trade/net_spend", int((book["totals"] as Dictionary)["net_spend"]), 3200)


func _test_over_budget() -> void:
	var book := Book.empty_book()
	Book.reset_budget(book, 3, &"grain", 0, 100)
	var r: Dictionary = Book.buy(book, 3, &"grain", 100, 5, 0)
	_eq("budget/reject", String(r.get("code", "")), "budget")
	_eq("budget/no_change", int(Book.site(book, 3, &"grain")["held"]), 0)
	var over: Dictionary = Book.sell(book, 3, &"grain", 10, 5, 0)
	_eq("held/reject", String(over.get("code", "")), "held")


func _test_decay() -> void:
	var book := Book.empty_book()
	Book.buy(book, 3, &"grain", 1000, 10, 0)
	var loss := Book.decay(book, 3, &"grain", 1, 100)
	_eq("decay/loss", loss, 10)
	_eq("decay/held", int(Book.site(book, 3, &"grain")["held"]), 990)
	_eq("decay/total", int(Book.site(book, 3, &"grain")["decayed"]), 10)


func _test_roundtrip() -> void:
	var book := Book.empty_book()
	Book.buy(book, 3, &"grain", 500, 10, 0)
	Book.sell(book, 3, &"grain", 100, 9, 0)
	var data := Book.to_dict(book)
	var restored: Dictionary = Book.from_dict(data)["book"]
	_eq("roundtrip/held", int(Book.site(restored, 3, &"grain")["held"]),
		int(Book.site(book, 3, &"grain")["held"]))
	_eq("roundtrip/net", int((restored["totals"] as Dictionary)["net_spend"]),
		int((book["totals"] as Dictionary)["net_spend"]))
	var bad: Dictionary = Book.from_dict({"schema": 99})
	_eq("roundtrip/bad_schema", String(bad.get("code", "")), "schema")


## 防套利验收：连续 100 日在同一价格带内按规则买卖，净资产不得增加。
## 平准仓的目标本来就是稳定价格而非盈利，所以要求净支出 >= 库存价值（不赚）。
func _test_no_arbitrage_100_days() -> void:
	var book := Book.empty_book()
	var price := 1000
	var ceiling := 1000
	var prices := {"grain": price}
	# 先在低位建仓（价格 500），此时买入。
	for day in 100:
		Book.reset_budget(book, 3, &"grain", day, 50_000_000)
		# 让价格在小范围波动，但始终低于买点或处于死区，不会高价卖出。
		var p := 500 + (day % 3) * 10
		prices["grain"] = p
		var view := {
			"price": p, "ceiling": ceiling, "stock": 10000,
			"held": int(Book.site(book, 3, &"grain")["held"]),
			"capacity": 100000, "budget_left": 50_000_000,
			"impact_cap": 500, "storable": true,
		}
		var decision := Rule.decide(view)
		if String(decision.get("action", "")) == "buy":
			Book.buy(book, 3, &"grain", int(decision["quantity"]),
				int(decision["unit_price"]), day)
	var assets := Book.net_assets(book, prices)
	# 只买不卖 → 净资产 = 库存价值 − 支出，因滑点为负；绝不为正。
	_ok("no_arb/buy_only_nonpositive", assets <= 0)
	print("  buy-only 100d net_assets=%d" % assets)

	# 第二个场景：同一价格下 100 次来回买卖，验证滑点让每次来回都亏，
	# 不存在「同价刷单净赚」的套利路径。低买高卖的合理收益不属于套利。
	var book2 := Book.empty_book()
	var p := 1000
	prices["grain"] = p
	var buy_unit := Rule._buy_unit_price(p, 1000)
	var sell_unit := Rule._sell_unit_price(p, 1000)
	for day in 100:
		Book.buy(book2, 3, &"grain", 100, buy_unit, day)
		Book.sell(book2, 3, &"grain", 100, sell_unit, day)
	var assets2 := Book.net_assets(book2, prices)
	_ok("no_arb/same_price_roundtrip_loses", assets2 < 0)
	print("  same-price 100 roundtrips net_assets=%d (buy=%d sell=%d)" % [
		assets2, buy_unit, sell_unit])


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
