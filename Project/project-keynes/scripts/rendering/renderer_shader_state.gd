extends RefCounted

## Internal shader, water-pass, LUT binding, and render-gate state owned by HexRenderer.

var apply_shader_clock: Callable
var water_variant_prefix: String = ""
var water_pass_failed: bool = false
var water_program_kind: String = ""
var water_variant_kind: String = ""
var water_uses_world_map: bool = false
var lut_bound: Dictionary = {}
var active_material_source_path: String = ""
var pushed_lut_dims: Vector2i = Vector2i.ZERO
var shader_disabled_by_toggle: bool = false
var ocean_current_debug: bool = false
var weather_gate_last_drawn: bool = true
var fog_early_out: bool = false

# 仅在 Web 切换地形画质时使用。每个渲染器最多保留两份已访问的程序，
# 不保留材质、地图纹理和 uniform。相同档位更换源码会替换原引用。
var _web_land_standard: Shader
var _web_land_high: Shader


func web_land_variant(code: String, source: Shader, high: bool) -> Shader:
	var cached := _web_land_high if high else _web_land_standard
	if cached != null and cached.code == code:
		return cached
	var shader := preload("res://scripts/rendering/web_warmed_shaders.gd").variant(code, source)
	if high:
		_web_land_high = shader
	else:
		_web_land_standard = shader
	return shader
