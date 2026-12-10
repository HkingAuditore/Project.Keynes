extends SceneTree

## 悬停展板的数据契约：
##   1. 物资表按 GoodCategoryTable 聚合为 5+1 大类（供需净差 %、物价偏离 %、
##      贸易进口计入有效供给、单品短缺防掩盖、未解锁/零价/科技值过滤、体量+异常度动态排序）。
##   2. 阶层表按 SocialStrataTable 严格父级大类聚合（加权人均、组织度取最高阶段不平均、
##      体量+异常度动态排序）。
##   3. 原生 read-view 未就绪时的 pending 契约与同日发布一致。
##   4. 展板组件的中轴双向平衡条、窄高度三段压缩与对悬停卡避让。

const BOARD_SCENE := "res://scenes/ui/cell_board.tscn"

var _failures: Array[String] = []


class BoardEconomyWithoutMobilization extends RefCounted:
	var market_payloads: Dictionary = {}
	var population_payloads: Dictionary = {}
	var busy := false
	## 原生查询次数：预取与出表各查几次，是「展板响应多快」的可观测口径。
	var calls := 0

	func reset_calls() -> void:
		calls = 0

	func market_cell_snapshot(cell_idx: int) -> Dictionary:
		calls += 1
		if busy:
			return {"ok": false, "busy": true}
		return market_payloads.get(cell_idx, {"ok": false, "reason": "absent"})

	func population_cell_snapshot(cell_idx: int, _include_details: bool = true) -> Dictionary:
		calls += 1
		if busy:
			return {"ok": false, "busy": true}
		return population_payloads.get(cell_idx, {"ok": false, "reason": "absent"})


class BoardEconomyFacade extends BoardEconomyWithoutMobilization:
	var mobilization_payloads: Dictionary = {}

	func cell_mobilization_snapshot(cell_idx: int) -> Dictionary:
		calls += 1
		return mobilization_payloads.get(cell_idx, {"ok": false})


class BoardGenerator extends RefCounted:
	var economy := BoardEconomyFacade.new()

	func get_economy_facade():
		return economy

	func gameplay_start_report() -> Dictionary:
		return {"ok": true, "cell": 0}


var _economy: BoardEconomyFacade
var _generator: BoardGenerator
var _clock: WorldClock
var _map: MapData
var _inspector: CellInspectorViewModel
var _view_model: CellBoardViewModel


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	_build_world()
	_test_market_selection()
	_test_market_distinct()
	_test_cohort_ranking()
	_test_pending()
	_test_same_published_day()
	_test_board_widget()
	_test_prefetch_and_cached_revisit()
	_test_narrow_board_layout()
	_test_same_cell_daily_refresh()
	_test_retry_while_map_frame_behind()
	_test_card_avoid_rect()
	_clock.free()
	if _failures.is_empty():
		print("[cell-board] PASS")
		quit(0)
	else:
		for message in _failures:
			printerr("[cell-board] FAIL: %s" % message)
		quit(1)


func _build_world() -> void:
	_economy = BoardEconomyFacade.new()
	_generator = BoardGenerator.new()
	_generator.economy = _economy
	_clock = WorldClock.new()
	_clock.auto_start = false
	_map = MapData.new(2, 1)
	for index in 2:
		var cell := HexCell.new(index, 0)
		cell.index = index
		_map.set_cell(cell)
	_map._build_indices()
	_map.visible_arr = PackedByteArray([1, 1])
	_inspector = CellInspectorViewModel.new()
	_inspector.set_context(_map, _generator, null, _clock, 0.42, 22.0)
	_view_model = CellBoardViewModel.new()
	_view_model.set_context(_map, func() -> Object: return _economy,
		_inspector, _clock)
	_clock.current_day = 1.0


