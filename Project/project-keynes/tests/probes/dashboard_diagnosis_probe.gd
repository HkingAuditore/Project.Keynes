extends Node
## 仪表盘诊断回归探针：用真实 status() 数据形状验证 _diagnose 的分级与文案。
## 纯逻辑验证，不建 UI、不依赖世界生成；退出码 0=全部通过。

const SvcScript = preload("res://scripts/economy/dashboard/dashboard_service.gd")

var _fails: Array = []


func _ready() -> void:
	call_deferred("_run")


func _expect(id: String, st: Dictionary, value: float, want_level: int,
		must_contain: String) -> void:
	var svc: Node = SvcScript.new()
	add_child(svc)
	# 装一个最小 clock，只提供时节接口，验证生态文案带"秋 ·"。
	var clock: Node = Node.new()
	clock.set_script(_clock_script())
	add_child(clock)
	svc._clock = clock
	var d: Dictionary = svc._diagnose(id, st, value)
	var got := int(d.get("level", -1))
	if got != want_level:
		_fails.append("%s: level 期望 %d 实得 %d" % [id, want_level, got])
	var finding := String(d.get("finding", ""))
	if not must_contain.is_empty() and not finding.contains(must_contain):
		_fails.append("%s: finding '%s' 不含 '%s'" % [id, finding, must_contain])
	svc.queue_free()
	clock.queue_free()


func _run() -> void:
	# 国债：违约 → 危险
	_expect("debt", {"defaults": 1, "misses": 0, "debt_ratio_bp": 2000,
		"debt_cap": 60000000}, 20000000, 2, "违约")
	# 国债：逼近上限 → 注意
	_expect("debt", {"defaults": 0, "misses": 0, "debt_ratio_bp": 5000,
		"debt_cap": 60000000}, 50000000, 1, "接近上限")
	# 国债：安全 → 正常
	_expect("debt", {"defaults": 0, "misses": 0, "debt_ratio_bp": 2000,
		"debt_cap": 60000000}, 20000000, 0, "安全")
	# 平准仓：花了钱没库存 → 注意；有库存只是建仓成本 → 正常
	_expect("stab", {}, 11300.0, 1, "空转")
	_expect("stab", {"sites": [{"held": 5000}]}, 11300.0, 0, "建仓成本")
	# 凭证：贴着面值 → 注意（下限 1 写死，不存在跌破面值）；健康 → 正常
	_expect("nav", {}, 0.96, 1, "贴着面值")
	_expect("nav", {}, 1.25, 0, "高于面值")
	# 生态：退化 + 时节标签 → 危险；修复带 → 注意；健康 → 正常
	_expect("eco", {}, 3800.0, 2, "秋 · 生态已退化")
	_expect("eco", {}, 5000.0, 1, "修复路上")
	_expect("eco", {}, 9280.0, 0, "健康")
	# 订单 / 事件 → 正常
	_expect("orders", {"orders": [{}], "last_report": {}}, 100.0, 0, "订单")
	_expect("events", {"difficulty": "normal", "events": 5}, 5.0, 0, "标准")

	if _fails.is_empty():
		print("[diag-probe] PASS 11/11 诊断分级与文案正确")
		get_tree().quit(0)
	else:
		for f in _fails:
			push_error("[diag-probe] FAIL " + f)
		get_tree().quit(1)


func _clock_script() -> Script:
	var s := GDScript.new()
	s.source_code = """extends Node
func season_index() -> int:
    return 3
func season_name_cn(idx: int) -> String:
    return ["冬", "春", "夏", "秋"][idx]
"""
	s.reload()
	return s
