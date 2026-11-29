extends RefCounted
## 全国缺口清单的纯规则：把多个地块的缺口聚合成「按紧急度排序」的 Top N。
##
## 不读世界、不碰快照。服务层负责采集 market_cell_snapshot 传给 rank()。
## 与现有 UI 的 demand_pressure() 互补：那个是跨商品，这里是跨地块。
##
## 紧急度 = 短缺程度 × 需求规模权重；同分时覆盖天数少的优先。
## 无随机、固定排序，同一组输入永远同一输出。

## 只有短缺超过这个比例才进清单（避免噪声）。
const MIN_SHORTAGE := 0.02
## 覆盖天数低于这个值的商品算「紧急」，排序时加权。
const URGENT_COVER_DAYS := 10.0


## cells: Array[{cell, snapshot}]，snapshot 来自 market_cell_snapshot。
## limit: 返回条数上限。
## 返回 Array[{cell, good_id, shortage, cover_days, urgency}]，按 urgency 降序。
static func rank(cells: Array, limit: int = 12) -> Array:
	var rows: Array = []
	for item in cells:
		if not (item is Dictionary):
			continue
		var cell := int(item.get("cell", -1))
		var snap: Dictionary = item.get("snapshot", {})
		if cell < 0 or not bool(snap.get("ok", false)) or bool(snap.get("busy", false)):
			continue
		var ids: PackedStringArray = snap.get("good_ids", PackedStringArray())
		var demand: Array = snap.get("demand_ema", [])
		var supply: Array = snap.get("offered_supply_ema", [])
		var withdrawal: Array = snap.get("realized_withdrawal_ema", [])
		var stock: Array = snap.get("stock", [])
		var shortages: Array = snap.get("shortage_q16", [])
		var q16 := 65536.0
		for i in mini(ids.size(), shortages.size()):
			var shortage := float(int(shortages[i])) / q16
			if shortage < MIN_SHORTAGE:
				continue
			var wanted := maxf(0.0, _at(demand, i))
			if wanted <= 0.0:
				continue
			var cover_days := _cover_days(_at(stock, i), maxf(_at(withdrawal, i), wanted))
			var urgency := shortage * (1.0 + mini(wanted / 10000.0, 1.0))
			if cover_days < URGENT_COVER_DAYS:
				urgency *= 1.25
			rows.append({
				"cell": cell, "good_id": String(ids[i]),
				"shortage": shortage, "cover_days": cover_days,
				"urgency": urgency,
			})
	# 固定排序：urgency 降序，同分按 cell 升序、good_id 字典序（确定性）。
	rows.sort_custom(func(a, b):
		var ua := float(a["urgency"]); var ub := float(b["urgency"])
		if not is_equal_approx(ua, ub):
			return ua > ub
		if int(a["cell"]) != int(b["cell"]):
			return int(a["cell"]) < int(b["cell"])
		return String(a["good_id"]) < String(b["good_id"]))
	return rows.slice(0, maxi(0, limit))


static func _at(values: Array, index: int) -> float:
	if index < 0 or index >= values.size():
		return 0.0
	return float(values[index])


static func _cover_days(stock: float, daily_use: float) -> float:
	if daily_use <= 0.0:
		return 999.0
	return stock / daily_use
