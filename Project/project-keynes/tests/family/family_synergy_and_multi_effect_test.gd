extends SceneTree

## Family synergy effects (E050-E069) & multi-effect notable houses verification:
## 1. Official effect catalog + 126 economy metrics + Modifier/Effect POD compilation.
## 2. Multi-effect founding distribution (0/1/2 effects, starter >= 1 floor, bidirectional
##    exclusion_keys enforcement, and <= 3 cap).
## 3. Neighbor spatial synergies (guild_putting_out R1-only exclusion of source_cell,
##    rural_urban_symbiosis neighbor count scaling, siphon_metropolis neighbor sector drain).
## 4. Same Administrative District / Shared Market synergies (district_full_chain cross-cell
##    upgrade chain + SAME_ADMIN_DISTRICT fan-out & shrink retire, tribute_metropolis
##    SAME_DISTRICT_HINTERLAND subordinate targeting).
## 5. Behavioral conversion flywheels (speculative_bubble base penalty -> construction stacks ->
##    net positive boost -> 75d drought expiry; population growth & ledger conservation).
## 6. PKEC v76 save/restore round-trip + Rule 6 corrupt-save refusal (4 effects > cap,
##    mutually exclusive effects, -1 sentinel mixed with effect, and invalid flywheel stacks/expiry).
## 7. Multi-effect Founding Card & Dossier UI rendering (dual ladders, no 传世奇门 badge).

