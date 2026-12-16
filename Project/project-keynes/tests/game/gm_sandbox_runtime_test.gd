extends "res://tests/runtime/golden_day_hash_test.gd"

## End-to-end ACTIVE worker runtime test for expanded GM sandbox capabilities:
## - Worker-safe GM economy ingress (`queue_gm_economy_commands`) & refused bad inputs (Rule 6)
## - Treasury cash (player + foreign AI), treasury goods, era procurement fill, local market stock
## - Direct era switch with preceding-era regular technologies (including >64 tech batch)
## - Direct settlement tier / population adjustment (wilderness -> tier 4 -> tier 6 -> tier 2 -> 0)
## - Local civil & state building add/demolish/set
## - Exact conservation audits (`population_error == 0`, `money_error == 0`, `goods_error == 0`, `fatal == false`)

const EraCatalog = preload("res://scripts/era/era_advancement_catalog.gd")
const CountryMapQueryScript = preload("res://scripts/ui/country_map_query.gd")
const FLAG_MILESTONE := 2


func _auto_choose_family_offer() -> bool:
	return false


func _advance_one_day(host: WorldRuntimeHost, economy, clock: WorldClock, day: int) -> Dictionary:
	var report := await _run_day(host, economy, clock, day)
	_expect("day %d completed without fatal" % day,
		bool(report.get("done", false)) and not bool(report.get("fatal", false)))
	var ready := await _wait_golden_read_boundary(host, economy, day)
	_expect("day %d read boundary ready" % day, ready)
	for _slice in range(MAX_SLICES_PER_DAY):
		host._process(0.0)
		if host._runtime_commit_day == day:
			break
		await process_frame
	_expect("day %d host commit synced" % day, host._runtime_commit_day == day)
	var eco_rep: Dictionary = economy.report()
	_expect("day %d zero conservation errors" % day,
		not bool(eco_rep.get("fatal", false))
		and int(eco_rep.get("population_error", -1)) == 0
		and int(eco_rep.get("money_error", -1)) == 0
		and int(eco_rep.get("goods_error", -1)) == 0)
	return eco_rep


func _wait_population_summary(economy, cell_idx: int, min_day: int = 0) -> Dictionary:
	var out := {}
	for _i in range(60):
		out = economy.population_cell_summary(cell_idx)
		if bool(out.get("ok", false)) and not bool(out.get("read_view_pending", false)) \
				and int(out.get("read_view_day", min_day)) >= min_day:
			return out
		await process_frame
	return out


func _wait_market_snapshot(economy, cell_idx: int, min_day: int = 0) -> Dictionary:
	var out := {}
	for _i in range(60):
		out = economy.market_cell_snapshot(cell_idx)
		if bool(out.get("ok", false)) and not bool(out.get("read_view_pending", false)) \
				and int(out.get("read_view_day", min_day)) >= min_day:
			return out
		await process_frame
	return out


func _wait_building_snapshot(economy, cell_idx: int, min_day: int = 0) -> Dictionary:
	var out := {}
	for _i in range(60):
		out = economy.building_cell_snapshot(cell_idx)
		if bool(out.get("ok", false)) and not bool(out.get("read_view_pending", false)) \
				and int(out.get("read_view_day", min_day)) >= min_day:
			return out
		await process_frame
	return out


func _building_count_in_snapshot(snap: Dictionary, building_id: String) -> int:
	var ids: PackedStringArray = snap.get("building_type_ids", PackedStringArray())
	var counts: PackedInt64Array = snap.get("building_counts_by_type",
		snap.get("building_counts", PackedInt64Array()))
	var total := 0
	for i in range(mini(ids.size(), counts.size())):
		if String(ids[i]) == building_id:
			total += int(counts[i])
	return total


func _good_qty_in_treasury(country, handle: int, good_id: String) -> int:
	var tr: Dictionary = country.treasury_snapshot(handle)
	var ids: PackedStringArray = tr.get("good_ids", PackedStringArray())
	var qtys: PackedInt64Array = tr.get("quantities", PackedInt64Array())
	var idx := ids.find(good_id)
	return int(qtys[idx]) if idx >= 0 and idx < qtys.size() else 0


