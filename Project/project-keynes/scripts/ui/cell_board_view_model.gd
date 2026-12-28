extends RefCounted
class_name CellBoardViewModel

## 悬停地块时左侧展板的唯一数据来源：物资大类供需与物价 + 阶层大类人口与动向。
##
## 只读已发布快照，不写模拟、不碰检查器的历史缓存。
## 物资按 GoodCategoryTable 聚合为 5+1 大类（供需净差 % + 物价偏离 %），
## 人口按 SocialStrataTable 的严格父级大类聚合；两张表均按「当地体量 + 异常度」
## 动态排序，让玩家扫图 1 秒内看清当地的经济支柱、社会结构与紧迫风险。
##
## 成本约束（原生 read-view）：每次新键要等一个提交边界，未就绪时返回
## ok=false / busy=true。调用方按 pending 处理并稍后重试，绝不拿旧值冒充当日。

const GOODS_SCALE := 1000.0
const LocalArmyPopulation = preload("res://scripts/ui/local_army_population.gd")
const MONEY_SCALE := 10000.0
const Q16 := 65536.0

const MARKET_TOP_N := 5
const COHORT_TOP_N := 5
const CACHE_LIMIT := 96
const CACHE_DROP := 24
const EPSILON := 0.000001

## 影响力口径与 IdeologyProfile 的默认权重同源：
## opinion_owner_influence_weight = 2、opinion_funds_per_influence = 1000000。
## 一致性由 set_influence_weights() 在拿到理念配置时覆盖。
const DEFAULT_OWNER_INFLUENCE_WEIGHT := 2
const DEFAULT_FUNDS_PER_INFLUENCE := 1000000

var _map: MapData
## 经济门面按需解析：展板可能在玩家国家与经济运行时绑定之前就配置好，
## 抓一次对象快照会在首帧之后永久读到 null。
var _economy_provider: Callable
var _economy = null
var _inspector: CellInspectorViewModel
var _world_clock: WorldClock
var _good_categories: GoodCategoryTable
var _strata: SocialStrataTable
var _owner_weight := DEFAULT_OWNER_INFLUENCE_WEIGHT
var _funds_per_influence := DEFAULT_FUNDS_PER_INFLUENCE

## cache_key = "cell:day"。市场与人口都按提交边界推进，但悬停卡与检查器
## 同样以日为单位失效；共用日键可以避免两套时间线互相打脸。
var _cache: Dictionary = {}
var _cache_order: Array = []
var _stats := {"builds": 0, "hits": 0, "pending": 0}


func set_context(map: MapData, economy_provider: Callable,
		inspector: CellInspectorViewModel, world_clock: WorldClock) -> void:
	_map = map
	_economy_provider = economy_provider
	_economy = null
	_inspector = inspector
	_world_clock = world_clock
	if _good_categories == null:
		_good_categories = GoodCategoryTable.load_default()
	if _strata == null:
		_strata = SocialStrataTable.load_default()
	_cache.clear()
	_cache_order.clear()
	_stats = {"builds": 0, "hits": 0, "pending": 0}
	ResourceProfileRegistry.ensure_loaded()
	GoodProfileRegistry.ensure_loaded()


func set_taxonomy_tables(good_categories: GoodCategoryTable,
		strata_table: SocialStrataTable) -> void:
	if good_categories != null:
		_good_categories = good_categories
	if strata_table != null:
		_strata = strata_table
	_cache.clear()
	_cache_order.clear()


## 理念配置里的影响力权重是这份排名口径的上游；取不到时沿用默认值。
func set_influence_weights(owner_weight: int, funds_per_influence: int) -> void:
	_owner_weight = maxi(owner_weight, 0)
	_funds_per_influence = maxi(funds_per_influence, 1)
	_cache.clear()
	_cache_order.clear()


func debug_stats() -> Dictionary:
	return {
		"entries": _cache.size(),
		"builds": int(_stats["builds"]),
		"hits": int(_stats["hits"]),
		"pending": int(_stats["pending"]),
	}


