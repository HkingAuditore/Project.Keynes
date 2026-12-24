extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const CountryTestHelper = preload("res://tests/country/country_test_helper.gd")

var failures := 0

func _init() -> void:
	_run()
	quit(0 if failures == 0 else 1)

func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition: failures += 1

func _run() -> void:
	print("=== building resource chain test ===")
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)): return
	var types: PackedStringArray = compiled.building_type_ids
	var resources: PackedStringArray = compiled.building_resource_ids
	var generation_offsets: PackedInt32Array = compiled.building_resource_generation_offsets
	var behavior_ids: PackedInt32Array = compiled.building_behavior_ids
	var input_offsets: PackedInt32Array = compiled.building_input_offsets
	var output_offsets: PackedInt32Array = compiled.building_output_offsets
	var output_quantities: PackedInt64Array = compiled.building_output_quantities
	var resource_offsets: PackedInt32Array = compiled.building_resource_offsets
	var production_resources: PackedInt32Array = compiled.building_production_resource_ids
	var production_resource_quantities: PackedInt64Array = compiled.building_production_resource_quantities
	var production_modes: PackedInt32Array = compiled.building_production_resource_modes
	var farm_type := types.find("subsistence_farm")
	var corn_farm_type := types.find("landed_estate")
	var mine_type := types.find("coal_mine")
	var textile_type := types.find("textile_mill")
	_expect("all modern resources enter sorted building catalog",
		resources.size() == 19 and resources.has("coal") and resources.has("arable_land") and
		resources.has("paddy_land") and resources.has("pasture") and resources.has("plantation_land") and
		resources.has("marine_fish") and resources.has("freshwater_fish") and
		resources.has("wild_game"))
	var conversion_ratios := {}
	for type_idx in range(types.size()):
		var extracted := 0
		for edge in range(resource_offsets[type_idx], resource_offsets[type_idx + 1]):
			if production_modes[edge] == 0:
				extracted += int(production_resource_quantities[edge])
		if extracted <= 0:
			continue
		var produced := 0
		for edge in range(output_offsets[type_idx], output_offsets[type_idx + 1]):
			produced += int(output_quantities[edge])
		conversion_ratios[String(types[type_idx])] = float(produced) / float(extracted)
	var distinct_ratios := {}
	for ratio in conversion_ratios.values():
		distinct_ratios[int(round(float(ratio) * 1000.0))] = true
	_expect("extractors use multiple content-level conversion efficiencies",
		distinct_ratios.size() >= 8 and _all_positive(conversion_ratios.values()))
	# Within each upgrade family, a later extraction tier yields the same good
	# and converts each unit of natural resource into more output.
	var family_ids: PackedStringArray = compiled.building_upgrade_family_ids
	var family_of: PackedInt32Array = compiled.building_upgrade_family_indices
	var tier_of: PackedInt32Array = compiled.building_upgrade_tiers
	var output_goods: PackedInt32Array = compiled.building_output_good_ids
	var tier_violations := PackedStringArray()
	var tiered_families := {}
	for type_idx in range(types.size()):
		var type_id := String(types[type_idx])
		if family_of[type_idx] < 0 or not conversion_ratios.has(type_id):
			continue
		for other_idx in range(types.size()):
			var other_id := String(types[other_idx])
			if family_of[other_idx] != family_of[type_idx] or tier_of[other_idx] <= tier_of[type_idx] \
					or not conversion_ratios.has(other_id):
				continue
			tiered_families[family_of[type_idx]] = true
			if output_goods[output_offsets[other_idx]] != output_goods[output_offsets[type_idx]] \
					or float(conversion_ratios[other_id]) <= float(conversion_ratios[type_id]):
				tier_violations.append("%s:%s>=%s" % [family_ids[family_of[type_idx]], type_id, other_id])
	_expect("mining efficiency improves across historical building tiers %s" % str(tier_violations),
		tiered_families.size() >= 8 and tier_violations.is_empty())
	_expect("farm uses capacity behavior without generated crop resource",
		behavior_ids[farm_type] == 1 and
		generation_offsets[farm_type + 1] == generation_offsets[farm_type])
	_expect("mine extracts resources while textile is goods-only industrial",
		behavior_ids[mine_type] == 1 and behavior_ids[textile_type] == 0)
	var farm_begin := int(resource_offsets[farm_type])
	var farm_end := int(resource_offsets[farm_type + 1])
	_expect("farm capacity recipe uses a single arable land claim",
		farm_end - farm_begin == 1 and
		resources[production_resources[farm_begin]] == "arable_land" and
		production_modes[farm_begin] == 1)
	var gathering_type := types.find("gathering_ground")
	if gathering_type >= 0:
		var gathering_edge := int(resource_offsets[gathering_type])
		_expect("gathering camps share the farm's arable capacity",
			resource_offsets[gathering_type + 1] == gathering_edge + 1 and
			production_resources[gathering_edge] == production_resources[farm_begin] and
			production_modes[gathering_edge] == 1)
	else:
		_expect("gathering camps are present in the compiled catalog", false)
	# Hard inputs are the ones the mill cannot run without; anything else must be
	# optional (required share 0), and no natural resource is touched.
	var input_required: PackedInt32Array = compiled.building_input_required_q16
	var input_categories: PackedStringArray = compiled.building_input_category_ids
	var textile_hard_categories := {}
	var textile_optional_ok := true
	for edge in range(input_offsets[textile_type], input_offsets[textile_type + 1]):
		if input_required[edge] > 0:
			textile_hard_categories[String(input_categories[edge])] = true
		elif input_required[edge] != 0:
			textile_optional_ok = false
	_expect("textile mill consumes direct fiber, power, maintenance tools, and no natural resource",
		textile_hard_categories.size() == 3 and textile_optional_ok and
		textile_hard_categories.has("natural_spinnable_fiber") and
		textile_hard_categories.has("solid_fuel") and textile_hard_categories.has("tools") and
		resource_offsets[textile_type + 1] == resource_offsets[textile_type])

	var ext := _new_ext(compiled)
	var native_catalog := compiled.duplicate(true)
	native_catalog.erase("ok")
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.economy_cadence_force_market_days = profile.market_cycle_days
	profile.market_runtime_mode = "ACTIVE"
	_expect("all-technology test country bootstraps",
		CountryTestHelper.configure_all_technologies(ext, native_catalog, 2, 91))
	_expect("runtime configures", bool(ext.configure_economy(native_catalog, profile, 2, 91).get("ok", false)))
	var farmer_sig := (compiled.signature_keys as PackedStringArray).find("subsistence_farmer|default")
	var landlord_sig := (compiled.signature_keys as PackedStringArray).find("landlord|default")
	var serf_sig := (compiled.signature_keys as PackedStringArray).find("serf|default")
	var industrialist_sig := (compiled.signature_keys as PackedStringArray).find("industrialist|default")
	var worker_sig := (compiled.signature_keys as PackedStringArray).find("miner|default")
	var manager_sig := (compiled.signature_keys as PackedStringArray).find("manager|default")
	var merchant_sig := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	var good_count := (compiled.good_ids as PackedStringArray).size()
	stock.resize(2 * good_count)
	stock.fill(0)
	var tools_good := (compiled.good_ids as PackedStringArray).find("tools")
	if tools_good >= 0:
		stock[good_count + tools_good] = 100000
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 1, 1, 1, 1]),
		"signature_ids": PackedInt32Array([farmer_sig, landlord_sig, serf_sig, merchant_sig,
			industrialist_sig, worker_sig, manager_sig, merchant_sig]),
		"population": PackedInt64Array([1, 1, 20, 10, 5, 20, 5, 10]),
		"funds": PackedInt64Array([10000000, 10000000, 1000000, 10000000,
			10000000, 1000000, 1000000, 10000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0, 1]),
		"building_type_ids": PackedInt32Array([farm_type, corn_farm_type, mine_type]),
		"building_owner_signature_ids": PackedInt32Array([farmer_sig, landlord_sig, industrialist_sig]),
		"building_counts": PackedInt64Array([1, 1, 1]),
	})
	_expect("resource chain world bootstraps", bool(boot.get("ok", false)))

	var day0 := _run_day(ext, 0)
	var farm: Dictionary = ext.get_building_cell_snapshot(0)
	var mine_day := _run_day(ext, 1)
	var mine: Dictionary = ext.get_building_cell_snapshot(1)
	var farm_group := (farm.group_type_ids as PackedInt32Array).find(farm_type)
	var corn_group := (farm.group_type_ids as PackedInt32Array).find(corn_farm_type)
	var full_output := int((farm.last_output as PackedInt64Array)[farm_group])
	_expect("capacity farm produces goods without consuming natural resources",
		full_output > 0 and int((farm.last_resource as PackedInt64Array)[farm_group]) == 0 and
		int((farm.last_resource_generated as PackedInt64Array)[farm_group]) == 0)
	var farm_market: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("subsistence grain, vegetables, and corn are produced and sold before consumption",
		full_output > 0 and int((farm.last_sold as PackedInt64Array)[farm_group]) > 0 and
		int((farm.last_output as PackedInt64Array)[corn_group]) > 0 and
		int((farm.last_sold as PackedInt64Array)[corn_group]) > 0 and
		_good_value(farm_market, "grain") >= 0 and
		_good_value(farm_market, "vegetables") >= 0 and
		_good_value(farm_market, "corn_grain") >= 0)
	_expect("mine extracts local coal", int((mine.last_resource as PackedInt64Array)[0]) > 0)
	_expect("resource report separates capacity checks from extraction",
		int(day0.get("building_resource_capacity_checks", 0)) >= 2 and
		int(day0.get("building_resource_consumed", 0)) > 0)
	_set_resource(ext, compiled, "arable_land", 0.5, 0.0)
	var day1 := _run_day(ext, 5)
	farm = ext.get_building_cell_snapshot(0)
	farm_group = (farm.group_type_ids as PackedInt32Array).find(farm_type)
	var constrained_output := int((farm.last_output as PackedInt64Array)[farm_group])
	_expect("insufficient arable capacity reduces output without resource delta",
		constrained_output > 0 and constrained_output < full_output and
		int((farm.last_resource as PackedInt64Array)[farm_group]) == 0 and
		int(day1.get("building_resource_capacity_limited_groups", 0)) > 0)
	_set_resource(ext, compiled, "arable_land", 0.0, 0.0)
	var empty := _run_day(ext, 10)
	farm = ext.get_building_cell_snapshot(0)
	farm_group = (farm.group_type_ids as PackedInt32Array).find(farm_type)
	_expect("zero arable capacity stops farm production",
		int((farm.last_output as PackedInt64Array)[farm_group]) == 0)
	_expect("capacity cycles conserve economy ledgers",
		int(empty.get("population_error", 1)) == 0 and int(empty.get("money_error", 1)) == 0 and
		int(empty.get("goods_error", 1)) == 0)
	_expect("resource production worker/scalar hashes match",
		_run_hash_scenario(compiled, false) == _run_hash_scenario(compiled, true))
	_expect("shore fishery extracts only its local coastal-land reserve",
		_run_local_fishery(compiled))
	_expect("freshwater fishery extracts only its local freshwater reserve",
		_run_local_freshwater_fishery(compiled))
	print("=== building resource chain %s ===" % ("PASS" if failures == 0 else "FAIL"))


