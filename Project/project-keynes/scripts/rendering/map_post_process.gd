extends RefCounted

const BLOOM_SHADER := preload("res://shaders/map_post_composite.gdshader")
const DEFAULT_STRENGTH := 0.10
const DEFAULT_THRESHOLDS := Vector2(0.86, 0.99)
const DEFAULT_RADIUS_SCALE := 1.0

# The first map annotations draw at z=5. Fog keeps its existing z=12 and
# covers both the lit world and annotations below it.
const WORLD_BLOOM_Z := 4

var _quad: Polygon2D
var _material: ShaderMaterial
var _strength := DEFAULT_STRENGTH
var _thresholds := DEFAULT_THRESHOLDS
var _radius_scale := DEFAULT_RADIUS_SCALE
var _wide := false


static func quality_for(quality: int, mobile: bool, web: bool) -> int:
	if mobile or web:
		return 1 if quality == 2 else 0
	return clampi(quality, 0, 2)


func set_parameters(strength: float, thresholds: Vector2, radius_scale: float) -> void:
	var start := clampf(thresholds.x, 0.0, 0.99)
	var ordered := Vector2(start, clampf(thresholds.y, start + 0.01, 1.0))
	if strength == _strength and ordered == _thresholds and radius_scale == _radius_scale:
		return
	_strength = strength
	_thresholds = ordered
	_radius_scale = radius_scale
	if _material != null:
		_apply_parameters()


func prepare(source: SubViewport, quality: int) -> void:
	if not is_instance_valid(_quad):
		_create_quad(source)
	var wide := quality >= 2
	if float(_material.get_shader_parameter("strength")) <= 0.0:
		stop()
		return
	if wide != _wide:
		_wide = wide
		_material.set_shader_parameter("wide", _wide)
	var view := source.get_visible_rect()
	var to_view := Transform2D(0.0, view.size, 0.0, view.position)
	var transform_to_screen := source.canvas_transform.affine_inverse() * to_view
	if _quad.transform != transform_to_screen:
		_quad.transform = transform_to_screen
	_quad.show()


func stop() -> void:
	if is_instance_valid(_quad):
		_quad.hide()


func _create_quad(source: SubViewport) -> void:
	_material = ShaderMaterial.new()
	_material.shader = BLOOM_SHADER
	MaterialSyncHub.register_runtime_material(&"map_post_composite", _material)
	_wide = false
	if _strength != DEFAULT_STRENGTH or _thresholds != DEFAULT_THRESHOLDS or _radius_scale != DEFAULT_RADIUS_SCALE \
			or _material.get_shader_parameter("strength") == null:
		_apply_parameters()
	_quad = Polygon2D.new()
	_quad.name = "MapBloom"
	_quad.z_index = WORLD_BLOOM_Z
	_quad.top_level = true
	_quad.polygon = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
	_quad.material = _material
	# Keep Bloom as the first screen-reading item in this viewport so Godot
	# copies the world and generates its mipmaps at this draw boundary.
	source.add_child(_quad)


func _apply_parameters() -> void:
	# Unmodified viewport controls follow the shared artist preset.
	if _strength == DEFAULT_STRENGTH and _thresholds == DEFAULT_THRESHOLDS and _radius_scale == DEFAULT_RADIUS_SCALE:
		var source := MaterialSyncHub.load_source_material(&"map_post_composite")
		if source != null:
			MaterialSyncHub.apply_source_to_runtime(source, _material, &"map_post_composite")
			return
	_material.set_shader_parameter("strength", _strength)
	_material.set_shader_parameter("thresholds", _thresholds)
	_material.set_shader_parameter("radius_scale", _radius_scale)
