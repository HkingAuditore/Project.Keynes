extends SceneTree
## 生态服务自检：不需要世界。
## 运行：Godot --headless --script res://tools/verify_ecology_service.gd

const Service = preload("res://scripts/ecology/ecology_service.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== ecology_service verify ===")
	var s := Service.new()
	root.add_child(s)
	s.bind(null)
	_ok("bind/ready", s.is_ready())
	s.monitor(5)
	_eq("monitor/stock", s.stock_of(5), 10000)
	# 开采造成退化。
	s.record(5, 10000000, 0)
	s.run_cycle(1)
	_ok("degrade/stock_drop", s.stock_of(5) < 10000)
	# 大量开采到退化标签。
	for i in 10:
		s.record(5, 10000000, 0)
		s.run_cycle(i + 2)
	_ok("degrade/tag", s.is_degraded(5))
	_ok("degrade/penalty", s.yield_penalty_bp(5) > 0)
	# 修复恢复（留回头路）。
	for i in 20:
		s.record(5, 0, 2000000)
		s.run_cycle(20 + i)
	_ok("restore/stock_up", s.stock_of(5) > 4000)
	# 存档往返。
	var payload: Dictionary = s.export_save()
	_eq("save/schema", int(payload["schema"]), 1)
	var s2 := Service.new()
	root.add_child(s2)
	s2.bind(null)
	_ok("save/import", bool(s2.import_save(payload).get("ok", false)))
	_eq("save/stock", s2.stock_of(5), s.stock_of(5))
	s.free()
	s2.free()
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
