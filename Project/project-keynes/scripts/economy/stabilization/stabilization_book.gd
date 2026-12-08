extends RefCounted
## 平准仓账本：多地块的持仓、每日预算、腐烂、流水。纯状态机，不碰世界。
##
## 与 `bond_book.gd` 同构：静态函数操作 Dictionary，便于序列化和单测；
## 真正掏钱/搬货的动作留给 `stabilization_service.gd`。
##
## 关键不变量：平准仓只保管已经属于国库的物资，买入花的是当日预算，
## 卖出回收现金进预算；买入价含滑点、卖出价减滑点，同一价格来回必亏。

const Rule = preload("res://scripts/economy/stabilization/stabilization_rule.gd")

## 默认单地块持仓上限与每日预算（货币单位，1 单位 = 10000）。
const DEFAULT_CAPACITY := 100_000
const DEFAULT_BUDGET := 50_000_000
## 默认每日价格冲击上限（数量）。
const DEFAULT_IMPACT_CAP := 10_000

## 空账本：sites[cell][good_id] = {held, budget, spent, bought, sold, decayed}
## totals = {cash_in, cash_out, net_spend}
static func empty_book() -> Dictionary:
	return {"schema": 1, "sites": {}, "totals": {
		"cash_in": 0, "cash_out": 0, "net_spend": 0,
	}}


static func site(book: Dictionary, cell: int, good_id: StringName) -> Dictionary:
	var key := "%d:%s" % [cell, String(good_id)]
	var sites: Dictionary = book["sites"]
	if not sites.has(key):
		sites[key] = {
			"cell": cell, "good_id": String(good_id),
			"held": 0, "budget": DEFAULT_BUDGET, "spent": 0,
			"bought": 0, "sold": 0, "decayed": 0,
			"last_budget_day": -1,
		}
	return sites[key]


## 每日预算重置：新的一天把 spent 归零、budget 恢复；同日重复调用是幂等的。
static func reset_budget(book: Dictionary, cell: int, good_id: StringName,
		day: int, budget: int = DEFAULT_BUDGET) -> void:
	var entry := site(book, cell, good_id)
	if int(entry["last_budget_day"]) == day:
		return
	entry["last_budget_day"] = day
	entry["budget"] = budget
	entry["spent"] = 0
	_put(book, cell, good_id, entry)


## 买入：返回 transfers（现金→市场）与量；失败返回 ok=false，不改账本。
static func buy(book: Dictionary, cell: int, good_id: StringName,
		quantity: int, unit_price: int, day: int) -> Dictionary:
	var entry := site(book, cell, good_id)
	reset_budget(book, cell, good_id, day)
	entry = site(book, cell, good_id)
	if quantity <= 0 or unit_price <= 0:
		return {"ok": false, "code": "amount"}
	var cost := quantity * unit_price
	var budget := int(entry["budget"]) - int(entry["spent"])
	if cost > budget:
		return {"ok": false, "code": "budget"}
	entry["held"] = int(entry["held"]) + quantity
	entry["spent"] = int(entry["spent"]) + cost
	entry["bought"] = int(entry["bought"]) + quantity
	_put(book, cell, good_id, entry)
	_add_totals(book, 0, cost)
	return {"ok": true, "code": "ok", "cost": cost, "quantity": quantity}


## 卖出：只能卖自己的持仓；回收现金（减滑点）回到预算。
static func sell(book: Dictionary, cell: int, good_id: StringName,
		quantity: int, unit_price: int, day: int) -> Dictionary:
	var entry := site(book, cell, good_id)
	if quantity <= 0 or unit_price <= 0:
		return {"ok": false, "code": "amount"}
	if quantity > int(entry["held"]):
		return {"ok": false, "code": "held"}
	var revenue := quantity * unit_price
	entry["held"] = int(entry["held"]) - quantity
	entry["spent"] = maxi(0, int(entry["spent"]) - revenue)
	entry["sold"] = int(entry["sold"]) + quantity
	_put(book, cell, good_id, entry)
	_add_totals(book, revenue, 0)
	return {"ok": true, "code": "ok", "revenue": revenue, "quantity": quantity}


## 易腐衰减：对指定地块商品按天数扣减库存（rate_bp 每日基点）。
static func decay(book: Dictionary, cell: int, good_id: StringName,
		days: int, rate_bp: int) -> int:
	var entry := site(book, cell, good_id)
	var before := int(entry["held"])
	var after := Rule.decay(before, days, rate_bp)
	var loss := before - after
	if loss > 0:
		entry["held"] = after
		entry["decayed"] = int(entry["decayed"]) + loss
		_put(book, cell, good_id, entry)
	return loss


## 净资产：库存按当前价估值 − 净支出。防套利验收看它不随时间增长。
static func net_assets(book: Dictionary, prices: Dictionary) -> int:
	var inventory_value := 0
	for key in (book["sites"] as Dictionary).keys():
		var entry: Dictionary = book["sites"][key]
		var unit := int(prices.get(String(entry["good_id"]), 0))
		inventory_value += int(entry["held"]) * unit
	var net_spend := int((book["totals"] as Dictionary).get("net_spend", 0))
	return inventory_value - net_spend


static func _add_totals(book: Dictionary, cash_in: int, cash_out: int) -> void:
	var totals: Dictionary = book["totals"]
	totals["cash_in"] = int(totals["cash_in"]) + cash_in
	totals["cash_out"] = int(totals["cash_out"]) + cash_out
	totals["net_spend"] = int(totals["cash_out"]) - int(totals["cash_in"])


static func _put(book: Dictionary, cell: int, good_id: StringName, entry: Dictionary) -> void:
	(book["sites"] as Dictionary)["%d:%s" % [cell, String(good_id)]] = entry


## 序列化：键排序保证哈希稳定。
static func to_dict(book: Dictionary) -> Dictionary:
	var sites := {}
	var keys := (book["sites"] as Dictionary).keys()
	keys.sort()
	for key in keys:
		sites[str(key)] = (book["sites"][key] as Dictionary).duplicate(true)
	return {"schema": 1, "sites": sites, "totals": (book["totals"] as Dictionary).duplicate(true)}


static func from_dict(data: Dictionary) -> Dictionary:
	if int(data.get("schema", 0)) != 1:
		return {"ok": false, "code": "schema", "book": empty_book()}
	var book := empty_book()
	for key in (data.get("sites", {}) as Dictionary).keys():
		var entry: Dictionary = data["sites"][key]
		if not entry.has("good_id") or not entry.has("cell"):
			return {"ok": false, "code": "site_invalid", "book": empty_book()}
		book["sites"][str(key)] = entry.duplicate(true)
	book["totals"] = (data.get("totals", {}) as Dictionary).duplicate(true)
	return {"ok": true, "code": "ok", "book": book}
