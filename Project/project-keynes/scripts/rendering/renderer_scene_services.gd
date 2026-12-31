extends RefCounted
const MapMaterialWarmup = preload("res://scripts/rendering/map_material_warmup.gd")
const SceneLighting = preload("res://scripts/rendering/renderer_scene_lighting.gd")
const RendererShaderHotReload = preload("res://scripts/rendering/renderer_shader_hot_reload.gd")

## [cell-field-web 2026-11-18 / W6] boot 自检入口（方案 §3.5：判定必须在首次构建世界
## 材质之前）。preload 而不是按名 new：它与 renderer_shader_water.gd 共用同一个三态
## meta 契约（`CellFieldWebProbe` 自己已 preload 那个模块，这里不重复拼字符串）。
const CellFieldWebProbeScript = preload("res://scripts/rendering/cell_field_web_probe.gd")

# ─── 任务 1：性能采样器（30 秒窗口内 avg + P95） ───────────────────────
# 统计窗口通过 ring buffer，不分配；每 REPORT_INTERVAL_SEC 打印一次结果。
# 默认关闭，只有 perf_sampler_enabled == true 时才统计与打印。
## Ring-buffer frame sampler owned by the renderer-services collaborator. The
## host keeps only the RefCounted instance and the on/off switch.
class PerfSampler extends RefCounted:
	const REPORT_INTERVAL_SEC: float = 30.0
	const MAX_SAMPLES: int = 1800  # 30s × 60fps
	var _samples: PackedFloat32Array
	var _write_idx: int = 0
	var _count: int = 0
	var _elapsed: float = 0.0
	var _label: String = "PerfSampler"

	func _init() -> void:
		_samples = PackedFloat32Array()
		_samples.resize(MAX_SAMPLES)

	func set_label(l: String) -> void:
		_label = l

	func push_frame_ms(frame_ms: float) -> void:
		_samples[_write_idx] = frame_ms
		_write_idx = (_write_idx + 1) % MAX_SAMPLES
		if _count < MAX_SAMPLES:
			_count += 1
		_elapsed += frame_ms / 1000.0
		if _elapsed >= REPORT_INTERVAL_SEC:
			_report()
			_elapsed = 0.0

	func reset() -> void:
		_write_idx = 0
		_count = 0
		_elapsed = 0.0

	func _report() -> void:
		if _count <= 0:
			return
		var sorted := PackedFloat32Array()
		sorted.resize(_count)
		for i in range(_count):
			sorted[i] = _samples[i]
		var arr := Array(sorted)
		arr.sort()
		var total: float = 0.0
		for v in arr:
			total += float(v)
		var avg: float = total / float(_count)
		var p95_idx: int = clampi(int(float(_count) * 0.95), 0, _count - 1)
		var p95: float = float(arr[p95_idx])
		var avg_fps: float = 1000.0 / maxf(avg, 0.001)
		print_rich(
			"[color=cyan][%s][/color] 30s samples=%d  avg=%.2fms (%.1f FPS)  P95=%.2fms" %
			[_label, _count, avg, avg_fps, p95]
		)


static func _after_hex_size(host) -> void:

	if host.is_inside_tree():
		host._rebuild()


static func _after_world_lighting_profile(host) -> void:

	if host.is_inside_tree():
		host._bind_world_lighting_profile()

