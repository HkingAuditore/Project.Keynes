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
	_test_u8_water_biome_sea_level_and_lazy_eval()
	_test_chunked_output()
	_test_frontage_connection()

	if _failures.is_empty():
		print("PASS: road_network_visual_test (11/11)")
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
	var notifications: Array[int] = []
	var on_change := func() -> void:
		notifications.append(layer.road_geometry().edge_cells.size())
	layer.geometry_changed.connect(on_change)
	for era in [-1, 0, 4, 4, 5, 0]:
		var result := intel.apply_snapshot({"cell_indices": [0, 1], "country_slots": [0, 0],
			"era_indices": [era, 0], "type_offsets": [0, 0, 0], "settlement_tiers": [2, 2]})
		_assert(result.ok, "valid settlement snapshot")
		layer.update_intel(intel, result.changed_cells)
		layer._flush_rebuild()
		_assert(layer.diagnostics().edge_count == int(era > 0),
			"roads must follow observed era changes without trade, era=%d" % era)
	_assert(notifications == [2, 0], "repeated intel, idle rebuilds and era-only repaint never signal new geometry")
	layer.geometry_changed.disconnect(on_change)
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
	var geometry := layer.road_geometry()
	_assert(geometry.edge_cells.size() == 6 and geometry.edge_offsets.size() == 4,
		"the off-tree road layer publishes one centerline per emitted edge")
	_assert(layer.changed_road_cells.has(0) and layer.changed_road_cells.has(3)
		and not layer.changed_road_cells.has(4), "road clearance targets only the new corridor")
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
	_assert(layer.road_geometry().edge_points.is_empty(), "market split clears old centerlines")
	_assert(layer.changed_road_cells.has(0) and layer.changed_road_cells.has(3),
		"deleting a corridor releases its ground for regrowth")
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
	var geometry: Dictionary = res.geometry
	var points: PackedVector2Array = geometry.edge_points
	var offsets: PackedInt32Array = geometry.edge_offsets
	var rows: PackedInt32Array = geometry.road_cell_offsets
	var incident: PackedInt32Array = geometry.road_cell_edges
	var cells: PackedInt32Array = geometry.edge_cells
	_assert(rows.size() == 49 and rows[0] == 0 and rows[-1] == cells.size()
		and incident.size() == cells.size(), "incidence index covers the entire grid")
	for cell in 48:
		var row := incident.slice(rows[cell], rows[cell + 1])
		_assert(row.size() <= 6, "each corridor search is bounded by the six neighbours")
		for edge in row:
			_assert((cells[2 * edge] == cell or cells[2 * edge + 1] == cell)
				and row.count(edge) == 1, "cell index references its own roads once")
	var bridges: PackedFloat32Array = res.bridges
	var vertices: PackedVector2Array = res.vertices
	var core_by_cell := {}
	var centers := {}
	for i in range(0, vertices.size(), 2):
		var mid := (vertices[i] + vertices[i + 1]) * 0.5
		centers[Vector2i((mid * 100.0).round())] = true
	for edge in offsets.size() - 1:
		for side in 2:
			var cell: int = geometry.edge_cells[edge * 2 + side]
			var core := points[offsets[edge + side] - side]
			if core_by_cell.has(cell):
				_assert(core.is_equal_approx(core_by_cell[cell]), "all grades meet at one plaza")
			core_by_cell[cell] = core
		for p in range(offsets[edge], offsets[edge + 1]):
			var key := Vector2i((points[p] * 100.0).round())
			var matched := centers.has(key)
			if not matched:
				for i in range(0, vertices.size(), 2):
					if points[p].distance_to((vertices[i] + vertices[i + 1]) * 0.5) < 0.0001:
						matched = true
						break
			_assert(matched, "published points lie on the final smoothed ribbon")
	for b in range(0, bridges.size(), 8):
		var center := Vector2(bridges[b], bridges[b + 1])
		var axis := Vector2(bridges[b + 2], bridges[b + 3])
		var found := false
		for edge in offsets.size() - 1:
			for p in range(offsets[edge], offsets[edge + 1] - 1):
				if center.distance_to((points[p] + points[p + 1]) * 0.5) > 0.0001:
					continue
				found = absf(axis.dot(points[p].direction_to(points[p + 1]))) > 0.999
				if found:
					break
			if found:
				break
		_assert(found, "published deck spans both banks along the bridge axis")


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
	var points: PackedVector2Array = res.geometry.edge_points
	_assert(points[0].distance_to(points[-1]) < HEX_SIZE * 2.5, "shared seam path remains unwrapped")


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


