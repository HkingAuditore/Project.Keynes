extends Node
## 国债模块的运行时服务：把 `bond_book` 的账本接到真实世界的钱上。
##
## 分层：
##   `bond_ledger.gd`  纯算术
##   `bond_book.gd`    跨期状态，只产出"该转多少钱"
##   `cohort_picker.gd` 对手方解析（从人口快照里挑）
##   `country_bonds.gd`（本文件）唯一碰世界的一层：读国库、发经济命令、接日期信号
##
## 只服务玩家自己的国家。别的国家以后要走 AI 决策，不在这一层硬塞。
##
## 关闭方式：不实例化它（或删掉 `player_game.gd` 里那行 attach），
## 已有存档里的 `pkb5` 段会被忽略，游戏行为回到没有国债。

signal changed()
signal settled(event: Dictionary)
signal failed(code: String, detail: String)
## POD 命令走到终态：code 3=Committed, 5=RejectedAtExecution, 6=Faulted。
signal receipt_terminal(request_id: int, code: int, reason: String)

## 违约后果绑定（可选）：只提供只读状态给面板，账本不依赖它。
var _consequences: Node = null

const Ledger = preload("res://scripts/economy/bonds/bond_ledger.gd")
const Book = preload("res://scripts/economy/bonds/bond_book.gd")
const Picker = preload("res://scripts/economy/bonds/cohort_picker.gd")
const Ai = preload("res://scripts/economy/bonds/bond_ai.gd")

const SECTION_ID := "pkb5"
const MAX_COUNTERPARTY_CELLS := 24
const MIN_BASE := 1_000_000
const OPCODE_TRANSFER_TO_COHORT := 1
const OPCODE_TRANSFER_FROM_COHORT := 9
## POD 请求号从一段独立号段开始，避免和其它生产者撞号（撞号会被丢弃）。
const REQUEST_ID_BASE := 1 << 44

var _economy = null
var _country = null
var _controller = null
var _clock = null

var _book: Dictionary = Book.empty_book()
var _day := -1
var _handle := 0
var _slot := -1
var _sequence := 1
var _bound := false
## 读档时的账本槽位。绑定后真实槽位若与它不同（国家重排），把账本搬过去。
var _saved_slot := -1
var _last_error := ""
var _last_events: Array = []
var _issued_total := 0
var _paid_total := 0
## 已提交但还没确认执行的 POD 请求号，以及最近的回执。
var _pending_ids: Array = []
var _last_receipts: Array = []
## 严格对账台账：request_id -> {opcode, amount, handle, cohort, day, code, reason}。
## 提交时记期望，收到终态回执时填 code/reason。只增不改账本，删掉也不影响玩法。
var _receipt_ledger: Dictionary = {}
## 面板是可选的：没有 UI 层时国债照常结算，只是玩家看不到。
var _panel: Control = null


## 把面板挂到 UI 的模态层。由 player_game 在 bind 之后调用一次。
## 面板自己建控件、自己订阅信号，本模块只交出一个 `self`。
func attach_ui(layer: Node) -> void:
	if _panel != null or layer == null:
		return
	var panel_script = load("res://scripts/economy/bonds/bonds_panel.gd")
	if panel_script == null:
		return
	_panel = panel_script.new()
	_panel.name = "BondsPanel"
	layer.add_child(_panel)
	_panel.configure_layout()
	_panel.bind(self)


func bind(generator, runtime_host, player_controller, clock) -> void:
	if generator == null or runtime_host == null:
		return
	_economy = generator.get_economy_facade()
	_country = generator.get_country_facade()
	_controller = player_controller
	_clock = clock
	_bound = _economy != null and _country != null
	if not _bound:
		push_warning("[bond] 经济或国家门面不可用，国债模块保持休眠")
		return
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	refresh_identity()
	_reconcile_slot()
	# 新开局没有账本，从当天起算；读档则保留存档里的结算日，
	# 让「下次付息」的相对天数不因为读档而平移。
	if _day < 0 and _clock != null:
		_day = int(_clock.day_index())
	_warm_counterparty()
	print("[bond] 模块就绪 country_handle=%d slot=%d day=%d" % [_handle, _slot, _day])


