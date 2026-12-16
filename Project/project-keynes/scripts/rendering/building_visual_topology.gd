class_name BuildingVisualTopology
extends RefCounted

## Static map context (coast mask, terrain slope, regional architectural style)
## plus fog-of-war-safe dynamic 6-neighbor known-settlement connectivity.
##
## Strictly reads published MapData static arrays and player-owned
## BuildingVisualIntelCache rows. Never reads simulation state or hidden cells.

const REG_TEMPERATE := 0
const REG_MEDITERRANEAN := 1
const REG_ARID := 2
const REG_EAST_ASIAN := 3
const REG_NORDIC := 4

# Unit hex edge directions matching HexUtils.CUBE_DIRECTIONS (E, NE, NW, W, SW, SE).
const HEX_DIR_X := [1.0, 0.5, -0.5, -1.0, -0.5, 0.5]
const HEX_DIR_Y := [0.0, -0.8660254, -0.8660254, 0.0, 0.8660254, 0.8660254]

var _map: MapData
var _cell_count := 0
var coast_mask := PackedByteArray()
var terrain_slope := PackedByteArray()
var slope_dir := PackedByteArray()
var region_style := PackedByteArray()
var neighbor_settlement_mask := PackedByteArray()
var _known_present := PackedByteArray()


func configure(map: MapData) -> void:
	_map = map
	_cell_count = map.cell_count() if map != null else 0
	coast_mask.resize(_cell_count)
	coast_mask.fill(0)
	terrain_slope.resize(_cell_count)
	terrain_slope.fill(0)
	slope_dir.resize(_cell_count)
	slope_dir.fill(0)
	region_style.resize(_cell_count)
	region_style.fill(REG_TEMPERATE)
	neighbor_settlement_mask.resize(_cell_count)
	neighbor_settlement_mask.fill(0)
	_known_present.resize(_cell_count)
	_known_present.fill(0)
	if _map == null or _cell_count <= 0:
		return
	var has_idx: bool = _map.has_indices()
	var has_elev: bool = _map.elevation_arr.size() >= _cell_count
	var has_lf: bool = _map.landform_arr.size() >= _cell_count
	var has_terr: bool = _map.terrain_arr.size() >= _cell_count
	var has_temp: bool = _map.temp_baseline_year_arr.size() >= _cell_count
	var has_moist: bool = _map.base_moisture_arr.size() >= _cell_count

	for c in _cell_count:
		var is_w := _is_water(c)
		var cmask := 0
		var gx := 0.0
		var gy := 0.0
		var e0 := _map.elevation_arr[c] if has_elev else 0.0
		if has_idx:
			for d in 6:
				var nb: int = _map.neighbor_index(c, d)
				if nb < 0 or nb >= _cell_count:
					continue
				if _is_water(nb):
					cmask |= (1 << d)
				if has_elev and not is_w:
					var de := _map.elevation_arr[nb] - e0
					gx += de * float(HEX_DIR_X[d])
					gy += de * float(HEX_DIR_Y[d])
		coast_mask[c] = cmask

		var slope_val := clampf(Vector2(gx, gy).length() * 2.2, 0.0, 1.0)
		var lf := int(_map.landform_arr[c]) if has_lf else LandformType.LF.PLAIN
		if lf == LandformType.LF.HILL or lf == LandformType.LF.BADLANDS:
			slope_val = maxf(slope_val, 0.42)
		elif lf == LandformType.LF.MOUNTAIN or lf == LandformType.LF.CANYON or lf == LandformType.LF.PEAK:
			slope_val = maxf(slope_val, 0.78)
		terrain_slope[c] = clampi(int(round(slope_val * 255.0)), 0, 255)
		var ang := atan2(gy, gx)
		if ang < 0.0:
			ang += TAU
		slope_dir[c] = clampi(int(round(ang / TAU * 255.0)), 0, 255)

		var terr := int(_map.terrain_arr[c]) if has_terr else TerrainType.TERRAIN.GRASSLAND
		var temp := _map.temp_baseline_year_arr[c] if has_temp else 0.5
		var moist := _map.base_moisture_arr[c] if has_moist else 0.5
		region_style[c] = _classify_region_style(terr, lf, temp, moist, cmask != 0)


func _is_water(cell: int) -> bool:
	if _map == null or cell < 0 or cell >= _cell_count:
		return true
	if cell < _map.is_water_arr.size() and _map.is_water_arr[cell] != 0:
		return true
	if cell < _map.landform_arr.size():
		return LandformType.is_water(int(_map.landform_arr[cell]))
	return false


