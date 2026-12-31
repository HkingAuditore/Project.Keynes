extends RefCounted

const ROUTE_BLOCKED_SHORT := "路线被水域或不可通行地形隔断，本国没有城市能连通此地。"

const ROUTE_WATER_HINT := "跨水需要「河运」（湖泊）、「近海运兵」（浅海）、「天文导航」（远海）或「远洋船舶设计」（深海）。"

static func _state_text(state: int) -> String:
	return {1: "前往中", 2: "安置中", 3: "返程中", 4: "筹备中"}.get(state, "未知")


static func _diagnostic_message(code: String, raw_message: String) -> String:
	var raw := raw_message.strip_edges()
	if raw.begins_with("colonization_") or raw.begins_with("PREPARING_"):
		return _reason_text(raw)
	if not raw.is_empty():
		return raw
	return _reason_text(code) if not code.is_empty() else ""


static func command_feedback(code: String, raw: String, ok: bool) -> String:
	# Successful native updates already have a progress row. Never use the
	# unknown rejection fallback as a success message.
	if ok and code in ["colonization_queued", "colonization_cancel_queued"]:
		return ""
	if ok and raw.strip_edges().is_empty():
		return _reason_text(code, "")
	return _diagnostic_message(code, raw)


static func _reason_text(code: String, fallback: String = "无法执行开拓。") -> String:
	return {
		"colonization_target_invalid": "需选择可见的无主或本国陆地。",
		"colonization_route_unreachable": ROUTE_BLOCKED_SHORT + ROUTE_WATER_HINT,
		"colonization_route_not_passable": "路线不可通行：" + ROUTE_WATER_HINT,
		"colonization_route_not_visible": "途经未探索地块。",
		"colonization_route_territory_invalid": "途经他国领土。",
		"colonization_route_water_invalid": "航道无效，请重选目的地。",
		"colonization_route_expansion_limit": "目标过远，无法到达。",
		"colonization_population_insufficient": "源分支人口不足（至少留 1 人）。",
		"colonization_duplicate_target": "已有开拓队前往此地。",
		"colonization_requote_required": "地图状态变化，请重新确认。",
		"colonization_kit_requote_required": "条件变化，请重新确认开工包。",
		"colonization_kit_materials_short": "源地建材库存不足。",
		"colonization_preparing": "筹备中（源地备料）",
		"colonization_cancelled": "筹备已取消",
		"PREPARING_UNBUILDABLE": "源地缺建材，筹备中止并退料。",
		"PREPARING_ABORTED": "筹备中止，请核对人口和开工包。",
		"colonization_quote_expired": "报价已过期，请重选家族。",
		"colonization_quote_corrupt": "报价失效，请重开面板。",
		"colonization_quote_forbidden": "非本国报价。",
		"colonization_command_invalid": "请重新选择出发地和目的地。",
		"colonization_country_snapshot_unavailable": "暂时无法派遣。",
		"colonization_country_invalid": "无法确认所属国家。",
		"family_colonization_unavailable": "报价未就绪。",
		"colonization_family_cell_capacity": "目标家族数已达上限。",
		"economy_busy_retry": EconomyStatusCopy.BUSY,
		"colonization_started": "开拓队已出发",
		"economy_paused": "经济暂停，无法派遣。",
		"economy_not_available": "暂时无法派遣。",
		"colonization_topology_not_ready": "正在确认路线…",
		"colonization_visibility_unavailable": "视野数据不可用。",
		"colonization_expedition_invalid": "开拓队已结束。",
	}.get(code, fallback)


static func _procurement_reason_text(reason: String) -> String:
	if reason.find("procurement_budget_exhausted") >= 0:
		return "今日派遣额度已满"
	if reason.find("cash_insufficient") >= 0:
		return "国库现金不足"
	if reason.find("stock_insufficient") >= 0 or reason.find("goods_insufficient") >= 0 \
			or reason.find("stock_drift") >= 0:
		return "源地库存在成交前已被消耗"
	if reason.find("transfer_pending") >= 0:
		return "国库转账排队中"
	if reason.find("gate_closed") >= 0:
		return "暂时无法动用国库"
	if reason.find("merchant_missing") >= 0:
		return "源地没有可收款的商人"
	return "国库暂时无法采购所需物资。"
