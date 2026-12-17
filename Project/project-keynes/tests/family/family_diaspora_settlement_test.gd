extends "res://tests/family/family_market_recovery_test.gd"
const Skill = preload("res://tests/family/family_skill_fixture.gd")
func _run_all() -> void:
	var focused := preload("res://scripts/family/family_effect_catalog.gd").load_default().duplicate(true)
	for definition in focused.effects:
		if int(definition.source_kind) == 1 and String(definition.key) not in ["colonial_tribute", "expansionism"]:
			definition.source_kind = 2
			definition.random_pool_eligible = false
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog(focused)
	_expect("focused founding pool compiles", catalog.erase("ok"))
	var ir: Dictionary = preload("res://scripts/effect/effect_domain_catalog.gd").build(focused).compile_native_catalog()
	_expect("effect programs compile", ir.erase("ok"))
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")
	for skilled in [false, true]:
		var profile := {"family_milestone_populations": PackedInt64Array([100]), "family_min_founder_people":1}
		var ext := boot_diaspora(catalog, ir, mods, 188, profile, "AUTO")
		if not _failures: check_settlement(ext, catalog, skilled)
	print("family diaspora settlement: %d failures" % _failures)
	quit(int(_failures > 0))


func check_settlement(ext: Object, catalog: Dictionary, skilled: bool) -> void:
	var house := int(ext.get_family_cell_snapshot(0, 0, 64).family_handles[0])
	for day in 101:
		if skilled and day == 98:
			_expect("pioneer trait command", Skill.grant(ext, catalog, house, "i025_pioneer", day))
		var report := _step_day(ext, day)
		if not report.done or report.get("fatal", false) or report.population_error or report.money_error or report.goods_error:
			_expect("conserved economic day %d" % day, false)
			return
	var duration := 285 if skilled else 270
	var rows: Array = ext.get_family_branch_effects(house, 0).build.rows
	_expect("origin sees expansionist peer before dispatch", rows.size() == 1 and rows[0].provider != 0
		and rows[0].provider != house and rows[0].duration_days == duration and rows[0].stacks == 0)
	if _failures: return
	var peer := int(rows[0].provider)
	_expect("provider owns expansionism", ext.get_family_branch_effects(peer, 0).effect_definition_keys.has("family.effect.expansionism"))
	var country := int(ext.get_country_cell_summary(0).country_handle)
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 2, house, 0, 0, 64)
	_expect("unowned territory quote", quotes.get("total") == 1 and quotes.kind == "colonize")
	if _failures: return
	var start: Dictionary = ext.start_family_colonization(country, house, 0, 2, 1, quotes.quote_tokens[0], 100, 1)
	_expect("expedition leaves without granting tribute", start.get("ok", false) and ext.get_family_branch_effects(house, 0).build.rows[0].stacks == 0)
	if _failures: return
	for day in range(101, start.arrival_day + 1):
		var report := _step_day(ext, day)
		_expect("expedition ledger day %d" % day, report.done and not report.get("fatal", false)
			and not report.population_error and not report.money_error and not report.goods_error)
		_claim_step(ext, day)
		if day < start.arrival_day:
			_expect("no tribute in transit", ext.get_family_branch_effects(house, 0).build.rows[0].stacks == 0)
	var claim: Dictionary = ext.get_family_branch_effects(house, 0).build.rows[0]
	_expect("day 104 grants one %d-day layer, not the provider's population bonus" % duration,
		start.arrival_day == 104 and claim.provider == peer and claim.stacks == 1 and claim.expiry_day == (389 if skilled else 374)
		and ext.get_population_cell_snapshot(2).population == 1)
