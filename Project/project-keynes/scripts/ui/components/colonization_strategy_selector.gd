class_name ColonizationStrategySelector
extends RefCounted

## 人口流动（开拓与迁徙）的「透明单一策略 + 硬性安全护栏」选择器。
##
## 设计原则：
## - 不做黑盒综合打分，由玩家显式切换单一排序维度（最快到达 / 人口最富余 / 最省经费）；
## - 硬性安全护栏：默认绝不自动选中抽调后会跌破安全维持人口下限的出发城；
##   若所有候选都触及护栏，则不自动预选并给出清晰原因，仍允许玩家手动强选。

const STRATEGY_FASTEST := "fastest"
const STRATEGY_SURPLUS := "surplus"
const STRATEGY_CHEAPEST := "cheapest"

const STRATEGY_LABELS := {
	STRATEGY_FASTEST: "最快到达",
	STRATEGY_SURPLUS: "人口最富余",
	STRATEGY_CHEAPEST: "最省经费",
}

## 默认安全维持人口下限（低于该余量的出发城不会被自动预选）。
const DEFAULT_SAFETY_FLOOR := 200


static func normalize_strategy(strategy: String) -> String:
	if STRATEGY_LABELS.has(strategy):
		return strategy
	return STRATEGY_FASTEST


static func safe_surplus_of(quote: Dictionary, safety_floor: int = DEFAULT_SAFETY_FLOOR) -> int:
	if quote.has("safe_surplus"):
		return maxi(0, int(quote.get("safe_surplus", 0)))
	var max_pop := int(quote.get("max_population", quote.get("available_population", 0)))
	var source_total := int(quote.get("source_population", max_pop))
	var guarded := maxi(0, source_total - maxi(0, safety_floor))
	return mini(max_pop, guarded)


static func passes_safety_guard(quote: Dictionary, requested_pop: int,
		safety_floor: int = DEFAULT_SAFETY_FLOOR) -> bool:
	if not bool(quote.get("eligible", true)):
		return false
	var need := maxi(1, requested_pop)
	return safe_surplus_of(quote, safety_floor) >= need


static func pick_recommended(quotes: Array, strategy: String, requested_pop: int = 1,
		safety_floor: int = DEFAULT_SAFETY_FLOOR) -> Dictionary:
	var mode := normalize_strategy(strategy)
	var eligible_safe: Array[Dictionary] = []
	for raw in quotes:
		if not (raw is Dictionary):
			continue
		var q: Dictionary = raw
		if passes_safety_guard(q, requested_pop, safety_floor):
			eligible_safe.append(q)
	if eligible_safe.is_empty():
		return {
			"found": false,
			"strategy": mode,
			"quote": {},
			"reason": "所有候选出发城均已触及安全维持人口护栏（下限 %d 人），请手动选择。" % safety_floor,
		}

	eligible_safe.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		match mode:
			STRATEGY_SURPLUS:
				var sa := safe_surplus_of(a, safety_floor)
				var sb := safe_surplus_of(b, safety_floor)
				if sa != sb: return sa > sb
			STRATEGY_CHEAPEST:
				var ca := int(a.get("total_cost", a.get("cash_required", 0)))
				var cb := int(b.get("total_cost", b.get("cash_required", 0)))
				if ca != cb: return ca < cb
			_:
				var da := int(a.get("route_days", a.get("travel_days", 999999)))
				var db := int(b.get("route_days", b.get("travel_days", 999999)))
				if da != db: return da < db
		# 确定性次级打破平手
		var ca2 := int(a.get("source_cell", 0))
		var cb2 := int(b.get("source_cell", 0))
		if ca2 != cb2:
			return ca2 < cb2
		return int(a.get("family_handle", 0)) < int(b.get("family_handle", 0))
	)

	var best := eligible_safe[0]
	return {
		"found": true,
		"strategy": mode,
		"quote": best,
		"reason": format_reason(best, mode, safety_floor),
	}


static func format_reason(quote: Dictionary, strategy: String,
		safety_floor: int = DEFAULT_SAFETY_FLOOR) -> String:
	var mode := normalize_strategy(strategy)
	var days := int(quote.get("route_days", quote.get("travel_days", 0)))
	var surplus := safe_surplus_of(quote, safety_floor)
	var label := String(STRATEGY_LABELS.get(mode, "推荐"))
	var parts := PackedStringArray([label])
	if days > 0:
		parts.append("%d天到达" % days)
	parts.append("安全余量 %s人" % UITokens.format_compact_number_cn(surplus))
	return " · ".join(parts)