func is_ready() -> bool:
	return _bound and _handle != 0


## 由 player_game 在挂载违约后果节点后注入。账本逻辑完全不读它。
func attach_consequences(node: Node) -> void:
	_consequences = node


func consequence_status() -> Dictionary:
	if _consequences != null and _consequences.has_method("status"):
		return _consequences.status()
	return {}


## 玩家国家句柄，给 AI 调度层排除自己用。
func player_handle() -> int:
	return _handle


## 玩家换国家 / 重新开局后重新取句柄。
func refresh_identity() -> void:
	if _economy == null or _controller == null:
		return
	_handle = int(_controller.get_player_country_handle()) \
		if _controller.has_method("get_player_country_handle") else 0
	_slot = _handle_to_slot(_handle)


func _handle_to_slot(handle: int) -> int:
	if handle == 0 or _country == null:
		return -1
	var snapshot: Dictionary = _country.snapshot(handle)
	if bool(snapshot.get("ok", false)):
		return int(snapshot.get("country_slot", -1))
	return -1


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	poll_receipts()
	_warm_counterparty()
	if not is_ready():
		refresh_identity()
	if not is_ready():
		return
	refresh_identity()
	settle(day_idx)


## 玩家发行。principal 是货币单位（1 单位 = 10000）。
## 返回 {ok, code, tranche, actual}
func issue(principal: int) -> Dictionary:
	return _issue_for(_handle, _slot, principal)


## 供 AI 调度层用的发行入口：账本按国家槽位隔离，命令打给指定国家句柄。
## 与玩家入口走同一条账本/命令路径，只是把国家和槽位换成别人的。
func issue_for(handle: int, principal: int) -> Dictionary:
	if handle == 0 or handle == _handle:
		return _fail("handle_invalid", "AI 发行需要一个非玩家的国家句柄")
	var slot := _handle_to_slot(handle)
	if slot < 0:
		return _fail("slot_missing", "该国家没有有效槽位")
	return _issue_for(handle, slot, principal)


func _issue_for(handle: int, slot: int, principal: int) -> Dictionary:
	if not is_ready() or slot < 0:
		return _fail("not_ready", "国债模块尚未就绪")
	if principal <= 0:
		return _fail("amount", "发行额必须为正")
	var day := maxi(0, _day)
	var picked := _pick_counterparty(handle)
	if not bool(picked.get("ok", false)):
		# 人口快照是读视图，刚开局或刚换日时可能还没发布。
		picked = _pick_counterparty(handle)
	if not bool(picked.get("ok", false)):
		return _fail("counterparty_missing", "找不到可认购的居民群体")
	var cash := int(picked.get("cash", 0))
	var actual := mini(principal, cash)
	if actual <= 0:
		return _fail("counterparty_cash", "该居民群体没有可用现金")

	var base := _annual_base(handle)
	if base <= 0:
		return _fail("warming_up", "经济数据尚未就绪，请稍后再试")
	var before := _book.duplicate(true)
	var result: Dictionary = Book.issue(_book, slot, actual, day, base,
		false, 0, Ledger.STANDARD_CAP_BP, Book.DEFAULT_TERM_DAYS,
		int(picked.get("handle", 0)))
	if not bool(result.get("ok", false)):
		_book = before
		var failed := _fail(String(result.get("code", "issue_failed")), "发行被账本拒绝")
		failed["base"] = base
		failed["debt_cap"] = Ledger.debt_cap(base)
		failed["debt"] = Book.outstanding(Book.country(_book, slot))
		failed["principal"] = actual
		return failed

	var submitted: Dictionary = _submit({
		"direction": "cohort_to_treasury",
		"amount": actual,
		"cohort_handle": int(picked.get("handle", 0)),
	}, day, handle)
	if not bool(submitted.get("ok", false)):
		_book = before
		return _fail(String(submitted.get("reason", "command_rejected")), "转账命令被拒绝")

	if handle == _handle:
		_issued_total += actual
	changed.emit()
	return {
		"ok": true,
		"code": "ok",
		"tranche": result["tranche"],
		"actual": actual,
		"requested": principal,
		"cohort_cash": cash,
		"slot": slot,
	}


