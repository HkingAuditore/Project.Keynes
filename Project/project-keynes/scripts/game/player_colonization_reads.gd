extends RefCounted

## Reads the committed settlement, family, and expedition data used by the colonization planner.


static func get_family_colonization_quotes(owner: PlayerController, target_cell: int, family_filter: int = 0,
		source_filter: int = -1, offset: int = 0, limit: int = 64) -> Dictionary:
	var ready := owner._resolve_player_country()
	if not bool(ready.get("ok", false)):
		return ready
	if owner._economy_facade == null:
		return PlayerController._result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
	return owner._economy_facade.family_colonization_quotes(owner._player_country_handle,
		target_cell, family_filter, source_filter, offset, limit)



static func get_family_colonization_quote_detail(owner: PlayerController, quote_token: int,
		population: int = -1) -> Dictionary:
	var ready := owner._resolve_player_country()
	if not bool(ready.get("ok", false)):
		return ready
	var detail: Dictionary = owner._economy_facade.family_colonization_quote_detail(
		quote_token, population)
	if bool(detail.get("ok", false)) and int(detail.get(
			"country_handle", 0)) != owner._player_country_handle:
		return PlayerController._result(false, "colonization_quote_forbidden", "报价不属于玩家国家。")
	return detail



static func get_family_dispatch_candidates(owner: PlayerController, source_cell: int, offset: int = 0,
		limit: int = 64) -> Dictionary:
	var ready := owner._resolve_player_country()
	if not bool(ready.get("ok", false)):
		return ready
	if not owner.is_player_owned_cell(source_cell):
		return PlayerController._result(false, "territory_not_owned", "只能查看本国地块的开拓候选。")
	if owner._economy_facade == null:
		return PlayerController._result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
	return owner._economy_facade.family_cell_snapshot(source_cell, offset, limit)



static func _is_read_pending(snapshot: Dictionary) -> bool:
	if bool(snapshot.get("ok", false)):
		return false
	return bool(snapshot.get("read_view_pending", false)) \
		or bool(snapshot.get("pending", false)) \
		or bool(snapshot.get("busy", false)) \
		or String(snapshot.get("reason", "")) in ["read_view_pending", "economy_read_view_pending"]


static func get_family_dispatch_preview(owner: PlayerController, family_handle: int, source_cell: int) -> Dictionary:
	var offset := 0
	var branch := {}
	while true:
		var page := owner.get_family_dispatch_candidates(source_cell, offset, 256)
		if not bool(page.get("ok", false)):
			return page
		var handles: PackedInt64Array = page.get("family_handles", PackedInt64Array())
		var index := handles.find(family_handle)
		if index >= 0:
			for key in ["populations", "cash_claims", "owned_buildings", "prestige_levels", "family_names"]:
				var values: Variant = page.get(key, [])
				if index < values.size():
					branch[key] = values[index]
			break
		if not bool(page.get("has_more", false)) or handles.is_empty():
			return PlayerController._result(false, "colonization_population_insufficient", "该城已没有此家族的分支。")
		offset += handles.size()
	var traits: Dictionary = owner._economy_facade.get_family_traits(family_handle)
	var effects: Dictionary = owner._economy_facade.get_family_branch_effects(family_handle, source_cell)
	var traits_pending := _is_read_pending(traits)
	var effects_pending := _is_read_pending(effects)
	var behavior_rows: Array = [] if traits_pending else CellInspectorViewModel.family_behavior_rows_for_cell(
		traits, owner._economy_facade, source_cell, true)
	var availability_pending := false
	for raw_row in behavior_rows:
		if raw_row is Dictionary and not bool((raw_row as Dictionary).get("availability_known", false)):
			availability_pending = true
			break
	var result := {"ok": true, "branch": branch,
		"traits": traits,
		"behavior_rows": behavior_rows,
		"effects": effects}
	if traits_pending or effects_pending or availability_pending:
		result["read_view_pending"] = true
		result["traits_pending"] = traits_pending
		result["effects_pending"] = effects_pending
		result["availability_pending"] = availability_pending
	return result



static func can_family_colonize_from(owner: PlayerController, family_handle: int, source_cell: int) -> bool:
	# 只检查真实当地分支，路线和物资仍由选点后的原生报价决定。
	var offset := 0
	while true:
		var page := owner.get_family_dispatch_candidates(source_cell, offset, 256)
		if not bool(page.get("ok", false)):
			return false
		var handles: PackedInt64Array = page.get("family_handles", PackedInt64Array())
		var people: PackedInt64Array = page.get("populations", PackedInt64Array())
		var index := handles.find(family_handle)
		if index >= 0:
			return index < people.size() and people[index] > 1
		if not bool(page.get("has_more", false)) or handles.is_empty():
			return false
		offset += handles.size()
	return false



