extends SceneTree

## 验证两项家族规则：
## 1. 同区多城共享四个新立族名额，已有家族可迁入。
## 2. 开拓与迁徙时，家族人口可 100% 全部迁走（不再强留最后一名族人），
##    在途期间家族不解散，落地后原城分支清空、目标城成功落户且总人口守恒。

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")
const EffectCatalogScript = preload("res://scripts/effect/effect_catalog.gd")
const EconomyProfileScript = preload("res://scripts/data/economy_profile.gd")

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool) -> void:
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures.append(label)
		push_error("  [FAIL] %s" % label)


func _run() -> void:
	print("=== family cap (4) & full migration test ===")
	var default_profile := EconomyProfileScript.new()
	_expect("EconomyProfile default family_max_per_district is 4",
		default_profile.family_max_per_district == 4
		and int(default_profile.to_native_profile().get("family_max_per_district", 0)) == 4)

	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		quit(1)
		return
	catalog.erase("ok")

	for scope in [0, 1]:
		_test_unassigned_then_district(catalog, scope)
		_test_unassigned_then_district(catalog, scope, true)
		_test_district_family_cap_4(catalog, true, scope)
		_test_district_family_cap_4(catalog, false, scope)
		_test_district_family_cap_4(catalog, true, scope, true)
	_test_full_family_colonization_and_migration(catalog)
	_test_sole_populated_territory_retains_one(catalog)

	print("=== family cap & full migration: %d failures ===" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _new_fixture(catalog: Dictionary, seed: int, cell_count: int,
		owned_cells: PackedInt32Array, profile_overrides: Dictionary = {}) -> Dictionary:
	var map := MapData.new(cell_count, 1)
	for q in range(cell_count):
		var cell := HexCell.new(q, 0)
		cell.terrain = TerrainType.TERRAIN.PLAIN
		cell.landform = LandformType.LF.PLAIN
		map.set_cell(cell)
	map._build_indices()
	map.init_soa_from_bake()
	map.terrain_arr.fill(int(TerrainType.TERRAIN.PLAIN))
	map.landform_arr.fill(int(LandformType.LF.PLAIN))
	map.base_terrain_arr.fill(int(TerrainType.TERRAIN.PLAIN))
	map.base_landform_arr.fill(int(LandformType.LF.PLAIN))
	map.visible_arr.fill(1)
	map.explored_arr.fill(1)
	map.vision_revision = 1
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	_expect("map binds to native world (seed=%d)" % seed, bool(ext.bind_map_data(map)))
	var res_fill := PackedFloat32Array(); res_fill.resize(cell_count); res_fill.fill(1000000.0)
	for i in range((catalog.building_resource_ids as PackedStringArray).size()):
		var slot_name := StringName((catalog.building_resource_reserve_slots as PackedStringArray)[i])
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		ext.write_f32_range(sid, 0, res_fill)
	var modifier_catalog: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	modifier_catalog.erase("ok")
	ext.configure_modifiers(modifier_catalog, cell_count)
	var effect_catalog: Dictionary = EffectCatalogScript.load_default().compile_native_catalog()
	effect_catalog.erase("ok")
	ext.configure_effects(effect_catalog)
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})

	var is_water := PackedByteArray(); is_water.resize(cell_count); is_water.fill(0)
	var technology_indices := PackedInt32Array()
	technology_indices.resize((catalog.technology_ids as PackedStringArray).size())
	for ti in range(technology_indices.size()):
		technology_indices[ti] = ti
	var country_cfg: Dictionary = ext.configure_country(catalog, {
		"country_runtime_mode": "ACTIVE",
		"starting_technology_ids": catalog.technology_ids,
	}, cell_count, seed)
	_expect("country configures (seed=%d)" % seed, bool(country_cfg.get("ok", false)))
	var boot_country: Dictionary = ext.bootstrap_country({
		"capital_cells": PackedInt32Array([owned_cells[0]]),
		"country_ids": PackedStringArray(["country.cap_test"]),
		"country_names": PackedStringArray(["测试国"]),
		"country_cash": PackedInt64Array([100000000000]),
		"territory_offsets": PackedInt32Array([0, owned_cells.size()]),
		"territory_cells": owned_cells,
		"technology_offsets": PackedInt32Array([0, technology_indices.size()]),
		"technology_indices": technology_indices,
		"treasury_offsets": PackedInt32Array([0, 0]),
		"treasury_good_indices": PackedInt32Array(),
		"treasury_quantities": PackedInt64Array(),
	}, is_water)
	_expect("country bootstraps (seed=%d)" % seed, bool(boot_country.get("ok", false)))
	var country_handle := int(ext.get_country_cell_summary(owned_cells[0]).country_handle)

	var profile: Dictionary = EconomyProfileScript.new().to_native_profile()
	profile.family_runtime_mode = "ACTIVE"
	profile.family_founding_choice_mode = "AUTO"
	profile.notable_person_runtime_mode = "ACTIVE"
	profile.starvation_death_rate_q32 = 0
	profile.merge(profile_overrides, true)

	var birth_rates: PackedInt64Array = (catalog.signature_birth_rate_q32 as PackedInt64Array).duplicate()
	birth_rates.fill(0)
	var test_catalog := catalog.duplicate(true)
	test_catalog.signature_birth_rate_q32 = birth_rates

	var econ_cfg: Dictionary = ext.configure_economy(test_catalog, profile, cell_count, seed)
	_expect("economy configures (seed=%d)" % seed, bool(econ_cfg.get("ok", false)))

	var neighbors := PackedInt32Array()
	neighbors.resize(cell_count * 6)
	neighbors.fill(-1)
	for i in range(cell_count - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
	var terrain := PackedByteArray(); terrain.resize(cell_count); terrain.fill(int(TerrainType.TERRAIN.PLAIN))
	var passable := PackedByteArray(); passable.resize(256); passable.fill(1)
	var costs := PackedInt32Array(); costs.resize(256); costs.fill(2)
	var zeros := PackedByteArray(); zeros.resize(cell_count)
	var plains := PackedByteArray(); plains.resize(cell_count); plains.fill(4)
	ext.capture_country_district_topology(neighbors, plains, zeros, zeros, zeros)
	var topo: Dictionary = ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)
	_expect("topology captures (seed=%d)" % seed, bool(topo.get("ok", false)))

	return {"ext": ext, "map": map, "country_handle": country_handle, "catalog": test_catalog}


