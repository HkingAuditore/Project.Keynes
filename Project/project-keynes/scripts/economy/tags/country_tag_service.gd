extends Node
## 派生标签服务层：采集已发布快照 → 纯规则派生 → 瞬时缓存，供事件/AI/UI 只读。
##
## 松耦合：只读 economy_facade / country_facade 的已发布视图，不写任何模拟状态；
## 不 require 任何玩法模块（国债/平准仓/凭证都不认识）。需要国债债务时通过
## 可选注入的 provider 读取，缺失则用 0（退化为「无高负债标签」），不报错。
##
## **零存档段**：标签按日派生、缓存瞬时内存、读档后自然重建。这正是 §4.3 的设计——
## 避开《天有四时》「中途加 Mod 旧档缺地图高度」的坑。
##
## 成本 O(国家数 × 部门数)，每 REFRESH_DAYS 日刷新一次，不进逐格热路径。

signal refreshed(tags_version: int)

const Rules = preload("res://scripts/economy/tags/tag_rules.gd")

## 标签刷新周期（日）。文档 §9.2 建议 30 日。
const REFRESH_DAYS := 30

var _economy = null
var _country = null
var _clock = null
var _bound := false
var _day := -1
var _last_refresh_day := -999
var _tags_version := 0

## 缓存：handle -> PackedStringArray；cell -> PackedStringArray。
var _country_tags: Dictionary = {}
var _cell_tags: Dictionary = {}
## 可选债务读取器：Callable(handle)->int。由外部注入国债模块的 outstanding。
var _debt_reader: Callable = Callable()


func bind(generator, clock) -> void:
	if generator == null:
		return
	_economy = generator.get_economy_facade()
	_country = generator.get_country_facade()
	_clock = clock
	_bound = _economy != null and _country != null
	if not _bound:
		push_warning("[tags] 经济/国家门面不可用，标签层休眠")
		return
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null:
		_day = int(_clock.day_index())
	# 真实绑定时自动解析国家句柄；探针/自检可再 set_handles 覆盖。
	if _handles.is_empty():
		_handles = _resolve_handles(generator)
	refresh()


func is_ready() -> bool:
	return _bound


## 注入可选的债务读取器（国债模块存在时才有）。缺失不影响本层。
func set_debt_reader(reader: Callable) -> void:
	_debt_reader = reader


## 国家句柄列表：从 generator 的 start context 反查（与 AI runner 同法）。
var _handles: Array = []


func set_handles(handles: Array) -> void:
	_handles = handles.duplicate(true)


func handles() -> Array:
	return _handles.duplicate(true)


func _resolve_handles(generator) -> Array:
	var out: Array = []
	var starts: Array = []
	if generator.has_method("get_gameplay_start_context"):
		starts = generator.get_gameplay_start_context().get("country_starts", [])
	elif generator.get("_gameplay_start_context") is Dictionary:
		starts = generator.get("_gameplay_start_context").get("country_starts", [])
	for start_value in starts:
		if not (start_value is Dictionary):
			continue
		var cell := int(start_value.get("cell", -1))
		if cell < 0:
			continue
		var handle := int(_country.cell_summary(cell).get("country_handle", 0))
		if handle != 0 and not out.has(handle):
			out.append(handle)
	return out


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if day_idx - _last_refresh_day >= REFRESH_DAYS:
		refresh()


## 重新派生所有标签。可在换日、注入债务读取器、UI 请求时调用。
func refresh() -> Dictionary:
	var result := {"ok": is_ready(), "countries": 0, "cells": 0}
	if not is_ready():
		return result
	if _handles.is_empty():
		return result
	_country_tags.clear()
	_cell_tags.clear()
	var economy = _economy
	var country = _country
	for handle in _handles:
		var h := int(handle)
		var view: Dictionary = _collect_country_view(h)
		if view.is_empty():
			continue
		var tags := Rules.normalize(Rules.derive(view))
		_country_tags[h] = tags
		result["countries"] = int(result["countries"]) + 1
		# 地块标签：从国土里按采样取若干格（不进逐格热路径）。
		var snapshot: Dictionary = country.snapshot(h)
		var cells: PackedInt32Array = snapshot.get("territory_cells", PackedInt32Array())
		var limit := mini(cells.size(), 24)
		var capital := int(snapshot.get("cell", -1))
		for i in limit:
			var cell := int(cells[i])
			var cell_view := _collect_cell_view(cell, capital)
			if cell_view.is_empty():
				continue
			var cell_tags := Rules.normalize(Rules.derive(cell_view))
			if not cell_tags.is_empty():
				_cell_tags[cell] = cell_tags
				result["cells"] = int(result["cells"]) + 1
	_last_refresh_day = _day
	_tags_version += 1
	refreshed.emit(_tags_version)
	return result


