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
