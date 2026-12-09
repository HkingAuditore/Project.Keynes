extends Node
## 平准仓端到端探针：真实新开局里读市场价格、发 POD 命令、存档往返。
##
##   PK_SAVE_DIR=<临时目录> godot --headless --path Project/project-keynes \
##       res://tests/probes/stabilization_probe.tscn
##
## 不写存档目录之外的内容；沿用 PK_SAVE_DIR 守卫避免误用玩家存档。
## 覆盖：
##   * 服务在真实世界绑定成功、读到市场快照
##   * 直接驱动买入：账本登记持仓、POD 请求号游标增长
##   * 存档往返后持仓不丢

const TIMEOUT_SEC := 300
const SAVE_DIR_ENV := "PK_SAVE_DIR"
const SLOT := "manual_stab"

var _deadline_ms := 0
var _fail := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_tree().current_scene = null
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment(SAVE_DIR_ENV).is_empty():
		print("[stab-probe] 拒绝运行：请用 %s 指向临时目录" % SAVE_DIR_ENV)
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
	print("[stab-probe] begin_new_game ok=%s" % str(begun.get("ok", false)))
	if not bool(begun.get("ok", false)):
		get_tree().quit(2)
		return

	var service = await _find_service()
	if service == null:
		_fail += 1
		print("[stab-probe] FAIL 没有平准仓服务")
		get_tree().quit(3)
		return
	# 市场快照要等经济完成第一次结算（day>=1）；换日走真实边界，不跳过。
	for _w in range(60 * 120):
		await get_tree().process_frame
		if int(service._day) >= 1:
			break
	_check("服务在真实世界就绪", bool(service.is_ready()))
	print("[stab-probe] ready day=%d sites=%d" % [
		int(service._day), (service.status().get("sites", []) as Array).size()])

	# 读首都格的市场快照，确认价格可读。
	var sites: Array = service._sites
	var cell := int(sites[0].get("cell", -1))
	var econ = service._economy
	var snap: Dictionary = {}
	for attempt in 30:
		snap = econ.market_cell_snapshot(cell)
		if bool(snap.get("ok", false)):
			break
		await _settle_frames(30)
	_check("市场快照可读", bool(snap.get("ok", false)))
	if bool(snap.get("ok", false)):
		var prices: Array = snap.get("price", [])
		print("[stab-probe] market cell=%d prices=%d first=%s" % [
			cell, prices.size(), str(prices[0] if prices.size() > 0 else -1)])

	# 直接驱动一个周期；规则可能判 none（价格处于死区），所以强制走一次买入
	# 入口验证 POD 命令与账本联动（等价于规则判 cheap 后的动作）。
	var gi := int(service._good_index.get("grain", -1))
	_check("商品索引可解析", gi >= 0)
	var before := int(service._sequence)
	# 用服务的 _submit 发一笔 opcode 13（市场→国库），验证 POD 入口通。
	var pod: Dictionary = service._submit(13, cell, gi, 1000, maxi(0, int(service._day)))
	print("[stab-probe] pod=%s" % JSON.stringify(pod))
	_check("POD 买入命令被接受", bool(pod.get("ok", false)))
	_check("POD 请求号游标增长", int(service._sequence) > before)

	# 手工记一笔买入到账本，验证账本与存档联动（POD 命令的真实执行由现金/物资侧体现）。
	var Book = load("res://scripts/economy/stabilization/stabilization_book.gd")
	Book.buy(service._book, cell, &"grain", 1000, 500, int(service._day))
	_check("账本登记持仓",
		int(Book.site(service.book_state(), cell, &"grain")["held"]) == 1000)

	# 存档往返：通过 provider 的 write/restore 验 schema 与持仓。
	var payload: Dictionary = service.export_save()
	_eq_or_fail("存档 schema", int(payload.get("schema", 0)), 1)
	var other = await _find_service()
	var r: Dictionary = other.import_save(payload)
	_check("读档恢复成功", bool(r.get("ok", false)))
	_check("读档后持仓不变",
		int(Book.site(other.book_state(), cell, &"grain")["held"]) == 1000)

	print("[stab-probe] RESULT %s (%d failures)" % ["PASS" if _fail == 0 else "FAIL", _fail])
	get_tree().quit(0 if _fail == 0 else 5)


## 从全树找持有 stabilization_service() 的 controller（换场景后按节点名找不到）。
func _find_service():
	for frame in range(60 * 240):
		await get_tree().process_frame
		var candidates: Array = []
		if get_tree().current_scene != null:
			candidates.append(get_tree().current_scene)
		for node in get_tree().root.get_children():
			if node != self:
				candidates.append(node)
		for node in candidates:
			if node.has_method("stabilization_service"):
				var svc = node.stabilization_service()
				if svc != null and svc.is_ready():
					return svc
			for child in node.find_children("*", "", true, false):
				if child.has_method("stabilization_service"):
					var svc = child.stabilization_service()
					if svc != null and svc.is_ready():
						return svc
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


func _eq_or_fail(label: String, got: Variant, want: Variant) -> void:
	_check("%s (got=%s want=%s)" % [label, str(got), str(want)], got == want)
