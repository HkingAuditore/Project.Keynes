extends RefCounted

# The two default resources are also referenced directly by scenes (brush and grain).
const REVEAL := preload("res://shaders/ui/ui_reveal.gdshader")
const PAPER := preload("res://shaders/ui/ui_paper_overlay.gdshader")
enum Effect { INK, PAGE, WASH, SEAL, VEIL }
const SOURCES := {
	Effect.INK: [REVEAL, "PK_UI_INK"],
	Effect.PAGE: [REVEAL, "PK_UI_PAGE"],
	Effect.WASH: [PAPER, "PK_UI_WASH"],
	Effect.SEAL: [PAPER, "PK_UI_SEAL"],
	Effect.VEIL: [PAPER, "PK_UI_VEIL"],
}
static var _variants: Dictionary[int, Shader] = {}


static func get_shader(effect: Effect) -> Shader:
	if not _variants.has(effect):
		var source: Shader = SOURCES[effect][0]
		var shader := Shader.new()
		shader.code = "#define %s\n" % SOURCES[effect][1] + source.code
		_variants[effect] = shader
	return _variants[effect]