static func _ready(host, frames = null) -> void:

	# [parallax-rain] 初始化俯视角度
	host._camera_pitch = deg_to_rad(host.camera_pitch_deg)
	host._wind_dir = host.wind_dir.normalized() if host.wind_dir.length_squared() > 0.0001 else Vector2(0.3, 1.0)
	host._wind_strength = host.wind_strength
	host._runtime_state.sky_background = host.WorldSkyBackgroundScript.new()
	host._runtime_state.sky_background.name = "WorldSkyBackground"
	host.add_child(host._runtime_state.sky_background)
	host._world_quad = MeshInstance2D.new()
	host._world_quad.name = "WorldQuad"
	if SessionDiagnostics.render_mode in [2, 3]:
		host._world_quad.visibility_layer |= SessionDiagnostics.TERRAIN_LAYER
	host._world_quad.z_index = 0
	host.add_child(host._world_quad)
	host._land_base_cache = host.LandBaseCache.new()
	host.add_child(host._land_base_cache)
	MaterialSyncHub.ensure_debugger_capture()
	MaterialSyncHub.register_sync_callback(&"world_map", host._on_world_map_material_sync)
	if "material_preview_mode" in host and bool(host.get("material_preview_mode")):
		# The editor preview only needs the terrain/water quad. Optional vegetation,
		# resource, building, weather, fog and border layers load Resource scripts
		# that are intentionally runtime-only and would become editor placeholders.
		_load_shader(host, )
		host.set_process(true)
		return
	host._grass_tuft_layer = host.GrassTuftInstancedLayerScript.new()
	host._grass_tuft_layer.name = "GrassTuftInstancedLayer"
	host.add_child(host._grass_tuft_layer)
	host._grass_tuft_layer.set_surface_wind_source(host._runtime_state.surface_wind)
	host._grass_tuft_layer.set_visual_quality(host.visual_quality)
	host._road_network_layer = host.RoadNetworkLayerScript.new()
	host._road_network_layer.name = "RoadNetworkLayer"
	host.add_child(host._road_network_layer)
	host._road_network_layer.set_tod_parameter(&"season_phase", host._season_phase)
	host._road_network_layer.set_tod_parameter(&"day_phase", host._day_phase)
	host._road_network_layer.set_tod_parameter(&"axial_tilt_rad", deg_to_rad(host.axial_tilt_deg))
	host._road_network_layer.set_tod_parameter(&"day_night_enabled", host.day_night_enabled)
	host._road_network_layer.set_tod_parameter(&"tod_exposure", host._tod_exposure)
	host._building_visual_layer = host.BuildingVisualLayerScript.new()
	host._building_visual_layer.name = "BuildingVisualLayer"
	host.add_child(host._building_visual_layer)
	host._building_visual_layer.bind_road_network(host._road_network_layer)
	host._road_network_layer.geometry_changed.connect(_refresh_road_clearance.bind(host))
	host._resource_visual_layer = host.ResourceVisualLayerScript.new()
	host._resource_visual_layer.name = "ResourceVisualLayer"
	host.add_child(host._resource_visual_layer)
	# Compute/Shell grass layers are temporarily disabled (see GrassComputeLayer).
	host._grass_compute_layer = null
	if host._building_visual_layer.has_method("set_world_ext"):
		host._building_visual_layer.set_world_ext(host._world_ext)
	# Buildings share the same astronomical daylight state as terrain,
	# weather, fog and vegetation. Push cached values immediately because this
	# layer is created before the first WorldClock/TODProfile notification.
	host._building_visual_layer.set_season_phase(host._season_phase)
	host._building_visual_layer.set_day_phase(host._day_phase)
	host._building_visual_layer.set_axial_tilt_rad(deg_to_rad(host.axial_tilt_deg))
	host._building_visual_layer.set_eternal_daylight_parameters(deg_to_rad(host.eternal_min_elevation_deg), deg_to_rad(host.eternal_max_hour_angle_deg))
	host._building_visual_layer.set_day_night_enabled(host.day_night_enabled)
	host._building_visual_layer.set_tod_debug_sun_position(
		host._tod_debug_sun_position_enabled, host._tod_debug_sun_uv)
	host._building_visual_layer.set_tod_debug_sun_height_scale(
		host._tod_debug_sun_height_scale)
	host._building_visual_layer.set_tod_sun_dir(host._tod_sun_dir)
	host._building_visual_layer.set_tod(
		host._tod_sun_color, host._tod_ambient_color, host._tod_night_factor, host._tod_exposure)
	host._spawn_detail_layers()
	host._world_lighting_field = host.WorldLightingFieldScript.new()
	host._world_lighting_field.name = "WorldLightingField"
	host.add_child(host._world_lighting_field)
	host._world_lighting_field.process_priority = 1000
	host._world_lighting_field.lighting_published.connect(host._push_world_lighting_field_inputs)
	host._cloud_shadow_field = host.CloudShadowFieldScript.new()
	host._cloud_shadow_field.name = "CloudShadowField"
	host.add_child(host._cloud_shadow_field)
	host._cloud_shadow_field.process_priority = 1001
	# v9.split：天气表现层。始终创建；web 侧不再 stub，而是走 weather_layer 内部的
	# 裁剪变体（`#define PK_WEB_WEATHER_MIN`，见 weather_layer.gd 的 WEB_WEATHER_MIN_DEFINE）。
	# 历史：完整 weather_overlay.gdshader 首次编译在 ANGLE 上要 45 秒（进世界卡 98%
	# 的元凶）；裁剪变体把云路径的 fbm/sin/循环全部去掉后编译成本降到可接受。
	if host.PK_WEB_MINIMAL_LAYERS and OS.has_feature("web") and not host.PK_WEB_LAYER_WEATHER:
		host._weather_layer = null
	else:
		var weather_layer_script: Script = load("res://scripts/rendering/weather_layer.gd")
		host._weather_layer = weather_layer_script.new() if weather_layer_script != null else null
		if host._weather_layer == null:
			push_error("HexRenderer: weather layer script failed to load")
			return
	host._weather_layer.set("cloud_material_profile", host.cloud_material_profile)
	host._weather_layer.name = "WeatherLayer"
	if host._weather_layer.has_signal("visual_fronts_changed"):
		host._weather_layer.connect("visual_fronts_changed", host._on_weather_layer_visual_fronts_changed)
	host.add_child(host._weather_layer)
	# 帧间插值时序:让 weather_layer._process 最晚执行,保证在 LUT 烘焙(SUS/DC 系统)之后、同帧渲染前
	# 检测到 weather_lut_update_usec 变化并把 weather_lerp 归 0 → 消除"curr 已换帧但 lerp 还未重置"的一帧频闪。
	host.RendererWeatherState.configure_weather_presentation(host)
	# web：低 / 中 / auto 画质不绘制天气层，只有高画质才画。
	# 用画质门而不是一次性 host.visible=false：WeatherLayer._refresh_visibility() 会在
	# setup()/fronts 更新时把 host.visible 重新置 true，只有门能挡住那次重开。
	host._apply_weather_layer_render_gate()
	if host._world != null and host._weather_layer.has_method("set_world_ref"):
		host._weather_layer.set_world_ref(host._world)  # 帧间插值:供 weather_layer 取 weather_lut_prev_tex
	# 国界线（z=6，在数据 overlay 之上）与视野迷雾（z=12，盖住天气/高亮/国界）。
	# 与 WeatherLayer 同套：代码创建 + 世界坐标几何，不进 .tscn。
	if host.PK_WEB_MINIMAL_LAYERS and OS.has_feature("web") and not host.PK_WEB_LAYER_BORDER:
		host._border_layer = null
	else:
		host._border_layer = CountryBorderLayer.new()
	host._border_layer.name = "CountryBorderLayer"
	host.add_child(host._border_layer)
	if host.PK_WEB_MINIMAL_LAYERS and OS.has_feature("web") and not host.PK_WEB_LAYER_FOG:
		host._fog_layer = null
	else:
		host._fog_layer = FogOfWarLayer.new()
	host._fog_layer.name = "FogOfWarLayer"
	host.add_child(host._fog_layer)
	host.add_child(preload("res://scripts/rendering/renderer_fog_culling.gd").new())
	# The player scene can present the loading overlay between layers and material setup.
	if frames != null:
		await frames.next_frame()
		if frames.canceled or not is_instance_valid(host) or not host.is_inside_tree():
			return
	# [cell-field-web 2026-11-18 / W6] 桌面 Compatibility 的 boot 自检调用点。
	# 桌面 Compatibility 不跑 WebShaderWarmup，需要在首次材质创建前自行判定。
	# 为什么选这里（而不是 hex_renderer.gd::_ready 第一行）：
	#   ① 它正好是**首次构建世界材质之前**的最后一行 —— 紧跟着的 `_load_shader()` 是
	#      `_apply_shader_variant_prefix()` 的唯一入口，也是 PK_CELL_FIELD 被拼进前缀的
	#      唯一时机，await 放在这里才能保证"结论先落 meta、再拼前缀"；
	#   ② 独立渲染器的图层创建保持同步：`add_child(renderer)` 之后立刻访问 `_world_quad` /
	#      各图层的调用方（含 tests/world/*_node_test.gd）在非 Compatibility 后端上完全
	#      看不到区别；放在 `HexRenderer._ready()` 第一行则会把整棵子树的创建一起推迟。
	#   ③ 万一 `set_map()` 在 await 期间插进来，它自己会 `_load_shader()` + `_rebuild()`
	#      一遍；本函数恢复后又 `_load_shader()`（此时结论已定）+ 末尾 `_rebuild()`
	#      重推全部 uniform，最终一致。`ensure_decided()` 本身幂等（boot 后固定）。
	# 桌面 Vulkan/Metal 不跑：`cell_field_needs_boot_probe()` 为假时整段跳过，
	# `ensure_decided()` 内部也会直接判 `desktop` ⇒ 桌面端零成本、无额外帧等待。
	# Compatibility 与原生移动端首次启动跑一次 32×32 回读探针并按驱动版本缓存。
	if CellFieldWebProbeScript.ShaderVariants.cell_field_needs_boot_probe():
		await CellFieldWebProbeScript.ensure_decided(host)
		# 协程恢复之前场景可能已经被销毁（菜单→对局切换 / 退出）。此时继续往下调
		# `_load_shader(host)` 就是 "previously freed instance" 报错，所以先验一次。
		# 只判 is_instance_valid、不判 is_inside_tree：把节点从树上摘掉再挂回来的调用方
		# 也应该拿到与改动前一样的完成态（`_ready` 不会再被引擎叫第二次）。
		if not is_instance_valid(host):
			return
	# On Web, pre-seed the pinned compile tier and saved visual quality before
	# the first _load_shader() so _ready() hits the warmed variant directly
	# instead of compiling desktop -> web_min -> web_high in sequence.
	if OS.has_feature("web") and host._mobile_quality_tier_define.is_empty():
		host._mobile_quality_tier_define = "MOBILE_QUALITY_LOW"
		var settings: Node = host.get_node_or_null("/root/GameSettings")
		var q_str := String(settings.values().get("render_quality", "auto")) if settings != null and settings.has_method("values") else "auto"
		const Quality := preload("res://scripts/game/graphics_quality_settings.gd")
		var profile := Quality.resolve({"render_quality": q_str}, DCFeatureFlags.is_limited_render_platform(), true)
		host.visual_quality = Quality.DETAIL_LEVEL[profile.render_quality]
	_load_shader(host, )
	if host._map != null and host._world != null:
		host._rebuild()
	host.set_process(true)


