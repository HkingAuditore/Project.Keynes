extends RefCounted

const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")

## Builds industry, trade, city, and goods-market reports.


static func industry_model(owner: EconomyDossierViewModel, sector_filter: int) -> Dictionary:
	var page := owner.query("buildings", sector_filter)
	if not bool(page.get("ok", false)):
		return {"ok": false, "reason": EconomyDossierViewModel._reason(page)}
	var rows: Array = []
	var stable_ids = page.get("building_stable_ids", PackedStringArray())
	var names = page.get("building_display_names", stable_ids)
	var sectors = page.get("economic_sectors", PackedInt32Array())
	var kinds = page.get("building_kinds", PackedInt32Array())
	var reason_count := int(page.get("rejection_reason_count", EconomyDossierViewModel.REJECTION_CATEGORY.size()))
	var rejections = page.get("rejection_units", PackedInt64Array())
	for row in range((page.get("type_indices", PackedInt32Array())).size()):
		var revenue := EconomyDossierViewModel._at(page.get("revenue_per_day", []), row)
		var input_cost := EconomyDossierViewModel._at(page.get("input_cost_per_day", []), row)
		var wages_paid := EconomyDossierViewModel._at(page.get("wages_paid_per_day", []), row)
		var wages_due := EconomyDossierViewModel._at(page.get("wages_due_per_day", []), row)
		var maintenance := EconomyDossierViewModel._at(page.get("maintenance_per_day", []), row)
		var tax := EconomyDossierViewModel._at(page.get("business_tax_per_day", []), row)
		var support := EconomyDossierViewModel._at(page.get("producer_support_per_day", []), row)
		var total_income := revenue + support
		var profit := total_income - input_cost - wages_paid - maintenance - tax
		var required := EconomyDossierViewModel._at(page.get("jobs_required", []), row)
		var filled := EconomyDossierViewModel._at(page.get("jobs_filled", []), row)
		var output := EconomyDossierViewModel._at(page.get("output_per_day", []), row)
		var top_reason := -1
		var top_count := 0.0
		for reason in range(mini(reason_count, EconomyDossierViewModel.REJECTION_CATEGORY.size())):
			if EconomyDossierViewModel.REJECTION_CATEGORY[reason].is_empty():
				continue
			var count := EconomyDossierViewModel._at(rejections, row * reason_count + reason)
			if count > top_count:
				top_count = count
				top_reason = reason
		var sector := int(EconomyDossierViewModel._at(sectors, row))
		var building_kind := int(EconomyDossierViewModel._at(kinds, row)) if row < kinds.size() else -1
		var is_service := building_kind == 2
		rows.append({
			"id": int(EconomyDossierViewModel._at(page.get("type_indices", []), row)),
			"stable_id": String(stable_ids[row]) if row < stable_ids.size() else "",
			"name": String(names[row]) if row < names.size() else "",
			"sector": sector,
			"kind": building_kind,
			"is_service": is_service,
			"sector_name": String(EconomyDossierViewModel.SECTORS[sector].name) if sector >= 0 and sector < EconomyDossierViewModel.SECTORS.size() else "",
			"color": EconomyDossierViewModel.SECTORS[sector].color if sector >= 0 and sector < EconomyDossierViewModel.SECTORS.size() else UITokens.FAMILY_BRASS,
			"units": EconomyDossierViewModel._at(page.get("units", []), row),
			"suspended": EconomyDossierViewModel._at(page.get("suspended_units", []), row),
			"cells": int(EconomyDossierViewModel._at(page.get("cell_count", []), row)),
			"utilization": EconomyDossierViewModel._at(page.get("utilization_q16", []), row) / EconomyDossierViewModel.Q16,
			"revenue": revenue / EconomyDossierViewModel.MONEY_SCALE,
			"input_cost": input_cost / EconomyDossierViewModel.MONEY_SCALE,
			"wages": wages_paid / EconomyDossierViewModel.MONEY_SCALE,
			"maintenance": (maintenance + tax) / EconomyDossierViewModel.MONEY_SCALE,
			"support": support / EconomyDossierViewModel.MONEY_SCALE,
			"profit": profit / EconomyDossierViewModel.MONEY_SCALE,
			"margin": clampf(profit / total_income, -1.0, 1.0) if total_income > 0.0 else (-1.0 if profit < 0.0 else 0.0),
			"fill_rate": filled / required if required > 0.0 else 1.0,
			"jobs_required": required,
			"arrears_rate": maxf(0.0, wages_due - wages_paid) / wages_due if wages_due > 0.0 else 0.0,
			"discard_rate": EconomyDossierViewModel._at(page.get("discarded_per_day", []), row) / output if output > 0.0 else 0.0,
			"pending": EconomyDossierViewModel._at(page.get("pending_units", []), row),
			"blocker": EconomyDossierViewModel.REJECTION_LABELS[top_reason] if top_reason >= 0 else "",
			"blocker_category": EconomyDossierViewModel.REJECTION_CATEGORY[top_reason] if top_reason >= 0 else "",
		})
	return {"ok": true, "rows": rows, "total": int(page.get("total", rows.size())),
		"sectors": EconomyDossierViewModel.sector_rows(owner.query("summary"))}