## 采集单个国家的派生输入。只读已发布快照，失败返回空字典。
func _collect_country_view(handle: int) -> Dictionary:
	var overview: Dictionary = _economy.country_economy_overview(handle, "summary", -1, -1, 0, 64)
	if not bool(overview.get("ok", false)) or bool(overview.get("busy", false)):
		return {}
	var fiscal: Dictionary = _country.fiscal_snapshot(handle)
	var treasury: Dictionary = _country.treasury_snapshot(handle)
	var debt := 0
	if _debt_reader.is_valid():
		debt = int(_debt_reader.call(handle))
	# 部门占比：sector_units 是 PackedInt64Array。
	var sector_units: Array = overview.get("sector_units", [])
	# 商品产出占比：从 goods view 取（可选，缺失就不产结构标签）。
	var shares: Array = []
	var goods_view: Dictionary = _economy.country_economy_overview(handle, "goods", -1, -1, 0, 64)
	if bool(goods_view.get("ok", false)):
		shares = _extract_output_shares(goods_view)
	return {
		"sector_units": sector_units,
		"output_per_day": int(overview.get("output_per_day", 0)),
		"net_trade_bp": int(overview.get("net_trade_bp", 0)),
		"mining_share_bp": _mining_share(sector_units),
		"income_per_day": int(overview.get("income_per_day", 0)),
		"expense_per_day": int(overview.get("expense_per_day", 0)),
		"treasury_cash": int(treasury.get("cash", 0)),
		"debt": debt,
		"good_output_shares_bp": shares,
		"trade_open_bp": int(overview.get("trade_open_bp", 0)),
	}


## 从 goods view 抽取商品产出占比（bp）。字段名以实际快照为准，缺失返回空。
func _extract_output_shares(goods_view: Dictionary) -> Array:
	var out: Array = []
	var rows: Array = goods_view.get("goods", goods_view.get("rows", []))
	if rows.is_empty():
		return out
	var total := 0
	for row in rows:
		if not (row is Dictionary):
			continue
		total += maxi(0, int(row.get("stock", row.get("output_per_day", 0))))
	if total <= 0:
		return out
	for row in rows:
		if not (row is Dictionary):
			continue
		out.append(maxi(0, int(row.get("stock", row.get("output_per_day", 0)))) * 10000 / total)
	return out


func _mining_share(sector_units: Array) -> int:
	if sector_units.size() < 2:
		return 0
	var total := 0
	for value in sector_units:
		total += maxi(0, int(value))
	if total <= 0:
		return 0
	return maxi(0, int(sector_units[1])) * 10000 / total


## 采集单个地块的派生输入。生态压力来自该格的 shortage/q16 数据。
func _collect_cell_view(cell: int, capital: int) -> Dictionary:
	var snap: Dictionary = _economy.market_cell_snapshot(cell)
	if not bool(snap.get("ok", false)):
		return {}
	var shortage_q16: Array = snap.get("shortage_q16", [])
	var stress := 0
	for value in shortage_q16:
		stress = maxi(stress, absi(int(value)))
	var cell_info: Dictionary = _country.cell_summary(cell)
	return {
		"is_cell": true,
		"eco_stress_q16": stress,
		"distance_to_capital": absi(cell - capital),
		"industry_belt": String(cell_info.get("industry_belt", "")),
	}


## ---- 只读查询（供事件/AI/UI）-------------------------------------------
func country_tags(handle: int) -> PackedStringArray:
	return _country_tags.get(handle, PackedStringArray())


func cell_tags(cell: int) -> PackedStringArray:
	return _cell_tags.get(cell, PackedStringArray())


func has_country_tag(handle: int, tag: StringName) -> bool:
	for t in country_tags(handle):
		if String(t) == String(tag):
			return true
	return false


func has_cell_tag(cell: int, tag: StringName) -> bool:
	for t in cell_tags(cell):
		if String(t) == String(tag):
			return true
	return false


func tags_version() -> int:
	return _tags_version


## 只读快照（自检/调试）。零存档段：这里没有 export/import。
func status() -> Dictionary:
	return {
		"ok": is_ready(), "day": _day, "version": _tags_version,
		"countries": _country_tags.size(), "cells": _cell_tags.size(),
		"last_refresh_day": _last_refresh_day,
	}
