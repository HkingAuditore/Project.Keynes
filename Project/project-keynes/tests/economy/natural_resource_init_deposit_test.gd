extends SceneTree

# natural_resource_init_deposit_test.gd
# 验收 MapGenerator._bootstrap_natural_resource_deposits 的多因子「地块自身情况」初始储量。
#
# 验证：
#   1. 差异化：不同地块（地貌 / 海拔 / 火山 / 河流 / 植被 / 空间噪声）得到不同初值，
#      而非全图统一。
#   2. 各因子方向正确：
#      - iron_ore：山地（地貌+海拔权重）> 平原（斑块矿脉负 base + 噪声）。
#      - copper_ore：火山格（init_volcano）> 非火山。
#      - clay：有河流（init_river）> 无河流（其余条件相同）。
#      - timber：森林植被（init_vegetation_weights）> 裸地；普通非沙漠陆地有 floor，沙漠为 0。
#      - wild_game / pasture / 三类农业容量有各自偏向。
	#      - marine_fish 位于海洋水格；freshwater_fish 位于湖泊水格及湖岸陆格。
#   3. 矿产由资源局部斑块 + 同族地质省 + 矿带共同决定，固定 seed 可重放。
#   4. 不变量：所有资源有限非负；不符合 habitat 的地块储量为 0。
#
# Headless execution:
#   godot --headless --script tests/natural_resource_init_deposit_test.gd --quit

var _checks: int = 0
var _failures: int = 0

# cell 布局（n=13）：
const C_SHRUB: int = 13      # Only present in the expanded geographic contrasts.
const C_PLAIN: int = 0       # 平原 / 裸地 / 无水无火山（参照基准）
const C_MOUNTAIN: int = 1    # 山地 + 高海拔（iron 高）
const C_PEAK: int = 2        # 高峰 + 更高海拔
const C_VOLCANO: int = 3     # 火山格（copper_ore 高）
const C_RIVER: int = 4       # 平原 + 河流（clay 高）
const C_NORIVER: int = 5     # 平原 + 无河流（与 C_RIVER 配对，仅差河流）
const C_WATER: int = 6       # 水面格（land_only 资源应为 0）
const C_FOREST: int = 7      # 丘陵 + 温带阔叶林（timber 高）
const C_GRASS: int = 8       # 平原 + 温带草原（牛/野生动物高）
const C_LAKE: int = 9        # 湖泊水格（淡水资源）
const C_WET_FOREST: int = 10 # 湿热低地森林（香料/猪高）
const C_COOL_HILL: int = 11  # 凉爽丘陵草甸（羊/草药高）
const C_DESERT: int = 12     # 沙漠 / 极旱荒漠（timber 应排除）


func _init() -> void:
	_run()
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	print("=== natural resource init deposit test ===")
	ResourceProfileRegistry.ensure_loaded()
	var profiles: Array = ResourceProfileRegistry.ordered()
	if profiles.size() < 2:
		_skip("registry has <2 profiles")
		print("=== init deposit summary: %d checks, %d failures ===" % [_checks, _failures])
		return

	var n: int = 13
	var map := _build_map(n)
	var gen := MapGenerator.new()
	gen._bootstrap_natural_resource_deposits(map, null)

	# At 2% ranked ore coverage a 13-cell line has only one primary deposit.
	# Give each of the three differentiated highlands room to rank independently.
	var factors := _build_map(160)
	gen._data_core_world_ext = ClassDB.instantiate("DCWorldExt")
	gen._bootstrap_natural_resource_deposits(factors, null)
	_test_factor_directions(factors, profiles)
	_test_differentiation(map, profiles, n)
	_test_invariants(map, profiles, n)
	_test_quantity_scale(map, profiles, n)
	_test_reserve_scale_configuration(profiles)
	_test_reserve_scale_application(profiles)
	_test_geology_fields(profiles)
	_test_mineral_abundance(profiles)
	_test_landmass_deposit_quota()
	_test_world_floor_breaks_genesis_gate()
	_test_script_fallback_landmass_quota(profiles)

	print("=== init deposit summary: %d checks, %d failures ===" % [_checks, _failures])


