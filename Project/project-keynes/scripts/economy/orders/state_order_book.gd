extends RefCounted
## 国家订单账本：管理一组「每 period 日在 cell 买 good 数量 qty」的长期挂单。
##
## 纯状态机，不碰世界、不发命令。服务层负责到期时走 POD opcode 13 买货。
## 与平准仓的区别：平准仓是价格触发的双向买卖，国家订单是**固定周期的单向采购**
## （军粮、建材的持续需求），两者逻辑不复用、可独立关闭。
##
## 货币守恒：每次执行只从国库转账给市场，不铸币；订单本身不持有现金。

const DEFAULT_PERIOD := 30
const MAX_ORDERS := 16

## 空账本：orders[id] = {id, cell, good_id, qty, period, next_day, enabled, spent}
static func empty_book() -> Dictionary:
	return {"schema": 1, "orders": {}, "next_id": 1, "total_spent": 0}


static func place(book: Dictionary, cell: int, good_id: StringName,
		qty: int, period: int, start_day: int) -> Dictionary:
	if cell < 0 or qty <= 0 or period <= 0:
		return {"ok": false, "code": "amount"}
	if (book["orders"] as Dictionary).size() >= MAX_ORDERS:
		return {"ok": false, "code": "full"}
	var id := int(book["next_id"])
	book["next_id"] = id + 1
	book["orders"][id] = {
		"id": id, "cell": cell, "good_id": String(good_id),
		"qty": qty, "period": period, "next_day": start_day + period,
		"enabled": true, "spent": 0, "executions": 0,
	}
	return {"ok": true, "code": "ok", "id": id}


static func country_order(book: Dictionary, id: int) -> Dictionary:
	var orders: Dictionary = book["orders"]
	return orders.get(id, {})


static func cancel(book: Dictionary, id: int) -> Dictionary:
	if not (book["orders"] as Dictionary).has(id):
		return {"ok": false, "code": "missing"}
	(book["orders"] as Dictionary).erase(id)
	return {"ok": true, "code": "ok"}


static func set_enabled(book: Dictionary, id: int, enabled: bool) -> Dictionary:
	if not (book["orders"] as Dictionary).has(id):
		return {"ok": false, "code": "missing"}
	(book["orders"] as Dictionary)[id]["enabled"] = enabled
	return {"ok": true, "code": "ok"}


## 到期的订单：返回 id 列表，并把 next_day 推进一个周期（即使本次执行失败也推进，
## 避免订单卡死；调用方可选择作废）。
static func due(book: Dictionary, day: int) -> Array:
	var out: Array = []
	for id in (book["orders"] as Dictionary).keys():
		var order: Dictionary = book["orders"][id]
		if not bool(order["enabled"]):
			continue
		if int(order["next_day"]) <= day:
			out.append(id)
			order["next_day"] = int(order["next_day"]) + int(order["period"])
			book["orders"][id] = order
	return out.duplicate()


## 记一次执行结果（钱由服务层转账；这里只记账）。
static func record(book: Dictionary, id: int, cost: int) -> void:
	if not (book["orders"] as Dictionary).has(id):
		return
	var order: Dictionary = book["orders"][id]
	order["spent"] = int(order["spent"]) + cost
	order["executions"] = int(order["executions"]) + 1
	book["orders"][id] = order
	book["total_spent"] = int(book["total_spent"]) + cost


static func to_dict(book: Dictionary) -> Dictionary:
	var orders := {}
	var keys := (book["orders"] as Dictionary).keys()
	keys.sort()
	for key in keys:
		orders[str(key)] = (book["orders"][key] as Dictionary).duplicate(true)
	return {"schema": 1, "orders": orders, "next_id": int(book["next_id"]),
		"total_spent": int(book["total_spent"])}


static func from_dict(data: Dictionary) -> Dictionary:
	if int(data.get("schema", 0)) != 1:
		return {"ok": false, "code": "schema", "book": empty_book()}
	var book := empty_book()
	for key in (data.get("orders", {}) as Dictionary).keys():
		var order: Dictionary = data["orders"][key]
		if not order.has("cell") or not order.has("qty"):
			return {"ok": false, "code": "order_invalid", "book": empty_book()}
		# 存档键是字符串，查用时是整数 id——统一转回 int 再存。
		book["orders"][int(str(key))] = order.duplicate(true)
	book["next_id"] = maxi(1, int(data.get("next_id", 1)))
	book["total_spent"] = maxi(0, int(data.get("total_spent", 0)))
	return {"ok": true, "code": "ok", "book": book}
