extends SceneTree

## Regression test for the "古典自由主义" (classical_liberalism) political regime:
## 1. Default PoliticalRegimeCatalog & ModifierCatalog include classical_liberalism
##    with capability domestic_free_migration (bit 1, value 2) and without
##    treasury_construction (bit 0).
## 2. Under classical_liberalism, domestic excess unemployed population migrates
##    to domestic cells with open building vacancies within the same country.
## 3. Foreign cells (even with open building vacancies) receive zero migrants
##    (strictly domestic).
## 4. Regimes without CAP_DOMESTIC_FREE_MIGRATION (e.g. early_clan) do not
##    trigger domestic free migration.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const PoliticalRegimeCatalogScript = preload("res://scripts/country/political_regime_catalog.gd")
const RegimePresenterScript = preload("res://scripts/ui/regime_presenter.gd")
const DEFAULT_REGIME_CATALOG_PATH := "res://data/country/default_political_regime_catalog.tres"
const DEFAULT_MODIFIER_CATALOG_PATH := "res://data/modifiers/default_modifier_catalog.tres"

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("classical liberalism free migration: %d checks, %d failures" % [
		_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _run() -> void:
	_test_catalog_and_presenter()
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable")
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")

	_test_domestic_free_migration_enabled(compiled, catalog)
	_test_non_liberal_regime_does_not_migrate(compiled, catalog)
	_test_regime_gate(compiled, catalog, "non_intervention", "tech.private_investment_charter")
	_test_regime_gate(compiled, catalog, "free_market", "tech.private_building_rights")
	_test_regime_gate(compiled, catalog, "free_movement", "tech.free_migration_charter")
	_test_military_construction_allowed_under_classical_liberalism(compiled, catalog)


func _compile_default_regimes() -> Dictionary:
	var regime_catalog: Resource = load(DEFAULT_REGIME_CATALOG_PATH)
	var modifier_catalog: Resource = load(DEFAULT_MODIFIER_CATALOG_PATH)
	if regime_catalog == null or modifier_catalog == null:
		return {"ok": false, "reason": "catalog_load_failed"}
	var compiled_mods: Dictionary = modifier_catalog.compile_native_catalog()
	return regime_catalog.compile_native_catalog({}, compiled_mods)


func _test_catalog_and_presenter() -> void:
	var regime_catalog: Resource = load(DEFAULT_REGIME_CATALOG_PATH)
	_expect("default political regime catalog loads", regime_catalog != null)
	if regime_catalog == null:
		return
	var compiled_regimes := _compile_default_regimes()
	_expect("default political regime catalog compiles with modifier cross-check (%s)" % [
		String(compiled_regimes.get("reason", ""))],
		bool(compiled_regimes.get("ok", false)))
	var ids: PackedStringArray = compiled_regimes.get("political_regime_ids", PackedStringArray())
	var caps: PackedInt32Array = compiled_regimes.get("political_regime_capability_bits", PackedInt32Array())
	var idx := ids.find("free_movement")
	_expect("catalog includes free_movement", idx >= 0)
	if idx >= 0:
		_expect("free_movement has domestic_free_migration bit and not treasury_construction",
			(caps[idx] & PoliticalRegimeCatalogScript.CAP_DOMESTIC_FREE_MIGRATION) != 0
			and (caps[idx] & PoliticalRegimeCatalogScript.CAP_TREASURY_CONSTRUCTION) == 0)

	var found_def := {}
	var view: Dictionary = regime_catalog.catalog_view()
	_expect("catalog view has >= 3 law slots", (view.get("slots", []) as Array).size() >= 3)
	for raw in view.get("definitions", []):
		if String(raw.get("id", "")) == "free_movement":
			found_def = raw
			break
	_expect("free_movement display_name is 自由流动",
		String(found_def.get("display_name", "")) == "自由流动")
	var enriched: Array = RegimePresenterScript.enrich([found_def])
	_expect("RegimePresenter enriches free_movement", enriched.size() == 1)
	if enriched.size() == 1:
		var item: Dictionary = enriched[0]
		var powers: Array = item.get("powers", [])
		_expect("presenter lists 自由迁徙 capability",
			powers.size() == 1 and String(powers[0].get("label", "")) == "自由迁徙"
			and bool(powers[0].get("granted", false)))
		_expect("presenter resolves supporters and opponents from modifiers",
			(item.get("supporters", []) as Array).size() > 0
			and (item.get("opponents", []) as Array).size() > 0)
		_expect("presenter resolves charter effects",
			(item.get("charter", []) as Array).size() == 2)


func _new_ext(catalog: Dictionary, cells: int) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(cells)
	var scalar := PackedFloat32Array()
	scalar.resize(cells)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var terrain := PackedByteArray()
	terrain.resize(cells)
	terrain.fill(2)
	var zero_bytes := PackedByteArray()
	zero_bytes.resize(cells)
	zero_bytes.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, terrain if slot_name == &"cell_terrain" else zero_bytes)
	var reserve_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var extra_slots: PackedStringArray = catalog.building_resource_extra_slots
	var zeros := PackedFloat32Array()
	zeros.resize(cells)
	zeros.fill(0.0)
	for i in range(reserve_slots.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		ext.write_f32_range(reserve_sid, 0, zeros)
		ext.write_f32_range(extra_sid, 0, zeros)
	return ext


func _capture_line_trade_topology(ext: Object, n: int) -> void:
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
	var terrain := PackedByteArray()
	terrain.resize(n)
	terrain.fill(2)
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[2] = 1
	costs[2] = 10
	ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)


func _setup_world(compiled: Dictionary, catalog: Dictionary, seed: int,
		regime_a: String, starting_techs: PackedStringArray = PackedStringArray()) -> Object:
	var n := 3
	var ext := _new_ext(catalog, n)

	var regime_native := _compile_default_regimes()
	var country_catalog := catalog.duplicate(true)
	for rkey in [
		"political_regime_ids",
		"political_regime_capability_bits",
		"political_regime_required_technology_ids",
		"political_regime_slot_ids",
		"political_regime_slot_default_indices",
		"political_regime_law_slot_indices",
		"political_regime_incompatible_offsets",
		"political_regime_incompatible_ids",
		"political_regime_catalog_hash",
	]:
		country_catalog[rkey] = regime_native[rkey]

	var ccfg: Dictionary = ext.configure_country(
		country_catalog, {
			"country_runtime_mode": "ACTIVE",
			"starting_technology_ids": starting_techs,
		}, n, seed)
	_expect("configure_country ok (%s)" % regime_a, bool(ccfg.get("ok", false)))
	var cboot: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.a", "country.b"]),
		"country_names": PackedStringArray(["自由国", "邻国"]),
		"regime_ids": PackedStringArray([regime_a, "subsidized_construction,mandatory_registration,investment_ban"]),
		"territory_offsets": PackedInt32Array([0, 2, 3]),
		"territory_cells": PackedInt32Array([0, 1, 2]),
	}, PackedByteArray([0, 0, 0]))
	_expect("bootstrap_country ok (%s)" % regime_a, bool(cboot.get("ok", false)))

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 2
	profile.market_runtime_mode = "ACTIVE"
	profile.trade_runtime_mode = "ACTIVE"
	profile.worker_enabled = false
	var ecfg: Dictionary = ext.configure_economy(catalog, profile, n, seed)
	_expect("configure_economy ok (%s)" % regime_a, bool(ecfg.get("ok", false)))
	_capture_line_trade_topology(ext, n)

	var goods: PackedStringArray = compiled.good_ids
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(20000000)
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int(
				(compiled.good_default_price as PackedInt32Array)[g])

	var signatures: PackedStringArray = compiled.signature_keys
	var merchant := signatures.find("merchant|default")
	var artisan := signatures.find("artisan|default")
	var unemployed := signatures.find("unemployed|default")
	var btypes: PackedStringArray = compiled.building_type_ids
	var workshop := btypes.find("iron_tool_workshop")
	_expect("required signatures & workshop exist (%s)" % regime_a,
		merchant >= 0 and artisan >= 0 and unemployed >= 0 and workshop >= 0)

	# Cell 0 (Country A): 200 unemployed + 10 merchants.
	# Cell 1 (Country A): 10 merchants + 5 artisans (no unemployed) + 4 workshops creating open vacancies.
	# Cell 2 (Country B): 10 merchants + 5 artisans (no unemployed) + 4 workshops creating open vacancies.
	var eboot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 1, 1, 2, 2]),
		"signature_ids": PackedInt32Array([merchant, unemployed, merchant, artisan, merchant, artisan]),
		"population": PackedInt64Array([10, 200, 10, 5, 10, 5]),
		"funds": PackedInt64Array([50000000, 20000000, 50000000, 50000000, 50000000, 50000000]),
	}, {"stock": stock, "price": prices})
	_expect("bootstrap_economy ok (%s)" % regime_a, bool(eboot.get("ok", false)))

	var pop1: Dictionary = ext.get_population_cell_snapshot(1)
	var artisan_row1 := (pop1.signature_ids as PackedInt32Array).find(artisan)
	var owner1 := int((pop1.handles as PackedInt64Array)[artisan_row1]) if artisan_row1 >= 0 else 0
	var pop2: Dictionary = ext.get_population_cell_snapshot(2)
	var artisan_row2 := (pop2.signature_ids as PackedInt32Array).find(artisan)
	var owner2 := int((pop2.handles as PackedInt64Array)[artisan_row2]) if artisan_row2 >= 0 else 0
	var build_ok := bool(ext.submit_economy_commands({
		"opcodes": PackedInt32Array([10, 10]),
		"effective_days": PackedInt64Array([0, 0]),
		"sequences": PackedInt64Array([1, 2]),
		"target_handles": PackedInt64Array([owner1, owner2]),
		"i32_0": PackedInt32Array([1, 2]),
		"i32_1": PackedInt32Array([workshop, workshop]),
		"i64_0": PackedInt64Array([4, 4]),
		"i64_1": PackedInt64Array([0, 0]),
	}).get("ok", false))
	_expect("workshops build commands accepted (%s)" % regime_a,
		owner1 != 0 and owner2 != 0 and build_ok)
	return ext


