class_name CloudShadowField
extends Node2D

signal wind_lut_changed(current: Texture2D, previous: Texture2D, has_previous: bool)
signal weather_source_changed()
signal lighting_tuning_changed()

const FIELD_SHADER_PATH := "res://shaders/cloud_shadow_field.gdshader"
const COMPOSITE_SHADER_PATH := "res://shaders/cloud_shadow_composite.gdshader"
const DEBUG_SHADER_PATH := "res://shaders/cloud_shadow_debug.gdshader"
## [cloud-tex 2026-11-07] 离线烘焙的 Perlin-Worley 噪声（4 通道多尺度、无缝）。
## 由 tools/prebake_cloud_shadow_noise.gd 生成；缺失时云影整体关闭而不是画成全黑。
const CLOUD_NOISE_TEXTURE_PATH := "res://assets/textures/cloud_shadow/cloud_noise_rgba.res"
const CLOUD_BASE_TEXTURE_PATH := "res://assets/textures/cloud_shadow/cloud_shadow_base_rgba.res"
## 形状噪声与天气 mask 共用同一张 field texture。world_time 每帧推进，若这里
## 仍按 20Hz 重绘，噪声会呈现“停住—跳一下”的节奏；提高到显示刷新节奏后，
## 云形位移连续，mask 的取值逻辑保持不变。移动/Web 低分辨率场的成本仍很小。
const FIELD_UPDATE_HZ := 60.0
const MOBILE_FIELD_UPDATE_HZ := 15.0
const WIND_PHASE_CYCLE_SEC := 24.0
const WIND_BLEND_DURATION_USEC := 1200000
const WEATHER_BLEND_MIN_DURATION_USEC := 50000.0
const WEATHER_BLEND_MAX_DURATION_USEC := 4500000.0

var _world: WorldData
var _map: MapData
var _bounds := Rect2()
var _wrap_period_x := 0.0
var _hex_world_diameter := 44.0
var _visual_tiles
var _visual_quality := 1
var _mobile_tier := ""
var _direct_mode := false
var _debug_view := false
var _night_factor := 0.0
var _world_time := 0.0
var _world_time_external := false
var _weather_lerp := 1.0
@warning_ignore("unused_private_class_variable")
var _wind_lerp := 1.0
@warning_ignore("unused_private_class_variable")
var _wind_blend_start_usec := 0
var _last_lut_update_usec := -1
var _last_lut_change_usec := 0
var _commit_interval_usec := WEATHER_BLEND_MIN_DURATION_USEC
var _interval_pending := false
var _last_pushed_lerp := -1.0
var _wind_source := preload("res://scripts/rendering/weather_wind_source.gd").new()
var _phase0_wind_tex: Texture2D = null
var _phase1_wind_tex: Texture2D = null
var _phase0_cycle: int = -1
var _phase1_cycle: int = -1
var _last_night_visibility := -1.0
var _field_update_accum := 1.0
var _has_weather_source := false
static var _noise_texture_cache: Texture2D = null
static var _base_texture_cache: Texture2D = null
var _dirty := true
var _configured := false
var _shader_tiled := false

var _viewport: SubViewport
var _field_texture: ViewportTexture
var _field_quad: ColorRect
var _field_material: ShaderMaterial
var _composite_quad: MeshInstance2D
var _composite_material: ShaderMaterial
var _debug_quad: MeshInstance2D
var _debug_material: ShaderMaterial
var _field_size := Vector2i.ZERO


static func resolution_for_quality(quality: int, mobile_or_web: bool) -> Vector2i:
	if mobile_or_web:
		return [Vector2i(128, 64), Vector2i(192, 96), Vector2i(256, 128)][clampi(quality, 0, 2)]
	# [cloud-tiling 2026-11-18] HIGH 从 512x256 提到 1024x512。原来这一档是**分辨率**
	# 而不是采样次数在限制细节：512 宽铺满 3155 世界单位 = 6.2 单位/texel，而噪声
	# 纹理一个 texel 只有 3.0 单位 —— 场比噪声还粗一倍，云心当然是一块均匀的灰。
	# 升到 1024 后场 texel 降到 3.1/4.1，噪声纹理（1024）才真正被用上。
	# 代价是像素数 ×4；本轮未在弱桌面/集显实测，若超预算把这条改回 512x256 即可，
	# 云形采样 LOD 会自动跟着变粗（不会走样）。
	return [Vector2i(128, 64), Vector2i(256, 128), Vector2i(1024, 512)][clampi(quality, 0, 2)]