# ── 投资风向 ────────────────────────────────────────────────────────────
static func investment_model(owner: EconomyDossierViewModel) -> Dictionary:
	var page := owner.query("investment")
	if not bool(page.get("ok", false)):
		return {"ok": false, "reason": EconomyDossierViewModel._reason(page)}
	var reason_count := int(page.get("rejection_reason_count", EconomyDossierViewModel.REJECTION_CATEGORY.size()))
	var histogram = page.get("rejection_units", PackedInt64Array())
	var sector_pending = page.get("sector_pending_units", PackedInt64Array())
	var sector_rejections = page.get("sector_rejection_units", PackedInt64Array())
	var flow_segments: Array = []
	for sector in EconomyDossierViewModel.SECTORS:
		flow_segments.append({"label": sector.name, "value": EconomyDossierViewModel._at(sector_pending, int(sector.id)),
			"color": sector.color, "text": "%d" % int(EconomyDossierViewModel._at(sector_pending, int(sector.id)))})
	var categories: Array = []
	for category in EconomyDossierViewModel.BOTTLENECK_ORDER:
		var reasons: Array = []
		var total := 0.0
		var by_sector := PackedFloat32Array()
		by_sector.resize(EconomyDossierViewModel.SECTORS.size())
		for reason in range(mini(reason_count, EconomyDossierViewModel.REJECTION_CATEGORY.size())):
			if EconomyDossierViewModel.REJECTION_CATEGORY[reason] != category:
				continue
			var count := EconomyDossierViewModel._at(histogram, reason)
			total += count
			for sector in range(EconomyDossierViewModel.SECTORS.size()):
				by_sector[sector] += EconomyDossierViewModel._at(sector_rejections, sector * reason_count + reason)
			if count > 0.0:
				reasons.append({"reason": reason, "label": EconomyDossierViewModel.REJECTION_LABELS[reason], "count": count})
		reasons.sort_custom(func(a, b): return float(a.count) > float(b.count))
		var meta: Dictionary = EconomyDossierViewModel.BOTTLENECK_META[category]
		categories.append({"id": category, "label": meta.label, "icon": meta.icon,
			"total": total, "reasons": reasons, "by_sector": by_sector, "advice": meta.advice})
	categories.sort_custom(func(a, b): return float(a.total) > float(b.total))
	var pending_rows: Array = []
	var types = page.get("pending_type_indices", PackedInt32Array())
	var day := int(page.get("current_day", 0))
	for row in range(types.size()):
		var type_index := int(types[row])
		pending_rows.append({"id": type_index,
			"name": String(owner._facade.building_display_name(type_index)) if owner._facade != null else str(type_index),
			"units": EconomyDossierViewModel._at(page.get("pending_units", []), row),
			"groups": int(EconomyDossierViewModel._at(page.get("pending_groups", []), row)),
			"days_left": maxi(0, int(EconomyDossierViewModel._at(page.get("pending_first_ready_day", []), row)) - day)})
	pending_rows.sort_custom(func(a, b): return float(a.units) > float(b.units))
	return {"ok": true, "flow": flow_segments,
		"pending_total": int(page.get("pending_total_units", 0)),
		"categories": categories, "pending": pending_rows,
		"sufficient_units": EconomyDossierViewModel._at(histogram, EconomyDossierViewModel.REJECTION_SUFFICIENT),
		"pressure": EconomyDossierViewModel.demand_pressure(owner.query("goods"), 6)}