func _test_u8_water_biome_sea_level_and_lazy_eval() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(6, 6, false, false, false)
	var fw := 64
	var fh := 48
	var wd_u8 := PackedByteArray()
	var biome := PackedByteArray()
	var elev := PackedFloat32Array()
	wd_u8.resize(fw * fh)
	biome.resize(fw * fh)
	elev.resize(fw * fh)
	var world_w: float = float(cfg["flow_size_x"])
	var world_h: float = float(cfg["flow_size_y"])
	for py in fh:
		var wy := (float(py) / float(fh - 1)) * world_h
		for px in fw:
			var wx := (float(px) / float(fw - 1)) * world_w
			var o := py * fw + px
			elev[o] = 0.62
			biome[o] = 4 # Grassland
			wd_u8[o] = 0
			var ld := Vector2((wx - world_w * 0.5) / 52.0, (wy - world_h * 0.5) / 40.0).length()
			if ld < 1.0:
				wd_u8[o] = 180
				biome[o] = 18 # B_LAKE
	cfg["flow_w"] = fw
	cfg["flow_h"] = fh
	cfg["height_w"] = fw
	cfg["height_h"] = fh
	cfg["water_depth_buffer"] = wd_u8
	cfg["biome_buffer"] = biome
	cfg["height_buffer"] = elev
	cfg["sea_level"] = 0.55

	_assert(bool(cache.configure(cfg).get("ok", false)), "u8 water configure ok")
	var d0: Dictionary = cache.diagnostics()
	_assert(int(d0.get("evaluated_edges", -1)) == 0,
		"lazy configure must evaluate 0 edges before settlements exist, got %d" % int(d0.get("evaluated_edges", -1)))
	_populate_all(cache, 36, 2, 4)
	var res: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(res.get("ok", false)), "u8 water rebuild ok")
	_assert(int(res.get("bridge_count", -1)) == 0, "u8 lake + biome water must emit zero bridges")
	var d1: Dictionary = cache.diagnostics()
	_assert(int(d1.get("evaluated_edges", 0)) > 0, "rebuild lazily evaluates touched edges")


func _test_chunked_output() -> void:
	var cache: Object = ClassDB.instantiate(&"NativeRoadNetworkCache")
	var cfg := _build_grid_config(8, 4, false, false, false)
	cfg["chunked_output"] = true
	cfg["chunk_world_size"] = HEX_SIZE * 6.0
	_assert(bool(cache.configure(cfg).get("ok", false)), "chunked configure ok")
	_populate_all(cache, 32, 2, 4)
	var res: Dictionary = cache.rebuild_if_dirty()
	_assert(bool(res.get("ok", false)) and bool(res.get("changed", false)), "chunked rebuild ok")
	var chunks: Array = res.get("chunks", [])
	_assert(chunks.size() >= 2, "chunked_output splits wide map into multiple chunks, got %d" % chunks.size())
	var layer := RoadNetworkLayer.new()
	layer._ensure_materials()
	layer._ensure_nodes()
	var first: Dictionary = chunks.front()
	var key: int = first.key
	layer._apply_chunk_mesh(key, first, {})
	var mesh: Mesh = layer._chunk_nodes[1][key].mesh
	layer._apply_chunk_mesh(key, first, {})
	_assert(mesh != null and mesh == layer._chunk_nodes[1][key].mesh,
		"unchanged chunks keep their uploaded mesh")
	_assert(layer._bridge_nodes[0].multimesh == layer._bridge_nodes[2].multimesh,
		"wrap copies share a single bridge instance buffer")
	layer.free()