## 返回 {"ok": true, "market": {...}, "cohorts": {...}}，
## 或 {"ok": false, "pending": true}（原生尚未就绪 / 该格无数据）。
func build(cell_index: int) -> Dictionary:
	if _map == null or cell_index < 0:
		return {"ok": false, "reason": "no_context"}
	_economy = _economy_provider.call() if _economy_provider.is_valid() else null
	if _economy == null:
		return {"ok": false, "reason": "no_context"}
	var day := _day()
	var local_army := _local_army_for_cell(cell_index)
	var key := _cache_key(cell_index, day, local_army)
	var cached: Dictionary = _cache.get(key, {})
	if not cached.is_empty():
		_stats["hits"] = int(_stats["hits"]) + 1
		return cached

	var population: Dictionary = _economy.population_cell_snapshot(cell_index, false)
	var population_day := int(population.get("read_view_day", day))
	var day_ready := population_day >= day or (day == 0 and population_day == -1)
	var population_ready := bool(population.get("ok", false)) \
		and population.has("populations") and day_ready
	if not population_ready:
		# 已知有人定居的格子在首次订阅人口时一并订阅市场与组织度，
		# 让后台在同一次 read-view 刷新里把三份快照备齐，省掉一轮串行重试。
		_subscribe_settled_views(cell_index, _is_settled_hint(cell_index))
		return _pending_payload(population, not day_ready)
	var resident_total := _population_total(population)
	# 无人区没有市场：不把一张全零的表摆给玩家看，也不白白占一个 read-view 订阅。
	var settled := resident_total > 0
	var army_pop := int(local_army.get("population", 0)) if settled else 0
	var population_total := resident_total + army_pop
	var market: Dictionary = {}
	var mobilization: Dictionary = {}
	if settled:
		market = _economy.market_cell_snapshot(cell_index)
		if _economy.has_method("cell_mobilization_snapshot"):
			mobilization = _economy.cell_mobilization_snapshot(cell_index)
		var market_day := int(market.get("read_view_day", population_day))
		if not bool(market.get("ok", false)) or not market.has("good_ids") \
				or market_day != population_day:
			return _pending_payload(market, market_day != population_day)
		var mobilization_stale := bool(mobilization.get("ok", false)) \
			and int(mobilization.get("read_view_day", population_day)) != population_day
		if mobilization_stale or _snapshot_pending(mobilization):
			return _pending_payload(mobilization, mobilization_stale)

	var payload := {
		"ok": true,
		"cell_index": cell_index,
		"day": day,
		"settled": settled,
		"population": population_total,
		"market": _market_block(market),
		"cohorts": _cohort_block(_cohort_rows(population, mobilization, local_army if settled else {})),
	}
	_stats["builds"] = int(_stats["builds"]) + 1
	_store(key, payload)
	return payload


func _pending_payload(snapshot: Dictionary, stale: bool) -> Dictionary:
	var pending := stale or _snapshot_pending(snapshot)
	if pending:
		_stats["pending"] = int(_stats["pending"]) + 1
	return {"ok": false, "pending": pending}


## 悬停格一确定（悬停卡停稳）就预约原生 read-view，让「请求 → 后台组好 → 本次读回」
## 这一趟跑在展板自己的停留门槛之内，而不是等门槛到期才发出第一次查询。
##
## 只订阅、不产出读数：payload 仍由 build() 在门槛到期时按「三份视图同一发布日」
## 的规则组装，未就绪就继续按 pending 重试——这里不缓存任何东西，也不拿旧值顶替。
## 订阅集合与 build() 完全一致（人口；已定居时再加市场与组织度），命中缓存就直接返回。
func prefetch(cell_index: int) -> void:
	if _map == null or cell_index < 0 or _map.cell_at(cell_index) == null:
		return
	if _cache.has(_cache_key(cell_index, _day())):
		return
	_economy = _economy_provider.call() if _economy_provider.is_valid() else null
	if _economy == null:
		return
	var population: Dictionary = _economy.population_cell_snapshot(cell_index, false)
	var settled := false
	if bool(population.get("ok", false)) and population.has("populations"):
		settled = _population_total(population) > 0
	else:
		settled = _is_settled_hint(cell_index)
	_subscribe_settled_views(cell_index, settled)


## 该格当日的展板数据是否已经在缓存里。命中时调用方可以直接出表，不必再等停留门槛：
## 缓存键就是 `cell:day`，命中的仍是被发布的那一天，不存在把旧值当当日。
func cached(cell_index: int) -> bool:
	if cell_index < 0:
		return false
	return _cache.has(_cache_key(cell_index, _day()))


