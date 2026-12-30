extends SceneTree


func _init() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("visual_tile_native_bake_test: SKIP (DCWorldExt unavailable)")
		quit(0)
		return
	var ext := DCWorldExt.new()
	if not ext.has_method("run_bake_visual_tile_layer_pass"):
		push_error("visual_tile_native_bake_test: visual tile method missing")
		quit(1)
		return
	var knobs := _make_knobs()
	var no_hashes: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
	var diagnostic_knobs := knobs.duplicate()
	diagnostic_knobs["include_hashes"] = true
	var first: Dictionary = ext.run_bake_visual_tile_layer_pass(diagnostic_knobs)
	var second: Dictionary = ext.run_bake_visual_tile_layer_pass(diagnostic_knobs)
	for result in [no_hashes, first, second]:
		if bool(result.get("fallback", true)):
			push_error("visual_tile_native_bake_test: native fallback: %s" % result.get("reason", "?"))
			quit(1)
			return
	if not no_hashes.get("hashes", {}).is_empty() or no_hashes.get("profile", {}).has("hash"):
		push_error("visual_tile_native_bake_test: default bake ran the hash pass")
		quit(1)
		return
	var hashes: Dictionary = first.get("hashes", {})
	var expected := {
		"height": 20 * 20 * 4,
		"terrain_normal": 20 * 20 * 4,
		"terrain_relief": 20 * 20 * 4,
		"map_index": 20 * 20 * 4,
		"water_depth": 20 * 20 * 4,
		"terrain_detail": 20 * 20,
		"edge_neighbor": 20 * 20 * 2,
		"edge_distance": 20 * 20 * 4,
	}
	if first.has("boundary_warp"):
		expected["boundary_warp"] = 20 * 20 * 2
	for field in expected:
		var data: PackedByteArray = first.get(field, PackedByteArray())
		if data.size() != int(expected[field]):
			push_error("visual_tile_native_bake_test: %s size=%d expected=%d (height-flow-pack: rebuild gdext if height still N*2)" % [
				field, data.size(), int(expected[field])])
			quit(1)
			return
		if not hashes.has(field) or data != no_hashes.get(field):
			push_error("visual_tile_native_bake_test: incorrect hash or default payload for %s" % field)
			quit(1)
			return
	if first.has("flow") and PackedByteArray(first.get("flow")).size() > 0:
		push_error("visual_tile_native_bake_test: separate flow payload still present; expected packed into height.B")
		quit(1)
		return
	if hashes != second.get("hashes", {}):
		push_error("visual_tile_native_bake_test: deterministic hashes differ")
		quit(1)
		return
	if bool(first.get("csr_emitted", true)):
		push_error("visual_tile_native_bake_test: high-resolution CSR was emitted")
		quit(1)
		return
	if not _test_border_gutters(ext):
		quit(1)
		return
	if not _test_surface_horizon(ext):
		quit(1)
		return
	if not _test_static_relief_payload(first):
		quit(1)
		return
	if not _test_valley_occlusion(ext):
		quit(1)
		return
	if not _test_procedural_detail(ext):
		quit(1)
		return
	var ss_knobs: Dictionary = knobs.duplicate(true)
	ss_knobs["relief_supersample"] = 2
	var ss: Dictionary = ext.run_bake_visual_tile_layer_pass(ss_knobs)
	if PackedByteArray(ss.get("terrain_relief", PackedByteArray())).size() != 40 * 40 * 4 \
			or PackedByteArray(ss.get("terrain_normal", PackedByteArray())).size() != 20 * 20 * 4:
		push_error("visual_tile_native_bake_test: relief_supersample=2 payload sizes wrong")
		quit(1)
		return
	if not _test_normal_resolution_invariance(ext):
		quit(1)
		return
	if not _test_normal_map_size_invariance(ext):
		quit(1)
		return
	if not _test_edge_distance_resolution_invariance(ext):
		quit(1)
		return
	if not _test_canal_height_alpha_and_partial_payload(ext):
		quit(1)
		return
	if not _test_river_surface():
		quit(1)
		return
	if ext.has_method("run_resample_visual_horizon_layer_pass"):
		if not _test_horizon_resample(ext):
			quit(1)
			return
	else:
		print("visual_tile_native_bake_test: horizon resample SKIP (stale DLL)")
	print("visual_tile_native_bake_test: PASS %s" % JSON.stringify(hashes))
	quit(0)