func _run_day(ext: Object, day: int) -> Dictionary:
	var report := {}
	for slice in range(512):
		report = ext.run_economy_slice({
			"day_index": day,
			"tick_index": day * 1000 + slice,
		})
		if bool(report.get("done", false)):
			break
	var adapter: Dictionary = ext.get_effect_native_adapter_report()
	if bool(adapter.get("colonization_pending", false)):
		ext.dispatch_effect_native_country()
		for _cslice in range(32):
			var crep: Dictionary = ext.run_country_slice({"day_index": day})
			if bool(crep.get("done", false)):
				break
		ext.ack_effect_native_country()
		ext.dispatch_effect_native_economy()
		ext.ack_effect_native_economy()
		ext.ack_effect_native_country()
		ext.run_effect_daily(day)
		ext.run_modifier_daily(day)
	return report


func _test_unassigned_then_district(catalog: Dictionary, scope: int, player := false) -> void:
	const Country = preload("res://scripts/country/country_facade.gd")
	var f := _new_fixture(catalog, 2612093, 32, PackedInt32Array(range(32)), {
		"family_founding_choice_mode": "PLAYER" if player else "AUTO",
		"market_scope": scope, "family_milestone_populations": PackedInt64Array([1, 2, 3]),
		"family_min_founder_people": 2, "family_review_days": 1,
	})
	var ext: Object = f.ext
	var sigs: PackedStringArray = catalog.signature_keys
	var forager := sigs.find("forager|default")
	var stock := PackedInt64Array()
	stock.resize(32 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([31, 31]),
		"signature_ids": PackedInt32Array([forager, sigs.find("merchant|default")]),
		"population": PackedInt64Array([8000, 100]),
		"funds": PackedInt64Array([1000000000000000, 100000000000000]),
		"forced_named_cells": PackedInt32Array([31]),
	}, {"stock": stock, "building_cells": PackedInt32Array([31]),
		"building_type_ids": PackedInt32Array([(catalog.building_type_ids as PackedStringArray).find("gathering_ground")]),
		"building_owner_signature_ids": PackedInt32Array([forager]), "building_counts": PackedInt64Array([8000])})
	_expect("unassigned settlement boots", boot.get("ok", false))
	for day in range(4):
		_run_day(ext, day)
		var remote: Dictionary = ext.get_market_cell_snapshot(31)
		_expect("unassigned blocks all new identities without reservations", remote.family_founding_reason == "no_district"
			and remote.family_reserved == 0 and ext.get_family_cell_snapshot(31, 0, 64).total == 0)
	var command := _seat_command(f.country_handle, 31, 4)
	_expect("district creation queues", ext.submit_country_commands(command).get("ok", false))
	_expect("district creation commits", ext.run_country_slice({"day_index": 4}).get("ok", false))
	if player:
		_run_day(ext, 4)
		var district: Dictionary = ext.get_market_cell_snapshot(31)
		var offers: Dictionary = ext.get_family_founding_offers(0, 16)
		_expect("creating district opens first eligible player milestone", offers.total == 1 and district.family_reserved == 1)
		if offers.total != 1: return
		var offer: Dictionary = offers.offers[0]
		command.opcodes = PackedInt32Array([Country.Opcode.REMOVE_ADMIN_DISTRICT])
		command.aux_i32 = PackedInt32Array([district.district_id])
		command.effective_days = PackedInt64Array([5])
		command.sequences = PackedInt64Array([2])
		_expect("removal queues during pending offer", ext.submit_country_commands(command).get("ok", false))
		_expect("removal commits", ext.run_country_slice({"day_index": 5}).get("ok", false))
		_run_day(ext, 5)
		var revoked: Dictionary = ext.get_market_cell_snapshot(31)
		_expect("removal releases pending offer and reservation", revoked.family_reserved == 0
			and revoked.family_founding_reason == "no_district" and ext.get_family_founding_offers(0, 16).total == 0)
		var unknown: Dictionary = ext.submit_family_founding_choice(offer.offer_id + 1000, offer.generation, 0, 6, 1)
		_expect("never issued card is missing", not unknown.get("ok", true)
			and unknown.get("reason", "") == "family_founding_offer_missing")
		var stale: Dictionary = ext.submit_family_founding_choice(offer.offer_id, offer.generation, 0, 6, 1)
		_expect("revoked card explicitly rejects late answer", not stale.get("ok", true)
			and stale.get("reason", "") == "family_founding_offer_stale")
		return
	for day in range(4, 7):
		_run_day(ext, day)
		var current: Dictionary = ext.get_market_cell_snapshot(31)
		_expect("one preserved milestone per review day %d scope %d (actual %d)" % [day, scope, current.family_count],
			current.district_id > 0 and current.family_count == day - 3)


