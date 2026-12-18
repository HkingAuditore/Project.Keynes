extends MultiMeshInstance2D

## One bounded, view-local sprite batch. No live simulation reads or per-sprite ticks.
const Variants = preload("res://scripts/rendering/renderer_shader_variants.gd")
const WarmedShaders = preload("res://scripts/rendering/web_warmed_shaders.gd")
const ATLAS := "res://assets/rendering/ambient/living.png"
const PROGRAM := "res://shaders/ambient/living.gdshader"
const STRIDE := 12 # Transform2D + INSTANCE_CUSTOM; no color stream.
const STEP := Vector2(1.7320508075688772, 1.5)
const MIN_PIXELS := 24.0
const MIN_PIXELS_HYSTERESIS := 21.0
const NEAR_PIXELS := 36.0
const NEAR_PIXELS_HYSTERESIS := 32.0
const FLOCK_MARGIN_RADII := 5.0
var _capacity := 144 if OS.has_feature("web") else 320
var _data := PackedFloat32Array()
var _count := 0
var _area := Rect2()
var _world: WorldData
var _radius := 0.0
var _revision := -1
var _near := true
var _close := false
var _mat := ShaderMaterial.new()
var _table: Texture2DArray
var _light: Texture2D
var _fog := false
var _wind := Vector2.ZERO
var _fallback := Vector3.ONE # Matches the shader default, even when the field binds first.
var _cooldown := 0.0
var _clock := 0.0
var _quay_waters := PackedInt32Array()
var uploads := 0


static func enabled(quality: int) -> bool:
	return quality == 2 and not DCFeatureFlags.is_limited_render_platform() \
		and (not OS.has_feature("web") or Variants.web_pc_high_boot_enabled())


func _init() -> void:
	name = "LivingWorld"
	visible = false
	z_as_relative = false
	z_index = 3 # Above buildings, below the weather composite (4) and fog (12).
	texture = load(ATLAS)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var program := load(PROGRAM) as Shader
	if Variants.surface_wind_compile_disabled():
		program = WarmedShaders.variant(
			Variants.PK_SURFACE_WIND_OFF_DEFINE + program.code, program)
	_mat.shader = program
	material = _mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	multimesh.mesh = quad
	multimesh.instance_count = _capacity
	multimesh.visible_instance_count = 0
	_data.resize(_capacity * STRIDE)
	for i in _capacity:
		_data[i * STRIDE] = 1.0
		_data[i * STRIDE + 5] = 1.0


func sync(host, delta: float, pixels: float) -> void:
	var world: WorldData = host._world
	var view: Rect2 = host._camera_world_rect
	var radius: float = host.hex_size
	visible = world != null and world.cell_table_bound and world.cell_table_tex != null \
		and world.cell_table_layers >= 3 and world.cell_table_dims.x > 0 and world.cell_table_dims.y > 0 \
		and view.has_area() and pixels >= (MIN_PIXELS_HYSTERESIS if visible else MIN_PIXELS) and host.terrain_surface_debug_view == 0
	if not visible:
		if world != _world:
			_world = null
			_table = null
			_light = null
			_mat.set_shader_parameter("cells", null)
			_mat.set_shader_parameter("world_lighting_tex", null)
			_mat.set_shader_parameter("world_lighting_tex_bound", false)
		return
	var reset := world != _world or radius != _radius or world.cell_table_tex != _table
	if reset:
		_world = world
		_radius = radius
		_table = world.cell_table_tex
		_mat.set_shader_parameter("radius", radius)
		_mat.set_shader_parameter("columns", world.cell_table_dims.x)
		_mat.set_shader_parameter("cells", _table)
		_mat.set_shader_parameter("world_origin", world.world_bounds.position)
		_mat.set_shader_parameter("world_size", world.world_bounds.size.max(Vector2.ONE))
		_mat.set_shader_parameter("wrap_period_x", world.wrap_period_x)
	# A changing clock does not require resending static lighting and weather.
	# Still observe these inputs while paused (fog toggles, lighting warmup).
	var fog: bool = host._fog_enabled
	if reset or fog != _fog:
		_fog = fog
		_mat.set_shader_parameter("fog", fog)
	# Simulation fast-forward should not turn slow flights into rapid flicker.
	if host._clock_running:
		_clock += minf(delta, 0.1)
		_mat.set_shader_parameter("clock", _clock)
	var wind: Vector2 = host._runtime_state.detail_wind_dir
	if reset or wind != _wind:
		_wind = wind
		_mat.set_shader_parameter("wind", wind)
	var field = host._world_lighting_field
	var light: Texture2D = field.get_lighting_texture() if field != null and field.is_lighting_ready() else null
	if light != _light:
		_light = light
		_mat.set_shader_parameter("world_lighting_tex", light)
		_mat.set_shader_parameter("world_lighting_tex_bound", light != null)
		if light != null:
			_mat.set_shader_parameter("world_lighting_radiance_scale", field.get_radiance_scale())
	if light == null:
		var c: Color = host._tod_ambient_color * 0.65 + host._tod_sun_color * 0.5
		var fallback := Vector3(c.r, c.g, c.b)
		if reset or fallback != _fallback:
			_fallback = fallback
			_mat.set_shader_parameter("fallback_light", fallback)
	var buildings = host._building_visual_layer
	var near := pixels >= (NEAR_PIXELS_HYSTERESIS if _near else NEAR_PIXELS)
	var close := pixels >= (54.0 if _close else 60.0)
	_cooldown -= delta
	if reset or near != _near or close != _close or not _area.encloses(view) \
			or _area.size.x > view.size.x * 1.8 + radius * (FLOCK_MARGIN_RADII * 2.0) \
			or (near and _cooldown <= 0.0 and _revision != buildings.ambient_revision):
		_near = near
		_close = close
		if _near:
			_revision = buildings.ambient_revision
		_cooldown = 0.2
		_area = view.grow(radius * FLOCK_MARGIN_RADII)
		_rebuild(buildings.ambient_anchors, buildings.ambient_bounds, world.cell_table_dims, world.wrap_period_x)


