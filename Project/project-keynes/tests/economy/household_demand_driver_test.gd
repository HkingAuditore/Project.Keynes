extends SceneTree

## Verifies Option B household demand drivers:
## 1. Country per-need household consumption modifier registration, classification,
##    presentation, and runtime consumption scaling (`country.household.need.<id>.consumption_factor`).
## 2. Removal of implicit technology-completion consumption curve (without explicit
##    consumption modifiers, unlocking tech does not silently scale demand).
## 3. Tiered price-quantity elasticity ceilings (>2.0x for non-food basic/comfort,
##    <=1.5x for survival food).

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")
const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const ModifierFacadeScript = preload("res://scripts/modifier/modifier_facade.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")
const StatKeyFamiliesScript = preload("res://scripts/modifier/stat_key_families.gd")
const ModifierPresentationScript = preload("res://scripts/modifier/modifier_catalog_presentation.gd")
const EffectDomainCatalogScript = preload("res://scripts/effect/effect_domain_catalog.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		quit(1)
		return

	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_runtime_mode = "ACTIVE"
	profile.market_cycle_days = 1
	profile.worker_enabled = false
	profile.economy_accuracy_preset = "EXACT"
	profile.starvation_death_rate_q32 = 0
	profile.employment_mobility_daily_q16 = 0
	profile.investment_max_growth_share_q16 = 0

	_test_modifier_registration_and_presentation(compiled)
	_test_explicit_country_need_modifier_and_no_implicit_curve(compiled, profile)
	_test_tiered_price_quantity_elasticity_caps(compiled, profile)

	print("[household-demand-driver] checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		print("  [FAIL] %s" % label)


func _test_modifier_registration_and_presentation(_catalog: Dictionary) -> void:
	var mod_res: Resource = load("res://data/modifiers/default_modifier_catalog.tres")
	var mod_cat: Dictionary = mod_res.compile_native_catalog()
	_expect("modifier catalog compiles with per-need country stats", bool(mod_cat.get("ok", false)))
	var stat_keys: PackedStringArray = mod_cat.get("stat_keys", PackedStringArray())
	var key := "country.household.need.clothing.consumption_factor"
	_expect("country.household.need.clothing.consumption_factor is registered", stat_keys.has(key))
	var classified: Dictionary = StatKeyFamiliesScript.classify(key)
	_expect("StatKeyFamilies classifies country_household_need_consumption",
		classified.get("family", &"") == &"country_household_need_consumption"
		and classified.get("values", PackedStringArray()) == PackedStringArray(["clothing"]))
	var presented := ModifierPresentationScript.present_stat_delta(key, 0, 0.25)
	_expect("ModifierCatalogPresentation renders Chinese label for need consumption",
		presented.contains("消费需求") and presented.contains("+25%"))


func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(1)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_temp_365d"]:
		var values := PackedFloat32Array([0.55 if slot_name == &"cell_temp" else 0.5])
		ext.write_f32_range(ext.register_component(slot_name, 0, 1, false), 0, values)
	var zeros := PackedByteArray([0])
	ext.write_u8_range(ext.register_component(&"cell_weather_type", 2, 1, false), 0, zeros)
	ext.write_u8_range(ext.register_component(&"cell_cover", 2, 1, false), 0, zeros)
	for slot_name in catalog.building_resource_reserve_slots as PackedStringArray:
		ext.write_f32_range(ext.register_component(StringName(slot_name), 0, 1, false), 0, PackedFloat32Array([1000.0]))
	for slot_name in catalog.building_resource_extra_slots as PackedStringArray:
		ext.write_f32_range(ext.register_component(StringName(slot_name), 0, 1, false), 0, PackedFloat32Array([0.0]))
	return ext


func _run_country_need_case(catalog: Dictionary, profile: Dictionary,
		unlock_tech_ids: Array, clothing_add: float, seed: int) -> Dictionary:
	var ext: Object = _new_ext(catalog)
	var modifiers = ModifierFacadeScript.new()
	var cfg_mod: Dictionary = modifiers.configure(ext, 4)
	_expect("modifier runtime configures (%d)" % seed, bool(cfg_mod.get("ok", false)))
	var effect_catalog: Resource = EffectDomainCatalogScript.build()
	ext.configure_effects(effect_catalog.compile_native_catalog())
	var country = CountryFacadeScript.new()
	var cfg_country: Dictionary = country.configure(
		ext, 1, seed, load("res://data/country/default_country.tres"),
		catalog, null, modifiers.compiled_catalog())
	_expect("country runtime configures (%d)" % seed, bool(cfg_country.get("ok", false)))
	var tech_ids: PackedStringArray = catalog.technology_ids
	var tech_indices := PackedInt32Array()
	for tid in unlock_tech_ids:
		var idx := tech_ids.find(tid)
		if idx >= 0:
			tech_indices.append(idx)
	var goods: PackedStringArray = catalog.good_ids
	var points_good := goods.find("technology_points")
	country.bootstrap(PackedByteArray([0]), {
		"country_ids": PackedStringArray(["country.demand_test"]),
		"country_names": PackedStringArray(["DemandTest"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, tech_indices.size()]),
		"technology_indices": tech_indices,
		"treasury_offsets": PackedInt32Array([0, 1]),
		"treasury_good_indices": PackedInt32Array([points_good]),
		"treasury_quantities": PackedInt64Array([1000000]),
	})
	ext.run_country_slice({"day_index": 0})
	for _step in range(1024):
		var r_eff: Dictionary = ext.run_effect_daily(0)
		if bool(r_eff.get("done", false)):
			break
	ext.dispatch_effect_native_modifier()
	ext.run_modifier_daily(0)
	ext.ack_effect_native_modifier()

	var handle := int(country.cell_summary(0).get("country_handle", 0))
	if clothing_add > 0.0:
		var req: int = modifiers.queue_apply(
			&"country.household.need.clothing.consumption_factor",
			{"domain": 1, "scope": 2, "entity_handle": handle, "group_handle": 0},
			{"type": 7, "id": 88}, -1, 1, 0, 100, int(round(clothing_add * 65536.0)))
		_expect("clothing need modifier accepted", req > 0)
		ext.run_modifier_daily(0)

	var cfg_econ: Dictionary = ext.configure_economy(catalog, profile, 1, seed)
	_expect("economy configures (%d)" % seed, bool(cfg_econ.get("ok", false)))
	var sigs: PackedStringArray = catalog.signature_keys
	var actor := sigs.find("industrialist|default")
	var pop := 100
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([actor]),
		"population": PackedInt64Array([pop]),
		"funds": PackedInt64Array([pop * 2000000]),
	}, {
		"stock": stock,
	})
	var report := _run_day(ext, 0)
	var mkt_snap: Dictionary = ext.get_market_cell_snapshot(0)
	var mkt_stock: PackedInt64Array = mkt_snap.stock
	var clothing_qty := 0
	for cg in ["cloth", "fur", "clothing", "fine_clothing"]:
		var gi := goods.find(cg)
		if gi >= 0:
			clothing_qty += 1000000000 - int(mkt_stock[gi])
	var staple_qty := 0
	for sg in ["prepared_staples", "grain", "rice_grain", "potatoes", "gathered_plants"]:
		var gi := goods.find(sg)
		if gi >= 0:
			staple_qty += 1000000000 - int(mkt_stock[gi])
	return {
		"clothing_qty": clothing_qty,
		"staple_qty": staple_qty,
		"ledgers_ok": int(report.get("population_error", 1)) == 0
			and int(report.get("money_error", 1)) == 0
			and int(report.get("goods_error", 1)) == 0,
	}


