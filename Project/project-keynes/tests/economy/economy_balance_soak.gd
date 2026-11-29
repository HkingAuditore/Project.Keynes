extends SceneTree

## Formal-start balance recorder. Run with -- seed=20260727 days=365
## output_dir=<absolute-directory> [output_efficiency_q16=65536].
## No production resources are saved; the optional override is process-local.
const MAX_SLICES_PER_DAY := 8192
const CHECKPOINTS := [0, 1, 15, 30, 60, 90, 180, 365, 730, 1825, 3650]
const REPORT_FIELDS := [
	"epoch_id", "sample_day", "current_day", "last_completed_sample_day",
	"newest_state_day", "market_cycle_days", "production_cycle_days",
	"locked_market_cycle_days", "locked_plan_cycle_days", "locked_investment_cycle_days",
	"epoch_days", "epoch_elapsed_days_max", "epoch_elapsed_days_spread_cells",
	"approximation_version", "approximation_model", "price_model", "building_investment_model",
	"catalog_hash", "building_catalog_hash", "country_schema_version", "country_state_hash",
	"population", "total_population", "births", "deaths", "starvation_deaths",
	"population_error", "money_error", "goods_error", "audit_incomplete",
	"money_open", "money_close", "explicit_money_mint", "explicit_money_burn",
	"bullion_money_issued", "producer_support_money_issued",
	"production_output_stock", "production_output_retained", "production_output_supported",
	"production_output_discarded", "production_inputs_consumed", "owner_output_consumed",
	"maintenance_goods_consumed", "maintenance_unmet", "maintenance_unpaid_value",
	"building_wages_paid", "building_wages_unpaid", "building_base_wages_due",
	"building_base_wages_paid", "trade_orders_dispatched", "trade_orders_arrived",
	"fatal", "fatal_reason", "report_boundary_pending"]

var _document: Dictionary = {}
var _output_path := ""
var _annual_last_presented := 0
var _family_answered: Dictionary = {}
var _family_sequence := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := _arguments()
	var seed := int(args.get("seed", "20260727"))
	var days := maxi(1, int(args.get("days", "365")))
	var output_dir := String(args.get("output_dir", ""))
	if not output_dir.is_absolute_path():
		push_error("balance soak requires an absolute output_dir")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		push_error("cannot create balance output directory")
		quit(1)
		return
	_output_path = output_dir.path_join("balance_seed_%d.json" % seed)
	var profile: Resource = load("res://data/economy/default_economy.tres")
	var previous_efficiency := int(profile.get("building_output_efficiency_q16"))
	var previous_worker := bool(profile.get("worker_enabled"))
	var worker_mode := String(args.get("worker_mode", "AUTO")).to_upper()
	if worker_mode not in ["AUTO", "ON", "OFF"]:
		push_error("worker_mode must be AUTO, ON or OFF")
		quit(1)
		return
	var efficiency := int(args.get("output_efficiency_q16", str(previous_efficiency)))
	if efficiency < 65536 or efficiency > 262144:
		push_error("output_efficiency_q16 must be in [65536,262144]")
		quit(1)
		return
	profile.set("building_output_efficiency_q16", efficiency)
	if worker_mode != "AUTO":
		profile.set("worker_enabled", worker_mode == "ON")
	var recorded_profile: Dictionary = profile.call("to_native_profile")
	var config := NewGameConfig.create_default()
	config.country.name = "Balance Soak Nation"
	config.country.foreign_count = int(args.get("foreign_count", "3"))
	config.base.map_width = int(args.get("width", "40"))
	config.base.map_height = int(args.get("height", "28"))
	config.base.initial_seed = seed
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
	if host.has_method("set_climate_authority_override"):
		host.call("set_climate_authority_override", "force_on")
	_document = {"schema": "economy_balance_soak.v1", "seed": seed,
		"label": String(args.get("label", "")), "worker_mode": worker_mode,
		"worker_mode_scope": "native_economy_parallel_workers_not_host_executor",
		"native_profile": recorded_profile, "source_identity": _source_identity(),
		"opening_cash_per_person": StarterSettlementBootstrap.CASH_PER_PERSON,
		"gold_issue_value": int(load("res://data/goods/gold.tres").get("monetary_issue_value")),
		"silver_issue_value": int(load("res://data/goods/silver.tres").get("monetary_issue_value")),
		"requested_days": days, "completed_days": 0, "formal_start": true,
		"config": config.to_dictionary(), "output_efficiency_q16": efficiency,
		"cadence": {"model": "replay_cold_work_estimate", "injected_timing_ms": [0, 0, 0],
			"forced_cadence_environment": OS.get_environment("PK_ECONOMY_FORCE_CADENCE")},
		"scope": "all_owned_cells_at_checkpoint",
		"scales": {"money": 10000, "goods": 1000, "ratio": 65536},
		"checkpoints": [], "daily_reports": [], "ok": false, "failure": ""}
	var configured: Dictionary = host.configure_session({
		"kind": "new_game", "config": config.to_dictionary()})
	if not bool(configured.get("ok", false)):
		profile.set("building_output_efficiency_q16", previous_efficiency)
		profile.set("worker_enabled", previous_worker)
		await _finish(host, clock, "session_configuration_failed: " + str(configured))
		return
	await host.generate_world()
	profile.set("building_output_efficiency_q16", previous_efficiency)
	profile.set("worker_enabled", previous_worker)
	var map: MapData = host.current_map()
	var generator = host.get_generator()
	var start: Dictionary = generator.gameplay_start_report()
	_document["start_report"] = start
	var economy = generator.get_economy_facade()
	if map == null or not bool(start.get("ok", false)) or economy == null \
			or not economy.is_configured():
		await _finish(host, clock, "formal_start_failed")
		return
	if not preload("res://tests/runtime/replay_cadence.gd").install(economy.world_ext()):
		await _finish(host, clock, "fixed_cadence_install_failed")
		return
	# Generation starts the first worker input before its read view is published.
	# Use the authored start packet as opening evidence; economic snapshots begin
	# at the first completed day, rather than recording pending reads as zeros.
	_document["opening_snapshot_status"] = "not_sampled_worker_read_view_pending"
	clock.pause(false)
	for day in range(1, days + 1):
		var report := await _run_day(host, economy, clock, day)
		var failure := _ledger_failure(report)
		if not failure.is_empty():
			_document["failed_report"] = report
			await _finish(host, clock, "day_%d: %s" % [day, failure])
			return
		_document["completed_days"] = day
		var row := _select_report(report)
		row["driver_day"] = day
		_document["daily_reports"].append(row)
		if day in CHECKPOINTS or day == days:
			await _capture_checkpoint(day, map, economy, report)
			if not _write_document():
				await _finish(host, clock, "output_write_failed")
				return
			print("[balance-soak/checkpoint] seed=%d day=%d" % [seed, day])
	await _finish(host, clock, "")


