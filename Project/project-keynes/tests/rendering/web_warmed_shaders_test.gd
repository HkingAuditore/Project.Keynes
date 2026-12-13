extends SceneTree

const Programs = preload("res://scripts/rendering/web_warmed_shaders.gd")
const SOURCE := "shader_type canvas_item;\nuniform float level;\nuniform sampler2D field_tex;\nvoid fragment() { COLOR = vec4(level); }\n"
var failures := 0
var checks := 0


func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)


func _initialize() -> void:
	var base := Shader.new()
	base.code = SOURCE
	var tiled := "#define MAP_VISUAL_TILED\n" + SOURCE
	var high := "#define MOBILE_QUALITY_HIGH\n" + SOURCE
	Programs.clear()
	Programs.remember("world_map", base)
	check(Programs.variant(SOURCE) == base, "Must reuse the submitted Shader")
	var miss := Programs.variant(tiled, base)
	check(miss != base and miss.code == tiled and base.code == SOURCE, "Tiled fallback mutated the base")
	check(Programs.variant(tiled) != miss, "Runtime-only variants must not accumulate")
	var upgraded := Programs.variant(high)
	Programs.remember("world_map_high", upgraded)
	check(Programs.variant(SOURCE) == base and Programs.variant(high) == upgraded, "Tier collision")
	var left := ShaderMaterial.new()
	var right := ShaderMaterial.new()
	left.shader = Programs.variant(SOURCE)
	right.shader = Programs.variant(SOURCE)
	left.set_shader_parameter("level", 0.25)
	right.set_shader_parameter("level", 0.75)
	check(left.get_shader_parameter("level") == 0.25 and right.get_shader_parameter("level") == 0.75,
		"Sharing a shader leaked material parameters")
	Programs.remember("world_map", miss)
	check(Programs.variant(SOURCE) != base and Programs.variant(tiled) == miss, "Slot retained old source")
	Programs.clear()
	check(Programs.variant(high) != upgraded and Programs.variant(tiled) != miss, "Reset retained programs")
	for label in ["veg_body", "veg_shadow", "veg_family", "veg_family_shadow_high", "veg_family_setup"]:
		Programs.remember(label, base)
		check(Programs.variant(SOURCE) != base, "Hidden batch retained: " + label)
		Programs.clear()
	for label in ["veg_body_setup", "veg_body_high", "veg_shadow_setup", "veg_shadow_high"]:
		Programs.remember(label, base)
		check(Programs.variant(SOURCE) == base, "Visible batch missing: " + label)
		Programs.clear()
	_check_map_programs()
	print("Web warmed shaders: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func _check_map_programs() -> void:
	const Variants = preload("res://scripts/rendering/renderer_shader_variants.gd")
	const ONLY := "#define PK_MAP_SHARED_ONLY\n"
	for water in [false, true]:
		var label := "world_water_high" if water else "world_map_high"
		var prefix := Variants.web_high_program_prefix(water, Variants.CELL_FIELD_DEFINE, true)
		var full := Programs.variant(prefix + SOURCE)
		var mat := ShaderMaterial.new()
		mat.shader = full
		mat.set_shader_parameter("level", 0.75)
		var tex := GradientTexture1D.new()
		mat.set_shader_parameter("field_tex", tex)
		var warmed := Programs.variant(ONLY + full.code)
		Programs.remember(label, warmed)
		Programs.select_map_lighting(mat, true)
		check(mat.shader == warmed, "reuse the exact warmed program " + label)
		Programs.select_map_lighting(mat, true)
		check(mat.shader == warmed and mat.get_shader_parameter("field_tex") == tex and mat.get_shader_parameter("level") == 0.75, "stable selection")
		Programs.select_map_lighting(mat, false)
		check(mat.shader.code == full.code and mat.get_shader_parameter("field_tex") == tex and mat.get_shader_parameter("level") == 0.75, "restore full lighting")
		for fallback in [Variants.web_high_program_prefix(water, "", true), Variants.web_high_program_prefix(water, Variants.CELL_FIELD_DEFINE, false), Variants.WORLD_LIGHTING_DEFINE]:
			var other := Programs.variant(fallback + SOURCE)
			mat.shader = other
			Programs.select_map_lighting(mat, true)
			check(mat.shader == other, "leave non-shared, legacy and native programs alone")
	Programs.clear()
