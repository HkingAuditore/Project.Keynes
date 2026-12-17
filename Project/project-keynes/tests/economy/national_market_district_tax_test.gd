extends "res://tests/economy/economy_shared_market_test.gd"

func _run() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	for high_rate_cell in [0, 5]:
		var west := _tax_world(compiled, catalog, 0, high_rate_cell)
		var east := _tax_world(compiled, catalog, 5, high_rate_cell)
		_expect("inspector choice preserves fiscal and economic results", west.slice(1) == east.slice(1))
		_expect("two positive district expenses sum to the sole treasury receipt",
			west[0] > 0 and east[0] > 0 and west[0] + east[0] == west[1])
		_expect("higher bill follows the local rate, including away from the national capital",
			west[0] > east[0] if high_rate_cell == 0 else east[0] > west[0])


func _tax_world(compiled: Dictionary, catalog: Dictionary, trace: int, high_rate_cell: int) -> Array:
	var ext := _setup_line_world(compiled, catalog, 6, false, 6701, range(6), [0], true, 1000000000, 0)
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(catalog.good_ids.size() * 6)
	stock[catalog.good_ids.find("gathered_plants")] = 120000000
	var boot: Dictionary = ext.bootstrap_economy({"cell_indices": PackedInt32Array([0, 5]),
		"signature_ids": PackedInt32Array([merchant, merchant]), "population": PackedInt64Array([100, 100]),
		"funds": PackedInt64Array([500000000, 500000000])}, {"stock": stock})
	_expect("two merchant settlements bootstrap", boot.get("ok", false))
	_expect("east district queues", ext.submit_country_commands(_commands([{
		"opcode": CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT, "day": 1, "sequence": 1,
		"handle": country, "cell": 5}])).get("ok", false))
	_expect("east district commits", ext.run_country_slice({"day_index": 1}).get("ok", false))
	_advance_day(ext, 1)
	var cmds := []
	for cell in [0, 5]:
		var local: Dictionary = ext.get_market_cell_snapshot(cell)
		cmds.append({"opcode": CountryFacadeScript.Opcode.SET_DISTRICT_TAX_DEFAULT, "day": 2,
			"sequence": 2 + cell, "handle": country, "aux": local.district_id, "tax_kind": 1,
			"tax_rate": 1500 if cell == high_rate_cell else 500, "tax_mode": 0})
	_expect("distinct districts use one stock", cmds[0].aux > 0 and cmds[1].aux > 0 and cmds[0].aux != cmds[1].aux
		and ext.get_market_cell_snapshot(0).market_id == ext.get_market_cell_snapshot(5).market_id)
	_expect("local consumption rates queue", ext.submit_country_commands(_commands(cmds)).get("ok", false))
	_expect("local consumption rates commit", ext.run_country_slice({"day_index": 2}).get("ok", false))
	_expect("local trace accepted", ext.set_economy_inspector_trace_cell(trace).get("ok", false))
	var opening := int(ext.get_country_treasury_snapshot(country).cash)
	var expense := 0
	var epoch := -1
	for day in range(2, 14):
		var report := _advance_day(ext, day)
		_expect("tax day %d balances" % day, report.get("done", false) and not report.get("fatal", true)
			and report.get("money_error", -1) == 0 and report.get("goods_error", -1) == 0 and report.get("population_error", -1) == 0)
		var snap: Dictionary = ext.get_population_cell_snapshot(trace)
		if not snap.get("settlement_detail_available", false) or epoch == snap.settlement_epoch_id: continue
		epoch = snap.settlement_epoch_id
		var tax: int = snap.settlement_cashflow_source_stable_ids.find("consumption_tax")
		for i in snap.settlement_cashflow_source_indices.size():
			if snap.settlement_cashflow_source_indices[i] == tax: expense += int(snap.settlement_cashflow_expense[i])
	var collected: PackedInt64Array = ext.get_country_fiscal_snapshot(country).cumulative_collected
	var cash := int(ext.get_country_treasury_snapshot(country).cash) - opening
	var policy: Dictionary = ext.get_country_cell_tax_policy_snapshot(trace)
	_expect("district rate survives market settlement", policy.local_default_rates_basis_points[1] ==
		(1500 if trace == high_rate_cell else 500))
	_expect("treasury delta matches consumption revenue only", collected == PackedInt64Array([0, cash, 0, 0, 0]))
	return [expense, cash, ext.get_economy_state_hash()]