func _run_day(host: WorldRuntimeHost, economy, clock: WorldClock, day: int) -> Dictionary:
	var generator = host.get_generator()
	clock.current_day = float(day + 1)
	host._admit_runtime_calendar(day + 1)
	host.finish_daily_tick(0.0, {})
	for _slice in range(MAX_SLICES_PER_DAY):
		host._process(0.0)
		if _slice % 64 == 0:
			_dismiss_annual_reports(host, day)
			_answer_family_offers(economy, day)
		var runtime: Dictionary = generator.get_runtime_thread_report()
		if String(runtime.get("simulation_host_state", "")) == "FAULTED":
			return {"fatal": true, "fatal_reason": runtime.get("fault_code", "worker_fault")}
		if int(runtime.get("simulation_committed_day", -1)) >= day:
			var report: Dictionary = economy.world_ext().get_economy_report()
			if bool(report.get("fatal", false)):
				return report
			if not bool(report.get("report_boundary_pending", false)) \
					and int(report.get("last_completed_sample_day", -1)) == day:
				report["driver_committed"] = true
				return report
		await process_frame
	return {"fatal": true, "fatal_reason": "balance_soak_slice_limit",
		"runtime": generator.get_runtime_thread_report(),
		"economy": economy.world_ext().get_economy_report()}


func _dismiss_annual_reports(host, _day: int) -> void:
	if not host.has_method("annual_report_status"):
		return
	var status: Dictionary = host.annual_report_status()
	if not bool(status.get("ok", false)):
		return
	var report_id := int(status.get("ready_report_id", 0))
	if report_id <= 0 or report_id == _annual_last_presented:
		return
	_annual_last_presented = report_id
	host.mark_annual_report_presented(report_id)


