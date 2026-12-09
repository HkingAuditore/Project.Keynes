extends Node
## 生态退化/修复服务：以游戏**真实逐格储量**为准，退化会真实压低自然资源再生。
##
## 早期版本注释说"项目没有逐格储量字段"，早已过时：MapData 有
## res_timber_reserve_arr / res_fertile_soil_reserve_arr，由原生
## run_natural_resource_pass 每日推进。现在生态 stock 由这些真实储量归一化而来，
## 退化时通过原生 ECONOMY 域 modifier 压低再生系数——图表动，环境也真的动。
## 修复投入则提交再生增益，让真实储量自然恢复，不手改原生数组。
##
## 迟滞仍保留（40% 退化 / 60% 恢复），永远留修复路径，无不可逆死局。
## 存档段 pke1 只存历史投入，真实状态以世界为准。

signal degraded(cell: int, level: int)
signal restored(cell: int, stock: int)

const Rules = preload("res://scripts/ecology/ecology_rules.gd")
const SaveProvider = preload("res://scripts/ecology/ecology_save_provider.gd")

const SECTION_ID := "pke1"
## 原生地块级再生减益模板（Subtract 1.0，真实幅度由 magnitude_q16 给出）。
const REGEN_CUT_KEY := &"economy.city.resource.regen_factor.cut"
const REGEN_GAIN_KEY := &"economy.city.resource.regen_factor"
const ECONOMY_DOMAIN := 2
const GROUP_SCOPE := 1
const CUT_SOURCE_TYPE := 0x45434F4C  # 'ECOL'
const GAIN_SOURCE_TYPE := 0x45434F52  # 'ECOG'
const PRODUCER_ID := 193
const Q16_ONE := 65536
## 四时系数：冬季再生更弱、春季更强；与原生季节系统叠加。
const SEASON_CUT_FACTOR := [1.10, 0.85, 0.95, 1.20]

var _clock = null
var _tag_service = null
var _bound := false
var _day := -1
var _world_map = null
var _modifier_facade = null
var _baselines: Dictionary = {}
var _world_rows: Dictionary = {}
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


## 接上真实世界。删掉这一处调用，生态退回纯派生模式（旧行为），不破坏主线。
func bind_world(map, modifier_facade) -> void:
	_world_map = map
	_modifier_facade = modifier_facade
	if map == null:
		return
	for cell in _cells.keys():
		_capture_baseline(int(cell))
		_sync_cell_from_world(int(cell))


func _real_reserve(cell: int) -> float:
	if _world_map == null:
		return -1.0
	var timber = _world_map.get("res_timber_reserve_arr")
	var soil = _world_map.get("res_fertile_soil_reserve_arr")
	var total := 0.0
	if timber is PackedFloat32Array and cell >= 0 and cell < timber.size():
		total += maxf(0.0, float(timber[cell]))
	if soil is PackedFloat32Array and cell >= 0 and cell < soil.size():
		total += maxf(0.0, float(soil[cell]))
	return total


func _capture_baseline(cell: int) -> void:
	if _baselines.has(cell):
		return
	var real := _real_reserve(cell)
	if real > 0.0:
		_baselines[cell] = real


## 用真实储量刷新生态 stock。原生 pass 每日推进储量，图表与状态都读同一份数据。
func _sync_cell_from_world(cell: int) -> bool:
	if _world_map == null:
		return false
	var real := _real_reserve(cell)
	if real < 0.0:
		return false
	_capture_baseline(cell)
	var baseline := maxf(float(_baselines.get(cell, real)), 1.0)
	var ratio := clampf(real / baseline, 0.0, 1.0)
	if not _cells.has(cell):
		monitor(cell)
	var entry: Dictionary = _cells[cell]
	entry["stock"] = int(round(ratio * float(Rules.MAX_STOCK)))
	entry["real_reserve"] = real
	entry["baseline"] = baseline
	_cells[cell] = entry
	return true


func _season_index() -> int:
	if _clock == null or not _clock.has_method("season_index"):
		return 0
	return clampi(int(_clock.season_index()), 0, 3)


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
	_capture_baseline(cell)
	_sync_cell_from_world(cell)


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
		# 先以真实储量为准，再套迟滞判定。record() 的投入只作为当天的
		# 额外生态压力提示，不再伪造长期存量——原生 pass 才是储量权威。
		_sync_cell_from_world(int(cell))
		var entry: Dictionary = _cells[cell]
		var restoration_input := int(entry["restoration"])
		var r: Dictionary = Rules.step({
			"stock": int(entry["stock"]), "extraction": 0,
			"restoration": 0, "day": day,
		})
		var was := bool(entry["degraded"])
		entry["stock"] = int(r["stock"])
		entry["degraded"] = bool(r["degraded"])
		entry["extraction"] = 0
		entry["restoration"] = 0
		entry["last_day"] = day
		_cells[cell] = entry
		_apply_world_effect(int(cell), bool(r["degraded"]))
		if restoration_input > 0:
			_apply_restoration(int(cell), restoration_input)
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


