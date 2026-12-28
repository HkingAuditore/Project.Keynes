extends SceneTree

const CHECKPOINT_DAYS := [60, 730, 3650]
const DEFAULT_SOAK_DAYS := 3650
const MAX_SLICES_PER_DAY := 2048


class OpeningSnapshotHost extends WorldRuntimeHost:
	var opening: Dictionary = {}

	func _start_runtime_executor() -> void:
		if opening.is_empty() and _generator != null:
			var start: Dictionary = _generator.gameplay_start_report()
			var cell := int(start.get("cell", -1))
			var economy = _generator.get_economy_facade()
			if cell >= 0 and economy != null and economy.is_configured():
				# World ready can arrive while the first settlement owns the read
				# boundary. Capture the actual opening state before starting it.
				var families: Dictionary = economy.family_cell_snapshot(cell, 0, 64)
				opening = {"cell": cell, "committed_day": economy.report().get("last_committed_day", -2),
					"population": economy.population_cell_snapshot(cell),
					"buildings": economy.building_cell_snapshot(cell), "families": families,
					"offers": economy.family_founding_offers(0, 16)}
		super._start_runtime_executor()


var _checks := 0
var _failures := 0
var _annual_last_presented := 0
var _family_sequence := 0
var _family_answered := {}
var _family_decisions_sealed_day := -1
var _family_invites := 0


func _published_soak_read(query: Callable, committed_day: int) -> Dictionary:
	# Ledger completion can precede publication. Do not admit another date
	# or test a family count until the requested view has arrived.
	for _slice in range(MAX_SLICES_PER_DAY):
		var listing: Dictionary = query.call()
		if listing.get("ok", false) and int(listing.get("read_view_day", -1)) == committed_day:
			return listing
		await process_frame
	_expect("published soak read boundary for day %d" % committed_day, false)
	return {}


