extends RefCounted
## 家族商号凭证账本：6 标的持仓、认购/赎回、分红流水。纯状态机。
##
## 守恒：认购花国库现金（服务层转账），赎回收回折价现金，分红是现金转移；
## 账本只记份额与流水，不持有、不铸造现金。
## 崩盘不产生负资产：nav 永远 >=1，持仓份额永不为负。

const Pricing = preload("res://scripts/economy/equity/equity_pricing.gd")
const MAX_SYMBOLS := 6

## 空账本：symbols[id]={family_handle, nav, asset_ema, last_day, prev_nav}
## holdings[holder][id]=shares; dividends[] 流水
static func empty_book() -> Dictionary:
	return {"schema": 1, "symbols": {}, "holdings": {}, "dividends": [],
		"total_subscribed": 0, "total_dividends": 0}


static func register(book: Dictionary, symbol_id: String, family_handle: int,
		day: int) -> Dictionary:
	if (book["symbols"] as Dictionary).size() >= MAX_SYMBOLS:
		return {"ok": false, "code": "full"}
	var nav_result: Dictionary = Pricing.revalue({"asset_value": 0, "prev_nav": 0})
	book["symbols"][symbol_id] = {
		"symbol_id": symbol_id, "family_handle": family_handle,
		"nav": int(nav_result["nav"]), "prev_nav": 0, "asset_ema": 0,
		# 设成负数保证注册后第一次 run_cycle 就能重估（否则要等 5 日才有价）。
		"last_day": day - Pricing.REVAL_DAYS, "last_asset": 0,
	}
	return {"ok": true, "code": "ok"}


static func symbol(book: Dictionary, symbol_id: String) -> Dictionary:
	return (book["symbols"] as Dictionary).get(symbol_id, {})


## 重估：按新资产净值更新 EMA 与 NAV（单次涨跌有界）。
static func revalue(book: Dictionary, symbol_id: String, asset: int,
		day: int, rate_bp: int, war: bool) -> Dictionary:
	var s := symbol(book, symbol_id)
	if s.is_empty():
		return {"ok": false, "code": "missing"}
	var ema := Pricing.ema(int(s["asset_ema"]), asset)
	var r: Dictionary = Pricing.revalue({
		"asset_value": ema, "prev_nav": int(s["nav"]),
		"rate_bp": rate_bp, "war": war,
	})
	if int(day) - int(s["last_day"]) < Pricing.REVAL_DAYS:
		return {"ok": true, "code": "idle", "nav": int(s["nav"])}
	s["asset_ema"] = ema
	s["prev_nav"] = int(s["nav"])
	s["nav"] = int(r["nav"])
	s["last_day"] = day
	s["last_asset"] = asset
	book["symbols"][symbol_id] = s
	return {"ok": true, "code": "ok", "nav": int(r["nav"])}


## 认购：holder 通常为国家句柄（国库出资）。返回应付金额 = shares × nav。
static func subscribe(book: Dictionary, symbol_id: String, holder: int,
		shares: int) -> Dictionary:
	var s := symbol(book, symbol_id)
	if s.is_empty() or shares <= 0:
		return {"ok": false, "code": "amount"}
	var cost := int(s["nav"]) * shares
	var holdings: Dictionary = book["holdings"]
	var key := str(holder)
	if not holdings.has(key):
		holdings[key] = {}
	holdings[key][symbol_id] = int(holdings[key].get(symbol_id, 0)) + shares
	book["total_subscribed"] = int(book["total_subscribed"]) + cost
	return {"ok": true, "code": "ok", "cost": cost, "shares": shares}


## 赎回：折价由 Pricing.redeem_value 计算，份额归零。
static func redeem(book: Dictionary, symbol_id: String, holder: int,
		shares: int, penalty_bp: int = 500) -> Dictionary:
	var held := shares_of(book, symbol_id, holder)
	if shares <= 0 or shares > held:
		return {"ok": false, "code": "shares"}
	var s := symbol(book, symbol_id)
	var value := Pricing.redeem_value(int(s["nav"]), shares, penalty_bp)
	book["holdings"][str(holder)][symbol_id] = held - shares
	book["total_subscribed"] = maxi(0, int(book["total_subscribed"]) - value)
	return {"ok": true, "code": "ok", "value": value, "shares": shares}


## 分红：按份额 × 每股分红派发；总额由调用方从家族现金转移，账本只记录。
static func dividend(book: Dictionary, symbol_id: String, per_share: int,
		day: int) -> Dictionary:
	var total := 0
	for holder in (book["holdings"] as Dictionary).keys():
		var shares := int((book["holdings"][holder] as Dictionary).get(symbol_id, 0))
		if shares > 0:
			total += shares * maxi(0, per_share)
	book["dividends"].append({"symbol_id": symbol_id, "per_share": per_share,
		"day": day, "total": total})
	book["total_dividends"] = int(book["total_dividends"]) + total
	return {"ok": true, "code": "ok", "total": total}


static func shares_of(book: Dictionary, symbol_id: String, holder: int) -> int:
	var holdings: Dictionary = book["holdings"]
	if not holdings.has(str(holder)):
		return 0
	return int((holdings[str(holder)] as Dictionary).get(symbol_id, 0))


static func to_dict(book: Dictionary) -> Dictionary:
	var symbols := {}
	for key in (book["symbols"] as Dictionary).keys():
		symbols[str(key)] = (book["symbols"][key] as Dictionary).duplicate(true)
	var holdings := {}
	for key in (book["holdings"] as Dictionary).keys():
		holdings[str(key)] = (book["holdings"][key] as Dictionary).duplicate(true)
	return {"schema": 1, "symbols": symbols, "holdings": holdings,
		"dividends": (book["dividends"] as Array).duplicate(true),
		"total_subscribed": int(book["total_subscribed"]),
		"total_dividends": int(book["total_dividends"])}


static func from_dict(data: Dictionary) -> Dictionary:
	if int(data.get("schema", 0)) != 1:
		return {"ok": false, "code": "schema", "book": empty_book()}
	var book := empty_book()
	book["symbols"] = (data.get("symbols", {}) as Dictionary).duplicate(true)
	book["holdings"] = (data.get("holdings", {}) as Dictionary).duplicate(true)
	book["dividends"] = (data.get("dividends", []) as Array).duplicate(true)
	book["total_subscribed"] = int(data.get("total_subscribed", 0))
	book["total_dividends"] = int(data.get("total_dividends", 0))
	return {"ok": true, "code": "ok", "book": book}