func _cache_key(cell_index: int, day: int, local_army: Dictionary = {}) -> String:
	var info := local_army if not local_army.is_empty() else _local_army_for_cell(cell_index)
	var army_pop := int(info.get("population", 0))
	if army_pop > 0:
		return "%d:%d:a%d:%d" % [cell_index, day, army_pop, int(info.get("funds", 0))]
	return "%d:%d" % [cell_index, day]


func _local_army_for_cell(cell_index: int) -> Dictionary:
	var observer := _inspector._player_country_handle() \
		if _inspector != null and _inspector.has_method("_player_country_handle") else 0
	return LocalArmyPopulation.for_cell(_inspector, cell_index, observer)


## build() 与 prefetch() 共用的订阅集合：已定居格才值得开市场与组织度两张表。
func _subscribe_settled_views(cell_index: int, settled: bool) -> void:
	if not settled or _economy == null:
		return
	_economy.market_cell_snapshot(cell_index)
	if _economy.has_method("cell_mobilization_snapshot"):
		_economy.cell_mobilization_snapshot(cell_index)


## 展板口径的人口总数：原生摘要给了总数就用它，否则累加逐阶层人口。
func _population_total(snapshot: Dictionary) -> int:
	var total := int(snapshot.get("population", 0))
	if total > 0:
		return total
	for raw in snapshot.get("populations", PackedInt64Array()):
		total += maxi(int(raw), 0)
	return total


func _snapshot_pending(snapshot: Dictionary) -> bool:
	return bool(snapshot.get("busy", false)) or bool(snapshot.get("read_view_pending", false))


func _is_settled_hint(cell_index: int) -> bool:
	if _inspector == null:
		return false
	return int(_inspector.population_summary(cell_index).get("population", 0)) > 0


# ───────────────────────────── 物资大类 ─────────────────────────────

