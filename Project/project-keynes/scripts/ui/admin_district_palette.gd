class_name AdminDistrictPalette
extends RefCounted

## 行政区划统一 16 色手绘水彩纸面调色板与确定性图着色算法。
## 供地图专题图采样器（CivicOverlaySampler）、行政区划边界层（DataOverlayDistrictBorders）、
## 地图悬停抬升层（DistrictHoverLayer）、政务行政区划工作区（AdminDistrictViewModel）、
## 经济地方税视图（EconomyLocalTaxView）与地块详情区划卡（InspectorDistrictCard）共享，
## 确保同一行政区在地图与所有面板上的色标 100% 一致且相邻区划不撞色。

const PALETTE_SIZE := 16

const SWATCHES: Array[Color] = [
	Color(0.74, 0.36, 0.30), # 1  朱砂赭红
	Color(0.32, 0.50, 0.70), # 2  石青蓝
	Color(0.40, 0.62, 0.43), # 3  鼠尾草绿
	Color(0.80, 0.62, 0.28), # 4  琥珀黄铜
	Color(0.56, 0.40, 0.64), # 5  绛梅紫
	Color(0.28, 0.58, 0.58), # 6  松石青
	Color(0.76, 0.48, 0.28), # 7  焦赭橙
	Color(0.45, 0.54, 0.68), # 8  烟灰蓝
	Color(0.60, 0.64, 0.34), # 9  苔藓橄榄
	Color(0.74, 0.46, 0.54), # 10 干玫瑰粉
	Color(0.32, 0.55, 0.45), # 11 松针绿
	Color(0.66, 0.35, 0.43), # 12 茜草红
	Color(0.40, 0.62, 0.72), # 13 霁天青
	Color(0.68, 0.55, 0.38), # 14 古铜棕
	Color(0.52, 0.46, 0.70), # 15 紫藤灰
	Color(0.52, 0.68, 0.52), # 16 青玉绿
]

const UNCOVERED_COLOR := Color(0.58, 0.53, 0.45)


static func color_for_bucket(bucket_1_based: int) -> Color:
	if bucket_1_based <= 0:
		return UNCOVERED_COLOR
	return SWATCHES[(bucket_1_based - 1) % PALETTE_SIZE]


static func fallback_bucket(district_id: int, country_slot: int = 0) -> int:
	if district_id <= 0:
		return 0
	var idx := posmod(district_id * 5 + maxi(0, country_slot) * 7, PALETTE_SIZE)
	return idx + 1


static func fallback_color(district_id: int, country_slot: int = 0) -> Color:
	return color_for_bucket(fallback_bucket(district_id, country_slot))


static func assign_buckets_from_world_snapshot(map_data, snap: Dictionary) -> Dictionary:
	if not bool(snap.get("ok", false)):
		return {}
	var cell_dids: PackedInt32Array = snap.get("cell_district_id", PackedInt32Array())
	var district_ids: PackedInt32Array = snap.get("district_ids", PackedInt32Array())
	var district_slots: PackedInt32Array = snap.get("district_country_slots", PackedInt32Array())
	var slot_by_did: Dictionary = {}
	var adj_by_did: Dictionary = {}
	for i in range(mini(district_ids.size(), district_slots.size())):
		var did := int(district_ids[i])
		if did > 0:
			slot_by_did[did] = int(district_slots[i])
			adj_by_did[did] = {}

	if map_data != null and map_data.has_method("cell_count"):
		var n_cells := int(map_data.cell_count())
		var is_water_arr: PackedByteArray = map_data.is_water_arr
		var neighbors: PackedInt32Array = map_data.neighbor_indices_packed() \
			if map_data.has_method("neighbor_indices_packed") else PackedInt32Array()
		var has_neighbors := neighbors.size() >= n_cells * 6
		for i in range(mini(n_cells, cell_dids.size())):
			if i < is_water_arr.size() and is_water_arr[i] != 0:
				continue
			var did := int(cell_dids[i])
			if did <= 0:
				continue
			if not adj_by_did.has(did):
				adj_by_did[did] = {}
			if has_neighbors:
				var base_n := i * 6
				for dir in range(6):
					var nb := int(neighbors[base_n + dir])
					if nb < 0 or nb >= cell_dids.size():
						continue
					var nb_did := int(cell_dids[nb])
					if nb_did > 0 and nb_did != did:
						(adj_by_did[did] as Dictionary)[nb_did] = true
	return assign_buckets(adj_by_did, slot_by_did)


static func assign_buckets_for_country(districts: Array, country_slot: int,
		map_data = null, country_facade = null) -> Dictionary:
	if country_facade != null and country_facade.has_method("world_district_overlay_snapshot"):
		var world_snap: Dictionary = country_facade.world_district_overlay_snapshot()
		if bool(world_snap.get("ok", false)):
			var world_buckets := assign_buckets_from_world_snapshot(map_data, world_snap)
			if not world_buckets.is_empty():
				return world_buckets

	var slot_by_did: Dictionary = {}
	var adj_by_did: Dictionary = {}
	var cell_to_did: Dictionary = {}
	for raw in districts:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var did := int(d.get("district_id", 0))
		if did <= 0:
			continue
		slot_by_did[did] = maxi(0, country_slot)
		adj_by_did[did] = {}
		var cells: PackedInt32Array = d.get("cells", PackedInt32Array())
		for c in cells:
			cell_to_did[int(c)] = did

	if map_data != null and map_data.has_method("neighbor_indices_packed") \
			and map_data.has_method("cell_count"):
		var n_cells := int(map_data.cell_count())
		var neighbors: PackedInt32Array = map_data.neighbor_indices_packed()
		if neighbors.size() >= n_cells * 6:
			for c_key in cell_to_did.keys():
				var c := int(c_key)
				if c < 0 or c >= n_cells:
					continue
				var did := int(cell_to_did[c])
				var base_n := c * 6
				for dir in range(6):
					var nb := int(neighbors[base_n + dir])
					if cell_to_did.has(nb):
						var nb_did := int(cell_to_did[nb])
						if nb_did != did:
							(adj_by_did[did] as Dictionary)[nb_did] = true

	return assign_buckets(adj_by_did, slot_by_did)


static func assign_buckets(adj_by_did: Dictionary, slot_by_did: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var dids: Array = adj_by_did.keys()
	dids.sort()
	for did_val in dids:
		var did := int(did_val)
		var owner_slot := maxi(0, int(slot_by_did.get(did, 0)))
		var preferred := posmod(did * 5 + owner_slot * 7, PALETTE_SIZE)
		var used_counts: Dictionary = {}
		var neighbors_dict: Dictionary = adj_by_did.get(did, {})
		for nb_val in neighbors_dict.keys():
			if out.has(nb_val):
				var nb_bucket := int(out[nb_val]) - 1
				used_counts[nb_bucket] = int(used_counts.get(nb_bucket, 0)) + 1
		var chosen := preferred
		var best_conflicts := 999999
		for step in range(PALETTE_SIZE):
			var cand := (preferred + step) % PALETTE_SIZE
			var conflicts := int(used_counts.get(cand, 0))
			if conflicts == 0:
				chosen = cand
				break
			if conflicts < best_conflicts:
				best_conflicts = conflicts
				chosen = cand
		out[did] = chosen + 1
	return out