## 覆盖 6 个可见大类 + 科技值（隐藏）+ 未解锁/零价诱饵。
func _market_payload() -> Dictionary:
	return {
		"ok": true,
		"good_ids": PackedStringArray([
			"grain", "salt", "clothing", "furniture", "iron_ore", "steel",
			"rifles", "technology_points", "computers", "gold"]),
		# 储量（单位 × 1000）
		"stock": PackedInt64Array([
			100000, 20000, 40000, 30000, 200000, 50000,
			10000, 50000, 80000, 50000]),
		# 价格：grain 2（平价），salt 4（平价），clothing 15（锚 10 → +50%），
		# furniture 8（锚 10 → -20%），iron_ore 10（锚 10），steel 12（锚 10 → +20%），
		# rifles 30（锚 30），technology_points 50，computers 未解锁，gold 零价。
		"price": PackedInt32Array([
			20000, 40000, 150000, 80000, 100000, 120000,
			300000, 500000, 200000, 0]),
		"cost_anchor_price": PackedInt32Array([
			20000, 40000, 100000, 100000, 100000, 100000,
			300000, 500000, 200000, 0]),
		# 需求（单位 × 1000）
		"demand_ema": PackedInt64Array([
			400000, 50000, 80000, 60000, 100000, 60000,
			1000, 20000, 90000, 90000]),
		"business_demand_ema": PackedInt64Array([
			0, 0, 0, 0, 50000, 40000,
			0, 0, 0, 0]),
		# 本地供给
		"offered_supply_ema": PackedInt64Array([
			500000, 50000, 40000, 90000, 225000, 100000,
			1000, 20000, 40000, 0]),
		# 贸易进口：衣着靠进口补了 20（总有效供给 60 / 需求 80 → -25%）。
		"trade_import_ema": PackedInt64Array([
			0, 0, 20000, 0, 0, 0,
			0, 0, 0, 0]),
		"shortage_q16": PackedInt32Array([
			0, 0, 16384, 0, 0, 0,
			0, 0, 0, 0]),
		"good_technology_available": PackedByteArray([1, 1, 1, 1, 1, 1, 1, 1, 0, 1]),
	}


func _test_market_selection() -> void:
	_economy.busy = false
	_economy.market_payloads = {0: _market_payload()}
	_economy.population_payloads = {0: _population_payload()}
	_economy.mobilization_payloads = {}
	_fresh_view_model()
	var payload := _view_model.build(0)
	_expect("行情 payload 就绪", bool(payload.get("ok", false)))
	var rows: Array = (payload.get("market", {}) as Dictionary).get("rows", [])
	_expect("6 个活跃大类截断为前 5 行", rows.size() == 5)
	_expect("科技值不在常规物资展板占行", not _has_id(rows, "knowledge"))
	_expect("所有行均为物资大类而非单品",
		not _has_id(rows, "grain") and not _has_id(rows, "iron_ore")
			and not _has_id(rows, "computers") and not _has_id(rows, "gold"))
	var food_idx := _row_str_id(rows, "food")
	var cloth_idx := _row_str_id(rows, "clothing")
	var raw_idx := _row_str_id(rows, "raw_energy")
	var ind_idx := _row_str_id(rows, "industry")
	var cons_idx := _row_str_id(rows, "consumer")
	_expect("五大主力大类均上榜（微小体量且无异常的军备被排在后）",
		food_idx >= 0 and cloth_idx >= 0 and raw_idx >= 0 and ind_idx >= 0 and cons_idx >= 0
			and not _has_id(rows, "military"))
	if food_idx >= 0:
		# 食物：grain 需求 400*2=800 + salt 50*4=200 => V_D=1000；供给 500*2 + 50*4 = 1200 => +20%
		var food_row: Dictionary = rows[food_idx]
		_expect("食物大类正确合并谷物与食盐并算出 +20% 供需净差",
			String(food_row["balance_text"]) == "+20%" and String(food_row["price_text"]) == "0%")
	if cloth_idx >= 0:
		# 衣着：需求 80*10=800，有效供给=(40+20)*10=600 => -25%；价格 15 vs 锚 10 => +50%
		var cloth_row: Dictionary = rows[cloth_idx]
		_expect("衣着大类把贸易进口计入有效供给并显示正负百分数",
			String(cloth_row["balance_text"]) == "-25%"
				and String(cloth_row["price_text"]) == "+50%"
				and cloth_row["balance_accent"] == UITokens.DOSSIER_OXBLOOD
				and cloth_row["price_accent"] == UITokens.DOSSIER_OXBLOOD)
	if raw_idx >= 0:
		# 原料能源：需求 150*10=1500，供给 225*10=2250 => +50%
		var raw_row: Dictionary = rows[raw_idx]
		_expect("原料能源体量最大且净盈余 +50%",
			String(raw_row["balance_text"]) == "+50%"
				and raw_row["balance_accent"] == UITokens.DOSSIER_VERDIGRIS)
	for i in range(1, rows.size()):
		_expect("物资大类按体量+异常度降序",
			float(rows[i - 1]["priority_score"]) >= float(rows[i]["priority_score"]) - 0.0001)