## 退化 -> 真实压低该地块的自然资源再生；恢复 -> 撤销。不同于旧版只发信号。
func _apply_world_effect(cell: int, degraded: bool) -> void:
	if _modifier_facade == null or not bool(_modifier_facade.is_configured()):
		return
	var day := _today()
	if not degraded:
		_clear_cell_rows(cell, CUT_SOURCE_TYPE, day)
		_world_rows.erase(cell)
		return
	if _world_rows.has(cell):
		return  # 已施加；UniqueSource 保证不叠加
	var severity := 1.0 - clampf(float(stock_of(cell)) / float(Rules.MAX_STOCK), 0.0, 1.0)
	var season: float = float(SEASON_CUT_FACTOR[_season_index()])
	var magnitude := clampf((0.25 + severity * 0.5) * season, 0.1, 1.0)
	var request_id: int = _modifier_facade.queue_apply(
		REGEN_CUT_KEY,
		{"domain": ECONOMY_DOMAIN, "scope": GROUP_SCOPE, "group_handle": cell},
		{"type": CUT_SOURCE_TYPE, "id": cell},
		-1, 1, day, PRODUCER_ID, int(magnitude * float(Q16_ONE)))
	if request_id > 0:
		_world_rows[cell] = true


## 修复工程：提交再生增益而非手改 MapData，真实储量由原生 pass 自然回升。
func _apply_restoration(cell: int, amount: int) -> void:
	if _modifier_facade == null or not bool(_modifier_facade.is_configured()) \
			or amount <= 0:
		return
	var magnitude := clampf(1.0 + float(amount) / 100000.0, 1.0, 3.0)
	_modifier_facade.queue_apply(
		REGEN_GAIN_KEY,
		{"domain": ECONOMY_DOMAIN, "scope": GROUP_SCOPE, "group_handle": cell},
		{"type": GAIN_SOURCE_TYPE, "id": cell},
		30, 1, _today(), PRODUCER_ID, int(magnitude * float(Q16_ONE)))


func _clear_cell_rows(cell: int, source_type: int, day: int) -> int:
	if _modifier_facade == null:
		return 0
	var listed: Dictionary = _modifier_facade.list_for_target(ECONOMY_DOMAIN, 0, &"")
	if not bool(listed.get("ok", true)):
		return 0
	var handles := PackedInt64Array(listed.get("handles",
		listed.get("modifier_handles", PackedInt64Array())))
	var groups := PackedInt64Array(listed.get("group_handles", PackedInt64Array()))
	var types := PackedInt64Array(listed.get("source_types", PackedInt64Array()))
	var removed := 0
	for index in range(handles.size()):
		if index < groups.size() and int(groups[index]) != cell:
			continue
		if index < types.size() and int(types[index]) != source_type:
			continue
		if _modifier_facade.queue_remove(int(handles[index]), ECONOMY_DOMAIN,
				day, PRODUCER_ID) > 0:
			removed += 1
	return removed


func _today() -> int:
	if _clock != null and _clock.has_method("day_index"):
		return int(_clock.day_index())
	return _day


func status() -> Dictionary:
	var cells: Array = []
	for cell in _cells.keys():
		var entry: Dictionary = _cells[cell].duplicate(true)
		entry["cell"] = int(cell)
		cells.append(entry)
	return {"ok": is_ready(), "day": _day, "cells": cells,
		"world_linked": _world_map != null, "season": _season_index(),
		"regen_rows": _world_rows.size()}


func export_save() -> Dictionary:
	var cells := {}
	for key in _cells.keys():
		cells[str(key)] = (_cells[key] as Dictionary).duplicate(true)
	return {"schema": 1, "cells": cells, "day": _day}


func import_save(payload: Dictionary) -> Dictionary:
	if int(payload.get("schema", 0)) != 1:
		return {"ok": false, "code": "pke1_schema"}
	_cells.clear()
	_baselines.clear()
	_world_rows.clear()
	for key in (payload.get("cells", {}) as Dictionary).keys():
		_cells[int(str(key))] = (payload["cells"][key] as Dictionary).duplicate(true)
	_day = int(payload.get("day", -1))
	# 读档后以真实储量重新取基线；下次 run_cycle 会同步并重建 modifier。
	if _world_map != null:
		bind_world(_world_map, _modifier_facade)
	return {"ok": true, "code": "ok"}