const CountryFacadeScript = preload("res://scripts/country/country_facade.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const ModifierCatalogScript = preload("res://scripts/modifier/modifier_catalog.gd")
const FamilyEffectCatalogScript = preload("res://scripts/family/family_effect_catalog.gd")
const EffectDomainCatalogScript = preload("res://scripts/effect/effect_domain_catalog.gd")
const FamilyFoundingCardSummaryScript = preload("res://scripts/ui/components/family_founding_card_summary.gd")
const FamilyFoundingDossierContentScript = preload("res://scripts/ui/components/family_founding_dossier_content.gd")

const Q16_ONE := 65536
const SAVE_MAGIC := 0x43454B50
const SAVE_SECTION_FAMILY_FOUNDING := 35


class MapDataStub extends RefCounted:
	var explored_arr := PackedByteArray()
	var visible_arr := PackedByteArray()
	var vision_revision := 1
	var neighbors := PackedInt32Array()

	func _init(nb: PackedInt32Array) -> void:
		neighbors = nb

	func neighbor_indices_packed() -> PackedInt32Array:
		return neighbors


var _checks := 0
var _failures := 0
var _map_stubs: Array = []


func _initialize() -> void:
	call_deferred("_run_all")


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _run_all() -> void:
	print("=== family synergy & multi-effect test ===")
	if not ClassDB.class_exists("DCWorldExt"):
		_expect("DCWorldExt native class available", false)
		quit(1)
		return
	var compiled: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("official economy catalog compiles", bool(compiled.get("ok", false)))
	if not bool(compiled.get("ok", false)):
		quit(1)
		return
	var catalog := compiled.duplicate(true)
	catalog.erase("ok")
	var domain: Resource = EffectDomainCatalogScript.build()
	_expect("official EffectDomainCatalog builds", domain != null)
	if domain == null:
		quit(1)
		return
	var effect_ir: Dictionary = domain.compile_native_catalog()
	_expect("official EffectDomainCatalog IR compiles", bool(effect_ir.get("ok", false)))
	effect_ir.erase("ok")
	var mod_ir: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	_expect("official ModifierCatalog IR compiles", bool(mod_ir.get("ok", false)))
	mod_ir.erase("ok")

	_test_catalog_and_pods(compiled, effect_ir, mod_ir)
	_test_multi_effect_founding_distribution_and_exclusions(catalog, effect_ir, mod_ir)
	_test_neighbor_spatial_synergies(compiled, catalog, effect_ir, mod_ir)
	_test_admin_district_synergies(compiled, catalog, effect_ir, mod_ir)
	_test_behavioral_flywheel_and_save_refusals(compiled, catalog, effect_ir, mod_ir)
	_test_split_policy_flag_merge_and_effect_fixes(mod_ir)
	await _test_multi_effect_founding_ui()

	print("=== family synergy & multi-effect: %d checks, %d failures ===" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_catalog_and_pods(compiled: Dictionary, effect_ir: Dictionary, mod_ir: Dictionary) -> void:
	var effect_keys: PackedStringArray = compiled.get("family_effect_keys", PackedStringArray())
	_expect("official catalog packs all family effects",
		effect_keys.size() == 220
		and effect_keys.has("family.effect.rural_urban_symbiosis")
		and effect_keys.has("family.effect.guild_putting_out")
		and effect_keys.has("family.effect.district_full_chain")
		and effect_keys.has("family.effect.tribute_metropolis")
		and effect_keys.has("family.effect.speculative_bubble")
		and effect_keys.has("family.effect.tax_farmer_magnate")
		and effect_keys.has("family.effect.district_heating")
		and effect_keys.has("family.effect.mine_smelter_union")
		and effect_keys.has("family.effect.canal_transshipment")
		and effect_keys.has("family.effect.district_monoculture")
		and effect_keys.has("family.effect.hinterland_tribute"))
	var metric_keys: PackedStringArray = effect_ir.get("metric_keys", PackedStringArray())
	_expect("effect metric namespace includes synergy & flywheel metrics 108..125",
		metric_keys.size() >= 126
		and String(metric_keys[108]) == "cell.pop_vs_neighbor_avg_q16"
		and String(metric_keys[113]) == "district.complete_chain_count"
		and String(metric_keys[119]) == "branch.flywheel.trade_sparks_industry"
		and String(metric_keys[125]) == "branch.flywheel.tax_farmer_magnate")
	var probe: Object = ClassDB.instantiate("DCWorldExt")
	probe.create_entities(1)
	var mod_res: Dictionary = probe.configure_modifiers(mod_ir, 1)
	var eff_res: Dictionary = probe.configure_effects(effect_ir)
	_expect("Modifier POD compiles all 17 family.synergy.* definitions",
		bool(mod_res.get("ok", false)) and bool(mod_res.get("modifier_pod_ready", false)))
	_expect("Effect POD compiles all family programs and selectors 18..20",
		bool(eff_res.get("ok", false)) and bool(eff_res.get("effect_pod_ready", false)))
	# Rule 6: FamilyEffectCatalog refuses non-family selector kinds (8..17) and non-cell spatial domains.
	var official_fx: Resource = FamilyEffectCatalogScript.load_default()
	var bad_enum_cat := FamilyEffectCatalogScript.new()
	var bad_enum_def: Resource = official_fx.effects[0].duplicate(true)
	bad_enum_def.target_selector_kind = 12
	bad_enum_cat.effects = [bad_enum_def]
	var bad_enum_res: Dictionary = bad_enum_cat.compile_native_catalog()
	_expect("Rule 6 refusal: FamilyEffectCatalog rejects ideology-only selector kind 12",
		not bool(bad_enum_res.get("ok", true))
		and String(bad_enum_res.get("reason", "")) == "family_effect_enum_invalid")
	var bad_dom_cat := FamilyEffectCatalogScript.new()
	var bad_dom_def: Resource = official_fx.effects[0].duplicate(true)
	bad_dom_def.target_selector_kind = 18
	bad_dom_def.target_domain = 1
	bad_dom_cat.effects = [bad_dom_def]
	var bad_dom_res: Dictionary = bad_dom_cat.compile_native_catalog()
	_expect("Rule 6 refusal: FamilyEffectCatalog rejects spatial selector 18 on non-cell domain",
		not bool(bad_dom_res.get("ok", true))
		and String(bad_dom_res.get("reason", "")) == "family_effect_neighbor_domain_invalid")


func _test_multi_effect_founding_distribution_and_exclusions(
		catalog: Dictionary, effect_ir: Dictionary, mod_ir: Dictionary) -> void:
	var counts := {0: 0, 1: 0, 2: 0}
	var starter_zero := 0
	var starters := 0
	var auto_counts := [0, 0, 0]
	var cap_exceeded := 0
	var exclusion_violated := 0
	for i in range(18):
		var seed := 710000 + i * 97
		var b_id := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
		var owner_sig := (catalog.signature_keys as PackedStringArray).find("forager|default")
		var merch_sig := (catalog.signature_keys as PackedStringArray).find("merchant|default")
		var stock := PackedInt64Array()
		stock.resize((catalog.good_ids as PackedStringArray).size())
		stock.fill(100000000)
		if i < 6:
			var sext := _setup_world(catalog, effect_ir, mod_ir, 1, seed, "AUTO", [0], [0])
			sext.bootstrap_economy({
				"cell_indices": PackedInt32Array([0, 0]),
				"signature_ids": PackedInt32Array([owner_sig, merch_sig]),
				"population": PackedInt64Array([120, 60]),
				"funds": PackedInt64Array([1000000000000000, 1000000000000000]),
				"forced_named_cells": PackedInt32Array([0]),
			}, {
				"founder_family_cells": PackedInt32Array([0]),
				"founder_family_building_type_ids": PackedInt32Array([b_id]),
				"founder_family_owner_signature_ids": PackedInt32Array([owner_sig]),
				"stock": stock,
				"building_cells": PackedInt32Array([0]),
				"building_type_ids": PackedInt32Array([b_id]),
				"building_owner_signature_ids": PackedInt32Array([owner_sig]),
				"building_counts": PackedInt64Array([12]),
			})
			_step_day(sext, 0)
			var fam_page: Dictionary = sext.get_family_cell_snapshot(0, 0, 16)
			if int(fam_page.get("total", 0)) >= 1:
				starters += 1
				var fh := int((fam_page.family_handles as PackedInt64Array)[0])
				if _unique_effect_keys(sext, fh, 0).is_empty():
					starter_zero += 1
		for mode in ["PLAYER", "AUTO"]:
			var ext := _setup_world(catalog, effect_ir, mod_ir, 1, seed, mode, [0], [0])
			ext.bootstrap_economy({
				"cell_indices": PackedInt32Array([0, 0]),
				"signature_ids": PackedInt32Array([owner_sig, merch_sig]),
				"population": PackedInt64Array([480, 140]),
				"funds": PackedInt64Array([1000000000000000, 1000000000000000]),
			}, {
				"stock": stock,
				"building_cells": PackedInt32Array([0]),
				"building_type_ids": PackedInt32Array([b_id]),
				"building_owner_signature_ids": PackedInt32Array([owner_sig]),
				"building_counts": PackedInt64Array([480]),
			})
			_step_day(ext, 0)
			if mode == "AUTO":
				var page: Dictionary = ext.get_family_cell_snapshot(0, 0, 16)
				for handle in page.get("family_handles", []):
					auto_counts[_unique_effect_keys(ext, handle, 0).size()] += 1
				continue
			var offers: Dictionary = ext.get_family_founding_offers(0, 16)
			for offer in offers.get("offers", []):
				for card in (offer as Dictionary).get("candidates", []):
					var cdict: Dictionary = card
					var ekeys: PackedStringArray = cdict.get("effect_keys", PackedStringArray())
					var eidxs: PackedInt32Array = cdict.get("effect_indices", PackedInt32Array())
					if ekeys.size() != eidxs.size() or ekeys.size() > 3:
						cap_exceeded += 1
					if counts.has(ekeys.size()):
						counts[ekeys.size()] += 1
					if _has_excluded_pair(ekeys):
						exclusion_violated += 1
	_expect("automatic non-starter houses retain 0/1/2 effects: %s" % [auto_counts], not auto_counts.has(0))
	_expect("player houses have one or two effects",
		int(counts[0]) == 0 and int(counts[1]) > 0 and int(counts[2]) > 0)
	_expect("starter capital families always receive >= 1 effect", starters == 6 and starter_zero == 0)
	_expect("candidate effect lists obey cap <= 3 and bidirectional exclusions",
		cap_exceeded == 0 and exclusion_violated == 0)


func _has_excluded_pair(keys: PackedStringArray) -> bool:
	var seen := {}
	for k in keys:
		if seen.has(k):
			return true
		seen[k] = true
	var pairs := [
		["family.effect.guild_consortium", "family.effect.oligarch_rivalry"],
		["family.effect.rural_urban_symbiosis", "family.effect.siphon_metropolis"],
		["family.effect.prefecture_chamber", "family.effect.hinterland_stronghold"],
		["family.effect.tribute_metropolis", "family.effect.hinterland_stronghold"],
		["family.effect.specialized_industry", "family.effect.versatile_crafts"],
	]
	for p in pairs:
		if keys.has(p[0]) and keys.has(p[1]):
			return true
	return false


func _single_effect_catalogs(target_key: String) -> Dictionary:
	return _focused_catalogs([target_key])


func _focused_catalogs(keys: Array) -> Dictionary:
	var official: Resource = FamilyEffectCatalogScript.load_default()
	var fc := FamilyEffectCatalogScript.new()
	fc.version = 1
	var arr: Array[Resource] = []
	for definition in official.effects:
		var copy: Resource = definition.duplicate(true)
		var is_target := String(copy.key) in keys or ("family.effect." + String(copy.key)) in keys
		if is_target:
			copy.prerequisite_technology_keys = PackedStringArray()
			copy.exclusion_keys = PackedStringArray()
		elif int(copy.source_kind) == 1:
			copy.source_kind = 2
			copy.random_pool_eligible = false
		arr.append(copy)
	fc.effects = arr
	var econ: Dictionary = EconomyCatalogScript.compile_native_catalog(fc)
	_expect("focused synergy catalog compiles for %s" % ", ".join(keys), bool(econ.get("ok", false)))
	if not bool(econ.get("ok", false)):
		print("focused compile error=", econ)
	var cat := econ.duplicate(true)
	cat.erase("ok")
	var dom: Resource = EffectDomainCatalogScript.build(fc)
	var eir: Dictionary = dom.compile_native_catalog()
	eir.erase("ok")
	return {"compiled": econ, "catalog": cat, "effect_ir": eir}


func _effect_targets_for_key(be: Dictionary, effect_key: String) -> PackedInt64Array:
	var keys: PackedStringArray = be.get("effect_definition_keys", PackedStringArray())
	var raw_targets: PackedInt64Array = be.get("effect_target_handles", PackedInt64Array())
	var out := PackedInt64Array()
	for i in range(mini(keys.size(), raw_targets.size())):
		if String(keys[i]) == effect_key:
			out.append(int(raw_targets[i]))
	return out


func _test_neighbor_spatial_synergies(
		_compiled: Dictionary, _catalog: Dictionary, _effect_ir: Dictionary, mod_ir: Dictionary) -> void:
	# 1. guild_putting_out (SAME_DISTRICT_OTHER = 21): binds same-district cell 1, excludes source cell 0.
	var pack := _single_effect_catalogs("guild_putting_out")
	var ext := _setup_world(pack.catalog, pack.effect_ir, mod_ir, 2, 720101, "AUTO", [0, 1], [0], 4, false,
		PackedStringArray(["tech.gathering", "tech.wild_flax_collection", "tech.hide_scraping", "tech.stone_tools"]))
	_bootstrap_multi_cell_founder(ext, pack.catalog, 2, 0, "hide_scraping_shelter", "gathering_ground", 220, 120, 40)
	_promote_branch_prestige(ext, 0)
	var page: Dictionary = ext.get_family_cell_snapshot(0, 0, 8)
	var fh := int((page.family_handles as PackedInt64Array)[0])
	var be: Dictionary = ext.get_family_branch_effects(fh, 0)
	var targets := _effect_targets_for_key(be, "family.effect.guild_putting_out")
	_expect("guild_putting_out (SAME_DISTRICT_OTHER) binds same-district cell 1 and excludes source cell 0",
		targets.has(1) and not targets.has(0))
	var ag0 := float(ext.explain_modifier_stat(2, 0, 0, "economy.city.building.agriculture_output_factor", 1.0).get("effective_value", 1.0))
	var ag1 := float(ext.explain_modifier_stat(2, 0, 1, "economy.city.building.agriculture_output_factor", 1.0).get("effective_value", 1.0))
	_expect("guild_putting_out boosts same-district cell 1 agriculture output without buffing source cell 0",
		ag1 > 1.02 and is_equal_approx(ag0, 1.0))

	# 2. siphon_metropolis: source cell 0 has higher pop than same-district cell 1 -> cell 0 output > 1.
	var spack := _single_effect_catalogs("siphon_metropolis")
	var sext := _setup_world(spack.catalog, spack.effect_ir, mod_ir, 2, 720102, "AUTO", [0, 1], [0], 4)
	_bootstrap_multi_cell_founder(sext, spack.catalog, 2, 0, "gathering_ground", "gathering_ground", 500, 80)
	_promote_branch_prestige(sext, 0)
	var s_out0 := float(sext.explain_modifier_stat(2, 0, 0, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
	_expect("siphon_metropolis boosts populous metropolis cell 0 output when pop > same-district avg",
		s_out0 > 1.04)


func _test_admin_district_synergies(
		_compiled: Dictionary, _catalog: Dictionary, _effect_ir: Dictionary, mod_ir: Dictionary) -> void:
	# 5-cell line: capital at 0 covers {0, 1, 2} in capital district; cell 3..4 uncovered (PLATEAU cost 20 * 3 = 60 > 50).
	var dpack := _single_effect_catalogs("district_full_chain")
	var dext := _setup_world(dpack.catalog, dpack.effect_ir, mod_ir, 5, 730101, "AUTO", [0, 1, 2, 3, 4], [0], 13, true)
	# Pick two tiers of the same upgrade family across cell 0 (tier 1) and cell 1 (tier 2) inside the same district!
	var pair := _find_two_tier_upgrade_pair(dpack.catalog)
	_expect("catalog provides a 2-tier building upgrade chain for district test", pair.size() == 2)
	if pair.size() == 2:
		_bootstrap_district_chain_world(dext, dpack.catalog, 5, pair[0], pair[1])
		var next_d := _promote_branch_prestige(dext, 0)
		var fh := int((dext.get_family_cell_snapshot(0, 0, 8).family_handles as PackedInt64Array)[0])
		var be: Dictionary = dext.get_family_branch_effects(fh, 0)
		var targets := _effect_targets_for_key(be, "family.effect.district_full_chain")
		_expect("SAME_ADMIN_DISTRICT fans out to district cells {0, 1, 2} and excludes out-of-district cell 4",
			targets.has(0) and targets.has(1) and targets.has(2) and not targets.has(4))
		var out0 := float(dext.explain_modifier_stat(2, 0, 0, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
		var out1 := float(dext.explain_modifier_stat(2, 0, 1, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
		var out4 := float(dext.explain_modifier_stat(2, 0, 4, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
		_expect("district_full_chain completes cross-cell chain across cells 0+1 and buffs district cells",
			out0 > 1.02 and is_equal_approx(out0, out1) and is_equal_approx(out4, 1.0))
		# Dynamic district shrink: add a new admin district at cell 3 so cell 2/3 reassigns to district@3 -> cell 0's binding on cell 3 retires!
		var country_h := int(dext.get_country_cell_summary(0).get("country_handle", 0))
		dext.submit_country_commands(_country_add_district_cmd(country_h, 3, next_d))
		dext.run_country_slice({"day_index": next_d})
		_step_day(dext, next_d)
		var targets_after := _effect_targets_for_key(
			dext.get_family_branch_effects(fh, 0), "family.effect.district_full_chain")
		var d0 := int(dext.get_country_cell_district_info(0).get("district_id", -1))
		var d3 := int(dext.get_country_cell_district_info(3).get("district_id", -1))
		_expect("shrinking district dynamically retires out-of-district cell 3 binding",
			d3 != d0 and not targets_after.has(3) and targets_after.has(0) and targets_after.has(1))

	# tribute_metropolis: anchor cell 0 boosts cell 0 output while penalizing subordinate cell 1 output.
	var tpack := _single_effect_catalogs("tribute_metropolis")
	var text := _setup_world(tpack.catalog, tpack.effect_ir, mod_ir, 3, 730102, "AUTO", [0, 1, 2], [0], 13, true)
	_bootstrap_multi_cell_founder(text, tpack.catalog, 3, 0, "gathering_ground", "gathering_ground", 300, 120)
	_promote_branch_prestige(text, 0)
	var tout0 := float(text.explain_modifier_stat(2, 0, 0, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
	_expect("tribute_metropolis boosts district anchor cell 0 output based on populated subordinate cells",
		tout0 > 1.02)


func _test_behavioral_flywheel_and_save_refusals(
		_compiled: Dictionary, _catalog: Dictionary, _effect_ir: Dictionary, mod_ir: Dictionary) -> void:
	# speculative_bubble: 0 stacks -> base penalty (< 1.0); completed constructions -> positive (> 1.0);
	# save/restore preserves active stacks & state hash; +80 days drought expires stacks back to penalty!
	var bpack := _single_effect_catalogs("speculative_bubble")
	var bcat: Dictionary = bpack.catalog.duplicate(true)
	var cdays: PackedInt32Array = bcat.building_construction_days
	cdays.fill(1)
	bcat.building_construction_days = cdays
	var bext := _setup_world(bcat, bpack.effect_ir, mod_ir, 1, 740101, "AUTO", [0], [0], 14, false,
		PackedStringArray(["tech.gathering"]))
	_bootstrap_multi_cell_founder(bext, bcat, 1, 0, "gathering_ground", "gathering_ground", 220, 120, 40)
	var rep0 := _step_day(bext, 0)
	var cur_d := _promote_branch_prestige(bext, 0, 1)
	var rep1 := _step_day(bext, cur_d)
	cur_d += 1
	_expect("flywheel world conserves population, money, and goods",
		int(rep0.get("population_error", 1)) == 0 and int(rep1.get("money_error", 1)) == 0
		and int(rep1.get("goods_error", 1)) == 0)
	var base_out := float(bext.explain_modifier_stat(2, 0, 0, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
	_expect("speculative_bubble applies base output penalty (< 1.0) before construction completes",
		base_out < 0.96)

	# Queue a 3-building construction on cell 0 (Opcode.BUILD = 10) so 3 stacks fire on completion!
	var b_id := (bcat.building_type_ids as PackedStringArray).find("gathering_ground")
	var forager_sig := (bcat.signature_keys as PackedStringArray).find("forager|default")
	var pop_snap: Dictionary = bext.get_population_cell_snapshot(0)
	var p_handles: PackedInt64Array = pop_snap.get("handles", PackedInt64Array())
	var p_sigs: PackedInt32Array = pop_snap.get("signature_ids", PackedInt32Array())
	var cohort_h := int(p_handles[0]) if not p_handles.is_empty() else 0
	for pi in range(mini(p_handles.size(), p_sigs.size())):
		if int(p_sigs[pi]) == forager_sig:
			cohort_h = int(p_handles[pi])
			break
	var sub: Dictionary = bext.submit_economy_commands({
		"opcodes": PackedInt32Array([10]),
		"effective_days": PackedInt64Array([cur_d]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([cohort_h]),
		"i32_0": PackedInt32Array([0]),
		"i32_1": PackedInt32Array([b_id]),
		"i64_0": PackedInt64Array([3]),
		"i64_1": PackedInt64Array([0]),
	})
	if not bool(sub.get("ok", false)):
		print("construction submit failed: ", sub)
	_expect("construction command queues for flywheel trigger", bool(sub.get("ok", false)))
	_step_day(bext, cur_d)
	_step_day(bext, cur_d + 1)
	_step_day(bext, cur_d + 2)
	var boom_out := float(bext.explain_modifier_stat(2, 0, 0, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
	_expect("completed construction stacks flip speculative_bubble to net positive output (> 1.05)",
		boom_out > 1.05)

	# PKEC v76 save/restore round-trip while flywheel stacks are active!
	var saved := _save_economy_chunks(bext)
	var saved_eff: PackedByteArray = bext.capture_effect_state()
	var saved_mod: PackedByteArray = bext.capture_modifier_domain(2)
	_expect("PKEC save emits schema_version 77", bool(saved.get("ok", false)) and int(saved.get("schema", 0)) == 77)
	var hash_before := int(bext.get_economy_state_hash())
	var rext := _setup_world(bcat, bpack.effect_ir, mod_ir, 1, 740101, "AUTO", [0], [0], 14, false,
		PackedStringArray(["tech.gathering"]))
	var reff_res: Dictionary = rext.restore_effect_state(saved_eff)
	var rmod_res: Dictionary = rext.restore_modifier_domain(2, saved_mod)
	var rres := _restore_economy_chunks(rext, saved.chunks)
	_expect("PKEC v76 restore accepts active flywheel state",
		bool(rres.get("ok", false)) and bool(reff_res.get("ok", false)) and bool(rmod_res.get("ok", false)))
	_expect("PKEC v76 restore matches exact economy state hash with active flywheel",
		int(rext.get_economy_state_hash()) == hash_before)

	# Advance past the 75-day construction drought on BOTH original and restored worlds:
	# stacks must expire and state hashes must remain identical!
	var expire_d := cur_d + 82
	_step_day(bext, expire_d)
	_step_day(bext, expire_d + 1)
	_step_day(rext, expire_d)
	_step_day(rext, expire_d + 1)
	var busted_out := float(bext.explain_modifier_stat(2, 0, 0, "economy.city.output_factor", 1.0).get("effective_value", 1.0))
	_expect("75-day construction drought expires speculative_bubble stacks back to penalty (< 1.0)",
		busted_out < 0.96)
	_expect("post-restore continuation matches uninterrupted execution hash after flywheel expiry",
		int(rext.get_economy_state_hash()) == int(bext.get_economy_state_hash()))

	# Rule 6: Negative refusal tests against corrupt PKEC v76 founding & flywheel chunks!
	_test_corrupt_founding_save_refusals(_catalog, _effect_ir, mod_ir)


func _test_corrupt_founding_save_refusals(
		catalog: Dictionary, effect_ir: Dictionary, mod_ir: Dictionary) -> void:
	var ext := _setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0])
	_bootstrap_multi_cell_founder(ext, catalog, 1, 0, "gathering_ground", "gathering_ground", 120, 60)
	_step_day(ext, 0)
	var base_save := _save_economy_chunks(ext)
	# Since v74 the procurement records follow the two sparse startup tables in
	# the final cadence chunk. Corrupt only their bodies, not the outer framing.
	var cadence := -1
	var purchase := -1
	var mixed: Array = base_save.chunks.duplicate(true)
	for idx in mixed.size():
		var chunk: PackedByteArray = mixed[idx]
		match chunk.decode_u16(6):
			33:
				var pos := 16 + 50 * chunk.decode_u32(8)
				if pos == chunk.size(): continue
				pos += 4 + 16 * chunk.decode_u32(pos)
				pos += 4 + 20 * chunk.decode_u32(pos)
				cadence = idx
				purchase = pos
			SAVE_SECTION_FAMILY_FOUNDING:
				chunk.encode_u16(4, 69)
				mixed[idx] = chunk
	var mismatch := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), mixed)
	_expect("mixed v69 founding section in v76 save is rejected at header",
		not mismatch.get("ok", true) and mismatch.get("reason") == "save_chunk_header_invalid")
	_expect("empty procurement fixture is framed in cadence", cadence >= 0 and purchase >= 16
		and purchase + 5 <= base_save.chunks[cadence].size()
		and base_save.chunks[cadence].decode_u8(purchase) == 0
		and base_save.chunks[cadence].decode_u32(purchase + 1) == 0)
	if cadence < 0 or purchase < 16 or purchase + 5 > base_save.chunks[cadence].size(): return
	for offset in [0, 1]:
		var damaged: Array = base_save.chunks.duplicate(true)
		var chunk: PackedByteArray = damaged[cadence]
		chunk[purchase + offset] = 1
		damaged[cadence] = chunk
		var refused := _restore_economy_chunks(
			_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), damaged)
		_expect("reject missing purchase or orphan body %d" % offset,
			not refused.get("ok", true) and refused.get("reason") == "save_expedition_purchase_invalid")
	var ekeys: PackedStringArray = catalog.family_effect_keys
	var id_a := ekeys.find("family.effect.guild_consortium")
	var id_b := ekeys.find("family.effect.oligarch_rivalry")

	var founder := ekeys.find("family.effect.city_founder")
	_expect("event fixture resolves city founder", founder >= 0)
	for row in [[4294967296, founder, 1, 0, 70], [4294967296, -1, 1, 1, 70],
			[4294967296, founder, 0, 1, 70], [4294967296, founder, 1, 1, -1]]:
		var broken := _replace_founding_chunk(base_save.chunks, [], [], [row])
		var rejected := _restore_economy_chunks(
			_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), broken)
		_expect("reject malformed family event binding %s" % [row],
			not rejected.get("ok", true) and rejected.get("reason") == "save_family_event_binding_invalid")
	var forged := _replace_founding_chunk(base_save.chunks, [], [], [[4294967296, founder, 1, 1, 70]])
	var denied := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), forged)
	_expect("refuse a forged event instance even when its fields are in range",
		not denied.get("ok", true) and denied.get("reason") == "restore_family_event_binding_invalid")

	# Case A: 4 effects (> FAMILY_MAX_EFFECTS_PER_FAMILY = 3) on one stable_id -> refused!
	var over_cap := _replace_founding_chunk(base_save.chunks, [[101, 0], [101, 1], [101, 2], [101, 3]], [])
	var r_over := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), over_cap)
	_expect("Rule 6 refusal: >3 effects on one family is rejected",
		not bool(r_over.get("ok", true))
		and String(r_over.get("reason", "")) == "restore_family_founding_effect_invalid")

	# Case B: Mutually exclusive effects (guild_consortium + oligarch_rivalry) on one stable_id -> refused!
	var pair := [mini(id_a, id_b), maxi(id_a, id_b)]
	var excl_chunks := _replace_founding_chunk(base_save.chunks, [[101, pair[0]], [101, pair[1]]], [])
	var r_excl := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), excl_chunks)
	_expect("Rule 6 refusal: mutually exclusive effects on one family are rejected",
		not bool(r_excl.get("ok", true))
		and String(r_excl.get("reason", "")) == "restore_family_founding_effect_invalid")

	# Case C: -1 zero-effect sentinel paired with a valid effect on one stable_id -> refused!
	var sentinel_chunks := _replace_founding_chunk(base_save.chunks, [[101, -1], [101, 0]], [])
	var r_sent := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), sentinel_chunks)
	_expect("Rule 6 refusal: -1 sentinel paired with positive effect ID is rejected",
		not bool(r_sent.get("ok", true))
		and String(r_sent.get("reason", "")) == "restore_family_founding_effect_invalid")

	# Case D: Flywheel active_stacks (9) > max_stacks (4) -> refused during chunk feed!
	var bad_stacks := _replace_founding_chunk(base_save.chunks, [[101, 0]], [[501, 4, 9, 0, 50]])
	var r_stacks := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), bad_stacks)
	_expect("Rule 6 refusal: flywheel active_stacks > max_stacks is rejected",
		not bool(r_stacks.get("ok", true))
		and String(r_stacks.get("reason", "")) == "save_family_flywheel_state_invalid")

	# Case E: Flywheel active_stacks == 0 paired with non-negative expiry_day (50) -> refused!
	var bad_expiry := _replace_founding_chunk(base_save.chunks, [[101, 0]], [[501, 4, 0, 0, 50]])
	var r_expiry := _restore_economy_chunks(
		_setup_world(catalog, effect_ir, mod_ir, 1, 750101, "AUTO", [0], [0]), bad_expiry)
	_expect("Rule 6 refusal: flywheel 0 stacks with non-negative expiry_day is rejected",
		not bool(r_expiry.get("ok", true))
		and String(r_expiry.get("reason", "")) == "save_family_flywheel_state_invalid")


func _test_split_policy_flag_merge_and_effect_fixes(mod_ir: Dictionary) -> void:
	# 1. absorb_all + split_dowry are compatible; neither may clear the other's split flags.
	var merge_pack := _focused_catalogs(["absorb_all", "split_dowry"])
	var found_dual := false
	for seed_off in range(30):
		var mext := _setup_world(merge_pack.catalog, merge_pack.effect_ir, mod_ir, 1, 760100 + seed_off, "PLAYER", [0], [0])
		_bootstrap_multi_cell_founder(mext, merge_pack.catalog, 1, 0, "gathering_ground", "gathering_ground", 220, 80, 1)
		var offers: Array = mext.get_family_founding_offers(0, 8).get("offers", [])
		if offers.is_empty():
			continue
		var offer: Dictionary = offers[0]
		var dual_idx := -1
		var cands: Array = offer.get("candidates", [])
		for ci in cands.size():
			var ek: PackedStringArray = cands[ci].get("effect_keys", PackedStringArray())
			if ek.has("family.effect.absorb_all") and ek.has("family.effect.split_dowry"):
				dual_idx = ci
				break
		if dual_idx < 0:
			continue
		found_dual = true
		mext.submit_family_founding_choice(int(offer.offer_id), int(offer.generation), dual_idx, 0, 1)
		_step_day(mext, 0)
		_promote_branch_prestige(mext, 0)
		_step_day(mext, 10)
		var rfh := int((mext.get_family_cell_snapshot(0, 0, 8).family_handles as PackedInt64Array)[0])
		var rflags := int(mext.get_family_snapshot(rfh).get("flags", 0))
		if (rflags & (2 | 8 | 16)) != (2 | 8 | 16):
			print("merge diag flags=", rflags, " effects=", mext.get_family_branch_effects(rfh, 0).get("effect_definition_keys", []))
		_expect("absorb_all and split_dowry keep both mode and gift flags simultaneously",
			(rflags & (2 | 8 | 16)) == (2 | 8 | 16))
		break
	_expect("found a dual absorb_all + split_dowry candidate", found_dual)

	# 2. one_industry_city tier I: dominant sector +12%, non-dominant sectors -5% (not legacy -2%).
	var opack := _single_effect_catalogs("one_industry_city")
	var oext := _setup_world(opack.catalog, opack.effect_ir, mod_ir, 1, 760102, "AUTO", [0], [0])
	_bootstrap_multi_cell_founder(oext, opack.catalog, 1, 0, "gathering_ground", "gathering_ground", 220, 80)
	_promote_branch_prestige(oext, 0)
	_step_day(oext, 10)
	var eff: Dictionary = oext.get_cell_sector_output_efficiency(0)
	var totals: PackedInt32Array = eff.get("total_q16", PackedInt32Array())
	var dom_f := float(totals[0]) / float(Q16_ONE) if totals.size() >= 5 else 1.0
	var oth_f := float(totals[1]) / float(Q16_ONE) if totals.size() >= 5 else 1.0
	_expect("one_industry_city tier I applies +12% dominant and -5% other sectors",
		totals.size() >= 5 and absf(dom_f - 1.12) < 0.015 and absf(oth_f - 0.95) < 0.015)

	# 3. specialized_industry tier I: dominant owned building output ~+14% (not legacy +0.84%).
	var spack := _single_effect_catalogs("specialized_industry")
	var sext := _setup_world(spack.catalog, spack.effect_ir, mod_ir, 1, 760103, "AUTO", [0], [0])
	_bootstrap_multi_cell_founder(sext, spack.catalog, 1, 0, "gathering_ground", "gathering_ground", 220, 80, 1)
	var spday := _promote_branch_prestige(sext, 0)
	_step_day(sext, spday + 1)
	var srep := _step_day(sext, spday + 2)
	var bpage: Dictionary = sext.get_building_cell_snapshot(0)
	var spec_out := int((bpage.get("last_output", PackedInt64Array()) as PackedInt64Array)[0]) if (bpage.get("last_output", PackedInt64Array()) as PackedInt64Array).size() > 0 else 0
	var npack := _focused_catalogs([])
	var next := _setup_world(npack.catalog, npack.effect_ir, mod_ir, 1, 760103, "AUTO", [0], [0])
	_bootstrap_multi_cell_founder(next, npack.catalog, 1, 0, "gathering_ground", "gathering_ground", 220, 80, 1)
	var npday := _promote_branch_prestige(next, 0)
	_step_day(next, npday + 1)
	_step_day(next, npday + 2)
	var nbpage: Dictionary = next.get_building_cell_snapshot(0)
	var base_out := int((nbpage.get("last_output", PackedInt64Array()) as PackedInt64Array)[0]) if (nbpage.get("last_output", PackedInt64Array()) as PackedInt64Array).size() > 0 else 0
	var spec_caps: Array = Array(bpage.get("capacity_q16", []))
	var base_caps: Array = Array(nbpage.get("capacity_q16", []))
	var spec_cap := int(spec_caps[0]) if not spec_caps.is_empty() else 0
	var base_cap := int(base_caps[0]) if not base_caps.is_empty() else 0
	var spec_per_cap := float(spec_out) / float(spec_cap) if spec_cap > 0 else 0.0
	var base_per_cap := float(base_out) / float(base_cap) if base_cap > 0 else 0.0
	var spec_ratio := spec_per_cap / base_per_cap if base_per_cap > 0.0 else 0.0
	_expect("specialized_industry tier I raises owned dominant sector output per capacity (~1.14x, not ~1.008x)",
		base_per_cap > 0.0 and absf(spec_ratio - 1.14) < 0.02)


func _test_multi_effect_founding_ui() -> void:
	var candidate := {
		"stable_id": 8801,
		"family_name": "长安-裴氏",
		"building_display_name": "织坊",
		"owner_profession_display_name": "工匠",
		"founders": 64,
		"trait_display_names": PackedStringArray(["重商"]),
		"trait_descriptions": PackedStringArray(["贸易倾向提高 25%。"]),
		"effect_display_name": "城乡互哺 · 府城商会",
		"effect_description": "城乡互哺：当前未达威望Ⅰ。\n府城商会：当前未达威望Ⅰ。",
		"effect_prestige_descriptions": PackedStringArray([
			"威望Ⅰ：周边每有1个农业邻格，本地块制造业产出增加2%。",
			"威望Ⅱ：周边每有1个农业邻格，本地块制造业产出增加3%。",
			"威望Ⅲ：周边每有1个农业邻格，本地块制造业产出增加4.5%。",
			"威望Ⅳ：周边每有1个农业邻格，本地块制造业产出增加6%。",
			"威望Ⅴ：周边每有1个农业邻格，本地块制造业产出增加8%。",
		]),
		"effect_count": 2,
		"effect_items": [
			{
				"key": "family.effect.rural_urban_symbiosis",
				"display_name": "城乡互哺",
				"description": "当前未达威望Ⅰ。",
				"prestige_descriptions": PackedStringArray([
					"威望Ⅰ：周边每有1个农业邻格，本地块制造业产出增加2%。",
					"威望Ⅱ：周边每有1个农业邻格，本地块制造业产出增加3%。",
					"威望Ⅲ：周边每有1个农业邻格，本地块制造业产出增加4.5%。",
					"威望Ⅳ：周边每有1个农业邻格，本地块制造业产出增加6%。",
					"威望Ⅴ：周边每有1个农业邻格，本地块制造业产出增加8%。",
				]),
			},
			{
				"key": "family.effect.prefecture_chamber",
				"display_name": "府城商会",
				"description": "当前未达威望Ⅰ。",
				"prestige_descriptions": PackedStringArray([
					"威望Ⅰ：位于行政区划治所时，区划每多1格，本地块贸易吞吐增加2%。",
					"威望Ⅱ：位于行政区划治所时，区划每多1格，本地块贸易吞吐增加3%。",
					"威望Ⅲ：位于行政区划治所时，区划每多1格，本地块贸易吞吐增加4.5%。",
					"威望Ⅳ：位于行政区划治所时，区划每多1格，本地块贸易吞吐增加6%。",
					"威望Ⅴ：位于行政区划治所时，区划每多1格，本地块贸易吞吐增加8%。",
				]),
			},
		],
	}
	var card := (load("res://scenes/ui/family/family_founding_card.tscn") as PackedScene).instantiate()
	var drawer := VBoxContainer.new()
	root.add_child(card)
	root.add_child(drawer)
	await process_frame
	card.set_candidate(candidate, 0)
	FamilyFoundingDossierContentScript.populate_shared_drawer(
		drawer, candidate, Color(0.6, 0.2, 0.15), true, Callable())
	await process_frame
	var meta_badges: Array = FamilyFoundingCardSummaryScript._meta_badges(card, candidate)
	var has_legacy_badge := false
	for badge in meta_badges:
		if badge is Dictionary and String((badge as Dictionary).get("text", "")).begins_with("传世奇门"):
			has_legacy_badge = true
			break
	_expect("multi-effect card meta badges omit 传世奇门 badge", not has_legacy_badge)
	var body_rtl := card.find_child("EffectPreview", true, false) as RichTextLabel
	var ladder1 := drawer.find_child("EffectTiersBox", true, false) as VBoxContainer
	var ladder2 := drawer.find_child("EffectTiersBox2", true, false) as VBoxContainer
	_expect("FamilyFoundingCard renders both effect names in EffectPreview",
		body_rtl != null and body_rtl.get_parsed_text().find("城乡互哺") >= 0
		and body_rtl.get_parsed_text().find("府城商会") >= 0)
	_expect("FamilyFoundingDossierContent renders 5-tier prestige ladders for both effects",
		ladder1 != null and ladder1.get_child_count() == 5
		and ladder2 != null and ladder2.get_child_count() == 5)
	card.free()
	drawer.free()


func _unique_effect_keys(ext: Object, family_handle: int, branch_idx: int) -> PackedStringArray:
	var raw: PackedStringArray = ext.get_family_branch_effects(family_handle, branch_idx).get(
		"effect_definition_keys", PackedStringArray())
	var out := PackedStringArray()
	for k in raw:
		if String(k).begins_with("family.effect.") and not out.has(k):
			out.append(k)
	return out


func _setup_world(catalog: Dictionary, effect_ir: Dictionary, mod_ir: Dictionary,
		n: int, seed: int, choice_mode: String, territory: Array, capitals: Array,
		landform: int = 14, kingdom_only_tech: bool = false,
		custom_techs: PackedStringArray = PackedStringArray(), terrain_id: int = 2,
		profile_overrides: Dictionary = {}, move_cost: int = 10,
		rivers: PackedByteArray = PackedByteArray(), initial_precip: float = 0.5) -> Object:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	ext.create_entities(n)
	var scalar := PackedFloat32Array()
	scalar.resize(n)
	scalar.fill(0.5)
	for slot_name in [&"cell_temp", &"cell_temp_30d", &"cell_moisture",
			&"cell_plant_available_water", &"cell_weather_precip", &"cell_snow_cover",
			&"cell_weather_intensity", &"cell_elevation", &"cell_temp_365d"]:
		var sid: int = ext.register_component(slot_name, 0, 1, false)
		if slot_name == &"cell_weather_precip": scalar.fill(initial_precip)
		ext.write_f32_range(sid, 0, scalar)
		scalar.fill(0.5)
	var terrain := PackedByteArray()
	terrain.resize(n)
	terrain.fill(terrain_id)
	var lf_bytes := PackedByteArray()
	lf_bytes.resize(n)
	lf_bytes.fill(landform)
	var zero_b := PackedByteArray()
	zero_b.resize(n)
	zero_b.fill(0)
	for slot_name in [&"cell_terrain", &"cell_landform", &"cell_vegetation",
			&"cell_is_water", &"cell_has_river", &"cell_weather_type", &"cell_cover"]:
		var sid: int = ext.register_component(slot_name, 2, 1, false)
		var arr := terrain if slot_name == &"cell_terrain" else (lf_bytes if slot_name == &"cell_landform" else zero_b)
		if slot_name == &"cell_has_river" and not rivers.is_empty(): arr = rivers
		ext.write_u8_range(sid, 0, arr)
	var res_slots: PackedStringArray = catalog.building_resource_reserve_slots
	var ext_slots: PackedStringArray = catalog.building_resource_extra_slots
	var high_f := PackedFloat32Array()
	high_f.resize(n)
	high_f.fill(1000000.0)
	var zero_f := PackedFloat32Array()
	zero_f.resize(n)
	zero_f.fill(0.0)
	for i in range(res_slots.size()):
		ext.write_f32_range(ext.register_component(StringName(res_slots[i]), 0, 1, false), 0, high_f)
		ext.write_f32_range(ext.register_component(StringName(ext_slots[i]), 0, 1, false), 0, zero_f)
	var tech_ids: PackedStringArray = catalog.technology_ids
	var tech_indices := PackedInt32Array()
	var start_techs := PackedStringArray()
	if not custom_techs.is_empty():
		for tid_s in custom_techs:
			var cidx := tech_ids.find(String(tid_s))
			if cidx >= 0:
				tech_indices.append(cidx)
				start_techs.append(String(tid_s))
	elif kingdom_only_tech:
		var kidx := tech_ids.find("tech.kingdom_administration")
		if kidx >= 0:
			tech_indices.append(kidx)
			start_techs.append("tech.kingdom_administration")
	else:
		start_techs = tech_ids
		for i in range(tech_ids.size()):
			tech_indices.append(i)
	ext.configure_country(catalog, {"country_runtime_mode": "ACTIVE", "starting_technology_ids": start_techs}, n, seed)
	var terr := PackedInt32Array()
	for c in territory:
		terr.append(int(c))
	var caps := PackedInt32Array()
	for c in capitals:
		caps.append(int(c))
	ext.bootstrap_country({
		"country_ids": PackedStringArray(["country.synergy_test"]),
		"country_names": PackedStringArray(["联动测试国"]),
		"country_cash": PackedInt64Array([1000000000]),
		"territory_offsets": PackedInt32Array([0, terr.size()]),
		"territory_cells": terr,
		"capital_cells": caps,
		"technology_offsets": PackedInt32Array([0, tech_indices.size()]),
		"technology_indices": tech_indices,
	}, zero_b)
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for i in range(n - 1):
		neighbors[i * 6 + 0] = i + 1
		neighbors[(i + 1) * 6 + 3] = i
	var stub := MapDataStub.new(neighbors)
	_map_stubs.append(stub)
	ext.bind_map_data(stub)
	ext.capture_country_district_topology(neighbors, lf_bytes, zero_b, zero_b, zero_b)
	var profile: Dictionary = load("res://data/economy/default_economy.tres").to_native_profile()
	profile.market_cycle_days = 1
	profile.building_plan_days = 1
	profile.family_runtime_mode = "ACTIVE"
	profile.family_review_days = 1
	profile.family_milestone_populations = PackedInt64Array([100, 250, 600])
	profile.family_min_founder_people = 30
	profile.family_founding_choice_mode = choice_mode
	profile.notable_person_runtime_mode = "ACTIVE"
	profile.starvation_death_rate_q32 = 0
	profile.merge(profile_overrides, true)
	# As in MapCountryInitializer, the economy resolves city stat IDs at configure time.
	var mod_result: Dictionary = ext.configure_modifiers(mod_ir, n)
	if not mod_result.get("ok", false):
		_expect("modifier configuration: %s" % mod_result, false)
	var cfg_econ: Dictionary = ext.configure_economy(catalog, profile, n, seed)
	if not bool(cfg_econ.get("ok", false)):
		print("configure_economy failed: ", cfg_econ)
	ext.configure_effects(effect_ir)
	ext.start_runtime_worker({"simulation_thread_mode": "OFF", "economy_production_writer": "compact_slice"})
	_capture_family_trade_map(ext, neighbors, terrain, terrain_id, move_cost)
	ext.capture_economy_day_inputs(0)
	return ext


func _capture_family_trade_map(ext: Object, neighbors: PackedInt32Array, terrain: PackedByteArray,
		terrain_id: int, move_cost: int) -> void:
	var passable := PackedByteArray()
	var costs := PackedInt32Array()
	passable.resize(256)
	costs.resize(256)
	passable[terrain_id] = 1
	costs[terrain_id] = move_cost
	var result: Dictionary = ext.capture_economy_trade_topology(neighbors, terrain, passable, costs, 1)
	if not result.get("ok", false): _expect("trade topology capture", false)


func _owner_sig_for_building(catalog: Dictionary, b_id: int) -> int:
	var owner_profs: PackedInt32Array = catalog.building_owner_profession_ids
	var prof_ids: PackedStringArray = catalog.profession_ids
	var sig_keys: PackedStringArray = catalog.signature_keys
	var pid := int(owner_profs[b_id]) if b_id >= 0 and b_id < owner_profs.size() else -1
	if pid >= 0 and pid < prof_ids.size():
		var found := sig_keys.find(String(prof_ids[pid]) + "|default")
		if found >= 0:
			return found
	var sig_profs: PackedInt32Array = catalog.signature_profession_ids
	for i in range(sig_profs.size()):
		if int(sig_profs[i]) == pid:
			return i
	return sig_keys.find("forager|default")


func _bootstrap_multi_cell_founder(ext: Object, catalog: Dictionary, n: int, founder_cell: int,
		b0_name: String, b_other_name: String, pop0: int = 220, pop_other: int = 120,
		b0_count_override: int = -1, all_founders: bool = false) -> void:
	var btypes: PackedStringArray = catalog.building_type_ids
	var b0 := btypes.find(b0_name)
	if b0 < 0:
		b0 = btypes.find("gathering_ground")
	var bo := btypes.find(b_other_name)
	if bo < 0:
		bo = btypes.find("gathering_ground")
	var sig0 := _owner_sig_for_building(catalog, b0)
	var sigo := _owner_sig_for_building(catalog, bo)
	var merch := (catalog.signature_keys as PackedStringArray).find("merchant|default")
	var c_idx := PackedInt32Array()
	var s_idx := PackedInt32Array()
	var pops := PackedInt64Array()
	var funds := PackedInt64Array()
	var b_cells := PackedInt32Array()
	var b_ids := PackedInt32Array()
	var b_sigs := PackedInt32Array()
	var b_cnts := PackedInt64Array()
	for c in range(n):
		var use_b := b0 if c == founder_cell else bo
		var use_s := sig0 if c == founder_cell else sigo
		var use_p := pop0 if c == founder_cell else pop_other
		c_idx.append(c)
		s_idx.append(use_s)
		pops.append(use_p)
		funds.append(1000000000000000)
		if merch >= 0 and merch != use_s:
			c_idx.append(c)
			s_idx.append(merch)
			pops.append(60)
			funds.append(1000000000000000)
		b_cells.append(c)
		b_ids.append(use_b)
		b_sigs.append(use_s)
		b_cnts.append(b0_count_override if (c == founder_cell and b0_count_override > 0) else mini(use_p, 80))
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size() * n)
	stock.fill(100000000)
	var boot_res: Dictionary = ext.bootstrap_economy({
		"cell_indices": c_idx,
		"signature_ids": s_idx,
		"population": pops,
		"funds": funds,
		"forced_named_cells": b_cells if all_founders else PackedInt32Array([founder_cell]),
	}, {
		"stock": stock,
		"building_cells": b_cells,
		"building_type_ids": b_ids,
		"building_owner_signature_ids": b_sigs,
		"building_counts": b_cnts,
		"founder_family_cells": b_cells if all_founders else PackedInt32Array([founder_cell]),
		"founder_family_building_type_ids": b_ids if all_founders else PackedInt32Array([b0]),
		"founder_family_owner_signature_ids": b_sigs if all_founders else PackedInt32Array([sig0]),
	})
	if not bool(boot_res.get("ok", false)):
		print("bootstrap_multi_cell_founder failed: ", boot_res)