## 需求压力：短缺 × 需求量 越高，越可能吸引投资。
static func demand_pressure(goods: Dictionary, limit: int) -> Array:
	if not bool(goods.get("ok", false)):
		return []
	var rows: Array = []
	var names = goods.get("good_display_names", goods.get("good_stable_ids", PackedStringArray()))
	var demand = goods.get("demand_ema", PackedInt64Array())
	var supply = goods.get("offered_supply_ema", PackedInt64Array())
	var shortages = goods.get("shortage_q16", PackedInt32Array())
	var price = goods.get("price", PackedInt64Array())
	var anchor = goods.get("cost_anchor_price", PackedInt64Array())
	for row in range(names.size()):
		var wanted := EconomyDossierViewModel._at(demand, row)
		if wanted <= 0.0:
			continue
		var shortage := EconomyDossierViewModel._at(shortages, row) / EconomyDossierViewModel.Q16
		var cover := EconomyDossierViewModel._at(supply, row) / wanted
		var price_index := EconomyDossierViewModel._at(price, row) / EconomyDossierViewModel._at(anchor, row) if EconomyDossierViewModel._at(anchor, row) > 0.0 else 1.0
		var pressure := clampf(shortage * 0.6 + clampf(1.0 - cover, 0.0, 1.0) * 0.4, 0.0, 1.0)
		if pressure <= 0.05:
			continue
		rows.append({"row": row, "name": String(names[row]), "pressure": pressure,
			"cover": cover, "price_index": price_index, "shortage": shortage})
	rows.sort_custom(func(a, b): return float(a.pressure) > float(b.pressure))
	return rows.slice(0, limit)


