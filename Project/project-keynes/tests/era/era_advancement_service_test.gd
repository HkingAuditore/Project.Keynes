extends "res://tests/technology/era_advancement_service_test.gd"

const CatalogScript = preload("res://scripts/era/era_advancement_catalog.gd")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")


func _check_catalog() -> void:
	super._check_catalog()
	_expect("one-cell agrarian thresholds", CatalogScript.population_threshold(1) == 75
		and CatalogScript.building_threshold(1) == 300)
	_expect("two-cell kingdom thresholds", CatalogScript.population_threshold(2, 2) == 238
		and CatalogScript.building_threshold(2, 2) == 650)
	var technology := TechnologyCatalogScript.compile_native_catalog()
	var economy := EconomyCatalogScript.compile_native_catalog()
	_expect("technology catalog compiles", bool(technology.get("ok", false)))
	_expect("economy catalog compiles", bool(economy.get("ok", false)))
	_check_authored_catalog(technology, economy)
	for command in [&"era.advance.start", &"era.advance.pause", &"era.advance.resume",
			&"procurement.set_policy"]:
		_expect("controller allowlists %s" % command, PlayerController.SUPPORTED_COMMANDS.has(command))
	_expect("milestones are detected for research rejection",
		PlayerController.is_milestone_technology(&"tech.agrarian_society")
		and not PlayerController.is_milestone_technology(&"tech.hunting"))


func _check_model(model: Dictionary) -> void:
	super._check_model(model)
	_check_snapshot_shape(model)


func _check_authored_catalog(technology: Dictionary, economy_catalog: Dictionary) -> void:
	var good_ids: PackedStringArray = economy_catalog.get("good_ids", PackedStringArray())
	for good_id in CatalogScript.all_good_ids():
		_expect("procurement good exists: %s" % good_id, good_ids.has(good_id))
	# The first advancement happens in the opening economy. A required good that
	# no one produces yet can never be bought, so the purchase would sit at
	# partial progress forever (flint did exactly that in a real session).
	const START_MARKET_GOODS := ["clothing", "meat", "gathered_plants", "logs"]
	for row in CatalogScript.procurement_goods(1):
		_expect("first advancement good is sold at game start: %s" % String(row.good_id),
			START_MARKET_GOODS.has(String(row.good_id)))
	for target in range(1, 11):
		_expect("era %d has rules" % target, CatalogScript.is_valid_target(target)
			and CatalogScript.population_threshold(target) > CatalogScript.population_threshold(target - 1)
			and CatalogScript.building_threshold(target) > CatalogScript.building_threshold(target - 1)
			and CatalogScript.trade_order_threshold(target) > CatalogScript.trade_order_threshold(target - 1)
			and not CatalogScript.procurement_goods(target).is_empty())
		var seen_candidates := {}
		var sig_count := 0
		var sup_count := 0
		var rows := CatalogScript.procurement_goods(target)
		_expect("era %d has at most 4 procurement slots" % target, rows.size() <= 4)
		for row in rows:
			var primary := String(row.good_id)
			var is_sig := bool(row.get("era_signature", false))
			if is_sig:
				sig_count += 1
			else:
				sup_count += 1
			_expect("era %d is_era_signature_slot matches row metadata for %s" % [target, primary],
				CatalogScript.is_era_signature_slot(target, primary) == is_sig)
			var cands := CatalogScript.candidate_good_ids_for(target, primary)
			_expect("era %d slot %s includes primary good in candidates" % [target, primary],
				not cands.is_empty() and cands.has(primary))
			for cand in cands:
				_expect("era %d candidate %s is unique across slots" % [target, cand],
					not seen_candidates.has(String(cand)))
				seen_candidates[String(cand)] = true
		if target >= 2:
			_expect("era %d defines dual-tier basket (>=2 era_signature, >=1 supporting)" % target,
				sig_count >= 2 and sup_count >= 1)
	_expect("high-era share gate is disabled so all eras use 4-choose-3 aggregate gates",
		CatalogScript.HIGH_ERA_SHARE_THRESHOLD_BP == 0
		and not CatalogScript.uses_high_era_share(1)
		and not CatalogScript.uses_high_era_share(3)
		and not CatalogScript.uses_high_era_share(10)
		and CatalogScript.min_qualifying_era(3) == 0)
	_expect("era-signature slots exclude early-era legacy substitutes",
		not CatalogScript.candidate_good_ids_for(2, "copper_tools").has("chipped_stone_tools")
		and not CatalogScript.candidate_good_ids_for(3, "wrought_iron").has("copper")
		and not CatalogScript.candidate_good_ids_for(3, "wrought_iron").has("copper_tools")
		and not CatalogScript.candidate_good_ids_for(7, "steel").has("wrought_iron")
		and not CatalogScript.candidate_good_ids_for(8, "refined_fuel").has("coal")
		and not CatalogScript.candidate_good_ids_for(8, "pharmaceuticals").has("soap")
		and not CatalogScript.candidate_good_ids_for(8, "electricity").has("electrical_equipment")
		and not CatalogScript.candidate_good_ids_for(10, "computers").has("industrial_machinery"))
	var era_tables := CatalogScript.compile_era_tables(technology, economy_catalog)
	var bldg_eras: PackedInt32Array = era_tables.get("building_type_eras", PackedInt32Array())
	var prof_eras: PackedInt32Array = era_tables.get("profession_eras", PackedInt32Array())
	var bldg_ids: PackedStringArray = economy_catalog.get("building_type_ids", PackedStringArray())
	var prof_ids: PackedStringArray = economy_catalog.get("profession_ids", PackedStringArray())
	var max_bldg_era := 0
	for e in bldg_eras:
		max_bldg_era = maxi(max_bldg_era, int(e))
	var max_prof_era := 0
	for e in prof_eras:
		max_prof_era = maxi(max_prof_era, int(e))
	var unemployed_idx := prof_ids.find("unemployed")
	_expect("era tables cover every building and profession with non-trivial eras",
		bldg_eras.size() == bldg_ids.size() and prof_eras.size() == prof_ids.size()
		and max_bldg_era >= 8 and max_prof_era >= 3
		and (unemployed_idx < 0 or prof_eras[unemployed_idx] == 0))
	var ids: PackedStringArray = technology.technology_ids
	var offsets: PackedInt32Array = technology.technology_modifier_term_offsets
	for era_index in range(11):
		var milestone := String(CatalogScript.milestone_id(era_index))
		var index := ids.find(milestone)
		_expect("milestone %s carries 2-5 buff terms" % milestone, index >= 0
			and offsets[index + 1] - offsets[index] >= 2 and offsets[index + 1] - offsets[index] <= 5)
		_expect("milestone %s summary is a promotion buff" % milestone,
			String(technology.technology_effect_summaries[index]).begins_with("时代晋升效果："))
		_expect("buff lines match terms for %s" % milestone,
			CatalogScript.milestone_buff_lines(StringName(milestone)).size()
			== offsets[index + 1] - offsets[index])