func _run_local_fishery(catalog: Dictionary) -> bool:
	var map := MapData.new(3, 1)
	var shore := HexCell.new(0, 0)
	shore.terrain = TerrainType.TERRAIN.PLAIN
	shore.landform = LandformType.LF.PLAIN
	var sea := HexCell.new(1, 0)
	sea.terrain = TerrainType.TERRAIN.OCEAN
	sea.landform = LandformType.LF.OCEAN
	var second_shore := HexCell.new(2, 0)
	second_shore.terrain = TerrainType.TERRAIN.PLAIN
	second_shore.landform = LandformType.LF.PLAIN
	map.set_cell(shore)
	map.set_cell(sea)
	map.set_cell(second_shore)
	map._build_indices()
	map.init_soa_from_bake()
	# Renewable harvest scales with stock density (reserve / ecology capacity),
	# so stock each shore at its catalog capacity rather than a token amount.
	var local_reserve := _ecology_capacity_reserve(catalog, "marine_fish")
	map.res_marine_fish_reserve_arr[0] = local_reserve
	map.res_marine_fish_reserve_arr[2] = local_reserve
	map.resource_habitat_mask_arr[0] = 9
	map.resource_habitat_mask_arr[1] = 2
	map.resource_habitat_mask_arr[2] = 9
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if not bool(ext.bind_map_data(map)):
		return false
	var native_catalog := catalog.duplicate(true)
	native_catalog.erase("ok")
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	if not CountryTestHelper.configure_all_technologies(ext, native_catalog, 3, 94):
		return false
	if not bool(ext.configure_economy(native_catalog, profile, 3, 94).get("ok", false)):
		return false
	var signatures: PackedStringArray = catalog.signature_keys
	var artisan := signatures.find("artisan|default")
	var fisher := signatures.find("fisher|default")
	var manager := signatures.find("manager|default")
	var merchant := signatures.find("merchant|default")
	var fishery := (catalog.building_type_ids as PackedStringArray).find("marine_fish_collector")
	var good_count := (catalog.good_ids as PackedStringArray).size()
	var tools_good := (catalog.good_ids as PackedStringArray).find("tools")
	var stock := PackedInt64Array()
	stock.resize(3 * good_count)
	stock.fill(0)
	if tools_good >= 0:
		stock[tools_good] = 100000
		stock[2 * good_count + tools_good] = 100000
	if not bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 0, 0, 2, 2, 2, 2]),
		"signature_ids": PackedInt32Array([artisan, fisher, manager, merchant,
			artisan, fisher, manager, merchant]),
		"population": PackedInt64Array([2, 20, 5, 10, 2, 20, 5, 10]),
		"funds": PackedInt64Array([10000000, 1000000, 1000000, 10000000,
			10000000, 1000000, 1000000, 10000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 2]),
		"building_type_ids": PackedInt32Array([fishery, fishery]),
		"building_owner_signature_ids": PackedInt32Array([fisher, fisher]),
		"building_counts": PackedInt64Array([1, 1]),
	}).get("ok", false)):
		return false
	var report := _run_day(ext, 0)
	for day in range(1, 5):
		_run_day(ext, day)
	var building: Dictionary = ext.get_building_cell_snapshot(0)
	var second_building: Dictionary = ext.get_building_cell_snapshot(2)
	var group := (building.group_type_ids as PackedInt32Array).find(fishery)
	var second_group := (second_building.group_type_ids as PackedInt32Array).find(fishery)
	var fish_resource := (catalog.building_resource_ids as PackedStringArray).find("marine_fish")
	var first_extracted := int((building.last_resource as PackedInt64Array)[group]) if group >= 0 else 0
	var second_extracted := int((second_building.last_resource as PackedInt64Array)[second_group]) if second_group >= 0 else 0
	var total_output := int((building.last_output as PackedInt64Array)[group]) + \
		int((second_building.last_output as PackedInt64Array)[second_group])
	var per_building_output := int((catalog.building_output_quantities as PackedInt64Array)[
		(catalog.building_output_offsets as PackedInt32Array)[fishery]])
	var per_building_resource := int((catalog.building_production_resource_quantities as PackedInt64Array)[
		(catalog.building_resource_offsets as PackedInt32Array)[fishery]])
	return bool(report.get("done", false)) and group >= 0 and second_group >= 0 and \
		total_output > 0 and first_extracted > 0 and second_extracted > 0 and \
		first_extracted + second_extracted <= 2 * roundi(local_reserve * 1000.0) and \
		int((building.building_resource_accessible_current_reserve as PackedInt64Array)[fish_resource]) == \
			roundi(local_reserve * 1000.0)


