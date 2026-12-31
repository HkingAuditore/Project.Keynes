extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var failures := 0

func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)

func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		failures += 1

func _run() -> void:
	print("=== native building runtime test ===")
	var compiled := EconomyCatalogScript.compile_native_catalog()
	_expect("building catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		print(compiled)
		return
	var building_ids: PackedStringArray = compiled.building_type_ids
	_expect("coal mine type exists", building_ids.has("coal_mine"))
	var natural_demography_catalog := compiled.duplicate(true)
	var ext := _new_ext(compiled)
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	# Market lifecycle and autonomous investment fixtures need private entry.
	catalog.political_regime_ids = PackedStringArray(["free_market"])
	catalog.political_regime_capability_bits = PackedInt32Array([4])
	catalog.political_regime_required_technology_ids = PackedStringArray([""])
	var stable_birth_rates: PackedInt64Array = catalog.signature_birth_rate_q32
	var stable_death_rates: PackedInt64Array = catalog.signature_death_rate_q32
	stable_birth_rates.fill(0)
	stable_death_rates.fill(0)
	catalog.signature_birth_rate_q32 = stable_birth_rates
	catalog.signature_death_rate_q32 = stable_death_rates
	var mine_id := building_ids.find("coal_mine")
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_quantities: PackedInt64Array = catalog.building_output_quantities
	output_quantities[int(output_offsets[mine_id])] = 100000
	catalog.building_output_quantities = output_quantities
	# This sequential fixture proves unfunded hard inputs stop production.
	# Catalog tools are otherwise a soft complement; keep the mine hard here.
	_set_building_input_required_q16(catalog, mine_id, 65536)
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 5
	profile.market_runtime_mode = "ACTIVE"
	# Legacy lifecycle/investment fixtures validate the pre-v44 path. Focused
	# startup-demand fixtures opt into ACTIVE explicitly.
	profile.startup_demand_runtime_mode = "OFF"
	# Building lifecycle fixtures must not roll the official family-effect pool.
	profile.family_runtime_mode = "OFF"
	# Keep focused lifecycle/investment fixtures on the historical 5/10 lock.
	# Small worlds would otherwise choose N=1 and S=5 from populated knives.
	profile.economy_cadence_force_market_days = 5
	profile.economy_cadence_force_slow_days = 10
	profile.economy_cadence_force_investment_days = 10
	# Keep focused lifecycle/investment fixtures fast; production default is 30 days.
	profile.investment_review_days = 10
	if OS.get_cmdline_user_args().has("--investment-only"):
		_test_endogenous_owner_investment(catalog, profile)
		_test_endogenous_owner_investment(catalog, profile, true)
		_test_endogenous_owner_investment(catalog, profile, true, true)
		_test_merit_order_offtake_prefers_low_unit_cost(catalog, profile)
		_test_cost_advantage_displaces_covered_incumbents(catalog, profile)
		print("investment failures=%d" % failures)
		return
	if OS.get_cmdline_user_args().has("--supply-chain-only"):
		_test_unbuilt_multilevel_input_chain(catalog, profile)
		_test_soft_input_shadow_requires_real_demand(catalog, profile)
		var scalar_chain := _test_empty_tool_substitute_chain(catalog, profile, false)
		var worker_chain := _test_empty_tool_substitute_chain(catalog, profile, true)
		_expect("cold-start chain has identical daily scalar/worker hashes",
			not scalar_chain.is_empty() and scalar_chain == worker_chain)
		print("supply-chain failures=%d" % failures)
		return
	if OS.get_cmdline_user_args().has("--materials-only"):
		_test_endogenous_owner_investment(catalog, profile, true)
		_test_endogenous_owner_investment(catalog, profile, true, true)
		print("material demand failures=%d" % failures)
		return
	if OS.get_cmdline_user_args().has("--employment-only"):
		_test_high_margin_employee_vacancy_attracts_owner(catalog, profile)
		_test_dual_sector_labor_equilibrium_and_last_owner_protection(catalog, profile)
		_test_unemployed_sublinear_vacancy_sharing(catalog, profile)
		print("employment failures=%d" % failures)
		return
	if OS.get_cmdline_user_args().has("--research-only"):
		_test_first_research_building_auto_investment(catalog, profile)
		_test_first_research_building_auto_investment(catalog, profile, true)
		print("research startup failures=%d" % failures)
		return
	if OS.get_cmdline_user_args().has("--soft-restart-only"):
		_test_soft_input_missing_does_not_block_suspended_restart(catalog, profile)
		print("soft-restart failures=%d" % failures)
		return
	if OS.get_cmdline_user_args().has("--owner-vacancy-only"):
		_test_active_owner_vacancy_liquidation_and_maintenance(catalog, profile)
		print("owner-vacancy failures=%d" % failures)
		return
	_test_construction_rebuild_preserves_employee_fill(compiled, profile)
	_test_zero_resource_releases_building_labor(compiled, profile)
	_test_owner_positions_are_independent_of_utilization(compiled, profile)
	_test_births_wait_for_next_employment(natural_demography_catalog, profile)
	_test_production_income_consumption_order(catalog, profile)
	_test_scarce_output_cost_floor(catalog, profile)
	_test_survival_retention_cap(catalog, profile)
	_test_all_survival_food_outputs_are_retained(catalog, profile)
	_test_survival_flow_replacement_procurement(catalog, profile)
	_test_open_access_cpue_tracks_stock_density(catalog, profile)
	_test_renewable_harvest_budget_is_shared(catalog, profile)
	_test_hunter_subsistence_and_working_capital(catalog, profile)
	_test_shortage_recovery_uses_household_stock(catalog, profile)
	_test_business_demand_recovers_industrial_utilization(catalog, profile)
	_test_input_shortage_propagates_to_upstream(catalog, profile)
	_test_leontief_derived_demand_cold_start(catalog, profile)
	_test_unbuilt_multilevel_input_chain(catalog, profile)
	_test_soft_input_shadow_requires_real_demand(catalog, profile)
	var scalar_chain := _test_empty_tool_substitute_chain(catalog, profile, false)
	var worker_chain := _test_empty_tool_substitute_chain(catalog, profile, true)
	_expect("cold-start chain has identical daily scalar/worker hashes",
		not scalar_chain.is_empty() and scalar_chain == worker_chain)
	_test_production_input_hard_reserve(catalog, profile)
	_test_production_input_soft_shortage(catalog, profile)
	_test_producer_support_issuance(catalog, profile)
	_test_producer_support_caps_valuation_at_default_price(catalog, profile)
	_test_cycle_flow_output_clears_before_discard(catalog, profile)
	_test_construction_shortage_does_not_pollute_demand_ema(catalog, profile)
	_test_owner_fill_reconciles_after_population_loss(catalog, profile)
	_test_last_building_demolition_releases_profession_cohorts(catalog, profile)
	_test_non_due_construction_employment_metrics(catalog, profile)
	_test_active_owner_income_reallocation(catalog, profile)
	_test_employee_income_reallocation_to_owner(catalog, profile)
	_test_employee_job_to_job_realized_income(catalog, profile)
	_test_surplus_merchant_can_change_owner_job(catalog, profile)
	_test_same_profession_owner_income_reallocation(catalog, profile)
	_test_owner_income_reallocation_prefers_unemployed(catalog, profile)
	_test_understaffed_owners_do_not_raid_each_other(catalog, profile)
	_test_understaffed_labor_flows_to_higher_opportunity(catalog, profile)
	_test_dual_sector_labor_equilibrium_and_last_owner_protection(catalog, profile)
	_test_unemployed_sublinear_vacancy_sharing(catalog, profile)
	_test_unemployment_subsidy_is_reservation_income(catalog, profile)
	_test_endogenous_owner_investment(catalog, profile)
	_test_endogenous_owner_investment(catalog, profile, true)
	_test_endogenous_owner_investment(catalog, profile, true, true)
	_test_merit_order_offtake_prefers_low_unit_cost(catalog, profile)
	_test_cost_advantage_displaces_covered_incumbents(catalog, profile)
	_test_first_research_building_auto_investment(catalog, profile)
	_test_first_research_building_auto_investment(catalog, profile, true)
	_test_high_unemployment_investment_catchup(catalog, profile)
	_test_collector_endogenous_investment(catalog, profile)
	_test_construction_substitute_price_caps_investment_batch(catalog, profile)
	_test_all_buildings_have_explicit_construction(catalog)
	_test_building_maintenance_recipes_differ_by_type(catalog)
	_test_installed_building_keeps_maintenance_buffer(catalog, profile)
	_test_investment_capacity_is_not_gate(catalog, profile)
	_test_investment_requires_owner_livelihood(catalog, profile)
	_test_incumbent_gathering_expansion_uses_revealed_livelihood(catalog, profile)
	_test_unemployed_invests_in_zero_build_sub_livelihood_deadwood_camp(catalog, profile)
	_test_owner_only_loss_enters_lifecycle(catalog, profile)
	_test_owner_only_loss_enters_lifecycle(catalog, profile, true)
	_test_recovery_failure_commits_next_cycle(catalog, profile)
	_test_soft_input_missing_does_not_block_suspended_restart(catalog, profile)
	_test_service_building_excluded_from_producer_lifecycle(catalog, profile)
	_test_active_owner_vacancy_liquidation_and_maintenance(catalog, profile)
	_test_endogenous_investment_repairs_dead_merchant(catalog, profile)
	_test_building_plan_continuation(catalog, profile)
	_test_production_worker_scalar_equivalence(catalog, profile)
	_test_merchant_financed_construction(catalog, profile)
	# Pin the historical payroll. Today's coal mine has one role and a landlord.
	var professions: PackedStringArray = catalog.profession_ids
	catalog.building_owner_profession_ids[mine_id] = professions.find("industrialist")
	var role_offsets: PackedInt32Array = catalog.building_employee_offsets
	var first_role := role_offsets[mine_id]
	var past_role := role_offsets[mine_id + 1]
	var crew := {
		"building_employee_profession_ids": PackedInt32Array([
			professions.find("miner"), professions.find("manager")]),
		"building_employee_slots": PackedInt64Array([14, 2]),
		"building_employee_wage_policies": PackedInt32Array([2, 2]), # Market wages.
	}
	for key in crew:
		var column = catalog[key]
		catalog[key] = column.slice(0, first_role) + crew[key] + column.slice(past_role)
	for i in range(mine_id + 1, role_offsets.size()):
		role_offsets[i] += crew.building_employee_slots.size() - (past_role - first_role)
	catalog.building_employee_offsets = role_offsets
	# Only the explicit command may build. A second lot would recruit a
	# second owner and replenish the drained cohort before the payroll check.
	catalog.political_regime_capability_bits = PackedInt32Array([0])
	# Keep the legacy insolvency fixture focused on payroll state transitions;
	# the production 180-day review cadence is intentionally not used here.
	profile.merchant_market_making_days_q16 = 1966080
	# Isolate payroll and save/restore from entry into unrelated live-content lots.
	# Investment competition has its own scenarios above; credit is tested below.
	profile.merchant_credit_runtime_mode = "OFF"
	profile.investment_max_growth_share_q16 = 0
	# Career-entry savings are covered separately; all payroll roles qualify.
	var entry_savings: PackedInt32Array = catalog.profession_entry_savings_days
	entry_savings.fill(0)
	catalog.profession_entry_savings_days = entry_savings
	_block_construction_except(catalog, PackedInt32Array([mine_id]), _luxury_blocking_good(catalog))
	_expect("all-technology test country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 77))
	_expect("building runtime configures", bool(ext.configure_economy(catalog, profile, 1, 77).get("ok", false)))
	var employment_policy: Dictionary = ext.get_economy_report()
	_expect("employment mobility policy is exposed deterministically",
		int(employment_policy.get("employment_mobility_daily_q16", -1)) ==
			int(profile.employment_mobility_daily_q16) and
		int(employment_policy.get(
			"employment_understaffed_reallocation_hurdle_mult_q16", -1)) ==
			int(profile.employment_understaffed_reallocation_hurdle_mult_q16) and
		int(employment_policy.get("employment_choice_temperature_q16", -1)) ==
			int(profile.employment_choice_temperature_q16))
	var coal_reserve_resource := (catalog.building_resource_ids as PackedStringArray).find("coal")
	var coal_reserve_slot := int(ext.component_id(StringName(
		(catalog.building_resource_reserve_slots as PackedStringArray)[coal_reserve_resource])))
	ext.write_f32_range(coal_reserve_slot, 0, PackedFloat32Array([1000000000000.0]))
	var landlord_sig: int = (compiled.signature_keys as PackedStringArray).find("industrialist|default")
	var worker_sig: int = (compiled.signature_keys as PackedStringArray).find("miner|default")
	var manager_sig: int = (compiled.signature_keys as PackedStringArray).find("manager|default")
	var merchant_sig: int = (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var goods: PackedStringArray = compiled.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(10000000)
	# 采购闭环夹具必须从煤炭缺口开始；超出30天目标的库存本就不应强迫商人继续收购。
	stock[goods.find("coal")] = 0
	# Each construction group is billed with its own material (~1.07e8 here:
	# lumber plus two industrial-grade groups), so fund the owner past it.
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([landlord_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 14, 2, 1]),
		"funds": PackedInt64Array([200000000, 1000000, 1000000, 10000000]),
	}, {"stock": stock})
	_expect("building population bootstraps", bool(boot.get("ok", false)))
	var untracked_pop: Dictionary = ext.get_population_cell_snapshot(0)
	_expect("untracked settlement detail is unavailable",
		not bool(untracked_pop.get("settlement_detail_available", false)))
	_expect("inspector trace target registers", bool(
		ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var pending_pop: Dictionary = ext.get_population_cell_snapshot(0)
	_expect("new inspector trace reports pending until commit",
		bool(pending_pop.get("settlement_detail_pending", false)))
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var owner_handle := _handle_for_profession(pop, landlord_sig)
	_expect("industrialist owner handle exists", owner_handle != 0)
	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("build command accepted", bool(submit.get("ok", false)))
	var day0 := _run_day(ext, 0)
	_expect("construction cycle commits", bool(day0.get("done", false)) and not bool(day0.get("fatal", false)))
	_expect("new building group triggers one batched topology rebuild",
		int(day0.get("building_structure_new_groups", 0)) == 1 and
		int(day0.get("building_structure_topology_rebuilds", 0)) == 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("mine completes at cycle boundary", int((buildings.building_counts_by_type as PackedInt64Array)[mine_id]) == 1)
	var day1 := _run_day(ext, 1)
	_expect("production cycle conserves population", int(day1.get("population_error", 1)) == 0)
	_expect("production cycle conserves money", int(day1.get("money_error", 1)) == 0)
	_expect("production cycle conserves market goods", int(day1.get("goods_error", 1)) == 0)
	buildings = ext.get_building_cell_snapshot(0)
	_expect("building snapshot reports the configured production period",
		int(buildings.get("period_days", 0)) == int(profile.market_cycle_days))
	var filled_owner: PackedInt64Array = buildings.get("filled_owner", PackedInt64Array())
	print("  all-tech day1 debug=", {"types": buildings.get("group_type_ids"), "counts": buildings.get("group_counts"), "owners": buildings.get("owner_signature_ids"), "filled": buildings.get("filled_owner"), "required": buildings.get("owner_required"), "openings": buildings.get("owner_openings"), "planned": buildings.get("planned_utilization_q16"), "funded": buildings.get("funded_capacity_q16"), "capacity": buildings.get("capacity_q16"), "state": buildings.get("operating_state"), "pop": ext.get_population_cell_snapshot(0).get("populations"), "owner_pop": ext.get_population_cell_snapshot(0).get("owner_employed_by_cohort"), "unemp": ext.get_population_cell_snapshot(0).get("unemployed_by_cohort")})
	_expect("owner job filled", filled_owner.size() > 0 and int(filled_owner[0]) == 1)
	if filled_owner.is_empty():
		return
	var planned_utilization := int((buildings.planned_utilization_q16 as PackedInt32Array)[0])
	var filled_by_role: PackedInt64Array = buildings.employee_filled
	var filled_jobs := int(filled_by_role[0]) + int(filled_by_role[1])
	_expect("active utilization remains bounded and keeps jobs",
		planned_utilization > 0 and planned_utilization <= 65536 and
		filled_jobs > 0 and filled_jobs <= 20)
	_expect("mine produces output", int((buildings.last_output as PackedInt64Array)[0]) > 0)
	_expect("merchant buys at least part of output", int((buildings.last_sold as PackedInt64Array)[0]) > 0)
	var market_after: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("installed mine keeps construction-material buffer",
		_good_value(market_after, "construction_material_reserve", "lumber") > 0 and
		_good_value(market_after, "merchant_inventory_target", "lumber") > 0)
	_expect("maintenance is a paid operating cost",
		(buildings.last_maintenance_cost as PackedInt64Array).size() > 0 and
		int((buildings.last_maintenance_cost as PackedInt64Array)[0]) >= 0 and
		int((buildings.last_operating_cost as PackedInt64Array)[0]) >=
			int((buildings.last_maintenance_cost as PackedInt64Array)[0]))
	_expect("merchant procurement freezes a 12.5 percent reserve and stays in budget",
		int(day1.get("merchant_procurement_reserved", 0)) > 0 and
		int(day1.get("merchant_procurement_budget", 0)) >=
			int(day1.get("merchant_procurement_spent", -1)) and
		int(day1.get("merchant_procurement_budget", 0)) >=
			int(day1.get("merchant_procurement_reserved", 0)) * 6)
	var configured_buy_factor := int(
		(compiled.good_merchant_buy_factor_q16 as PackedInt32Array)[goods.find("coal")])
	_expect("shortage cannot lift merchant producer settlement above configured factor",
		int(day1.get("merchant_effective_buy_factor_q16", -1)) == configured_buy_factor)
	_expect("merchant liquidity report reconciles assets and operating outflow",
		int(day1.get("merchant_economic_assets", -1)) ==
			int(day1.get("merchant_cash", 0)) +
			int(day1.get("merchant_inventory_liquidation_value", 0)) and
		int(day1.get("merchant_operating_outflow", -1)) ==
			int(day1.get("merchant_procurement_spent", 0)) +
			int(day1.get("merchant_trade_purchase_cash", 0)) +
			int(day1.get("merchant_credit_drawn", 0)) and
		int(day1.get("merchant_procurement_margin_value", -1)) > 0)
	var market_liquidity: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("selected market exposes merchant economic assets instead of cohort funds only",
		int(market_liquidity.get("merchant_economic_assets", -1)) ==
			int(market_liquidity.get("merchant_cash", 0)) +
			int(market_liquidity.get("merchant_inventory_liquidation_value", 0)) and
		int(market_liquidity.get("merchant_effective_buy_factor_q16", -1)) ==
			configured_buy_factor)
	var retained_output := int((buildings.last_retained as PackedInt64Array)[0])
	_expect("coal household fuel retention stays within produced output",
		retained_output >= 0 and retained_output < int((buildings.last_output as PackedInt64Array)[0]) and
		int((buildings.last_sold as PackedInt64Array)[0]) > 0)
	_expect("building output reconciles sale, owner retention, and discard",
		int((buildings.last_output as PackedInt64Array)[0]) ==
			int((buildings.last_sold as PackedInt64Array)[0]) + retained_output +
			int((buildings.last_discarded as PackedInt64Array)[0]))
	var contract_wages: PackedInt64Array = buildings.employee_contract_wages_per_day
	var base_living: PackedInt64Array = buildings.employee_base_living_cost_per_day
	var role_living: PackedInt64Array = buildings.employee_role_living_cost_per_day
	var base_paid_by_role: PackedInt64Array = buildings.employee_base_wage_paid
	var bonus_paid_by_role: PackedInt64Array = buildings.employee_bonus_paid
	var bonus_due_by_role: PackedInt64Array = buildings.employee_bonus_due
	var base_wages := int(base_paid_by_role[0]) + int(base_paid_by_role[1])
	var bonus_paid := int(bonus_paid_by_role[0]) + int(bonus_paid_by_role[1])
	var bonus_due := int(bonus_due_by_role[0]) + int(bonus_due_by_role[1])
	print("  wage debug=", {"filled": filled_by_role, "contract": contract_wages, "base_paid": base_paid_by_role, "bonus_paid": bonus_paid_by_role, "bonus_due": bonus_due, "last_wages": buildings.last_wages_paid, "epoch_income": pop.get("epoch_income_by_cohort", PackedInt64Array()), "epoch_expense": pop.get("epoch_expense_by_cohort", PackedInt64Array())})
	_expect("adaptive contract wages respect each role living floor",
		int(contract_wages[0]) >= maxi(int(base_living[0]), int(role_living[0])) and
		int(contract_wages[1]) >= maxi(int(base_living[1]), int(role_living[1])) and
		int(contract_wages[0]) > 0 and int(contract_wages[1]) > 0)
	_expect("building snapshot separates base wage and bonus",
		base_wages == (int(filled_by_role[0]) * int(contract_wages[0]) +
			int(filled_by_role[1]) * int(contract_wages[1])) * 5 and
		int((buildings.last_wages_paid as PackedInt64Array)[0]) == base_wages + bonus_paid)
	_expect("zero filled employee roles cannot carry paid base wages",
		not (filled_jobs == 0 and base_wages != 0))
	var base_operating_cost := int((buildings.last_input_cost as PackedInt64Array)[0]) + base_wages
	var target_profit := int((base_operating_cost * 6554) / 65536)
	var excess_profit := maxi(0,
		int((buildings.last_revenue as PackedInt64Array)[0]) - base_operating_cost - target_profit)
	var expected_bonus := int((excess_profit * 16384) / 65536)
	var payroll_suspended := int((buildings.wage_suspended as PackedByteArray)[0]) != 0
	_expect("owner-lot bonus is exact after fully funded base payroll",
		bonus_due == (0 if payroll_suspended else expected_bonus) and bonus_paid == bonus_due)
	_expect("building snapshot reports priced tool input cost",
		int((buildings.last_input as PackedInt64Array)[0]) > 0 and
		int((buildings.last_input_cost as PackedInt64Array)[0]) > 0)
	pop = ext.get_population_cell_snapshot(0)
	var worker_row := _row_for_signature(pop, worker_sig)
	var manager_row := _row_for_signature(pop, manager_sig)
	var landlord_row := _row_for_signature(pop, landlord_sig)
	var merchant_row := _row_for_signature(pop, merchant_sig)
	_expect("worker cohort has real employee count", worker_row >= 0 and
		int((pop.employee_employed_by_cohort as PackedInt64Array)[worker_row]) > 0)
	var expected_wages := base_wages + bonus_paid
	print("  worker cashflow debug=", {"worker_row": worker_row, "manager_row": manager_row, "landlord_row": landlord_row, "worker_income": _cashflow_total_for_row(pop, worker_row, true), "worker_expense": _cashflow_total_for_row(pop, worker_row, false), "epoch_worker_income": int((pop.epoch_income_by_cohort as PackedInt64Array)[worker_row]), "epoch_worker_expense": int((pop.epoch_expense_by_cohort as PackedInt64Array)[worker_row])})
	_expect("adaptive wages reach worker and manager cohorts", worker_row >= 0 and manager_row >= 0 and
		int((pop.epoch_income_by_cohort as PackedInt64Array)[worker_row]) >=
			int(base_paid_by_role[0]) + int(bonus_paid_by_role[0]) and
		int((pop.epoch_income_by_cohort as PackedInt64Array)[manager_row]) >=
			int(base_paid_by_role[1]) + int(bonus_paid_by_role[1]))
	_expect("owner expense includes base payroll and bonus", landlord_row >= 0 and
		int((pop.epoch_expense_by_cohort as PackedInt64Array)[landlord_row]) >= expected_wages)
	_expect("committed settlement cashflow detail is available",
		bool(pop.get("settlement_detail_available", false)) and
		int(pop.get("settlement_period_days", 0)) == 5)
	_expect("worker cashflow sources reconcile to epoch ledger",
		_cashflow_total_for_row(pop, worker_row, true) ==
		int((pop.epoch_income_by_cohort as PackedInt64Array)[worker_row]) and
		_cashflow_total_for_row(pop, worker_row, false) ==
		int((pop.epoch_expense_by_cohort as PackedInt64Array)[worker_row]))
	_expect("manager cashflow sources reconcile to epoch ledger",
		_cashflow_total_for_row(pop, manager_row, true) ==
		int((pop.epoch_income_by_cohort as PackedInt64Array)[manager_row]) and
		_cashflow_total_for_row(pop, manager_row, false) ==
		int((pop.epoch_expense_by_cohort as PackedInt64Array)[manager_row]))
	_expect("owner cashflow sources reconcile to epoch ledger",
		_cashflow_total_for_row(pop, landlord_row, true) ==
		int((pop.epoch_income_by_cohort as PackedInt64Array)[landlord_row]) and
		_cashflow_total_for_row(pop, landlord_row, false) ==
		int((pop.epoch_expense_by_cohort as PackedInt64Array)[landlord_row]))
	_expect("settlement classifies wages and owner operations",
		_cashflow_has_source(pop, worker_row, "wages", true) and
		_cashflow_has_source(pop, manager_row, "wages", true) and
		_cashflow_has_source(pop, landlord_row, "owner_operations", true) and
		_cashflow_has_source(pop, landlord_row, "owner_wages", false))
	var merchant_household := _cashflow_has_source(pop, merchant_row, "merchant_household_sales", true)
	var merchant_procurement := _cashflow_has_source(pop, merchant_row, "merchant_procurement", false)
	_expect("settlement classifies merchant household and procurement flows",
		merchant_household and merchant_procurement)
	_expect("wage report is exact and fully funded",
		int(day1.get("building_wages_paid", -1)) == expected_wages and
		int(day1.get("building_wages_unpaid", -1)) == 0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("sold coal enters local stock", _good_value(market, "stock", "coal") > 0)
	_expect("price v3 publishes sparse coal supply and cost anchor",
		_good_value(market, "offered_supply_ema", "coal") > 0 and
		_good_i32_value(market, "cost_anchor_price", "coal") > 0)
	_expect("market publishes realized withdrawals and merchant inventory targets",
		(market.realized_withdrawal_ema as PackedInt64Array).size() ==
			(market.good_ids as PackedStringArray).size() and
		_good_value(market, "merchant_inventory_target", "coal") > 0 and
		_has_positive(market.realized_withdrawal_ema as PackedInt64Array))
	_expect("building snapshot publishes economic cost diagnostics",
		int((buildings.last_wages_due as PackedInt64Array)[0]) >= base_wages and
		int((buildings.last_operating_cost as PackedInt64Array)[0]) >= base_wages and
		(int((buildings.last_expected_revenue as PackedInt64Array)[0]) > 0 or
			int((buildings.last_revenue as PackedInt64Array)[0]) > 0))
	var resource_extra_slots: PackedStringArray = compiled.building_resource_extra_slots
	var coal_resource: int = (compiled.building_resource_ids as PackedStringArray).find("coal")
	var extra_sid: int = ext.component_id(StringName(resource_extra_slots[coal_resource]))
	var extra_values: PackedFloat32Array = ext.snapshot_f32(extra_sid)
	_expect("resource extraction publishes negative extra delta", extra_values.size() == 1 and extra_values[0] < 0.0)
	_expect("extractive building reports no generated resource",
		int((buildings.last_resource_generated as PackedInt64Array)[0]) == 0)
	_expect("building snapshot exposes current and effective resource reserves",
		(buildings.building_resource_current_reserve as PackedInt64Array).size() ==
		(compiled.building_resource_ids as PackedStringArray).size() and
		(buildings.building_resource_effective_reserve as PackedInt64Array).size() ==
		(compiled.building_resource_ids as PackedStringArray).size())
	_expect("building snapshot stays committed", bool(buildings.get("committed", false)))
	var funded_output := int((buildings.last_output as PackedInt64Array)[0])
	var supported_output := int(day1.get("production_output_supported", 0))
	var accepted_output := int((buildings.last_sold as PackedInt64Array)[0])
	var coal_market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("merchant cash purchase and bounded support stop at the inventory target",
		funded_output > 0 and int((buildings.last_sold as PackedInt64Array)[0]) > 0 and
		accepted_output > 0 and supported_output <= accepted_output and
		accepted_output <= funded_output and
		_good_value(coal_market, "stock", "coal") <=
			_good_value(coal_market, "merchant_inventory_target", "coal"))
	pop = ext.get_population_cell_snapshot(0)
	landlord_row = _row_for_signature(pop, landlord_sig)
	owner_handle = _handle_for_profession(pop, landlord_sig)
	var owner_funds := int((pop.funds_by_cohort as PackedInt64Array)[landlord_row])
	var drain: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([9]),
		"effective_days": PackedInt64Array([2]),
		"sequences": PackedInt64Array([2]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([owner_funds]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("owner cash drain command accepted", bool(drain.get("ok", false)))
	var day2 := _run_day(ext, 2)
	buildings = ext.get_building_cell_snapshot(0)
	var mine_group := (buildings.group_type_ids as PackedInt32Array).find(mine_id)
	var day2_base_paid: PackedInt64Array = buildings.employee_base_wage_paid
	var day2_base_due: PackedInt64Array = buildings.employee_base_wage_due
	var day2_paid_total := 0
	var day2_due_total := 0
	for value in day2_base_paid:
		day2_paid_total += int(value)
	for value in day2_base_due:
		day2_due_total += int(value)
	var day2_group_paid := int(
		(buildings.last_base_wages_paid as PackedInt64Array)[mine_group])
	var day2_group_due := int(
		(buildings.last_base_wages_due as PackedInt64Array)[mine_group])
	_expect("unfunded active employment keeps its payroll commitment",
		day2_group_paid == 0 and day2_group_due > 0 and
		day2_paid_total >= day2_group_paid and day2_due_total >= day2_group_due)
	var day2_role_offsets: PackedInt32Array = buildings.employee_fill_offsets
	var day2_contracts: PackedInt64Array = \
		buildings.employee_contract_wages_per_day
	var day2_expected: PackedInt64Array = \
		buildings.employee_expected_wages_per_day
	var payment_discounted := false
	for role_index in range(day2_role_offsets[mine_group],
			day2_role_offsets[mine_group + 1]):
		payment_discounted = payment_discounted or (
			int(day2_expected[role_index]) < int(day2_contracts[role_index]))
	_expect("unpaid role lowers collectible expected wage below contract",
		payment_discounted)
	var constrained_intent := int(
		(buildings.purchase_intent_capacity_q16 as PackedInt64Array)[mine_group])
	_expect("producer-income inventory floor preserves the next active production plan",
		mine_group >= 0 and
		int((buildings.planned_utilization_q16 as PackedInt32Array)[mine_group]) > 0 and
		int((buildings.planned_utilization_q16 as PackedInt32Array)[mine_group]) <= 65536)
	_expect("zero owner input funds preserve intent but suppress funded production",
		constrained_intent > 0 and
		int((buildings.funded_capacity_q16 as PackedInt64Array)[mine_group]) == 0 and
		int((buildings.last_output as PackedInt64Array)[mine_group]) == 0 and funded_output > 0)
	_expect("unfunded active contract remains explicitly wage-suspended",
		int((buildings.wage_suspended as PackedByteArray)[mine_group]) != 0)
	_expect("insolvent wage cycle conserves money and goods",
		int(day2.get("money_error", 1)) == 0 and int(day2.get("goods_error", 1)) == 0)
	_expect("cash-drained cycle preserves the prior profitable settlement once",
		int((buildings.severe_loss_cycles as PackedInt32Array)[mine_group]) == 0 and
		int((buildings.operating_state as PackedByteArray)[mine_group]) == 0)
	var drained_pop: Dictionary = ext.get_population_cell_snapshot(0)
	_expect("treasury transfer is exposed as a settlement source",
		_cashflow_has_source(drained_pop,
			_row_for_signature(drained_pop, landlord_sig), "transfer", false))
	_run_day(ext, 3)
	var loss_two: Dictionary = ext.get_building_cell_snapshot(0)
	mine_group = (loss_two.group_type_ids as PackedInt32Array).find(mine_id)
	_expect("first execution-blocked cycle is not classified as a loss",
		int((loss_two.severe_loss_cycles as PackedInt32Array)[mine_group]) == 0 and
		int((loss_two.operating_state as PackedByteArray)[mine_group]) == 0)
	_run_day(ext, 4)
	var suspended: Dictionary = ext.get_building_cell_snapshot(0)
	mine_group = (suspended.group_type_ids as PackedInt32Array).find(mine_id)
	_expect("repeated execution blockage remains active without loss accumulation",
		int((suspended.severe_loss_cycles as PackedInt32Array)[mine_group]) == 0 and
		int((suspended.operating_state as PackedByteArray)[mine_group]) == 0)
	var recovery_pop: Dictionary = ext.get_population_cell_snapshot(0)
	var recovery_owner_row := _row_for_signature(recovery_pop, landlord_sig)
	var recovery_owner_handle := _handle_for_profession(recovery_pop, landlord_sig)
	var recovery_owner_funds := int(
		(recovery_pop.funds_by_cohort as PackedInt64Array)[recovery_owner_row]) \
		if recovery_owner_row >= 0 else 0
	var input_offsets: PackedInt32Array = compiled.building_input_offsets
	var candidate_offsets: PackedInt32Array = compiled.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = compiled.building_input_candidate_good_ids
	var mine_input := int(input_offsets[mine_id])
	var mine_input_good := int(candidate_goods[int(candidate_offsets[mine_input])])
	var recovery_drain_ok := true
	if recovery_owner_funds > 0:
		recovery_drain_ok = bool(ext.submit_economy_commands({
			"opcodes": PackedInt32Array([9]),
			"effective_days": PackedInt64Array([5]),
			"sequences": PackedInt64Array([3]),
			"target_handles": PackedInt64Array([recovery_owner_handle]),
			"i32_0": PackedInt32Array([0]),
			"i32_1": PackedInt32Array([0]),
			"i64_0": PackedInt64Array([recovery_owner_funds]),
			"i64_1": PackedInt64Array([0]),
		}).get("ok", false))
	var recovery_stock: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([4]),
		"effective_days": PackedInt64Array([5]),
		"sequences": PackedInt64Array([4]),
		"target_handles": PackedInt64Array([0]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_input_good]),
		"i64_0": PackedInt64Array([1000000]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("recovery fixture schedules cash drain and merchant input replenishment",
		recovery_owner_handle != 0 and recovery_drain_ok and
		bool(recovery_stock.get("ok", false)))
	var suspension_report := _run_day(ext, 5)
	suspended = ext.get_building_cell_snapshot(0)
	mine_group = (suspended.group_type_ids as PackedInt32Array).find(mine_id)
	_expect("third execution-blocked cycle remains active",
		int((suspended.severe_loss_cycles as PackedInt32Array)[mine_group]) == 0 and
		int((suspended.operating_state as PackedByteArray)[mine_group]) == 0)
	_expect("unfunded active building retains its physical lot and planning intent",
		int((suspended.group_counts as PackedInt64Array)[mine_group]) == 1 and
		int((suspended.planned_utilization_q16 as PackedInt32Array)[mine_group]) > 0 and
		int((suspended.last_output as PackedInt64Array)[mine_group]) == 0)
	_expect("vacated blocked lot does not invent a funded input purchase",
		int(suspension_report.get("unfunded_business_demand", 0)) <=
			int(suspension_report.get("desired_business_demand", 0)) and
		int((suspended.last_input as PackedInt64Array)[mine_group]) == 0)
	var country_chunks: Array[PackedByteArray] = []
	var country_save_begin: Dictionary = ext.begin_country_save(4096)
	_expect("building PKCN save begins", bool(country_save_begin.get("ok", false)))
	while true:
		var country_chunk: PackedByteArray = ext.read_country_save_chunk(4096)
		if country_chunk.is_empty(): break
		country_chunks.append(country_chunk)
	_expect("building PKCN save completes", bool(ext.end_country_save().get("ok", false)))
	# Production restore uses ECP2's native ABI/schema descriptor. PKEC streaming
	# is reserved for the explicit one-shot migrate helper and must not be used
	# as the building runtime round-trip authority.
	_expect("building ECP2 capture API is bound",
		ext.has_method("capture_economy_ecp2") and ext.has_method("restore_economy_ecp2"))
	var checkpoint_format: Dictionary = ext.get_economy_checkpoint_format()
	var ecp2_capture: Dictionary = ext.capture_economy_ecp2(0)
	_expect("building ECP2 save captures OwnedState",
		bool(ecp2_capture.get("ok", false)) and
		str(ecp2_capture.get("format", "")) == "ECP2" and
		int(checkpoint_format.get("schema_version", 0)) > 0 and
		int(ecp2_capture.get("schema_version", 0)) == int(checkpoint_format.schema_version))
	var ecp2_bytes: PackedByteArray = ecp2_capture.get("bytes", PackedByteArray())
	_expect("building ECP2 payload is non-empty", not ecp2_bytes.is_empty())
	var restored := _new_ext(compiled)
	# Restore the same external resource inputs, as the world save module does.
	for slot_name in compiled.building_resource_reserve_slots:
		var source_slot := int(ext.component_id(StringName(slot_name)))
		var target_slot := int(restored.component_id(StringName(slot_name)))
		restored.write_f32_range(target_slot, 0, ext.snapshot_f32(source_slot))
	_expect("building restore country configures first",
		CountryTestHelper.configure_all_technologies(restored, catalog, 1, 77))
	_expect("building PKCN restore begins", bool(restored.begin_country_restore().get("ok", false)))
	for chunk in country_chunks:
		_expect("building PKCN chunk accepted", bool(restored.feed_country_restore_chunk(chunk).get("ok", false)))
	_expect("building PKCN restore completes", bool(restored.end_country_restore().get("ok", false)))
	_expect("building restore target configures", bool(restored.configure_economy(
		catalog, profile, 1, 77).get("ok", false)))
	var ecp2_restore: Dictionary = restored.restore_economy_ecp2(ecp2_bytes)
	_expect("building ECP2 restore completes", bool(ecp2_restore.get("ok", false)))
	if not bool(ecp2_restore.get("ok", false)):
		print("  building ECP2 restore rejected=", ecp2_restore)
	var source_hash: int = ext.get_economy_state_hash()
	var restored_hash: int = restored.get_economy_state_hash()
	if source_hash != restored_hash:
		print("  source hash=%d restored hash=%d" % [source_hash, restored_hash])
		var source_buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var restored_snap: Dictionary = restored.get_building_cell_snapshot(0)
		print("  source groups=", source_buildings.get("group_type_ids"),
			" counts=", source_buildings.get("building_counts"),
			" state=", source_buildings.get("operating_state"),
			" severe=", source_buildings.get("severe_loss_cycles"),
			" output=", source_buildings.get("last_output"),
			" sold=", source_buildings.get("last_sold"),
			" op_cost=", source_buildings.get("last_operating_cost"))
		print("  restored groups=", restored_snap.get("group_type_ids"),
			" counts=", restored_snap.get("building_counts"),
			" state=", restored_snap.get("operating_state"),
			" severe=", restored_snap.get("severe_loss_cycles"),
			" output=", restored_snap.get("last_output"),
			" sold=", restored_snap.get("last_sold"),
			" op_cost=", restored_snap.get("last_operating_cost"))
	_expect("building save hash round-trips", restored_hash == source_hash)
	var restored_buildings: Dictionary = restored.get_building_cell_snapshot(0)
	_expect("restored mine preserves active blocked lifecycle classification",
		int((restored_buildings.building_counts_by_type as PackedInt64Array)[mine_id]) == 1 and
		int((restored_buildings.operating_state as PackedByteArray)[0]) == 0 and
		int((restored_buildings.severe_loss_cycles as PackedInt32Array)[0]) == 0)
	var recovery_one_report := _run_day(ext, 6)
	var restored_recovery_one_report := _run_day(restored, 6)
	if int(restored.get_economy_state_hash()) != int(ext.get_economy_state_hash()):
		var ss: Dictionary = ext.get_building_cell_snapshot(0)
		var rs: Dictionary = restored.get_building_cell_snapshot(0)
		var sp: Dictionary = ext.get_population_cell_snapshot(0)
		var rp: Dictionary = restored.get_population_cell_snapshot(0)
		var sm: Dictionary = ext.get_market_cell_snapshot(0)
		var rm: Dictionary = restored.get_market_cell_snapshot(0)
		print("restore divergence hash=", ext.get_economy_state_hash(), "/",
			restored.get_economy_state_hash(), " generation=",
			recovery_one_report.get("committed_generation"), "/",
			restored_recovery_one_report.get("committed_generation"),
			" price_equal=", sm.get("price") == rm.get("price"))
		var restore_goods: PackedStringArray = compiled.good_ids
		for restore_good in range(restore_goods.size()):
			var source_price := int((sm.price as PackedInt32Array)[restore_good])
			var restored_price := int((rm.price as PackedInt32Array)[restore_good])
			var source_target := int((sm.merchant_inventory_target as PackedInt64Array)[restore_good])
			var restored_target := int((rm.merchant_inventory_target as PackedInt64Array)[restore_good])
			if source_price != restored_price or source_target != restored_target:
				print("  restore good diff=", restore_goods[restore_good], {
					"price": [source_price, restored_price],
					"target": [source_target, restored_target],
					"demand": [int((sm.demand_ema as PackedInt64Array)[restore_good]), int((rm.demand_ema as PackedInt64Array)[restore_good])],
					"business": [int((sm.business_demand_ema as PackedInt64Array)[restore_good]), int((rm.business_demand_ema as PackedInt64Array)[restore_good])],
					"supply": [int((sm.offered_supply_ema as PackedInt64Array)[restore_good]), int((rm.offered_supply_ema as PackedInt64Array)[restore_good])],
					"withdrawal": [int((sm.realized_withdrawal_ema as PackedInt64Array)[restore_good]), int((rm.realized_withdrawal_ema as PackedInt64Array)[restore_good])]})
	_expect("restored building input spans survive the first production cycle",
		not bool(restored_recovery_one_report.get("fatal", false)) and
		int(restored.get_economy_state_hash()) == int(ext.get_economy_state_hash()))
	var recovery_one: Dictionary = ext.get_building_cell_snapshot(0)
	var recovery_after_pop: Dictionary = ext.get_population_cell_snapshot(0)
	var recovery_merchant_row := _row_for_signature(recovery_after_pop, merchant_sig)
	var recovery_mine_group := (recovery_one.group_type_ids as PackedInt32Array).find(mine_id)
	_expect("restored inputs resume through the active path without a recovery probe",
		int(recovery_one_report.get("recovery_approved", 0)) == 0 and
		recovery_mine_group >= 0 and
		int((recovery_one.operating_state as PackedByteArray)[recovery_mine_group]) == 0 and
		int((recovery_one.filled_owner as PackedInt64Array)[recovery_mine_group]) > 0 and
		recovery_merchant_row >= 0 and
		int((recovery_after_pop.populations as PackedInt64Array)[recovery_merchant_row]) == 1)
	_expect("first recovery cycle conserves all ledgers",
		int(recovery_one_report.get("population_error", 1)) == 0 and
		int(recovery_one_report.get("money_error", 1)) == 0 and
		int(recovery_one_report.get("goods_error", 1)) == 0)
	var restart_report := _run_day(ext, 7)
	var restarted: Dictionary = ext.get_building_cell_snapshot(0)
	var restarted_types: PackedInt32Array = restarted.group_type_ids
	var restarted_mine_group := restarted_types.find(mine_id)
	var restarted_has_active_alternative := false
	for group in range(restarted_types.size()):
		if group != restarted_mine_group and \
				int((restarted.operating_state as PackedByteArray)[group]) == 0:
			restarted_has_active_alternative = true
	_expect("isolated blocked mine remains active after save continuation",
		restarted_mine_group >= 0 and restarted_types.size() == 1 and
		int((restarted.operating_state as PackedByteArray)[restarted_mine_group]) == 0)
	_expect("restart cycle conserves all ledgers",
		int(restart_report.get("population_error", 1)) == 0 and
		int(restart_report.get("money_error", 1)) == 0 and
		int(restart_report.get("goods_error", 1)) == 0)
	var resumed_report := _run_day(ext, 8)
	var resumed: Dictionary = ext.get_building_cell_snapshot(0)
	var resumed_types: PackedInt32Array = resumed.group_type_ids
	var resumed_mine_group := resumed_types.find(mine_id)
	var resumed_has_active_alternative := false
	for group in range(resumed_types.size()):
		if group != resumed_mine_group and \
				int((resumed.operating_state as PackedByteArray)[group]) == 0:
			resumed_has_active_alternative = true
	_expect("blocked mine retains its physical lot through repeated retries",
		resumed_mine_group >= 0 and resumed_types.size() == 1 and
		int((resumed.operating_state as PackedByteArray)[resumed_mine_group]) == 0)
	_expect("resumed production conserves all ledgers",
		int(resumed_report.get("population_error", 1)) == 0 and
		int(resumed_report.get("money_error", 1)) == 0 and
		int(resumed_report.get("goods_error", 1)) == 0)
	print("=== native building runtime %s ===" % ("PASS" if failures == 0 else "FAIL"))

func _test_construction_rebuild_preserves_employee_fill(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.employment_mobility_daily_q16 = 65536
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var gold: int = catalog.good_ids.find("gold")
	prices[gold] = catalog.good_reference_max_price[gold]
	catalog.good_default_price = prices
	# Keep the original two-role, sixteen-seat crew for this topology test.
	var mine_id := (catalog.building_type_ids as PackedStringArray).find("gold_mine")
	var ext := _new_ext(catalog)
	_expect("role-rebuild country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9193))
	_expect("role-rebuild runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9193).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var industrialist_sig := signatures.find("industrialist|default")
	var miner_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	_seed_resource_reserve(ext, catalog, "gold", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	stock[gold] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			industrialist_sig, miner_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([4, 80, 12, 2]),
		"funds": PackedInt64Array([1000000000, 1000000, 1000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine_id]),
		"building_owner_signature_ids": PackedInt32Array([industrialist_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("role-rebuild fixture bootstraps", bool(boot.get("ok", false)))
	var owner_handle := _handle_for_profession(
		ext.get_population_cell_snapshot(0), industrialist_sig)
	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([9194]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("role-rebuild expansion queues",
		bool(submit.get("ok", false)))
	var report := _run_day(ext, 0)
	_expect("same-key construction uses the count-only topology fast path",
		int(report.get("building_structure_count_only_updates", 0)) == 1 and
		int(report.get("building_structure_topology_rebuilds", 0)) == 0)
	var after: Dictionary = ext.get_building_cell_snapshot(0)
	var after_fill := 0
	for filled in after.employee_filled as PackedInt64Array:
		after_fill += int(filled)
	var after_required := 0
	for required in after.employee_required as PackedInt64Array:
		after_required += int(required)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var cohort_employee_fill := 0
	for filled in pop.employee_employed_by_cohort as PackedInt64Array:
		cohort_employee_fill += int(filled)
	if int((after.building_counts_by_type as PackedInt64Array)[mine_id]) != 2 or \
			after_fill != 16 or cohort_employee_fill != after_fill or \
			after_required <= after_fill:
		print("[employment-probe] report=", report)
		print("[employment-probe] building counts=", after.building_counts_by_type,
			" filled_owner=", after.filled_owner,
			" owner_required=", after.owner_required,
			" owner_capacity=", after.owner_capacity,
			" employee_required=", after.employee_required,
			" employee_filled=", after.employee_filled,
			" employee_contract=", after.employee_contract_wages_per_day,
			" employee_expected=", after.employee_expected_wages_per_day,
			" employee_living=", after.employee_role_living_cost_per_day,
			" employee_forecast=", after.employee_forecast_pay_ratio_q16,
			" opportunity_owner=", after.opportunity_owner_income_per_day,
			" opportunity_disposable=", after.opportunity_disposable_survival_power_per_day,
			" planned_utilization_q16=", after.planned_utilization_q16,
			" operating_state=", after.operating_state)
		print("[employment-probe] cohort signatures=", pop.signature_ids,
			" population=", pop.population,
			" owner_employed=", pop.owner_employed_by_cohort,
			" employee_employed=", pop.employee_employed_by_cohort,
			" unemployed=", pop.unemployed_by_cohort)
		print("[employment-probe] signature keys=", catalog.signature_keys,
			" owner_sig=", industrialist_sig, " miner_sig=", miner_sig,
			" manager_sig=", manager_sig, " merchant_sig=", merchant_sig)
	_expect("construction rebuild preserves incumbent employee fill",
		int((after.building_counts_by_type as PackedInt64Array)[mine_id]) == 2 and
		after_fill == 16 and cohort_employee_fill == after_fill and
		after_required > after_fill)
	_expect("role-rebuild expansion conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_zero_resource_releases_building_labor(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("zero-resource country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9195))
	_expect("zero-resource runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9195).get("ok", false)))
	var coal_resource := (catalog.building_resource_ids as PackedStringArray).find("coal")
	var reserve_slot_name := StringName(
		(catalog.building_resource_reserve_slots as PackedStringArray)[coal_resource])
	var reserve_slot := int(ext.component_id(reserve_slot_name))
	ext.write_f32_range(reserve_slot, 0, PackedFloat32Array([0.0]))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("landlord|default")
	var miner_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var mine_id := (catalog.building_type_ids as PackedStringArray).find("coal_mine")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, miner_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([4, 80, 12, 2]),
		"funds": PackedInt64Array([1000000000, 1000000, 1000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("zero-resource fixture bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var employee_fill := 0
	for filled in buildings.employee_filled as PackedInt64Array:
		employee_fill += int(filled)
	_expect("zero natural resource preserves intent and assets but cannot create output",
		int((buildings.building_counts_by_type as PackedInt64Array)[mine_id]) == 1 and
		int((buildings.planned_utilization_q16 as PackedInt32Array)[0]) > 0 and
		int((buildings.capacity_q16 as PackedInt64Array)[0]) == 0 and
		int((buildings.last_output as PackedInt64Array)[0]) == 0 and
		int((buildings.owner_required as PackedInt64Array)[0]) ==
			int((buildings.owner_capacity as PackedInt64Array)[0]) and
		int((buildings.filled_owner as PackedInt64Array)[0]) ==
			int((buildings.owner_capacity as PackedInt64Array)[0]) and
		employee_fill > 0 and int((buildings.last_wages_paid as PackedInt64Array)[0]) > 0)
	_expect("zero-resource cycle conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_owner_positions_are_independent_of_utilization(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	var gathering_id := (catalog.building_type_ids as PackedStringArray).find(
		"gathering_ground")
	_zero_building_input_quantities(catalog, gathering_id)
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("owner-position country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 284))
	_expect("owner-position runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 284).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var arable_land_resource := resource_ids.find("arable_land")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var arable_land_slot := int(ext.component_id(StringName(
		reserve_slots[arable_land_resource])))
	ext.write_f32_range(arable_land_slot, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(0)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([20, 1]),
		"funds": PackedInt64Array([200000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([6]),
	})
	_expect("owner-position fixture bootstraps", bool(boot.get("ok", false)))
	var opening_report := _run_day(ext, 0)
	var opening_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var opening_group := (opening_buildings.group_type_ids as PackedInt32Array).find(
		gathering_id)
	var opening_filled := int((
		opening_buildings.filled_owner as PackedInt64Array)[opening_group]) \
		if opening_group >= 0 else 0
	ext.write_f32_range(arable_land_slot, 0, PackedFloat32Array([0.347]))
	var report := _run_day(ext, 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(gathering_id)
	var owner_capacity := int((buildings.owner_capacity as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var owner_required := int((buildings.owner_required as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var utilization := int((buildings.capacity_q16 as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var planned_equivalent := (owner_capacity * utilization) / 65536
	if planned_equivalent == 0 and owner_capacity > 0 and utilization > 0:
		planned_equivalent = 1
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var unemployed := _sum_i64(population.unemployed_by_cohort as PackedInt64Array)
	var period_days := maxi(1, int(buildings.get("period_days", 1)))
	var economic_owner_pool := \
		int((buildings.last_expected_revenue as PackedInt64Array)[group]) + \
		int((buildings.last_in_kind_livelihood_value as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var projected_income := int((
		buildings.projected_owner_income_per_day as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var opportunity_income := int((
		buildings.opportunity_owner_income_per_day as PackedInt64Array)[group]) \
		if group >= 0 and buildings.has("opportunity_owner_income_per_day") else 0
	var opportunity_capacity := int((
		buildings.opportunity_executable_capacity_q16 as PackedInt64Array)[group]) \
		if group >= 0 and buildings.has("opportunity_executable_capacity_q16") else 0
	var opportunity_in_kind := int((
		buildings.opportunity_in_kind_retail_value as PackedInt64Array)[group]) \
		if group >= 0 and buildings.has("opportunity_in_kind_retail_value") else 0
	var filled_owner := int((buildings.filled_owner as PackedInt64Array)[group]) \
		if group >= 0 else 0
	if economic_owner_pool <= 0 or projected_income != economic_owner_pool / period_days:
		print("[owner-position-probe] ", {
			"group": group,
			"period_days": period_days,
			"last_expected_revenue": int((buildings.last_expected_revenue as PackedInt64Array)[group]) if group >= 0 else -1,
			"last_in_kind_livelihood_value": int((buildings.last_in_kind_livelihood_value as PackedInt64Array)[group]) if group >= 0 else -1,
			"projected_owner_income_per_day": projected_income,
			"opportunity_owner_income_per_day": opportunity_income,
			"opportunity_in_kind_retail_value": opportunity_in_kind,
			"last_revenue": int((buildings.last_revenue as PackedInt64Array)[group]) if group >= 0 else -1,
			"last_input_cost": int((buildings.last_input_cost as PackedInt64Array)[group]) if group >= 0 else -1,
			"last_maintenance_cost": int((buildings.last_maintenance_cost as PackedInt64Array)[group]) if group >= 0 else -1,
			"last_wages_paid": int((buildings.last_wages_paid as PackedInt64Array)[group]) if group >= 0 else -1,
			"last_wages_due": int((buildings.last_wages_due as PackedInt64Array)[group]) if group >= 0 else -1,
			"owner_livelihood_required": int((buildings.get("owner_livelihood_required", PackedInt64Array([-1])) as PackedInt64Array)[group]) if group >= 0 and buildings.has("owner_livelihood_required") else -1,
			"observed_capacity_days_q16": int((buildings.observed_capacity_days_q16 as PackedInt64Array)[group]) if group >= 0 and buildings.has("observed_capacity_days_q16") else -1,
			"filled_owner": filled_owner,
			"owner_capacity": owner_capacity,
			"utilization": utilization,
		})
	_expect("ACTIVE owner positions stay at physical capacity while output scales",
		group >= 0 and utilization > 0 and utilization < 65536 and
		owner_required == owner_capacity and planned_equivalent < owner_capacity and
		filled_owner == owner_capacity and opening_filled == owner_capacity and
		unemployed == 21 - filled_owner)
	_expect("per-owner daily income includes cashless retained livelihood",
		filled_owner > 1 and projected_income > 0 and
		int((buildings.last_in_kind_livelihood_value as PackedInt64Array)[group]) > 0 and
		int((buildings.last_revenue as PackedInt64Array)[group]) == 0)
	_expect("multi-building owner opportunity quote scales output and in-kind value",
		group >= 0 and owner_capacity == 6 and opportunity_capacity > 0 and
		opportunity_in_kind > 0)
	_expect("owner-position employment conserves every ledger",
		int(opening_report.get("population_error", 1)) == 0 and
		int(opening_report.get("money_error", 1)) == 0 and
		int(opening_report.get("goods_error", 1)) == 0 and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	var stable := true
	for day in range(2, 17):
		report = _run_day(ext, day)
		buildings = ext.get_building_cell_snapshot(0)
		group = (buildings.group_type_ids as PackedInt32Array).find(gathering_id)
		stable = stable and group >= 0 and \
			int((buildings.operating_state as PackedByteArray)[group]) == 0 and \
			int((buildings.severe_loss_cycles as PackedInt32Array)[group]) == 0 and \
			int((buildings.filled_owner as PackedInt64Array)[group]) > 0 and \
			int((buildings.last_output as PackedInt64Array)[group]) > 0 and \
			int(report.get("population_error", 1)) == 0 and \
			int(report.get("money_error", 1)) == 0 and \
			int(report.get("goods_error", 1)) == 0
	_expect("positive self-employment does not oscillate through suspension", stable)


func _test_births_wait_for_next_employment(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	catalog.erase("ok")
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var birth_rates: PackedInt64Array = catalog.signature_birth_rate_q32
	var death_rates: PackedInt64Array = catalog.signature_death_rate_q32
	birth_rates.fill(0)
	death_rates.fill(0)
	# One artisan at full satisfaction contributes exactly one birth per five-day period.
	profile.market_cycle_days = 1
	profile.economy_cadence_force_market_days = 1
	profile.carrying_sat_floor_q16 = 65536
	profile.carrying_sat_cap_q16 = 65536
	birth_rates[artisan_sig] = 4294967296
	catalog.signature_birth_rate_q32 = birth_rates
	catalog.signature_death_rate_q32 = death_rates
	var ext := _new_ext(catalog)
	_expect("birth-employment country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 2202))
	_expect("birth-employment runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 2202).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000000000)
	var knapping_id := (catalog.building_type_ids as PackedStringArray).find(
		"knapping_workshop")
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([knapping_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([2]),
	})
	_expect("birth-employment fixture bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var unemployed_row := _row_for_signature(population, unemployed_sig)
	_expect("birth structural commit creates one unemployed cohort member",
		int(report.get("births", 0)) == 1 and unemployed_row >= 0 and
		int((population.populations as PackedInt64Array)[unemployed_row]) == 1 and
		int((population.funds_by_cohort as PackedInt64Array)[unemployed_row]) == 0)
	_expect("newborn does not fill the active owner opening in the same period",
		_sum_i64(buildings.filled_owner as PackedInt64Array) == 1 and
		_sum_i64(buildings.owner_openings as PackedInt64Array) == 1 and
		int((population.owner_employed_by_cohort as PackedInt64Array)[unemployed_row]) == 0 and
		int(report.get("population_error", 1)) == 0)

func _test_owner_fill_reconciles_after_population_loss(source_catalog: Dictionary,
		profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("owner-reconcile country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 183))
	_expect("owner-reconcile runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 183).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var owner_types := PackedInt32Array([
		building_ids.find("cottage_weaving"),
		building_ids.find("knapping_workshop"),
		building_ids.find("lumber_plant"),
	])
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([3, 1, 1]),
		"funds": PackedInt64Array([100000000, 1000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0, 0]),
		"building_type_ids": owner_types,
		"building_owner_signature_ids": PackedInt32Array([
			artisan_sig, artisan_sig, artisan_sig]),
		"building_counts": PackedInt64Array([1, 1, 1]),
	})
	_expect("owner-reconcile fixture bootstraps", bool(boot.get("ok", false)))
	print("  owner-reconcile bootstrap groups=", {"types": ext.get_building_cell_snapshot(0).get("group_type_ids"), "expected": owner_types})
	_run_day(ext, 0)
	print("  owner-reconcile after-day0=", ext.get_building_cell_snapshot(0).get("group_type_ids"))
	var opening_pop: Dictionary = ext.get_population_cell_snapshot(0)
	var artisan_handle := _handle_for_profession(opening_pop, artisan_sig)
	_expect("owner-reconcile artisan handle exists", artisan_handle != 0)
	var remove_one: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([6]),
		"effective_days": PackedInt64Array([1]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([artisan_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([-1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("owner-reconcile population loss queues", bool(remove_one.get("ok", false)))
	ext.set_economy_inspector_trace_cell(0)
	var day1 := _run_day(ext, 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var filled_total := _sum_i64(buildings.filled_owner as PackedInt64Array)
	var required_total := _sum_i64(buildings.owner_required as PackedInt64Array)
	var cohort_owner_total := _sum_i64(pop.owner_employed_by_cohort as PackedInt64Array)
	var unemployed_row := _row_for_signature(pop, unemployed_sig)
	var unemployed_pool_population := int((pop.populations as PackedInt64Array)[unemployed_row]) \
		if unemployed_row >= 0 else 0
	print("  owner-reconcile candidates=", {"day": day1.get("current_day", -1), "types": buildings.get("investment_candidate_type_ids"), "rejections": buildings.get("investment_candidate_rejection_reasons"), "pending": buildings.get("pending_construction_type_ids", PackedInt32Array())})
	var c_types: PackedInt32Array = buildings.get("investment_candidate_type_ids", PackedInt32Array())
	var c_rej: PackedInt32Array = buildings.get("investment_candidate_rejection_reasons", PackedInt32Array())
	var c_profit: PackedInt64Array = buildings.get("investment_candidate_projected_profit_per_day", PackedInt64Array())
	var c_driver: PackedInt32Array = buildings.get("investment_candidate_driver_good_id", PackedInt32Array())
	var c_cap: PackedInt64Array = buildings.get("investment_candidate_required_capital", PackedInt64Array())
	var c_idx := c_types.find(205)
	print("  owner-reconcile type205=", {"idx": c_idx, "rej": c_rej[c_idx] if c_idx >= 0 else -1, "profit": c_profit[c_idx] if c_idx >= 0 else 0, "driver": c_driver[c_idx] if c_idx >= 0 else -1, "cap": c_cap[c_idx] if c_idx >= 0 else 0})
	print("  owner-reconcile debug=", {"types": buildings.group_type_ids, "owner_sigs": buildings.owner_signature_ids, "capacity": buildings.owner_capacity, "required": buildings.owner_required, "openings": buildings.owner_openings, "filled": buildings.filled_owner, "pop": pop.populations, "owners": pop.owner_employed_by_cohort, "unemployed": unemployed_pool_population})
	_expect("owner snapshot separates capacity, planned jobs, and openings",
		(buildings.owner_capacity as PackedInt64Array).size() == 3 and
		(buildings.owner_required as PackedInt64Array).size() == 3 and
		(buildings.owner_openings as PackedInt64Array).size() == 3 and
		_sum_i64(buildings.owner_capacity as PackedInt64Array) >= required_total)
	_expect("shared owner signature fill reconciles to cohort employment",
		filled_total == required_total and filled_total == cohort_owner_total and
		_sum_i64(buildings.owner_openings as PackedInt64Array) == 0)
	_expect("released owner target hires from the unemployed pool",
		filled_total == required_total and filled_total == 3 and unemployed_pool_population == 0)
	_expect("owner reconciliation conserves every ledger",
		int(day1.get("population_error", 1)) == 0 and
		int(day1.get("money_error", 1)) == 0 and
		int(day1.get("goods_error", 1)) == 0)


func _test_last_building_demolition_releases_profession_cohorts(
		source_catalog: Dictionary, profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("last-demolition country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 184))
	_expect("last-demolition runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 184).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("landlord|default")
	var worker_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var mine_id := (catalog.building_type_ids as PackedStringArray).find("coal_mine")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, worker_sig, manager_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 20, 4, 1, 1]),
		"funds": PackedInt64Array([
			100000000, 1000000, 1000000, 1000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("last-demolition fixture bootstraps", bool(boot.get("ok", false)))
	var opening_report := _run_day(ext, 0)
	var opening_pop: Dictionary = ext.get_population_cell_snapshot(0)
	var owner_handle := _handle_for_profession(opening_pop, owner_sig)
	var worker_row := _row_for_signature(opening_pop, worker_sig)
	var worker_employed := 0
	if worker_row >= 0:
		worker_employed = int((opening_pop.owner_employed_by_cohort as PackedInt64Array)[
			worker_row]) + int((opening_pop.employee_employed_by_cohort as PackedInt64Array)[
			worker_row])
	_expect("last-demolition mine initially employs miners",
		owner_handle != 0 and worker_employed > 0 and
		int(opening_report.get("population_error", 1)) == 0)
	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([11]),
		"effective_days": PackedInt64Array([5]),
		"sequences": PackedInt64Array([301]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("last-demolition command queues", bool(submit.get("ok", false)))
	var closing_report := _run_day(ext, 1)
	var closing_pop: Dictionary = ext.get_population_cell_snapshot(0)
	var closing_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var cohort_signatures: PackedInt32Array = closing_pop.signature_ids
	var populations: PackedInt64Array = closing_pop.populations
	var owner_employed: PackedInt64Array = closing_pop.owner_employed_by_cohort
	var employee_employed: PackedInt64Array = closing_pop.employee_employed_by_cohort
	var identity_valid := true
	for row in range(cohort_signatures.size()):
		var signature := int(cohort_signatures[row])
		if signature == merchant_sig or signature == unemployed_sig:
			continue
		identity_valid = identity_valid and int(populations[row]) == \
			int(owner_employed[row]) + int(employee_employed[row])
	var unemployed_row := _row_for_signature(closing_pop, unemployed_sig)
	var unemployed_population := int(populations[unemployed_row]) \
		if unemployed_row >= 0 else 0
	print("  last-demolition debug=", {"sigs": cohort_signatures, "pops": populations, "owners": owner_employed, "employees": employee_employed, "unemp_row": unemployed_row, "unemp": unemployed_population, "identity": identity_valid})
	_expect("last demolition removes the final building group",
		int((closing_buildings.building_counts_by_type as PackedInt64Array)[mine_id]) == 0)
	_expect("idle professions migrate into the unemployed cohort",
		identity_valid and unemployed_population == 26)
	_expect("last-demolition reconciliation conserves every ledger",
		int(closing_report.get("population_error", 1)) == 0 and
		int(closing_report.get("money_error", 1)) == 0 and
		int(closing_report.get("goods_error", 1)) == 0)


func _test_high_margin_employee_vacancy_attracts_owner(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.employment_mobility_daily_q16 = 65536
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant_sig := signatures.find("merchant|default")
	var forager_sig := signatures.find("forager|default")
	var miner_sig := signatures.find("miner|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var gold_id := building_ids.find("placer_gold_working")
	var gathering_id := building_ids.find("gathering_ground")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	var ext := _new_ext(catalog)
	_expect("owner-to-employee mobility country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9441))
	_expect("owner-to-employee mobility runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9441).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "gold_ore", 1000000000.0)
	_seed_resource_reserve(ext, catalog, "arable_land", 1000000000.0)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([merchant_sig, forager_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([1000000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([gold_id, gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([
			merchant_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("owner-to-employee mobility fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var gold_group := (buildings.group_type_ids as PackedInt32Array).find(gold_id)
	var gathering_group := (buildings.group_type_ids as PackedInt32Array).find(gathering_id)
	var miner_row := _row_for_signature(population, miner_sig)
	var forager_row := _row_for_signature(population, forager_sig)
	var unemployed_row := _row_for_signature(population, unemployed_sig)
	var contract_wages: PackedInt64Array = buildings.employee_contract_wages_per_day
	var employee_filled: PackedInt64Array = buildings.employee_filled
	var gold_role := int(buildings.employee_profession_ids.find(miner_sig))
	var wage := int(contract_wages[gold_role]) if gold_role >= 0 and gold_role < contract_wages.size() else 0
	var gold_filled := int(employee_filled[gold_role]) if gold_role >= 0 and gold_role < employee_filled.size() else 0
	var forager_population := int((population.populations as PackedInt64Array)[forager_row]) \
		if forager_row >= 0 else 0
	var miner_employed := int((population.employee_employed_by_cohort as PackedInt64Array)[miner_row]) \
		if miner_row >= 0 else 0
	var unemployed_population := int((population.populations as PackedInt64Array)[unemployed_row]) \
		if unemployed_row >= 0 else 0
	print("  owner-to-employee debug=", {
		"groups": buildings.group_type_ids,
		"filled_owner": buildings.filled_owner,
		"employee_filled": buildings.employee_filled,
		"employee_roles": buildings.employee_profession_ids,
		"employee_wages": contract_wages,
		"populations": population.populations,
		"owner_employed": population.owner_employed_by_cohort,
		"employee_employed": population.employee_employed_by_cohort,
		"unemployed": population.unemployed_by_cohort,
		"gold_group": gold_group,
		"gathering_group": gathering_group,
		"report_reallocations": report.get("building_employee_job_reallocations", 0),
		"report_profession_changes": report.get("building_employee_job_profession_changes", 0),
		"gold_money_issued": report.get("gold_money_issued", 0),
	})
	_expect("high-margin employee vacancy is filled by an owner",
		gold_group >= 0 and gold_filled == 1 and miner_row >= 0 and
		miner_employed == 1 and forager_population == 0 and
		unemployed_population == 0)
	_expect("vacancy bid raises the cold-start miner wage",
		wage > 40000)
	_expect("filled gold mine issues money",
		gold_group >= 0 and
		int((buildings.last_output as PackedInt64Array)[gold_group]) > 0 and
		int(report.get("gold_money_issued", 0)) > 0)
	_expect("owner-to-employee mobility conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_dual_sector_labor_equilibrium_and_last_owner_protection(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.investment_max_growth_share_q16 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var farm_id := building_ids.find("terrace_farm")
	var tailor_id := building_ids.find("tailor_shop")
	var signatures: PackedStringArray = catalog.signature_keys
	var farmer_sig := signatures.find("subsistence_farmer|default")
	var ag_worker_sig := signatures.find("agricultural_worker|default")
	var artisan_sig := signatures.find("artisan|default")
	var apprentice_sig := signatures.find("apprentice|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var potatoes_good := goods.find("potatoes")
	var clothing_good := goods.find("clothing")
	var cloth_good := goods.find("cloth")
	var tools_good := goods.find("tools")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	# Make agriculture substantially more profitable than manufacturing to stress
	# both last-owner protection on the 1-owner tailor shop and proportional
	# employee coexistence across farmer <-> worker sectors.
	prices[potatoes_good] = 500000
	max_prices[potatoes_good] = 500000
	prices[clothing_good] = 200000
	max_prices[clothing_good] = 200000
	prices[cloth_good] = 100
	max_prices[cloth_good] = 100
	prices[tools_good] = 100
	max_prices[tools_good] = 100
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	# Scale output quantities to match the 18-person test market so both sectors
	# stay continuously demanded and profitable across all 30 days.
	var out_offsets: PackedInt32Array = catalog.building_output_offsets
	var out_quantities: PackedInt64Array = catalog.building_output_quantities.duplicate()
	out_quantities[int(out_offsets[farm_id])] = 3000
	out_quantities[int(out_offsets[tailor_id])] = 3000
	catalog.building_output_quantities = out_quantities
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("dual-sector equilibrium country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9511))
	_expect("dual-sector equilibrium runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9511).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "arable_land", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	stock[potatoes_good] = 0
	stock[clothing_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			farmer_sig, ag_worker_sig, artisan_sig, apprentice_sig, merchant_sig]),
		"population": PackedInt64Array([4, 6, 1, 6, 1]),
		"funds": PackedInt64Array([
			100000000, 10000000, 100000000, 10000000, 1000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([farm_id, tailor_id]),
		"building_owner_signature_ids": PackedInt32Array([farmer_sig, artisan_sig]),
		"building_counts": PackedInt64Array([2, 1]),
	})
	_expect("dual-sector equilibrium fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var report := {}
	var tailor_owner_preserved := true
	var both_sectors_active := true
	for day in range(30):
		report = _run_day(ext, day)
		if day % 5 == 4:
			var snap: Dictionary = ext.get_building_cell_snapshot(0)
			var g_types: PackedInt32Array = snap.group_type_ids
			var g_owners: PackedInt64Array = snap.filled_owner
			var emp_offsets: PackedInt32Array = snap.employee_fill_offsets
			var emp_filled: PackedInt64Array = snap.employee_filled
			var farm_g := g_types.find(farm_id)
			var tailor_g := g_types.find(tailor_id)
			if tailor_g < 0 or farm_g < 0:
				tailor_owner_preserved = false
				both_sectors_active = false
				break
			if int(g_owners[tailor_g]) < 1:
				tailor_owner_preserved = false
			var farm_emp := int(emp_filled[int(emp_offsets[farm_g])])
			var tailor_emp := int(emp_filled[int(emp_offsets[tailor_g])])
			if farm_emp <= 0 or tailor_emp <= 0:
				both_sectors_active = false
	_expect("profitable manufacturing keeps its last owner while employing workers",
		tailor_owner_preserved)
	_expect("agriculture and manufacturing coexist without draining either sector",
		both_sectors_active)
	_expect("dual-sector equilibrium conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_unemployed_sublinear_vacancy_sharing(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.investment_max_growth_share_q16 = 0
	profile.employment_mobility_daily_q16 = 65536
	var building_ids: PackedStringArray = catalog.building_type_ids
	var farm_id := building_ids.find("terrace_farm")
	var tailor_id := building_ids.find("tailor_shop")
	var signatures: PackedStringArray = catalog.signature_keys
	var farmer_sig := signatures.find("subsistence_farmer|default")
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var potatoes_good := goods.find("potatoes")
	var clothing_good := goods.find("clothing")
	var cloth_good := goods.find("cloth")
	var tools_good := goods.find("tools")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[potatoes_good] = 300000
	max_prices[potatoes_good] = 300000
	prices[clothing_good] = 300000
	max_prices[clothing_good] = 300000
	prices[cloth_good] = 100
	max_prices[cloth_good] = 100
	prices[tools_good] = 100
	max_prices[tools_good] = 100
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	_expect("sublinear vacancy sharing country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9512))
	_expect("sublinear vacancy sharing runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9512).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "arable_land", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	stock[potatoes_good] = 0
	stock[clothing_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			farmer_sig, artisan_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([20, 1, 12, 1]),
		"funds": PackedInt64Array([
			100000000, 100000000, 10000000, 1000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([farm_id, tailor_id]),
		"building_owner_signature_ids": PackedInt32Array([farmer_sig, artisan_sig]),
		"building_counts": PackedInt64Array([10, 1]),
	})
	_expect("sublinear vacancy sharing fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var report := _run_day(ext, 0)
	var snap: Dictionary = ext.get_building_cell_snapshot(0)
	var g_types: PackedInt32Array = snap.group_type_ids
	var emp_offsets: PackedInt32Array = snap.employee_fill_offsets
	var emp_filled: PackedInt64Array = snap.employee_filled
	var farm_g := g_types.find(farm_id)
	var tailor_g := g_types.find(tailor_id)
	var farm_emp := int(emp_filled[int(emp_offsets[farm_g])]) if farm_g >= 0 else 0
	var tailor_emp := int(emp_filled[int(emp_offsets[tailor_g])]) if tailor_g >= 0 else 0
	_expect("large new agriculture vacancy shares unemployed pool with manufacturing",
		farm_emp > 0 and tailor_emp >= 2)
	_expect("sublinear vacancy sharing conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_non_due_construction_employment_metrics(
		catalog: Dictionary, source_profile: Dictionary) -> void:
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var ext := _new_ext(catalog, 2)
	_expect("non-due construction country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 2, 185))
	_expect("non-due construction runtime configures",
		bool(ext.configure_economy(catalog, profile, 2, 185).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var knapping_id := (catalog.building_type_ids as PackedStringArray).find(
		"knapping_workshop")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size() * 2)
	stock.fill(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 1, 1, 1]),
		"signature_ids": PackedInt32Array([
			merchant_sig, artisan_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1, 9, 1]),
		"funds": PackedInt64Array([100000000, 100000000, 9000000, 100000000]),
	}, {"stock": stock})
	_expect("non-due construction fixture bootstraps", bool(boot.get("ok", false)))
	var owner_snapshot: Dictionary = ext.get_population_cell_snapshot(1)
	var owner_handle := _handle_for_profession(owner_snapshot, artisan_sig)
	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([401]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([1]),
		"i32_1": PackedInt32Array([knapping_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("non-due construction command queues", bool(submit.get("ok", false)))
	# Simulation day 0 settles phase-0 markets. Cell 1 is counted only when the
	# immediate construction commit explicitly reconciles its employment.
	var report := _run_day(ext, 0)
	var closing: Dictionary = ext.get_population_cell_snapshot(1)
	var populations: PackedInt64Array = closing.populations
	var owners: PackedInt64Array = closing.owner_employed_by_cohort
	var employees: PackedInt64Array = closing.employee_employed_by_cohort
	var expected_unemployed := 0
	for row in range(populations.size()):
		expected_unemployed += maxi(0,
			int(populations[row]) - int(owners[row]) - int(employees[row]))
	_expect("non-due employment metrics atomically add the first cell contribution",
		int(report.get("unemployed_population", -1)) == expected_unemployed and
		int(report.get("unemployed_population", -1)) >= 0)
	_expect("non-due construction conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_active_owner_income_reallocation(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var raw_stone_id := building_ids.find("stone_collector")
	var knapping_id := building_ids.find("knapping_workshop")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[tool_good] = 1000000000
	max_prices[tool_good] = 1000000000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	_set_building_owner_slots(catalog, raw_stone_id, 1)
	var ext := _new_ext(catalog)
	_expect("owner-job mobility country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 431))
	_expect("owner-job mobility runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 431).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	var source_funds := 1234567
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([source_funds, 1000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([raw_stone_id, knapping_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, artisan_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("owner-job mobility fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		print("  owner-job bootstrap error=", boot)
		return
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var raw_stone_group := (buildings.group_type_ids as PackedInt32Array).find(raw_stone_id)
	var knapping_group := (buildings.group_type_ids as PackedInt32Array).find(knapping_id)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var forager_row := _row_for_signature(population, forager_sig)
	var artisan_row := _row_for_signature(population, artisan_sig)
	var forager_population := int((population.populations as PackedInt64Array)[forager_row]) \
		if forager_row >= 0 else 0
	var artisan_population := int((population.populations as PackedInt64Array)[artisan_row]) \
		if artisan_row >= 0 else 0
	var artisan_funds := int((population.funds_by_cohort as PackedInt64Array)[artisan_row]) \
		if artisan_row >= 0 else 0
	_expect("higher owner income attracts the final low-income ACTIVE owner",
		raw_stone_group >= 0 and knapping_group >= 0 and
		int((buildings.owner_required as PackedInt64Array)[raw_stone_group]) == 1 and
		int((buildings.projected_owner_income_per_day as PackedInt64Array)[knapping_group]) >
			int((buildings.projected_owner_income_per_day as PackedInt64Array)[raw_stone_group]) and
		int((buildings.filled_owner as PackedInt64Array)[raw_stone_group]) == 0 and
		int((buildings.filled_owner as PackedInt64Array)[knapping_group]) == 1 and
		int(report.get("building_owner_job_reallocations", 0)) == 1 and
		int(report.get("building_owner_job_profession_changes", 0)) == 1)
	_expect("cross-profession owner movement transfers population and funds proportionally",
		forager_population == 0 and artisan_population == 1 and artisan_funds > 0)
	_expect("income-driven owner movement restores target production",
		int((buildings.last_output as PackedInt64Array)[knapping_group]) > 0)
	_expect("owner-job mobility conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_employee_income_reallocation_to_owner(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant_sig := signatures.find("merchant|default")
	var miner_sig := signatures.find("miner|default")
	var forager_sig := signatures.find("forager|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var gold_id := building_ids.find("placer_gold_working")
	var gathering_id := building_ids.find("gathering_ground")
	var timber_id := building_ids.find("deadwood_gathering_camp")
	print("  employee-owner ids=", {103: building_ids[103] if building_ids.size() > 103 else "?", 361: building_ids[361] if building_ids.size() > 361 else "?", 364: building_ids[364] if building_ids.size() > 364 else "?", 379: building_ids[379] if building_ids.size() > 379 else "?"})
	print("  employee-owner sigs=", {"merchant": merchant_sig, "miner": miner_sig, "forager": forager_sig})
	print("  employee-owner sig names=", {13: signatures[13] if signatures.size() > 13 else "?", 26: signatures[26] if signatures.size() > 26 else "?", 28: signatures[28] if signatures.size() > 28 else "?", 39: signatures[39] if signatures.size() > 39 else "?"})
	var goods: PackedStringArray = catalog.good_ids
	var plants_good := goods.find("gathered_plants")
	var logs_good := goods.find("logs")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	# Mint-backed gold pays employees at face value; keep this fixture's mine
	# output tiny so the food owner opening still beats the miner wage.
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_quantities: PackedInt64Array = catalog.building_output_quantities.duplicate()
	output_quantities[int(output_offsets[gold_id])] = 500
	catalog.building_output_quantities = output_quantities
	# Keep gold first in ordinary unemployed hiring while making the food owner
	# opening materially better than the miner's tax-adjusted contract wage.
	prices[plants_good] = 2000000
	max_prices[plants_good] = 2000000
	prices[logs_good] = 100000
	max_prices[logs_good] = 100000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var owner_slots: PackedInt64Array = catalog.building_owner_slots.duplicate()
	owner_slots[timber_id] = 1
	catalog.building_owner_slots = owner_slots
	_block_construction_except(catalog, PackedInt32Array([gathering_id]), _luxury_blocking_good(catalog))
	profile.investment_max_growth_share_q16 = 0
	var ext := _new_ext(catalog)
	_expect("employee-owner mobility country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 440))
	_expect("employee-owner mobility runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 440).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[plants_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([merchant_sig, miner_sig, forager_sig]),
		"population": PackedInt64Array([1, 1, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000, 1000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([gold_id, timber_id]),
		"building_owner_signature_ids": PackedInt32Array([
			merchant_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("employee-owner mobility fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		print("  employee-owner bootstrap error=", boot)
		return
	ext.set_economy_inspector_trace_cell(0)
	_seed_resource_reserve(ext, catalog, "timber", 1000000000.0)
	_run_day(ext, 0)
	_run_day(ext, 1)
	var opening: Dictionary = ext.get_population_cell_snapshot(0)
	var miner_row := _row_for_signature(opening, miner_sig)
	_expect("employee-owner transition starts with a working miner",
		miner_row >= 0 and _snapshot_i64(opening, "employee_employed_by_cohort", miner_row) == 1)
	var initial_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var opening_wages: PackedInt64Array = initial_buildings.employee_expected_wages_per_day
	var opening_wage := int(opening_wages[0])
	_expect("higher-income food opening construction queues", bool(ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]), "effective_days": PackedInt64Array([10]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([_handle_for_profession(opening, forager_sig)]),
		"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([gathering_id]),
		"i64_0": PackedInt64Array([1]), "i64_1": PackedInt64Array([0]),
	}).get("ok", false)))
	var transitions := 0
	var profession_changes := 0
	var ledgers_ok := true
	var final_report := {}
	for day in range(2, 7):
		final_report = _run_day(ext, day)
		transitions += int(final_report.get("building_employee_to_owner_reallocations", 0))
		profession_changes += int(final_report.get("building_owner_job_profession_changes", 0))
		ledgers_ok = ledgers_ok and int(final_report.get("population_error", 1)) == 0 and int(final_report.get("money_error", 1)) == 0 and int(final_report.get("goods_error", 1)) == 0
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var gold_group := (buildings.group_type_ids as PackedInt32Array).find(gold_id)
	var gathering_group := (buildings.group_type_ids as PackedInt32Array).find(gathering_id)
	var timber_group := (buildings.group_type_ids as PackedInt32Array).find(timber_id)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var merchant_row := _row_for_signature(population, merchant_sig)
	var gathering_income := int((buildings.projected_owner_income_per_day as PackedInt64Array)[gathering_group]) if gathering_group >= 0 else -1
	_expect("higher food owner income attracts an incumbent mining employee",
		gold_group >= 0 and gathering_group >= 0 and
		gathering_income > opening_wage * 9 / 8 and
		_snapshot_i64(buildings, "filled_owner", gathering_group) == 1 and
		transitions >= 1 and profession_changes >= 1)
	_expect("employee-owner mobility retains the final merchant and produces food",
		merchant_row >= 0 and _snapshot_i64(population, "populations", merchant_row) >= 1 and
		_snapshot_i64(buildings, "last_output", gathering_group) > 0)
	_expect("employee-owner mobility conserves every ledger", ledgers_ok)

func _test_employee_job_to_job_realized_income(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.employment_mobility_daily_q16 = 6554
	profile.investment_displacement_min_advantage_q16 = 1
	profile.investment_max_growth_share_q16 = 0
	profile.producer_support_monthly_cap_q16 = 0
	var buildings: PackedStringArray = catalog.building_type_ids
	var hunting_id := buildings.find("stone_age_hunting_camp")
	var mine_id := buildings.find("rare_earth_collector")
	var tailor_id := buildings.find("tailor_shop")
	var signatures: PackedStringArray = catalog.signature_keys
	var hunter_sig := signatures.find("forager|default")
	var industrialist_sig := signatures.find("industrialist|default")
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var rare_earth_ore := goods.find("rare_earth_ore")
	var tools_good := goods.find("tools")
	var clothing_good := goods.find("clothing")
	var cloth_good := goods.find("cloth")
	var game_meat_good := goods.find("meat")
	var raw_hide_good := goods.find("raw_hide")
	var fur_good := goods.find("fur")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = \
		catalog.good_reference_max_price.duplicate()
	prices[rare_earth_ore] = 1000000000
	max_prices[rare_earth_ore] = 1000000000
	prices[clothing_good] = 1000000
	max_prices[clothing_good] = 1000000
	prices[tools_good] = 1
	max_prices[tools_good] = 1
	prices[cloth_good] = 1
	max_prices[cloth_good] = 1
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	_strip_building_inputs(catalog, mine_id)
	var ext := _new_ext(catalog)
	_expect("job-to-job country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 443))
	_expect("job-to-job runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 443).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	for demanded_good in [
			game_meat_good, raw_hide_good, fur_good, clothing_good, rare_earth_ore]:
		stock[demanded_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			hunter_sig, industrialist_sig, artisan_sig, merchant_sig]),
		"population": PackedInt64Array([9, 1, 1, 1]),
		"funds": PackedInt64Array([
			1000, 1000000000, 1000000000, 100000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0, 0]),
		"building_type_ids": PackedInt32Array([
			hunting_id, mine_id, tailor_id]),
		"building_owner_signature_ids": PackedInt32Array([
			hunter_sig, industrialist_sig, artisan_sig]),
		"building_counts": PackedInt64Array([1, 1, 1]),
	})
	_expect("job-to-job fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	_seed_resource_reserve(ext, catalog, "wild_game", 1000000000.0)
	_seed_resource_reserve(ext, catalog, "rare_earth", 1000000000.0)
	var moved := 0
	var profession_changes := 0
	var report := {}
	for day in range(5):
		report = _run_day(ext, day)
		moved += int(report.get("building_employee_job_reallocations", 0))
		profession_changes += int(
			report.get("building_employee_job_profession_changes", 0))
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var apprentice_sig := signatures.find("apprentice|default")
	var apprentice_row := _row_for_signature(population, apprentice_sig)
	var moved_population := int((population.employee_employed_by_cohort as PackedInt64Array)[apprentice_row]) \
		if apprentice_row >= 0 else 0
	_expect("zero-unemployment employee moves to higher collectible pay",
		moved > 0 and profession_changes > 0 and
		moved_population > 0)
	var building_snapshot: Dictionary = ext.get_building_cell_snapshot(0)
	var mine_group := (building_snapshot.group_type_ids as PackedInt32Array).find(
		mine_id)
	var role_offsets: PackedInt32Array = building_snapshot.employee_fill_offsets
	var contracts: PackedInt64Array = \
		building_snapshot.employee_contract_wages_per_day
	var expected: PackedInt64Array = \
		building_snapshot.employee_expected_wages_per_day
	var forecast_ratios: PackedInt32Array = \
		building_snapshot.employee_forecast_pay_ratio_q16
	var collectible_mine_wages := mine_group >= 0
	if mine_group >= 0:
		for role_index in range(role_offsets[mine_group],
				role_offsets[mine_group + 1]):
			collectible_mine_wages = collectible_mine_wages and \
				forecast_ratios[role_index] > 0 and \
				expected[role_index] > 0 and expected[role_index] <= contracts[role_index]
	_expect("support-funded output supplies a collectible employee wage forecast",
		collectible_mine_wages and
		int(report.get("producer_support_money_issued", 0)) > 0)
	_expect("job-to-job transition conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_surplus_merchant_can_change_owner_job(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant_sig := signatures.find("merchant|default")
	var artisan_sig := signatures.find("artisan|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var merchant_post_id := building_ids.find("early_merchant_post")
	var knapping_id := building_ids.find("knapping_workshop")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[tool_good] = 1000000000
	max_prices[tool_good] = 1000000000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	_expect("merchant mobility country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 432))
	_expect("merchant mobility runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 432).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([merchant_sig]),
		"population": PackedInt64Array([2]),
		"funds": PackedInt64Array([2000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([merchant_post_id, knapping_id]),
		"building_owner_signature_ids": PackedInt32Array([merchant_sig, artisan_sig]),
		"building_counts": PackedInt64Array([2, 1]),
	})
	_expect("merchant mobility fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	ext.set_economy_inspector_trace_cell(0)
	var report := _run_day(ext, 0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var merchant_row := _row_for_signature(population, merchant_sig)
	var artisan_row := _row_for_signature(population, artisan_sig)
	_expect("surplus merchant changes profession while final merchant is retained",
		merchant_row >= 0 and artisan_row >= 0 and
		int((population.populations as PackedInt64Array)[merchant_row]) == 1 and
		int((population.populations as PackedInt64Array)[artisan_row]) == 1 and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_same_profession_owner_income_reallocation(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var raw_stone_id := building_ids.find("stone_collector")
	var timber_id := building_ids.find("deadwood_gathering_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	var logs_good := goods.find("logs")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var min_prices: PackedInt32Array = catalog.good_default_price
	for g in range(min_prices.size()): min_prices[g] = maxi(1, min_prices[g] / 10)
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[tool_good] = min_prices[tool_good]
	prices[logs_good] = 1000000000
	max_prices[logs_good] = 1000000000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	_set_building_owner_slots(catalog, raw_stone_id, 1)
	_set_building_owner_slots(catalog, timber_id, 1)
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("same-profession mobility country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 433))
	_expect("same-profession mobility runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 433).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	_seed_resource_reserve(ext, catalog, "timber", 1000000000.0)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([2000000, 1000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([raw_stone_id, timber_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 1]),
		"building_owner_fill": PackedInt64Array([1, 0]),
	})
	_expect("same-profession mobility fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	ext.set_economy_inspector_trace_cell(0)
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var raw_stone_group := (buildings.group_type_ids as PackedInt32Array).find(raw_stone_id)
	var timber_group := (buildings.group_type_ids as PackedInt32Array).find(timber_id)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var forager_row := _row_for_signature(population, forager_sig)
	_expect("same-profession owner movement only reallocates group fill",
		raw_stone_group >= 0 and timber_group >= 0 and forager_row >= 0 and
		int((buildings.filled_owner as PackedInt64Array)[raw_stone_group]) == 0 and
		int((buildings.filled_owner as PackedInt64Array)[timber_group]) == 1 and
		int((population.populations as PackedInt64Array)[forager_row]) == 1 and
		int((population.owner_employed_by_cohort as PackedInt64Array)[forager_row]) == 1 and
		int(report.get("building_owner_job_reallocations", 0)) == 1 and
		int(report.get("building_owner_job_profession_changes", 0)) == 0)
	_expect("same-profession owner movement conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

	var skip_catalog := source_catalog.duplicate(true)
	var skip_prices: PackedInt32Array = skip_catalog.good_default_price.duplicate()
	var skip_max_prices: PackedInt32Array = skip_catalog.good_reference_max_price.duplicate()
	skip_prices[tool_good] = min_prices[tool_good]
	skip_prices[logs_good] = 3200
	skip_max_prices[logs_good] = 3200
	skip_catalog.good_default_price = skip_prices
	skip_catalog.good_reference_max_price = skip_max_prices
	_set_building_owner_slots(skip_catalog, raw_stone_id, 1)
	_set_building_owner_slots(skip_catalog, timber_id, 1)
	_block_construction_except(skip_catalog, PackedInt32Array(), _luxury_blocking_good(skip_catalog))
	var skip_ext := _new_ext(skip_catalog)
	_expect("owner-job probability country bootstraps",
		CountryTestHelper.configure_all_technologies(skip_ext, skip_catalog, 1, 439))
	_expect("owner-job probability runtime configures", bool(skip_ext.configure_economy(
		skip_catalog, profile, 1, 439).get("ok", false)))
	_seed_resource_reserve(skip_ext, skip_catalog, "stone", 1000000000.0)
	_seed_resource_reserve(skip_ext, skip_catalog, "timber", 1000000000.0)
	var skip_boot: Dictionary = skip_ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([2000000, 1000000]),
	}, {
		"stock": stock,
		"price": skip_prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([raw_stone_id, timber_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 1]),
		"building_owner_fill": PackedInt64Array([1, 0]),
	})
	_expect("owner-job probability fixture bootstraps", bool(skip_boot.get("ok", false)))
	if not bool(skip_boot.get("ok", false)):
		return
	var skip_report := _run_day(skip_ext, 0)
	var skip_buildings: Dictionary = skip_ext.get_building_cell_snapshot(0)
	var skip_raw_stone_group := (skip_buildings.group_type_ids as PackedInt32Array).find(
		raw_stone_id)
	var skip_timber_group := (skip_buildings.group_type_ids as PackedInt32Array).find(
		timber_id)
	var skip_income: PackedInt64Array = skip_buildings.projected_owner_income_per_day
	print("  probability fixture=", skip_income, "/", skip_buildings.filled_owner,
		"/", skip_report.get("building_owner_job_reallocations", 0), "/",
		skip_report.get("building_owner_job_probability_skips", 0))
	_expect("lower-income vacancy does not attract an incumbent owner",
		skip_raw_stone_group >= 0 and skip_timber_group >= 0 and
		int(skip_income[skip_timber_group]) <= int(skip_income[skip_raw_stone_group]) and
		int((skip_buildings.filled_owner as PackedInt64Array)[skip_raw_stone_group]) == 1 and
		int((skip_buildings.filled_owner as PackedInt64Array)[skip_timber_group]) == 0 and
		int(skip_report.get("building_owner_job_reallocations", 0)) == 0 and
		int(skip_report.get("building_owner_job_probability_skips", 0)) == 0)


func _test_owner_income_reallocation_prefers_unemployed(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var raw_stone_id := building_ids.find("stone_collector")
	var knapping_id := building_ids.find("knapping_workshop")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[tool_good] = 1000000000
	max_prices[tool_good] = 1000000000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	_set_building_owner_slots(catalog, raw_stone_id, 1)
	_strip_building_inputs(catalog, raw_stone_id)
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("unemployed-first mobility country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 437))
	_expect("unemployed-first mobility runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 437).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1, 1]),
		"funds": PackedInt64Array([2000000, 1000000, 1000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([raw_stone_id, knapping_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, artisan_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("unemployed-first mobility fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var first_report := _run_day(ext, 0)
	var report := _run_day(ext, 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var raw_stone_group := (buildings.group_type_ids as PackedInt32Array).find(raw_stone_id)
	var knapping_group := (buildings.group_type_ids as PackedInt32Array).find(knapping_id)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var forager_row := _row_for_signature(population, forager_sig)
	var artisan_row := _row_for_signature(population, artisan_sig)
	_expect("unemployed owner hiring precedes ACTIVE owner attraction",
		raw_stone_group >= 0 and knapping_group >= 0 and
		int((buildings.filled_owner as PackedInt64Array)[raw_stone_group]) == 1 and
		int((buildings.filled_owner as PackedInt64Array)[knapping_group]) == 1 and
		forager_row >= 0 and artisan_row >= 0 and
		int((population.populations as PackedInt64Array)[forager_row]) == 1 and
		int((population.populations as PackedInt64Array)[artisan_row]) == 1 and
		int(report.get("building_owner_job_reallocations", 0)) == 0)
	_expect("unemployed-first owner hiring conserves every ledger",
		int(first_report.get("population_error", 1)) == 0 and
		int(first_report.get("money_error", 1)) == 0 and
		int(first_report.get("goods_error", 1)) == 0 and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_understaffed_owners_do_not_raid_each_other(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	# Small opportunity gap between two understaffed same-profession lots must
	# not thrash after the first employment settle (asymmetric hysteresis).
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.investment_max_growth_share_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var raw_stone_id := building_ids.find("stone_collector")
	var timber_id := building_ids.find("deadwood_gathering_camp")
	var slots: PackedInt64Array = catalog.building_owner_slots.duplicate()
	slots[raw_stone_id] = 1
	slots[timber_id] = 1
	catalog.building_owner_slots = slots
	for type_id in [raw_stone_id, timber_id]:
		_strip_building_inputs(catalog, type_id)
		_clear_building_climate(catalog, type_id)
		_set_building_first_output_quantity(catalog, type_id, 10000)
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var goods: PackedStringArray = catalog.good_ids
	var raw_stone_good := goods.find("raw_stone")
	var logs_good := goods.find("logs")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	# Near-equal positive opportunities so understaffed↔understaffed noise
	# stays below the raised hysteresis hurdle.
	prices[raw_stone_good] = 50000
	prices[logs_good] = 50000
	max_prices[raw_stone_good] = 50000
	max_prices[logs_good] = 50000
	# Hold the comparison prices fixed; differing commodity markets otherwise
	# turn an initially small opportunity gap into a large one during the test.
	for key in ["good_max_price_rise_q16", "good_max_price_fall_q16"]:
		var rates: PackedInt32Array = catalog[key]
		rates[raw_stone_good] = 0
		rates[logs_good] = 0
		catalog[key] = rates
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	# Match the two producer outputs and give both lots the same demand signal.
	var outputs: PackedInt32Array = catalog.building_output_good_ids.duplicate()
	outputs[catalog.building_output_offsets[timber_id]] = raw_stone_good
	catalog.building_output_good_ids = outputs
	_pin_household_need_good(catalog, "home_energy", raw_stone_good, 10000)
	var ext := _new_ext(catalog)
	_expect("understaffed-raid country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 434))
	_expect("understaffed-raid runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 434).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	_seed_resource_reserve(ext, catalog, "timber", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[raw_stone_good] = 0
	stock[logs_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([2, 1]),
		"funds": PackedInt64Array([400000000, 10000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([raw_stone_id, timber_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([2, 2]),
		"building_owner_fill": PackedInt64Array([1, 1]),
	})
	_expect("understaffed-raid fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	ext.set_economy_inspector_trace_cell(0)
	var first := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var raw_stone_group := (buildings.group_type_ids as PackedInt32Array).find(raw_stone_id)
	var timber_group := (buildings.group_type_ids as PackedInt32Array).find(timber_id)
	if raw_stone_group < 0 or timber_group < 0:
		_expect("understaffed-raid groups exist", false)
		return
	var continued := 0
	for day in range(1, 6):
		var later := _run_day(ext, day)
		continued += int(later.get("building_owner_job_reallocations", 0))
		var later_buildings: Dictionary = ext.get_building_cell_snapshot(0)
		print("  understaffed day=", day, {
			"realloc": int(later.get("building_owner_job_reallocations", 0)),
			"types": later_buildings.get("group_type_ids"),
			"projected": later_buildings.get("projected_owner_income_per_day"),
			"filled": later_buildings.get("filled_owner"),
			"output": later_buildings.get("last_output"),
			"sold": later_buildings.get("last_sold")})
	buildings = ext.get_building_cell_snapshot(0)
	var raw_stone_later := int((buildings.filled_owner as PackedInt64Array)[raw_stone_group])
	var timber_later := int((buildings.filled_owner as PackedInt64Array)[timber_group])
	_expect("understaffed owner lots do not thrash on a small opportunity gap",
		raw_stone_later + timber_later == 2 and
		raw_stone_later >= 0 and timber_later >= 0 and
		continued == 0 and
		int(first.get("population_error", 1)) == 0)
	_expect("understaffed-raid conserves every ledger",
		int(first.get("money_error", 1)) == 0 and
		int(first.get("goods_error", 1)) == 0)


func _test_understaffed_labor_flows_to_higher_opportunity(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	# slots >> population: a large opportunity gap must pull labor onto the
	# higher-opportunity vacancy, including from understaffed lower-opportunity lots.
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.investment_max_growth_share_q16 = 0
	# Keep unemployed hiring from instantly absorbing the whole pool into the
	# best lot so owner→owner understaffed flow remains observable.
	profile.employment_mobility_daily_q16 = 655
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var raw_stone_id := building_ids.find("stone_collector")
	var timber_id := building_ids.find("deadwood_gathering_camp")
	var slots: PackedInt64Array = catalog.building_owner_slots.duplicate()
	slots[raw_stone_id] = 1
	slots[timber_id] = 1
	catalog.building_owner_slots = slots
	var goods: PackedStringArray = catalog.good_ids
	var raw_stone_good := goods.find("raw_stone")
	var logs_good := goods.find("logs")
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[raw_stone_good] = 500000000
	prices[logs_good] = 5000000
	max_prices[raw_stone_good] = 500000000
	max_prices[logs_good] = 5000000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	_expect("understaffed-flow country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 445))
	_expect("understaffed-flow runtime configures", bool(ext.configure_economy(
		catalog, profile, 1, 445).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([0, 2, 1]),
		"funds": PackedInt64Array([0, 4000000, 1000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([timber_id, raw_stone_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([2, 2]),
	})
	_expect("understaffed-flow fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	var realloc_total := 0
	var understaffed_realloc_total := 0
	var raw_stone_fill := 0
	var timber_fill := 0
	var last_report: Dictionary = {}
	for day in range(0, 8):
		last_report = _run_day(ext, day)
		realloc_total += int(last_report.get("building_owner_job_reallocations", 0))
		understaffed_realloc_total += int(last_report.get(
			"building_owner_understaffed_reallocations", 0))
		var buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var raw_stone_group := (buildings.group_type_ids as PackedInt32Array).find(raw_stone_id)
		var timber_group := (buildings.group_type_ids as PackedInt32Array).find(timber_id)
		if raw_stone_group < 0 or timber_group < 0:
			_expect("understaffed-flow groups exist", false)
			return
		raw_stone_fill = int((buildings.filled_owner as PackedInt64Array)[raw_stone_group])
		timber_fill = int((buildings.filled_owner as PackedInt64Array)[timber_group])
	_expect("understaffed labor concentrates on the higher-opportunity lot",
		raw_stone_fill + timber_fill >= 1 and
		raw_stone_fill > timber_fill and
		(realloc_total > 0 or understaffed_realloc_total > 0 or raw_stone_fill >= 2) and
		int(last_report.get("population_error", 1)) == 0)
	_expect("understaffed-flow conserves every ledger",
		int(last_report.get("money_error", 1)) == 0 and
		int(last_report.get("goods_error", 1)) == 0)


func _test_unemployment_subsidy_is_reservation_income(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var unemployed_profession := int((catalog.signature_profession_ids as PackedInt32Array)[
		unemployed_sig])
	var raw_stone_id := (catalog.building_type_ids as PackedStringArray).find("stone_collector")
	_strip_building_inputs(catalog, raw_stone_id)
	_set_building_owner_slots(catalog, raw_stone_id, 1)
	_set_building_first_output_quantity(catalog, raw_stone_id, 2000)
	_pin_household_need_good(catalog, "home_energy", catalog.good_ids.find("raw_stone"), 1000)
	# A real outlet must exist for a positive offer. Keep output low enough
	# that the funded reservation income exceeds the disposable wage.
	var ext := _new_ext(catalog)
	var country_catalog := catalog.duplicate(false)
	country_catalog.erase("ok")
	var country_profile := {
		"country_runtime_mode": "ACTIVE",
		"country_light_report_enabled": false,
		"starting_technology_ids": catalog.technology_ids,
	}
	_expect("unemployment-subsidy country configures", bool(ext.configure_country(
		country_catalog, country_profile, 1, 441).get("ok", false)))
	var country_boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.unemployment_subsidy"]),
		"country_names": PackedStringArray(["Unemployment Subsidy"]),
		"country_cash": PackedInt64Array([1000000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
	}, PackedByteArray([0]))
	_expect("unemployment-subsidy country bootstraps",
		bool(country_boot.get("ok", false)))
	var country_handle := int(ext.get_country_cell_summary(0).get(
		"country_handle", 0))
	var tax_command := {
		"opcodes": PackedInt32Array([12]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([country_handle]),
		"cell_indices": PackedInt32Array([-1]),
		"aux_i32": PackedInt32Array([-1]),
		"domain_i32": PackedInt32Array([-1]),
		"position_i32": PackedInt32Array([-1]),
		"weight0_bp": PackedInt32Array([0]),
		"weight1_bp": PackedInt32Array([0]),
		"weight2_bp": PackedInt32Array([0]),
		"weight3_bp": PackedInt32Array([0]),
		"value_i64": PackedInt64Array([0]),
		"tax_kinds": PackedInt32Array([0]),
		"tax_item_indices": PackedInt32Array([unemployed_profession]),
		"tax_rate_percent": PackedInt32Array([-100]),
		"stable_ids": PackedStringArray([""]),
		"display_names": PackedStringArray([""]),
	}
	_expect("unemployment-subsidy policy commits",
		country_handle != 0 and unemployed_profession >= 0 and
		bool(ext.submit_country_commands(tax_command).get("ok", false)) and
		bool(ext.run_country_slice({"day_index": 0}).get("ok", false)))
	_expect("unemployment-subsidy economy configures", bool(ext.configure_economy(
		catalog, profile, 1, 441).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var output_edge := int((catalog.building_output_offsets as PackedInt32Array)[
		raw_stone_id])
	var output_good := int((catalog.building_output_good_ids as PackedInt32Array)[
		output_edge])
	prices[output_good] = maxi(
		maxi(1, int((catalog.good_default_price as PackedInt32Array)[output_good]) / 10),
		int(prices[output_good]) * 2 / 3)
	stock[output_good] = 1
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([1000000, 1000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([raw_stone_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("unemployment-subsidy fixture bootstraps", bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var unemployed_row := _row_for_signature(population, unemployed_sig)
	var subsidy_paid := _sum_i64(ext.get_country_fiscal_snapshot(
		country_handle).get("subsidy_paid", PackedInt64Array()))
	var owner_filled := int((buildings.filled_owner as PackedInt64Array)[0])
	var opportunity_values: PackedInt64Array = \
		buildings.opportunity_owner_income_per_day
	var opportunity := int(opportunity_values[0])
	var unemployed_population := int((population.populations as PackedInt64Array)[
		unemployed_row]) if unemployed_row >= 0 else 0
	_expect("funded unemployment subsidy is job reservation income",
		opportunity > 0 and subsidy_paid > opportunity and owner_filled == 0 and
		unemployed_population == 1)
	_expect("funded unemployment subsidy remains a fiscal transfer",
		subsidy_paid > 0 and int(report.get("money_error", 1)) == 0 and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_endogenous_owner_investment(source_catalog: Dictionary,
		source_profile: Dictionary, scarce_materials: bool = false, unaffordable: bool = false) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	# These legacy policy values remain serializable, but no longer veto a
	# profitable candidate merely because pressure/utilization is below them.
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var hunting_id := building_ids.find("stone_age_hunting_camp")
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	_require_materials_for_primitive_collectors(catalog, tool_good)
	_block_construction_except(catalog, PackedInt32Array([knapping_id]),
		_luxury_blocking_good(catalog))
	_minimize_household_good_demand(catalog, tool_good)
	# The hunting camp normally allows substitutes. Pin the local
	# tool sink so knapping sees a positive, unsaturated gap.
	_ensure_building_input(catalog, hunting_id, tool_good, 100, 65536)
	_pin_building_input_candidates(catalog, deadwood_id, tool_good)
	var material_good := goods.find("clay")
	if scarce_materials:
		# Separate the construction-only signal from the daily maintenance
		# generated from the same bill when no explicit upkeep is authored.
		var upkeep: PackedInt32Array = catalog.building_maintenance_offsets
		var upkeep_goods: PackedInt32Array = catalog.building_maintenance_good_ids
		var upkeep_qty: PackedInt64Array = catalog.building_maintenance_quantities
		upkeep_goods.insert(upkeep[knapping_id], goods.find("logs"))
		upkeep_qty.insert(upkeep[knapping_id], 1)
		for i in range(knapping_id + 1, upkeep.size()):
			upkeep[i] += 1
		catalog.building_maintenance_offsets = upkeep
		catalog.building_maintenance_good_ids = upkeep_goods
		catalog.building_maintenance_quantities = upkeep_qty
		var offsets: PackedInt32Array = catalog.building_construction_offsets
		var construction_goods: PackedInt32Array = catalog.building_construction_good_ids
		var quantities: PackedInt64Array = catalog.building_construction_quantities
		for edge in range(offsets[knapping_id], offsets[knapping_id + 1]):
			construction_goods[edge] = material_good
			quantities[edge] = 1000000000000 if unaffordable else 49500
		catalog.building_construction_good_ids = construction_goods
		catalog.building_construction_quantities = quantities
		_sync_construction_candidates(catalog)
	var ext := _new_ext(catalog)
	_expect("owner-investment country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 285))
	_expect("owner-investment runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 285).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var wild_game_resource := resource_ids.find("wild_game")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var wild_game_reserve: int = int(ext.component_id(StringName(
		reserve_slots[wild_game_resource])))
	ext.write_f32_range(wild_game_reserve, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	_zero_tool_good_stock(catalog, stock)
	# Soft complements only procure when some stock can be drawn; keep a
	# buffer far below combined hunting+timber demand so knapping still sees
	# a positive, unsaturated gap.
	stock[tool_good] = 250
	if scarce_materials:
		stock[material_good] = 0
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[tool_good] = int((catalog.good_reference_max_price as PackedInt32Array)[tool_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 23, 1]),
		"funds": PackedInt64Array([100000, 530000000, 100000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0, 0]),
		"building_type_ids": PackedInt32Array([
			knapping_id, hunting_id, deadwood_id]),
		"building_owner_signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([2, 10, 3]),
	})
	_expect("owner-investment settlement bootstraps", bool(boot.get("ok", false)))
	_expect("owner-investment diagnostic trace registers", bool(
		ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	if scarce_materials:
		var demand_seen := false
		var ema_seen := false
		var target_seen := false
		var ledgers_ok := true
		var bounded := true
		var maintenance_baseline := 0
		var price_responded := false
		var opening_price := _good_value(ext.get_market_cell_snapshot(0), "price", goods[material_good])
		for day in range(8):
			var report := _run_day(ext, day)
			var market: Dictionary = ext.get_market_cell_snapshot(0)
			var material_demand := _good_value(market, "desired_business_demand", goods[material_good])
			if day == 0: maintenance_baseline = material_demand
			bounded = bounded and material_demand <= (maintenance_baseline if unaffordable else 49500)
			price_responded = price_responded or _good_value(market, "price", goods[material_good]) > opening_price
			demand_seen = demand_seen or _good_value(market, "desired_business_demand", goods[material_good]) > 0
			ema_seen = ema_seen or _good_value(market, "business_demand_ema", goods[material_good]) > 0
			target_seen = target_seen or _good_value(market, "merchant_inventory_target", goods[material_good]) >= 49500
			ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 and int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0
		if unaffordable:
			_expect("unaffordable construction adds no demand above existing maintenance", bounded and maintenance_baseline == 0)
			_expect("unaffordable construction conserves ledgers", ledgers_ok)
			return
		_expect("ordinary workshop material shortage reaches desired demand", demand_seen)
		_expect("ordinary workshop material demand reaches business EMA", ema_seen)
		_expect("ordinary workshop material demand reaches merchant target", target_seen)
		_expect("ordinary material price responds to demand", price_responded)
		_expect("material quote retries do not multiply one-building demand", bounded)
		_expect("ordinary workshop material demand conserves ledgers", ledgers_ok)
		return
	var day0 := _run_day(ext, 0)
	var pop0: Dictionary = ext.get_population_cell_snapshot(0)
	var artisan_row0 := _row_for_signature(pop0, artisan_sig)
	var artisan_population0 := int((pop0.populations as PackedInt64Array)[artisan_row0]) \
		if artisan_row0 >= 0 else 0
	_expect("employment fills the existing profitable owner opening first",
		int(day0.get("building_investments_started", 0)) == 0 and
		int(day0.get("building_investment_candidates", 0)) == 0 and
		int(day0.get("building_owner_mobility", 0)) == 0 and
		int(day0.get("building_investment_capital_transferred", 0)) == 0 and
		artisan_population0 == 2)
	_expect("existing owner-opening employment conserves every ledger",
		int(day0.get("population_error", 1)) == 0 and
		int(day0.get("money_error", 1)) == 0 and
		int(day0.get("goods_error", 1)) == 0)
	_run_day(ext, 1)
	var count_before_review := _sum_i64(ext.get_building_cell_snapshot(0).building_counts_by_type)
	var investment_day := _run_day(ext, 2)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var total_building_count := 0
	for count in buildings.building_counts_by_type as PackedInt64Array:
		total_building_count += int(count)
	var diagnostic_type_ids: PackedInt32Array = buildings.get(
		"investment_candidate_type_ids", PackedInt32Array())
	var knapping_diagnostic := diagnostic_type_ids.find(knapping_id)
	var driver_goods: PackedInt32Array = buildings.get(
		"investment_candidate_driver_good_id", PackedInt32Array())
	var driver_pressures: PackedInt64Array = buildings.get(
		"investment_candidate_driver_pressure_q16", PackedInt64Array())
	var candidate_shortages: PackedInt64Array = buildings.get(
		"investment_candidate_shortage_q16", PackedInt64Array())
	var driver_utilizations: PackedInt64Array = buildings.get(
		"investment_candidate_driver_utilization_q16", PackedInt64Array())
	var diagnostic_rejections: PackedInt32Array = buildings.get(
		"investment_candidate_rejection_reasons", PackedInt32Array())
	var legacy_gate_rejected_positive_signal := false
	for diagnostic_idx in range(diagnostic_type_ids.size()):
		if int(driver_utilizations[diagnostic_idx]) > 0 and int(
				diagnostic_rejections[diagnostic_idx]) in [6, 7, 15]:
			legacy_gate_rejected_positive_signal = true
	_expect("profitable unlocked-building investment transitions its sponsor and starts construction",
		int(investment_day.get("building_investments_started", 0)) >= 1 and
		int(investment_day.get("building_investments_started", 0)) <= 4 and
		int(investment_day.get("building_investment_candidates", 0)) >=
			int(investment_day.get("building_investments_started", 0)) and
		int(investment_day.get("building_owner_mobility", 0)) >= 1 and
		int(investment_day.get("building_investment_capital_transferred", 0)) > 0 and
		String(investment_day.get("building_investment_model", "")) ==
			"endogenous_owner_portfolio_v9" and
		int(investment_day.get("investment_max_growth_share_q16", 0)) == 16384 and
		int(investment_day.get("investment_new_type_seed_buildings", 0)) == 1 and
		int(investment_day.get(
			"investment_merchant_transition_min_improvement_q16", 0)) == 32768 and
		int(investment_day.get("construction_goods_consumed", 0)) > 0 and
		int(investment_day.get("building_investment_portfolios_started", 0)) == 1 and
		int(investment_day.get("building_investment_types_started", 0)) ==
			int(investment_day.get("building_investments_started", 0)) and
		int(investment_day.get("building_investment_max_type_owner_share_q16", 65537)) <=
			(32768 if int(investment_day.get("building_investment_types_started", 0)) >= 2
			else 65536) and
		total_building_count == count_before_review +
			int(investment_day.get("building_investment_buildings_started", 0)))
	_expect("investment v9 publishes one consistent marginal-output driver",
		knapping_diagnostic >= 0 and
		int(driver_goods[knapping_diagnostic]) == tool_good and
		int(driver_pressures[knapping_diagnostic]) ==
			int(candidate_shortages[knapping_diagnostic]))
	_expect("legacy signal thresholds and sales ratios do not veto positive marginal demand",
		not legacy_gate_rejected_positive_signal and knapping_diagnostic >= 0 and
		int(diagnostic_rejections[knapping_diagnostic]) == 0 and
		int(driver_pressures[knapping_diagnostic]) > 0 and
		int(driver_utilizations[knapping_diagnostic]) > 0)
	_expect("endogenous construction conserves every ledger",
		int(investment_day.get("population_error", 1)) == 0 and
		int(investment_day.get("money_error", 1)) == 0 and
		int(investment_day.get("goods_error", 1)) == 0)
	var invested_total := total_building_count
	var day31 := _run_day(ext, 3)
	buildings = ext.get_building_cell_snapshot(0)
	total_building_count = 0
	for count in buildings.building_counts_by_type as PackedInt64Array:
		total_building_count += int(count)
	_expect("non-review day prevents repeat expansion",
		int(day31.get("building_investments_started", 0)) == 0 and
		total_building_count == invested_total)


# Use a second existing mine with the same deposit and output SKU. The two
# producers must compete for the same orders without aliasing a building type.
func _coal_challenger(catalog: Dictionary) -> int:
	var cheap_id := (catalog.building_type_ids as PackedStringArray).find(
		"gold_mine")
	var coal_id: int = catalog.building_type_ids.find("coal_mine")
	catalog.building_owner_profession_ids[cheap_id] = catalog.building_owner_profession_ids[coal_id]
	# Keep only tools mandatory on both mines. Hardening the gold mine's
	# optional equipment would require a live electricity supply as well.
	_set_building_input_required_q16(catalog, cheap_id, 0)
	catalog.building_input_required_q16[catalog.building_input_offsets[cheap_id]] = 65536
	_set_building_input_required_q16(catalog, coal_id, 65536)
	# The input cost advantage must cover the larger crew's wages.
	_set_building_input_quantity(catalog, cheap_id, 100)
	_set_building_input_quantity(catalog, coal_id, 10000)
	var outputs: PackedInt32Array = catalog.building_output_good_ids.duplicate()
	outputs[catalog.building_output_offsets[cheap_id]] = catalog.good_ids.find("coal")
	catalog.building_output_good_ids = outputs
	var deposits: PackedInt32Array = catalog.building_production_resource_ids.duplicate()
	deposits[catalog.building_resource_offsets[cheap_id]] = catalog.building_resource_ids.find("coal")
	catalog.building_production_resource_ids = deposits
	return cheap_id


func _test_merit_order_offtake_prefers_low_unit_cost(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.producer_support_monthly_cap_q16 = 0
	profile.family_runtime_mode = "OFF"
	var cheap_id := _coal_challenger(catalog)
	var expensive_id := (catalog.building_type_ids as PackedStringArray).find(
		"coal_mine")
	# Compare equal output units; authored mine scales are intentionally different.
	_set_building_first_output_quantity(catalog, cheap_id, 1000000)
	_set_building_first_output_quantity(catalog, expensive_id, 1000000)
	var input_offsets: PackedInt32Array = catalog.building_input_offsets
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	var input_stock_good := int(candidate_goods[int(candidate_offsets[int(input_offsets[cheap_id])])])
	var ext := _new_ext(catalog)
	_expect("merit-order country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9240))
	_expect("merit-order runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9240).get("ok", false)))
	var coal_reserve_resource := (catalog.building_resource_ids as PackedStringArray).find("coal")
	var coal_reserve_slot := int(ext.component_id(StringName(
		(catalog.building_resource_reserve_slots as PackedStringArray)[coal_reserve_resource])))
	ext.write_f32_range(coal_reserve_slot, 0, PackedFloat32Array([1000000000000.0]))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("landlord|default")
	var worker_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000000)
	stock[input_stock_good] = 1000000000
	stock[goods.find("coal")] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([12, 80, 10, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000, 1000000, 250000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([cheap_id, expensive_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig, owner_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("merit-order settlement bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var types: PackedInt32Array = buildings.group_type_ids
	var sold: PackedInt64Array = buildings.last_sold
	var output: PackedInt64Array = buildings.last_output
	var cheap_row := types.find(cheap_id)
	var expensive_row := types.find(expensive_id)
	var cheap_sold := int(sold[cheap_row]) if cheap_row >= 0 else -1
	var expensive_sold := int(sold[expensive_row]) if expensive_row >= 0 else -1
	var cheap_output := int(output[cheap_row]) if cheap_row >= 0 else 0
	var expensive_output := int(output[expensive_row]) if expensive_row >= 0 else 0
	_expect("low-cost plant captures merchant quota before high-cost leftover",
		cheap_row >= 0 and expensive_row >= 0 and
		cheap_output > 0 and expensive_output > 0 and
		int(buildings.last_market_receipt[cheap_row]) > 0 and
		int(buildings.last_market_receipt[expensive_row]) == 0 and
		int(report.get("production_output_supported", 0)) > 0)
	_expect("merit-order offtake conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_cost_advantage_displaces_covered_incumbents(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 0
	profile.family_runtime_mode = "OFF"
	profile.merchant_market_making_days_q16 = 1966080
	var cheap_id := _coal_challenger(catalog)
	_set_building_first_output_quantity(catalog, cheap_id, 265200)
	var expensive_id := (catalog.building_type_ids as PackedStringArray).find(
		"coal_mine")
	var blocking_good := _luxury_blocking_good(catalog)
	_block_construction_except(catalog, PackedInt32Array([cheap_id]), blocking_good)
	var input_offsets: PackedInt32Array = catalog.building_input_offsets
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	var input_stock_good := int(candidate_goods[int(candidate_offsets[int(input_offsets[cheap_id])])])
	var ext := _new_ext(catalog)
	_expect("displacement country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9241))
	_expect("displacement runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9241).get("ok", false)))
	var coal_reserve_resource := (catalog.building_resource_ids as PackedStringArray).find("coal")
	var coal_reserve_slot := int(ext.component_id(StringName(
		(catalog.building_resource_reserve_slots as PackedStringArray)[coal_reserve_resource])))
	ext.write_f32_range(coal_reserve_slot, 0, PackedFloat32Array([1000000000.0]))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("landlord|default")
	var worker_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000000)
	stock[input_stock_good] = 1000000000
	stock[goods.find("coal")] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([12, 160, 20, 4]),
		"funds": PackedInt64Array([
			5000000000, 10000000, 10000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([expensive_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([6]),
	})
	_expect("displacement settlement bootstraps", bool(boot.get("ok", false)))
	_expect("displacement diagnostic trace registers", bool(
		ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	_run_day(ext, 0)
	_run_day(ext, 1)
	var review := _run_day(ext, 2)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var diagnostic_types: PackedInt32Array = buildings.get(
		"investment_candidate_type_ids", PackedInt32Array())
	var diagnostic_rejections: PackedInt32Array = buildings.get(
		"investment_candidate_rejection_reasons", PackedInt32Array())
	var stealable: PackedInt64Array = buildings.get(
		"investment_candidate_stealable", PackedInt64Array())
	var challenger_row := diagnostic_types.find(cheap_id)
	var pending_types: PackedInt32Array = buildings.get(
		"construction_type_ids", PackedInt32Array())
	var challenger_pending := pending_types.find(cheap_id) >= 0
	var challenger_reject := int(diagnostic_rejections[challenger_row]) if challenger_row >= 0 else -1
	var challenger_stealable := int(stealable[challenger_row]) if challenger_row >= 0 else -1
	print("  displacement candidates=", {
		"types": diagnostic_types,
		"reject": diagnostic_rejections,
		"stealable": stealable,
		"challenger_cost": buildings.get("investment_candidate_challenger_unit_cost"),
		"incumbent_cost": buildings.get("investment_candidate_incumbent_unit_cost"),
		"required": buildings.get("investment_candidate_required_capital"),
		"profit": buildings.get("investment_candidate_projected_profit_per_day"),
		"driver": buildings.get("investment_candidate_driver_good_id"),
		"driver_pressure": buildings.get("investment_candidate_driver_pressure_q16")})
	if challenger_row >= 0:
		print("  displacement steam row=", {
			"reject": int(diagnostic_rejections[challenger_row]),
			"stealable": int(stealable[challenger_row]),
			"challenger_cost": int((buildings.get("investment_candidate_challenger_unit_cost") as PackedInt64Array)[challenger_row]),
			"incumbent_cost": int((buildings.get("investment_candidate_incumbent_unit_cost") as PackedInt64Array)[challenger_row]),
			"required": int((buildings.get("investment_candidate_required_capital") as PackedInt64Array)[challenger_row]),
			"profit": int((buildings.get("investment_candidate_projected_profit_per_day") as PackedInt64Array)[challenger_row]),
			"driver": int((buildings.get("investment_candidate_driver_good_id") as PackedInt32Array)[challenger_row])})
	print("  displacement incumbents=", {
		"types": buildings.get("group_type_ids"),
		"counts": buildings.get("building_counts"),
		"capacity": buildings.get("last_capacity_q16"),
		"output": buildings.get("last_output"),
		"op_cost": buildings.get("last_operating_cost"),
		"state": buildings.get("operating_state")})
	if challenger_row < 0 or challenger_reject == 15 or challenger_reject == 18 or challenger_stealable <= 0 \
			or not (challenger_pending or
				int(review.get("building_investment_displacement_starts", 0)) >= 1 or
				int((buildings.building_counts_by_type as PackedInt64Array)[cheap_id]) > 0):
		print("  displacement debug=", {
			"challenger_row": challenger_row,
			"reject": challenger_reject,
			"stealable": challenger_stealable,
			"pending": challenger_pending,
			"starts": int(review.get("building_investment_displacement_starts", -1)),
			"catchup_cells": int(review.get("building_investment_employment_catchup_cells", -1)),
			"cheap_count": int((buildings.building_counts_by_type as PackedInt64Array)[cheap_id]),
		})
	_expect("cheaper unlocked type can displace covered high-cost incumbents",
		challenger_row >= 0 and
		int(diagnostic_rejections[challenger_row]) != 15 and
		int(diagnostic_rejections[challenger_row]) != 18 and
		int(stealable[challenger_row]) > 0 and
		(challenger_pending or
			int(review.get("building_investment_displacement_starts", 0)) >= 1 or
			int((buildings.building_counts_by_type as PackedInt64Array)[cheap_id]) > 0))
	_expect("displacement investment conserves every ledger",
		int(review.get("population_error", 1)) == 0 and
		int(review.get("money_error", 1)) == 0 and
		int(review.get("goods_error", 1)) == 0)


func _test_first_research_building_auto_investment(source_catalog: Dictionary,
		source_profile: Dictionary, scarce_materials: bool = false) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.market_cycle_days = 5
	profile.market_runtime_mode = "ACTIVE"
	profile.family_runtime_mode = "OFF"
	profile.economy_cadence_force_market_days = 5
	profile.economy_cadence_force_slow_days = 10
	profile.economy_cadence_force_investment_days = 10
	profile.investment_review_days = 10
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0

	var building_ids: PackedStringArray = catalog.building_type_ids
	var technology_ids: PackedStringArray = catalog.technology_ids
	var signatures: PackedStringArray = catalog.signature_keys
	var goods: PackedStringArray = catalog.good_ids
	var oral_memory_id := building_ids.find("early_knowledge_institution")
	var gathering_id := building_ids.find("gathering_ground")
	var oral_memory_technology := technology_ids.find("tech.oral_memory_practice")
	var early_knowledge_technology := technology_ids.find("tech.early_knowledge_institution")
	var wild_flax_technology := technology_ids.find("tech.wild_flax_collection")
	var gathering_technology := technology_ids.find("tech.gathering")
	var queued_technology := technology_ids.find("tech.natural_observation")
	var research_good := goods.find("technology_points")
	var scholar_sig := signatures.find("scholar|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var domain_indices: PackedInt32Array = catalog.technology_domain_indices
	var research_domain := int(domain_indices[queued_technology]) \
		if queued_technology >= 0 and queued_technology < domain_indices.size() else 0
	_expect("first-research fixture catalog contains the required entries",
		oral_memory_id >= 0 and gathering_id >= 0 and
		oral_memory_technology >= 0 and early_knowledge_technology >= 0 and wild_flax_technology >= 0 and gathering_technology >= 0 and
		queued_technology >= 0 and research_good >= 0 and
		scholar_sig >= 0 and forager_sig >= 0 and merchant_sig >= 0)
	if oral_memory_id < 0 or gathering_id < 0 or oral_memory_technology < 0 \
			or early_knowledge_technology < 0 or wild_flax_technology < 0 or gathering_technology < 0 \
			or queued_technology < 0 or research_good < 0 \
			or scholar_sig < 0 or forager_sig < 0 or merchant_sig < 0:
		return
	_block_construction_except(catalog, PackedInt32Array([oral_memory_id]),
		_luxury_blocking_good(catalog))

	var logs_good := goods.find("logs")
	if scarce_materials:
		_set_single_construction_material(catalog, oral_memory_id, logs_good, 49500)
	var ext := _new_ext(catalog)
	var country_catalog := catalog.duplicate(false)
	country_catalog.erase("ok")
	var country_profile := {
		"country_runtime_mode": "ACTIVE",
		"country_light_report_enabled": false,
		"starting_technology_ids": PackedStringArray([
			"tech.oral_memory_practice", "tech.early_knowledge_institution",
			"tech.wild_flax_collection", "tech.gathering"]),
	}
	_expect("first-research country configures", bool(ext.configure_country(
		country_catalog, country_profile, 1, 4285).get("ok", false)))
	var country_boot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.first_research"]),
		"country_names": PackedStringArray(["First Research"]),
		"country_cash": PackedInt64Array([1000000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, 4]),
		"technology_indices": PackedInt32Array([
			oral_memory_technology, early_knowledge_technology,
			wild_flax_technology, gathering_technology]),
		"discovered_technology_offsets": PackedInt32Array([0, 5]),
		"discovered_technology_indices": PackedInt32Array([
			oral_memory_technology, early_knowledge_technology,
			wild_flax_technology, gathering_technology, queued_technology]),
	}, PackedByteArray([0]))
	_expect("first-research country bootstraps", bool(country_boot.get("ok", false)))
	var country_handle := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var research_commands := {
		"opcodes": PackedInt32Array([6, 9]),
		"effective_days": PackedInt64Array([0, 0]),
		"sequences": PackedInt64Array([1, 2]),
		"target_handles": PackedInt64Array([country_handle, country_handle]),
		"cell_indices": PackedInt32Array([-1, -1]),
		"aux_i32": PackedInt32Array([queued_technology, 1]),
		"domain_i32": PackedInt32Array([research_domain, -1]),
		"position_i32": PackedInt32Array([-1, -1]),
		"weight0_bp": PackedInt32Array([0, 0]),
		"weight1_bp": PackedInt32Array([0, 0]),
		"weight2_bp": PackedInt32Array([0, 0]),
		"weight3_bp": PackedInt32Array([0, 0]),
		"value_i64": PackedInt64Array([0, 1000000]),
		"tax_kinds": PackedInt32Array([-1, -1]),
		"tax_item_indices": PackedInt32Array([-1, -1]),
		"tax_rate_percent": PackedInt32Array([0, 0]),
		"stable_ids": PackedStringArray(["", ""]),
		"display_names": PackedStringArray(["", ""]),
	}
	var commands: Dictionary = ext.submit_country_commands(research_commands)
	var research_country_report: Dictionary = ext.run_country_slice({"day_index": 0})
	_expect("first-research queue and automatic procurement commit",
		country_handle != 0 and bool(commands.get("ok", false)) and
		bool(research_country_report.get("ok", false)))

	_expect("first-research economy configures", bool(ext.configure_economy(
		catalog, profile, 1, 4285).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	stock[research_good] = 0
	if scarce_materials:
		stock[logs_good] = 10000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			scholar_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([20, 10, 1]),
		"funds": PackedInt64Array([1000000000, 1000000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("first-research economy fixture bootstraps", bool(boot.get("ok", false)))
	ext.set_economy_inspector_trace_cell(0)
	var opening_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("first-research fixture starts without a research building",
		int((opening_buildings.building_counts_by_type as PackedInt64Array)[
			oral_memory_id]) == 0 and _good_value(
			ext.get_market_cell_snapshot(0), "stock", "technology_points") == 0)

	var first_research_start := -1
	var first_research_report := {}
	var ledgers_ok := true
	var material_shortage_seen := false
	var research_output_seen := false
	for day in range(16 if scarce_materials else 5):
		if scarce_materials and day in [1, 2]:
			var toggle := {}
			for key in research_commands:
				toggle[key] = research_commands[key].slice(1, 2)
			toggle.effective_days = PackedInt64Array([day * 5])
			toggle.sequences = PackedInt64Array([1000 + day])
			toggle.aux_i32 = PackedInt32Array([0 if day == 1 else 1])
			_expect("research procurement toggle queues", bool(ext.submit_country_commands(toggle).get("ok", false)))
			_expect("research procurement toggle commits", bool(ext.run_country_slice({"day_index": day * 5}).get("ok", false)))
		if scarce_materials and day > 2 and day < 9:
			_expect("research materials arrive incrementally", bool(ext.submit_economy_commands({
				"opcodes": PackedInt32Array([4]),
				"effective_days": PackedInt64Array([day * 5]),
				"sequences": PackedInt64Array([100 + day]),
				"target_handles": PackedInt64Array([0]),
				"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([logs_good]),
				"i64_0": PackedInt64Array([10000]), "i64_1": PackedInt64Array([0]),
			}).get("ok", false)))
		var report := _run_day(ext, day)
		var day_buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var day_types: PackedInt32Array = day_buildings.get("group_type_ids", PackedInt32Array())
		for group in day_types.size():
			if day_types[group] == oral_memory_id:
				research_output_seen = research_output_seen or int(day_buildings.last_output[group]) > 0
		if scarce_materials:
			var candidate_types: PackedInt32Array = day_buildings.investment_candidate_type_ids
			var candidate_row := candidate_types.find(oral_memory_id)
			material_shortage_seen = material_shortage_seen or (candidate_row >= 0 and
				int(day_buildings.investment_candidate_rejection_reasons[candidate_row]) == 12)
		if scarce_materials and day == 1:
			_expect("disabled procurement releases first-research reserve",
				_good_value(ext.get_market_cell_snapshot(0), "construction_material_reserve", "logs") < 49500)
		if scarce_materials and day == 0:
			var market: Dictionary = ext.get_market_cell_snapshot(0)
			var diagnostic: Dictionary = ext.get_building_cell_snapshot(0)
			_expect("first research reserves a full construction bundle",
				_good_value(market, "construction_material_reserve", "logs") >= 49500)
			_expect("research reserve reaches merchant procurement target",
				_good_value(market, "merchant_inventory_target", "logs") >= 49500)
			_expect("research does not build without materials",
				int(diagnostic.building_counts_by_type[oral_memory_id]) == 0)
		ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 and \
			int(report.get("money_error", 1)) == 0 and \
			int(report.get("goods_error", 1)) == 0
		if int(report.get("building_investments_started", 0)) > 0 and \
				first_research_start < 0:
			first_research_start = day
			first_research_report = report

	var final_buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var m7_types: PackedInt32Array = final_buildings.get("investment_candidate_type_ids", PackedInt32Array())
	var m7_row := m7_types.find(oral_memory_id)
	_expect("automatic investment starts the first research building",
		first_research_start >= 0 and
		int(first_research_report.get("building_investments_started", 0)) >= 1)
	_expect("first research building is committed after investment",
		int((final_buildings.building_counts_by_type as PackedInt64Array)[
			oral_memory_id]) >= 1)
	_expect("research auto-investment preserves every ledger", ledgers_ok)
	if scarce_materials:
		_expect("unbuilt research reports material shortage instead of success", material_shortage_seen)
		_expect("new research institution employs owners and produces", research_output_seen)


func _test_high_unemployment_investment_catchup(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.investment_review_days = 30
	profile.economy_cadence_force_slow_days = 30
	profile.economy_cadence_force_investment_days = 30
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	profile.merchant_market_making_days_q16 = 1966080
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var hunting_id := building_ids.find("stone_age_hunting_camp")
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	_block_construction_except(
		catalog, PackedInt32Array([knapping_id, hunting_id, deadwood_id]),
		_luxury_blocking_good(catalog))
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	_set_building_first_output_quantity(catalog, knapping_id, 300)
	_strip_building_inputs(catalog, knapping_id)
	_ensure_building_input(catalog, knapping_id, goods.find("raw_stone"), 1, 65536)
	_pin_household_need_good(catalog, "household_goods", tool_good, 3000)
	_pin_household_need_good(catalog, "staple_food", goods.find("meat"), 1000)
	_pin_household_need_good(catalog, "home_energy", goods.find("logs"), 1000)
	# Hold output prices while testing job creation; market price adjustment
	# has separate regressions. The demand and purchases remain real.
	for key in ["good_max_price_rise_q16", "good_max_price_fall_q16"]:
		var rates: PackedInt32Array = catalog[key].duplicate()
		for good in [tool_good, goods.find("meat"), goods.find("logs")]:
			rates[good] = 0
		catalog[key] = rates
	_strip_building_inputs(catalog, deadwood_id)
	_set_building_owner_slots(catalog, hunting_id, 2)
	_set_building_owner_slots(catalog, deadwood_id, 1)
	var ext := _new_ext(catalog)
	_expect("employment-catchup country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9035))
	_expect("employment-catchup runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9035).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "wild_game", 1000000000.0)
	_seed_resource_reserve(ext, catalog, "timber", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	_zero_tool_good_stock(catalog, stock)
	stock[goods.find("meat")] = 0
	stock[goods.find("logs")] = 0
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[tool_good] = int((catalog.good_reference_max_price as PackedInt32Array)[tool_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 23, 35, 1]),
		"funds": PackedInt64Array([
			1000000, 23000000, 35, 1000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0, 0]),
		"building_type_ids": PackedInt32Array([
			knapping_id, hunting_id, deadwood_id]),
		"building_owner_signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([2, 10, 3]),
	})
	_expect("employment-catchup fixture injects 35 additional unemployed",
		bool(boot.get("ok", false)))
	if not bool(boot.get("ok", false)):
		return
	ext.set_economy_inspector_trace_cell(0)
	var first_start_day := -1
	var catchup_seen := false
	var jobs_started := 0
	var ledgers_ok := true
	for epoch in range(74):
		var report := _run_day(ext, epoch)
		var simulation_day := epoch * 5
		if int(report.get("building_investment_employment_catchup_cells", 0)) > 0:
			var catchup_buildings: Dictionary = ext.get_building_cell_snapshot(0)
			var catchup_types: PackedInt32Array = catchup_buildings.get(
				"investment_candidate_type_ids", PackedInt32Array())
			var catchup_rows: Array = []
			for catchup_type in [knapping_id, hunting_id, deadwood_id]:
				var catchup_row := catchup_types.find(catchup_type)
				if catchup_row >= 0:
					catchup_rows.append({
						"type": catchup_type,
						"reject": int((catchup_buildings.investment_candidate_rejection_reasons as PackedInt32Array)[catchup_row]),
						"required": int((catchup_buildings.investment_candidate_required_capital as PackedInt64Array)[catchup_row]),
						"profit": int((catchup_buildings.investment_candidate_projected_profit_per_day as PackedInt64Array)[catchup_row]),
						"pressure": int((catchup_buildings.investment_candidate_driver_pressure_q16 as PackedInt64Array)[catchup_row])})
			print("  catchup review=", simulation_day, {
				"rows": catchup_rows,
				"jobs": int(report.get("building_investment_jobs_started", 0)),
				"credit_budget": int(report.get("merchant_credit_budget", 0)),
				"credit_committed": int(report.get("merchant_credit_committed", 0)),
				"credit_drawn": int(report.get("merchant_credit_drawn", 0))})
		if int(report.get("building_investment_jobs_started", 0)) > 0:
			jobs_started += int(report.get("building_investment_jobs_started", 0))
			if first_start_day < 0:
				first_start_day = simulation_day
		catchup_seen = catchup_seen or int(report.get(
			"building_investment_employment_catchup_cells", 0)) > 0
		ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 and \
			int(report.get("money_error", 1)) == 0 and \
			int(report.get("goods_error", 1)) == 0
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var total_population := _sum_i64(population.get(
		"populations", PackedInt64Array()))
	var unemployed_population := _sum_i64(population.get(
		"unemployed_by_cohort", PackedInt64Array()))
	# Entry professions may self-fund the startup from their own carried
	# savings, so merchant credit is no longer a required part of catch-up.
	_expect("high unemployment activates catch-up and starts jobs within 30 days",
		catchup_seen and jobs_started > 0 and first_start_day > 0 and
		first_start_day <= 30)
	_expect("employment catch-up lowers unemployment strictly below 25 percent in 365 days",
		total_population == 60 and unemployed_population * 4 < total_population)
	_expect("employment-catchup regression conserves every ledger", ledgers_ok)


func _test_collector_endogenous_investment(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var lumber_id := building_ids.find("lumber_plant")
	var timber_id := building_ids.find("timber_collector")
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	_block_construction_except(catalog, PackedInt32Array([lumber_id, timber_id]),
		_luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("collector-investment country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 286))
	_expect("collector-investment runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 286).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var timber_resource := resource_ids.find("timber")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var timber_slot := int(ext.component_id(StringName(reserve_slots[timber_resource])))
	ext.write_f32_range(timber_slot, 0, PackedFloat32Array([1000000000.0]))
	var goods: PackedStringArray = catalog.good_ids
	var logs_good := goods.find("logs")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[logs_good] = 0
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[logs_good] = int((catalog.good_reference_max_price as PackedInt32Array)[logs_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 20, 1]),
		"funds": PackedInt64Array([300000000, 900000000, 300000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([lumber_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("collector-investment fixture bootstraps", bool(boot.get("ok", false)))
	_expect("collector-investment diagnostic trace registers", bool(
		ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var report := {}
	for day in range(3):
		report = _run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var diagnostic_types: PackedInt32Array = buildings.investment_candidate_type_ids
	var diagnostic_rejections: PackedInt32Array = \
		buildings.investment_candidate_rejection_reasons
	var timber_diagnostic := diagnostic_types.find(timber_id)
	_expect("logs demand can fund and construct a local timber collector",
		timber_diagnostic >= 0 and
		int(diagnostic_rejections[timber_diagnostic]) != 17 and
		int((buildings.building_counts_by_type as PackedInt64Array)[timber_id]) > 0 and
		int(report.get("building_investments_started", 0)) >= 1)
	_expect("collector investment conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_construction_substitute_price_caps_investment_batch(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	# 一次批量投资多座，才可能出现「首选建材只够前几座、后面被迫买昂贵替代
	# 品」的批量抬价。这是 building_investment_cost_preflight_drift 的成因。
	profile.investment_new_type_seed_buildings = 4
	profile.investment_gap_fill_share_q16 = 65536
	var building_ids: PackedStringArray = catalog.building_type_ids
	var lumber_id := building_ids.find("lumber_plant")
	var timber_id := building_ids.find("timber_collector")
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var logs_good := goods.find("logs")
	var cheap_good := goods.find("clay")
	var costly_good := goods.find("advanced_chips")
	_block_construction_except(catalog, PackedInt32Array([lumber_id, timber_id]),
		_luxury_blocking_good(catalog))
	_replace_building_construction_with_substitute(catalog, timber_id,
		cheap_good, costly_good, 1000)
	_set_building_owner_slots(catalog, timber_id, 1)
	_set_building_input_quantity(catalog, lumber_id, 1000000)
	_pin_household_need_good(catalog, "home_energy", logs_good, 6000)
	var ext := _new_ext(catalog)
	_expect("substitute-price country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 287))
	_expect("substitute-price runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 287).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var timber_resource := resource_ids.find("timber")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var timber_slot := int(ext.component_id(StringName(reserve_slots[timber_resource])))
	ext.write_f32_range(timber_slot, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[logs_good] = 0
	# 便宜的首选建材只够批量里的前一小部分，昂贵的替代品供应充足。
	stock[cheap_good] = 1000
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price
	prices[logs_good] = int(max_prices[logs_good])
	prices[costly_good] = int(max_prices[costly_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, unemployed_sig, merchant_sig]),
		"population": PackedInt64Array([1, 20, 1]),
		"funds": PackedInt64Array([30000000, 90000000, 30000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([lumber_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("substitute-price fixture bootstraps", bool(boot.get("ok", false)))
	var report := {}
	var capital_limited := 0
	for day in range(3):
		report = _run_day(ext, day)
		capital_limited += int(report.get("building_investment_capital_limited", 0))
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var timber_count := int(
		(buildings.building_counts_by_type as PackedInt64Array)[timber_id])
	_expect("expensive construction substitute never aborts the economy runtime",
		not bool(report.get("fatal", true)) and
		String(report.get("fatal_reason", "unset")) == "")
	_expect("investment batch stays within the funded construction invoice",
		timber_count >= 1 and
		timber_count < int(profile.investment_new_type_seed_buildings) and
		capital_limited > 0)
	_expect("substitute-capped investment conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _replace_building_construction_with_substitute(catalog: Dictionary,
		type_id: int, preferred_good: int, substitute_good: int,
		quantity: int) -> void:
	# 把该建筑的建材配方换成单一分组，并给这个分组配两个等效候选：便宜的
	# 首选材料与昂贵的替代材料。其余建筑沿用现有配方（每组一个候选）。
	var old_offsets: PackedInt32Array = catalog.building_construction_offsets
	var old_goods: PackedInt32Array = catalog.building_construction_good_ids
	var old_quantities: PackedInt64Array = catalog.building_construction_quantities
	var offsets := PackedInt32Array([0])
	var group_goods := PackedInt32Array()
	var group_quantities := PackedInt64Array()
	var candidate_offsets := PackedInt32Array([0])
	var candidate_goods := PackedInt32Array()
	var candidate_efficiencies := PackedInt32Array()
	for t in range(old_offsets.size() - 1):
		if t == type_id:
			group_goods.append(preferred_good)
			group_quantities.append(quantity)
			candidate_goods.append(preferred_good)
			candidate_efficiencies.append(65536)
			candidate_goods.append(substitute_good)
			candidate_efficiencies.append(65536)
			candidate_offsets.append(candidate_goods.size())
		else:
			for edge in range(int(old_offsets[t]), int(old_offsets[t + 1])):
				group_goods.append(int(old_goods[edge]))
				group_quantities.append(int(old_quantities[edge]))
				candidate_goods.append(int(old_goods[edge]))
				candidate_efficiencies.append(65536)
				candidate_offsets.append(candidate_goods.size())
		offsets.append(group_goods.size())
	catalog.building_construction_offsets = offsets
	catalog.building_construction_good_ids = group_goods
	catalog.building_construction_quantities = group_quantities
	catalog.building_construction_candidate_offsets = candidate_offsets
	catalog.building_construction_candidate_good_ids = candidate_goods
	catalog.building_construction_candidate_efficiency_q16 = candidate_efficiencies


func _test_all_buildings_have_explicit_construction(catalog: Dictionary) -> void:
	var construction_offsets: PackedInt32Array = catalog.building_construction_offsets
	var construction_quantities: PackedInt64Array = catalog.building_construction_quantities
	var building_ids: PackedStringArray = catalog.building_type_ids
	var kinds: PackedInt32Array = catalog.building_kinds
	var semantic_offsets: PackedInt32Array = catalog.building_semantic_tag_offsets
	var semantic_tags: PackedStringArray = catalog.building_semantic_tags
	var valid := construction_offsets.size() == building_ids.size() + 1
	for type_id in range(building_ids.size()):
		var begin := int(construction_offsets[type_id])
		var end := int(construction_offsets[type_id + 1])
		# Service lots and stone-age starter.construction collectors may be
		# zero-bill; other producers still need a positive recipe.
		if type_id < kinds.size() and int(kinds[type_id]) == 2:
			continue
		var starter_construction := false
		if type_id + 1 < semantic_offsets.size():
			for tag in range(int(semantic_offsets[type_id]),
					int(semantic_offsets[type_id + 1])):
				if String(semantic_tags[tag]) == "starter.construction":
					starter_construction = true
					break
		if starter_construction and begin >= end:
			continue
		if begin >= end:
			valid = false
			break
		for edge in range(begin, end):
			if int(construction_quantities[edge]) <= 0:
				valid = false
				break
	_expect("non-starter producers consume positive explicit construction materials", valid)


func _test_building_maintenance_recipes_differ_by_type(catalog: Dictionary) -> void:
	var type_ids: PackedStringArray = catalog.building_type_ids
	var offsets: PackedInt32Array = catalog.building_maintenance_offsets
	var good_ids: PackedInt32Array = catalog.building_maintenance_good_ids
	var quantities: PackedInt64Array = catalog.building_maintenance_quantities
	var fish_farm := type_ids.find("fish_farm")
	var kiln := type_ids.find("bricks_plant")
	var ocean_fishery := type_ids.find("method_marine_fish_collector_r4")
	var oceanic_vessels := (catalog.good_ids as PackedStringArray).find(
		"oceanic_vessels")
	_expect("maintenance CSR columns exist",
		offsets.size() == type_ids.size() + 1 and
		good_ids.size() == quantities.size() and
		fish_farm >= 0 and kiln >= 0)
	if fish_farm < 0 or kiln < 0 or offsets.size() != type_ids.size() + 1:
		return
	var fish_farm_goods := PackedInt32Array()
	for item in range(int(offsets[fish_farm]), int(offsets[fish_farm + 1])):
		fish_farm_goods.append(int(good_ids[item]))
	var kiln_goods := PackedInt32Array()
	for item in range(int(offsets[kiln]), int(offsets[kiln + 1])):
		kiln_goods.append(int(good_ids[item]))
	var differ := fish_farm_goods.size() != kiln_goods.size()
	if not differ:
		for item in range(fish_farm_goods.size()):
			if int(fish_farm_goods[item]) != int(kiln_goods[item]):
				differ = true
				break
	_expect("farm and kiln maintenance recipes differ",
		fish_farm_goods.size() > 0 and kiln_goods.size() > 0 and differ)
	var ocean_maintenance_ok := ocean_fishery >= 0 and oceanic_vessels >= 0
	if ocean_maintenance_ok:
		var begin := int(offsets[ocean_fishery])
		var end := int(offsets[ocean_fishery + 1])
		ocean_maintenance_ok = end - begin == 1 and \
			int(good_ids[begin]) == oceanic_vessels and \
			int(quantities[begin]) == 40
	_expect("ocean fishery has an executable oceanic-vessel replacement sink",
		ocean_maintenance_ok)


func _test_installed_building_keeps_maintenance_buffer(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var mine_id := building_ids.find("coal_mine")
	var signatures: PackedStringArray = catalog.signature_keys
	var landlord_sig := signatures.find("landlord|default")
	var worker_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var ext := _new_ext(catalog)
	_expect("installed-maintenance country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 291))
	_expect("installed-maintenance runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 291).get("ok", false)))
	var coal_resource := (catalog.building_resource_ids as PackedStringArray).find("coal")
	if coal_resource >= 0:
		var coal_slot := int(ext.component_id(StringName(
			(catalog.building_resource_reserve_slots as PackedStringArray)[coal_resource])))
		if coal_slot >= 0:
			ext.write_f32_range(coal_slot, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(10000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			landlord_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 20, 2, 2]),
		"funds": PackedInt64Array([100000000, 10000000, 10000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([mine_id]),
		"building_owner_signature_ids": PackedInt32Array([landlord_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("installed-maintenance fixture bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("installed mine keeps construction-material buffer without new starts",
		_good_value(market, "construction_material_reserve", "lumber") > 0 and
		_good_value(market, "merchant_inventory_target", "lumber") > 0)
	_expect("maintenance is a paid operating cost",
		(buildings.last_maintenance_cost as PackedInt64Array).size() > 0 and
		int((buildings.last_maintenance_cost as PackedInt64Array)[0]) >= 0 and
		int((buildings.last_operating_cost as PackedInt64Array)[0]) >=
			int((buildings.last_maintenance_cost as PackedInt64Array)[0]))
	_expect("storable industrial continuity still conserves ledgers",
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0 and
		int(report.get("population_error", 1)) == 0)


func _test_investment_capacity_is_not_gate(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var hunting_id := building_ids.find("stone_age_hunting_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	_block_construction_except(catalog, PackedInt32Array([knapping_id, hunting_id]), _luxury_blocking_good(catalog))
	_minimize_household_good_demand(catalog, tool_good)
	var hunting_input := _ensure_building_input(
		catalog, hunting_id, tool_good, 100, 65536)
	_pin_building_input_candidates(catalog, hunting_id, tool_good)
	var ext := _new_ext(catalog)
	_expect("existing-market entry country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 287))
	_expect("existing-market entry runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 287).get("ok", false)))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	_zero_tool_good_stock(catalog, stock)
	stock[tool_good] = 250
	stock[goods.find("meat")] = 0
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[tool_good] = int((catalog.good_reference_max_price as PackedInt32Array)[tool_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([3, 23, 1]),
		"funds": PackedInt64Array([300000000, 1200000000, 300000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([knapping_id, hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig, forager_sig]),
		"building_counts": PackedInt64Array([3, 3]),
	})
	_expect("existing-market entry fixture bootstraps", bool(boot.get("ok", false)))
	_expect("existing-market investment diagnostics register",
		bool(ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var report := {}
	for day in range(3):
		report = _run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var count := int((buildings.building_counts_by_type as PackedInt64Array)[knapping_id])
	var diagnostic_types: PackedInt32Array = buildings.investment_candidate_type_ids
	var diagnostic_rejections: PackedInt32Array = \
		buildings.investment_candidate_rejection_reasons
	var hunting_diagnostic := diagnostic_types.find(hunting_id)
	_expect("collector investment reaches economic gates alongside industrial reviews",
		count >= 3 and hunting_diagnostic >= 0 and
		int(diagnostic_rejections[hunting_diagnostic]) != 17 and
		int(report.get("building_investment_buildings_started", -1)) >= 1)
	_expect("existing-market entry review conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

	var coverage_catalog := catalog.duplicate(true)
	var coverage_input_quantities: PackedInt64Array = \
		coverage_catalog.building_input_quantities
	coverage_input_quantities[hunting_input] = 1000
	coverage_catalog.building_input_quantities = coverage_input_quantities
	_set_building_input_required_q16(coverage_catalog, hunting_id, 65536)
	var construction_good_ids: PackedInt32Array = \
		coverage_catalog.building_construction_good_ids
	var construction_offsets: PackedInt32Array = \
		coverage_catalog.building_construction_offsets
	var logs_good := goods.find("logs")
	for item in range(int(construction_offsets[knapping_id]),
			int(construction_offsets[knapping_id + 1])):
		construction_good_ids[item] = logs_good
	coverage_catalog.building_construction_good_ids = construction_good_ids
	_sync_construction_candidates(coverage_catalog)
	var raw_stone_good := goods.find("raw_stone")
	var coverage_stock := PackedInt64Array()
	coverage_stock.resize(goods.size())
	coverage_stock.fill(1000000)
	coverage_stock[tool_good] = 0
	coverage_stock[raw_stone_good] = 0
	_block_construction_except(coverage_catalog, PackedInt32Array([knapping_id]),
		_luxury_blocking_good(coverage_catalog))
	var coverage_ext := _new_ext(coverage_catalog)
	_expect("input-coverage country bootstraps",
		CountryTestHelper.configure_all_technologies(coverage_ext, coverage_catalog, 1, 289))
	_expect("input-coverage runtime configures", bool(coverage_ext.configure_economy(
		coverage_catalog, profile, 1, 289).get("ok", false)))
	var coverage_boot: Dictionary = coverage_ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([3, 23, 1]),
		"funds": PackedInt64Array([300000000, 1200000000, 300000000]),
	}, {
		"stock": coverage_stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([knapping_id, hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig, forager_sig]),
		"building_counts": PackedInt64Array([3, 3]),
	})
	_expect("input-coverage fixture bootstraps", bool(coverage_boot.get("ok", false)))
	var coverage_report := {}
	for day in range(3):
		coverage_report = _run_day(coverage_ext, day)
	var coverage_buildings: Dictionary = coverage_ext.get_building_cell_snapshot(0)
	var coverage_group := (coverage_buildings.group_type_ids as PackedInt32Array).find(knapping_id)
	_expect("missing input coverage blocks further entry",
		coverage_group >= 0 and
		int((coverage_buildings.building_counts_by_type as PackedInt64Array)[
			knapping_id]) == 3 and
		int((coverage_buildings.investment_rejection_reason as PackedInt32Array)[
			coverage_group]) == 8)
	_expect("input-coverage review conserves every ledger",
		int(coverage_report.get("population_error", 1)) == 0 and
		int(coverage_report.get("money_error", 1)) == 0 and
		int(coverage_report.get("goods_error", 1)) == 0)


func _test_investment_requires_owner_livelihood(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var hunting_id := building_ids.find("stone_age_hunting_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	_require_materials_for_primitive_collectors(catalog, tool_good)
	_block_construction_except(catalog, PackedInt32Array([knapping_id, hunting_id]),
		_luxury_blocking_good(catalog))
	_minimize_household_good_demand(catalog, tool_good)
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	var default_prices: PackedInt32Array = catalog.good_default_price.duplicate()
	max_prices[tool_good] = 9000
	default_prices[tool_good] = 9000
	catalog.good_reference_max_price = max_prices
	catalog.good_default_price = default_prices
	_ensure_building_input(catalog, hunting_id, tool_good, 2000, 65536)
	profile.employment_mobility_daily_q16 = 1
	_strip_building_inputs(catalog, knapping_id)
	var ext := _new_ext(catalog)
	_expect("owner-livelihood country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 288))
	_expect("owner-livelihood runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 288).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "wild_game", 1000000000.0)
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[tool_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 40, 1]),
		"funds": PackedInt64Array([1000000, 1400000000, 300000000]),
	}, {
		"stock": stock,
		"price": default_prices,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([knapping_id, hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 10]),
	})
	_expect("owner-livelihood fixture bootstraps", bool(boot.get("ok", false)))
	var report := {}
	for day in range(3):
		report = _run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var count := int((buildings.building_counts_by_type as PackedInt64Array)[knapping_id])
	var group := (buildings.group_type_ids as PackedInt32Array).find(knapping_id)
	var rejection := int((buildings.investment_rejection_reason as PackedInt32Array)[group]) \
		if group >= 0 else -1
	_expect("shortage cannot approve a workshop that misses owner livelihood",
		count == 1 and rejection == 5)
	_expect("realized workshop margin includes owner livelihood",
		group >= 0 and
		int((buildings.realized_profit_margin_q16 as PackedInt32Array)[group]) < 0)


func _test_incumbent_gathering_expansion_uses_revealed_livelihood(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	# Soft tool coverage alone must not reject expansion of already-settled
	# gathering camps that revealed positive unit livelihood in this cell.
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var gathering_id := building_ids.find("gathering_ground")
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var goods: PackedStringArray = catalog.good_ids
	var tools_good := goods.find("tools")
	var plants_good := goods.find("gathered_plants")
	var logs_good := goods.find("logs")
	var bast_good := goods.find("flax_fiber")
	_block_construction_except(catalog, PackedInt32Array([gathering_id]),
		_luxury_blocking_good(catalog))
	_clear_building_climate(catalog, gathering_id)
	_minimize_household_good_demand(catalog, tools_good)
	var ext := _new_ext(catalog)
	_expect("incumbent-gathering country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 291))
	_expect("incumbent-gathering runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 291).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var soil_resource := resource_ids.find("arable_land")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	if soil_resource >= 0:
		var soil_slot := int(ext.component_id(StringName(reserve_slots[soil_resource])))
		if soil_slot >= 0:
			ext.write_f32_range(soil_slot, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	if logs_good >= 0:
		stock[logs_good] = 100000000
	if bast_good >= 0:
		stock[bast_good] = 100000000
	# Keep every tools-category good empty so soft input coverage alone would
	# halve a greenfield quote; incumbent revealed util must still clear livelihood.
	var categories: PackedStringArray = catalog.get("good_category_ids", PackedStringArray())
	for good_id in range(goods.size()):
		var gid := String(goods[good_id])
		if gid == "tools" or gid.find("tool") >= 0:
			stock[good_id] = 0
		elif good_id < categories.size() and String(categories[good_id]) == "tools":
			stock[good_id] = 0
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[plants_good] = int((catalog.good_reference_max_price as PackedInt32Array)[plants_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig, unemployed_sig]),
		"population": PackedInt64Array([8, 2, 12]),
		"funds": PackedInt64Array([500000000, 500000000, 500000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([8]),
	})
	_expect("incumbent-gathering fixture bootstraps", bool(boot.get("ok", false)))
	_expect("incumbent-gathering diagnostic trace registers", bool(
		ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var report := {}
	for day in range(5):
		report = _run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(gathering_id)
	_expect("incumbent gathering camps settled with positive livelihood",
		group >= 0 and
		int((buildings.last_output as PackedInt64Array)[group]) > 0 and
		(int((buildings.last_revenue as PackedInt64Array)[group]) +
			int((buildings.last_in_kind_livelihood_value as PackedInt64Array)[group])) >
			0)
	var diagnostic_types: PackedInt32Array = buildings.get(
		"investment_candidate_type_ids", PackedInt32Array())
	var diagnostic_rejections: PackedInt32Array = buildings.get(
		"investment_candidate_rejection_reasons", PackedInt32Array())
	var gathering_diagnostic := diagnostic_types.find(gathering_id)
	_expect("incumbent gathering expansion is not rejected for owner livelihood",
		gathering_diagnostic >= 0 and
		int(diagnostic_rejections[gathering_diagnostic]) != 5)
	_expect("incumbent gathering livelihood review conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_unemployed_invests_in_zero_build_sub_livelihood_deadwood_camp(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	# Keep the camp below owner livelihood even at full utilization. An
	# unemployed cohort must not expand it simply because construction is free.
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var goods: PackedStringArray = catalog.good_ids
	var logs_good := goods.find("logs")
	var tools_good := goods.find("tools")
	_block_construction_except(catalog, PackedInt32Array([deadwood_id]),
		_luxury_blocking_good(catalog))
	_clear_building_climate(catalog, deadwood_id)
	_set_building_first_output_quantity(catalog, deadwood_id, 100)
	_minimize_household_good_demand(catalog, tools_good)
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[logs_good] = 5000
	max_prices[logs_good] = 5000
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	_expect("sub-livelihood deadwood country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 292))
	_expect("sub-livelihood deadwood runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 292).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var timber_resource := resource_ids.find("timber")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	if timber_resource >= 0:
		var timber_slot := int(ext.component_id(StringName(reserve_slots[timber_resource])))
		if timber_slot >= 0:
			ext.write_f32_range(timber_slot, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000)
	stock[logs_good] = 0
	var categories: PackedStringArray = catalog.get("good_category_ids", PackedStringArray())
	for good_id in range(goods.size()):
		var gid := String(goods[good_id])
		if gid == "tools" or gid.find("tool") >= 0:
			stock[good_id] = 0
		elif good_id < categories.size() and String(categories[good_id]) == "tools":
			stock[good_id] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig, unemployed_sig]),
		"population": PackedInt64Array([10, 2, 20]),
		"funds": PackedInt64Array([1000000, 500000000, 40000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([deadwood_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([5]),
	})
	_expect("sub-livelihood deadwood fixture bootstraps", bool(boot.get("ok", false)))
	_expect("sub-livelihood deadwood trace registers", bool(
		ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var report := {}
	for day in range(6):
		report = _run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(deadwood_id)
	var count := int((buildings.building_counts_by_type as PackedInt64Array)[deadwood_id])
	var planned_util := int((buildings.planned_utilization_q16 as PackedInt32Array)[group]) \
		if group >= 0 else 0
	var pop_snap: Dictionary = ext.get_population_cell_snapshot(0)
	var sigs: PackedInt32Array = pop_snap.get("signature_ids", PackedInt32Array())
	var unemp_idx := sigs.find(unemployed_sig)
	var unemp_pop := int((pop_snap.get("populations", PackedInt64Array()) as PackedInt64Array)[unemp_idx]) \
		if unemp_idx >= 0 else 0
	_expect("sub-livelihood deadwood camp does not force full planned utilization",
		group >= 0 and planned_util < 65536)
	_expect("unemployed cohort does not expand sub-livelihood deadwood camp without covering livelihood",
		count <= 5)
	_expect("sub-livelihood deadwood investment conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_owner_only_loss_enters_lifecycle(source_catalog: Dictionary,
		source_profile: Dictionary, real_maintenance: bool = false) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 3
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var loom_id := building_ids.find("cottage_weaving")
	_zero_building_input_quantities(catalog, loom_id)
	_strip_building_resources(catalog, loom_id)
	_clear_building_climate(catalog, loom_id)
	var goods: PackedStringArray = catalog.good_ids
	var cloth_good := goods.find("cloth")
	_minimize_household_good_demand(catalog, cloth_good)
	var default_prices: PackedInt32Array = catalog.good_default_price.duplicate()
	default_prices[cloth_good] = 1
	catalog.good_default_price = default_prices
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	if not real_maintenance:
		# Isolate owner livelihood from the current recipe's real upkeep bill.
		# The paired case retains that bill and must record an operating loss.
		var offsets := PackedInt32Array([0])
		var construction_goods := PackedInt32Array()
		var construction_quantities := PackedInt64Array()
		for type in range(building_ids.size()):
			if type != loom_id:
				for edge in range(catalog.building_construction_offsets[type],
						catalog.building_construction_offsets[type + 1]):
					construction_goods.append(catalog.building_construction_good_ids[edge])
					construction_quantities.append(catalog.building_construction_quantities[edge])
			offsets.append(construction_goods.size())
		catalog.building_construction_offsets = offsets
		catalog.building_construction_good_ids = construction_goods
		catalog.building_construction_quantities = construction_quantities
		_sync_construction_candidates(catalog)
	else:
		# The loom's derived upkeep (~0.23 money/day) sits right at the -0.25
		# severe-loss margin over the MONEY_SCALE floor; quadruple it so the
		# paired case observes an unambiguous loss, not a rounding edge.
		profile.building_maintenance_cost_factor_q16 = 4 * 65536
	var ext := _new_ext(catalog)
	_expect("owner-only loss country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 289))
	_expect("owner-only loss runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 289).get("ok", false)))
	for slot_name in catalog.building_resource_reserve_slots as PackedStringArray:
		var slot_id := int(ext.component_id(StringName(slot_name)))
		if slot_id >= 0:
			ext.write_f32_range(slot_id, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[cloth_good] = 1000000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"stock": stock,
		"price": default_prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("owner-only loss fixture bootstraps", bool(boot.get("ok", false)))
	for day in range(3):
		_run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(loom_id)
	var loom_market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("loom reserve follows its actual construction bill",
		(_good_value(loom_market, "construction_material_reserve", "lumber") > 0) == real_maintenance)
	if real_maintenance:
		_expect("real maintenance is an operating expense and creates a loss",
			group >= 0 and int(buildings.last_maintenance_cost[group]) > 0
			and int(buildings.last_operating_cost[group]) == int(buildings.last_maintenance_cost[group])
			and int(buildings.severe_loss_cycles[group]) > 0)
		var maintained_report := _run_day(ext, 3)
		_expect("real upkeep case conserves all ledgers",
			int(maintained_report.get("population_error", 1)) == 0
			and int(maintained_report.get("money_error", 1)) == 0
			and int(maintained_report.get("goods_error", 1)) == 0)
		return
	_expect("owner-only case has no hidden maintenance cost",
		group >= 0 and int(buildings.last_maintenance_cost[group]) == 0)
	_expect("owner livelihood shortfall is not an invented operating expense",
		group >= 0 and
		int((buildings.last_input_cost as PackedInt64Array)[group]) == 0 and
		int((buildings.last_wages_due as PackedInt64Array)[group]) == 0 and
		int((buildings.severe_loss_cycles as PackedInt32Array)[group]) == 0 and
		int((buildings.operating_state as PackedByteArray)[group]) == 0)
	var report := _run_day(ext, 3)
	buildings = ext.get_building_cell_snapshot(0)
	group = (buildings.group_type_ids as PackedInt32Array).find(loom_id)
	var suspended_employee_fill := 0
	for filled in buildings.employee_filled as PackedInt64Array:
		suspended_employee_fill += int(filled)
	_expect("cashless owner livelihood alone does not suspend a solvent workshop",
		group >= 0 and
		int((buildings.severe_loss_cycles as PackedInt32Array)[group]) == 0 and
		int((buildings.operating_state as PackedByteArray)[group]) == 0 and
		int((buildings.filled_owner as PackedInt64Array)[group]) == 1 and
		suspended_employee_fill == 0 and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_recovery_failure_commits_next_cycle(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 3
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var loom_id := (catalog.building_type_ids as PackedStringArray).find("cottage_weaving")
	_zero_building_input_quantities(catalog, loom_id)
	_strip_building_resources(catalog, loom_id)
	_clear_building_climate(catalog, loom_id)
	_set_building_first_output_quantity(catalog, loom_id, 1320)
	_block_construction_except(catalog, PackedInt32Array(),
		_luxury_blocking_good(catalog))
	var goods: PackedStringArray = catalog.good_ids
	var cloth_good := goods.find("cloth")
	# Actual paid hard inputs create operating losses; owner living cost is
	# an opportunity threshold, not an expense charged to this business.
	_ensure_building_input(catalog, loom_id, goods.find("logs"), 100000, 65536)
	_minimize_household_good_demand(catalog, cloth_good)
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	prices[cloth_good] = 1
	max_prices[cloth_good] = 1
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	_expect("recovery-pending country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 291))
	_expect("recovery-pending runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 291).get("ok", false)))
	for slot_name in catalog.building_resource_reserve_slots as PackedStringArray:
		var slot_id := int(ext.component_id(StringName(slot_name)))
		if slot_id >= 0:
			ext.write_f32_range(slot_id, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	_zero_tool_good_stock(catalog, stock)
	stock[cloth_good] = 1000000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([1000000000000, 1000000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("recovery-pending fixture bootstraps", bool(boot.get("ok", false)))
	# Stop on the first suspended day and drain hireable labour before the next
	# plan boundary. Released owners now count as restart labour, so leaving
	# them in the unemployed pool for another cycle would legitimately reopen
	# the lot and miss the no-labour failure path this fixture covers.
	var suspended_day := -1
	for day in range(8):
		_run_day(ext, day)
		var probe: Dictionary = ext.get_building_cell_snapshot(0)
		var probe_group := (probe.group_type_ids as PackedInt32Array).find(loom_id)
		if probe_group >= 0 and int((probe.operating_state as PackedByteArray)[probe_group]) == 1:
			suspended_day = day
			break
	var suspended: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (suspended.group_type_ids as PackedInt32Array).find(loom_id)
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var unemployed_handle := _handle_for_profession(population, unemployed_sig)
	_expect("recovery-pending fixture reaches suspension with released owner",
		suspended_day >= 0 and
		group >= 0 and
		int((suspended.operating_state as PackedByteArray)[group]) == 1 and
		int((suspended.filled_owner as PackedInt64Array)[group]) == 0 and
		unemployed_handle != 0)
	var remove_owner: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([6]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([unemployed_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([0]),
		"i64_0": PackedInt64Array([-1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("recovery-pending owner removal queues",
		bool(remove_owner.get("ok", false)))
	var failed_day := suspended_day + 1
	var failed_report := _run_day(ext, failed_day)
	var failed: Dictionary = ext.get_building_cell_snapshot(0)
	group = (failed.group_type_ids as PackedInt32Array).find(loom_id)
	_expect("failed restart remains fully suspended without a probe state",
		int((failed.operating_state as PackedByteArray)[group]) == 1 and
		int((failed.pending_operating_state as PackedByteArray)[group]) == 255 and
		int((failed.recovery_cooldown_cycles as PackedInt32Array)[group]) == 0 and
		int((failed.filled_owner as PackedInt64Array)[group]) == 0)
	var commit_report := _run_day(ext, failed_day + 1)
	var committed: Dictionary = ext.get_building_cell_snapshot(0)
	group = (committed.group_type_ids as PackedInt32Array).find(loom_id)
	_expect("next due cycle keeps suspension without rehiring",
		int((committed.operating_state as PackedByteArray)[group]) == 1 and
		int((committed.pending_operating_state as PackedByteArray)[group]) == 255 and
		int((committed.recovery_cooldown_cycles as PackedInt32Array)[group]) == 0 and
		int((committed.filled_owner as PackedInt64Array)[group]) == 0)
	var cooldown_report := _run_day(ext, failed_day + 2)
	var cooldown: Dictionary = ext.get_building_cell_snapshot(0)
	group = (cooldown.group_type_ids as PackedInt32Array).find(loom_id)
	_expect("suspended building has no recovery cooldown or probe capacity",
		int((cooldown.operating_state as PackedByteArray)[group]) == 1 and
		int((cooldown.pending_operating_state as PackedByteArray)[group]) == 255 and
		int((cooldown.recovery_cooldown_cycles as PackedInt32Array)[group]) == 0)
	_expect("recovery-pending cycles conserve every ledger",
		int(failed_report.get("population_error", 1)) == 0 and
		int(failed_report.get("money_error", 1)) == 0 and
		int(failed_report.get("goods_error", 1)) == 0 and
		int(commit_report.get("population_error", 1)) == 0 and
		int(commit_report.get("money_error", 1)) == 0 and
		int(commit_report.get("goods_error", 1)) == 0 and
		int(cooldown_report.get("population_error", 1)) == 0 and
		int(cooldown_report.get("money_error", 1)) == 0 and
		int(cooldown_report.get("goods_error", 1)) == 0)


func _test_soft_input_missing_does_not_block_suspended_restart(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	# Soft tools are optional productivity. A suspended producer that becomes
	# counterfactually profitable must restart and restaff even when the tools
	# shelf is empty — matching stone_collector after a raw_stone price spike.
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 1
	profile.building_severe_loss_threshold_q16 = -1
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var unemployed_sig := signatures.find("unemployed|default")
	var loom_id := (catalog.building_type_ids as PackedStringArray).find("cottage_weaving")
	_strip_building_resources(catalog, loom_id)
	_clear_building_climate(catalog, loom_id)
	_set_building_first_output_quantity(catalog, loom_id, 1000)
	_block_construction_except(catalog, PackedInt32Array(),
		_luxury_blocking_good(catalog))
	_zero_building_input_quantities(catalog, loom_id)
	var goods: PackedStringArray = catalog.good_ids
	var cloth_good := goods.find("cloth")
	var tools_good := goods.find("chipped_stone_tools")
	if tools_good < 0:
		tools_good = goods.find("tools")
	_ensure_building_input(catalog, loom_id, tools_good, 100, 32768)
	_ensure_building_input(catalog, loom_id, goods.find("logs"), 1000, 65536)
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	# Actual support receipts pay 20% of retail; paid logs cost 22.5%.
	# The normal sale quote remains profitable, so a suspended lot can retry
	# without treating its missing optional tools as a hard entry requirement.
	prices[cloth_good] = 1000000000
	prices[goods.find("logs")] = 225000000
	var max_prices: PackedInt32Array = catalog.good_reference_max_price.duplicate()
	max_prices[cloth_good] = prices[cloth_good]
	max_prices[goods.find("logs")] = prices[goods.find("logs")]
	catalog.good_default_price = prices
	catalog.good_reference_max_price = max_prices
	var ext := _new_ext(catalog)
	_expect("soft-restart country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 292))
	_expect("soft-restart runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 292).get("ok", false)))
	for slot_name in catalog.building_resource_reserve_slots as PackedStringArray:
		var slot_id := int(ext.component_id(StringName(slot_name)))
		if slot_id >= 0:
			ext.write_f32_range(slot_id, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(100000000)
	stock[cloth_good] = 1000000000
	_zero_tool_good_stock(catalog, stock)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, merchant_sig, unemployed_sig]),
		"population": PackedInt64Array([1, 1, 4]),
		"funds": PackedInt64Array([1000000000000, 100000000000, 0]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("soft-restart fixture bootstraps", bool(boot.get("ok", false)))
	var suspended_day := -1
	for day in range(12):
		_run_day(ext, day)
		var probe: Dictionary = ext.get_building_cell_snapshot(0)
		var probe_group := (probe.group_type_ids as PackedInt32Array).find(loom_id)
		if probe_group >= 0 and int((probe.operating_state as PackedByteArray)[probe_group]) == 1:
			suspended_day = day
			break
	_expect("soft-restart fixture reaches suspension", suspended_day >= 0)
	var restarted := false
	var restaffed := false
	var last_report := {}
	if suspended_day >= 0:
		var cloth_stock := _good_value(ext.get_market_cell_snapshot(0), "stock", "cloth")
		_expect("restart fixture removes the old cloth surplus", bool(ext.submit_economy_commands({
			"opcodes": PackedInt32Array([5]),
			"effective_days": PackedInt64Array([(suspended_day + 1) * 5]),
			"sequences": PackedInt64Array([1]), "target_handles": PackedInt64Array([0]),
			"i32_0": PackedInt32Array([0]), "i32_1": PackedInt32Array([cloth_good]),
			"i64_0": PackedInt64Array([cloth_stock]), "i64_1": PackedInt64Array([0]),
		}).get("ok", false)))
		for day in range(suspended_day + 1, suspended_day + 12):
			last_report = _run_day(ext, day)
			var buildings: Dictionary = ext.get_building_cell_snapshot(0)
			var group := (buildings.group_type_ids as PackedInt32Array).find(loom_id)
			var operating := int((buildings.operating_state as PackedByteArray)[group])
			var pending := int((buildings.pending_operating_state as PackedByteArray)[group])
			var filled := int((buildings.filled_owner as PackedInt64Array)[group])
			if pending == 0 or operating == 0:
				restarted = true
			if operating == 0 and filled > 0:
				restaffed = true
				break
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var tools_stock := 0
	if tools_good >= 0:
		tools_stock = int((market.stock as PackedInt64Array)[tools_good])
	_expect("missing soft tools do not block profitable suspended restart",
		restarted)
	_expect("restarted soft-input lot restaffs an owner",
		restaffed)
	_expect("soft-restart kept the tools shelf empty",
		tools_stock == 0)
	_expect("soft-restart cycles conserve every ledger",
		int(last_report.get("population_error", 1)) == 0 and
		int(last_report.get("money_error", 1)) == 0 and
		int(last_report.get("goods_error", 1)) == 0)


func _test_service_building_excluded_from_producer_lifecycle(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	catalog.erase("ok")
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 2
	var signatures: PackedStringArray = catalog.signature_keys
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var merchant_post_id := building_ids.find("early_merchant_post")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	var ext := _new_ext(catalog)
	_expect("service lifecycle country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 290))
	_expect("service lifecycle runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 290).get("ok", false)))
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([merchant_sig]),
		"population": PackedInt64Array([1]),
		"funds": PackedInt64Array([100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([merchant_post_id]),
		"building_owner_signature_ids": PackedInt32Array([merchant_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("service lifecycle fixture bootstraps", bool(boot.get("ok", false)))
	var report := {}
	for day in range(5):
		report = _run_day(ext, day)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(merchant_post_id)
	_expect("merchant post never enters producer loss suspension",
		group >= 0 and
		int((buildings.operating_state as PackedByteArray)[group]) == 0 and
		int((buildings.severe_loss_cycles as PackedInt32Array)[group]) == 0 and
		int((buildings.recovery_failed_reviews as PackedInt32Array)[group]) == 0 and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_active_owner_vacancy_liquidation_and_maintenance(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	catalog.erase("ok")
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.building_severe_loss_cycles = 2
	profile.investment_max_growth_share_q16 = 0
	# Isolate vacancy retirement from occupational mobility.
	profile.employment_mobility_daily_q16 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var building_ids: PackedStringArray = catalog.building_type_ids
	var loom_id := building_ids.find("cottage_weaving")
	var merchant_post_id := building_ids.find("early_merchant_post")
	var state_building_id := -1
	var building_kinds: PackedInt32Array = catalog.building_kinds
	for type_idx in range(building_kinds.size()):
		if int(building_kinds[type_idx]) == 3:
			state_building_id = type_idx
			break
	_zero_building_input_quantities(catalog, loom_id)
	_strip_building_resources(catalog, loom_id)
	_clear_building_climate(catalog, loom_id)
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(10000000)

	# Mint-backed output keeps one producer viable for the full 45 periods,
	# independent of whether two households can sustain a textile market.
	var gold_id := building_ids.find("placer_gold_working")
	var ext_partial := _new_ext(catalog)
	_expect("vacancy-partial country bootstraps",
		CountryTestHelper.configure_all_technologies(ext_partial, catalog, 1, 293))
	_expect("vacancy-partial runtime configures",
		bool(ext_partial.configure_economy(catalog, profile, 1, 293).get("ok", false)))
	_seed_resource_reserve(ext_partial, catalog, "gold_ore", 1000000000.0)
	var boot_partial: Dictionary = ext_partial.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([merchant_sig, signatures.find("miner|default")]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gold_id]),
		"building_owner_signature_ids": PackedInt32Array([merchant_sig]),
		"building_counts": PackedInt64Array([5]),
	})
	_expect("vacancy-partial fixture bootstraps", bool(boot_partial.get("ok", false)))
	var report_partial := {}
	var saw_vacancy_cycles := false
	for day in range(45):
		report_partial = _run_day(ext_partial, day)
		var snap: Dictionary = ext_partial.get_building_cell_snapshot(0)
		var g := (snap.group_type_ids as PackedInt32Array).find(gold_id)
		if g >= 0 and int((snap.owner_vacancy_cycles as PackedInt32Array)[g]) > 0:
			saw_vacancy_cycles = true
	var final_partial: Dictionary = ext_partial.get_building_cell_snapshot(0)
	var g_partial := (final_partial.group_type_ids as PackedInt32Array).find(gold_id)
	_expect("partial vacant producer tracks vacancy cycles and retires excess down to staffed count",
		saw_vacancy_cycles and g_partial >= 0 and
		int((final_partial.group_counts as PackedInt64Array)[g_partial]) == 1 and
		int((final_partial.filled_owner as PackedInt64Array)[g_partial]) == 1 and
		int((final_partial.operating_state as PackedByteArray)[g_partial]) == 0 and
		int((final_partial.owner_vacancy_cycles as PackedInt32Array)[g_partial]) == 0 and
		int(report_partial.get("population_error", 1)) == 0 and
		int(report_partial.get("money_error", 1)) == 0 and
		int(report_partial.get("goods_error", 1)) == 0)

	# 2. Completely vacant producer (0/3) pays zero maintenance and retires to 0.
	var ext_empty := _new_ext(catalog)
	_expect("vacancy-empty country bootstraps",
		CountryTestHelper.configure_all_technologies(ext_empty, catalog, 1, 294))
	_expect("vacancy-empty runtime configures",
		bool(ext_empty.configure_economy(catalog, profile, 1, 294).get("ok", false)))
	var boot_empty: Dictionary = ext_empty.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([merchant_sig]),
		"population": PackedInt64Array([1]),
		"funds": PackedInt64Array([100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([3]),
	})
	_expect("vacancy-empty fixture bootstraps", bool(boot_empty.get("ok", false)))
	var report_empty := _run_day(ext_empty, 0)
	var council_handle := int(ext_empty.get_country_cell_summary(0).country_handle)
	var council_order: Dictionary = ext_empty.queue_treasury_sponsored_demolish(
		council_handle, 0, loom_id, 1, 5, 801, artisan_sig)
	_expect("council demolition goes through settlement validation", council_order.get("ok", false))
	var day0_empty: Dictionary = ext_empty.get_building_cell_snapshot(0)
	var g_empty0 := (day0_empty.group_type_ids as PackedInt32Array).find(loom_id)
	_expect("completely vacant producer owes and pays zero maintenance",
		g_empty0 >= 0 and
		int((day0_empty.last_maintenance_due as PackedInt64Array)[g_empty0]) == 0 and
		int((day0_empty.last_maintenance_cost as PackedInt64Array)[g_empty0]) == 0)
	for day in range(1, 45):
		report_empty = _run_day(ext_empty, day)
	var final_empty: Dictionary = ext_empty.get_building_cell_snapshot(0)
	var council_receipts: Array = ext_empty.get_construction_command_receipts(0, 8).receipts
	_expect("council cannot order civil demolition", council_receipts.size() == 1 and
		council_receipts[0].code == "political_regime_lacks_treasury_construction")
	var g_empty := (final_empty.group_type_ids as PackedInt32Array).find(loom_id)
	var final_empty_count := 0 if g_empty < 0 else int((final_empty.group_counts as PackedInt64Array)[g_empty])
	_expect("completely vacant producer retires all the way to zero",
		final_empty_count == 0 and
		int(report_empty.get("population_error", 1)) == 0 and
		int(report_empty.get("money_error", 1)) == 0 and
		int(report_empty.get("goods_error", 1)) == 0)

	# 3. Vacant service building (merchant_post 0/3) retires down to 1 and keeps the last unit.
	var ext_service := _new_ext(catalog)
	_expect("vacancy-service country bootstraps",
		CountryTestHelper.configure_all_technologies(ext_service, catalog, 1, 295))
	_expect("vacancy-service runtime configures",
		bool(ext_service.configure_economy(catalog, profile, 1, 295).get("ok", false)))
	var boot_service: Dictionary = ext_service.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([artisan_sig]),
		"population": PackedInt64Array([1]),
		"funds": PackedInt64Array([100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([merchant_post_id]),
		"building_owner_signature_ids": PackedInt32Array([merchant_sig]),
		"building_counts": PackedInt64Array([3]),
	})
	_expect("vacancy-service fixture bootstraps", bool(boot_service.get("ok", false)))
	var report_service := {}
	for day in range(45):
		report_service = _run_day(ext_service, day)
	var final_service: Dictionary = ext_service.get_building_cell_snapshot(0)
	var g_service := (final_service.group_type_ids as PackedInt32Array).find(merchant_post_id)
	_expect("vacant merchant post retires excess but preserves at least 1 building",
		g_service >= 0 and
		int((final_service.group_counts as PackedInt64Array)[g_service]) == 1 and
		int((final_service.operating_state as PackedByteArray)[g_service]) == 0 and
		int((final_service.owner_vacancy_cycles as PackedInt32Array)[g_service]) == 0 and
		int(report_service.get("population_error", 1)) == 0 and
		int(report_service.get("money_error", 1)) == 0 and
		int(report_service.get("goods_error", 1)) == 0)

	# 4. State building (kind 3) is immune to owner-vacancy liquidation.
	if state_building_id >= 0:
		var ext_state := _new_ext(catalog)
		_expect("vacancy-state country bootstraps",
			CountryTestHelper.configure_all_technologies(ext_state, catalog, 1, 296))
		_expect("vacancy-state runtime configures",
			bool(ext_state.configure_economy(catalog, profile, 1, 296).get("ok", false)))
		var boot_state: Dictionary = ext_state.bootstrap_economy({
			"cell_indices": PackedInt32Array([0]),
			"signature_ids": PackedInt32Array([merchant_sig]),
			"population": PackedInt64Array([1]),
			"funds": PackedInt64Array([100000000]),
		}, {
			"stock": stock,
			"building_cells": PackedInt32Array([0]),
			"building_type_ids": PackedInt32Array([state_building_id]),
			"building_owner_signature_ids": PackedInt32Array([signatures.find("state_office|default")]),
			"building_counts": PackedInt64Array([3]),
		})
		_expect("vacancy-state fixture bootstraps", bool(boot_state.get("ok", false)))
		var report_state := {}
		for day in range(30):
			report_state = _run_day(ext_state, day)
		var final_state: Dictionary = ext_state.get_building_cell_snapshot(0)
		var g_state := (final_state.group_type_ids as PackedInt32Array).find(state_building_id)
		_expect("state building is never liquidated by owner vacancy",
			g_state >= 0 and
			int((final_state.group_counts as PackedInt64Array)[g_state]) == 3 and
			int((final_state.owner_vacancy_cycles as PackedInt32Array)[g_state]) == 0 and
			int(report_state.get("population_error", 1)) == 0 and
			int(report_state.get("money_error", 1)) == 0 and
			int(report_state.get("goods_error", 1)) == 0)

	# Same vacant group, now under the treasury construction capability.
	catalog.political_regime_ids = PackedStringArray(["early_clan"])
	catalog.political_regime_capability_bits = PackedInt32Array([1])
	var clan := _new_ext(catalog)
	_expect("clan configures", CountryTestHelper.configure_all_technologies(clan, catalog, 1, 294)
		and clan.configure_economy(catalog, profile, 1, 294).get("ok", false))
	var boot: Dictionary = clan.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]), "signature_ids": PackedInt32Array([merchant_sig]),
		"population": PackedInt64Array([1]), "funds": PackedInt64Array([100000000]),
	}, {
		"stock": stock, "building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([3]),
	})
	_expect("clan vacant producer bootstraps", boot.get("ok", false))
	if not boot.get("ok", false):
		return
	for day in range(45):
		_run_day(clan, day)
	var protected_group: Dictionary = clan.get_building_cell_snapshot(0)
	_expect("clan retains all three vacant units", protected_group.building_counts_by_type[loom_id] == 3)
	var handle := int(clan.get_country_cell_summary(0).country_handle)
	_expect("civil demolition rejects invalid batch counts", not clan.queue_treasury_sponsored_demolish(
		handle, 0, loom_id, 2, 225, 802, artisan_sig).get("ok", false))
	for owner in [merchant_sig, artisan_sig, artisan_sig, artisan_sig, artisan_sig]:
		var prior: Array = clan.get_construction_command_receipts(0, 8).receipts
		var day := 45 + prior.size()
		var order: Dictionary = clan.queue_treasury_sponsored_demolish(
			handle, 0, loom_id, 1, day * 5, 803 + prior.size(), owner)
		_expect("single civil demolition queues", order.get("ok", false))
		var report := _run_day(clan, day)
		var results: Array = clan.get_construction_command_receipts(0, 8).receipts
		var expected: bool = owner == artisan_sig and prior.size() <= 3
		_expect("only the selected owner's completed units can be removed",
			results.size() == prior.size() + 1 and results.back().command == "construction.demolish"
			and results.back().ok == expected and report.money_error == 0 and report.goods_error == 0
			and clan.get_building_cell_snapshot(0).building_counts_by_type[loom_id] == maxi(0, 3 - prior.size()))

	# Bulk civil demolition respects valid multipliers and clamps to remaining units.
	var bulk_clan := _new_ext(catalog)
	_expect("bulk clan configures", CountryTestHelper.configure_all_technologies(bulk_clan, catalog, 1, 294)
		and bulk_clan.configure_economy(catalog, profile, 1, 294).get("ok", false))
	var bulk_boot: Dictionary = bulk_clan.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, merchant_sig]),
		"population": PackedInt64Array([10, 10]),
		"funds": PackedInt64Array([10000000, 10000000]),
	}, {
		"stock": stock, "building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([loom_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig]),
		"building_counts": PackedInt64Array([15]),
	})
	_expect("bulk demolition fixture bootstraps", bulk_boot.get("ok", false))
	if bulk_boot.get("ok", false):
		_run_day(bulk_clan, 0)
		var bulk_handle := int(bulk_clan.get_country_cell_summary(0).country_handle)
		var first_bulk: Dictionary = bulk_clan.queue_treasury_sponsored_demolish(
			bulk_handle, 0, loom_id, 10, 5, 901, artisan_sig)
		_expect("bulk civil demolition queues for x10", first_bulk.get("ok", false))
		var first_report := _run_day(bulk_clan, 1)
		var bulk_receipts: Array = bulk_clan.get_construction_command_receipts(0, 8).receipts
		_expect("bulk civil demolition removes 10 units cleanly",
			bulk_receipts.size() == 1 and bulk_receipts.back().ok == true
			and bulk_receipts.back().get("ordered_units", -1) == 10 and bulk_receipts.back().get("accepted_units", -1) == 10
			and first_report.money_error == 0 and first_report.goods_error == 0
			and bulk_clan.get_building_cell_snapshot(0).building_counts_by_type[loom_id] == 5)
		var second_bulk: Dictionary = bulk_clan.queue_treasury_sponsored_demolish(
			bulk_handle, 0, loom_id, 10, 10, 902, artisan_sig)
		_expect("second bulk civil demolition queues when remaining < multiplier", second_bulk.get("ok", false))
		var second_report := _run_day(bulk_clan, 2)
		bulk_receipts = bulk_clan.get_construction_command_receipts(0, 8).receipts
		_expect("bulk civil demolition clamps to remaining 5 units",
			bulk_receipts.size() == 2 and bulk_receipts.back().ok == true
			and bulk_receipts.back().get("ordered_units", -1) == 10 and bulk_receipts.back().get("accepted_units", -1) == 5
			and second_report.money_error == 0 and second_report.goods_error == 0
			and bulk_clan.get_building_cell_snapshot(0).building_counts_by_type[loom_id] == 0)
		var empty_bulk: Dictionary = bulk_clan.queue_treasury_sponsored_demolish(
			bulk_handle, 0, loom_id, 10, 15, 903, artisan_sig)
		_expect("empty bulk civil demolition queues before epoch check", empty_bulk.get("ok", false))
		_run_day(bulk_clan, 3)
		bulk_receipts = bulk_clan.get_construction_command_receipts(0, 8).receipts
		_expect("bulk civil demolition rejects once 0 units remain",
			bulk_receipts.size() == 3 and bulk_receipts.back().ok == false
			and bulk_receipts.back().get("ordered_units", -1) == 10 and bulk_receipts.back().get("accepted_units", -1) == 0
			and bulk_receipts.back().code == "demolish_owned_count_insufficient")


func _test_endogenous_investment_repairs_dead_merchant(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var death_rates: PackedInt64Array = catalog.signature_death_rate_q32.duplicate()
	death_rates[merchant_sig] = 4294967296
	catalog.signature_death_rate_q32 = death_rates
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var hunting_id := building_ids.find("stone_age_hunting_camp")
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	_minimize_household_good_demand(catalog, tool_good)
	_ensure_building_input(catalog, hunting_id, tool_good, 1000, 65536)
	profile.merchant_market_making_days_q16 = 1966080
	profile.resource_safe_harvest_q16 = 0
	_pin_building_input_candidates(catalog, deadwood_id, tool_good)
	_block_construction_except(catalog, PackedInt32Array([knapping_id]), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("dead-merchant investment country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 286))
	_expect("dead-merchant investment runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 286).get("ok", false)))
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var wild_game_resource := resource_ids.find("wild_game")
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var wild_game_reserve: int = int(ext.component_id(StringName(
		reserve_slots[wild_game_resource])))
	ext.write_f32_range(wild_game_reserve, 0, PackedFloat32Array([1000000000.0]))
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	_zero_tool_good_stock(catalog, stock)
	stock[tool_good] = 250
	var prices: PackedInt32Array = catalog.good_default_price.duplicate()
	prices[tool_good] = int((catalog.good_reference_max_price as PackedInt32Array)[tool_good])
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([2, 23, 1]),
		"funds": PackedInt64Array([100000, 530000000, 100000000]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0, 0, 0]),
		"building_type_ids": PackedInt32Array([
			knapping_id, hunting_id, deadwood_id]),
		"building_owner_signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([2, 10, 3]),
	})
	_expect("dead-merchant investment fixture bootstraps", bool(boot.get("ok", false)))
	var repair_report := _run_day(ext, 0)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	_expect("structural commit repairs merchant before the capital review",
		bool(repair_report.get("done", false)) and
		not bool(repair_report.get("fatal", false)) and
		int(repair_report.get("merchant_repairs", 0)) > 0 and
		int(repair_report.get("building_investments_started", 0)) == 0 and
		_sum_u8(pop.merchant_flags as PackedByteArray) == 1)
	_run_day(ext, 1)
	var report := _run_day(ext, 2)
	_expect("repaired merchant supports the next endogenous construction review",
		int(report.get("building_investments_started", 0)) >= 1 and
		int(report.get("building_investments_started", 0)) <= 4)
	_expect("dead-merchant construction conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _test_production_income_consumption_order(source_catalog: Dictionary, profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("phase-order country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 177))
	_expect("phase-order runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 177).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("industrialist|default")
	var worker_sig := signatures.find("industrial_worker|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var plant_id := (catalog.building_type_ids as PackedStringArray).find("staple_food_plant")
	var prepared_good := (catalog.good_ids as PackedStringArray).find("prepared_staples")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	stock[prepared_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 100, 10, 10]),
		"funds": PackedInt64Array([1000000000, 0, 0, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([plant_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("phase-order population and plant bootstrap", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	_expect("phase-order cycle conserves all ledgers",
		bool(report.get("done", false)) and not bool(report.get("fatal", false)) and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var worker_row := _row_for_signature(pop, worker_sig)
	var manager_row := _row_for_signature(pop, manager_sig)
	var incomes: PackedInt64Array = pop.epoch_income_by_cohort
	var expenses: PackedInt64Array = pop.epoch_expense_by_cohort
	_expect("zero-cash employees spend same-cycle wage income",
		worker_row >= 0 and manager_row >= 0 and
		int(incomes[worker_row]) > 0 and int(expenses[worker_row]) > 0 and
		int(incomes[manager_row]) > 0 and int(expenses[manager_row]) > 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var sold := int((buildings.last_sold as PackedInt64Array)[0])
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var closing_prepared := _good_value(market, "stock", "prepared_staples")
	_expect("same-cycle produced food is sold before household clearing",
		sold > 0 and closing_prepared >= 0 and closing_prepared < sold)

func _test_scarce_output_cost_floor(source_catalog: Dictionary, profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var plant_id := (catalog.building_type_ids as PackedStringArray).find("staple_food_plant")
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_quantities: PackedInt64Array = catalog.building_output_quantities
	output_quantities[int(output_offsets[plant_id])] = 1000
	catalog.building_output_quantities = output_quantities
	var ext := _new_ext(catalog)
	_expect("cost-floor country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 178))
	_expect("cost-floor runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 178).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("industrialist|default")
	var worker_sig := signatures.find("industrial_worker|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	stock[(catalog.good_ids as PackedStringArray).find("prepared_staples")] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 100, 10, 10]),
		"funds": PackedInt64Array([100000000, 1000000, 1000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([plant_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("cost-floor plant bootstraps", bool(boot.get("ok", false)))
	_run_day(ext, 0)
	var market0: Dictionary = ext.get_market_cell_snapshot(0)
	var price0 := _good_i32_value(market0, "price", "prepared_staples")
	var anchor0 := _good_i32_value(market0, "cost_anchor_price", "prepared_staples")
	var target0 := _good_value(market0, "merchant_inventory_target", "prepared_staples")
	var stock0 := _good_value(market0, "stock", "prepared_staples")
	_run_day(ext, 1)
	var market1: Dictionary = ext.get_market_cell_snapshot(0)
	var price1 := _good_i32_value(market1, "price", "prepared_staples")
	var rate_limited_floor := mini(anchor0, price0 + int(price0 * 8192 / 65536))
	_expect("scarce output remains below its target inventory",
		stock0 < target0)
	_expect("scarce output price rises to the rate-limited producer cost floor",
		price1 >= rate_limited_floor)

func _test_survival_retention_cap(catalog: Dictionary, source_profile: Dictionary) -> void:
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var ext := _new_ext(catalog)
	_expect("retention-cap country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 179))
	_expect("retention-cap runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 179).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var gathering_id := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([1000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("retention-cap settlement bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var output := int((buildings.last_output as PackedInt64Array)[0])
	var retained := int((buildings.last_retained as PackedInt64Array)[0])
	var sold := int((buildings.last_sold as PackedInt64Array)[0])
	var discarded := int((buildings.last_discarded as PackedInt64Array)[0])
	_expect("survival retention is positive but capped below production",
		output > 0 and retained > 0 and retained < output and sold > 0)
	_expect("consumed retained output offsets livelihood without minting cash",
		int((buildings.owner_livelihood_in_kind_credit as PackedInt64Array)[0]) > 0 and
		int(report.get("money_error", 1)) == 0)
	_expect("retention-cap output reconciles sale, retention, and discard",
		output == retained + sold + discarded)
	_expect("retention-cap cycle conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)
	var next_report := _run_day(ext, 1)
	buildings = ext.get_building_cell_snapshot(0)
	_expect("survival-food production keeps the subsistence probe floor",
		int((buildings.planned_utilization_q16 as PackedInt32Array)[0]) > 0 and
		int((buildings.planned_utilization_q16 as PackedInt32Array)[0]) <= 65536 and
		int((buildings.planned_utilization_q16 as PackedInt32Array)[0]) >= 65536 / 6)
	_expect("rounding-tolerance cycle conserves every ledger",
		int(next_report.get("population_error", 1)) == 0 and
		int(next_report.get("money_error", 1)) == 0 and
		int(next_report.get("goods_error", 1)) == 0)

func _test_all_survival_food_outputs_are_retained(catalog: Dictionary,
		source_profile: Dictionary) -> void:
	# The farm deliberately produces a token staple amount and a large produce
	# amount. A staple-only retention route would retain only the token output;
	# the aggregate calorie pool must also retain the produce output.
	var fixture_catalog := catalog.duplicate(true)
	var farm_id := (fixture_catalog.building_type_ids as PackedStringArray).find(
		"subsistence_farm")
	var output_offsets: PackedInt32Array = fixture_catalog.building_output_offsets
	var output_quantities: PackedInt64Array = fixture_catalog.building_output_quantities.duplicate()
	output_quantities[int(output_offsets[farm_id])] = 1
	output_quantities[int(output_offsets[farm_id]) + 1] = 1500
	fixture_catalog.building_output_quantities = output_quantities
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var ext := _new_ext(fixture_catalog)
	_expect("multi-food retention country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, fixture_catalog, 1, 1791))
	_expect("multi-food retention runtime configures",
		bool(ext.configure_economy(fixture_catalog, profile, 1, 1791).get("ok", false)))
	# The default test resource bridge has only 1000 reserve units per cell;
	# Raise the farm's arable capacity so this test isolates retention.
	_seed_resource_reserve(ext, fixture_catalog, "arable_land", 1000000.0)
	var signatures: PackedStringArray = fixture_catalog.signature_keys
	var farmer_sig := signatures.find("subsistence_farmer|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods := PackedInt64Array()
	goods.resize((fixture_catalog.good_ids as PackedStringArray).size())
	goods.fill(0)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([farmer_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"stock": goods,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([farm_id]),
		"building_owner_signature_ids": PackedInt32Array([farmer_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("multi-food retention settlement bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var row := (buildings.group_type_ids as PackedInt32Array).find(farm_id)
	var retained := int((buildings.last_retained as PackedInt64Array)[row]) if row >= 0 else 0
	_expect("produce output remains retained beside a staple output",
		row >= 0 and retained > 100 and
		int((buildings.last_output as PackedInt64Array)[row]) > retained)
	_expect("multi-food retention cycle conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_survival_flow_replacement_procurement(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("flow-replacement country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 1801))
	_expect("flow-replacement runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 1801).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var gathering_id := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var goods: PackedStringArray = catalog.good_ids
	var food := goods.find("gathered_plants")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([10, 5]),
		"funds": PackedInt64Array([10000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([gathering_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("flow-replacement settlement bootstraps", bool(boot.get("ok", false)))
	var first := _run_day(ext, 0)
	var first_market: Dictionary = ext.get_market_cell_snapshot(0)
	var target := _good_value(first_market, "merchant_inventory_target", "gathered_plants")
	var current := _good_value(first_market, "stock", "gathered_plants")
	var desired := target + maxi(1, int(target / 10))
	var delta := desired - current
	var stock_command: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([4 if delta >= 0 else 5]),
		"effective_days": PackedInt64Array([5]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([0]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([food]),
		"i64_0": PackedInt64Array([absi(delta)]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("flow-replacement stock band is scheduled",
		bool(first.get("done", false)) and target > 0 and delta != 0 and
		bool(stock_command.get("ok", false)))
	var second := _run_day(ext, 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var sold := int((buildings.last_sold as PackedInt64Array)[0])
	_expect("survival producer is paid while opening stock is above target",
		sold > 0 and int(second.get("merchant_survival_procurement_required", 0)) > 0 and
		int(second.get("merchant_survival_procurement_allocated", 0)) > 0)
	_expect("flow-replacement procurement conserves every ledger",
		int(second.get("population_error", 1)) == 0 and
		int(second.get("money_error", 1)) == 0 and
		int(second.get("goods_error", 1)) == 0)

func _test_hunter_subsistence_and_working_capital(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var hunting_id := (catalog.building_type_ids as PackedStringArray).find(
		"stone_age_hunting_camp")
	var resource_offsets: PackedInt32Array = catalog.building_resource_offsets
	var resource_quantities: PackedInt64Array = catalog.building_production_resource_quantities
	resource_quantities[int(resource_offsets[hunting_id])] = 1
	catalog.building_production_resource_quantities = resource_quantities
	var tool_good := (catalog.good_ids as PackedStringArray).find("chipped_stone_tools")
	var game_good := (catalog.good_ids as PackedStringArray).find("meat")
	# A solvent subsistence fixture: one tool unit per day, not an
	# indefinitely escalating hundred-unit industrial bill for a hand camp.
	_ensure_building_input(catalog, hunting_id, tool_good, 1, 65536)
	var profile := source_profile.duplicate(true)
	profile.market_cycle_days = 5
	# This fixture isolates subsistence working capital; private expansion is
	# covered by the investment scenarios and would compete for the same
	# deliberately thin owner cash.
	profile.investment_max_growth_share_q16 = 0
	var ext := _new_ext(catalog)
	_expect("hunter-subsistence country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 181))
	_expect("hunter-subsistence runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 181).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "wild_game", 1000000000.0)
	var signatures: PackedStringArray = catalog.signature_keys
	var hunter_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	stock[tool_good] = 1000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([hunter_sig, merchant_sig]),
		"population": PackedInt64Array([48, 1]),
		"funds": PackedInt64Array([100000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([hunter_sig]),
		"building_counts": PackedInt64Array([24]),
	})
	_expect("hunter-subsistence settlement bootstraps", bool(boot.get("ok", false)))
	var report := {}
	var ledgers_ok := true
	var reserve_seen := false
	var hunter_last_positive := -1
	var hunter_first_zero := -1
	for day in range(120):
		report = _run_day(ext, day)
		var day_buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var day_outputs: Variant = day_buildings.get("last_output", PackedInt64Array())
		var day_output := int((day_outputs as PackedInt64Array)[0]) if day_outputs is PackedInt64Array and (day_outputs as PackedInt64Array).size() > 0 else 0
		if day < 8:
			var day_market_trace: Dictionary = ext.get_market_cell_snapshot(0)
			var day_pop_trace: Dictionary = ext.get_population_cell_snapshot(0)
			print("  hunter day trace=", day, {
				"price": _snapshot_i32(day_market_trace, "price", tool_good),
				"owner_funds": _snapshot_i64(ext.get_population_cell_snapshot(0), "funds_by_cohort", 0),
				"filled_owner_count": _snapshot_i64(day_buildings, "filled_owner", 0),
				"unemployed": _sum_i64(ext.get_population_cell_snapshot(0).get("unemployed_by_cohort", PackedInt64Array())),
				"last_input": int((day_buildings.last_input as PackedInt64Array)[0]),
				"last_output": day_output,
				"last_sold": _snapshot_i64(day_buildings, "last_sold", 0),
				"last_retained": _snapshot_i64(day_buildings, "last_retained", 0),
				"last_receipt": _snapshot_i64(day_buildings, "last_market_receipt", 0),
				"last_revenue": _snapshot_i64(day_buildings, "last_revenue", 0),
				"in_kind": _snapshot_i64(day_buildings, "last_in_kind_livelihood_value", 0),
				"filled": _snapshot_i64(day_buildings, "filled_owner", 0),
				"climate": _snapshot_i32(day_buildings, "last_climate_capacity_q16", 0),
				"observed": _snapshot_i32(day_buildings, "last_observed_capacity_days_q16", 0),
				"target": _snapshot_i64(day_market_trace, "merchant_inventory_target", game_good),
				"game_stock": _good_value(day_market_trace, "stock", "meat"),
				"game_withdraw": _good_value(day_market_trace, "realized_withdrawal_ema", "meat"),
				"epoch_income": _snapshot_i64(day_pop_trace, "epoch_income_by_cohort", 0),
				"epoch_expense": _snapshot_i64(day_pop_trace, "epoch_expense_by_cohort", 0),
				"inkind_pop": _snapshot_i64(day_pop_trace, "epoch_in_kind_income_by_cohort", 0),
				"funded": _snapshot_i32(day_buildings, "funded_capacity_q16", 0),
				"working": int((day_buildings.owner_working_capital_allocated as PackedInt64Array)[0]),
				"intent": _snapshot_i64(day_buildings, "purchase_intent_capacity_q16", 0)})
		if day_output > 0:
			hunter_last_positive = day
		elif hunter_last_positive >= 0 and hunter_first_zero < 0:
			hunter_first_zero = day
			var day_market: Dictionary = ext.get_market_cell_snapshot(0)
			var reserve_probe: Variant = day_buildings.get("building_resource_effective_reserve", PackedInt64Array())
			print("  hunter first zero=", day, {
				"type": int((day_buildings.group_type_ids as PackedInt32Array)[0]),
				"state": int((day_buildings.operating_state as PackedByteArray)[0]),
				"count": int((day_buildings.group_counts as PackedInt64Array)[0]),
				"planned": _snapshot_i32(day_buildings, "planned_utilization_q16", 0),
				"funded": _snapshot_i32(day_buildings, "funded_capacity_q16", 0),
				"climate": _snapshot_i32(day_buildings, "last_climate_capacity_q16", 0),
				"capacity": _snapshot_i32(day_buildings, "last_capacity_q16", 0),
				"owner_funds": _snapshot_i64(ext.get_population_cell_snapshot(0), "funds_by_cohort", 0),
				"resource_reserve": reserve_probe,
				"resource_ids": catalog.building_resource_ids,
				"tool_stock": _snapshot_i64(day_market, "stock", tool_good),
				"input_reserve": _snapshot_i64(day_market, "production_input_reserve", tool_good),
				"working": day_buildings.get("owner_working_capital_allocated"),
				"intent": day_buildings.get("purchase_intent_capacity_q16"),
				"selected": day_buildings.get("group_input_selected_good_ids"),
				"merchant_cash": day_market.get("merchant_cash"),
				"debt": _snapshot_i64(day_buildings, "merchant_debt_principal", 0),
				"debt_term": _snapshot_i32(day_buildings, "merchant_debt_term_cycles_left", 0)})
		ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 and \
			int(report.get("money_error", 1)) == 0 and int(report.get("goods_error", 1)) == 0
		reserve_seen = reserve_seen or int(report.get("owner_working_capital_reserved", 0)) > 0
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var hunter_row := _row_for_signature(pop, hunter_sig)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	_expect("hunter subsistence remains an active explicitly financed producer",
		hunter_row >= 0 and not (buildings.group_type_ids as PackedInt32Array).is_empty() and
		int((buildings.operating_state as PackedByteArray)[0]) == 0 and
		int((buildings.last_output as PackedInt64Array)[0]) > 0)
	_expect("hunter fixture exercises working-capital protection",
		reserve_seen)
	_expect("hunter-subsistence cycles conserve every ledger", ledgers_ok)


func _test_renewable_harvest_budget_is_shared(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.resource_safe_harvest_q16 = 32768
	profile.resource_min_reserve_q16 = 22938
	var hunting_id := (catalog.building_type_ids as PackedStringArray).find(
		"stone_age_hunting_camp")
	var wild_game_id := (catalog.building_resource_ids as PackedStringArray).find(
		"wild_game")
	var resource_offsets: PackedInt32Array = catalog.building_resource_offsets
	var resource_quantities: PackedInt64Array = \
		catalog.building_production_resource_quantities
	resource_quantities[int(resource_offsets[hunting_id])] = 100000
	catalog.building_production_resource_quantities = resource_quantities
	var capacities: PackedInt64Array = catalog.building_resource_ecology_capacity
	var growth_rates: PackedInt32Array = catalog.building_resource_ecology_growth_q16
	capacities[wild_game_id] = 1000000
	growth_rates[wild_game_id] = 65536
	catalog.building_resource_ecology_capacity = capacities
	catalog.building_resource_ecology_growth_q16 = growth_rates
	var ext := _new_ext(catalog)
	_expect("renewable-budget country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 8181))
	_expect("renewable-budget runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 8181).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var hunter_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([hunter_sig, merchant_sig]),
		"population": PackedInt64Array([48, 1]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([hunter_sig]),
		"building_counts": PackedInt64Array([24]),
	})
	_expect("renewable-budget fixture bootstraps", bool(boot.get("ok", false)))
	_run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var harvested := int((buildings.last_resource as PackedInt64Array)[0])
	# capacity/8 * growth * safe share * five-day epoch = 312500 fixed units.
	_expect("renewable extractors share the five-day safe-harvest budget",
		harvested > 0 and harvested <= 312500)


func _test_open_access_cpue_tracks_stock_density(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var outputs := PackedInt64Array()
	for reserve_value in [1000.0, 250.0]:
		var catalog := source_catalog.duplicate(true)
		var profile := source_profile.duplicate(true)
		profile.starvation_death_rate_q32 = 0
		profile.resource_safe_harvest_q16 = 0
		var hunting_id := (catalog.building_type_ids as PackedStringArray).find(
			"stone_age_hunting_camp")
		var wild_game_id := (catalog.building_resource_ids as PackedStringArray).find(
			"wild_game")
		var capacities: PackedInt64Array = catalog.building_resource_ecology_capacity
		var growth_rates: PackedInt32Array = catalog.building_resource_ecology_growth_q16
		capacities[wild_game_id] = 1000000
		growth_rates[wild_game_id] = 65536
		catalog.building_resource_ecology_capacity = capacities
		catalog.building_resource_ecology_growth_q16 = growth_rates
		var ext := _new_ext(catalog)
		var reserve_slot := int(ext.component_id(StringName(
			(catalog.building_resource_reserve_slots as PackedStringArray)[wild_game_id])))
		ext.write_f32_range(reserve_slot, 0, PackedFloat32Array([reserve_value]))
		_expect("open-access CPUE country bootstraps",
			CountryTestHelper.configure_all_technologies(ext, catalog, 1, 8282))
		_expect("open-access CPUE runtime configures",
			bool(ext.configure_economy(catalog, profile, 1, 8282).get("ok", false)))
		var signatures: PackedStringArray = catalog.signature_keys
		var stock := PackedInt64Array()
		stock.resize((catalog.good_ids as PackedStringArray).size())
		stock.fill(100000000)
		var boot: Dictionary = ext.bootstrap_economy({
			"cell_indices": PackedInt32Array([0, 0]),
			"signature_ids": PackedInt32Array([
				signatures.find("forager|default"),
				signatures.find("merchant|default"),
			]),
			"population": PackedInt64Array([1, 1]),
			"funds": PackedInt64Array([100000000, 100000000]),
		}, {
			"stock": stock,
			"building_cells": PackedInt32Array([0]),
			"building_type_ids": PackedInt32Array([hunting_id]),
			"building_owner_signature_ids": PackedInt32Array([
				signatures.find("forager|default"),
			]),
			"building_counts": PackedInt64Array([1]),
		})
		_expect("open-access CPUE fixture bootstraps", bool(boot.get("ok", false)))
		_run_day(ext, 0)
		var buildings: Dictionary = ext.get_building_cell_snapshot(0)
		outputs.append(int((buildings.last_output as PackedInt64Array)[0]))
	_expect("open-access CPUE falls continuously with renewable stock density",
		outputs.size() == 2 and outputs[0] > 0 and outputs[1] > 0 and
		outputs[1] < outputs[0] and outputs[1] * 3 <= outputs[0])
	# 满生态容量不能因数量单位重复换算而仅产出千分之一。
	_expect("full-stock open-access hunter produces at least its optional-input floor",
		outputs.size() == 2 and outputs[0] >= 780)

func _test_shortage_recovery_uses_household_stock(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.market_cycle_days = 5
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var gathering_id := building_ids.find("gathering_ground")
	var hearth_id := building_ids.find("communal_hearth")
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_quantities: PackedInt64Array = catalog.building_output_quantities
	output_quantities[int(output_offsets[gathering_id])] = 500
	catalog.building_output_quantities = output_quantities
	var ext := _new_ext(catalog)
	_expect("household-stock recovery country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 183))
	_expect("household-stock recovery runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 183).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var forager_sig := signatures.find("forager|default")
	var artisan_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var plant_id := goods.find("gathered_plants")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock[plant_id] = 1000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, artisan_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1, 1]),
		"funds": PackedInt64Array([100000000, 100000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([gathering_id, hearth_id]),
		"building_owner_signature_ids": PackedInt32Array([forager_sig, artisan_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("household-stock recovery settlement bootstraps", bool(boot.get("ok", false)))
	_run_day(ext, 0)
	var priority_market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("non-survival hearth cannot reserve staple food ahead of households",
		_good_value(priority_market, "production_input_reserve", "gathered_plants") == 0)
	_run_day(ext, 1)
	var market0: Dictionary = ext.get_market_cell_snapshot(0)
	var removable := maxi(0, _good_value(market0, "stock", "gathered_plants") - 1)
	var remove_result: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([5]),
		"effective_days": PackedInt64Array([2]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([0]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([plant_id]),
		"i64_0": PackedInt64Array([removable]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("household-stock recovery drain queues", bool(remove_result.get("ok", false)))
	_run_day(ext, 2)
	var buildings1: Dictionary = ext.get_building_cell_snapshot(0)
	var row1 := (buildings1.group_type_ids as PackedInt32Array).find(gathering_id)
	var utilization1 := int((buildings1.planned_utilization_q16 as PackedInt32Array)[row1])
	var market1: Dictionary = ext.get_market_cell_snapshot(0)
	var household1 := _good_value(market1, "household_available_stock", "gathered_plants")
	_run_day(ext, 3)
	var buildings2: Dictionary = ext.get_building_cell_snapshot(0)
	var row2 := (buildings2.group_type_ids as PackedInt32Array).find(gathering_id)
	var utilization2 := int((buildings2.planned_utilization_q16 as PackedInt32Array)[row2])
	_expect("one-unit raw stock does not block shortage recovery",
		row1 >= 0 and row2 >= 0 and household1 <= 1 and
		utilization2 >= utilization1 and utilization2 > 0)

func _test_business_demand_recovers_industrial_utilization(
		source_catalog: Dictionary, source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_good := goods.find("chipped_stone_tools")
	var logs_good := goods.find("logs")
	# Household recipes may now include chipped tools. Isolate business use.
	for component in range(catalog.component_good_ids.size()):
		if catalog.component_good_ids[component] == tool_good:
			catalog.component_good_ids[component] = goods.find("tools")
	_block_construction_except(catalog, PackedInt32Array([knapping_id, deadwood_id]),
		_luxury_blocking_good(catalog))
	_ensure_building_input(catalog, deadwood_id, tool_good, 1000, 65536)
	var input_offsets: PackedInt32Array = catalog.building_input_offsets
	var timber_input := int(input_offsets[deadwood_id])
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	for candidate_idx in range(
			int(candidate_offsets[timber_input]),
			int(candidate_offsets[timber_input + 1])):
		candidate_goods[candidate_idx] = tool_good
	catalog.building_input_candidate_good_ids = candidate_goods
	var ext := _new_ext(catalog)
	_expect("business-demand recovery country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 187))
	_expect("business-demand recovery runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 187).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[tool_good] = 0
	stock[logs_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 3, 1]),
		"funds": PackedInt64Array([200000, 200000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([knapping_id, deadwood_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 3]),
	})
	_expect("business-demand recovery fixture bootstraps", bool(boot.get("ok", false)))
	var ledgers_ok := true
	for day in range(7):
		var report := _run_day(ext, day)
		var trace_market: Dictionary = ext.get_market_cell_snapshot(0)
		var trace_buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var trace_type_ids: Variant = trace_buildings.get("group_type_ids", PackedInt32Array())
		var trace_group := (trace_type_ids as PackedInt32Array).find(knapping_id) if trace_type_ids is PackedInt32Array else -1
		if trace_group >= 0:
			print("  business day trace=", day, {"util": _snapshot_i32(trace_buildings, "planned_utilization_q16", trace_group), "funded": _snapshot_i32(trace_buildings, "funded_capacity_q16", trace_group), "working": _snapshot_i64(trace_buildings, "owner_working_capital_allocated", trace_group), "input": _snapshot_i64(trace_buildings, "last_input", trace_group), "output": _snapshot_i64(trace_buildings, "last_output", trace_group), "filled": _snapshot_i64(trace_buildings, "filled_owner", trace_group), "required": _snapshot_i64(trace_buildings, "owner_required", trace_group), "openings": _snapshot_i64(trace_buildings, "owner_openings", trace_group), "projected": _snapshot_i64(trace_buildings, "projected_owner_income_per_day", trace_group), "debt": _snapshot_i64(trace_buildings, "merchant_debt_principal", trace_group), "selected": trace_buildings.get("group_input_selected_good_ids"), "tool_stock": _good_value(trace_market, "stock", "chipped_stone_tools"), "logs_stock": _good_value(trace_market, "stock", "logs"), "bema": _good_value(trace_market, "business_demand_ema", "chipped_stone_tools")})
		ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 and \
			int(report.get("money_error", 1)) == 0 and \
			int(report.get("goods_error", 1)) == 0
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(knapping_id)
	var utilization := int((buildings.planned_utilization_q16 as PackedInt32Array)[group]) \
		if group >= 0 else 0
	_expect("business-only tool demand remains visible to production planning",
		_good_value(market, "business_demand_ema", "chipped_stone_tools") > 0 and
		_good_value(market, "demand_ema", "chipped_stone_tools") == 0)
	_expect("business shortage keeps knapping above the industrial probe floor",
		group >= 0 and utilization > 65536 / 32)
	_expect("business-demand recovery cycles conserve every ledger", ledgers_ok)

func _test_input_shortage_propagates_to_upstream(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var stone_collector_id := building_ids.find("stone_collector")
	var knapping_id := building_ids.find("knapping_workshop")
	var deadwood_id := building_ids.find("deadwood_gathering_camp")
	var goods: PackedStringArray = catalog.good_ids
	var raw_stone_good := goods.find("raw_stone")
	var tool_good := goods.find("chipped_stone_tools")
	var logs_good := goods.find("logs")
	_ensure_building_input(catalog, knapping_id, raw_stone_good, 100, 65536)
	_ensure_building_input(catalog, deadwood_id, tool_good, 100, 65536)
	_minimize_household_good_demand(catalog, tool_good)
	_require_materials_for_primitive_collectors(catalog, tool_good)
	_block_construction_except(catalog, PackedInt32Array([
		stone_collector_id, knapping_id, deadwood_id]), _luxury_blocking_good(catalog))
	# Make the downstream timber producer consume the same tools made by the
	# knapping workshop, so its output gap creates a business demand signal.
	var input_offsets: PackedInt32Array = catalog.building_input_offsets
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	var timber_input := int(input_offsets[deadwood_id])
	for candidate_idx in range(int(candidate_offsets[timber_input]),
			int(candidate_offsets[timber_input + 1])):
		candidate_goods[candidate_idx] = tool_good
	catalog.building_input_candidate_good_ids = candidate_goods
	var ext := _new_ext(catalog)
	_expect("shortage-propagation country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 191))
	_expect("shortage-propagation runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 191).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000)
	stock[raw_stone_good] = 0
	stock[tool_good] = 0
	stock[logs_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 6, 1]),
		"funds": PackedInt64Array([200000, 400000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0, 0]),
		"building_type_ids": PackedInt32Array([
			knapping_id, deadwood_id, stone_collector_id]),
		"building_owner_signature_ids": PackedInt32Array([
			artisan_sig, forager_sig, forager_sig]),
		"building_counts": PackedInt64Array([1, 3, 1]),
	})
	_expect("shortage-propagation fixture bootstraps", bool(boot.get("ok", false)))
	var ledgers_ok := true
	var intent_seen := false
	var desired_seen := false
	var unfunded_seen := false
	var ema_seen := false
	var quarry_opportunity := false
	var raw_stone_recovered := false
	var knapping_output_seen := false
	for day in range(10):
		var report := _run_day(ext, day)
		ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 and \
			int(report.get("money_error", 1)) == 0 and \
			int(report.get("goods_error", 1)) == 0
		var market: Dictionary = ext.get_market_cell_snapshot(0)
		var buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var knapping_row := (buildings.group_type_ids as PackedInt32Array).find(knapping_id)
		var quarry_row := (buildings.group_type_ids as PackedInt32Array).find(stone_collector_id)
		if knapping_row >= 0:
			intent_seen = intent_seen or int((buildings.purchase_intent_capacity_q16 as PackedInt64Array)[knapping_row]) > 0
			knapping_output_seen = knapping_output_seen or int((buildings.last_output as PackedInt64Array)[knapping_row]) > 0
		if quarry_row >= 0:
			quarry_opportunity = quarry_opportunity or int((buildings.last_output as PackedInt64Array)[quarry_row]) > 0
		desired_seen = desired_seen or _good_value(market, "desired_business_demand", "raw_stone") > 0
		unfunded_seen = unfunded_seen or _good_value(market, "unfunded_business_demand", "raw_stone") > 0
		ema_seen = ema_seen or _good_value(market, "business_demand_ema", "raw_stone") > 0
		raw_stone_recovered = raw_stone_recovered or _good_value(market, "stock", "raw_stone") > 0
	_expect("missing input keeps a bounded purchase intent", intent_seen)
	_expect("missing input publishes unfunded upstream demand", desired_seen and unfunded_seen)
	_expect("upstream demand reaches the business-demand EMA", ema_seen)
	_expect("stone collector receives a production opportunity", quarry_opportunity)
	_expect("raw_stone stock recovers without synthetic goods", raw_stone_recovered)
	_expect("knapping eventually resumes after raw_stone recovery", knapping_output_seen)
	_expect("shortage-propagation cycles conserve every ledger", ledgers_ok)

func _test_leontief_derived_demand_cold_start(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	# Vacant knapping + household tool shortage must create raw_stone shadow demand
	# and lift raw_stone price without any realized knapping purchases.
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.market_cycle_days = 1
	profile.startup_demand_runtime_mode = "ACTIVE"
	# Keep the downstream workshop vacant while testing demand propagation.
	profile.employment_mobility_daily_q16 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var stone_collector_id := building_ids.find("stone_collector")
	var knapping_id := building_ids.find("knapping_workshop")
	var goods: PackedStringArray = catalog.good_ids
	var raw_stone_good := goods.find("raw_stone")
	var tool_good := goods.find("chipped_stone_tools")
	_block_construction_except(catalog, PackedInt32Array([
		stone_collector_id, knapping_id]), _luxury_blocking_good(catalog))
	_ensure_building_input(catalog, knapping_id, raw_stone_good, 1000, 65536)
	var owner_slots: PackedInt64Array = catalog.building_owner_slots.duplicate()
	owner_slots[stone_collector_id] = 6
	catalog.building_owner_slots = owner_slots
	_set_building_first_output_quantity(catalog, stone_collector_id, 1)
	_pin_household_need_good(catalog, "household_goods", tool_good, 1000)
	var ext := _new_ext(catalog)
	_expect("leontief-derived country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 203))
	_expect("leontief-derived runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 203).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "stone", 1000000000.0)
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var forager_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(500000)
	stock[raw_stone_good] = 0
	_zero_tool_good_stock(catalog, stock)
	# No artisans: knapping stays vacant while foragers still demand tools.
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([forager_sig, merchant_sig]),
		"population": PackedInt64Array([6, 1]),
		"funds": PackedInt64Array([800000000, 1000000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([knapping_id, stone_collector_id]),
		"building_owner_signature_ids": PackedInt32Array([
			artisan_sig, forager_sig]),
		"building_counts": PackedInt64Array([2, 1]),
	})
	_expect("leontief-derived fixture bootstraps", bool(boot.get("ok", false)))
	print("  derived sig map=", {"keys": catalog.signature_keys, "ids": {"artisan": artisan_sig, "forager": forager_sig, "merchant": merchant_sig}})
	var raw_stone_price0 := _good_value(ext.get_market_cell_snapshot(0), "price", "raw_stone")
	var derived_seen := false
	var raw_stone_price_up := false
	var knapping_stayed_vacant := true
	var ledgers_ok := true
	for day in range(8):
		var report := _run_day(ext, day)
		var trace_market: Dictionary = ext.get_market_cell_snapshot(0)
		var trace_buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var trace_type_ids: Variant = trace_buildings.get("group_type_ids", PackedInt32Array())
		var trace_group := (trace_type_ids as PackedInt32Array).find(knapping_id) if trace_type_ids is PackedInt32Array else -1
		if trace_group >= 0:
			var trace_pop_dbg: Dictionary = ext.get_population_cell_snapshot(0)
			print("  derived pop debug=", {"sigs": trace_pop_dbg.get("signature_ids"), "pops": trace_pop_dbg.get("populations"), "owners": trace_pop_dbg.get("owner_employed_by_cohort"), "employees": trace_pop_dbg.get("employee_employed_by_cohort")})
			print("  derived day trace=", day, {"filled": _snapshot_i64(trace_buildings, "filled_owner", trace_group), "required": _snapshot_i64(trace_buildings, "owner_required", trace_group), "openings": _snapshot_i64(trace_buildings, "owner_openings", trace_group), "util": _snapshot_i32(trace_buildings, "planned_utilization_q16", trace_group), "funded": _snapshot_i32(trace_buildings, "funded_capacity_q16", trace_group), "working": _snapshot_i64(trace_buildings, "owner_working_capital_allocated", trace_group), "projected": _snapshot_i64(trace_buildings, "projected_owner_income_per_day", trace_group), "price": _good_value(trace_market, "price", "raw_stone"), "derived": _good_value(trace_market, "derived_business_demand", "raw_stone"), "business_raw_stone": _good_value(trace_market, "business_demand_ema", "raw_stone"), "business_tools": _good_value(trace_market, "business_demand_ema", "chipped_stone_tools"), "tool_stock": _good_value(trace_market, "stock", "chipped_stone_tools")})
		ledgers_ok = ledgers_ok and int(report.get("population_error", 1)) == 0 \
			and int(report.get("money_error", 1)) == 0 \
			and int(report.get("goods_error", 1)) == 0
		var market: Dictionary = ext.get_market_cell_snapshot(0)
		var derived := _good_value(market, "derived_business_demand", "raw_stone")
		derived_seen = derived_seen or derived > 0
		raw_stone_price_up = raw_stone_price_up or _good_value(market, "price", "raw_stone") > raw_stone_price0
		var buildings: Dictionary = ext.get_building_cell_snapshot(0)
		var knap_group := (buildings.group_type_ids as PackedInt32Array).find(knapping_id)
		if knap_group >= 0 and int((buildings.filled_owner as PackedInt64Array)[knap_group]) > 0:
			knapping_stayed_vacant = false
	_expect("vacant knapping remains unstaffed in derived-demand fixture",
		knapping_stayed_vacant)
	_expect("tool shortage derives raw_stone shadow demand without knapping sales",
		derived_seen)
	_expect("derived raw_stone demand lifts raw_stone price over cold-start cycles",
		raw_stone_price_up)
	_expect("leontief-derived cycles conserve every ledger", ledgers_ok)
	var final_report: Dictionary = ext.get_economy_report()
	_expect("derived demand diagnostics are published",
		int(final_report.get("derived_business_demand_lanes", 0)) >= 0 and
		final_report.has("derived_business_demand_weight_q16"))

func _supply_chain_catalog(source_catalog: Dictionary, single_tool: bool,
		hard_tools: bool = true) -> Dictionary:
	var catalog := source_catalog.duplicate(true)
	var ids: PackedStringArray = catalog.building_type_ids
	var goods: PackedStringArray = catalog.good_ids
	_block_construction_except(catalog, PackedInt32Array([
		ids.find("gathering_ground"), ids.find("knapping_workshop"),
		ids.find("stone_collector")]), 0)
	if single_tool:
		for stable_id in ["gathering_ground", "stone_collector"]:
			_pin_building_input_candidates(catalog, ids.find(stable_id),
				goods.find("chipped_stone_tools"))
	# The cold-start shadow-chain regressions exercise hard-input Leontief
	# conduction. Optional tools keep their authored soft semantics in the
	# dedicated soft-input negative control below.
	if hard_tools:
		_set_building_input_required_q16(catalog, ids.find("gathering_ground"), 65536)
	return catalog


func _supply_chain_profile(source_profile: Dictionary, worker: bool) -> Dictionary:
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	profile.startup_demand_runtime_mode = "ACTIVE"
	profile.economy_cadence_force_market_days = 1
	profile.economy_cadence_force_slow_days = 5
	profile.economy_cadence_force_investment_days = 10
	profile.worker_enabled = worker
	profile.worker_market_threshold = 1
	return profile


func _supply_chain_stock(catalog: Dictionary, cells: int) -> PackedInt64Array:
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size() * cells)
	stock.fill(10000000)
	# Keep the authored food/tool/raw_stone recipes and prices. Only these shelves
	# are empty; unrelated survival and construction goods cannot bind the test.
	var one_market := PackedInt64Array()
	one_market.resize(goods.size())
	one_market.fill(10000000)
	_zero_tool_good_stock(catalog, one_market)
	one_market[goods.find("raw_stone")] = 0
	one_market[goods.find("gathered_plants")] = 0
	for cell in cells:
		for good in goods.size():
			stock[cell * goods.size() + good] = one_market[good]
	return stock


func _supply_chain_day(ext: Object, day: int) -> Dictionary:
	var report: Dictionary = {}
	for slice in 2048:
		report = ext.run_economy_slice({
			"day_index": day, "tick_index": day * 10000 + slice})
		if bool(report.get("done", false)) or bool(report.get("fatal", false)):
			break
	return report


func _test_unbuilt_multilevel_input_chain(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := _supply_chain_catalog(source_catalog, true)
	var profile := _supply_chain_profile(source_profile, false)
	var ext := _new_ext(catalog)
	_expect("unbuilt chain country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 203))
	_expect("unbuilt chain economy configures",
		bool(ext.configure_economy(catalog, profile, 1, 203).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	_expect("unbuilt chain has no initial producers", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([
			signatures.find("forager|default"), signatures.find("merchant|default")]),
		"population": PackedInt64Array([39, 1]),
		"funds": PackedInt64Array([23400000, 600000]),
	}, {"stock": _supply_chain_stock(catalog, 1)}).get("ok", false)))
	var report := _supply_chain_day(ext, 0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("food shortage conducts through unbuilt tools to unbuilt raw_stone",
		_good_value(market, "derived_business_demand", "chipped_stone_tools") > 0
		and _good_value(market, "derived_business_demand", "raw_stone") > 0)
	_expect("upstream forecast raises raw_stone price before the first purchase",
		_good_value(market, "price", "raw_stone") > int(catalog.good_default_price[
			(catalog.good_ids as PackedStringArray).find("raw_stone")])
		and _good_value(market, "business_demand_ema", "raw_stone") == 0)
	_expect("cyclic tool/raw_stone recipes stay bounded and create no goods",
		_good_value(market, "derived_business_demand", "raw_stone") < 100000
		and _good_value(market, "stock", "raw_stone") == 0
		and _good_value(market, "stock", "chipped_stone_tools") == 0
		and (ext.get_building_cell_snapshot(0).group_type_ids as PackedInt32Array).is_empty())
	_expect("unbuilt chain forecast conserves all ledgers",
		not bool(report.get("fatal", false)) and bool(report.get("done", false))
		and int(report.get("population_error", 1)) == 0
		and int(report.get("money_error", 1)) == 0
		and int(report.get("goods_error", 1)) == 0)
	for day in range(1, 4):
		_supply_chain_day(ext, day)
	var restored := _new_ext(catalog)
	var restore_ok := CountryTestHelper.configure_all_technologies(restored, catalog, 1, 203)
	var country_chunks: Array[PackedByteArray] = []
	restore_ok = restore_ok and bool(ext.begin_country_save(4096).get("ok", false))
	while true:
		var chunk: PackedByteArray = ext.read_country_save_chunk(4096)
		if chunk.is_empty():
			break
		country_chunks.append(chunk)
	restore_ok = restore_ok and bool(ext.end_country_save().get("ok", false))
	restore_ok = restore_ok and bool(restored.begin_country_restore().get("ok", false))
	for chunk in country_chunks:
		restore_ok = restore_ok and bool(restored.feed_country_restore_chunk(chunk).get("ok", false))
	restore_ok = restore_ok and bool(restored.end_country_restore().get("ok", false))
	restore_ok = restore_ok and bool(restored.configure_economy(catalog, profile, 1, 203).get("ok", false))
	for slot_name in catalog.building_resource_reserve_slots:
		restored.write_f32_range(restored.component_id(StringName(slot_name)), 0,
			ext.snapshot_f32(ext.component_id(StringName(slot_name))))
	var saved: Dictionary = ext.capture_economy_ecp2(0)
	restore_ok = restore_ok and bool(saved.get("ok", false))
	restore_ok = restore_ok and bool(restored.restore_economy_ecp2(
		saved.get("bytes", PackedByteArray())).get("ok", false))
	_expect("unbuilt upstream chain ECP2 round trip preserves full state",
		restore_ok and ext.get_economy_state_hash() == restored.get_economy_state_hash())
	var continuation_ok := restore_ok
	if restore_ok:
		# Day four refreshes the single live cell in the default four-day spread.
		# Both worlds then continue with the same frozen-input/cache sequence.
		for day in range(4, 16):
			_supply_chain_day(ext, day)
			_supply_chain_day(restored, day)
			continuation_ok = continuation_ok and \
				ext.get_economy_state_hash() == restored.get_economy_state_hash()
	_expect("restored upstream chain retains twelve daily full hashes", continuation_ok)


func _test_soft_input_shadow_requires_real_demand(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := _supply_chain_catalog(source_catalog, true, false)
	var profile := _supply_chain_profile(source_profile, false)
	var ext := _new_ext(catalog)
	_expect("soft-input shadow control country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 209))
	_expect("soft-input shadow control economy configures",
		bool(ext.configure_economy(catalog, profile, 1, 209).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	_expect("soft-input shadow control bootstraps", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([
			signatures.find("forager|default"), signatures.find("merchant|default")]),
		"population": PackedInt64Array([39, 1]),
		"funds": PackedInt64Array([23400000, 600000]),
	}, {"stock": _supply_chain_stock(catalog, 1)}).get("ok", false)))
	var goods: PackedStringArray = catalog.good_ids
	var tools: int = goods.find("chipped_stone_tools")
	var default_tool_price := int(catalog.good_default_price[tools])
	var derived_tools_seen := false
	var derived_raw_stone_seen := false
	var business_tools_seen := false
	var tool_price_above_default := false
	var ledgers_ok := true
	for day in range(4):
		var report := _supply_chain_day(ext, day)
		ledgers_ok = ledgers_ok and bool(report.get("done", false)) \
			and not bool(report.get("fatal", false)) \
			and int(report.get("population_error", 1)) == 0 \
			and int(report.get("money_error", 1)) == 0 \
			and int(report.get("goods_error", 1)) == 0
		var market: Dictionary = ext.get_market_cell_snapshot(0)
		derived_tools_seen = derived_tools_seen or \
			_good_value(market, "derived_business_demand",
				"chipped_stone_tools") > 0
		derived_raw_stone_seen = derived_raw_stone_seen or \
			_good_value(market, "derived_business_demand", "raw_stone") > 0
		business_tools_seen = business_tools_seen or \
			_good_value(market, "business_demand_ema",
				"chipped_stone_tools") > 0
		tool_price_above_default = tool_price_above_default or \
			_good_value(market, "price", "chipped_stone_tools") > default_tool_price
	_expect("optional tools create no shadow demand without a real buyer",
		not derived_tools_seen and not derived_raw_stone_seen and
		not business_tools_seen)
	_expect("unused optional tools stay at their default price anchor",
		not tool_price_above_default)
	_expect("soft-input shadow control conserves every ledger", ledgers_ok)


func _test_empty_tool_substitute_chain(source_catalog: Dictionary,
		source_profile: Dictionary, worker: bool) -> PackedInt64Array:
	# All tool substitutes start empty. The primary SKU can have no buildable
	# producer here; its real business EMA must still conduct through a viable
	# knapping substitute. At 240 residents the authored demand can support a
	# whole quarry owner. The 220 occupied lots keep unemployment below 25%, so
	# employment catch-up cannot bypass the missing market signal. Keep normal
	# recipes/prices and 60 currency/person; do not insert either producer.
	var catalog := _supply_chain_catalog(source_catalog, false)
	var profile := _supply_chain_profile(source_profile, worker)
	# The original one-owner quarry was retired. Keep its staffing requirement
	# while using the current stone collector, price, inputs and output.
	_set_building_owner_slots(catalog, catalog.building_type_ids.find("stone_collector"), 1)
	var cells := 1024 if OS.get_cmdline_user_args().has("--supply-chain-sparse") else 2
	var ext := _new_ext(catalog, cells)
	_expect("substitute chain country configures",
		CountryTestHelper.configure_all_technologies(ext, catalog, cells, 203))
	_expect("substitute chain economy configures",
		bool(ext.configure_economy(catalog, profile, cells, 203).get("ok", false)))
	var resource := (catalog.building_resource_ids as PackedStringArray).find("stone")
	ext.write_f32_range(ext.component_id(StringName(
		catalog.building_resource_reserve_slots[resource])), 0,
		PackedFloat32Array([1000000000.0, 1000000000.0]))
	var ids: PackedStringArray = catalog.building_type_ids
	var signatures: PackedStringArray = catalog.signature_keys
	var forager := signatures.find("forager|default")
	var merchant := signatures.find("merchant|default")
	_expect("substitute chain starts without quarry or workshop", bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 1, 1]),
		"signature_ids": PackedInt32Array([forager, merchant, forager, merchant]),
		"population": PackedInt64Array([239, 1, 239, 1]),
		"funds": PackedInt64Array([143400000, 600000, 143400000, 600000]),
	}, {
		"stock": _supply_chain_stock(catalog, cells),
		"building_cells": PackedInt32Array([0, 1]),
		"building_type_ids": PackedInt32Array([
			ids.find("gathering_ground"), ids.find("gathering_ground")]),
		"building_owner_signature_ids": PackedInt32Array([forager, forager]),
		"building_counts": PackedInt64Array([220, 220]),
	}).get("ok", false)))
	var hashes := PackedInt64Array()
	var ledgers_ok := true
	var derived_seen := false
	var raw_stone_produced := false
	var tools_produced := false
	var raw_stone_price_up := false
	var first_raw_stone_day := -1
	var first_tools_day := -1
	var elapsed_samples := PackedFloat64Array()
	var elapsed_sum := 0.0
	var peak_memory := 0
	for day in range(121):
		var started := Time.get_ticks_usec()
		var report := _supply_chain_day(ext, day)
		if day >= 4:
			var elapsed := float(Time.get_ticks_usec() - started) / 1000.0
			elapsed_samples.append(elapsed)
			elapsed_sum += elapsed
		peak_memory = maxi(peak_memory, int(report.get("memory_bytes", 0)))
		ledgers_ok = ledgers_ok and bool(report.get("done", false)) \
			and not bool(report.get("fatal", false)) \
			and int(report.get("population_error", 1)) == 0 \
			and int(report.get("money_error", 1)) == 0 \
			and int(report.get("goods_error", 1)) == 0
		hashes.append(ext.get_economy_state_hash())
		var market: Dictionary = ext.get_market_cell_snapshot(0)
		var buildings: Dictionary = ext.get_building_cell_snapshot(0)
		derived_seen = derived_seen or _good_value(market, "derived_business_demand", "raw_stone") > 0
		raw_stone_price_up = raw_stone_price_up or _good_value(market, "price", "raw_stone") > \
			int(catalog.good_default_price[(catalog.good_ids as PackedStringArray).find("raw_stone")])
		var groups: PackedInt32Array = buildings.group_type_ids
		var quarry := groups.find(ids.find("stone_collector"))
		var workshop := groups.find(ids.find("knapping_workshop"))
		raw_stone_produced = raw_stone_produced or (quarry >= 0 and
			_snapshot_i64(buildings, "last_output", quarry) > 0)
		tools_produced = tools_produced or (workshop >= 0 and
			_snapshot_i64(buildings, "last_output", workshop) > 0)
		if raw_stone_produced and first_raw_stone_day < 0:
			first_raw_stone_day = day
		if tools_produced and first_tools_day < 0:
			first_tools_day = day
	_expect("empty substitute demand reaches raw_stone and raises its price", derived_seen and raw_stone_price_up)
	_expect("residents finance and operate the first stone collector", raw_stone_produced)
	_expect("residents build the first workshop and produce tools", tools_produced)
	_expect("every cold-start chain day conserves population, money and goods", ledgers_ok)
	var final_market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("recovered raw_stone inventory can lower price despite shadow demand",
		_good_value(final_market, "stock", "raw_stone") > 0 and
		_good_value(final_market, "price", "raw_stone") < int(catalog.good_default_price[
			(catalog.good_ids as PackedStringArray).find("raw_stone")]))
	_expect("empty wilderness does not enter the supply-chain live workset",
		int(ext.get_economy_report().get("economy_live_cells", -1)) == 2)
	elapsed_samples.sort()
	print("[cold_start_chain] cells=%d live=2 worker=%s first_raw_stone_day=%d first_tools_day=%d N=1 P=5 I=10 samples=%d avg=%.3fms p95=%.3fms max=%.3fms memory=%.3fMiB" % [
		cells, str(worker), first_raw_stone_day, first_tools_day, elapsed_samples.size(),
		elapsed_sum / elapsed_samples.size(), elapsed_samples[
			int(ceil(elapsed_samples.size() * 0.95)) - 1], elapsed_samples[-1],
		float(peak_memory) / 1048576.0])
	return hashes


func _test_production_input_hard_reserve(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var knapping_id := building_ids.find("knapping_workshop")
	var hunting_id := building_ids.find("stone_age_hunting_camp")
	var output_offsets: PackedInt32Array = catalog.building_output_offsets
	var output_quantities: PackedInt64Array = catalog.building_output_quantities
	output_quantities[int(output_offsets[knapping_id])] = 12
	catalog.building_output_quantities = output_quantities
	var tool_id := (catalog.good_ids as PackedStringArray).find("chipped_stone_tools")
	_ensure_building_input(catalog, hunting_id, tool_id, 100, 65536)
	# Soft catalog tools sit behind a 50% utilization floor. This fixture
	# must still reserve the next hunting input on the opening probe day.
	_set_building_input_required_q16(catalog, hunting_id, 0)
	catalog.building_input_required_q16[catalog.building_input_offsets[hunting_id]] = 65536
	_block_construction_except(catalog, PackedInt32Array(), _luxury_blocking_good(catalog))
	var ext := _new_ext(catalog)
	_expect("input-reserve country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 181))
	_expect("input-reserve runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 181).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "wild_game", 1000000000.0)
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan_sig := signatures.find("artisan|default")
	var hunter_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	stock[goods.find("raw_stone")] = 1000000
	stock[tool_id] = 100000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0]),
		"signature_ids": PackedInt32Array([artisan_sig, hunter_sig, merchant_sig]),
		"population": PackedInt64Array([1, 2, 1]),
		"funds": PackedInt64Array([100000000, 100000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0]),
		"building_type_ids": PackedInt32Array([knapping_id, hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([artisan_sig, hunter_sig]),
		"building_counts": PackedInt64Array([1, 1]),
	})
	_expect("input-reserve settlement bootstraps", bool(boot.get("ok", false)))
	var day0 := _run_day(ext, 0)
	var market0: Dictionary = ext.get_market_cell_snapshot(0)
	var reserve0 := _good_value(market0, "production_input_reserve", "chipped_stone_tools")
	var stock0 := _good_value(market0, "stock", "chipped_stone_tools")
	var household0 := _good_value(market0, "household_available_stock", "chipped_stone_tools")
	_expect("tool stock protects the complete next-period hunting input",
		reserve0 > 0 and household0 == maxi(0, stock0 - reserve0) and
		int(day0.get("production_input_reserved", 0)) > 0 and
		int(day0.get("production_input_reserve_shortfall", -1)) >=
			maxi(0, reserve0 - stock0))
	var day1 := _run_day(ext, 1)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var types: PackedInt32Array = buildings.group_type_ids
	var hunting_row := types.find(hunting_id)
	_expect("reserved tools start the next hunting period",
		hunting_row >= 0 and
		int((buildings.last_input as PackedInt64Array)[hunting_row]) > 0 and
		int((buildings.last_output as PackedInt64Array)[hunting_row]) > 0)
	_expect("input-reserve cycles conserve every ledger",
		int(day0.get("population_error", 1)) == 0 and
		int(day0.get("money_error", 1)) == 0 and
		int(day0.get("goods_error", 1)) == 0 and
		int(day1.get("population_error", 1)) == 0 and
		int(day1.get("money_error", 1)) == 0 and
		int(day1.get("goods_error", 1)) == 0)

func _test_production_input_soft_shortage(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var profile := source_profile.duplicate(true)
	profile.market_cycle_days = 5
	profile.starvation_death_rate_q32 = 0
	var no_tool := _run_hunting_soft_input_case(source_catalog, profile, 0, 184)
	var full_tool := _run_hunting_soft_input_case(source_catalog, profile, 1000000, 185)
	_expect("soft hunting input keeps partial output without tools",
		int(no_tool.get("output", 0)) > 0 and int(no_tool.get("input", -1)) == 0)
	_expect("soft hunting input still rewards available tools",
		int(full_tool.get("output", 0)) > int(no_tool.get("output", 0)) and
		int(full_tool.get("input", 0)) > 0)
	_expect("soft-input shortage cycles conserve every ledger",
		bool(no_tool.get("ledgers_ok", false)) and bool(full_tool.get("ledgers_ok", false)))

func _run_hunting_soft_input_case(source_catalog: Dictionary, profile: Dictionary,
		tool_stock: int, seed: int) -> Dictionary:
	var catalog := source_catalog.duplicate(true)
	var hunting_id := (catalog.building_type_ids as PackedStringArray).find(
		"stone_age_hunting_camp")
	var goods: PackedStringArray = catalog.good_ids
	var tool_id := goods.find("chipped_stone_tools")
	_ensure_building_input(catalog, hunting_id, tool_id, 100, 32768)
	_set_building_first_output_quantity(catalog, hunting_id, 3335)
	var ext := _new_ext(catalog)
	_expect("soft-input country bootstraps %d" % seed,
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, seed))
	_expect("soft-input runtime configures %d" % seed,
		bool(ext.configure_economy(catalog, profile, 1, seed).get("ok", false)))
	_seed_resource_reserve(ext, catalog, "wild_game", 1000000000.0)
	var signatures: PackedStringArray = catalog.signature_keys
	var hunter_sig := signatures.find("forager|default")
	var merchant_sig := signatures.find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	stock[goods.find("chipped_stone_tools")] = tool_stock
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([hunter_sig, merchant_sig]),
		"population": PackedInt64Array([2, 1]),
		"funds": PackedInt64Array([100000000, 100000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([hunting_id]),
		"building_owner_signature_ids": PackedInt32Array([hunter_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("soft-input settlement bootstraps %d" % seed, bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	return {
		"output": int((buildings.last_output as PackedInt64Array)[0]),
		"input": int((buildings.last_input as PackedInt64Array)[0]),
		"capacity_q16": int((buildings.capacity_q16 as PackedInt64Array)[0]),
		"ledgers_ok": int(report.get("population_error", 1)) == 0 and
			int(report.get("money_error", 1)) == 0 and
			int(report.get("goods_error", 1)) == 0,
	}

func _test_producer_support_issuance(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var ext := _new_ext(catalog)
	_expect("producer-support country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 182))
	_expect("producer-support runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 182).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("industrialist|default")
	var worker_sig := signatures.find("industrial_worker|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var plant_id := (catalog.building_type_ids as PackedStringArray).find("staple_food_plant")
	var output_good := (catalog.good_ids as PackedStringArray).find("prepared_staples")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	stock[output_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 100, 10, 10]),
		"funds": PackedInt64Array([100000000, 0, 0, 0]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([plant_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("producer-support settlement bootstraps", bool(boot.get("ok", false)))
	_expect("producer-support trace target registers",
		bool(ext.set_economy_inspector_trace_cell(0).get("ok", false)))
	var opening_market: Dictionary = ext.get_market_cell_snapshot(0)
	var opening_price := int((opening_market.price as PackedInt32Array)[output_good])
	var report := _run_day(ext, 0)
	var supported := int(report.get("production_output_supported", 0))
	var issued := int(report.get("producer_support_money_issued", 0))
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var output := int((buildings.last_output as PackedInt64Array)[0])
	var retained := int((buildings.last_retained as PackedInt64Array)[0])
	var accepted := int((buildings.last_sold as PackedInt64Array)[0])
	_expect("zero-cash merchant spends nothing on producer output",
		int(report.get("merchant_procurement_spent", -1)) == 0)
	var leftover := retained - int(report.get("owner_output_consumed", 0))
	var support_unit_value := int(opening_price / 20)
	var expected_issued := maxi(1, int((accepted * support_unit_value) / 1000))
	if leftover > 0:
		expected_issued += int((leftover * support_unit_value) / 1000)
	_expect("support buys unsold output and unused owner retention within issuance budget",
		supported > 0 and accepted + leftover == supported and
		output == retained + accepted +
			int(report.get("production_output_discarded", -1)))
	_expect("support issuance uses exactly five percent of frozen retail value",
		issued == expected_issued and
		int(report.get("producer_support_price_numerator", 0)) == 1 and
		int(report.get("producer_support_price_denominator", 0)) == 20)
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var owner_row := _row_for_signature(pop, owner_sig)
	_expect("support issuance is a distinct producer cashflow",
		_cashflow_has_source(pop, owner_row, "producer_support_issuance", true))
	_expect("support issuance is explicitly audited",
		int(report.get("approximation_version", 0)) == 19 and
		str(report.get("approximation_model", "")) ==
			"rolling_cell_settlement_v19_class_good_elasticity" and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_producer_support_caps_valuation_at_default_price(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var ext := _new_ext(catalog)
	_expect("capped-support country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 182))
	_expect("capped-support runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 182).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("industrialist|default")
	var worker_sig := signatures.find("industrial_worker|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var plant_id := (catalog.building_type_ids as PackedStringArray).find("staple_food_plant")
	var output_good := (catalog.good_ids as PackedStringArray).find("prepared_staples")
	var default_price := int((catalog.good_default_price as PackedInt32Array)[output_good])
	var prices := (catalog.good_default_price as PackedInt32Array).duplicate()
	prices[output_good] = default_price * 100
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(1000000)
	stock[output_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 100, 10, 10]),
		"funds": PackedInt64Array([100000000, 0, 0, 0]),
	}, {
		"stock": stock,
		"price": prices,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([plant_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("capped-support settlement bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var supported := int(report.get("production_output_supported", 0))
	var issued := int(report.get("producer_support_money_issued", 0))
	var max_default_issued := maxi(2, int((supported * int(default_price / 20)) / 1000) + 2)
	_expect("inflated market price does not amplify producer support minting above default price",
		supported > 0 and issued > 0 and issued <= max_default_issued and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_cycle_flow_output_clears_before_discard(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var ext := _new_ext(catalog)
	_expect("cycle-flow clearing country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 283))
	_expect("cycle-flow clearing runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 283).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("industrialist|default")
	var worker_sig := signatures.find("industrial_worker|default")
	var engineer_sig := signatures.find("engineer|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var plant_id := (catalog.building_type_ids as PackedStringArray).find("electricity_plant")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(0)
	stock[goods.find("coal")] = 100000000
	stock[goods.find("tools")] = 100000000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([
			owner_sig, worker_sig, engineer_sig,
			manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 100, 40, 20, 10]),
		"funds": PackedInt64Array([100000000, 0, 0, 0, 0]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([plant_id]),
		"building_owner_signature_ids": PackedInt32Array([owner_sig]),
		"building_counts": PackedInt64Array([1]),
	})
	_expect("cycle-flow clearing settlement bootstraps", bool(boot.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var supported := int(report.get("production_output_supported", 0))
	var output := int((buildings.last_output as PackedInt64Array)[0])
	var accepted := int((buildings.last_sold as PackedInt64Array)[0])
	var discarded := int((buildings.last_discarded as PackedInt64Array)[0])
	var retained := int((buildings.last_retained as PackedInt64Array)[0])
	var leftover := retained - int(report.get("owner_output_consumed", 0))
	_expect("cycle-flow output and unused owner retention receive low-price clearing",
		output > 0 and supported > 0 and accepted + leftover == supported and
		output == accepted + retained + discarded and
		int(report.get("production_output_discarded", -1)) == discarded)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("cycle-flow leftovers expire from market stock after consumption",
		int(report.get("cycle_flow_discarded", 0)) > 0 and
		_good_value(market, "stock", "electricity") == 0)
	_expect("cycle-flow clearing still discards transient stock at boundary",
		int(report.get("cycle_flow_produced", 0)) >= supported and
		int(report.get("cycle_flow_produced", 0)) ==
			int(report.get("cycle_flow_consumed", 0)) +
			int(report.get("cycle_flow_discarded", 0)))
	_expect("cycle-flow support cycle conserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_construction_shortage_does_not_pollute_demand_ema(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.starvation_death_rate_q32 = 0
	var building_ids: PackedStringArray = catalog.building_type_ids
	var mine_id := building_ids.find("coal_mine")
	var raw_stone_good := (catalog.good_ids as PackedStringArray).find("raw_stone")
	var offsets: PackedInt32Array = catalog.building_construction_offsets
	var old_good_ids: PackedInt32Array = catalog.building_construction_good_ids
	var old_quantities: PackedInt64Array = catalog.building_construction_quantities
	var insert_at := int(offsets[mine_id + 1])
	var new_good_ids := PackedInt32Array()
	var new_quantities := PackedInt64Array()
	for i in range(old_good_ids.size() + 1):
		if i == insert_at:
			new_good_ids.push_back(raw_stone_good)
			new_quantities.push_back(1000000)
		if i < old_good_ids.size():
			new_good_ids.push_back(int(old_good_ids[i]))
			new_quantities.push_back(int(old_quantities[i]))
	for i in range(mine_id + 1, offsets.size()):
		offsets[i] += 1
	catalog.building_construction_offsets = offsets
	catalog.building_construction_good_ids = new_good_ids
	catalog.building_construction_quantities = new_quantities
	_sync_construction_candidates(catalog)
	var ext := _new_ext(catalog)
	_expect("construction-shortage country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 284))
	_expect("construction-shortage runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 284).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("landlord|default")
	var worker_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var goods: PackedStringArray = catalog.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(10000000)
	stock[raw_stone_good] = 0
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0]),
		"signature_ids": PackedInt32Array([owner_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([5, 100, 10, 10]),
		"funds": PackedInt64Array([100000000, 1000000, 1000000, 10000000]),
	}, {"stock": stock})
	_expect("construction-shortage settlement bootstraps", bool(boot.get("ok", false)))
	var pop: Dictionary = ext.get_population_cell_snapshot(0)
	var owner_handle := _handle_for_profession(pop, owner_sig)
	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([201]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("construction-shortage build command queues", bool(submit.get("ok", false)))
	var report := _run_day(ext, 0)
	var market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("construction shortage rejects the build command",
		int(report.get("rejected_commands", 0)) > 0 and
		str(report.get("last_building_rejection_reason", "")) ==
			"building_construction_stock_insufficient")
	_expect("rejected construction does not pollute business demand EMA",
		_good_value(market, "business_demand_ema", "raw_stone") == 0)
	_expect("rejected construction preserves every ledger",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

func _test_building_plan_continuation(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	const CELL_COUNT := 20
	var catalog := source_catalog.duplicate(true)
	var profile := source_profile.duplicate(true)
	profile.market_cycle_days = 5
	profile.auto_slice_by_scale = false
	profile.cells_per_slice = CELL_COUNT
	profile.building_cells_per_slice = 1
	var sliced := _new_ext(catalog, CELL_COUNT)
	_expect("continuation country bootstraps",
		CountryTestHelper.configure_all_technologies(sliced, catalog, CELL_COUNT, 991))
	_expect("continuation runtime configures",
		bool(sliced.configure_economy(catalog, profile, CELL_COUNT, 991).get("ok", false)))
	_expect("continuation fixture bootstraps",
		_bootstrap_continuation_fixture(sliced, catalog, CELL_COUNT))
	var report: Dictionary = sliced.run_economy_slice({"day_index": 0, "tick_index": 0})
	_expect("one-cell building budget enters bounded continuation",
		not bool(report.get("done", true)) and
		not bool(report.get("fatal", false)) and
		int(report.get("building_cells_per_slice", 0)) == 1)
	for slice in range(1, 256):
		report = sliced.run_economy_slice({"day_index": 0, "tick_index": slice})
		if bool(report.get("done", false)):
			break
	_expect("due rolling bucket completes through continuation slices",
		bool(report.get("done", false)) and
		not bool(report.get("fatal", false)) and
		int(report.get("deferred_cells", -1)) == 0 and
		int(report.get("continuation_slices", 0)) > 1)
	var save_attempt: Dictionary = sliced.begin_economy_save(65536)
	_expect("completed rolling transaction can save immediately",
		bool(save_attempt.get("ok", false)))
	if bool(save_attempt.get("ok", false)):
		while not sliced.read_economy_save_chunk(65536).is_empty():
			pass
		sliced.end_economy_save()
	_expect("sliced building plan commits with exact conservation",
		bool(report.get("done", false)) and not bool(report.get("fatal", false)) and
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)

	var reference_profile := profile.duplicate(true)
	reference_profile.building_cells_per_slice = CELL_COUNT
	var reference := _new_ext(catalog, CELL_COUNT)
	_expect("reference continuation country bootstraps",
		CountryTestHelper.configure_all_technologies(reference, catalog, CELL_COUNT, 991))
	_expect("reference continuation runtime configures",
		bool(reference.configure_economy(
			catalog, reference_profile, CELL_COUNT, 991).get("ok", false)))
	_expect("reference continuation fixture bootstraps",
		_bootstrap_continuation_fixture(reference, catalog, CELL_COUNT))
	var reference_report := _run_day(reference, 0)
	_expect("continuation slice budget preserves authoritative hash",
		bool(reference_report.get("done", false)) and
		sliced.get_economy_state_hash() == reference.get_economy_state_hash())

func _test_production_worker_scalar_equivalence(source_catalog: Dictionary,
		source_profile: Dictionary) -> void:
	# Sparse mode is part of the authoritative digest. Compare both worker
	# settings with the same rules, then check full vs sparse market outcomes.
	for scope in [WorldDifficulty.MarketScope.ADMIN_DISTRICT, WorldDifficulty.MarketScope.NATIONAL]:
		_test_worker_market_scope(source_catalog, source_profile, scope)


func _test_worker_market_scope(source_catalog: Dictionary, source_profile: Dictionary, scope: int) -> void:
	# Keep the slice below the default 64-cell WTP threshold. Production must
	# dispatch from weighted recipe work, not from the number of cells alone.
	const CELL_COUNT := 48
	var catalog := source_catalog.duplicate(true)
	var scalar_profile := source_profile.duplicate(true)
	scalar_profile.worker_enabled = false
	scalar_profile.market_scope = scope
	scalar_profile.economy_investment_sparse_mode = "ACTIVE"
	scalar_profile.economy_closing_audit_mode = "FULL"
	scalar_profile.worker_market_threshold = 64
	scalar_profile.building_cells_per_slice = CELL_COUNT
	scalar_profile.auto_slice_by_scale = false
	# Plan reviews only the P-bucket. A 10-day lock leaves five due cells on
	# day 0, which is below the weighted-dispatch work floor.
	scalar_profile.economy_cadence_force_slow_days = 5
	var worker_profile := scalar_profile.duplicate(true)
	worker_profile.worker_enabled = true
	worker_profile.worker_tasks_hint = 4
	worker_profile.economy_investment_sparse_mode = "ACTIVE"
	worker_profile.economy_closing_audit_mode = "INCREMENTAL"
	var dense_profile := scalar_profile.duplicate(true)
	dense_profile.economy_investment_sparse_mode = "OFF"
	var dense := _new_ext(catalog, CELL_COUNT)
	_expect("dense reference initializes", CountryTestHelper.configure_all_technologies(dense, catalog, CELL_COUNT, 997)
		and dense.configure_economy(catalog, dense_profile, CELL_COUNT, 997).get("ok", false)
		and _bootstrap_continuation_fixture(dense, catalog, CELL_COUNT))
	var scalar := _new_ext(catalog, CELL_COUNT)
	var worker := _new_ext(catalog, CELL_COUNT)
	_expect("production scalar country bootstraps",
		CountryTestHelper.configure_all_technologies(scalar, catalog, CELL_COUNT, 997))
	_expect("production worker country bootstraps",
		CountryTestHelper.configure_all_technologies(worker, catalog, CELL_COUNT, 997))
	_expect("production scalar runtime configures", bool(scalar.configure_economy(
		catalog, scalar_profile, CELL_COUNT, 997).get("ok", false)))
	_expect("production worker runtime configures", bool(worker.configure_economy(
		catalog, worker_profile, CELL_COUNT, 997).get("ok", false)))
	_expect("production scalar fixture bootstraps",
		_bootstrap_continuation_fixture(scalar, catalog, CELL_COUNT))
	_expect("production worker fixture bootstraps",
		_bootstrap_continuation_fixture(worker, catalog, CELL_COUNT))
	var scalar_report := _run_day(scalar, 0)
	var worker_report := _run_day(worker, 0)
	_run_day(dense, 0)
	_compare_investment_results(dense, worker, CELL_COUNT, 0)
	if scope == WorldDifficulty.MarketScope.ADMIN_DISTRICT:
		_expect("building production dispatches multiple worker tasks",
			int(worker_report.get(
				"building_production_worker_tasks_max", 1)) > 1)
		_expect("sub-threshold production uses weighted parallel dispatch",
			int(worker_report.get(
				"building_production_worker_parallel_dispatches", 0)) > 0 and
			int(worker_report.get(
				"building_production_worker_weight_total", 0)) >= 256)
	else:
		_expect("one national stock has one production writer",
			int(worker_report.get("building_production_worker_tasks_max", -1)) == 1
			and int(worker_report.get("building_production_worker_weight_total", 0)) >= 256)
	_expect("building plan uses weighted parallel dispatch",
		int(worker_report.get(
			"building_plan_worker_parallel_dispatches", 0)) > 0
		or int(worker_report.get(
			"last_completed_building_plan_worker_parallel_dispatches", 0)) > 0)
	_expect("building production worker and scalar hashes match",
		scalar.get_economy_state_hash() == worker.get_economy_state_hash())
	_expect("building production worker and scalar event hashes match",
		int(scalar.get_economy_trace_report().get("stream_hash", 0)) ==
		int(worker.get_economy_trace_report().get("stream_hash", 1)))
	_expect("building production worker conserves all ledgers",
		int(worker_report.get("population_error", 1)) == 0 and
		int(worker_report.get("money_error", 1)) == 0 and
		int(worker_report.get("goods_error", 1)) == 0)
	var rolling_scalar_report := scalar_report
	var rolling_worker_report := worker_report
	var rolling_hashes_match := true
	var rolling_ledgers_match := true
	var saw_fast_opening_audit := false
	var saw_full_opening_audit := false
	var saw_fast_closing_audit := false
	var saw_full_closing_audit := int(worker_report.get(
		"closing_audit_full_verifications", 0)) > 0
	var closing_audit_mismatches := int(worker_report.get(
		"closing_audit_mismatches", 0))
	var closing_audit_runtime_disabled := bool(worker_report.get(
		"closing_audit_runtime_disabled", false))
	var scheduled_review_cells := int(worker_report.get(
		"last_completed_investment_scheduled_review_cells", 0))
	var completed_review_cells := int(worker_report.get(
		"last_completed_investment_review_cells", 0))
	var sparse_considered := 0
	var sparse_skipped := 0
	var sparse_mismatches := int(worker_report.get("last_completed_investment_sparse_mismatches", 0))
	for day in range(1, 6):
		rolling_scalar_report = _run_day(scalar, day)
		rolling_worker_report = _run_day(worker, day)
		_run_day(dense, day)
		_compare_investment_results(dense, worker, CELL_COUNT, day)
		rolling_hashes_match = rolling_hashes_match and \
			scalar.get_economy_state_hash() == worker.get_economy_state_hash()
		rolling_ledgers_match = rolling_ledgers_match and \
			int(rolling_worker_report.get("population_error", 1)) == 0 and \
			int(rolling_worker_report.get("money_error", 1)) == 0 and \
			int(rolling_worker_report.get("goods_error", 1)) == 0
		saw_fast_opening_audit = saw_fast_opening_audit or int(
			rolling_worker_report.get("opening_audit_fast_paths", 0)) > 0
		saw_full_opening_audit = saw_full_opening_audit or int(
			rolling_worker_report.get("opening_audit_full_verifications", 0)) > 0
		saw_fast_closing_audit = saw_fast_closing_audit or int(
			rolling_worker_report.get("closing_audit_fast_paths", 0)) > 0
		saw_full_closing_audit = saw_full_closing_audit or int(
			rolling_worker_report.get("closing_audit_full_verifications", 0)) > 0
		closing_audit_mismatches += int(rolling_worker_report.get(
			"closing_audit_mismatches", 0))
		closing_audit_runtime_disabled = closing_audit_runtime_disabled or bool(
			rolling_worker_report.get("closing_audit_runtime_disabled", false))
		scheduled_review_cells += int(rolling_worker_report.get(
			"last_completed_investment_scheduled_review_cells", 0))
		completed_review_cells += int(rolling_worker_report.get(
			"last_completed_investment_review_cells", 0))
		sparse_considered += int(rolling_worker_report.get(
			"last_completed_investment_sparse_considered_types", 0))
		sparse_skipped += int(rolling_worker_report.get(
			"last_completed_investment_sparse_skipped_types", 0))
		sparse_mismatches += int(rolling_worker_report.get(
			"last_completed_investment_sparse_mismatches", 0))
	_expect("weighted worker remains scalar-equivalent across rolling phases",
		rolling_hashes_match)
	_expect("incremental opening audit preserves exact rolling ledgers",
		rolling_ledgers_match)
	_expect("opening audit exercises fast and full verification paths",
		saw_fast_opening_audit and saw_full_opening_audit)
	_expect("INCREMENTAL closing audit exercises fast and full verification paths",
		saw_fast_closing_audit and saw_full_closing_audit)
	_expect("INCREMENTAL closing audit remains enabled and exact",
		closing_audit_mismatches == 0 and not closing_audit_runtime_disabled)
	_expect("investment review list executes every scheduled cell exactly once",
		scheduled_review_cells == completed_review_cells)
	_expect("ACTIVE investment sparse filter evaluates a strict candidate subset",
		sparse_considered > 0 and sparse_skipped > 0)
	_expect("ACTIVE investment sparse filter reports no viable-candidate mismatch",
		sparse_mismatches == 0)

func _compare_investment_results(dense: Object, sparse: Object, cells: int, day: int) -> void:
	for cell in cells:
		for method in [&"get_building_cell_snapshot", &"get_market_cell_snapshot", &"get_population_cell_snapshot"]:
			var expected: Dictionary = dense.call(method, cell)
			var actual: Dictionary = sparse.call(method, cell)
			if actual != expected or not actual.get("ok", false):
				var differences := expected.keys().filter(func(key): return expected[key] != actual.get(key))
				_expect("dense vs sparse %s day %d cell %d differs in %s" % [method, day, cell, differences], false)
				return
	_expect("all economic snapshots match full investment review on day %d" % day, true)


func _bootstrap_continuation_fixture(ext: Object, catalog: Dictionary,
		cell_count: int) -> bool:
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("landlord|default")
	var worker_sig := signatures.find("miner|default")
	var manager_sig := signatures.find("manager|default")
	var merchant_sig := signatures.find("merchant|default")
	var mine_id := (catalog.building_type_ids as PackedStringArray).find("coal_mine")
	var cells := PackedInt32Array()
	var cohort_signatures := PackedInt32Array()
	var populations := PackedInt64Array()
	var funds := PackedInt64Array()
	var building_cells := PackedInt32Array()
	var building_types := PackedInt32Array()
	var building_owners := PackedInt32Array()
	var building_counts := PackedInt64Array()
	var fixture_signatures := [owner_sig, worker_sig, manager_sig, merchant_sig]
	var fixture_populations := [2, 20, 4, 4]
	var fixture_funds := [10000000, 1000000, 1000000, 5000000]
	for cell in range(cell_count):
		for index in range(fixture_signatures.size()):
			cells.push_back(cell)
			cohort_signatures.push_back(fixture_signatures[index])
			populations.push_back(fixture_populations[index])
			funds.push_back(fixture_funds[index])
		building_cells.push_back(cell)
		building_types.push_back(mine_id)
		building_owners.push_back(owner_sig)
		building_counts.push_back(1)
	var result: Dictionary = ext.bootstrap_economy({
		"cell_indices": cells,
		"signature_ids": cohort_signatures,
		"population": populations,
		"funds": funds,
	}, {
		"building_cells": building_cells,
		"building_type_ids": building_types,
		"building_owner_signature_ids": building_owners,
		"building_counts": building_counts,
	})
	return bool(result.get("ok", false))

func _new_ext(catalog: Dictionary, cell_count: int = 1) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cell_count)
	var scalar := PackedFloat32Array()
	scalar.resize(cell_count)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var zero_u8 := PackedByteArray()
	zero_u8.resize(cell_count)
	zero_u8.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation", &"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, zero_u8)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var ecology_capacities: PackedInt64Array = \
		catalog.building_resource_ecology_capacity
	for i in range(resource_ids.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		var reserve := PackedFloat32Array()
		reserve.resize(cell_count)
		reserve.fill(maxf(1000.0,
			float(ecology_capacities[i]) / 1000.0 if
			i < ecology_capacities.size() else 1000.0))
		var extra := PackedFloat32Array()
		extra.resize(cell_count)
		extra.fill(0.0)
		ext.write_f32_range(reserve_sid, 0, reserve)
		ext.write_f32_range(extra_sid, 0, extra)
	return ext

func _test_merchant_financed_construction(catalog: Dictionary,
		profile: Dictionary) -> void:
	var ext := _new_ext(catalog)
	_expect("merchant-finance country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, 9221))
	_expect("merchant-finance runtime configures",
		bool(ext.configure_economy(catalog, profile, 1, 9221).get("ok", false)))
	var signatures: PackedStringArray = catalog.signature_keys
	var owner_sig := signatures.find("artisan|default")
	var merchant_sig := signatures.find("merchant|default")
	var mine_id := (catalog.building_type_ids as PackedStringArray).find("knapping_workshop")
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size())
	stock.fill(10000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([owner_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1]),
		"funds": PackedInt64Array([0, 1000000000]),
	}, {"stock": stock})
	_expect("merchant-finance fixture bootstraps", bool(boot.get("ok", false)))
	var owner_handle := _handle_for_profession(
		ext.get_population_cell_snapshot(0), owner_sig)
	var submit: Dictionary = ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([0]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([owner_handle]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([mine_id]),
		"i64_0": PackedInt64Array([1]),
		"i64_1": PackedInt64Array([0]),
	})
	_expect("cashless owner submits merchant-financed construction",
		owner_handle != 0 and bool(submit.get("ok", false)))
	var report := _run_day(ext, 0)
	var buildings: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (buildings.group_type_ids as PackedInt32Array).find(mine_id)
	var principal := int((buildings.merchant_debt_principal as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var premium := int((buildings.merchant_debt_premium as PackedInt64Array)[group]) \
		if group >= 0 else 0
	var population: Dictionary = ext.get_population_cell_snapshot(0)
	var merchant_row := _row_for_signature(population, merchant_sig)
	_expect("merchant financing draws principal and records five-percent premium",
		int(report.get("merchant_credit_drawn", 0)) > 0 and principal > 0 and
		premium == (principal * 3277 + 65535) / 65536)
	_expect("last local merchant remains a merchant while financing construction",
		merchant_row >= 0 and
		int((population.populations as PackedInt64Array)[merchant_row]) == 1)
	_expect("merchant-financed construction conserves all ledgers",
		int(report.get("population_error", 1)) == 0 and
		int(report.get("money_error", 1)) == 0 and
		int(report.get("goods_error", 1)) == 0)


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	var simulation_day := day * 5
	var slice := 0
	while true:
		report = ext.run_economy_slice({
			"day_index": simulation_day,
			"tick_index": simulation_day * 1000 + slice,
		})
		slice += 1
		if bool(report.get("fatal", false)) or bool(report.get("done", false)):
			return report
	return report

func _row_for_signature(snapshot: Dictionary, signature: int) -> int:
	return (snapshot.signature_ids as PackedInt32Array).find(signature)

func _handle_for_profession(snapshot: Dictionary, signature: int) -> int:
	var row := _row_for_signature(snapshot, signature)
	return int((snapshot.handles as PackedInt64Array)[row]) if row >= 0 else 0

func _good_value(snapshot: Dictionary, column: String, good_id: String) -> int:
	var index := (snapshot.good_ids as PackedStringArray).find(good_id)
	if index < 0 or not snapshot.has(column):
		return 0
	var values: Variant = snapshot[column]
	if values is PackedInt64Array:
		return int((values as PackedInt64Array)[index])
	if values is PackedInt32Array:
		return int((values as PackedInt32Array)[index])
	return 0

func _snapshot_i64(snapshot: Dictionary, column: String, index: int) -> int:
	if not snapshot.has(column):
		return 0
	var values: Variant = snapshot[column]
	if values is PackedInt64Array and index >= 0 and index < (values as PackedInt64Array).size():
		return int((values as PackedInt64Array)[index])
	if values is PackedInt32Array and index >= 0 and index < (values as PackedInt32Array).size():
		return int((values as PackedInt32Array)[index])
	return 0

func _snapshot_i32(snapshot: Dictionary, column: String, index: int) -> int:
	if not snapshot.has(column):
		return 0
	var values: Variant = snapshot[column]
	if values is PackedInt32Array and index >= 0 and index < (values as PackedInt32Array).size():
		return int((values as PackedInt32Array)[index])
	if values is PackedInt64Array and index >= 0 and index < (values as PackedInt64Array).size():
		return int((values as PackedInt64Array)[index])
	return 0

func _good_i32_value(snapshot: Dictionary, column: String, good_id: String) -> int:
	var index := (snapshot.good_ids as PackedStringArray).find(good_id)
	return int((snapshot[column] as PackedInt32Array)[index]) if index >= 0 else 0

func _has_positive(values: PackedInt64Array) -> bool:
	for value in values:
		if int(value) > 0:
			return true
	return false


func _sum_i64(values: PackedInt64Array) -> int:
	var total := 0
	for value in values:
		total += int(value)
	return total


func _sum_u8(values: PackedByteArray) -> int:
	var total := 0
	for value in values:
		total += int(value)
	return total


func _set_building_first_output_quantity(catalog: Dictionary, type_id: int, quantity: int) -> void:
	if type_id < 0:
		return
	var offsets: PackedInt32Array = catalog.building_output_offsets
	if type_id >= offsets.size():
		return
	var quantities: PackedInt64Array = catalog.building_output_quantities
	var slot := int(offsets[type_id])
	if slot < 0 or slot >= quantities.size():
		return
	quantities[slot] = quantity
	catalog.building_output_quantities = quantities


func _zero_tool_good_stock(catalog: Dictionary, stock: PackedInt64Array) -> void:
	var goods: PackedStringArray = catalog.good_ids
	for i in goods.size():
		var good_id := String(goods[i])
		if good_id == "tools" or good_id.ends_with("_tools"):
			if i < stock.size():
				stock[i] = 0


func _set_building_input_quantity(catalog: Dictionary, type_id: int, quantity: int) -> void:
	if type_id < 0:
		return
	var offsets: PackedInt32Array = catalog.building_input_offsets
	if type_id + 1 >= offsets.size():
		return
	var quantities: PackedInt64Array = catalog.building_input_quantities
	for slot in range(int(offsets[type_id]), int(offsets[type_id + 1])):
		if slot >= 0 and slot < quantities.size():
			quantities[slot] = quantity
	catalog.building_input_quantities = quantities


func _set_building_input_required_q16(catalog: Dictionary, type_id: int, required_q16: int) -> void:
	if type_id < 0:
		return
	var offsets: PackedInt32Array = catalog.building_input_offsets
	if type_id + 1 >= offsets.size():
		return
	var required: PackedInt32Array = catalog.building_input_required_q16
	var bonuses: PackedInt32Array = catalog.get("building_input_bonus_q16", PackedInt32Array())
	for slot in range(int(offsets[type_id]), int(offsets[type_id + 1])):
		if slot >= 0 and slot < required.size():
			required[slot] = required_q16
		if (required_q16 <= 0 or required_q16 >= 65536) and slot >= 0 and slot < bonuses.size():
			bonuses[slot] = 0
	catalog.building_input_required_q16 = required
	if not bonuses.is_empty():
		catalog.building_input_bonus_q16 = bonuses


func _insert_packed_i32(values: PackedInt32Array, index: int, value: int) -> PackedInt32Array:
	var clamped := clampi(index, 0, values.size())
	var out := PackedInt32Array()
	for i in clamped:
		out.append(int(values[i]))
	out.append(value)
	for i in range(clamped, values.size()):
		out.append(int(values[i]))
	return out


func _insert_packed_i64(values: PackedInt64Array, index: int, value: int) -> PackedInt64Array:
	var clamped := clampi(index, 0, values.size())
	var out := PackedInt64Array()
	for i in clamped:
		out.append(int(values[i]))
	out.append(value)
	for i in range(clamped, values.size()):
		out.append(int(values[i]))
	return out


func _insert_packed_string(values: PackedStringArray, index: int, value: String) -> PackedStringArray:
	var clamped := clampi(index, 0, values.size())
	var out := PackedStringArray()
	for i in clamped:
		out.append(String(values[i]))
	out.append(value)
	for i in range(clamped, values.size()):
		out.append(String(values[i]))
	return out


func _ensure_building_input(catalog: Dictionary, type_id: int, good_id: int,
		quantity: int, required_q16: int, append_input: bool = false) -> int:
	if type_id < 0 or good_id < 0:
		return -1
	var type_offsets: PackedInt32Array = catalog.building_input_offsets
	if type_id + 1 >= type_offsets.size():
		return -1
	var begin := int(type_offsets[type_id])
	var end := int(type_offsets[type_id + 1])
	var goods: PackedInt32Array = catalog.building_input_good_ids
	var quantities: PackedInt64Array = catalog.building_input_quantities
	var required: PackedInt32Array = catalog.building_input_required_q16
	var slot := -1
	for input_idx in range(begin, end):
		if int(goods[input_idx]) == good_id:
			slot = input_idx
			break
	if slot < 0 and begin < end and not append_input:
		slot = begin
	if slot >= 0:
		goods[slot] = good_id
		quantities[slot] = quantity
		if slot < required.size():
			required[slot] = required_q16
		catalog.building_input_good_ids = goods
		catalog.building_input_quantities = quantities
		catalog.building_input_required_q16 = required
		var existing_bonuses: PackedInt32Array = catalog.get(
			"building_input_bonus_q16", PackedInt32Array())
		if (required_q16 <= 0 or required_q16 >= 65536) and slot < existing_bonuses.size():
			existing_bonuses[slot] = 0
			catalog.building_input_bonus_q16 = existing_bonuses
		var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
		if slot + 1 < candidate_offsets.size():
			var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
			var candidate_efficiencies: PackedInt32Array = \
				catalog.building_input_candidate_efficiency_q16
			for candidate_idx in range(int(candidate_offsets[slot]),
					int(candidate_offsets[slot + 1])):
				if candidate_idx < candidate_goods.size():
					candidate_goods[candidate_idx] = good_id
				if candidate_idx < candidate_efficiencies.size():
					candidate_efficiencies[candidate_idx] = 65536
			catalog.building_input_candidate_good_ids = candidate_goods
			catalog.building_input_candidate_efficiency_q16 = candidate_efficiencies
		return slot
	var insert_at := end
	catalog.building_input_good_ids = _insert_packed_i32(goods, insert_at, good_id)
	catalog.building_input_quantities = _insert_packed_i64(quantities, insert_at, quantity)
	catalog.building_input_required_q16 = _insert_packed_i32(
		required, insert_at, required_q16)
	var bonuses: PackedInt32Array = catalog.get("building_input_bonus_q16", PackedInt32Array())
	if not bonuses.is_empty():
		catalog.building_input_bonus_q16 = _insert_packed_i32(bonuses, insert_at, 0)
	var categories: PackedStringArray = catalog.get(
		"building_input_category_ids", PackedStringArray())
	if categories.size() >= insert_at:
		catalog.building_input_category_ids = _insert_packed_string(
			categories, insert_at, "")
	var min_levels: PackedInt32Array = catalog.get(
		"building_input_min_quality_levels", PackedInt32Array())
	if min_levels.size() >= insert_at:
		catalog.building_input_min_quality_levels = _insert_packed_i32(
			min_levels, insert_at, 0)
	for type_idx in range(type_id + 1, type_offsets.size()):
		type_offsets[type_idx] = int(type_offsets[type_idx]) + 1
	catalog.building_input_offsets = type_offsets
	var old_candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var old_candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	var old_candidate_efficiencies: PackedInt32Array = \
		catalog.building_input_candidate_efficiency_q16
	var new_candidate_goods := PackedInt32Array()
	var new_candidate_efficiencies := PackedInt32Array()
	var new_candidate_offsets := PackedInt32Array([0])
	var old_input_count := goods.size()
	for old_idx in range(old_input_count):
		if old_idx == insert_at:
			new_candidate_goods.append(good_id)
			new_candidate_efficiencies.append(65536)
			new_candidate_offsets.append(new_candidate_goods.size())
		if old_idx + 1 < old_candidate_offsets.size():
			for candidate_idx in range(int(old_candidate_offsets[old_idx]),
					int(old_candidate_offsets[old_idx + 1])):
				if candidate_idx < old_candidate_goods.size():
					new_candidate_goods.append(int(old_candidate_goods[candidate_idx]))
				if candidate_idx < old_candidate_efficiencies.size():
					new_candidate_efficiencies.append(
						int(old_candidate_efficiencies[candidate_idx]))
			new_candidate_offsets.append(new_candidate_goods.size())
	if insert_at >= old_input_count:
		new_candidate_goods.append(good_id)
		new_candidate_efficiencies.append(65536)
		new_candidate_offsets.append(new_candidate_goods.size())
	catalog.building_input_candidate_good_ids = new_candidate_goods
	catalog.building_input_candidate_efficiency_q16 = new_candidate_efficiencies
	catalog.building_input_candidate_offsets = new_candidate_offsets
	return insert_at


func _remove_packed_i32_range(values: PackedInt32Array, begin: int, end: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in values.size():
		if i < begin or i >= end:
			out.append(int(values[i]))
	return out


func _remove_packed_i64_range(values: PackedInt64Array, begin: int, end: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for i in values.size():
		if i < begin or i >= end:
			out.append(int(values[i]))
	return out


func _remove_packed_string_range(values: PackedStringArray, begin: int, end: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i in values.size():
		if i < begin or i >= end:
			out.append(String(values[i]))
	return out


func _strip_building_inputs(catalog: Dictionary, type_id: int) -> void:
	if type_id < 0:
		return
	var type_offsets: PackedInt32Array = catalog.building_input_offsets
	if type_id + 1 >= type_offsets.size():
		return
	var begin := int(type_offsets[type_id])
	var end := int(type_offsets[type_id + 1])
	if begin >= end:
		return
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_begin := int(candidate_offsets[begin])
	var candidate_end := int(candidate_offsets[end])
	catalog.building_input_good_ids = _remove_packed_i32_range(
		catalog.building_input_good_ids, begin, end)
	catalog.building_input_quantities = _remove_packed_i64_range(
		catalog.building_input_quantities, begin, end)
	catalog.building_input_required_q16 = _remove_packed_i32_range(
		catalog.building_input_required_q16, begin, end)
	if catalog.get("building_input_bonus_q16", PackedInt32Array()).size() >= end:
		catalog.building_input_bonus_q16 = _remove_packed_i32_range(
			catalog.building_input_bonus_q16, begin, end)
	if catalog.get("building_input_category_ids", PackedStringArray()).size() >= end:
		catalog.building_input_category_ids = _remove_packed_string_range(
			catalog.building_input_category_ids, begin, end)
	if catalog.get("building_input_min_quality_levels", PackedInt32Array()).size() >= end:
		catalog.building_input_min_quality_levels = _remove_packed_i32_range(
			catalog.building_input_min_quality_levels, begin, end)
	catalog.building_input_candidate_good_ids = _remove_packed_i32_range(
		catalog.building_input_candidate_good_ids, candidate_begin, candidate_end)
	catalog.building_input_candidate_efficiency_q16 = _remove_packed_i32_range(
		catalog.building_input_candidate_efficiency_q16, candidate_begin, candidate_end)
	var new_type_offsets := PackedInt32Array()
	new_type_offsets.append(0)
	for type_idx in range(type_offsets.size() - 1):
		var span := 0 if type_idx == type_id else int(type_offsets[type_idx + 1]) - int(type_offsets[type_idx])
		new_type_offsets.append(int(new_type_offsets[new_type_offsets.size() - 1]) + span)
	catalog.building_input_offsets = new_type_offsets
	var new_candidate_offsets := PackedInt32Array()
	new_candidate_offsets.append(0)
	for type_idx in range(type_offsets.size() - 1):
		if type_idx == type_id:
			continue
		for slot in range(int(type_offsets[type_idx]), int(type_offsets[type_idx + 1])):
			var span := int(candidate_offsets[slot + 1]) - int(candidate_offsets[slot])
			new_candidate_offsets.append(
				int(new_candidate_offsets[new_candidate_offsets.size() - 1]) + span)
	catalog.building_input_candidate_offsets = new_candidate_offsets


func _zero_building_input_quantities(catalog: Dictionary, type_id: int) -> void:
	_strip_building_inputs(catalog, type_id)


func _strip_building_resources(catalog: Dictionary, type_id: int) -> void:
	if type_id < 0:
		return
	var type_offsets: PackedInt32Array = catalog.building_resource_offsets
	if type_id + 1 >= type_offsets.size():
		return
	var begin := int(type_offsets[type_id])
	var end := int(type_offsets[type_id + 1])
	if begin >= end:
		return
	catalog.building_production_resource_ids = _remove_packed_i32_range(
		catalog.building_production_resource_ids, begin, end)
	catalog.building_production_resource_quantities = _remove_packed_i64_range(
		catalog.building_production_resource_quantities, begin, end)
	catalog.building_production_resource_modes = _remove_packed_i32_range(
		catalog.building_production_resource_modes, begin, end)
	if catalog.get("building_production_resource_access_modes", PackedInt32Array()).size() >= end:
		catalog.building_production_resource_access_modes = _remove_packed_i32_range(
			catalog.building_production_resource_access_modes, begin, end)
	var new_offsets := PackedInt32Array()
	new_offsets.append(0)
	for type_idx in range(type_offsets.size() - 1):
		var span := 0 if type_idx == type_id else int(type_offsets[type_idx + 1]) - int(type_offsets[type_idx])
		new_offsets.append(int(new_offsets[new_offsets.size() - 1]) + span)
	catalog.building_resource_offsets = new_offsets


func _clear_building_climate(catalog: Dictionary, type_id: int) -> void:
	if type_id < 0:
		return
	var indices: PackedInt32Array = catalog.get(
		"building_production_climate_profile_indices", PackedInt32Array())
	if type_id >= indices.size():
		return
	indices[type_id] = -1
	catalog.building_production_climate_profile_indices = indices


func _set_building_owner_slots(catalog: Dictionary, type_id: int, slots: int) -> void:
	if type_id < 0 or slots <= 0:
		return
	var owner_slots: PackedInt64Array = catalog.building_owner_slots
	if type_id >= owner_slots.size():
		return
	owner_slots[type_id] = slots
	catalog.building_owner_slots = owner_slots


func _pin_building_input_candidates(catalog: Dictionary, type_id: int, good_id: int) -> void:
	if type_id < 0 or good_id < 0:
		return
	var input_offsets: PackedInt32Array = catalog.building_input_offsets
	if type_id + 1 >= input_offsets.size():
		return
	var candidate_offsets: PackedInt32Array = catalog.building_input_candidate_offsets
	var candidate_goods: PackedInt32Array = catalog.building_input_candidate_good_ids
	for input_idx in range(int(input_offsets[type_id]), int(input_offsets[type_id + 1])):
		if input_idx + 1 >= candidate_offsets.size():
			continue
		for candidate_idx in range(int(candidate_offsets[input_idx]),
				int(candidate_offsets[input_idx + 1])):
			candidate_goods[candidate_idx] = good_id
	catalog.building_input_candidate_good_ids = candidate_goods


func _seed_resource_reserve(ext: Object, catalog: Dictionary, resource_id: String,
		amount: float) -> void:
	var resource_ids: PackedStringArray = catalog.building_resource_ids
	var resource := resource_ids.find(resource_id)
	if resource < 0:
		return
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	if resource >= reserve_slots.size():
		return
	var slot_id := int(ext.component_id(StringName(reserve_slots[resource])))
	if slot_id >= 0:
		ext.write_f32_range(slot_id, 0, PackedFloat32Array([amount]))


func _require_materials_for_primitive_collectors(
		catalog: Dictionary, blocking_good: int) -> void:
	var kinds: PackedInt32Array = catalog.building_kinds
	var old_offsets: PackedInt32Array = catalog.building_construction_offsets
	var old_goods: PackedInt32Array = catalog.building_construction_good_ids
	var old_quantities: PackedInt64Array = catalog.building_construction_quantities
	var offsets := PackedInt32Array([0])
	var goods := PackedInt32Array()
	var quantities := PackedInt64Array()
	for type_id in range(kinds.size()):
		for edge in range(int(old_offsets[type_id]), int(old_offsets[type_id + 1])):
			goods.append(old_goods[edge])
			quantities.append(old_quantities[edge])
		if kinds[type_id] == 0 and old_offsets[type_id] == old_offsets[type_id + 1]:
			goods.append(blocking_good)
			quantities.append(1000000000000)
		offsets.append(goods.size())
	catalog.building_construction_offsets = offsets
	catalog.building_construction_good_ids = goods
	catalog.building_construction_quantities = quantities
	_sync_construction_candidates(catalog)


func _block_construction_except(catalog: Dictionary, allowed_types: PackedInt32Array,
		_unused_blocking_good: int) -> void:
	# Construction eligibility is separate from operating recipes. A fabricated
	# trillion-unit invoice polluted reserve demand and prices even for installed
	# lots; use an impossible placement condition for excluded new construction.
	var offsets := PackedInt32Array([0])
	var old_offsets: PackedInt32Array = catalog.building_condition_offsets
	var keys := ["building_condition_opcodes", "building_condition_signals",
		"building_condition_compares", "building_condition_references", "building_condition_values"]
	var columns := [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(),
		PackedInt32Array(), PackedInt64Array()]
	for type_id in (catalog.building_type_ids as PackedStringArray).size():
		if allowed_types.has(type_id):
			for edge in range(old_offsets[type_id], old_offsets[type_id + 1]):
				for column in keys.size():
					columns[column].append(catalog[keys[column]][edge])
		else:
			# Normalized temperature cannot be below zero.
			for column in keys.size():
				columns[column].append([1, 0, 2, -1, -1][column])
		offsets.append(columns[0].size())
	catalog.building_condition_offsets = offsets
	for column in keys.size():
		catalog[keys[column]] = columns[column]


func _luxury_blocking_good(catalog: Dictionary) -> int:
	var goods: PackedStringArray = catalog.good_ids
	var jewelry := goods.find("jewelry")
	return jewelry if jewelry >= 0 else 0


func _sync_construction_candidates(catalog: Dictionary) -> void:
	var goods: PackedInt32Array = catalog.building_construction_good_ids
	var candidate_offsets := PackedInt32Array()
	var candidate_goods := PackedInt32Array()
	var candidate_efficiencies := PackedInt32Array()
	candidate_offsets.append(0)
	for i in range(goods.size()):
		candidate_goods.append(int(goods[i]))
		candidate_efficiencies.append(65536)
		candidate_offsets.append(candidate_goods.size())
	catalog.building_construction_candidate_offsets = candidate_offsets
	catalog.building_construction_candidate_good_ids = candidate_goods
	catalog.building_construction_candidate_efficiency_q16 = candidate_efficiencies


func _minimize_household_good_demand(catalog: Dictionary, good_id: int) -> void:
	_set_household_good_demand(catalog, good_id, 1)


func _set_household_good_demand(catalog: Dictionary, good_id: int, quantity: int) -> void:
	var component_goods: PackedInt32Array = catalog.component_good_ids
	var component_quantities: PackedInt64Array = catalog.component_qty_per_need.duplicate()
	for component in range(component_goods.size()):
		if int(component_goods[component]) == good_id:
			component_quantities[component] = quantity
	catalog.component_qty_per_need = component_quantities

func _cashflow_total_for_row(snapshot: Dictionary, row: int, income: bool) -> int:
	if row < 0:
		return -1
	var offsets: PackedInt32Array = snapshot.settlement_cashflow_offsets
	var values: PackedInt64Array = snapshot.settlement_cashflow_income if income else snapshot.settlement_cashflow_expense
	var total := 0
	for cursor in range(offsets[row], offsets[row + 1]):
		total += int(values[cursor])
	return total

func _cashflow_has_source(snapshot: Dictionary, row: int, stable_id: String, income: bool) -> bool:
	if row < 0:
		return false
	var source_ids: PackedStringArray = snapshot.settlement_cashflow_source_stable_ids
	var target := source_ids.find(stable_id)
	var offsets: PackedInt32Array = snapshot.settlement_cashflow_offsets
	var sources: PackedInt32Array = snapshot.settlement_cashflow_source_indices
	var values: PackedInt64Array = snapshot.settlement_cashflow_income if income else snapshot.settlement_cashflow_expense
	for cursor in range(offsets[row], offsets[row + 1]):
		if int(sources[cursor]) == target and int(values[cursor]) > 0:
			return true
	return false

func _set_single_construction_material(catalog: Dictionary, type_id: int,
		good: int, quantity: int) -> void:
	var old_offsets: PackedInt32Array = catalog.building_construction_offsets
	var offsets := PackedInt32Array([0])
	var goods := PackedInt32Array()
	var quantities := PackedInt64Array()
	for type in old_offsets.size() - 1:
		if type == type_id:
			goods.append(good)
			quantities.append(quantity)
		else:
			for edge in range(old_offsets[type], old_offsets[type + 1]):
				goods.append(catalog.building_construction_good_ids[edge])
				quantities.append(catalog.building_construction_quantities[edge])
		offsets.append(goods.size())
	catalog.building_construction_offsets = offsets
	catalog.building_construction_good_ids = goods
	catalog.building_construction_quantities = quantities
	_sync_construction_candidates(catalog)

func _pin_household_need_good(catalog: Dictionary, need_id: String,
		good_id: int, quantity: int) -> void:
	# Author an explicit test demand; production household plans need not keep
	# buying this commodity when content changes.
	var stable_id := (catalog.need_ids as PackedStringArray).find(need_id)
	var stable_ids: PackedInt32Array = catalog.need_stable_ids
	var offsets: PackedInt32Array = catalog.need_variant_offsets
	var components: PackedInt32Array = catalog.variant_component_offsets
	var goods: PackedInt32Array = catalog.component_good_ids.duplicate()
	var quantities: PackedInt64Array = catalog.component_qty_per_need.duplicate()
	for need in range(stable_ids.size()):
		if stable_ids[need] != stable_id:
			continue
		for variant in range(offsets[need], offsets[need + 1]):
			for component in range(components[variant], components[variant + 1]):
				goods[component] = good_id
				quantities[component] = quantity
	catalog.component_good_ids = goods
	catalog.component_qty_per_need = quantities
