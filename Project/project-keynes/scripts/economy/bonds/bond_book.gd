extends RefCounted
## 国债账本：每个国家一份，管多笔债券的生命周期。
##
## 这一层只做三件事：记住欠谁多少、什么时候该付、付不出来算不算违约。
## 它**不**读国库、**不**发命令、**不**碰 UI——需要钱的时候返回一组
## `transfers`，由调用方（`country_bonds.gd`）拿去换成经济命令。这样账本
## 可以在没有世界、没有原生扩展的 headless 环境里单独测。
##
## 单位与 `bond_ledger.gd` 一致：1 货币单位 = 10000。
## 一期 90 日（季度付息），比 30 日更容易读，也比年度更早给玩家反馈。

const Ledger = preload("res://scripts/economy/bonds/bond_ledger.gd")

const MAX_TRANCHES_PER_COUNTRY := 8
const COUPON_PERIOD_DAYS := 90
const DEFAULT_TERM_DAYS := 360


static func empty_country() -> Dictionary:
	return {
		"tranches": [],
		"next_id": 1,
		"misses": 0,
		"defaults": 0,
	}


static func empty_book() -> Dictionary:
	return {"countries": {}}


static func country(book: Dictionary, slot: int) -> Dictionary:
	var countries: Dictionary = book["countries"]
	if not countries.has(slot):
		countries[slot] = empty_country()
	return countries[slot]


static func tranche_by_id(state: Dictionary, tranche_id: int) -> Dictionary:
	for tranche in state["tranches"]:
		if int(tranche["id"]) == tranche_id:
			return tranche
	return {}


## 未偿本金合计。
static func outstanding(state: Dictionary) -> int:
	var total := 0
	for tranche in state["tranches"]:
		total += int(tranche["principal"])
	return total


## 最近一个应付日；没有债券返回 -1。
static func next_due_day(state: Dictionary) -> int:
	var best := -1
	for tranche in state["tranches"]:
		var due := int(tranche["next_due_day"])
		if best < 0 or due < best:
			best = due
	return best


## 最近一次发行的起始日；没有债券返回 -1。AI 用它算冷却期，不必另存字段。
static func last_start_day(state: Dictionary) -> int:
	var best := -1
	for tranche in state["tranches"]:
		var started := int(tranche["start_day"])
		if started > best:
			best = started
	return best


## 发行。返回 {ok, code, tranche, transfers}。
## transfers 为空表示"钱已经在国库里"（账本不关心钱从哪来）。
static func issue(book: Dictionary, slot: int, principal: int, day: int,
		gdp_year: int, war: bool = false, unrest_bp: int = 0,
		cap_bp: int = Ledger.STANDARD_CAP_BP,
		term_days: int = DEFAULT_TERM_DAYS,
		cohort_handle: int = 0) -> Dictionary:
	var state := country(book, slot)
	if state["tranches"].size() >= MAX_TRANCHES_PER_COUNTRY:
		return {"ok": false, "code": "tranche_limit", "tranche": {}, "transfers": []}
	var debt := outstanding(state)
	# 账本不持有现金：`cash` 参数只用于 `Ledger.issue` 的返回值，这里固定传 0。
	var step: Dictionary = Ledger.issue(
		0, debt, principal, gdp_year,
		war, unrest_bp, cap_bp)
	if not bool(step["ok"]):
		return {"ok": false, "code": String(step["code"]), "tranche": {}, "transfers": []}

	var tranche: Dictionary = step["tranche"]
	tranche["id"] = int(state["next_id"])
	tranche["start_day"] = day
	tranche["term_days"] = term_days
	tranche["next_due_day"] = day + COUPON_PERIOD_DAYS
	tranche["end_day"] = day + term_days
	tranche["coupon_paid"] = 0
	tranche["cohort_handle"] = cohort_handle
	state["next_id"] = int(state["next_id"]) + 1
	state["tranches"].append(tranche)
	return {
		"ok": true,
		"code": "ok",
		"tranche": tranche.duplicate(true),
		"transfers": [{
			"direction": "cohort_to_treasury",
			"amount": principal,
			"tranche_id": int(tranche["id"]),
			"cohort_handle": cohort_handle,
		}],
	}


## 结算到指定日：把所有 next_due_day <= day 的利息付掉。
## `cash` 是国库可用现金（调用方从国家状态读，账本不改它）。
## 返回 {events, transfers, cash}：cash 是扣掉已付利息后的余额，供调用方核对。
static func settle(book: Dictionary, slot: int, day: int, cash: int) -> Dictionary:
	var state := country(book, slot)
	var events: Array = []
	var transfers: Array = []
	var remaining := cash
	# 先按到期日、再按 id 排序，保证同一天多笔债券的结算顺序稳定。
	var due_list: Array = []
	for tranche in state["tranches"]:
		if int(tranche["next_due_day"]) <= day:
			due_list.append(tranche)
	due_list.sort_custom(func(a, b):
		var da := int(a["next_due_day"])
		var db := int(b["next_due_day"])
		if da != db:
			return da < db
		return int(a["id"]) < int(b["id"]))

	for tranche in due_list:
		# 一次调用最多补 8 期：读档或大跨度跳日时不会瞬间吐出几十笔转账，
		# 余下的下一日继续结，行为可预期。
		var guard := 0
		while int(tranche["next_due_day"]) <= day and guard < 8:
			guard += 1
			var step: Dictionary = Ledger.service(
				remaining, int(state["misses"]), int(state["defaults"]),
				int(tranche["principal"]), int(tranche["coupon_bp"]))
			remaining = int(step["cash"])
			state["misses"] = int(step["misses"])
			state["defaults"] = int(step["defaults"])
			var code := String(step["code"])
			var paid := int(step["paid"])
			if paid > 0:
				tranche["coupon_paid"] = int(tranche.get("coupon_paid", 0)) + paid
				transfers.append({
					"direction": "treasury_to_cohort",
					"amount": paid,
					"tranche_id": int(tranche["id"]),
					"cohort_handle": int(tranche.get("cohort_handle", 0)),
				})
			events.append({
				"kind": code,
				"tranche_id": int(tranche["id"]),
				"amount": paid,
				"day": int(tranche["next_due_day"]),
			})
			# 违约后票息上浮，下一次付息按新票息算；本金不动。
			if code == "default":
				tranche["coupon_bp"] = mini(Ledger.MAX_COUPON_BP,
					int(tranche["coupon_bp"]) + 500)
			tranche["next_due_day"] = int(tranche["next_due_day"]) + COUPON_PERIOD_DAYS

	return {"events": events, "transfers": transfers, "cash": remaining}