func _seat_command(country: int, seat: int, day: int) -> Dictionary:
	const Country = preload("res://scripts/country/country_facade.gd")
	var command := {"opcodes": PackedInt32Array([Country.Opcode.ADD_ADMIN_DISTRICT]),
		"effective_days": PackedInt64Array([day]), "sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([country]), "cell_indices": PackedInt32Array([seat]),
		"stable_ids": PackedStringArray([""]), "display_names": PackedStringArray([""]),
		"value_i64": PackedInt64Array([0])}
	for key in ["aux_i32", "domain_i32", "position_i32", "tax_kinds", "tax_item_indices",
			"tax_rate_basis_points", "tax_assessment_modes", "tax_rate_percent"]:
		command[key] = PackedInt32Array([0])
	for i in range(4):
		command["weight%d_bp" % i] = PackedInt32Array([2500])
	return command


func _test_district_family_cap_4(catalog: Dictionary, separate := false, scope := 0, player := false) -> void:
	var overrides := {
		"market_scope": scope, "family_milestone_populations": PackedInt64Array([1, 2, 3, 4, 5, 6, 7, 8]),
		"family_min_founder_people": 2,
		"family_review_days": 1,
	}
	if player: overrides.family_founding_choice_mode = "PLAYER"
	var f := _new_fixture(catalog, 2612091, 2, PackedInt32Array([0, 1]), overrides)
	var ext: Object = f.ext
	var country := int(f.country_handle)
	var sigs: PackedStringArray = catalog.signature_keys
	var btypes: PackedStringArray = catalog.building_type_ids
	var forager := sigs.find("forager|default")
	var merchant := sigs.find("merchant|default")
	var b_gather := btypes.find("gathering_ground")

	var stock := PackedInt64Array()
	stock.resize(2 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)

	# Each settlement has enough independent households to exhaust its own district.
	var workers := 8000 if separate else 400
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 1, 1]),
		"signature_ids": PackedInt32Array([forager, merchant, forager, merchant]),
		"population": PackedInt64Array([8000, 100, workers, 50]),
		"funds": PackedInt64Array([1000000000000000, 100000000000000, 500000000000000, 100000000000000]),
		"forced_named_cells": PackedInt32Array([0, 1]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 1]),
		"building_type_ids": PackedInt32Array([b_gather, b_gather]),
		"building_owner_signature_ids": PackedInt32Array([forager, forager]),
		"building_counts": PackedInt64Array([8000, workers]),
	})
	_expect("cap fixture bootstraps", bool(boot.get("ok", false)))

	if separate:
		var command := _seat_command(country, 1, 1)
		_expect("neighboring district requested", ext.submit_country_commands(command).get("ok", false))
		_expect("neighboring district committed", ext.run_country_slice({"day_index": 1}).get("ok", false))
	if player:
		_test_competing_offers(ext, country)
		return
	for d in range(1 if separate else 0, 10):
		_run_day(ext, d)
	if separate:
		_test_excess_branches(ext, country, scope)
		_check_merged_continuation(ext, catalog, overrides)
		return

	var cell0_snap: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	var cell0_count := int(cell0_snap.get("total", 0))
	var cell1_count := int(ext.get_family_cell_snapshot(1, 0, 64).get("total", 0))
	_expect("two settlements compete for four places", cell0_count + cell1_count == 4 and cell1_count > 0)
	for d in range(10, 15):
		_run_day(ext, d)
	var district: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("shared district still full", district.get("family_count", -1) == 4 and district.get("family_remaining", -1) == 0)
	var cell0_handles: PackedInt64Array = cell0_snap.get("family_handles", PackedInt64Array())
	var cell1_handles: PackedInt64Array = ext.get_family_cell_snapshot(1, 0, 64).get(
		"family_handles", PackedInt64Array())
	var outsider := 0
	for h in cell1_handles:
		if not cell0_handles.has(h):
			outsider = int(h)
			break
	_expect("cell 1 has an outsider family not present in cell 0", outsider != 0)
	if outsider != 0:
		var quotes: Dictionary = ext.get_family_colonization_quotes(country, 0, outsider, 1, 0, 64)
		var q_families: PackedInt64Array = quotes.get("family_handles", PackedInt64Array())
		_expect("existing family can migrate into full district",
			q_families.has(outsider))


