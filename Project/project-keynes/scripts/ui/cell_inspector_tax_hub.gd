extends RefCounted

## 构建地块检查器独立「税务」页签的只读视图模型（仅消费已发布的政策与经济目录快照）。

const TaxProfileStoreScript = preload("res://scripts/ui/tax_profile_store.gd")
const ALL_TAX_KINDS := ["income", "consumption", "business", "import", "export"]


static func build_tax_hub_category(owner: CellInspectorViewModel, cell_idx: int) -> Dictionary:
	var context := owner._tax_context_for_cell(cell_idx, ALL_TAX_KINDS)
	if not bool(context.get("available", false)):
		return {
			"insights": [{"id": "tax_unavailable", "text": String(context.get("reason", "此地暂不可配置税收。")),
				"accent": UITokens.TEXT_MUTED}],
		}
	var policy: Dictionary = context.get("policy", {})
	var editable := bool(context.get("editable", false))
	var display_catalog := _display_catalog(owner)
	var active_overrides: Array = []
	var items_by_kind := {}
	for kind in ALL_TAX_KINDS:
		var group: Dictionary = policy.get(kind, {})
		var item_ids: PackedStringArray = group.get("item_ids", PackedStringArray())
		var item_flags: PackedByteArray = group.get("has_local_item", PackedByteArray())
		var local_rates: PackedInt32Array = group.get("local_item_rates_basis_points", PackedInt32Array())
		var local_modes: PackedInt32Array = group.get("local_item_assessment_modes", PackedInt32Array())
		var eff_rates: PackedInt32Array = group.get("effective_rates_basis_points", PackedInt32Array())
		var eff_modes: PackedInt32Array = group.get("effective_assessment_modes", PackedInt32Array())
		var kind_items: Array = []
		var label_map := _label_map_for_kind(kind, display_catalog)
		var def_lane := _find_default_lane(context.get("default_lanes", []), kind)
		var def_rate := int(def_lane.get("base", 0))
		var def_mode := int(def_lane.get("mode", 0))
		for i in range(item_ids.size()):
			var item_id := String(item_ids[i])
			var has_ovr := i < item_flags.size() and item_flags[i] != 0
			var rate := int(local_rates[i]) if has_ovr and i < local_rates.size() \
				else (int(eff_rates[i]) if i < eff_rates.size() else def_rate)
			var mode := int(local_modes[i]) if has_ovr and i < local_modes.size() \
				else (int(eff_modes[i]) if i < eff_modes.size() else def_mode)
			var item_label := String(label_map.get(item_id, item_id))
			var lane := {
				"scope": "item",
				"kind": kind,
				"kind_label": "%s · %s" % [String(CellInspectorViewModel.TAX_KIND_LABELS.get(kind, kind)), item_label],
				"item_label": item_label,
				"accent": CellInspectorViewModel.TAX_KIND_ACCENTS.get(kind, UITokens.ACCENT),
				"item_id": item_id,
				"base": rate,
				"effective": rate,
				"mode": mode,
				"effective_mode": mode,
				"default_rate": def_rate,
				"default_mode": def_mode,
				"has_override": has_ovr,
				"editable": editable,
			}
			kind_items.append(lane)
			if has_ovr:
				active_overrides.append(lane)
		items_by_kind[kind] = kind_items
	var profile_snapshot := TaxProfileStoreScript.extract_from_policy(policy, "本地税制")
	context.erase("policy")
	return {
		"tax_context": context,
		"cell_tax_hub": {
			"cell": cell_idx,
			"country_name": String(context.get("country_name", "")),
			"editable": editable,
			"policy_version": int(context.get("policy_version", -1)),
			"default_lanes": context.get("default_lanes", []),
			"active_overrides": active_overrides,
			"items_by_kind": items_by_kind,
			"reset_targets": context.get("reset_targets", []),
			"building_columns": display_catalog.get("construction_type_columns", {}),
			"profile_snapshot": profile_snapshot,
		},
	}


static func _display_catalog(owner: CellInspectorViewModel) -> Dictionary:
	if owner._generator == null or not owner._generator.has_method("get_economy_facade"):
		return {}
	var eco = owner._generator.get_economy_facade()
	if eco == null or not eco.has_method("display_catalog"):
		return {}
	return eco.display_catalog()


static func _label_map_for_kind(kind: String, catalog: Dictionary) -> Dictionary:
	match kind:
		"income":
			return catalog.get("profession_names", {}) as Dictionary
		"business":
			return catalog.get("building_names", {}) as Dictionary
		"consumption", "import", "export":
			return catalog.get("good_names", {}) as Dictionary
	return {}


static func _find_default_lane(lanes: Array, kind: String) -> Dictionary:
	for raw in lanes:
		var lane: Dictionary = raw
		if String(lane.get("kind", "")) == kind:
			return lane
	return {}