## 按 GoodCategoryTable 聚合为 5+1 大类：
## - 供需净差 % = (有效供给价值 - 总需求价值) / 总需求价值（有效供给含本地产出 + 贸易进口）；
## - 物价偏离 % = 流量/存货加权价格相对成本锚的涨跌幅；
## - 动态排序：当地经济体量占比主导，缺口与价格剧烈波动上浮，忽略空类。
func _market_block(snapshot: Dictionary) -> Dictionary:
	var good_ids: PackedStringArray = snapshot.get("good_ids", PackedStringArray())
	if good_ids.is_empty():
		return {"rows": [], "count": 0, "stock_scale": ""}
	if _good_categories == null:
		_good_categories = GoodCategoryTable.load_default()
	if _good_categories == null or _good_categories.category_count() <= 0:
		return {"rows": [], "count": 0, "stock_scale": ""}

	var stock: PackedInt64Array = snapshot.get("stock", PackedInt64Array())
	var price: PackedInt32Array = snapshot.get("price", PackedInt32Array())
	var demand_ema: PackedInt64Array = snapshot.get("demand_ema", PackedInt64Array())
	var business_ema: PackedInt64Array = snapshot.get(
		"business_demand_ema", PackedInt64Array())
	var market_scoped := snapshot.has("market_offered_supply_ema") \
		and snapshot.has("market_trade_import_ema")
	var supply_ema: PackedInt64Array = snapshot.get(
		"market_offered_supply_ema" if market_scoped else "offered_supply_ema",
		PackedInt64Array())
	var import_ema: PackedInt64Array = snapshot.get(
		"market_trade_import_ema" if market_scoped else "trade_import_ema",
		PackedInt64Array())
	var anchor_price: PackedInt32Array = snapshot.get(
		"cost_anchor_price", PackedInt32Array())
	var shortage_q16: PackedInt32Array = snapshot.get(
		"shortage_q16", PackedInt32Array())
	var technology: PackedByteArray = snapshot.get(
		"good_technology_available", PackedByteArray())
	var count := good_ids.size()
	var enforce_technology := technology.size() == count

	var buckets: Array[Dictionary] = []
	for cat_idx in range(_good_categories.category_count()):
		var meta := _good_categories.category(cat_idx)
		buckets.append({
			"cat_idx": cat_idx,
			"id": String(meta.get("id", "")),
			"name": String(meta.get("name", "")),
			"icon": String(meta.get("icon", "metric.goods")),
			"color": meta.get("color", UITokens.DOSSIER_BRASS),
			"show_in_board": _good_categories.is_shown_in_board(cat_idx),
			"demand_value": 0.0,
			"supply_value": 0.0,
			"stock_value": 0.0,
			"shortage_weighted": 0.0,
			"max_shortage": 0.0,
			"price_num": 0.0,
			"price_den": 0.0,
			"active_goods": 0,
		})

	for i in range(count):
		var raw_price := int(price[i]) if i < price.size() else 0
		if raw_price <= 0 or (enforce_technology and technology[i] == 0):
			continue
		var stable_id := String(good_ids[i])
		var cat_idx := _good_categories.category_index_for(stable_id)
		if cat_idx < 0 or cat_idx >= buckets.size():
			continue
		var bucket: Dictionary = buckets[cat_idx]
		if not bool(bucket["show_in_board"]):
			continue

		var stock_u := float(stock[i]) / GOODS_SCALE if i < stock.size() else 0.0
		var demand_u := (float(demand_ema[i]) / GOODS_SCALE
			if i < demand_ema.size() else 0.0) \
			+ (float(business_ema[i]) / GOODS_SCALE if i < business_ema.size() else 0.0)
		var local_supply_u := float(supply_ema[i]) / GOODS_SCALE \
			if i < supply_ema.size() else 0.0
		var import_u := float(import_ema[i]) / GOODS_SCALE \
			if i < import_ema.size() else 0.0
		var eff_supply_u := local_supply_u + import_u
		if stock_u <= EPSILON and demand_u <= EPSILON and eff_supply_u <= EPSILON:
			continue

		var price_v := float(raw_price) / MONEY_SCALE
		var anchor_raw := int(anchor_price[i]) if i < anchor_price.size() else 0
		var anchor_v := float(anchor_raw) / MONEY_SCALE if anchor_raw > 0 else price_v
		var shortage_v := clampf(float(shortage_q16[i]) / Q16, 0.0, 1.0) \
			if i < shortage_q16.size() else 0.0

		var demand_val := demand_u * anchor_v
		var supply_val := eff_supply_u * anchor_v
		var stock_val := stock_u * anchor_v
		bucket["demand_value"] = float(bucket["demand_value"]) + demand_val
		bucket["supply_value"] = float(bucket["supply_value"]) + supply_val
		bucket["stock_value"] = float(bucket["stock_value"]) + stock_val
		if demand_val > EPSILON:
			bucket["shortage_weighted"] = float(bucket["shortage_weighted"]) + demand_val * shortage_v
			bucket["max_shortage"] = maxf(float(bucket["max_shortage"]), shortage_v)
		var weight := maxf(maxf(demand_u, eff_supply_u), stock_u * 0.05) * anchor_v
		if weight > EPSILON:
			bucket["price_num"] = float(bucket["price_num"]) + weight * price_v
			bucket["price_den"] = float(bucket["price_den"]) + weight * anchor_v
		bucket["active_goods"] = int(bucket["active_goods"]) + 1

	var total_flow := 0.0
	var total_stock := 0.0
	for bucket in buckets:
		if int(bucket["active_goods"]) <= 0:
			continue
		total_flow += float(bucket["demand_value"]) + float(bucket["supply_value"])
		total_stock += float(bucket["stock_value"])

	var rows: Array = []
	for bucket in buckets:
		if int(bucket["active_goods"]) <= 0:
			continue
		var demand_val := float(bucket["demand_value"])
		var supply_val := float(bucket["supply_value"])
		var stock_val := float(bucket["stock_value"])
		var flow_val := demand_val + supply_val
		var volume_share := flow_val / total_flow if total_flow > EPSILON \
			else (stock_val / total_stock if total_stock > EPSILON else 0.0)
		var avg_shortage := float(bucket["shortage_weighted"]) / demand_val \
			if demand_val > EPSILON else 0.0
		var max_shortage := float(bucket["max_shortage"])

		var balance := 0.0
		var balance_text := "0%"
		var balance_ratio := 0.0
		if demand_val > EPSILON:
			balance = (supply_val - demand_val) / demand_val
			var clamped_balance := clampf(balance, -1.0, 9.99)
			balance_text = _signed_percent_text(clamped_balance)
			balance_ratio = clampf(balance, -1.0, 1.0)
		elif supply_val > EPSILON:
			balance = 1.0
			balance_text = "+100%"
			balance_ratio = 1.0

		var price_den := float(bucket["price_den"])
		var price_index := float(bucket["price_num"]) / price_den \
			if price_den > EPSILON else 1.0
		var price_delta := clampf(price_index - 1.0, -0.99, 9.99)
		var price_text := _signed_percent_text(price_delta)

		var shortage_sig := clampf(maxf(avg_shortage, maxf(-balance, 0.0)), 0.0, 1.0)
		var price_sig := clampf((absf(price_delta) - 0.15) / 0.85, 0.0, 1.0)
		var anomaly := maxf(shortage_sig, 0.7 * price_sig)
		var priority_score := volume_share + 0.65 * anomaly * (0.25 + 0.75 * volume_share)

		rows.append({
			"cat_idx": int(bucket["cat_idx"]),
			"id": String(bucket["id"]),
			"name": String(bucket["name"]),
			"icon": String(bucket["icon"]),
			"color": bucket["color"],
			"active_goods": int(bucket["active_goods"]),
			"demand_value": demand_val,
			"supply_value": supply_val,
			"stock_value": stock_val,
			"volume_share": clampf(volume_share, 0.0, 1.0),
			"balance": balance,
			"balance_ratio": balance_ratio,
			"balance_text": balance_text,
			"balance_accent": _balance_accent(balance, avg_shortage, max_shortage),
			"avg_shortage": avg_shortage,
			"max_shortage": max_shortage,
			"price_index": price_index,
			"price_delta": price_delta,
			"price_text": price_text,
			"price_accent": _price_accent(price_index),
			"priority_score": priority_score,
		})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := float(a["priority_score"])
		var sb := float(b["priority_score"])
		if not is_equal_approx(sa, sb):
			return sa > sb
		var va := float(a["volume_share"])
		var vb := float(b["volume_share"])
		if not is_equal_approx(va, vb):
			return va > vb
		return int(a["cat_idx"]) < int(b["cat_idx"]))
	if rows.size() > MARKET_TOP_N:
		rows = rows.slice(0, MARKET_TOP_N)
	return {"rows": rows, "count": rows.size(), "stock_scale": ""}


