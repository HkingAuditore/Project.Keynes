extends SceneTree


class CardProbe extends CellInspectorViewModel:
	var money_calls := 0

	func _money_text(subunits: int) -> String:
		money_calls += 1
		return super._money_text(subunits)


func _initialize() -> void:
	var view_model := CellInspectorViewModel.new()
	var snapshot := _suspended_silver_mine_snapshot()
	var facade := EconomyFacade.new()
	facade._catalog = snapshot.duplicate()
	var published := {"building_type_ids": snapshot.building_type_ids}
	preload("res://scripts/economy/economy_facade_display.gd").attach_building_display_metadata(facade, published)
	for key in ["building_construction_offsets", "building_construction_good_ids", "building_construction_quantities"]:
		if published.get(key) != snapshot[key]:
			_fail("building display metadata omitted %s" % key)
			return
	var category: Dictionary = view_model._building_category(snapshot)
	var rows: Array = category.get("building_rows", [])
	if rows.size() != 1:
		_fail("loss-suspended building disappeared from the dossier")
		return
	var row: Dictionary = rows[0]
	var state: Dictionary = row.get("state_summary", {})
	var owner_job := _find_by_id(row.get("job_rows", []), "owner_job")
	var miner_job := _find_by_id(row.get("job_rows", []), "job_0")
	var finance: Dictionary = row.get("finance", {})
	if String(row.get("status", "")) != "亏损停产" \
			or String(row.get("profit_label", "")) != "状态" \
			or String(row.get("profit", "")) != "停产":
		_fail("header did not distinguish suspension from zero profit")
	elif String(owner_job.get("value", "")) != "0 / 0（物理容量 1247）":
		_fail("owner period demand did not retain physical-capacity context")
	elif not String(miner_job.get("value", "")).contains("岗位已释放"):
		_fail("employee period demand did not explain released jobs")
	elif not String(state.get("detail", "")).contains("连续亏损停产") \
			or not String(state.get("meta", "")).contains("上一经营期利润率 -50.0%") \
			or not String(state.get("meta", "")).contains("连续亏损 3 期"):
		_fail("expanded state summary omitted the cause or prior result")
	elif String(state.get("icon", "")) != "warning":
		_fail("collapsed row is missing its abnormal-state icon")
	elif not String(finance.get("warning", "")).contains("停产中"):
		_fail("zero cashflow still lacks suspension context")
	else:
		var materials: Array = row.get("construction_requirements", [])
		if materials.size() != 1 or materials[0].text != "2.5 单位" \
				or materials[0].icon != &"good.logs":
			_fail("building dossier omitted the catalog material and its per-building amount")
			return
		_test_loss_breakdown_model()
		_test_subsidy_profit_accounting(view_model)
		if not _test_absolute_vs_withheld_business_tax_accounting(view_model):
			return
		if not _test_utilization_factor_chart(view_model):
			return
		if not _test_detail_quotes():
			return
		if not _test_per_building_daily_average(view_model):
			return
		print("[building-inspector-state] PASS")
		quit(0)


class ConstructionFixture extends RefCounted:
	var summary := {"owned": true, "country_handle": 1, "can_treasury_construction": true}
	var snapshot := {
		"ok": true, "building_type_ids": PackedStringArray(["farm", "mine"]),
		"building_technology_available": PackedByteArray([1, 1]),
		"building_kinds": PackedInt32Array([0, 0]),
	}
	var quoted := PackedInt32Array()

	func get_country_facade(): return self
	func get_economy_facade(): return self
	func cell_summary(_cell): return summary
	func building_cell_snapshot(_cell): return snapshot
	func construction_sector_ids(): return PackedStringArray(["agriculture", "extractive"])
	func construction_type_columns(): return {"building_economic_sectors": PackedInt32Array([0, 1])}
	func construction_candidates(_search, available, sector):
		var out := PackedInt32Array()
		for id in ([0, 1] if sector < 0 else [sector]):
			if available.size() == 2 and int(available[id]) == 0:
				continue
			out.append(id)
		return out
	func construction_quotes(_country, _cell, ids):
		quoted = ids
		var items := []
		for id in ids:
			items.append({"building_id": snapshot.building_type_ids[id], "eligible": id == 1, "materials": []})
		return {"ok": true, "items": items}


