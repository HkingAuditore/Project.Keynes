extends SceneTree
## 对手方解析自检：
##   godot --headless --path Project/project-keynes \
##       --script res://tools/verify_cohort_picker.gd

const Picker = preload("res://scripts/economy/bonds/cohort_picker.gd")

var _total := 0
var _fail := 0


func _initialize() -> void:
	_test_primary()
	_test_edges()
	_test_across()

	print("")
	if _fail == 0:
		print("%d / %d 通过" % [_total, _total])
	else:
		print("%d / %d 通过，%d 失败" % [_total - _fail, _total, _fail])
	quit(0 if _fail == 0 else 1)


func _test_primary() -> void:
	var snap := {
		"ok": true,
		"handles": PackedInt64Array([11, 22, 33]),
		"populations": PackedInt64Array([10, 50, 30]),
		"funds_by_cohort": PackedInt64Array([100, 200, 300]),
		"profession_ids": PackedInt32Array([1, 2, 3]),
	}
	var got: Dictionary = Picker.primary(snap)
	_ok("primary/ok", bool(got["ok"]))
	_eq("primary/handle", int(got["handle"]), 22)
	_eq("primary/population", int(got["population"]), 50)
	_eq("primary/cash", int(got["cash"]), 200)
	_eq("primary/profession", int(got["profession_id"]), 2)
	_eq("primary/index", int(got["index"]), 1)

	# 平局取靠前
	var tie := {
		"ok": true,
		"handles": PackedInt64Array([7, 8]),
		"populations": PackedInt64Array([40, 40]),
	}
	_eq("primary/tie_first", int(Picker.primary(tie)["handle"]), 7)


func _test_edges() -> void:
	_eq("edge/not_ok", bool(Picker.primary({"ok": false})["ok"]), false)
	_eq("edge/empty", bool(Picker.primary({"ok": true})["ok"]), false)
	_eq("edge/zero_len", bool(Picker.primary({
		"ok": true, "handles": PackedInt64Array(), "populations": PackedInt64Array(),
	})["ok"]), false)

	# 人口为 0 或 handle 为 0 的都要跳过
	var skip := {
		"ok": true,
		"handles": PackedInt64Array([0, 5, 6]),
		"populations": PackedInt64Array([999, 0, 3]),
	}
	_eq("edge/skip_invalid", int(Picker.primary(skip)["handle"]), 6)

	# 负数人口
	var negative := {
		"ok": true,
		"handles": PackedInt64Array([1, 2]),
		"populations": PackedInt64Array([-5, 2]),
	}
	_eq("edge/negative_skipped", int(Picker.primary(negative)["handle"]), 2)

	# 长度不一致取较短，不越界
	var mismatch := {
		"ok": true,
		"handles": PackedInt64Array([1, 2, 3]),
		"populations": PackedInt64Array([5]),
	}
	_eq("edge/mismatch_len", int(Picker.primary(mismatch)["handle"]), 1)

	# 缺少可选数组
	var minimal := {
		"ok": true,
		"handles": PackedInt64Array([9]),
		"populations": PackedInt64Array([4]),
	}
	var got: Dictionary = Picker.primary(minimal)
	_eq("edge/no_funds", int(got["cash"]), 0)
	_eq("edge/no_profession", int(got["profession_id"]), -1)


func _test_across() -> void:
	var a := {"ok": true, "handles": PackedInt64Array([1]),
		"populations": PackedInt64Array([10])}
	var b := {"ok": true, "handles": PackedInt64Array([2]),
		"populations": PackedInt64Array([80])}
	var c := {"ok": false}
	var got: Dictionary = Picker.primary_across([[0, a], [3, b], [7, c]])
	_ok("across/ok", bool(got["ok"]))
	_eq("across/handle", int(got["handle"]), 2)
	_eq("across/cell", int(got["cell"]), 3)
	_eq("across/none", bool(Picker.primary_across([[0, c]])["ok"]), false)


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
