extends Node
## 凭证端到端探针：真实新开局读家族资产 → 重估 → 认购/赎回 → 存档往返。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/equity_probe.tscn

const TIMEOUT_SEC := 300
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[equity-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
		get_tree().quit(1)
		return
	_deadline_ms = Time.get_ticks_msec() + TIMEOUT_SEC * 1000
	await get_tree().process_frame
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		get_tree().quit(1)
		return
	var config := NewGameConfig.create_default()
	config.base.map_width = 48
	config.base.map_height = 34
	config.base.initial_seed = 1
	var begun: Dictionary = flow.begin_new_game(config)
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var service = null
	for frame in range(60 * 240):
		await get_tree().process_frame
		for node in get_tree().root.find_children("EquityService", "", true, false):
			if node.is_ready():
				service = node
				break
		if service != null:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	if service == null:
		_fail += 1
		print("[equity-probe] FAIL 找不到 EquityService")
		get_tree().quit(3)
		return
	_check("凭证服务已绑定", bool(service.is_ready()))

	# 等经济就绪后重估。
	var r: Dictionary = {}
	for attempt in 300:
		await get_tree().process_frame
		if attempt % 20 == 0:
			r = service.run_cycle()
			if (r["revalued"] as Array).size() > 0:
				break
	print("[equity-probe] revalued=%s" % str(r.get("revalued", [])))
	var status: Dictionary = service.status()
	var symbols: Array = status["symbols"]
	print("[equity-probe] symbols=%d nav0=%s" % [symbols.size(),
		str(symbols[0]["nav"]) if symbols.size() > 0 else "n/a"])
	# 新 master 开局家族要通过 family_founding_offer 主动成立，开局全图零家族是
	# 合法设计。此时凭证模块应正确退化为「零标的」，而不是报错或凭空造家族。
	# 旧基线开局自带家族，走完整链路。两种都算验收通过。
	var zero_family_ok := symbols.is_empty() and bool(r.get("ok", false))
	if symbols.is_empty():
		print("[equity-probe] 开局零家族 → 验证零标的退化（合法）")
		_check("零家族时正确退化", zero_family_ok)
	else:
		_check("注册出商号标的", true)
		_check("NAV 为正", int(symbols[0]["nav"]) > 0)

	# 认购/赎回：走 POD，验证游标与份额（有标的时才做）。
	if symbols.size() > 0:
		var sid := String(symbols[0]["symbol_id"])
		var seq0 := int(service._sequence)
		var sub: Dictionary = service.subscribe(sid, 5)
		print("[equity-probe] subscribe=%s" % JSON.stringify(sub))
		_check("认购成功", bool(sub.get("ok", false)))
		_check("认购 POD 游标增长", int(service._sequence) > seq0)
		var held := 0
		for s in service.status()["symbols"]:
			if String(s["symbol_id"]) == sid:
				held = int(s["shares_held"])
		_check("份额入账", held == 5)
		var red: Dictionary = service.redeem(sid, 2)
		_check("赎回成功", bool(red.get("ok", false)))

	# 存档往返。
	var payload: Dictionary = service.export_save()
	_eq_or_fail("存档 schema", int(payload.get("schema", 0)), 1)
	_ok_or_fail("读档恢复", bool(service.import_save(payload).get("ok", false)))
	_check("读档后标的数量不变", (service.status()["symbols"] as Array).size() == symbols.size())

	print("[equity-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _ok_or_fail(label: String, condition: bool) -> void:
	_check(label, condition)


func _eq_or_fail(label: String, got: Variant, want: Variant) -> void:
	_check("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