func _answer_family_offers(economy, day: int) -> void:
	var ext = economy.world_ext()
	if ext == null or not ext.has_method("get_family_founding_offers"):
		return
	var listing: Dictionary = ext.get_family_founding_offers(0, 16)
	if not bool(listing.get("ok", false)):
		return
	for row in listing.get("offers", []):
		var offer: Dictionary = row
		if String(offer.get("status", "")) != "OPEN" or not bool(offer.get("player_choice", false)):
			continue
		var offer_id := int(offer.get("offer_id", 0))
		if offer_id <= 0 or _family_answered.has(offer_id):
			continue
		var generation := int(offer.get("generation", 0))
		var candidates: Array = offer.get("candidates", [])
		if generation <= 0 or candidates.is_empty():
			continue
		_family_sequence += 1
		var reply: Dictionary = ext.submit_family_founding_choice(
			offer_id, generation, 0, day, _family_sequence)
		if bool(reply.get("ok", false)):
			_family_answered[offer_id] = true


func _capture_checkpoint(day: int, map: MapData, economy, report: Dictionary) -> void:
	var cells: Array = []
	var country_handles: Dictionary = {}
	var countries: Array = []
	var coverage_errors: Array = []
	for cell in range(map.cell_count()):
		var country: Dictionary = economy.world_ext().get_country_cell_summary(cell)
		var handle := int(country.get("country_handle", 0))
		if handle == 0:
			continue
		if not country_handles.has(str(handle)):
			countries.append({"handle": handle,
				"snapshot": economy.world_ext().get_country_snapshot(handle),
				"research": economy.world_ext().get_country_research_snapshot(handle),
				"treasury": economy.world_ext().get_country_treasury_snapshot(handle)})
			country_handles[str(handle)] = true
		var population: Dictionary = {}
		var market: Dictionary = {}
		var buildings: Dictionary = {}
		for _retry in range(256):
			population = economy.population_cell_snapshot(cell, true)
			market = economy.market_cell_snapshot(cell)
			buildings = economy.building_cell_snapshot(cell)
			if bool(population.get("ok", false)) and bool(market.get("ok", false)) \
					and bool(buildings.get("ok", false)):
				break
			await process_frame
		var errors: Array = []
		for pair in [["population", population], ["market", market], ["buildings", buildings]]:
			if not bool(pair[1].get("ok", false)):
				errors.append(String(pair[0]) + ": " + String(pair[1].get("reason", "missing_ok")))
			elif not bool(pair[1].get("committed", false)):
				errors.append(String(pair[0]) + ": uncommitted_snapshot")
		var count: int = population.get("populations", []).size()
		for key in ["funds_by_cohort", "epoch_income_by_cohort", "epoch_expense_by_cohort",
				"overall_satisfaction_by_cohort_q16"]:
			if not population.has(key) or population[key].size() != count:
				errors.append("missing_or_unaligned_" + key)
		if count > 0 and population.get("satisfaction_dims_by_cohort_q16", []).size() != count * 8:
			errors.append("missing_or_unaligned_satisfaction_dimensions")
		if not errors.is_empty():
			coverage_errors.append({"cell": cell, "errors": errors})
		cells.append({"cell": cell, "country_handle": handle, "country": country,
			"population": population, "market": market, "buildings": buildings,
			"cash_flow_basis": _cash_flow_basis(population, report),
			"attractiveness": economy.cell_satisfaction_attractiveness(cell),
			"coverage_ok": errors.is_empty(), "coverage_errors": errors})
	_document["checkpoints"].append({"driver_day": day, "report": _select_report(report),
		"economy_state_hash": economy.world_ext().get_economy_state_hash(),
		"owned_cell_count": cells.size(), "country_count": country_handles.size(),
		"coverage_ok": coverage_errors.is_empty() and not cells.is_empty(),
		"coverage_errors": coverage_errors, "countries": countries, "cells": cells})


func _cash_flow_basis(population: Dictionary, report: Dictionary) -> Dictionary:
	var period = null
	var source := "unavailable"
	if int(population.get("settlement_period_days", 0)) > 0 \
			and int(population.get("settlement_sample_day", -2)) == int(population.get("state_day", -1)):
		period = int(population["settlement_period_days"])
		source = "committed_trace_period"
	elif int(population.get("state_day", -2)) == int(report.get("sample_day", -1)) \
			and int(report.get("epoch_elapsed_days_spread_cells", -1)) == 0 \
			and int(report.get("epoch_days", 0)) > 0:
		period = int(report["epoch_days"])
		source = "current_homogeneous_epoch_period"
	return {"period_days": period, "source": source,
		"note": "cohort epoch_income/expense are period observations, not cumulative totals; income_ema is daily net"}


