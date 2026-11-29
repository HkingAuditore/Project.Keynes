extends SceneTree
## 国债数值内核自检：用 Python 参考实现生成的向量逐项比对。
##
##   godot --headless --path Project/project-keynes \
##       --script res://tools/verify_bond_ledger.gd
##
## 进程退出码：0 = 全过，1 = 有失败。

const Ledger = preload("res://scripts/economy/bonds/bond_ledger.gd")
const VECTORS := "res://tools/bond_vectors.json"

var _total := 0
var _fail := 0


func _initialize() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(VECTORS))
	if not (parsed is Dictionary):
		push_error("无法读取向量：" + VECTORS)
		quit(1)
		return
	var data: Dictionary = parsed

	var meta: Dictionary = data.get("meta", {})
	_eq("meta/money", int(meta.get("money_scale", 0)), Ledger.MONEY)
	_eq("meta/days_per_year", int(meta.get("days_per_year", 0)), Ledger.DAYS_PER_YEAR)
	_eq("meta/period_days", int(meta.get("period_days", 0)), Ledger.PERIOD_DAYS)
	_eq("meta/default_after_misses", int(meta.get("default_after_misses", 0)),
		Ledger.DEFAULT_AFTER_MISSES)
	_eq("meta/standard_cap_bp", int(meta.get("standard_cap_bp", 0)), Ledger.STANDARD_CAP_BP)
	_eq("meta/real_cap_bp", int(meta.get("real_cap_bp", 0)), Ledger.REAL_CAP_BP)

	for item in data.get("coupon", []):
		var c: Dictionary = item
		_eq("coupon/%d@%d war=%s unrest=%d" % [
				int(c["debt"]) / 1_000_000, int(c["gdp"]) / 1_000_000,
				str(c["war"]), int(c["unrest_bp"])],
			Ledger.coupon_bp(int(c["debt"]), int(c["gdp"]), bool(c["war"]),
				int(c["unrest_bp"])),
			int(c["expected"]))

	for item in data.get("interest", []):
		var c: Dictionary = item
		var principal := int(c["principal"])
		var coupon := int(c["coupon"])
		_eq("period/%d@%d" % [principal, coupon],
			Ledger.period_interest(principal, coupon), int(c["period"]))
		_eq("annual/%d@%d" % [principal, coupon],
			Ledger.annual_interest(principal, coupon), int(c["annual"]))

	for item in data.get("cap", []):
		var c: Dictionary = item
		_eq("cap/%d@%d" % [int(c["gdp"]), int(c["cap_bp"])],
			Ledger.debt_cap(int(c["gdp"]), int(c["cap_bp"])), int(c["expected"]))

	for item in data.get("rating", []):
		var c: Dictionary = item
		_eq("rating/%d defaults=%d" % [int(c["debt"]) / 1_000_000, int(c["defaults"])],
			Ledger.rating(int(c["debt"]), int(c["gdp"]), int(c["defaults"])),
			String(c["expected"]))

	for item in data.get("issue", []):
		var c: Dictionary = item
		var got: Dictionary = Ledger.issue(
			int(c["cash"]), int(c["debt"]), int(c["principal"]), int(c["gdp"]),
			bool(c["war"]), int(c["unrest_bp"]), int(c["cap_bp"]))
		var tag := "issue/%d debt=%d" % [int(c["principal"]), int(c["debt"]) / 1_000_000]
		_eq(tag + "/code", String(got["code"]), String(c["code"]))
		_eq(tag + "/cash", int(got["cash"]), int(c["cash_after"]))
		_eq(tag + "/debt", int(got["debt"]), int(c["debt_after"]))
		var tranche: Dictionary = got.get("tranche", {})
		var coupon := int(tranche.get("coupon_bp", -1)) if not tranche.is_empty() else -1
		_eq(tag + "/coupon", coupon, int(c["coupon"]))

	for item in data.get("service", []):
		var c: Dictionary = item
		var got: Dictionary = Ledger.service(
			int(c["cash"]), int(c["misses"]), int(c["defaults"]),
			int(c["principal"]), int(c["coupon"]))
		var tag := "service/%s misses=%d defaults=%d" % [
			String(c["code"]), int(c["misses"]), int(c["defaults"])]
		_eq(tag + "/code", String(got["code"]), String(c["code"]))
		_eq(tag + "/paid", int(got["paid"]), int(c["paid"]))
		_eq(tag + "/cash", int(got["cash"]), int(c["cash_after"]))
		_eq(tag + "/misses", int(got["misses"]), int(c["misses_after"]))
		_eq(tag + "/defaults", int(got["defaults"]), int(c["defaults_after"]))

	for item in data.get("default_month", []):
		var c: Dictionary = item
		var expected := -1 if c["expected"] == null else int(c["expected"])
		_eq("months_to_default/%dbp" % int(c["coupon"]),
			Ledger.months_to_default(int(c["gdp_day"]), int(c["tax_bp"]),
				int(c["principal"]), int(c["coupon"])),
			expected)

	print("")
	if _fail == 0:
		print("%d / %d 通过" % [_total, _total])
	else:
		print("%d / %d 通过，%d 失败" % [_total - _fail, _total, _fail])
	quit(0 if _fail == 0 else 1)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_total += 1
	if got == want:
		return
	_fail += 1
	print("[FAIL] %s: got %s, want %s" % [label, str(got), str(want)])