func _good_qty_in_market(snap: Dictionary, good_id: String) -> int:
	var ids: PackedStringArray = snap.get("good_ids", PackedStringArray())
	var stock: PackedInt64Array = snap.get("stock", PackedInt64Array())
	var idx := ids.find(good_id)
	return int(stock[idx]) if idx >= 0 and idx < stock.size() else 0


func _run() -> void:
	var config := NewGameConfig.create_default()
	config.country.name = "GM Sandbox Empire"
	config.country.foreign_count = 2
	config.base.map_width = 40
	config.base.map_height = 28
	config.base.initial_seed = 20261216
	config.base.num_continents = 2
	config.base.continent_size = 0.9
	config.base.sea_level = 0.42
	config.base.river_count = 8

	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)

	var host := WorldRuntimeHost.new()
	host.runtime_economy_auto_pod_active = true
	root.add_child(host)
	host.configure(null, null, clock)
	_expect("sandbox session configures",
		bool(host.configure_session({"kind": "new_game", "config": config.to_dictionary()}).get("ok", false)))
	await host.generate_world()

	var generator := host.get_generator()
	_expect("generator ready", generator != null)
	if generator == null:
		_finish()
		return
	var economy = generator.get_economy_facade()
	var country = generator.get_country_facade()
	var world_ext: Object = economy.world_ext()
	var start: Dictionary = generator.gameplay_start_report()
	var start_cell := int(start.get("cell", -1))
	_expect("populated starter cell exists", bool(start.get("ok", false)) and start_cell >= 0)

	# Day 1 settles initial ACTIVE worker boundary.
	clock.pause(false)
	var day := 1
	await _advance_one_day(host, economy, clock, day)

	# 1. Confirm shipping ACTIVE worker mode rejects legacy submit_economy_commands.
	var legacy_probe: Dictionary = world_ext.submit_economy_commands({
		"opcodes": PackedInt32Array([2]), "effective_days": PackedInt64Array([2]),
		"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([1]),
		"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([1]), "i64_1": PackedInt64Array([0]),
	})
	_expect("legacy submit_economy_commands fail-closed in ACTIVE worker mode",
		not bool(legacy_probe.get("ok", true))
		and String(legacy_probe.get("reason", "")) == "economy_legacy_ingress_disabled")

	# 2. Rule 6: Test refused bad inputs at C++ GM ingress and GDScript command validators.
	_test_refused_inputs(host, world_ext)

	# Locate player country, a second foreign country, a land wilderness cell, and a water cell.
	var map := host.get_current_map()
	var owners := CountryMapQueryScript.owner_map(generator, {}, map)
	var first_cells := CountryMapQueryScript.first_cell_by_slot(owners)
	var player_handle := int(country.cell_summary(start_cell).get("country_handle", 0))
	var foreign_handle := 0
	for slot in CountryMapQueryScript.occupied_slots(owners):
		var h := CountryMapQueryScript.handle_for_slot(owners, slot, country, {}, first_cells)
		if h != 0 and h != player_handle:
			foreign_handle = h
			break
	_expect("resolved player and foreign countries", player_handle != 0 and foreign_handle != 0)

	var wilderness_cell := -1
	var water_cell := -1
	for c in range(map.cell_count()):
		var is_w := int(map.is_water_arr[c]) != 0 if map.get("is_water_arr") is PackedByteArray else false
		if is_w:
			if water_cell < 0:
				water_cell = c
			continue
		if c == start_cell:
			continue
		var ps := await _wait_population_summary(economy, c, day)
		if int(ps.get("population", -1)) == 0 and wilderness_cell < 0:
			wilderness_cell = c
		if wilderness_cell >= 0 and water_cell >= 0:
			break
	_expect("located wilderness land cell and water cell", wilderness_cell >= 0 and water_cell >= 0)

	# Select starter cell on host and verify capabilities & sandbox snapshot.
	host.set("_selected_cell", map.cell_at(start_cell))
	var caps: Dictionary = host.get_gm_capabilities()
	var sandbox_cat: Dictionary = caps.get("sandbox_catalog", {})
	_expect("sandbox catalog exposes 11 eras and 8 tiers",
		(sandbox_cat.get("eras", []) as Array).size() == 11
		and (sandbox_cat.get("settlement_tiers", []) as Array).size() == 8
		and not (sandbox_cat.get("goods", []) as Array).is_empty()
		and not (sandbox_cat.get("buildings", []) as Array).is_empty())
	var s_snap: Dictionary = host.get_gm_snapshot("sandbox", {})
	_expect("sandbox snapshot lists active countries and selected cell",
		bool(s_snap.get("ok", false))
		and ((s_snap.get("data", {}) as Dictionary).get("countries", []) as Array).size() >= 2
		and int(((s_snap.get("data", {}) as Dictionary).get("selected_cell", {}) as Dictionary).get("index", -1)) == start_cell)

	# 3. Treasury cash tests (legacy mint_to_treasury + treasury_cash delta/set on player + foreign).
	var cash_p_before := int(country.snapshot(player_handle).get("cash", 0))
	var cash_f_before := int(country.snapshot(foreign_handle).get("cash", 0))
	_expect("legacy economy.mint_to_treasury accepted in ACTIVE mode",
		bool(host.execute_gm_command("economy.mint_to_treasury", {"amount": 5000.0}).get("ok", false)))
	_expect("treasury_cash delta on foreign country accepted",
		bool(host.execute_gm_command("economy.treasury_cash", {
			"country_handle": foreign_handle, "amount": 25000.0, "mode": "delta"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var cash_p_after_mint := int(country.snapshot(player_handle).get("cash", 0))
	var cash_f_after_mint := int(country.snapshot(foreign_handle).get("cash", 0))
	_expect("player treasury increased by ~5000", cash_p_after_mint > cash_p_before + 4000 * 10000)
	_expect("foreign treasury increased by ~25000", cash_f_after_mint > cash_f_before + 20000 * 10000)

	# Set player treasury cash to exact 77777 and zero foreign treasury cash.
	_expect("treasury_cash set exact accepted",
		bool(host.execute_gm_command("economy.treasury_cash", {
			"country_handle": player_handle, "amount": 77777.0, "mode": "set"}).get("ok", false)))
	_expect("treasury_cash set zero on foreign accepted",
		bool(host.execute_gm_command("economy.treasury_cash", {
			"country_handle": foreign_handle, "amount": 0.0, "mode": "set"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var cash_p_after_set := int(country.snapshot(player_handle).get("cash", 0))
	var cash_f_after_set := int(country.snapshot(foreign_handle).get("cash", 0))
	# LEDGER_APPLY runs before BUILDING_PRODUCTION / HOUSEHOLD_MARKET, so end-of-day
	# cash equals the exact GM target plus that single day's natural tax receipts (<50 cash).
	_expect("player treasury set to 77777 + same-day tax (actual=%d)" % cash_p_after_set,
		cash_p_after_set >= 77777 * 10000 and cash_p_after_set - 77777 * 10000 < 50 * 10000)
	_expect("foreign treasury zeroed + same-day tax (actual=%d)" % cash_f_after_set,
		cash_f_after_set >= 0 and cash_f_after_set < 50 * 10000)

	# 4. Treasury goods + era procurement fill + local market stock.
	_expect("treasury_good set logs=300 accepted",
		bool(host.execute_gm_command("economy.treasury_good", {
			"country_handle": player_handle, "good_id": "logs", "quantity": 300.0, "mode": "set"}).get("ok", false)))
	_expect("market_stock delta +500 on starter cell accepted",
		bool(host.execute_gm_command("economy.market_stock", {
			"cell": start_cell, "good_id": "logs", "quantity": 500.0, "mode": "delta"}).get("ok", false)))
	# Soft refusal check: adding market stock to merchant-less wilderness must not fault.
	_expect("market_stock on wilderness queued for soft-reject",
		bool(host.execute_gm_command("economy.market_stock", {
			"cell": wilderness_cell, "good_id": "logs", "quantity": 100.0, "mode": "delta"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	_expect("player treasury has 300 logs", _good_qty_in_treasury(country, player_handle, "logs") == 300 * 1000)
	var m_snap := await _wait_market_snapshot(economy, start_cell, day)
	_expect("starter cell market stock increased for logs", _good_qty_in_market(m_snap, "logs") >= 400 * 1000)
	var wm_snap := await _wait_market_snapshot(economy, wilderness_cell, day)
	_expect("wilderness market remained empty without fault", _good_qty_in_market(wm_snap, "logs") == 0)

	# Fill era procurement basket deficit, also test downward set on treasury good & negative cash delta.
	_expect("treasury_good set downward logs=120 accepted",
		bool(host.execute_gm_command("economy.treasury_good", {
			"country_handle": player_handle, "good_id": "logs", "quantity": 120.0, "mode": "set"}).get("ok", false)))
	_expect("treasury_cash negative delta -10000 accepted",
		bool(host.execute_gm_command("economy.treasury_cash", {
			"country_handle": player_handle, "amount": -10000.0, "mode": "delta"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	_expect("player treasury logs reduced to exact 120", _good_qty_in_treasury(country, player_handle, "logs") == 120 * 1000)
	var cash_p_after_deduct := int(country.snapshot(player_handle).get("cash", 0))
	_expect("player treasury cash decreased by ~10000",
		cash_p_after_deduct < cash_p_after_set - 9000 * 10000)

	_expect("fill_era_procurement accepted",
		bool(host.execute_gm_command("economy.fill_era_procurement", {
			"country_handle": player_handle}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	_expect("fill_era_procurement stocked logs in treasury",
		_good_qty_in_treasury(country, player_handle, "logs") >= 2000 * 1000)

	# 5. Direct Era Switch to Era 6 (蒸汽时代) with all preceding-era regular techs!
	var era_res: Dictionary = host.execute_gm_command("country.set_era", {
		"country_handle": player_handle, "era": 6, "include_current_era": "false"})
	_expect("country.set_era to era 6 accepted", bool(era_res.get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var p_snap_era6: Dictionary = country.snapshot(player_handle)
	var completed_era6: PackedStringArray = p_snap_era6.get("technology_ids", PackedStringArray())
	var milestones_ok := true
	for e in range(0, 7):
		if not completed_era6.has(String(EraCatalog.milestone_id(e))):
			milestones_ok = false
			break
	_expect("all milestones 0..6 completed", milestones_ok)
	var cat: Dictionary = country.native_catalog()
	var t_ids: PackedStringArray = cat.get("technology_ids", PackedStringArray())
	var t_eras: PackedStringArray = cat.get("technology_era_ids", PackedStringArray())
	var t_flags: PackedInt32Array = cat.get("technology_flags", PackedInt32Array())
	var era_order: PackedStringArray = cat.get("technology_era_ids_ordered", PackedStringArray())
	var missing_preceding := 0
	var unexpected_era6_regular := 0
	for i in range(mini(t_ids.size(), mini(t_eras.size(), t_flags.size()))):
		if (int(t_flags[i]) & FLAG_MILESTONE) != 0:
			continue
		var tid := String(t_ids[i])
		if tid.begins_with("app."):
			continue
		var rank := era_order.find(String(t_eras[i]))
		if rank >= 0 and rank < 6:
			if not completed_era6.has(tid):
				missing_preceding += 1
		elif rank == 6:
			if completed_era6.has(tid):
				unexpected_era6_regular += 1
	_expect("all regular technologies of eras 0..5 unlocked (missing=%d)" % missing_preceding,
		missing_preceding == 0)
	_expect("era 6 regular technologies not prematurely unlocked (count=%d)" % unexpected_era6_regular,
		unexpected_era6_regular == 0)
	var downgrade_res: Dictionary = host.execute_gm_command("country.set_era", {
		"country_handle": player_handle, "era": 2})
	_expect("era downgrade explicitly refused",
		not bool(downgrade_res.get("ok", true))
		and String(downgrade_res.get("code", "")) == "era_downgrade_not_supported")

	# 6. Direct settlement tier & population adjustment + water cell soft refusal.
	_expect("water cell tier command queued for soft-reject",
		bool(host.execute_gm_command("economy.set_settlement_tier", {
			"cell": water_cell, "tier": 3}).get("ok", false)))
	_expect("wilderness cell set to tier 4 (县城) accepted",
		bool(host.execute_gm_command("economy.set_settlement_tier", {
			"cell": wilderness_cell, "tier": 4}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var water_sum := await _wait_population_summary(economy, water_cell, day)
	_expect("water cell remained empty without fault", int(water_sum.get("population", -1)) == 0)
	var city_sum := await _wait_population_summary(economy, wilderness_cell, day)
	_expect("wilderness promoted to tier 4 with >=2500 pop and settlement name",
		int(city_sum.get("prosperity_tier", -1)) == 4
		and int(city_sum.get("population", 0)) >= 2500
		and not String(city_sum.get("settlement_name", "")).is_empty())

	# Scale up to tier 6 (都市), then down to tier 2 (乡村), then down to tier 0 (无人区).
	_expect("promote cell to tier 6 accepted",
		bool(host.execute_gm_command("economy.set_settlement_tier", {
			"cell": wilderness_cell, "tier": 6}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	city_sum = await _wait_population_summary(economy, wilderness_cell, day)
	_expect("cell reached tier 6 (都市)", int(city_sum.get("prosperity_tier", -1)) == 6)

	_expect("demote cell to tier 2 accepted",
		bool(host.execute_gm_command("economy.set_settlement_tier", {
			"cell": wilderness_cell, "tier": 2}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	city_sum = await _wait_population_summary(economy, wilderness_cell, day)
	_expect("cell demoted to tier 2 (乡村)", int(city_sum.get("prosperity_tier", -1)) == 2)

	_expect("demote cell to tier 0 (无人区) accepted",
		bool(host.execute_gm_command("economy.set_settlement_tier", {
			"cell": wilderness_cell, "tier": 0}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	city_sum = await _wait_population_summary(economy, wilderness_cell, day)
	_expect("cell returned to tier 0 with 0 pop",
		int(city_sum.get("prosperity_tier", -1)) == 0 and int(city_sum.get("population", -1)) == 0)

	# Direct population delta & set on starter cell.
	var starter_before := int((await _wait_population_summary(economy, start_cell, day)).get("population", 0))
	_expect("cell population delta +1000 accepted",
		bool(host.execute_gm_command("economy.set_cell_population", {
			"cell": start_cell, "amount": 1000, "mode": "delta"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var starter_after := int((await _wait_population_summary(economy, start_cell, day)).get("population", 0))
	_expect("starter cell population grew by ~1000", starter_after >= starter_before + 900)

	# 7. Local buildings: add, demolish, set for both civil and state buildings.
	var eco_cat: Dictionary = economy.native_catalog()
	var b_ids: PackedStringArray = eco_cat.get("building_type_ids", PackedStringArray())
	var b_kinds: PackedInt32Array = eco_cat.get("building_kinds", PackedInt32Array())
	var civil_bid := ""
	var state_bid := ""
	for i in range(mini(b_ids.size(), b_kinds.size())):
		if int(b_kinds[i]) != 3 and civil_bid.is_empty():
			civil_bid = String(b_ids[i])
		elif int(b_kinds[i]) == 3 and state_bid.is_empty():
			state_bid = String(b_ids[i])
		if not civil_bid.is_empty() and not state_bid.is_empty():
			break
	_expect("found civil and state building types in catalog",
		not civil_bid.is_empty() and not state_bid.is_empty())

	var b_before := await _wait_building_snapshot(economy, start_cell, day)
	var civil_base := _building_count_in_snapshot(b_before, civil_bid)
	var state_base := _building_count_in_snapshot(b_before, state_bid)
	_expect("adjust_building add +3 civil accepted",
		bool(host.execute_gm_command("economy.adjust_building", {
			"cell": start_cell, "building_id": civil_bid, "count": 3, "mode": "delta"}).get("ok", false)))
	_expect("adjust_building add +2 state accepted",
		bool(host.execute_gm_command("economy.adjust_building", {
			"cell": start_cell, "building_id": state_bid, "count": 2, "mode": "delta"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var b_added := await _wait_building_snapshot(economy, start_cell, day)
	_expect("civil building count increased by 3",
		_building_count_in_snapshot(b_added, civil_bid) >= civil_base + 3)
	_expect("state building count increased by 2",
		_building_count_in_snapshot(b_added, state_bid) == state_base + 2)
	var s_snap_bldg: Dictionary = host.get_gm_snapshot("sandbox", {})
	var ui_bldgs: Array = ((s_snap_bldg.get("data", {}) as Dictionary).get("selected_cell", {}) as Dictionary).get("buildings", [])
	var saw_state_in_ui := false
	for brow in ui_bldgs:
		if String((brow as Dictionary).get("id", "")) == state_bid and int((brow as Dictionary).get("count", 0)) == state_base + 2:
			saw_state_in_ui = true
			break
	_expect("sandbox snapshot reports newly placed state building on selected cell", saw_state_in_ui)

	_expect("adjust_building demolish -1 state accepted",
		bool(host.execute_gm_command("economy.adjust_building", {
			"cell": start_cell, "building_id": state_bid, "count": -1, "mode": "delta"}).get("ok", false)))
	_expect("adjust_building set civil=1 accepted",
		bool(host.execute_gm_command("economy.adjust_building", {
			"cell": start_cell, "building_id": civil_bid, "count": 1, "mode": "set"}).get("ok", false)))
	day += 1
	await _advance_one_day(host, economy, clock, day)
	var b_after := await _wait_building_snapshot(economy, start_cell, day)
	_expect("state building demolished to base+1",
		_building_count_in_snapshot(b_after, state_bid) == state_base + 1)
	_expect("civil building set to 1",
		_building_count_in_snapshot(b_after, civil_bid) == 1)

	# Advance 2 more quiet days to verify long-term stability & zero conservation drift.
	for _extra in range(2):
		day += 1
		await _advance_one_day(host, economy, clock, day)

	# 8. Verify PKSV save capture succeeds cleanly after all GM mutations.
	var saves := root.get_node_or_null("GameSave")
	if saves != null:
		var prev_repo = saves._repository
		var folder := "user://gm_sandbox_save_%d" % OS.get_process_id()
		root.get_node("GameFlow").set_session({"new_game_config": config.to_dictionary()})
		saves._repository = preload("res://scripts/game/save_repository.gd").new(folder)
		saves.bind_runtime(host, clock, null)
		saves._autosave_enabled = false
		clock.pause(true)
		var saved: Dictionary = await saves.request_manual_save("manual_1")
		_expect("PKSV save after GM sandbox mutations succeeded", bool(saved.get("ok", false)))
		var loaded: Dictionary = saves._repository.load_slot("manual_1")
		_expect("PKSV save container loads cleanly with ecp2 + country sections",
			bool(loaded.get("ok", false))
			and (loaded.get("section_bytes", {}) as Dictionary).has("ecp2"))
		saves.bind_runtime(null, null, null)
		saves._repository = prev_repo
		var abs_folder := ProjectSettings.globalize_path(folder)
		if DirAccess.dir_exists_absolute(abs_folder):
			for fname in DirAccess.get_files_at(folder):
				DirAccess.remove_absolute(abs_folder.path_join(fname))
			DirAccess.remove_absolute(abs_folder)

	_expect("close sandbox world cleanly", bool((await host.close_world()).get("ok", false)))
	host.free()
	clock.free()
	_finish()


func _test_refused_inputs(host: WorldRuntimeHost, world_ext: Object) -> void:
	# C++ ingress refusals (Rule 6).
	var empty_res: Dictionary = world_ext.queue_gm_economy_commands({
		"opcodes": PackedInt32Array(), "effective_days": PackedInt64Array(),
		"sequences": PackedInt64Array(), "target_handles": PackedInt64Array(),
		"i32_0": PackedInt32Array(), "i32_1": PackedInt32Array(),
		"i64_0": PackedInt64Array(), "i64_1": PackedInt64Array(),
	})
	_expect("C++ refuses empty GM batch",
		not bool(empty_res.get("ok", true)) and String(empty_res.get("reason", "")) == "gm_command_batch_empty")

	var mismatch_res: Dictionary = world_ext.queue_gm_economy_commands({
		"opcodes": PackedInt32Array([42]), "effective_days": PackedInt64Array([1, 2]),
		"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([1]),
		"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([1]), "i64_1": PackedInt64Array([0]),
	})
	_expect("C++ refuses mismatched GM batch",
		not bool(mismatch_res.get("ok", true))
		and String(mismatch_res.get("reason", "")) == "command_batch_size_mismatch")

	for bad_op in [1, 20, 30, 999]:
		var bad_op_res: Dictionary = world_ext.queue_gm_economy_commands({
			"opcodes": PackedInt32Array([bad_op]), "effective_days": PackedInt64Array([2]),
			"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([1]),
			"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([0]),
			"i64_0": PackedInt64Array([1]), "i64_1": PackedInt64Array([0]),
		})
		_expect("C++ refuses disallowed opcode %d" % bad_op,
			not bool(bad_op_res.get("ok", true))
			and String(bad_op_res.get("reason", "")) == "gm_command_opcode_not_allowed")

	var neg_set_cash: Dictionary = world_ext.queue_gm_economy_commands({
		"opcodes": PackedInt32Array([42]), "effective_days": PackedInt64Array([2]),
		"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([1]),
		"i32_0": PackedInt32Array([1]), "i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([-10]), "i64_1": PackedInt64Array([0]),
	})
	_expect("C++ refuses negative set treasury cash", not bool(neg_set_cash.get("ok", true)))

	var bad_pop_mode: Dictionary = world_ext.queue_gm_economy_commands({
		"opcodes": PackedInt32Array([45]), "effective_days": PackedInt64Array([2]),
		"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([0]),
		"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([9]),
		"i64_0": PackedInt64Array([100]), "i64_1": PackedInt64Array([0]),
	})
	_expect("C++ refuses invalid population mode", not bool(bad_pop_mode.get("ok", true)))

	var neg_set_bldg: Dictionary = world_ext.queue_gm_economy_commands({
		"opcodes": PackedInt32Array([46]), "effective_days": PackedInt64Array([2]),
		"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([0]),
		"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([-1]), "i64_1": PackedInt64Array([1]),
	})
	_expect("C++ refuses negative set building count", not bool(neg_set_bldg.get("ok", true)))

	# GDScript command validator refusals.
	_expect("host refuses era -1",
		not bool(host.execute_gm_command("country.set_era", {"era": -1}).get("ok", true)))
	_expect("host refuses era 11",
		not bool(host.execute_gm_command("country.set_era", {"era": 11}).get("ok", true)))
	_expect("host refuses tier -1",
		not bool(host.execute_gm_command("economy.set_settlement_tier", {"tier": -1}).get("ok", true)))
	_expect("host refuses tier 8",
		not bool(host.execute_gm_command("economy.set_settlement_tier", {"tier": 8}).get("ok", true)))
	_expect("host refuses invalid treasury_cash mode",
		not bool(host.execute_gm_command("economy.treasury_cash", {"amount": 100, "mode": "bogus"}).get("ok", true)))
	_expect("host refuses negative set treasury_cash",
		not bool(host.execute_gm_command("economy.treasury_cash", {"amount": -5, "mode": "set"}).get("ok", true)))
	_expect("host refuses unknown good_id",
		not bool(host.execute_gm_command("economy.treasury_good", {
			"good_id": "nonexistent_good", "quantity": 10}).get("ok", true)))
	_expect("host refuses unknown building_id",
		not bool(host.execute_gm_command("economy.adjust_building", {
			"building_id": "nonexistent_building", "count": 1}).get("ok", true)))
	_expect("host refuses negative set cell population",
		not bool(host.execute_gm_command("economy.set_cell_population", {
			"cell": 0, "amount": -5, "mode": "set"}).get("ok", true)))
