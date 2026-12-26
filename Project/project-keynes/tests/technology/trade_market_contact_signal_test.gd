extends SceneTree

## Verifies:
## 1. Foreign markets reachable on the same trade component (land or water with tech)
##    that are explored/visible and hold stock > 0 emit GAMEPLAY_FACT_TECHNOLOGY_CONTACT.
## 2. Unexplored/invisible markets, disconnected markets (no water capability),
##    and zero-stock markets are refused.
## 3. mountain.tres enables passable_land and trade_passable with high cost (15).

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const ResearchSignalCatalogScript = preload("res://scripts/research/research_signal_catalog.gd")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const TerrainLookupTablesScript = preload("res://scripts/geography/terrain_lookup_tables.gd")

const EVENT_TECHNOLOGY_CONTACT := 16
const CONTACT_RULE_COPPER := 12

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	quit(0 if _failures == 0 else 1)


func _expect(label: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("[FAIL] %s%s" % [label, (": " + detail) if detail != "" else ""])
	else:
		print("[PASS] %s" % label)


func _run() -> void:
	_test_mountain_profile()
	var compiled := EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(compiled.get("ok", false)))
	var catalog := TechnologyCatalogScript.compile_native_catalog()
	_expect("technology catalog compiles", bool(catalog.get("ok", false)))
	var merged: Dictionary = compiled.duplicate(true)
	for key in catalog:
		if not merged.has(key):
			merged[key] = catalog[key]

	var goods: PackedStringArray = compiled.good_ids
	var copper_ore := goods.find("copper_ore")
	_expect("copper_ore good exists", copper_ore >= 0)
	if copper_ore < 0:
		return

	# Case 1: Same land component, explored -> emits contact.copper for player (country 0) only.
	var ev_ok := _run_scenario(merged, catalog, false, true, true, 1000, [])
	_expect("land-connected explored market with stock > 0 emits contact.copper",
		_has_copper_contact(ev_ok, 0), str(ev_ok))
	_expect("zero-copper player market does not emit contact.copper back to foreign country",
		not _has_copper_contact(ev_ok, 1), str(ev_ok))

	# Case 2: Refusal — unexplored & invisible foreign market.
	var ev_fog := _run_scenario(merged, catalog, false, false, true, 1000, [])
	_expect("unexplored/invisible foreign market refuses contact.copper",
		not _has_copper_contact(ev_fog, 0), str(ev_fog))

	# Case 3: Refusal — zero stock on explored connected foreign market.
	var ev_empty := _run_scenario(merged, catalog, false, true, true, 0, [])
	_expect("zero-stock foreign market refuses contact.copper",
		not _has_copper_contact(ev_empty, 0), str(ev_empty))

	# Case 4: Refusal — separated by coastal water without water tech; Pass once water tech unlocked.
	var shallow_tech := _find_shallow_sea_tech(catalog)
	_expect("shallow sea tech exists", shallow_tech != "")
	var ev_no_sea := _run_scenario(merged, catalog, true, true, true, 1000, [])
	_expect("water-separated market refuses contact.copper without water tech",
		not _has_copper_contact(ev_no_sea, 0), str(ev_no_sea))
	if shallow_tech != "":
		var ev_with_sea := _run_scenario(merged, catalog, true, true, true, 1000, [shallow_tech])
		_expect("water-separated market emits contact.copper with shallow-sea tech",
			_has_copper_contact(ev_with_sea, 0), str(ev_with_sea))

	print("trade_market_contact_signal_test: %d checks, %d failures" % [_checks, _failures])


func _test_mountain_profile() -> void:
	var mountain := TerrainProfileRegistry.get_profile(TerrainType.TERRAIN.MOUNTAIN)
	_expect("mountain passable_land is true", mountain.passable_land)
	_expect("mountain trade_passable is true", mountain.trade_passable)
	_expect("mountain move_cost is 15", mountain.move_cost == 15, str(mountain.move_cost))
	_expect("mountain trade_move_cost is 15", mountain.trade_move_cost == 15, str(mountain.trade_move_cost))
	var pass_lut := TerrainLookupTablesScript.trade_passable_lut()
	var cost_lut := TerrainLookupTablesScript.trade_move_cost_lut()
	_expect("trade_passable_lut marks MOUNTAIN passable", pass_lut[TerrainType.TERRAIN.MOUNTAIN] == 1)
	_expect("trade_move_cost_lut marks MOUNTAIN cost 15", cost_lut[TerrainType.TERRAIN.MOUNTAIN] == 15)


func _find_shallow_sea_tech(catalog: Dictionary) -> String:
	var ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	return "tech.military.coastal_transport" if ids.has("tech.military.coastal_transport") else ""


func _has_copper_contact(polled: Dictionary, entity_id: int) -> bool:
	var types: PackedInt32Array = polled.get("type", PackedInt32Array())
	var entities: PackedInt32Array = polled.get("entity_id", PackedInt32Array())
	var p0: PackedInt32Array = polled.get("payload_i0", PackedInt32Array())
	for i in range(types.size()):
		if types[i] == EVENT_TECHNOLOGY_CONTACT \
				and entities[i] == entity_id \
				and p0[i] == CONTACT_RULE_COPPER:
			return true
	return false


