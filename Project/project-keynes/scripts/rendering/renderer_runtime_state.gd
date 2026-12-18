extends RefCounted

## Internal runtime layer references, camera/wind/TOD cache, and diagnostics owned by HexRenderer.

const SurfaceWindScript = preload("res://scripts/rendering/surface_wind.gd")

var sky_background: Node
var surface_wind = SurfaceWindScript.new()
var military_visual_layer: MilitaryArmyTokenLayer = null
var military_convoy_layer: MilitaryConvoyLayer = null
var visual_tile_horizon_baker = null
var resource_visual_cpu_ms: float = 0.0
var camera_world_center: Vector2 = Vector2.ZERO
var detail_wind_dir: Vector2 = Vector2(1.0, 0.18)
var detail_wind_boost: float = 0.0
var tod_valid: bool = false
var perf_sampler = null
var set_weather_fronts_log_count: int = 0
var pending_terrain_world_id: int = 0
var _settlement_map_id := 0
var _settlement_cores := PackedByteArray()


## Vegetation follows settlement density. Era, owner and architecture can
## change the building mesh without moving the vegetation clearance boundary.
func changed_settlement_cores(map: MapData, buckets: PackedByteArray,
		cells: PackedInt32Array) -> PackedInt32Array:
	var map_id := map.get_instance_id() if map != null else 0
	if map_id != _settlement_map_id or _settlement_cores.size() != buckets.size():
		_settlement_map_id = map_id
		_settlement_cores = PackedByteArray()
		_settlement_cores.resize(buckets.size())
	var changed := PackedInt32Array()
	for cell in cells:
		if cell >= 0 and cell < buckets.size() and _settlement_cores[cell] != buckets[cell]:
			_settlement_cores[cell] = buckets[cell]
			changed.append(cell)
	# Save restore can replace the complete cache before the first visible
	# delta. Only that mismatch needs a scan beyond the reported cells.
	if _settlement_cores != buckets:
		for cell in buckets.size():
			if _settlement_cores[cell] != buckets[cell]:
				changed.append(cell)
		_settlement_cores = buckets.duplicate()
	return changed
