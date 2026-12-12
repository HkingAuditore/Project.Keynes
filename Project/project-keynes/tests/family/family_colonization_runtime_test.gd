extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")
const EffectCatalogScript = preload("res://scripts/effect/effect_catalog.gd")

var _failures := 0


func _init() -> void:
	if OS.get_cmdline_user_args().has("--population-shrink-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			compiled.erase("ok")
			_run_preparing_population_shrink(compiled)
		print("=== family colonization population shrink: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--caravan-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			compiled.erase("ok")
			_run_caravan_colonists(compiled)
		print("=== family colonization caravan colonists: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--transit-person-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			var catalog := compiled.duplicate(true)
			catalog.erase("ok")
			_run_transit_notable_person_roundtrip(catalog)
		print("=== family colonization transit person: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--person-claim-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			var catalog := compiled.duplicate(true)
			catalog.erase("ok")
			_run_person_claim_roundtrip(catalog)
		print("=== family colonization person claim: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--soft-tools-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			compiled.erase("ok")
			_run_optional_tool_bridge(compiled)
			_run_stocked_tool_substitute(compiled)
		print("=== family colonization soft tools: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--worker-procurement-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			var catalog := compiled.duplicate(true)
			catalog.erase("ok")
			_run_worker_local_market_procurement(catalog)
		print("=== family colonization worker procurement: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	if OS.get_cmdline_user_args().has("--interior-only"):
		var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
		_expect("economy catalog compiles", bool(compiled.get("ok", false)))
		if bool(compiled.get("ok", false)):
			var catalog := compiled.duplicate(true)
			catalog.erase("ok")
			_run_interior_kit_settle_during_frozen_cycle(catalog)
		print("=== family colonization interior probe: %d failures ===" % _failures)
		quit(0 if _failures == 0 else 1)
		return
	_run()
	print("=== family colonization runtime: %d failures ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _cell_has_living_merchant(ext: Object, cell: int) -> bool:
	var snap: Dictionary = ext.get_population_cell_snapshot(cell)
	var flags: PackedByteArray = snap.get("merchant_flags", PackedByteArray())
	var pops: PackedInt64Array = snap.get("populations", PackedInt64Array())
	for index in range(flags.size()):
		if int(flags[index]) == 0:
			continue
		if index >= pops.size() or int(pops[index]) > 0:
			return true
	return false


func _employment_shape_valid(ext: Object, cell: int) -> bool:
	var snap: Dictionary = ext.get_population_cell_snapshot(cell)
	var populations: PackedInt64Array = snap.get("populations", PackedInt64Array())
	var owners: PackedInt64Array = snap.get("owner_employed_by_cohort", PackedInt64Array())
	var employees: PackedInt64Array = snap.get("employee_employed_by_cohort", PackedInt64Array())
	if populations.size() != owners.size() or populations.size() != employees.size():
		return false
	for index in range(populations.size()):
		if int(owners[index]) < 0 or int(employees[index]) < 0:
			return false
		if int(owners[index]) + int(employees[index]) > int(populations[index]):
			return false
	return true


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	for id in ["prepared_staples", "grain", "cloth", "fur", "clothing", "fine_clothing"]:
		_expect("bridge fixture requires " + id, catalog.good_ids.has(id))
	var materials := _building_construction_candidate_ids(catalog, "gathering_ground")
	for id in ["logs", "raw_stone", "clay"]:
		_expect("construction fixture requires " + id, materials.has(id))
	_run_transit_notable_person_roundtrip(catalog.duplicate(true))
	_run_person_claim_roundtrip(catalog.duplicate(true))
	_run_worker_local_market_procurement(catalog.duplicate(true))
	_run_employed_expedition_departure(catalog.duplicate(true))
	var fixture := _make_fixture(catalog, 260810)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	_expect("founder family is available as a source branch",
		bool(families.get("ok", false)) and int(families.get("total", 0)) == 1)
	if int(families.get("total", 0)) != 1:
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var source_before := int(ext.get_population_cell_snapshot(0).population)
	var family_before: Dictionary = ext.get_family_snapshot(family_handle)
	# 路线仍要求中间格已探索，但不再要求它此刻处于视野内。
	fixture.map.explored_arr[1] = 0
	fixture.map.vision_revision += 1
	var hidden_route: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	_expect("a route with an unexplored intermediate cell produces no quote",
		bool(hidden_route.get("ok", false)) and int(hidden_route.get("total", -1)) == 0)
	fixture.map.explored_arr[1] = 1
	fixture.map.vision_revision += 1

	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	_expect("one reverse Dijkstra returns the owned family branch",
		bool(quotes.get("ok", false)) and int(quotes.get("total", 0)) == 1
		and String(quotes.get("kind", "")) == "colonize"
		and int((quotes.route_costs as PackedInt32Array)[0]) == 4
		and int(quotes.get("expansions", 9000)) <= 8192
		and quotes.has("busy") and not bool(quotes.get("busy", true)))
	if int(quotes.get("total", 0)) != 1:
		print("quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var detail: Dictionary = ext.get_family_colonization_quote_detail(token)
	_expect("quote detail freezes route and cumulative enter costs",
		(detail.route_cells as PackedInt32Array) == PackedInt32Array([0, 1, 2])
		and (detail.cumulative_costs as PackedInt32Array) == PackedInt32Array([0, 2, 4]))

	# A revision-only vision change is accepted when the deterministic route hash
	# remains unchanged. The command extracts real population immediately.
	fixture.map.vision_revision += 1
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 1, token, 0, 1)
	_expect("revision-only requote validation accepts an unchanged route",
		bool(started.get("ok", false)) and int(started.get("arrival_day", -1)) == 4)
	if not bool(started.get("ok", false)):
		print("start=", started)
		return
	var expedition_handle := int(started.expedition_handle)
	var in_transit: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, expedition_handle)
	_expect("departure moves population into sparse transit custody",
		int(ext.get_population_cell_snapshot(0).population) == source_before - 1
		and int(in_transit.population) == 1
		and int(ext.get_family_snapshot(family_handle).population) ==
			int(family_before.population))
	_expect("idle departure keeps a living merchant on the remaining source",
		_cell_has_living_merchant(ext, 0)
		and not bool(ext.get_economy_report().get("fatal", false)))
	_expect("idle expedition start does not pause the money ledger",
		not bool(ext.get_economy_report().get("fatal", false))
		and int(ext.get_economy_report().get("money_error", -1)) == 0)
	var saved := _save_economy(ext)
	var restored_fixture := _make_fixture(catalog.duplicate(true), 260810)
	var restored: Object = restored_fixture.ext
	var restored_result := _restore_economy(restored, saved.get("chunks", []))
	var restored_page: Dictionary = restored.get_family_expeditions(
		int(restored_fixture.country_handle), 0, 64)
	if not bool(restored_result.get("ok", false)) or int(
			restored_page.get("total", 0)) != 1:
		print("restore=", restored_result, " page=", restored_page,
			" saved_schema=", saved.get("schema", 0))
	_expect("PKEC restores in-flight route, payload, cargo and due heap exactly",
		int(saved.get("schema", 0)) > 0
		and bool(restored_result.get("ok", false))
		and int(restored_page.get("total", 0)) == 1
		and int(restored.get_economy_state_hash()) == int(ext.get_economy_state_hash()))
	var duplicate: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 1, token, 0, 2)
	_expect("country and target active index rejects duplicates in O(1)",
		String(duplicate.get("code", "")) == "colonization_duplicate_target")

	var cancelled: Dictionary = ext.cancel_family_colonization(
		country_handle, expedition_handle, 1, 3)
	var returning: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, expedition_handle)
	_expect("cancellation derives return duration from progressed route cost",
		bool(cancelled.get("ok", false)) and int(returning.state) == 3
		and int(returning.due_day) == 2)
	_run_day(ext, 2)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 1)
	_expect("return restores the original source even without ownership checks",
		int(ext.get_family_expeditions(country_handle, 0, 64).total) == 0
		and int(ext.get_population_cell_snapshot(0).population) == source_before)
	_expect("return epoch keeps money conservation at zero",
		not bool(ext.get_economy_report().get("fatal", false))
		and int(ext.get_economy_report().get("money_error", -1)) == 0)
	var receipts: Dictionary = ext.get_family_colonization_receipts(
		country_handle, 0, 64)
	var codes := PackedStringArray()
	for receipt in receipts.get("receipts", []):
		codes.append(String(receipt.get("code", "")))
	_expect("event receipts publish start, cancellation and return",
		codes.has("STARTED") and codes.has("CANCELLED_RETURNING")
		and codes.has("RETURNED"))
	var report: Dictionary = ext.get_economy_report()
	_expect("diagnostics expose sparse-heap and stage timing counters",
		report.has("family_expedition_active_count")
		and report.has("colonization_route_query_ms")
		and int(report.family_expedition_active_count) == 0)

	var second_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	_expect("returned source can be quoted again after the transit release",
		bool(second_quotes.get("ok", false)) and
		int(second_quotes.get("total", 0)) == 1)
	if int(second_quotes.get("total", 0)) != 1:
		return
	var second_token := int((second_quotes.quote_tokens as PackedInt64Array)[0])
	var second_start: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 1, second_token, 2, 4)
	_expect("second expedition starts for the cross-domain arrival path",
		bool(second_start.get("ok", false)))
	# One cooperative slice enqueues SETTLING and typically leaves the frozen
	# cycle open. SETTLE must then queue into pending and survive EPOCH_BEGIN
	# preflight instead of being dropped as a fake cohort handle.
	var arrival_slice: Dictionary = ext.run_economy_slice({
		"day_index": 6,
		"tick_index": 6001,
		"slice_budget_ms": 0.1,
	})
	var live_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 0, family_handle, 0, 0, 64)
	_expect("quotes stay readable while a frozen cycle may be open",
		bool(live_quotes.get("ok", false)) and live_quotes.has("busy")
		and int(live_quotes.get("total", -1)) == 0)
	if bool(arrival_slice.get("epoch_active", false)):
		_expect("an open epoch marks colonization quotes as nonbinding",
			bool(live_quotes.get("busy", false))
			and bool(live_quotes.get("nonbinding", false)))
		var busy_invalid: Dictionary = ext.start_family_colonization(
			country_handle, family_handle, 0, 2, 1, 1, 6, 99)
		_expect("invalid tokens are rejected even while an epoch is open",
			not bool(busy_invalid.get("ok", true))
			and String(busy_invalid.get("code", "")) != "economy_busy_retry")
		var side_quotes: Dictionary = ext.get_family_colonization_quotes(
			country_handle, 1, family_handle, 0, 0, 64)
		if bool(side_quotes.get("ok", false)) and int(side_quotes.get("total", 0)) > 0:
			var side_token := int((side_quotes.quote_tokens as PackedInt64Array)[0])
			var source_during_busy := int(ext.get_population_cell_snapshot(0).population)
			var queued: Dictionary = ext.start_family_colonization(
				country_handle, family_handle, 0, 1, 1, side_token, 6, 100)
			_expect("start queues during a frozen cycle instead of blocking the button",
				bool(queued.get("ok", false))
				and String(queued.get("code", "")) == "colonization_queued"
				and int(ext.get_population_cell_snapshot(0).population) ==
					source_during_busy)
			var duplicate_queue: Dictionary = ext.start_family_colonization(
				country_handle, family_handle, 0, 1, 1, side_token, 6, 101)
			_expect("queued starts still occupy the target in O(1)",
				String(duplicate_queue.get("code", "")) ==
					"colonization_duplicate_target")
	var second_handle := int(second_start.expedition_handle)
	var settling: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, second_handle)
	_expect("arrival enqueue moves the expedition into SETTLING",
		int(settling.get("state", -1)) == 2)
	var adapter_report: Dictionary = ext.get_effect_native_adapter_report()
	_expect("undispatched colonization transaction wakes the Effect adapter",
		not bool(adapter_report.get("idle", true))
		and bool(adapter_report.get("colonization_pending", false)))
	var premature_economy_dispatch: Dictionary = ext.dispatch_effect_native_economy()
	var country_dispatch: Dictionary = ext.dispatch_effect_native_country()
	var country_commit: Dictionary = ext.run_country_slice({"day_index": 6})
	var country_ack: Dictionary = ext.ack_effect_native_country()
	var economy_dispatch: Dictionary = ext.dispatch_effect_native_economy()
	var queued_during_epoch := bool(arrival_slice.get("epoch_active", false)) \
		and _has_expedition(ext, country_handle, second_handle)
	if queued_during_epoch:
		_expect("an open epoch queues SETTLE instead of applying it immediately",
			int(economy_dispatch.get("submitted_transactions", 0)) == 1)
	var landed := false
	var economy_ack: Dictionary = {}
	for day in range(6, 20):
		_run_day(ext, day)
		economy_ack = ext.ack_effect_native_economy()
		if not _has_expedition(ext, country_handle, second_handle):
			landed = true
			break
	_expect("arrival claims neutral territory and settles custody through two ACKs",
		int(premature_economy_dispatch.get("submitted_transactions", -1)) == 0
		and int(country_dispatch.get("submitted_transactions", 0)) == 1
		and bool(country_commit.get("ok", false))
		and int(country_ack.get("acknowledged", 0)) == 1
		and int(economy_dispatch.get("submitted_transactions", 0)) == 1
		and landed
		and int(economy_ack.get("acknowledged", 0)) >= 0
		and int(ext.get_country_cell_summary(2).country_handle) == country_handle
		and not _has_expedition(ext, country_handle, second_handle)
		and int(ext.get_population_cell_snapshot(2).population) == 1)
	_run_owned_cell_relocation(ext, country_handle, family_handle)
	_run_foreign_target_rejection(catalog.duplicate(true))
	_run_colonization_kit_cases(catalog.duplicate(true))
	_run_colonization_population_reward(catalog.duplicate(true))
	_run_merchant_clip_population_conservation(catalog.duplicate(true))


func _run_colonization_kit_cases(catalog: Dictionary) -> void:
	_run_greenfield_kit_and_return(catalog.duplicate(true))
	_run_greenfield_kit_settle(catalog.duplicate(true))
	_run_interior_kit_settle_during_frozen_cycle(catalog.duplicate(true))
	_run_mixed_substitute_kit(catalog.duplicate(true))
	_run_aggregate_food_bridge(catalog.duplicate(true))
	_run_optional_tool_bridge(catalog.duplicate(true))
	_run_stocked_tool_substitute(catalog.duplicate(true))
	_run_zero_stock_partial_kit(catalog.duplicate(true))
	_run_preparing_stock_accumulation(catalog.duplicate(true))
	_run_preparing_population_shrink(catalog.duplicate(true))
	_run_material_topup_departs(catalog.duplicate(true))
	_run_construction_category_substitute(catalog.duplicate(true))
	_run_unreachable_material_aborts(catalog.duplicate(true))


func _run_worker_local_market_procurement(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260844, 1000000, {},
		PackedStringArray(), 10, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("worker procurement fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("worker procurement quote exists", false)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var start_day := _economy_command_day(ext)
	var country_catalog: Dictionary = ext.capture_country_pod_catalog()
	var country_snapshot: Dictionary = ext.capture_country_runtime_snapshot()
	_expect("Country POD inputs are ready for worker procurement",
		bool(country_catalog.get("ok", false))
		and bool(country_snapshot.get("ok", false)))
	if not bool(country_catalog.get("ok", false)) or \
			not bool(country_snapshot.get("ok", false)):
		return
	var runtime_inputs: Dictionary = ext.capture_runtime_inputs({
		"generation": 1,
		"day": start_day,
		# The fixture's passability table marks terrain id 2 as land. Keep the
		# worker input consistent with the quoted route; terrain id 1 would make
		# the source cell fail route revalidation after worker startup.
		"terrain": PackedByteArray([2, 2, 2]),
		"neighbor_offsets": PackedInt32Array([0, 0, 0, 0]),
		"neighbor_indices": PackedInt32Array(),
		"cell_temp": PackedFloat32Array([15.0, 15.0, 15.0]),
		"cell_moisture": PackedFloat32Array([0.5, 0.5, 0.5]),
		"cell_plant_available_water": PackedFloat32Array([0.5, 0.5, 0.5]),
	})
	_expect("worker fixture runtime inputs publish",
		bool(runtime_inputs.get("ok", false)))
	if not bool(runtime_inputs.get("ok", false)):
		return
	ext.configure_runtime_graph({"enabled": true, "day": start_day})
	var worker: Dictionary = ext.start_runtime_worker({
		"simulation_thread_mode": "ACTIVE",
		"graph_coverage_complete": true,
		# Country (bit 3) and Economy (bit 9), plus the implicit COMMIT bit.
		"authoritative_domain_mask": 0x208,
		"economy_production_writer": "compact_slice",
		"day": start_day,
		"speed_days_per_second": 1000.0,
		"paused": false,
	})
	_expect("Country and Economy ACTIVE worker starts",
		bool(worker.get("ok", false)))
	if not bool(worker.get("ok", false)):
		return
	var worker_authority_ready := false
	for _attempt in range(100):
		ext.capture_economy_day_inputs(-1)
		if (int(ext.get_runtime_thread_report().get(
				"authoritative_domain_mask", 0)) & 0x208) == 0x208:
			worker_authority_ready = true
			break
		OS.delay_msec(2)
	_expect("Country and Economy worker authority is active",
		worker_authority_ready)
	if not worker_authority_ready:
		ext.request_runtime_stop()
		return
	var stock_before := _market_stock_total(ext, 0)
	var treasury_before: Dictionary = ext.get_country_treasury_snapshot(country_handle)
	var cash_before := int(treasury_before.get("cash", -1))
	var requested_population := maxi(1,
		int(ext.get_family_snapshot(family_handle).population) - 1)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, requested_population, token, start_day, 8441)
	_expect("worker-backed greenfield dispatch is accepted",
		bool(started.get("ok", false)) and started.has("expedition_handle"))
	if not bool(started.get("ok", false)) or \
			not started.has("expedition_handle"):
		var runtime: Dictionary = ext.get_runtime_thread_report()
		print("  worker dispatch diagnostic=", {
			"start": started,
			"day": start_day,
			"requested_mask": runtime.get("requested_authority_mask", 0),
			"authoritative_mask": runtime.get("authoritative_domain_mask", 0),
			"committed_day": runtime.get("simulation_committed_day", -1),
			"economy_input_requested_day": runtime.get(
				"economy_input_requested_day", -1),
			"blocker": runtime.get("simulation_worker_blocker", ""),
		})
		ext.request_runtime_stop()
		return
	var expedition_handle := int(started.get("expedition_handle", 0))
	var reached_outbound := false
	var committed_after_departure := false
	var no_fatal := true
	for _step in range(128):
		ext.capture_economy_day_inputs(-1)
		ext.advance_runtime_pulse(0, 0.0, 1.0, 4000)
		var report: Dictionary = ext.get_economy_report()
		no_fatal = no_fatal and not bool(report.get("fatal", false))
		if not no_fatal:
			break
		var snapshot: Dictionary = ext.get_family_expedition_snapshot(
			country_handle, expedition_handle)
		var quantities: PackedInt64Array = snapshot.get(
			"cargo_quantities", PackedInt64Array())
		var cargo_total := 0
		for quantity in quantities:
			cargo_total += int(quantity)
		if int(snapshot.get("state", -1)) == 1 and cargo_total > 0:
			reached_outbound = true
			var runtime_report: Dictionary = ext.get_runtime_thread_report()
			committed_after_departure = int(runtime_report.get(
				"simulation_committed_day", -1)) > start_day
			if committed_after_departure:
				break
		ext.set_runtime_clock(false, 1000.0)
		OS.delay_msec(3)
		ext.set_runtime_clock(true, 1000.0)
	var cash_after := -1
	for _snapshot_attempt in range(64):
		OS.delay_msec(2)
		ext.capture_country_runtime_snapshot()
		cash_after = int(ext.get_country_treasury_snapshot(
			country_handle).get("cash", -1))
		if cash_after >= 0 and cash_after < cash_before:
			break
	var final_report: Dictionary = ext.get_economy_report()
	_expect("Country worker purchase completes into expedition cargo",
		reached_outbound and _market_stock_total(ext, 0) < stock_before
		and cash_after >= 0 and cash_after < cash_before)
	# 开拓采购的国库现金必须进非税支出通道：否则国库现金在掉，「国库收支」里
	# 却查不到这笔钱是为商队货物付的。公布落在下一次 commit_fiscal（采购在空闲
	# 边界结算，见 tax-fiscal-runtime.md），所以要再推几拍等批次发布。
	var expedition_outflow := 0
	for _fiscal_attempt in range(96):
		var fiscal: Dictionary = ext.get_country_fiscal_snapshot(country_handle)
		var non_tax_kinds: PackedStringArray = fiscal.get(
			"non_tax_outflow_kinds", PackedStringArray())
		var non_tax_values: PackedInt64Array = fiscal.get(
			"non_tax_outflow", PackedInt64Array())
		var expedition_slot := non_tax_kinds.find("expedition_procurement")
		if expedition_slot >= 0 and expedition_slot < non_tax_values.size():
			expedition_outflow = int(non_tax_values[expedition_slot])
		if expedition_outflow > 0:
			break
		ext.capture_economy_day_inputs(-1)
		ext.advance_runtime_pulse(0, 0.0, 1.0, 4000)
		ext.set_runtime_clock(false, 1000.0)
		OS.delay_msec(3)
		ext.set_runtime_clock(true, 1000.0)
	_expect("expedition cargo purchase is booked as a non-tax treasury outflow",
		expedition_outflow > 0)
	_expect("employed expedition departure crosses a worker commit",
		committed_after_departure)
	_expect("Country worker local purchase conserves goods and money",
		no_fatal and not bool(final_report.get("fatal", false))
		and int(final_report.get("goods_error", -1)) == 0
		and int(final_report.get("money_error", -1)) == 0)
	if not reached_outbound or bool(final_report.get("fatal", false)):
		var runtime: Dictionary = ext.get_runtime_thread_report()
		var expedition: Dictionary = ext.get_family_expedition_snapshot(
			country_handle, expedition_handle)
		print("  worker procurement diagnostic=", {
			"start": started,
			"state": runtime.get("simulation_host_state", ""),
			"requested_mask": runtime.get("requested_authority_mask", 0),
			"authoritative_mask": runtime.get("authoritative_domain_mask", 0),
			"committed_day": runtime.get("simulation_committed_day", -1),
			"economy_input_requested_day": runtime.get(
				"economy_input_requested_day", -1),
			"blocker": runtime.get("simulation_worker_blocker", ""),
			"expedition_state": expedition.get("state", -1),
			"cargo_quantities": expedition.get(
				"cargo_quantities", PackedInt64Array()),
			"market_stock_before": stock_before,
			"market_stock_after": _market_stock_total(ext, 0),
			"cash_before": cash_before,
			"cash_after": cash_after,
			"fatal_reason": final_report.get("fatal_reason", ""),
			"goods_error": final_report.get("goods_error", -1),
			"money_error": final_report.get("money_error", -1),
		})
	ext.request_runtime_stop()


func _run_mixed_substitute_kit(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260832, 1000000000, {
		"prepared_staples": 1,
		"cloth": 1,
		"clothing": 0,
		"fine_clothing": 0,
		"logs": 1,
		"raw_stone": 0,
		"adobe_brick": 0,
	}, PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var good_ids: PackedStringArray = catalog.good_ids
	var cloth := good_ids.find("cloth")
	var fur := good_ids.find("fur")
	var clothing := good_ids.find("clothing")
	var fine_clothing := good_ids.find("fine_clothing")
	var prepared_staples := good_ids.find("prepared_staples")
	var grain := good_ids.find("grain")
	var logs := good_ids.find("logs")
	var raw_stone := good_ids.find("raw_stone")
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("mixed substitute fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("mixed substitute quote exists", false)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 1300)
	_expect("mixed substitute greenfield kit departs without preparing",
		bool(started.get("ok", false))
		and String(started.get("code", "")) != "colonization_preparing")
	if not bool(started.get("ok", false)):
		return
	var snap: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, int(started.get("expedition_handle", 0)))
	var cargo_goods: PackedInt32Array = snap.get(
		"cargo_good_ids", PackedInt32Array())
	var cargo_quantities: PackedInt64Array = snap.get(
		"cargo_quantities", PackedInt64Array())
	var cargo_flags: PackedInt32Array = snap.get(
		"cargo_flags", PackedInt32Array())
	var cloth_buffer := 0
	var fur_buffer := 0
	var staples_buffer := 0
	var grain_buffer := 0
	var logs_construction := 0
	var substitute_construction := 0
	for i in range(cargo_goods.size()):
		var quantity := int(cargo_quantities[i]) \
			if i < cargo_quantities.size() else 0
		var flag := int(cargo_flags[i]) if i < cargo_flags.size() else -1
		if flag == 1 and int(cargo_goods[i]) == cloth:
			cloth_buffer += quantity
		elif flag == 1 and int(cargo_goods[i]) == fur:
			fur_buffer += quantity
		elif flag == 1 and int(cargo_goods[i]) == prepared_staples:
			staples_buffer += quantity
		elif flag == 1 and int(cargo_goods[i]) == grain:
			grain_buffer += quantity
		elif flag == 0 and int(cargo_goods[i]) == logs:
			logs_construction += quantity
		elif flag == 0 and int(cargo_goods[i]) == raw_stone:
			pass
		elif flag == 0:
			substitute_construction += quantity
	_expect("staple-food need mixes preferred staples with grain",
		staples_buffer == 1 and grain_buffer > 0)
	_expect("clothing bridge mixes preferred cloth with fur",
		cloth_buffer == 1 and fur_buffer > 0)
	# Which substitute the planner reaches for depends on the authored pool, so
	# the contract is that the preferred stock is spent first and the remainder
	# comes from the same category rather than stalling the group.
	_expect("construction group spends preferred logs then mixes in a substitute",
		logs_construction == 1 and substitute_construction > 0)
	_expect("mixed substitute departure remains goods-conserved",
		int(ext.get_economy_report().get("goods_error", -1)) == 0)


func _run_aggregate_food_bridge(catalog: Dictionary) -> void:
	# Keep the stocked staple deliberately unproducible at the source.  A local
	# market shelf must still be a valid procurement source for the bridge.
	var stock_only_technology_ids := PackedStringArray()
	for technology_id in catalog.technology_ids as PackedStringArray:
		if String(technology_id) in ["tech.fire_control", "tech.mass_production",
				"tech.grain_threshing"]:
			continue
		stock_only_technology_ids.append(String(technology_id))
	# A single stocked food candidate must satisfy the expedition's aggregate
	# bridge even when every other staple/protein/produce candidate is absent.
	var fixture := _make_fixture(catalog, 260833, 1000000, {
		"prepared_staples": 1000000,
		"rice_grain": 0,
		"grain": 0,
		"gathered_plants": 0,
		"potatoes": 0,
		"meat": 0,
		"fish": 0,
		"livestock_products": 0,
		"vegetables": 0,
		"processed_food": 0,
	}, stock_only_technology_ids, 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("aggregate-food fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("aggregate-food quote exists", false)
		print("aggregate_food_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var detail: Dictionary = ext.get_family_colonization_quote_detail(token, 3)
	var missing: PackedInt32Array = detail.get(
		"kit_missing_goods", PackedInt32Array())
	_expect("one stocked food candidate fills the aggregate bridge",
		bool(detail.get("ok", false))
		and not bool(detail.get("kit_partial", true))
		and missing.is_empty())
	if not bool(detail.get("ok", false)):
		print("aggregate_food_detail=", detail)
		return
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 633)
	_expect("aggregate food bridge departs without preparing",
		bool(started.get("ok", false))
		and String(started.get("code", "")) != "colonization_preparing")
	if not bool(started.get("ok", false)):
		print("aggregate_food_start=", started)
		return
	var snapshot: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, int(started.get("expedition_handle", 0)))
	var good_ids: PackedStringArray = catalog.good_ids
	var prepared_staples := good_ids.find("prepared_staples")
	var staple_buffer := 0
	var cargo_goods: PackedInt32Array = snapshot.get(
		"cargo_good_ids", PackedInt32Array())
	var cargo_quantities: PackedInt64Array = snapshot.get(
		"cargo_quantities", PackedInt64Array())
	var cargo_flags: PackedInt32Array = snapshot.get(
		"cargo_flags", PackedInt32Array())
	for i in range(cargo_goods.size()):
		if i < cargo_flags.size() and int(cargo_flags[i]) == 1 \
				and int(cargo_goods[i]) == prepared_staples:
			staple_buffer += int(cargo_quantities[i]) \
				if i < cargo_quantities.size() else 0
	_expect("aggregate food bridge carries the stocked staple candidate",
		staple_buffer > 0)
	_expect("aggregate food bridge preserves economy ledgers",
		int(ext.get_economy_report().get("goods_error", -1)) == 0
		and int(ext.get_economy_report().get("population_error", -1)) == 0)


func _run_optional_tool_bridge(catalog: Dictionary) -> void:
	# Reproduce a fully stocked food/clothing/building kit with only a tiny
	# amount of stone tools. Soft production inputs must not pin it at 97%.
	var stock_overrides := {}
	var goods: PackedStringArray = catalog.good_ids
	for good in goods:
		if String(good).contains("tool"):
			stock_overrides[String(good)] = 0
	stock_overrides["chipped_stone_tools"] = 1
	for hard_input in [false, true]:
		var test_catalog := catalog.duplicate(true)
		if hard_input:
			var building := (test_catalog.building_type_ids as PackedStringArray).find("gathering_ground")
			var offsets: PackedInt32Array = test_catalog.building_input_offsets
			var required: PackedInt32Array = test_catalog.building_input_required_q16
			for input in range(offsets[building], offsets[building + 1]):
				required[input] = 65536
			test_catalog.building_input_required_q16 = required
		var fixture := _make_fixture(test_catalog, 261017, 1000000,
			stock_overrides, PackedStringArray(), 1, 1000000000000)
		var ext: Object = fixture.ext
		var country := int(fixture.country_handle)
		var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
		var family := int((families.family_handles as PackedInt64Array)[0])
		var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, family, 0, 0, 64)
		var token := int((quotes.quote_tokens as PackedInt64Array)[0])
		var detail: Dictionary = ext.get_family_colonization_quote_detail(token, 3)
		_expect("hard tools still block but soft tools do not block departure (%s)" % hard_input,
			bool(detail.get("kit_partial", true)) == hard_input)
		var started: Dictionary = ext.start_family_colonization(country, family,
			0, 2, 3, token, _economy_command_day(ext), 261017)
		_expect("tool-short kit starts successfully", bool(started.get("ok", false)))
		var snap: Dictionary = ext.get_family_expedition_snapshot(country,
			int(started.get("expedition_handle", 0)))
		_expect("soft tool shortage departs; hard tool shortage prepares (%s)" % hard_input,
			int(snap.get("state", -1)) == (4 if hard_input else 1))
		if not hard_input:
			var ids: PackedInt32Array = snap.get("cargo_good_ids", PackedInt32Array())
			var qty: PackedInt64Array = snap.get("cargo_quantities", PackedInt64Array())
			var tool := ids.find(goods.find("chipped_stone_tools"))
			_expect("available optional tool stock is still bought and carried",
				tool >= 0 and qty[tool] == 1)
		var report: Dictionary = ext.get_economy_report()
		_expect("tool-short departure preserves all conservation ledgers",
			not bool(report.get("fatal", false)) and int(report.get("goods_error", -1)) == 0
			and int(report.get("money_error", -1)) == 0 and int(report.get("population_error", -1)) == 0)


func _run_stocked_tool_substitute(catalog: Dictionary) -> void:
	# Market stock of a later tool is a real substitute. The source does not
	# have to be able to produce it, and the kit must not fall back to
	# chipped stone tools while that stock can cover the camp.
	var stock_overrides := {}
	var goods: PackedStringArray = catalog.good_ids
	for good in goods:
		if String(good).contains("tool"):
			stock_overrides[String(good)] = 0
	stock_overrides["tools"] = 100000000
	# Withhold the tags that make 金属工具 producible. Shelf stock must still
	# count; otherwise the kit falls back to chipped stone tools.
	var withheld := {
		"tech.iron_smelting": true,
		"tech.machine_tools": true,
		"industry.tools": true,
	}
	var granted := PackedStringArray()
	for tech_id in catalog.technology_ids:
		if not withheld.has(String(tech_id)):
			granted.append(String(tech_id))
	var fixture := _make_fixture(catalog, 261019, 1000000,
		stock_overrides, granted, 1, 1000000000000)
	var ext: Object = fixture.ext
	var country := int(fixture.country_handle)
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) < 1:
		_run_day(ext, 0)
		ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
			fixture.passable, fixture.costs, 1)
		families = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) < 1:
		_expect("stocked tool fixture has a founder family", false)
		print("stocked_tool_families=", families)
		return
	var family := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, family, 0, 0, 64)
	if int(quotes.get("total", 0)) < 1:
		_expect("stocked tool fixture can quote an expedition", false)
		print("stocked_tool_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var started: Dictionary = ext.start_family_colonization(country, family,
		0, 2, 3, token, _economy_command_day(ext), 261019)
	_expect("stocked metal tools let the kit start", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		print("stocked_tool_start=", started)
		return
	var snap: Dictionary = ext.get_family_expedition_snapshot(country,
		int(started.get("expedition_handle", 0)))
	var ids: PackedInt32Array = snap.get("cargo_good_ids", PackedInt32Array())
	var qty: PackedInt64Array = snap.get("cargo_quantities", PackedInt64Array())
	var flags: PackedInt32Array = snap.get("cargo_flags", PackedInt32Array())
	var metal := goods.find("tools")
	var chipped := goods.find("chipped_stone_tools")
	var metal_qty := 0
	var chipped_qty := 0
	for i in range(ids.size()):
		if i < flags.size() and int(flags[i]) != 1:
			continue
		if int(ids[i]) == metal:
			metal_qty += int(qty[i]) if i < qty.size() else 0
		if int(ids[i]) == chipped:
			chipped_qty += int(qty[i]) if i < qty.size() else 0
	_expect("stocked metal tools are carried instead of chipped stone tools",
		metal_qty > 0 and chipped_qty == 0)
	var report: Dictionary = ext.get_economy_report()
	_expect("stocked tool substitute preserves conservation ledgers",
		not bool(report.get("fatal", false)) and int(report.get("goods_error", -1)) == 0
		and int(report.get("money_error", -1)) == 0 and int(report.get("population_error", -1)) == 0)


func _run_colonization_population_reward(catalog: Dictionary) -> void:
	var birth_rates: PackedInt64Array = catalog.signature_birth_rate_q32
	birth_rates.fill(0)
	catalog.signature_birth_rate_q32 = birth_rates
	# The kit purchase now settles through the Country treasury; fund the
	# fixture so this case reaches the settlement ACK and tests the reward.
	var fixture := _make_fixture(catalog, 260825, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("colonization reward fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var branches: Dictionary = ext.get_family_branches(family_handle, 0, 64)
	var branch_handles: PackedInt64Array = branches.get(
		"branch_handles", PackedInt64Array())
	_expect("colonization reward fixture has a source branch",
		not branch_handles.is_empty() and int(branch_handles[0]) != 0)
	if branch_handles.is_empty() or int(branch_handles[0]) == 0:
		print("reward_branches=", branches)
		return
	var extra_people := 4
	var family_before := int(ext.get_family_snapshot(family_handle).population)
	var cell_before := int(ext.get_population_cell_snapshot(0).population)
	var stash_day := _economy_command_day(ext)
	var stashed: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([15]),
		"effective_days": PackedInt64Array([stash_day]),
		"sequences": PackedInt64Array([801]),
		"target_handles": PackedInt64Array([int(branch_handles[0])]),
		"i32_0": PackedInt32Array([-1]),
		"i32_1": PackedInt32Array([-1]),
		"i64_0": PackedInt64Array([extra_people]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("colonization population reward can be frozen without minting",
		bool(stashed.get("ok", false)))
	if not bool(stashed.get("ok", false)):
		print("stash=", stashed)
		return
	_run_day(ext, stash_day)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 1)
	_expect("stashed colonization reward does not mint before settlement",
		int(ext.get_population_cell_snapshot(0).population) == cell_before
		and int(ext.get_economy_report().get("population_error", -1)) == 0)
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("colonization reward quote exists", false)
		print("reward_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 802)
	_expect("colonization reward expedition starts", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		print("reward_start=", started)
		return
	var arrival := int(started.get("arrival_day", start_day + 4))
	var landed := _settle_unowned_expedition(ext, country_handle,
		int(started.expedition_handle), arrival)
	var dest_pop := int(ext.get_population_cell_snapshot(2).population)
	var family_after := int(ext.get_family_snapshot(family_handle).population)
	var report: Dictionary = ext.get_economy_report()
	var minted := (landed and dest_pop == 7 and family_after >= family_before + 4
		and int(report.get("population_error", -1)) == 0
		and int(report.get("money_error", -1)) == 0
		and not bool(report.get("fatal", false)))
	_expect("settlement ACK mints the frozen colonization population reward", minted)
	if not minted:
		print("reward_settle dest_pop=", dest_pop, " family_before=", family_before,
			" family_after=", family_after, " arrival=", arrival, " landed=", landed,
			" report=", report)


func _run_merchant_clip_population_conservation(catalog: Dictionary) -> void:
	var birth_rates: PackedInt64Array = catalog.signature_birth_rate_q32
	birth_rates.fill(0)
	catalog.signature_birth_rate_q32 = birth_rates
	# Kit procurement now goes through the Country treasury. Keep the source
	# market stocked, but fund the fixture so this case reaches payload
	# extraction and tests the merchant-preservation rule itself.
	var fixture := _make_fixture(catalog, 260831, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("merchant-clip fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var branches: Dictionary = ext.get_family_branches(family_handle, 0, 64)
	var branch_handles: PackedInt64Array = branches.get(
		"branch_handles", PackedInt64Array())
	if branch_handles.is_empty() or int(branch_handles[0]) == 0:
		_expect("merchant-clip fixture has a source branch", false)
		print("clip_branches=", branches)
		return
	var absorb_day := _economy_command_day(ext)
	var absorbed: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([21]),
		"effective_days": PackedInt64Array([absorb_day]),
		"sequences": PackedInt64Array([900]),
		"target_handles": PackedInt64Array([int(branch_handles[0])]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([-1]),
		"i64_0": PackedInt64Array([100]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("founder can absorb anonymous merchants before a near-full dispatch",
		bool(absorbed.get("ok", false)))
	if not bool(absorbed.get("ok", false)):
		print("clip_absorb=", absorbed)
		return
	var absorb_report := _run_day(ext, absorb_day)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 1)
	_expect("absorbing mixed professions keeps the population ledger closed",
		bool(absorb_report.get("done", false))
		and not bool(absorb_report.get("fatal", false))
		and int(ext.get_economy_report().get("population_error", -1)) == 0)
	var family_pop := int(ext.get_family_snapshot(family_handle).population)
	var request := family_pop - 1
	if request < 1:
		_expect("absorbed founder family can dispatch more than one person", false)
		print("clip_family_pop=", family_pop)
		return
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("merchant-clip quote exists after absorb", false)
		print("clip_quotes=", quotes, " family_pop=", family_pop)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var source_before := int(ext.get_population_cell_snapshot(0).population)
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, request, token, start_day, 901)
	var source_after := int(ext.get_population_cell_snapshot(0).population)
	var in_transit: Dictionary = {}
	if bool(started.get("ok", false)) and started.has("expedition_handle"):
		in_transit = ext.get_family_expedition_snapshot(
			country_handle, int(started.expedition_handle))
	_expect("merchant-safe extract still sends the quoted headcount",
		bool(started.get("ok", false))
		and int(in_transit.get("population", -1)) == request
		and source_before - source_after == request)
	if not bool(started.get("ok", false)):
		print("clip_start=", started, " family_pop=", family_pop,
			" request=", request)
		return
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 1)
	var next_day := start_day + 1
	var settled := _run_day(ext, next_day)
	var report: Dictionary = ext.get_economy_report()
	_expect("in-transit merchant-clip expedition conserves population at publish",
		bool(settled.get("done", false))
		and not bool(settled.get("fatal", false))
		and int(report.get("population_error", -1)) == 0
		and int(report.get("money_error", -1)) == 0
		and int(report.get("goods_error", -1)) == 0)
	if bool(report.get("fatal", false)) or int(report.get("population_error", 0)) != 0:
		print("clip_publish=", report)


func _economy_command_day(ext: Object) -> int:
	return maxi(0, int(ext.get_economy_report().get("current_day", 0)))


func _run_greenfield_kit_and_return(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260820, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("kit return fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	_expect("greenfield kit quote is available from the founder household",
		bool(quotes.get("ok", false)) and int(quotes.get("total", 0)) == 1)
	if int(quotes.get("total", 0)) != 1:
		print("kit_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var detail: Dictionary = ext.get_family_colonization_quote_detail(token, 3)
	var gathering := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var merchant := (catalog.building_type_ids as PackedStringArray).find(
		"early_merchant_post")
	var kit_ids: PackedInt32Array = detail.get("kit_building_ids", PackedInt32Array())
	_expect("N=3 greenfield quote plans gathering plus a merchant post",
		bool(detail.get("ok", false)) and bool(detail.get("kit_place_buildings", false))
		and not bool(detail.get("kit_partial", true))
		and kit_ids.has(gathering) and kit_ids.has(merchant))
	var stock_before := _market_stock_total(ext, 0)
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 401)
	var stock_after_start := _market_stock_total(ext, 0)
	_expect("greenfield kit extracts conserved cargo from the source market",
		bool(started.get("ok", false))
		and stock_after_start < stock_before
		and int(ext.get_economy_report().get("goods_error", -1)) == 0
		and int(ext.get_economy_report().get("money_error", -1)) == 0
		and int(ext.get_economy_report().get("population_error", -1)) == 0)
	var kit_snap: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, int(started.get("expedition_handle", 0)))
	var cargo_qtys: PackedInt64Array = kit_snap.get(
		"cargo_quantities", PackedInt64Array())
	var cargo_goods: PackedInt32Array = kit_snap.get(
		"cargo_good_ids", PackedInt32Array())
	var cargo_flags: PackedInt32Array = kit_snap.get(
		"cargo_flags", PackedInt32Array())
	var travel_days := maxi(1, int(detail.get("travel_days", 1)))
	var good_ids: PackedStringArray = catalog.good_ids
	var clothing_candidates := PackedInt32Array([
		good_ids.find("cloth"), good_ids.find("fur"),
		good_ids.find("clothing"), good_ids.find("fine_clothing")])
	var clothing_quantity := 0
	for i in range(cargo_qtys.size()):
		var flag := int(cargo_flags[i]) if i < cargo_flags.size() else 0
		var good := int(cargo_goods[i]) if i < cargo_goods.size() else -1
		if flag == 1 and clothing_candidates.has(good):
			clothing_quantity += int(cargo_qtys[i])
	var plan: Resource = load("res://data/economy/consumption_plans/plan_unemployed.tres")
	var clothing_need_index: int = plan.need_ids.find(&"clothing")
	var clothing_per_person := int(plan.base_qty_per_person[clothing_need_index]) \
		if clothing_need_index >= 0 else 0
	var output_efficiency := int(load("res://data/economy/default_economy.tres").building_output_efficiency_q16)
	var per_day := float(3 * clothing_per_person * output_efficiency) / EconomyCatalogScript.Q16_ONE
	_expect("clothing bridge covers the quoted travel time and a profile-defined reserve",
		per_day > 0.0 and float(clothing_quantity) > float(travel_days) * per_day)
	if not bool(started.get("ok", false)):
		print("kit_start=", started, " detail=", detail)
		return
	var saved_country := _save_country(ext)
	var saved := _save_economy(ext)
	var restored_fixture := _make_fixture(catalog.duplicate(true), 260820,
		1000000, {}, PackedStringArray(), 1, 0, {}, false, 0, true)
	var restored: Object = restored_fixture.ext
	var restored_result := _restore_country(restored, saved_country.get("chunks", []))
	if bool(restored_result.get("ok", false)):
		restored_result = restored.configure_economy(catalog,
			restored_fixture.profile, 3, 260820)
	if bool(restored_result.get("ok", false)):
		restored_result = restored.capture_economy_trade_topology(
			fixture.neighbors, fixture.terrain, fixture.passable, fixture.costs, 1)
	if bool(restored_result.get("ok", false)):
		restored_result = _restore_economy(restored, saved.get("chunks", []))
	_expect("PKEC restores in-flight kit cargo and frozen buildings",
		int(saved.get("schema", 0)) > 0
		and bool(restored_result.get("ok", false))
		and int(restored.get_economy_state_hash()) == int(ext.get_economy_state_hash()))
	var cancelled: Dictionary = ext.cancel_family_colonization(
		country_handle, int(started.expedition_handle), start_day + 1, 402)
	var due := int(ext.get_family_expedition_snapshot(country_handle,
		int(started.expedition_handle)).get("due_day", start_day + 2))
	_run_day(ext, due)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 1)
	var returned_report: Dictionary = ext.get_economy_report()
	_expect("returned kit cargo is restored to the source market",
		bool(cancelled.get("ok", false))
		and int(ext.get_family_expeditions(country_handle, 0, 64).total) == 0
		and int(returned_report.get("goods_error", -1)) == 0
		and not bool(returned_report.get("fatal", false)))


func _run_greenfield_kit_settle(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260821, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("kit settle fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("kit settle quote exists", false)
		print("kit_settle_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var gathering := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var merchant := (catalog.building_type_ids as PackedStringArray).find(
		"early_merchant_post")
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 501)
	_expect("kit settle expedition starts with three people",
		bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		print("kit_settle_start=", started)
		return
	_expect("three-person kit departure still leaves a source merchant",
		_cell_has_living_merchant(ext, 0)
		and not bool(ext.get_economy_report().get("fatal", false)))
	var arrival := int(started.get("arrival_day", start_day + 4))
	var landed := _settle_unowned_expedition(ext, country_handle,
		int(started.expedition_handle), arrival)
	var buildings: Dictionary = ext.get_building_cell_snapshot(2)
	var type_ids: PackedInt32Array = buildings.get("group_type_ids", PackedInt32Array())
	var counts: PackedInt64Array = buildings.get("group_counts", PackedInt64Array())
	var filled: PackedInt64Array = buildings.get("filled_owner", PackedInt64Array())
	var gathering_count := 0
	var merchant_count := 0
	var gathering_filled := 0
	var merchant_filled := 0
	for index in range(type_ids.size()):
		if int(type_ids[index]) == gathering:
			gathering_count += int(counts[index]) if index < counts.size() else 0
			gathering_filled += int(filled[index]) if index < filled.size() else 0
		elif int(type_ids[index]) == merchant:
			merchant_count += int(counts[index]) if index < counts.size() else 0
			merchant_filled += int(filled[index]) if index < filled.size() else 0
	_expect("greenfield arrival consumes cargo and places family buildings",
		landed
		and gathering_count >= 1 and merchant_count >= 1
		and gathering_filled > 0 and merchant_filled > 0
		and int(ext.get_population_cell_snapshot(2).population) == 3
		and _cell_has_living_merchant(ext, 2)
		and not bool(ext.get_economy_report().get("fatal", false))
		and int(ext.get_economy_report().get("goods_error", -1)) == 0
		and int(ext.get_economy_report().get("population_error", -1)) == 0)
	_expect("greenfield arrival keeps destination employment within population",
		_employment_shape_valid(ext, 2))
	var dest_before := _building_group_total(ext, 2)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 2)
	var relocate_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(relocate_quotes.get("total", 0)) != 1:
		_expect("developed-cell relocate quote exists after kit landing", false)
		print("kit_relocate_quotes=", relocate_quotes)
		return
	var relocate_token := int((relocate_quotes.quote_tokens as PackedInt64Array)[0])
	var relocate_detail: Dictionary = ext.get_family_colonization_quote_detail(
		relocate_token, 3)
	_expect("developed cells only carry a survival bridge, not new buildings",
		bool(relocate_detail.get("ok", false))
		and not bool(relocate_detail.get("kit_place_buildings", true)))
	var relocate_day := _economy_command_day(ext)
	var relocated: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, relocate_token, relocate_day, 502)
	if not bool(relocated.get("ok", false)):
		_expect("developed-cell relocate starts", false)
		print("kit_relocate_start=", relocated)
		return
	var relocate_arrival := int(relocated.get("arrival_day", relocate_day + 4))
	var relocate_landed := _settle_owned_expedition(ext, country_handle,
		int(relocated.expedition_handle), relocate_arrival)
	_expect("relocation into a developed cell does not place another kit",
		relocate_landed and _building_group_total(ext, 2) == dest_before
		and int(ext.get_economy_report().get("goods_error", -1)) == 0)


func _run_interior_kit_settle_during_frozen_cycle(catalog: Dictionary) -> void:
	# Cell 2 keeps buildings while the second landing inserts cell 1, which
	# sorts into the middle of (cell, good) market signals. Mid-epoch topology
	# rebuild used to shift cell 2's reserves and fatal the live calendar.
	var fixture := _make_fixture(catalog, 260823, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("interior-kit fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var first_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(first_quotes.get("total", 0)) != 1:
		_expect("coastal kit quote exists before the interior landing", false)
		print("interior_first_quotes=", first_quotes)
		return
	var first_token := int((first_quotes.quote_tokens as PackedInt64Array)[0])
	var first_start_day := _economy_command_day(ext)
	var first_started: Dictionary = ext.start_family_colonization(
		country_handle, family_handle, 0, 2, 3, first_token, first_start_day,
		701)
	_expect("coastal kit expedition starts before the interior landing",
		bool(first_started.get("ok", false)))
	if not bool(first_started.get("ok", false)):
		print("interior_first_start=", first_started)
		return
	var first_handle := int(first_started.expedition_handle)
	var first_arrival := int(first_started.get("arrival_day", first_start_day + 4))
	var first_landed := _settle_unowned_expedition(ext, country_handle,
		first_handle, first_arrival)
	_expect("coastal cell keeps kit buildings as the higher-index producer",
		first_landed and _building_group_total(ext, 2) >= 1
		and not bool(ext.get_economy_report().get("fatal", false)))
	if bool(ext.get_economy_report().get("fatal", false)):
		print("interior_after_coastal=", ext.get_economy_report())
		return
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
		fixture.passable, fixture.costs, 2)
	var gathering := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var merchant := (catalog.building_type_ids as PackedStringArray).find(
		"early_merchant_post")
	var interior_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 1, family_handle, 0, 0, 64)
	if int(interior_quotes.get("total", 0)) != 1:
		_expect("interior greenfield quote exists after the coastal landing",
			false)
		print("interior_quotes=", interior_quotes)
		return
	var interior_token := int((interior_quotes.quote_tokens as PackedInt64Array)[0])
	var travel_days := int(ext.get_family_colonization_quote_detail(
		interior_token, 3).get("travel_days", 2))
	var start_day := _economy_command_day(ext)
	while (start_day + travel_days) % 5 != 2 and start_day < 64:
		start_day += 1
		var waited: Dictionary = _run_day(ext, start_day)
		if bool(waited.get("fatal", false)):
			_expect("waiting for cell-2 production phase stays conserved", false)
			print("interior_wait=", waited)
			return
		# Slice capture rebuilds topology from map slots. Restore the fixture
		# LUT so cell 1 stays a reachable greenfield target.
		ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain,
			fixture.passable, fixture.costs, 2)
		interior_quotes = ext.get_family_colonization_quotes(
			country_handle, 1, family_handle, 0, 0, 64)
		if int(interior_quotes.get("total", 0)) != 1:
			_expect("interior quote survives the phase wait", false)
			print("interior_wait_quotes=", interior_quotes, " day=", start_day)
			return
		interior_token = int((interior_quotes.quote_tokens as PackedInt64Array)[0])
	var interior_started: Dictionary = ext.start_family_colonization(
		country_handle, family_handle, 0, 1, 3, interior_token, start_day, 702)
	_expect("interior kit expedition starts toward the mid-index cell",
		bool(interior_started.get("ok", false)))
	if not bool(interior_started.get("ok", false)):
		print("interior_start=", interior_started, " day=", start_day)
		return
	var interior_arrival := int(interior_started.get("arrival_day",
		start_day + travel_days))
	var interior_landed := _settle_unowned_expedition(ext, country_handle,
		int(interior_started.expedition_handle), interior_arrival)
	var buildings: Dictionary = ext.get_building_cell_snapshot(1)
	var type_ids: PackedInt32Array = buildings.get("group_type_ids",
		PackedInt32Array())
	var report: Dictionary = ext.get_economy_report()
	var audit_day := int(report.get("current_day", interior_arrival))
	for _audit_attempt in range(12):
		if bool(report.get("fatal", false)):
			break
		if not bool(report.get("epoch_active", false)) and int(
				report.get("last_committed_day", -1)) >= int(
				report.get("current_day", audit_day)):
			break
		audit_day = maxi(audit_day, int(report.get("current_day", audit_day)))
		report = _run_day(ext, audit_day)
		ext.ack_effect_native_economy()
		audit_day += 1
	if bool(report.get("fatal", false)):
		print("interior_fatal=", report)
	_expect("mid-index kit landing during a frozen cycle stays conserved",
		interior_landed
		and type_ids.has(gathering) and type_ids.has(merchant)
		and int(ext.get_population_cell_snapshot(1).population) == 3
		and not bool(report.get("fatal", false))
		and not bool(report.get("epoch_active", false))
		and int(report.get("goods_error", -1)) == 0
		and int(report.get("population_error", -1)) == 0
		and int(report.get("money_error", -1)) == 0)


func _expedition_cargo_total(ext: Object, country_handle: int,
		expedition_handle: int) -> int:
	var snap: Dictionary = ext.get_family_expedition_snapshot(country_handle,
		expedition_handle)
	var quantities: PackedInt64Array = snap.get("cargo_quantities",
		PackedInt64Array())
	var total := 0
	for quantity in quantities:
		total += int(quantity)
	return total


func _add_market_stock(ext: Object, day: int, sequence: int, cell: int,
		goods: PackedInt32Array, quantity: int) -> bool:
	var opcodes := PackedInt32Array()
	var days := PackedInt64Array()
	var seqs := PackedInt64Array()
	var handles := PackedInt64Array()
	var cells := PackedInt32Array()
	var good_ids := PackedInt32Array()
	var qtys := PackedInt64Array()
	var zeros := PackedInt64Array()
	for index in range(goods.size()):
		opcodes.append(4)
		days.append(day)
		seqs.append(sequence + index)
		handles.append(0)
		cells.append(cell)
		good_ids.append(int(goods[index]))
		qtys.append(quantity)
		zeros.append(0)
	var result: Dictionary = ext.submit_economy_commands({
		"opcodes": opcodes,
		"effective_days": days,
		"sequences": seqs,
		"target_handles": handles,
		"i32_0": cells,
		"i32_1": good_ids,
		"i64_0": qtys,
		"i64_1": zeros,
	})
	return bool(result.get("ok", false))


func _run_preparing_population_shrink(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 261110, 0, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country := int(fixture.country_handle)
	if ext == null or country == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	var family := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, family, 0, 0, 64)
	var requested := int((quotes.maximum_populations as PackedInt64Array)[0])
	var day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country, family, 0, 2,
		requested, int((quotes.quote_tokens as PackedInt64Array)[0]), day, 26111001)
	_expect("population shrink fixture starts preparing the quoted branch", bool(started.get("ok", false))
		and String(started.get("code", "")) == "colonization_preparing" and requested > 4)
	if not bool(started.get("ok", false)):
		return
	var handle := int(started.get("expedition_handle", 0))
	var before: Dictionary = ext.get_family_expedition_snapshot(country, handle)
	# 另一支小队先出发，真实减少同一源地的族人，不直接改测试账本。
	quotes = ext.get_family_colonization_quotes(country, 1, family, 0, 0, 64)
	var other: Dictionary = ext.start_family_colonization(country, family, 0, 1,
		2, int((quotes.quote_tokens as PackedInt64Array)[0]), day, 26111002)
	_expect("another departure reduces the preparing family's source population",
		bool(other.get("ok", false)) and String(other.get("code", "")) != "colonization_preparing")
	var source_before := int(ext.get_population_cell_snapshot(0).population)
	var snap: Dictionary
	for step in range(1, 5):
		_run_day(ext, day + step)
		snap = ext.get_family_expedition_snapshot(country, handle)
		if int(snap.get("population", requested)) < requested:
			break
	_expect("preparation shrinks to the remaining local dispatch capacity instead of aborting",
		bool(snap.get("ok", false)) and int(snap.get("state", 0)) == 4
		and int(snap.get("population", 0)) == requested - 2
		and int(ext.get_population_cell_snapshot(0).population) == source_before)
	_expect("procurement target is recalculated for the smaller party",
		int(snap.get("kit_bridge_required_units", 0)) > 0
		and int(snap.get("kit_bridge_required_units", 0)) < int(before.get("kit_bridge_required_units", 0)))
	var goods := PackedInt32Array()
	for good in range((catalog.good_ids as PackedStringArray).size()):
		goods.append(good)
	day += 5
	_expect("shrunken preparation can restock through ordinary market commands",
		_add_market_stock(ext, day, 26111100, 0, goods, 1000000000))
	var departed := false
	for step in range(8):
		_run_day(ext, day + step)
		snap = ext.get_family_expedition_snapshot(country, handle)
		if bool(snap.get("ok", false)) and int(snap.get("state", 0)) == 1:
			departed = true
			break
	var report: Dictionary = ext.get_economy_report()
	_expect("the reduced party departs with actual payload and conserved ledgers",
		departed and int(snap.get("population", 0)) == requested - 2
		and not bool(report.get("fatal", false))
		and int(report.get("population_error", -1)) == 0
		and int(report.get("money_error", -1)) == 0
		and int(report.get("goods_error", -1)) == 0)


func _run_preparing_stock_accumulation(catalog: Dictionary) -> void:
	# A source cell that never holds a whole kit at once must still be able to
	# fund one: the preparing party escrows the daily surplus it can afford,
	# and stays conserved without a colonization-only source reserve.
	var fixture := _make_fixture(catalog, 260823, 0, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("accumulation fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("accumulation quote exists", false)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 1500)
	_expect("zero-stock accumulation start occupies the target as PREPARING",
		bool(started.get("ok", false))
		and String(started.get("code", "")) == "colonization_preparing")
	if not bool(started.get("ok", false)):
		print("accumulation_start=", started)
		return
	var handle := int(started.get("expedition_handle", 0))
	var all_goods: PackedStringArray = catalog.good_ids
	var drip := PackedInt32Array()
	for id in ["fur", "cloth", "clothing", "fine_clothing"]:
		var index := all_goods.find(id)
		if index >= 0:
			drip.append(index)
	var escrow_before := _expedition_cargo_total(ext, country_handle, handle)
	var escrowed_something := false
	var stayed_preparing := true
	var conserved := true
	# 商队向本地商人买入随行货物用的是国库现金，这笔钱必须出现在非税支出通道里：
	# 否则国库现金在掉，「国库收支」里却查不到是为开拓付的。
	var expedition_outflow_seen := false
	var day := start_day
	for step in range(5):
		day += 1
		if not _add_market_stock(ext, day, 1600 + step * 16, 0, drip, 400):
			_expect("accumulation drip is accepted at the source market", false)
			return
		_run_day(ext, day)
		var report: Dictionary = ext.get_economy_report()
		if bool(report.get("fatal", false)) \
				or int(report.get("goods_error", -1)) != 0:
			conserved = false
		var fiscal: Dictionary = ext.get_country_fiscal_snapshot(country_handle)
		var non_tax_kinds: PackedStringArray = fiscal.get(
			"non_tax_outflow_kinds", PackedStringArray())
		var non_tax_values: PackedInt64Array = fiscal.get(
			"non_tax_outflow", PackedInt64Array())
		var expedition_slot := non_tax_kinds.find("expedition_procurement")
		if expedition_slot >= 0 and expedition_slot < non_tax_values.size() \
				and int(non_tax_values[expedition_slot]) > 0:
			expedition_outflow_seen = true
		var states: PackedInt32Array = ext.get_family_expeditions(
			country_handle, 0, 64).get("states", PackedInt32Array())
		if states.size() != 1 or int(states[0]) != 4:
			stayed_preparing = false
			break
		var escrow_now := _expedition_cargo_total(ext, country_handle, handle)
		if escrow_now > escrow_before:
			escrowed_something = true
		escrow_before = escrow_now
	_expect("a preparing party escrows the daily source surplus it can afford",
		stayed_preparing and conserved and escrowed_something)
	_expect("preparing expedition cargo is booked as a non-tax treasury outflow",
		expedition_outflow_seen)
	var snap: Dictionary = ext.get_family_expedition_snapshot(country_handle,
		handle)
	_expect("preparing snapshot reports unclamped bridge demand for progress",
		int(snap.get("kit_bridge_required_units", 0)) > 0
		and int(snap.get("kit_bridge_missing_units", 0)) > 0)
	var stock_before_cancel := _market_stock_total(ext, 0)
	var escrow_at_cancel := _expedition_cargo_total(ext, country_handle, handle)
	var cancelled: Dictionary = ext.cancel_family_colonization(country_handle,
		handle, day, 1700)
	var cancel_report: Dictionary = ext.get_economy_report()
	_expect("cancelling a stocked preparation returns the escrow to the source",
		bool(cancelled.get("ok", false))
		and escrow_at_cancel > 0
		and _market_stock_total(ext, 0) == stock_before_cancel + escrow_at_cancel
		and int(cancel_report.get("goods_error", -1)) == 0
		and not bool(cancel_report.get("fatal", false)))


func _building_construction_candidate_ids(catalog: Dictionary,
		building_id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var building_ids: PackedStringArray = catalog.building_type_ids
	var building := building_ids.find(building_id)
	if building < 0:
		return out
	var construction_offsets: PackedInt32Array = catalog.building_construction_offsets
	var candidate_offsets: PackedInt32Array = \
		catalog.building_construction_candidate_offsets
	var candidate_goods: PackedInt32Array = \
		catalog.building_construction_candidate_good_ids
	var good_ids: PackedStringArray = catalog.good_ids
	for group in range(construction_offsets[building], construction_offsets[building + 1]):
		for edge in range(candidate_offsets[group], candidate_offsets[group + 1]):
			var stable_id := String(good_ids[candidate_goods[edge]])
			if not out.has(stable_id):
				out.append(stable_id)
	return out


func _expedition_state(ext: Object, country_handle: int) -> int:
	var page: Dictionary = ext.get_family_expeditions(country_handle, 0, 64)
	var states: PackedInt32Array = page.get("states", PackedInt32Array())
	if int(page.get("total", 0)) != 1 or states.size() != 1:
		return -1
	return int(states[0])


func _construction_cargo_of(ext: Object, country_handle: int,
		expedition_handle: int) -> Dictionary:
	var snap: Dictionary = ext.get_family_expedition_snapshot(country_handle,
		expedition_handle)
	var goods: PackedInt32Array = snap.get("cargo_good_ids", PackedInt32Array())
	var quantities: PackedInt64Array = snap.get("cargo_quantities",
		PackedInt64Array())
	var flags: PackedInt32Array = snap.get("cargo_flags", PackedInt32Array())
	var out := {}
	for i in range(goods.size()):
		if i >= flags.size() or int(flags[i]) != 0:
			continue
		var good := int(goods[i])
		var quantity := int(quantities[i]) if i < quantities.size() else 0
		out[good] = int(out.get(good, 0)) + quantity
	return out


func _start_single_colonization(ext: Object, country_handle: int,
		label: String, sequence: int) -> Dictionary:
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("%s has a founder family" % label, false)
		return {}
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("%s has a quote" % label, false)
		return {}
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, sequence)
	started["start_day"] = start_day
	return started


func _run_material_topup_departs(catalog: Dictionary) -> void:
	# A kit that was cut down for want of construction goods must still leave
	# once the source funds the full intent. The old planner latched kit_partial
	# on the first drop, so topping the market back up never released the party.
	var good_ids: PackedStringArray = catalog.good_ids
	var scarce := {}
	for stable_id in _building_construction_candidate_ids(catalog, "gathering_ground"):
		scarce[stable_id] = 0
	scarce["logs"] = 4000
	var fixture := _make_fixture(catalog, 260841, 1000000, scarce,
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var started := _start_single_colonization(ext, country_handle,
		"material top-up", 1800)
	if started.is_empty():
		return
	_expect("a kit short on construction goods waits as PREPARING",
		bool(started.get("ok", false))
		and String(started.get("code", "")) == "colonization_preparing")
	if not bool(started.get("ok", false)):
		return
	var handle := int(started.get("expedition_handle", 0))
	var snap: Dictionary = ext.get_family_expedition_snapshot(country_handle,
		handle)
	_expect("preparing snapshot separates the construction shortfall",
		int(snap.get("kit_material_required_units", 0)) > 0
		and int(snap.get("kit_material_missing_units", 0)) > 0
		and String(snap.get("kit_blocker", "")) == "MATERIALS")
	var refill := PackedInt32Array()
	for stable_id in ["clay"]:
		var index := good_ids.find(stable_id)
		if index >= 0:
			refill.append(index)
	var day := int(started.get("start_day", 0)) + 1
	if not _add_market_stock(ext, day, 1810, 0, refill, 4000000):
		_expect("material top-up is accepted at the source market", false)
		return
	var launched := false
	for step in range(4):
		_run_day(ext, day)
		if _expedition_state(ext, country_handle) == 1:
			launched = true
			break
		day += 1
	var report: Dictionary = ext.get_economy_report()
	_expect("restocking construction goods releases a previously cut kit",
		launched and int(report.get("goods_error", -1)) == 0
		and not bool(report.get("fatal", false)))


func _run_construction_category_substitute(catalog: Dictionary) -> void:
	# Every building compiles to one material pool, so a source that never
	# produced another admitted material can fund the whole bill with clay.
	var good_ids: PackedStringArray = catalog.good_ids
	var overrides := {}
	for stable_id in _building_construction_candidate_ids(catalog, "gathering_ground"):
		overrides[stable_id] = 0
	overrides["clay"] = 1000000
	var fixture := _make_fixture(catalog, 260842, 1000000, overrides,
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var started := _start_single_colonization(ext, country_handle,
		"category substitute", 1900)
	if started.is_empty():
		return
	_expect("a source without logs or stone still departs",
		bool(started.get("ok", false))
		and String(started.get("code", "")) != "colonization_preparing")
	if not bool(started.get("ok", false)):
		return
	var cargo := _construction_cargo_of(ext, country_handle,
		int(started.get("expedition_handle", 0)))
	var clay_total := int(cargo.get(good_ids.find("clay"), 0))
	_expect("the opening kit is built entirely from the stocked clay substitute",
		clay_total > 0 and cargo.size() == 1
		and int(cargo.get(good_ids.find("logs"), 0)) == 0
		and int(cargo.get(good_ids.find("raw_stone"), 0)) == 0)
	_expect("category-substituted departure remains goods-conserved",
		int(ext.get_economy_report().get("goods_error", -1)) == 0)


func _run_unreachable_material_aborts(catalog: Dictionary) -> void:
	# When no candidate of a construction group is reachable on the source
	# market, stockpiling can never finish. The party must end the preparation
	# and hand the escrow back instead of holding the target forever.
	var good_ids: PackedStringArray = catalog.good_ids
	var tag_offsets: PackedInt32Array = catalog.good_technology_tag_offsets
	var tags: PackedStringArray = catalog.good_technology_tags
	var trade_enabled: PackedInt32Array = catalog.good_trade_enabled
	var locked_tech := {}
	for stable_id in _building_construction_candidate_ids(catalog, "gathering_ground"):
		var good := good_ids.find(stable_id)
		if good < 0 or good + 1 >= tag_offsets.size():
			continue
		trade_enabled[good] = 0
		for edge in range(int(tag_offsets[good]), int(tag_offsets[good + 1])):
			var tag := String(tags[edge])
			if tag.begins_with("tech."):
				locked_tech[tag] = true
	catalog.good_trade_enabled = trade_enabled
	var granted := PackedStringArray()
	for technology_id in catalog.technology_ids as PackedStringArray:
		if not locked_tech.has(String(technology_id)):
			granted.append(String(technology_id))
	var unreachable_stock := {}
	for stable_id in _building_construction_candidate_ids(catalog,
			"gathering_ground"):
		unreachable_stock[stable_id] = 0
	var fixture := _make_fixture(catalog, 260843, 1000000,
		unreachable_stock, granted)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var started := _start_single_colonization(ext, country_handle,
		"unreachable material", 2000)
	if started.is_empty():
		return
	_expect("an unfundable kit first occupies the target as PREPARING",
		bool(started.get("ok", false))
		and String(started.get("code", "")) == "colonization_preparing")
	if not bool(started.get("ok", false)):
		return
	var handle := int(started.get("expedition_handle", 0))
	var day := int(started.get("start_day", 0)) + 1
	var aborted := false
	for step in range(4):
		_run_day(ext, day)
		if _expedition_state(ext, country_handle) < 0:
			aborted = true
			break
		day += 1
	var receipts: Dictionary = ext.get_family_colonization_receipts(
		country_handle, 0, 64)
	var codes := PackedStringArray()
	for row in receipts.get("receipts", []):
		codes.append(String((row as Dictionary).get("code", "")))
	var report: Dictionary = ext.get_economy_report()
	_expect("an unreachable construction group ends the preparation",
		aborted and codes.has("PREPARING_UNBUILDABLE"))
	# The runtime's own goods ledger is the conservation authority: escrowed
	# stock that was dropped instead of returned shows up as a goods_error.
	_expect("aborting an unfundable preparation keeps no cargo and stays conserved",
		_expedition_cargo_total(ext, country_handle, handle) == 0
		and int(ext.get_family_expeditions(country_handle, 0, 64).get(
			"total", -1)) == 0
		and int(report.get("goods_error", -1)) == 0
		and not bool(report.get("fatal", false)))


func _run_zero_stock_partial_kit(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260822, 0, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("zero-stock kit fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		_expect("zero-stock quote exists", false)
		print("zero_stock_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var detail: Dictionary = ext.get_family_colonization_quote_detail(token, 3)
	var gathering := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var kit_ids: PackedInt32Array = detail.get("kit_building_ids", PackedInt32Array())
	_expect("zero source stock drops paid buildings and marks the kit partial",
		bool(detail.get("ok", false)) and bool(detail.get("kit_partial", false))
		and not kit_ids.has(gathering))
	var source_before := int(ext.get_population_cell_snapshot(0).population)
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 601)
	_expect("zero-stock greenfield N=3 occupies the target as PREPARING",
		bool(started.get("ok", false))
		and String(started.get("code", "")) == "colonization_preparing")
	if not bool(started.get("ok", false)):
		print("zero_stock_start=", started)
		return
	var page: Dictionary = ext.get_family_expeditions(country_handle, 0, 64)
	var states: PackedInt32Array = page.get("states", PackedInt32Array())
	_expect("preparing expeditions stay in state 4 without extracting people",
		int(page.get("total", 0)) == 1
		and states.size() == 1 and int(states[0]) == 4
		and int(ext.get_population_cell_snapshot(0).population) == source_before)
	var snap: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, int(started.get("expedition_handle", 0)))
	var missing_ids: PackedInt32Array = snap.get(
		"kit_missing_good_ids", PackedInt32Array())
	var all_goods: PackedStringArray = catalog.good_ids
	var cloth := all_goods.find("cloth")
	var fur := all_goods.find("fur")
	var clothing := all_goods.find("clothing")
	var fine_clothing := all_goods.find("fine_clothing")
	_expect("preparing snapshot publishes missing goods",
		bool(snap.get("ok", false)) and not missing_ids.is_empty()
		and missing_ids.has(cloth) and missing_ids.has(fur)
		and missing_ids.has(clothing) and missing_ids.has(fine_clothing))
	var cancelled: Dictionary = ext.cancel_family_colonization(
		country_handle, int(started.expedition_handle), start_day, 602)
	_expect("cancelling preparation does not extract people",
		bool(cancelled.get("ok", false))
		and String(cancelled.get("code", "")) == "colonization_cancelled"
		and int(ext.get_population_cell_snapshot(0).population) == source_before
		and int(ext.get_family_expeditions(country_handle, 0, 64).total) == 0)
	started = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 3, token, start_day, 603)
	_expect("second prepare after cancel occupies the target again",
		bool(started.get("ok", false)))
	snap = ext.get_family_expedition_snapshot(
		country_handle, int(started.get("expedition_handle", 0)))
	var good_count := (catalog.good_ids as PackedStringArray).size()
	var opcodes := PackedInt32Array()
	var days := PackedInt64Array()
	var seqs := PackedInt64Array()
	var handles := PackedInt64Array()
	var cells := PackedInt32Array()
	var goods := PackedInt32Array()
	var qtys := PackedInt64Array()
	var zeros := PackedInt64Array()
	for i in range(good_count):
		var quantity := 1000000000
		if i == fur:
			quantity = 8000
		elif i == cloth or i == clothing or i == fine_clothing:
			quantity = 0
		if quantity <= 0:
			continue
		opcodes.append(4)
		days.append(start_day)
		seqs.append(800 + i)
		handles.append(0)
		cells.append(0)
		goods.append(i)
		# A non-preferred clothing candidate alone must wake PREPARING and fill
		# the authored 2 milli/person/day clothing need.
		qtys.append(quantity)
		zeros.append(0)
	var filled: Dictionary = ext.submit_economy_commands({
		"opcodes": opcodes,
		"effective_days": days,
		"sequences": seqs,
		"target_handles": handles,
		"i32_0": cells,
		"i32_1": goods,
		"i64_0": qtys,
		"i64_1": zeros,
	})
	_expect("missing kit goods can be injected at the source market",
		bool(filled.get("ok", false)))
	var launched := false
	for day in range(start_day + 1, start_day + 8):
		_run_day(ext, day)
		page = ext.get_family_expeditions(country_handle, 0, 64)
		states = page.get("states", PackedInt32Array())
		if int(page.get("total", 0)) == 1 and states.size() == 1 and int(states[0]) == 1:
			launched = true
			break
	_expect("modest clothing stock is enough for the authored clothing need",
		launched
		and int(ext.get_population_cell_snapshot(0).population) < source_before)
	var saved_country := _save_country(ext)
	var saved := _save_economy(ext)
	var restored_fixture := _make_fixture(catalog.duplicate(true), 260822, 0,
		{}, PackedStringArray(), 1, 0, {}, false, 0, true)
	var restored: Object = restored_fixture.ext
	var restored_result := _restore_country(restored, saved_country.get("chunks", []))
	if bool(restored_result.get("ok", false)):
		restored_result = restored.configure_economy(catalog,
			restored_fixture.profile, 3, 260822)
	if bool(restored_result.get("ok", false)):
		restored_result = restored.capture_economy_trade_topology(
			fixture.neighbors, fixture.terrain, fixture.passable, fixture.costs, 1)
	if bool(restored_result.get("ok", false)):
		restored_result = _restore_economy(restored, saved.get("chunks", []))
	_expect("preparing/outbound expeditions restore with matching state hash",
		int(saved.get("schema", 0)) > 0
		and bool(restored_result.get("ok", false))
		and int(restored.get_economy_state_hash()) == int(ext.get_economy_state_hash()))


func _settle_unowned_expedition(ext: Object, country_handle: int,
		expedition_handle: int, arrival_day: int) -> bool:
	ext.run_economy_slice({
		"day_index": arrival_day,
		"tick_index": arrival_day * 1000 + 1,
		"slice_budget_ms": 0.1,
	})
	ext.dispatch_effect_native_economy()
	ext.dispatch_effect_native_country()
	ext.run_country_slice({"day_index": arrival_day})
	ext.ack_effect_native_country()
	ext.dispatch_effect_native_economy()
	if not _has_expedition(ext, country_handle, expedition_handle):
		return _wait_for_settlement_audit(ext, arrival_day)
	for day in range(arrival_day, arrival_day + 15):
		_run_day(ext, day)
		ext.ack_effect_native_economy()
		if not _has_expedition(ext, country_handle, expedition_handle):
			return _wait_for_settlement_audit(ext, day)
	return false


func _settle_owned_expedition(ext: Object, country_handle: int,
		expedition_handle: int, arrival_day: int) -> bool:
	ext.run_economy_slice({
		"day_index": arrival_day,
		"tick_index": arrival_day * 1000 + 1,
		"slice_budget_ms": 0.1,
	})
	ext.dispatch_effect_native_country()
	if _has_expedition(ext, country_handle, expedition_handle):
		ext.dispatch_effect_native_economy()
	if not _has_expedition(ext, country_handle, expedition_handle):
		return _wait_for_settlement_audit(ext, arrival_day)
	for day in range(arrival_day, arrival_day + 15):
		_run_day(ext, day)
		ext.ack_effect_native_economy()
		if not _has_expedition(ext, country_handle, expedition_handle):
			return _wait_for_settlement_audit(ext, day)
	return false


func _wait_for_settlement_audit(ext: Object, day: int) -> bool:
	var next_day := day
	for _step in range(16):
		var report: Dictionary = ext.get_economy_report()
		if not bool(report.get("epoch_active", false)) \
				and not bool(report.get("fatal", false)) \
				and int(report.get("population_error", -1)) == 0 \
				and int(report.get("money_error", -1)) == 0 \
				and int(report.get("goods_error", -1)) == 0:
			return true
		next_day = maxi(next_day, int(report.get("current_day", next_day)))
		_run_day(ext, next_day)
		ext.ack_effect_native_economy()
		next_day += 1
	return false


func _market_stock_total(ext: Object, cell_idx: int) -> int:
	var snapshot: Dictionary = ext.get_market_cell_snapshot(cell_idx)
	var stock: PackedInt64Array = snapshot.get("stock", PackedInt64Array())
	var total := 0
	for quantity in stock:
		total += int(quantity)
	return total


func _building_group_total(ext: Object, cell_idx: int) -> int:
	var snapshot: Dictionary = ext.get_building_cell_snapshot(cell_idx)
	var counts: PackedInt64Array = snapshot.get("group_counts", PackedInt64Array())
	var total := 0
	for count in counts:
		total += int(count)
	return total


func _run_owned_cell_relocation(ext: Object, country_handle: int,
		family_handle: int) -> void:
	country_handle = int(ext.get_country_cell_summary(0).get("country_handle", 0))
	_expect("economy remains conserved after the unowned claim landing",
		not bool(ext.get_economy_report().get("fatal", false))
		and int(ext.get_economy_report().get("population_error", -1)) == 0
		and int(ext.get_economy_report().get("money_error", -1)) == 0)
	var grow_day := int(ext.get_economy_report().get("current_day", 7)) + 1
	_grow_founder_family(ext, family_handle, 0, 2, grow_day)
	var neighbors := PackedInt32Array()
	neighbors.resize(18)
	neighbors.fill(-1)
	neighbors[0] = 1
	neighbors[9] = 0
	neighbors[6] = 2
	neighbors[15] = 1
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 2
	ext.capture_economy_trade_topology(neighbors, PackedByteArray([2, 2, 2]),
		passable, costs, 2)
	var self_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 0, family_handle, 0, 0, 64)
	_expect("source cell is not a colonization target for its own branch",
		bool(self_quotes.get("ok", false)) and int(self_quotes.get("total", -1)) == 0)
	var relocate_quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	_expect("owned populated cell returns a relocate quote",
		bool(relocate_quotes.get("ok", false))
		and String(relocate_quotes.get("kind", "")) == "relocate"
		and int(relocate_quotes.get("total", 0)) == 1)
	if int(relocate_quotes.get("total", 0)) != 1:
		print("relocate_quotes=", relocate_quotes)
		return
	var token := int((relocate_quotes.quote_tokens as PackedInt64Array)[0])
	var detail: Dictionary = ext.get_family_colonization_quote_detail(token)
	_expect("relocate quote detail names the owned destination",
		String(detail.get("kind", "")) == "relocate"
		and int(detail.get("target_cell", -1)) == 2)
	var source_before := int(ext.get_population_cell_snapshot(0).population)
	var dest_before := int(ext.get_population_cell_snapshot(2).population)
	var family_before := int(ext.get_family_snapshot(family_handle).population)
	var start_day := int(ext.get_economy_report().get("current_day", 6))
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, 1, token, start_day, 20)
	_expect("owned-cell relocation extracts conserved transit population",
		bool(started.get("ok", false))
		and int(ext.get_population_cell_snapshot(0).population) == source_before - 1
		and int(ext.get_family_snapshot(family_handle).population) == family_before)
	if not bool(started.get("ok", false)):
		print("relocate_start=", started)
		return
	var arrival := int(started.get("arrival_day", start_day + 4))
	var arrival_report: Dictionary = _run_day(ext, arrival)
	ext.ack_effect_native_economy()
	var country_dispatch: Dictionary = ext.dispatch_effect_native_country()
	_expect("owned-cell relocation does not submit a country claim",
		int(country_dispatch.get("submitted_transactions", -1)) == 0)
	var landed := int(ext.get_family_expeditions(country_handle, 0, 64).get(
		"total", -1)) == 0
	_expect("SETTLE-only idle arrival lands without a second GDScript dispatch",
		landed
		and int(ext.get_population_cell_snapshot(2).population) == dest_before + 1
		and not bool(arrival_report.get("fatal", false)))
	if not landed:
		for day in range(arrival, arrival + 15):
			_run_day(ext, day)
			ext.ack_effect_native_economy()
			if int(ext.get_family_expeditions(country_handle, 0, 64).total) == 0:
				landed = true
				break
	var receipts: Dictionary = ext.get_family_colonization_receipts(
		country_handle, 0, 64)
	var codes := PackedStringArray()
	for receipt in receipts.get("receipts", []):
		codes.append(String(receipt.get("code", "")))
	_expect("relocation settles into the owned populated cell without claiming",
		landed
		and int(ext.get_country_cell_summary(2).country_handle) == country_handle
		and int(ext.get_population_cell_snapshot(2).population) == dest_before + 1
		and int(ext.get_population_cell_snapshot(0).population) == source_before - 1
		and int(ext.get_family_snapshot(family_handle).population) == family_before
		and codes.has("RELOCATED"))


func _run_foreign_target_rejection(catalog: Dictionary) -> void:
	var fixture := _make_two_country_fixture(catalog, 260811)
	if fixture.ext == null:
		return
	var quotes: Dictionary = fixture.ext.get_family_colonization_quotes(
		int(fixture.country_handle), 2, 0, -1, 0, 64)
	_expect("foreign owned cells stay invalid colonization targets",
		not bool(quotes.get("ok", false))
		and String(quotes.get("code", "")) == "colonization_target_invalid")


func _make_two_country_fixture(catalog: Dictionary, seed: int) -> Dictionary:
	var map := MapData.new(3, 1)
	for q in range(3):
		var cell := HexCell.new(q, 0)
		cell.terrain = TerrainType.TERRAIN.PLAIN
		cell.landform = LandformType.LF.PLAIN
		map.set_cell(cell)
	map._build_indices()
	map.init_soa_from_bake()
	map.visible_arr.fill(1)
	map.explored_arr.fill(1)
	map.vision_revision = 1
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if not bool(ext.bind_map_data(map)):
		_expect("foreign-target map binds", false)
		return {"ext": null, "country_handle": 0}
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	modifier_catalog.erase("ok")
	ext.configure_modifiers(modifier_catalog, 3)
	var effect_catalog := EffectCatalogScript.new()
	ext.configure_effects(effect_catalog.compile_native_catalog())
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})
	var country_profile := {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": catalog.technology_ids,
	}
	if not bool(ext.configure_country(catalog, country_profile, 3, seed).get("ok", false)):
		_expect("foreign-target country configures", false)
		return {"ext": null, "country_handle": 0}
	var technology_indices := PackedInt32Array()
	technology_indices.resize((catalog.technology_ids as PackedStringArray).size())
	for index in range(technology_indices.size()):
		technology_indices[index] = index
	var both_techs := PackedInt32Array()
	both_techs.append_array(technology_indices)
	both_techs.append_array(technology_indices)
	var tech_n := technology_indices.size()
	if not bool(ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.colonization_home",
			"country.colonization_foreign"]),
		"country_names": PackedStringArray(["开拓本国", "开拓外国"]),
		"country_cash": PackedInt64Array([0, 0]),
		"territory_offsets": PackedInt32Array([0, 1, 2]),
		"territory_cells": PackedInt32Array([0, 2]),
		"technology_offsets": PackedInt32Array([0, tech_n, tech_n * 2]),
		"technology_indices": both_techs,
		"treasury_offsets": PackedInt32Array([0, 0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0, 0, 0])).get("ok", false)):
		_expect("two-country bootstrap succeeds", false)
		return {"ext": null, "country_handle": 0}
	var country_handle := int(ext.get_country_cell_summary(0).country_handle)
	_expect("foreign cell is owned by a different country",
		int(ext.get_country_cell_summary(2).country_handle) != 0
		and int(ext.get_country_cell_summary(2).country_handle) != country_handle)
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.family_runtime_mode = "ACTIVE"
	profile.family_milestone_populations = PackedInt64Array([1, 2, 3, 4, 5, 6, 7, 8])
	profile.family_min_founder_people = 20
	profile.family_founding_choice_mode = "AUTO"
	profile.notable_person_runtime_mode = "ACTIVE"
	profile.starvation_death_rate_q32 = 0
	var birth_rates: PackedInt64Array = catalog.signature_birth_rate_q32
	birth_rates.fill(0)
	catalog.signature_birth_rate_q32 = birth_rates
	if not bool(ext.configure_economy(catalog, profile, 3, seed).get("ok", false)):
		_expect("foreign-target economy configures", false)
		return {"ext": null, "country_handle": 0}
	var neighbors := PackedInt32Array()
	neighbors.resize(18)
	neighbors.fill(-1)
	neighbors[0] = 1
	neighbors[9] = 0
	neighbors[6] = 2
	neighbors[15] = 1
	var terrain := PackedByteArray([2, 2, 2])
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 2
	ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)
	var signatures: PackedStringArray = catalog.signature_keys
	var forager := signatures.find("forager|default")
	var merchant := signatures.find("merchant|default")
	var building := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var stock := PackedInt64Array()
	stock.resize(3 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager, merchant]),
		"population": PackedInt64Array([10, 2]),
		"funds": PackedInt64Array([1000000, 1000000]),
		"forced_named_cells": PackedInt32Array([0]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([building]),
		"building_owner_signature_ids": PackedInt32Array([forager]),
		"building_counts": PackedInt64Array([1]),
		"founder_family_cells": PackedInt32Array([0]),
		"founder_family_building_type_ids": PackedInt32Array([building]),
		"founder_family_owner_signature_ids": PackedInt32Array([forager]),
	})
	return {"ext": ext, "map": map, "country_handle": country_handle}