func _test_market_distinct() -> void:
	# 同一大类里两件食物合并为一行；单品严重短缺即使总体净平衡为正也要标告警色；
	# 纯产出无需求的大类显示 +100% 且不除零。
	_economy.market_payloads = {0: {
		"ok": true,
		"good_ids": PackedStringArray(["grain", "salt", "iron_ore"]),
		"stock": PackedInt64Array([100000, 0, 50000]),
		"price": PackedInt32Array([20000, 40000, 100000]),
		"cost_anchor_price": PackedInt32Array([20000, 40000, 100000]),
		"demand_ema": PackedInt64Array([100000, 10000, 0]),
		"business_demand_ema": PackedInt64Array([0, 0, 0]),
		"offered_supply_ema": PackedInt64Array([150000, 0, 80000]),
		"trade_import_ema": PackedInt64Array([0, 0, 0]),
		"shortage_q16": PackedInt32Array([0, 45875, 0]), # salt 70% 短缺
		"good_technology_available": PackedByteArray([1, 1, 1]),
	}}
	_fresh_view_model()
	var payload := _view_model.build(0)
	var rows: Array = (payload.get("market", {}) as Dictionary).get("rows", [])
	_expect("同大类多品合并为单行，空类不占行（仅食物 + 原料能源 2 行）", rows.size() == 2)
	var food_idx := _row_str_id(rows, "food")
	var raw_idx := _row_str_id(rows, "raw_energy")
	_expect("内部单品严重短缺（70%）触发告警色防掩盖",
		food_idx >= 0 and rows[food_idx]["balance_accent"] == UITokens.DOSSIER_OXBLOOD)
	_expect("纯产出无本地需求的大类显示 +100% 盈余",
		raw_idx >= 0 and String(rows[raw_idx]["balance_text"]) == "+100%"
			and is_equal_approx(float(rows[raw_idx]["balance_ratio"]), 1.0))


func _population_payload() -> Dictionary:
	# 8 个职业跨越全部 7 个父级大类：
	# - household_farmer (600) → smallholders (自耕农)
	# - artisan (200) + merchant (100) → petty_bourgeois (小业主，合计 300)
	# - worker (120) + scholar (30) → employees (雇工，合计 150)
	# - landlord (20，存款极高) → capital (大业主)
	# - serf (80) → dependent (依附劳动)
	# - unemployed (30，低满意度) → unemployed (无业)
	# - soldier (5) → military (军役，体量最小应被挤出前五)
	return {
		"ok": true,
		"population": 1185,
		"populations": PackedInt64Array([600, 200, 100, 120, 30, 20, 80, 30, 5]),
		"handles": PackedInt64Array([11, 12, 13, 14, 15, 16, 17, 18, 19]),
		"funds_by_cohort": PackedInt64Array([
			1000000, 2000000, 4000000, 1200000, 900000, 900000000, 400000, 300000, 50000]),
		"epoch_income_by_cohort": PackedInt64Array([
			120000, 40000, 80000, 24000, 21000, 500000, 16000, -60000, 5000]),
		"owner_employed_by_cohort": PackedInt64Array([0, 20, 20, 0, 0, 10, 0, 0, 0]),
		"overall_satisfaction_by_cohort_q16": PackedInt32Array([
			40000, 45000, 55000, 32768, 49152, 60000, 28000, 10000, 45000]),
		"living_standard_level_by_cohort": PackedInt32Array([4, 3, 5, 2, 4, 6, 1, 0, 3]),
		"profession_ids": PackedInt32Array([0, 1, 2, 3, 4, 5, 6, 7, 8]),
		"profession_stable_ids": PackedStringArray([
			"subsistence_farmer", "artisan", "merchant", "industrial_worker", "scholar",
			"landlord", "serf", "unemployed", "soldier"]),
		"profession_display_names": PackedStringArray([
			"自耕农", "工匠", "商人", "工人", "学者", "地主", "农奴", "无业", "士兵"]),
		"ethnicity_ids": PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0, 0]),
	}