# 平地上向东的河流转弯后入湖。比较同一片区域的单图/瓦片相位，
# 同时对照无河版本的每个岸线样本，防止滤波把河弯读作海岸。
func _test_river_surface() -> bool:
	var ext := DCWorldExt.new()
	var knobs := _make_knobs(6, 4)
	knobs.merge({"width": 180, "height": 90, "size_x": 90.0, "size_y": 45.0,
		"wrap_period_x": sqrt(3.0) * 60.0, "sdf_max_dist_px": 0.65,
		"river_stroke_hex_factor": 0.055}, true)
	knobs.cell_terrain[17] = 18
	knobs.cell_elevation[17] = 0.55
	var reference: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
	var topo := {"width": 6, "height": 4, "terrain_arr": knobs.cell_terrain,
		"elevation_arr": knobs.cell_elevation, "q_arr": PackedInt32Array(),
		"r_arr": PackedInt32Array(), "has_river_arr": PackedByteArray(),
		"river_flow_arr": PackedFloat32Array(), "river_downstream_arr": PackedInt32Array()}
	var route := [6, 7, 8, 9, 16, 17]
	for i in 24:
		var row := floori(i / 6.0)
		topo.q_arr.append(i % 6 - floori(row / 2.0))
		topo.r_arr.append(row)
		var step := route.find(i)
		var active := step >= 0 and step < route.size() - 1
		topo.has_river_arr.append(int(active))
		topo.river_flow_arr.append(0.94 if active else 0.0)
		topo.river_downstream_arr.append(route[step + 1] if active else -1)
	if not ext.restuff_generation_river_cache(topo).ok:
		push_error("visual_tile_native_bake_test: river fixture rejected")
		return false
	var tiled: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
	# 大地图的基线像素更稀，不能把河岸抗锯齿带也按基线倍率放大。
	var coarse := knobs.duplicate()
	coarse.baseline_width = 6
	coarse.baseline_height = 4
	coarse.sdf_max_dist_px = 3.5
	var large_map: Dictionary = ext.run_bake_visual_tile_layer_pass(coarse)
	if large_map.fallback or large_map.river_sdf_max_dist_px > coarse.sdf_max_dist_px:
		push_error("visual_tile_native_bake_test: river edge grows with baseline pixel size")
		return false
	var refresh := knobs.duplicate()
	refresh.canal_refresh_only = true
	var geometry: Dictionary = ext.run_bake_visual_tile_layer_pass(refresh)
	if tiled.fallback or geometry.fallback or geometry.height != tiled.height:
		push_error("visual_tile_native_bake_test: river styling changed height, flow or canal geometry")
		return false
	knobs.legacy_surface_only = true
	var single: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
	if reference.fallback or single.fallback or tiled.edge_distance != single.edge_distance:
		push_error("visual_tile_native_bake_test: single/tiled river fields differ")
		return false
	var edges: PackedByteArray = tiled.edge_distance
	var original: PackedByteArray = reference.edge_distance
	# 同一段在相邻经度副本、半幅裁剪后仍使用整条河的起始里程。
	knobs.origin_x = knobs.wrap_period_x + 24.0
	knobs.size_x = 20.0
	knobs.width = 40
	var cropped: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
	if cropped.fallback:
		push_error("visual_tile_native_bake_test: wrapped river crop failed")
		return false
	var crop: PackedByteArray = cropped.edge_distance
	var inward := 0
	var outward := 0
	var lake := 0
	var downstream := 0.0
	for y in 90:
		var previous := Vector2.ZERO
		for x in 180:
			var pos := (y * 180 + x) * 4 + 2
			var profile := Vector2(edges[pos], edges[pos + 1])
			if x >= 48 and x < 88 and tiled.height[pos] >= 128:
				var other := (y * 40 + x - 48) * 4 + 2
				if profile.y <= profile.x or profile.distance_to(Vector2(crop[other], crop[other + 1])) > 1.5:
					push_error("visual_tile_native_bake_test: missing or discontinuous river phase at %d,%d" % [x, y])
					return false
			if profile.y <= profile.x:
				if original[pos] != edges[pos] or original[pos + 1] != edges[pos + 1]:
					push_error("visual_tile_native_bake_test: changed water/lake fractions")
					return false
				lake += int(profile.y > 0)
				previous = Vector2.ZERO
				continue
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var nb := (clampi(y + oy, 0, 89) * 180 + clampi(x + ox, 0, 179)) * 4 + 2
					if original[nb] != 0 or original[nb + 1] != 0:
						push_error("visual_tile_native_bake_test: river overlaps bilinear shore footprint")
						return false
			var phase := profile - Vector2(64.0, 191.0)
			inward += int(phase.length() > 37.0)
			outward += int(phase.length() < 25.0)
			if x > 40 and x < 100:
				downstream += previous.cross(phase.normalized())
			previous = phase.normalized()
	if lake == 0 or inward == 0 or outward == 0 or downstream <= 0.0:
		push_error("visual_tile_native_bake_test: lake=%d inner=%d outer=%d downstream=%.3f"
			% [lake, inward, outward, downstream])
		return false
	return true


