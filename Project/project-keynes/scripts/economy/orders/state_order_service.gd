extends Node
## 国家订单服务：到期的长期采购走 POD opcode 13（市场→国库）自动买货。
##
## 纯规则+账本见 state_order_book.gd；本层是唯一碰世界的一层。
## 与平准仓同用 opcode 13 但逻辑独立：平准仓是价格触发的双向操作，
## 国家订单是固定周期的单向采购。删掉节点即关闭，不影响平准仓。
##
## 存档段 pkb7，与 pkb5/pkb6 完全隔离。

signal executed(id: int, cell: int, good_id: StringName, qty: int)
signal failed(code: String, detail: String)

const Book = preload("res://scripts/economy/orders/state_order_book.gd")
const SaveProvider = preload("res://scripts/economy/orders/state_order_save_provider.gd")

const SECTION_ID := "pkb7"
const OPCODE_MARKET_GOOD_TO_COUNTRY := 13
const REQUEST_ID_BASE := 1 << 46

var _economy = null
var _controller = null
var _clock = null
var _bound := false
var _day := -1
var _sequence := 1
var _book: Dictionary = Book.empty_book()

var enabled := true
var last_report: Dictionary = {}


func bind(generator, player_controller, clock) -> void:
	if generator == null:
		return
	_economy = generator.get_economy_facade()
	_controller = player_controller
	_clock = clock
	_bound = _economy != null
	if not _bound:
		return
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null and _day < 0:
		_day = int(_clock.day_index())
	print("[state-order] 就绪 day=%d" % _day)


func is_ready() -> bool:
	return _bound


## 存档 provider 注册（在 player_game 的 bind_runtime 之前调用）。
static func ensure_registered(save_service) -> Dictionary:
	return SaveProvider.ensure_registered(save_service)


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled:
		run_cycle(day_idx)


func place(cell: int, good_id: StringName, qty: int,
		period: int = Book.DEFAULT_PERIOD) -> Dictionary:
	var r: Dictionary = Book.place(_book, cell, good_id, qty, period, maxi(0, _day))
	if bool(r.get("ok", false)):
		changed_book()
	return r


func cancel(id: int) -> Dictionary:
	var r: Dictionary = Book.cancel(_book, id)
	if bool(r.get("ok", false)):
		changed_book()
	return r


func set_enabled(id: int, value: bool) -> Dictionary:
	var r: Dictionary = Book.set_enabled(_book, id, value)
	if bool(r.get("ok", false)):
		changed_book()
	return r


func changed_book() -> void:
	pass  # 预留给 UI 信号；账本变化本身不需要刷新模拟。


func run_cycle(day: int = -1) -> Dictionary:
	if day < 0:
		day = maxi(0, _day)
	var report := {"ok": is_ready(), "day": day, "executed": [], "errors": []}
	if not enabled or not bool(report["ok"]):
		last_report = report
		return report
	for id in Book.due(_book, day):
		var order: Dictionary = Book.country_order(_book, int(id))
		if order.is_empty():
			continue
		var cell := int(order["cell"])
		var gi := _good_index(String(order["good_id"]))
		if gi < 0:
			report["errors"].append({"id": id, "code": "good_missing"})
			continue
		var pod: Dictionary = _submit(cell, gi, int(order["qty"]), day)
		if not bool(pod.get("ok", false)):
			report["errors"].append({"id": id, "code": str(pod.get("code", ""))})
			failed.emit("pod_rejected", str(pod.get("code", "")))
			continue
		# 成本按订单数量 × 单价 1 记（真实金额由经济侧结算，本层只记执行次数）。
		Book.record(_book, int(id), int(order["qty"]))
		report["executed"].append({"id": id, "cell": cell,
			"good_id": String(order["good_id"]), "qty": int(order["qty"])})
		executed.emit(int(id), cell, StringName(order["good_id"]), int(order["qty"]))
	last_report = report
	return report


func _good_index(good_id: String) -> int:
	if _economy == null:
		return -1
	var goods: PackedStringArray = _economy.good_ids()
	return goods.find(good_id)


func _submit(cell: int, good_idx: int, qty: int, day: int) -> Dictionary:
	var world_ext = _economy._world_ext if _economy != null else null
	if world_ext == null or not world_ext.has_method("submit_economy_pod_commands"):
		return {"ok": false, "code": "pod_unavailable"}
	var handle := 0
	if _controller != null and _controller.has_method("get_player_country_handle"):
		handle = int(_controller.get_player_country_handle())
	if handle == 0:
		return {"ok": false, "code": "handle_missing"}
	var request_id := REQUEST_ID_BASE + _sequence
	_sequence += 1
	var batch := {
		"request_ids": PackedInt64Array([request_id]),
		"opcodes": PackedInt32Array([OPCODE_MARKET_GOOD_TO_COUNTRY]),
		"payload0s": PackedInt64Array([qty]),
		"target_cells": PackedInt32Array([cell]),
		"target_countries": PackedInt64Array([good_idx]),
		"target_cohorts": PackedInt64Array([handle]),
	}
	var result: Dictionary = world_ext.submit_economy_pod_commands(batch)
	if bool(result.get("ok", false)):
		result["request_id"] = request_id
	return result


## 只读快照 / 存档。
func status() -> Dictionary:
	var orders: Array = []
	for id in (_book["orders"] as Dictionary).keys():
		orders.append(Book.country_order(_book, int(id)).duplicate(true))
	return {"ok": is_ready(), "day": _day, "sequence": _sequence,
		"orders": orders, "total_spent": int(_book["total_spent"]),
		"last_report": last_report.duplicate(true)}


func book_state() -> Dictionary:
	return Book.to_dict(_book)


func export_save() -> Dictionary:
	return {"schema": 1, "book": Book.to_dict(_book), "day": _day}


func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		failed.emit("pkb7_schema", "版本不受支持")
		return {"ok": false, "code": "pkb7_schema"}
	var result: Dictionary = Book.from_dict(payload.get("book", {}))
	if not bool(result.get("ok", false)):
		failed.emit("pkb7_book", "账本无法恢复")
		return {"ok": false, "code": "pkb7_book"}
	_book = result["book"]
	_day = int(payload.get("day", -1))
	return {"ok": true, "code": "ok"}