## 提前偿还（到期也走这里）。
func repay(tranche_id: int) -> Dictionary:
	if not is_ready():
		return _fail("not_ready", "国债模块尚未就绪")
	var state := Book.country(_book, _slot)
	var tranche := Book.tranche_by_id(state, tranche_id)
	if tranche.is_empty():
		return _fail("tranche_missing", "没有这笔国债")
	var principal := int(tranche["principal"])
	var cash := _treasury_cash()
	if cash < principal:
		return _fail("treasury_cash", "国库现金不足：需要 %d，现有 %d" % [principal, cash])

	var before := _book.duplicate(true)
	var result: Dictionary = Book.repay(_book, _slot, tranche_id, maxi(0, _day))
	if not bool(result.get("ok", false)):
		_book = before
		return _fail(String(result.get("code", "repay_failed")), "偿还被账本拒绝")
	for transfer in result["transfers"]:
		var submitted := _submit(transfer, maxi(0, _day))
		if not bool(submitted.get("ok", false)):
			_book = before
			return _fail(String(submitted.get("reason", "command_rejected")), "转账命令被拒绝")
	changed.emit()
	return {"ok": true, "code": "ok", "principal": principal}


## 结算到指定日。没有到期债券时是 O(1) 早退。
func settle(day: int) -> Dictionary:
	if not is_ready():
		return {"ok": false, "code": "not_ready", "events": []}
	var state := Book.country(_book, _slot)
	var due := Book.next_due_day(state)
	if due < 0 or due > day:
		return {"ok": true, "code": "idle", "events": []}

	var report: Dictionary = Book.settle(_book, _slot, day, _treasury_cash())
	var events: Array = report.get("events", [])
	if events.is_empty():
		return {"ok": true, "code": "idle", "events": []}

	for transfer in report.get("transfers", []):
		var submitted := _submit(transfer, day)
		if not bool(submitted.get("ok", false)):
			_last_error = String(submitted.get("reason", "command_rejected"))
			failed.emit("transfer_rejected", _last_error)
	for event in events:
		if String(event.get("kind", "")) == "paid":
			_paid_total += int(event.get("amount", 0))
		_last_events.append(event)
		settled.emit(event)
	changed.emit()
	return {"ok": true, "code": "settled", "events": events}


## ---- AI 国家用的只读/带参入口 -------------------------------------------
## 这些函数让 AI 调度层不必接触账本内部；它们只读写账本，钱的变化仍走同一条
## POD 命令路径。玩家路径（issue/settle/repay）完全不调用它们，互不影响。

## 给 `bond_ai.decide()` 的输入。债务上限与冷却期在这里算好，决策规则保持纯函数。
func ai_view(handle: int) -> Dictionary:
	var slot := _handle_to_slot(handle)
	if slot < 0:
		return {}
	var state := Book.country(_book, slot)
	# 必须用真实财政基数：_annual_base 在财政未就绪时会回退成「国库现金 x2」，
	# 代入 50% 阈值后恰好等于现金本身，会让所有国家永远判为 funded。
	var base := _fiscal_base(handle)
	var last := Book.last_start_day(state)
	return {
		"day": maxi(0, _day),
		"cash": _treasury_cash(handle),
		"annual_base": base,
		"debt": Book.outstanding(state),
		"cap": Ledger.debt_cap(base),
		"next_issue_day": last + Ai.COOLDOWN_DAYS if last >= 0 else -1,
	}


## AI 国家的付息结算。与玩家 settle 的区别：不累加玩家的 _paid_total，
## 不发玩家面板的 settled 信号（用独立信号 ai_settled）。
signal ai_settled(handle: int, event: Dictionary)