func _test_detail_quotes() -> bool:
	var vm := CellInspectorViewModel.new()
	var fixture := ConstructionFixture.new()
	vm._map = MapData.new(1, 1)
	vm._generator = fixture
	vm._player_country_resolved = true
	vm._player_country_handle_cache = 1
	var quote: Callable = vm._Construction_delegate.build_construction_model.bind(vm, 0, "", "", "recommended", 0, "mine")
	for gate in ["country_handle", "can_treasury_construction", "building_technology_available", "building_kinds"]:
		var source := fixture.summary if fixture.summary.has(gate) else fixture.snapshot
		var original = source[gate]
		match gate:
			"country_handle": source[gate] = 2
			"can_treasury_construction": source[gate] = false
			"building_technology_available": source[gate] = PackedByteArray([1, 0])
			"building_kinds": source[gate] = PackedInt32Array([0, 3])
		var blocked: Dictionary = quote.call()
		source[gate] = original
		if not blocked.items.is_empty() or not fixture.quoted.is_empty():
			_fail("dossier requested a quote through a closed gate: %s" % gate)
			return false
	var model: Dictionary = quote.call()
	if fixture.quoted != PackedInt32Array([1]) or model.items.size() != 1 or not model.items[0].eligible:
		_fail("dossier did not quote the exact building in its own sector")
		return false
	fixture.snapshot["building_counts_by_type"] = PackedInt64Array([2, 0])
	fixture.snapshot["construction_type_ids"] = PackedInt32Array([1])
	fixture.snapshot["construction_counts"] = PackedInt64Array([1])
	vm._building_snapshot_memo.clear()
	var overview: Dictionary = vm.build_construction_model(0)
	if not overview.get("overview", false) or overview.items.size() != 2 \
			or overview.items[0].sector != "agriculture" or overview.items[1].sector != "extractive":
		_fail("default overview did not group both civil sectors in catalog order")
		return false
	for scope in ["owned", "pending", "buildable"]:
		var filtered: Dictionary = vm.build_construction_model(0, scope)
		if filtered.items.size() != 1 or filtered.items[0].building_id != ("farm" if scope == "owned" else "mine"):
			_fail("incorrect construction filter: " + scope)
			return false
	fixture.snapshot["building_local_resources_present"] = PackedByteArray([1, 0])
	vm._building_snapshot_memo.clear()
	var resource_filtered: Dictionary = vm.build_construction_model(0)
	var exact_missing: Dictionary = quote.call()
	fixture.snapshot.erase("building_local_resources_present")
	vm._building_snapshot_memo.clear()
	if resource_filtered.items.size() != 1 or resource_filtered.items[0].building_id != "farm" \
			or not exact_missing.items.is_empty():
		_fail("construction window displayed a building whose local resource is absent")
		return false
	var mine := _suspended_silver_mine_snapshot()
	mine["building_kinds"] = PackedInt32Array([0])
	mine.last_output = PackedInt64Array([15000])
	var metrics: Dictionary = vm._Construction_delegate._card_metrics(vm, mine)
	var card: Dictionary = metrics.placer_gold_working
	if card.demolition_owner != 0 or card.alert != "亏损停产" or float(card.daily_output) != 3.0:
		_fail("card lost owner, status or period-scaled output")
		return false
	mine.group_type_ids = PackedInt32Array([0, 0])
	mine.group_counts = PackedInt64Array([1247, 2])
	mine.owner_signature_ids = PackedInt32Array([0, 1])
	mine.last_output = PackedInt64Array([15000, 5000])
	metrics = vm._Construction_delegate._card_metrics(vm, mine)
	if metrics.placer_gold_working.demolition_owner != -1 or float(metrics.placer_gold_working.daily_output) != 4.0:
		_fail("multiple owner groups must aggregate without selecting a demolition target")
		return false
	# 24 个经营组共享一个建筑类型，卡片只格式化汇总后的利润。
	var probe := CardProbe.new()
	mine.group_type_ids.resize(24)
	mine.group_type_ids.fill(0)
	mine.group_counts.resize(24)
	mine.group_counts.fill(1)
	mine.employee_fill_offsets.resize(25)
	mine.employee_fill_offsets.fill(1)
	mine.employee_fill_offsets[0] = 0
	mine.employee_required = PackedInt64Array([5])
	mine.employee_filled = PackedInt64Array([3])
	mine.last_revenue = PackedInt64Array([700, 500])
	mine.last_operating_cost = PackedInt64Array([200, 100])
	mine.owner_required = PackedInt64Array([4, 2])
	mine.filled_owner = PackedInt64Array([3, 1])
	var start := Time.get_ticks_usec()
	for iteration in 100:
		metrics = probe._Construction_delegate._card_metrics(probe, mine)
	print("24 groups, 100 card refreshes: %d us, money calls: %d" % [Time.get_ticks_usec() - start, probe.money_calls])
	card = metrics.placer_gold_working
	if probe.money_calls != 100 or card.profit != 900 or card.filled != 7 or card.required != 33:
		_fail("card refresh must aggregate staffing and profit without formatting group dossiers")
		return false
	return true