# ── 物资市场 ────────────────────────────────────────────────────────────
static func market_model(owner: EconomyDossierViewModel, group_filter: String) -> Dictionary:
	var page := owner.query("goods")
	if not bool(page.get("ok", false)):
		return {"ok": false, "reason": EconomyDossierViewModel._reason(page)}
	var scale := maxf(1.0, float(page.get("goods_scale", 1)))
	var stable_ids = page.get("good_stable_ids", PackedStringArray())
	var names = page.get("good_display_names", stable_ids)
	var cells: Array = []
	var groups := {}
	for row in range(stable_ids.size()):
		var stable_id := String(stable_ids[row])
		var group := EconomyDossierViewModel.good_group(stable_id)
		if not group_filter.is_empty() and group != group_filter:
			continue
		var demand := EconomyDossierViewModel._at(page.get("demand_ema", []), row)
		var supply := EconomyDossierViewModel._at(page.get("offered_supply_ema", []), row)
		var withdrawal := EconomyDossierViewModel._at(page.get("realized_withdrawal_ema", []), row)
		var stock := EconomyDossierViewModel._at(page.get("stock", []), row)
		var shortage := EconomyDossierViewModel._at(page.get("shortage_q16", []), row) / EconomyDossierViewModel.Q16
		var anchor := EconomyDossierViewModel._at(page.get("cost_anchor_price", []), row)
		var price := EconomyDossierViewModel._at(page.get("price", []), row)
		var cover := supply / demand if demand > 0.0 else (2.0 if supply > 0.0 else 1.0)
		# 热度：短缺为正（暗红），过剩为负（铜绿）。过剩用库存可用天数衡量。
		var days_of_stock := stock / maxf(withdrawal, demand) if maxf(withdrawal, demand) > 0.0 else 999.0
		var traded := demand > 0.0 or supply > 0.0 or withdrawal > 0.0
		var surplus := clampf((days_of_stock - 30.0) / 120.0, 0.0, 1.0) \
			if shortage < 0.02 and traded else 0.0
		var heat := shortage if shortage >= 0.02 else -surplus
		cells.append({"id": stable_id, "row": row, "name": String(names[row]), "group": group,
			"heat": clampf(heat, -1.0, 1.0), "shortage": shortage,
			"price_index": price / anchor if anchor > 0.0 else 1.0,
			"price": price / EconomyDossierViewModel.MONEY_SCALE,
			"cost_anchor": anchor / EconomyDossierViewModel.MONEY_SCALE,
			"demand": demand / scale, "supply": supply / scale,
			"stock": stock / scale, "days_of_stock": days_of_stock,
			"flow_days": int(page.get("flow_days", 0)),
			"local_output": EconomyDossierViewModel._at(page.get("local_output", []), row) / scale,
			"local_consumption": EconomyDossierViewModel._at(page.get("local_consumption", []), row) / scale,
			"local_net": EconomyDossierViewModel._at(page.get("local_net_supply", []), row) / scale,
			"national_market": int(page.get("market_scope", -1)) == 0,
			"import": EconomyDossierViewModel._at(page.get("trade_import_ema", []), row) / scale,
			"export": EconomyDossierViewModel._at(page.get("trade_export_ema", []), row) / scale,
			"shortage_cells": int(EconomyDossierViewModel._at(page.get("shortage_cell_count", []), row)),
			"market_cells": int(EconomyDossierViewModel._at(page.get("market_cell_count", []), row))})
		groups[group] = int(groups.get(group, 0)) + 1
	var group_rows: Array = []
	var categories := EconomyDossierViewModel.good_categories()
	if categories != null:
		for index in range(categories.category_count()):
			var cat_id := categories.category_id(index)
			if groups.has(cat_id):
				group_rows.append({
					"id": cat_id,
					"name": categories.category_name(index),
					"count": groups[cat_id],
				})
	return {"ok": true, "cells": cells, "groups": group_rows}



static func good_group(stable_id: String) -> String:
	var categories := EconomyDossierViewModel.good_categories()
	if categories == null:
		return "consumer"
	return categories.category_id_for(stable_id)