func settle_for(handle: int, day: int) -> Dictionary:
	if not is_ready():
		return {"ok": false, "code": "not_ready", "events": []}
	var slot := _handle_to_slot(handle)
	if slot < 0:
		return {"ok": false, "code": "slot_missing", "events": []}
	var state := Book.country(_book, slot)
	var due := Book.next_due_day(state)
	if due < 0 or due > day:
		return {"ok": true, "code": "idle", "events": []}
	var report: Dictionary = Book.settle(_book, slot, day, _treasury_cash(handle))
	var events: Array = report.get("events", [])
	if events.is_empty():
		return {"ok": true, "code": "idle", "events": []}
	for transfer in report.get("transfers", []):
		var submitted := _submit(transfer, day, handle)
		if not bool(submitted.get("ok", false)):
			_last_error = String(submitted.get("reason", "command_rejected"))
			failed.emit("ai_transfer_rejected", _last_error)
	for event in events:
		ai_settled.emit(handle, event)
	changed.emit()
	return {"ok": true, "code": "settled", "events": events}


## 到期的本金：AI 国家付不出就展期一期并记 miss，避免债务卡在上限再也发不出。
func roll_matured_for(handle: int, day: int) -> Dictionary:
	var slot := _handle_to_slot(handle)
	if slot < 0:
		return {"ok": false, "code": "slot_missing", "rolled": []}
	var state := Book.country(_book, slot)
	var rolled: Array = []
	for tranche_id in Book.matured(state, day):
		var result := Book.roll(_book, slot, tranche_id, Book.DEFAULT_TERM_DAYS)
		if bool(result.get("ok", false)):
			rolled.append(tranche_id)
	if not rolled.is_empty():
		changed.emit()
	return {"ok": true, "code": "ok", "rolled": rolled}


## 只读快照：给自检和调试看某个 AI 国家的债，不暴露账本对象本身。
func status_for(handle: int) -> Dictionary:
	var slot := _handle_to_slot(handle)
	if slot < 0:
		return {}
	var state := Book.country(_book, slot)
	return {
		"slot": slot,
		"outstanding": Book.outstanding(state),
		"next_due_day": Book.next_due_day(state),
		"last_start_day": Book.last_start_day(state),
		"misses": int(state["misses"]),
		"defaults": int(state["defaults"]),
		"tranche_count": (state["tranches"] as Array).size(),
	}




## 收取 POD 回执：只保留最近 16 条，给 UI / 诊断看命令到底有没有执行。
func poll_receipts() -> Array:
	if _economy == null:
		return _last_receipts
	var world_ext = _economy._world_ext if _economy != null else null
	if world_ext == null or not world_ext.has_method("poll_economy_pod_receipts"):
		return _last_receipts
	var page: Dictionary = world_ext.poll_economy_pod_receipts(32)
	if not bool(page.get("ok", false)):
		return _last_receipts
	for row in page.get("receipts", []):
		var request_id := int(row.get("request_id", 0))
		var code := int(row.get("code", 0))
		var reason := String(row.get("reason", ""))
		if not _receipt_ledger.has(request_id) and not _pending_ids.has(request_id):
			continue
		# 终态回执会覆盖 Accepted：同一 request_id 可能先报 Accepted(1)，
		# 日提交后再报 Committed(3)/Rejected(5)。两者都留流水，台账只记终态。
		if _receipt_ledger.has(request_id):
			var entry: Dictionary = _receipt_ledger[request_id]
			entry["code"] = code
			entry["reason"] = reason
			_receipt_ledger[request_id] = entry
		if code >= 3:
			_pending_ids.erase(request_id)
			receipt_terminal.emit(request_id, code, reason)
		_last_receipts.append({
			"request_id": request_id,
			"opcode": int(row.get("opcode", 0)),
			"code": code,
			"reason": reason,
		})
	while _last_receipts.size() > 16:
		_last_receipts.pop_front()
	return _last_receipts