func _new_ext(compiled: Dictionary, cells: int) -> Object:
	var ext = ClassDB.instantiate("DCWorldExt")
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
	var reserve_slots: PackedStringArray = compiled.building_resource_reserve_slots
	var extra_slots: PackedStringArray = compiled.building_resource_extra_slots
	var zeros := PackedFloat32Array()
	zeros.resize(cells)
	zeros.fill(0.0)
	for i in range(reserve_slots.size()):
		var reserve_sid: int = ext.register_component(StringName(reserve_slots[i]), 0, 1, false)
		var extra_sid: int = ext.register_component(StringName(extra_slots[i]), 0, 1, false)
		ext.write_f32_range(reserve_sid, 0, zeros)
		ext.write_f32_range(extra_sid, 0, zeros)
	return ext


func _run_scenario(compiled: Dictionary, catalog: Dictionary, water_gap: bool,
		foreign_explored: bool, fog_solved: bool, foreign_copper_stock: int,
		starting_techs: Array) -> Dictionary:
	var n := 4
	var ext := _new_ext(compiled, n)
	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var alpha_techs := PackedInt32Array()
	for t in starting_techs:
		var idx := tech_ids.find(String(t))
		if idx >= 0:
			alpha_techs.append(idx)
	var country_cfg := {"country_runtime_mode": "ACTIVE", "starting_technology_ids": PackedStringArray()}
	var cfg_country: Dictionary = ext.configure_country(compiled, country_cfg, n, 7101)
	_expect("scenario configure_country ok", bool(cfg_country.get("ok", false)), str(cfg_country))
	var is_water := PackedByteArray([0, 1 if water_gap else 0, 1 if water_gap else 0, 0])
	var boot_country: Dictionary = ext.bootstrap_country({
		"country_ids": PackedStringArray(["a", "b"]),
		"country_names": PackedStringArray(["Alpha", "Beta"]),
		"country_cash": PackedInt64Array([0, 0]),
		"capital_cells": PackedInt32Array([0, 3]),
		"territory_offsets": PackedInt32Array([0, 1, 2]),
		"territory_cells": PackedInt32Array([0, 3]),
		"technology_offsets": PackedInt32Array([0, alpha_techs.size(), alpha_techs.size()]),
		"technology_indices": alpha_techs,
	}, is_water)
	_expect("scenario bootstrap_country ok", bool(boot_country.get("ok", false)), str(boot_country))

	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for c in range(n):
		if c > 0:
			neighbors[c * 6 + 3] = c - 1
		if c + 1 < n:
			neighbors[c * 6 + 0] = c + 1
	var terrain := PackedByteArray([2, 1 if water_gap else 2, 1 if water_gap else 2, 2])
	var landforms := PackedByteArray([4, 2 if water_gap else 4, 2 if water_gap else 4, 4])
	var zeros := PackedByteArray([0, 0, 0, 0])
	ext.capture_country_district_topology(neighbors, landforms, zeros, zeros, zeros)

	var econ_profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	econ_profile.market_scope = 1
	econ_profile.market_cycle_days = 1
	econ_profile.market_runtime_mode = "ACTIVE"
	econ_profile.trade_runtime_mode = "ACTIVE"
	econ_profile.worker_enabled = false
	econ_profile.trade_signal_pairs_per_slice = 1048576
	econ_profile.trade_route_searches_per_slice = 64
	econ_profile.trade_max_route_expansions = 1024
	var cfg_res: Dictionary = ext.configure_economy(compiled, econ_profile, n, 7101)
	_expect("scenario configure_economy ok", bool(cfg_res.get("ok", false)), str(cfg_res))

	var passable := TerrainLookupTablesScript.trade_passable_lut()
	var costs := TerrainLookupTablesScript.trade_move_cost_lut()
	var topo_res: Dictionary = ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1, landforms, zeros, zeros, zeros)
	_expect("scenario trade topology ok", bool(topo_res.get("ok", false)), str(topo_res))
	var visible := PackedByteArray([1, 0, 0, 1 if foreign_explored else 0])
	var explored := PackedByteArray([1, 0, 0, 1 if foreign_explored else 0])
	var vis_res: Dictionary = ext.capture_economy_trade_visibility(visible, fog_solved, explored)
	_expect("scenario trade visibility ok", bool(vis_res.get("ok", false)), str(vis_res))

	var goods: PackedStringArray = compiled.good_ids
	var copper_ore := goods.find("copper_ore")
	var merchant := (compiled.signature_keys as PackedStringArray).find("merchant|default")
	var stock := PackedInt64Array()
	stock.resize(goods.size() * n)
	stock.fill(0)
	stock[3 * goods.size() + copper_ore] = foreign_copper_stock
	var prices := PackedInt32Array()
	prices.resize(goods.size() * n)
	for c in range(n):
		for g in range(goods.size()):
			prices[c * goods.size() + g] = int((compiled.good_default_price as PackedInt32Array)[g])
	var boot_res: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 3]),
		"signature_ids": PackedInt32Array([merchant, merchant]),
		"population": PackedInt64Array([10, 10]),
		"funds": PackedInt64Array([100000, 100000]),
	}, {"stock": stock, "price": prices})
	_expect("scenario bootstrap_economy ok", bool(boot_res.get("ok", false)), str(boot_res))

	var rep: Dictionary = {}
	for step in range(32):
		rep = ext.run_economy_slice({"day_index": 1, "tick_index": step})
		if bool(rep.get("done", false)):
			break
	_expect("scenario economy day 1 done without fatal",
		bool(rep.get("done", false)) and not bool(rep.get("fatal", false)), str(rep))
	return ext.poll_gameplay_events({"consumer_id": "test", "type": EVENT_TECHNOLOGY_CONTACT, "max_events": 256})
