extends Node2D

var _shader_mat: ShaderMaterial
var _scaled := preload("res://scripts/rendering/fog_render_target.gd").new()

# TOD：earth_daylight 的三个相位 uniform 与调试项，与 WeatherLayer 同套。
var _day_night_enabled: bool = true
var _day_phase: float = 0.25
var _season_phase: float = 1.0
var _axial_tilt_rad: float = 0.4101523
var _tod_debug_sun_position_enabled: bool = false
var _tod_debug_sun_uv: Vector2 = Vector2(0.25, 0.5)
var _tod_debug_sun_height_scale: float = 1.0
var _tod_sun_dir: Vector3 = Vector3(0.4, -0.7, 0.6).normalized()
var _tod_exposure: float = 1.0
var _sky_ibl_params: Dictionary = {}


func set_day_night_enabled(v: bool) -> void:
	_day_night_enabled = v
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("day_night_enabled", _day_night_enabled)


func set_day_phase(v: float) -> void:
	_day_phase = fposmod(v, 1.0)
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("day_phase", _day_phase)


func set_season_phase(v: float) -> void:
	_season_phase = v
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("season_phase", _season_phase)


func set_axial_tilt_rad(v: float) -> void:
	_axial_tilt_rad = v
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("axial_tilt_rad", _axial_tilt_rad)


func set_tod_sun_dir(dir: Vector3) -> void:
	var n := dir.normalized()
	if n.length_squared() <= 0.000001:
		n = Vector3(0.4, -0.7, 0.6).normalized()
	_tod_sun_dir = n
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("tod_sun_dir", _tod_sun_dir)


func set_tod_exposure(exposure: float) -> void:
	_tod_exposure = clampf(exposure, 0.2, 2.5)
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("tod_exposure", _tod_exposure)


func set_world_sky_lighting(terrain_mat: ShaderMaterial) -> void:
	if terrain_mat == null:
		return
	for param_name: String in ["sky_ibl_bound", "sky_ambient_strength", "sky_day_sh_l1", "sky_night_sh_l1"]:
		var val: Variant = terrain_mat.get_shader_parameter(param_name)
		if val != null:
			_sky_ibl_params[param_name] = val
			if _shader_mat != null:
				_shader_mat.set_shader_parameter(param_name, val)
	_scaled.dirty = true


func set_tod_debug_sun_position(enabled: bool, uv: Vector2) -> void:
	_tod_debug_sun_position_enabled = enabled
	_tod_debug_sun_uv = uv
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("tod_debug_sun_position_enabled", enabled)
		_shader_mat.set_shader_parameter("tod_debug_sun_uv", uv)


var _eternal_min_elevation_rad: float = deg_to_rad(10.0)
var _eternal_max_hour_angle_rad: float = deg_to_rad(70.0)

func set_eternal_daylight_parameters(min_elevation: float, max_hour_angle: float) -> void:
	_eternal_min_elevation_rad = min_elevation
	_eternal_max_hour_angle_rad = max_hour_angle
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("eternal_min_elevation_rad", min_elevation)
		_shader_mat.set_shader_parameter("eternal_max_hour_angle_rad", max_hour_angle)


func set_tod_debug_sun_height_scale(v: float) -> void:
	_tod_debug_sun_height_scale = clampf(v, 0.2, 1.5)
	_scaled.dirty = true
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("tod_debug_sun_height_scale", _tod_debug_sun_height_scale)
		_shader_mat.set_shader_parameter("eternal_min_elevation_rad", _eternal_min_elevation_rad)
		_shader_mat.set_shader_parameter("eternal_max_hour_angle_rad", _eternal_max_hour_angle_rad)


func _push_tod() -> void:
	if _shader_mat == null:
		return
	_shader_mat.set_shader_parameter("day_night_enabled", _day_night_enabled)
	_shader_mat.set_shader_parameter("day_phase", _day_phase)
	_shader_mat.set_shader_parameter("season_phase", _season_phase)
	_shader_mat.set_shader_parameter("axial_tilt_rad", _axial_tilt_rad)
	_shader_mat.set_shader_parameter("tod_sun_dir", _tod_sun_dir)
	_shader_mat.set_shader_parameter("tod_exposure", _tod_exposure)
	_shader_mat.set_shader_parameter("tod_debug_sun_position_enabled", _tod_debug_sun_position_enabled)
	_shader_mat.set_shader_parameter("tod_debug_sun_uv", _tod_debug_sun_uv)
	_shader_mat.set_shader_parameter("tod_debug_sun_height_scale", _tod_debug_sun_height_scale)
	_shader_mat.set_shader_parameter("eternal_min_elevation_rad", _eternal_min_elevation_rad)
	_shader_mat.set_shader_parameter("eternal_max_hour_angle_rad", _eternal_max_hour_angle_rad)
	for param_name: String in _sky_ibl_params:
		_shader_mat.set_shader_parameter(param_name, _sky_ibl_params[param_name])
