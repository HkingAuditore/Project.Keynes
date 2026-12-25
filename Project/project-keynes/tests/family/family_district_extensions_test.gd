extends "res://tests/family/family_synergy_and_multi_effect_test.gd"
## Focused end-to-end verification for the 5 extended administrative-district
## family effects: district_heating, mine_smelter_union, canal_transshipment,
## district_monoculture, and hinterland_tribute.

func _run_all() -> void:
	print("=== family district extensions test ===")
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	mods.erase("ok")

	# 1. district_heating: cold weather -> SAME_ADMIN_DISTRICT fans out home_energy cut to {0, 1}.
	var hpack := _single_effect_catalogs("district_heating")
	var hext := _setup_world(hpack.catalog, hpack.effect_ir, mods, 2, 810001, "AUTO", [0, 1], [0], 4)
	var temp_slot: int = hext.register_component(&"cell_temp", 0, 1, false)
	hext.write_f32_range(temp_slot, 0, PackedFloat32Array([0.2, 0.2]))
	_bootstrap_multi_cell_founder(hext, hpack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 120, 40)
	_promote_branch_prestige(hext, 0)
	var h_fh := int((hext.get_family_cell_snapshot(0, 0, 8).family_handles as PackedInt64Array)[0])
	var h_targets := _effect_targets_for_key(hext.get_family_branch_effects(h_fh, 0), "family.effect.district_heating")
	_expect("district_heating fans out across district {0, 1}", h_targets.has(0) and h_targets.has(1))
	var he0 := float(hext.explain_modifier_stat(2, 0, 0, "economy.city.need.home_energy.consumption_factor", 1.0).get("effective_value", 1.0))
	var he1 := float(hext.explain_modifier_stat(2, 0, 1, "economy.city.need.home_energy.consumption_factor", 1.0).get("effective_value", 1.0))
	_expect("district_heating reduces home_energy consumption across district in cold weather", he0 < 0.95 and he1 < 0.95)

	# 2. mine_smelter_union: extractive pillar on cell 1 + manufacturing pillar on cell 0 -> input_factor cut on {0, 1}.
	var mpack := _single_effect_catalogs("mine_smelter_union")
	var mext := _setup_world(mpack.catalog, mpack.effect_ir, mods, 2, 810002, "AUTO", [0, 1], [0], 4)
	_bootstrap_multi_cell_founder(mext, mpack.catalog, 2, 0, "hide_scraping_shelter", "stone_collector", 220, 220, 40)
	_promote_branch_prestige(mext, 0)
	var mi0 := float(mext.explain_modifier_stat(2, 0, 0, "economy.city.production_input_factor", 1.0).get("effective_value", 1.0))
	var mi1 := float(mext.explain_modifier_stat(2, 0, 1, "economy.city.production_input_factor", 1.0).get("effective_value", 1.0))
	_expect("mine_smelter_union reduces production_input_factor across district", mi0 < 0.98 and mi1 < 0.98)

	# 3. canal_transshipment: 3 river cells in district -> trade_output_factor boosted on all 3 cells.
	var cpack := _single_effect_catalogs("canal_transshipment")
	var cext := _setup_world(cpack.catalog, cpack.effect_ir, mods, 3, 810003, "AUTO", [0, 1, 2], [0], 4, false,
		PackedStringArray(), 2, {}, 10, PackedByteArray([1, 1, 1]))
	_bootstrap_multi_cell_founder(cext, cpack.catalog, 3, 0, "gathering_ground", "gathering_ground", 220, 120, 40)
	_promote_branch_prestige(cext, 0)
	var ct0 := float(cext.explain_modifier_stat(2, 0, 0, "economy.city.trade_output_factor", 1.0).get("effective_value", 1.0))
	var ct2 := float(cext.explain_modifier_stat(2, 0, 2, "economy.city.trade_output_factor", 1.0).get("effective_value", 1.0))
	_expect("canal_transshipment boosts trade_output_factor across 3 waterway district cells", ct0 > 1.10 and ct2 > 1.10)

	# 4. district_monoculture: 2 populated cells both agriculture -> bound and mutually exclusive with guild_consortium.
	var opack := _single_effect_catalogs("district_monoculture")
	var oext := _setup_world(opack.catalog, opack.effect_ir, mods, 2, 810004, "AUTO", [0, 1], [0], 4)
	_bootstrap_multi_cell_founder(oext, opack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 120, 40)
	_promote_branch_prestige(oext, 0)
	var o_fh := int((oext.get_family_cell_snapshot(0, 0, 8).family_handles as PackedInt64Array)[0])
	var o_be: Dictionary = oext.get_family_branch_effects(o_fh, 0)
	_expect("district_monoculture binds cleanly on monoculture district",
		o_be.effect_definition_keys.has("family.effect.district_monoculture"))

	# 5. hinterland_tribute: anchor cell 0 has 0 of two resources that subordinate cell 1 has -> boosts anchor manufacturing.
	var tpack := _single_effect_catalogs("hinterland_tribute")
	var text := _setup_world(tpack.catalog, tpack.effect_ir, mods, 2, 810005, "AUTO", [0, 1], [0], 4)
	var res_slots: PackedStringArray = tpack.catalog.building_resource_reserve_slots
	if res_slots.size() >= 2:
		for r_idx in 2:
			var rsid: int = text.register_component(StringName(res_slots[r_idx]), 0, 1, false)
			text.write_f32_range(rsid, 0, PackedFloat32Array([0.0, 1000000.0]))
	_bootstrap_multi_cell_founder(text, tpack.catalog, 2, 0, "gathering_ground", "gathering_ground", 220, 120, 40)
	_promote_branch_prestige(text, 0)
	var tm0 := float(text.explain_modifier_stat(2, 0, 0, "economy.city.building.manufacturing_output_factor", 1.0).get("effective_value", 1.0))
	var tm1 := float(text.explain_modifier_stat(2, 0, 1, "economy.city.building.manufacturing_output_factor", 1.0).get("effective_value", 1.0))
	_expect("hinterland_tribute boosts anchor cell 0 manufacturing from complementary hinterland resources",
		tm0 > 1.05 and is_equal_approx(tm1, 1.0))

	print("=== family district extensions: %d checks, %d failures ===" % [_checks, _failures])
	quit(int(_failures > 0))