static func dispatch_cell_display_name(owner: PlayerController, cell: int) -> String:
	if owner._economy_facade == null or cell < 0:
		return "待选择"
	var map: MapData = owner._runtime_host.current_map() if owner._runtime_host != null else null
	if not owner.is_player_owned_cell(cell):
		if map == null:
			return "待选择"
		# 开拓允许前往已探索但当前不在视野内的地块（feature-guides.md）；
		# 只对真正未探索的格子隐藏地名。
		var fog := VisionSolver.fog_state(map, cell)
		if fog != VisionSolver.FOG_VISIBLE and fog != VisionSolver.FOG_EXPLORED:
			return "待选择"
	var settlement_name := ""
	if owner._economy_facade.has_method("settlement_name"):
		settlement_name = String(owner._economy_facade.settlement_name(cell)).strip_edges()
	if not settlement_name.is_empty():
		return settlement_name
	if map != null:
		var hex: HexCell = map.cell_at(cell)
		if hex != null:
			var landform_v := int(map.landform_arr[cell]) if cell < map.landform_arr.size() else int(hex.landform)
			var terrain_v := int(map.terrain_arr[cell]) if cell < map.terrain_arr.size() else int(hex.terrain)
			var lf_name := LandformType.name_cn(landform_v)
			var tr_name := TerrainType.terrain_name_cn(terrain_v)
			if not lf_name.is_empty() and not tr_name.is_empty() and lf_name != tr_name:
				return "%s · %s" % [lf_name, tr_name]
			if not lf_name.is_empty():
				return lf_name
	return owner._economy_facade.settlement_display_name(cell)



static func get_family_expeditions(owner: PlayerController, offset: int = 0, limit: int = 64) -> Dictionary:
	var ready := owner._resolve_player_country()
	if not bool(ready.get("ok", false)):
		return ready
	if owner._economy_facade == null or not owner._economy_facade.has_method("family_expeditions"):
		return PlayerController._result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
	return owner._economy_facade.family_expeditions(owner._player_country_handle,
		offset, limit)



static func get_family_expedition_snapshot(owner: PlayerController, expedition_handle: int) -> Dictionary:
	var ready := owner._resolve_player_country()
	if not bool(ready.get("ok", false)):
		return ready
	if owner._economy_facade == null or not owner._economy_facade.has_method("family_expedition_snapshot"):
		return PlayerController._result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
	return owner._economy_facade.family_expedition_snapshot(owner._player_country_handle,
		expedition_handle)



static func good_display_name(owner: PlayerController, good_index: int) -> String:
	if owner._economy_facade != null and owner._economy_facade.has_method("good_display_name"):
		return String(owner._economy_facade.good_display_name(good_index))
	return "物资#%d" % good_index



static func get_family_snapshot(owner: PlayerController, family_handle: int) -> Dictionary:
	if owner._economy_facade == null:
		return PlayerController._result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
	return owner._economy_facade.family_snapshot(family_handle)



static func get_family_traits(owner: PlayerController, family_handle: int) -> Dictionary:
	if owner._economy_facade == null:
		return PlayerController._result(false, "runtime_unavailable", "经济系统尚未就绪，请稍后再试。")
	return owner._economy_facade.get_family_traits(family_handle)



static func is_player_owned_cell(owner: PlayerController, cell: int) -> bool:
	if owner._country_facade == null or cell < 0 or owner._player_country_handle == 0:
		return false
	var published: Dictionary = owner._country_facade.cell_summary(cell)
	return int(published.get("country_handle", 0)) == owner._player_country_handle


static func pin_effects(owner: PlayerController, handle: int, cell: int) -> Dictionary:
	if owner._economy_facade == null: return {}
	if not owner.is_player_owned_cell(cell): return {"reason":"territory_not_owned"}
	return owner._economy_facade.get_family_branch_effects(handle, cell)


static func map_locations(owner: PlayerController, handle: int) -> Dictionary:
	var house := get_family_snapshot(owner, handle)
	if not house.get("ok", false): return {}
	var locations := {}
	var offset := 0
	while true:
		var page: Dictionary = owner._economy_facade.family_branches(handle, offset, 256)
		if not page.get("ok", false): return {}
		var cells: PackedInt32Array = page.get("cell_indices", PackedInt32Array())
		for cell in cells:
			if owner.is_player_owned_cell(cell): locations[cell] = "支"
		offset += cells.size()
		if cells.is_empty() or offset >= int(page.get("total", 0)): break
	for key in ["origin_cell", "home_cell"]:
		var cell := int(house.get(key, -1))
		if cell >= 0 and owner.is_player_owned_cell(cell):
			locations[cell] = "源" if key == "origin_cell" else ("本" if locations.get(cell) == "源" else "主")
	return locations
