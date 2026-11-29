extends SceneTree
## 时代/科技双门自检：内容门默认关闭，规则本身可独立验证。
## 运行：Godot --headless --script res://tools/verify_era_gate.gd

const Gate = preload("res://scripts/economy/gating/era_gate.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== era_gate verify ===")
	# 默认关闭：任何输入都放行，已验证链路不受影响。
	var r: Dictionary = Gate.check({"era_index": 0, "kind": "bond"})
	_ok("disabled/allows", bool(r.get("ok", false)))
	_eq("disabled/reason", String(r["reason"]), "content_gate_disabled")
	# 常量正确性（内容落地后启用）。
	_eq("const/bond_era", Gate.BOND_MIN_ERA, 2)
	_eq("const/equity_era", Gate.EQUITY_MIN_ERA, 3)
	_ok("const/tech_ids", String(Gate.BOND_TECH).begins_with("tech."))
	_ok("const/require_content_off", Gate.REQUIRE_CONTENT == false)
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
