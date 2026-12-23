class_name WorldSoundscapeSampler
extends RefCounted

## Camera-driven spatial BGS/SE weight sampler.
## Front-end presentation only: reads published MapData arrays and visual layers
## (never touches simulation state or mutates world data).

const TerrainTypeRef = preload("res://scripts/geography/terrain_type.gd")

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
}


func sample_view(
		map_data: MapData,
		world_rect: Rect2,
		hex_size: float,
		road_cells: Dictionary = {},
		city_cells: Dictionary = {},
		force: bool = false,
		fog_enabled: bool = false) -> Dictionary:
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
	var w_total := 0.0

	var sz := maxf(hex_size, 1.0)
	var center := world_rect.get_center()
	var half_diag := maxf(world_rect.size.length() * 0.5, 1.0)

	for gy in range(SAMPLE_GRID_Y):
		var fy := (float(gy) + 0.5) / float(SAMPLE_GRID_Y)
		var wy := world_rect.position.y + world_rect.size.y * fy
		for gx in range(SAMPLE_GRID_X):
			var fx := (float(gx) + 0.5) / float(SAMPLE_GRID_X)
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
			elif t == TERRAIN_MOUNTAIN or elev >= 0.72:
				w_mtn += weight
			elif t == TERRAIN_HILL or t == TERRAIN_MESA:
				w_mtn += weight * 0.45
				w_grass += weight * 0.45
			elif t == TERRAIN_JUNGLE or t == TERRAIN_FOREST or t == TERRAIN_TAIGA or t == TERRAIN_MANGROVE or t == TERRAIN_SWAMP:
				w_jungle += weight
			elif t == TERRAIN_GRASSLAND or t == TERRAIN_PLAIN or t == TERRAIN_SAVANNA or t == TERRAIN_STEPPE or t == TERRAIN_FLOODPLAIN:
				w_grass += weight
			else:
				w_grass += weight * 0.35

			if city_cells.has(idx):
				w_city += weight * 2.2
			if road_cells.has(idx):
				w_road += weight * 1.8

	if w_total <= 0.001:
		return _last_weights

	_last_weights = {
		"ocean": clampf((w_ocean / w_total) * 1.35, 0.0, 1.0),
		"grassland": clampf((w_grass / w_total) * 1.25, 0.0, 1.0),
		"mountain": clampf((w_mtn / w_total) * 1.50, 0.0, 1.0),
		"jungle": clampf((w_jungle / w_total) * 1.45, 0.0, 1.0),
		"city": clampf((w_city / w_total) * 1.80, 0.0, 1.0),
		"road": clampf((w_road / w_total) * 1.60, 0.0, 1.0),
	}
	return _last_weights
