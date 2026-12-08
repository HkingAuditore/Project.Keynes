extends "res://tests/economy/satisfaction_runtime_test.gd"

func _init() -> void:
	_run()
	print("=== cell_situation_snapshot: checks=%d failures=%d ===" % [_checks, _failures])
	quit(1 if _failures else 0)

func _run() -> void:
	var catalog := EconomyCatalogScript.compile_native_catalog()
	_expect("native catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)): return
	var ext := _configured_world(catalog, 9041, false, true)
	if ext == null: return
	for cycle in 3:
		var report := _run_cycle(ext, cycle)
		_expect("fixture commits an actual settlement", bool(report.get("done", false)))
	var hash_before: int = ext.get_economy_state_hash()
	var started := Time.get_ticks_usec()
	var packet: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([0]))
	print("[situation] native query_us=", Time.get_ticks_usec() - started)
	_expect("bounded query returns committed state", packet.get("ok", false)
		and packet.get("committed", false) and packet.get("severity_stride", 0) == 8)
	if not bool(packet.get("ok", false)): return
	var severity: PackedInt32Array = packet.severity_q16
	_expect("one eight-wide row, three shortage causes", severity.size() == 8
		and packet.cause_good_ids.size() == 3 and packet.state_days.size() == 1)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var summary: Dictionary = ext.get_population_cell_summary(0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var total := 0
	var unemployed := 0
	for row in pop.populations.size():
		total += int(pop.populations[row])
		unemployed += int(pop.unemployed_by_cohort[row])
	var expected := mini(65535, int(unemployed * 65536 / maxi(1, total)))
	_expect("unemployment matches authoritative population lanes", severity[6] == expected)
	var vacancy := mini(65535, int(int(summary.job_openings) * 65536 / maxi(1, int(summary.job_capacity))))
	_expect("vacancies match active planned jobs, including automatic investment", severity[7] == vacancy)
	var class_pop := {}
	var class_sat := {}
	var class_owners := {}
	var class_funds := {}
	var profession_ids: PackedInt32Array = pop.profession_ids
	var profession_classes: PackedStringArray = catalog.profession_class_ids
	var owner_employed: PackedInt64Array = pop.owner_employed_by_cohort
	var cohort_funds: PackedInt64Array = pop.funds_by_cohort
	for row in pop.populations.size():
		var cls := String(profession_classes[profession_ids[row]])
		class_pop[cls] = int(class_pop.get(cls, 0)) + int(pop.populations[row])
		class_sat[cls] = int(class_sat.get(cls, 0)) + int(pop.populations[row]) * int(pop.overall_satisfaction_by_cohort_q16[row])
		class_owners[cls] = int(class_owners.get(cls, 0)) + maxi(0, int(owner_employed[row]))
		class_funds[cls] = int(class_funds.get(cls, 0)) + int(cohort_funds[row])
	var class_influence := {}
	var total_influence := 0
	for cls in class_pop:
		var inf: int = maxi(0, int(class_pop[cls])) + maxi(0, int(class_owners[cls])) * 2 + maxi(0, int(class_funds[cls])) / 1000000
		class_influence[cls] = inf
		total_influence += inf
	var lowest := 65536
	var has_eligible := false
	for cls in class_pop:
		if total_influence <= 0 or int(class_influence[cls]) * 100 / total_influence < 15:
			continue
		has_eligible = true
		lowest = mini(lowest, int(int(class_sat[cls]) / maxi(1, int(class_pop[cls]))))
	var expected_severity := 65535 - lowest if has_eligible else 0
	_expect("discontent reflects the worst eligible class (>= 15% influence)", severity[3] == expected_severity)
	_expect("class explanation identifies the worst eligible political class", (packet.worst_class_ids[0] >= 0) == has_eligible)
	var discontent: Dictionary = pop.get("class_discontent", {})
	var list_only: Dictionary = ext.get_population_cell_snapshot(0, false)
	var expected_class_id := String(packet.class_ids[packet.worst_class_ids[0]]) if packet.worst_class_ids[0] >= 0 else ""
	_expect("population details and lightweight list carry the same map discontent",
		int(discontent.get("severity_q16", -1)) == severity[3]
		and bool(discontent.get("active", false)) == (int(packet.flags[0]) & (1 << 3) != 0)
		and String(discontent.get("class_id", "")) == expected_class_id
		and int(discontent.get("state_day", -1)) == packet.state_days[0]
		and int(discontent.get("economy_generation", -1)) == int(packet.economy_generation)
		and list_only.get("class_discontent", {}) == discontent)
	var shortage_expected := _substitute_aware_severity(catalog, market)
	_expect("living and consumer warnings ignore needs with a buyable variant",
		severity[0] == int(shortage_expected.essentials) and severity[2] == int(shortage_expected.consumer))
	_expect("industrial gaps ignore reserved goods that have a buyable substitute",
		severity[1] == int(shortage_expected.industrial))
	_expect("living-supply warning follows the substitute-aware gap",
		(int(packet.flags[0]) & 1 != 0) == (int(shortage_expected.essentials) >= 65536 / 4))
	_expect("weather slots stay with published climate authority", severity[4] == 0 and severity[5] == 0)
	_expect("bounded scan visits only requested local cohorts", int(packet.scanned_cohorts) == pop.cohort_count)
	_expect("read has no simulation/hash side effects", ext.get_economy_state_hash() == hash_before)
	var invalid: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array([-1]))
	_expect("invalid cell rejected", not invalid.get("ok", false))
	var too_many := PackedInt32Array()
	too_many.resize(129)
	too_many.fill(0)
	var oversized: Dictionary = ext.get_cell_situation_snapshot(too_many)
	_expect("oversize rejected before subscription", oversized.get("reason", "") == "situation_cell_limit_exceeded")
	var empty: Dictionary = ext.get_cell_situation_snapshot(PackedInt32Array())
	_expect("empty batch stays empty", empty.get("ok", false) and empty.flags.is_empty())
	print("[situation] flags=", packet.flags, " severity=", severity,
		" scanned cohorts=", packet.scanned_cohorts, " goods=", packet.scanned_goods)


