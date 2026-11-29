extends SceneTree
## 国债账本自检（不依赖原生扩展、不依赖世界）：
##
##   godot --headless --path Project/project-keynes \
##       --script res://tools/verify_bond_book.gd

const Ledger = preload("res://scripts/economy/bonds/bond_ledger.gd")
const Book = preload("res://scripts/economy/bonds/bond_book.gd")

const GDP := 1_000_000_000
const DAY := 90

var _total := 0
var _fail := 0


func _initialize() -> void:
	_test_issue_basic()
	_test_issue_rejects()
	_test_settle_pays()
	_test_settle_miss_then_default()
	_test_settle_catch_up_is_bounded()
	_test_repay()
	_test_roundtrip()
	_test_rejects_bad_payload()

	print("")
	if _fail == 0:
		print("%d / %d 通过" % [_total, _total])
	else:
		print("%d / %d 通过，%d 失败" % [_total - _fail, _total, _fail])
	quit(0 if _fail == 0 else 1)


func _test_issue_basic() -> void:
	var book := Book.empty_book()
	var result: Dictionary = Book.issue(book, 0, 100_000_000, 0, GDP)
	_ok("issue/ok", bool(result["ok"]))
	var tranche: Dictionary = result["tranche"]
	_eq("issue/id", int(tranche["id"]), 1)
	_eq("issue/coupon", int(tranche["coupon_bp"]), Ledger.coupon_bp(0, GDP))
	_eq("issue/next_due", int(tranche["next_due_day"]), DAY)
	_eq("issue/end", int(tranche["end_day"]), 360)
	_eq("issue/outstanding", Book.outstanding(Book.country(book, 0)), 100_000_000)
	_eq("issue/transfers", result["transfers"].size(), 1)
	_eq("issue/transfer_amount", int(result["transfers"][0]["amount"]), 100_000_000)
	_eq("issue/transfer_dir", String(result["transfers"][0]["direction"]),
		"cohort_to_treasury")

	# 第二笔：id 递增，票息随债务上升
	var second: Dictionary = Book.issue(book, 0, 50_000_000, 10, GDP)
	_eq("issue/second_id", int(second["tranche"]["id"]), 2)
	_ok("issue/coupon_rises",
		int(second["tranche"]["coupon_bp"]) > int(tranche["coupon_bp"]))
	_eq("issue/next_due_min", Book.next_due_day(Book.country(book, 0)), DAY)


func _test_issue_rejects() -> void:
	var book := Book.empty_book()
	_eq("issue/zero", String(Book.issue(book, 0, 0, 0, GDP)["code"]), "amount")
	_eq("issue/negative", String(Book.issue(book, 0, -5, 0, GDP)["code"]), "amount")
	var cap := Ledger.debt_cap(GDP)
	_eq("issue/cap", String(Book.issue(book, 0, cap + 1, 0, GDP)["code"]), "cap")
	_ok("issue/cap_at_limit", bool(Book.issue(book, 0, cap, 0, GDP)["ok"]))
	# 上限已用满后不能再发
	_eq("issue/cap_after_full", String(Book.issue(book, 0, 1, 0, GDP)["code"]), "cap")

	# 笔数上限
	var many := Book.empty_book()
	var ok_count := 0
	for i in Book.MAX_TRANCHES_PER_COUNTRY:
		if bool(Book.issue(many, 3, 1_000_000, 0, GDP)["ok"]):
			ok_count += 1
	_eq("issue/tranche_limit_count", ok_count, Book.MAX_TRANCHES_PER_COUNTRY)
	_eq("issue/tranche_limit_code",
		String(Book.issue(many, 3, 1_000_000, 0, GDP)["code"]), "tranche_limit")


func _test_settle_pays() -> void:
	var book := Book.empty_book()
	Book.issue(book, 0, 100_000_000, 0, GDP)
	var state := Book.country(book, 0)
	var coupon := int(state["tranches"][0]["coupon_bp"])
	var due := Ledger.period_interest(100_000_000, coupon)
	var cash := due * 3
	var report: Dictionary = Book.settle(book, 0, DAY, cash)
	_eq("settle/events", report["events"].size(), 1)
	_eq("settle/kind", String(report["events"][0]["kind"]), "paid")
	_eq("settle/paid", int(report["events"][0]["amount"]), due)
	_eq("settle/cash", int(report["cash"]), cash - due)
	_eq("settle/next_due", int(state["tranches"][0]["next_due_day"]), DAY * 2)
	_eq("settle/coupon_paid", int(state["tranches"][0]["coupon_paid"]), due)
	_eq("settle/transfer_dir", String(report["transfers"][0]["direction"]),
		"treasury_to_cohort")
	# 未到期不重复结算
	var again: Dictionary = Book.settle(book, 0, DAY, cash)
	_eq("settle/idempotent", again["events"].size(), 0)
	_eq("settle/idempotent_cash", int(again["cash"]), cash)


