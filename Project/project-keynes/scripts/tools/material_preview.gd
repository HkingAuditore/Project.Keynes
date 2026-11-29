@tool
extends Node2D
class_name MaterialPreview

## 编辑器材质预览。
##
## 这个场景只拥有地图生成器和渲染节点，不创建 PlayerGame 的会话、UI、时钟
## 或每日模拟。MapGenerator 仍使用正式的 native generation + bake 链路，因而
## 预览中的纹理、地形和水面输入与正式玩家地图相同。

const MapConfigScript = preload("res://scripts/tools/material_preview_config.gd")
const MapGeneratorScript = preload("res://scripts/tools/material_preview_generator.gd")

@export_group("Preview Map")
@export_range(10, 120, 1) var map_width: int = 32:
	set(value):
		map_width = clampi(value, 10, 120)
		_queue_generation()
@export_range(8, 96, 1) var map_height: int = 24:
	set(value):
		map_height = clampi(value, 8, 96)
		_queue_generation()
@export_range(1, 2147483647, 1) var initial_seed: int = 1357911:
	set(value):
		initial_seed = maxi(value, 1)
		_queue_generation()
@export_range(8.0, 48.0, 1.0) var preview_hex_size: float = 22.0:
	set(value):
		preview_hex_size = clampf(value, 8.0, 48.0)
		_queue_generation()

@export_group("Generation Controls")
@export_range(1, 8, 1) var num_continents: int = 2:
	set(value):
		num_continents = clampi(value, 1, 8)
		_queue_generation()
@export_range(0.1, 0.8, 0.01) var sea_level: float = 0.42:
	set(value):
		sea_level = clampf(value, 0.1, 0.8)
		_queue_generation()
@export_range(0.2, 0.9, 0.01) var continent_size: float = 0.9:
	set(value):
		continent_size = clampf(value, 0.2, 0.9)
		_queue_generation()
@export_range(0, 100, 1) var terrain_ruggedness: int = 50:
	set(value):
		terrain_ruggedness = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var terrain_diversity: int = 50:
	set(value):
		terrain_diversity = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var mineral_abundance: int = 50:
	set(value):
		mineral_abundance = clampi(value, 0, 100)
		_queue_generation()

@export_group("Land and Hydrology")
@export_range(0, 100, 1) var continent_spacing: int = 55:
	set(value):
		continent_spacing = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var island_amount: int = 50:
	set(value):
		island_amount = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var coast_roughness: int = 50:
	set(value):
		coast_roughness = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var relief_amount: int = 55:
	set(value):
		relief_amount = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var mountain_amount: int = 60:
	set(value):
		mountain_amount = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var valley_amount: int = 45:
	set(value):
		valley_amount = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var wetness: int = 55:
	set(value):
		wetness = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var coastal_wetness: int = 55:
	set(value):
		coastal_wetness = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var rain_shadow: int = 50:
	set(value):
		rain_shadow = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var lake_density: int = 45:
	set(value):
		lake_density = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var lake_size: int = 55:
	set(value):
		lake_size = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var river_density: int = 55:
	set(value):
		river_density = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var short_rivers: int = 50:
	set(value):
		short_rivers = clampi(value, 0, 100)
		_queue_generation()
@export_range(0, 100, 1) var volcano_amount: int = 40:
	set(value):
		volcano_amount = clampi(value, 0, 100)
		_queue_generation()
@export var generate_on_load: bool = true
@export_tool_button("生成预览地图") var generate_preview_button = _generate_preview_button

@onready var _renderer: HexRenderer = $HexRenderer
@onready var _camera: MapCamera = $MapCamera
@onready var _weather_preview = $MaterialPreviewWeatherLayer

var _generator: MapGenerator = null
var _map: MapData = null
var _world: WorldData = null
var _generation_queued := false
var _generation_running := false
var _generation_requested_again := false
var _force_generation_queued := false
var _generation_serial := 0
var _renderer_ready_in_editor := false


func _ready() -> void:
	# HexRenderer 本身是运行时脚本。编辑器中的 @tool 父节点负责显式初始化它，
	# 避免给正式 player_game.tscn 的整套渲染器增加 editor-side 副作用。
	_ensure_editor_renderer_ready()
	if _camera != null and not _camera.view_changed.is_connected(_on_camera_view_changed):
		_camera.view_changed.connect(_on_camera_view_changed)
	if generate_on_load:
		_queue_generation()


func _ensure_editor_renderer_ready() -> void:
	if not Engine.is_editor_hint() or _renderer_ready_in_editor or _renderer == null:
		return
	if _renderer.get_node_or_null("WorldQuad") == null:
		_renderer._ready()
	_renderer_ready_in_editor = true


func _generate_preview_button() -> void:
	_queue_generation(true)


func _queue_generation(force: bool = false) -> void:
	if not is_inside_tree() or (not generate_on_load and not force):
		return
	_generation_requested_again = true
	_force_generation_queued = _force_generation_queued or force
	if _generation_running:
		# 参数在烘焙期间变化时立即使当前结果失效。旧任务会在 generation
		# sequence 的下一个 epoch 检查点退出，完成后再按最新 Inspector 值生成。
		_generation_serial += 1
		if _generator != null:
			_generator._loading_epoch += 1
		return
	if _generation_queued:
		return
	_generation_queued = true
	call_deferred("_start_queued_generation")