func _run_caravan_colonists(catalog: Dictionary) -> void:
	# 无家族移民队：报价里出现 family_handle 0 的一行，只搬地方无家族人口；
	# 落地后仍是目标格的无家族人口，不建成员边，也不进任何家族名下。
	var fixture := _make_fixture(catalog, 260880, 1000000, {},
		PackedStringArray(), 1, 1000000000000,
		# 户均人口压小，创始家族才不会把整格吞成族产，留下可迁移的平民。
		{"family_household_people_per_owner_slot": 8}, false, 0, false,
		PackedInt64Array([40, 2]))
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var source_before := int(ext.get_population_cell_snapshot(0).population)
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("caravan fixture has a founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, 0, 0, 0, 64)
	var handles: PackedInt64Array = quotes.get("family_handles", PackedInt64Array())
	var maximums: PackedInt64Array = quotes.get(
		"maximum_populations", PackedInt64Array())
	var caravans: PackedInt64Array = quotes.get(
		"caravan_populations", PackedInt64Array())
	var caravan_index := handles.find(0)
	if int(quotes.get("total", 0)) < 2 or caravan_index < 0:
		_expect("quote list offers a family-less caravan next to the family",
			false)
		print("caravan_quotes=", quotes, " family=", family_handle)
		return
	var caravan_people := int(maximums[caravan_index])
	var local_anonymous := int(caravans[caravan_index]) \
		if caravan_index < caravans.size() else 0
	# 无家族人口可以整批迁走：上限就是当地全部无家族人口，只在"还有人留下"时
	# 为商人队列保留最后一人。
	_expect("caravan row can move the whole unaffiliated headcount",
		caravan_people > 0
		and caravan_people >= local_anonymous - 1
		and caravan_people <= local_anonymous)
	# 家族行不再附带平民：两条路彻底分开。
	var family_index := handles.find(family_handle)
	_expect("family quotes no longer carry an anonymous tail",
		family_index >= 0 and int(maximums[family_index]) > 0
		and (family_index >= caravans.size() or int(caravans[family_index]) == 0))
	if caravan_people <= 0:
		print("caravan_quote maximum=", caravan_people, " source=", source_before,
			" quotes=", quotes)
		return
	var start_day := _economy_command_day(ext)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		0, 0, 2, caravan_people,
		int((quotes.quote_tokens as PackedInt64Array)[caravan_index]), start_day, 2450)
	_expect("a family-less caravan starts", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		print("caravan_start=", started)
		return
	var expedition := int(started.get("expedition_handle", 0))
	var snap: Dictionary = ext.get_family_expedition_snapshot(
		country_handle, expedition)
	_expect("caravan snapshot is anonymous-only",
		int(snap.get("family_population", 0)) == 0
		and int(snap.get("anonymous_population", 0)) == caravan_people
		and int(snap.get("population", 0)) == caravan_people)
	var source_after := int(ext.get_population_cell_snapshot(0).population)
	_expect("caravan departure removes exactly the moved people",
		source_before - source_after == caravan_people)
	var arrival := int(started.get("arrival_day", start_day + 4))
	_settle_unowned_expedition(ext, country_handle, expedition, arrival)
	var dest_total := int(ext.get_population_cell_snapshot(2).population)
	var dest_families: Dictionary = ext.get_family_cell_snapshot(2, 0, 64)
	_expect("landing keeps the caravan unaffiliated",
		dest_total == caravan_people
		and int(dest_families.get("total", 0)) == 0)
	var report: Dictionary = ext.get_economy_report()
	_expect("caravan landing keeps the population ledger closed",
		int(report.get("population_error", -1)) == 0
		and int(report.get("money_error", -1)) == 0
		and not bool(report.get("fatal", false)))
	if dest_total != caravan_people or int(dest_families.get("total", 0)) != 0:
		print("caravan_landing dest=", dest_total, " families=", dest_families,
			" sent=", caravan_people, " report=", report)


func _transit_person_handles(ext: Object, family_handle: int) -> Array:
	# `family_notable_people` reports cell -1 for a person that left the cohort
	# lane, which is exactly the in-transit signature PERSON_COMMIT must respect.
	var page: Dictionary = ext.get_family_notable_people(family_handle, 0, 64)
	var handles: PackedInt64Array = page.get("person_handles",
		PackedInt64Array())
	var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
	var out := []
	for index in range(handles.size()):
		if index < cells.size() and int(cells[index]) < 0:
			out.append(int(handles[index]))
	return out


func _test_topology() -> Array:
	var neighbors := PackedInt32Array()
	neighbors.resize(18)
	neighbors.fill(-1)
	neighbors[0] = 1
	neighbors[9] = 0
	neighbors[6] = 2
	neighbors[15] = 1
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 2
	return [neighbors, PackedByteArray([2, 2, 2]), passable, costs]


func _run_transit_notable_person_roundtrip(catalog: Dictionary) -> void:
	# Player report 2026-11-19: every load of a 12k-day save died with
	# `save_family_expedition_person_invalid` (ecp2_restore_failed). A notable
	# person that departs with a family expedition loses its cohort lane on
	# purpose, so PERSON_COMMIT retired it on the next day, the payload kept a
	# dead handle, and PKEC then wrote a save that no restore accepted.
	var fixture := _make_fixture(catalog, 260900, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.get("ext")
	if ext == null:
		return
	var country_handle := int(fixture.country_handle)
	if country_handle == 0:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	_expect("transit fixture has one founder family",
		int(families.get("total", 0)) == 1)
	if int(families.get("total", 0)) != 1:
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var family_population := int(ext.get_family_snapshot(family_handle).population)
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	_expect("transit fixture quotes the neighbour cell",
		int(quotes.get("total", 0)) == 1)
	if int(quotes.get("total", 0)) != 1:
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var maximum := int((quotes.maximum_populations as PackedInt64Array)[0])
	var request := mini(maximum, family_population - 1)
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, request, token, 0, 1)
	_expect("transit expedition departs with the household",
		bool(started.get("ok", false)) and request > 0)
	if not bool(started.get("ok", false)):
		return
	var expedition_handle := int(started.get("expedition_handle", 0))
	var transit_before := _transit_person_handles(ext, family_handle)
	_expect("a notable person travels with the expedition payload",
		not transit_before.is_empty())
	if transit_before.is_empty():
		var notable_now: Dictionary = ext.get_family_notable_people(
			family_handle, 0, 64)
		print("transit depart family=%d max=%d request=%d notable=%d"
			% [family_population, maximum, request,
				(notable_now.get("person_handles", PackedInt64Array())
					as PackedInt64Array).size()])
		return
	var day_report := _run_day(ext, 1)
	_expect("the transit day commits without a fatal",
		bool(day_report.get("done", false))
		and not bool(day_report.get("fatal", false)))
	# The person has no cohort lane while travelling, so the family's notable list
	# and the detail snapshot must both still resolve them (cell -1 + in_transit)
	# instead of dropping the row.
	var transit_after := _transit_person_handles(ext, family_handle)
	var all_survived := transit_after.size() == transit_before.size()
	var snapshot_ok := true
	for handle in transit_before:
		if not transit_after.has(handle):
			all_survived = false
		var snapshot: Dictionary = ext.get_notable_person_snapshot(handle)
		if not bool(snapshot.get("ok", false)) \
				or int(snapshot.get("cell_idx", 0)) != -1 \
				or not bool(snapshot.get("in_transit", false)):
			snapshot_ok = false
	_expect("in-transit notable people survive PERSON_COMMIT",
		all_survived
		and _has_expedition(ext, country_handle, expedition_handle))
	_expect("the travelling person keeps its payload lane",
		transit_after.size() == transit_before.size())
	_expect("the detail snapshot reports travelling people as in-transit",
		snapshot_ok)
	var saved_country := _save_country(ext)
	var saved := _save_economy(ext)
	var restored_fixture := _make_fixture(catalog.duplicate(true), 260900,
		1000000, {}, PackedStringArray(), 1, 0, {}, false, 0, true)
	var restored: Object = restored_fixture.get("ext")
	if restored == null:
		return
	var restored_country := _restore_country(restored,
		saved_country.get("chunks", []))
	var restored_result := {}
	if bool(restored_country.get("ok", false)):
		restored_result = restored.configure_economy(
			catalog.duplicate(true), restored_fixture.profile, 3, 260900)
	if bool(restored_result.get("ok", false)):
		var topology := _test_topology()
		restored.capture_economy_trade_topology(topology[0], topology[1],
			topology[2], topology[3], 1)
		restored_result = _restore_economy(restored, saved.get("chunks", []))
	if not bool(restored_result.get("ok", false)):
		print("transit restore=", restored_result)
	_expect("PKEC restores a payload that carries in-transit notable people",
		bool(restored_result.get("ok", false))
		and int(restored_result.get("dropped_transit_persons", -1)) == 0
		and int(restored.get_economy_state_hash()) == int(ext.get_economy_state_hash()))


func _roundtrip_economy_check(catalog: Dictionary, seed: int, ext: Object,
		label: String) -> Dictionary:
	var saved_country := _save_country(ext)
	var saved := _save_economy(ext)
	var restored_fixture := _make_fixture(catalog.duplicate(true), seed,
		1000000, {}, PackedStringArray(), 1, 0, {}, false, 0, true)
	var restored: Object = restored_fixture.get("ext")
	if restored == null:
		return {"ok": false, "reason": "restored_fixture_null"}
	var restored_country := _restore_country(restored,
		saved_country.get("chunks", []))
	var restored_result := {}
	if not bool(restored_country.get("ok", false)):
		print("%s country_restore_failed=%s saved_country=%s" % [
			label, str(restored_country), str(saved_country.get("reason", ""))])
	if bool(restored_country.get("ok", false)):
		restored_result = restored.configure_economy(
			catalog.duplicate(true), restored_fixture.profile, 3, seed)
	if bool(restored_result.get("ok", false)):
		var topology := _test_topology()
		restored.capture_economy_trade_topology(topology[0], topology[1],
			topology[2], topology[3], 1)
		restored_result = _restore_economy(restored, saved.get("chunks", []))
	if not bool(restored_result.get("ok", false)):
		print("%s restore_failed=%s" % [label, str(restored_result)])
	_expect(label,
		bool(restored_result.get("ok", false))
		and int(restored.get_economy_state_hash()) == int(ext.get_economy_state_hash()))
	return restored_result


func _run_person_claim_roundtrip(catalog: Dictionary) -> void:
	# Reproduces `restore_person_name_or_claim_invalid` (ecp2_restore_failed)
	# when a family with notable persons extracts an expedition payload,
	# settles at the destination, or returns to origin before the next
	# PERSON_COMMIT reconciles person cash_claim against membership cash_claim.
	# Case 1: departure + immediate save + settlement + immediate save.
	var fixture := _make_fixture(catalog.duplicate(true), 260900, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext: Object = fixture.get("ext")
	if ext == null:
		return
	var country_handle := int(fixture.country_handle)
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("person-claim fixture has one founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var family_population := int(ext.get_family_snapshot(family_handle).population)
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1:
		print("person-claim quotes=", quotes)
		_expect("person-claim fixture quotes neighbour cell", false)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var maximum := int((quotes.maximum_populations as PackedInt64Array)[0])
	var request := mini(maximum, maxi(1, family_population - 1))
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, request, token, 0, 1)
	_expect("person-claim expedition departs",
		bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		return
	_roundtrip_economy_check(catalog, 260900, ext,
		"PKEC restores immediately after expedition departure (before PERSON_COMMIT)")
	# Advance until expedition settles at cell 2, then save immediately.
	var settled := false
	for day in range(1, 25):
		var report := _run_day(ext, day)
		if not bool(report.get("done", false)) or bool(report.get("fatal", false)):
			_expect("person-claim transit day %d commits" % day, false)
			return
		var adapter: Dictionary = ext.get_effect_native_adapter_report()
		if bool(adapter.get("colonization_pending", false)):
			ext.dispatch_effect_native_country()
			for _cslice in range(32):
				var crep: Dictionary = ext.run_country_slice({"day_index": day})
				if bool(crep.get("done", false)):
					break
			ext.ack_effect_native_country()
			ext.dispatch_effect_native_economy()
			ext.ack_effect_native_economy()
			ext.ack_effect_native_country()
			ext.run_effect_daily(day)
			ext.run_modifier_daily(day)
		if int(ext.get_population_cell_snapshot(2).population) > 0:
			settled = true
			break
	_expect("person-claim expedition settles at cell 2", settled)
	if settled:
		_roundtrip_economy_check(catalog, 260900, ext,
			"PKEC restores immediately after expedition settlement")
	# Case 2: cancel outbound expedition and let it return to origin cell 0.
	var fixture2 := _make_fixture(catalog.duplicate(true), 260900, 1000000, {},
		PackedStringArray(), 1, 1000000000000)
	var ext2: Object = fixture2.get("ext")
	if ext2 == null:
		return
	var country2 := int(fixture2.country_handle)
	var families2: Dictionary = ext2.get_family_cell_snapshot(0, 0, 64)
	if int(families2.get("total", 0)) != 1:
		return
	var family2 := int((families2.family_handles as PackedInt64Array)[0])
	var pop2 := int(ext2.get_family_snapshot(family2).population)
	var quotes2: Dictionary = ext2.get_family_colonization_quotes(
		country2, 2, family2, 0, 0, 64)
	if int(quotes2.get("total", 0)) != 1:
		print("person-claim quotes2=", quotes2)
		_expect("return-case fixture quotes neighbour cell", false)
		return
	var token2 := int((quotes2.quote_tokens as PackedInt64Array)[0])
	var max2 := int((quotes2.maximum_populations as PackedInt64Array)[0])
	var req2 := mini(max2, maxi(1, pop2 - 1))
	var started2: Dictionary = ext2.start_family_colonization(country2,
		family2, 0, 2, req2, token2, 0, 1)
	if not bool(started2.get("ok", false)):
		_expect("return-case expedition departs", false)
		return
	var exp2 := int(started2.get("expedition_handle", 0))
	var cancelled: Dictionary = ext2.cancel_family_colonization(country2, exp2, 0, 2)
	_expect("return-case expedition cancels", bool(cancelled.get("ok", false)))
	var returned := false
	for day in range(1, 20):
		_run_day(ext2, day)
		if not _has_expedition(ext2, country2, exp2):
			returned = true
			break
	_expect("return-case expedition finishes returning", returned)
	if returned:
		_roundtrip_economy_check(catalog, 260900, ext2,
			"PKEC restores immediately after expedition return to origin")


func _make_fixture(catalog: Dictionary, seed: int, stock_fill: int = 1000000,
		stock_overrides: Dictionary = {},
		granted_technology_ids: PackedStringArray = PackedStringArray(),
		founder_building_count: int = 1,
		country_cash: int = 0, profile_overrides: Dictionary = {},
		preserve_birth_rates: bool = false,
		anonymous_destination_buildings: int = 0,
		defer_economy: bool = false,
		source_population: PackedInt64Array = PackedInt64Array()) -> Dictionary:
	var map := MapData.new(3, 1)
	for q in range(3):
		var cell := HexCell.new(q, 0)
		cell.terrain = TerrainType.TERRAIN.PLAIN
		cell.landform = LandformType.LF.PLAIN
		map.set_cell(cell)
	map._build_indices()
	map.init_soa_from_bake()
	map.visible_arr.fill(1)
	map.explored_arr.fill(1)
	map.vision_revision = 1
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	_expect("map binds to native world", bool(ext.bind_map_data(map)))
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	modifier_catalog.erase("ok")
	_expect("modifier runtime configures", bool(ext.configure_modifiers(
		modifier_catalog, 3).get("ok", false)))
	var effect_catalog := EffectCatalogScript.new()
	_expect("effect runtime configures for built-in colonization transactions",
		bool(ext.configure_effects(effect_catalog.compile_native_catalog()).get(
			"ok", false)))
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})
	var all_technology_ids: PackedStringArray = catalog.technology_ids
	var granted := all_technology_ids if granted_technology_ids.is_empty() \
		else granted_technology_ids
	var country_profile := {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": granted,
	}
	_expect("country runtime configures", bool(ext.configure_country(
		catalog, country_profile, 3, seed).get("ok", false)))
	var technology_indices := PackedInt32Array()
	for index in range(all_technology_ids.size()):
		if granted.has(String(all_technology_ids[index])):
			technology_indices.append(index)
	_expect("one-cell country bootstraps", bool(ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.colonization_test"]),
		"country_names": PackedStringArray(["开拓测试国"]),
		"country_cash": PackedInt64Array([country_cash]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, technology_indices.size()]),
		"technology_indices": technology_indices,
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, PackedByteArray([0, 0, 0])).get("ok", false)))
	var country_handle := int(ext.get_country_cell_summary(0).country_handle)
	var profile: Dictionary = load(
		"res://data/economy/default_economy.tres").to_native_profile()
	profile.family_runtime_mode = "ACTIVE"
	profile.family_milestone_populations = PackedInt64Array([1, 2, 3, 4, 5, 6, 7, 8])
	profile.family_min_founder_people = 20
	profile.family_founding_choice_mode = "AUTO"
	profile.notable_person_runtime_mode = "ACTIVE"
	profile.starvation_death_rate_q32 = 0
	profile.merge(profile_overrides, true)
	var birth_rates: PackedInt64Array = catalog.signature_birth_rate_q32
	if not preserve_birth_rates:
		birth_rates.fill(0)
	catalog.signature_birth_rate_q32 = birth_rates
	if defer_economy:
		return {"ext": ext, "map": map, "country_handle": country_handle,
			"profile": profile}
	_expect("economy runtime configures", bool(ext.configure_economy(
		catalog, profile, 3, seed).get("ok", false)))
	var neighbors := PackedInt32Array()
	neighbors.resize(18)
	neighbors.fill(-1)
	neighbors[0] = 1
	neighbors[9] = 0
	neighbors[6] = 2
	neighbors[15] = 1
	var terrain := PackedByteArray([2, 2, 2])
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 2
	_expect("packed six-neighbor topology configures", bool(
		ext.capture_economy_trade_topology(neighbors, terrain, passable,
			costs, 1).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var forager := signatures.find("forager|default")
	var merchant := signatures.find("merchant|default")
	var building := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	var stock := PackedInt64Array()
	stock.resize(3 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(stock_fill)
	var fixture_good_ids: PackedStringArray = catalog.good_ids
	for stable_id in stock_overrides:
		var good_index := fixture_good_ids.find(String(stable_id))
		if good_index >= 0:
			stock[good_index] = int(stock_overrides[stable_id])
	var building_cells := PackedInt32Array([0])
	var building_types := PackedInt32Array([building])
	var building_owners := PackedInt32Array([forager])
	var building_counts := PackedInt64Array([founder_building_count])
	if anonymous_destination_buildings > 0:
		building_cells.append(2)
		building_types.append(building)
		building_owners.append(forager)
		building_counts.append(anonymous_destination_buildings)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager, merchant]),
		"population": source_population if source_population.size() == 2 \
			else PackedInt64Array([10, 2]),
		"funds": PackedInt64Array([1000000, 1000000]),
		"forced_named_cells": PackedInt32Array([0]),
	}, {
		"stock": stock,
		"building_cells": building_cells,
		"building_type_ids": building_types,
		"building_owner_signature_ids": building_owners,
		"building_counts": building_counts,
		"founder_family_cells": PackedInt32Array([0]),
		"founder_family_building_type_ids": PackedInt32Array([building]),
		"founder_family_owner_signature_ids": PackedInt32Array([forager]),
	})
	_expect("economy and founder family bootstrap", bool(boot.get("ok", false)))
	_expect("AUTO publishes one family and its founder before day zero",
		int(boot.get("founder_family_count", -1)) == 1 and
		int(boot.get("founder_person_count", -1)) == 1)
	if not bool(boot.get("ok", false)):
		print("colonization fixture bootstrap=", boot)
	return {"ext": ext, "map": map, "country_handle": country_handle,
		"neighbors": neighbors, "terrain": terrain,
		"passable": passable, "costs": costs}