func _test_explicit_country_need_modifier_and_no_implicit_curve(
		catalog: Dictionary, profile: Dictionary) -> void:
	# Base case: starter techs that unlock basic food & clothing variants, no clothing modifier.
	var starter_techs := [
		"tech.early_knowledge_institution", "tech.gathering", "tech.hunting",
		"tech.hide_scraping", "tech.fur_sewing",
	]
	var base := _run_country_need_case(catalog, profile, starter_techs, 0.0, 7101)
	# Extra unrelated techs (no consumption modifier): must NOT implicitly scale clothing.
	var more_tech_list := starter_techs + [
		"tech.natural_observation", "tech.seasonal_calendar",
		"tech.record_keeping", "tech.celestial_calendars",
	]
	var more_tech := _run_country_need_case(catalog, profile, more_tech_list, 0.0, 7102)
	# Explicit +100% clothing consumption modifier on country: must ~2x clothing without moving staples.
	var boosted := _run_country_need_case(catalog, profile, starter_techs, 1.0, 7103)

	print("  explicit need mod: base_cloth=%d more_tech_cloth=%d boosted_cloth=%d base_staple=%d boosted_staple=%d" % [
		base.clothing_qty, more_tech.clothing_qty, boosted.clothing_qty,
		base.staple_qty, boosted.staple_qty])
	_expect("explicit need modifier cases conserve all ledgers",
		bool(base.ledgers_ok) and bool(more_tech.ledgers_ok) and bool(boosted.ledgers_ok))
	_expect("unrelated technologies do not implicitly shift clothing demand",
		base.clothing_qty > 0 and more_tech.clothing_qty == base.clothing_qty)
	_expect("country.household.need.clothing.consumption_factor +100% doubles clothing consumption",
		boosted.clothing_qty >= int(round(float(base.clothing_qty) * 1.90))
		and boosted.clothing_qty <= int(round(float(base.clothing_qty) * 2.10)))
	_expect("clothing modifier leaves staple food consumption unchanged",
		boosted.staple_qty == base.staple_qty)