func _step_days(ext: Object, days: int, start_day: int = 0) -> Dictionary:
	var last_report: Dictionary = {}
	for offset in range(days):
		var day := start_day + offset
		ext.run_country_slice({"day_index": day})
		last_report = ext.run_economy_slice({"day_index": day})
		for _continuation in range(64):
			if bool(last_report.get("done", false)):
				break
			last_report = ext.run_economy_slice({"day_index": day})
	return last_report


func _cell_total_pop(ext: Object, cell: int) -> int:
	var snap: Dictionary = ext.get_population_cell_snapshot(cell)
	return int(snap.get("population", 0))


func _test_domestic_free_migration_enabled(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var ext := _setup_world(compiled, catalog, 8801, "non_intervention,free_movement,free_market")
	var handle_a := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var reg_snap: Dictionary = ext.get_country_political_regime_snapshot(handle_a)
	var active_keys: PackedStringArray = reg_snap.get("active_regime_keys", PackedStringArray())
	_expect("country A snapshot reports free_movement and can_domestic_free_migration",
		active_keys.has("free_movement")
		and bool(reg_snap.get("can_domestic_free_migration", false))
		and not bool(reg_snap.get("can_treasury_construction", true)))

	var pop0_before := _cell_total_pop(ext, 0)
	var pop1_before := _cell_total_pop(ext, 1)
	var pop2_before := _cell_total_pop(ext, 2)

	var last_report := _step_days(ext, 8)
	_expect("classical_liberalism simulation commits with exact conservation",
		bool(last_report.get("done", false))
		and not bool(last_report.get("fatal", false))
		and int(last_report.get("goods_error", 1)) == 0
		and int(last_report.get("money_error", 1)) == 0)

	var pop0_after := _cell_total_pop(ext, 0)
	var pop1_after := _cell_total_pop(ext, 1)
	var pop2_after := _cell_total_pop(ext, 2)

	_expect("cell 0 (domestic surplus) lost population via migration (%d -> %d)" % [
		pop0_before, pop0_after], pop0_after < pop0_before)
	_expect("cell 1 (domestic vacancies) gained population via migration (%d -> %d)" % [
		pop1_before, pop1_after], pop1_after > pop1_before)
	_expect("cell 2 (foreign vacancies) did NOT receive cross-border migrants (%d -> %d)" % [
		pop2_before, pop2_after], pop2_after <= pop2_before + 2)


func _test_non_liberal_regime_does_not_migrate(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var ext := _setup_world(compiled, catalog, 8802, "subsidized_construction,mandatory_registration,investment_ban")
	var pop0_before := _cell_total_pop(ext, 0)
	var pop1_before := _cell_total_pop(ext, 1)
	var last_report := _step_days(ext, 8)
	_expect("early_clan simulation commits with exact conservation",
		bool(last_report.get("done", false))
		and not bool(last_report.get("fatal", false))
		and int(last_report.get("goods_error", 1)) == 0
		and int(last_report.get("money_error", 1)) == 0)
	var pop0_after := _cell_total_pop(ext, 0)
	var pop1_after := _cell_total_pop(ext, 1)
	_expect("early_clan does not trigger domestic free migration (pop0 %d->%d, pop1 %d->%d)" % [
		pop0_before, pop0_after, pop1_before, pop1_after],
		pop1_after <= pop1_before + 2)


func _test_regime_gate(
		compiled: Dictionary, catalog: Dictionary, regime: String, milestone: String) -> void:
	var ext := _setup_world(compiled, catalog, 8803, "subsidized_construction,mandatory_registration,investment_ban")
	var handle_a := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	var tech_ids: PackedStringArray = compiled.technology_ids
	var milestone_index := tech_ids.find(milestone)
	_expect("%s exists in technology catalog" % milestone, milestone_index >= 0)
	if milestone_index < 0:
		return

	var snap_before: Dictionary = ext.get_country_political_regime_snapshot(handle_a)
	var locked_before: PackedStringArray = snap_before.get("locked_regime_keys", PackedStringArray())
	_expect("%s locked before %s" % [regime, milestone],
		locked_before.has(regime))

	const CountryCommandBatchScript = preload("res://scripts/country/country_command_batch.gd")
	var refuse_submit: Dictionary = ext.submit_country_commands(CountryCommandBatchScript.pack([{
		"opcode": 28,
		"effective_day": 0,
		"sequence": 101,
		"target_handle": handle_a,
		"stable_id": regime,
	}], true, 0))
	_expect("refused regime switch command admitted for execution", bool(refuse_submit.get("ok", false)))
	_step_days(ext, 2, 0)
	var snap_refused: Dictionary = ext.get_country_political_regime_snapshot(handle_a)
	_expect("%s refused before %s" % [regime, milestone],
		not (snap_refused.get("active_regime_keys", PackedStringArray()) as PackedStringArray).has(regime))

	var initial := "subsidized_construction,mandatory_registration,investment_ban"
	if regime == "non_intervention":
		var fiscal := _setup_world(compiled, catalog, 8807, initial,
			PackedStringArray(["tech.fiscal_non_intervention"]))
		var fiscal_handle := int(fiscal.get_country_cell_summary(0).country_handle)
		var fiscal_view: Dictionary = fiscal.get_country_political_regime_snapshot(fiscal_handle)
		_expect("fiscal research alone grants neither investment law",
			fiscal_view.locked_regime_keys.has(regime) and fiscal_view.locked_regime_keys.has("free_market"))
		var blocked := _setup_world(compiled, catalog, 8806, initial, PackedStringArray([milestone]))
		var target := int(blocked.get_country_cell_summary(0).country_handle)
		var before: Dictionary = blocked.get_country_political_regime_snapshot(target)
		_expect("non_intervention unlocked by charter while free_market requires agrarian tech",
			not before.locked_regime_keys.has(regime)
			and before.locked_regime_keys.has("free_market"))
		_expect("investment ban conflicts with non-intervention", before.incompatible_regime_keys.has(regime))
		var attempt: Dictionary = blocked.submit_country_commands(CountryCommandBatchScript.pack([{
			"opcode": 28, "effective_day": 0, "sequence": 102, "target_handle": target, "stable_id": regime,
		}], true, 0))
		_expect("conflict submitted for validation", bool(attempt.get("ok", false)))
		_step_days(blocked, 2, 0)
		var after: Dictionary = blocked.get_country_political_regime_snapshot(target)
		_expect("cannot close both construction channels", after.active_regime_keys.has("subsidized_construction"))
		initial = "subsidized_construction,mandatory_registration,free_market"
	elif regime == "free_market":
		var early_only := _setup_world(compiled, catalog, 8808, initial, PackedStringArray([milestone]))
		var early_handle := int(early_only.get_country_cell_summary(0).country_handle)
		var early_view: Dictionary = early_only.get_country_political_regime_snapshot(early_handle)
		_expect("agrarian tech unlocks free_market without unlocking non_intervention",
			not early_view.locked_regime_keys.has("free_market")
			and early_view.locked_regime_keys.has("non_intervention"))
	var ext_unlocked := _setup_world(compiled, catalog, 8805, initial,
		PackedStringArray([milestone]))
	var handle_u := int(ext_unlocked.get_country_cell_summary(0).get("country_handle", 0))
	var snap_unlocked: Dictionary = ext_unlocked.get_country_political_regime_snapshot(handle_u)
	var locked_after: PackedStringArray = snap_unlocked.get("locked_regime_keys", PackedStringArray())
	_expect("%s unlocks at %s" % [regime, milestone],
		not locked_after.has(regime))

	var switch_submit: Dictionary = ext_unlocked.submit_country_commands(CountryCommandBatchScript.pack([{
		"opcode": 28,
		"effective_day": 0,
		"sequence": 103,
		"target_handle": handle_u,
		"stable_id": regime,
	}], true, 0))
	_expect("unlocked regime switch command admitted", bool(switch_submit.get("ok", false)))
	_step_days(ext_unlocked, 2, 0)
	var snap_switched: Dictionary = ext_unlocked.get_country_political_regime_snapshot(handle_u)
	if regime == "non_intervention":
		_expect("investment ban cannot be restored while the treasury is inactive",
			snap_switched.incompatible_regime_keys.has("investment_ban"))
		var reverse: Dictionary = ext_unlocked.submit_country_commands(CountryCommandBatchScript.pack([{
			"opcode": 28, "effective_day": 2, "sequence": 104,
			"target_handle": handle_u, "stable_id": "investment_ban",
		}], true, 0))
		_expect("reverse conflict submitted for validation", bool(reverse.get("ok", false)))
		_step_days(ext_unlocked, 2, 2)
		var retained: Dictionary = ext_unlocked.get_country_political_regime_snapshot(handle_u)
		_expect("private investment remains enabled", retained.active_regime_keys.has("free_market"))
	_expect("%s switch succeeds at %s" % [regime, milestone],
		(snap_switched.get("active_regime_keys", PackedStringArray()) as PackedStringArray).has(regime)
		and bool(snap_switched.get("can_domestic_free_migration", false)) == (regime == "free_movement"))


func _test_military_construction_allowed_under_classical_liberalism(
		compiled: Dictionary, catalog: Dictionary) -> void:
	var ext := _setup_world(compiled, catalog, 8804, "non_intervention,free_movement,free_market")
	var handle_a := int(ext.get_country_cell_summary(0).get("country_handle", 0))
	_step_days(ext, 2)

	var btypes: PackedStringArray = compiled.building_type_ids
	var bkinds: PackedInt32Array = compiled.building_kinds
	var civil_id := btypes.find("iron_tool_workshop")
	var state_id := -1
	for i in range(mini(btypes.size(), bkinds.size())):
		if int(bkinds[i]) == 3:
			state_id = i
			break
	_expect("civil and state/military building types exist", civil_id >= 0 and state_id >= 0)
	if civil_id < 0 or state_id < 0:
		return

	var quotes: Dictionary = ext.get_treasury_construction_quotes(
		handle_a, 0, PackedInt32Array([civil_id, state_id]))
	var reasons: PackedStringArray = quotes.get("reason_codes", PackedStringArray())
	_expect("quote_treasury_construction returns 2 rows", reasons.size() == 2)
	if reasons.size() == 2:
		_expect("civil treasury construction is blocked under classical_liberalism",
			String(reasons[0]) == "political_regime_lacks_treasury_construction")
		_expect("military/state construction is NOT blocked by political_regime_lacks_treasury_construction (%s)" % String(reasons[1]),
			String(reasons[1]) != "political_regime_lacks_treasury_construction")
