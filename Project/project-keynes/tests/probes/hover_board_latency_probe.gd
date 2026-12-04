extends SceneTree

## 悬停展板的出表延迟探针：只量「悬停格确定之后，玩家多久看到一个可读的展板」。
##
## 口径：本探针从 on_hover_cell_changed 开始计时，即悬停卡已经停稳 130ms 之后。
## 因此测得的时间是展板自己叠加在卡片之后的延迟：
##   dwell 计时 + 原生 read-view 往返（未就绪时按 RETRY_SEC 重试）+ 入场动效到完全不透明。
##
## 三个场景：
##   1. 冷启（原生首帧就绪）：UI 侧下限。
##   2. 冷启（原生迟两拍才就绪）：模拟一次 read-view 往返。
##   3. 同格回访：数据已在 cell:day 缓存里，不应再等 dwell。

const BOARD_SCENE := "res://scenes/ui/cell_board.tscn"
const WARMUP_FRAMES := 6


class StubEconomy extends RefCounted:
	var pending_calls := 0
	var calls := 0

	func market_cell_snapshot(cell_idx: int) -> Dictionary:
		return _payload(cell_idx, _market())

	func population_cell_snapshot(cell_idx: int, _details: bool = false) -> Dictionary:
		return _payload(cell_idx, _population())

	func cell_mobilization_snapshot(cell_idx: int) -> Dictionary:
		return _payload(cell_idx, {"ok": true, "rows": []})

	func _payload(_cell_idx: int, source: Dictionary) -> Dictionary:
		calls += 1
		if pending_calls > 0:
			pending_calls -= 1
			return {"ok": false, "busy": true}
		return source.duplicate(true)

	func _population() -> Dictionary:
		return {
			"ok": true,
			"population": 453,
			"populations": PackedInt64Array([195, 116, 38, 33, 31]),
			"handles": PackedInt64Array([11, 12, 13, 14, 15]),
			"funds_by_cohort": PackedInt64Array([1000, 2000, 4000, 9000, 500]),
			"epoch_income_by_cohort": PackedInt64Array([120, 60, 20, 50, -40]),
			"owner_employed_by_cohort": PackedInt64Array([0, 0, 0, 6, 0]),
			"overall_satisfaction_by_cohort_q16": PackedInt32Array([
				40000, 50000, 30000, 60000, 10000]),
			"living_standard_level_by_cohort": PackedInt32Array([4, 3, 2, 6, 0]),
			"profession_ids": PackedInt32Array([0, 1, 2, 3, 4]),
			"profession_stable_ids": PackedStringArray([
				"forager", "hunter", "artisan", "merchant", "scholar"]),
			"profession_display_names": PackedStringArray([
				"采集者", "猎人", "工匠", "商人", "传知者"]),
			"ethnicity_ids": PackedInt32Array([0, 0, 0, 0, 0]),
		}

	func _market() -> Dictionary:
		return {
			"ok": true,
			"good_ids": PackedStringArray(["foraged_food", "game", "herb"]),
			"stock": PackedInt64Array([2870790, 95800, 0]),
			"price": PackedInt32Array([1, 1, 600100]),
			"cost_anchor_price": PackedInt32Array([1, 1, 600100]),
			"demand_ema": PackedInt64Array([500000, 100000, 20000]),
			"business_demand_ema": PackedInt64Array([0, 0, 0]),
			"offered_supply_ema": PackedInt64Array([400000, 260000, 0]),
			"good_technology_available": PackedByteArray([1, 1, 1]),
		}


var _map: MapData
var _clock: WorldClock
var _inspector: CellInspectorViewModel
var _economy := StubEconomy.new()


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	await _measure_cold(0, "冷启 / 原生首帧就绪")
	await _measure_cold(2, "冷启 / 原生迟两拍")
	await _measure_revisit()
	_inspector = null
	_map = null
	_economy = null
	_clock.free()
	await process_frame
	quit(0)


func _build_world() -> void:
	_clock = WorldClock.new()
	_clock.auto_start = false
	_clock.current_day = 1.0
	_map = MapData.new(2, 1)
	for index in 2:
		var cell := HexCell.new(index, 0)
		cell.index = index
		_map.set_cell(cell)
	_map._build_indices()
	_map.visible_arr = PackedByteArray([1, 1])
	_inspector = CellInspectorViewModel.new()
	_inspector.set_context(_map, null, null, _clock, 0.42, 22.0)


func _new_board() -> CellBoard:
	var board := (load(BOARD_SCENE) as PackedScene).instantiate() as CellBoard
	root.add_child(board)
	board.configure(_map, func() -> Object: return _economy, _inspector, _clock)
	board.apply_available_height(CellBoard.FULL_HEIGHT)
	return board


func _frames(count: int) -> void:
	for _index in count:
		await process_frame


## 从悬停格确定到「纸面可见」与「纸面完全不透明」的毫秒数。
func _time_board(board: CellBoard, cell_index: int) -> Array:
	var started := Time.get_ticks_msec()
	board.on_hover_cell_changed(cell_index)
	var visible_at := -1
	var opaque_at := -1
	var deadline := started + 5000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if visible_at < 0 and board.visible:
			visible_at = Time.get_ticks_msec() - started
		if visible_at >= 0 and opaque_at < 0 \
				and board._slide.modulate.a >= 0.999 and board._slide.position == Vector2.ZERO:
			opaque_at = Time.get_ticks_msec() - started
			break
	return [visible_at, opaque_at]


func _measure_cold(pending_calls: int, label: String) -> void:
	_economy = StubEconomy.new()
	_economy.pending_calls = pending_calls
	_build_world()
	var board := _new_board()
	await _frames(WARMUP_FRAMES)
	var result := await _time_board(board, 0)
	print("[latency] %s: 可见 %d ms / 完全不透明 %d ms（原生调用 %d 次）"
		% [label, result[0], result[1], _economy.calls])
	board.hide_board(true)
	root.remove_child(board)
	board.free()


func _measure_revisit() -> void:
	_economy = StubEconomy.new()
	_build_world()
	var board := _new_board()
	await _frames(WARMUP_FRAMES)
	await _time_board(board, 0)
	board.on_hover_cell_changed(-1)
	board.hide_board(true)
	await _frames(3)
	var calls_before := _economy.calls
	var result := await _time_board(board, 0)
	print("[latency] 同格回访（数据已缓存）: 可见 %d ms / 完全不透明 %d ms（新增原生调用 %d 次）"
		% [result[0], result[1], _economy.calls - calls_before])
	board.hide_board(true)
	root.remove_child(board)
	board.free()
