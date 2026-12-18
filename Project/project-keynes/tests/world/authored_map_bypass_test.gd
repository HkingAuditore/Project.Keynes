extends SceneTree

const PkmapIOScript = preload("res://scripts/geography/pkmap_io.gd")

var _checks := 0
var _failures := 0


func _init() -> void:
	call_deferred("_run_and_finish")

func _run_and_finish() -> void:
	await _run()
	print("=== authored map: %d checks, %d failures ===" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1


func _run() -> void:
	await _test_pkmap_roundtrip()
	await _test_pkmap_bypass()
	_test_post_base_lake()
	_test_surveyed_rivers()
	_test_inland_river_bake()


func _test_surveyed_rivers() -> void:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	var generator := MapGenerator.new()
	var cfg := generator._native_generation_cfg_dict(MapConfig.make(16, 12))
	var profile := generator._native_generation_profile_dict()
	var input := _synthetic_payload(16, 12)
	var n := 16 * 12
	# 河道旁保留一格实测湖，周围的大面积干盆地不能自动灌水。
	for row in range(4, 8):
		for col in range(5, 10):
			input.elevation_arr[row * 16 + col] = 0.52
	var lake := 6 * 16 + 9
	input.elevation_arr[lake] = 0.45
	input.terrain_arr = PkmapIOScript.initial_terrain_from_elevation(input.elevation_arr, 16, 12, 0.5)
	var guides := _filled_i32(n, -1)
	for i in range(lake - 4, lake):
		guides[i] = i + 1
	input.river_guides = guides
	var result: Dictionary = ext.run_native_world_generate_post_base_pass(1, cfg, profile, input)
	_expect("survey accepted", result.rc == 0 and result.get("river_guide_edges") == 4)
	if result.rc != 0:
		return
	_expect("only mapped lake survives", result.terrain_arr.count(TerrainType.TERRAIN.LAKE) == 1
		and result.terrain_arr[lake] == TerrainType.TERRAIN.LAKE and result.hydro_parent_arr[lake] == -1)
	for i in range(lake - 4, lake):
		_expect("guided drainage and display agree", result.hydro_parent_arr[i] == i + 1
			and result.river_downstream_arr[i] == i + 1 and result.has_river_arr[i] == 1)
	for invalid in [lake - 2, lake + 1, n]:
		input.river_guides[lake - 1] = invalid
		var rejected: Dictionary = ext.run_native_world_generate_post_base_pass(1, cfg, profile, input)
		_expect("reject cyclic, disconnected or invalid river", rejected.rc != 0)


func _test_inland_river_bake() -> void:
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	var payload := _synthetic_payload(10, 8)
	payload.width = 10
	payload.height = 8
	# 终点 46 的东邻 47 是海格，只有普通河口才应向它延伸。
	for i in range(43, 47):
		payload.has_river_arr[i] = 1
		payload.river_flow_arr[i] = 0.8
		if i != 46:
			payload.river_downstream_arr[i] = i + 1
			payload.hydro_parent_arr[i] = i + 1
	var knobs := {"width": 180, "height": 120, "inv_world_x": 10.0, "inv_world_y": 10.0,
		"base_radius_px": 2.0, "river_endpoint_taper_cells": 0.0}
	var extents: Array[int] = []
	for parent in [-1, 47]:
		payload.hydro_parent_arr[46] = parent
		var cached: Dictionary = ext.restuff_generation_river_cache(payload)
		_expect("cache river for bake", cached.ok)
		var baked: Dictionary = ext.run_bake_river_sdf_pass(knobs)
		_expect("native river bake", not baked.fallback)
		var last := -1
		var pixels: PackedFloat32Array = baked.out_buf
		for i in range(pixels.size()):
			if pixels[i] > 0.5:
				last = maxi(last, i % 180)
		extents.append(last)
	_expect("dry end stops before neighboring sea", extents[0] > 0 and extents[0] < extents[1])


func _filled_f32(n: int, value: float) -> PackedFloat32Array:
	var arr := PackedFloat32Array()
	arr.resize(n)
	for i in range(n):
		arr[i] = value
	return arr


func _filled_u8(n: int, value: int) -> PackedByteArray:
	var arr := PackedByteArray()
	arr.resize(n)
	for i in range(n):
		arr[i] = value
	return arr


func _filled_i32(n: int, value: int) -> PackedInt32Array:
	var arr := PackedInt32Array()
	arr.resize(n)
	for i in range(n):
		arr[i] = value
	return arr


func _synthetic_payload(width: int, height: int) -> Dictionary:
	var qr: Dictionary = PkmapIOScript.odd_r_qr_arrays(width, height)
	var n: int = int(qr["n_cells"])
	var elevation := PackedFloat32Array()
	elevation.resize(n)
	for row in range(height):
		for col in range(width):
			var i := row * width + col
			var inland: bool = col > 2 and col < width - 3 and row > 1 and row < height - 2
			elevation[i] = 0.62 if inland else 0.22
	var terrain: PackedByteArray = PkmapIOScript.initial_terrain_from_elevation(elevation, width, height, 0.5)
	return {
		"q_arr": qr["q_arr"],
		"r_arr": qr["r_arr"],
		"elevation_arr": elevation,
		"moisture_arr": _filled_f32(n, 0.45),
		"base_moisture_arr": _filled_f32(n, 0.45),
		"temp_arr": _filled_f32(n, 0.55),
		"terrain_arr": terrain,
		"landform_arr": _filled_u8(n, 0),
		"vegetation_arr": _filled_u8(n, 0),
		"cover_arr": _filled_u8(n, 0),
		"vegetation_vitality_arr": _filled_f32(n, 0.5),
		"soil_moisture_arr": _filled_f32(n, 0.4),
		"water_balance_30d_arr": _filled_f32(n, 0.0),
		"plant_available_water_arr": _filled_f32(n, 0.4),
		"vegetation_growth_pressure_arr": _filled_f32(n, 0.0),
		"vegetation_heat_stress_arr": _filled_f32(n, 0.0),
		"vegetation_drought_stress_arr": _filled_f32(n, 0.0),
		"vegetation_cold_stress_arr": _filled_f32(n, 0.0),
		"vegetation_regen_score_arr": _filled_f32(n, 0.0),
		"has_river_arr": _filled_u8(n, 0),
		"river_flow_arr": _filled_f32(n, 0.0),
		"river_downstream_arr": _filled_i32(n, -1),
		"hydro_parent_arr": _filled_i32(n, -1),
		"n_cells": n,
	}


func _test_pkmap_roundtrip() -> void:
	var width := 10
	var height := 8
	var payload := _synthetic_payload(width, height)
	var path := "user://authored_map_roundtrip.pkmap"
	var written: Dictionary = PkmapIOScript.write_pkmap(path, {
		"width": width,
		"height": height,
		"n_cells": width * height,
		"sea_level": 0.5,
		"seed": 11,
	}, payload)
	_expect("pkmap write ok", bool(written.get("ok", false)))
	var loaded: Dictionary = PkmapIOScript.read_pkmap(path)
	_expect("pkmap read ok", bool(loaded.get("ok", false)))
	_expect("pkmap n_cells", int(loaded.get("n_cells", 0)) == width * height)
	_expect("pkmap generator_hash",
		String((loaded.get("header", {}) as Dictionary).get("generator_hash", ""))
		== SaveRepository.compatibility_hash())
	var cfg := MapConfig.make(width, height)
	var assembled: MapData = await DCTerrainGenerator.new(null).assemble_native_result(
		PkmapIOScript.native_result_from_payload(loaded.get("payload", {}), loaded.get("header", {})),
		cfg)
	_expect("assemble synthetic pkmap", assembled != null and assembled.cell_count() == width * height)


func _test_pkmap_bypass() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable for pkmap bypass")
		return
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if ext == null or not ext.has_method("restuff_generation_river_cache"):
		print("[SKIP] restuff_generation_river_cache missing; rebuild dots_ext.dll")
		return
	var width := 10
	var height := 8
	var payload := _synthetic_payload(width, height)
	var path := "user://authored_map_bypass.pkmap"
	var written: Dictionary = PkmapIOScript.write_pkmap(path, {
		"width": width,
		"height": height,
		"n_cells": width * height,
		"sea_level": 0.5,
		"seed": 13,
	}, payload)
	_expect("bypass pkmap write", bool(written.get("ok", false)))
	var generator := MapGenerator.new()
	var cfg := MapConfig.make(width, height)
	cfg.map_source = "pkmap"
	cfg.pkmap_path = ProjectSettings.globalize_path(path)
	cfg.sea_level = 0.5
	cfg.seed = 13
	var map: MapData = await generator._generate_cells_native_base(cfg, 13)
	_expect("generate pkmap returns map", map != null)
	_expect("generate pkmap n_cells", map != null and map.cell_count() == width * height)
	_expect("generate path=pkmap", String(generator._native_generation_base_report.get("path", "")) == "pkmap")
	_expect("generate pkmap no fallback", not bool(generator._native_generation_base_report.get("fallback", true)))
	var procedural := MapConfig.make(width, height)
	procedural.map_source = "pkmap"
	procedural.pkmap_path = ""
	var failed: MapData = await generator._generate_cells_native_base(procedural, 13)
	_expect("empty pkmap_path hard-aborts", failed == null)
	_expect("empty path does not fallback to gdscript generate",
		String(generator._native_generation_base_report.get("path", "")) == "pkmap")


func _test_post_base_lake() -> void:
	if not ClassDB.class_exists("DCWorldExt"):
		print("[SKIP] DCWorldExt unavailable for lake post_base")
		return
	var ext: Object = ClassDB.instantiate("DCWorldExt")
	if ext == null or not ext.has_method("run_native_world_generate_post_base_pass"):
		print("[SKIP] post_base missing")
		return
	var width := 16
	var height := 12
	var n := width * height
	var sea_level := 0.5
	var qr: Dictionary = PkmapIOScript.odd_r_qr_arrays(width, height)
	var elevation := PackedFloat32Array()
	var moisture := PackedFloat32Array()
	var lake_seed := PackedByteArray()
	elevation.resize(n)
	moisture.resize(n)
	lake_seed.resize(n)
	for row in range(height):
		for col in range(width):
			var i := row * width + col
			var inland: bool = col > 2 and col < width - 3 and row > 2 and row < height - 3
			var basin: bool = col >= 6 and col <= 9 and row >= 5 and row <= 7
			if not inland:
				elevation[i] = 0.22
			elif basin:
				elevation[i] = 0.505
				lake_seed[i] = 1
			else:
				elevation[i] = 0.64
			moisture[i] = 0.55
	var terrain: PackedByteArray = PkmapIOScript.initial_terrain_from_elevation(
		elevation, width, height, sea_level)
	var generator := MapGenerator.new()
	var cfg := MapConfig.make(width, height)
	cfg.sea_level = sea_level
	var post_res: Dictionary = ext.run_native_world_generate_post_base_pass(
		21,
		generator._native_generation_cfg_dict(cfg),
		generator._native_generation_profile_dict(),
		{
			"q_arr": qr["q_arr"],
			"r_arr": qr["r_arr"],
			"elevation_arr": elevation,
			"moisture_arr": moisture,
			"terrain_arr": terrain,
			"is_lake_seed_arr": lake_seed,
		},
	)
	_expect("post_base rc=0", int(post_res.get("rc", -1)) == 0)
	_expect("post_base no fallback", not bool(post_res.get("fallback", true)))
	_expect("post_base n_cells", int(post_res.get("n_cells", 0)) == n)
	var lakes := 0
	if post_res.has("terrain_arr"):
		var tarr: PackedByteArray = post_res["terrain_arr"]
		for i in range(tarr.size()):
			if int(tarr[i]) == TerrainType.TERRAIN.LAKE:
				lakes += 1
	_expect("lake basin becomes LAKE", lakes >= 8)
	# 同一盆地指定干燥内流终点后，汇水和可视河道都应在此结束。
	var sink := 6 * width + 8
	elevation[sink] = 0.501
	var mask := _filled_u8(n, 0)
	mask[sink] = 1
	var inland := {
		"q_arr": qr["q_arr"], "r_arr": qr["r_arr"], "elevation_arr": elevation,
		"moisture_arr": moisture, "terrain_arr": terrain, "inland_sink_arr": mask,
	}
	var config := generator._native_generation_cfg_dict(cfg)
	var profile := generator._native_generation_profile_dict()
	var dry: Dictionary = ext.run_native_world_generate_post_base_pass(21, config, profile, inland)
	_expect("dry sink recognized", dry.get("inland_sink_count", 0) == 1)
	_expect("sink stays on land", dry.is_water_arr[sink] == 0)
	_expect("inland river reaches sink", dry.has_river_arr[sink] == 1 and dry.river_downstream_arr.has(sink))
	_expect("both graphs terminate", dry.hydro_parent_arr[sink] == -1 and dry.river_downstream_arr[sink] == -1)
	for invalid in [PackedByteArray([1]), _filled_u8(n, 2), "bad mask"]:
		inland.inland_sink_arr = invalid
		var rejected: Dictionary = ext.run_native_world_generate_post_base_pass(21, config, profile, inland)
		_expect("reject malformed sink mask", rejected.rc != 0)
	var restuff_in := post_res.duplicate(true)
	restuff_in["width"] = width
	restuff_in["height"] = height
	if ext.has_method("restuff_generation_river_cache"):
		var restuff: Dictionary = ext.restuff_generation_river_cache(restuff_in)
		_expect("restuff rc=0", int(restuff.get("rc", -1)) == 0 and bool(restuff.get("ok", false)))
