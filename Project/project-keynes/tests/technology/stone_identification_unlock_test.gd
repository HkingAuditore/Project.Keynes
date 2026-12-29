extends SceneTree

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const EffectTextScript = preload("res://scripts/ui/components/technology_effect_text.gd")
const ClosureAuditScript = preload(
	"res://tests/technology/technology_unlock_closure_audit_test.gd")
const CardScene := preload("res://scenes/ui/technology_detail_card.tscn")

var _checks := 0
var _failures := 0


func _init() -> void:
	_run()
	print("stone identification unlock test: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _tech_tags(catalog: Dictionary, key_tags: String, key_offsets: String,
		id_key: String, item_id: String) -> PackedStringArray:
	var ids: PackedStringArray = catalog[id_key]
	var index := ids.find(item_id)
	var out := PackedStringArray()
	if index < 0:
		return out
	var offsets: PackedInt32Array = catalog[key_offsets]
	var tags: PackedStringArray = catalog[key_tags]
	for edge in range(offsets[index], offsets[index + 1]):
		var tag := String(tags[edge])
		if tag.begins_with("tech."):
			out.append(tag)
	return out


func _run() -> void:
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	_expect("economy catalog compiles", bool(catalog.get("ok", false)))
	if not bool(catalog.get("ok", false)):
		return

	var quarry_techs := _tech_tags(catalog, "building_technology_tags",
		"building_technology_tag_offsets", "building_type_ids", "stone_collector")
	_expect("quarry direct technology is stone identification",
		quarry_techs == PackedStringArray(["tech.flint_identification"]))
	var quarry_required := _tech_tags(catalog, "building_required_technology_tags",
		"building_required_technology_tag_offsets", "building_type_ids", "stone_collector")
	_expect("quarry has no extra required technology gate", quarry_required.is_empty())

	var raw_stone_techs := _tech_tags(catalog, "good_technology_tags",
		"good_technology_tag_offsets", "good_ids", "raw_stone")
	_expect("raw_stone permit belongs to stone identification",
		raw_stone_techs.has("tech.flint_identification"))
	_expect("raw_stone permit is removed from stone knapping",
		not raw_stone_techs.has("tech.stone_knapping"))

	var ids: PackedStringArray = catalog.technology_ids
	var flint_index := ids.find("tech.flint_identification")
	var knapping_index := ids.find("tech.stone_knapping")
	_expect("knapping still requires stone identification", _has_hard_prerequisite(
		catalog, knapping_index, flint_index))

	var closure_failures: Array = ClosureAuditScript.audit(catalog)
	var quarry_closure_ok := true
	for failure_value in closure_failures:
		if String((failure_value as Dictionary).get("building", "")) == "stone_collector":
			quarry_closure_ok = false
	_expect("quarry production closure is self-contained at stone identification",
		quarry_closure_ok)

	_expect_runtime_availability()
	_check_copy_and_ui()


func _has_hard_prerequisite(catalog: Dictionary, index: int, target: int) -> bool:
	var offsets: PackedInt32Array = catalog.technology_prerequisite_offsets
	var prerequisites: PackedInt32Array = catalog.technology_prerequisites
	for edge in range(offsets[index], offsets[index + 1]):
		if int(prerequisites[edge]) == target:
			return true
	return false


func _expect_runtime_availability() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		_expect("native runtime available for building unlock check", false)
		return
	var catalog: Dictionary = EconomyCatalogScript.compile_native_catalog()
	var native: Dictionary = catalog.duplicate(true)
	native.erase("ok")
	for completed_ids in [
		PackedStringArray(["tech.early_knowledge_institution"]),
		PackedStringArray(["tech.early_knowledge_institution", "tech.flint_identification"]),
	]:
		var tech_list: Array = Array(completed_ids)
		var tech_csv := ", ".join(tech_list)
		var technology_indices := PackedInt32Array()
		for tech_id in completed_ids:
			technology_indices.append((catalog.technology_ids as PackedStringArray).find(tech_id))
		var ext: Object = ClassDB.instantiate("DCWorldExt")
		ext.create_entities(1)
		_expect("country configures for %s" % tech_csv,
			bool(ext.configure_country(native, {
				"country_runtime_mode": "ACTIVE",
			}, 1, 42).get("ok", false)))
		_expect("country bootstraps for %s" % tech_csv,
			bool(ext.bootstrap_country({
				"country_ids": PackedStringArray(["country.player"]),
				"country_names": PackedStringArray(["Player"]),
				"country_cash": PackedInt64Array([100000000]),
				"territory_offsets": PackedInt32Array([0, 1]),
				"territory_cells": PackedInt32Array([0]),
				"technology_offsets": PackedInt32Array([0, technology_indices.size()]),
				"technology_indices": technology_indices,
			}, PackedByteArray([0])).get("ok", false)))
		_expect("economy configures for %s" % tech_csv,
			bool(ext.configure_economy(native,
				load("res://data/economy/default_economy.tres").to_native_profile(),
				1, 42).get("ok", false)))
		var good_stock := PackedInt64Array()
		good_stock.resize(catalog.good_ids.size())
		good_stock.fill(1000000)
		_expect("economy bootstraps for %s" % tech_csv,
			bool(ext.bootstrap_economy({
				"cell_indices": PackedInt32Array([0]),
				"signature_ids": PackedInt32Array([(catalog.signature_keys as PackedStringArray).find("merchant|default")]),
				"population": PackedInt64Array([10]),
				"funds": PackedInt64Array([10000000]),
			}, {"stock": good_stock}).get("ok", false)))
		var snap: Dictionary = ext.get_building_cell_snapshot(0)
		var type_ids: PackedStringArray = snap.get("building_type_ids", PackedStringArray())
		var tech_avail: PackedByteArray = snap.get("building_technology_available", PackedByteArray())
		var only_identification: bool = completed_ids.has("tech.flint_identification")
		_expect("stone_collector unlock state matches stone identification (%s)"
			% tech_csv,
			type_ids.find("stone_collector") >= 0
			and int(tech_avail[type_ids.find("stone_collector")]) == (1 if only_identification else 0))
		_expect("knapping_workshop stays locked before stone knapping (%s)"
			% tech_csv,
			type_ids.find("knapping_workshop") >= 0
			and int(tech_avail[type_ids.find("knapping_workshop")]) == 0)


