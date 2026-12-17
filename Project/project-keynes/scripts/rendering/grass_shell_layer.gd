class_name GrassShellLayer
extends Node2D

## Multi-shell 2.5D instanced grass layer (single-draw-call MultiMeshInstance2D).
## Shares ecological grass_field / grass_color / wind / lighting / cloud textures
## from GrassComputeLayer so both techniques can be A/B compared live via F9.

const SHELL_SHADER_PATH := "res://shaders/grass_shell_layer.gdshader"

@export_range(2, 20, 1) var shell_count: int = 10
@export_range(0.5, 16.0, 0.25) var shell_height_world: float = 4.5
@export_range(0.4, 4.5, 0.05) var tuft_density: float = 1.65
@export_range(0.20, 1.30, 0.02) var blade_thickness: float = 0.62
@export_range(0.30, 2.50, 0.05) var blade_taper: float = 1.15
@export_range(0.15, 2.50, 0.05) var density_scale: float = 1.0
@export_range(0.0, 12.0, 0.25) var wind_bend_world: float = 3.2
@export_range(0.0, 4.0, 0.1) var sway_amp_world: float = 0.85
@export_range(0.40, 2.20, 0.05) var brightness_gain: float = 1.05
@export_range(0.20, 1.80, 0.05) var saturation_gain: float = 1.0
@export_range(0.20, 1.10, 0.02) var root_ao: float = 0.68
@export_range(0.0, 0.25, 0.01) var tip_warm_shift: float = 0.08
@export_range(0.0, 1.0, 0.05) var patch_contrast: float = 0.75
@export_range(0.0, 1.0, 0.02) var root_alpha: float = 0.45
@export_range(0.00, 1.0, 0.02) var tip_alpha: float = 0.88
@export_range(0.02, 0.40, 0.01) var edge_softness: float = 0.14
@export_range(0.05, 0.80, 0.02) var min_light_floor: float = 0.22

var _mmi: MultiMeshInstance2D
var _mm: MultiMesh
var _mat: ShaderMaterial
var _built_shell_count: int = -1


func _ready() -> void:
	z_index = 0
	visible = false
	_ensure_multimesh()


func _ensure_multimesh() -> void:
	if _mmi != null:
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_2D
	_mm.use_custom_data = true
	_mm.mesh = quad

	_mat = ShaderMaterial.new()
	var sh := load(SHELL_SHADER_PATH) as Shader
	if sh != null:
		_mat.shader = sh

	_mmi = MultiMeshInstance2D.new()
	_mmi.name = "GrassShellMultiMesh"
	_mmi.multimesh = _mm
	_mmi.material = _mat
	add_child(_mmi)
	_rebuild_instances()


func _rebuild_instances() -> void:
	if _mm == null:
		return
	var n := clampi(shell_count, 2, 20)
	if n == _built_shell_count:
		return
	_built_shell_count = n
	_mm.instance_count = n
	for i in range(n):
		var h := float(i) / float(maxi(n - 1, 1))
		_mm.set_instance_transform_2d(i, Transform2D.IDENTITY)
		_mm.set_instance_custom_data(i, Color(h, float(i), float(n), 1.0))


func set_field_textures(field_tex: Texture2D, color_tex: Texture2D) -> void:
	_ensure_multimesh()
	if _mat == null:
		return
	_mat.set_shader_parameter("grass_field_tex", field_tex)
	_mat.set_shader_parameter("grass_color_tex", color_tex)


func sync_frame(
	cam_rect: Rect2,
	world_bounds: Rect2,
	wrap_period_x: float,
	zoom_fade: float,
	wind_tex: Texture2D,
	wind_bound: bool,
	wind_domain: Vector4,
	wind_phase: float,
	wind_time: float,
	wl_tex: Texture2D,
	wl_bound: bool,
	wl_scale: float,
	cs_tex: Texture2D,
	cs_bound: bool,
	cs_strength: float,
	cs_wrap_origin: float,
	cs_wrap_period: float,
	tod_exposure: float
) -> void:
	_ensure_multimesh()
	_rebuild_instances()
	if _mmi == null or _mat == null:
		return
	_mmi.position = cam_rect.get_center()
	_mmi.scale = cam_rect.size

	_mat.set_shader_parameter("cam_rect", Vector4(cam_rect.position.x, cam_rect.position.y, cam_rect.size.x, cam_rect.size.y))
	_mat.set_shader_parameter("world_rect", Vector4(world_bounds.position.x, world_bounds.position.y, world_bounds.size.x, world_bounds.size.y))
	_mat.set_shader_parameter("wrap_cfg", Vector4(0.0, wrap_period_x, 0.0, 0.0))
	_mat.set_shader_parameter("wind_domain", wind_domain)
	_mat.set_shader_parameter("wind_state", Vector4(1.0 if wind_bound else 0.0, wind_phase, wind_time, zoom_fade))
	_mat.set_shader_parameter("light_cfg", Vector4(1.0 if wl_bound else 0.0, wl_scale, tod_exposure, min_light_floor))
	_mat.set_shader_parameter("cloud_cfg", Vector4(1.0 if cs_bound else 0.0, cs_strength, cs_wrap_origin, cs_wrap_period))

	if wind_bound and wind_tex != null:
		_mat.set_shader_parameter("surface_wind_tex", wind_tex)
	if wl_bound and wl_tex != null:
		_mat.set_shader_parameter("world_lighting_tex", wl_tex)
	if cs_bound and cs_tex != null:
		_mat.set_shader_parameter("cloud_shadow_tex", cs_tex)

	_mat.set_shader_parameter("shell_height_world", shell_height_world)
	_mat.set_shader_parameter("tuft_density", tuft_density)
	_mat.set_shader_parameter("blade_thickness", blade_thickness)
	_mat.set_shader_parameter("blade_taper", blade_taper)
	_mat.set_shader_parameter("density_scale", density_scale)
	_mat.set_shader_parameter("wind_bend_world", wind_bend_world)
	_mat.set_shader_parameter("sway_amp_world", sway_amp_world)
	_mat.set_shader_parameter("brightness_gain", brightness_gain)
	_mat.set_shader_parameter("saturation_gain", saturation_gain)
	_mat.set_shader_parameter("root_ao", root_ao)
	_mat.set_shader_parameter("tip_warm_shift", tip_warm_shift)
	_mat.set_shader_parameter("patch_contrast", patch_contrast)
	_mat.set_shader_parameter("root_alpha", root_alpha)
	_mat.set_shader_parameter("tip_alpha", tip_alpha)
	_mat.set_shader_parameter("edge_softness", edge_softness)