## 诊断用：把原始回执页读出来（会消费队列，只在探针里调用）。
func debug_receipts() -> Dictionary:
	var world_ext = _economy._world_ext if _economy != null else null
	if world_ext == null or not world_ext.has_method("poll_economy_pod_receipts"):
		return {"ok": false}
	return world_ext.poll_economy_pod_receipts(32)


## POD 命令的严格对账：把提交过的每笔请求按终态分类。
##
## code 语义（见 runtime_economy_pod.h）：
##   0=未见回执 1=Accepted 2=Pending（都算 pending）
##   3=Committed（成功） 4=RejectedAtAdmission 5=RejectedAtExecution 6=Faulted
##
## 注意回执队列是全局的、poll 会消费它：本模块只认自己台账里的 request_id，
## 别人的命令不算。返回 committed/rejected/pending 计数与异常明细。
func reconciliation() -> Dictionary:
	var committed := 0
	var rejected := 0
	var pending := 0
	var failures: Array = []
	for id in _receipt_ledger.keys():
		var code := int((_receipt_ledger[id] as Dictionary).get("code", 0))
		if code == 3:
			committed += 1
		elif code >= 4:
			rejected += 1
			var entry: Dictionary = _receipt_ledger[id]
			failures.append({
				"request_id": id, "code": code,
				"reason": String(entry.get("reason", "")),
				"amount": int(entry.get("amount", 0)),
			})
		else:
			pending += 1
	return {
		"total": _receipt_ledger.size(),
		"committed": committed,
		"rejected": rejected,
		"pending": pending,
		"all_settled": rejected == 0 and pending == 0 and committed > 0,
		"failures": failures,
	}


## 只读快照，给 UI / 调试用。
func status() -> Dictionary:
	var state := Book.country(_book, _slot)
	var debt := Book.outstanding(state)
	var base := _annual_base() if is_ready() else 0
	var tranches: Array = []
	for tranche in state["tranches"]:
		tranches.append(tranche.duplicate(true))
	return {
		"ok": is_ready(),
		"day": _day,
		"outstanding": debt,
		"treasury_cash": _treasury_cash(),
		"annual_base": base,
		"debt_cap": Ledger.debt_cap(base),
		"debt_ratio_bp": Ledger.debt_ratio_bp(debt, base),
		"rating": Ledger.rating(debt, base, int(state["defaults"])),
		"defaults": int(state["defaults"]),
		"misses": int(state["misses"]),
		"next_due_day": Book.next_due_day(state),
		"tranches": tranches,
		"issued_total": _issued_total,
		"paid_total": _paid_total,
		"last_error": _last_error,
		"last_events": _last_events.duplicate(true),
	"receipts": _last_receipts.duplicate(true),
	"pending_requests": _pending_ids.size(),
	"receipt_reconciliation": reconciliation(),
	}


func book_state() -> Dictionary:
	return Book.to_dict(_book)


func restore_book(payload: Dictionary) -> Dictionary:
	var result: Dictionary = Book.from_dict(payload)
	if not bool(result.get("ok", false)):
		return result
	_book = result["book"]
	changed.emit()
	return {"ok": true, "code": "ok"}


## 存档段内容。字段固定、全部是整数，方便跨版本比较与哈希。
func export_save() -> Dictionary:
	return {
		"schema": 1,
		"book": Book.to_dict(_book),
		"slot": _slot,
		"day": _day,
		"issued_total": _issued_total,
		"paid_total": _paid_total,
		# POD 请求号游标必须一起过档，否则读档后的第一批命令会撞号被丢弃。
		"sequence": _sequence,
	}