func _run_local_freshwater_fishery(catalog: Dictionary) -> bool:
	var map := MapData.new(2, 1)
	var shore := HexCell.new(0, 0)
	shore.terrain = TerrainType.TERRAIN.PLAIN
	shore.landform = LandformType.LF.PLAIN
	var lake := HexCell.new(1, 0)
	lake.terrain = TerrainType.TERRAIN.LAKE
	lake.landform = LandformType.LF.LAKE
	map.set_cell(shore)
	map.set_cell(lake)
	map._build_indices()
	map.init_soa_from_bake()
	var local_reserve := _ecology_capacity_reserve(catalog, "freshwater_fish")
	map.res_freshwater_fish_reserve_arr[0] = local_reserve
	map.res_freshwater_fish_reserve_arr[1] = local_reserve * 5.0 / 3.0
	map.resource_habitat_mask_arr[0] = 4
	map.resource_habitat_mask_arr[1] = 4
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if not bool(ext.bind_map_data(map)):
		return false
	var native_catalog := catalog.duplicate(true)
	native_catalog.erase("ok")
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.market_runtime_mode = "ACTIVE"
	if not CountryTestHelper.configure_all_technologies(ext, native_catalog, 2, 95):
		return false
	if not bool(ext.configure_economy(native_catalog, profile, 2, 95).get("ok", false)):
		return false
	var signatures: PackedStringArray = catalog.signature_keys
	var fisher := signatures.find("fisher|default")
	var merchant := signatures.find("merchant|default")
	var camp := (catalog.building_type_ids as PackedStringArray).find("freshwater_fishing_camp")
	if camp < 0:
		return false
	var good_count := (catalog.good_ids as PackedStringArray).size()
	var tools_good := (catalog.good_ids as PackedStringArray).find("tools")
	var stock := PackedInt64Array()
	stock.resize(2 * good_count)
	stock.fill(0)
	if tools_good >= 0:
		stock[tools_good] = 100000
	if not bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]),
		"signature_ids": PackedInt32Array([fisher, merchant]),
		"population": PackedInt64Array([2, 10]),
		"funds": PackedInt64Array([1000000, 10000000]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([camp]),
		"building_owner_signature_ids": PackedInt32Array([fisher]),
		"building_counts": PackedInt64Array([1]),
	}).get("ok", false)):
		return false
	var report := _run_day(ext, 0)
	var building: Dictionary = ext.get_building_cell_snapshot(0)
	var group := (building.group_type_ids as PackedInt32Array).find(camp)
	var resource_idx := (catalog.building_resource_ids as PackedStringArray).find("freshwater_fish")
	var per_resource := int((catalog.building_production_resource_quantities as PackedInt64Array)[
		(catalog.building_resource_offsets as PackedInt32Array)[camp]])
	return bool(report.get("done", false)) and group >= 0 and resource_idx >= 0 and \
		int((building.last_resource as PackedInt64Array)[group]) > 0 and \
		int((building.last_resource as PackedInt64Array)[group]) <= roundi(local_reserve * 1000.0) and \
		int((building.last_output as PackedInt64Array)[group]) > 0 and \
		int((building.building_resource_accessible_current_reserve as PackedInt64Array)[resource_idx]) == \
			roundi(local_reserve * 1000.0)