## Web 天气层是否允许**绘制**。桌面 / 移动恒 true（不受画质设置影响）。
## 「高画质」= 玩家设置「高」（visual_quality >= 2），或 QA 的 ?tier=high
## （autotest 直接把 mobile tier 推到 HIGH，此路径按高画质处理）。

static func _process(host, delta: float) -> void:

	host._poll_shader_hot_reload(delta)
	if host._shader_mat == null:
		return
	host._sync_cell_lut_dims()
	host._sync_cell_lut_textures()
	if host._clock_running:
		host._world_time += delta * host._clock_speed_multiplier
	else:
		host._world_time += delta * 0.65
	host._push_world_uniform("world_time", host._world_time)
	if host._cloud_shadow_field != null and is_instance_valid(host._cloud_shadow_field) \
			and host._cloud_shadow_field.has_method("set_world_time"):
		var cloud_time: float = host._world_time
		if host._weather_layer != null and is_instance_valid(host._weather_layer):
			cloud_time = float(host._weather_layer.get("_world_time"))
		host._cloud_shadow_field.set_world_time(cloud_time)
	var wind_boost = host._runtime_state.detail_wind_boost * host.weather_strength
	if host.detail_scatter_family_renderer_enabled and host._detail_family_layer != null \
			and is_instance_valid(host._detail_family_layer):
		host._detail_family_layer.set_frame_state(host._world_time, host._runtime_state.detail_wind_dir, wind_boost)
	else:
		host._for_each_vegetation_layer(func(layer: ShrubLayer) -> void:
			layer.set_world_time(host._world_time)
			layer.set_wind_field(host._runtime_state.detail_wind_dir, wind_boost)
		)
	_sweep_dormant_detail_chunks(host, )
	var drain_started_usec = Time.get_ticks_usec()
	if host._resource_visual_layer != null:
		host._resource_visual_layer.prepare_frame(host._world_time, host._tod_sun_dir, {
			"season_phase": host._season_phase,
			"day_phase": host._day_phase,
			"axial_tilt_rad": deg_to_rad(host.axial_tilt_deg),
			"day_night_enabled": host.day_night_enabled,
			"tod_debug_sun_position_enabled": host._tod_debug_sun_position_enabled,
			"tod_debug_sun_uv": host._tod_debug_sun_uv,
			"tod_debug_sun_height_scale": host._tod_debug_sun_height_scale,
			"fog_gray_enabled": host._fog_enabled,
			"fog_gray_strength": host._shader_mat.get_shader_parameter("fog_gray_strength")
				if host._shader_mat != null else 0.94,
			"fog_early_out_enabled": host._effective_fog_early_out(),
			"fog_early_out_k": host._shader_mat.get_shader_parameter("fog_early_out_k")
				if host._shader_mat != null else 0.02,
			"eternal_min_elevation_rad": deg_to_rad(host.eternal_min_elevation_deg),
			"eternal_max_hour_angle_rad": deg_to_rad(host.eternal_max_hour_angle_deg),
			"tod_sun_dir": host._tod_sun_dir,
			"tod_exposure": host._tod_exposure,
			"wind_dir": host._runtime_state.detail_wind_dir,
			"weather_wind_boost": wind_boost})
	host._runtime_state.resource_visual_cpu_ms = float(Time.get_ticks_usec() - drain_started_usec) / 1000.0
	if not host._detail_deferred_chunks.is_empty() and host._detail_refresh_queue.size() <= 4:
		host._reactivate_deferred_detail_chunks()
	host._drain_detail_refresh_queue()
	host._detail_scatter_state.last_detail_drain_ms = float(Time.get_ticks_usec() - drain_started_usec) / 1000.0
	# 任务 1：性能采样（仅当 perf_sampler_enabled 为 true 时启用）
	if host._runtime_state.perf_sampler != null:
		host._runtime_state.perf_sampler.push_frame_ms(delta * 1000.0)


