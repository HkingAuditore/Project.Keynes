extends RefCounted

## 物资产业链图谱的静态目录索引与运行时只读状态采集器。
## 与 GoodProductionChainViewModel 分离，保持每个文件精简且职责单一。

const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")


static func load_display_names(catalog: Dictionary, overrides: Dictionary) -> Dictionary:
	var good_names := {}
	var good_groups := {}
	var resource_names := {}
	var tech_names := {}
	var building_names := {}
	var need_names := {}

	var cat_table := EconomyDossierViewModel.good_categories()
	for profile in GoodProfileRegistry.ordered():
		var gid := String(profile.id)
		var dname := String(profile.display_name).strip_edges()
		good_names[gid] = dname if not dname.is_empty() else gid
		var group_name := ""
		if cat_table != null:
			var c_idx := cat_table.category_index_for(gid)
			if c_idx >= 0:
				group_name = cat_table.category_name(c_idx)
		good_groups[gid] = group_name

	for resource in ResourceProfileRegistry.ordered():
		var rid := String(resource.id)
		var rname := String(resource.display_name).strip_edges()
		resource_names[rid] = rname if not rname.is_empty() else rid

	var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
	var t_names: PackedStringArray = catalog.get("technology_display_names", PackedStringArray())
	if tech_ids.is_empty() or t_names.size() != tech_ids.size():
		var compiled_tech := TechnologyCatalogScript.compile_native_catalog()
		if bool(compiled_tech.get("ok", false)):
			tech_ids = compiled_tech.get("technology_ids", PackedStringArray())
			t_names = compiled_tech.get("technology_display_names", PackedStringArray())
	for i in range(mini(tech_ids.size(), t_names.size())):
		var tid := String(tech_ids[i])
		var tname := String(t_names[i]).strip_edges()
		if not tid.is_empty():
			tech_names[tid] = tname if not tname.is_empty() else tid

	var good_ov: Dictionary = overrides.get("goods", {})
	for gid in good_ov:
		var text := String(good_ov[gid]).strip_edges()
		if not text.is_empty():
			good_names[String(gid)] = text

	var building_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	var building_ov: Dictionary = overrides.get("buildings", {})
	for i in range(building_ids.size()):
		var fallback := String(building_ids[i])
		var text := String(building_ov.get(i, building_ov.get(fallback, ""))).strip_edges()
		building_names[i] = text if not text.is_empty() else fallback

	for file_name in ResourceLoader.list_directory("res://data/economy/needs"):
		if file_name.get_extension().to_lower() != "tres":
			continue
		var res = ResourceLoader.load("res://data/economy/needs/" + file_name, "Resource")
		if res == null:
			continue
		var nid := String(res.get("id")).strip_edges()
		var nname := String(res.get("display_name")).strip_edges()
		if not nid.is_empty():
			need_names[nid] = nname if not nname.is_empty() else nid

	var need_ov: Dictionary = overrides.get("needs", {})
	for nid in need_ov:
		var text := String(need_ov[nid]).strip_edges()
		if not text.is_empty():
			need_names[String(nid)] = text

	return {
		"goods": good_names,
		"groups": good_groups,
		"resources": resource_names,
		"techs": tech_names,
		"buildings": building_names,
		"needs": need_names,
	}