func _test_loss_breakdown_model() -> void:
	var dossier := CellInspectorViewModel.building_dossier_model({
		"status": "正常经营", "profit": "-1.00", "profit_float": -1.0,
		"finance": {
			"revenue": "8.00", "revenue_float": 8.0,
			"cash_revenue_float": 8.0, "cash_revenue_text": "8.00",
			"input_cost_float": 4.0, "input_cost_text": "4.00",
			"wages_cost_float": 3.0, "wages_cost_text": "3.00",
			"maintenance_float": 2.0, "maintenance_text": "2.00",
			"business_tax_float": 1.0, "business_tax_text": "1.00",
			"cost_float": 9.0, "cost": "9.00", "profit_positive": false,
		},
	})
	if not bool(dossier.get("loss_visible", false)):
		_fail("loss dossier did not expose the first-screen breakdown")
		return
	var bar: Dictionary = dossier.get("loss_diverging_bar", {})
	if absf(float(bar.get("left_value", 0.0)) - 10.0) > 0.001 \
			or absf(float(bar.get("right_value", 0.0)) - 9.0) > 0.001:
		_fail("loss comparison did not reconcile tax into gross income and total expense")
		return
	var labels := PackedStringArray()
	var segments: Array = dossier.get("loss_cost_segments", [])
	var segment_total := 0.0
	for raw_segment in segments:
		var segment: Dictionary = raw_segment
		labels.append(String(segment.get("label", "")))
		segment_total += float(segment.get("value", 0.0))
	if not labels.has("原材料成本") or not labels.has("工资成本") \
			or not labels.has("维护支出") or not labels.has("营业税费") \
			or absf(segment_total - 10.0) > 0.001:
		_fail("loss breakdown omitted a cost category or its total did not reconcile")


func _test_subsidy_profit_accounting(view_model: CellInspectorViewModel) -> void:
	var snapshot := _suspended_silver_mine_snapshot()
	snapshot["operating_state"] = PackedByteArray([0])
	snapshot["severe_loss_cycles"] = PackedInt32Array([0])
	snapshot["group_counts"] = PackedInt64Array([9])
	snapshot["owner_capacity"] = PackedInt64Array([9])
	snapshot["owner_required"] = PackedInt64Array([9])
	snapshot["filled_owner"] = PackedInt64Array([1])
	snapshot["capacity_q16"] = PackedInt64Array([7282])
	snapshot["last_revenue"] = PackedInt64Array([0])
	snapshot["last_in_kind_livelihood_value"] = PackedInt64Array([34400])
	snapshot["last_input_cost"] = PackedInt64Array([500])
	snapshot["last_maintenance_cost"] = PackedInt64Array([3400])
	snapshot["last_operating_cost"] = PackedInt64Array([3900])
	snapshot["last_business_subsidy_received"] = PackedInt64Array([1002600])
	var category: Dictionary = view_model._building_category(snapshot)
	var rows: Array = category.get("building_rows", [])
	if rows.size() != 1:
		_fail("subsidized building row missing")
		return
	var row: Dictionary = rows[0]
	var finance: Dictionary = row.get("finance", {})
	if absf(float(row.get("profit_float", 0.0)) - 103.31) > 0.001:
		_fail("building profit did not include business_subsidy")
		return
	if absf(float(finance.get("gross_revenue_float", 0.0)) - 103.70) > 0.001:
		_fail("building gross revenue did not include business_subsidy")
		return
	var dossier := CellInspectorViewModel.building_dossier_model(row)
	if bool(dossier.get("loss_visible", true)):
		_fail("heavily subsidized building was still marked as loss-making")
		return
	# Subsidy-only revenue (zero cash sales and zero in-kind) must not fabricate a cash segment.
	snapshot["last_in_kind_livelihood_value"] = PackedInt64Array([0])
	var subsidy_only_rows: Array = view_model._building_category(snapshot).get("building_rows", [])
	var subsidy_only_dossier := CellInspectorViewModel.building_dossier_model(subsidy_only_rows[0])
	var rev_segments: Array = subsidy_only_dossier.get("revenue_segments", [])
	if rev_segments.size() != 1 or String(rev_segments[0].get("label", "")) != "经营补贴":
		_fail("subsidy-only building fabricated non-subsidy revenue segments")


