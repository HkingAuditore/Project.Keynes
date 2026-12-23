extends SceneTree

## Verifies per-difficulty elasticity curves end-to-end on the native runtime:
## 1. Isolated elasticity curves (holding need_scale neutral) produce:
##    - steeper wealth response from EASY -> NORMAL -> HARD -> EXTREME
##    - steeper household price-quantity response (0.25x price) from EASY -> EXTREME
##    - sharper good market price spikes (shorter stock) from EASY -> EXTREME
##    - distinct state hashes when elasticity_curve_q16 changes
## 2. Full WorldDifficulty presets (0..3) configure cleanly and conserve ledgers.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		quit(1)
		return

	var base_profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	base_profile.market_runtime_mode = "ACTIVE"
	base_profile.market_cycle_days = 1
	base_profile.worker_enabled = false
	base_profile.economy_accuracy_preset = "EXACT"
	base_profile.starvation_death_rate_q32 = 0
	base_profile.employment_mobility_daily_q16 = 0
	base_profile.investment_max_growth_share_q16 = 0

	_test_isolated_elasticity_monotonicity(compiled, base_profile)
	_test_full_world_difficulty_presets(compiled, base_profile)
	_test_narrowed_survival_floor_and_decoupled_survival_scale(compiled, base_profile)

	print("[world-difficulty-elasticity] checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	if condition:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		print("  [FAIL] %s" % label)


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


func _run_day(ext: Object, day_index: int) -> Dictionary:
	var report := {}
	for step in range(256):
		report = ext.run_economy_slice({"day_index": day_index, "tick_index": step})
		if bool(report.get("done", false)):
			return report
	return report


func _run_case(catalog: Dictionary, profile: Dictionary,
		funds_per_person: int, discounted_goods: Dictionary, price_scale: float,
		stock_qty: int, seed_value: int) -> Dictionary:
	var ext: Object = _new_ext(catalog)
	CountryTestHelper.configure_all_technologies(ext, catalog, 1, seed_value)
	var cfg: Dictionary = ext.configure_economy(catalog, profile, 1, seed_value)
	_expect("economy configures (seed=%d)" % seed_value, bool(cfg.get("ok", false)))
	var goods: PackedStringArray = catalog.good_ids
	var ref_prices: PackedInt32Array = catalog.good_default_price
	var prices := PackedInt32Array()
	prices.resize(goods.size())
	for i in range(goods.size()):
		var scale := price_scale if discounted_goods.has(goods[i]) else 1.0
		prices[i] = maxi(1, int(round(float(ref_prices[i]) * scale)))
	var sigs: PackedStringArray = catalog.signature_keys
	var actor := sigs.find("industrialist|default")
	var pop := 100
	var stock := PackedInt64Array()
	stock.resize(goods.size())
	stock.fill(stock_qty)
	ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([actor]),
		"population": PackedInt64Array([pop]),
		"funds": PackedInt64Array([pop * funds_per_person]),
	}, {
		"stock": stock,
		"price": prices,
	})
	var report := _run_day(ext, 0)
	var snap: Dictionary = ext.get_market_cell_snapshot(0)
	var mkt_stock: PackedInt64Array = snap.stock
	var mkt_price: PackedInt32Array = snap.price
	var cloth_qty := 0
	for cg in ["cloth", "fur", "clothing", "fine_clothing"]:
		var gi := goods.find(cg)
		if gi >= 0:
			cloth_qty += stock_qty - int(mkt_stock[gi])
	var staple_idx := goods.find("grain")
	var cloth_idx := goods.find("clothing")
	var luxury_qty := 0
	for lg in ["jewelry", "silk_cloth", "fine_clothing", "wine", "spices", "tea", "coffee"]:
		var gi := goods.find(lg)
		if gi >= 0:
			luxury_qty += stock_qty - int(mkt_stock[gi])
	return {
		"cloth_qty": cloth_qty,
		"clothing_only": stock_qty - int(mkt_stock[cloth_idx]) if cloth_idx >= 0 else 0,
		"luxury_qty": luxury_qty,
		"grain_price": int(mkt_price[staple_idx]) if staple_idx >= 0 else 0,
		"state_hash": int(ext.get_economy_state_hash()),
		"conserved": int(report.get("population_error", 1)) == 0
			and int(report.get("money_error", 1)) == 0
			and int(report.get("goods_error", 1)) == 0,
	}