# ─── 构造 12 格、字段差异化的 MapData ───────────────────────────────
func _build_map(n: int) -> MapData:
	var map := MapData.new(n, 1)
	# 填 _cells 使 cell_count()==n（bootstrap 仅用它取 n，逐 index 读 SoA）。
	for i in range(n):
		map.set_cell(HexCell.new(i, 0))
	map._build_indices()

	var LF = LandformType.LF
	var TERRAIN = TerrainType.TERRAIN
	var VEG = VegetationType.VEG

	var temp := PackedFloat32Array();    temp.resize(n)
	var moist := PackedFloat32Array();   moist.resize(n)
	var water := PackedByteArray();      water.resize(n)
	var terrain := PackedByteArray();    terrain.resize(n)
	var elev := PackedFloat32Array();    elev.resize(n)
	var lf := PackedByteArray();         lf.resize(n)
	var veg := PackedByteArray();        veg.resize(n)
	var river := PackedByteArray();      river.resize(n)
	var lake := PackedByteArray();       lake.resize(n)
	var volcano := PackedByteArray();    volcano.resize(n)
	var posx := PackedFloat32Array();    posx.resize(n)
	var posy := PackedFloat32Array();    posy.resize(n)

	# 统一气候（让差异只来自新因子；河流配对格也需完全一致的气候）。
	for i in range(n):
		temp[i] = 0.55
		moist[i] = 0.5
		water[i] = 0
		terrain[i] = TERRAIN.PLAIN
		elev[i] = 0.02
		lf[i] = LF.PLAIN
		veg[i] = VEG.NONE
		river[i] = 0
		lake[i] = 0
		volcano[i] = 0
		posx[i] = float(i) * 37.0     # 各格位置不同 → 噪声采样不同
		posy[i] = float(i) * 19.0

	lf[C_MOUNTAIN] = LF.MOUNTAIN;  elev[C_MOUNTAIN] = 0.78
	lf[C_PEAK] = LF.PEAK;          elev[C_PEAK] = 0.92
	lf[C_VOLCANO] = LF.VOLCANO;    elev[C_VOLCANO] = 0.70;  volcano[C_VOLCANO] = 1
	river[C_RIVER] = 1                                       # 仅此项区别于 C_NORIVER
	water[C_WATER] = 1;            lf[C_WATER] = LF.OCEAN; terrain[C_WATER] = TERRAIN.OCEAN
	lf[C_FOREST] = LF.HILL;        veg[C_FOREST] = VEG.TEMPERATE_DECIDUOUS;  elev[C_FOREST] = 0.40; terrain[C_FOREST] = TERRAIN.FOREST
	veg[C_GRASS] = VEG.TEMPERATE_GRASSLAND; terrain[C_GRASS] = TERRAIN.GRASSLAND
	water[C_LAKE] = 1;             lf[C_LAKE] = LF.LAKE; terrain[C_LAKE] = TERRAIN.LAKE
	temp[C_WET_FOREST] = 0.78;     moist[C_WET_FOREST] = 0.84; lf[C_WET_FOREST] = LF.LOWLAND; veg[C_WET_FOREST] = VEG.TROPICAL_RAINFOREST; terrain[C_WET_FOREST] = TERRAIN.JUNGLE
	temp[C_COOL_HILL] = 0.35;      moist[C_COOL_HILL] = 0.55;  lf[C_COOL_HILL] = LF.HILL; elev[C_COOL_HILL] = 0.48; veg[C_COOL_HILL] = VEG.ALPINE_MEADOW; terrain[C_COOL_HILL] = TERRAIN.HILL
	terrain[C_DESERT] = TERRAIN.DESERT; veg[C_DESERT] = VEG.XERIC_DESERT
	# 河流配对格共享采样坐标，隔离 init_river 因子，不让局部噪声/地质场混入比较。
	# Same noise for the geographic contrasts. A viable plain needs vegetation.
	if n > C_SHRUB:
		veg[C_SHRUB] = VEG.BOREAL_SHRUB
		posx[C_SHRUB] = posx[C_PLAIN]
		posy[C_SHRUB] = posy[C_PLAIN]
	for cell in [C_MOUNTAIN, C_PEAK, C_VOLCANO, C_FOREST, C_GRASS]:
		posx[cell] = posx[C_PLAIN]
		posy[cell] = posy[C_PLAIN]
	posx[C_NORIVER] = posx[C_RIVER]
	posy[C_NORIVER] = posy[C_RIVER]

	map.temp_arr = temp
	map.moisture_arr = moist
	map.plant_available_water_arr = moist.duplicate()
	map.is_water_arr = water
	map.terrain_arr = terrain
	map.elevation_arr = elev
	map.landform_arr = lf
	map.vegetation_arr = veg
	map.has_river_arr = river
	map.is_lake_seed_arr = lake
	map.has_volcano_arr = volcano
	map.cell_pos_x_arr = posx
	map.cell_pos_y_arr = posy
	return map