## 供需净差与单品短缺冷暖色：缺口或内部严重短缺 = 朱红/琥珀，净盈余 = 铜绿。
func _balance_accent(balance: float, avg_shortage: float, max_shortage: float) -> Color:
	if balance <= -0.25 or avg_shortage >= 0.25 or max_shortage >= 0.50:
		return UITokens.DOSSIER_OXBLOOD
	if balance <= -0.10 or avg_shortage >= 0.10 or max_shortage >= 0.35:
		return UITokens.DOSSIER_BRASS
	if balance >= 0.10:
		return UITokens.DOSSIER_VERDIGRIS
	return UITokens.DOSSIER_INK_MUTED


## 价格相对成本锚的冷暖：贵 = 朱红，便宜 = 铜绿。颜色代替「偏高/偏低」的文字。
func _price_accent(price_index: float) -> Color:
	if price_index >= 1.5:
		return UITokens.DOSSIER_OXBLOOD
	if price_index >= 1.15:
		return UITokens.DOSSIER_BRASS
	if price_index <= 0.75:
		return UITokens.DOSSIER_VERDIGRIS
	return UITokens.DOSSIER_INK_MUTED


# ───────────────────────────── 阶层大类 ─────────────────────────────

## 按 SocialStrataTable 的严格父级大类聚合，并按「当地体量 + 异常度」动态排序：
## - 人均存款 / 收入 = 总额 / 总人口；
## - 生活水平 / 满意度 = 人口加权平均；
## - 组织度 = 组内最高 stage（同 stage 取最高组织度），绝不做人口平均以防稀释风潮预警。
func _cohort_rows(snapshot: Dictionary, mobilization: Dictionary,
		local_army: Dictionary = {}) -> Array:
	var populations: PackedInt64Array = snapshot.get("populations", PackedInt64Array())
	if populations.is_empty():
		return []
	if _strata == null:
		_strata = SocialStrataTable.load_default()
	if _strata == null or _strata.group_count() <= 0:
		return []

	var funds: PackedInt64Array = snapshot.get("funds_by_cohort", PackedInt64Array())
	var income: PackedInt64Array = snapshot.get("epoch_income_by_cohort", PackedInt64Array())
	var owner_employed: PackedInt64Array = snapshot.get(
		"owner_employed_by_cohort", PackedInt64Array())
	var satisfaction: PackedInt32Array = snapshot.get(
		"overall_satisfaction_by_cohort_q16", PackedInt32Array())
	if satisfaction.is_empty():
		satisfaction = snapshot.get("satisfaction_by_cohort_q16", PackedInt32Array())
	var living_levels: PackedInt32Array = snapshot.get(
		"living_standard_level_by_cohort", PackedInt32Array())
	var profession_indices: PackedInt32Array = snapshot.get(
		"profession_ids", PackedInt32Array())
	var profession_ids: PackedStringArray = snapshot.get(
		"profession_stable_ids", PackedStringArray())
	var ethnicity_indices: PackedInt32Array = snapshot.get("ethnicity_ids", PackedInt32Array())
	var organization := _organization_by_profession(mobilization)

	var buckets: Array[Dictionary] = []
	for g_idx in range(_strata.group_count()):
		var meta := _strata.group(g_idx)
		buckets.append({
			"group_index": g_idx,
			"id": String(meta.get("id", "")),
			"name": String(meta.get("name", "阶层")),
			"icon": String(meta.get("icon", "population.crowd")),
			"color": meta.get("color", UITokens.DOSSIER_BRASS),
			"population": 0,
			"funds": 0,
			"income": 0,
			"influence": 0.0,
			"sat_weighted": 0.0,
			"sat_people": 0,
			"living_weighted": 0.0,
			"living_people": 0,
			"org_known": false,
			"org_stage": 0,
			"org_value": -1.0,
			"org_text": "",
			"org_accent": UITokens.ACCENT,
		})

	var total_population := 0
	var total_influence := 0.0
	for i in range(populations.size()):
		var people := maxi(int(populations[i]), 0)
		if people <= 0:
			continue
		var profession_index := int(profession_indices[i]) \
			if i < profession_indices.size() else -1
		var stable_id := String(profession_ids[profession_index]) \
			if profession_index >= 0 and profession_index < profession_ids.size() else ""
		var group_idx := _strata.group_index_for_profession(stable_id)
		if group_idx < 0 or group_idx >= buckets.size():
			continue
		var bucket: Dictionary = buckets[group_idx]

		var owners := int(owner_employed[i]) if i < owner_employed.size() else 0
		var cash := int(funds[i]) if i < funds.size() else 0
		var income_raw := int(income[i]) if i < income.size() else 0
		var influence := float(people) \
			+ float(maxi(owners, 0) * _owner_weight) \
			+ float(maxi(cash, 0)) / float(_funds_per_influence)

		bucket["population"] = int(bucket["population"]) + people
		bucket["funds"] = int(bucket["funds"]) + cash
		bucket["income"] = int(bucket["income"]) + income_raw
		bucket["influence"] = float(bucket["influence"]) + influence
		total_population += people
		total_influence += influence

		if i < satisfaction.size() and satisfaction[i] >= 0:
			var sat := clampf(float(satisfaction[i]) / Q16, 0.0, 1.0)
			bucket["sat_weighted"] = float(bucket["sat_weighted"]) + sat * float(people)
			bucket["sat_people"] = int(bucket["sat_people"]) + people
		if i < living_levels.size() and living_levels[i] >= 0:
			bucket["living_weighted"] = float(bucket["living_weighted"]) \
				+ float(living_levels[i]) * float(people)
			bucket["living_people"] = int(bucket["living_people"]) + people

		var org = organization.get(profession_index, null)
		if org != null:
			var org_dict: Dictionary = org
			var org_stage := int(org_dict.get("stage", 0))
			var org_val := float(org_dict.get("organization", 0.0))
			var take := not bool(bucket["org_known"]) \
				or org_stage > int(bucket["org_stage"]) \
				or (org_stage == int(bucket["org_stage"]) \
					and org_val > float(bucket["org_value"]))
			if take:
				bucket["org_known"] = true
				bucket["org_stage"] = org_stage
				bucket["org_value"] = org_val
				bucket["org_text"] = String(org_dict.get("organization_text", ""))
				bucket["org_accent"] = org_dict.get("accent", UITokens.ACCENT)

	var army_pop := int(local_army.get("population", 0))
	if army_pop > 0 and total_population > 0:
		var soldier_group_idx := _strata.group_index_for_profession(LocalArmyPopulation.SOLDIER_PROFESSION_ID)
		if soldier_group_idx >= 0 and soldier_group_idx < buckets.size():
			var army_funds := maxi(0, int(local_army.get("funds", 0)))
			var army_influence := float(army_pop) + float(army_funds) / float(_funds_per_influence)
			var s_bucket: Dictionary = buckets[soldier_group_idx]
			s_bucket["population"] = int(s_bucket["population"]) + army_pop
			s_bucket["funds"] = int(s_bucket["funds"]) + army_funds
			s_bucket["influence"] = float(s_bucket["influence"]) + army_influence
			total_population += army_pop
			total_influence += army_influence
			if int(s_bucket["sat_people"]) <= 0:
				var ration := clampf(float(local_army.get("ration_q16", LocalArmyPopulation.Q16)) / Q16, 0.0, 1.0)
				s_bucket["sat_weighted"] = ration * float(army_pop)
				s_bucket["sat_people"] = army_pop

	if total_population <= 0 or total_influence <= EPSILON:
		return []

	var ethnicity_count := 0
	for i in range(ethnicity_indices.size()):
		if int(ethnicity_indices[i]) >= ethnicity_count:
			ethnicity_count = int(ethnicity_indices[i]) + 1

	var rows: Array = []
	for bucket in buckets:
		var people := int(bucket["population"])
		if people <= 0:
			continue
		var pop_share := float(people) / float(total_population)
		var influence_share := float(bucket["influence"]) / total_influence
		var sat_people := int(bucket["sat_people"])
		var sat := float(bucket["sat_weighted"]) / float(sat_people) if sat_people > 0 else 0.0
		var living_people := int(bucket["living_people"])
		var living_level := roundi(float(bucket["living_weighted"]) / float(living_people)) \
			if living_people > 0 else -1
		var funds_per_capita := int(bucket["funds"]) / people
		var income_per_capita := int(bucket["income"]) / people
		var org_known := bool(bucket["org_known"])
		var org_stage := int(bucket["org_stage"])
		var group_id := String(bucket["id"])

		var base_share := 0.6 * pop_share + 0.4 * influence_share
		var org_sig := float(org_stage) / 4.0 if org_known else 0.0
		var unrest_sig := clampf((0.45 - sat) / 0.45, 0.0, 1.0)
		var unemployed_sig := clampf((pop_share - 0.05) / 0.25, 0.0, 1.0) \
			if group_id == "unemployed" and pop_share >= 0.05 else 0.0
		var anomaly := maxf(maxf(org_sig, 0.7 * unrest_sig), 0.8 * unemployed_sig)
		var priority_score := base_share + 0.60 * anomaly * (0.30 + 0.70 * base_share)

		rows.append({
			"id": group_id,
			"group_index": int(bucket["group_index"]),
			"name": String(bucket["name"]),
			"icon": String(bucket["icon"]),
			"color": bucket["color"],
			"population": people,
			"population_text": UITokens.format_compact_number_cn(float(people), 1),
			"share": clampf(pop_share, 0.0, 1.0),
			"influence_share": clampf(influence_share, 0.0, 1.0),
			"funds_text": _money_text(funds_per_capita),
			"income_text": _signed_money_text(income_per_capita),
			"income_positive": income_per_capita >= 0,
			"living_level": living_level,
			# 生活水平的词、图标、颜色统一取自地块档案的同一份口径，
			# 免得展板与档案对同一个阶层说出两种生活水平。
			"living_name": _inspector._living_standard_name(living_level) \
				if living_level >= 0 else "",
			"living_icon": _inspector._living_standard_icon(living_level) \
				if living_level >= 0 else "history",
			"living_accent": _inspector._living_standard_accent(living_level) \
				if living_level >= 0 else UITokens.DOSSIER_INK_MUTED,
			"satisfaction": sat,
			"satisfaction_text": "%d%%" % int(round(sat * 100.0)),
			"satisfaction_accent": _satisfaction_accent(sat),
			"organization": float(bucket["org_value"]) if org_known else -1.0,
			"organization_text": String(bucket["org_text"]) if org_known else "",
			"organization_stage": org_stage if org_known else 0,
			"organization_accent": bucket["org_accent"] if org_known else UITokens.ACCENT,
			"ethnicity_pending": ethnicity_count > 1,
			"priority_score": priority_score,
		})

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := float(a["priority_score"])
		var sb := float(b["priority_score"])
		if not is_equal_approx(sa, sb):
			return sa > sb
		var pa := int(a["population"])
		var pb := int(b["population"])
		if pa != pb:
			return pa > pb
		return int(a["group_index"]) < int(b["group_index"]))
	if rows.size() > COHORT_TOP_N:
		rows = rows.slice(0, COHORT_TOP_N)
	return rows


