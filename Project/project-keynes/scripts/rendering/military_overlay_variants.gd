extends RefCounted

enum Layer { AREA, FRONT, BATTLE, OCCUPATION }
const BASE := preload("res://shaders/military_overlay.gdshader")
const DEFINES := {
	Layer.FRONT: "PK_OVERLAY_FRONT",
	Layer.BATTLE: "PK_OVERLAY_BATTLE",
	Layer.OCCUPATION: "PK_OVERLAY_OCCUPATION",
}
static var _shaders: Dictionary[int, Shader] = {}


static func get_shader(layer: Layer) -> Shader:
	if layer == Layer.AREA:
		return BASE
	if not _shaders.has(layer):
		var shader := Shader.new()
		shader.code = "#define %s\n" % DEFINES[layer] + BASE.code
		_shaders[layer] = shader
	return _shaders[layer]
