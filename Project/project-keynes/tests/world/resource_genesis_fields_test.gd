extends SceneTree

# 验证地理成因潜势场（soil_fertility / orogenic_magmatic 等）的物理区分度、
# 确定性以及非法参数的拒绝行为。

var _failures := PackedStringArray()


func _expect(label: String, ok: bool) -> void:
	if not ok:
		_failures.append(label)
		push_error("[resource_genesis_fields_test] FAIL: %s" % label)


func _make_base_knobs() -> Dictionary:
	# 4 个陆地格：
	# 0: 温带阔叶林平原（高 PAW，温带）
	# 1: 无河极旱沙漠平原（PAW=0.02，高温）
	# 2: 有大河穿过的极旱沙漠平原（尼罗河/绿洲效应）
	# 3: 火山/山脉（高造山岩浆带，极低土壤肥力）
	var scalars := PackedFloat32Array()
	scalars.resize(64)
	scalars.fill(0.0)
	# 资源 0: soil_fertility（fertile_soil 类）
	scalars[0 * 32 + 3] = 100.0   # init_reserve_scale
	scalars[0 * 32 + 23] = 0.55   # climate_temp_opt
	scalars[0 * 32 + 24] = 0.45   # climate_temp_tol
	scalars[0 * 32 + 25] = 0.62   # climate_moisture_opt
	scalars[0 * 32 + 26] = 0.38   # climate_moisture_tol
	# 资源 1: orogenic_magmatic（金属矿类）
	scalars[1 * 32 + 3] = 100.0   # init_reserve_scale
	scalars[1 * 32 + 28] = 0.0
	scalars[1 * 32 + 29] = 1.0
	scalars[0 * 32 + 28] = 0.0
	scalars[0 * 32 + 29] = 1.0

	var neighbors := PackedInt32Array()
	neighbors.resize(4 * 6)
	neighbors.fill(-1)
	return {
		"cell_count": 4,
		"temperature": PackedFloat32Array([0.55, 0.82, 0.78, 0.35]),
		"moisture": PackedFloat32Array([0.62, 0.02, 0.05, 0.30]),
		"plant_available_water": PackedFloat32Array([0.62, 0.02, 0.45, 0.20]),
		"elevation": PackedFloat32Array([0.15, 0.15, 0.15, 0.85]),
		"landform": PackedByteArray([
			LandformType.LF.PLAIN,
			LandformType.LF.PLAIN,
			LandformType.LF.PLAIN,
			LandformType.LF.VOLCANO,
		]),
		"vegetation": PackedByteArray([
			VegetationType.VEG.TEMPERATE_DECIDUOUS,
			VegetationType.VEG.XERIC_DESERT,
			VegetationType.VEG.XERIC_DESERT,
			VegetationType.VEG.NONE,
		]),
		"has_river": PackedByteArray([0, 0, 1, 0]),
		"river_flow": PackedFloat32Array([0.0, 0.0, 4.0, 0.0]),
		"is_lake": PackedByteArray([0, 0, 0, 0]),
		"is_water": PackedByteArray([0, 0, 0, 0]),
		"has_volcano": PackedByteArray([0, 0, 0, 1]),
		"habitat_mask": PackedByteArray([1, 1, 1, 1]),
		"neighbor_indices": neighbors,
		"field_names": PackedStringArray(["soil", "ore"]),
		"habitat_codes": PackedInt32Array([1, 1]),
		"genesis_channels": PackedInt32Array([1, 3]),
		"genesis_powers": PackedFloat32Array([1.4, 1.5]),
		"genesis_min_thresholds": PackedFloat32Array([0.14, 0.15]),
		"climate_fit_multiplicative": PackedByteArray([1, 0]),
		"scalars": scalars,
		"cell_area_resource_scale": ResourceProfileRegistry.CELL_AREA_RESOURCE_SCALE,
		"lf_offsets": PackedInt32Array([0, 0, 0]),
		"veg_offsets": PackedInt32Array([0, 0, 0]),
		"noise": [null, null],
		"province_noise": [null, null],
		"belt_noise": [null, null],
	}


func _initialize() -> void:
	var world := DCWorldExt.new()

	# 1. 物理区分度与确定性检查
	var knobs := _make_base_knobs()
	var res1: Dictionary = world.run_resource_deposit_pass(knobs)
	var res2: Dictionary = world.run_resource_deposit_pass(knobs)
	_expect("valid genesis knobs succeed", bool(res1.get("ok", false)))
	if bool(res1.get("ok", false)):
		var soil: PackedFloat32Array = res1["reserves"][0]
		var ore: PackedFloat32Array = res1["reserves"][1]
		var soil2: PackedFloat32Array = res2["reserves"][0]
		var ore2: PackedFloat32Array = res2["reserves"][1]
		_expect("temperate forest plain produces rich soil", soil[0] > 0.0)
		_expect("riverless xeric desert plain has strictly zero soil", soil[1] == 0.0)
		_expect("desert river oasis produces positive soil", soil[2] > 0.0)
		_expect("temperate forest soil exceeds desert river oasis soil", soil[0] > soil[2])
		_expect("volcano has strictly zero soil", soil[3] == 0.0)
		_expect("volcano produces strong orogenic ore", ore[3] > 0.0)
		_expect("flat plain far from mountains has zero orogenic ore", ore[0] == 0.0 and ore[1] == 0.0)
		_expect("same inputs produce bitwise identical reserves", soil == soil2 and ore == ore2)

	# 2. 非法参数拒绝测试（gates must refuse bad inputs）
	var bad_cases := [
		{"name": "mismatched genesis_channels length", "key": "genesis_channels", "val": PackedInt32Array([1])},
		{"name": "out-of-range genesis_channel high", "key": "genesis_channels", "val": PackedInt32Array([99, 0])},
		{"name": "out-of-range genesis_channel negative", "key": "genesis_channels", "val": PackedInt32Array([-1, 0])},
		{"name": "non-positive genesis_power", "key": "genesis_powers", "val": PackedFloat32Array([0.0, 1.0])},
		{"name": "out-of-range genesis_min_threshold", "key": "genesis_min_thresholds", "val": PackedFloat32Array([1.5, 0.0])},
		{"name": "negative genesis_min_threshold", "key": "genesis_min_thresholds", "val": PackedFloat32Array([-0.1, 0.0])},
		{"name": "mismatched climate_fit_multiplicative length", "key": "climate_fit_multiplicative", "val": PackedByteArray([1])},
	]
	for bc in bad_cases:
		var bad_knobs := _make_base_knobs()
		bad_knobs[bc["key"]] = bc["val"]
		var bad_res: Dictionary = world.run_resource_deposit_pass(bad_knobs)
		_expect("refuses %s" % String(bc["name"]), not bool(bad_res.get("ok", true)))

	print("[resource_genesis_fields_test] failures=%d" % _failures.size())
	quit(0 if _failures.is_empty() else 1)