static func quality_for_tier(quality: int, tier: String) -> int:
	var cap := 2
	if tier == "MOBILE_QUALITY_LOW":
		cap = 0
	elif tier == "MOBILE_QUALITY_MID":
		cap = 1
	return mini(clampi(quality, 0, 2), cap)


static func direct_mode_for_quality(quality: int, mobile_or_web: bool,
		shader_tier: String) -> bool:
	# [cloud-gi 2026-11-07] 从 quality>=2 下放到 >=1。中画质原来走 composite 的
	# `blend_mul` 整屏乘法，那会把**最终像素**一起乘暗 —— 直射光、环境光、天光、
	# bounce 全被压同样比例，暗部（本来就靠环境光照亮）于是发灰发脏。真实云影
	# 只挡直射阳光，环境光几乎不受影响。direct 路径按层分开算（direct_shadow /
	# cloud_ambient），才是物理正确的做法；代价只是各层多一次 field 纹理采样，
	# 反而省掉了一整屏 composite pass。
	return quality >= 1 and not mobile_or_web and shader_tier.is_empty()


static func encode_wind(direction: Vector2, speed: float) -> Color:
	return preload("res://scripts/rendering/weather_wind_source.gd").encode_wind(direction, speed)


static func interpolated_cloud_amount(previous_cloud: float, previous_vapor: float,
		current_cloud: float, current_vapor: float, lerp_weight: float) -> float:
	var cloud := lerpf(previous_cloud, current_cloud, clampf(lerp_weight, 0.0, 1.0))
	var vapor := lerpf(previous_vapor, current_vapor, clampf(lerp_weight, 0.0, 1.0))
	return clampf(cloud + 0.45 * vapor, 0.0, 1.0)


static func has_valid_weather_source(texture: Texture2D, dims: Vector2i) -> bool:
	return texture != null and dims.x > 0 and dims.y > 0


# Direct shadows can still be sampled when the composite quad is hidden.
# The map renderer's visibility controls whether any of its consumers can draw.
var _map_drawn := true


func _ready() -> void:
	top_level = true
	z_as_relative = false
	z_index = 4
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_nodes()
	MaterialSyncHub.register_sync_callback(&"cloud_shadow_field", _on_field_tuning_changed)
	MaterialSyncHub.register_sync_callback(&"cloud_shadow_composite", _on_lighting_tuning_changed)
	var map_renderer := get_parent() as CanvasItem
	if map_renderer != null:
		map_renderer.visibility_changed.connect(_sync_map_visibility.bind(map_renderer))
		_sync_map_visibility(map_renderer)
	set_process(true)


func configure(bounds: Rect2, world: WorldData, map: MapData, visual_tiles,
		wrap_period_x: float, quality: int, mobile_tier: String, direct_mode: bool,
		hex_world_diameter: float = 44.0) -> void:
	var world_changed := _world != world
	var map_changed := _map != map
	var tiled := visual_tiles != null and bool(visual_tiles.ready) \
			and String(visual_tiles.layout.mode) == "tiled"
	var next_quality := quality_for_tier(quality, mobile_tier)
	var shader_changed := not _configured or _shader_tiled != tiled \
			or _direct_mode != direct_mode or _visual_quality != next_quality
	var geometry_changed := not _configured or _bounds != bounds \
			or not is_equal_approx(_wrap_period_x, wrap_period_x)
	_world = world
	_map = map
	_bounds = bounds
	_wrap_period_x = maxf(wrap_period_x, 0.0)
	_hex_world_diameter = maxf(hex_world_diameter, 1.0)
	_visual_tiles = visual_tiles
	_visual_quality = next_quality
	_mobile_tier = mobile_tier
	_direct_mode = direct_mode
	z_index = 4
	_ensure_nodes()
	if shader_changed:
		_shader_tiled = tiled
		_configure_shaders()
	_resize_field()
	if geometry_changed:
		_configure_geometry()
	_push_static_inputs()
	if world_changed:
		_last_lut_update_usec = -1
		_weather_lerp = 1.0
		_last_pushed_lerp = -1.0
	if world_changed or map_changed:
		_reset_phase_wind_luts()
	_wind_source.bind(world, map)
	_sync_weather_sources(shader_changed or world_changed)
	_sync_wind_lut(not _configured or map_changed or world_changed or shader_changed)
	if shader_changed or geometry_changed or world_changed or map_changed:
		_mark_dirty()
	_configured = true
	_update_visibility()