func _auto_choose_family_offer() -> bool:
	return true


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var config := NewGameConfig.create_default()
	config.country.name = "Starter Soak Nation"
	config.country.foreign_count = _configured_int("PK_STARTER_SETTLEMENT_FOREIGN_COUNT", 3)
	config.base.map_width = _configured_int("PK_STARTER_SETTLEMENT_MAP_WIDTH", 40)
	config.base.map_height = _configured_int("PK_STARTER_SETTLEMENT_MAP_HEIGHT", 28)
	config.base.difficulty = _configured_int("PK_STARTER_SETTLEMENT_DIFFICULTY", WorldDifficulty.DEFAULT)
	print("SOAK_DIFFICULTY=%d" % config.base.difficulty)
	config.base.initial_seed = 20260727
	config.base.num_continents = 2
	config.base.continent_size = 0.9
	config.base.sea_level = 0.42
	config.base.river_count = 8
	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)
	var host := OpeningSnapshotHost.new()
	host.runtime_economy_auto_pod_active = true
	root.add_child(host)
	host.configure(null, null, clock)
	# Match PlayerGame: AUTO is a diagnostic size policy, not the formal path.

	var configured := host.configure_session({"kind": "new_game", "config": config.to_dictionary()})
	_expect("formal starter session configures", bool(configured.get("ok", false)))
	await host.generate_world()
	var generator := host.get_generator()
	var map: MapData = host.current_map()
	_expect("formal starter world generates", map != null)
	if map == null:
		await host.close_world()
		host.free()
		clock.free()
		_finish()
		return
	var start: Dictionary = generator.gameplay_start_report()
	var start_cell := int(start.get("cell", -1))
	if not bool(start.get("ok", false)):
		print("starter bootstrap failure: ", start)
	_expect("formal starter bootstrap succeeds",
		bool(start.get("ok", false)) and start_cell >= 0)
	var player_start: Dictionary = {}
	if (start.get("country_starts", []) as Array).size() > 0:
		player_start = (start.get("country_starts", []) as Array)[0]
	_expect("soak grants gathering and hunting",
		(player_start.get("starter_technology_ids", PackedStringArray()) as PackedStringArray).has(
			"tech.gathering")
		and (player_start.get("starter_technology_ids", PackedStringArray()) as PackedStringArray).has(
			"tech.hunting"))
	if String(player_start.get("regional_route", "")) == "cold_highland":
		_expect("cold soak grants hide scraping",
			(player_start.get("starter_technology_ids", PackedStringArray()) as PackedStringArray).has(
				"tech.hide_scraping")
			and (player_start.get("starter_building_ids", PackedStringArray()) as PackedStringArray).has(
				"hide_scraping_shelter"))
	var economy = generator.get_economy_facade()
	_expect("starter economy is configured", economy != null and economy.is_configured())
	if economy == null or not economy.is_configured() or start_cell < 0:
		await host.close_world()
		host.free()
		clock.free()
		_finish()
		return
	var opening := host.opening
	_expect("opening snapshots belong to the capital before the first settlement",
		opening.get("cell", -1) == start_cell and opening.get("committed_day", -2) == -1)
	var opening_population: Dictionary = opening.get("population", {})
	_expect("starter population begins at exactly 40",
		int(opening_population.get("population", 0)) == 40)
	var opening_buildings: Dictionary = opening.get("buildings", {})
	_expect("opening food lots operate without leftover construction techs",
		_food_lots_operable(opening_buildings,
			player_start.get("starter_building_ids", PackedStringArray())))
	var opening_families: Dictionary = opening.get("families", {})
	var opening_family_handles: PackedInt64Array = opening_families.get(
		"family_handles", PackedInt64Array())
	_expect("no player family before the opening choice",
		bool(opening_families.get("ok", false)) and opening_family_handles.is_empty()
		and int(opening_families.get("total", -1)) == 0)
	var listing: Dictionary = opening.offers
	var offers: Array = listing.get("offers", [])
	var offer: Dictionary = offers[0] if offers.size() == 1 else {}
	_expect("capital offers exactly one open starter choice with three candidates",
		bool(listing.get("ok", false)) and int(listing.get("total", -1)) == 1
		and offer.get("kind") == "STARTER" and offer.get("status") == "OPEN"
		and offer.get("player_choice", false) and offer.get("cell") == start_cell
		and (offer.get("candidates", []) as Array).size() == 3)

	# Drive one semantic day at a time through the formal session. The ordinary
	# host performs input capture, peer service and commit consumption; the test
	# only controls when the next day is submitted so no ledger sample is missed.
	clock.pause(false)
	var soak_days := _configured_soak_days()
	var all_commits_conserved := true
	var all_values_finite := true
	var completed_days := 0
	var pending_opening := -1
	var opening_checks := 0
	var post_audit_days := 0
	var expand := "--expand" in OS.get_cmdline_user_args()
	var colony := -1
	var first_landing := -1
	var next_order_day := 7
	var orders := 0
	var ai_audit: bool = "--audit-ai" in OS.get_cmdline_user_args() and config.country.foreign_count > 0
	var prior_thought := 0
	var peak_families := 0
	var peak_branches := 0
	var peak_effects := 0
	var peak_offers := 0
	for day in range(1, soak_days + 1):
		var report := await _run_day(host, economy, clock, day)
		var committed := bool(report.get("done", false)) \
			and not bool(report.get("fatal", false)) \
			and int(report.get("last_completed_sample_day", -1)) == day
		var conserved := int(report.get("population_error", 1)) == 0 \
			and int(report.get("money_error", 1)) == 0 \
			and int(report.get("goods_error", 1)) == 0
		# A post-VERIFY withdrawal is part of the next opening. Research can
		# change national treasury goods independently between those boundaries.
		if committed:
			var audit: Dictionary = economy.world_ext().get_economy_committed_audit_report()
			if (audit.get("day", -1) != day or audit.get("goods_error", 1) != report.get("goods_error", 1)
					or audit.get("population_error", 1) != report.get("population_error", 1)
					or audit.get("money_error", 1) != report.get("money_error", 1)):
				_expect("detailed and committed ledgers agree on day %d" % day, false)
			if int(report.closing_audit_mismatches) != 0:
				_expect("incremental and full closing ledgers agree on day %d" % day, false)
				break
			if day > 1:
				# The opening prelude may deliver a prior treasury transfer to an
				# expedition and buy the next cargo line in the very same tick.
				# Both legs are independent receipts, not a measured balance delta.
				var into_country := int(report.opening_goods_to_treasury)
				var out_of_country := int(report.opening_goods_from_treasury)
				var materials := int(report.opening_settlement_materials)
				var actual := int(report.opening_goods_stock) - int(report.opening_country_goods)
				var expected := pending_opening - into_country + out_of_country - materials
				if actual != expected or into_country < 0 or out_of_country < 0 or materials < 0:
					print("SOAK_STOCK_ERROR day=%d actual=%d expected=%d prior=%d in=%d out=%d materials=%d" % [
						day, actual, expected, pending_opening, into_country, out_of_country, materials])
					_expect("post-audit stock counted once at day %d opening" % day, false)
					break
				opening_checks += 1
			var late_stock := int(report.get("post_audit_stock_delta", 0))
			if late_stock != 0:
				post_audit_days += 1
			pending_opening = report.closing_goods_stock - report.closing_country_goods + late_stock
		var finite := _variant_is_finite(report)
		all_commits_conserved = all_commits_conserved and committed and conserved
		all_values_finite = all_values_finite and finite
		if not committed or not conserved or not finite:
			push_error("starter soak failed on day %d: fatal=%s reason=%s errors=%s/%s/%s" % [
				day, str(report.get("fatal", false)), str(report.get("fatal_reason", "")),
				str(report.get("population_error", "missing")),
				str(report.get("money_error", "missing")),
				str(report.get("goods_error", "missing"))])
			break
		completed_days = day
		if day == 2:
			# The soak submits the first card before granting day two. The
			# player family and its founder must exist only after settlement.
			var settled := await _published_soak_read(economy.family_founding_offers.bind(0, 16), day)
			_expect("starter offer closed after choice", int(settled.get("total", -1)) == 0)
			var families := await _published_soak_read(economy.family_cell_snapshot.bind(start_cell, 0, 64), day)
			var handles: PackedInt64Array = families.get("family_handles", PackedInt64Array())
			_expect("one starter family after the admitted founder choice",
				_family_answered.has(int(offer.get("offer_id", -1))) and families.get("ok", false)
				and int(families.get("read_view_day", -1)) == day
				and handles.size() == 1 and int(families.get("total", -1)) == 1)
			var people := {}
			if handles.size() == 1:
				people = await _published_soak_read(
					economy.family_notable_people.bind(int(handles[0]), 0, 64), day)
			_expect("starter family has exactly one notable founder",
				people.get("ok", false) and int(people.get("read_view_day", -1)) == day
				and int(people.get("total", -1)) == 1)
		orders += int(report.get("trade_orders_dispatched", 0))
		if expand and day == next_order_day:
			colony = await _send_opening_party(economy, map, start_cell, day)
			_expect("eligible family expedition is admitted", colony >= 0)
		if colony >= 0 and first_landing < 0 and day > next_order_day:
			var branch := await _published_soak_read(economy.family_cell_snapshot.bind(colony, 0, 64), day)
			if branch.get("total", 0) > 0:
				first_landing = day
				var capital_view := await _published_soak_read(economy.market_cell_snapshot.bind(start_cell), day)
				var colony_view := await _published_soak_read(economy.market_cell_snapshot.bind(colony), day)
				var home_branch := await _published_soak_read(economy.family_cell_snapshot.bind(start_cell, 0, 64), day)
				var in_capital_district: bool = colony_view.district_id > 0 and colony_view.district_id == capital_view.district_id
				var national := int(WorldDifficulty.preset(config.base.difficulty).market_scope) \
					== WorldDifficulty.MarketScope.NATIONAL
				var common: bool = national or in_capital_district
				_expect("arrival preserves the family and applies the difficulty market",
					branch.total == 1 and home_branch.family_handles.has(branch.family_handles[0])
					and (capital_view.market_id == colony_view.market_id) == common)
				if in_capital_district:
					_expect("second branch does not take a second slot", colony_view.family_count == 1
						and colony_view.family_remaining == 3 and capital_view.family_count == 1)
				elif colony_view.district_id <= 0:
					_expect("unassigned branch cannot found a new family", colony_view.family_founding_reason == "no_district"
						and colony_view.family_remaining == 0)
				print("SOAK_LANDING day=%d capital=%d target=%d district=%d common=%s" % [day, start_cell, colony, colony_view.district_id, common])
		if ai_audit:
			peak_families = maxi(peak_families, report.get("family_count", 0))
			peak_branches = maxi(peak_branches, report.get("family_branch_count", 0))
			peak_effects = maxi(peak_effects, report.get("family_effect_binding_count", 0))
			peak_offers = maxi(peak_offers, report.get("family_offers_pending", 0))
			if completed_days % 365 == 0 or day == soak_days:
				var ai = generator.get_country_ai_facade()
				var summary: Dictionary = ai.report() if ai != null else {}
				var populations := []
				var seen := {}
				for entry in start.country_starts:
					var cell := int(entry.cell)
					var local := await _published_soak_read(economy.market_cell_snapshot.bind(cell), day)
					var people := await _published_soak_read(economy.population_cell_snapshot.bind(cell), day)
					populations.append(people.get("population", -1))
					_expect("distinct markets and valid difficulty at capital %d" % cell,
						local.get("world_difficulty") == config.base.difficulty and local.get("market_scope") == WorldDifficulty.preset(config.base.difficulty).market_scope
						and not seen.has(local.get("market_id")) and int(people.get("population", 0)) > 0)
					seen[local.get("market_id")] = true
				print("SOAK_AI ", summary, " pop=", populations, " peaks=", [peak_families, peak_branches, peak_effects, peak_offers])
				_expect("foreign governments remain active", summary.get("ok", false) and summary.get("mode") == "ACTIVE"
					and summary.get("controlled") == config.country.foreign_count and summary.get("countries_thought", 0) > prior_thought
					and summary.get("excluded") == 1 and summary.get("committed_day") == day)
				prior_thought = int(summary.get("countries_thought", 0))
		if completed_days % 365 == 0:
			var year_population: Dictionary = await _await_population_snapshot(
				economy, start_cell, "year-%d" % completed_days)
			print("SOAK_YEAR day=%d pop=%s" % [completed_days,
				str(year_population.get("population", "na"))])
		if completed_days in CHECKPOINT_DAYS:
			var population_snapshot: Dictionary = await _await_population_snapshot(
				economy, start_cell, "%d-day" % completed_days)
			var market_snapshot: Dictionary = economy.market_cell_snapshot(start_cell)
			var building_snapshot: Dictionary = economy.building_cell_snapshot(start_cell)
			_expect("%d-day checkpoint reaches an exact committed boundary" % completed_days,
				int(report.get("last_completed_sample_day", -1)) == day)
			_expect("%d-day checkpoint snapshots contain only finite values" % completed_days,
				_variant_is_finite(population_snapshot) \
				and _variant_is_finite(market_snapshot) \
				and _variant_is_finite(building_snapshot))
			_expect("%d-day checkpoint starter population stays above the survival floor" % completed_days,
				not population_snapshot.is_empty()
				and int(population_snapshot.get("population", 0)) >= 20)
	if expand:
		_expect("opening expedition reached a new settlement", first_landing > next_order_day)
		print("SOAK_ORDERS=%d" % orders)
	_expect("every opening after day one includes each confirmed transfer exactly once",
		opening_checks == soak_days - 1)
	_expect("every completed starter settlement day conserves all ledgers",
		completed_days == soak_days and all_commits_conserved)
	_expect("every completed starter settlement day contains only finite values",
		completed_days == soak_days and all_values_finite)
	_expect("starter session closes and releases its executor", bool((await host.close_world()).get("ok", false)))
	host.free()
	clock.free()
	print("SOAK_POST_AUDIT_DAYS=%d" % post_audit_days)
	print("SOAK_FAMILY_TOTAL=%d" % _family_invites)
	_finish()


