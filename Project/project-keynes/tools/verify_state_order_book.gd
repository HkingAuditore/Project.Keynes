extends SceneTree
## 国家订单账本自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_state_order_book.gd

const Book = preload("res://scripts/economy/orders/state_order_book.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== state_order_book verify ===")
	_test_place_due()
	_test_cancel_disable()
	_test_roundtrip()
	_test_limits()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_place_due() -> void:
	var book := Book.empty_book()
	var r: Dictionary = Book.place(book, 10, &"grain", 1000, 30, 0)
	_eq("place/ok", bool(r.get("ok", false)), true)
	_eq("place/id", int(r.get("id", -1)), 1)
	# 未到期不返回。
	_eq("due/before", Book.due(book, 29).size(), 0)
	# 到期返回一次，next_day 推进。
	_eq("due/at", Book.due(book, 30).size(), 1)
	_eq("due/next_day", int(Book.country_order(book, 1)["next_day"]), 60)
	_eq("due/again", Book.due(book, 30).size(), 0)
	_eq("due/second", Book.due(book, 60).size(), 1)
	# 记执行。
	Book.record(book, 1, 500)
	_eq("record/spent", int(Book.country_order(book, 1)["spent"]), 500)
	_eq("record/total", int(book["total_spent"]), 500)


func _test_cancel_disable() -> void:
	var book := Book.empty_book()
	Book.place(book, 10, &"grain", 1000, 30, 0)
	_ok("disable/ok", bool(Book.set_enabled(book, 1, false).get("ok", false)))
	_eq("disable/no_due", Book.due(book, 100).size(), 0)
	Book.set_enabled(book, 1, true)
	_eq("enable/due", Book.due(book, 100).size(), 1)
	_ok("cancel/ok", bool(Book.cancel(book, 1).get("ok", false)))
	_eq("cancel/missing", String(Book.cancel(book, 1).get("code", "")), "missing")


func _test_roundtrip() -> void:
	var book := Book.empty_book()
	Book.place(book, 10, &"grain", 1000, 30, 0)
	Book.due(book, 30)
	Book.record(book, 1, 500)
	var data := Book.to_dict(book)
	var restored: Dictionary = Book.from_dict(data)["book"]
	_eq("roundtrip/next_id", int(restored["next_id"]), int(book["next_id"]))
	_eq("roundtrip/next_day", int(Book.country_order(restored, 1)["next_day"]), 60)
	_eq("roundtrip/total", int(restored["total_spent"]), 500)
	var bad: Dictionary = Book.from_dict({"schema": 99})
	_eq("roundtrip/bad", String(bad.get("code", "")), "schema")


func _test_limits() -> void:
	var book := Book.empty_book()
	_eq("place/bad_cell", String(Book.place(book, -1, &"grain", 1, 30, 0).get("code", "")), "amount")
	_eq("place/bad_qty", String(Book.place(book, 1, &"grain", 0, 30, 0).get("code", "")), "amount")
	_eq("place/bad_period", String(Book.place(book, 1, &"grain", 1, 0, 0).get("code", "")), "amount")
	for i in Book.MAX_ORDERS:
		Book.place(book, i, &"grain", 1, 30, 0)
	_eq("place/full", String(Book.place(book, 99, &"grain", 1, 30, 0).get("code", "")), "full")


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
