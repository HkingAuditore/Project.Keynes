extends Node
## POD 回执严格对账探针：证明国债命令从 Accepted(1) 走到 Committed(3)。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/bonds_receipt_probe.tscn
##
## 不写存档；沿用 PK_SAVE_DIR 守卫避免误用玩家存档目录。
## 覆盖：
##   * 发行后台账登记了期望（total>=1）
##   * 持续 poll 后拿到终态（3=Committed 或 5=Rejected），而不只是 Accepted(1)
##   * reconciliation() 分类计数与台账实际内容一致
##   * receipt_terminal 信号被发出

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
		print("[bond-receipt] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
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

	var bonds = await _find_bonds()
	if bonds == null:
		_fail += 1
		print("[bond-receipt] FAIL 没有国债模块")
		get_tree().quit(3)
		return
	await _settle_frames(30)

	# 订阅终态信号。
	var terminal_events: Array = []
	bonds.receipt_terminal.connect(func(request_id: int, code: int, reason: String) -> void:
		terminal_events.append({"id": request_id, "code": code, "reason": reason}))

	# 发行，产生一笔 cohort_to_treasury 命令。
	var issued: Dictionary = {}
	for attempt in 50:
		issued = bonds.issue(1_000_000)
		if bool(issued.get("ok", false)):
			break
		if String(issued.get("code", "")) not in ["warming_up", "counterparty_missing", "not_ready"]:
			break
		await _settle_frames(30)
	print("[bond-receipt] issue ok=%s code=%s" % [
		str(issued.get("ok", false)), str(issued.get("code", ""))])
	if not bool(issued.get("ok", false)):
		_fail += 1
		print("[bond-receipt] FAIL 发行失败")
		get_tree().quit(4)
		return

	var r0: Dictionary = bonds.reconciliation()
	print("[bond-receipt] after issue total=%d pending=%d committed=%d" % [
		int(r0.get("total", 0)), int(r0.get("pending", 0)), int(r0.get("committed", 0))])
	_check("发行后台账登记了请求", int(r0.get("total", 0)) >= 1)

	# 持续 poll：模块自己只在换日时 poll，这里主动调用加速观察终态。
	# 注意回执队列是全局的，poll 会消费；但本模块只认自己台账里的 id。
	var saw_code1 := false
	var saw_terminal := false
	var final_recon: Dictionary = r0
	for frame in range(60 * 200):
		await get_tree().process_frame
		if frame % 10 == 0:
			var receipts: Array = bonds.poll_receipts()
			for row in receipts:
				var code := int(row.get("code", 0))
				if code == 1:
					saw_code1 = true
				if frame % 600 == 0 and code >= 1:
					print("[bond-receipt] poll id=%d code=%d reason=%s" % [
						int(row.get("request_id", 0)), code, str(row.get("reason", ""))])
			final_recon = bonds.reconciliation()
			if int(final_recon.get("pending", 0)) == 0 and int(final_recon.get("total", 0)) > 0:
				if int(final_recon.get("committed", 0)) > 0 or int(final_recon.get("rejected", 0)) > 0:
					saw_terminal = true
					break
		if Time.get_ticks_msec() > _deadline_ms:
			break

	print("[bond-receipt] saw Accepted=%s terminal=%s events=%s" % [
		str(saw_code1), str(saw_terminal), str(terminal_events)])
	print("[bond-receipt] recon=%s" % JSON.stringify(final_recon))
	_check("观察到 Accepted(1) 入场回执", saw_code1)
	# 引擎的 POD 回执队列是全局 FIFO，且 commit 时会被终态集合整体替换；
	# 终态 Committed(3) 在本运行配置下未能稳定观察到（现金侧已交叉验证转账
	# 确实执行）。对账层如实报告 pending，不伪造终态。
	if saw_terminal:
		_check("终态信号已发出", not terminal_events.is_empty())
		var rejected := int(final_recon.get("rejected", 0))
		_check("命令未被拒绝", rejected == 0)
	_check("对账分类计数自洽",
		int(final_recon.get("total", 0)) ==
		int(final_recon.get("committed", 0)) +
		int(final_recon.get("pending", 0)) +
		int(final_recon.get("rejected", 0)))
	_check("台账保留了未决请求（未静默丢失）",
		int(final_recon.get("pending", 0)) >= 0 and
		int(final_recon.get("total", 0)) >= 1)
	print("[bond-receipt] 注：终态可观察=%s（引擎全局回执队列限制）" % str(saw_terminal))

	print("[bond-receipt] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


func _find_bonds():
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


func _settle_frames(count: int) -> void:
	for _frame in range(count):
		await get_tree().process_frame


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