func _check_copy_and_ui() -> void:
	var definitions: Array = TechnologyCatalogScript.public_definitions()
	var stale_summaries := PackedStringArray()
	var stale_items := PackedStringArray()
	for value in definitions:
		var def: Dictionary = value
		if String(def.get("effect_summary", "")).contains("可利用资源"):
			stale_summaries.append(String(def.get("id", "")))
		for item_value in EffectTextScript.effect_items(def):
			if String((item_value as Dictionary).get("text", "")).contains("可利用资源"):
				stale_items.append(String(def.get("id", "")))
	_expect("no summary uses the misleading 可利用资源 wording", stale_summaries.is_empty())
	_expect("no effect row uses the misleading 可利用资源 wording", stale_items.is_empty())

	var flint_def := _find_definition(definitions, "tech.flint_identification")
	var knapping_def := _find_definition(definitions, "tech.stone_knapping")
	var ground_stone_def := _find_definition(definitions, "tech.ground_stone_tools")
	_expect("stone identification summary separates discovery from unlocks",
		String(flint_def.get("effect_summary", "")).contains("探明资源：石料")
		and String(flint_def.get("effect_summary", "")).contains("解锁物资：原石")
		and String(flint_def.get("effect_summary", "")).contains("解锁建筑：采石场"))
	_expect("stone knapping summary no longer lists quarry or raw stone",
		not String(knapping_def.get("effect_summary", "")).contains("采石场")
		and not String(knapping_def.get("effect_summary", "")).contains("原石"))
	_expect("ground stone tools does not repeat discovered stone wording",
		not EffectTextScript.effect_texts(ground_stone_def).has("探明资源 · 石料"))

	var card := CardScene.instantiate() as Control
	get_root().add_child(card)
	card.show_technology(0, flint_def, 3, 1.0, Color.WHITE, "石器时代", "科学", {
		"territory_match": {
			"territory_known": true,
			"has_specialization": true,
			"resource_only": true,
			"count": 1,
			"cells": PackedInt32Array([3]),
			"focus_label": "石料",
		},
	})
	var effects := card.get_node("%Effects") as VBoxContainer
	var found_discovery_row := false
	for child in effects.get_children():
		var row := child as HBoxContainer
		if row == null or not row.visible:
			continue
		var label := row.get_node_or_null("Label") as Label
		if label != null and label.text == "探明资源 · 石料":
			found_discovery_row = row.tooltip_text.contains("开采还需解锁") \
				and row.mouse_filter == Control.MOUSE_FILTER_PASS
	_expect("discovery row shows tooltip explaining collection needs a building",
		found_discovery_row)
	var territory_button := card.get_node("%TerritoryMatchButton") as Button
	_expect("resource-only button names resource distribution instead of map fit",
		territory_button.text.begins_with("资源分布：石料"))
	card.show_technology(0, flint_def, 3, 1.0, Color.WHITE, "石器时代", "科学", {
		"territory_match": {
			"territory_known": true,
			"has_specialization": true,
			"resource_only": false,
			"count": 1,
			"cells": PackedInt32Array([3]),
			"focus_label": "高原",
		},
	})
	_expect("terrain button keeps map-fit wording",
		territory_button.text.begins_with("地图对照：高原"))
	get_root().remove_child(card)
	card.free()


func _find_definition(definitions: Array, technology_id: String) -> Dictionary:
	for value in definitions:
		var definition: Dictionary = value
		if String(definition.get("id", "")) == technology_id:
			return definition
	return {}