## 读档恢复。只碰账本与计数器，不读国库、不发命令——世界此时还没就绪。
func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		return _fail("pkb5_schema", "国债存档版本不受支持")
	var result: Dictionary = Book.from_dict(payload.get("book", {}))
	if not bool(result.get("ok", false)):
		return _fail("pkb5_book", "国债账本无法恢复：%s" % String(result.get("code", "")))
	_book = result["book"]
	_saved_slot = int(payload.get("slot", -1))
	_slot = _saved_slot
	_day = int(payload.get("day", -1))
	_issued_total = int(payload.get("issued_total", 0))
	_paid_total = int(payload.get("paid_total", 0))
	_sequence = maxi(1, int(payload.get("sequence", 1)))
	# 存档时还没回执的请求属于上一局世界，读档后不再追。
	_pending_ids.clear()
	_last_receipts.clear()
	# 对账台账同样属于旧世界（回执队列随世界重建），清空；schema 不变。
	_receipt_ledger.clear()
	changed.emit()
	return {"ok": true, "code": "ok"}


## 读档后国家槽位可能变化（同一个句柄落在别的槽）。把账本搬到当前槽位，
## 而不是让玩家的债「凭空消失」。目标槽已有账本时保留两者并告警，不静默覆盖。
func _reconcile_slot() -> void:
	if _saved_slot < 0 or _slot < 0 or _saved_slot == _slot:
		return
	var countries: Dictionary = _book["countries"]
	if countries.has(_saved_slot):
		if countries.has(_slot) and not (countries[_slot]["tranches"] as Array).is_empty():
			push_warning("[bond] 槽位 %d 与读档槽位 %d 都有账本，保留两者" % [_slot, _saved_slot])
		else:
			countries[_slot] = countries[_saved_slot]
			countries.erase(_saved_slot)
			print("[bond] 账本槽位 %d -> %d" % [_saved_slot, _slot])
	_saved_slot = _slot


func _treasury_cash(handle: int = -1) -> int:
	if not is_ready():
		return 0
	if handle < 0:
		handle = _handle
	var snapshot: Dictionary = _country.treasury_snapshot(handle)
	if not bool(snapshot.get("ok", false)):
		return 0
	return int(snapshot.get("cash", 0))


## 预热一次人口读视图：`population_cell_snapshot` 是提交型读查询，
## 第一次调用常常只拿到 pending；提前在绑定时和换日时各调一次，
## 玩家点「发行」时就已经命中缓存。
func _warm_counterparty(handle: int = -1) -> void:
	if not is_ready():
		return
	if handle < 0:
		handle = _handle
	var snapshot: Dictionary = _country.snapshot(handle)
	var cells: PackedInt32Array = snapshot.get("territory_cells", PackedInt32Array())
	if cells.is_empty():
		return
	_economy.population_cell_snapshot(int(cells[0]), true)


## 对手方：在国土前若干格里找人口最多、且手里有钱的 cohort。
func _pick_counterparty(handle: int = -1) -> Dictionary:
	if handle < 0:
		handle = _handle
	var snapshot: Dictionary = _country.snapshot(handle)
	var cells: PackedInt32Array = snapshot.get("territory_cells", PackedInt32Array())
	if cells.is_empty():
		return {"ok": false}
	var candidates: Array = []
	var limit := mini(cells.size(), MAX_COUNTERPARTY_CELLS)
	for i in limit:
		var cell := int(cells[i])
		var population: Dictionary = _economy.population_cell_snapshot(cell, true)
		candidates.append([cell, population])
	var picked: Dictionary = Picker.primary_across(candidates)
	if not bool(picked.get("ok", false)):
		return {"ok": false}
	if int(picked.get("cash", 0)) <= 0:
		# 人口最多的群体没钱时，退而求其次找一个有钱的。
		for item in candidates:
			var single: Dictionary = Picker.primary(item[1])
			if bool(single.get("ok", false)) and int(single.get("cash", 0)) > 0:
				single["cell"] = int(item[0])
				return single
		return {"ok": false}
	return picked