func _test_settle_miss_then_default() -> void:
	var book := Book.empty_book()
	Book.issue(book, 0, 100_000_000, 0, GDP)
	var state := Book.country(book, 0)
	var first: Dictionary = Book.settle(book, 0, DAY, 0)
	_eq("miss/kind", String(first["events"][0]["kind"]), "miss")
	_eq("miss/count", int(state["misses"]), 1)
	_eq("miss/transfers", first["transfers"].size(), 0)
	var before := int(state["tranches"][0]["coupon_bp"])
	var second: Dictionary = Book.settle(book, 0, DAY * 2, 0)
	_eq("default/kind", String(second["events"][0]["kind"]), "default")
	_eq("default/count", int(state["defaults"]), 1)
	_eq("default/coupon_raised", int(state["tranches"][0]["coupon_bp"]), before + 500)
	# 补齐后 miss 归零
	var due := Ledger.period_interest(100_000_000,
		int(state["tranches"][0]["coupon_bp"]))
	var third: Dictionary = Book.settle(book, 0, DAY * 3, due)
	_eq("default/recover_kind", String(third["events"][0]["kind"]), "paid")
	_eq("default/recover_misses", int(state["misses"]), 0)


func _test_settle_catch_up_is_bounded() -> void:
	var book := Book.empty_book()
	Book.issue(book, 0, 100_000_000, 0, GDP)
	var state := Book.country(book, 0)
	var report: Dictionary = Book.settle(book, 0, DAY * 40, 10 ** 12)
	_eq("catchup/events_capped", report["events"].size(), 8)
	_ok("catchup/still_due", Book.next_due_day(state) <= DAY * 40)
	var second: Dictionary = Book.settle(book, 0, DAY * 40, 10 ** 12)
	_ok("catchup/continues", second["events"].size() > 0)


func _test_repay() -> void:
	var book := Book.empty_book()
	Book.issue(book, 0, 100_000_000, 0, GDP)
	var state := Book.country(book, 0)
	var result: Dictionary = Book.repay(book, 0, 1, 30)
	_ok("repay/ok", bool(result["ok"]))
	_eq("repay/outstanding", Book.outstanding(state), 0)
	_eq("repay/transfer", int(result["transfers"][0]["amount"]), 100_000_000)
	_eq("repay/next_due_none", Book.next_due_day(state), -1)
	_eq("repay/missing", String(Book.repay(book, 0, 99, 30)["code"]), "tranche_missing")
	# 还清后可以重新发行，id 继续递增
	var again: Dictionary = Book.issue(book, 0, 10_000_000, 40, GDP)
	_eq("repay/reissue_id", int(again["tranche"]["id"]), 2)

	var matured_book := Book.empty_book()
	Book.issue(matured_book, 1, 10_000_000, 0, GDP, false, 0,
		Ledger.STANDARD_CAP_BP, 200)
	_eq("matured/before", Book.matured(Book.country(matured_book, 1), 199).size(), 0)
	_eq("matured/at", Book.matured(Book.country(matured_book, 1), 200).size(), 1)


func _test_roundtrip() -> void:
	var book := Book.empty_book()
	Book.issue(book, 0, 100_000_000, 0, GDP)
	Book.issue(book, 2, 50_000_000, 7, GDP, true, 2_000)
	Book.settle(book, 0, DAY, 0)

	var payload: Dictionary = Book.to_dict(book)
	_eq("save/schema", int(payload["schema"]), 1)
	var restored: Dictionary = Book.from_dict(payload)
	_ok("save/roundtrip_ok", bool(restored["ok"]))
	var a := Book.to_dict(book)
	var b := Book.to_dict(restored["book"])
	_eq("save/roundtrip_equal", JSON.stringify(a), JSON.stringify(b))
	_eq("save/slots", (b["countries"] as Dictionary).size(), 2)
	_eq("save/misses_kept",
		int((b["countries"]["0"] as Dictionary)["misses"]), 1)

	# 存档 → 结算 → 再存档，结果必须只取决于输入
	var before: Dictionary = Book.settle(restored["book"], 0, DAY * 2, 0)
	_eq("save/settle_after_restore", String(before["events"][0]["kind"]), "default")


func _test_rejects_bad_payload() -> void:
	_eq("save/bad_schema", String(Book.from_dict({"schema": 2})["code"]), "schema")
	_eq("save/bad_countries",
		String(Book.from_dict({"schema": 1, "countries": []})["code"]), "countries")
	var bad := {"schema": 1, "countries": {"0": {"next_id": 1, "misses": 0,
		"defaults": 0, "tranches": [{"id": 1, "principal": 0, "coupon_bp": 500}]}}}
	_eq("save/bad_tranche", String(Book.from_dict(bad)["code"]), "tranche_invalid")


func _ok(label: String, condition: bool) -> void:
	_total += 1
	if condition:
		return
	_fail += 1
	print("[FAIL] %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_total += 1
	if got == want:
		return
	_fail += 1
	print("[FAIL] %s: got %s, want %s" % [label, str(got), str(want)])
