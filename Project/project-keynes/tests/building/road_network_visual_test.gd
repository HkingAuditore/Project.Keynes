extends SceneTree

## Focused unit test for NativeRoadNetworkCache:
##   1. Sparse skeleton avoids 6-neighbor full-mesh triangulation
##   2. Wide river ford NMS suppresses redundant parallel bridges and places bridge decks across water
##   3. Lake cells are strictly blocked from bridging
##   4. Trade flow updates promote trunk arteries cleanly and idle rebuilds are zero-work
##   5. Cylindrical wrap seam edges remain continuous without spanning across the whole map

const SQRT3 := 1.7320508075688772
const HEX_SIZE := 22.0
const DIRS_EVEN := [[1, 0], [0, -1], [-1, -1], [-1, 0], [-1, 1], [0, 1]]
const DIRS_ODD := [[1, 0], [1, -1], [0, -1], [-1, 0], [0, 1], [1, 1]]

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		push_error("FAIL: " + msg)


func _build_grid_config(w: int, h: int, wrap: bool = false,
		with_river: bool = false, with_lake: bool = false) -> Dictionary:
	var n := w * h
	var pos_x := PackedFloat32Array()
	var pos_y := PackedFloat32Array()
	var water := PackedByteArray()
	var neighbors := PackedInt32Array()
	pos_x.resize(n)
	pos_y.resize(n)
	water.resize(n)
	neighbors.resize(n * 6)
	neighbors.fill(-1)

	for r in h:
		var dirs: Array = DIRS_ODD if (r & 1) != 0 else DIRS_EVEN
		for c in w:
			var idx := r * w + c
			pos_x[idx] = float(SQRT3 * HEX_SIZE * (float(c) + 0.5 * float(r & 1)))
			pos_y[idx] = float(1.5 * HEX_SIZE * float(r))
			water[idx] = 0
			for d in 6:
				var nc := c + int(dirs[d][0])
				var nr := r + int(dirs[d][1])
				if nr < 0 or nr >= h:
					continue
				if wrap:
					nc = posmod(nc, w)
				elif nc < 0 or nc >= w:
					continue
				neighbors[idx * 6 + d] = nr * w + nc

	var wrap_period := float(SQRT3 * HEX_SIZE * float(w)) if wrap else 0.0
	var world_w := float(SQRT3 * HEX_SIZE * (float(w) + 0.5))
	var world_h := float(1.5 * HEX_SIZE * float(h) + HEX_SIZE)
	var cfg := {
		"cell_count": n,
		"hex_size": HEX_SIZE,
		"pos_x": pos_x,
		"pos_y": pos_y,
		"water": water,
		"neighbors": neighbors,
		"river_threshold": 0.42,
		"ford_exclusion_radius": 2,
		"river_penalty": 9.0,
		"road_discount": 0.42,
		"flow_origin_x": 0.0,
		"flow_origin_y": 0.0,
		"flow_size_x": world_w,
		"flow_size_y": world_h,
		"flow_wrap_period_x": wrap_period,
	}

	if with_river or with_lake:
		var fw := 64
		var fh := 48
		var flow := PackedFloat32Array()
		var wd := PackedFloat32Array()
		var elev := PackedFloat32Array()
		flow.resize(fw * fh)
		wd.resize(fw * fh)
		elev.resize(fw * fh)
		var river_y := world_h * 0.5
		for py in fh:
			var wy := (float(py) / float(fh - 1)) * world_h
			for px in fw:
				var wx := (float(px) / float(fw - 1)) * world_w
				var o := py * fw + px
				elev[o] = 0.35
				flow[o] = 0.0
				wd[o] = 0.0
				if with_river:
					# Narrow gorge on the left (wx ~ 0.25*world_w), wider channel in the middle
					var t := wx / maxf(world_w, 1.0)
					var rhw := 6.0 + exp(-pow((t - 0.55) / 0.18, 2.0)) * 10.0
					var d := absf(wy - river_y)
					flow[o] = maxf(0.0, 1.0 - d / (rhw * 1.4))
				if with_lake:
					var ld := Vector2((wx - world_w * 0.5) / 48.0, (wy - world_h * 0.5) / 36.0).length()
					if ld < 1.0:
						wd[o] = (1.0 - ld) * 0.6
		cfg["flow_w"] = fw
		cfg["flow_h"] = fh
		cfg["height_w"] = fw
		cfg["height_h"] = fh
		cfg["flow_buffer"] = flow
		cfg["water_depth_buffer"] = wd
		cfg["height_buffer"] = elev

	return cfg


func _init() -> void:
	if not ClassDB.class_exists(&"NativeRoadNetworkCache"):
		push_error("FAIL: NativeRoadNetworkCache class is not registered")
		quit(1)
		return

	_test_sparse_skeleton()
	_test_observed_era()
	_test_market_roads()
	_test_river_ford_suppression()
	_test_lake_blocking()
	_test_trade_flow_and_idle_cache()
	_test_cylindrical_wrap_seam()
	_test_isolated_and_stone_age_no_wilderness_roads()

	if _failures.is_empty():
		print("PASS: road_network_visual_test (8/8)")
		quit(0)
	else:
		push_error("FAILED road_network_visual_test: %d failures" % _failures.size())
		quit(1)