func _send_opening_party(economy, map: MapData, home: int, day: int) -> int:
	var founding := await _published_soak_read(economy.family_cell_snapshot.bind(home, 0, 64), day)
	var families: PackedInt64Array = founding.get("family_handles", PackedInt64Array())
	if families.is_empty(): return -1
	var origin: Dictionary = economy.world_ext().get_country_cell_summary(home)
	var country := int(origin.get("country_handle", 0))
	if country == 0:
		print("SOAK_NO_ORIGIN ", origin)
		return -1
	for direction in 6:
		var cell := map.neighbor_index(home, direction)
		if cell < 0 or map.is_water_arr[cell] != 0: continue
		var page: Dictionary
		for frame in MAX_SLICES_PER_DAY:
			page = economy.family_colonization_quotes(country, cell, families[0], home, 0, 8)
			if not page.get("pending", false) and not page.get("busy", false): break
			await process_frame
		var tokens: PackedInt64Array = page.get("quote_tokens", PackedInt64Array())
		if tokens.is_empty() or page.get("kind") != "colonize" or page.maximum_populations[0] < 1:
			print("SOAK_NO_QUOTE ", cell, " ", page.get("code"), " ", page.get("reason"), " ", page.get("kind"))
			continue
		if page.family_handles[0] != families[0]: return -1
		var result: Dictionary = economy.start_family_colonization(country, families[0], home, cell,
			1, tokens[0], day + 1, 4123)
		print("SOAK_DISPATCH ", cell, " ", result)
		return cell if result.get("ok", false) else -1
	return -1