# ── 贸易 ────────────────────────────────────────────────────────────────
static func trade_model(owner: EconomyDossierViewModel) -> Dictionary:
	var summary: Dictionary = owner._model.get("trade_summary", {})
	if owner._facade == null or not owner._facade.has_method("country_trade_snapshot"):
		return {"ok": false, "reason": "国家贸易查询暂不可用"}
	var key := "trade|goods"
	var goods: Dictionary = owner._memo.get(key, {})
	if goods.is_empty():
		goods = owner._facade.country_trade_snapshot(owner._country_handle, "goods", 0, 64)
		owner._memo[key] = goods
	var partners: Dictionary = owner._memo.get("trade|partners", {})
	if partners.is_empty():
		partners = owner._facade.country_trade_snapshot(owner._country_handle, "partners", 0, 16)
		owner._memo["trade|partners"] = partners
	var rows: Array = []
	if bool(goods.get("ok", false)):
		var indices = goods.get("goods", PackedInt32Array())
		for row in range(indices.size()):
			var good := int(indices[row])
			var import_value := EconomyDossierViewModel._at(goods.get("import_base", []), row)
			var export_value := EconomyDossierViewModel._at(goods.get("export_base", []), row)
			rows.append({"id": good, "name": String(owner._facade.good_display_name(good)),
				"import": import_value / EconomyDossierViewModel.MONEY_SCALE, "export": export_value / EconomyDossierViewModel.MONEY_SCALE,
				"net": (export_value - import_value) / EconomyDossierViewModel.MONEY_SCALE,
				"import_qty": EconomyDossierViewModel._at(goods.get("import_quantity", []), row),
				"export_qty": EconomyDossierViewModel._at(goods.get("export_quantity", []), row),
				"tariff": (EconomyDossierViewModel._at(goods.get("import_tariff", []), row)
					+ EconomyDossierViewModel._at(goods.get("export_tariff", []), row)) / EconomyDossierViewModel.MONEY_SCALE,
				"cumulative_import": EconomyDossierViewModel._at(goods.get("cumulative_import_base", []), row) / EconomyDossierViewModel.MONEY_SCALE,
				"cumulative_export": EconomyDossierViewModel._at(goods.get("cumulative_export_base", []), row) / EconomyDossierViewModel.MONEY_SCALE})
	var partner_rows: Array = []
	if bool(partners.get("ok", false)):
		var slots = partners.get("partners", PackedInt32Array())
		for row in range(slots.size()):
			var handle := int(EconomyDossierViewModel._at(partners.get("partner_handles", []), row))
			var import_value := EconomyDossierViewModel._at(partners.get("import_base", []), row)
			var export_value := EconomyDossierViewModel._at(partners.get("export_base", []), row)
			partner_rows.append({"id": handle, "name": owner._partner_name(handle, int(slots[row])),
				"import": import_value / EconomyDossierViewModel.MONEY_SCALE, "export": export_value / EconomyDossierViewModel.MONEY_SCALE,
				"orders": int(EconomyDossierViewModel._at(partners.get("order_count", []), row))})
	return {"ok": bool(summary.get("ok", false)) or bool(goods.get("ok", false)),
		"reason": String(summary.get("reason", goods.get("reason", ""))),
		"imports": float(summary.get("previous_import_base", 0)) / EconomyDossierViewModel.MONEY_SCALE,
		"exports": float(summary.get("previous_export_base", 0)) / EconomyDossierViewModel.MONEY_SCALE,
		"tariff": float(summary.get("previous_tariff_net_income", 0)) / EconomyDossierViewModel.MONEY_SCALE,
		"cumulative_imports": float(summary.get("cumulative_import_base", 0)) / EconomyDossierViewModel.MONEY_SCALE,
		"cumulative_exports": float(summary.get("cumulative_export_base", 0)) / EconomyDossierViewModel.MONEY_SCALE,
		"goods": rows, "partners": partner_rows}



static func _partner_name(owner: EconomyDossierViewModel, handle: int, slot: int) -> String:
	var facade = owner._model.get("country_facade", null)
	if facade != null and handle > 0 and facade.has_method("snapshot"):
		var snapshot: Dictionary = facade.snapshot(handle)
		var name := String(snapshot.get("country_name", snapshot.get("display_name", "")))
		if bool(snapshot.get("ok", false)) and not name.is_empty():
			return name
	return "国家 %d" % slot