func _test_cohort_ranking() -> void:
	_economy.busy = false
	_economy.population_payloads = {0: _population_payload()}
	# worker (idx 3) 组织度 stage 2 / 40%，scholar (idx 4) 无组织度；合并到「雇工」后必须保留最高 stage 2 而不是稀释！
	_economy.mobilization_payloads = {0: {
		"ok": true,
		"rows": [{"profession": 3, "mobilization_q16": 26214, "stage": 2}],
	}}
	_fresh_view_model()
	var payload := _view_model.build(0)
	var rows: Array = (payload.get("cohorts", {}) as Dictionary).get("rows", [])
	_expect("阶层大类表最多五行", rows.size() == 5)
	if rows.size() == 5:
		var smallholders := _row_str_id(rows, "smallholders")
		var petty := _row_str_id(rows, "petty_bourgeois")
		var employees := _row_str_id(rows, "employees")
		var capital := _row_str_id(rows, "capital")
		var military := _row_str_id(rows, "military")
		_expect("大业主凭借高影响力进前五", capital >= 0)
		_expect("人数极少且平稳的军役排在前五之外", military < 0)
		if smallholders >= 0:
			_expect("自耕农人均存款与收入正确",
				String((rows[smallholders] as Dictionary).get("funds_text", "")) == "0.17"
					and String((rows[smallholders] as Dictionary).get("income_text", "")) == "+0.02")
			_expect("无组织读数的大类不出组织格",
				float((rows[smallholders] as Dictionary).get("organization", 0.0)) < 0.0)
		if petty >= 0:
			# artisan(200) + merchant(100) = 300 人；funds = 6,000,000 / 300 = 20,000 => 2；income = 120,000 / 300 = 400 => +0.04
			var p_row: Dictionary = rows[petty]
			_expect("小业主合并商人与工匠（人口 300、人均存款 2、人均收入 +0.04）",
				int(p_row["population"]) == 300
					and String(p_row["funds_text"]) == "2"
					and String(p_row["income_text"]) == "+0.04")
		if employees >= 0:
			# worker(120) + scholar(30) = 150 人；组织度必须保留最高 stage 2 (26214/65536)，不做人口平均！
			var e_row: Dictionary = rows[employees]
			_expect("雇工合并工人与学者，且组织度取最高阶段不稀释",
				int(e_row["population"]) == 150
					and int(e_row["organization_stage"]) == 2
					and is_equal_approx(float(e_row["organization"]), 26214.0 / 65536.0))
		_expect("人口占比合计不超过 1", _total_share(rows) <= 1.0001)
		for i in range(1, rows.size()):
			_expect("阶层大类按体量+异常度降序",
				float(rows[i - 1]["priority_score"]) >= float(rows[i]["priority_score"]) - 0.0001)


func _test_pending() -> void:
	_economy.busy = true
	_fresh_view_model()
	var payload := _view_model.build(0)
	_expect("原生未就绪时不返回假数据",
		not bool(payload.get("ok", false)) and bool(payload.get("pending", false)))
	_economy.busy = false