static func build_adjacency(catalog: Dictionary) -> Dictionary:
	var good_ids: PackedStringArray = catalog.get("good_ids", PackedStringArray())
	var building_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	var b_count := building_ids.size()
	var g_count := good_ids.size()

	var producers_by_good := {}
	var consumers_by_good := {}
	var construction_by_good := {}
	var maintenance_by_good := {}
	var needs_by_good := {}
	var building_output_set := {}
	var building_input_set := {}

	var out_offsets: PackedInt32Array = catalog.get("building_output_offsets", PackedInt32Array())
	var out_goods: PackedInt32Array = catalog.get("building_output_good_ids", PackedInt32Array())
	var in_offsets: PackedInt32Array = catalog.get("building_input_offsets", PackedInt32Array())
	var in_goods: PackedInt32Array = catalog.get("building_input_good_ids", PackedInt32Array())
	var con_offsets: PackedInt32Array = catalog.get("building_construction_offsets", PackedInt32Array())
	var con_goods: PackedInt32Array = catalog.get("building_construction_good_ids", PackedInt32Array())
	var maint_offsets: PackedInt32Array = catalog.get("building_maintenance_offsets", PackedInt32Array())
	var maint_goods: PackedInt32Array = catalog.get("building_maintenance_good_ids", PackedInt32Array())

	for t in range(b_count):
		var out_set := {}
		if t + 1 < out_offsets.size():
			for edge in range(int(out_offsets[t]), mini(int(out_offsets[t + 1]), out_goods.size())):
				var g := int(out_goods[edge])
				if g >= 0 and g < g_count and not out_set.has(g):
					out_set[g] = true
					_append_unique(producers_by_good, g, t)
		building_output_set[t] = out_set

		var in_set := {}
		if t + 1 < in_offsets.size():
			for edge in range(int(in_offsets[t]), mini(int(in_offsets[t + 1]), in_goods.size())):
				var g := int(in_goods[edge])
				if g >= 0 and g < g_count and not in_set.has(g):
					in_set[g] = true
					_append_unique(consumers_by_good, g, t)
		building_input_set[t] = in_set

		if t + 1 < con_offsets.size():
			var seen_con := {}
			for edge in range(int(con_offsets[t]), mini(int(con_offsets[t + 1]), con_goods.size())):
				var g := int(con_goods[edge])
				if g >= 0 and g < g_count and not seen_con.has(g):
					seen_con[g] = true
					_append_unique(construction_by_good, g, t)

		if t + 1 < maint_offsets.size():
			var seen_m := {}
			for edge in range(int(maint_offsets[t]), mini(int(maint_offsets[t + 1]), maint_goods.size())):
				var g := int(maint_goods[edge])
				if g >= 0 and g < g_count and not seen_m.has(g):
					seen_m[g] = true
					_append_unique(maintenance_by_good, g, t)

	var cand_offsets: PackedInt32Array = catalog.get("building_input_candidate_offsets", PackedInt32Array())
	var cand_goods: PackedInt32Array = catalog.get("building_input_candidate_good_ids", PackedInt32Array())
	if not cand_offsets.is_empty() and not cand_goods.is_empty():
		for t in range(b_count):
			if t + 1 >= in_offsets.size():
				continue
			for edge in range(int(in_offsets[t]), int(in_offsets[t + 1])):
				if edge + 1 >= cand_offsets.size():
					continue
				for c_idx in range(int(cand_offsets[edge]), mini(int(cand_offsets[edge + 1]), cand_goods.size())):
					var g := int(cand_goods[c_idx])
					if g >= 0 and g < g_count and not consumers_by_good.has(g):
						_append_unique(consumers_by_good, g, t)

	var need_ids: PackedStringArray = catalog.get("need_ids", PackedStringArray())
	var need_stable_ids: PackedInt32Array = catalog.get("need_stable_ids", PackedInt32Array())
	var nv_offsets: PackedInt32Array = catalog.get("need_variant_offsets", PackedInt32Array())
	var vc_offsets: PackedInt32Array = catalog.get("variant_component_offsets", PackedInt32Array())
	var comp_goods: PackedInt32Array = catalog.get("component_good_ids", PackedInt32Array())
	for n_idx in range(need_stable_ids.size()):
		if n_idx + 1 >= nv_offsets.size():
			break
		var stable_idx := int(need_stable_ids[n_idx])
		if stable_idx < 0 or stable_idx >= need_ids.size():
			continue
		var need_id := String(need_ids[stable_idx])
		for v_idx in range(int(nv_offsets[n_idx]), int(nv_offsets[n_idx + 1])):
			if v_idx + 1 >= vc_offsets.size():
				break
			for c_idx in range(int(vc_offsets[v_idx]), mini(int(vc_offsets[v_idx + 1]), comp_goods.size())):
				var g := int(comp_goods[c_idx])
				if g >= 0 and g < g_count:
					_append_unique(needs_by_good, g, need_id)

	return {
		"producers_by_good": producers_by_good,
		"consumers_by_good": consumers_by_good,
		"construction_by_good": construction_by_good,
		"maintenance_by_good": maintenance_by_good,
		"needs_by_good": needs_by_good,
		"building_output_set": building_output_set,
		"building_input_set": building_input_set,
	}