## Map-unit reserve equal to the resource's ecology capacity (catalog stores
## it in GOODS_SCALE units, 1000 per map unit).
func _ecology_capacity_reserve(catalog: Dictionary, resource_id: String) -> float:
	var index := (catalog.building_resource_ids as PackedStringArray).find(resource_id)
	return float((catalog.building_resource_ecology_capacity as PackedInt64Array)[index]) / 1000.0


func _all_positive(values: Array) -> bool:
	for value in values:
		if float(value) <= 0.0:
			return false
	return true

func _run_half_filled_estate(catalog: Dictionary) -> bool:
	var ext := _new_ext(catalog)
	var native_catalog := catalog.duplicate(true); native_catalog.erase("ok")
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1; profile.market_runtime_mode = "ACTIVE"
	if not CountryTestHelper.configure_all_technologies(ext, native_catalog, 2, 92): return false
	if not bool(ext.configure_economy(native_catalog, profile, 2, 92).get("ok", false)): return false
	var landlord := (catalog.signature_keys as PackedStringArray).find("landlord|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var estate := (catalog.building_type_ids as PackedStringArray).find("landed_estate")
	_set_resource(ext, catalog, "corn", 100.0, 0.0)
	if not bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]), "signature_ids": PackedInt32Array([landlord, merchant]),
		"population": PackedInt64Array([1, 10]), "funds": PackedInt64Array([10000000, 10000000]),
	}, {"building_cells": PackedInt32Array([0]), "building_type_ids": PackedInt32Array([estate]),
		"building_owner_signature_ids": PackedInt32Array([landlord]), "building_counts": PackedInt64Array([2])
	}).get("ok", false)): return false
	_run_day(ext, 0)
	var snapshot: Dictionary = ext.get_building_cell_snapshot(0)
	return int((snapshot.capacity_q16 as PackedInt64Array)[0]) == 32768 and \
		int((snapshot.last_resource_generated as PackedInt64Array)[0]) == 1050 and \
		int((snapshot.last_resource as PackedInt64Array)[0]) == 1000

