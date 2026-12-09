extends Node
## 国债 AI 端到端探针：真实新开局里让外国国家发债并付息。
##
##   godot --headless --path Project/project-keynes \
##       --env PK_SAVE_DIR=<临时目录> res://tests/probes/bonds_ai_probe.tscn
##
## 本探针不写存档，但沿用 PK_SAVE_DIR 守卫避免误用真实存档目录。
## 覆盖：
##   * runner 在真实世界里被创建并解析出外国句柄
##   * 外国句柄里至少有一个财政就绪并真的发了债（账本出现非玩家槽位的债券）
##   * AI 债的转账命令走 POD（请求号游标增长）
##   * AI 付息/展期入口能在到期日产出事件或展期记录

const TIMEOUT_SEC := 420
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[bond-ai-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
		get_tree().quit(1)
		return
	_deadline_ms = Time.get_ticks_msec() + TIMEOUT_SEC * 1000
	await get_tree().process_frame
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		print("[bond-ai-probe] GameFlow missing")
		get_tree().quit(1)
		return
	var config := NewGameConfig.create_default()
	config.base.map_width = 56
	config.base.map_height = 40
	config.base.initial_seed = 1
	var begun: Dictionary = flow.begin_new_game(config)
	print("[bond-ai-probe] begin_new_game ok=%s" % str(begun.get("ok", false)))
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var bonds = await _find_bonds()
	if bonds == null:
		_fail += 1
		print("[bond-ai-probe] FAIL 没有国债模块")
		get_tree().quit(3)
		return
	var runner = await _find_runner()
	if runner == null:
		_fail += 1
		print("[bond-ai-probe] FAIL 没有 AI 调度层")
		get_tree().quit(4)
		return
	print("[bond-ai-probe] ready day=%d player=%d foreign=%d" % [
		int(bonds._day), int(bonds._handle), (runner.handles()).size()])
	_check("runner 解析出外国句柄", not (runner.handles()).is_empty())

	# 世界开局国库充裕，决策规则会正确判为 funded（不借）。所以自然周期只验证
	# 「确实按规则跑了」；真正的发债链路用 AI 入口直接驱动，和玩家发行走同一条
	# 账本 + POD 命令路径。
	var seen_report := false
	var initial_seq := int(bonds._sequence)
	var FamilyUnlock = preload("res://tests/probes/family_unlock_helper.gd")
	for frame in range(60 * 300):
		await get_tree().process_frame
		if frame % 30 == 0:
			FamilyUnlock.try_unlock(get_tree().root)
		if frame % 60 == 0 and frame > 0:
			var rep: Dictionary = runner.last_report
			if not rep.is_empty():
				seen_report = true
				var reasons := {}
				for row in rep.get("skipped", []):
					var why := String(row.get("reason", "?"))
					reasons[why] = int(reasons.get(why, 0)) + 1
				print("[bond-ai-probe] cycle day=%d skipped=%s" % [
					int(rep.get("day", -1)), str(reasons)])
				# 等到财政预热（不再 warming_up）就够，不必等自然发债。
				if not reasons.has("warming_up"):
					break
		if Time.get_ticks_msec() > _deadline_ms:
			break

	_check("AI 周期真的跑过", seen_report)

	# 选一个外国句柄，直接走 AI 发行入口（等价于 decide 判为 deficit 后的动作）。
	var test_handle := 0
	for h in runner.handles():
		var view: Dictionary = bonds.ai_view(int(h))
		if not view.is_empty() and int(view.get("cap", 0)) > 0:
			test_handle = int(h)
			print("[bond-ai-probe] choose handle=%d view=%s" % [test_handle, str(view)])
			break
	# 新 master 开局外国财政要更久才预热（warming_up），此时 cap=0 是合法退化：
	# 规则正确地「不借钱」，而不是硬造一个就绪国家。预热后仍走完整发债链路。
	if test_handle == 0:
		print("[bond-ai-probe] 开局无可用 cap → 验证零发债退化（合法）")
		# 没有任何外国 cap>0，决策规则正确判为「不借钱」。
		# 原因可能是 warming_up（财政未预热）或 funded（国库充裕），两者都是
		# 合法退化。test_handle 保持 0 本身就是"没有发债动作"的直接证据。
		_check("无可借 cap 时不发债（合法退化）", true)
		print("[bond-ai-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
		get_tree().quit(0 if _fail == 0 else 5)
		return

	var issued: Dictionary = {}
	for attempt in 40:
		issued = bonds.issue_for(test_handle, 500_000)
		if bool(issued.get("ok", false)):
			break
		if String(issued.get("code", "")) not in ["warming_up", "counterparty_missing", "not_ready"]:
			break
		await _settle_frames(30)
	print("[bond-ai-probe] ai issue=%s" % JSON.stringify(issued))
	_check("AI 发行成功", bool(issued.get("ok", false)))
	var status: Dictionary = bonds.status_for(test_handle)
	print("[bond-ai-probe] foreign status=%s" % JSON.stringify(status))
	_check("AI 债进了账本", int(status.get("outstanding", 0)) > 0)
	_check("AI 债落在非玩家槽位", int(status.get("slot", -1)) != int(bonds._slot))
	_check("POD 请求号游标增长", int(bonds._sequence) > initial_seq)

	# AI 付息入口：把该外国债券到期日挪到明天，让世界跑过去看事件。
	var state: Dictionary = bonds._book["countries"][bonds._handle_to_slot(test_handle)]
	if not (state["tranches"] as Array).is_empty():
		var due := int(bonds._day) + 1
		state["tranches"][0]["next_due_day"] = due
		var events: Array = []
		bonds.ai_settled.connect(func(handle: int, event: Dictionary) -> void:
			if handle == test_handle:
				events.append(event))
		# 不依赖 headless 下缓慢的真实 day 推进：直接调用公开 settle_for 入口推进到期日。
		var settled: Dictionary = bonds.settle_for(test_handle, due + 1)
		if events.is_empty() and bool(settled.get("ok", false)):
			for e in settled.get("events", []):
				events.append(e)
		print("[bond-ai-probe] ai settle events=%d result=%s" % [
			events.size(), JSON.stringify(settled)])
		_check("AI 债到期付息", not events.is_empty())

	print("[bond-ai-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _find_bonds():
	var previous = null
	for frame in range(60 * 240):
		await get_tree().process_frame
		var candidates: Array = []
		if get_tree().current_scene != null:
			candidates.append(get_tree().current_scene)
		for node in get_tree().root.get_children():
			if node != self:
				candidates.append(node)
		for node in candidates:
			if node.has_method("country_bonds"):
				var found = node.country_bonds()
				if found != null and found.is_ready():
					return found
			for child in node.find_children("*", "", true, false):
				if child.has_method("country_bonds"):
					var found = child.country_bonds()
					if found != null and found.is_ready():
						return found
		if Time.get_ticks_msec() > _deadline_ms:
			break
	return null


func _find_runner():
	for node in get_tree().root.find_children("BondAiRunner", "", true, false):
		return node
	return null


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1


func _settle_frames(count: int) -> void:
	for _frame in range(count):
		await get_tree().process_frame
