extends SceneTree
## 事件调度服务自检：替身标签服务，不需要世界。
## 运行：Godot --headless --script res://tools/verify_event_service.gd

const Service = preload("res://scripts/economy/events/event_service.gd")

var _pass := 0
var _fail := 0


class StubTags extends RefCounted:
	var tags_by_handle: Dictionary = {}
	func is_ready() -> bool:
		return true
	func handles() -> Array:
		return tags_by_handle.keys()
	func country_tags(handle: int) -> PackedStringArray:
		return tags_by_handle.get(handle, PackedStringArray())


func _make_service(difficulty: String) -> Node:
	var s := Service.new()
	root.add_child(s)
	s.bind(null)
	s.set_difficulty(difficulty)
	return s


func _initialize() -> void:
	print("=== event_service verify ===")
	_test_difficulty_switch()
	_test_event_firing()
	_test_no_tag_fallback()
	_test_save_roundtrip()
	_test_disabled()
	print("--- %d passed, %d failed ---" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)


func _test_difficulty_switch() -> void:
	var s := _make_service("normal")
	_eq("diff/default", s.difficulty(), "normal")
	_ok("diff/switch", bool(s.set_difficulty("hard").get("ok", false)))
	_eq("diff/now", s.difficulty(), "hard")
	_eq("diff/invalid", String(s.set_difficulty("impossible").get("code", "")), "invalid_difficulty")
	s.free()


func _test_event_firing() -> void:
	var s := _make_service("hard")  # hard 阈值 800bp，更易触发
	var tags := StubTags.new()
	tags.tags_by_handle[7] = PackedStringArray(["country.agricultural", "fiscal.fragile"])
	s.bind(null, tags)
	var fired: Array = []
	s.event_fired.connect(func(event: Dictionary) -> void: fired.append(event))
	# 多个周期找一次触发（确定性：同 seed 序列）。
	for i in 40:
		s.run_cycle(i * 30)
	print("  fired=%d" % fired.size())
	_ok("fire/at_least_one", fired.size() > 0)
	if fired.size() > 0:
		var e: Dictionary = fired[0]
		_ok("fire/has_effects", (e.get("effects", []) as Array).size() > 0)
		_ok("fire/severity", float(e.get("severity", 0)) > 0)
	s.free()


func _test_no_tag_fallback() -> void:
	var s := _make_service("hard")
	var fired: Array = []
	s.event_fired.connect(func(event: Dictionary) -> void: fired.append(event))
	for i in 40:
		s.run_cycle(i * 30)
	_ok("fallback/still_fires", fired.size() > 0)
	s.free()


func _test_save_roundtrip() -> void:
	var s := _make_service("hard")
	s.run_cycle(30)
	var payload: Dictionary = s.export_save()
	_eq("save/schema", int(payload["schema"]), 1)
	_eq("save/difficulty", String(payload["difficulty"]), "hard")
	var s2 := Service.new()
	root.add_child(s2)
	s2.bind(null)
	_ok("save/import", bool(s2.import_save(payload).get("ok", false)))
	_eq("save/difficulty_restored", s2.difficulty(), "hard")
	_eq("save/rng_restored", int(s2.status()["rng_state"]), int(payload["rng_state"]))
	s.free()
	s2.free()


func _test_disabled() -> void:
	var s := _make_service("hard")
	s.enabled = false
	var fired: Array = []
	s.event_fired.connect(func(event: Dictionary) -> void: fired.append(event))
	for i in 40:
		s.run_cycle(i * 30)
	_eq("disabled/no_event", fired.size(), 0)
	s.free()


func _ok(label: String, condition: bool) -> void:
	if condition:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL %s" % label)


func _eq(label: String, got: Variant, want: Variant) -> void:
	_ok("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