func _test_isolated_elasticity_monotonicity(catalog: Dictionary, base_profile: Dictionary) -> void:
	var cloth_map := {"cloth": true, "fur": true, "clothing": true, "fine_clothing": true}
	var price_ratios: Array[float] = []
	var wealth_qtys: Array[int] = []
	var grain_prices: Array[int] = []
	var hashes: Array[int] = []
	var ref_grain_price := int(catalog.good_default_price[catalog.good_ids.find("grain")])

	for level in range(WorldDifficulty.COUNT):
		var profile: Dictionary = base_profile.duplicate(true)
		profile.world_difficulty = -1
		profile.elasticity_curve_q16 = WorldDifficulty.elasticity_curve_q16(level)

		var normal_p := _run_case(catalog, profile, 200000, {}, 1.0, 1000000000, 9100 + level)
		var cheap_p := _run_case(catalog, profile, 200000, cloth_map, 0.25, 1000000000, 9200 + level)
		var rich_w := _run_case(catalog, profile, 400000000, {}, 1.0, 1000000000, 9300 + level)
		var scarce := _run_case(catalog, profile, 500000, {}, 1.0, 0, 9400 + level)

		_expect("isolated level %d conserves ledgers" % level,
			bool(normal_p.conserved) and bool(cheap_p.conserved)
			and bool(rich_w.conserved) and bool(scarce.conserved))
		price_ratios.append(float(cheap_p.cloth_qty) / float(maxi(1, normal_p.cloth_qty)))
		wealth_qtys.append(int(rich_w.cloth_qty))
		grain_prices.append(int(scarce.grain_price))
		hashes.append(int(normal_p.state_hash))

	print("  isolated cloth 0.25x price ratios: easy=%.2fx normal=%.2fx hard=%.2fx extreme=%.2fx" % [
		price_ratios[0], price_ratios[1], price_ratios[2], price_ratios[3]])
	print("  isolated wealthy cloth qty: easy=%d normal=%d hard=%d extreme=%d" % [
		wealth_qtys[0], wealth_qtys[1], wealth_qtys[2], wealth_qtys[3]])
	print("  isolated scarce grain price (ref=%d): easy=%d normal=%d hard=%d extreme=%d" % [
		ref_grain_price, grain_prices[0], grain_prices[1], grain_prices[2], grain_prices[3]])

	_expect("isolated price-quantity expansion steepens easy < normal < hard < extreme",
		price_ratios[0] < price_ratios[1]
		and price_ratios[1] < price_ratios[2]
		and price_ratios[2] < price_ratios[3])
	_expect("isolated wealthy demand rises easy < normal < hard < extreme",
		wealth_qtys[0] < wealth_qtys[1]
		and wealth_qtys[1] < wealth_qtys[2]
		and wealth_qtys[2] < wealth_qtys[3])
	_expect("isolated shortage pricing rises easy <= normal <= hard <= extreme and easy < extreme",
		grain_prices[0] <= grain_prices[1]
		and grain_prices[1] <= grain_prices[2]
		and grain_prices[2] <= grain_prices[3]
		and grain_prices[0] < grain_prices[3])
	_expect("isolated elasticity curve changes authoritative state hash",
		hashes[0] != hashes[1] and hashes[1] != hashes[2] and hashes[2] != hashes[3])


func _test_full_world_difficulty_presets(catalog: Dictionary, base_profile: Dictionary) -> void:
	var hashes: Dictionary = {}
	for level in range(WorldDifficulty.COUNT):
		var res = WorldDifficulty.apply_to_profile(load("res://data/economy/default_economy.tres"), level)
		var profile: Dictionary = res.to_native_profile()
		for k in ["market_runtime_mode", "market_cycle_days", "worker_enabled",
				"economy_accuracy_preset", "starvation_death_rate_q32",
				"employment_mobility_daily_q16", "investment_max_growth_share_q16"]:
			profile[k] = base_profile[k]
		var out := _run_case(catalog, profile, 200000, {}, 1.0, 1000000000, 9500)
		_expect("full preset level %d conserves ledgers" % level, bool(out.conserved))
		hashes[int(out.state_hash)] = true
	_expect("all four full presets produce distinct state hashes", hashes.size() == WorldDifficulty.COUNT)