# ─── 因子方向正确性 ─────────────────────────────────────────────
func _test_factor_directions(map: MapData, profiles: Array) -> void:
	var iron := _res_arr(map, profiles, "iron_ore")
	if iron.size() >= 8:
		_expect("iron_ore: 山地 > 平原（地貌+海拔）", iron[C_MOUNTAIN] > iron[C_PLAIN])
		_expect("iron_ore: 高峰 > 平原", iron[C_PEAK] > iron[C_PLAIN])
		_expect("iron_ore: 水面格=0（land_only）", is_equal_approx(iron[C_WATER], 0.0))

	var copper := _res_arr(map, profiles, "copper_ore")
	if copper.size() >= 8:
		_expect("copper_ore: 火山 > 平原（init_volcano）", copper[C_VOLCANO] > copper[C_PLAIN])

	var clay := _res_arr(map, profiles, "clay")
	if clay.size() >= 8:
		_expect("clay: 有河流 > 无河流（仅差 init_river）", clay[C_RIVER] > clay[C_NORIVER])

	var timber := _res_arr(map, profiles, "timber")
	if timber.size() >= 13:
		_expect("timber: 森林 > 裸地（init_vegetation_weights）", timber[C_FOREST] > timber[C_PLAIN])
		_expect("timber: 湿热雨林初始储量达到多百万量级", timber[C_WET_FOREST] >= 3000000.0)

	var wild_game := _res_arr(map, profiles, "wild_game")
	_expect("wild_game uses native vegetation productivity", profiles.any(func(p):
		return String(p.id) == "wild_game" and p.init_genesis_channel == "bio_npp"))
	_expect("wild_game includes all habitat contrasts", wild_game.size() > C_SHRUB)
	if wild_game.size() > C_SHRUB:
		_expect("wild_game: no vegetation or water means no population", wild_game[C_PLAIN] == 0.0)
		_expect("wild_game: 森林/草地 > 裸地", maxf(wild_game[C_FOREST], wild_game[C_GRASS]) > wild_game[C_PLAIN])
		_expect("wild_game: 适宜普通陆地保有省级基础种群", wild_game[C_SHRUB] > 3000.0)
		_expect("wild_game: 森林或草地形成高储量种群",
			maxf(wild_game[C_FOREST], wild_game[C_GRASS]) > 5000.0)
	var pasture := _res_arr(map, profiles, "pasture")
	if pasture.size() >= 12:
		_expect("pasture: ordinary grassland remains viable", pasture[C_GRASS] > 0.0)

	var arable := _res_arr(map, profiles, "arable_land")
	if arable.size() >= 12:
		_expect("arable_land: 河岸平原 > 山峰", arable[C_RIVER] > arable[C_PEAK])

	var paddy := _res_arr(map, profiles, "paddy_land")
	if paddy.size() >= 12:
		_expect("paddy_land: 河岸 > 无河流平原", paddy[C_RIVER] > paddy[C_NORIVER])

	var plantation := _res_arr(map, profiles, "plantation_land")
	if plantation.size() >= 12:
		_expect("plantation_land: 湿热森林 > 凉爽丘陵", plantation[C_WET_FOREST] > plantation[C_COOL_HILL])
	var marine := _res_arr(map, profiles, "marine_fish")
	var habitat: PackedByteArray = map.resource_habitat_mask_arr
	if marine.size() >= 12:
		var coastal_cell := -1
		for i in range(marine.size()):
			if (habitat[i] & 8) != 0:
				coastal_cell = i
				break
		_expect("coastal land cell contains marine fish", coastal_cell >= 0 and marine[coastal_cell] > 0.0)
		var marine_profile = null
		for profile in profiles:
			if String(profile.id) == "marine_fish":
				marine_profile = profile
				break
		_expect("ocean water cell carries marine fish", marine_profile != null
			and ResourceProfileRegistry.habitat_available(marine_profile, int(habitat[C_WATER]))
			and marine[C_WATER] > 0.0)
	var freshwater := _res_arr(map, profiles, "freshwater_fish")
	if freshwater.size() >= 13:
		_expect("lake water cell contains freshwater fish", (habitat[C_LAKE] & 4) != 0 and freshwater[C_LAKE] > 0.0)
		_expect("ordinary land cell has no freshwater fish", (habitat[C_PLAIN] & 4) == 0 and is_equal_approx(freshwater[C_PLAIN], 0.0))
	_expect("freshwater fish resource is registered", not freshwater.is_empty())