# ── 城市 ────────────────────────────────────────────────────────────────
static func cities_model(owner: EconomyDossierViewModel) -> Dictionary:
	var page := owner.query("settlements", -1, 0, 0, -1)
	if not bool(page.get("ok", false)):
		return {"ok": false, "reason": EconomyDossierViewModel._reason(page)}
	var cells = page.get("cell_indices", PackedInt32Array())
	var names = page.get("settlement_names", PackedStringArray())
	var named = page.get("name_active", PackedByteArray())
	var good_names: PackedStringArray = page.get("good_ids", PackedStringArray())
	var tiers: PackedStringArray = page.get("prosperity_names", PackedStringArray())
	var rows: Array = []
	var villages := {"id": -2, "cell": -1, "name": "其余村落", "village": true, "count": 0,
		"population": 0.0, "income": 0.0, "satisfaction_weight": 0.0,
		"survival_weight": 0.0, "jobs_required": 0.0,
		"jobs_filled": 0.0, "units": 0.0, "suspended": 0.0, "profit": 0.0, "unemployed": 0.0}
	for row in range(cells.size()):
		var people := EconomyDossierViewModel._at(page.get("population", []), row)
		var satisfaction := EconomyDossierViewModel._at(page.get("satisfaction_q16", []), row) / EconomyDossierViewModel.Q16
		var required := EconomyDossierViewModel._at(page.get("jobs_required", []), row)
		var filled := EconomyDossierViewModel._at(page.get("jobs_filled", []), row)
		var income := EconomyDossierViewModel._at(page.get("income_per_day", []), row) / EconomyDossierViewModel.MONEY_SCALE
		var profit := EconomyDossierViewModel._at(page.get("profit_per_day", []), row) / EconomyDossierViewModel.MONEY_SCALE
		if row >= named.size() or int(named[row]) == 0:
			villages.count += 1
			villages.population += people
			villages.income += income
			villages.satisfaction_weight += satisfaction * people
			villages.survival_weight += EconomyDossierViewModel._at(
				page.get("survival_satisfaction_q16", []), row) / EconomyDossierViewModel.Q16 * people
			villages.jobs_required += required
			villages.jobs_filled += filled
			villages.units += EconomyDossierViewModel._at(page.get("building_units", []), row)
			villages.suspended += EconomyDossierViewModel._at(page.get("building_suspended_units", []), row)
			villages.profit += profit
			villages.unemployed += EconomyDossierViewModel._at(page.get("unemployed", []), row)
			continue
		var worst_good := int(EconomyDossierViewModel._at(page.get("worst_shortage_good", []), row))
		rows.append({"id": int(cells[row]), "cell": int(cells[row]), "name": String(names[row]),
			"village": false, "tier": tiers[row] if row < tiers.size() else "",
			"population": people, "income": income,
			"income_per_capita": income / people if people > 0.0 else 0.0,
			"satisfaction": satisfaction, "survival": EconomyDossierViewModel._at(page.get("survival_satisfaction_q16", []), row) / EconomyDossierViewModel.Q16,
			"fill_rate": filled / required if required > 0.0 else 1.0,
			"unemployment": EconomyDossierViewModel._at(page.get("unemployed", []), row) / people if people > 0.0 else 0.0,
			"units": EconomyDossierViewModel._at(page.get("building_units", []), row),
			"suspended": EconomyDossierViewModel._at(page.get("building_suspended_units", []), row),
			"profit": profit,
			"shortage": EconomyDossierViewModel._at(page.get("worst_shortage_q16", []), row) / EconomyDossierViewModel.Q16,
			"shortage_good": owner._good_name_from(good_names, worst_good),
			"state_day": int(EconomyDossierViewModel._at(page.get("state_day", []), row))})
	if int(villages.count) > 0:
		var people := float(villages.population)
		villages["income_per_capita"] = float(villages.income) / people if people > 0.0 else 0.0
		villages["satisfaction"] = float(villages.satisfaction_weight) / people if people > 0.0 else 0.0
		villages["survival"] = float(villages.survival_weight) / people if people > 0.0 else 0.0
		villages["fill_rate"] = float(villages.jobs_filled) / float(villages.jobs_required) \
			if float(villages.jobs_required) > 0.0 else 1.0
		villages["unemployment"] = float(villages.unemployed) / people if people > 0.0 else 0.0
		villages["shortage"] = 0.0
		villages["shortage_good"] = ""
		villages["tier"] = "%d 处" % int(villages.count)
		rows.append(villages)
	return {"ok": true, "rows": rows, "total": int(page.get("total", cells.size()))}


