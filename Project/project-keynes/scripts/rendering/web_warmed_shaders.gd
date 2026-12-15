extends RefCounted

## WebShaderWarmup is the only producer. Keep at most one Shader per menu
## entry. Runtime misses (tiled maps, custom flags, etc.) never grow this set.
## Consumers may share a Shader, never a material or mutable world uniforms.
const SHARED_RESOURCES := ["map_post_composite", "country_border", "trade_vehicle", "data_overlay"]
const MAP_SHARED_ONLY := "#define PK_MAP_SHARED_ONLY\n"
const DIRECT_RADIANCE_SHADER_PATH := "res://shaders/world_gi_direct_radiance.gdshader"
const GATHER_SHADER_PATH := "res://shaders/world_gi_gather.gdshader"
const COMPOSITE_SHADER_PATH := "res://shaders/world_lighting_composite.gdshader"
const WEB_PASS_PATHS := [DIRECT_RADIANCE_SHADER_PATH, GATHER_SHADER_PATH, COMPOSITE_SHADER_PATH]
static var _web_pass_shaders := {}
static var _programs: Dictionary = {}


# Preserve the same lighting RIDs between menu warmup and world setup. A tiled
# composite duplicates the base before changing its code in WorldLightingField.
static func load_pass_shader(path: String, web: bool) -> Shader:
	if web and _web_pass_shaders.has(path):
		return _web_pass_shaders[path]
	var shader := ResourceLoader.load(path, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if web and shader != null:
		_web_pass_shaders[path] = shader
	return shader


static func remember(label: String, shader: Shader) -> void:
	# Far prototypes and hidden family batches are not the visible world
	# program. Leave them to the driver cache so setup cannot pin their RIDs.
	if label in SHARED_RESOURCES or label in [
			"world_map", "world_map_high", "world_water_web", "world_water_high",
			"veg_body_setup", "veg_body_high", "veg_shadow_setup", "veg_shadow_high",
			"fog_of_war", "weather_overlay", "weather_cell_curtain", "resource_ground_cover", "resource_impostor"] \
			or label.begins_with("building_"):
		_programs[label] = shader


static func variant(code: String, source: Shader = null) -> Shader:
	# Called only when setting up or switching a layer. Compare the entire
	# source, including every define, instead of trusting a telemetry hash.
	for label in _programs:
		var warmed: Shader = _programs[label]
		if warmed.code == code:
			return warmed
	var shader := source.duplicate() as Shader if source != null else Shader.new()
	shader.code = code
	return shader


static func clear() -> void:
	_programs.clear()


# Both passes need the shared texture before the local horizon can be omitted.
static func map_lighting_code(code: String, bound: bool) -> String:
	if code.begins_with(MAP_SHARED_ONLY):
		return code if bound else code.trim_prefix(MAP_SHARED_ONLY)
	if bound and code.contains("#define PK_WEB_PC_HIGH\n") and code.contains("#define PK_CELL_FIELD\n") \
			and code.contains("#define PK_WORLD_LIGHTING_FIELD\n"):
		return MAP_SHARED_ONLY + code
	return code


static func select_map_lighting(material: ShaderMaterial, bound: bool) -> void:
	var current := material.shader.code
	var selected := map_lighting_code(current, bound)
	if selected != current:
		material.shader = variant(selected, material.shader)