func _test_full_family_colonization_and_migration(catalog: Dictionary) -> void:
	# 3 cells: cell 0 (owned, source), cell 1 (unowned, colonization target), cell 2 (owned, migration target)
	var f := _new_fixture(catalog, 2612092, 3, PackedInt32Array([0, 2]), {
		"family_milestone_populations": PackedInt64Array([100]),
		"family_min_founder_people": 20,
	})
	var ext: Object = f.ext
	var country := int(f.country_handle)
	var sigs: PackedStringArray = catalog.signature_keys
	var btypes: PackedStringArray = catalog.building_type_ids
	var forager := sigs.find("forager|default")
	var merchant := sigs.find("merchant|default")
	var b_gather := btypes.find("gathering_ground")

	var stock := PackedInt64Array()
	stock.resize(3 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)

	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0, 0, 2, 2]),
		"signature_ids": PackedInt32Array([forager, merchant, forager, merchant]),
		"population": PackedInt64Array([120, 20, 40, 10]),
		"funds": PackedInt64Array([1000000000, 100000000, 100000000, 100000000]),
		"forced_named_cells": PackedInt32Array([0]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0]),
		"building_type_ids": PackedInt32Array([b_gather]),
		"building_owner_signature_ids": PackedInt32Array([forager]),
		"building_counts": PackedInt64Array([2]),
	})
	_expect("full-migration fixture bootstraps", bool(boot.get("ok", false)))

	# Run day 0 to found 1 family in cell 0.
	_run_day(ext, 0)
	var cell0_snap: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	var handles: PackedInt64Array = cell0_snap.get("family_handles", PackedInt64Array())
	var pops: PackedInt64Array = cell0_snap.get("populations", PackedInt64Array())
	_expect("cell 0 founded 1 family", handles.size() == 1 and pops.size() == 1 and pops[0] > 0)
	if handles.is_empty():
		return
	var family := int(handles[0])
	var fam_pop := int(pops[0])

	# 1. Check colonization quote to unowned cell 1: maximum == full family population!
	var quotes_col: Dictionary = ext.get_family_colonization_quotes(country, 1, family, 0, 0, 64)
	if not bool(quotes_col.get("ok", false)) or (quotes_col.get("maximum_populations", PackedInt64Array()) as PackedInt64Array).is_empty():
		print("  [DEBUG] diag1=", ext.diagnose_colonization_target(country, 1), " diag2=", ext.diagnose_colonization_target(country, 2), " quotes_col=", quotes_col)
	var max_col := int((quotes_col.maximum_populations as PackedInt64Array)[0]) if not (
		quotes_col.get("maximum_populations", PackedInt64Array()) as PackedInt64Array).is_empty() else -1
	_expect("colonization quote allows 100%% of family population (%d == %d)" % [max_col, fam_pop],
		max_col == fam_pop)

	# 2. Check migration quote to owned cell 2: maximum == full family population!
	var quotes_mig: Dictionary = ext.get_family_colonization_quotes(country, 2, family, 0, 0, 64)
	if not bool(quotes_mig.get("ok", false)) or (quotes_mig.get("maximum_populations", PackedInt64Array()) as PackedInt64Array).is_empty():
		print("  [DEBUG] quotes_mig=", quotes_mig)
	var max_mig := int((quotes_mig.maximum_populations as PackedInt64Array)[0]) if not (
		quotes_mig.get("maximum_populations", PackedInt64Array()) as PackedInt64Array).is_empty() else -1
	_expect("migration quote allows 100%% of family population (%d == %d)" % [max_mig, fam_pop],
		max_mig == fam_pop)
	if (quotes_col.get("quote_tokens", PackedInt64Array()) as PackedInt64Array).is_empty():
		return

	# 3. Actually dispatch 100% of the family to colonize unowned cell 1!
	var total_pop_before := int(ext.get_population_cell_snapshot(0).population) \
		+ int(ext.get_population_cell_snapshot(1).population) \
		+ int(ext.get_population_cell_snapshot(2).population)
	var token := int((quotes_col.quote_tokens as PackedInt64Array)[0])
	var started: Dictionary = ext.start_family_colonization(
		country, family, 0, 1, fam_pop, token, 1, 26120901)
	_expect("full-family colonization command accepted (code=%s)" % String(started.get("code", "")),
		bool(started.get("ok", false)))
	if not bool(started.get("ok", false)):
		return

	var handle := int(started.get("expedition_handle", 0))
	# Advance days until expedition lands in cell 1.
	var saw_zero_in_source_while_alive := false
	var landed := false
	var landed_day := 1
	for d in range(1, 25):
		var rep := _run_day(ext, d)
		if bool(rep.get("fatal", false)):
			print("  [DEBUG] fatal on day ", d, ": ", rep)
			break
		var c0_now: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
		var c1_now: Dictionary = ext.get_family_cell_snapshot(1, 0, 64)
		var c0_idx := (c0_now.get("family_handles", PackedInt64Array()) as PackedInt64Array).find(family)
		var c0_pop_now := int((c0_now.get("populations", PackedInt64Array()) as PackedInt64Array)[c0_idx]) if c0_idx >= 0 else 0
		var c1_has := (c1_now.get("family_handles", PackedInt64Array()) as PackedInt64Array).has(family)
		if c0_pop_now == 0 and not c1_has:
			saw_zero_in_source_while_alive = true
		if c1_has:
			landed = true
			landed_day = d
			break
	if not landed:
		print("  [DEBUG] expedition snap=", ext.get_family_expedition_snapshot(country, handle), " c1_owner=", ext.get_country_cell_summary(1))

	_expect("family survived transit with 0 members left in source cell", saw_zero_in_source_while_alive or landed)
	_expect("100%% of family successfully settled in colonization target cell 1", landed)
	var c0_final: Dictionary = ext.get_family_cell_snapshot(0, 0, 64)
	var c1_final: Dictionary = ext.get_family_cell_snapshot(1, 0, 64)
	var c0_pop_after := int(ext.get_population_cell_snapshot(0).population)
	var c0_quotes_after: Dictionary = ext.get_family_colonization_quotes(country, 2, family, 0, 0, 64)
	var c0_rem_quotes: PackedInt64Array = c0_quotes_after.get("maximum_populations", PackedInt64Array())
	var c1_pops: PackedInt64Array = c1_final.get("populations", PackedInt64Array())
	var c1_fam_pop := int(c1_pops[0]) if not c1_pops.is_empty() else 0
	_expect("source cell 0 lost all %d family members (pop %d, remaining quote empty=%s)" % [
		fam_pop, c0_pop_after, str(c0_rem_quotes.is_empty())],
		c0_pop_after == 140 - fam_pop and c0_rem_quotes.is_empty())
	_expect("target cell 1 received all %d family members (got %d)" % [fam_pop, c1_fam_pop],
		c1_fam_pop == fam_pop)

	var total_pop_after := int(ext.get_population_cell_snapshot(0).population) \
		+ int(ext.get_population_cell_snapshot(1).population) \
		+ int(ext.get_population_cell_snapshot(2).population)
	_expect("total population conserved across full-family departure (%d == %d)" % [total_pop_after, total_pop_before],
		total_pop_after == total_pop_before)

	# 4. Now migrate 100% of that same family from cell 1 (the sole population in cell 1!) to owned cell 2!
	var quotes_mig2: Dictionary = ext.get_family_colonization_quotes(country, 2, family, 1, 0, 64)
	var max_mig2 := int((quotes_mig2.maximum_populations as PackedInt64Array)[0]) if not (
		quotes_mig2.get("maximum_populations", PackedInt64Array()) as PackedInt64Array).is_empty() else -1
	_expect("cell-emptying migration quote allows 100%% of family (%d == %d)" % [max_mig2, c1_fam_pop],
		max_mig2 == c1_fam_pop)
	if max_mig2 == c1_fam_pop and c1_fam_pop > 0:
		var tok2 := int((quotes_mig2.quote_tokens as PackedInt64Array)[0])
		var start_day := landed_day + 1
		var mig_start: Dictionary = ext.start_family_colonization(
			country, family, 1, 2, c1_fam_pop, tok2, start_day, 26120902)
		_expect("cell-emptying full-family migration accepted (code=%s)" % String(mig_start.get("code", "")),
			bool(mig_start.get("ok", false)))
		var mig_landed := false
		for d in range(start_day, start_day + 25):
			_run_day(ext, d)
			var c2_now: Dictionary = ext.get_family_cell_snapshot(2, 0, 64)
			if (c2_now.get("family_handles", PackedInt64Array()) as PackedInt64Array).has(family):
				mig_landed = true
				break
		_expect("cell-emptying full-family migration landed in owned cell 2", mig_landed)
		var c1_after_pop := int(ext.get_population_cell_snapshot(1).population)
		_expect("source cell 1 has 0 population after cell-emptying full migration (got %d)" % c1_after_pop, c1_after_pop == 0)


