extends Node
## 生态退化/修复服务：模块自持逐格生态存量，纯派生，不碰原生生态数据。
##
## 项目没有逐格地力/森林储备字段，所以生态是**本模块的派生状态**：
## 靠开采量推算退化、靠修复投入恢复。退化标签写进标签层（可选），
## 供事件/AI 只读。删掉节点即关闭，主线不受影响。
##
## 存档段 pke1。带迟滞、永远留修复路径，无不可逆死局。

signal degraded(cell: int, level: int)
signal restored(cell: int, stock: int)

const Rules = preload("res://scripts/ecology/ecology_rules.gd")
const SaveProvider = preload("res://scripts/ecology/ecology_save_provider.gd")

const SECTION_ID := "pke1"

var _clock = null
var _tag_service = null
var _bound := false
var _day := -1
## cells[cell] = {stock, degraded, extraction, restoration, last_day}
var _cells: Dictionary = {}
var enabled := true


func bind(clock, tags_service = null) -> void:
	_clock = clock
	_tag_service = tags_service
	_bound = true
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null:
		_day = int(_clock.day_index())


func is_ready() -> bool:
	return _bound


static func ensure_registered(save_service) -> Dictionary:
	return SaveProvider.ensure_registered(save_service)


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled:
		run_cycle(day_idx)


## 登记一个受监控的地块（初始满生态）。
func monitor(cell: int) -> void:
	if _cells.has(cell):
		return
	_cells[cell] = {"stock": Rules.MAX_STOCK, "degraded": false,
		"extraction": 0, "restoration": 0, "last_day": maxi(0, _day)}


## 记录开采/修复投入（由调用方按经济数据统计后写入）。
func record(cell: int, extraction: int, restoration: int) -> void:
	monitor(cell)
	var entry: Dictionary = _cells[cell]
	entry["extraction"] = int(entry["extraction"]) + maxi(0, extraction)
	entry["restoration"] = int(entry["restoration"]) + maxi(0, restoration)
	_cells[cell] = entry


func run_cycle(day: int = -1) -> Dictionary:
	if day < 0:
		day = maxi(0, _day)
	var report := {"ok": is_ready(), "day": day, "changed": []}
	if not enabled:
		return report
	for cell in _cells.keys():
		var entry: Dictionary = _cells[cell]
		var r: Dictionary = Rules.step({
			"stock": int(entry["stock"]), "extraction": int(entry["extraction"]),
			"restoration": int(entry["restoration"]), "day": day,
		})
		var was := bool(entry["degraded"])
		entry["stock"] = int(r["stock"])
		entry["degraded"] = bool(r["degraded"])
		entry["extraction"] = 0
		entry["restoration"] = 0
		entry["last_day"] = day
		_cells[cell] = entry
		if bool(r["changed"]) or was != bool(r["degraded"]):
			report["changed"].append({"cell": cell, "stock": int(r["stock"]),
				"degraded": bool(r["degraded"])})
			if was != bool(r["degraded"]):
				if bool(r["degraded"]):
					degraded.emit(int(cell), int(r["stock"]))
				else:
					restored.emit(int(cell), int(r["stock"]))
	return report


func stock_of(cell: int) -> int:
	return int((_cells.get(cell, {}) as Dictionary).get("stock", Rules.MAX_STOCK))


func is_degraded(cell: int) -> bool:
	return bool((_cells.get(cell, {}) as Dictionary).get("degraded", false))


func yield_penalty_bp(cell: int) -> int:
	return Rules.yield_penalty_bp(stock_of(cell))


func status() -> Dictionary:
	var cells: Array = []
	for cell in _cells.keys():
		var entry: Dictionary = _cells[cell].duplicate(true)
		entry["cell"] = int(cell)
		cells.append(entry)
	return {"ok": is_ready(), "day": _day, "cells": cells}


func export_save() -> Dictionary:
	var cells := {}
	for key in _cells.keys():
		cells[str(key)] = (_cells[key] as Dictionary).duplicate(true)
	return {"schema": 1, "cells": cells, "day": _day}


func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		return {"ok": false, "code": "pke1_schema"}
	_cells.clear()
	for key in (payload.get("cells", {}) as Dictionary).keys():
		_cells[int(str(key))] = (payload["cells"][key] as Dictionary).duplicate(true)
	_day = int(payload.get("day", -1))
	return {"ok": true, "code": "ok"}
