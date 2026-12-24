class_name WorldSoundscapeSampler
extends RefCounted

## Camera-driven spatial BGS/SE weight sampler.
## Front-end presentation only: reads published MapData arrays and visual layers
## (never touches simulation state or mutates world data).

const TerrainTypeRef = preload("res://scripts/geography/terrain_type.gd")
const WeatherTypeRef = preload("res://scripts/geography/weather_type.gd")

const SAMPLE_GRID_X := 6
const SAMPLE_GRID_Y := 6
const MIN_REFRESH_SEC := 0.20

const TERRAIN_OCEAN := int(TerrainTypeRef.TERRAIN.OCEAN)
const TERRAIN_COAST := int(TerrainTypeRef.TERRAIN.COAST)
const TERRAIN_LAKE := int(TerrainTypeRef.TERRAIN.LAKE)
const TERRAIN_REEF := int(TerrainTypeRef.TERRAIN.REEF)
const TERRAIN_KELP := int(TerrainTypeRef.TERRAIN.KELP)

const TERRAIN_PLAIN := int(TerrainTypeRef.TERRAIN.PLAIN)
const TERRAIN_GRASSLAND := int(TerrainTypeRef.TERRAIN.GRASSLAND)
const TERRAIN_SAVANNA := int(TerrainTypeRef.TERRAIN.SAVANNA)
const TERRAIN_STEPPE := int(TerrainTypeRef.TERRAIN.STEPPE)
const TERRAIN_FLOODPLAIN := int(TerrainTypeRef.TERRAIN.FLOODPLAIN)

const TERRAIN_HILL := int(TerrainTypeRef.TERRAIN.HILL)
const TERRAIN_MOUNTAIN := int(TerrainTypeRef.TERRAIN.MOUNTAIN)
const TERRAIN_MESA := int(TerrainTypeRef.TERRAIN.MESA)

const TERRAIN_FOREST := int(TerrainTypeRef.TERRAIN.FOREST)
const TERRAIN_JUNGLE := int(TerrainTypeRef.TERRAIN.JUNGLE)
const TERRAIN_TAIGA := int(TerrainTypeRef.TERRAIN.TAIGA)
const TERRAIN_MANGROVE := int(TerrainTypeRef.TERRAIN.MANGROVE)
const TERRAIN_SWAMP := int(TerrainTypeRef.TERRAIN.SWAMP)

var _last_sample_sec := -10.0
var _last_weights := {
	"ocean": 0.0,
	"grassland": 0.0,
	"mountain": 0.0,
	"jungle": 0.0,
	"city": 0.0,
	"road": 0.0,
	"frontline": 0.0,
	"rain": 0.0,
	"storm": 0.0,
	"snow": 0.0,
}
var _last_pans := {
	"ocean": 0.0,
	"grassland": 0.0,
	"mountain": 0.0,
	"jungle": 0.0,
	"city": 0.0,
	"road": 0.0,
	"frontline": 0.0,
	"rain": 0.0,
	"storm": 0.0,
	"snow": 0.0,
}


## Returns horizontal screen-space stereo pan (-1.0 left .. +1.0 right) per biome
## from the most recent `sample_view()` call.
func last_pans() -> Dictionary:
	return _last_pans.duplicate()