func _test_narrowed_survival_floor_and_decoupled_survival_scale(
		catalog: Dictionary, base_profile: Dictionary) -> void:
	# 1. home_energy (logs) is no longer pinned by survival_floor: at 50x price,
	#    forager household logs demand collapses via price elasticity instead of
	#    staying locked at pop * base_qty.
	var goods: PackedStringArray = catalog.good_ids
	var logs_idx := goods.find("logs")
	var plants_idx := goods.find("gathered_plants")
	var meat_idx := goods.find("meat")
	var sigs: PackedStringArray = catalog.signature_keys
	var forager := sigs.find("forager|default")

	var hard_res = WorldDifficulty.apply_to_profile(
		load("res://data/economy/default_economy.tres"), WorldDifficulty.HARD)
	var hard_profile: Dictionary = hard_res.to_native_profile()
	for k in ["market_runtime_mode", "market_cycle_days", "worker_enabled",
			"economy_accuracy_preset", "employment_mobility_daily_q16",
			"investment_max_growth_share_q16"]:
		hard_profile[k] = base_profile[k]
	# Enable real starvation mortality to prove decoupled survival scale prevents death.
	hard_profile.starvation_death_rate_q32 = 21474836

	var _run_forager := func(logs_price_mult: int, food_stock: int,
			funds_pc: int, seed_val: int) -> Dictionary:
		var ext: Object = _new_ext(catalog)
		CountryTestHelper.configure_all_technologies(ext, catalog, 1, seed_val)
		var cfg: Dictionary = ext.configure_economy(catalog, hard_profile, 1, seed_val)
		_expect("hard decoupled case configures (%d)" % seed_val, bool(cfg.get("ok", false)))
		var prices: PackedInt32Array = catalog.good_default_price.duplicate()
		for eg in ["logs", "charcoal", "coal", "crude_oil", "refined_fuel", "electricity"]:
			var egi := goods.find(eg)
			if egi >= 0:
				prices[egi] = maxi(1, int(prices[egi]) * logs_price_mult)
		var stock := PackedInt64Array()
		stock.resize(goods.size())
		stock.fill(0)
		if logs_idx >= 0:
			stock[logs_idx] = 10000000
		if plants_idx >= 0:
			stock[plants_idx] = food_stock
		if meat_idx >= 0:
			stock[meat_idx] = food_stock / 2
		var veg_idx := goods.find("vegetables")
		if veg_idx >= 0:
			stock[veg_idx] = food_stock / 2
		var cloth_idx := goods.find("clothing")
		if cloth_idx >= 0:
			stock[cloth_idx] = 10000000
		var pop := 100
		ext.bootstrap_economy({
			"cell_indices": PackedInt32Array([0]),
			"signature_ids": PackedInt32Array([forager]),
			"population": PackedInt64Array([pop]),
			"funds": PackedInt64Array([pop * funds_pc]),
		}, {"stock": stock, "price": prices})
		var rep := _run_day(ext, 0)
		var msnap: Dictionary = ext.get_market_cell_snapshot(0)
		var psnap: Dictionary = ext.get_population_cell_snapshot(0)
		var dims: PackedInt32Array = psnap.satisfaction_dims_by_cohort_q16
		var comp: PackedInt32Array = psnap.overall_satisfaction_by_cohort_q16
		var pops: PackedInt64Array = psnap.get("populations", PackedInt64Array())
		var pop_after := int(pops[0]) if not pops.is_empty() else 0
		var food_bought := (food_stock - int((msnap.stock as PackedInt64Array)[plants_idx])) \
			+ (food_stock / 2 - int((msnap.stock as PackedInt64Array)[meat_idx])) \
			+ (food_stock / 2 - int((msnap.stock as PackedInt64Array)[veg_idx]) if veg_idx >= 0 else 0)
		return {
			"logs_bought": 10000000 - int((msnap.stock as PackedInt64Array)[logs_idx]),
			"food_bought": food_bought,
			"subsistence_q16": int(dims[0]),
			"basic_q16": int(dims[1]),
			"composite_q16": int(comp[0]),
			"deaths": int(rep.get("deaths", 0)),
			"pop_after": pop_after,
			"conserved": int(rep.get("population_error", 1)) == 0
				and int(rep.get("money_error", 1)) == 0
				and int(rep.get("goods_error", 1)) == 0,
		}

	var logs_normal: Dictionary = _run_forager.call(1, 500000, 1000000, 9601)
	var logs_50x: Dictionary = _run_forager.call(50, 500000, 1000000, 9602)
	print("  hard logs demand: 1x_price=%d 50x_price=%d" % [logs_normal.logs_bought, logs_50x.logs_bought])
	_expect("logs demand cases conserve ledgers",
		bool(logs_normal.conserved) and bool(logs_50x.conserved))
	_expect("narrowed survival_floor lets 50x-priced logs collapse via price elasticity",
		int(logs_normal.logs_bought) > 1000 and int(logs_50x.logs_bought) < int(logs_normal.logs_bought) / 10)

	# 2. Decoupled HARD survival scale (1.2x survival vs 3.0x ordinary need):
	#    Each food basket gets ~1.5x baseline (> 1.2x survival, < 3.0x ordinary).
	#    They must NOT starve, yet their basic/composite satisfaction is lower than a fully fed 3.0x peer,
	#    and the wealthy abundant peer still buys well above the 1.2x survival line.
	var mid_food: Dictionary = _run_forager.call(1, 70000, 2000000, 9603)
	var full_food: Dictionary = _run_forager.call(1, 500000, 2000000, 9604)
	print("  hard decoupled food: mid(stock=120750) bought=%d sub=%d basic=%d comp=%d deaths=%d | full bought=%d basic=%d comp=%d" % [
		mid_food.food_bought, mid_food.subsistence_q16, mid_food.basic_q16, mid_food.composite_q16, mid_food.deaths,
		full_food.food_bought, full_food.basic_q16, full_food.composite_q16])
	_expect("decoupled food cases conserve ledgers",
		bool(mid_food.conserved) and bool(full_food.conserved))
	_expect("above 1.2x survival line does not starve on HARD despite < 3.0x ordinary need",
		int(mid_food.subsistence_q16) >= 65534 and int(mid_food.deaths) == 0)
	_expect("missing excess ordinary food lowers satisfaction without causing starvation",
		int(mid_food.basic_q16) < int(full_food.basic_q16)
		and int(mid_food.composite_q16) < int(full_food.composite_q16))
	_expect("wealthy cohort with abundant stock still buys excess food above 1.2x survival line",
		int(full_food.food_bought) > 150000)