func set_quality(quality: int, mobile_tier: String, direct_mode: bool) -> void:
	var next_quality := quality_for_tier(quality, mobile_tier)
	var changed := _visual_quality != next_quality \
			or _mobile_tier != mobile_tier or _direct_mode != direct_mode
	if not changed:
		return
	var shader_changed := changed
	_visual_quality = next_quality
	_mobile_tier = mobile_tier
	_direct_mode = direct_mode
	if shader_changed:
		_configure_shaders()
		_push_static_inputs()
		_sync_weather_sources(true)
		_sync_wind_lut(true)
	_resize_field()
	_mark_dirty()
	_update_visibility()


func set_night_factor(value: float) -> void:
	_night_factor = clampf(value, 0.0, 1.0)
	_push_composite_night_visibility()


func set_world_time(value: float) -> void:
	# HexRenderer 的统一 world_time 是所有动态 shader 的时间源；云影不再
	# 使用自己的 delta 累加器，确保暂停、倍速和其它地形/天气动画同相位。
	var next_time := maxf(value, 0.0)
	_world_time = next_time
	_world_time_external = true
	if _field_material != null:
		_field_material.set_shader_parameter("world_time", _world_time)
	_sync_phase_wind_luts(false)


func set_debug_view(enabled: bool) -> void:
	_debug_view = enabled
	_push_debug_material_inputs()
	_update_visibility()


func get_field_texture() -> Texture2D:
	if _field_texture != null:
		return _field_texture
	return _viewport.get_texture() if _viewport != null else null


func get_wrap_origin_uv() -> float:
	return (0.0 - _bounds.position.x) / maxf(_bounds.size.x, 0.0001)


func get_wrap_period_uv() -> float:
	return _wrap_period_x / maxf(_bounds.size.x, 0.0001)


func is_direct_mode() -> bool:
	return _direct_mode


static func get_strength() -> float:
	return float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_strength", 0.8))


func get_ambient_weight() -> float:
	return float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_ambient_weight", 0.97))


func get_water_scale() -> float:
	return float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_water_scale", 0.97))


func _on_field_tuning_changed(parameter: StringName, _value: Variant) -> void:
	if parameter == &"" or parameter == &"cloud_shadow_tile_repeat":
		_push_noise_texel_world()
	_mark_dirty()


func _on_lighting_tuning_changed(parameter: StringName, value: Variant) -> void:
	# Push the canonical cloud-lighting controls directly to every consumer.
	# The renderer signal remains as a rebuild fallback, but live Material
	# Studio edits must not depend on its connection timing.
	if parameter == &"cloud_shadow_strength":
		MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_strength", value)
		MaterialSyncHub.push_param(&"world_water", &"cloud_shadow_strength", value)
		MaterialSyncHub.push_param(&"forest_canopy", &"cloud_shadow_strength", value)
		MaterialSyncHub.push_param(&"forest_canopy_shadow", &"cloud_shadow_strength", value)
	elif parameter == &"cloud_shadow_ambient_weight":
		MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_ambient_weight", value)
		MaterialSyncHub.push_param(&"world_water", &"cloud_shadow_ambient_weight", value)
	elif parameter == &"cloud_shadow_water_scale":
		MaterialSyncHub.push_param(&"world_map", &"cloud_shadow_water_scale", value)
		MaterialSyncHub.push_param(&"world_water", &"cloud_shadow_water_scale", value)
	lighting_tuning_changed.emit()