func sample_view(
		map_data: MapData,
		world_rect: Rect2,
		hex_size: float,
		road_cells: Dictionary = {},
		city_cells: Dictionary = {},
		force: bool = false,
		fog_enabled: bool = false,
		frontline_cells: Dictionary = {}) -> Dictionary:
	var now := float(Time.get_ticks_msec()) * 0.001
	if not force and (now - _last_sample_sec) < MIN_REFRESH_SEC:
		return _last_weights
	_last_sample_sec = now

	if map_data == null or world_rect.size.x <= 1.0 or world_rect.size.y <= 1.0:
		return _last_weights

	var terrain_arr := map_data.terrain_arr
	var water_arr := map_data.is_water_arr
	var elev_arr := map_data.elevation_arr
	var vis_arr := map_data.visible_arr
	var weather_type_arr: PackedByteArray = map_data.weather_type_arr if "weather_type_arr" in map_data else PackedByteArray()
	var weather_int_arr: PackedFloat32Array = map_data.weather_intensity_arr if "weather_intensity_arr" in map_data else PackedFloat32Array()
	var use_fog_mask := fog_enabled and map_data.fog_solved and not vis_arr.is_empty()
	var cell_count := map_data.cell_count()
	if cell_count <= 0 or terrain_arr.size() < cell_count:
		return _last_weights

	var w_ocean := 0.0
	var w_grass := 0.0
	var w_mtn := 0.0
	var w_jungle := 0.0
	var w_city := 0.0
	var w_road := 0.0
	var w_frontline := 0.0
	var w_rain := 0.0
	var w_storm := 0.0
	var w_snow := 0.0
	var px_ocean := 0.0
	var px_grass := 0.0
	var px_mtn := 0.0
	var px_jungle := 0.0
	var px_city := 0.0
	var px_road := 0.0
	var px_frontline := 0.0
	var px_rain := 0.0
	var px_storm := 0.0
	var px_snow := 0.0
	var w_total := 0.0

	var sz := maxf(hex_size, 1.0)
	var center := world_rect.get_center()
	var half_diag := maxf(world_rect.size.length() * 0.5, 1.0)

	for gy in range(SAMPLE_GRID_Y):
		var fy := (float(gy) + 0.5) / float(SAMPLE_GRID_Y)
		var wy := world_rect.position.y + world_rect.size.y * fy
		for gx in range(SAMPLE_GRID_X):
			var fx := (float(gx) + 0.5) / float(SAMPLE_GRID_X)
			var pan_x := clampf((fx - 0.5) * 2.0, -1.0, 1.0)
			var wx := world_rect.position.x + world_rect.size.x * fx
			var cube := HexUtils.world_to_cube(Vector2(wx, wy), sz)
			var off := HexUtils.v3_to_offset(cube)
			var row := clampi(off.y, 0, map_data.height - 1)
			var col := posmod(off.x, map_data.width)
			var wrapped := HexUtils.offset_to_cube(col, row)
			var cell = map_data.get_cell_by_cube(wrapped)
			if cell == null:
				continue
			var idx := int(cell.index)
			if idx < 0 or idx >= cell_count:
				continue
			if use_fog_mask and idx < vis_arr.size() and vis_arr[idx] == 0:
				continue

			# Center-focused falloff so what is directly under the camera dominates.
			var dist_norm := Vector2(wx, wy).distance_to(center) / half_diag
			var weight := clampf(1.35 - dist_norm * 0.95, 0.20, 1.35)
			w_total += weight

			var t := int(terrain_arr[idx])
			var is_w := idx < water_arr.size() and water_arr[idx] != 0
			var elev := float(elev_arr[idx]) if idx < elev_arr.size() else 0.0

			if is_w or t == TERRAIN_OCEAN or t == TERRAIN_COAST or t == TERRAIN_LAKE or t == TERRAIN_REEF or t == TERRAIN_KELP:
				w_ocean += weight
				px_ocean += weight * pan_x
			elif t == TERRAIN_MOUNTAIN or elev >= 0.72:
				w_mtn += weight
				px_mtn += weight * pan_x
			elif t == TERRAIN_HILL or t == TERRAIN_MESA:
				var hm_w := weight * 0.45
				w_mtn += hm_w
				px_mtn += hm_w * pan_x
				w_grass += hm_w
				px_grass += hm_w * pan_x
			elif t == TERRAIN_JUNGLE or t == TERRAIN_FOREST or t == TERRAIN_TAIGA or t == TERRAIN_MANGROVE or t == TERRAIN_SWAMP:
				w_jungle += weight
				px_jungle += weight * pan_x
			elif t == TERRAIN_GRASSLAND or t == TERRAIN_PLAIN or t == TERRAIN_SAVANNA or t == TERRAIN_STEPPE or t == TERRAIN_FLOODPLAIN:
				w_grass += weight
				px_grass += weight * pan_x
			else:
				var fallback_w := weight * 0.35
				w_grass += fallback_w
				px_grass += fallback_w * pan_x

			if city_cells.has(idx):
				var city_w := weight * 2.2
				w_city += city_w
				px_city += city_w * pan_x
			if road_cells.has(idx):
				var road_w := weight * 1.8
				w_road += road_w
				px_road += road_w * pan_x
			if frontline_cells.has(idx):
				var intensity := maxf(0.5, float(frontline_cells[idx]))
				var front_w := weight * 2.6 * intensity
				w_frontline += front_w
				px_frontline += front_w * pan_x

			if idx < weather_type_arr.size():
				var wt := int(weather_type_arr[idx])
				var wi := clampf(float(weather_int_arr[idx]), 0.0, 1.0) if idx < weather_int_arr.size() else 0.7
				if wt == int(WeatherTypeRef.WT.RAIN):
					var rw := weight * clampf(wi, 0.35, 1.0)
					w_rain += rw
					px_rain += rw * pan_x
				elif wt == int(WeatherTypeRef.WT.STORM):
					var srw := weight * clampf(wi, 0.55, 1.0)
					var ssw := weight * clampf(wi, 0.45, 1.0)
					w_rain += srw
					px_rain += srw * pan_x
					w_storm += ssw
					px_storm += ssw * pan_x
				elif wt == int(WeatherTypeRef.WT.MONSOON):
					var mrw := weight * clampf(wi * 1.1, 0.65, 1.0)
					var msw := weight * clampf(wi * 0.9, 0.40, 1.0)
					w_rain += mrw
					px_rain += mrw * pan_x
					w_storm += msw
					px_storm += msw * pan_x
				elif wt == int(WeatherTypeRef.WT.BLIZZARD):
					var bsw := weight * clampf(wi, 0.45, 1.0)
					w_snow += bsw
					px_snow += bsw * pan_x

	if w_total <= 0.001:
		return _last_weights

	_last_weights = {
		"ocean": clampf((w_ocean / w_total) * 1.35, 0.0, 1.0),
		"grassland": clampf((w_grass / w_total) * 1.25, 0.0, 1.0),
		"mountain": clampf((w_mtn / w_total) * 1.50, 0.0, 1.0),
		"jungle": clampf((w_jungle / w_total) * 1.45, 0.0, 1.0),
		"city": clampf((w_city / w_total) * 1.80, 0.0, 1.0),
		"road": clampf((w_road / w_total) * 1.60, 0.0, 1.0),
		"frontline": clampf((w_frontline / w_total) * 2.00, 0.0, 1.0),
		"rain": clampf((w_rain / w_total) * 1.60, 0.0, 1.0),
		"storm": clampf((w_storm / w_total) * 1.65, 0.0, 1.0),
		"snow": clampf((w_snow / w_total) * 1.60, 0.0, 1.0),
	}
	_last_pans = {
		"ocean": clampf(px_ocean / w_ocean, -1.0, 1.0) if w_ocean > 0.001 else 0.0,
		"grassland": clampf(px_grass / w_grass, -1.0, 1.0) if w_grass > 0.001 else 0.0,
		"mountain": clampf(px_mtn / w_mtn, -1.0, 1.0) if w_mtn > 0.001 else 0.0,
		"jungle": clampf(px_jungle / w_jungle, -1.0, 1.0) if w_jungle > 0.001 else 0.0,
		"city": clampf(px_city / w_city, -1.0, 1.0) if w_city > 0.001 else 0.0,
		"road": clampf(px_road / w_road, -1.0, 1.0) if w_road > 0.001 else 0.0,
		"frontline": clampf(px_frontline / w_frontline, -1.0, 1.0) if w_frontline > 0.001 else 0.0,
		"rain": clampf(px_rain / w_rain, -1.0, 1.0) if w_rain > 0.001 else 0.0,
		"storm": clampf(px_storm / w_storm, -1.0, 1.0) if w_storm > 0.001 else 0.0,
		"snow": clampf(px_snow / w_snow, -1.0, 1.0) if w_snow > 0.001 else 0.0,
	}
	return _last_weights