func _test_same_published_day() -> void:
	_clock.current_day = 2.0
	var population := _population_payload()
	population["read_view_day"] = 1
	var market := _market_payload()
	market["read_view_day"] = 1
	var mobilization := {"ok": false, "read_view_pending": true}
	_economy.population_payloads = {0: population}
	_economy.market_payloads = {0: market}
	_economy.mobilization_payloads = {0: mobilization}
	_fresh_view_model()
	_expect("旧日的人口视图要等当天发布", bool(_view_model.build(0).get("pending", false)))
	population["read_view_day"] = 2
	_expect("人口和市场来自同一发布日", bool(_view_model.build(0).get("pending", false)))
	market["read_view_day"] = 2
	_expect("当天组织度仍待发布时不缓存空值", bool(_view_model.build(0).get("pending", false)))
	mobilization.merge({
		"ok": true, "read_view_pending": false, "read_view_day": 1,
		"rows": [{"profession": 3, "stage": 2, "mobilization_q16": 13107}],
	}, true)
	_expect("不把旧日组织度混入当天", bool(_view_model.build(0).get("pending", false)))
	mobilization["read_view_day"] = 2
	var payload := _view_model.build(0)
	var rows: Array = (payload.get("cohorts", {}) as Dictionary).get("rows", [])
	var employees := _row_str_id(rows, "employees")
	_expect("三份视图到齐后显示组织度",
		bool(payload.get("ok", false)) and employees >= 0
			and is_equal_approx(float(rows[employees].organization), 13107.0 / 65536.0))
	_economy.mobilization_payloads.clear()

	var without_mobilization := BoardEconomyWithoutMobilization.new()
	without_mobilization.population_payloads = {0: population}
	without_mobilization.market_payloads = {0: market}
	var optional_view := CellBoardViewModel.new()
	optional_view.set_context(_map, func() -> Object: return without_mobilization, _inspector, _clock)
	_expect("没有组织度接口时仍可显示其他读数", bool(optional_view.build(0).get("ok", false)))
	# 第 0 天首次提交前（read_view_day == -1）应允许显示初始已发布快照；推进到第 1 天后 -1 必须判过期。
	_clock.current_day = 0.0
	var day0_pop := _population_payload()
	day0_pop["read_view_day"] = -1
	var day0_market := _market_payload()
	day0_market["read_view_day"] = -1
	_economy.population_payloads = {0: day0_pop}
	_economy.market_payloads = {0: day0_market}
	_fresh_view_model()
	_expect("第 0 天初始快照（read_view_day=-1）可读", bool(_view_model.build(0).get("ok", false)))
	_clock.current_day = 1.0
	_fresh_view_model()
	_expect("第 1 天时 read_view_day=-1 仍按过期重试", bool(_view_model.build(0).get("pending", false)))
	_economy.population_payloads = {0: _population_payload()}
	_economy.market_payloads = {0: _market_payload()}


## 同一格里 payloads 会被换掉，缓存按 (cell, day) 命中——每个子用例都要一份新实例。
func _fresh_view_model() -> void:
	_view_model = CellBoardViewModel.new()
	_view_model.set_context(_map, func() -> Object: return _economy,
		_inspector, _clock)


