extends RefCounted
## 探针辅助：新 master 开局会弹「家族创立选择」并锁住日历推进
## （player_confirmation_reason == family_founding_choice_required）。
## 端到端探针若不处理，day 会一直停在 0，经济/财政永不结算，
## 表现为「服务未就绪 / AI 周期没跑 / 存档被拒」等偶发或稳定失败。
##
## 复用游戏官方 web_autotest.gd 的公开链路：从 economy_facade 拿 offer，
## 再走 controller.request_command(&"family.founding.choose", ...)。
## offer 需要若干帧才生成，所以探针应在等待循环里反复调用 try_unlock()。

static func find_controller(root: Node) -> Node:
	for node in root.find_children("*", "", true, false):
		if node.has_method("request_command") and node.has_method("get_economy_facade"):
			return node
	return null


## 尝试解除家族创立锁；成功提交返回 true，尚未就绪/无需处理返回 false。
static func try_unlock(root: Node) -> bool:
	var controller := find_controller(root)
	if controller == null:
		return false
	# 已经不锁了就不用处理。
	if controller.has_method("family_founding_locked") \
		and not bool(controller.call("family_founding_locked")):
		return false
	var facade = controller.call("get_economy_facade")
	if facade == null or not facade.has_method("family_founding_offers"):
		return false
	var result: Dictionary = facade.call("family_founding_offers", 0, 16)
	if not bool(result.get("ok", false)):
		return false
	var offers: Array = result.get("offers", [])
	if offers.is_empty():
		return false
	var offer: Dictionary = offers[0]
	var submitted: Dictionary = controller.call("request_command", &"family.founding.choose", {
		"offer_id": int(offer.get("offer_id", 0)),
		"generation": int(offer.get("generation", 0)),
		"choice_index": 0,
	})
	return bool(submitted.get("ok", false))
