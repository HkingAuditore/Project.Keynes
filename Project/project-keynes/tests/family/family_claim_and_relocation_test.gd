extends "res://tests/family/family_colonization_runtime_test.gd"
## Real claim and second, owned-city dispatch. No direct writes to flywheel state.

func _init() -> void:
	var source := preload("res://scripts/family/family_effect_catalog.gd").load_default()
	var focused := source.duplicate(true)
	for definition in focused.effects:
		if int(definition.source_kind) == 1 and String(definition.key) != "colonial_tribute":
			definition.source_kind = 2
			definition.random_pool_eligible = false
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog(focused)
	_expect("compile economy", catalog.get("ok", false))
	catalog.erase("ok")
	if _failures == 0: check_dispatch(catalog)
	print("family claim and relocation: %d failures" % _failures)
	quit(int(_failures > 0))

func check_dispatch(catalog: Dictionary) -> void:
	var fixture := _make_fixture(catalog, 260825, 1000000, {}, PackedStringArray(), 10, 1000000000000)
	if _failures: return
	var ext: Object = fixture.ext
	var country := int(fixture.country_handle)
	var house := int(ext.get_family_cell_snapshot(0, 0, 64).family_handles[0])
	var initial: Array = ext.get_family_branch_effects(house, 0).build.rows
	_expect("forced starter has tribute and no stacks", initial.size() == 1 and initial[0].rule_id == "diaspora" and initial[0].stacks == 0)
	if _failures: return
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, house, 0, 0, 64)
	_expect("new territory quote", quotes.get("total") == 1 and quotes.kind == "colonize")
	if _failures: return
	var original := int(ext.get_population_cell_snapshot(0).population)
	var start: Dictionary = ext.start_family_colonization(country, house, 0, 2, 1, quotes.quote_tokens[0], 0, 1)
	_expect("successful dispatch", start.get("ok", false))
	if _failures: return
	_expect("no benefit before claim", ext.get_family_branch_effects(house, 0).build.rows[0].stacks == 0)
	_expect("settle through Country and Economy", _settle_unowned_expedition(ext, country, start.expedition_handle, start.arrival_day))
	if _failures: return
	var claim: Dictionary = ext.get_family_branch_effects(house, 0).build.rows[0]
	_expect("one shared origin/home grant", claim.stacks == 1)
	var before := int(ext.get_population_cell_snapshot(0).population)
	_expect("exactly one public reward on the origin", before == original - 1 + 25)
	ext.capture_economy_trade_topology(fixture.neighbors, fixture.terrain, fixture.passable, fixture.costs, 2)
	var move: Dictionary = ext.get_family_colonization_quotes(country, 2, house, 0, 0, 64)
	_expect("same destination now belongs to the country", move.get("total") == 1 and move.kind == "relocate")
	if _failures: return
	var second: Dictionary = ext.start_family_colonization(country, house, 0, 2, 1, move.quote_tokens[0], _economy_command_day(ext), 20)
	_expect("relocation dispatched", second.get("ok", false))
	if _failures: return
	_expect("owned settlement completes", _settle_owned_expedition(ext, country, second.expedition_handle, second.arrival_day))
	_expect("only the passenger moves; no duplicated public reward", ext.get_population_cell_snapshot(0).population == before - 1 and ext.get_population_cell_snapshot(2).population == 2)
	var moved: Dictionary = ext.get_family_branch_effects(house, 0).build.rows[0]
	_expect("ordinary relocation cannot grant or refresh tribute", moved.stacks == claim.stacks and moved.expiry_day == claim.expiry_day)
	var report: Dictionary = ext.get_economy_report()
	_expect("balanced after both settlements", report.population_error == 0 and report.money_error == 0 and report.goods_error == 0)
