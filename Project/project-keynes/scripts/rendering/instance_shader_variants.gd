extends RefCounted

const VEHICLE := preload("res://shaders/trade_vehicle.gdshader")
const FORMATION := preload("res://shaders/military_formation_sprite.gdshader")
enum Kind { TRADE, CONVOY, ARMY }
static var _variants: Dictionary[String, Shader] = {}


static func get_shader(kind: Kind, tiled: bool, shadow: bool) -> Shader:
	var base := FORMATION if kind == Kind.ARMY else VEHICLE
	var prefix := ""
	if kind == Kind.CONVOY:
		prefix += "#define PK_MILITARY_CONVOY\n"
	if tiled:
		prefix += "#define MAP_VISUAL_TILED\n"
	if shadow:
		prefix += "#define PK_INSTANCE_SHADOW\n"
	# The base trade resource is the exact RID retained by Web warmup.
	if prefix.is_empty():
		return base
	var key := base.resource_path + prefix
	if not _variants.has(key):
		var shader := Shader.new()
		shader.code = prefix + base.code
		_variants[key] = shader
	return _variants[key]
