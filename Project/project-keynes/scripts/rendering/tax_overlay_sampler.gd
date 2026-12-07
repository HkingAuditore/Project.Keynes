extends RefCounted

## 税务专题图与地方税区总览的只读快照采样器（按 country policy_version 缓存，只读已发布帧）。

const TaxProfileStoreScript = preload("res://scripts/ui/tax_profile_store.gd")
const KIND_IDS := {
	"income": 0,
	"consumption": 1,
	"business": 2,
	"import": 3,
	"export": 4,
}


## 为 TAX_OVERRIDE / TAX_RATE 采样每格编码：
## 返回 {ok, mode, override_tiers: PackedByteArray, rate_norms: PackedFloat32Array, valid: PackedByteArray}
static func sample_tax_overlay(map: MapData, facade, mode: int, tax_kind: String = "consumption",
		player_handle: int = 0) -> Dictionary:
	if map == null or facade == null or not facade.has_method("cell_tax_policy_snapshot"):
		return {"ok": false}
	var n_cells := map.cell_count()
	var override_tiers := PackedByteArray()
	override_tiers.resize(n_cells)
	override_tiers.fill(0)
	var rate_norms := PackedFloat32Array()
	rate_norms.resize(n_cells)
	rate_norms.fill(0.5)
	var valid := PackedByteArray()
	valid.resize(n_cells)
	valid.fill(0)
	var kind_id := int(KIND_IDS.get(tax_kind, 1))
	var is_water_arr: PackedByteArray = map.is_water_arr
	for idx in range(n_cells):
		if idx < is_water_arr.size() and is_water_arr[idx] != 0:
			continue
		var policy: Dictionary = facade.cell_tax_policy_snapshot(idx)
		if not bool(policy.get("ok", false)):
			continue
		var owner_h := int(policy.get("country_handle", 0))
		if owner_h <= 0:
			continue
		if player_handle > 0 and owner_h != player_handle:
			continue
		valid[idx] = 1
		if mode == OverlayMode.MODE.TAX_OVERRIDE:
			override_tiers[idx] = _override_tier(policy)
		else:
			var local_flags: PackedByteArray = policy.get("has_local_default", PackedByteArray())
			var country_rates: PackedInt32Array = policy.get("country_default_rates_basis_points", PackedInt32Array())
			var local_rates: PackedInt32Array = policy.get("local_default_rates_basis_points", PackedInt32Array())
			var has_local := kind_id < local_flags.size() and local_flags[kind_id] != 0
			var rate_bp := int(local_rates[kind_id]) if (has_local and kind_id < local_rates.size()) \
				else (int(country_rates[kind_id]) if kind_id < country_rates.size() else 0)
			# -50% (-5000bp) -> 0.0，0% -> 0.5，+50% (+5000bp) -> 1.0
			rate_norms[idx] = clampf(0.5 + float(rate_bp) / 10000.0, 0.0, 1.0)
	return {
		"ok": true,
		"mode": mode,
		"override_tiers": override_tiers,
		"rate_norms": rate_norms,
		"valid": valid,
	}


## 扫描指定国家全部存在本地税收覆写的地块，供国家财政面板「地方特区」页签展示。
static func collect_country_local_tax_zones(map: MapData, facade, country_handle: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if map == null or facade == null or country_handle <= 0 \
			or not facade.has_method("cell_tax_policy_snapshot"):
		return out
	var n_cells := map.cell_count()
	var is_water_arr: PackedByteArray = map.is_water_arr
	for idx in range(n_cells):
		if idx < is_water_arr.size() and is_water_arr[idx] != 0:
			continue
		var policy: Dictionary = facade.cell_tax_policy_snapshot(idx)
		if not bool(policy.get("ok", false)):
			continue
		if int(policy.get("country_handle", 0)) != country_handle:
			continue
		var tier := _override_tier(policy)
		if tier == 0:
			continue
		var profile := TaxProfileStoreScript.extract_from_policy(policy, "地块 #%d 税制" % idx)
		var defaults_count := (profile.get("defaults", []) as Array).size()
		var overrides_count := (profile.get("overrides", []) as Array).size()
		var cell = map.cell_at(idx)
		var coord := ""
		if cell != null:
			var off := HexUtils.cube_to_offset(cell.q, cell.r)
			coord = "区域 %d, %d" % [off.x + 1, off.y + 1]
		out.append({
			"cell": idx,
			"coord": coord,
			"tier": tier,
			"default_count": defaults_count,
			"override_count": overrides_count,
			"total_count": defaults_count + overrides_count,
			"summary": TaxProfileStoreScript.summarize_profile(profile),
			"profile": profile,
		})
	return out


static func _override_tier(policy: Dictionary) -> int:
	var has_default := false
	var local_flags: PackedByteArray = policy.get("has_local_default", PackedByteArray())
	for flag in local_flags:
		if flag != 0:
			has_default = true
			break
	for kind in KIND_IDS.keys():
		var group: Dictionary = policy.get(kind, {})
		var item_flags: PackedByteArray = group.get("has_local_item", PackedByteArray())
		for flag in item_flags:
			if flag != 0:
				return 2
	return 1 if has_default else 0
