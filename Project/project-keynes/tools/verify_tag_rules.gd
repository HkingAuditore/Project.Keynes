extends SceneTree
## 派生标签纯规则自检：不需要世界、不需要原生扩展。
## 运行：Godot --headless --script res://tools/verify_tag_rules.gd

const Rules = preload("res://scripts/economy/tags/tag_rules.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== tag_rules verify ===")
	_test_profile()
	_test_fiscal()
	_test_structure()
	_test_cell()
	_test_normalize()
	_test_empty_is_safe()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _has(tags: PackedStringArray, tag: String) -> bool:
	for t in tags:
		if String(t) == tag:
			return true
	return false


func _test_profile() -> void:
	# 农业国：农业部门 5000/10000。
	var view := {"sector_units": [5000, 0, 0, 0, 0, 5000], "output_per_day": 10000,
		"net_trade_bp": 100, "mining_share_bp": 0}
	var tags := Rules.derive(view)
	_ok("profile/agricultural", _has(tags, "country.agricultural"))
	# 战争经济：军事部门 3000。
	view["sector_units"] = [1000, 0, 2000, 0, 3000, 4000]
	tags = Rules.derive(view)
	_ok("profile/war", _has(tags, "country.war_economy"))
	# 贸易枢纽：净贸易 ≥30% 产出。
	view = {"sector_units": [], "output_per_day": 10000, "net_trade_bp": 4000}
	tags = Rules.derive(view)
	_ok("profile/trade_hub", _has(tags, "country.trade_hub"))
	# 资源型：矿业占比 ≥40%。
	tags = Rules.derive({"mining_share_bp": 4500})
	_ok("profile/resource", _has(tags, "country.resource"))


func _test_fiscal() -> void:
	# 年收入 1000/日 → 年 360000；债务 500000 → 139% → 脆弱。
	var tags := Rules.derive({"income_per_day": 1000, "debt": 500000,
		"expense_per_day": 800, "treasury_cash": 0})
	_ok("fiscal/fragile", _has(tags, "fiscal.fragile"))
	# 债务 200000 → 55% → 高负债但不脆弱。
	tags = Rules.derive({"income_per_day": 1000, "debt": 250000,
		"expense_per_day": 800, "treasury_cash": 0})
	_ok("fiscal/high_debt", _has(tags, "fiscal.high_debt"))
	_ok("fiscal/not_fragile", not _has(tags, "fiscal.fragile"))
	# 低债务 → 平衡。
	tags = Rules.derive({"income_per_day": 1000, "debt": 10000,
		"expense_per_day": 800, "treasury_cash": 0})
	_ok("fiscal/balanced", _has(tags, "fiscal.balanced"))
	# 高储蓄：现金/年支出 >50%。
	tags = Rules.derive({"income_per_day": 1000, "expense_per_day": 1000,
		"treasury_cash": 200000})
	_ok("fiscal/high_saving", _has(tags, "fiscal.high_saving"))


func _test_structure() -> void:
	# 单一作物：某商品 6000bp。
	var tags := Rules.derive({"good_output_shares_bp": [8000, 1000, 1000]})
	_ok("structure/monocrop", _has(tags, "structure.monocrop"))
	_ok("structure/concentrated", _has(tags, "structure.concentrated"))
	# 分散：三项各约 3333bp → HHI≈0.33，不集中。
	tags = Rules.derive({"good_output_shares_bp": [3334, 3333, 3333]})
	_ok("structure/not_monocrop", not _has(tags, "structure.monocrop"))
	_ok("structure/not_concentrated", not _has(tags, "structure.concentrated"))
	# 外贸敞口。
	tags = Rules.derive({"trade_open_bp": 6000})
	_ok("structure/trade_exposed", _has(tags, "structure.trade_exposed"))


func _test_cell() -> void:
	var tags := Rules.derive({"is_cell": true, "eco_stress_q16": 60000,
		"distance_to_capital": 9, "industry_belt": "mining"})
	_ok("cell/stress", _has(tags, "cell.ecological_stress"))
	_ok("cell/frontier", _has(tags, "cell.frontier"))
	_ok("cell/belt", _has(tags, "cell.belt.mining"))
	# 非地块视角不产地块标签。
	tags = Rules.derive({"is_cell": false, "eco_stress_q16": 60000})
	_ok("cell/not_cell", not _has(tags, "cell.ecological_stress"))


func _test_normalize() -> void:
	var arr := PackedStringArray(["b", "a", "b", "c"])
	var norm := Rules.normalize(arr)
	_eq("normalize/size", norm.size(), 3)
	_eq("normalize/first", String(norm[0]), "a")
	_eq("normalize/dedup", String(norm[1]), "b")


func _test_empty_is_safe() -> void:
	var tags := Rules.derive({})
	_ok("empty/no_tags", tags.is_empty())
	tags = Rules.derive({"income_per_day": -5, "debt": -1})
	_ok("empty/negative_safe", not _has(tags, "fiscal.fragile"))


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