func _put(pos: Vector2, kind: int, seed: float, member: float, offset: int) -> void:
	var base := _count * STRIDE
	_data[base + 3] = pos.x
	_data[base + 7] = pos.y
	_data[base + 8] = kind
	_data[base + 9] = seed
	_data[base + 10] = member
	_data[base + 11] = offset
	_count += 1


func _rebuild(chunks: Dictionary, bounds: Dictionary, dims: Vector2i, period: float) -> void:
	_count = 0
	_quay_waters.clear()
	var center := _area.get_center()
	var budget := floori(_capacity * 0.6)
	if _near:
		for id in chunks:
			if bounds.has(id):
				var box: Rect2 = bounds[id]
				if period > 0.0:
					box.position.x += roundf((center.x - box.get_center().x) / period) * period
				# Include zero-area boxes (a single chimney) and seam-straddling chunks.
				if not _area.intersects(box, true):
					continue
			var points: PackedVector4Array = chunks[id]
			for point in points:
				var kind := int(point.w)
				if not _close and kind >= 10:
					continue
				var pos := Vector2(point.x, point.y)
				if period > 0.0:
					pos.x += roundf((center.x - pos.x) / period) * period
				if not _area.has_point(pos):
					continue
				var offset := int(point.z)
				if offset < 0 or offset >= dims.x * dims.y:
					continue
				var seed := float(hash(point) & 65535) / 65536.0
				if kind >= 10:
					_put(pos, kind, seed, point.w - kind, offset)
				elif kind == 9:
					var row := roundi(point.y / (STEP.y * _radius))
					var col := roundi(point.x / (STEP.x * _radius) - 0.5 * (row & 1))
					if row < 0 or row >= dims.y or col < 0 or col >= dims.x:
						continue
					var water := row * dims.x + col
					if _quay_waters.has(water):
						continue
					_quay_waters.append(water)
					_put(pos, 4, seed, offset + 1, water)
					_put(pos, 3, seed, offset + 1, water)
				else:
					for part in (4 if kind == 0 or kind == 8 else 1):
						_put(pos, kind, seed, part, offset)
				if _count >= budget:
					break
			if _count >= budget:
				break
	_scatter(dims, period)
	var cull := _area.grow(_radius * FLOCK_MARGIN_RADII)
	multimesh.custom_aabb = AABB(Vector3(cull.position.x, cull.position.y, -1), Vector3(cull.size.x, cull.size.y, 2))
	multimesh.buffer = _data
	multimesh.visible_instance_count = _count
	uploads += 1


func _scatter(dims: Vector2i, period: float) -> void:
	# Stable 2x2 blocks, one candidate per block. Cap even on an ultrawide display.
	var step := STEP * _radius
	var first := Vector2i((_area.position / step / 2.0).floor())
	var last := Vector2i((_area.end / step / 2.0).floor())
	var probes := 0
	# Choose density from the size alone. Counting partial edge blocks or
	# newly uploaded chimneys here would reshuffle wildlife during a pan.
	var span := _area.size / (step * 2.0)
	var blocks := ceilf(span.x) * ceilf(span.y)
	var target := 64.0 if _capacity <= 144 else 144.0
	var stride := maxi(1, ceili(sqrt(blocks / target)))
	first.x += posmod(-first.x, stride)
	first.y += posmod(-first.y, stride)
	for y in range(first.y, last.y + 1, stride):
		for x in range(first.x, last.x + 1, stride):
			probes += 1
			if probes > 192 or _count + 7 > _capacity:
				return
			var h := hash(Vector2i(posmod(x * 2, dims.x), y * 2))
			var col := x * 2 + (h & 1)
			var row := y * 2 + ((h >> 2) & 1)
			if row < 0 or row >= dims.y or (period <= 0.0 and (col < 0 or col >= dims.x)):
				continue
			var pos := Vector2(col + 0.5 * (row & 1), row) * step
			if not _area.has_point(pos):
				continue
			var offset := row * dims.x + posmod(col, dims.x)
			var seed := float((h >> 8) & 65535) / 65536.0
			# One flock per group of four probes; an independent phase for each group.
			var block := Vector2i(floori(float(x) / stride), floori(float(y) / stride))
			var flock := hash(Vector2i(block.x >> 1, block.y >> 1)) & 3
			if (block.x & 1) + 2 * (block.y & 1) == flock:
				for bird in 3 + ((h >> 24) & 3):
					_put(pos, 1, seed, bird, offset)
			elif _near and (h & 96) == 32 and not _quay_waters.has(offset):
				_put(pos, 4, seed, 0, offset)
				_put(pos, 3, seed, 0, offset)