func _round_trip_generated(source: Object, catalog: Dictionary, profile: Dictionary) -> bool:
	var country_chunks: Array[PackedByteArray] = []
	var country_begin: Dictionary = source.begin_country_save(4096)
	if not bool(country_begin.get("ok", false)): return false
	while true:
		var country_chunk: PackedByteArray = source.read_country_save_chunk(4096)
		if country_chunk.is_empty(): break
		country_chunks.append(country_chunk)
	if not bool(source.end_country_save().get("ok", false)): return false
	var chunks: Array[PackedByteArray] = []
	var begin: Dictionary = source.begin_economy_save(65536)
	if not bool(begin.get("ok", false)) or int(begin.get("schema_version", 0)) <= 0: return false
	while true:
		var chunk: PackedByteArray = source.read_economy_save_chunk(65536)
		if chunk.is_empty(): break
		chunks.append(chunk)
	if not bool(source.end_economy_save().get("ok", false)): return false
	var restored := _new_ext(catalog)
	var native_catalog := catalog.duplicate(true); native_catalog.erase("ok")
	if not CountryTestHelper.configure_all_technologies(restored, native_catalog, 2, 91): return false
	if not bool(restored.begin_country_restore().get("ok", false)): return false
	for chunk in country_chunks:
		if not bool(restored.feed_country_restore_chunk(chunk).get("ok", false)): return false
	if not bool(restored.end_country_restore().get("ok", false)): return false
	if not bool(restored.configure_economy(native_catalog, profile, 2, 91).get("ok", false)): return false
	if not bool(restored.begin_economy_restore().get("ok", false)): return false
	for chunk in chunks:
		if not bool(restored.feed_economy_restore_chunk(chunk).get("ok", false)): return false
	if not bool(restored.end_economy_restore().get("ok", false)): return false
	var snapshot: Dictionary = restored.get_building_cell_snapshot(0)
	return restored.get_economy_state_hash() == source.get_economy_state_hash() and \
		int((snapshot.last_resource_generated as PackedInt64Array)[0]) == 1050