# 分地形细节坡度 / 海岸邻域 / 水面软权重：全陆地的倾斜平原应有非零细节坡度，
# 且不会出现水邻域与水面类别权重。
func _test_static_relief_payload(result: Dictionary) -> bool:
	var relief: PackedByteArray = result.get("terrain_relief", PackedByteArray())
	var edge: PackedByteArray = result.get("edge_distance", PackedByteArray())
	var water: PackedByteArray = result.get("water_depth", PackedByteArray())
	var max_dev := 0
	for i in range(relief.size()):
		max_dev = maxi(max_dev, absi(int(relief[i]) - 128))
	if max_dev < 2:
		push_error("visual_tile_native_bake_test: terrain_relief is flat (max deviation %d)" % max_dev)
		return false
	for i in range(int(edge.size() / 4)):
		if edge[i * 4 + 2] != 0 or edge[i * 4 + 3] != 0 or water[i * 4 + 1] != 0 \
				or water[i * 4 + 2] != 0 or water[i * 4 + 3] != 0:
			push_error("visual_tile_native_bake_test: land-only tile reports water neighbours")
			return false
	return true


# Same height, slope and biome at the centre. Only the two flanks differ.
func _test_valley_occlusion(ext: Object) -> bool:
	var knobs := _make_knobs()
	knobs.merge({"width": 40, "height": 30, "wrap_period_x": 0.0,
		"baseline_origin_x": 0.0, "baseline_origin_y": 0.0,
		"baseline_size_x": 40.0, "baseline_size_y": 30.0}, true)
	var levels := PackedInt32Array()
	for form in [-1.0, 0.0, 1.0]:
		var heights: PackedFloat32Array = knobs.baseline_height_buffer
		for i in heights.size():
			var dx := absf((float(i % 32) + 0.5) / 32.0 - 0.5)
			heights[i] = 0.82 + form * 0.12 * smoothstep(0.04, 0.23, dx)
		knobs.baseline_height_buffer = heights
		var baked: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
		if baked.fallback:
			push_error("visual_tile_native_bake_test: valley fixture failed")
			return false
		levels.append(baked.edge_distance[(15 * 40 + 20) * 4 + 1])
	if levels[2] <= maxi(levels[0], levels[1]) + 32:
		push_error("visual_tile_native_bake_test: valley needs more occlusion than ridge and plain %s" % [levels])
		return false
	return true