func _test_board_widget() -> void:
	_economy.busy = false
	_economy.market_payloads = {0: _market_payload()}
	_economy.population_payloads = {0: _population_payload()}
	_fresh_view_model()
	var packed := load(BOARD_SCENE) as PackedScene
	if packed == null:
		_failures.append("无法加载 cell_board.tscn")
		return
	var board := packed.instantiate() as CellBoard
	if board == null:
		_failures.append("cell_board.tscn 根节点不是 CellBoard")
		return
	root.add_child(board)
	board.configure(_map,
		func() -> Object: return _economy, _inspector, _clock)
	board.apply_available_height(CellBoard.FULL_HEIGHT)
	if not board.debug_show_cell(0):
		_failures.append("debug_show_cell 应能展示有数据的格子")
	_expect("展板默认 MOUSE_FILTER_IGNORE", board.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_expect("行情表满五格", _visible_rows(board._market_slots) == 5)
	_expect("阶层表满五格", _visible_rows(board._cohort_slots) == 5)
	var first_name := (board._market_slots[0]["name"] as Label).text
	_expect("行情行写入大类名", first_name in ["食物", "衣着", "消费品", "原料能源", "工业建材", "军备"])
	# 验证中轴双向平衡条：盈余行向右延伸（anchor_left==0.5, anchor_right>0.5），缺口行向左延伸（anchor_left<0.5, anchor_right==0.5）
	var saw_surplus_bar := false
	var saw_deficit_bar := false
	for slot in board._market_slots:
		if not (slot["root"] as Control).visible:
			continue
		var fill := slot["bar"] as ColorRect
		var text := (slot["stock"] as Label).text
		if text.begins_with("+") and fill.anchor_left == 0.5 and fill.anchor_right > 0.5:
			saw_surplus_bar = true
		if text.begins_with("-") and fill.anchor_left < 0.5 and fill.anchor_right == 0.5:
			saw_deficit_bar = true
	_expect("中轴双向平衡条区分正向盈余与负向缺口", saw_surplus_bar and saw_deficit_bar)
	var refreshed := _market_payload()
	# 跨日把衣着贸易进口清零：衣着缺口从 -25% 恶化到 -50%
	var imports: PackedInt64Array = (refreshed["trade_import_ema"] as PackedInt64Array).duplicate()
	imports[2] = 0
	refreshed["trade_import_ema"] = imports
	_economy.market_payloads[0] = refreshed
	var previous_day := _clock.current_day
	_clock.current_day += 1.0
	board.debug_show_cell(0)
	var saw_cloth_minus50 := false
	for slot in board._market_slots:
		if (slot["root"] as Control).visible and (slot["name"] as Label).text == "衣着":
			var fill := slot["bar"] as ColorRect
			saw_cloth_minus50 = (slot["stock"] as Label).text == "-50%" \
				and is_equal_approx(fill.anchor_left, 0.25) \
				and is_equal_approx(fill.anchor_right, 0.5)
	_expect("跨日供需变化同步更新正负百分数与双向条长", saw_cloth_minus50)
	_clock.current_day = previous_day
	board.apply_available_height(380.0)
	board.debug_show_cell(0)
	_expect("窄高度下阶层表压到三行", _visible_rows(board._cohort_slots) <= 3)
	board.apply_available_height(320.0)
	_expect("更窄时只剩行情表", board.desired_height() < 260.0)
	board.hide_board(true)
	_expect("hide_board 立即隐藏", not board.visible)
	root.remove_child(board)
	board.free()


## 展板响应速度的两条硬口径：
##   1. 悬停格一确定（停稳信号到达）就预约三份原生视图，不等停留门槛到期才查。
##   2. 当日常已在缓存里（同一格回访）就直接出表，不再空等停留门槛。
func _test_prefetch_and_cached_revisit() -> void:
	_economy.busy = false
	_clock.current_day = 1.0
	_economy.market_payloads = {0: _market_payload()}
	_economy.population_payloads = {0: _population_payload()}
	var board := (load(BOARD_SCENE) as PackedScene).instantiate() as CellBoard
	if board == null:
		_failures.append("cell_board.tscn 根节点不是 CellBoard")
		return
	root.add_child(board)
	board.configure(_map, func() -> Object: return _economy, _inspector, _clock)
	board.apply_available_height(CellBoard.FULL_HEIGHT)
	_economy.reset_calls()
	board.on_hover_cell_changed(0)
	_expect("停稳即预约人口/市场/组织度三份视图", _economy.calls == 3)
	_expect("冷格仍走停留门槛", not board.visible and not board._dwell_timer.is_stopped())
	board._dwell_timer.stop()
	board._on_resolve_timer_elapsed()
	_expect("门槛到期后出表", board.visible and board.current_cell_index() == 0)
	_expect("入场第一帧就可读（不从全透明淡入）",
		board._slide.modulate.a >= CellBoard.SLIDE_IN_ALPHA - 0.001)
	# 指针离开再回到同一格：缓存按 cell:day 命中，不再等停留门槛。
	board.on_hover_cell_changed(-1)
	board.hide_board(true)
	_economy.reset_calls()
	board.on_hover_cell_changed(0)
	_expect("回访命中缓存立即出表", board.visible and board.current_cell_index() == 0)
	_expect("回访不再发原生查询", _economy.calls == 0)
	board.hide_board(true)
	root.remove_child(board)
	board.free()


func _test_narrow_board_layout() -> void:
	_economy.market_payloads = {0: _market_payload()}
	_economy.population_payloads = {0: _population_payload()}
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1000, 900)
	root.add_child(viewport)
	var board := (load(BOARD_SCENE) as PackedScene).instantiate() as CellBoard
	viewport.add_child(board)
	board.configure(_map, func() -> Object: return _economy, _inspector, _clock)
	var layout := preload("res://scripts/ui/game_hud_layout.gd").new()
	layout._viewport = viewport
	layout._cell_board = board
	layout._layout_cell_board()
	board.on_hover_cell_changed(0)
	board._dwell_timer.stop()
	board._on_resolve_timer_elapsed()
	_expect("空间充足时显示展板", board.visible)
	viewport.size = Vector2i(800, 900)
	layout._layout_cell_board()
	_expect("空间不能并排容纳悬停卡时收起展板", not board.visible and board.desired_height() == 0.0)
	viewport.size = Vector2i(1000, 900)
	layout._layout_cell_board()
	_expect("扩大窗口后仍悬停同一格可恢复展板", board.visible and board.current_cell_index() == 0)
	viewport.free()