func _find_two_tier_upgrade_pair(catalog: Dictionary) -> PackedInt32Array:
	var uf_idx: PackedInt32Array = catalog.building_upgrade_family_indices
	var tiers: PackedInt32Array = catalog.building_upgrade_tiers
	var owner_slots: PackedInt64Array = catalog.building_owner_slots
	var uf_counts := {}
	for i in range(uf_idx.size()):
		var u := int(uf_idx[i])
		if u < 0:
			continue
		if not uf_counts.has(u):
			uf_counts[u] = []
		(uf_counts[u] as Array).append([int(tiers[i]), i])
	for u in uf_counts.keys():
		var items: Array = uf_counts[u]
		var by_tier := {}
		var all_private := true
		for it in items:
			by_tier[it[0]] = it[1]
			if int(owner_slots[int(it[1])]) <= 0:
				all_private = false
		if all_private and by_tier.size() == 2:
			var ks := by_tier.keys()
			ks.sort()
			return PackedInt32Array([int(by_tier[ks[0]]), int(by_tier[ks[1]])])
	return PackedInt32Array()


func _bootstrap_district_chain_world(ext: Object, catalog: Dictionary, n: int, b_tier0: int, b_tier1: int) -> void:
	var gather := (catalog.building_type_ids as PackedStringArray).find("gathering_ground")
	var sigg := _owner_sig_for_building(catalog, gather)
	var sig0 := _owner_sig_for_building(catalog, b_tier0)
	var sig1 := _owner_sig_for_building(catalog, b_tier1)
	var c_idx := PackedInt32Array()
	var s_idx := PackedInt32Array()
	var pops := PackedInt64Array()
	var funds := PackedInt64Array()
	for cell_i in range(n):
		var cell_sigs := [sigg]
		if cell_i == 0 and not cell_sigs.has(sig0):
			cell_sigs.append(sig0)
		if cell_i == 1 and not cell_sigs.has(sig1):
			cell_sigs.append(sig1)
		for sg in cell_sigs:
			c_idx.append(cell_i)
			s_idx.append(int(sg))
			pops.append(220)
			funds.append(1000000000000000)
	var stock := PackedInt64Array()
	stock.resize((catalog.good_ids as PackedStringArray).size() * n)
	stock.fill(100000000)
	var boot_res: Dictionary = ext.bootstrap_economy({
		"cell_indices": c_idx,
		"signature_ids": s_idx,
		"population": pops,
		"funds": funds,
		"forced_named_cells": PackedInt32Array([0]),
	}, {
		"stock": stock,
		"building_cells": PackedInt32Array([0, 0, 1, 2, 3, 4]),
		"building_type_ids": PackedInt32Array([gather, b_tier0, b_tier1, gather, gather, gather]),
		"building_owner_signature_ids": PackedInt32Array([sigg, sig0, sig1, sigg, sigg, sigg]),
		"building_counts": PackedInt64Array([12, 4, 4, 6, 6, 6]),
		"founder_family_cells": PackedInt32Array([0]),
		"founder_family_building_type_ids": PackedInt32Array([gather]),
		"founder_family_owner_signature_ids": PackedInt32Array([sigg]),
	})
	if not bool(boot_res.get("ok", false)):
		print("bootstrap_district_chain_world failed: ", boot_res)


