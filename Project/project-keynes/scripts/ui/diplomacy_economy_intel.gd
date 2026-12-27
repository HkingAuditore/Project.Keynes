extends RefCounted
class_name DiplomacyEconomyIntel

## 外交档案的只读经济与市场物价整理器。
## 只读已发布的 EconomyFacade.country_economy_overview("summary" / "goods")，
## 不触碰模拟写入，不缓存跨日状态。

const MONEY_SCALE := 10000.0
const Q16 := 65536.0
const DAYS_PER_YEAR := 365
const TOP_BOARD_COUNT := 5
const DIFF_HIGHLIGHT_PCT := 8.0


static func summary(economy_facade, country_handle: int) -> Dictionary:
	if economy_facade == null or country_handle == 0 \
			or not economy_facade.has_method("country_economy_overview"):
		return {"available": false}
	var raw = economy_facade.call("country_economy_overview", country_handle, "summary")
	if not (raw is Dictionary) or not bool((raw as Dictionary).get("ok", false)):
		return {"available": false}
	var d := raw as Dictionary
	var pop := int(d.get("population", 0))
	var revenue := int(d.get("revenue_per_day", 0))
	var input_cost := int(d.get("input_cost_per_day", 0))
	var maintenance := int(d.get("maintenance_per_day", 0))
	var gdp_daily := maxi(0, revenue - input_cost - maintenance)
	var gdp_annual := gdp_daily * DAYS_PER_YEAR
	var cpi_valid := bool(d.get("consumer_price_index_valid", false))
	var ppi_valid := bool(d.get("producer_price_index_valid", false))
	var cpi_ratio := float(d.get("consumer_price_index_q16", 0)) / Q16 if cpi_valid else 0.0
	var ppi_ratio := float(d.get("producer_price_index_q16", 0)) / Q16 if ppi_valid else 0.0
	return {
		"available": true,
		"population": pop,
		"gdp_daily": gdp_daily,
		"gdp_annual": gdp_annual,
		"cpi_valid": cpi_valid,
		"cpi_ratio": cpi_ratio,
		"ppi_valid": ppi_valid,
		"ppi_ratio": ppi_ratio,
	}


static func player_price_map(economy_facade, player_handle: int) -> Dictionary:
	var out := {}
	if economy_facade == null or player_handle == 0 \
			or not economy_facade.has_method("country_economy_overview"):
		return out
	var raw = economy_facade.call("country_economy_overview", player_handle, "goods")
	if not (raw is Dictionary) or not bool((raw as Dictionary).get("ok", false)):
		return out
	var d := raw as Dictionary
	var good_indices = d.get("good_indices", PackedInt32Array())
	var ids = d.get("good_stable_ids", PackedStringArray())
	var prices = d.get("price", PackedInt32Array())
	for i in range(mini(ids.size(), prices.size())):
		var price := float(prices[i]) / MONEY_SCALE
		if price > 0.0:
			out[String(ids[i])] = price
	return out


static func partner_trade_map(economy_facade, player_handle: int) -> Dictionary:
	var out := {}
	if economy_facade == null or player_handle == 0 \
			or not economy_facade.has_method("country_trade_snapshot"):
		return out
	var offset := 0
	for _page in range(8):
		var raw = economy_facade.call("country_trade_snapshot", player_handle, "partners", offset, 64)
		if not (raw is Dictionary) or not bool((raw as Dictionary).get("ok", false)):
			break
		var d := raw as Dictionary
		var handles = d.get("partner_handles", PackedInt64Array())
		var slots = d.get("partners", PackedInt32Array())
		var imp_base = d.get("import_base", PackedInt64Array())
		var exp_base = d.get("export_base", PackedInt64Array())
		var orders = d.get("order_count", PackedInt64Array())
		var cum_imp = d.get("cumulative_import_base", PackedInt64Array())
		var cum_exp = d.get("cumulative_export_base", PackedInt64Array())
		var cum_orders = d.get("cumulative_order_count", PackedInt64Array())
		var count := mini(handles.size(), slots.size())
		for i in range(count):
			var h := int(handles[i])
			var entry := {
				"available": true,
				"slot": int(slots[i]),
				"import_base": int(_at(imp_base, i)),
				"export_base": int(_at(exp_base, i)),
				"order_count": int(_at(orders, i)),
				"cumulative_import_base": int(_at(cum_imp, i)),
				"cumulative_export_base": int(_at(cum_exp, i)),
				"cumulative_order_count": int(_at(cum_orders, i)),
			}
			if h != 0:
				out[h] = entry
			out[-1 - int(slots[i])] = entry
		if not bool(d.get("has_more", false)) or count <= 0:
			break
		offset += count
	return out