func _substitute_aware_severity(catalog: Dictionary, market: Dictionary) -> Dictionary:
	var stock: PackedInt64Array = market.stock
	var shortage: PackedInt32Array = market.shortage_q16
	var modes: PackedInt32Array = catalog.get("good_storage_modes", PackedInt32Array())
	var purchasable := func(good: int) -> bool:
		if good >= 0 and good < modes.size() and int(modes[good]) == 1:
			return true
		return good >= 0 and good < stock.size() and int(stock[good]) > 0
	var tiers: PackedInt32Array = catalog.need_satisfaction_tiers
	var variant_offsets: PackedInt32Array = catalog.need_variant_offsets
	var component_offsets: PackedInt32Array = catalog.variant_component_offsets
	var component_goods: PackedInt32Array = catalog.component_good_ids
	var essentials := 0
	var consumer := 0
	for need in tiers.size():
		var covered := false
		var pressured := false
		var worst := 0
		for variant in range(int(variant_offsets[need]), int(variant_offsets[need + 1])):
			var begin := int(component_offsets[variant])
			var ending := int(component_offsets[variant + 1])
			if ending <= begin:
				continue
			var variant_buyable := true
			for component in range(begin, ending):
				var good := int(component_goods[component])
				var gap := int(shortage[good]) if good >= 0 and good < shortage.size() else 0
				if gap > 0:
					pressured = true
				if not purchasable.call(good):
					variant_buyable = false
				worst = maxi(worst, gap)
			if variant_buyable:
				covered = true
		if covered or not pressured:
			continue
		if int(tiers[need]) <= 1:
			essentials = maxi(essentials, worst)
		else:
			consumer = maxi(consumer, worst)
	var groups: Array = []
	_append_or_groups(groups, catalog.get("building_input_candidate_offsets", PackedInt32Array()),
		catalog.get("building_input_candidate_good_ids", PackedInt32Array()))
	_append_or_groups(groups, catalog.get("building_construction_candidate_offsets", PackedInt32Array()),
		catalog.get("building_construction_candidate_good_ids", PackedInt32Array()))
	var input_reserve: PackedInt64Array = market.production_input_reserve
	var construction_reserve: PackedInt64Array = market.construction_material_reserve
	var industrial := 0
	for good in shortage.size():
		var required := maxi(
			int(input_reserve[good]) if good < input_reserve.size() else 0,
			int(construction_reserve[good]) if good < construction_reserve.size() else 0)
		if required <= 0 or _group_has_other_stock(good, stock, groups):
			continue
		var on_hand := int(stock[good]) if good < stock.size() else 0
		industrial = maxi(industrial, mini(65535,
			int(maxi(0, required - on_hand) * 65536 / required)))
	return {"essentials": essentials, "consumer": consumer, "industrial": industrial}


func _append_or_groups(groups: Array, offsets: PackedInt32Array, good_ids: PackedInt32Array) -> void:
	if offsets.size() < 2:
		return
	for slot in range(offsets.size() - 1):
		var members: Array[int] = []
		for cursor in range(int(offsets[slot]), int(offsets[slot + 1])):
			if cursor < 0 or cursor >= good_ids.size():
				continue
			var good := int(good_ids[cursor])
			if good >= 0 and not members.has(good):
				members.append(good)
		if members.size() > 1:
			groups.append(members)


func _group_has_other_stock(good: int, stock: PackedInt64Array, groups: Array) -> bool:
	for raw in groups:
		var members: Array = raw
		if not members.has(good):
			continue
		for other in members:
			var alt := int(other)
			if alt != good and alt >= 0 and alt < stock.size() and int(stock[alt]) > 0:
				return true
	return false