func _run_employed_expedition_departure(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260809, 1000000, {},
		PackedStringArray(), 10, 1000000000000)
	var ext: Object = fixture.ext
	var country_handle := int(fixture.country_handle)
	if ext == null or country_handle == 0:
		return
	var initial_population: Dictionary = ext.get_population_cell_snapshot(0)
	var initial_owners: PackedInt64Array = initial_population.get(
		"owner_employed_by_cohort", PackedInt64Array())
	var initial_employees: PackedInt64Array = initial_population.get(
		"employee_employed_by_cohort", PackedInt64Array())
	var initial_employed := 0
	for value in initial_owners:
		initial_employed += int(value)
	for value in initial_employees:
		initial_employed += int(value)
	_expect("employed expedition fixture starts with filled source jobs",
		initial_employed >= 9)
	if initial_employed < 9:
		return
	var families: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	if int(families.get("total", 0)) != 1:
		_expect("employed departure fixture has one founder family", false)
		return
	var family_handle := int((families.family_handles as PackedInt64Array)[0])
	var family_population := int(ext.get_family_snapshot(family_handle).population)
	var request := family_population - 1
	var quotes: Dictionary = ext.get_family_colonization_quotes(
		country_handle, 2, family_handle, 0, 0, 64)
	if int(quotes.get("total", 0)) != 1 or request <= 0:
		_expect("employed departure fixture can quote a large expedition", false)
		print("  employed_departure_quotes=", quotes)
		return
	var token := int((quotes.quote_tokens as PackedInt64Array)[0])
	var start_day := maxi(0, int(ext.get_economy_report().get("current_day", 0)))
	var started: Dictionary = ext.start_family_colonization(country_handle,
		family_handle, 0, 2, request, token, start_day, 8801)
	_expect("large employed departure starts", bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		return
	var remaining: Dictionary = ext.get_population_cell_snapshot(0)
	var populations: PackedInt64Array = remaining.get(
		"populations", PackedInt64Array())
	var owner_jobs: PackedInt64Array = remaining.get(
		"owner_employed_by_cohort", PackedInt64Array())
	var employee_jobs: PackedInt64Array = remaining.get(
		"employee_employed_by_cohort", PackedInt64Array())
	var employment_valid := populations.size() == owner_jobs.size() \
		and populations.size() == employee_jobs.size()
	for index in range(mini(populations.size(), mini(owner_jobs.size(),
			employee_jobs.size()))):
		employment_valid = employment_valid \
			and int(owner_jobs[index]) + int(employee_jobs[index]) \
			<= int(populations[index])
	_expect("departure removes the payload employment from source cohorts",
		employment_valid)
	var next_day := start_day + 1
	var settled := _run_day(ext, next_day)
	var report: Dictionary = ext.get_economy_report()
	_expect("employed departure commits without an invalid ledger",
		bool(settled.get("done", false)) and not bool(report.get("fatal", false))
		and int(report.get("population_error", -1)) == 0)
	# The payload carries its source job lanes. Landing staffs the opening kit
	# from those same cohorts, which once left owner + employee above the
	# cohort population on the destination and faulted the POD ledger export.
	var expedition_handle := int(started.get("expedition_handle", 0))
	var arrival := maxi(int(started.get("arrival_day", next_day + 4)), next_day + 1)
	var landed := _settle_unowned_expedition(ext, country_handle,
		expedition_handle, arrival)
	_expect("employed payload lands", landed)
	if not landed:
		return
	var landed_shape := _employment_shape_valid(ext, 2) \
		and _employment_shape_valid(ext, 0)
	var after_day := maxi(arrival, int(ext.get_economy_report().get("current_day", 0))) + 1
	var reconciled := _run_day(ext, after_day)
	var landed_report: Dictionary = ext.get_economy_report()
	_expect("employed landing keeps job lanes within cohort population",
		landed_shape and _employment_shape_valid(ext, 2)
		and _employment_shape_valid(ext, 0)
		and bool(reconciled.get("done", false))
		and not bool(landed_report.get("fatal", false))
		and int(landed_report.get("population_error", -1)) == 0)
	# The landing epoch froze the target as unowned, so its reconcile idles the
	# kit owners; later epochs rehire them. Every day the cohort owner lanes
	# must agree with the building fills they were derived from.
	var lanes_match := true
	var owner_fills := 0
	for extra in range(6):
		if extra > 0:
			_run_day(ext, after_day + extra)
		var owner_lanes := 0
		for value in ext.get_population_cell_snapshot(2).get(
				"owner_employed_by_cohort", PackedInt64Array()):
			owner_lanes += int(value)
		owner_fills = 0
		for value in ext.get_building_cell_snapshot(2).get(
				"filled_owner", PackedInt64Array()):
			owner_fills += int(value)
		if owner_lanes != owner_fills:
			lanes_match = false
			print("  landed_day+%d owner_lanes=%d owner_fills=%d" % [extra,
				owner_lanes, owner_fills])
	_expect("landed owner lanes follow the building fills they staff",
		lanes_match and owner_fills > 0 and _employment_shape_valid(ext, 2))


func _grow_founder_family(ext: Object, family_handle: int, cell_idx: int,
		extra_people: int, day: int) -> void:
	var branches: Dictionary = ext.get_family_branches(family_handle, 0, 64)
	var handles: PackedInt64Array = branches.get("branch_handles", PackedInt64Array())
	var cells: PackedInt32Array = branches.get("cell_indices", PackedInt32Array())
	var branch_handle := 0
	for i in range(mini(handles.size(), cells.size())):
		if int(cells[i]) == cell_idx and int(handles[i]) != 0:
			branch_handle = int(handles[i])
			break
	if branch_handle == 0:
		_run_day(ext, maxi(0, int(ext.get_economy_report().get("current_day", 0))))
		branches = ext.get_family_branches(family_handle, 0, 64)
		handles = branches.get("branch_handles", PackedInt64Array())
		cells = branches.get("cell_indices", PackedInt32Array())
		for i in range(mini(handles.size(), cells.size())):
			if int(cells[i]) == cell_idx and int(handles[i]) != 0:
				branch_handle = int(handles[i])
				break
	_expect("source branch influence exists for family growth",
		branch_handle != 0)
	if branch_handle == 0:
		return
	var family_before := int(ext.get_family_snapshot(family_handle).population)
	var submitted: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([15]),
		"effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([50]),
		"target_handles": PackedInt64Array([branch_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([-1]),
		"i64_0": PackedInt64Array([extra_people]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("family population reward queues extra source-branch members",
		bool(submitted.get("ok", false)))
	var grown := _run_day(ext, day)
	_expect("extra family members land without breaking conservation",
		bool(grown.get("done", false)) and not bool(grown.get("fatal", false))
		and int(ext.get_family_snapshot(family_handle).population) ==
			family_before + extra_people)


func _has_expedition(ext: Object, country_handle: int, expedition_handle: int) -> bool:
	if expedition_handle == 0:
		return false
	var page: Dictionary = ext.get_family_expeditions(country_handle, 0, 64)
	var handles: PackedInt64Array = page.get("expedition_handles", PackedInt64Array())
	return handles.has(expedition_handle)


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(512):
		report = ext.run_economy_slice({
			"day_index": day,
			"tick_index": day * 1000 + slice,
		})
		if bool(report.get("done", false)):
			return report
	return report


func _save_economy(ext: Object) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_save(65536)
	if not bool(begin.get("ok", false)):
		return begin
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var ended: Dictionary = ext.end_economy_save()
	return {"ok": bool(ended.get("ok", false)),
		"schema": int(begin.get("schema_version", 0)), "chunks": chunks}


func _save_country(ext: Object) -> Dictionary:
	var begin: Dictionary = ext.begin_country_save(65536)
	if not bool(begin.get("ok", false)):
		return begin
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var ended: Dictionary = ext.end_country_save()
	return {"ok": bool(ended.get("ok", false)), "chunks": chunks}


func _restore_country(ext: Object, chunks: Array) -> Dictionary:
	var begin: Dictionary = ext.begin_country_restore()
	if not bool(begin.get("ok", false)):
		return begin
	for chunk in chunks:
		var fed: Dictionary = ext.feed_country_restore_chunk(chunk)
		if not bool(fed.get("ok", false)):
			return fed
	return ext.end_country_restore()


func _restore_economy(ext: Object, chunks: Array) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_restore()
	if not bool(begin.get("ok", false)):
		return begin
	for chunk in chunks:
		var fed: Dictionary = ext.feed_economy_restore_chunk(chunk)
		if not bool(fed.get("ok", false)):
			return fed
	return ext.end_economy_restore()