static func partner_trade_goods(economy_facade, player_handle: int, partner_slot: int) -> Dictionary:
	if economy_facade == null or player_handle == 0 or partner_slot < 0 \
			or not economy_facade.has_method("country_trade_snapshot"):
		return {"ok": false, "exports": [], "imports": []}
	var raw = economy_facade.call("country_trade_snapshot", player_handle, "partner_goods", partner_slot, 64)
	if not (raw is Dictionary) or not bool((raw as Dictionary).get("ok", false)):
		return {"ok": false, "exports": [], "imports": []}
	var d := raw as Dictionary
	var ids = d.get("good_stable_ids", PackedStringArray())
	var names = d.get("good_display_names", ids)
	var exp_qty = d.get("export_quantity", PackedInt64Array())
	var imp_qty = d.get("import_quantity", PackedInt64Array())
	var exp_val = d.get("export_base", PackedInt64Array())
	var imp_val = d.get("import_base", PackedInt64Array())
	var exp_tax = d.get("export_tariff", PackedInt64Array())
	var imp_tax = d.get("import_tariff", PackedInt64Array())
	var exp_ord = d.get("export_orders", PackedInt32Array())
	var imp_ord = d.get("import_orders", PackedInt32Array())
	var scale := maxf(1.0, float(d.get("goods_scale", 10000)))
	var exports: Array = []
	var imports: Array = []
	for i in range(ids.size()):
		var sid := String(ids[i])
		var gname := String(names[i]) if i < names.size() else sid
		var eo := int(_at(exp_ord, i))
		if eo > 0:
			exports.append({
				"id": sid, "name": gname,
				"quantity": _at(exp_qty, i) / scale,
				"value": int(_at(exp_val, i)),
				"tariff": int(_at(exp_tax, i)),
				"orders": eo,
			})
		var io := int(_at(imp_ord, i))
		if io > 0:
			imports.append({
				"id": sid, "name": gname,
				"quantity": _at(imp_qty, i) / scale,
				"value": int(_at(imp_val, i)),
				"tariff": int(_at(imp_tax, i)),
				"orders": io,
			})
	exports.sort_custom(func(a, b): return int(a.value) > int(b.value) if int(a.value) != int(b.value) else String(a.id) < String(b.id))
	imports.sort_custom(func(a, b): return int(a.value) > int(b.value) if int(a.value) != int(b.value) else String(a.id) < String(b.id))
	var recent: Array = []
	var r_ids = d.get("recent_good_stable_ids", PackedStringArray())
	var r_names = d.get("recent_good_display_names", r_ids)
	var r_days = d.get("recent_days", PackedInt64Array())
	var r_dirs = d.get("recent_directions", PackedInt32Array())
	var r_qty = d.get("recent_quantity", PackedInt64Array())
	var r_val = d.get("recent_base", PackedInt64Array())
	var r_tax = d.get("recent_tariff", PackedInt64Array())
	for i in range(r_ids.size()):
		var sid := String(r_ids[i])
		recent.append({
			"day": int(_at(r_days, i)),
			"direction": int(_at(r_dirs, i)),
			"id": sid,
			"name": String(r_names[i]) if i < r_names.size() else sid,
			"quantity": _at(r_qty, i) / scale,
			"value": int(_at(r_val, i)),
			"tariff": int(_at(r_tax, i)),
		})
	return {"ok": true, "exports": exports, "imports": imports, "recent": recent}