## 组织度只对职业聚合（原生约定：没有异动的职业不单列一行），
## 因此读不到就是「无组织读数」，整段不渲染，不伪造 0。
func _organization_by_profession(snapshot: Dictionary) -> Dictionary:
	var out := {}
	if not bool(snapshot.get("ok", false)):
		return out
	for raw in snapshot.get("rows", []):
		var row: Dictionary = raw
		var profession := int(row.get("profession", -1))
		if profession < 0:
			continue
		var stage := clampi(int(row.get("stage", 0)), 0, 4)
		var existing = out.get(profession, null)
		if existing != null and int((existing as Dictionary).get("stage", 0)) > stage:
			continue
		var org := clampf(float(clampi(int(row.get("mobilization_q16", 0)), 0, 65536))
			/ Q16, 0.0, 1.0)
		out[profession] = {
			"stage": stage,
			"organization": org,
			"organization_text": "%d%%" % int(round(org * 100.0)),
			"accent": _stage_accent(stage),
		}
	return out


func _cohort_block(rows: Array) -> Dictionary:
	return {"rows": rows, "count": rows.size()}


# ───────────────────────────── 展示换算 ─────────────────────────────

func _signed_percent_text(ratio: float) -> String:
	var pct := int(round(ratio * 100.0))
	if pct > 0:
		return "+%d%%" % pct
	if pct < 0:
		return "%d%%" % pct
	return "0%"