func _populate_all(cache: Object, n: int, tier_val: int = 2, era_val: int = 4) -> void:
	var cells := PackedInt32Array()
	var tiers := PackedByteArray()
	var eras := PackedByteArray()
	cells.resize(n)
	tiers.resize(n)
	eras.resize(n)
	for i in n:
		cells[i] = i
		tiers[i] = tier_val
		eras[i] = era_val
	cache.update_settlements(cells, tiers, eras)


func _test_observed_era() -> void:
	var intel := BuildingVisualIntelCache.new()
	intel.configure(2)
	var layer := RoadNetworkLayer.new()
	layer._cache = ClassDB.instantiate(&"NativeRoadNetworkCache")
	layer._configured = layer._cache.configure(_build_grid_config(2, 1)).ok
	for era in [-1, 0, 4, 0]:
		var result := intel.apply_snapshot({"cell_indices": [0, 1], "country_slots": [0, 0],
			"era_indices": [era, 0], "type_offsets": [0, 0, 0], "settlement_tiers": [2, 2]})
		_assert(result.ok, "valid settlement snapshot")
		layer.update_intel(intel, result.changed_cells)
		_assert(layer.diagnostics().edge_count == int(era > 0),
			"roads must follow observed era changes without trade, era=%d" % era)
	layer.free()


func _test_market_roads() -> void:
	var intel := BuildingVisualIntelCache.new()
	intel.configure(5)
	var layer := RoadNetworkLayer.new()
	layer._cache = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(5, 1)
	layer._configured = layer._cache.configure(cfg).ok
	var snapshot := {"cell_indices": [0, 1, 2, 3, 4], "country_slots": [0, 0, 0, 0, 0],
		"era_indices": [4, 4, 4, 4, 4], "type_offsets": [0, 0, 0, 0, 0, 0],
		"settlement_tiers": [3, 0, 0, 2, 0], "market_anchor_cells": [3, 3, 3, 3, 3]}
	layer.update_intel(intel, intel.apply_snapshot(snapshot).changed_cells)
	_assert(layer.diagnostics().edge_count == 3, "market spans empty land and prunes unused branches")
	_assert(intel.apply_snapshot(snapshot).changed_cells.is_empty(), "unchanged market stays idle")
	for bad in [[3], [0, 1, 2, 3, 5], [0, 1, 2, 3, -2]]:
		snapshot.market_anchor_cells = bad
		_assert(not intel.apply_snapshot(snapshot).ok and intel.market_anchor_for_cell(0) == 3,
			"reject invalid anchors before modifying intel")
	var cells := PackedInt32Array([0, 1])
	for bad in [[0], [0, 5], [0, -2]]:
		_assert(not layer._cache.update_settlements(cells, PackedByteArray([0, 0]),
			PackedByteArray([0, 0]), PackedInt32Array(bad)).ok, "native rejects bad anchors")
	_assert(not layer._cache.rebuild_if_dirty().changed, "rejected batch must not dirty roads")
	for gap in [-1, 2, 3]:
		snapshot.market_anchor_cells = [3, 3, gap, 3, 3]
		var change := intel.apply_snapshot(snapshot)
		_assert(change.changed_cells == PackedInt32Array([2]), "only the vacant boundary changed")
		layer.update_intel(intel, change.changed_cells)
		_assert(layer.diagnostics().edge_count == (3 if gap == 3 else 0),
			"no crossing unknown or foreign markets")
	snapshot.market_anchor_cells = [0, 0, 3, 3, 3]
	layer.update_intel(intel, intel.apply_snapshot(snapshot).changed_cells)
	_assert(layer.diagnostics().edge_count == 0, "market split removes the former connection")
	snapshot.market_anchor_cells = [3, 3, 3, 3, 3]
	snapshot.era_indices = [0, 0, 0, 0, 0]
	layer.update_intel(intel, intel.apply_snapshot(snapshot).changed_cells)
	_assert(layer.diagnostics().edge_count == 0, "stone age market has no automatic roads")
	cfg.water = PackedByteArray([0, 1, 0, 0, 0])
	layer._cache.configure(cfg)
	snapshot.era_indices = [4, 4, 4, 4, 4]
	intel.apply_snapshot(snapshot)
	layer.update_intel(intel, PackedInt32Array(snapshot.cell_indices))
	_assert(layer.diagnostics().edge_count == 0, "market cannot bridge a lake")
	layer.free()