static func market_intel(economy_facade, target_handle: int, player_prices: Dictionary,
		macro_summary: Dictionary = {}, partner_trade: Dictionary = {}) -> Dictionary:
	if economy_facade == null or target_handle == 0 \
			or not economy_facade.has_method("country_economy_overview"):
		return {"ok": false, "reason": "暂无该国市场物价记录"}
	var raw = economy_facade.call("country_economy_overview", target_handle, "goods")
	if not (raw is Dictionary) or not bool((raw as Dictionary).get("ok", false)):
		return {"ok": false, "reason": "暂无该国市场物价记录"}
	var d := raw as Dictionary
	var good_indices = d.get("good_indices", PackedInt32Array())
	var ids = d.get("good_stable_ids", PackedStringArray())
	var names = d.get("good_display_names", ids)
	var prices = d.get("price", PackedInt32Array())
	var anchors = d.get("cost_anchor_price", PackedInt32Array())
	var shortages = d.get("shortage_q16", PackedInt32Array())
	var stocks = d.get("stock", PackedInt64Array())
	var net_supply = d.get("local_net_supply", PackedInt64Array())
	var demand_arr = d.get("demand_ema", PackedInt64Array())
	var supply_arr = d.get("offered_supply_ema", PackedInt64Array())
	var scale := maxf(1.0, float(d.get("goods_scale", 1)))
	var categories = EconomyDossierViewModel.good_categories()
	var goods: Array = []
	var group_counts: Dictionary = {}
	var any_player_compare := false

	for i in range(ids.size()):
		var stable_id := String(ids[i])
		var their_price := _at(prices, i) / MONEY_SCALE
		if their_price <= 0.0:
			continue
		var display_name := String(names[i]) if i < names.size() else stable_id
		var anchor := _at(anchors, i) / MONEY_SCALE
		var our_price := float(player_prices.get(stable_id, -1.0))
		var has_ours := our_price > 0.0
		if has_ours:
			any_player_compare = true
		var vs_ours_pct := ((their_price - our_price) / our_price) * 100.0 if has_ours else 0.0
		var vs_anchor_pct := ((their_price - anchor) / anchor) * 100.0 if anchor > 0.0 else 0.0
		var effective_pct := vs_ours_pct if has_ours else vs_anchor_pct
		var shortage := clampf(_at(shortages, i) / Q16, 0.0, 1.0)
		var stock := _at(stocks, i) / scale
		var local_net := _at(net_supply, i) / scale
		var demand := _at(demand_arr, i) / scale
		var supply := _at(supply_arr, i) / scale
		var group_id := _group_for(stable_id, categories)
		group_counts[group_id] = int(group_counts.get(group_id, 0)) + 1
		var status_text := "持平"
		var status_tone := "neutral"
		if shortage >= 0.25:
			status_text = "紧缺"
			status_tone = "bad"
		elif shortage >= 0.08:
			status_text = "偏紧"
			status_tone = "warn"
		elif effective_pct <= -DIFF_HIGHLIGHT_PCT:
			status_text = "便宜"
			status_tone = "good"
		elif effective_pct >= DIFF_HIGHLIGHT_PCT:
			status_text = "偏贵"
			status_tone = "bad"
		elif local_net > 0.0 and supply > demand:
			status_text = "充裕"
			status_tone = "good"
		goods.append({
			"id": stable_id,
			"good_index": int(good_indices[i]) if i < good_indices.size() else -1,
			"name": display_name,
			"group": group_id,
			"their_price": their_price,
			"our_price": our_price,
			"has_ours": has_ours,
			"cost_anchor": anchor,
			"vs_ours_pct": vs_ours_pct,
			"vs_anchor_pct": vs_anchor_pct,
			"effective_pct": effective_pct,
			"shortage": shortage,
			"stock": stock,
			"local_net": local_net,
			"demand": demand,
			"supply": supply,
			"status_text": status_text,
			"status_tone": status_tone,
		})

	var cheapest := goods.filter(func(g: Dictionary) -> bool: return float(g.effective_pct) < 0.0)
	cheapest.sort_custom(func(a, b):
		if not is_equal_approx(float(a.effective_pct), float(b.effective_pct)):
			return float(a.effective_pct) < float(b.effective_pct)
		return String(a.id) < String(b.id))
	var priciest := goods.filter(func(g: Dictionary) -> bool: return float(g.effective_pct) > 0.0)
	priciest.sort_custom(func(a, b):
		if not is_equal_approx(float(a.effective_pct), float(b.effective_pct)):
			return float(a.effective_pct) > float(b.effective_pct)
		return String(a.id) < String(b.id))

	var groups: Array = []
	if categories != null:
		for index in range(categories.category_count()):
			var cid := String(categories.category_id(index))
			if group_counts.has(cid):
				groups.append({"id": cid, "name": String(categories.category_name(index)), "count": int(group_counts[cid])})
	else:
		for cid in group_counts:
			groups.append({"id": cid, "name": cid, "count": int(group_counts[cid])})

	return {
		"ok": true,
		"goods": goods,
		"cheapest": cheapest.slice(0, TOP_BOARD_COUNT),
		"priciest": priciest.slice(0, TOP_BOARD_COUNT),
		"groups": groups,
		"has_player_compare": any_player_compare,
		"cpi_valid": bool(macro_summary.get("cpi_valid", false)),
		"cpi_ratio": float(macro_summary.get("cpi_ratio", 0.0)),
		"ppi_valid": bool(macro_summary.get("ppi_valid", false)),
		"ppi_ratio": float(macro_summary.get("ppi_ratio", 0.0)),
		"partner_trade": partner_trade,
	}