func _configured_soak_days() -> int:
	var value := OS.get_environment("PK_STARTER_SETTLEMENT_SOAK_DAYS").strip_edges()
	return maxi(1, int(value)) if value.is_valid_int() else DEFAULT_SOAK_DAYS


func _configured_int(name: String, fallback: int) -> int:
	var value := OS.get_environment(name).strip_edges()
	return int(value) if value.is_valid_int() else fallback


## 无头会话没有年报 UI，年界会一直挂着 annual_report_commit_barrier。
## 同一份年报只确认一次，避免重复提交。
func _dismiss_annual_reports(host, day: int) -> void:
	if not host.has_method("annual_report_status"):
		return
	var status: Dictionary = host.annual_report_status()
	if not bool(status.get("ok", false)):
		return
	var report_id := int(status.get("ready_report_id", 0))
	if report_id <= 0 or report_id == _annual_last_presented:
		return
	_annual_last_presented = report_id
	var result: Dictionary = host.mark_annual_report_presented(report_id)
	print("SOAK_ANNUAL day=%d id=%d presented=%s reward_pending=%s" % [
		day, report_id, str(result.get("ok", false)),
		str(status.get("reward_pending", "na"))])


## 读视图可能正好压在边界上，population_cell_snapshot 会回 economy_busy_retry。
## 逐帧重试到拿到真快照为止；连续拿不到才算失败（不跳过、不放宽）。
func _await_population_snapshot(economy, cell: int, label: String) -> Dictionary:
	var last: Dictionary = {}
	for _attempt in range(MAX_SLICES_PER_DAY):
		var snapshot: Dictionary = economy.population_cell_snapshot(cell)
		if snapshot.has("population") and bool(snapshot.get("ok", true)):
			return snapshot
		last = snapshot
		await process_frame
	print("soak snapshot unavailable %s code=%s reason=%s read_view_pending=%s" % [
		label, str(last.get("code", "")), str(last.get("reason", "")),
		str(last.get("read_view_pending", ""))])
	return {}