func _test_sparse_skeleton() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(6, 6, false, false, false)
	var cres: Dictionary = cache.configure(cfg)
	_assert(bool(cres.get("ok", false)), "sparse configure ok")
	var pre_edges := int(cres.get("precomputed_edges", 0))
	_populate_all(cache, 36, 2, 4)
	var res: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(res.get("ok", false)) and bool(res.get("changed", false)), "sparse rebuild ok")
	var edge_count := int(res.get("edge_count", 0))
	# Full 6x6 hex grid has ~85 internal edges; sparse skeleton must prune away dense triangles
	_assert(edge_count >= 35 and edge_count < int(pre_edges * 0.72),
		"sparse skeleton edge count %d should be well below full mesh %d" % [edge_count, pre_edges])
	var verts: PackedVector2Array = res.get("vertices", PackedVector2Array())
	var idx: PackedInt32Array = res.get("indices", PackedInt32Array())
	_assert(verts.size() > 0 and idx.size() > 0 and (idx.size() % 3) == 0,
		"ribbon mesh produces valid triangle indices")


func _test_river_ford_suppression() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(8, 6, false, true, false)
	_assert(bool(cache.configure(cfg).get("ok", false)), "river configure ok")
	_populate_all(cache, 48, 2, 4)
	var res: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(res.get("ok", false)), "river rebuild ok")
	var bridge_count := int(res.get("bridge_count", 0))
	# Across an 8-wide river, NMS (radius 2) must keep only a few reused bridges (not 8+ parallel bridges)
	_assert(bridge_count >= 1 and bridge_count <= 4,
		"river ford NMS should limit parallel bridges, got %d" % bridge_count)


func _test_lake_blocking() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(6, 6, false, false, true)
	_assert(bool(cache.configure(cfg).get("ok", false)), "lake configure ok")
	_populate_all(cache, 36, 2, 4)
	var res: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(res.get("ok", false)), "lake rebuild ok")
	_assert(int(res.get("bridge_count", 0)) == 0, "lake must produce zero bridges")


func _test_trade_flow_and_idle_cache() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(6, 4, false, false, false)
	_assert(bool(cache.configure(cfg).get("ok", false)), "trade configure ok")
	_populate_all(cache, 24, 1, 3)
	var r1: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(r1.get("changed", false)), "initial rebuild changes")
	var r_idle: Dictionary = cache.rebuild_if_dirty()
	_assert(not bool(r_idle.get("changed", true)), "idle rebuild must be a no-op")

	var offsets := PackedInt32Array([0, 4])
	var route_cells := PackedInt32Array([6, 7, 8, 9])
	var modes := PackedByteArray([0, 0, 0, 0])
	var fres: Dictionary = cache.update_trade_flows(offsets, route_cells, modes)
	_assert(int(fres.get("touched_edges", 0)) == 3, "trade flow touches 3 land edges")
	var r2: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(r2.get("changed", false)), "trade flow triggers rebuild")
	var diag: Dictionary = cache.diagnostics()
	_assert(int(diag.get("cache_hits", 0)) > 0, "second rebuild reuses curve cache")


func _test_cylindrical_wrap_seam() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(6, 2, true, false, false)
	_assert(bool(cache.configure(cfg).get("ok", false)), "wrap configure ok")
	# Place two settlements on opposite edges (col 0 and col 5) so shortest path crosses seam
	cache.update_settlements(PackedInt32Array([0, 5]), PackedByteArray([3, 3]), PackedByteArray([4, 4]))
	var res: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(res.get("ok", false)) and int(res.get("edge_count", 0)) == 1,
		"wrap seam connects col 0 and col 5 directly")
	var verts: PackedVector2Array = res.get("vertices", PackedVector2Array())
	var max_seg := 0.0
	for i in range(0, verts.size() - 2, 2):
		max_seg = maxf(max_seg, verts[i].distance_to(verts[i + 2]))
	_assert(max_seg < HEX_SIZE * 2.5,
		"wrap seam ribbon must not stretch across map width, max_seg=%.1f" % max_seg)


func _test_isolated_and_stone_age_no_wilderness_roads() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(8, 6, false, false, false)
	_assert(bool(cache.configure(cfg).get("ok", false)), "isolated configure ok")
	# Two isolated settlements separated by unsettled wilderness (no trade flow)
	cache.update_settlements(PackedInt32Array([0, 47]), PackedByteArray([3, 3]), PackedByteArray([4, 4]))
	var res_iso: Dictionary = cache.rebuild_if_dirty()
	_assert(int(res_iso.get("edge_count", -1)) == 0,
		"isolated settlements without trade flow must not bridge wilderness, got %d" % int(res_iso.get("edge_count", -1)))
	# Adjacent Stone Age (era == 0) settlements without trade flow should not generate paved roads
	cache.update_settlements(PackedInt32Array([0, 1, 47]), PackedByteArray([2, 2, 0]), PackedByteArray([0, 0, 0]))
	var res_stone: Dictionary = cache.rebuild_if_dirty()
	_assert(int(res_stone.get("edge_count", -1)) == 0,
		"stone age settlements without trade flow should emit 0 cross-hex roads, got %d" % int(res_stone.get("edge_count", -1)))