static func build_kpis(era_label: String, econ: Dictionary, soldiers: int, technology: int, cash: int) -> Array:
	var has_econ := bool(econ.get("available", false))
	var pop := int(econ.get("population", 0))
	var gdp_annual := int(econ.get("gdp_annual", 0))
	return [
		{"id": "era", "title": "时代", "value": era_label},
		{"id": "gdp", "title": "年 GDP", "value": _money_text(gdp_annual) if has_econ else "—"},
		{"id": "population", "title": "人口", "value": _count(pop) if has_econ else "—"},
		{"id": "soldiers", "title": "兵力", "value": _count(soldiers) if soldiers >= 0 else "未见其境"},
		{"id": "technology", "title": "科技", "value": "%d 项" % technology},
		{"id": "cash", "title": "国库", "value": _money_text(cash)},
	]


static func compare_bars(row: Dictionary, mine_territory: int, mine_soldiers: int,
		soldiers: int, mine_econ: Dictionary, theirs_econ: Dictionary) -> Array:
	var bars: Array = []
	var name := String(row.name)
	if bool(theirs_econ.get("available", false)) and bool(mine_econ.get("available", false)):
		var mine_gdp := int(mine_econ.get("gdp_annual", 0))
		var theirs_gdp := int(theirs_econ.get("gdp_annual", 0))
		if mine_gdp > 0 or theirs_gdp > 0:
			bars.append(_pair_bar("gdp", "年 GDP 对比", name, mine_gdp, theirs_gdp,
				_money_text(mine_gdp), _money_text(theirs_gdp), UITokens.DOSSIER_BRASS, UITokens.DOSSIER_SLATE))
		var mine_pop := int(mine_econ.get("population", 0))
		var theirs_pop := int(theirs_econ.get("population", 0))
		if mine_pop > 0 or theirs_pop > 0:
			bars.append(_pair_bar("population", "人口对比", name, mine_pop, theirs_pop,
				_count(mine_pop), _count(theirs_pop), UITokens.DOSSIER_VERDIGRIS, UITokens.DOSSIER_SLATE))
	var theirs_territory := int(row.territory_count)
	if mine_territory > 0 or theirs_territory > 0:
		bars.append(_pair_bar("territory", "领土对比", name, mine_territory, theirs_territory,
			"%d 格" % mine_territory, "%d 格" % theirs_territory, UITokens.DOSSIER_BRASS, UITokens.DOSSIER_SLATE))
	if soldiers > 0 or mine_soldiers > 0:
		var theirs_soldiers := maxi(soldiers, 0)
		bars.append(_pair_bar("soldiers", "兵力对比", name, mine_soldiers, theirs_soldiers,
			_count(mine_soldiers), _count(theirs_soldiers), UITokens.DOSSIER_VERDIGRIS, UITokens.DOSSIER_OXBLOOD))
	return bars


static func _pair_bar(id: String, title: String, theirs_name: String, mine: int, theirs: int,
		mine_text: String, theirs_text: String, mine_color: Color, theirs_color: Color) -> Dictionary:
	return {
		"id": id,
		"title": title,
		"total": ("本国为其 %.1f 倍" % (float(mine) / float(theirs))) if mine > 0 and theirs > 0 else "",
		"segments": [
			{"id": "mine", "label": "本国", "text": mine_text, "value": float(mine), "color": mine_color},
			{"id": "theirs", "label": theirs_name, "text": theirs_text, "value": float(theirs), "color": theirs_color},
		],
	}


static func _count(raw) -> String:
	return UITokens.format_compact_number_cn(float(raw), 1)


static func _money_text(raw) -> String:
	return UITokens.format_compact_number_cn(float(raw) / MONEY_SCALE, 2)


static func _group_for(stable_id: String, categories) -> String:
	if categories != null and categories.has_method("category_for_good"):
		var cid := String(categories.category_for_good(stable_id))
		if not cid.is_empty():
			return cid
	return "other"


static func _at(arr, index: int) -> float:
	if index < 0 or index >= arr.size():
		return 0.0
	return float(arr[index])
