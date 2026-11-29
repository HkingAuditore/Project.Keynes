extends Node
## 全国缺口清单服务：采集本国各格市场快照 → 纯规则排序 → 只读清单。
##
## 这是 M1 的「可选小改进」：现有市场页已有逐格供需热力网格，
## 本服务在其之上补一段「按紧急度排序的缺口清单」，UI 可选用。
## 不改市场页场景、不改模拟状态、零存档段，删掉节点即回到原样。
##
## 松耦合：只读 market_cell_snapshot，不 require 任何玩法模块。

const Board = preload("res://scripts/economy/overview/shortage_board.gd")

const REFRESH_DAYS := 5
## 最多采样多少格（不进逐格热路径）。
const MAX_CELLS := 24
const TOP_N := 12

var _economy = null
var _country = null
var _controller = null
var _clock = null
var _bound := false
var _day := -1
var _last_refresh := -999
var _list: Array = []

var enabled := true


func bind(generator, player_controller, clock) -> void:
	if generator == null:
		return
	_economy = generator.get_economy_facade()
	_country = generator.get_country_facade()
	_controller = player_controller
	_clock = clock
	_bound = _economy != null and _country != null
	if not _bound:
		return
	if _clock != null and not _clock.day_changed.is_connected(_on_day_changed):
		_clock.day_changed.connect(_on_day_changed)
	if _clock != null:
		_day = int(_clock.day_index())
	refresh()


func is_ready() -> bool:
	return _bound


func _on_day_changed(day_idx: int) -> void:
	_day = day_idx
	if enabled and day_idx - _last_refresh >= REFRESH_DAYS:
		refresh()


func refresh() -> Dictionary:
	var result := {"ok": is_ready(), "rows": 0}
	if not is_ready():
		return result
	var handle := 0
	if _controller != null and _controller.has_method("get_player_country_handle"):
		handle = int(_controller.get_player_country_handle())
	if handle == 0:
		return result
	var snapshot: Dictionary = _country.snapshot(handle)
	var cells: PackedInt32Array = snapshot.get("territory_cells", PackedInt32Array())
	var samples: Array = []
	var limit := mini(cells.size(), MAX_CELLS)
	for i in limit:
		var cell := int(cells[i])
		var snap: Dictionary = _economy.market_cell_snapshot(cell)
		# 读视图首次可能 pending；重试一次，仍失败就跳过该格。
		if not bool(snap.get("ok", false)):
			snap = _economy.market_cell_snapshot(cell)
		if bool(snap.get("ok", false)):
			samples.append({"cell": cell, "snapshot": snap})
	_list = Board.rank(samples, TOP_N)
	_last_refresh = _day
	result["rows"] = _list.size()
	return result


## 只读清单：UI 直接绑定；每项 {cell, good_id, shortage, cover_days, urgency}。
func shortage_list() -> Array:
	return _list.duplicate(true)


func status() -> Dictionary:
	return {"ok": is_ready(), "day": _day, "rows": _list.size(),
		"last_refresh": _last_refresh}
