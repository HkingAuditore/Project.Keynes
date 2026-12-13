extends SceneTree

## Verifies that:
## 1) Inland depressions below sea_level do not stay permanently FLOODING in CLEAR/dry weather
##    even when their baseline moisture stays >= 0.50.
## 2) Lowland flood elevation threshold scales relative to sea_level (not hardcoded 0.50).
## 3) C++ (run_weather_distribute_pass) and GDScript fallback produce identical cover transitions.

const WeatherFeedbackScript = preload("res://scripts/weather/feedback.gd")


func _initialize() -> void:
	var failures := PackedStringArray()
	var ran := [0]
	_run_case(false, failures, ran)
	if ClassDB.class_exists("DCWorldExt"):
		_run_case(true, failures, ran)

	if failures.is_empty() and ran[0] >= 1:
		print("[weather-flood-recession] PASS (%d backends)" % ran[0])
		quit(0)
		return
	if ran[0] < 1:
		failures.append("no test backend completed")
	for f in failures:
		push_error("[weather-flood-recession] FAIL: %s" % f)
	quit(1)


func _run_case(use_native: bool, failures: PackedStringArray, ran: Array) -> void:
	var tag := "native" if use_native else "gdscript"
	var map := MapData.new(3, 1)
	var world := WorldData.new()
	world.sea_level = 0.50
	var cells: Array[HexCell] = []
	for q in range(3):
		var c := HexCell.new(q, 0)
		c.index = q
		c.terrain = TerrainType.TERRAIN.PLAIN
		c.landform = LandformType.LF.PLAIN
		c.cover = CoverType.CV.NONE
		c.temperature = 0.55
		c.moisture = 0.72
		c.base_moisture = 0.72
		cells.append(c)
		map.set_cell(c)
	# Cell 0: inland depression below sea_level (0.45 < 0.50)
	cells[0].elevation = 0.45
	# Cell 1: coastal lowland just above sea_level (0.54, land_h = 0.08 < 0.15)
	cells[1].elevation = 0.54
	# Cell 2: highland above lowland threshold (0.75, land_h = 0.50)
	cells[2].elevation = 0.75
	map._build_indices()
	var n := map.cell_count()
	map.temp_arr.resize(n)
	map.moisture_arr.resize(n)
	map.elevation_arr.resize(n)
	map.landform_arr.resize(n)
	map.terrain_arr.resize(n)
	map.cover_arr.resize(n)
	map.snow_cover_arr.resize(n)
	map.snowpack_arr.resize(n)
	map.water_balance_30d_arr.resize(n)
	map.soil_moisture_arr.resize(n)
	map.heat_input_arr.resize(n)
	map.weather_field_init_arr.resize(n)
	map.weather_type_arr.resize(n)
	map.weather_intensity_arr.resize(n)
	map.weather_precip_arr.resize(n)
	for i in range(n):
		map.heat_input_arr[i] = 0.5
		map.temp_arr[i] = 0.55
		map.moisture_arr[i] = 0.72
		map.elevation_arr[i] = cells[i].elevation
		map.landform_arr[i] = cells[i].landform
		map.terrain_arr[i] = cells[i].terrain
		map.cover_arr[i] = cells[i].cover

	var ws := WeatherSystem.new()
	ws.init(42, Rect2(0, 0, 100, 100), 22.0)
	ws._state.sea_level = world.sea_level

	var dc_ext = null
	if use_native:
		dc_ext = ClassDB.instantiate("DCWorldExt")
		if not bool(dc_ext.bind_map_data(map)):
			failures.append("[native] bind_map_data failed")
			return
		ws._data_core_world_ext = dc_ext

	# Step 1: Moderate rain on all 3 cells -> cells 0 & 1 flood, cell 2 stays NONE.
	_set_weather(map, WeatherType.WT.RAIN, 0.40, 0.25)
	_step_distribute(ws, map, dc_ext, use_native)
	var cov_rain := _read_covers(map, use_native)
	if cov_rain[0] != CoverType.CV.FLOODING:
		failures.append("[%s] rain: inland depression should flood, got %d" % [tag, cov_rain[0]])
	if cov_rain[1] != CoverType.CV.FLOODING:
		failures.append("[%s] rain: coastal lowland above sea_level should flood, got %d" % [tag, cov_rain[1]])
	if cov_rain[2] != CoverType.CV.NONE:
		failures.append("[%s] rain: highland should not flood under moderate rain, got %d" % [tag, cov_rain[2]])

	# Step 2: Weather turns CLEAR (precip=0) while moisture stays >= 0.70 -> flood MUST recede!
	_set_weather(map, WeatherType.WT.CLEAR, 0.0, 0.0)
	_step_distribute(ws, map, dc_ext, use_native)
	var cov_clear := _read_covers(map, use_native)
	if cov_clear[0] != CoverType.CV.NONE:
		failures.append("[%s] clear: inland depression stayed flooded (%d) despite clear sky" % [tag, cov_clear[0]])
	if cov_clear[1] != CoverType.CV.NONE:
		failures.append("[%s] clear: coastal lowland stayed flooded (%d) despite clear sky" % [tag, cov_clear[1]])

	# Step 3: Flood again, then switch to non-clear dry weather (FOG, intensity=0.3, precip=0.0) -> must recede!
	_set_weather(map, WeatherType.WT.RAIN, 0.40, 0.25)
	_step_distribute(ws, map, dc_ext, use_native)
	_set_weather(map, WeatherType.WT.FOG, 0.30, 0.0)
	_step_distribute(ws, map, dc_ext, use_native)
	var cov_fog := _read_covers(map, use_native)
	if cov_fog[0] != CoverType.CV.NONE:
		failures.append("[%s] fog(dry): inland depression stayed flooded (%d) with moist>=0.50" % [tag, cov_fog[0]])
	ran[0] = int(ran[0]) + 1


func _set_weather(map: MapData, wt: int, intensity: float, precip: float) -> void:
	var cells: Array = map.iter_cells()
	for i in range(cells.size()):
		map.weather_field_init_arr[i] = 1
		map.weather_type_arr[i] = wt
		map.weather_intensity_arr[i] = intensity
		map.weather_precip_arr[i] = precip
		map.moisture_arr[i] = 0.72
		var c: HexCell = cells[i]
		c.moisture = 0.72
		c.weather_field_initialized = true
		c.weather_type = wt
		c.weather_intensity = intensity
		c.weather_precip = precip
		c.current_state["weather"] = wt
		c.current_state["weather_intensity"] = intensity
		c.current_state["weather_precip"] = precip


func _step_distribute(ws: WeatherSystem, map: MapData, dc_ext, use_native: bool) -> void:
	if use_native:
		# Re-bind snapshot after GDScript modified PackedArrays in-place (CoW).
		dc_ext.bind_map_data(map)
		var knobs: Dictionary = ws._native_bridge._build_weather_distribute_knobs(ws, map, map.cell_count())
		var res: Dictionary = dc_ext.run_weather_distribute_pass(knobs)
		if float(res.get("elapsed_ms", -1.0)) < 0.0:
			push_error("run_weather_distribute_pass failed: %s" % str(res))
	else:
		ws._feedback._distribute_weather_field_to_cells_legacy(ws, map)


func _read_covers(map: MapData, use_native: bool) -> Array[int]:
	var out: Array[int] = []
	if use_native:
		for i in range(map.cover_arr.size()):
			out.append(int(map.cover_arr[i]))
	else:
		var cells: Array = map.iter_cells()
		for i in range(cells.size()):
			out.append(int(cells[i].cover))
	return out