func _check_snapshot_shape(model: Dictionary) -> void:
	var keys := ["ok", "current_era_index", "current_era_name", "next_era_index",
		"next_era_name", "status", "conditions", "conditions_met", "conditions_required",
		"can_start", "territory_count", "frozen_territory_count", "costs", "progress",
		"buffs_preview", "budget"]
	var sorted_model: Array = model.keys()
	sorted_model.sort()
	keys.sort()
	_expect("snapshot has exactly the §5 keys", sorted_model == keys)
	_expect("conditions are tech/population/buildings/trade",
		(model.conditions as Array).size() == 4
		and String(model.conditions[0].key) == "tech"
		and String(model.conditions[3].key) == "trade")
	for row in model.conditions:
		var row_keys: Array = (row as Dictionary).keys()
		row_keys.erase("tooltip")   # optional explanatory tooltip (all rows)
		row_keys.erase("mandatory")  # tech row is always mandatory since v5
		row_keys.erase("mode")       # share-mode marker for target era >= 2
		row_keys.sort()
		_expect("condition row shape", row_keys == ["current", "key", "label", "met", "target", "text"])
	for row in model.costs:
		var cost_keys: Array = (row as Dictionary).keys()
		cost_keys.sort()
		_expect("cost row shape", cost_keys == ["era_signature", "good_id", "in_treasury", "name", "ratio", "required"])
	var budget_keys: Array = (model.budget as Dictionary).keys()
	budget_keys.sort()
	_expect("budget shape", budget_keys == ["colonization_daily",
		"colonization_share_bp", "era_daily", "era_share_bp", "national_daily",
		"research_share_bp", "treasury_share_bp"])
	_expect("buffs preview is PackedStringArray", model.buffs_preview is PackedStringArray)
	_expect("conditions_required is 3 (tech mandatory + 2 of 3 economy)",
		int(model.conditions_required) == 3)