## 悬停同一格跨日时，展板必须随当日快照刷新，而不能冻死在初次悬停那天。
func _test_same_cell_daily_refresh() -> void:
	_economy.busy = false
	_clock.current_day = 1.0
	_economy.market_payloads = {0: _market_payload()}
	_economy.population_payloads = {0: _population_payload()}
	var packed := load(BOARD_SCENE) as PackedScene
	if packed == null:
		_failures.append("无法加载 cell_board.tscn")
		return
	var board := packed.instantiate() as CellBoard
	if board == null:
		_failures.append("cell_board.tscn 根节点不是 CellBoard")
		return
	root.add_child(board)
	board.configure(_map,
		func() -> Object: return _economy, _inspector, _clock)
	board.apply_available_height(CellBoard.FULL_HEIGHT)
	board.on_hover_cell_changed(0)
	# 仍在初次 dwell 期间，同格刷新不得抢跑提前显示。
	board.on_hover_cell_refreshed(0)
	_expect("dwell 未结束时刷新不提前出表", not board.visible)
	board._dwell_timer.stop()
	board._on_resolve_timer_elapsed()
	_expect("dwell 到期后展示当前格", board.visible and board.current_cell_index() == 0)
	var day1_pop := _slot_population(board._cohort_slots, "自耕农")
	var day1_builds := int(board._view_model.debug_stats().get("builds", 0))
	# 同日重复触发不应冗余重建。
	board.on_hover_cell_refreshed(0)
	_expect("同日重复刷新不冗余重建",
		int(board._view_model.debug_stats().get("builds", 0)) == day1_builds)
	# 跨日后更新底层快照，触发同格刷新。
	_clock.current_day = 2.0
	var next_pop := _population_payload()
	var pops := (next_pop["populations"] as PackedInt64Array).duplicate()
	pops[0] = 750
	next_pop["populations"] = pops
	next_pop["population"] = 1335
	_economy.population_payloads[0] = next_pop
	board.on_hover_cell_refreshed(0)
	var day2_pop := _slot_population(board._cohort_slots, "自耕农")
	_expect("跨日后同格展板刷新为新数据", day2_pop != day1_pop and day2_pop == "750")
	board.hide_board(true)
	root.remove_child(board)
	board.free()


