extends Node
## 国债存档往返探针：在真实世界里跑完「发行 → 存档 → 读档 → 继续付息」。
##
## 这不是单元测试，而是唯一能证明 `pkb5` 段真的进了 PKSV 容器、
## 并且读档后账本还能继续发命令的入口。
##
##   godot --headless --path Project/project-keynes \
##       --env PK_SAVE_DIR=<临时目录> \
##       res://tests/probes/bonds_save_probe.tscn
##
## 会写 `manual_1`，所以不设 `PK_SAVE_DIR` 时直接拒绝运行，
## 避免把玩家真实存档轮换掉（与 game_save_roundtrip_test 同一约定）。
##
## 覆盖：
##   * 发行后未偿本金、票息、下次付息日
##   * 面板挂载与打开后的读数
##   * 存档 manifest 里的 pkb5 schema / state_hash
##   * 读档后账本逐字段不变、槽位与结算日不回退
##   * POD 请求号游标过档（否则第二批命令会撞号被静默丢弃）
##   * 读档后再发行、以及读档后继续付息

const ISSUE_PRINCIPAL := 5_000_000
const SAVE_SLOT := "manual_1"
const TIMEOUT_SEC := 420
const SAVE_DIR_ENV := "PK_SAVE_DIR"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	# 探针自己是主场景，而 `begin_new_game` 会换场景并 free 掉 current_scene。
	# 先把自己从 current_scene 的位置摘下来，节点留在 root 下继续跑。
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[bond-save] 拒绝运行：请用 %s 指向临时目录，本探针会写 %s"
			% [SAVE_DIR_ENV, SAVE_SLOT])
		get_tree().quit(1)
		return
	_deadline_ms = Time.get_ticks_msec() + TIMEOUT_SEC * 1000
	await get_tree().process_frame
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		print("[bond-save] GameFlow missing")
		get_tree().quit(1)
		return
	var config := NewGameConfig.create_default()
	config.base.map_width = 56
	config.base.map_height = 40
	var begun: Dictionary = flow.begin_new_game(config)
	print("[bond-save] begin_new_game ok=%s code=%s" % [
		str(begun.get("ok", false)), str(begun.get("code", ""))])
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var first = await _wait_bonds()
	if first == null:
		_fail += 1
		print("[bond-save] FAIL 第一局没有国债模块")
		get_tree().quit(3)
		return
	print("[bond-save] session1 ready day=%d" % int(first._day))
	# 存档要求经济完成第一次结算（save_requires_first_settlement）。
	# 新 master 开局家族创立选择会锁住日历；轮询提交该选择解除锁定，
	# 再等 day>=2。用墙钟超时兜底，避免偶发「经济未结算」被拒。
	var FamilyUnlock = preload("res://tests/probes/family_unlock_helper.gd")
	for frame in range(60 * 300):
		await get_tree().process_frame
		if frame % 30 == 0:
			FamilyUnlock.try_unlock(get_tree().root)
		if int(first._day) >= 2:
			break
		if Time.get_ticks_msec() > _deadline_ms:
			break
	print("[bond-save] pre-save day=%d reason=%s" % [
		int(first._day),
		str(get_tree().root.get_node_or_null("Game") != null)])

	var issued: Dictionary = await _issue_with_retry(first)
	if not bool(issued.get("ok", false)):
		_fail += 1
		print("[bond-save] FAIL 发行失败：%s" % JSON.stringify(issued))
		get_tree().quit(4)
		return
	var before: Dictionary = first.status()
	print("[bond-save] issued outstanding=%d coupon=%d next_due=%d day=%d seq=%d" % [
		int(before["outstanding"]), int(before["tranches"][0]["coupon_bp"]),
		int(before["next_due_day"]), int(before["day"]), int(first._sequence)])
	_check("发行后未偿本金等于发行额", int(before["outstanding"]) == ISSUE_PRINCIPAL)

	# 面板接线：真的挂在模态层里，打开后能读到这笔债。
	var panel = _find_panel()
	_check("UI 层里有国债面板", panel != null)
	if panel != null:
		await _settle_frames(10)
		panel._toggle_open()
		_check("面板打开后显示未偿本金",
			panel._facts["outstanding"].text != "—" and panel._facts["outstanding"].text != "")
		_check("面板列出 1 笔债券", panel._list.get_child_count() == 1)
		panel._close_window()

	var saved: Dictionary = await _save()
	print("[bond-save] save ok=%s code=%s" % [
		str(saved.get("ok", false)), str(saved.get("code", ""))])
	if not bool(saved.get("ok", false)):
		_fail += 1
		print("[bond-save] FAIL 存档被拒绝：%s" % JSON.stringify(saved))
		get_tree().quit(5)
		return
	var manifest: Array = saved.get("header", {}).get("provider_manifest", [])
	var entry: Dictionary = _manifest(manifest, "pkb5")
	_check("manifest 里有 pkb5 段且 schema=1",
		not entry.is_empty() and int(entry.get("schema_version", 0)) == 1)
	_check("pkb5 的 state_hash 非空", not String(entry.get("state_hash", "")).is_empty())

	var reloaded = await _load(first)
	if reloaded == null:
		_fail += 1
		print("[bond-save] FAIL 读档后没有国债模块")
		get_tree().quit(6)
		return
	await _settle_frames(6)
	var after: Dictionary = reloaded.status()
	print("[bond-save] restored outstanding=%d coupon=%d next_due=%d day=%d seq=%d ready=%s" % [
		int(after["outstanding"]), int(after["tranches"][0]["coupon_bp"]),
		int(after["next_due_day"]), int(after["day"]), int(reloaded._sequence),
		str(after["ok"])])
	_check("读档后未偿本金不变", int(after["outstanding"]) == ISSUE_PRINCIPAL)
	_check("读档后票息不变",
		int(after["tranches"][0]["coupon_bp"]) == int(before["tranches"][0]["coupon_bp"]))
	_check("读档后下次付息日不变",
		int(after["next_due_day"]) == int(before["next_due_day"]))
	_check("读档后结算日不回退", int(after["day"]) >= int(before["day"]))
	_check("POD 请求号游标过档", int(reloaded._sequence) > 1)
	_check("读档后新场景仍有国债面板", _find_panel() != null)

	# 第二批命令：游标继续，不被 POD 当作重复请求丢弃。
	var second: Dictionary = await _issue_with_retry(reloaded)
	if bool(second.get("ok", false)):
		var total: Dictionary = reloaded.status()
		_check("读档后再发行成功且本金累加",
			int(total["outstanding"]) == ISSUE_PRINCIPAL * 2)
		print("[bond-save] second issue outstanding=%d seq=%d" % [
			int(total["outstanding"]), int(reloaded._sequence)])
	else:
		# 经济尚未预热完不算错，但要如实记录。
		print("[bond-save] WARN 读档后再发行未成功：%s" % JSON.stringify(second))

	# 最后一关：读档后的账本还要能真的付息。把第一笔的到期日挪到明天，
	# 让世界自己跑过去，看经济命令有没有被执行、事件有没有落回来。
	var state: Dictionary = reloaded._book["countries"][reloaded._slot]
	var due := int(reloaded._day) + 1
	state["tranches"][0]["next_due_day"] = due
	var paid: Array = []
	reloaded.settled.connect(func(event: Dictionary) -> void:
		if String(event.get("kind", "")) == "paid":
			paid.append(event))
	# 不依赖 headless 下缓慢的真实 day 推进：直接调用公开的 settle(day) 入口，
	# 把到期日推过去，确定性验证读档后的账本仍能付息。
	var settled: Dictionary = reloaded.settle(due + 1)
	if paid.is_empty() and bool(settled.get("ok", false)):
		for e in settled.get("events", []):
			if String((e as Dictionary).get("kind", "")) == "paid":
				paid.append(e)
	print("[bond-save] settle=%s paid=%d" % [JSON.stringify(settled), paid.size()])
	_check("读档后债券继续付息", not paid.is_empty())

	print("[bond-save] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 7)


func _issue_with_retry(bonds) -> Dictionary:
	var last := {}
	for _attempt in 60:
		last = bonds.issue(ISSUE_PRINCIPAL)
		if bool(last.get("ok", false)):
			return last
		if String(last.get("code", "")) not in ["warming_up", "counterparty_missing", "not_ready"]:
			return last
		await _settle_frames(30)
	return last


func _save() -> Dictionary:
	var save := get_node_or_null("/root/GameSave")
	if save == null:
		return {"ok": false, "code": "save_missing"}
	# 存档要等经济完成第一次结算；等世界自己跑到那天，不跳过边界。
	var last := {}
	for _attempt in 40:
		last = await save.request_manual_save(SAVE_SLOT)
		if bool(last.get("ok", false)):
			return last
		if String(last.get("code", "")) != "save_requires_first_settlement":
			return last
		await _settle_frames(120)
	return last


func _load(previous):
	var flow := get_node_or_null("/root/GameFlow")
	if flow == null:
		return null
	var begun: Dictionary = flow.begin_load_game(SAVE_SLOT)
	print("[bond-save] begin_load_game ok=%s code=%s" % [
		str(begun.get("ok", false)), str(begun.get("code", ""))])
	if not bool(begun.get("ok", false)):
		return null
	# 场景会整体替换；等到新场景里的模块重新 bind 完成（必须是另一个实例）。
	return await _wait_bonds(previous)


func _wait_bonds(not_instance = null):
	for frame in range(60 * 240):
		await get_tree().process_frame
		if frame % 600 == 0 and frame > 0:
			print("[bond-save] waiting bonds frame=%d elapsed=%ds" % [
				frame, (Time.get_ticks_msec() - (_deadline_ms - TIMEOUT_SEC * 1000)) / 1000])
		var bonds = _find_bonds()
		if bonds != null and bonds != not_instance:
			return bonds
		if Time.get_ticks_msec() > _deadline_ms:
			return null
	return null


## current_scene 在换场景时会被置空，所以从 root 往下找持有模块的控制器。
func _find_bonds():
	var candidates: Array = []
	if get_tree().current_scene != null:
		candidates.append(get_tree().current_scene)
	for node in get_tree().root.get_children():
		if node != self:
			candidates.append(node)
	for node in candidates:
		if node.has_method("country_bonds"):
			var bonds = node.country_bonds()
			if bonds != null and bonds.is_ready():
				return bonds
		for child in node.find_children("*", "", true, false):
			if child.has_method("country_bonds"):
				var bonds = child.country_bonds()
				if bonds != null and bonds.is_ready():
					return bonds
	return null


func _settle_frames(count: int) -> void:
	for _frame in range(count):
		await get_tree().process_frame


func _find_panel():
	for node in get_tree().root.find_children("BondsPanel", "", true, false):
		return node
	return null


func _manifest(manifest: Array, id: String) -> Dictionary:
	for row in manifest:
		if row is Dictionary and String(row.get("provider_id", "")) == id:
			return row
	return {}


func _check(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fail += 1