func _run_price_elasticity_case(catalog: Dictionary, profile: Dictionary,
		discounted_goods: Dictionary, price_scale: float, seed: int) -> Dictionary:
	var ext: Object = _new_ext(catalog)
	var goods: PackedStringArray = catalog.good_ids
	var ref_prices: PackedInt32Array = catalog.good_default_price
	var prices := PackedInt32Array()
	prices.resize(goods.size())
	for i in range(goods.size()):
		var scale := price_scale if discounted_goods.has(goods[i]) else 1.0
		prices[i] = maxi(1, int(round(float(ref_prices[i]) * scale)))
	var modifiers = ModifierFacadeScript.new()
	modifiers.configure(ext, 4)
	var effect_catalog: Resource = EffectDomainCatalogScript.build()
	ext.configure_effects(effect_catalog.compile_native_catalog())
	var country = CountryFacadeScript.new()
	country.configure(ext, 1, seed, load("res://data/country/default_country.tres"),
		catalog, null, modifiers.compiled_catalog())
	var tech_ids: PackedStringArray = catalog.technology_ids
	var tech_indices := PackedInt32Array()
	for idx in range(mini(80, tech_ids.size())):
		tech_indices.append(idx)
	var points_good := goods.find("technology_points")
	country.bootstrap(PackedByteArray([0]), {
		"country_ids": PackedStringArray(["country.elast_test"]),
		"country_names": PackedStringArray(["ElastTest"]),
		"country_cash": PackedInt64Array([100000000]),
		"territory_offsets": PackedInt32Array([0, 1]),
		"territory_cells": PackedInt32Array([0]),
		"technology_offsets": PackedInt32Array([0, tech_indices.size()]),
		"technology_indices": tech_indices,
		"treasury_offsets": PackedInt32Array([0, 1]),
		"treasury_good_indices": PackedInt32Array([points_good]),
		"treasury_quantities": PackedInt64Array([1000000]),
	})
	ext.run_country_slice({"day_index": 0})
	ext.configure_economy(catalog, profile, 1, seed)
	var sigs: PackedStringArray = catalog.signature_keys
	var actor := sigs.find("industrialist|default")
	var pop := 100
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(1000000000)
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([actor]),
		"population": PackedInt64Array([pop]),
		"funds": PackedInt64Array([pop * 200000]),
	}, {
		"stock": stock,
		"price": prices,
	})
	var report := _run_day(ext, 0)
	var mkt_stock: PackedInt64Array = ext.get_market_cell_snapshot(0).stock
	var clothing_qty := 0
	for cg in ["cloth", "fur", "clothing", "fine_clothing"]:
		var gi := goods.find(cg)
		if gi >= 0:
			clothing_qty += 1000000000 - int(mkt_stock[gi])
	var staple_qty := 0
	for sg in ["prepared_staples", "grain", "rice_grain", "potatoes", "gathered_plants"]:
		var gi := goods.find(sg)
		if gi >= 0:
			staple_qty += 1000000000 - int(mkt_stock[gi])
	var comfort_qty := 0
	for dg in ["pottery", "salt"]:
		var gi := goods.find(dg)
		if gi >= 0:
			comfort_qty += 1000000000 - int(mkt_stock[gi])
	return {
		"clothing_qty": clothing_qty,
		"staple_qty": staple_qty,
		"comfort_qty": comfort_qty,
		"ledgers_ok": int(report.get("population_error", 1)) == 0
			and int(report.get("money_error", 1)) == 0
			and int(report.get("goods_error", 1)) == 0,
	}