## 按行政区划（含未归区独立散地分组）汇总国民经济指标，并挂载每个区划的下属地块列表
## 供「行政区划与定居点」页一级汇总与二级下属地块展开使用。
static func districts_model(owner: EconomyDossierViewModel) -> Dictionary:
	var page := owner.query("settlements", -1, 0, 0, -1)
	if not bool(page.get("ok", false)):
		return {"ok": false, "reason": EconomyDossierViewModel._reason(page)}
	var dist_snap := owner.districts_snapshot()
	var has_districts := bool(dist_snap.get("ok", false)) and not (dist_snap.get("districts", []) as Array).is_empty()
	if not has_districts:
		return {"ok": false, "fallback_to_cities": true, "reason": "no_districts"}

	var cells = page.get("cell_indices", PackedInt32Array())
	var names = page.get("settlement_names", PackedStringArray())
	var named = page.get("name_active", PackedByteArray())
	var good_names: PackedStringArray = page.get("good_ids", PackedStringArray())
	var tiers: PackedStringArray = page.get("prosperity_names", PackedStringArray())

	var settlement_names := DistrictNaming.settlement_names_from_page(page)
	var name_map := DistrictNaming.resolve_country_map(
		dist_snap.get("districts", []), settlement_names)
	var cell_to_district := {}
	var groups := {}
	var ordered_ids: Array[int] = []
	for raw in dist_snap.get("districts", []):
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		if did <= 0:
			continue
		var is_cap := bool(d.get("is_capital", false))
		var nm := String(name_map.get(did, DistrictNaming.resolve_name(is_cap)))
		var center := int(d.get("center_cell", -1))
		var cell_list: PackedInt32Array = d.get("cells", PackedInt32Array())
		for c in cell_list:
			cell_to_district[int(c)] = did
		ordered_ids.append(did)
		groups[did] = {
			"id": did,
			"district_id": did,
			"center_cell": center,
			"is_capital": is_cap,
			"is_uncovered": false,
			"name": nm,
			"has_custom_tax": bool(d.get("has_custom_tax", false)),
			"cell_count": int(d.get("cell_count", cell_list.size())),
			"populated_count": 0,
			"population": 0.0,
			"income": 0.0,
			"satisfaction_weight": 0.0,
			"survival_weight": 0.0,
			"jobs_required": 0.0,
			"jobs_filled": 0.0,
			"units": 0.0,
			"suspended": 0.0,
			"profit": 0.0,
			"unemployed": 0.0,
			"shortage": 0.0,
			"shortage_good": "",
			"members": [],
		}

	var uncovered := {
		"id": -100,
		"district_id": -1,
		"center_cell": -1,
		"is_capital": false,
		"is_uncovered": true,
		"name": "未划入行政区的领土",
		"has_custom_tax": false,
		"cell_count": int(dist_snap.get("uncovered_cell_count", dist_snap.get("uncovered_land_cells", 0))),
		"populated_count": 0,
		"population": 0.0,
		"income": 0.0,
		"satisfaction_weight": 0.0,
		"survival_weight": 0.0,
		"jobs_required": 0.0,
		"jobs_filled": 0.0,
		"units": 0.0,
		"suspended": 0.0,
		"profit": 0.0,
		"unemployed": 0.0,
		"shortage": 0.0,
		"shortage_good": "",
		"members": [],
	}

	for row in range(cells.size()):
		var cell_idx := int(cells[row])
		var people := EconomyDossierViewModel._at(page.get("population", []), row)
		var satisfaction := EconomyDossierViewModel._at(page.get("satisfaction_q16", []), row) / EconomyDossierViewModel.Q16
		var survival := EconomyDossierViewModel._at(page.get("survival_satisfaction_q16", []), row) / EconomyDossierViewModel.Q16
		var required := EconomyDossierViewModel._at(page.get("jobs_required", []), row)
		var filled := EconomyDossierViewModel._at(page.get("jobs_filled", []), row)
		var income := EconomyDossierViewModel._at(page.get("income_per_day", []), row) / EconomyDossierViewModel.MONEY_SCALE
		var profit := EconomyDossierViewModel._at(page.get("profit_per_day", []), row) / EconomyDossierViewModel.MONEY_SCALE
		var units := EconomyDossierViewModel._at(page.get("building_units", []), row)
		var suspended := EconomyDossierViewModel._at(page.get("building_suspended_units", []), row)
		var unemp := EconomyDossierViewModel._at(page.get("unemployed", []), row)
		var shortage := EconomyDossierViewModel._at(page.get("worst_shortage_q16", []), row) / EconomyDossierViewModel.Q16
		var worst_good := int(EconomyDossierViewModel._at(page.get("worst_shortage_good", []), row))
		var shortage_name := owner._good_name_from(good_names, worst_good)
		var is_named: bool = row < named.size() and int(named[row]) != 0
		var cell_name := String(names[row]) if is_named and row < names.size() else "聚落 #%d" % cell_idx
		var did := int(cell_to_district.get(cell_idx, -1))
		var bucket: Dictionary = groups[did] if groups.has(did) else uncovered
		bucket["populated_count"] = int(bucket["populated_count"]) + 1
		bucket["population"] = float(bucket["population"]) + people
		bucket["income"] = float(bucket["income"]) + income
		bucket["satisfaction_weight"] = float(bucket["satisfaction_weight"]) + satisfaction * people
		bucket["survival_weight"] = float(bucket["survival_weight"]) + survival * people
		bucket["jobs_required"] = float(bucket["jobs_required"]) + required
		bucket["jobs_filled"] = float(bucket["jobs_filled"]) + filled
		bucket["units"] = float(bucket["units"]) + units
		bucket["suspended"] = float(bucket["suspended"]) + suspended
		bucket["profit"] = float(bucket["profit"]) + profit
		bucket["unemployed"] = float(bucket["unemployed"]) + unemp
		if shortage > float(bucket["shortage"]):
			bucket["shortage"] = shortage
			bucket["shortage_good"] = shortage_name
		(bucket["members"] as Array).append({
			"cell": cell_idx,
			"name": cell_name,
			"is_center": cell_idx == int(bucket["center_cell"]),
			"tier": tiers[row] if row < tiers.size() else "",
			"population": people,
			"income": income,
			"income_per_capita": income / people if people > 0.0 else 0.0,
			"satisfaction": satisfaction,
			"fill_rate": filled / required if required > 0.0 else 1.0,
			"unemployment": unemp / people if people > 0.0 else 0.0,
			"units": units,
			"suspended": suspended,
			"profit": profit,
			"shortage": shortage,
			"shortage_good": shortage_name,
		})

	var rows: Array = []
	for did in ordered_ids:
		rows.append(_finalize_district_bucket(groups[did]))
	if int(uncovered["populated_count"]) > 0 or int(uncovered["cell_count"]) > 0:
		rows.append(_finalize_district_bucket(uncovered))

	return {
		"ok": true,
		"rows": rows,
		"district_count": int(dist_snap.get("district_count", ordered_ids.size())),
		"district_limit": int(dist_snap.get("district_limit", 1)),
		"district_radius_cost": int(dist_snap.get("district_radius_cost", 25)),
		"uncovered_cells": int(dist_snap.get("uncovered_land_cells", 0)),
	}