## Seal decisions from the previous published day before admitting the next date.
## Polling in-flight slices made the same seed submit its first choice on day 1 or 2.
func _answer_family_offers(economy, day: int) -> void:
	if day <= 1 or _family_decisions_sealed_day == day: return
	var ext = economy.world_ext()
	if ext == null or not ext.has_method("get_family_founding_offers"):
		return
	var listing := await _published_soak_read(ext.get_family_founding_offers.bind(0, 16), day - 1)
	if listing.is_empty(): return
	_family_decisions_sealed_day = day
	if not _auto_choose_family_offer():
		return
	for row in listing.get("offers", []):
		var offer: Dictionary = row
		if String(offer.get("status", "")) != "OPEN":
			continue
		if not bool(offer.get("player_choice", false)):
			continue
		var offer_id := int(offer.get("offer_id", 0))
		if offer_id <= 0 or _family_answered.has(offer_id):
			continue
		var generation := int(offer.get("generation", 0))
		var candidates: Array = offer.get("candidates", [])
		if generation <= 0 or candidates.is_empty():
			push_error("starter soak family offer unexpected: %s" % str(offer))
			return
		var choice_index := 0
		_family_sequence += 1
		var reply: Dictionary = ext.submit_family_founding_choice(
			offer_id, generation, choice_index, day, _family_sequence)
		if bool(reply.get("ok", false)):
			_expect("family choice admitted on requested day %d, got %d" % [day, int(reply.get("effective_day", -1))],
				int(reply.get("effective_day", -1)) == day)
		if not bool(reply.get("ok", false)):
			_expect("founding response refused at day %d: %s" % [day, str(reply)], false)
			return
		_family_answered[offer_id] = true
		_family_invites += 1
		print("SOAK_FAMILY day=%d offer_id=%d generation=%d choice_index=%d candidates=%d" % [
			day, offer_id, generation, choice_index, candidates.size()])


