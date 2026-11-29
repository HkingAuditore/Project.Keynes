extends SceneTree
## 事件骨架纯规则自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_event_rules.gd

const R = preload("res://scripts/economy/events/event_rules.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== event_rules verify ===")
	_test_roots()
	_test_deterministic_random()
	_test_branch_by_tag()
	_test_difficulty()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_roots() -> void:
	_eq("roots/count", R.ROOTS.size(), 8)
	var ids := {}
	for root in R.ROOTS:
		_ok("root/%s_branches" % root["id"], (root["branches"] as Array).size() >= 2)
		ids[String(root["id"])] = true
	_eq("roots/unique", ids.size(), 8)


func _test_deterministic_random() -> void:
	var a := R.next_random(42)
	var b := R.next_random(42)
	_eq("rng/deterministic", a, b)
	_ok("rng/in_range", a >= 0 and a <= 0x7FFFFFFF)
	# 同种子选同一根事件。
	_eq("rng/pick_root", String(R.pick_root(7)["id"]), String(R.pick_root(7)["id"]))


func _test_branch_by_tag() -> void:
	var drought: Dictionary = R.ROOTS[0]
	# 农业国 → food_price_up + famine_migration。
	var effects: Array = R.resolve_branch(drought, PackedStringArray(["country.agricultural"]))
	_ok("branch/agri", effects.has("food_price_up") and effects.has("famine_migration"))
	# 制造国 → input_cost_up。
	effects = R.resolve_branch(drought, PackedStringArray(["country.manufacturing"]))
	_ok("branch/manufacture", effects.has("input_cost_up"))
	# 无标签 → 兜底 mild_shortage。
	effects = R.resolve_branch(drought, PackedStringArray())
	_ok("branch/fallback", effects.has("mild_shortage"))


func _test_difficulty() -> void:
	_ok("diff/ease_lower", R.threshold_bp("ease") > R.threshold_bp("normal"))
	_ok("diff/hard_higher", R.threshold_bp("hard") < R.threshold_bp("normal"))
	_eq("diff/severity_ease", R.severity("ease"), 0.75)
	_eq("diff/severity_hard", R.severity("hard"), 1.25)
	# 触发判定确定性。
	_eq("diff/trigger_deterministic", R.should_trigger(123, "normal"),
		R.should_trigger(123, "normal"))


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