func _test_normal_resolution_invariance(ext: Object) -> bool:
	var low := _make_knobs()
	low["wrap_period_x"] = 0.0
	low["origin_x"] = 0.0
	low["origin_y"] = 0.0
	low["size_x"] = 40.0
	low["size_y"] = 30.0
	low["baseline_origin_x"] = 0.0
	low["baseline_origin_y"] = 0.0
	low["baseline_size_x"] = 40.0
	low["baseline_size_y"] = 30.0
	low.erase("normal_radius_px")
	var baseline: PackedFloat32Array = low["baseline_height_buffer"]
	var baseline_width: int = int(low["baseline_width"])
	var baseline_height: int = int(low["baseline_height"])
	for y in range(baseline_height):
		for x in range(baseline_width):
			baseline[y * baseline_width + x] = 0.66 + 0.28 * \
				float(x) / float(baseline_width - 1)
	low["baseline_height_buffer"] = baseline
	var high: Dictionary = low.duplicate(true)
	high["width"] = int(low["width"]) * 2
	high["height"] = int(low["height"]) * 2

	var low_result: Dictionary = ext.run_bake_visual_tile_layer_pass(low)
	var high_result: Dictionary = ext.run_bake_visual_tile_layer_pass(high)
	if bool(low_result.get("fallback", true)) or bool(high_result.get("fallback", true)):
		push_error("visual_tile_native_bake_test: normal invariance bake failed")
		return false
	var low_nx := _average_normal_x(
		low_result, int(low["width"]), int(low["height"]))
	var high_nx := _average_normal_x(
		high_result, int(high["width"]), int(high["height"]))
	if absf(low_nx - high_nx) > 2.5 / 255.0:
		push_error("visual_tile_native_bake_test: normal changed with resolution low=%.6f high=%.6f" % [
			low_nx, high_nx])
		return false
	if int(high_result.get("normal_radius_x_px", 0)) \
			<= int(low_result.get("normal_radius_x_px", 0)):
		push_error("visual_tile_native_bake_test: normal world radius was not preserved")
		return false
	if absf(float(low_result.get("normal_sample_radius_hex", 0.0)) - 0.35) > 1e-6 \
			or absf(float(low_result.get("normal_height_scale_hex", 0.0)) - 2.60) > 1e-6:
		push_error("visual_tile_native_bake_test: hex normal contract missing")
		return false
	return true


func _average_normal_x(result: Dictionary, width: int, height: int) -> float:
	var data: PackedByteArray = result.get("terrain_normal", PackedByteArray())
	var x0: int = int(width / 4)
	var x1: int = width - x0
	var y0: int = int(height / 4)
	var y1: int = height - y0
	var total := 0.0
	var count := 0
	for y in range(y0, y1):
		for x in range(x0, x1):
			total += float(data[(y * width + x) * 4]) / 255.0 * 2.0 - 1.0
			count += 1
	return total / float(maxi(count, 1))


func _test_normal_map_size_invariance(ext: Object) -> bool:
	var results: Array[Dictionary] = []
	for map_size in [Vector2(40.0, 30.0), Vector2(60.0, 45.0), Vector2(100.0, 75.0)]:
		var knobs := _make_knobs(20, 16)
		knobs["origin_x"] = 40.0
		knobs["origin_y"] = 40.0
		knobs["procedural_detail_gain"] = 0.0
		knobs["wrap_period_x"] = 0.0
		knobs["size_x"] = map_size.x
		knobs["size_y"] = map_size.y
		knobs["baseline_origin_x"] = 0.0
		knobs["baseline_origin_y"] = 0.0
		knobs["baseline_size_x"] = map_size.x + 80.0
		knobs["baseline_size_y"] = map_size.y + 80.0
		var baseline: PackedFloat32Array = knobs["baseline_height_buffer"]
		var bw := int(knobs["baseline_width"])
		var bh := int(knobs["baseline_height"])
		for y in range(bh):
			for x in range(bw):
				# Hold the world-space slope fixed while the map grows. A fixed
				# normalized rise would describe a flatter mountain on a larger map.
				var world_x: float = (map_size.x + 80.0) * (float(x) + 0.5) / float(bw)
				baseline[y * bw + x] = 0.68 + 0.001 * world_x
		knobs["baseline_height_buffer"] = baseline
		var result: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
		if bool(result.get("fallback", true)):
			push_error("visual_tile_native_bake_test: map-size normal bake failed")
			return false
		results.append(result)
	var reference := _average_normal_x(results[0], 20, 20)
	# The fixture stays entirely above sea level and away from map edges.
	# Assert the actual tilt too, so an accidentally flat plane cannot pass.
	var expected := -0.021 / sqrt(1.0 + 0.021 * 0.021)
	if absf(reference - expected) > 3.0 / 255.0:
		push_error("visual_tile_native_bake_test: plane normal does not match its physical slope")
		return false
	for i in range(1, results.size()):
		var value := _average_normal_x(results[i], 20, 20)
		if absf(value - reference) > 3.0 / 255.0:
			push_error("visual_tile_native_bake_test: normal changed with map bounds ref=%.6f got=%.6f" % [reference, value])
			return false
	return true