func _test_differentiation(map: MapData, profiles: Array, n: int) -> void:
	var land_cells: Array = [C_PLAIN, C_MOUNTAIN, C_PEAK, C_RIVER, C_NORIVER, C_FOREST]
	var any_varied: bool = false
	var varied_count: int = 0
	for p in profiles:
		var arr: PackedFloat32Array = map.get(ResourceProfileRegistry.reserve_map_field(p))
		if arr.size() < n:
			continue
		var lo := INF
		var hi := -INF
		for c in land_cells:
			lo = minf(lo, arr[c])
			hi = maxf(hi, arr[c])
		if hi - lo > 1e-6:
			varied_count += 1
			any_varied = true
	_expect("至少一种资源在陆地格间出现差异（非统一）", any_varied)
	# 多数资源都应差异化（≥ 一半），证明因子普遍生效，而非个例。
	_expect("过半资源出现陆地格差异（varied=%d / %d）" % [varied_count, profiles.size()],
			varied_count * 2 >= profiles.size())


# ─── 不变量：有限非负，不符合 habitat 的地块为 0 ───────────────────
func _test_invariants(map: MapData, profiles: Array, n: int) -> void:
	var all_ok: bool = true
	var detail: String = ""
	var habitat: PackedByteArray = map.resource_habitat_mask_arr
	for p in profiles:
		var arr: PackedFloat32Array = map.get(ResourceProfileRegistry.reserve_map_field(p))
		if arr.size() != n:
			all_ok = false
			detail = "%s size %d != %d" % [String(p.id), arr.size(), n]
			break
		for i in range(n):
			if not is_finite(arr[i]) or arr[i] < -1e-4:
				all_ok = false
				detail = "%s[%d]=%s" % [String(p.id), i, str(arr[i])]
				break
			if not ResourceProfileRegistry.habitat_available(p, int(habitat[i])) and not is_equal_approx(arr[i], 0.0):
				all_ok = false
				detail = "%s[%d]=%s outside habitat" % [String(p.id), i, str(arr[i])]
				break
		if not all_ok:
			break
	if not all_ok:
		printerr("  [detail] %s" % detail)
	_expect("所有资源有限非负，且 habitat 外为 0", all_ok)
	_expect("至少一个陆地格缺少多数矿产（矿脉稀疏）", _has_sparse_mineral_cell(map, profiles, n))


func _test_quantity_scale(map: MapData, profiles: Array, n: int) -> void:
	var max_value: float = 0.0
	for p in profiles:
		var arr: PackedFloat32Array = map.get(ResourceProfileRegistry.reserve_map_field(p))
		for i in range(mini(n, arr.size())):
			max_value = maxf(max_value, arr[i])
	_expect("自然资源初值使用直接资源量级（max > 1）", max_value > 1.0)


func _test_reserve_scale_configuration(profiles: Array) -> void:
	_expect("战略地块使用省级 100x 资源面积倍率",
		ResourceProfileRegistry.CELL_AREA_RESOURCE_SCALE >= 100.0)
	var scales_ok := not profiles.is_empty()
	for profile in profiles:
		scales_ok = scales_ok and float(profile.init_reserve_scale) > 0.0
	var timber_scale := _profile_scale(profiles, "timber")
	var wild_scale := _profile_scale(profiles, "wild_game")
	var farm_scale := _profile_scale(profiles, "arable_land")
	_expect("resource bootstrap uses positive profile scales", scales_ok)
	_expect("resource scale ordering follows ecology size", timber_scale > wild_scale
		and wild_scale > farm_scale)