func _run_day(host: WorldRuntimeHost, economy, clock: WorldClock, day: int) -> Dictionary:
	var generator := host.get_generator()
	if day > 1:
		await _answer_family_offers(economy, day)
	clock.current_day = float(day + 1)
	# Same headless driver as headless_perf_record: exercise the daily runtime
	# without opening annual-report UI, whose year-end catchup can submit extra
	# days before the test reads this day's ledger.
	host._admit_runtime_calendar(day + 1)
	host.finish_daily_tick(0.0, {})
	for _slice in range(MAX_SLICES_PER_DAY):
		host._process(0.0)
		if _slice % 64 == 0:
			_dismiss_annual_reports(host, day)
		var runtime: Dictionary = generator.get_runtime_thread_report()
		if String(runtime.get("simulation_host_state", "")) == "FAULTED":
			return {"fatal": true, "fatal_reason": runtime.get("fault_code", "worker_fault")}
		if int(runtime.get("simulation_committed_day", -1)) >= day:
			var report: Dictionary = economy.world_ext().get_economy_report()
			if bool(report.get("fatal", false)):
				return report
			if not bool(report.get("report_boundary_pending", false)) \
					and int(report.get("last_completed_sample_day", -1)) == day:
				# A state snapshot has no `done` flag. Supply it only after the
				# executor and this ledger both publish the requested exact day.
				report["done"] = true
				return report
		await process_frame
	print("starter soak drain stuck day=%d runtime=%s economy=%s" % [
		day, generator.get_runtime_thread_report(), economy.world_ext().get_economy_report()])
	return {"fatal": true, "fatal_reason": "starter_soak_slice_limit"}


func _variant_is_finite(value) -> bool:
	match typeof(value):
		TYPE_FLOAT:
			return is_finite(float(value))
		TYPE_DICTIONARY:
			for entry in (value as Dictionary).values():
				if not _variant_is_finite(entry):
					return false
		TYPE_ARRAY:
			for entry in value as Array:
				if not _variant_is_finite(entry):
					return false
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			for entry in value:
				if not is_finite(float(entry)):
					return false
	return true


func _food_lots_operable(snapshot: Dictionary, route_buildings: PackedStringArray) -> bool:
	if not route_buildings.has("gathering_ground"):
		return false
	for building_id in ["gathering_ground", "stone_age_hunting_camp"]:
		if not route_buildings.has(building_id):
			continue
		var ids: PackedStringArray = snapshot.get("building_type_ids", PackedStringArray())
		var available = snapshot.get("building_technology_available", PackedByteArray())
		var type_index := ids.find(building_id)
		if type_index < 0 or type_index >= available.size() or int(available[type_index]) == 0:
			return false
		var group_types: PackedInt32Array = snapshot.get("group_type_ids", PackedInt32Array())
		var filled: PackedInt64Array = snapshot.get("filled_owner", PackedInt64Array())
		var fill := 0
		for group in range(mini(group_types.size(), filled.size())):
			if int(group_types[group]) == type_index:
				fill += int(filled[group])
		if fill <= 0:
			return false
	return true


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _finish() -> void:
	print("starter settlement soak: %d checks, %d failures" % [_checks, _failures])
	# Release the fixture's local facades and completed coroutine frames before
	# SceneTree tears down ObjectDB. Real leaked owners still fail the outer gate.
	call_deferred("quit", 0 if _failures == 0 else 1)