func _test_edge_distance_resolution_invariance(ext: Object) -> bool:
	var low := _make_knobs()
	low["wrap_period_x"] = 0.0
	low["origin_x"] = 0.0
	low["origin_y"] = 0.0
	low["size_x"] = 40.0
	low["size_y"] = 30.0
	var high: Dictionary = low.duplicate(true)
	# An odd scale factor makes every low-resolution texel center coincide with
	# one high-resolution texel center, so this compares identical world points.
	high["width"] = int(low["width"]) * 3
	high["height"] = int(low["height"]) * 3

	var low_result: Dictionary = ext.run_bake_visual_tile_layer_pass(low)
	var high_result: Dictionary = ext.run_bake_visual_tile_layer_pass(high)
	if bool(low_result.get("fallback", true)) or bool(high_result.get("fallback", true)):
		push_error("visual_tile_native_bake_test: edge-distance invariance bake failed")
		return false
	if String(low_result.get("edge_distance_units", "")) != "normalized_hex_center_gap" \
			or absf(float(low_result.get("edge_distance_saturate_hex", 0.0)) - 0.90) > 1e-6:
		push_error("visual_tile_native_bake_test: edge-distance world-unit contract missing")
		return false

	var low_distance: PackedByteArray = low_result.get("edge_distance", PackedByteArray())
	var high_distance: PackedByteArray = high_result.get("edge_distance", PackedByteArray())
	var low_neighbor: PackedByteArray = low_result.get("edge_neighbor", PackedByteArray())
	var high_neighbor: PackedByteArray = high_result.get("edge_neighbor", PackedByteArray())
	var low_width: int = int(low["width"])
	var low_height: int = int(low["height"])
	var high_width: int = int(high["width"])
	for y in range(low_height):
		for x in range(low_width):
			var low_index := y * low_width + x
			var high_index := (y * 3 + 1) * high_width + (x * 3 + 1)
			if absi(int(low_distance[low_index * 4]) - int(high_distance[high_index * 4])) > 1:
				push_error("visual_tile_native_bake_test: edge distance changed with resolution")
				return false
			for channel in range(2):
				if low_neighbor[low_index * 2 + channel] != high_neighbor[high_index * 2 + channel]:
					push_error("visual_tile_native_bake_test: edge neighbor changed with resolution")
					return false
	return true


func _test_canal_height_alpha_and_partial_payload(ext: Object) -> bool:
	var plain_knobs := _make_knobs()
	var canal_knobs: Dictionary = plain_knobs.duplicate(true)
	var mask: PackedByteArray = canal_knobs["cell_canal_edge_mask"]
	mask[4] = 1 << 0
	mask[5] = 1 << 3
	canal_knobs["cell_canal_edge_mask"] = mask
	canal_knobs["canal_refresh_only"] = true
	var plain: Dictionary = ext.run_bake_visual_tile_layer_pass(plain_knobs)
	var canal: Dictionary = ext.run_bake_visual_tile_layer_pass(canal_knobs)
	if bool(plain.get("fallback", true)) or bool(canal.get("fallback", true)):
		push_error("visual_tile_native_bake_test: canal bake fallback")
		return false
	if canal.has("map_index") or canal.has("water_depth") or canal.has("terrain_relief") \
			or canal.has("terrain_detail") or canal.has("edge_neighbor"):
		push_error("visual_tile_native_bake_test: canal refresh uploaded non-height fields")
		return false
	var plain_height: PackedByteArray = plain.get("height", PackedByteArray())
	var canal_height: PackedByteArray = canal.get("height", PackedByteArray())
	var canal_pixels := 0
	var carved_pixels := 0
	for pixel in range(int(mini(plain_height.size(), canal_height.size()) / 4)):
		var offset := pixel * 4
		if canal_height[offset + 3] > 0:
			canal_pixels += 1
		var before := (int(plain_height[offset]) << 8) | int(plain_height[offset + 1])
		var after := (int(canal_height[offset]) << 8) | int(canal_height[offset + 1])
		if after < before:
			carved_pixels += 1
	if canal_pixels <= 0 or carved_pixels <= 0:
		push_error("visual_tile_native_bake_test: canal SDF/carve absent pixels=%d carved=%d" % [
			canal_pixels, carved_pixels])
		return false
	return true