func _test_reserve_scale_application(profiles: Array) -> void:
	# Isolate the raw scale from ranked budgets and mandatory deposit floors.
	var iron := profiles.filter(func(p): return String(p.id) == "iron_ore")
	_expect("iron reserve profile exists", iron.size() == 1)
	if iron.size() != 1: return
	var scalable = iron[0]
	var saved := {}
	for key in ["init_floor_reserve", "init_min_coverage", "init_target_coverage", "init_min_reserve",
			"init_micro_coverage", "init_continent_floor_cells"]:
		saved[key] = scalable.get(key)
		scalable.set(key, 0)
	var resource_id := String(scalable.id)
	var configured_scale := float(scalable.init_reserve_scale)
	var unscaled_map := _build_flat_geology_map(256, LandformType.LF.MOUNTAIN)
	var scaled_map := _build_flat_geology_map(256, LandformType.LF.MOUNTAIN)
	var gen := MapGenerator.new()
	gen._data_core_world_ext = ClassDB.instantiate("DCWorldExt")
	scalable.init_reserve_scale = 1.0
	gen._bootstrap_natural_resource_deposits(unscaled_map, {"seed": 81031})
	scalable.init_reserve_scale = configured_scale
	gen._bootstrap_natural_resource_deposits(scaled_map, {"seed": 81031})
	for key in saved:
		scalable.set(key, saved[key])
	var unscaled := _res_arr(unscaled_map, profiles, resource_id)
	var scaled := _res_arr(scaled_map, profiles, resource_id)
	var found_positive := false
	var scale_matches := unscaled.size() == scaled.size()
	for i in range(unscaled.size()):
		if unscaled[i] <= 0.001:
			continue
		found_positive = true
		var expected := unscaled[i] * configured_scale
		if absf(scaled[i] - expected) > maxf(1.0, absf(expected) * 0.00001):
			scale_matches = false
			break
	scalable.init_reserve_scale = configured_scale
	_expect("unfloored resource scale applies linearly to bootstrap",
		found_positive and scale_matches)


func _profile_scale(profiles: Array, id_name: String) -> float:
	for profile in profiles:
		if String(profile.id) == id_name:
			return float(profile.init_reserve_scale)
	return 0.0


func _has_sparse_mineral_cell(map: MapData, profiles: Array, n: int) -> bool:
	var water: PackedByteArray = map.is_water_arr
	var minerals: Array = profiles.filter(func(p): return String(p.geology_family_id) != "")
	for i in range(n):
		if water.size() > i and water[i] != 0:
			continue
		var present: int = 0
		for p in minerals:
			var arr: PackedFloat32Array = map.get(ResourceProfileRegistry.reserve_map_field(p))
			if arr.size() > i and arr[i] > 0.0001:
				present += 1
		if present < minerals.size() / 2:
			return true
	return false


func _test_geology_fields(profiles: Array) -> void:
	var a := _build_flat_geology_map(4096, LandformType.LF.MOUNTAIN)
	var b := _build_flat_geology_map(4096, LandformType.LF.MOUNTAIN)
	var c := _build_flat_geology_map(4096, LandformType.LF.MOUNTAIN)
	var gen := MapGenerator.new()
	gen._data_core_world_ext = ClassDB.instantiate("DCWorldExt")
	gen._bootstrap_natural_resource_deposits(a, {"seed": 73021})
	gen._bootstrap_natural_resource_deposits(b, {"seed": 73021})
	gen._bootstrap_natural_resource_deposits(c, {"seed": 73022})
	var copper := _res_arr(a, profiles, "copper_ore")
	var gold := _res_arr(a, profiles, "gold_ore")
	var copper_same_seed := _res_arr(b, profiles, "copper_ore")
	var copper_other_seed := _res_arr(c, profiles, "copper_ore")
	_expect("geology generation is deterministic for the same seed", copper == copper_same_seed)
	_expect("geology generation changes with map seed", copper != copper_other_seed)
	_expect("same hydrothermal family shares provinces/belts",
		_correlation(copper, gold) > 0.15)


func _test_mineral_abundance(profiles: Array) -> void:
	var gen := MapGenerator.new()
	var cfg := MapConfig.make(32, 8)
	cfg.seed = 73021
	for use_native in [false, true]:
		if use_native and gen._ensure_generation_world_ext() == null:
			_expect("native mineral abundance pass available", false)
			return
		var standard := _build_flat_geology_map(256)
		var poor := _build_flat_geology_map(256)
		var rich := _build_flat_geology_map(256)
		var authored := _build_flat_geology_map(256)
		cfg.map_source = "procedural"
		cfg.mineral_abundance = 50
		_seed_mineral_test_map(gen, standard, cfg, use_native)
		cfg.mineral_abundance = 0
		_seed_mineral_test_map(gen, poor, cfg, use_native)
		cfg.mineral_abundance = 100
		_seed_mineral_test_map(gen, rich, cfg, use_native)
		cfg.map_source = "pkmap"
		_seed_mineral_test_map(gen, authored, cfg, use_native)
		var baseline := _res_arr(standard, profiles, "copper_ore")
		var lean := _res_arr(poor, profiles, "copper_ore")
		var abundant := _res_arr(rich, profiles, "copper_ore")
		var lean_count := _deposit_cells(lean)
		var standard_count := _deposit_cells(baseline)
		var abundant_count := _deposit_cells(abundant)
		print("[mineral-density] native=%s copper_ore=%d/%d/%d" % [
			use_native, lean_count, standard_count, abundant_count])
		_expect("copper_ore deposit cells increase across the density range",
			0 < lean_count and lean_count < standard_count and standard_count < abundant_count)
		_expect("copper_ore reserve budget stays stable across the density range",
			is_equal_approx(_reserve_total(lean), _reserve_total(baseline))
			and is_equal_approx(_reserve_total(baseline), _reserve_total(abundant)))
		_expect("mineral density preserves agricultural capacity",
			_res_arr(poor, profiles, "arable_land") == _res_arr(rich, profiles, "arable_land"))
		_expect("authored maps use standard mineral deposits",
			_res_arr(authored, profiles, "copper_ore") == baseline)