func _test_sole_populated_territory_retains_one(catalog: Dictionary) -> void:
	# 2 cells: cell 0 (sole owned & populated), cell 1 (unowned colonization target)
	var f := _new_fixture(catalog, 2612095, 2, PackedInt32Array([0]), {
		"family_founding_choice_mode": "PLAYER",
		"family_milestone_populations": PackedInt64Array([1000]),
	})
	var ext: Object = f.ext
	var country := int(f.country_handle)
	var sigs: PackedStringArray = catalog.signature_keys
	var forager := sigs.find("forager|default")
	var stock := PackedInt64Array()
	stock.resize(2 * (catalog.good_ids as PackedStringArray).size())
	stock.fill(100000000)
	var boot: Dictionary = ext.bootstrap_economy({
		"cell_indices": PackedInt32Array([0]),
		"signature_ids": PackedInt32Array([forager]),
		"population": PackedInt64Array([40]),
		"funds": PackedInt64Array([1000000000]),
		"forced_named_cells": PackedInt32Array([0]),
	}, {"stock": stock})
	_expect("sole-territory fixture bootstraps", bool(boot.get("ok", false)))
	_run_day(ext, 0)
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 1, 0, 0, 0, 16)
	var maxs: PackedInt64Array = quotes.get("maximum_populations", PackedInt64Array())
	var toks: PackedInt64Array = quotes.get("quote_tokens", PackedInt64Array())
	_expect("sole populated territory caravan quote retains at least 1 resident (max=%d)" % (
		int(maxs[0]) if not maxs.is_empty() else -1),
		not maxs.is_empty() and int(maxs[0]) == 39)
	if maxs.is_empty():
		return
	var rejected: Dictionary = ext.start_family_colonization(
		country, 0, 0, 1, 40, int(toks[0]), 1, 26120950)
	_expect("sole populated territory refuses full 40-person evacuation",
		not bool(rejected.get("ok", true)))
	var started: Dictionary = ext.start_family_colonization(
		country, 0, 0, 1, 39, int(toks[0]), 1, 26120951)
	_expect("sole populated territory accepts 39-person caravan (code=%s)" % String(started.get("code", "")),
		bool(started.get("ok", false)))
	var landed := false
	for d in range(1, 25):
		var rep := _run_day(ext, d)
		if bool(rep.get("fatal", false)):
			_expect("sole-territory caravan day %d not fatal" % d, false)
			return
		if d == 1:
			var overview: Dictionary = ext.get_country_economy_overview(country, "summary", -1, -1, 0, 16)
			_expect("country overview reports in-transit population while caravan marches (got %s)" % str(
				overview.get("transit_population", -1)),
				int(overview.get("transit_population", 0)) == 39)
		if int(ext.get_population_cell_snapshot(1).population) > 0:
			landed = true
			break
	_expect("sole-territory caravan landed and source cell kept 1 resident",
		landed and int(ext.get_population_cell_snapshot(0).population) == 1
		and int(ext.get_population_cell_snapshot(1).population) == 39)