static func set_world_ext(host, ext) -> void:

	host._world_ext = ext
	if host._building_visual_layer != null and host._building_visual_layer.has_method("set_world_ext"):
		host._building_visual_layer.set_world_ext(ext)
	for layer in host._detail_layers:
		if layer != null and layer.has_method("set_world_ext"):
			layer.set_world_ext(ext)


static func _poll_shader_hot_reload(host, delta: float) -> void:
	RendererShaderHotReload._poll_shader_hot_reload(host, delta)


static func _file_modified_time(_host, path: String) -> int:
	return RendererShaderHotReload._file_modified_time(_host, path)


static func _refresh_shader_hot_reload_baseline(host) -> void:
	RendererShaderHotReload._refresh_shader_hot_reload_baseline(host)


static func get_last_detail_drain_ms(host) -> float:

	return host._detail_scatter_state.last_detail_drain_ms


static func _sweep_dormant_detail_chunks(host) -> void:

	if not host.detail_scatter_family_renderer_enabled or not host._camera_view_initialized:
		return
	var now_msec = Time.get_ticks_msec()
	if now_msec < host._detail_scatter_state.detail_next_resident_sweep_msec:
		return
	host._detail_scatter_state.detail_next_resident_sweep_msec = now_msec + 250
	var retention_msec = maxi(250, int(round(host.detail_scatter_resident_retention_seconds * 1000.0)))
	var evicted = 0
	for layer in host._detail_layers:
		if layer != null and is_instance_valid(layer) \
				and layer.has_method("evict_dormant_detail_chunks"):
			evicted += int(layer.evict_dormant_detail_chunks(now_msec, retention_msec))
	if host._detail_family_layer != null and is_instance_valid(host._detail_family_layer) \
			and host._detail_family_layer.has_method("evict_dormant_chunks"):
		var family_evicted = int(
			host._detail_family_layer.evict_dormant_chunks(now_msec, retention_msec))
		host._detail_scatter_state.detail_evicted_superchunks += family_evicted
		evicted += family_evicted
	if evicted > 0:
		host._mark_detail_budget_total_dirty()