func _deposit_cells(reserves: PackedFloat32Array) -> int:
	var count := 0
	for reserve in reserves:
		count += int(reserve > 0.0)
	return count


func _reserve_total(reserves: PackedFloat32Array) -> float:
	var total := 0.0
	for reserve in reserves:
		total += reserve
	return total


func _seed_mineral_test_map(gen: MapGenerator, map: MapData, cfg: MapConfig, use_native: bool) -> void:
	if use_native:
		var initializer := gen._get_map_resource_initializer()
		var habitat: PackedByteArray = initializer._collect_resource_habitat_mask(map)
		var estuary: PackedFloat32Array = initializer._collect_estuary_strength(map)
		_expect("native reserve generation succeeds",
			gen._try_bootstrap_natural_resources_native(map, cfg, habitat, estuary))
	else:
		gen._bootstrap_natural_resource_deposits(map, cfg)


func _test_landmass_deposit_quota() -> void:
	# Continent threshold is max(8, round(0.18 * max_landmass)): with a 96-cell
	# primary landmass (threshold = 17), an 18-cell secondary continent qualifies
	# while an 8-cell small island does not.
	var landmasses := [Vector2i(0, 96), Vector2i(96, 114), Vector2i(114, 122)]
	var n := 122
	var neighbors := PackedInt32Array()
	neighbors.resize(n * 6)
	neighbors.fill(-1)
	for landmass in landmasses:
		for cell in range(landmass.x + 1, landmass.y):
			neighbors[cell * 6] = cell - 1
			neighbors[(cell - 1) * 6 + 3] = cell
	var water := PackedByteArray()
	water.resize(n)
	water.fill(0)
	var habitat := PackedByteArray()
	habitat.resize(n)
	habitat.fill(1)
	var moisture := PackedFloat32Array()
	moisture.resize(n)
	moisture.fill(0.0)
	var temperature := moisture.duplicate()
	temperature[110] = 0.9
	var scalars := PackedFloat32Array()
	scalars.resize(32)
	scalars.fill(0.0)
	scalars[1] = 1.0 # init_temp
	scalars[3] = 1.0 # init_reserve_scale
	scalars[6] = 10.0 # init_min_reserve
	scalars[29] = 1.0 # temp_hi
	scalars[30] = 3.0 # init_continent_floor_cells
	var native := DCWorldExt.new()
	var result := native.run_resource_deposit_pass({
		"cell_count": n,
		"cell_area_resource_scale": 1.0,
		"temperature": temperature,
		"moisture": moisture,
		"is_water": water,
		"habitat_mask": habitat,
		"neighbor_indices": neighbors,
		"field_names": PackedStringArray(["test_mineral"]),
		"habitat_codes": PackedInt32Array([1]),
		"scalars": scalars,
		"lf_offsets": PackedInt32Array([0, 0]),
		"veg_offsets": PackedInt32Array([0, 0]),
		"noise": [null],
		"province_noise": [null],
		"belt_noise": [null],
	})
	var columns: Array = result.get("reserves", [])
	_expect("landmass quota pass returns one resource", bool(result.get("ok", false)) and columns.size() == 1)
	if columns.size() != 1:
		return
	var values: PackedFloat32Array = columns[0]
	_expect("resource quota supplies both eligible continents",
		int(result.get("quota_cells", -1)) == 2 and int(result.get("quota_unmet", -1)) == 0)
	_expect("resource quota ranks by suitability and falls back to cell order on a tie",
		values[0] == 10.0 and values[96] == 0.0 and values[110] == 10.0)
	_expect("resource quota leaves the eight-cell island unchanged", values[114] == 0.0)