func _test_absolute_vs_withheld_business_tax_accounting(view_model: CellInspectorViewModel) -> bool:
	# 1. Zero-revenue service building (e.g. early_merchant_post) charged an
	# absolute daily business tax: tax is debited from owner funds rather than
	# withheld from last_revenue, so profit must be -0.13 and gross revenue 0.
	var post_snapshot := _suspended_silver_mine_snapshot()
	post_snapshot["operating_state"] = PackedByteArray([0])
	post_snapshot["severe_loss_cycles"] = PackedInt32Array([0])
	post_snapshot["group_counts"] = PackedInt64Array([40])
	post_snapshot["owner_capacity"] = PackedInt64Array([40])
	post_snapshot["owner_required"] = PackedInt64Array([40])
	post_snapshot["filled_owner"] = PackedInt64Array([40])
	post_snapshot["capacity_q16"] = PackedInt64Array([65536])
	post_snapshot["last_revenue"] = PackedInt64Array([0])
	post_snapshot["last_market_receipt"] = PackedInt64Array([0])
	post_snapshot["last_producer_support_receipt"] = PackedInt64Array([0])
	post_snapshot["last_operating_cost"] = PackedInt64Array([0])
	post_snapshot["last_business_tax_paid"] = PackedInt64Array([1300])
	var post_rows: Array = view_model._building_category(post_snapshot).get("building_rows", [])
	if post_rows.size() != 1:
		_fail("absolute-taxed merchant post row missing")
		return false
	var post_row: Dictionary = post_rows[0]
	var post_finance: Dictionary = post_row.get("finance", {})
	if absf(float(post_row.get("profit_float", 0.0)) + 0.13) > 0.0001:
		_fail("absolute business tax on zero-revenue building did not show a loss")
		return false
	if bool(post_finance.get("profit_positive", true)):
		_fail("absolute-taxed zero-revenue building was marked profit_positive")
		return false
	if absf(float(post_finance.get("gross_revenue_float", -1.0))) > 0.0001 \
			or absf(float(post_finance.get("total_cost_with_tax_float", 0.0)) - 0.13) > 0.0001:
		_fail("absolute business tax fabricated gross revenue instead of showing expense only")
		return false
	var post_dossier := CellInspectorViewModel.building_dossier_model(post_row)
	if not bool(post_dossier.get("loss_visible", false)):
		_fail("absolute-taxed zero-revenue building did not show loss dossier")
		return false
	var post_bar: Dictionary = post_dossier.get("finance_diverging_bar", {})
	var expected_avg_tax := 0.13 / (40.0 * 5.0)
	if absf(float(post_bar.get("left_value", 0.0)) - expected_avg_tax) > 0.00001 \
			or absf(float(post_bar.get("right_value", -1.0))) > 0.0001:
		_fail("absolute-taxed zero-revenue diverging bar did not match per-building daily average")
		return false
	if not (post_dossier.get("revenue_segments", []) as Array).is_empty():
		_fail("absolute-taxed zero-revenue building fabricated revenue segments")
		return false
	var post_kpi := _find_by_id(post_dossier.get("kpis", []), "building_profit")
	if String(post_kpi.get("title", "")) != "单栋日均净额" \
			or not String(post_kpi.get("caption", "")).contains("支 %.4f" % expected_avg_tax):
		_fail("building profit KPI caption did not display per-building daily average tax expense")
		return false

	# 2. Producing building with absolute business tax (unwithheld):
	# market receipt 10.00, last_revenue 10.00, operating cost 5.00, tax 1.00 -> profit 4.00.
	var abs_prod := post_snapshot.duplicate(true)
	abs_prod["last_market_receipt"] = PackedInt64Array([100000])
	abs_prod["last_revenue"] = PackedInt64Array([100000])
	abs_prod["last_operating_cost"] = PackedInt64Array([50000])
	abs_prod["last_business_tax_paid"] = PackedInt64Array([10000])
	var abs_prod_row: Dictionary = view_model._building_category(abs_prod).get("building_rows", [])[0]
	var abs_prod_fin: Dictionary = abs_prod_row.get("finance", {})
	if absf(float(abs_prod_row.get("profit_float", 0.0)) - 4.0) > 0.0001 \
			or absf(float(abs_prod_fin.get("gross_revenue_float", 0.0)) - 10.0) > 0.0001 \
			or absf(float(abs_prod_fin.get("total_cost_with_tax_float", 0.0)) - 6.0) > 0.0001:
		_fail("producing building with absolute business tax did not reconcile")
		return false

	# 3. Producing building with percentage (withheld) business tax:
	# market receipt 10.00, last_revenue 9.00, operating cost 5.00, tax 1.00 -> profit 4.00.
	var pct_prod := post_snapshot.duplicate(true)
	pct_prod["last_market_receipt"] = PackedInt64Array([100000])
	pct_prod["last_revenue"] = PackedInt64Array([90000])
	pct_prod["last_operating_cost"] = PackedInt64Array([50000])
	pct_prod["last_business_tax_paid"] = PackedInt64Array([10000])
	var pct_prod_row: Dictionary = view_model._building_category(pct_prod).get("building_rows", [])[0]
	var pct_prod_fin: Dictionary = pct_prod_row.get("finance", {})
	if absf(float(pct_prod_row.get("profit_float", 0.0)) - 4.0) > 0.0001 \
			or absf(float(pct_prod_fin.get("gross_revenue_float", 0.0)) - 10.0) > 0.0001 \
			or absf(float(pct_prod_fin.get("total_cost_with_tax_float", 0.0)) - 6.0) > 0.0001:
		_fail("producing building with percentage business tax double-counted tax")
		return false
	return true