static func _load_shader(host) -> void:

	# PROBE(2026-10-30)：web 上把世界地图材质换成 3 行 shader，用来确认那次
	# ~45s 首帧到底是不是 world_map.gdshader 的编译开销。
	# 确认后把 PK_WEB_TRIVIAL_WORLD_SHADER_PROBE 置回 false，并改成裁剪版变体。
	if SessionDiagnostics.render_mode == 1:
		# 纯色格由地图视口绘制，跳过正式地表材质加载。
		var flat := Shader.new()
		# 植被初始化仍会读取共享的地表光照参数。
		flat.code = """shader_type canvas_item;
render_mode unshaded;
uniform float hillshade_coarse_strength = 0.0;
void fragment() { COLOR = vec4(0.15, 0.25, 0.4, 1.0); }
"""
		host._shader_mat = ShaderMaterial.new()
		host._shader_mat.shader = flat
		host._world_quad.material = host._shader_mat
		return
	if host.PK_WEB_TRIVIAL_WORLD_SHADER_PROBE and OS.has_feature("web"):
		var probe_shader = Shader.new()
		probe_shader.code = "shader_type canvas_item;\nvoid fragment() { COLOR = vec4(0.15, 0.25, 0.4, 1.0); }\n"
		var probe_mat = ShaderMaterial.new()
		probe_mat.shader = probe_shader
		host._shader_mat = probe_mat
		host._shader_state.active_material_source_path = "<web-probe>"
		host._active_shader_source_path = "<web-probe>"
		if host._world_quad != null:
			host._world_quad.material = probe_mat
		print("[probe] web trivial world shader active (45s first-frame isolation)")
		return
	var next_mat: ShaderMaterial = null
	# 新材质从 .tres 重建，lut_dims 回到默认 (1,1)；作废记录让 _sync_cell_lut_dims
	# 在 _apply_uniforms 万一没跟上时也能补推。
	host._shader_state.pushed_lut_dims = Vector2i.ZERO
	host._shader_state.active_material_source_path = ""
	host._active_shader_source_path = ""

	if host.world_material != null:
		var source_mat = host.world_material
		host._shader_state.active_material_source_path = source_mat.resource_path
		# Release Web packs are immutable. Reuse the source, but keep a fresh
		# per-world material for texture bindings and runtime overrides.
		if source_mat.resource_path != "" and not _bundled_web_source(source_mat.resource_path):
			var disk_mat = ResourceLoader.load(
				source_mat.resource_path,
				"ShaderMaterial",
				ResourceLoader.CACHE_MODE_IGNORE
			) as ShaderMaterial
			if disk_mat != null:
				source_mat = disk_mat
				host._shader_state.active_material_source_path = disk_mat.resource_path
		next_mat = source_mat.duplicate() as ShaderMaterial
		if next_mat != null:
			var shader = _load_fresh_shader_for_material(host, next_mat)
			if shader != null:
				next_mat.shader = shader
			if next_mat.shader != null:
				host._shader_state.lut_bound.clear()
				host._shader_mat = next_mat
				MaterialSyncHub.register_runtime_material(&"world_map", host._shader_mat, host.world_material)
				MaterialSyncHub.register_runtime_material(&"world_water", host._shader_mat)
				host._world_quad.material = host._shader_mat
				host._refresh_shader_hot_reload_baseline()
				_validate_world_program_variant(host, )
				return
		push_warning("HexRenderer: world_material has no shader; falling back to %s" % host.shader_path)

	var fallback_shader = ResourceLoader.load(host.shader_path, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if fallback_shader == null:
		push_warning("HexRenderer: shader not found at %s" % host.shader_path)
		host._world_quad.material = null
		return
	host._shader_mat = ShaderMaterial.new()
	host._shader_mat.shader = host._apply_shader_variant_prefix(fallback_shader, host.shader_path)
	MaterialSyncHub.register_runtime_material(&"world_map", host._shader_mat, host.world_material)
	MaterialSyncHub.register_runtime_material(&"world_water", host._shader_mat)
	host._world_quad.material = host._shader_mat
	host._active_shader_source_path = host.shader_path
	host._refresh_shader_hot_reload_baseline()
	_validate_world_program_variant(host, )


## [land-water-split 2026-11-02] 陆地 program 自检：拆分激活时主材质是 land-only 变体，
## 若它在 shader 语言层编不过（get_shader_uniform_list 为空），整条拆分回退单 program，
## 否则水面会被 discard 成背景空洞。递归深度恒为 1（置位后 _split_active() 为 false）。
## Web 保持既有行为（LAND_ONLY 前缀是字节契约，不做运行期换变体）。

static func _validate_world_program_variant(host) -> void:

	if host._shader_mat == null or host._shader_mat.shader == null:
		return
	if OS.has_feature("web"):
		return
	if not host._split_active():
		return
	if not host._shader_mat.shader.get_shader_uniform_list().is_empty():
		return
	push_error("HexRenderer: split land program failed to compile; falling back to "
		+ "the single terrain program")
	host._split_program_failed = true
	_load_shader(host, )


static func _bundled_web_source(path: String) -> bool:
	return OS.has_feature("web") and not OS.is_debug_build() and path.begins_with("res://")


static func _load_fresh_shader_for_material(host, mat: ShaderMaterial) -> Shader:

	var source_path = host.shader_path
	if mat.shader != null and mat.shader.resource_path != "":
		source_path = mat.shader.resource_path
	host._active_shader_source_path = source_path
	if source_path == "":
		return mat.shader
	if mat.shader != null and mat.shader.resource_path == source_path and _bundled_web_source(source_path):
		return host._apply_shader_variant_prefix(mat.shader, source_path)
	var shader = ResourceLoader.load(source_path, "Shader", ResourceLoader.CACHE_MODE_IGNORE) as Shader
	if shader == null:
		push_warning("HexRenderer: shader not found at %s" % source_path)
		return mat.shader
	# mobile/web 质量档编译时变体：prepend #define MOBILE_QUALITY_*
	# 让 GPU 编译独立 shader 二进制。tier 由 player_game / main 推送。
	return host._apply_shader_variant_prefix(shader, source_path)


static func set_map(host, map: MapData, world: WorldData = null) -> void:

	if host._world != null and world != null and host._world != world \
			and host._runtime_state.visual_tile_horizon_baker != null:
		host._runtime_state.visual_tile_horizon_baker.cancel()
	host._map = map
	host._world = world
	host._bind_world_lighting_profile()
	# _ready() loads the shader before a generated world exists, so it necessarily
	# selects the legacy variant. Re-select after world injection; setting array
	# uniforms on that legacy shader is ignored and leaves map_index_atlas unbound.
	if host.is_inside_tree() and host._world_quad != null:
		var load_t0 = Time.get_ticks_usec()
		_load_shader(host, )
		print("[loading-renderer-step] shader %.1fms" % [float(Time.get_ticks_usec()-load_t0)/1000.0])
	if host._weather_layer != null and host._weather_layer.has_method("set_world_ref"):
		host._weather_layer.set_world_ref(host._world)  # 帧间插值:weather_lut_prev_tex 源
	# [terrain-horizon-gpu 2026-07-03] map_baker 若登记了 GPU 离屏烘焙，这里在场景树内发起。
	var horizon_t0 = Time.get_ticks_usec()
	host._maybe_bake_terrain_horizon_gpu()
	print("[loading-renderer-step] horizon %.1fms" % [float(Time.get_ticks_usec()-horizon_t0)/1000.0])
	if host.is_inside_tree():
		host._rebuild()


static func set_map_cooperative(host, map: MapData, world: WorldData = null) -> void:

	if host._world != null and world != null and host._world != world \
			and host._runtime_state.visual_tile_horizon_baker != null:
		host._runtime_state.visual_tile_horizon_baker.cancel()
	host._map = map
	host._world = world
	host._bind_world_lighting_profile()
	# _ready() loads the shader before a generated world exists, so it necessarily
	# selects the legacy variant. Re-select after world injection; setting array
	# uniforms on that legacy shader is ignored and leaves map_index_atlas unbound.
	if host.is_inside_tree() and host._world_quad != null:
		var load_t0 = Time.get_ticks_usec()
		_load_shader(host, )
		print("[loading-renderer-step] shader %.1fms" % [float(Time.get_ticks_usec()-load_t0)/1000.0])
	if host._weather_layer != null and host._weather_layer.has_method("set_world_ref"):
		host._weather_layer.set_world_ref(host._world)  # 帧间插值:weather_lut_prev_tex 源
	# [terrain-horizon-gpu 2026-07-03] map_baker 若登记了 GPU 离屏烘焙，这里在场景树内发起。
	var horizon_t0 = Time.get_ticks_usec()
	host._maybe_bake_terrain_horizon_gpu()
	print("[loading-renderer-step] horizon %.1fms" % [float(Time.get_ticks_usec()-horizon_t0)/1000.0])
	if host.is_inside_tree():
		await host._rebuild_cooperative()
		if is_instance_valid(host) and host.is_inside_tree() and host._world == world and host._land_base_cache != null:
			if RenderingServer.get_current_rendering_method() == "gl_compatibility":
				await MapMaterialWarmup.prepare(host, world)
			else:
				await host._land_base_cache.prepare_for_loading()


static func configure_building_visuals(host, catalog: Dictionary,
		intel: BuildingVisualIntelCache) -> Dictionary:

	if host._building_visual_layer == null:
		return {"ok": false, "reason": "building_visual_layer_unavailable"}
	if host._resource_visual_layer != null:
		host._resource_visual_layer.set_quality(host.visual_quality,
			host._mobile_quality_tier_from_define(host._mobile_quality_tier_define) if not host._mobile_quality_tier_define.is_empty() else -1)
		var resource_result: Dictionary = host._resource_visual_layer.configure(host._map, host._world, host.hex_size, intel)
		host._resource_visual_layer.set_terrain_lighting(host._shader_mat)
		if not bool(resource_result.get("ok", false)):
			push_error("Resource visual catalog: %s" % str(resource_result))
	var building_result: Dictionary = host._building_visual_layer.configure(
		host._map, host._world, host.hex_size, catalog, intel)
	# [building-terrain-light 2026-10-18] 高画质建筑与地形共用 horizon/GI 与地表法线。
	host._building_visual_layer.set_terrain_lighting(host._shader_mat)
	if host._road_network_layer != null:
		host._road_network_layer.configure(host._map, host._world, host.hex_size, intel)
		host._road_network_layer.set_terrain_lighting(host._shader_mat)
		host._road_network_layer.set_camera_zoom(host._camera_zoom)
	host._push_cloud_shadow_material_inputs()
	return building_result


static func set_resource_visual_context(host, fog_enabled: bool, seed_value: int = 0) -> void:

	if host._resource_visual_layer != null:
		host._resource_visual_layer.set_context(fog_enabled, seed_value)


static func set_resource_visual_filter(host, stable_id: String) -> void:
	if host._resource_visual_layer != null: host._resource_visual_layer.set_filter(stable_id)

static func set_resource_visual_lens(host, enabled: bool) -> void:
	if host._resource_visual_layer != null: host._resource_visual_layer.set_lens(enabled)

static func resource_visual_lens_enabled(host) -> bool:
	return host._resource_visual_layer != null and host._resource_visual_layer.lens_enabled()

static func resource_visual_manual_lens_enabled(host) -> bool:
	return host._resource_visual_layer != null and host._resource_visual_layer.manual_lens_enabled()


static func resource_visual_diagnostics(host) -> Dictionary:

	return host._resource_visual_layer.diagnostics() if host._resource_visual_layer != null else {}


static func update_building_visual_intel(host, intel: BuildingVisualIntelCache,
		changed_cells: PackedInt32Array) -> void:

	if host._resource_visual_layer != null:
		host._resource_visual_layer.notify_cells(changed_cells)
	if host._building_visual_layer != null:
		host._building_visual_layer.update_intel(intel, changed_cells)
	if host._road_network_layer != null:
		host._road_network_layer.update_intel(intel, changed_cells)
	var core_buckets = intel.settlement_core_buckets()
	if host._forest_canopy_layer != null and is_instance_valid(host._forest_canopy_layer):
		host._forest_canopy_layer.set_settlement_core_buckets(core_buckets, changed_cells)
	if host._grass_tuft_layer != null and is_instance_valid(host._grass_tuft_layer):
		host._grass_tuft_layer.set_settlement_core_buckets(core_buckets, changed_cells)
	host._for_each_vegetation_layer(func(layer: ShrubLayer) -> void:
		if layer.has_method("set_settlement_core_buckets"):
			layer.set_settlement_core_buckets(core_buckets)
	)
	var core_changes: PackedInt32Array = host._runtime_state.changed_settlement_cores(
		host._map, core_buckets, changed_cells)
	if not core_changes.is_empty():
		host._runtime_state.surface_wind.mark_inputs_dirty()
		# Neighbouring cells can scatter trees into a changed settlement core.
		host.queue_detail_scatter_refresh(_expand_building_detail_refresh_cells(host, core_changes))


static func _refresh_road_clearance(host) -> void:
	var roads: RoadNetworkLayer = host._road_network_layer
	var geometry := roads.road_geometry()
	host._for_each_vegetation_layer(func(layer: ShrubLayer) -> void:
		layer.set_road_geometry(geometry)
	)
	if roads._map == host._map and not roads.changed_road_cells.is_empty():
		host.queue_detail_scatter_refresh(
			_expand_building_detail_refresh_cells(host, roads.changed_road_cells))

static func _expand_building_detail_refresh_cells(host,
		changed_cells: PackedInt32Array) -> PackedInt32Array:

	if host._map == null or changed_cells.is_empty():
		return changed_cells
	var count = host._map.cell_count()
	var neighbours: PackedInt32Array = host._map.neighbor_indices_packed() \
		if host._map.has_indices() else PackedInt32Array()
	var selected = {}
	for cell_idx in changed_cells:
		if cell_idx < 0 or cell_idx >= count:
			continue
		selected[cell_idx] = true
		if neighbours.size() < count * 6:
			continue
		var base = cell_idx * 6
		for direction in 6:
			var neighbour = int(neighbours[base + direction])
			if neighbour >= 0 and neighbour < count:
				selected[neighbour] = true
	var ordered: Array = selected.keys()
	ordered.sort()
	return PackedInt32Array(ordered)


static func building_visual_diagnostics(host) -> Dictionary:

	return host._building_visual_layer.diagnostics() \
		if host._building_visual_layer != null else {"ok": false}


static func building_settlement_core_bucket(host, cell_idx: int) -> int:

	return host._building_visual_layer.settlement_core_bucket(cell_idx) \
		if host._building_visual_layer != null else 0


static func get_world_bounds(host) -> Rect2:

	if host._world != null:
		return host._world.world_bounds
	if host._map != null and host._map.cell_count() > 0:
		return MapBaker.compute_world_bounds(host._map.width, host._map.height, host.hex_size)
	return Rect2()

## 国界线层。领土变更（country_committed）后由 WorldRuntimeHost 调 rebuild()。
# Keep this accessor's boundary a native Node type. In Godot 4.6.3, resolving
# CountryBorderLayer as this return type from WorldRuntimeHost/PlayerGame keeps
# the callers' script dependency graph alive at shutdown (even without a world).
# The layer itself and its owned field remain strongly typed.

static func country_border_layer(host) -> Node2D:

	return host._border_layer

## 视野迷雾层。迷雾值本身走 enum_lut.a，本层只负责画云。

static func fog_of_war_layer(host) -> FogOfWarLayer:

	return host._fog_layer

## 同时开关迷雾层与主地形的迷雾响应。fog 关时主地形完全恢复改造前的行为
## （灰化与早退都是纯 uniform 分支，关掉即零成本）。
## early_out 是可开关的性能实验：净收益取决于厚云是否真的比被跳过的地形便宜，
## 必须靠 headless perf A/B 决定，默认关。它还要求迷雾层在未探索处输出常量色，
## 因此只有迷雾最低档才真正放行（见 _apply_fog_early_out）。

static func set_fog_of_war_enabled(host, enabled: bool, early_out: bool = false) -> void:

	enabled = enabled and not SessionDiagnostics.isolate_environment()
	host._fog_enabled = enabled
	host._shader_state.fog_early_out = early_out
	if host._fog_layer != null:
		host._fog_layer.set_enabled(enabled)
	_push_fog_uniforms(host, )


static func is_fog_of_war_enabled(host) -> bool:

	return host._fog_enabled


static func _push_fog_uniforms(host) -> void:

	# 天气屏蔽与主地形灰化共用同一张 enum_lut，只是消费点不同。
	if host._weather_layer != null:
		host._weather_layer.set_fog_mask(
			host._fog_enabled, host._world.enum_lut_tex if host._world != null else null)
	if host._shader_mat == null:
		return
	host._push_world_uniform("fog_gray_enabled", host._fog_enabled)
	host._push_world_uniform("fog_early_out_enabled", _effective_fog_early_out(host, ))
	host._push_world_uniform("fog_unexplored_color", FogOfWarLayer.UNEXPLORED_COLOR)
	# [web-water-pass] 水面 pass 共用同一份迷雾开关。放在这里而不是 _apply_uniforms
	# 里，是因为迷雾状态会在运行期翻转（_apply_fog_early_out / set_fog_enabled），
	# 而这两个入口都已经汇到本函数。
	host._push_water_fog_uniforms()


## 早退要求迷雾层在未探索处画的是一个常量色 —— 地形被完全盖住，跳过才不可见。
## 迷雾一旦上体积云光照（q1+），颜色随位置/时间变化，早退分支那块常量色会露成
## 死斑。所以请求的 early_out 还要与迷雾层的实际档位取与。

static func _effective_fog_early_out(host) -> bool:

	if not (host._fog_enabled and host._shader_state.fog_early_out):
		return false
	return host._fog_layer != null and host._fog_layer.supports_terrain_early_out()


static func _apply_fog_early_out(host) -> void:

	if host._shader_mat != null:
		host._push_world_uniform("fog_early_out_enabled", _effective_fog_early_out(host, ))
	# [web-water-pass] 这个开关单独翻转的路径（set_mobile_quality_tier / 迷雾层档位
	# 变化）不走 _push_fog_uniforms，漏推会让水面 pass 在未探索区域继续画水 ——
	# 那一块本该由 pass 1 的 fog_unexplored_color 独占。
	host._push_water_fog_uniforms()

static func set_season_phase(host, phase: float) -> void:
	SceneLighting.set_season_phase(host, phase)


static func set_climate_anomaly(host, v: float) -> void:
	SceneLighting.set_climate_anomaly(host, v)


static func set_day_phase(host, v: float) -> void:
	SceneLighting.set_day_phase(host, v)


static func set_tod_debug_sun_position(host, enabled: bool, uv: Vector2) -> void:
	SceneLighting.set_tod_debug_sun_position(host, enabled, uv)


static func set_tod_debug_sun_height_scale(host, v: float) -> void:
	SceneLighting.set_tod_debug_sun_height_scale(host, v)


# ─── 任务 1：视觉总开关 setter ─────────────────────────────────────────
#   2) 把对应 uniform 推到 shader（名字与后续任务 shader 分支匹配）；

static func set_visual_quality(host, q: int) -> void:

	var was_cloud_direct = host._cloud_shadow_direct_active()
	var was_web_pc_high = host._web_pc_high_active()
	# URL 限制高档程序时，精简陆地仍需按画质更新地平线。
	var horizon_changed: bool = OS.has_feature("web") and host._world_map_web_min_active() \
		and (host.visual_quality >= 2) != (q >= 2)
	var old_sky_quality_prefix = host._desktop_sky_quality_prefix()
	var upgrading: bool = q > host.visual_quality
	host.visual_quality = clampi(q, 0, 2)
	var material_loaded: bool = host.RendererMaterialPublish.ensure_terrain_materials(host, upgrading)
	var sky_variant_changed = old_sky_quality_prefix != host._desktop_sky_quality_prefix()
	if (was_cloud_direct != host._cloud_shadow_direct_active() \
			or was_web_pc_high != host._web_pc_high_active() or horizon_changed or sky_variant_changed) \
			and host._shader_mat != null:
		_load_shader(host, )
		if host._world != null and host._map != null:
			host._apply_uniforms()
	elif material_loaded and host._shader_mat != null and host._map != null:
		host._apply_uniforms()
	host._push_water_lighting_uniforms()
	if host._resource_visual_layer != null:
		host._resource_visual_layer.set_quality(host.visual_quality,
			host._mobile_quality_tier_from_define(host._mobile_quality_tier_define) if not host._mobile_quality_tier_define.is_empty() else -1)
	if host._shader_mat != null:
		host._push_world_uniform("visual_quality", host.visual_quality)
	if host._weather_layer != null:
		host._weather_layer.set_visual_quality(host.visual_quality)
	# web：切画质立即应用天气层画质门（低/中 → 不画；高 → 画）。
	host._apply_weather_layer_render_gate()
	if host._fog_layer != null:
		host._fog_layer.set_visual_quality(host.visual_quality)
		_apply_fog_early_out(host, )
	if host._building_visual_layer != null:
		host._building_visual_layer.set_visual_quality(host.visual_quality)
	if host._grass_compute_layer != null:
		host._grass_compute_layer.set_visual_quality(host.visual_quality)
	if host._grass_tuft_layer != null and is_instance_valid(host._grass_tuft_layer):
		host._grass_tuft_layer.set_visual_quality(host.visual_quality)
	host._for_each_vegetation_layer(func(layer: ShrubLayer) -> void:
		layer.set_visual_quality(host.visual_quality)
	)
	if host._detail_family_layer != null and is_instance_valid(host._detail_family_layer) and host._map != null:
		host._detail_family_layer.configure(host._detail_layers, host.detail_scatter_family_renderer_enabled)
		if host.detail_scatter_family_renderer_enabled and host._camera_view_initialized:
			host._queue_missing_prefetch_detail_chunks()
			host._reactivate_deferred_detail_chunks()
	# 画质切换沿用运行期分层下发，避免设置变化再次制造全层同步尖峰。
	host._mark_detail_budget_total_dirty()
	host._apply_detail_global_budget()
	host._configure_world_lighting_field()
	host._push_world_lighting_field_inputs()
	host._configure_cloud_shadow_field()
	host._push_cloud_shadow_material_inputs()


static func set_terrain_materials_enabled(host, enabled: bool) -> void:
	# Keep this command valid even while the renderer settings script is being
	# reloaded. The material resource is the authoritative source for this
	# toggle, and the live shader receives the update through the sync hub.
	MaterialSyncHub.push_param(&"world_map", &"terrain_materials_enabled", enabled)
	if host.has_method("_push_world_uniform"):
		host._push_world_uniform("terrain_materials_enabled", enabled)


## [pixel-scale-detail 2026-11-03] 一个物理像素覆盖的世界单位数（含 content_scale）。
## 与 shader 里 `fwidth(wp)` 同量纲：1/pixel_world_size = 世界单位在屏幕上的像素数。
## 移动端 content_scale_mode=CANVAS_ITEMS 时 canvas_scale ≈1.375，只拿 camera_zoom 会
## 把"纹素占几像素"低估 37%，近景细节门控全部提前关闭。
