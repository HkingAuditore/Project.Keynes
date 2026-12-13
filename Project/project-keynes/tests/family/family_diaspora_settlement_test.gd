extends "res://tests/family/family_colonization_runtime_test.gd"
const Skill = preload("res://tests/family/family_skill_fixture.gd")
func _init() -> void:
	var focused := preload("res://scripts/family/family_effect_catalog.gd").load_default().duplicate(true)
	for definition in focused.effects:
		if int(definition.source_kind) == 1 and String(definition.key) not in ["colonial_tribute", "expansionism"]:
			definition.source_kind = 2
			definition.random_pool_eligible = false
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog(focused)
	_expect("focused founding pool compiles", catalog.erase("ok"))
	var ir: Dictionary = preload("res://scripts/effect/effect_domain_catalog.gd").build(focused).compile_native_catalog()
	_expect("effect programs compile", ir.erase("ok"))
	for skilled in [false, true]:
		if not _failures: check_settlement(catalog, ir, skilled)
	print("family diaspora settlement: %d failures" % _failures)
	quit(int(_failures > 0))


func check_settlement(catalog: Dictionary, ir: Dictionary, skilled: bool) -> void:
	# Allow small independent households to form at ordinary population milestones.
	# No overrides of membership, prestige, effect bindings or settlement results.
	var fixture := _make_fixture(catalog, 260832, 1000000, {}, catalog.technology_ids,
		80, 1000000000000, {"family_min_founder_people":1, "family_review_days":1,
		"market_cycle_days":1, "building_plan_days":1}, false, 0, false, PackedInt64Array([500, 100]))
	var ext: Object = fixture.ext
	_expect("bind full charter programs", ext.configure_effects(ir).get("ok", false))
	if _failures: return
	var house := int(ext.get_family_cell_snapshot(0, 0, 64).family_handles[0])
	for day in 101:
		if skilled and day == 98:
			_expect("pioneer trait command", Skill.grant(ext, catalog, house, "i025_pioneer", day))
		var report := _run_day(ext, day)
		if not report.done or report.get("fatal", false) or report.population_error or report.money_error or report.goods_error:
			_expect("conserved economic day %d" % day, false)
			return
		ext.run_effect_daily(day)
		ext.dispatch_effect_native_modifier()
		ext.run_modifier_daily(day)
		ext.ack_effect_native_modifier()
	var duration := 285 if skilled else 270
	var rows: Array = ext.get_family_branch_effects(house, 0).build.rows
	_expect("origin sees expansionist peer before dispatch", rows.size() == 1 and rows[0].provider != 0
		and rows[0].provider != house and rows[0].duration_days == duration and rows[0].stacks == 0)
	if _failures: return
	var peer := int(rows[0].provider)
	_expect("provider owns expansionism", ext.get_family_branch_effects(peer, 0).effect_definition_keys.has("family.effect.expansionism"))
	var country := int(fixture.country_handle)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain, fixture.passable, fixture.costs, 2)
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, house, 0, 0, 64)
	_expect("unowned territory quote", quotes.get("total") == 1 and quotes.kind == "colonize")
	if _failures: return
	var start: Dictionary = ext.start_family_colonization(country, house, 0, 2, 1, quotes.quote_tokens[0], _economy_command_day(ext), 1)
	_expect("expedition leaves without granting tribute", start.get("ok", false) and ext.get_family_branch_effects(house, 0).build.rows[0].stacks == 0)
	if _failures: return
	_expect("country claim and settlement conserve goods, people and money", _settle_unowned_expedition(ext, country, start.expedition_handle, start.arrival_day))
	var claim: Dictionary = ext.get_family_branch_effects(house, 0).build.rows[0]
	_expect("day 104 grants one %d-day layer, not the provider's population bonus" % duration,
		start.arrival_day == 104 and claim.provider == peer and claim.stacks == 1 and claim.expiry_day == (389 if skilled else 374)
		and ext.get_population_cell_snapshot(2).population == 1)