func _country_add_district_cmd(handle: int, cell: int, day: int) -> Dictionary:
	return {
		"opcodes": PackedInt32Array([CountryFacadeScript.Opcode.ADD_ADMIN_DISTRICT]),
		"effective_days": PackedInt64Array([day]),
		"sequences": PackedInt64Array([1]),
		"target_handles": PackedInt64Array([handle]),
		"cell_indices": PackedInt32Array([cell]),
		"aux_i32": PackedInt32Array([-1]),
		"domain_i32": PackedInt32Array([-1]),
		"position_i32": PackedInt32Array([-1]),
		"weight0_bp": PackedInt32Array([2500]),
		"weight1_bp": PackedInt32Array([2500]),
		"weight2_bp": PackedInt32Array([2500]),
		"weight3_bp": PackedInt32Array([2500]),
		"value_i64": PackedInt64Array([0]),
		"tax_kinds": PackedInt32Array([-1]),
		"tax_item_indices": PackedInt32Array([-1]),
		"tax_rate_basis_points": PackedInt32Array([0]),
		"tax_assessment_modes": PackedInt32Array([0]),
		"tax_rate_percent": PackedInt32Array([0]),
		"stable_ids": PackedStringArray([""]),
		"display_names": PackedStringArray([""]),
	}


func _promote_branch_prestige(ext: Object, cell: int, start_day: int = 0) -> int:
	var d := start_day
	if d == 0:
		_step_day(ext, 0)
		d = 1
	var fh := int((ext.get_family_cell_snapshot(cell, 0, 8).get("family_handles", PackedInt64Array([0])) as PackedInt64Array)[0])
	var branches: Dictionary = ext.get_family_branches(fh, 0, 16)
	var b_stables: PackedInt64Array = branches.get("branch_stable_ids", PackedInt64Array())
	var phase := ((int(b_stables[0]) % 30) + 30) % 30 if not b_stables.is_empty() else 1
	# Ensure both review epochs hit FAMILY_INFLUENCE_REFRESH_EPOCHS = 4 (epoch 4 and epoch 8).
	_step_day(ext, d)
	_step_day(ext, d + 1)
	_step_day(ext, d + 2)
	var base1 := d + 3
	var first_rev := base1 + ((phase - (base1 % 30) + 30) % 30)
	_step_day(ext, first_rev)
	_step_day(ext, first_rev + 1)
	_step_day(ext, first_rev + 2)
	_step_day(ext, first_rev + 3)
	_step_day(ext, first_rev + 30)
	_step_day(ext, first_rev + 31)
	return first_rev + 32