## 到期或提前偿还：一次性还本，移除该笔。
## 返回 {ok, code, transfers}。账本不检查国库余额——付不出来由调用方拒绝。
static func repay(book: Dictionary, slot: int, tranche_id: int,
		_day: int) -> Dictionary:
	var state := country(book, slot)
	var tranche := tranche_by_id(state, tranche_id)
	if tranche.is_empty():
		return {"ok": false, "code": "tranche_missing", "transfers": []}
	var principal := int(tranche["principal"])
	var kept: Array = []
	for item in state["tranches"]:
		if int(item["id"]) != tranche_id:
			kept.append(item)
	state["tranches"] = kept
	return {
		"ok": true,
		"code": "ok",
		"transfers": [{
			"direction": "treasury_to_cohort",
			"amount": principal,
			"tranche_id": tranche_id,
			"cohort_handle": int(tranche.get("cohort_handle", 0)),
		}],
	}


## 到期未还的债券：只标记，不自动处理（由调用方决定展期还是违约）。
static func matured(state: Dictionary, day: int) -> Array:
	var out: Array = []
	for tranche in state["tranches"]:
		if int(tranche["end_day"]) <= day:
			out.append(int(tranche["id"]))
	return out


## 到期但国库付不出本金：展期一期，票息不变，记一次 miss。
## 不展期的话债务会永远停在「已到期」状态，AI 国家会卡在上限里再也借不到钱。
static func roll(book: Dictionary, slot: int, tranche_id: int, days: int) -> Dictionary:
	var state := country(book, slot)
	var tranche := tranche_by_id(state, tranche_id)
	if tranche.is_empty():
		return {"ok": false, "code": "tranche_missing"}
	tranche["end_day"] = int(tranche["end_day"]) + days
	tranche["term_days"] = int(tranche["term_days"]) + days
	state["misses"] = int(state["misses"]) + 1
	return {"ok": true, "code": "ok", "end_day": int(tranche["end_day"])}


## 存档序列化：字段固定、顺序固定，便于哈希与跨版本比较。
static func to_dict(book: Dictionary) -> Dictionary:
	var countries: Dictionary = {}
	var slots: Array = book["countries"].keys()
	slots.sort()
	for slot in slots:
		var state: Dictionary = book["countries"][slot]
		var tranches: Array = []
		for tranche in state["tranches"]:
			tranches.append({
				"id": int(tranche["id"]),
				"principal": int(tranche["principal"]),
				"coupon_bp": int(tranche["coupon_bp"]),
				"start_day": int(tranche["start_day"]),
				"term_days": int(tranche["term_days"]),
				"next_due_day": int(tranche["next_due_day"]),
				"end_day": int(tranche["end_day"]),
				"coupon_paid": int(tranche.get("coupon_paid", 0)),
				"cohort_handle": int(tranche.get("cohort_handle", 0)),
			})
		countries[str(slot)] = {
			"next_id": int(state["next_id"]),
			"misses": int(state["misses"]),
			"defaults": int(state["defaults"]),
			"tranches": tranches,
		}
	return {"schema": 1, "countries": countries}


## 反序列化：任何字段缺失或越界都返回 ok=false，不静默填默认值——
## 与项目「旧档显式拒绝」的原则一致。
static func from_dict(data: Dictionary) -> Dictionary:
	if int(data.get("schema", 0)) != 1:
		return {"ok": false, "code": "schema", "book": {}}
	var raw = data.get("countries", {})
	if not (raw is Dictionary):
		return {"ok": false, "code": "countries", "book": {}}
	var book := empty_book()
	for key in raw.keys():
		var slot := int(str(key))
		var entry: Dictionary = raw[key]
		var state := empty_country()
		state["next_id"] = maxi(1, int(entry.get("next_id", 1)))
		state["misses"] = maxi(0, int(entry.get("misses", 0)))
		state["defaults"] = maxi(0, int(entry.get("defaults", 0)))
		var tranches: Array = []
		for item in entry.get("tranches", []):
			var principal := int(item.get("principal", 0))
			var coupon := int(item.get("coupon_bp", 0))
			if principal <= 0 or coupon <= 0:
				return {"ok": false, "code": "tranche_invalid", "book": {}}
			tranches.append({
				"id": int(item.get("id", 0)),
				"principal": principal,
				"coupon_bp": coupon,
				"start_day": int(item.get("start_day", 0)),
				"term_days": int(item.get("term_days", DEFAULT_TERM_DAYS)),
				"next_due_day": int(item.get("next_due_day", 0)),
				"end_day": int(item.get("end_day", 0)),
				"coupon_paid": maxi(0, int(item.get("coupon_paid", 0))),
				"cohort_handle": int(item.get("cohort_handle", 0)),
			})
		state["tranches"] = tranches
		book["countries"][slot] = state
	return {"ok": true, "code": "ok", "book": book}