## 债务口径的参考基数：三年财政收入。
##
## 起初试过「总产出 × 360」，但 `output_per_day` 的量纲不是货币单位，
## 算出来的上限只有国库的百分之一，发不出有意义的债。财政快照的
## `collected` 是实打实的货币，按天收税额 × 360 × 3 作参考最稳，
## 也是现实里常见的「债务不超过三年财政收入」口径。
##
## 拿不到财政数据时退回「国库现金 × 2」；都没有返回 0，由调用方判定
## 「世界还在启动」。等真正的年度 GDP 可用，只改这一个函数。
## 只返回真实财政口径的三年收入；财政还没结算过就返回 0。
## AI 决策必须用这个，不能用带现金回退的 _annual_base（见 ai_view 注释）。
func _fiscal_base(handle: int = -1) -> int:
	if not is_ready():
		return 0
	if handle < 0:
		handle = _handle
	var fiscal: Dictionary = _country.fiscal_snapshot(handle)
	if bool(fiscal.get("ok", false)) and bool(fiscal.get("has_settlement", false)):
		var daily := 0
		for value in fiscal.get("collected", PackedInt64Array()):
			daily += int(value)
		if daily > 0:
			return maxi(daily * 360 * 3, MIN_BASE)
	return 0


func _annual_base(handle: int = -1) -> int:
	if not is_ready():
		return 0
	if handle < 0:
		handle = _handle
	var base := _fiscal_base(handle)
	if base <= 0:
		var cash := _treasury_cash(handle)
		if cash > 0:
			base = cash * 2
	if base <= 0:
		return 0
	return maxi(base, MIN_BASE)


## 把账本的一条转账指令换成经济命令。
##
## 走 POD 生产入口：StageOps 成为生产写入边界后，旧的 `submit_economy_commands`
## 会返回 `economy_legacy_ingress_disabled`。POD 入口接受 1/9 两个转账操作码，
## 只要求 request_id 非零且不重复，所以这里用一段独立号段避免和其他生产者撞号。
func _submit(transfer: Dictionary, day: int, handle: int = -1) -> Dictionary:
	if handle < 0:
		handle = _handle
	var amount := int(transfer.get("amount", 0))
	var cohort := int(transfer.get("cohort_handle", 0))
	if amount <= 0:
		return {"ok": true, "skipped": true}
	if cohort == 0:
		return {"ok": false, "reason": "cohort_missing"}
	var from_cohort := String(transfer.get("direction", "")) == "cohort_to_treasury"
	var opcode := OPCODE_TRANSFER_FROM_COHORT if from_cohort else OPCODE_TRANSFER_TO_COHORT
	var world_ext = _economy._world_ext if _economy != null else null
	if world_ext == null:
		return {"ok": false, "reason": "world_ext_missing"}
	if world_ext.has_method("submit_economy_pod_commands"):
		var request_id := REQUEST_ID_BASE + _sequence
		_sequence += 1
		var batch := {
			"request_ids": PackedInt64Array([request_id]),
			"opcodes": PackedInt32Array([opcode]),
			"payload0s": PackedInt64Array([amount]),
			"payload1s": PackedInt64Array([handle]),
			"target_cohorts": PackedInt64Array([cohort]),
		}
		var pod: Dictionary = world_ext.submit_economy_pod_commands(batch)
		if bool(pod.get("ok", false)):
			pod["request_id"] = request_id
			_pending_ids.append(request_id)
			_receipt_ledger[request_id] = {
				"opcode": opcode, "amount": amount, "handle": handle,
				"cohort": cohort, "day": day, "direction": transfer.get("direction", ""),
				"code": 0, "reason": "",
			}
		return pod
	# 老 DLL 没有 POD 入口时退回旧批量提交。
	var result: Dictionary
	if from_cohort:
		result = _economy.transfer_cohort_cash_to_country(cohort, handle, amount, day, _sequence)
	else:
		result = _economy.transfer_country_cash_to_cohort(handle, cohort, amount, day, _sequence)
	_sequence += 1
	return result


func _fail(code: String, detail: String) -> Dictionary:
	_last_error = code
	failed.emit(code, detail)
	return {"ok": false, "code": code, "message": detail}