static func _classify_region_style(terr: int, lf: int, temp: float,
		moist: float, coastal: bool) -> int:
	match terr:
		TerrainType.TERRAIN.DESERT, TerrainType.TERRAIN.COLD_DESERT, \
		TerrainType.TERRAIN.BADLANDS, TerrainType.TERRAIN.SALT_FLAT, \
		TerrainType.TERRAIN.OASIS, TerrainType.TERRAIN.MESA, \
		TerrainType.TERRAIN.STEPPE:
			return REG_ARID
		TerrainType.TERRAIN.SHRUBLAND, TerrainType.TERRAIN.CHAPARRAL:
			return REG_MEDITERRANEAN
		TerrainType.TERRAIN.TUNDRA, TerrainType.TERRAIN.SNOW, \
		TerrainType.TERRAIN.TAIGA, TerrainType.TERRAIN.MOOR, \
		TerrainType.TERRAIN.GLACIER:
			return REG_NORDIC
		TerrainType.TERRAIN.JUNGLE, TerrainType.TERRAIN.SWAMP, \
		TerrainType.TERRAIN.DELTA, TerrainType.TERRAIN.MANGROVE:
			return REG_EAST_ASIAN
		TerrainType.TERRAIN.SAVANNA:
			return REG_ARID if moist < 0.32 else REG_MEDITERRANEAN
	if lf == LandformType.LF.BADLANDS or lf == LandformType.LF.CANYON:
		return REG_ARID
	if temp <= 0.28:
		return REG_NORDIC
	if temp >= 0.56 and moist <= 0.36:
		return REG_MEDITERRANEAN if coastal else REG_ARID
	if temp >= 0.48 and moist >= 0.62:
		return REG_EAST_ASIAN
	return REG_TEMPERATE


## Updates known-settlement presence from player-owned intel and returns the
## deduplicated cell set to submit (original changed_cells plus any known land
## neighbors whose 6-bit neighbor_settlement_mask actually changed).
func sync_known_cells(intel: BuildingVisualIntelCache,
		changed_cells: PackedInt32Array) -> PackedInt32Array:
	if _map == null or _cell_count <= 0 or changed_cells.is_empty():
		return PackedInt32Array()
	var has_idx: bool = _map.has_indices()
	var submit_set := {}
	var flipped: Array[int] = []
	for raw_cell in changed_cells:
		var cell := int(raw_cell)
		if cell < 0 or cell >= _cell_count:
			continue
		submit_set[cell] = true
		var row := intel.row_for_cell(cell) if intel != null else {}
		var present := 1 if (not row.is_empty() and not _is_water(cell)) else 0
		if _known_present[cell] != present:
			_known_present[cell] = present
			flipped.append(cell)

	if has_idx and not flipped.is_empty():
		for cell in flipped:
			# Update self mask from known neighbors when first becoming present.
			neighbor_settlement_mask[cell] = _compute_neighbor_mask(cell)
			for d in 6:
				var nb: int = _map.neighbor_index(cell, d)
				if nb < 0 or nb >= _cell_count:
					continue
				var next_mask := _compute_neighbor_mask(nb)
				if next_mask != neighbor_settlement_mask[nb]:
					neighbor_settlement_mask[nb] = next_mask
					# Only replan neighbors that actually have a known settlement.
					if _known_present[nb] != 0:
						submit_set[nb] = true

	var out := PackedInt32Array()
	for k in submit_set.keys():
		out.append(int(k))
	out.sort()
	return out


func _compute_neighbor_mask(cell: int) -> int:
	if _map == null or not _map.has_indices() or cell < 0 or cell >= _cell_count:
		return 0
	var mask := 0
	for d in 6:
		var nb: int = _map.neighbor_index(cell, d)
		if nb >= 0 and nb < _cell_count and _known_present[nb] != 0:
			mask |= (1 << d)
	return mask


func region_style_for_cell(cell: int) -> int:
	if cell >= 0 and cell < region_style.size():
		return int(region_style[cell])
	return REG_TEMPERATE


func is_coastal_cell(cell: int) -> bool:
	return cell >= 0 and cell < coast_mask.size() and coast_mask[cell] != 0


## Appends published WorldData terrain buffers (flow, water depth, biome water,
## elevation) to the native cache config without copying pixel loops in GDScript.
static func append_world_terrain_config(config: Dictionary, world: WorldData) -> void:
	if world == null:
		return
	var bounds := world.world_bounds
	if bounds.size.x <= 1.0e-6 or bounds.size.y <= 1.0e-6:
		return
	var dw := world.derived_size.x
	var dh := world.derived_size.y
	var derived_n := dw * dh
	var hw := world.hm_size.x
	var hh := world.hm_size.y
	var hm_n := hw * hh
	var attached := false
	if dw > 0 and dh > 0:
		if world.flow_buffer.size() == derived_n:
			config["flow_buffer"] = world.flow_buffer
			attached = true
		if world.water_depth_buffer.size() == derived_n:
			config["water_depth_buffer"] = world.water_depth_buffer
			attached = true
		if world.biome_buffer.size() == derived_n:
			config["biome_buffer"] = world.biome_buffer
			attached = true
		if attached:
			config["flow_w"] = dw
			config["flow_h"] = dh
	if hw > 0 and hh > 0 and world.height_buffer.size() == hm_n:
		config["height_buffer"] = world.height_buffer
		config["height_w"] = hw
		config["height_h"] = hh
		config["sea_level"] = world.sea_level
		attached = true
	if attached:
		config["flow_origin_x"] = bounds.position.x
		config["flow_origin_y"] = bounds.position.y
		config["flow_size_x"] = bounds.size.x
		config["flow_size_y"] = bounds.size.y
		config["flow_wrap_period_x"] = world.wrap_period_x