func _test_world_floor_breaks_genesis_gate() -> void:
	# Wet cold map where evaporite_arid stays below threshold on every cell.
	var n := 6
	var water := PackedByteArray(); water.resize(n); water.fill(0)
	var habitat := PackedByteArray(); habitat.resize(n); habitat.fill(1)
	var temp := PackedFloat32Array([0.1, 0.2, 0.15, 0.2, 0.1, 0.1])
	var moist := PackedFloat32Array([0.9, 0.85, 0.95, 0.65, 0.92, 0.98])
	var elev := PackedFloat32Array(); elev.resize(n); elev.fill(0.5)
	var lf := PackedByteArray(); lf.resize(n); lf.fill(LandformType.LF.MOUNTAIN)
	var terrain := PackedByteArray(); terrain.resize(n); terrain.fill(0)
	var veg := PackedByteArray(); veg.resize(n); veg.fill(0)
	var scalars := PackedFloat32Array(); scalars.resize(32); scalars.fill(0.0)
	scalars[3] = 1.0 # init_reserve_scale
	scalars[6] = 100.0 # init_min_reserve
	scalars[7] = 0.04 # init_target_coverage
	scalars[23] = 0.72 # climate_temp_opt
	scalars[24] = 0.45 # climate_temp_tol
	scalars[25] = 0.18 # climate_moisture_opt
	scalars[26] = 0.28 # climate_moisture_tol
	scalars[29] = 1.0 # temp_hi
	var native := DCWorldExt.new()
	var result := native.run_resource_deposit_pass({
		"cell_count": n,
		"cell_area_resource_scale": 1.0,
		"temperature": temp,
		"moisture": moist,
		"plant_available_water": moist,
		"elevation": elev,
		"landform": lf,
		"terrain": terrain,
		"vegetation": veg,
		"is_water": water,
		"habitat_mask": habitat,
		"field_names": PackedStringArray(["test_salt"]),
		"habitat_codes": PackedInt32Array([1]),
		"genesis_channels": PackedInt32Array([5]), # kGenesisEvaporiteArid
		"genesis_powers": PackedFloat32Array([1.5]),
		"genesis_min_thresholds": PackedFloat32Array([0.12]),
		"climate_fit_multiplicative": PackedByteArray([0]),
		"scalars": scalars,
		"lf_offsets": PackedInt32Array([0, 0]),
		"veg_offsets": PackedInt32Array([0, 0]),
		"noise": [null],
		"province_noise": [null],
		"belt_noise": [null],
	})
	var columns: Array = result.get("reserves", [])
	_expect("world floor genesis test returns one resource",
		bool(result.get("ok", false)) and columns.size() == 1)
	if columns.size() == 1:
		var values: PackedFloat32Array = columns[0]
		_expect("world floor places salt despite evaporite gate rejecting all cells",
			_count_full_deposits(values, 0, n, 100.0) == 1)
	# Also verify excluded_terrain cannot wipe a resource to zero when valid habitat exists.
	var excl_result := native.run_resource_deposit_pass({
		"cell_count": n,
		"cell_area_resource_scale": 1.0,
		"temperature": temp,
		"moisture": moist,
		"terrain": terrain,
		"vegetation": veg,
		"is_water": water,
		"habitat_mask": habitat,
		"excluded_terrain_width": 1,
		"excluded_terrain": PackedByteArray([1]),
		"field_names": PackedStringArray(["test_excluded"]),
		"habitat_codes": PackedInt32Array([1]),
		"scalars": scalars,
		"lf_offsets": PackedInt32Array([0, 0]),
		"veg_offsets": PackedInt32Array([0, 0]),
		"noise": [null],
		"province_noise": [null],
		"belt_noise": [null],
	})
	var excl_cols: Array = excl_result.get("reserves", [])
	_expect("world floor excluded test returns one resource",
		bool(excl_result.get("ok", false)) and excl_cols.size() == 1)
	if excl_cols.size() == 1:
		var excl_vals: PackedFloat32Array = excl_cols[0]
		_expect("world floor places deposit even when every cell hits excluded_terrain",
			_count_full_deposits(excl_vals, 0, n, 100.0) == 1 and excl_vals[0] == 100.0)