# 基线程序高度存在时，tile 高度 = 基线 + (tile 程序高度 − 基线程序高度)；gain=0 等同未提供。
func _test_procedural_detail(ext: Object) -> bool:
	var plain_knobs := _make_knobs()
	var detail_knobs: Dictionary = plain_knobs.duplicate(true)
	detail_knobs["baseline_procedural_height_buffer"] = plain_knobs["baseline_height_buffer"]
	var off_knobs: Dictionary = detail_knobs.duplicate(true)
	off_knobs["procedural_detail_gain"] = 0.0
	var plain: Dictionary = ext.run_bake_visual_tile_layer_pass(plain_knobs)
	var detail: Dictionary = ext.run_bake_visual_tile_layer_pass(detail_knobs)
	var off: Dictionary = ext.run_bake_visual_tile_layer_pass(off_knobs)
	if bool(plain.get("fallback", true)) or bool(detail.get("fallback", true)) \
			or bool(off.get("fallback", true)):
		push_error("visual_tile_native_bake_test: procedural detail bake fallback")
		return false
	var plain_height: PackedByteArray = plain.get("height", PackedByteArray())
	if PackedByteArray(off.get("height", PackedByteArray())) != plain_height:
		push_error("visual_tile_native_bake_test: procedural_detail_gain=0 changed height")
		return false
	var detail_height: PackedByteArray = detail.get("height", PackedByteArray())
	var changed := 0
	for pixel in range(int(plain_height.size() / 4)):
		if plain_height[pixel * 4] != detail_height[pixel * 4] \
				or plain_height[pixel * 4 + 1] != detail_height[pixel * 4 + 1]:
			changed += 1
	if changed == 0:
		push_error("visual_tile_native_bake_test: procedural detail did not reach tile height")
		return false
	return true


func _test_horizon_resample(ext: Object) -> bool:
	var source := PackedByteArray()
	source.resize(4 * 2 * 4)
	for y in range(2):
		for x in range(4):
			var offset := (y * 4 + x) * 4
			for channel in range(4):
				source[offset + channel] = x * 32 + y * 8 + channel
	var knobs := {
		"generation_id": 29,
		"layer_id": 3,
		"source_data": source,
		"source_width": 4,
		"source_height": 2,
		"source_origin_x": 0.0,
		"source_origin_y": 0.0,
		"source_size_x": 4.0,
		"source_size_y": 2.0,
		"width": 6,
		"height": 2,
		"origin_x": -1.0,
		"origin_y": 0.0,
		"size_x": 6.0,
		"size_y": 2.0,
		"wrap_period_x": 4.0,
	}
	var first: Dictionary = ext.run_resample_visual_horizon_layer_pass(knobs)
	var second: Dictionary = ext.run_resample_visual_horizon_layer_pass(knobs)
	if bool(first.get("fallback", true)) or bool(second.get("fallback", true)):
		push_error("visual_tile_native_bake_test: horizon resample fallback: %s / %s" % [
			first.get("reason", "?"), second.get("reason", "?")])
		return false
	var data: PackedByteArray = first.get("data", PackedByteArray())
	if data.size() != 6 * 2 * 4:
		push_error("visual_tile_native_bake_test: horizon resample size=%d" % data.size())
		return false
	if first.get("hash", 0) != second.get("hash", 1):
		push_error("visual_tile_native_bake_test: horizon resample hash differs")
		return false
	if int(first.get("generation_id", -1)) != 29 or int(first.get("layer_id", -1)) != 3:
		push_error("visual_tile_native_bake_test: horizon resample identity mismatch")
		return false
	# The physical row covers [-1, 5). Its two gutter samples must wrap to
	# source columns 3 and 0 respectively.
	for y in range(2):
		var first_dst := (y * 6) * 4
		var last_dst := (y * 6 + 5) * 4
		var source_last := (y * 4 + 3) * 4
		var source_first := (y * 4) * 4
		for channel in range(4):
			if data[first_dst + channel] != source[source_last + channel] \
					or data[last_dst + channel] != source[source_first + channel]:
				push_error("visual_tile_native_bake_test: horizon wrap gutter mismatch")
				return false
	return true


