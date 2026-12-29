extends SceneTree

const OverviewScript = preload("res://scripts/ui/cell_inspector/cell_overview_projection.gd")
const ListWing = preload("res://scripts/ui/components/inspector_list_wing.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures := PackedStringArray()
	_check_efficiency(failures)
	_check_price_axis(failures)
	_check_price_compare(failures)
	_check_market_scope(failures)
	_check_good_total_demand_bar(failures)
	_check_good_procurement_demand(failures)
	_check_trade_supply(failures)
	_check_economy_split(failures)
	await _check_segment_memory_and_focus(failures)
	if failures.is_empty():
		print("[cell-overview-projection] PASS")
		quit(0)
	else:
		for failure in failures:
			push_error("[cell-overview-projection] FAIL: %s" % failure)
		quit(1)


func _check_efficiency(failures: PackedStringArray) -> void:
	var neutral := 65536
	var national := 72090
	var local := neutral + (78643 - national)
	if not OverviewScript.deltas_add_up(78643, national, local, true):
		failures.append("owned sector deviations do not add to the total")
	var rows: Array = OverviewScript.efficiency_rows({
		"ok": true,
		"total_q16": PackedInt32Array([78643, neutral, 0]),
		"national_q16": PackedInt32Array([national, neutral, neutral]),
		"local_q16": PackedInt32Array([local, neutral, 0]),
		"national_applicable": PackedByteArray([1, 1, 0]),
	})
	if rows.size() != 2:
		failures.append("neutral sector was shown or a real sector was dropped: %d" % rows.size())
		return
	var first: Dictionary = rows[0]
	if String(first.get("label", "")) != "农业" \
			or "%s%s" % [String(first.get("label", "")), String(first.get("percent", ""))] != "农业+20%":
		failures.append("agriculture bonus was not shown as 农业+20%%")
	if first.has("lines") or String(first.get("percent", "")) == "":
		failures.append("efficiency row still splits the total or drops the total")
	var wiped: Dictionary = rows[1]
	if String(wiped.get("label", "")) != "制造":
		failures.append("unowned wiped sector was not kept")
	if OverviewScript.compact_percent_text(73400) != "+12%":
		failures.append("1.12x should read +12 percent, got %s" % OverviewScript.compact_percent_text(73400))
	if OverviewScript.compact_percent_text(67174) != "+2.5%":
		failures.append("fractional percent was collapsed, got %s" % OverviewScript.compact_percent_text(67174))
	var badges: Array = OverviewScript.efficiency_badges({
		"ok": true,
		"total_q16": PackedInt32Array([73400, 65536, 60293]),
		"national_q16": PackedInt32Array([65536, 65536, 65536]),
		"local_q16": PackedInt32Array([73400, 65536, 60293]),
		"national_applicable": PackedByteArray([0, 0, 0]),
	})
	if badges.size() != 2 or String((badges[0] as Dictionary).get("text", "")) != "农业+12%" \
			or String((badges[1] as Dictionary).get("text", "")) != "制造-8%" \
			or not bool((badges[0] as Dictionary).get("positive", false)) \
			or bool((badges[1] as Dictionary).get("positive", true)) \
			or not bool((badges[0] as Dictionary).get("lead", false)) \
			or bool((badges[1] as Dictionary).get("lead", false)):
		failures.append("hover badges dropped a real sector or kept a neutral one: %s" % str(badges))
	var ranked: Array = OverviewScript.efficiency_badges({
		"ok": true,
		"total_q16": PackedInt32Array([66847, 39322]),
		"national_q16": PackedInt32Array([65536, 65536]),
		"local_q16": PackedInt32Array([66847, 39322]),
		"national_applicable": PackedByteArray([0, 0]),
	})
	if ranked.size() != 2 or String((ranked[0] as Dictionary).get("label", "")) != "采掘" \
			or not bool((ranked[0] as Dictionary).get("lead", false)):
		failures.append("larger deviation should lead the hover row: %s" % str(ranked))
	var broken: Array = OverviewScript.efficiency_rows({
		"ok": true,
		"total_q16": PackedInt32Array([70000]),
		"national_q16": PackedInt32Array([neutral]),
		"local_q16": PackedInt32Array([neutral]),
		"national_applicable": PackedByteArray([1]),
	})
	if not broken.is_empty():
		failures.append("a sector whose parts do not add to the total was shown")
	var staple: Dictionary = OverviewScript.burden_chip("staple_food", 1.12, "食品")
	if String(staple.get("label", "")) != "主食开销" or String(staple.get("percent", "")) != "+12%" \
			or not bool(staple.get("cost", false)):
		failures.append("staple burden was not labeled 主食开销+12%%")
	var clothing: Dictionary = OverviewScript.burden_chip("clothing", 0.9, "衣着")
	if String(clothing.get("label", "")) != "衣着开销" or String(clothing.get("percent", "")) != "-10%":
		failures.append("a cheaper need was not shown as a lower expense")
	var hunting := OverviewScript.technology_chip("狩猎", 1.14)
	if String(hunting.get("label", "")) != "狩猎" or String(hunting.get("percent", "")) != "+14%":
		failures.append("a technology output bonus was not shown as 狩猎+14%%")
	var families := {"hunting": true}
	var goods := {"prepared_staples": "熟食"}
	var local_buildings := {"deadwood_gathering_camp": "枯枝采集营地"}
	if OverviewScript.technology_stat_label(
			"country.output.family.hunting_factor", families, goods, local_buildings) != "狩猎":
		failures.append("a hunting technology did not apply to a hunting cell")
	if not OverviewScript.technology_stat_label(
			"country.output.agriculture_factor", families, goods, local_buildings).is_empty():
		failures.append("the sector total was repeated as a technology chip")
	if OverviewScript.technology_stat_label(
			"country.output.good.prepared_staples_factor", families, goods, local_buildings) != "熟食":
		failures.append("a good technology was not named from the local product")
	if not OverviewScript.technology_stat_label(
			"country.output.family.gold_extraction_factor", families, goods, local_buildings).is_empty():
		failures.append("a technology for an absent industry was shown")
	var unsorted_mods := [
		OverviewScript.technology_chip("采金", 1.12),
		OverviewScript.technology_chip("采集植物食物", 1.33),
		OverviewScript.technology_chip("肉类", 1.10),
		OverviewScript.technology_chip("原石", 1.22),
	]
	var sorted_mods: Array = OverviewScript.sort_modifier_rows(unsorted_mods)
	if sorted_mods.size() != 4 \
			or String((sorted_mods[0] as Dictionary).get("label", "")) != "采集植物食物" \
			or String((sorted_mods[1] as Dictionary).get("label", "")) != "原石" \
			or String((sorted_mods[2] as Dictionary).get("label", "")) != "采金" \
			or String((sorted_mods[3] as Dictionary).get("label", "")) != "肉类":
		failures.append("efficiency rows were not sorted by magnitude descending: %s" % str(sorted_mods))
	var board := CellOverviewBoard.new()
	board.set_model({"efficiency": sorted_mods})
	if board._grid_columns() != 2:
		failures.append("CellOverviewBoard should default to 2 columns at inspector width")
	var two_col_h := board.custom_minimum_size.y
	board.size = Vector2(240.0, two_col_h)
	if board._grid_columns() != 1:
		failures.append("CellOverviewBoard should collapse to 1 column below threshold")
	if board._ledger_grid_height(sorted_mods) <= two_col_h - 6.0:
		failures.append("1-column ledger height should exceed 2-column height")
	board.free()


func _check_price_compare(failures: PackedStringArray) -> void:
	var compared := OverviewScript.price_compare(
		{"ok": true, "consumer_price_index_valid": true, "consumer_price_index_q16": 125829,
			"producer_price_index_valid": true, "producer_price_index_q16": 47000},
		{"ok": true, "consumer_price_index_valid": true, "consumer_price_index_q16": 78643,
			"producer_price_index_valid": false, "producer_price_index_q16": 0},
		{"ok": true, "consumer_price_index_valid": true, "consumer_price_index_q16": 65536,
			"producer_price_index_valid": true, "producer_price_index_q16": 65536},
		true)
	var groups: Array = compared.get("groups", [])
	if groups.size() != 2:
		failures.append("price compare dropped a readable index")
		return
	var consumption: Dictionary = groups[0]
	var output: Dictionary = groups[1]
	if (consumption.get("series", []) as Array).size() != 3:
		failures.append("consumption prices did not keep 此地, 本区 and 全国")
	if (output.get("series", []) as Array).size() != 2:
		failures.append("invalid district producer price was drawn")
	if float(compared.get("scale_max", 0.0)) < 192.0:
		failures.append("shared price scale collapsed under the local index")
	var local_only := OverviewScript.price_compare(
		{"ok": true, "consumer_price_index_valid": true, "consumer_price_index_q16": 65536,
			"producer_price_index_valid": false},
		{},
		{"ok": true, "consumer_price_index_valid": true, "consumer_price_index_q16": 65536,
			"producer_price_index_valid": false},
		false)
	var lone: Array = ((local_only.get("groups", []) as Array)[0] as Dictionary).get("series", [])
	if lone.size() != 2 or String((lone[1] as Dictionary).get("label", "")) != "全国":
		failures.append("an uncovered cell still drew a district price")


func _check_price_axis(failures: PackedStringArray) -> void:
	var axis := OverviewScript.price_axis({
		"ok": true,
		"consumer_price_index_valid": true,
		"consumer_price_index_q16": 72090,
		"producer_price_index_valid": false,
		"producer_price_index_q16": 0,
	})
	var needles: Array = axis.get("rows", [])
	if needles.size() != 1 or String((needles[0] as Dictionary).get("label", "")) != "CPI":
		failures.append("invalid producer price was drawn")


func _check_economy_split(failures: PackedStringArray) -> void:
	var split := ListWing.split_category("economy", {
		"economy_segment": "market",
		"economy_segments": OverviewScript.economy_segments(),
		"metrics": [{"id": "cash", "title": "商家现金", "value": "1"}],
		"market_rows": [{"id": "market_salt", "name": "盐", "visible": true}],
		"list_header": {"lead": "商品 · 库存", "columns": []},
	})
	if not bool(split.get("has_left", false)):
		failures.append("economy segment did not open the list wing")
	var left: Dictionary = split.get("left", {})
	var right: Dictionary = split.get("right", {})
	if not left.has("market_rows") or not left.has("economy_segments"):
		failures.append("list wing lost the goods roster or the segment switch")
	if right.has("market_rows") or right.has("economy_segments"):
		failures.append("goods roster was also left in the right column")
	if not right.has("metrics"):
		failures.append("segment summary left the right column")


func _check_segment_memory_and_focus(failures: PackedStringArray) -> void:
	var root := Control.new()
	root.theme = load("res://assets/themes/player_ui_theme.tres") as Theme
	get_root().add_child(root)
	var panel := (load("res://scenes/ui/inspector_panel.tscn") as PackedScene) \
		.instantiate() as InspectorPanel
	root.add_child(panel)
	panel.show()
	var requests: Array = []
	panel.object_details_requested.connect(func(request: Dictionary) -> void:
		requests.append(request))
	panel.set_model_for_selection({"cell_index": 3, "tabs": [], "categories": {}})
	panel.set_model_for_selection(_model(3))
	await process_frame
	if panel.current_tab() != "overview":
		failures.append("settled cell did not open 总览")
	panel.select_economy_segment("buildings")
	await process_frame
	if not requests.is_empty():
		failures.append("switching the economy segment opened a row detail")
	var shown_tabs: Array = panel._model.get("tabs", [])
	if shown_tabs.is_empty() or String((shown_tabs[0] as Dictionary).get("id", "")) != "overview":
		failures.append("总览 is not the first tab")
	panel.set_model_for_selection(_model(9))
	await process_frame
	if panel.economy_segment() != "buildings":
		failures.append("economy segment was forgotten when the cell changed")
	if panel.current_tab() != "economy":
		failures.append("switching cells lost the selected economy tab")
	var limited := _model(10)
	limited.tabs.pop_back()
	panel.set_model_for_selection(limited)
	if panel.current_tab() != "overview":
		failures.append("a missing tab did not fall back to the settled cell overview")
	panel.set_model_for_selection(_model(9))
	var capital := OverviewScript.find_district_record([
		{"district_id": 3, "center_cell": 9, "is_capital": true, "name_override": "",
			"cells": PackedInt32Array()},
	], 9, 9)
	if int(capital.get("district_id", 0)) != 3:
		failures.append("the capital cell was not matched to the capital district")
	var member := OverviewScript.find_district_record([
		{"district_id": 3, "center_cell": 9, "is_capital": true,
			"cells": PackedInt32Array([9, 4])},
	], 4, 9)
	if int(member.get("district_id", 0)) != 3:
		failures.append("a listed district cell was not matched")
	var outside := OverviewScript.find_district_record([
		{"district_id": 3, "center_cell": 9, "is_capital": true,
			"cells": PackedInt32Array([9])},
	], 5, 9)
	if not outside.is_empty():
		failures.append("a cell outside the capital district was treated as a member")
	panel.focus_economy("market", "market_salt", "good")
	await process_frame
	if panel.current_tab() != "economy" or panel.economy_segment() != "market":
		failures.append("shortage link did not open the goods roster")
	if requests.is_empty() or String((requests[0] as Dictionary).get("row_id", "")) != "market_salt":
		failures.append("shortage link did not select the good")
	if OverviewScript.market_has_activity({}) or OverviewScript.buildings_present({}):
		failures.append("empty land was treated as an economy")
	if not OverviewScript.buildings_present({
		"ok": true, "group_type_ids": PackedInt32Array([2])}):
		failures.append("a built cell was treated as empty")
	panel.queue_free()
	root.queue_free()


func _model(cell_idx: int) -> Dictionary:
	return {
		"cell_index": cell_idx,
		"default_tab": "overview",
		"header": {"title": "测试城", "subtitle": "本国"},
		"kpis": [],
		"tabs": [
			{"id": "overview", "label": "总览", "icon": "summary.overview"},
			{"id": "geography", "label": "地理", "icon": "geo"},
			{"id": "economy", "label": "经济", "icon": "metric.goods"},
		],
		"categories": {
			"geography": {},
			"overview": {
				"id": "overview",
				"shortage_ranks": [{
					"id": "market:salt",
					"label": "盐",
					"value": 1.0,
					"text": "1",
					"segment": "market",
					"row_id": "market_salt",
					"kind": "good",
				}],
			},
			"economy": {
				"economy_segment": "market",
				"economy_segments": OverviewScript.economy_segments(),
				"market_rows": [{
					"id": "market_salt", "name": "盐", "visible": true,
					"shortage_float": 0.4,
				}],
				"list_header": {"lead": "商品 · 库存", "columns": []},
			},
		},
	}


func _check_market_scope(failures: PackedStringArray) -> void:
	var projection = preload("res://scripts/ui/cell_inspector/market_projection.gd")
	var facts = preload("res://scripts/ui/components/dossier_ledger_facts.gd")
	for scope in [0, 1]:
		var snap := {"market_scope": scope, "flow_days": 2, "local_output": PackedInt64Array([640000]),
			"local_consumption": PackedInt64Array([360000]), "local_net_supply": PackedInt64Array([280000])}
		var row := {"market_scope": scope, "stock_units_float": 126400.0, "stock_plain": "126400",
			"price": "1.24", "local_flow": projection.daily_local_flow(snap, 0)}
		var detail: Dictionary = CellInspectorViewModel.good_dossier_model(row)
		var ledger: Array = facts._good_ledger_facts(row)
		var inventory := "全国共享库存" if scope == 0 else "市场库存"
		var price := "全国价格" if scope == 0 else "市场价格"
		if detail.kpis[0].title != price or detail.kpis[2].title != inventory or ledger[0].label != inventory or ledger[1].label != price:
			failures.append("market price and stock must identify the inventory scope")
		if detail.kpis[2].value != 126400.0 or row.local_flow != [320.0, 180.0, 140.0] or not str(detail.insights).contains("140"):
			failures.append("local daily contribution must be independent of pooled stock")
		snap.flow_days = 0
		if not projection.daily_local_flow(snap, 0).is_empty() or not projection.daily_local_flow(snap, 1).is_empty():
			failures.append("unpublished local output must not be imputed")


func _check_good_total_demand_bar(failures: PackedStringArray) -> void:
	var row := {
		"household_demand_float": 600.0,
		"business_demand_float": 200.0,
		"supply_float": 400.0,
	}
	var detail: Dictionary = CellInspectorViewModel.good_dossier_model(row)
	var bars: Array = detail.get("demand_supply_bars", [])
	if bars.size() != 2:
		failures.append("demand_supply_bars should merge household and business demand into 2 rows, got %d" % bars.size())
		return
	var demand_row: Dictionary = bars[0]
	var supply_row: Dictionary = bars[1]
	if String(demand_row.get("id", "")) != "total_demand" or String(demand_row.get("label", "")) != "总需求":
		failures.append("first demand_supply bar must be total_demand/总需求")
	if String(supply_row.get("id", "")) != "local_supply":
		failures.append("second demand_supply bar must be local_supply")
	if absf(float(demand_row.get("value", 0.0)) - 1.0) > 1e-4 or absf(float(supply_row.get("value", 0.0)) - 0.5) > 1e-4:
		failures.append("total_demand and local_supply must share the same scale (expected 1.0 and 0.5)")
	var segs: Array = demand_row.get("segments", [])
	if segs.size() != 2:
		failures.append("total_demand bar must carry 2 color segments (household + business)")
		return
	var hh_seg: Dictionary = segs[0]
	var biz_seg: Dictionary = segs[1]
	if absf(float(hh_seg.get("value", 0.0)) - 600.0) > 1e-4 or absf(float(biz_seg.get("value", 0.0)) - 200.0) > 1e-4:
		failures.append("total_demand segment values must preserve household and business demand")
	if hh_seg.get("color") == biz_seg.get("color"):
		failures.append("household and business demand segments must use distinct colors")
	var chart := DossierBarList.new()
	chart.label_width = 96.0
	chart.value_width = 76.0
	chart.size = Vector2(400.0, 120.0)
	chart.set_rows(bars)
	if chart.custom_minimum_size.y <= chart.row_height * 2.0:
		failures.append("segmented bar list should reserve vertical space for its legend")
	if chart._row_at(Vector2(20.0, 10.0)) != 0:
		failures.append("point inside total_demand row should hit row 0")
	if chart._row_at(Vector2(20.0, chart.custom_minimum_size.y - 6.0)) != 1:
		failures.append("point inside local_supply row should hit row 1")
	chart.free()


func _check_good_procurement_demand(failures: PackedStringArray) -> void:
	var row := {
		"household_demand_float": 0.0,
		"business_demand_float": 0.0,
		"procurement_demand_float": 22.35,
		"supply_float": 22.35,
	}
	var detail: Dictionary = CellInspectorViewModel.good_dossier_model(row)
	var kpis: Array = detail.get("kpis", [])
	var balance_kpi: Dictionary = kpis[3] if kpis.size() > 3 else {}
	if String(balance_kpi.get("text", "")) != "供需平衡":
		failures.append("procurement-matched supply should report 供需平衡, got %s" % String(balance_kpi.get("text", "")))
	var bars: Array = detail.get("demand_supply_bars", [])
	var demand_row: Dictionary = bars[0] if not bars.is_empty() else {}
	if absf(float((detail.get("supply_demand_bar", {}) as Dictionary).get("left_value", 0.0)) - 22.35) > 1e-4:
		failures.append("supply_demand_bar must include government procurement demand")
	var segs: Array = demand_row.get("segments", [])
	if segs.size() != 3 or String((segs[2] as Dictionary).get("id", "")) != "procurement_demand":
		failures.append("total_demand bar must include procurement_demand as the 3rd segment when positive")
	if not String(demand_row.get("tooltip", "")).contains("国家采购"):
		failures.append("total_demand tooltip must describe government procurement demand")


func _check_trade_supply(failures: PackedStringArray) -> void:
	var row := {
		"household_demand_float": 500.0,
		"business_demand_float": 300.0,
		"supply_float": 100.0,
		"import_flow_float": 50.0,
		"inbound_float": 900.0,
	}
	var detail: Dictionary = CellInspectorViewModel.good_dossier_model(row)
	var bars: Array = detail.get("demand_supply_bars", [])
	var supply_row: Dictionary = bars[1] if bars.size() > 1 else {}
	var kpis: Array = detail.get("kpis", [])
	var balance_kpi: Dictionary = kpis[3] if kpis.size() > 3 else {}
	if absf(float(supply_row.get("value", 0.0)) - 0.1875) > 1e-4 \
			or String(supply_row.get("text", "")) != "150/日" \
			or absf(float((detail.get("supply_demand_bar", {}) as Dictionary).get("right_value", 0.0)) - 150.0) > 1e-4 \
			or not String(supply_row.get("tooltip", "")).contains("进口"):
		failures.append("market supply must include arrived imports without counting in-transit cargo")
	if String(balance_kpi.get("caption", "")) != "-650/日":
		failures.append("net supply caption must use market supply including arrived imports")