## 首帧绘制尚未发布（valid=false）时展板应排队重试而不是直接放弃；
## 已有有效绘制帧后，高倍速贴图节流导致绘制日落后于已接收日时仍应立即弹出展板；
## 真正不可见的迷雾格仍立即隐藏且不重试。
func _test_retry_while_map_frame_behind() -> void:
	_economy.busy = false
	_clock.current_day = 2.0
	var pop := _population_payload()
	pop["read_view_day"] = 2
	var market := _market_payload()
	market["read_view_day"] = 2
	_economy.population_payloads = {0: pop}
	_economy.market_payloads = {0: market}
	var frame := MapDrawnFrame.new()
	frame.attach(_map)
	frame.received_day = 2
	var board := (load(BOARD_SCENE) as PackedScene).instantiate() as CellBoard
	root.add_child(board)
	board.configure(_map, func() -> Object: return _economy, _inspector, _clock)
	board.apply_available_height(CellBoard.FULL_HEIGHT)
	board.on_hover_cell_changed(0)
	board._dwell_timer.stop()
	board._on_resolve_timer_elapsed()
	_expect("首帧绘制尚未发布时进入重试而不放弃",
		not board.visible and not board._retry_timer.is_stopped())
	# 高倍速贴图节流：已发布的绘制帧仍停留在第 1 日（落后于 received_day=2），
	# displayed_fields_current() 为假，但 displayed_fields_available() 为真，展板应立即弹出。
	frame.staged_day = 1
	frame.stage_vision(_map.vision_revision, _map.visible_arr, PackedByteArray([1, 1]))
	frame.submit(Transform2D.IDENTITY, Vector2(1600, 900))
	frame.present()
	_expect("高倍速落后绘制帧下 current 为假但 available 为真",
		not VisionSolver.displayed_fields_current(_map)
			and VisionSolver.displayed_fields_available(_map))
	board._retry_timer.stop()
	board._on_resolve_timer_elapsed()
	_expect("高倍速绘制落后于最新提交时仍可立即弹出展板",
		board.visible and board.current_cell_index() == 0 and board._retry_timer.is_stopped())
	# 已显示的同一格跨日时，若新日 read_view 尚未发布，保持可见并排队重试，不闪烁隐藏。
	frame.received_day = 3
	board.on_hover_cell_refreshed(0)
	_expect("同格跨日新快照未就绪时保持可见并等待重试",
		board.visible and not board._retry_timer.is_stopped())
	# 真正掉入迷雾的格子必须立即隐藏且不再重试。
	frame.staged_day = 3
	frame.stage_vision(_map.vision_revision + 1, PackedByteArray([0, 1]), PackedByteArray([1, 1]))
	_map.vision_revision += 1
	frame.submit(Transform2D.IDENTITY, Vector2(1600, 900))
	frame.present()
	board._retry_timer.stop()
	board._on_resolve_timer_elapsed()
	_expect("不可见迷雾格立即开始隐藏且不重试",
		(not board.visible or board._hiding) and board.current_cell_index() == -1
			and board._retry_timer.is_stopped())
	frame.detach(_map)
	_map.vision_revision = 0
	board.hide_board(true)
	root.remove_child(board)
	board.free()
	_clock.current_day = 1.0


## 两块浮层不许互相遮挡：展板可见时卡片必须让开。
func _test_card_avoid_rect() -> void:
	var safe := Rect2(0.0, 0.0, 1600.0, 900.0)
	var avoid := Rect2(112.0, 76.0, 340.0, 520.0)
	var card_size := Vector2(320.0, 184.0)
	var blocked := CellHoverCard.avoid_overlap(Vector2(200.0, 200.0), card_size, avoid, safe)
	_expect("卡片与展板相交时让到右侧", blocked.x >= avoid.end.x)
	var clear := CellHoverCard.avoid_overlap(Vector2(900.0, 200.0), card_size, avoid, safe)
	_expect("不相交时保持原位", clear == Vector2(900.0, 200.0))
	var empty := CellHoverCard.avoid_overlap(Vector2(200.0, 200.0), card_size, Rect2(), safe)
	_expect("没有避让目标时保持原位", empty == Vector2(200.0, 200.0))
func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)


func _has_id(rows: Array, id_value: String) -> bool:
	for row in rows:
		if String((row as Dictionary).get("id", "")) == id_value:
			return true
	return false


func _row_str_id(rows: Array, id_value: String) -> int:
	for index in rows.size():
		if String((rows[index] as Dictionary).get("id", "")) == id_value:
			return index
	return -1


func _slot_population(slots: Array[Dictionary], name_value: String) -> String:
	for slot in slots:
		if (slot["root"] as Control).visible and (slot["name"] as Label).text == name_value:
			return (slot["population"] as Label).text
	return ""


func _total_share(rows: Array) -> float:
	var total := 0.0
	for row in rows:
		total += float((row as Dictionary).get("share", 0.0))
	return total


func _visible_rows(slots: Array[Dictionary]) -> int:
	var count := 0
	for slot in slots:
		if (slot["root"] as Control).visible:
			count += 1
	return count