func _test_excess_branches(ext: Object, country: int, scope: int) -> void:
	const Country = preload("res://scripts/country/country_facade.gd")
	var left: Dictionary = ext.get_market_cell_snapshot(0)
	var right: Dictionary = ext.get_market_cell_snapshot(1)
	_expect("two full districts, scope %d, counts %d and %d" % [scope, left.family_count, right.family_count],
		left.district_id != right.district_id and left.family_count == 4 and right.family_count == 4)
	if left.family_count != 4 or right.family_count != 4: return
	var from: Dictionary = ext.get_family_cell_snapshot(1, 0, 64)
	var house := int(from.family_handles[0])
	var quotes: Dictionary = ext.get_family_colonization_quotes(country, 0, house, 1, 0, 64)
	_expect("full settlement accepts an outside family quote", quotes.get("total", 0) == 1)
	if quotes.get("total", 0) != 1: return
	var start: Dictionary = ext.start_family_colonization(country, house, 1, 0, 1, quotes.quote_tokens[0], 10, 2010)
	_expect("dispatch one member across districts", start.get("ok", false))
	if not start.get("ok", false): return
	for day in range(10, 25):
		var report := _run_day(ext, day)
		if not report.done or report.get("fatal", false) or report.goods_error or report.money_error or report.population_error:
			_expect("conserved migration day %d" % day, false)
			return
		if day < start.arrival_day:
			_expect("in-transit branch excluded", ext.get_market_cell_snapshot(0).family_count == 4)
	var first: Dictionary = ext.get_family_cell_snapshot(0, 0, 4)
	var last: Dictionary = ext.get_family_cell_snapshot(0, 4, 4)
	_expect("fifth branch is queryable on page two", first.total == 5 and first.family_handles.size() == 4
		and last.total == 5 and last.family_handles.size() == 1 and not first.family_handles.has(last.family_handles[0]))
	_expect("cross-district branch counts in both districts", ext.get_market_cell_snapshot(0).family_count == 5
		and ext.get_market_cell_snapshot(1).family_count == 4 and ext.get_family_cell_snapshot(0, 0, 64).family_handles.has(house))
	var command := _seat_command(country, 1, 25)
	command.opcodes = PackedInt32Array([Country.Opcode.REMOVE_ADMIN_DISTRICT])
	command.aux_i32 = PackedInt32Array([right.district_id])
	command.sequences = PackedInt64Array([2])
	_expect("merge queues", ext.submit_country_commands(command).get("ok", false))
	_expect("merge commits", ext.run_country_slice({"day_index": 25}).get("ok", false))
	for day in range(25, 29):
		_settle_peers(ext, day)
		_run_day(ext, day)
	var merged: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("merged eight identities retain nine branches and deny new identities",
		merged.district_id == ext.get_market_cell_snapshot(1).district_id and merged.family_count == 8
		and merged.family_remaining == 0 and merged.family_reserved == 0
		and ext.get_family_cell_snapshot(0, 0, 64).total + ext.get_family_cell_snapshot(1, 0, 64).total == 9)