func _make_knobs(map_width: int = 4, map_height: int = 3) -> Dictionary:
	var n_cells := map_width * map_height
	var elevation := PackedFloat32Array()
	var moisture := PackedFloat32Array()
	var terrain := PackedByteArray()
	var vegetation := PackedByteArray()
	var cover := PackedByteArray()
	var water_depth := PackedFloat32Array()
	var landform := PackedByteArray()
	var offset_to_index := PackedInt32Array()
	var canal_mask := PackedByteArray()
	var cell_pos_x := PackedFloat32Array()
	var cell_pos_y := PackedFloat32Array()
	var neighbors := PackedInt32Array()
	elevation.resize(n_cells)
	moisture.resize(n_cells)
	terrain.resize(n_cells)
	vegetation.resize(n_cells)
	cover.resize(n_cells)
	water_depth.resize(n_cells)
	landform.resize(n_cells)
	offset_to_index.resize(n_cells)
	canal_mask.resize(n_cells)
	cell_pos_x.resize(n_cells)
	cell_pos_y.resize(n_cells)
	neighbors.resize(n_cells * 6)
	neighbors.fill(-1)
	for i in range(n_cells):
		elevation[i] = 0.68 + float(i % map_width) * 0.025
		moisture[i] = 0.45
		terrain[i] = 2
		vegetation[i] = 0
		cover[i] = 0
		water_depth[i] = 0.0
		landform[i] = 0
		offset_to_index[i] = i
		var row: int = floori(float(i) / float(map_width))
		var col: int = i % map_width
		var q: int = col - int((row - (row & 1)) / 2)
		cell_pos_x[i] = 1.7320508 * (float(q) + float(row) * 0.5)
		cell_pos_y[i] = 1.5 * float(row)
	neighbors[4 * 6] = 5
	neighbors[5 * 6 + 3] = 4
	var baseline_width := 32
	var baseline_height := 16
	var baseline := PackedFloat32Array()
	var baseline_flow := PackedFloat32Array()
	var baseline_water := PackedByteArray()
	baseline.resize(baseline_width * baseline_height)
	baseline_flow.resize(baseline.size())
	baseline_water.resize(baseline.size())
	for y in range(baseline_height):
		for x in range(baseline_width):
			var index := y * baseline_width + x
			baseline[index] = 0.68 + float(x) / float(baseline_width - 1) * 0.08
			baseline_flow[index] = 0.0
			baseline_water[index] = 0
	return {
		"generation_id": 11,
		"layer_id": 0,
		"width": 20,
		"height": 20,
		"origin_x": 0.0,
		"origin_y": 0.0,
		"size_x": 40.0,
		"size_y": 30.0,
		"map_width": map_width,
		"map_height": map_height,
		"n_cells": n_cells,
		"hex_size": 10.0,
		"seed": 12345,
		"wrap_period_x": 69.282032,
		"sea_level": 0.64,
		"cell_elevation": elevation,
		"cell_moisture": moisture,
		"cell_terrain": terrain,
		"cell_vegetation": vegetation,
		"cell_cover": cover,
		"cell_water_depth": water_depth,
		"cell_landform": landform,
		"cell_canal_edge_mask": canal_mask,
		"cell_pos_x": cell_pos_x,
		"cell_pos_y": cell_pos_y,
		"neighbor_indices": neighbors,
		"offset_to_index": offset_to_index,
		"baseline_width": baseline_width,
		"baseline_height": baseline_height,
		"baseline_origin_x": -10.0,
		"baseline_origin_y": -10.0,
		"baseline_size_x": 90.0,
		"baseline_size_y": 50.0,
		"baseline_height_buffer": baseline,
		"baseline_flow_buffer": baseline_flow,
		"baseline_water_depth_buffer": baseline_water,
		"algorithm_halo_px": 8,
		"residual_amp": 0.0,
		"river_stroke_hex_factor": 0.035,
		"sdf_max_dist_px": 5.0,
		"shore_carve_amp": 0.06,
		"shore_carve_band": 6,
		"coast_sdf_max_dist_px": 12.0,
		"normal_radius_px": 2,
		"normal_slope_gain": 8.0,
		"normal_sample_radius_hex": 0.35,
		"normal_height_scale_hex": 2.60,
	}