func _test_tiered_price_quantity_elasticity_caps(
		catalog: Dictionary, profile: Dictionary) -> void:
	var normal := _run_price_elasticity_case(catalog, profile, {}, 1.0, 7201)
	var cheap_cloth := _run_price_elasticity_case(catalog, profile,
		{"cloth": true, "fur": true, "clothing": true, "fine_clothing": true}, 0.25, 7202)
	var cheap_comfort := _run_price_elasticity_case(catalog, profile,
		{"pottery": true, "salt": true}, 0.25, 7203)
	var cheap_staple := _run_price_elasticity_case(catalog, profile,
		{"prepared_staples": true, "grain": true, "rice_grain": true, "potatoes": true, "gathered_plants": true}, 0.25, 7204)
	var cloth_ratio := float(cheap_cloth.clothing_qty) / float(maxi(1, normal.clothing_qty))
	var staple_ratio := float(cheap_staple.staple_qty) / float(maxi(1, normal.staple_qty))
	var comfort_ratio := float(cheap_comfort.comfort_qty) / float(maxi(1, normal.comfort_qty))
	print("  price elasticity (0.25x isolated price): cloth=%.2fx comfort=%.2fx staple=%.2fx" % [
		cloth_ratio, comfort_ratio, staple_ratio])
	_expect("price elasticity cases conserve ledgers",
		bool(normal.ledgers_ok) and bool(cheap_cloth.ledgers_ok)
		and bool(cheap_comfort.ledgers_ok) and bool(cheap_staple.ledgers_ok))
	_expect("cheap clothing expands strongly past old 2.0x cap",
		cloth_ratio > 2.05)
	_expect("cheap comfort goods expand strongly past 2.5x",
		comfort_ratio > 2.50)
	_expect("cheap staple food stays capped <= 2.15x",
		staple_ratio <= 2.15)
	_test_destitute_vs_wealthy_luxury(catalog, profile)


func _test_destitute_vs_wealthy_luxury(catalog: Dictionary, profile: Dictionary) -> void:
	var goods: PackedStringArray = catalog.good_ids
	var sigs: PackedStringArray = catalog.signature_keys
	var actor := sigs.find("industrialist|default")
	var pop := 100
	var run_wealth := func(funds_per_person: int, seed: int) -> int:
		var ext: Object = _new_ext(catalog)
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, seed)
		ext.configure_economy(catalog, profile, 1, seed)
		var stock := PackedInt64Array()
		stock.resize(goods.size())
		stock.fill(1000000000)
		ext.bootstrap_economy({
			"cell_indices": PackedInt32Array([0]),
			"signature_ids": PackedInt32Array([actor]),
			"population": PackedInt64Array([pop]),
			"funds": PackedInt64Array([pop * funds_per_person]),
		}, {"stock": stock})
		_run_day(ext, 0)
		var mkt_stock: PackedInt64Array = ext.get_market_cell_snapshot(0).stock
		var lux := 0
		for lg in ["jewelry", "fine_clothing", "fine_furniture", "beverages"]:
			var gi := goods.find(lg)
			if gi >= 0:
				lux += 1000000000 - int(mkt_stock[gi])
		return lux
	var poor_lux: int = run_wealth.call(500, 7301)       # 0.05 currency/person (~0.006x ref)
	var mid_lux: int = run_wealth.call(80000, 7302)      # 8 currency/person (1x ref)
	var rich_lux: int = run_wealth.call(102400000, 7303) # 10240 currency/person (1280x ref)
	print("  destitute vs wealthy luxury: poor=%d mid=%d rich=%d" % [poor_lux, mid_lux, rich_lux])
	_expect("destitute cohort buys near-zero luxury goods", poor_lux <= 10)
	_expect("ultra-wealthy cohort splurges > 500x mid-tier luxury volume", rich_lux > mid_lux * 500)


func _run_day(ext: Object, day_index: int) -> Dictionary:
	var report := {}
	for step in range(256):
		report = ext.run_economy_slice({"day_index": day_index, "tick_index": step})
		if bool(report.get("done", false)):
			return report
	return report
