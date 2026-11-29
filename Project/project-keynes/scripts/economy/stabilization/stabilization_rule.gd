extends RefCounted
## 平准仓的纯决策规则：只看一组数字，不读世界、不碰账本、不发命令。
##
## 像 `bond_ledger.gd` 一样，能在没有世界、没有原生扩展的环境里单独测；
## 真正买卖的动作留给 `stabilization_service.gd`（唯一碰世界的一层）。
##
## 价格口径：`price` 与市场快照同源（每 GOODS_SCALE=1000 单位的整数），
## `ceiling` 用 `price_effective_ceiling`。买点在 ceiling × BUY_BP 以下，
## 卖点在 ceiling × SELL_BP 以上——两个阈值之间是死区，不交易。
##
## 防套利的核心：买入按零售价 + 滑点，卖出按零售价 − 滑点，价差恒为正，
## 所以同一日或相邻日来回买卖必然亏损，不存在净赚路径。

## 买点：有效上限的 60% 以下。
const BUY_BP := 6000
## 卖点：有效上限的 95% 以上。
const SELL_BP := 9500
## 单笔成交的价格冲击上限（基点）：买入最多抬价、卖出最多压价的幅度。
const IMPACT_BP := 200
## 买卖滑点（基点）：买入多付、卖出少收，构成防套利价差。
const SPREAD_BP := 300
## 库存上限与单日预算的默认值由账本传入，规则层只接受数字。

## view:
##   price        当前零售价（整数，GOODS_SCALE 口径）
##   ceiling      有效价格上限（整数）
##   stock        市场库存（数量）
##   held         平准仓当前持仓（数量）
##   capacity     持仓上限（数量）
##   budget_left  当日剩余预算（货币，1 单位 = 10000）
##   impact_cap   本次允许的库存变动上限（数量，来自价格冲击约束）
##   storable     该商品是否可库存（storage_mode==0）
##   perishable   是否易腐（可选，默认 false）
## 返回 {ok, action:"buy"|"sell"|"none", quantity, unit_price, reason}
static func decide(view: Dictionary) -> Dictionary:
	if not bool(view.get("storable", false)):
		return _none("not_storable")
	var price := int(view.get("price", 0))
	var ceiling := int(view.get("ceiling", 0))
	if price <= 0 or ceiling <= 0:
		return _none("no_price")
	var stock := maxi(0, int(view.get("stock", 0)))
	var held := maxi(0, int(view.get("held", 0)))
	var capacity := maxi(0, int(view.get("capacity", 0)))
	var budget := maxi(0, int(view.get("budget_left", 0)))
	var impact_cap := maxi(0, int(view.get("impact_cap", 0)))
	var buy_at := ceiling * BUY_BP / 10000
	var sell_at := ceiling * SELL_BP / 10000
	if price <= buy_at:
		# 低位补库：价格越低越买，但受持仓上限、冲击上限、预算三重约束。
		var room := mini(capacity - held, impact_cap)
		room = mini(room, stock)
		if room <= 0:
			return _none("full_or_capped")
		# 买入单价含滑点；预算是货币单位（×10000 后与价格同口径）。
		var unit := _buy_unit_price(price, ceiling)
		var affordable := budget * 10000 / maxi(1, unit)
		var quantity := mini(room, affordable)
		if quantity <= 0:
			return _none("no_budget")
		return {"ok": true, "action": "buy", "quantity": quantity,
			"unit_price": unit, "reason": "cheap"}
	if price >= sell_at:
		# 高位抛售：只能在自己持仓内卖，且不超过冲击上限。
		var can_sell := mini(held, impact_cap)
		if can_sell <= 0:
			return _none("no_stock")
		var unit := _sell_unit_price(price, ceiling)
		return {"ok": true, "action": "sell", "quantity": can_sell,
			"unit_price": unit, "reason": "dear"}
	# 死区：不交易。
	return _none("deadband")


## 买入单价：零售价 + 滑点。价格冲击由数量侧（impact_cap）约束，
## 不在这里夹价格——否则买卖价都会收敛到 ceiling，价差被抹平、套利成立。
## 单位与 price 同源（GOODS_SCALE 口径的整数）。
static func _buy_unit_price(price: int, _ceiling: int) -> int:
	return maxi(1, price * (10000 + SPREAD_BP) / 10000)


## 卖出单价：零售价 − 滑点，与买价恒差 SPREAD_BP。
static func _sell_unit_price(price: int, _ceiling: int) -> int:
	return maxi(1, price * (10000 - SPREAD_BP) / 10000)


## 同一价格上来回买卖必定亏损：买价 > 卖价。
## 供自检直接断言，也供账本在结算时做防套利校验。
static func spread_is_lossy(price: int, ceiling: int) -> bool:
	return _buy_unit_price(price, ceiling) > _sell_unit_price(price, ceiling)


## 易腐衰减：按天数把库存按比例扣减，返回剩余数量。
## rate_bp 是每日损耗基点（例如 100 = 1%/日），由账本按商品配置。
static func decay(quantity: int, days: int, rate_bp: int) -> int:
	if quantity <= 0 or days <= 0 or rate_bp <= 0:
		return maxi(0, quantity)
	var remaining := quantity
	for _day in days:
		remaining = remaining * (10000 - mini(rate_bp, 10000)) / 10000
	return maxi(0, remaining)


static func _none(reason: String) -> Dictionary:
	return {"ok": true, "action": "none", "quantity": 0, "unit_price": 0, "reason": reason}