func has_weather_source() -> bool:
	return _has_weather_source


func configure_wind_inputs(world: WorldData, map: MapData) -> void:
	if _wind_source.world != world or _wind_source.map != map:
		_reset_phase_wind_luts()
	_wind_source.bind(world, map)
	_sync_wind_lut(true)


func clear_inputs() -> void:
	_reset_phase_wind_luts()
	_wind_source.bind(null, null)
	_sync_wind_lut(true)
	clear_shadow_inputs()


func clear_shadow_inputs() -> void:
	_world = null
	_map = null
	_visual_tiles = null
	_has_weather_source = false
	_direct_mode = false
	_dirty = false
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _composite_quad != null:
		_composite_quad.visible = false
	if _debug_quad != null:
		_debug_quad.visible = false


func _sync_map_visibility(map_renderer: CanvasItem) -> void:
	_map_drawn = map_renderer.is_visible_in_tree()
	if not _map_drawn:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	elif _world != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func get_quality_resolution() -> Vector2i:
	return _field_size

func note_weather_publication(previous_stamp: int, stamp: int,
		interval_pending: bool, current_interval: float) -> Vector2:
	var interval := current_interval
	var pending := false
	if stamp != previous_stamp:
		if previous_stamp >= 0 and interval_pending:
			var gap := float(stamp - previous_stamp)
			if gap >= WEATHER_BLEND_MIN_DURATION_USEC and gap <= WEATHER_BLEND_MAX_DURATION_USEC:
				interval = gap
		pending = true
	return Vector2(interval, 1.0 if pending else 0.0)


func _process(delta: float) -> void:
	_sync_wind_lut(false)
	if _world == null:
		return
	if not _world_time_external:
		# 独立运行 CloudShadowField（没有 HexRenderer host）时保留本地时钟兜底。
		var next_time := _world_time + maxf(delta, 0.0)
		_world_time = next_time
		_sync_phase_wind_luts(false)
	var update_usec := int(_world.weather_lut_update_usec)
	if update_usec != _last_lut_update_usec:
		var publication := note_weather_publication(
				_last_lut_update_usec, update_usec,
				_interval_pending, _commit_interval_usec)
		_last_lut_update_usec = update_usec
		_commit_interval_usec = publication.x
		_interval_pending = publication.y > 0.5
		_last_lut_change_usec = Time.get_ticks_usec()
		_weather_lerp = 0.0
		_last_pushed_lerp = -1.0
		_sync_weather_sources(false)
		_sync_wind_lut(false)
		_mark_dirty()
	var lerp_weight := 1.0
	if _world.weather_lut_prev_tex != null and _commit_interval_usec > 1.0:
		lerp_weight = clampf(float(Time.get_ticks_usec() - _last_lut_change_usec) \
				/ _commit_interval_usec, 0.0, 1.0)
	if absf(lerp_weight - _last_pushed_lerp) >= 0.015:
		_weather_lerp = lerp_weight
		_last_pushed_lerp = lerp_weight
		if _field_material != null:
			_field_material.set_shader_parameter("weather_lerp", _weather_lerp)
		_mark_dirty()
	var wind_lerp := 1.0
	if _wind_blend_start_usec > 0 and WIND_BLEND_DURATION_USEC > 0:
		wind_lerp = clampf(float(Time.get_ticks_usec() - _wind_blend_start_usec) \
			/ float(WIND_BLEND_DURATION_USEC), 0.0, 1.0)
	if absf(wind_lerp - _wind_lerp) >= 0.015:
		_wind_lerp = wind_lerp
		if _field_material != null:
			_field_material.set_shader_parameter("wind_lerp", _wind_lerp)
		_mark_dirty()
	if _field_material != null:
		_field_material.set_shader_parameter("world_time", _world_time)
	if not _map_drawn:
		return
	_field_update_accum += delta
	if _has_weather_source:
		# [cloud-shape 2026-11-07] 形状噪声依赖 world_time；桌面按 60Hz 重绘，
		# 移动端降频至 MOBILE_FIELD_UPDATE_HZ 以避免每帧重绘云影 SubViewport。
		var effective_hz := MOBILE_FIELD_UPDATE_HZ if not _mobile_tier.is_empty() else FIELD_UPDATE_HZ
		var interval := 1.0 / effective_hz
		if (_dirty and _mobile_tier.is_empty()) or _field_update_accum >= interval:
			_dirty = false
			_field_update_accum = 0.0
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	else:
		if _dirty:
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		else:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_dirty = false