static func collect_runtime_state(
		catalog: Dictionary,
		economy_facade,
		country_facade,
		player_country_handle: int,
		selected_cell: int,
		dossier_vm
) -> Dictionary:
	var b_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	var completed_techs := {}
	var building_unlocked := PackedByteArray()
	var has_unlock_filter := false

	if player_country_handle > 0 and country_facade != null \
			and country_facade.has_method("research_snapshot"):
		var research: Dictionary = country_facade.research_snapshot(player_country_handle)
		var states: PackedInt32Array = research.get("technology_states", PackedInt32Array())
		var tech_ids: PackedStringArray = catalog.get("technology_ids", PackedStringArray())
		if not states.is_empty() and tech_ids.size() != states.size():
			var compiled_tech := TechnologyCatalogScript.compile_native_catalog()
			var compiled_ids: PackedStringArray = compiled_tech.get("technology_ids", PackedStringArray())
			if compiled_ids.size() == states.size():
				tech_ids = compiled_ids
		if not states.is_empty() and states.size() == tech_ids.size():
			for i in range(tech_ids.size()):
				if int(states[i]) >= 5:
					completed_techs[String(tech_ids[i])] = true
			has_unlock_filter = true

	var has_owned_selected := false
	var treasury_allowed := false
	if selected_cell >= 0 and player_country_handle > 0 and country_facade != null \
			and country_facade.has_method("cell_summary"):
		var summary: Dictionary = country_facade.cell_summary(selected_cell)
		if bool(summary.get("owned", false)) \
				and int(summary.get("country_handle", 0)) == player_country_handle:
			has_owned_selected = true
			treasury_allowed = _allows_treasury_construction(summary)

	# 解锁以本国为准。选中的外国或无主格不能把全国工艺全部标成已解锁或全部锁死。
	var tech_cell := selected_cell if has_owned_selected else -1
	if tech_cell < 0 and player_country_handle > 0 and country_facade != null \
			and country_facade.has_method("snapshot"):
		tech_cell = int(country_facade.snapshot(player_country_handle).get("capital_cell", -1))
	if tech_cell >= 0 and economy_facade != null and economy_facade.has_method("building_cell_snapshot"):
		var snap: Dictionary = economy_facade.building_cell_snapshot(tech_cell)
		var avail: PackedByteArray = snap.get("building_technology_available", PackedByteArray())
		if avail.size() == b_ids.size() and not avail.is_empty():
			building_unlocked = avail
			has_unlock_filter = true

	if building_unlocked.is_empty() and has_unlock_filter:
		building_unlocked = compute_unlocked_from_techs(catalog, completed_techs)

	var built_counts := {}
	var market_context := {}
	if dossier_vm != null:
		if dossier_vm.has_method("industry_model"):
			var ind: Dictionary = dossier_vm.industry_model(-1)
			if bool(ind.get("ok", false)):
				for raw_row in ind.get("rows", []):
					if raw_row is Dictionary:
						var row: Dictionary = raw_row
						var tid := int(row.get("id", -1))
						var units := int(round(float(row.get("units", 0.0)) + float(row.get("pending", 0.0))))
						if tid >= 0 and units > 0:
							built_counts[tid] = units
		if dossier_vm.has_method("market_model"):
			var mk: Dictionary = dossier_vm.market_model("")
			if bool(mk.get("ok", false)):
				for raw_cell in mk.get("cells", []):
					if raw_cell is Dictionary:
						var cell: Dictionary = raw_cell
						var gid := String(cell.get("id", ""))
						if not gid.is_empty():
							market_context[gid] = market_status_from_cell(cell)

	return {
		"has_unlock_filter": has_unlock_filter,
		"building_unlocked": building_unlocked,
		"completed_techs": completed_techs,
		"built_counts_by_type": built_counts,
		"market_context_by_good": market_context,
		"has_owned_selected_cell": has_owned_selected,
		"treasury_construction_allowed": treasury_allowed,
	}