func _test_utilization_factor_chart(view_model: CellInspectorViewModel) -> bool:
	var snap := _suspended_silver_mine_snapshot()
	snap["operating_state"] = PackedByteArray([0])
	snap["severe_loss_cycles"] = PackedInt32Array([0])
	snap["group_counts"] = PackedInt64Array([10])
	snap["owner_capacity"] = PackedInt64Array([10])
	snap["owner_required"] = PackedInt64Array([8])
	snap["filled_owner"] = PackedInt64Array([8])
	snap["planned_utilization_q16"] = PackedInt32Array([52429]) # ~80%
	# Actual utilization 28.8% = 40% supply cap * 72% climate (80% temp, 90% water)
	snap["capacity_q16"] = PackedInt64Array([18874])
	snap["building_input_offsets"] = PackedInt32Array([0, 1])
	snap["building_input_good_ids"] = PackedInt32Array([1])
	snap["building_input_quantities"] = PackedInt64Array([1000])
	snap["building_input_required_q16"] = PackedInt32Array([65536])
	snap["building_production_climate_profile_indices"] = PackedInt32Array([0])
	snap["last_climate_capacity_q16"] = PackedInt64Array([47186]) # ~72%
	snap["last_temperature_fit_q16"] = PackedInt64Array([52429]) # ~80%
	snap["last_water_fit_q16"] = PackedInt64Array([58982]) # ~90%
	var rows: Array = view_model._building_category(snap).get("building_rows", [])
	if rows.size() != 1:
		_fail("utilization factor test row missing")
		return false
	var dossier := CellInspectorViewModel.building_dossier_model(rows[0])
	var util_kpi := _find_by_id(dossier.get("kpis", []), "building_utilization")
	if String(util_kpi.get("delta_kind", "")) != "percent" \
			or float(util_kpi.get("spark_min", -1.0)) != 0.0 \
			or float(util_kpi.get("spark_max", -1.0)) != 1.0:
		_fail("utilization KPI did not fix percent delta_kind and [0,1] spark range")
		return false
	var chart: Dictionary = dossier.get("utilization_chart", {})
	var chart_rows: Array = chart.get("rows", [])
	var cap_owner := _find_by_id(chart_rows, "cap_owner")
	var cap_plan := _find_by_id(chart_rows, "cap_plan")
	var cap_supply := _find_by_id(chart_rows, "cap_supply")
	var mul_climate := _find_by_id(chart_rows, "mul_climate")
	var mul_temp := _find_by_id(chart_rows, "mul_temp")
	var mul_water := _find_by_id(chart_rows, "mul_water")
	if cap_owner.is_empty() or cap_plan.is_empty() or cap_supply.is_empty() \
			or mul_climate.is_empty() or mul_temp.is_empty() or mul_water.is_empty():
		_fail("utilization chart omitted expected factor rows")
		return false
	if absf(float(cap_supply.get("value", 0.0)) - 0.40) > 0.02:
		_fail("supply cap did not invert actual / env_factor accurately")
		return false
	if not String(mul_climate.get("text", "")).begins_with("×"):
		_fail("climate multiplier row did not use × prefix")
		return false
	if int(mul_temp.get("indent", 0)) != 1 or int(mul_water.get("indent", 0)) != 1:
		_fail("temperature/water rows were not indented under climate")
		return false
	var owner_job_bar := _find_by_id(dossier.get("job_bars", []), "owner_job")
	if absf(float(owner_job_bar.get("marker", -1.0)) - 0.8) > 0.01 \
			or String(owner_job_bar.get("text", "")) != "8 / 10 人":
		_fail("owner job bar did not align to full capacity with planned marker")
		return false
	return true


