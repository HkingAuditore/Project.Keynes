extends "res://tests/game/country_ai_branch.gd"

# Passive committed-day observations. No cadence override or additional day grants.
func _wait_golden_read_boundary(host: WorldRuntimeHost, economy, day: int) -> bool:
	if not await super._wait_golden_read_boundary(host, economy, day):
		return false
	if not OS.has_environment("PK_AI_COMPARE_FROM") or day < int(OS.get_environment("PK_AI_COMPARE_FROM")):
		return true
	var domains := await _read_domains(economy.world_ext(), day)
	if domains.is_empty() or _whole_economy_hash.is_empty():
		return false
	var ai: Dictionary = economy.world_ext().get_country_ai_report()
	var trade := {}
	var report: Dictionary = economy.world_ext().get_economy_report()
	for key in ["trade_topology_hash", "trade_topology_generation", "trade_plan_phase",
			"trade_scan_cursor", "trade_scan_total", "trade_route_cursor", "trade_completed_scans",
			"trade_ready_candidates", "trade_active_key_count", "trade_route_search_active",
			"trade_escrow_cash", "trade_transit_goods",
			"owner_working_capital_reserved", "approximation_cooldown_epochs_left",
			"investment_sparse_runtime_disabled"]:
		trade[key] = report[key]
	print("AI_TRADE=" + JSON.stringify({"day": day, "trade": trade}))
	print("AI_CONTINUITY=" + JSON.stringify({"day": day, "domains": domains,
		"economy": _whole_economy_hash, "ai": str(ai.state_hash), "commands": str(ai.command_hash)}))
	return true