func _run_hash_scenario(catalog: Dictionary, worker_enabled: bool) -> int:
	var ext := _new_ext(catalog)
	var native_catalog := catalog.duplicate(true); native_catalog.erase("ok")
	var profile = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1; profile.market_runtime_mode = "ACTIVE"
	if not CountryTestHelper.configure_all_technologies(ext, native_catalog, 2, 93): return 0
	profile.worker_enabled = worker_enabled; profile.worker_market_threshold = 1
	if not bool(ext.configure_economy(native_catalog, profile, 2, 93).get("ok", false)): return 0
	var farmer := (catalog.signature_keys as PackedStringArray).find("subsistence_farmer|default")
	var merchant := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var farm := (catalog.building_type_ids as PackedStringArray).find("subsistence_farm")
	_set_resource(ext, catalog, "arable_land", 100.0, 0.0)
	if not bool(ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0]), "signature_ids": PackedInt32Array([farmer, merchant]),
		"population": PackedInt64Array([1, 10]), "funds": PackedInt64Array([10000000, 10000000]),
	}, {"building_cells": PackedInt32Array([0]), "building_type_ids": PackedInt32Array([farm]),
		"building_owner_signature_ids": PackedInt32Array([farmer]), "building_counts": PackedInt64Array([1])
	}).get("ok", false)): return 0
	_run_day(ext, 0)
	return ext.get_economy_state_hash()