func _suspended_silver_mine_snapshot() -> Dictionary:
	return {
		"ok": true, "period_days": 5,
		"building_type_ids": PackedStringArray(["placer_gold_working"]),
		"building_type_display_names": PackedStringArray(["露天银矿"]),
		"building_technology_available": PackedByteArray([1]),
		"group_type_ids": PackedInt32Array([0]),
		"owner_signature_ids": PackedInt32Array([0]),
		"group_counts": PackedInt64Array([1247]),
		"owner_capacity": PackedInt64Array([1247]),
		"owner_required": PackedInt64Array([0]),
		"filled_owner": PackedInt64Array([0]),
		"owner_openings": PackedInt64Array([0]),
		"employee_fill_offsets": PackedInt32Array([0, 1]),
		"employee_profession_ids": PackedInt32Array([1]),
		"employee_required": PackedInt64Array([0]),
		"employee_filled": PackedInt64Array([0]),
		"operating_state": PackedByteArray([1]),
		"pending_operating_state": PackedByteArray([255]),
		"severe_loss_cycles": PackedInt32Array([3]),
		"recovery_cycles": PackedInt32Array([0]),
		"realized_profit_margin_q16": PackedInt32Array([-32768]),
		"planned_utilization_q16": PackedInt32Array([0]),
		"capacity_q16": PackedInt64Array([0]),
		"last_input": PackedInt64Array([0]),
		"last_output": PackedInt64Array([0]),
		"last_resource": PackedInt64Array([0]),
		"last_resource_generated": PackedInt64Array([0]),
		"last_revenue": PackedInt64Array([0]),
		"last_input_cost": PackedInt64Array([0]),
		"last_wages_paid": PackedInt64Array([0]),
		"last_wages_due": PackedInt64Array([0]),
		"last_operating_cost": PackedInt64Array([0]),
		"wage_suspended": PackedByteArray([0]),
		"building_counts_by_type": PackedInt64Array([1247]),
		"building_owner_slots": PackedInt64Array([1]),
		"signature_profession_ids": PackedInt32Array([0]),
		"profession_stable_ids": PackedStringArray(["merchant", "miner"]),
		"profession_display_names": PackedStringArray(["商人", "矿工"]),
		"building_input_offsets": PackedInt32Array([0, 0]),
		"building_input_good_ids": PackedInt32Array(),
		"building_input_quantities": PackedInt64Array(),
		"building_output_offsets": PackedInt32Array([0, 1]),
		"building_output_good_ids": PackedInt32Array([0]),
		"building_output_quantities": PackedInt64Array([2000]),
		"building_construction_offsets": PackedInt32Array([0, 1]),
		"building_construction_good_ids": PackedInt32Array([1]),
		"building_construction_quantities": PackedInt64Array([2500]),
		"building_resource_offsets": PackedInt32Array([0, 0]),
		"building_production_resource_ids": PackedInt32Array(),
		"building_production_resource_quantities": PackedInt64Array(),
		"building_resource_ids": PackedStringArray(),
		"good_ids": PackedStringArray(["gold", "logs"]),
	}