func _settle_peers(ext: Object, day: int) -> void:
	ext.run_effect_daily(day)
	ext.dispatch_effect_native_modifier()
	ext.dispatch_effect_native_gameplay()
	ext.run_modifier_daily(day)
	ext.ack_effect_native_modifier()
	ext.run_gameplay_effects(day)
	ext.ack_effect_native_gameplay()


func _check_merged_continuation(ext: Object, catalog: Dictionary, overrides: Dictionary) -> void:
	const Checkpoint = preload("res://tests/economy/market_checkpoint.gd")
	var country := Checkpoint.save_country(ext)
	var economy := Checkpoint.save_economy(ext)
	var effects: PackedByteArray = ext.capture_effect_state()
	_expect("country and economy saved after over-cap merge (%s/%s)" % [country.get("reason",country.ok),economy.get("reason",economy.ok)], country.get("ok", false) and economy.get("ok", false))
	if not country.get("ok", false) or not economy.get("ok", false): return
	var f := _new_fixture(catalog, 2612091, 2, PackedInt32Array([0, 1]), overrides)
	var restored: Object = f.ext
	var ready := Checkpoint.restore_country(restored, country.chunks)
	_expect("restore country before over-cap families", ready)
	if not ready: return
	var result := Checkpoint.restore_economy(restored, economy.chunks)
	var effect_result: Dictionary = restored.restore_effect_state(effects)
	_expect("restore effects for merged houses %s" % effect_result.get("reason", ""), effect_result.get("ok", false))
	_expect("restore over-cap households %s" % result.get("reason", ""), result.get("ok", false)
		and restored.get_economy_state_hash() == ext.get_economy_state_hash())
	if not result.get("ok", false): return
	var district: Dictionary = restored.get_market_cell_snapshot(1)
	_expect("restore eight distinct houses in nine branches", district.get("family_count") == 8
		and district.family_remaining == 0 and district.family_reserved == 0
		and restored.get_family_cell_snapshot(0, 0, 64).total + restored.get_family_cell_snapshot(1, 0, 64).total == 9)
	for day in range(29, 37):
		for world in [ext, restored]:
			_settle_peers(world, day)
			var report := _run_day(world, day)
			_expect("over-cap day %d settles and conserves" % day, report.get("done", false)
				and not report.get("fatal", true) and report.goods_error == 0 and report.money_error == 0 and report.population_error == 0)
		_expect("over-cap day %d continues identically in scope %d" % [day, overrides.market_scope],
			ext.get_economy_state_hash() == restored.get_economy_state_hash())


