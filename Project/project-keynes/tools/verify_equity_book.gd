extends SceneTree
## 凭证账本自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_equity_book.gd

const Book = preload("res://scripts/economy/equity/equity_book.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== equity_book verify ===")
	_test_register_limit()
	_test_subscribe_redeem()
	_test_revalue_bound()
	_test_dividend_conservation()
	_test_roundtrip()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_register_limit() -> void:
	var book := Book.empty_book()
	for i in Book.MAX_SYMBOLS:
		_ok("register/%d" % i, bool(Book.register(book, "s%d" % i, 100 + i, 0).get("ok", false)))
	_eq("register/full", String(Book.register(book, "extra", 999, 0).get("code", "")), "full")


func _test_subscribe_redeem() -> void:
	var book := Book.empty_book()
	Book.register(book, "s0", 100, 0)
	# 首次 NAV 用 asset=0 注册，先重估出一个正 NAV。
	Book.revalue(book, "s0", 100000, 0, 400, false)
	var nav := int(Book.symbol(book, "s0")["nav"])
	var r: Dictionary = Book.subscribe(book, "s0", 7, 10)
	_eq("sub/cost", int(r["cost"]), nav * 10)
	_eq("sub/shares", Book.shares_of(book, "s0", 7), 10)
	# 赎回一半，折价 5%。
	var red: Dictionary = Book.redeem(book, "s0", 7, 5)
	_eq("redeem/value", int(red["value"]), nav * 5 * 9500 / 10000)
	_eq("redeem/remaining", Book.shares_of(book, "s0", 7), 5)
	_eq("redeem/over", String(Book.redeem(book, "s0", 7, 100).get("code", "")), "shares")


func _test_revalue_bound() -> void:
	var book := Book.empty_book()
	Book.register(book, "s0", 100, 0)
	Book.revalue(book, "s0", 100000, 0, 400, false)
	var nav0 := int(Book.symbol(book, "s0")["nav"])
	# 5 日内重估无效（idle）。
	var idle: Dictionary = Book.revalue(book, "s0", 999999, 3, 400, false)
	_eq("revalue/idle", String(idle.get("code", "")), "idle")
	_eq("revalue/idle_nav", int(Book.symbol(book, "s0")["nav"]), nav0)
	# 第 5 日重估，涨幅有界。
	var r: Dictionary = Book.revalue(book, "s0", 999999, 5, 400, false)
	_ok("revalue/ok", bool(r.get("ok", false)))
	_ok("revalue/bounded_up", int(Book.symbol(book, "s0")["nav"]) <= nav0 * 10800 / 10000)


func _test_dividend_conservation() -> void:
	var book := Book.empty_book()
	Book.register(book, "s0", 100, 0)
	Book.revalue(book, "s0", 100000, 0, 400, false)
	Book.subscribe(book, "s0", 7, 10)
	Book.subscribe(book, "s0", 8, 20)
	var d: Dictionary = Book.dividend(book, "s0", 100, 30)
	_eq("div/total", int(d["total"]), 3000)
	_eq("div/sum_matches", int(book["total_dividends"]), 10 * 100 + 20 * 100)
	# 分红总额 = 每股 × 总份额，守恒（不造钱，账本只记录）。
	var total_shares := Book.shares_of(book, "s0", 7) + Book.shares_of(book, "s0", 8)
	_eq("div/conserved", int(d["total"]), total_shares * 100)


func _test_roundtrip() -> void:
	var book := Book.empty_book()
	Book.register(book, "s0", 100, 0)
	Book.subscribe(book, "s0", 7, 10)
	var data := Book.to_dict(book)
	var restored: Dictionary = Book.from_dict(data)["book"]
	_eq("roundtrip/shares", Book.shares_of(restored, "s0", 7), 10)
	_eq("roundtrip/symbols", (restored["symbols"] as Dictionary).size(), 1)
	var bad: Dictionary = Book.from_dict({"schema": 99})
	_eq("roundtrip/bad", String(bad.get("code", "")), "schema")


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