func _test_surface_horizon(ext: DCWorldExt) -> bool:
	const Layers = preload("res://scripts/rendering/bakers/surface_horizon_layers.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260718
	for size: Vector2i in [Vector2i.ONE, Vector2i(1, 7), Vector2i(9, 1), Vector2i(129, 75)]:
		var raw := PackedByteArray()
		raw.resize(size.x * size.y * 4)
		for i in raw.size():
			raw[i] = rng.randi() & 255
		var world := WorldData.new()
		world.terrain_horizon_tex = ImageTexture.create_from_image(
			Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, raw))
		var knobs := _make_knobs()
		var source := Layers.attach_source(world, knobs, 1.309)
		var bundle: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
		for target: Vector2i in [size, Vector2i(23, 13)]:
			var actual := Layers.from_bundle(bundle, source, target)
			var expected := Layers._make_surface_horizon_layers(world, target, 1.309)
			if actual.size() != 4 or not actual[3] or not expected[3]:
				push_error("Missing native horizon layers for %s" % size)
				return false
			for layer in 3:
				if actual[layer].get_data() != expected[layer].get_data():
					push_error("Horizon mismatch %s -> %s layer %d" % [size, target, layer])
					return false
		bundle.erase("surface_dir1")
		if not Layers.from_bundle(bundle, source, size).is_empty():
			push_error("Partial horizon response must use the script fallback")
			return false
		knobs["surface_horizon_width"] = size.x + 1
		if ext.run_bake_visual_tile_layer_pass(knobs).has("surface_gi_sky"):
			push_error("Invalid packed horizon size accepted")
			return false
	return true


func _test_border_gutters(ext: DCWorldExt) -> bool:
	var knobs := _make_knobs(8, 6)
	var period := 8.0 * sqrt(3.0) * 22.0
	var step := period/320.0
	knobs.merge({"width":168, "height":180, "origin_y":-8.0, "size_y":180.0*step,
		"hex_size":22.0, "size_x":step*168.0, "wrap_period_x":period,
		"border_warp_amp":0.4, "border_warp_high_amp_ratio":0.55}, true)
	for seed_value in [20260727, 90421, 1937]:
		knobs.seed = seed_value
		knobs.origin_y = -8.0
		knobs.origin_x = -4.0*step
		var a: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
		knobs.origin_x = 156.0*step
		var b: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
		knobs.origin_y += 172.0 * step
		var below: Dictionary = ext.run_bake_visual_tile_layer_pass(knobs)
		for tile in [a, b, below]:
			if tile.get("border_unresolved_texels", -1) != 0 or tile.get("border_repaired_texels", 0) <= 0:
				push_error("missing or incomplete border correction")
				return false
		for field in ["boundary_warp", "border_warp", "map_index"]:
			var stride := 2 if field != "map_index" else 4
			var left: PackedByteArray = a[field]
			var right: PackedByteArray = b[field]
			var lower: PackedByteArray = below[field]
			var row_bytes := 168 * stride
			if right.slice(172 * row_bytes) != lower.slice(0, 8 * row_bytes):
				push_error("vertical border gutter mismatch %s seed=%d" % [field, seed_value])
				return false
			for y in 180:
				var i := y*168*stride
				var j := i+160*stride
				if left.slice(i,i+8*stride) != right.slice(j,j+8*stride) or left.slice(j,j+8*stride) != right.slice(i,i+8*stride):
					push_error("border gutter mismatch %s seed=%d row=%d" % [field,seed_value,y])
					return false
	return true