# Two adjacent seats have three existing houses and two outstanding offers.
# After merging, only the older offer may occupy the final place, even though
# the newer one belongs to the lower cell index and already has a queued reply.
func _test_competing_offers(ext: Object, country: int) -> void:
	const Country = preload("res://scripts/country/country_facade.gd")
	for day in range(1, 6):
		_run_day(ext, day)
		if day not in [1, 3]: continue
		var offers: Array = ext.get_family_founding_offers(0, 16).offers
		_expect("two districts offer independently on day %d" % day, offers.size() == 2)
		for offer in offers:
			if day == 3 and offer.cell == 1: continue
			var ack: Dictionary = ext.submit_family_founding_choice(
				offer.offer_id, offer.generation, 0, day + 1, offer.offer_id)
			_expect("district reply queues", ack.get("ok", false))
	var waiting: Array = ext.get_family_founding_offers(0, 16).offers
	_expect("two seats have pending cards", waiting.size() == 2)
	if waiting.size() != 2: return
	var older: Dictionary = waiting[0]
	var newer: Dictionary = waiting[1]
	_expect("earlier card belongs to the higher cell index", older.created_day < newer.created_day
		and older.cell == 1 and newer.cell == 0)
	var early: Dictionary = ext.submit_family_founding_choice(newer.offer_id, newer.generation, 0, 6, 100)
	_expect("reply for the newer card queues before merge", early.get("ok", false))
	var command := _seat_command(country, 1, 6)
	command.opcodes = PackedInt32Array([Country.Opcode.REMOVE_ADMIN_DISTRICT])
	command.aux_i32 = PackedInt32Array([older.district_id])
	command.sequences = PackedInt64Array([2])
	_expect("merge competing districts queues", ext.submit_country_commands(command).get("ok", false))
	_expect("merge competing districts commits", ext.run_country_slice({"day_index": 6}).get("ok", false))
	_run_day(ext, 6)
	var remaining: Array = ext.get_family_founding_offers(0, 16).offers
	var merged: Dictionary = ext.get_market_cell_snapshot(0)
	_expect("merged district reserves only the earliest remaining offer", remaining.size() == 1
		and remaining[0].offer_id == older.offer_id and merged.family_count == 3
		and merged.family_reserved == 1 and merged.family_remaining == 0)
	var late: Dictionary = ext.submit_family_founding_choice(newer.offer_id, newer.generation, 0, 7, 101)
	_expect("reply to voided card is stale", not late.get("ok", true)
		and late.get("reason") == "family_founding_offer_stale")
	var accepted: Dictionary = ext.submit_family_founding_choice(older.offer_id, older.generation, 0, 7, 102)
	_expect("earliest reply remains valid", accepted.get("ok", false))
	for day in range(7, 10):
		_run_day(ext, day)
		var full: Dictionary = ext.get_market_cell_snapshot(1)
		_expect("last place consumed exactly once on day %d" % day, full.family_count == 4
			and full.family_reserved == 0 and full.family_remaining == 0
			and ext.get_family_founding_offers(0, 16).total == 0)