func _ensure_nodes() -> void:
	if _viewport == null:
		_viewport = SubViewport.new()
		_viewport.name = "CloudShadowFieldViewport"
		_viewport.size = Vector2i(128, 64)
		_viewport.transparent_bg = true
		_viewport.use_hdr_2d = true
		_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(_viewport)
		_field_texture = _viewport.get_texture()
		_field_quad = ColorRect.new()
		_field_quad.name = "Field"
		_field_quad.color = Color.WHITE
		_field_quad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_viewport.add_child(_field_quad)
	if _composite_quad == null:
		_composite_quad = MeshInstance2D.new()
		_composite_quad.name = "CloudShadowComposite"
		_composite_quad.z_as_relative = true
		_composite_quad.z_index = 0
		add_child(_composite_quad)
	if _debug_quad == null:
		_debug_quad = MeshInstance2D.new()
		_debug_quad.name = "CloudShadowDebug"
		_debug_quad.z_as_relative = true
		_debug_quad.z_index = 1
		add_child(_debug_quad)


func _configure_shaders() -> void:
	if _field_quad == null:
		return
	var tiled := _visual_tiles != null and bool(_visual_tiles.ready) \
			and String(_visual_tiles.layout.mode) == "tiled"
	var shader := ResourceLoader.load(FIELD_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if shader != null:
		var prefix := "#define MAP_VISUAL_TILED\n" if tiled else ""
		if _visual_quality >= 2:
			prefix += "#define CLOUD_SHADOW_DETAIL_HIGH\n"
		elif _visual_quality >= 1:
			prefix += "#define CLOUD_SHADOW_DETAIL_MID\n"
		else:
			prefix += "#define CLOUD_SHADOW_DETAIL_LOW\n"
		shader = shader.duplicate() as Shader
		shader.code = prefix + shader.code
		_field_material = ShaderMaterial.new()
		_field_material.shader = shader
		MaterialSyncHub.register_runtime_material(&"cloud_shadow_field", _field_material)
		_field_quad.material = _field_material
		var noise_tex := _shared_noise_texture()
		if noise_tex == null:
			push_error("[cloud-shadow] noise texture missing: %s" % CLOUD_NOISE_TEXTURE_PATH)
		var base_tex := _shared_base_texture()
		if base_tex == null:
			push_warning("[cloud-shadow] base texture missing, using dynamic noise as fallback: %s" % CLOUD_BASE_TEXTURE_PATH)
			base_tex = noise_tex
		_field_material.set_shader_parameter("cloud_shadow_base_tex", base_tex)
		_field_material.set_shader_parameter("cloud_noise_tex", noise_tex)
	var composite_shader := ResourceLoader.load(COMPOSITE_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if composite_shader != null:
		_composite_material = ShaderMaterial.new()
		_composite_material.shader = composite_shader
		MaterialSyncHub.register_runtime_material(&"cloud_shadow_composite", _composite_material)
		_composite_quad.material = _composite_material
		_composite_material.set_shader_parameter("night_visibility", 1.0 - _night_factor)
		_last_night_visibility = 1.0 - _night_factor
		_composite_material.set_shader_parameter("cloud_shadow_tex", get_field_texture())
		_composite_material.set_shader_parameter("wrap_x_enabled", _wrap_period_x > 0.0001)
		_composite_material.set_shader_parameter("wrap_origin_uv", get_wrap_origin_uv())
		_composite_material.set_shader_parameter("wrap_period_uv", get_wrap_period_uv())
	var debug_shader := ResourceLoader.load(DEBUG_SHADER_PATH, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if debug_shader != null:
		_debug_material = ShaderMaterial.new()
		_debug_material.shader = debug_shader
		_debug_quad.material = _debug_material
		_debug_material.set_shader_parameter("cloud_shadow_tex", get_field_texture())
		_debug_material.set_shader_parameter("wrap_x_enabled", _wrap_period_x > 0.0001)
		_debug_material.set_shader_parameter("wrap_origin_uv", get_wrap_origin_uv())
		_debug_material.set_shader_parameter("wrap_period_uv", get_wrap_period_uv())


static func _shared_noise_texture() -> Texture2D:
	if _noise_texture_cache != null:
		return _noise_texture_cache
	var image := ResourceLoader.load(
		CLOUD_NOISE_TEXTURE_PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
	if image == null:
		return null
	# 烘焙时已经 generate_mipmaps()，这里原样上传，filter_linear_mipmap 才有效。
	# CACHE_MODE_IGNORE 避免把 5.33 MB CPU Image 永久钉在全局 ResourceCache。
	_noise_texture_cache = ImageTexture.create_from_image(image)
	return _noise_texture_cache


static func _shared_base_texture() -> Texture2D:
	if _base_texture_cache != null:
		return _base_texture_cache
	var image := ResourceLoader.load(
		CLOUD_BASE_TEXTURE_PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
	if image == null:
		return null
	_base_texture_cache = ImageTexture.create_from_image(image)
	return _base_texture_cache


func _resize_field() -> void:
	var limited := DCFeatureFlags.is_limited_render_platform() \
		or (not OS.has_feature("web") and not _mobile_tier.is_empty())
	var size := resolution_for_quality(_visual_quality, limited)
	if size == _field_size or _viewport == null:
		return
	_field_size = size
	_viewport.size = size
	_mark_dirty()


func _configure_geometry() -> void:
	if _composite_quad == null:
		return
	# [cloud-shadow-wrap 2026-11-18] wrap 副本必须按**周期**铺，不能用 bounds 宽度。
	# compute_world_bounds() 左右各留 2*hex 的 padding（W − P = 4.866*hex），而 offsets
	# 的间距是 P；若每份 quad 仍画满 W，相邻副本就重叠 4.866*hex，composite 的
	# blend_mul 会在重叠带把画面乘两次 → 一条两侧带硬边的暗带（低画质专属，因为
	# direct 模式根本不画这张 quad）。
	# 这里改成：宽度 = P，UV 起止 = [wrap_origin_uv, +wrap_period_uv]，三份首尾相接、
	# 零重叠；UV 恒落在一个周期内，composite shader 的 mod() 也不会再跳相位。
	var bounds := _bounds
	var x0 := bounds.position.x
	var span := bounds.size.x
	var u0 := 0.0
	var u_span := 1.0
	if _wrap_period_x > 0.0001:
		x0 = 0.0
		span = _wrap_period_x
		u0 = get_wrap_origin_uv()
		u_span = get_wrap_period_uv()
	var y0 := bounds.position.y
	var y1 := bounds.position.y + bounds.size.y
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var offsets := PackedFloat32Array([0.0])
	if _wrap_period_x > 0.0001:
		offsets = PackedFloat32Array([-_wrap_period_x, 0.0, _wrap_period_x])
	for offset_index in range(offsets.size()):
		var x_offset := offsets[offset_index]
		var first := vertices.size()
		vertices.append_array(PackedVector2Array([
			Vector2(x0 + x_offset, y0),
			Vector2(x0 + span + x_offset, y0),
			Vector2(x0 + span + x_offset, y1),
			Vector2(x0 + x_offset, y1),
		]))
		uv.append_array(PackedVector2Array([
			Vector2(u0, 0.0), Vector2(u0 + u_span, 0.0),
			Vector2(u0 + u_span, 1.0), Vector2(u0, 1.0),
		]))
		indices.append_array(PackedInt32Array([
			first, first + 1, first + 2, first, first + 2, first + 3,
		]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_composite_quad.mesh = mesh
	if _debug_quad != null:
		_debug_quad.mesh = mesh


func _push_static_inputs() -> void:
	if _field_material == null or _world == null:
		return
	_field_material.set_shader_parameter("world_origin", _bounds.position)
	_field_material.set_shader_parameter("world_size", _bounds.size)
	_field_material.set_shader_parameter("wrap_origin_x", 0.0)
	_field_material.set_shader_parameter("wrap_period_x", _wrap_period_x)
	_field_material.set_shader_parameter("lut_dims", Vector2(_world.lut_dims))
	_field_material.set_shader_parameter("cloud_shadow_hex_world_diameter", _hex_world_diameter)
	_push_noise_texel_world()
	if _visual_tiles != null and bool(_visual_tiles.ready) \
			and String(_visual_tiles.layout.mode) == "tiled":
		var layout = _visual_tiles.layout
		_field_material.set_shader_parameter("visual_map_index_tiles", _visual_tiles.map_index)
		_field_material.set_shader_parameter("visual_domain_origin", layout.visual_domain.position)
		_field_material.set_shader_parameter("visual_domain_size", layout.visual_domain.size)
		_field_material.set_shader_parameter("visual_grid_size", Vector2(layout.grid_size))
		_field_material.set_shader_parameter("visual_interior_size", Vector2(layout.interior_size))
		_field_material.set_shader_parameter("visual_layer_size", Vector2(layout.layer_size))
		_field_material.set_shader_parameter("visual_logical_resolution", Vector2(layout.logical_size))
		_field_material.set_shader_parameter("visual_gutter_px", float(layout.gutter_px))
	else:
		_field_material.set_shader_parameter("map_index_atlas", _world.enum_atlas_tex)


## 云形采样 LOD 需要的"一个噪声 texel 等于多少世界单位"：tile_period / 纹理宽度。
## 必须在 repeat / wrap 周期 / 纹理分辨率三者任一变化后重推，否则 LOD 会算错。
func _push_noise_texel_world() -> void:
	if _field_material == null:
		return
	var texture := _shared_noise_texture()
	var width := float(texture.get_width()) if texture != null else 512.0
	var period := maxf(_wrap_period_x, 1.0) / maxf(round(float(MaterialSyncHub.get_param(
		&"cloud_shadow_field", &"cloud_shadow_tile_repeat", 1.0))), 1.0)
	_field_material.set_shader_parameter("cloud_noise_texel_world",
		period / maxf(width, 1.0))


func _sync_weather_sources(force: bool) -> void:
	var had_weather_source := _has_weather_source
	if _world == null or _field_material == null:
		_has_weather_source = false
		if had_weather_source:
			weather_source_changed.emit()
		_update_visibility()
		return
	var current: Texture2D = _world.weather_lut_tex
	var previous: Texture2D = _world.weather_lut_prev_tex
	_has_weather_source = has_valid_weather_source(current, _world.lut_dims)
	if force or _has_weather_source:
		_field_material.set_shader_parameter("weather_lut", current)
		_field_material.set_shader_parameter("weather_lut_prev", previous if previous != null else current)
		_field_material.set_shader_parameter("has_weather_prev", previous != null)
		_field_material.set_shader_parameter("lut_dims", Vector2(_world.lut_dims))
		_field_material.set_shader_parameter("weather_lerp", _weather_lerp)
	if had_weather_source != _has_weather_source:
		weather_source_changed.emit()
	_update_visibility()


func _sync_wind_lut(force: bool) -> void:
	var changed: bool = _wind_source.update()
	if not changed and not force:
		return
	if changed:
		var wind_frame_changed := _wind_source.has_previous \
			and _wind_source.previous != _wind_source.current
		if wind_frame_changed and _configured:
			_wind_lerp = 0.0
			_wind_blend_start_usec = Time.get_ticks_usec()
		else:
			_wind_lerp = 1.0
			_wind_blend_start_usec = 0
		_mark_dirty()
	_sync_phase_wind_luts(changed and not _wind_source.has_previous)
	if _field_material != null:
		_field_material.set_shader_parameter("wind_lut", _wind_source.current)
		_field_material.set_shader_parameter("wind_lut_prev", _wind_source.previous)
		_field_material.set_shader_parameter("has_wind_prev", _wind_source.has_previous)
		_field_material.set_shader_parameter("has_local_wind", _wind_source.current != null)
		_field_material.set_shader_parameter("wind_lerp", _wind_lerp)
		_push_phase_wind_uniforms()
	wind_lut_changed.emit(_wind_source.current, _wind_source.previous, _wind_source.has_previous)


func _reset_phase_wind_luts() -> void:
	_phase0_wind_tex = null
	_phase1_wind_tex = null
	_phase0_cycle = -1
	_phase1_cycle = -1


func _sync_phase_wind_luts(force_reset: bool) -> void:
	var latest: Texture2D = _wind_source.current
	if latest == null:
		if _phase0_wind_tex != null or _phase1_wind_tex != null \
				or _phase0_cycle != -1 or _phase1_cycle != -1:
			_reset_phase_wind_luts()
			_push_phase_wind_uniforms()
		return
	var cycle_f := _world_time / WIND_PHASE_CYCLE_SEC
	var next_cycle0 := int(floor(cycle_f))
	var next_cycle1 := int(floor(cycle_f + 0.5))
	var time_rewound := (_phase0_cycle >= 0 and next_cycle0 < _phase0_cycle) \
		or (_phase1_cycle >= 0 and next_cycle1 < _phase1_cycle)
	var phase_changed := false
	if force_reset or time_rewound or _phase0_wind_tex == null or _phase1_wind_tex == null:
		phase_changed = _phase0_wind_tex != latest or _phase1_wind_tex != latest
		_phase0_wind_tex = latest
		_phase1_wind_tex = latest
		_phase0_cycle = next_cycle0
		_phase1_cycle = next_cycle1
	else:
		if next_cycle0 != _phase0_cycle:
			_phase0_cycle = next_cycle0
			if _phase0_wind_tex != latest:
				_phase0_wind_tex = latest
				phase_changed = true
		if next_cycle1 != _phase1_cycle:
			_phase1_cycle = next_cycle1
			if _phase1_wind_tex != latest:
				_phase1_wind_tex = latest
				phase_changed = true
	if phase_changed:
		_push_phase_wind_uniforms()
		_mark_dirty()


func _push_phase_wind_uniforms() -> void:
	if _field_material == null:
		return
	var ready := _phase0_wind_tex != null and _phase1_wind_tex != null
	_field_material.set_shader_parameter("wind_lut_phase0", _phase0_wind_tex)
	_field_material.set_shader_parameter("wind_lut_phase1", _phase1_wind_tex)
	_field_material.set_shader_parameter("has_phase_wind_luts", ready)


func _mark_dirty() -> void:
	_dirty = true
	if _map_drawn and _viewport != null and _world != null and not _direct_mode:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _update_visibility() -> void:
	var ready := _has_weather_source and get_field_texture() != null
	if _composite_quad != null:
		_composite_quad.visible = ready and not _direct_mode and not _debug_view
	if _debug_quad != null:
		_debug_quad.visible = ready and _debug_view
	_push_composite_night_visibility()
	_push_debug_material_inputs()


func _push_debug_material_inputs() -> void:
	if _debug_material == null:
		return
	_debug_material.set_shader_parameter("cloud_shadow_tex", get_field_texture())
	_debug_material.set_shader_parameter("wrap_x_enabled", _wrap_period_x > 0.0001)
	_debug_material.set_shader_parameter("wrap_origin_uv", get_wrap_origin_uv())
	_debug_material.set_shader_parameter("wrap_period_uv", get_wrap_period_uv())


func _push_composite_night_visibility() -> void:
	if _composite_material == null:
		return
	var visibility := 1.0 - _night_factor
	if is_equal_approx(visibility, _last_night_visibility):
		return
	_composite_material.set_shader_parameter("night_visibility", visibility)
	_last_night_visibility = visibility