func _start_queued_generation() -> void:
	_generation_queued = false
	var force_generation := _force_generation_queued
	_force_generation_queued = false
	if not is_inside_tree() or (not generate_on_load and not force_generation):
		return
	if _generation_running:
		_generation_requested_again = true
		return
	_generate_preview()


func _generate_preview() -> void:
	_generation_running = true
	_generation_requested_again = false
	_generation_serial += 1
	var serial := _generation_serial
	if _generator != null:
		# 让上一轮 generate() 在下一个检查点返回 superseded，避免参数连续调整
		# 时把旧结果重新绑定到渲染器。
		_generator._loading_epoch += 1
	_generator = MapGeneratorScript.new()
	var cfg: MapConfig = MapConfigScript.new()
	cfg.width = map_width
	cfg.height = map_height
	cfg.seed = initial_seed
	cfg.num_continents = num_continents
	cfg.sea_level = sea_level
	cfg.continent_size = continent_size
	cfg.terrain_ruggedness = terrain_ruggedness
	cfg.terrain_diversity = terrain_diversity
	cfg.mineral_abundance = mineral_abundance
	cfg.enable_ocean_heat_transport = false
	cfg.enable_cyclone_wake = false
	_generator.preview_only = true
	_generator.preview_climate_overrides = _build_climate_overrides()
	var result: Dictionary = await _generator.generate(cfg, preview_hex_size)
	if serial != _generation_serial or not is_inside_tree():
		_generation_running = false
		if _generation_requested_again:
			_queue_generation()
		return
	if result.is_empty() or not result.has("map") or not result.has("world_data"):
		push_warning("[material-preview] 地图生成失败，检查 native extension 和输出日志。")
		_generation_running = false
		if _generation_requested_again:
			_queue_generation()
		return
	_map = result["map"] as MapData
	_world = result["world_data"] as WorldData
	_renderer.set_map(_map, _world)
	var bounds := _world.world_bounds
	_weather_preview.setup(
		bounds,
		_world.enum_atlas_tex,
		_world.noise_tex,
		preview_hex_size,
		_world.weather_lut_tex,
		_world.derived_size,
		_world.wrap_period_x,
		_map)
	_weather_preview.set_world_ref(_world)
	_camera.set_world_bounds(bounds)
	_camera.fit_to_viewport(1.05, Rect2(), false)
	_camera.center_on_bounds()
	_renderer.set_camera_view(bounds, _camera.position, _camera.zoom.x)
	_generation_running = false
	if _generation_requested_again:
		_queue_generation()


func _mix(low: float, high: float, percent: int) -> float:
	return lerpf(low, high, clampf(float(percent) / 100.0, 0.0, 1.0))


func _mixi(low: int, high: int, percent: int) -> int:
	return int(round(_mix(float(low), float(high), percent)))


func _build_climate_overrides() -> Dictionary:
	var overrides := {
		"moisture_land_base": _mix(0.08, 0.30, wetness),
		"moisture_precip_gain": _mix(2.0, 4.8, wetness),
		"moisture_continental_dry": _mix(0.045, 0.012, wetness),
		"hydro_lake_min_cells": _mixi(16, 4, lake_density),
		"hydro_lake_min_depth": _mix(0.030, 0.010, lake_density),
		"hydro_lake_min_volume": _mix(0.50, 0.10, lake_density),
		"river_channel_init_cells": _mixi(30, 7, river_density),
		"hydro_river_min_length": _mixi(10, 3, short_rivers),
		"max_volcanoes": _mixi(0, 18, volcano_amount),
		"volcano_min_dist": _mixi(14, 3, volcano_amount),
		"main_separation_factor": _mix(0.62, 1.12, continent_spacing),
		"satellites_per_main": _mixi(0, 7, island_amount),
		"satellite_radius_min": _mix(0.26, 0.12, island_amount),
		"satellite_radius_max": _mix(0.48, 0.28, island_amount),
		"satellite_separation_factor": _mix(0.30, 0.80, continent_spacing),
		"continent_warp_amp": _mix(0.04, 0.30, coast_roughness),
		"meso_weight": _mix(0.12, 0.48, coast_roughness),
		"macro_relief_weight": _mix(0.08, 0.45, relief_amount),
		"ridge_boost_amp": _mix(0.25, 1.15, mountain_amount),
		"spl_uplift_rate": _mix(0.04, 0.18, mountain_amount),
		"orographic_boost": _mix(0.35, 2.2, mountain_amount),
		"spl_iters": _mixi(0, 30, valley_amount),
		"spl_erodibility": _mix(0.35, 2.60, valley_amount),
		"moisture_coastal_floor": _mix(0.25, 0.62, coastal_wetness),
		"coastal_moisture_boost": _mix(0.05, 0.38, coastal_wetness),
		"rain_shadow_threshold": _mix(0.22, 0.06, rain_shadow),
		"rain_shadow_factor": _mix(0.88, 0.28, rain_shadow),
		"rain_shadow_lookback": _mixi(1, 5, rain_shadow),
		"lake_seed_freq": _mix(0.090, 0.035, lake_size),
		"lake_seed_depth": _mix(0.05, 0.16, lake_size),
		"lake_seed_threshold": _mix(0.72, 0.48, lake_density),
	}
	return overrides


func _on_camera_view_changed(world_rect: Rect2, center: Vector2, zoom_value: float) -> void:
	if _renderer != null and _map != null:
		_renderer.set_camera_view(world_rect, center, zoom_value)