func _ledger_failure(report: Dictionary) -> String:
	if bool(report.get("fatal", false)):
		return String(report.get("fatal_reason", "fatal"))
	if not bool(report.get("driver_committed", false)):
		return "uncommitted_day"
	if bool(report.get("audit_incomplete", true)):
		return "audit_incomplete_or_missing"
	for key in ["population_error", "money_error", "goods_error"]:
		if not report.has(key) or int(report[key]) != 0:
			return "nonzero_or_missing_" + key
	return ""


func _select_report(report: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var missing: Array = []
	for key in REPORT_FIELDS:
		if report.has(key):
			result[key] = report[key]
		else:
			missing.append(key)
	result["unavailable_fields"] = missing
	return result


func _arguments() -> Dictionary:
	var result := {}
	for token in OS.get_cmdline_user_args():
		var pos := token.find("=")
		if pos > 0:
			result[token.substr(0, pos)] = token.substr(pos + 1)
	return result


func _source_identity() -> Dictionary:
	var repo_root := ProjectSettings.globalize_path("res://").path_join("../..").simplify_path()
	var output: Array = []
	var result := {"godot_version": Engine.get_version_info(),
		"godot_executable": OS.get_executable_path(), "git_head": null,
		"git_status_sha256": null, "source_sha256": {}}
	if OS.execute("git", PackedStringArray(["-C", repo_root, "rev-parse", "HEAD"]), output) == 0:
		result["git_head"] = "".join(output).strip_edges()
	output.clear()
	if OS.execute("git", PackedStringArray(["-C", repo_root, "status", "--porcelain"]), output) == 0:
		result["git_status_sha256"] = "".join(output).sha256_text()
	for path in ["gdext/src/economy_runtime_satisfaction.cpp",
			"gdext/src/economy_runtime_building_production.cpp",
			"gdext/src/economy_runtime_epoch_demand.cpp",
			"Project/project-keynes/scripts/economy/starter_settlement_bootstrap.gd",
			"Project/project-keynes/scripts/data/economy_profile.gd",
			"Project/project-keynes/data/economy/default_economy.tres",
			"Project/project-keynes/data/goods/gold.tres",
			"Project/project-keynes/data/goods/silver.tres",
			"Project/project-keynes/tests/economy/economy_balance_soak.gd"]:
		result["source_sha256"][path] = FileAccess.get_sha256(repo_root.path_join(path))
	var extension := ConfigFile.new()
	if extension.load("res://addons/dots_ext/dots_ext.gdextension") == OK:
		var library := String(extension.get_value("libraries", "windows.debug.x86_64", ""))
		result["windows_debug_library"] = library
		result["windows_debug_library_sha256"] = FileAccess.get_sha256(library)
	return result


func _json_value(value):
	match typeof(value):
		TYPE_DICTIONARY:
			var result := {}
			for key in value:
				result[str(key)] = _json_value(value[key])
			return result
		TYPE_ARRAY, TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, \
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var result: Array = []
			for entry in value:
				result.append(_json_value(entry))
			return result
		TYPE_FLOAT:
			return value if is_finite(value) else null
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_STRING_NAME:
			return value
	return str(value)


func _write_document() -> bool:
	var file := FileAccess.open(_output_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_json_value(_document), "\t"))
	return true


func _finish(host: WorldRuntimeHost, clock: WorldClock, failure: String) -> void:
	var close: Dictionary = await host.close_world()
	_document["close_ok"] = bool(close.get("ok", false))
	_document["failure"] = failure if not failure.is_empty() else \
		("" if bool(close.get("ok", false)) else "session_close_failed")
	var covered := true
	for checkpoint in _document.get("checkpoints", []):
		covered = covered and bool(checkpoint.get("coverage_ok", false))
	_document["coverage_ok"] = covered
	_document["ok"] = String(_document["failure"]).is_empty() and covered
	host.free()
	clock.free()
	var written := _write_document()
	print("[balance-soak/result] " + JSON.stringify({"ok": _document["ok"],
		"seed": _document["seed"], "completed_days": _document["completed_days"],
		"failure": _document["failure"], "coverage_ok": covered, "path": _output_path}))
	quit(0 if bool(_document["ok"]) and written else 1)