static func _finalize_district_bucket(bucket: Dictionary) -> Dictionary:
	var people := float(bucket.get("population", 0.0))
	var required := float(bucket.get("jobs_required", 0.0))
	bucket["income_per_capita"] = float(bucket.get("income", 0.0)) / people if people > 0.0 else 0.0
	bucket["satisfaction"] = float(bucket.get("satisfaction_weight", 0.0)) / people if people > 0.0 else 0.0
	bucket["survival"] = float(bucket.get("survival_weight", 0.0)) / people if people > 0.0 else 0.0
	bucket["fill_rate"] = float(bucket.get("jobs_filled", 0.0)) / required if required > 0.0 else 1.0
	bucket["unemployment"] = float(bucket.get("unemployed", 0.0)) / people if people > 0.0 else 0.0
	var members: Array = bucket.get("members", [])
	members.sort_custom(func(a, b):
		if bool(a.get("is_center", false)) != bool(b.get("is_center", false)):
			return bool(a.get("is_center", false))
		return float(a.get("population", 0.0)) > float(b.get("population", 0.0)))
	bucket["members"] = members
	return bucket



static func _good_name_from(owner: EconomyDossierViewModel, stable_ids: PackedStringArray, index: int) -> String:
	if owner._facade != null and index >= 0:
		return String(owner._facade.good_display_name(index))
	return String(stable_ids[index]) if index >= 0 and index < stable_ids.size() else ""



static func _settlement_name(owner: EconomyDossierViewModel, cell: int) -> String:
	var page := owner.query("settlements", -1, 0, 0, -1)
	var cells = page.get("cell_indices", PackedInt32Array())
	var names = page.get("settlement_names", PackedStringArray())
	for row in range(cells.size()):
		if int(cells[row]) == cell and row < names.size() and not String(names[row]).is_empty():
			return String(names[row])
	return "村落 #%d" % cell
