extends SceneTree

const MapBakerScript = preload("res://scripts/rendering/map_baker.gd")

const MATERIAL_PATHS := [
	"res://assets/textures/terrain_materials/organic.png",
	"res://assets/textures/terrain_materials/dry_sand.png",
	"res://assets/textures/terrain_materials/rock.png",
	"res://assets/textures/terrain_materials/snow_wet.png",
]

var _checks := 0
var _failures := 0


func _init() -> void:
	var desktop_images: Array[Image] = []
	for path in MATERIAL_PATHS:
		var image := Image.new()
		var error := image.load(path)
		_expect(error == OK and not image.is_empty(), "%s loads" % path)
		if error != OK or image.is_empty():
			continue
		_expect(image.get_size() == Vector2i(1024, 1024), "%s is 1024^2" % path)
		_expect(image.get_format() == Image.FORMAT_RGBA8, "%s is RGBA8" % path)
		image.generate_mipmaps()
		desktop_images.append(image)

	var desktop_array := _make_array(desktop_images)
	_expect(desktop_array != null, "desktop material array creates")
	if desktop_array != null:
		_expect(desktop_array.get_layers() == 4, "desktop array has four layers")
	var runtime_desktop := MapBakerScript.get_or_build_shared_terrain_material_tex(1024)
	_expect(runtime_desktop != null, "MapBaker desktop array loader succeeds")
	if runtime_desktop != null:
		_expect(runtime_desktop.get_layers() == _expected_runtime_layers(1024),
			"MapBaker desktop loader keeps the available material layers")

	var mobile_images: Array[Image] = []
	for path in MATERIAL_PATHS:
		var image := Image.new()
		if image.load(path) != OK:
			continue
		image.resize(512, 512, Image.INTERPOLATE_LANCZOS)
		image.generate_mipmaps()
		mobile_images.append(image)
	var mobile_array := _make_array(mobile_images)
	_expect(mobile_array != null, "mobile material array creates")
	if mobile_array != null:
		_expect(mobile_array.get_layers() == 4, "mobile array has four layers")
	var runtime_mobile := MapBakerScript.get_or_build_shared_terrain_material_tex(512)
	_expect(runtime_mobile != null, "MapBaker mobile array loader succeeds")
	if runtime_mobile != null:
		_expect(runtime_mobile.get_layers() == _expected_runtime_layers(512),
			"MapBaker mobile loader keeps the available material layers")

	var failed_result: Dictionary = MapBakerScript._build_terrain_material_tex(0)
	_expect(failed_result.get("texture", null) == null,
		"invalid array target returns a fallback result")
	_expect(not String(failed_result.get("reason", "")).is_empty(),
		"array failure records a reason")
	_expect(MapBakerScript._terrain_materials_supported_for_renderer("gl_compatibility"),
		"Compatibility renderer allocates terrain material arrays (eco_lut slot freed)")
	_expect(MapBakerScript._terrain_materials_supported_for_renderer("mobile"),
		"native renderer allows terrain material arrays")

	if DisplayServer.get_name() != "headless" and runtime_mobile != null:
		await _check_material_sampling(runtime_mobile)
	print("=== terrain material tiles: %d checks, %d failures ===" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _make_array(images: Array[Image]) -> Texture2DArray:
	if images.size() != 4:
		return null
	var array := Texture2DArray.new()
	if array.create_from_images(images) != OK:
		return null
	return array


func _expected_runtime_layers(target_size: int) -> int:
	return MATERIAL_PATHS.size() + (1 if MapBakerScript._load_terrain_micro_layer_image(
		target_size) != null else 0)


func _edge_metrics(image: Image, max_edge_error: int, max_gradient_error: int) -> bool:
	var width := image.get_width()
	var height := image.get_height()
	for y in range(height):
		var left := _pixel_bytes(image.get_pixel(0, y))
		var right := _pixel_bytes(image.get_pixel(width - 1, y))
		var left_next := _pixel_bytes(image.get_pixel(1, y))
		var right_prev := _pixel_bytes(image.get_pixel(width - 2, y))
		for c in range(4):
			if absi(left[c] - right[c]) > max_edge_error:
				return false
			if absi((left_next[c] - left[c]) - (right[c] - right_prev[c])) > max_gradient_error:
				return false
	for x in range(width):
		var top := _pixel_bytes(image.get_pixel(x, 0))
		var bottom := _pixel_bytes(image.get_pixel(x, height - 1))
		var top_next := _pixel_bytes(image.get_pixel(x, 1))
		var bottom_prev := _pixel_bytes(image.get_pixel(x, height - 2))
		for c in range(4):
			if absi(top[c] - bottom[c]) > max_edge_error:
				return false
			if absi((top_next[c] - top[c]) - (bottom[c] - bottom_prev[c])) > max_gradient_error:
				return false
	return true


func _pixel_bytes(color: Color) -> PackedInt32Array:
	return PackedInt32Array([
		int(round(color.r * 255.0)),
		int(round(color.g * 255.0)),
		int(round(color.b * 255.0)),
		int(round(color.a * 255.0)),
	])


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  [PASS] %s" % label)
	else:
		push_error("  [FAIL] %s" % label)
		_failures += 1


func _check_material_sampling(tex: Texture2DArray) -> void:
	await process_frame
	var src := FileAccess.get_file_as_string("res://shaders/include/terrain_surface_detail.gdshaderinc")
	var start := src.find("bool terrain_materials_active()")
	var gate := src.substr(start, src.find("\n}", start) + 2 - start)
	var view := SubViewport.new()
	view.size = Vector2i(128, 128)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var rect := ColorRect.new()
	rect.size = view.size
	view.add_child(rect)
	for tier in ["LOW", "MID", "HIGH"]:
		var mat := ShaderMaterial.new()
		var shader := Shader.new()
		shader.code = "shader_type canvas_item;\n#define MOBILE_QUALITY_" + tier + "\n" + """
#include "res://shaders/include/shader_quality.gdshaderinc"
uniform bool terrain_materials_enabled = true;
uniform bool terrain_material_tex_bound = true;
uniform int visual_quality = 2;
uniform sampler2DArray tiles : filter_linear_mipmap, repeat_enable;
""" + gate + """
void fragment() {
	COLOR = terrain_materials_active() ? vec4(texture(tiles, vec3(UV, 0.0)).rgb, 1.0) : vec4(0.,0.,0.,1.);
}
"""
		mat.shader = shader
		mat.set_shader_parameter("tiles", tex)
		rect.material = mat
		for bound in [true, false]:
			mat.set_shader_parameter("terrain_material_tex_bound", bound)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var pixels := view.get_texture().get_image()
			var colors := {}
			for x in 128:
				colors[pixels.get_pixel(x, 64).to_rgba32()] = true
			var active: bool = tier == "HIGH" and bound
			_expect(colors.size() > 16 if active else colors.size() == 1 and colors.has(Color.BLACK.to_rgba32()),
				"%s bound=%s terrain sampling matches tier" % [tier, bound])
	view.free()