func _test_frontage_connection() -> void:
	var cache: Object = ClassDB.instantiate("NativeBuildingVisualCache")
	_assert(cache.configure({"cell_count": 3, "map_width": 3, "hex_size": HEX_SIZE,
		"cell_pos_x": PackedFloat32Array([0.0, SQRT3, SQRT3 * 2.0]),
		"cell_pos_y": PackedFloat32Array([0, 0, 0]), "type_to_archetype": PackedByteArray([5]),
		"quality": 2}).ok, "frontage cache configures")
	_assert(cache.submit_cells({"cell_indices": PackedInt32Array([0, 2]),
		"era_indices": PackedInt32Array([4, 4]), "is_water": PackedByteArray([0, 0]),
		"type_offsets": PackedInt32Array([0, 1, 2]), "type_indices": PackedInt32Array([0, 0]),
		"type_counts": PackedInt64Array([20, 20]), "settlement_tiers": PackedByteArray([6, 6])}).ok,
		"frontage fixture observes two settlements")
	_assert(cache.wait_idle(5000), "initial layouts finish")
	var original: Dictionary = cache.build_chunk(0, 4096)
	var points := PackedVector2Array([Vector2(1.25, -0.5), Vector2(4.25, -0.5),
		Vector2(6.25, 3.5), Vector2(11.25, 6), Vector2(SQRT3 * HEX_SIZE, 0)])
	var geometry := {"edge_cells": PackedInt32Array([0, 1]), "edge_offsets": PackedInt32Array([0, 5]),
		"edge_points": points, "edge_half_widths": PackedFloat32Array([0.8])}
	var layer := BuildingVisualLayer.new()
	layer._visual_cache = cache
	var roads := RoadNetworkLayer.new()
	layer.bind_road_network(roads)
	roads._geometry = geometry
	roads.geometry_changed.emit()
	_assert(cache.wait_idle(5000) and cache.diagnostics().planned_cells == 3
		and cache.diagnostics().cached_cells == 2, "only the observed, affected town replans")
	var layout: Dictionary = cache.build_chunk(0, 4096)
	var ground: PackedFloat32Array = layout.decal_buffer
	var bodies: PackedFloat32Array = layout.buffer
	var plaza := false
	var gate := false
	for i in range(0, ground.size(), 16):
		if ground[i + 14] == 0.0 and int(ground[i + 15] * 16.0) == 0:
			plaza = Vector2(ground[i + 3], ground[i + 7]).is_equal_approx(points[0])
	for i in range(0, bodies.size(), 16):
		if bodies[i + 14] != 0.0 or int(bodies[i + 15] * 32.0) != 19:
			continue
		var center := Vector2(bodies[i + 3], bodies[i + 7])
		var axis := Vector2(bodies[i], bodies[i + 4]).normalized()
		for p in points.size() - 1:
			var nearest := Geometry2D.get_closest_point_to_segment(center, points[p], points[p + 1])
			if center.distance_to(nearest) < 0.0001 and absf(axis.dot(points[p].direction_to(points[p + 1]))) < 0.0001:
				gate = true
	_assert(plaza and gate, "the plaza meets the road and the gate straddles its actual bend")
	var bad := geometry.duplicate()
	bad.edge_offsets = PackedInt32Array([0, 99])
	_assert(not cache.update_road_geometry(bad).ok and cache.update_road_geometry(geometry).affected == 0,
		"invalid geometry cannot displace the previous plan or queue a retry")
	roads._geometry = {}
	roads.geometry_changed.emit()
	_assert(cache.wait_idle(5000) and cache.diagnostics().planned_cells == 4,
		"removing the road replans only its known endpoint")
	var restored: Dictionary = cache.build_chunk(0, 4096)
	_assert(original.buffer == restored.buffer and original.decal_buffer == restored.decal_buffer,
		"losing road knowledge restores the original deterministic layout")
	cache.shutdown()
	layer.free()
	roads.free()