static func compute_unlocked_from_techs(catalog: Dictionary, completed_techs: Dictionary) -> PackedByteArray:
	var b_ids: PackedStringArray = catalog.get("building_type_ids", PackedStringArray())
	var out := PackedByteArray()
	out.resize(b_ids.size())
	var tag_off: PackedInt32Array = catalog.get("building_technology_tag_offsets", PackedInt32Array())
	var tags: PackedStringArray = catalog.get("building_technology_tags", PackedStringArray())
	var req_off: PackedInt32Array = catalog.get("building_required_technology_tag_offsets", PackedInt32Array())
	var req_tags: PackedStringArray = catalog.get("building_required_technology_tags", PackedStringArray())
	for t in range(b_ids.size()):
		var ok := true
		if t + 1 < tag_off.size():
			for k in range(int(tag_off[t]), mini(int(tag_off[t + 1]), tags.size())):
				var tag := String(tags[k]).strip_edges()
				if tag.begins_with("tech.") and not bool(completed_techs.get(tag, false)):
					ok = false
					break
		if ok and t + 1 < req_off.size():
			for k in range(int(req_off[t]), mini(int(req_off[t + 1]), req_tags.size())):
				var req := String(req_tags[k]).strip_edges()
				if req.begins_with("tech.") and not bool(completed_techs.get(req, false)):
					ok = false
					break
		out[t] = 1 if ok else 0
	return out


static func market_status_from_cell(cell: Dictionary) -> Dictionary:
	var shortage := float(cell.get("shortage", 0.0))
	if shortage >= 0.02:
		return {
			"status_text": "市场缺口 %d%%" % int(round(shortage * 100.0)),
			"status_tone": "warning",
		}
	var demand := float(cell.get("demand", 0.0))
	var supply := float(cell.get("supply", 0.0))
	if demand <= 0.0 and supply <= 0.0:
		return {"status_text": "", "status_tone": "neutral"}
	var days := float(cell.get("days_of_stock", 0.0))
	if days >= 999.0:
		return {"status_text": "库存充裕", "status_tone": "good"}
	return {
		"status_text": "库存可用 %d 日" % maxi(0, int(days)),
		"status_tone": "good" if days >= 15.0 else "neutral",
	}


static func _allows_treasury_construction(summary: Dictionary) -> bool:
	var politics = summary.get("politics", {})
	if politics is Dictionary:
		if (politics as Dictionary).has("can_treasury_construction"):
			return bool((politics as Dictionary).get("can_treasury_construction", false))
		if (politics as Dictionary).has("capability_bits"):
			return (int((politics as Dictionary).get("capability_bits", 0)) & 1) != 0
	if summary.has("can_treasury_construction"):
		return bool(summary.get("can_treasury_construction", false))
	if summary.has("capability_bits"):
		return (int(summary.get("capability_bits", 0)) & 1) != 0
	return false


static func _append_unique(dict: Dictionary, key, value) -> void:
	if not dict.has(key):
		dict[key] = [value]
		return
	var arr: Array = dict[key]
	if not arr.has(value):
		arr.append(value)
