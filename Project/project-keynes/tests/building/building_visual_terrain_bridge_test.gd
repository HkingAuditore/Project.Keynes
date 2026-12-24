extends SceneTree

## Verifies pixel-exact ocean/lake water avoidance, steep-cliff veto, shoreline-
## snapped coastal quays, cross-river bridge spans (Form::kBridge = 20),
## full terrain-pack cache-vs-chunk byte parity, and Rule 6 malformed refusals.

const EconomyCatalogScript = preload("res://scripts/economy/economy_catalog.gd")
const BuildingVisualLayerScript = preload("res://scripts/rendering/building_visual_layer.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not ClassDB.class_exists("DCWorldExt") or not ClassDB.class_exists("NativeBuildingVisualCache"):
		_expect("native building visual extension is loaded", false)
		quit(1)
		return
	var catalog := EconomyCatalogScript.compile_native_catalog()
	var layer: BuildingVisualLayer = BuildingVisualLayerScript.new()
	layer.configure_catalog(catalog)
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	var ids := catalog.building_type_ids as PackedStringArray
	var textile := ids.find("textile_mill")
	var base := {
		"cell_indices": PackedInt32Array([0]),
		"cell_pos_x": PackedFloat32Array([0.0]),
		"cell_pos_y": PackedFloat32Array([0.0]),
		"type_offsets": PackedInt32Array([0, 1]),
		"type_indices": PackedInt32Array([textile]),
		"type_counts": PackedInt64Array([120]),
		"era_indices": PackedInt32Array([6]),
		"is_water": PackedByteArray([0]),
		"settlement_tiers": PackedByteArray([6]),
		"living_levels": PackedByteArray([4]),
		"rich_buckets": PackedByteArray([2]),
		"poor_buckets": PackedByteArray([1]),
		"coast_mask": PackedByteArray([0]),
		"terrain_slope": PackedByteArray([32]),
		"slope_dir": PackedByteArray([32]),
		"region_style": PackedByteArray([1]),
		"neighbor_settlement_mask": PackedByteArray([1]),
		"type_to_archetype": layer._type_to_archetype,
		"type_to_family": layer._type_to_family,
		"type_to_scale": layer._type_to_scale,
		"type_to_grade": layer._type_to_grade,
		"quality": 2, "instance_cap": 4096, "hex_size": 22.0, "cell_count": 4,
	}
	var w := 48
	var h := 48
	var domain := {
		"flow_w": w, "flow_h": h, "height_w": w, "height_h": h,
		"flow_origin_x": -24.0, "flow_origin_y": -24.0,
		"flow_size_x": 48.0, "flow_size_y": 48.0, "sea_level": 0.42,
	}

	# 1. Curved bay cutting inside the east half of a land hex (world x >= 5.0).
	var wd := PackedByteArray()
	wd.resize(w * h)
	var bio := PackedByteArray()
	bio.resize(w * h)
	bio.fill(3) # B_GRASSLAND
	for y in h:
		for x in w:
			var wx := -24.0 + 48.0 * float(x) / float(w - 1)
			if wx >= 5.0:
				wd[y * w + x] = 200
				bio[y * w + x] = 1 # B_COAST
	var control_knobs := base.duplicate(true)
	control_knobs["coast_mask"] = PackedByteArray([0])
	control_knobs["neighbor_settlement_mask"] = PackedByteArray([8])
	var control_bay: Dictionary = ext.bake_building_visual_chunk(control_knobs)
	var ctrl_buf := PackedFloat32Array(control_bay.get("buffer", PackedFloat32Array()))
	var ctrl_max_x := -999.0
	for i in range(int(ctrl_buf.size() / 16)):
		ctrl_max_x = maxf(ctrl_max_x, ctrl_buf[i * 16 + 3])

	var bay_knobs := base.duplicate(true)
	bay_knobs.merge(domain, true)
	bay_knobs["coast_mask"] = PackedByteArray([1])
	bay_knobs["neighbor_settlement_mask"] = PackedByteArray([8])
	bay_knobs["water_depth_buffer"] = wd
	bay_knobs["biome_buffer"] = bio
	var bay: Dictionary = ext.bake_building_visual_chunk(bay_knobs)
	var bay_buf := PackedFloat32Array(bay.get("buffer", PackedFloat32Array()))
	var bay_dry_ok := bay_buf.size() > 0
	for i in range(int(bay_buf.size() / 16)):
		if bay_buf[i * 16 + 3] >= 5.0:
			bay_dry_ok = false
	var bay_dbuf := PackedFloat32Array(bay.get("decal_buffer", PackedFloat32Array()))
	var quay_snapped := false
	for i in range(int(bay_dbuf.size() / 16)):
		if int(bay_dbuf[i * 16 + 15] * 16.0) == 13:
			var qx := bay_dbuf[i * 16 + 3]
			if qx >= 1.5 and qx <= 6.5:
				quay_snapped = true
	_expect("pixel-exact bay water keeps all building bodies on dry land",
		bool(bay.get("ok", false)) and ctrl_max_x >= 5.0 and bay_dry_ok)
	_expect("coastal quay snaps near the pixel-exact shoreline", quay_snapped)

	# 2. Steep cliff band on the west side (x < 0) with flat east bench.
	var hb := PackedFloat32Array()
	hb.resize(w * h)
	for y in h:
		for x in w:
			var wx := float(x - 24)
			hb[y * w + x] = 0.50 if wx >= 0.0 else clampf(0.50 + (-wx) * 0.04, 0.50, 0.98)
	var cliff_knobs := base.duplicate(true)
	cliff_knobs.merge(domain, true)
	cliff_knobs["terrain_slope"] = PackedByteArray([140])
	cliff_knobs["height_buffer"] = hb
	var cliff: Dictionary = ext.bake_building_visual_chunk(cliff_knobs)
	var cliff_buf := PackedFloat32Array(cliff.get("buffer", PackedFloat32Array()))
	var east_bench := 0
	var west_cliff := 0
	for i in range(int(cliff_buf.size() / 16)):
		var bx := cliff_buf[i * 16 + 3]
		if bx >= 0.0:
			east_bench += 1
		elif bx < -1.5:
			west_cliff += 1
	_expect("steep cliff veto concentrates buildings on flat dry terrace",
		bool(cliff.get("ok", false)) and int(cliff.get("slope_rejected", 0)) > 0
		and east_bench > west_cliff)

	# 3. River band (x in [4, 9]) crossed by an eastbound cross-hex artery -> bridge!
	var fl := PackedFloat32Array()
	fl.resize(w * h)
	fl.fill(0.0)
	for y in h:
		for x in w:
			var wx := x - 24
			if wx >= 4 and wx <= 9:
				fl[y * w + x] = 0.90
	var river_knobs := base.duplicate(true)
	river_knobs.merge(domain, true)
	river_knobs["era_indices"] = PackedInt32Array([5])
	river_knobs["flow_buffer"] = fl
	river_knobs["height_buffer"] = hb
	var riv: Dictionary = ext.bake_building_visual_chunk(river_knobs)
	var riv_buf := PackedFloat32Array(riv.get("buffer", PackedFloat32Array()))
	var has_bridge := false
	var dry_non_bridge := true
	for i in range(int(riv_buf.size() / 16)):
		var form := int(riv_buf[i * 16 + 15] * 32.0)
		var bx := riv_buf[i * 16 + 3]
		if form == 20 and bx >= 3.0 and bx <= 10.0:
			has_bridge = true
		elif form != 20 and bx >= 4.5 and bx <= 8.5:
			dry_non_bridge = false
	_expect("river-crossing road emits bridge span and keeps houses off river",
		bool(riv.get("ok", false)) and int(riv.get("bridge_count", 0)) >= 1
		and has_bridge and dry_non_bridge)

	# 4. Rule 6: chunk baker and layout cache refuse malformed terrain buffers.
	var bad_wd := bay_knobs.duplicate(true)
	bad_wd["water_depth_buffer"] = PackedByteArray([1, 2, 3])
	var bad_bio := bay_knobs.duplicate(true)
	bad_bio["biome_buffer"] = PackedByteArray([1, 2, 3])
	var bad_ht := cliff_knobs.duplicate(true)
	bad_ht["height_buffer"] = PackedFloat32Array([0.5, 0.6])
	_expect("chunk baker refuses truncated water_depth, biome, and height buffers",
		not bool(ext.bake_building_visual_chunk(bad_wd).get("ok", false))
		and not bool(ext.bake_building_visual_chunk(bad_bio).get("ok", false))
		and not bool(ext.bake_building_visual_chunk(bad_ht).get("ok", false)))

	var cache: Object = ClassDB.instantiate("NativeBuildingVisualCache")
	var base_cfg := {
		"cell_count": 4, "map_width": 2, "chunk_size": 16, "hex_size": 22.0,
		"cell_pos_x": PackedFloat32Array([0.0, 1.0, 0.0, 1.0]),
		"cell_pos_y": PackedFloat32Array([0.0, 0.0, 1.0, 1.0]),
		"type_to_archetype": layer._type_to_archetype,
		"type_to_family": layer._type_to_family,
		"type_to_scale": layer._type_to_scale,
		"type_to_grade": layer._type_to_grade,
		"coast_mask": PackedByteArray([0, 0, 0, 0]),
		"terrain_slope": PackedByteArray([32, 0, 0, 0]),
		"slope_dir": PackedByteArray([32, 0, 0, 0]),
		"region_style": PackedByteArray([1, 0, 0, 0]),
		"quality": 2, "flow_buffer": fl, "height_buffer": hb,
	}
	base_cfg.merge(domain, true)
	var bad_cache_wd := base_cfg.duplicate(true)
	bad_cache_wd["water_depth_buffer"] = PackedByteArray([1, 2])
	var bad_cache_ht := base_cfg.duplicate(true)
	bad_cache_ht["height_buffer"] = PackedFloat32Array([0.5])
	_expect("layout cache refuses truncated terrain pack buffers",
		not bool(cache.configure(bad_cache_wd).get("ok", false))
		and not bool(cache.configure(bad_cache_ht).get("ok", false)))
	_expect("layout cache accepts full terrain pack config",
		bool(cache.configure(base_cfg).get("ok", false)))
	cache.submit_cells({
		"cell_indices": PackedInt32Array([0]), "era_indices": PackedInt32Array([5]),
		"is_water": PackedByteArray([0]), "type_offsets": PackedInt32Array([0, 1]),
		"type_indices": PackedInt32Array([textile]),
		"type_counts": PackedInt64Array([120]),
		"settlement_tiers": PackedByteArray([6]), "living_levels": PackedByteArray([4]),
		"rich_buckets": PackedByteArray([2]), "poor_buckets": PackedByteArray([1]),
		"neighbor_settlement_masks": PackedByteArray([1]),
	})
	cache.wait_idle(5000)
	var assembled: Dictionary = cache.build_chunk(0, 4096)
	_expect("layout cache with terrain pack matches chunk baker byte-for-byte",
		PackedFloat32Array(assembled.buffer) == riv_buf
		and PackedFloat32Array(assembled.decal_buffer) == PackedFloat32Array(riv.decal_buffer))

	# 5. Single-hex island (coast_mask = 0x3F, all 6 neighbors water) and
	# all-wet-probe coast cell must never dereference an empty StreetArm list.
	var island_knobs := base.duplicate(true)
	island_knobs["coast_mask"] = PackedByteArray([0x3F])
	island_knobs["neighbor_settlement_mask"] = PackedByteArray([0])
	var island: Dictionary = ext.bake_building_visual_chunk(island_knobs)
	_expect("single-hex island (coast_mask=0x3F) bakes safely with buildings",
		bool(island.get("ok", false)) and int(island.get("instance_count", 0)) > 0)

	var wet_ring_wd := PackedByteArray()
	wet_ring_wd.resize(w * h)
	var wet_ring_bio := PackedByteArray()
	wet_ring_bio.resize(w * h)
	for y in h:
		for x in w:
			var wx := -24.0 + 48.0 * float(x) / float(w - 1)
			var wy := -24.0 + 48.0 * float(y) / float(h - 1)
			var r := sqrt(wx * wx + wy * wy)
			if r >= 6.0:
				wet_ring_wd[y * w + x] = 200
				wet_ring_bio[y * w + x] = 1
			else:
				wet_ring_wd[y * w + x] = 0
				wet_ring_bio[y * w + x] = 3
	var islet_knobs := base.duplicate(true)
	islet_knobs.merge(domain, true)
	islet_knobs["coast_mask"] = PackedByteArray([0x3F])
	islet_knobs["neighbor_settlement_mask"] = PackedByteArray([0])
	islet_knobs["water_depth_buffer"] = wet_ring_wd
	islet_knobs["biome_buffer"] = wet_ring_bio
	var islet: Dictionary = ext.bake_building_visual_chunk(islet_knobs)
	_expect("small dry islet surrounded by pixel-exact water bakes safely",
		bool(islet.get("ok", false)))

	cache.shutdown()
	layer.free()

	print("building visual terrain/bridge: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
		push_error(label)