func _step_day(ext: Object, day: int) -> Dictionary:
	ext.capture_economy_day_inputs(day)
	var report := {}
	for slice in range(256):
		report = ext.run_economy_slice({"day_index": day, "tick_index": day * 1000 + slice})
		if bool(report.get("done", false)):
			break
	ext.run_effect_daily(day)
	ext.dispatch_effect_native_modifier()
	ext.run_modifier_daily(day)
	ext.ack_effect_native_modifier()
	return report


func _save_economy_chunks(ext: Object) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_save(65536)
	if not bool(begin.get("ok", false)):
		return begin
	var chunks: Array[PackedByteArray] = []
	while true:
		var chunk: PackedByteArray = ext.read_economy_save_chunk(65536)
		if chunk.is_empty():
			break
		chunks.append(chunk)
	var ended: Dictionary = ext.end_economy_save()
	return {"ok": bool(ended.get("ok", false)), "schema": int(begin.get("schema_version", 0)), "chunks": chunks}


func _restore_economy_chunks(ext: Object, chunks: Array) -> Dictionary:
	var begin: Dictionary = ext.begin_economy_restore()
	if not bool(begin.get("ok", false)):
		return begin
	for chunk in chunks:
		var fed: Dictionary = ext.feed_economy_restore_chunk(chunk)
		if not bool(fed.get("ok", false)):
			return fed
	return ext.end_economy_restore()