func _test_per_building_daily_average(view_model: CellInspectorViewModel) -> bool:
	var snap := _suspended_silver_mine_snapshot()
	snap["operating_state"] = PackedByteArray([0])
	snap["severe_loss_cycles"] = PackedInt32Array([0])
	snap["period_days"] = 7
	snap["group_counts"] = PackedInt64Array([10])
	snap["owner_capacity"] = PackedInt64Array([10])
	snap["owner_required"] = PackedInt64Array([10])
	snap["filled_owner"] = PackedInt64Array([10])
	snap["capacity_q16"] = PackedInt64Array([65536])
	# Total revenue 140.00, total cost 70.00 (input 42.00 + maintenance 28.00), profit 70.00
	# Per building per day (10 * 7 = 70): rev 2.00, cost 1.00, profit +1.00
	snap["last_revenue"] = PackedInt64Array([1400000])
	snap["last_input_cost"] = PackedInt64Array([420000])
	snap["last_maintenance_cost"] = PackedInt64Array([280000])
	snap["last_operating_cost"] = PackedInt64Array([700000])
	var rows: Array = view_model._building_category(snap).get("building_rows", [])
	if rows.size() != 1:
		_fail("per-building daily average test row missing")
		return false
	var row: Dictionary = rows[0]
	if int(row.get("period_days", 0)) != 7:
		_fail("building row omitted period_days")
		return false
	row["profit_spark"] = PackedFloat32Array([70.0, 140.0])
	row["profit_delta"] = 70.0
	var dossier := CellInspectorViewModel.building_dossier_model(row)
	var kpi := _find_by_id(dossier.get("kpis", []), "building_profit")
	if String(kpi.get("title", "")) != "单栋日均净额" \
			or absf(float(kpi.get("value", 0.0)) - 1.0) > 0.0001 \
			or String(kpi.get("text", "")) != "+1" \
			or String(kpi.get("caption", "")) != "收 2 · 支 1":
		_fail("building profit KPI did not average by count * period_days: %s" % str(kpi))
		return false
	var spark: PackedFloat32Array = kpi.get("spark", PackedFloat32Array())
	if spark.size() != 2 or absf(spark[0] - 1.0) > 0.0001 or absf(spark[1] - 2.0) > 0.0001 \
			or absf(float(kpi.get("delta", 0.0)) - 1.0) > 0.0001:
		_fail("building profit spark/delta did not average by count * period_days")
		return false
	var bar: Dictionary = dossier.get("finance_diverging_bar", {})
	if absf(float(bar.get("right_value", 0.0)) - 2.0) > 0.0001 \
			or absf(float(bar.get("left_value", 0.0)) - 1.0) > 0.0001:
		_fail("finance diverging bar did not average by count * period_days")
		return false
	var note := String(dossier.get("finance_note", ""))
	if not note.contains("单栋日均") or not note.contains("10 栋") or not note.contains("7 日周期"):
		_fail("finance_note did not state averaging basis: %s" % note)
		return false
	return true


func _find_by_id(rows: Array, target_id: String) -> Dictionary:
	for raw in rows:
		var row: Dictionary = raw
		if String(row.get("id", "")) == target_id:
			return row
	return {}


func _fail(message: String) -> void:
	push_error("[building-inspector-state] FAIL: %s" % message)
	quit(1)