func _test_script_fallback_landmass_quota(profiles: Array) -> void:
	var salt: ResourceProfile
	for profile in profiles:
		if String(profile.id) == "salt":
			salt = profile
			break
	_expect("script landmass quota fixture has salt profile", salt != null)
	if salt == null:
		return

	# Three disconnected landmasses of 96, 18 and 8 cells, including across
	# the wrapped edge of the single-row map.
	var map := _build_flat_geology_map(125)
	var water := map.is_water_arr
	for cell in [0, 97, 116]:
		water[cell] = 1
	map.is_water_arr = water
	var gen := MapGenerator.new()
	var saved_minimum := salt.init_min_reserve
	var saved_coverage := salt.init_min_coverage
	var saved_target := salt.init_target_coverage
	var saved_quota := salt.init_continent_floor_cells
	salt.init_min_reserve = 1000000.0
	salt.init_min_coverage = 0.0
	salt.init_target_coverage = 0.0
	salt.init_continent_floor_cells = 3
	var floor_reserve := salt.init_min_reserve * ResourceProfileRegistry.CELL_AREA_RESOURCE_SCALE
	# This isolated generator has no attached native world, so the public
	# bootstrap call must produce the quota through the script fallback.
	gen._bootstrap_natural_resource_deposits(map, {"seed": 73021})
	salt.init_min_reserve = saved_minimum
	salt.init_min_coverage = saved_coverage
	salt.init_target_coverage = saved_target
	salt.init_continent_floor_cells = saved_quota

	var reserves := _res_arr(map, profiles, "salt")
	_expect("script quota initializes the full reserve column", reserves.size() == water.size())
	if reserves.size() != water.size():
		return
	_expect("script quota supplies the 96-cell landmass without global coverage",
		_count_full_deposits(reserves, 1, 97, floor_reserve) == 1)
	_expect("script quota supplies the 18-cell secondary continent",
		_count_full_deposits(reserves, 98, 116, floor_reserve) == 1)
	_expect("script quota leaves the eight-cell island below the continent floor",
		_count_full_deposits(reserves, 117, 125, floor_reserve) == 0)


func _count_full_deposits(reserves: PackedFloat32Array, begin: int, end: int,
		minimum: float) -> int:
	var count := 0
	for cell in range(begin, end):
		if reserves[cell] >= minimum:
			count += 1
	return count


func _build_flat_geology_map(n: int, form: int = LandformType.LF.HILL) -> MapData:
	var map := MapData.new(n, 1)
	for i in range(n):
		map.set_cell(HexCell.new(i, 0))
	map._build_indices()
	var temp := PackedFloat32Array(); temp.resize(n); temp.fill(0.55)
	var moist := PackedFloat32Array(); moist.resize(n); moist.fill(0.5)
	var water := PackedByteArray(); water.resize(n); water.fill(0)
	var elevation := PackedFloat32Array(); elevation.resize(n); elevation.fill(0.55)
	var landform := PackedByteArray(); landform.resize(n); landform.fill(form)
	var vegetation := PackedByteArray(); vegetation.resize(n); vegetation.fill(VegetationType.VEG.NONE)
	var zero := PackedByteArray(); zero.resize(n); zero.fill(0)
	var px := PackedFloat32Array(); px.resize(n)
	var py := PackedFloat32Array(); py.resize(n)
	for i in range(n):
		px[i] = float(i % 32) * 19.0
		py[i] = float(i / 32) * 23.0
	map.temp_arr = temp
	map.moisture_arr = moist
	map.plant_available_water_arr = moist.duplicate()
	map.is_water_arr = water
	map.elevation_arr = elevation
	map.landform_arr = landform
	map.vegetation_arr = vegetation
	map.has_river_arr = zero.duplicate()
	map.is_lake_seed_arr = zero.duplicate()
	map.has_volcano_arr = zero.duplicate()
	map.cell_pos_x_arr = px
	map.cell_pos_y_arr = py
	return map


func _correlation(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	if a.size() != b.size() or a.size() < 2:
		return 0.0
	var mean_a := 0.0
	var mean_b := 0.0
	for i in range(a.size()):
		mean_a += a[i]
		mean_b += b[i]
	mean_a /= a.size()
	mean_b /= b.size()
	var covariance := 0.0
	var variance_a := 0.0
	var variance_b := 0.0
	for i in range(a.size()):
		var da := a[i] - mean_a
		var db := b[i] - mean_b
		covariance += da * db
		variance_a += da * da
		variance_b += db * db
	return covariance / sqrt(variance_a * variance_b) if variance_a > 0.0 and variance_b > 0.0 else 0.0


# ─── 工具 ───────────────────────────────────────────────────────
func _res_arr(map: MapData, profiles: Array, id_name: String) -> PackedFloat32Array:
	for p in profiles:
		if String(p.id) == id_name:
			return map.get(ResourceProfileRegistry.reserve_map_field(p))
	return PackedFloat32Array()


func _skip(reason: String) -> void:
	print("  [SKIP] %s" % reason)


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		printerr("  [FAIL] %s" % label)