func _money_text(subunits: int) -> String:
	if subunits != 0 and absi(subunits) < 100:
		return "%.4f" % (float(subunits) / MONEY_SCALE)
	return UITokens.format_compact_number_cn(float(subunits) / MONEY_SCALE, 2)


func _signed_money_text(subunits: int) -> String:
	var body := _money_text(absi(subunits))
	return ("+" if subunits >= 0 else "-") + body


func _satisfaction_accent(value: float) -> Color:
	if value < 0.22:
		return UITokens.RISK
	if value < 0.45:
		return UITokens.WARN
	if value < 0.72:
		return UITokens.GOOD
	return UITokens.RESOURCE


func _stage_accent(stage: int) -> Color:
	if stage >= 3:
		return UITokens.RISK
	if stage >= 1:
		return UITokens.WARN
	return UITokens.ACCENT


# ───────────────────────────── 缓存 ─────────────────────────────

func current_day() -> int:
	return _day()


func _day() -> int:
	var frame := MapDrawnFrame.for_map(_map)
	if frame != null:
		return frame.received_day
	if _inspector != null:
		return _inspector.sample_day()
	if _world_clock != null:
		return _world_clock.day_index()
	return 0


func _store(key: String, payload: Dictionary) -> void:
	if _cache.size() >= CACHE_LIMIT:
		var drop := _cache_order.slice(0, CACHE_DROP)
		_cache_order = _cache_order.slice(drop.size(), _cache_order.size())
		for stale in drop:
			_cache.erase(stale)
	_cache[key] = payload
	_cache_order.append(key)