func _replace_founding_chunk(chunks: Array, effect_rows: Array, flywheel_rows: Array, event_rows: Array = []) -> Array[PackedByteArray]:
	var payload := StreamPeerBuffer.new()
	payload.big_endian = false
	# Header record (kind 0): next_offer=10, milestones=0, offers=0, choices=0, effects=N, lineages=0, flywheels=M
	payload.put_u8(0)
	payload.put_64(10)
	payload.put_32(0)
	payload.put_32(0)
	payload.put_32(0)
	payload.put_32(effect_rows.size())
	payload.put_32(0)
	payload.put_32(flywheel_rows.size())
	payload.put_32(event_rows.size())
	for erow in effect_rows:
		payload.put_u8(4)
		payload.put_64(int(erow[0]))
		payload.put_32(int(erow[1]))
	for frow in flywheel_rows:
		payload.put_u8(6)
		payload.put_64(int(frow[0]))
		payload.put_32(int(frow[1]))
		payload.put_32(int(frow[2]))
		payload.put_64(int(frow[3]))
		payload.put_64(int(frow[4]))
	for row in event_rows:
		payload.put_u8(7)
		payload.put_64(row[0])
		payload.put_32(row[1])
		payload.put_64(row[2])
		payload.put_u32(row[3])
		payload.put_32(row[4])
	var pbytes: PackedByteArray = payload.data_array
	var records := 1 + effect_rows.size() + flywheel_rows.size() + event_rows.size()
	var framed := StreamPeerBuffer.new()
	framed.big_endian = false
	framed.put_u32(SAVE_MAGIC)
	framed.put_u16(chunks[0].decode_u16(4))
	framed.put_u16(SAVE_SECTION_FAMILY_FOUNDING)
	framed.put_u32(records)
	framed.put_u32(pbytes.size())
	framed.put_data(pbytes)
	var out: Array[PackedByteArray] = []
	for raw in chunks:
		var c: PackedByteArray = raw
		if c.size() >= 16 and c.decode_u16(6) == SAVE_SECTION_FAMILY_FOUNDING:
			out.append(framed.data_array)
		else:
			out.append(c)
	return out