func _new_ext(catalog: Dictionary) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(2)
	var scalar := PackedFloat32Array([0.5, 0.5])
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, scalar)
	var zero_u8 := PackedByteArray([0, 0])
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation", &"cell_is_water", &"cell_has_river",
			&"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		ext.write_u8_range(sid, 0, zero_u8)
	for i in range((catalog.building_resource_ids as PackedStringArray).size()):
		var reserve_sid: int = ext.register_component(StringName(catalog.building_resource_reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(catalog.building_resource_extra_slots[i]), 0, 1, false)
		var resource_id := String(catalog.building_resource_ids[i])
		var cell_zero := 100.0 if resource_id == "arable_land" else 0.0
		var cell_one := 15.0 if resource_id == "coal" else 0.0
		var reserve := PackedFloat32Array([cell_zero, cell_one])
		ext.write_f32_range(reserve_sid, 0, reserve)
		ext.write_f32_range(extra_sid, 0, PackedFloat32Array([0.0, 0.0]))
	return ext

func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(256):
		report = ext.run_economy_slice({"day_index": day, "tick_index": day * 1000 + slice})
		if bool(report.get("done", false)): return report
	return report

func _apply_resource_pass(ext: Object, catalog: Dictionary) -> void:
	for resource_id in catalog.building_resource_ids:
		var idx := (catalog.building_resource_ids as PackedStringArray).find(resource_id)
		var reserve_sid: int = ext.component_id(StringName(catalog.building_resource_reserve_slots[idx]))
		var extra_sid: int = ext.component_id(StringName(catalog.building_resource_extra_slots[idx]))
		var reserve: PackedFloat32Array = ext.snapshot_f32(reserve_sid)
		var extra: PackedFloat32Array = ext.snapshot_f32(extra_sid)
		for cell in range(reserve.size()): reserve[cell] = maxf(0.0, reserve[cell] + extra[cell])
		ext.write_f32_range(reserve_sid, 0, reserve)
		ext.write_f32_range(extra_sid, 0, PackedFloat32Array([0.0, 0.0]))

func _set_resource(ext: Object, catalog: Dictionary, resource_id: String, reserve: float, pending: float) -> void:
	var idx := (catalog.building_resource_ids as PackedStringArray).find(resource_id)
	var reserve_sid: int = ext.component_id(StringName(catalog.building_resource_reserve_slots[idx]))
	var extra_sid: int = ext.component_id(StringName(catalog.building_resource_extra_slots[idx]))
	var reserves: PackedFloat32Array = ext.snapshot_f32(reserve_sid)
	var changes: PackedFloat32Array = ext.snapshot_f32(extra_sid)
	reserves[0] = reserve
	changes[0] = pending
	ext.write_f32_range(reserve_sid, 0, reserves)
	ext.write_f32_range(extra_sid, 0, changes)


func _good_value(snapshot: Dictionary, good_id: String) -> int:
	var index := (snapshot.good_ids as PackedStringArray).find(good_id)
	return int((snapshot.stock as PackedInt64Array)[index]) if index >= 0 else 0
