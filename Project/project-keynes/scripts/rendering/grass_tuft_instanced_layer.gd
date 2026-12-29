class_name GrassTuftInstancedLayer
extends Node2D

## Top-down 360-degree stylized GPU-instanced grass tuft renderer.
##
## Architecture:
## - Single camera-windowed MultiMeshInstance2D with 2x discrete Clipmap world grid anchoring.
## - World-space integer wrap continuity (wrap_period_x is an exact multiple of 2 * near_step).
## - MultiMeshInstance2D.position tracks cam_rect.center + generous custom_aabb (prevents 2D culling).
## - Zero per-day CPU climate loops: samples HexRenderer's dyn_lut / enum_lut / bounce_lut via
##   baked RG8 grass_cell_id_tex, synchronized on daily LUT rebind by renderer_material_publish.gd.
## - Independent from legacy GrassComputeLayer's RenderingDevice gate; supports desktop & mobile tiers.

const GRASS_SHADER_PATH := "res://shaders/grass_tuft_instanced.gdshader"
const DEFAULT_PROFILE_PATH := "res://data/visual/grass_tuft_default.tres"
const DEFAULT_ATLAS_PATH := "res://assets/textures/vegetation/grass_tuft_packed_atlas.png"
const FALLBACK_COLOR_ATLAS_PATH := "res://assets/textures/vegetation/grass_tuft_atlas.png"
const GrassVisualProfileScript = preload("res://scripts/data/grass_visual_profile.gd")

const MESH_MODE_RADIAL_9 := 0
const MESH_MODE_RADIAL_7 := 1
const MESH_MODE_QUAD_4 := 2

const SETTLEMENT_BUILDING_SPREAD_MIN := 0.28
const SETTLEMENT_BUILDING_SPREAD_MAX := 0.50
const SETTLEMENT_BUILDING_SCALE_MIN := 0.72
const SETTLEMENT_BUILDING_SCALE_MAX := 1.06
const SETTLEMENT_OUTER_RING_FACTOR := 1.12
const SETTLEMENT_ART_HALF_WIDTH := 0.22
const SETTLEMENT_BUILDING_VISUAL_SCALE := 0.85
const SETTLEMENT_EDGE_FEATHER_HEX := 0.16

@export var profile: Resource = null
@export var custom_tuft_atlas: Texture2D = null:
	set(value):
		custom_tuft_atlas = value
		_apply_tuft_atlas()

static var _cached_procedural_atlas: ImageTexture = null
static var _cached_default_file_atlas: Texture2D = null

var _mmi: MultiMeshInstance2D = null
var _mm: MultiMesh = null
var _mat: ShaderMaterial = null
var _built_grid: Vector2i = Vector2i.ZERO
var _built_mesh_mode: int = -1

var _map_ref: MapData = null
var _world_ref: WorldData = null
var _world_ready: bool = false
var _world_bounds: Rect2 = Rect2()
var _wrap_period_x: float = 0.0
var _hex_size: float = 22.0

# Static baked mask (RGBA8) & cell_id (RG8) textures
var _field_w: int = 0
var _field_h: int = 0
var _static_mask_img: Image = null
var _static_mask_tex: ImageTexture = null
var _base_static_mask := PackedByteArray()
var _cell_id_tex: ImageTexture = null
var _settlement_buckets: PackedByteArray = PackedByteArray()

# Wrap-aligned 2x Clipmap step cache
var _near_step_world: float = 2.85
var _mid_step_world: float = 5.70
var _near_period_cells: int = 0
var _mid_period_cells: int = 0

# Quality & device tier state
var _visual_quality: int = 2
var _mobile_quality_tier: int = 0
var _is_mobile_platform: bool = false
var _active_tier_enabled: bool = true
var _active_grid: Vector2i = Vector2i(200, 136)
var _active_mesh_mode: int = MESH_MODE_RADIAL_9
var _active_dual_wave: bool = true

# Camera state
var _camera_rect: Rect2 = Rect2()
var _camera_zoom: float = 1.0
var _camera_initialized: bool = false
var _last_zoom_fade: float = 0.0
var _last_step_world: float = 2.85

# Shared simulation & lighting sources mirrored from HexRenderer
var _surface_wind_source: Object = null
var _dyn_lut_tex: Texture2D = null
var _enum_lut_tex: Texture2D = null
var _bounce_lut_tex: Texture2D = null
var _lut_dims: Vector2 = Vector2.ONE
var _world_lighting_tex: Texture2D = null
var _world_lighting_bound: bool = false
var _world_lighting_radiance_scale: float = 2.0
var _cloud_shadow_tex: Texture2D = null
var _cloud_shadow_bound: bool = false
var _cloud_shadow_strength: float = 0.48
var _cloud_shadow_wrap_origin_uv: float = 0.0
var _cloud_shadow_wrap_period_uv: float = 0.0
var _tod_sun_dir: Vector3 = Vector3(0.45, -0.35, 0.82)
var _tod_exposure: float = 1.0
var _smooth_wind_time: float = 0.0

# F9 Live TA Tuner UI
var _tuner_layer: CanvasLayer = null
var _tuner_panel: PanelContainer = null
var _tuner_status_label: Label = null
var _tuner_controls: Dictionary = {}
var _tuner_syncing: bool = false
var _tuner_dragging: bool = false
var _tuner_drag_offset: Vector2 = Vector2.ZERO


func _ready() -> void:
	z_as_relative = false
	z_index = 0
	visible = false
	_is_mobile_platform = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	_ensure_profile()
	_ensure_multimesh()
	_resolve_quality_budget()
	set_process_unhandled_key_input(true)


func _exit_tree() -> void:
	if _tuner_layer != null and is_instance_valid(_tuner_layer):
		_tuner_layer.queue_free()
	_tuner_layer = null
	_tuner_panel = null
	_tuner_status_label = null


func _unhandled_key_input(event: InputEvent) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9:
			_toggle_tuner_panel()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _ensure_profile() -> GrassVisualProfileScript:
	if profile != null and profile is GrassVisualProfileScript:
		return profile
	if ResourceLoader.exists(DEFAULT_PROFILE_PATH):
		var loaded := load(DEFAULT_PROFILE_PATH)
		if loaded is GrassVisualProfileScript:
			profile = loaded.duplicate()
			return profile
	profile = GrassVisualProfileScript.new()
	return profile


func _ensure_multimesh() -> void:
	if _mmi != null:
		return
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_2D
	_mm.use_custom_data = true

	_mat = ShaderMaterial.new()
	var sh := load(GRASS_SHADER_PATH) as Shader
	if sh != null:
		_mat.shader = sh
	MaterialSyncHub.register_runtime_material(&"grass_tuft", _mat)

	_mmi = MultiMeshInstance2D.new()
	_mmi.name = &"GrassTuftMultiMesh"
	_mmi.multimesh = _mm
	_mmi.material = _mat
	add_child(_mmi)
	_apply_tuft_atlas()
	_push_profile_uniforms()


func _apply_tuft_atlas() -> void:
	if _mat == null:
		return
	var p := _ensure_profile()
	var tex: Texture2D = custom_tuft_atlas
	if tex == null and p.custom_tuft_atlas != null:
		tex = p.custom_tuft_atlas
	if tex == null:
		tex = _load_default_file_atlas()
	if tex == null:
		if _cached_procedural_atlas == null:
			_cached_procedural_atlas = generate_default_tuft_atlas(256, 128)
		tex = _cached_procedural_atlas
	_mat.set_shader_parameter("grass_tuft_atlas", tex)


static func _load_default_file_atlas() -> Texture2D:
	if _cached_default_file_atlas != null:
		return _cached_default_file_atlas
	for path in [DEFAULT_ATLAS_PATH, FALLBACK_COLOR_ATLAS_PATH]:
		if ResourceLoader.exists(path):
			var loaded := load(path)
			if loaded is Texture2D:
				_cached_default_file_atlas = loaded
				return _cached_default_file_atlas
		var abs_path := ProjectSettings.globalize_path(path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				_cached_default_file_atlas = ImageTexture.create_from_image(img)
				return _cached_default_file_atlas
	return null


func set_visual_quality(q: int) -> void:
	_visual_quality = clampi(q, 0, 2)
	_resolve_quality_budget()
	_refresh_visibility()


func set_mobile_quality_tier(tier_define: String) -> void:
	match tier_define:
		"MOBILE_QUALITY_HIGH":
			_mobile_quality_tier = 2
		"MOBILE_QUALITY_MID", "MOBILE_QUALITY_MEDIUM":
			_mobile_quality_tier = 1
		_:
			_mobile_quality_tier = 0
	_resolve_quality_budget()
	_refresh_visibility()


func set_surface_wind_source(source: Object) -> void:
	_surface_wind_source = source


func set_daylight_parameters(params: Dictionary) -> void:
	if params.has("tod_sun_dir") and params["tod_sun_dir"] is Vector3:
		_tod_sun_dir = params["tod_sun_dir"]
	if params.has("tod_exposure") and (params["tod_exposure"] is float or params["tod_exposure"] is int):
		_tod_exposure = maxf(float(params["tod_exposure"]), 0.05)


func sync_shared_textures_from_terrain_material(terrain_mat: ShaderMaterial) -> void:
	if terrain_mat == null:
		return
	_ensure_multimesh()
	var wl_tex = terrain_mat.get_shader_parameter("world_lighting_tex")
	var wl_bound = terrain_mat.get_shader_parameter("world_lighting_tex_bound")
	var wl_scale = terrain_mat.get_shader_parameter("world_lighting_radiance_scale")
	_world_lighting_tex = wl_tex if wl_tex is Texture2D else null
	_world_lighting_bound = (wl_bound is bool and wl_bound) and _world_lighting_tex != null
	if wl_scale is float or wl_scale is int:
		_world_lighting_radiance_scale = float(wl_scale)

	var cs_tex = terrain_mat.get_shader_parameter("cloud_shadow_tex")
	var cs_bound = terrain_mat.get_shader_parameter("cloud_shadow_field_bound")
	var cs_str = terrain_mat.get_shader_parameter("cloud_shadow_strength")
	var cs_org = terrain_mat.get_shader_parameter("cloud_shadow_wrap_origin_uv")
	var cs_per = terrain_mat.get_shader_parameter("cloud_shadow_wrap_period_uv")
	_cloud_shadow_tex = cs_tex if cs_tex is Texture2D else null
	_cloud_shadow_bound = (cs_bound is bool and cs_bound) and _cloud_shadow_tex != null
	if cs_str is float or cs_str is int:
		_cloud_shadow_strength = float(cs_str)
	if cs_org is float or cs_org is int:
		_cloud_shadow_wrap_origin_uv = float(cs_org)
	if cs_per is float or cs_per is int:
		_cloud_shadow_wrap_period_uv = float(cs_per)

	var dyn_t = terrain_mat.get_shader_parameter("dyn_lut")
	var enum_t = terrain_mat.get_shader_parameter("enum_lut")
	var bounce_t = terrain_mat.get_shader_parameter("bounce_lut")
	var ldims = terrain_mat.get_shader_parameter("lut_dims")
	if dyn_t is Texture2D:
		_dyn_lut_tex = dyn_t
	if enum_t is Texture2D:
		_enum_lut_tex = enum_t
	if bounce_t is Texture2D:
		_bounce_lut_tex = bounce_t
	if ldims is Vector2 and ldims.x > 0.0 and ldims.y > 0.0:
		_lut_dims = ldims
	_push_shared_texture_uniforms()


func sync_cell_lut_dims(dims: Vector2i) -> void:
	if dims.x <= 0 or dims.y <= 0:
		return
	_lut_dims = Vector2(float(dims.x), float(dims.y))
	if _mat != null:
		_mat.set_shader_parameter("lut_dims", _lut_dims)


func _push_shared_texture_uniforms() -> void:
	if _mat == null:
		return
	var luts_ok := _dyn_lut_tex != null and _enum_lut_tex != null and _lut_dims.x > 1.0
	if _dyn_lut_tex != null:
		_mat.set_shader_parameter("dyn_lut", _dyn_lut_tex)
	if _enum_lut_tex != null:
		_mat.set_shader_parameter("enum_lut", _enum_lut_tex)
	if _bounce_lut_tex != null:
		_mat.set_shader_parameter("bounce_lut", _bounce_lut_tex)
	_mat.set_shader_parameter("lut_dims", _lut_dims)
	_mat.set_shader_parameter("cell_luts_bound", luts_ok)
	_mat.set_shader_parameter("bounce_lut_bound", _bounce_lut_tex != null and _lut_dims.x > 1.0)
	if _world_lighting_bound and _world_lighting_tex != null:
		_mat.set_shader_parameter("world_lighting_tex", _world_lighting_tex)
	if _cloud_shadow_bound and _cloud_shadow_tex != null:
		_mat.set_shader_parameter("cloud_shadow_tex", _cloud_shadow_tex)


func _resolve_quality_budget() -> void:
	var p := _ensure_profile()
	if not p.enabled or DisplayServer.get_name() == "headless":
		_active_tier_enabled = false
		return

	if _is_mobile_platform or DCFeatureFlags.is_limited_render_platform():
		if _mobile_quality_tier < maxi(p.min_mobile_quality, 2):
			_active_tier_enabled = false
			return
		_active_tier_enabled = true
		_active_grid = Vector2i(maxi(p.mobile_high_grid.x, 32), maxi(p.mobile_high_grid.y, 24))
		_active_mesh_mode = MESH_MODE_QUAD_4
		_active_dual_wave = false
	else:
		if _visual_quality < p.min_desktop_quality:
			_active_tier_enabled = false
			return
		_active_tier_enabled = true
		if _visual_quality >= 2:
			_active_grid = Vector2i(maxi(p.desktop_high_grid.x, 48), maxi(p.desktop_high_grid.y, 32))
			_active_mesh_mode = clampi(p.desktop_high_mesh_mode, MESH_MODE_RADIAL_9, MESH_MODE_QUAD_4)
			_active_dual_wave = true
		else:
			_active_grid = Vector2i(maxi(p.desktop_medium_grid.x, 48), maxi(p.desktop_medium_grid.y, 32))
			_active_mesh_mode = MESH_MODE_QUAD_4
			_active_dual_wave = false

	_rebuild_pool_if_needed()


func _rebuild_pool_if_needed() -> void:
	_ensure_multimesh()
	if _mm == null or _mmi == null:
		return
	if _built_mesh_mode != _active_mesh_mode:
		_built_mesh_mode = _active_mesh_mode
		match _active_mesh_mode:
			MESH_MODE_RADIAL_9:
				_mm.mesh = build_radial_fan_mesh(8)
			MESH_MODE_RADIAL_7:
				_mm.mesh = build_radial_fan_mesh(6)
			_:
				_mm.mesh = build_quad_mesh()

	if _built_grid != _active_grid:
		_built_grid = _active_grid
		var cols := _active_grid.x
		var rows := _active_grid.y
		var total := cols * rows
		_mm.instance_count = total
		# Strict north-to-south (iy outer, ix inner) write order gives free hardware Y-sort.
		var idx := 0
		for iy in range(rows):
			var fy := float(iy)
			for ix in range(cols):
				_mm.set_instance_transform_2d(idx, Transform2D.IDENTITY)
				_mm.set_instance_custom_data(idx, Color(float(ix), fy, 0.0, 1.0))
				idx += 1

	# Generous local AABB around node_origin_world (= cam_rect.center) so Godot 2D culling never drops the pool.
	_mm.custom_aabb = AABB(Vector3(-8192.0, -8192.0, -16.0), Vector3(16384.0, 16384.0, 32.0))
	if _mat != null:
		_mat.set_shader_parameter("mesh_mode", _active_mesh_mode)
		_mat.set_shader_parameter("wind_dual_wave", _active_dual_wave)


func clear_world() -> void:
	_world_ready = false
	_map_ref = null
	_world_ref = null
	_field_w = 0
	_field_h = 0
	_static_mask_img = null
	_static_mask_tex = null
	_base_static_mask = PackedByteArray()
	_cell_id_tex = null
	_settlement_buckets = PackedByteArray()
	visible = false


func configure_world(map: MapData, world: WorldData, hex_size_value: float, wrap_period: float = 0.0) -> void:
	if map == null or world == null or map.cell_count() <= 0:
		clear_world()
		return
	_ensure_profile()
	_ensure_multimesh()
	_map_ref = map
	_world_ref = world
	_hex_size = maxf(hex_size_value, 4.0)
	_world_bounds = world.world_bounds
	_wrap_period_x = maxf(wrap_period, 0.0)

	_recompute_wrap_steps()
	_bake_static_world_textures(map, world)
	if _world_ref.lut_dims.x > 0 and _world_ref.lut_dims.y > 0:
		_lut_dims = Vector2(float(_world_ref.lut_dims.x), float(_world_ref.lut_dims.y))
	if _world_ref.dyn_lut_tex != null:
		_dyn_lut_tex = _world_ref.dyn_lut_tex
	if _world_ref.enum_lut_tex != null:
		_enum_lut_tex = _world_ref.enum_lut_tex
	if _world_ref.bounce_lut_tex != null:
		_bounce_lut_tex = _world_ref.bounce_lut_tex

	_world_ready = _static_mask_tex != null and _cell_id_tex != null
	if _world_ready and not _settlement_buckets.is_empty():
		_apply_settlement_mask()
	if _mat != null and _world_ready:
		_mat.set_shader_parameter("grass_static_mask_tex", _static_mask_tex)
		_mat.set_shader_parameter("grass_cell_id_tex", _cell_id_tex)
		_mat.set_shader_parameter("world_rect", Vector4(
			_world_bounds.position.x, _world_bounds.position.y,
			_world_bounds.size.x, _world_bounds.size.y))
		_mat.set_shader_parameter("wrap_origin_x", _world_bounds.position.x)
		_mat.set_shader_parameter("wrap_period_x", _wrap_period_x)
	_push_shared_texture_uniforms()
	_push_profile_uniforms()
	_resolve_quality_budget()
	_refresh_visibility()


func _recompute_wrap_steps() -> void:
	var p := _ensure_profile()
	var step_cfg := resolve_wrap_aligned_step(p.target_near_grid_step, _wrap_period_x)
	_near_step_world = float(step_cfg["near_step"])
	_mid_step_world = float(step_cfg["mid_step"])
	_near_period_cells = int(step_cfg["near_period_cells"])
	_mid_period_cells = int(step_cfg["mid_period_cells"])


func set_camera_view(world_rect: Rect2, _center: Vector2, zoom_value: float) -> void:
	_camera_rect = world_rect
	_camera_zoom = maxf(zoom_value, 0.01)
	_camera_initialized = world_rect.has_area()
	_refresh_visibility()


func _refresh_visibility() -> void:
	var p := _ensure_profile()
	var zoom_fade := 0.0
	if _camera_initialized and _world_ready and _active_tier_enabled and p.enabled:
		var span := maxf(p.zoom_fade_full - p.zoom_fade_start, 0.05)
		zoom_fade = clampf((_camera_zoom - p.zoom_fade_start) / span, 0.0, 1.0)
	_last_zoom_fade = zoom_fade
	visible = zoom_fade > 0.005


func _process(delta: float) -> void:
	_update_tuner_status()
	if not visible or not _world_ready or _mmi == null or _mat == null:
		return
	var p := _ensure_profile()
	_smooth_wind_time += clampf(delta, 0.0, 0.05)

	# Compute exact live world-space camera rect directly from canvas transform (zero panning lag)
	var live_rect := _camera_rect
	var vp := get_viewport()
	if vp != null:
		var vp_rect := vp.get_visible_rect()
		if vp_rect.size.x >= 16.0 and vp_rect.size.y >= 16.0:
			var inv_xform := (vp.get_canvas_transform() * get_global_transform()).affine_inverse()
			var p0 := inv_xform * vp_rect.position
			var p1 := inv_xform * (vp_rect.position + vp_rect.size)
			var r := Rect2(
				Vector2(minf(p0.x, p1.x), minf(p0.y, p1.y)),
				Vector2(absf(p1.x - p0.x), absf(p1.y - p0.y))
			)
			if r.size.x > 0.01 and r.size.y > 0.01:
				live_rect = r

	if not live_rect.has_area():
		return

	# Resolve 2x discrete Clipmap step & smooth odd-slot fade
	var clip := resolve_clipmap_state(
		_camera_zoom, live_rect.size, _active_grid,
		_near_step_world, _mid_step_world,
		_near_period_cells, _mid_period_cells,
		p.clipmap_near_zoom_start, p.clipmap_near_zoom_full
	)
	var step_w := float(clip["step_world"])
	var period_cells := int(clip["period_cells"])
	var odd_fade := float(clip["odd_fade"])
	_last_step_world = step_w

	# Center the MultiMeshInstance2D on camera center to guarantee 2D frustum visibility
	var cam_center := live_rect.get_center()
	_mmi.position = cam_center

	# Snap world grid origin so the pool spans symmetrically around cam_center
	var half_span := Vector2(float(_active_grid.x), float(_active_grid.y)) * (step_w * 0.5)
	var min_world := cam_center - half_span
	var origin_i := Vector2i(
		int(floor(min_world.x / step_w)),
		int(floor(min_world.y / step_w))
	)
	# Keep Clipmap parity aligned to even cells so odd-slot fade never flips parity while panning
	origin_i.x -= (origin_i.x & 1)
	origin_i.y -= (origin_i.y & 1)

	# Snapshot live SurfaceWind field
	var wind_tex: Texture2D = null
	var wind_bound := false
	var wind_domain := Vector4(0.0, 0.0, 1.0, 1.0)
	var wind_phase := 0.0
	var wind_time := _smooth_wind_time
	if _surface_wind_source != null and bool(_surface_wind_source.get("_native_configured")) \
			and int(_surface_wind_source.get("_step_count")) > 0:
		var wtex = _surface_wind_source.get("_texture")
		if wtex is Texture2D:
			wind_tex = wtex
			wind_bound = true
			var dom = _surface_wind_source.get("_domain")
			if dom is Rect2 and dom.size.x > 0.001 and dom.size.y > 0.001:
				wind_domain = Vector4(dom.position.x, dom.position.y, 1.0 / dom.size.x, 1.0 / dom.size.y)
			wind_phase = clampf(float(_surface_wind_source.get("_phase")), 0.0, 1.0)
			wind_time = float(_surface_wind_source.get("_visual_time"))

	_mat.set_shader_parameter("node_origin_world", cam_center)
	_mat.set_shader_parameter("cam_view_rect", Vector4(
		live_rect.position.x, live_rect.position.y,
		1.0 / maxf(live_rect.size.x, 0.001), 1.0 / maxf(live_rect.size.y, 0.001)))
	_mat.set_shader_parameter("snapped_cell_origin", origin_i)
	_mat.set_shader_parameter("grid_step_world", step_w)
	_mat.set_shader_parameter("wrap_period_cells", period_cells)
	_mat.set_shader_parameter("clipmap_odd_fade", odd_fade)
	_mat.set_shader_parameter("zoom_fade", _last_zoom_fade)
	_mat.set_shader_parameter("wind_domain", wind_domain)
	_mat.set_shader_parameter("wind_state", Vector4(1.0 if wind_bound else 0.0, wind_phase, wind_time, 1.0))
	if wind_bound and wind_tex != null:
		_mat.set_shader_parameter("surface_wind_tex", wind_tex)
	_mat.set_shader_parameter("light_cfg", Vector4(
		1.0 if _world_lighting_bound else 0.0,
		_world_lighting_radiance_scale,
		_tod_exposure,
		p.shadow_color_floor))
	_mat.set_shader_parameter("cloud_cfg", Vector4(
		1.0 if _cloud_shadow_bound else 0.0,
		_cloud_shadow_strength,
		_cloud_shadow_wrap_origin_uv,
		_cloud_shadow_wrap_period_uv))
	_mat.set_shader_parameter("tod_sun_dir", _tod_sun_dir)


func _push_profile_uniforms() -> void:
	if _mat == null:
		return
	var p := _ensure_profile()
	_mat.set_shader_parameter("atlas_color_mode", p.atlas_color_mode)
	_mat.set_shader_parameter("ground_match_strength", p.ground_match_strength)
	_mat.set_shader_parameter("blade_relief_contrast", p.blade_relief_contrast)
	_mat.set_shader_parameter("color_tint_strength", p.color_tint_strength)
	_mat.set_shader_parameter("base_tuft_radius_world", p.base_tuft_radius_world)
	_mat.set_shader_parameter("density_scale", p.density_scale)
	_mat.set_shader_parameter("accent_tuft_chance", p.accent_tuft_chance)
	_mat.set_shader_parameter("alpha_scissor_mode", p.alpha_scissor_mode)
	_mat.set_shader_parameter("edge_softness", p.edge_softness)
	_mat.set_shader_parameter("root_blend_start", p.root_blend_start)
	_mat.set_shader_parameter("root_blend_end", p.root_blend_end)
	_mat.set_shader_parameter("cool_meadow_tint", Vector3(p.cool_meadow_tint.r, p.cool_meadow_tint.g, p.cool_meadow_tint.b))
	_mat.set_shader_parameter("mid_meadow_tint", Vector3(p.mid_meadow_tint.r, p.mid_meadow_tint.g, p.mid_meadow_tint.b))
	_mat.set_shader_parameter("warm_meadow_tint", Vector3(p.warm_meadow_tint.r, p.warm_meadow_tint.g, p.warm_meadow_tint.b))
	_mat.set_shader_parameter("patch_macro_freq", p.patch_macro_freq)
	_mat.set_shader_parameter("patch_toon_sharpness", p.patch_toon_sharpness)
	_mat.set_shader_parameter("sub_leaf_variation", p.sub_leaf_variation)
	_mat.set_shader_parameter("ao_strength", p.ao_strength)
	_mat.set_shader_parameter("ao_cool_hue_shift", Vector3(p.ao_cool_hue_shift.r, p.ao_cool_hue_shift.g, p.ao_cool_hue_shift.b))
	_mat.set_shader_parameter("wind_sheen_strength", p.wind_sheen_strength)
	_mat.set_shader_parameter("terrain_slope_shade_strength", p.terrain_slope_shade_strength)
	_mat.set_shader_parameter("fog_gray_strength", p.fog_gray_strength)
	_mat.set_shader_parameter("wind_bend_world", p.wind_bend_world)
	_mat.set_shader_parameter("wind_stretch_gain", p.wind_stretch_gain)
	_mat.set_shader_parameter("wind_compress_gain", p.wind_compress_gain)
	_mat.set_shader_parameter("wind_wave_freq", p.wind_wave_freq)
	_mat.set_shader_parameter("wind_wave_speed", p.wind_wave_speed)
	_mat.set_shader_parameter("sway_amp_world", p.sway_amp_world)
	_mat.set_shader_parameter("wind_stepped_fps", p.wind_stepped_fps)
	_mat.set_shader_parameter("snow_hide_start", p.snow_hide_start)
	_mat.set_shader_parameter("snow_hide_full", p.snow_hide_full)
	_mat.set_shader_parameter("dry_golden_strength", p.dry_golden_strength)
	_mat.set_shader_parameter("vitality_dead_threshold", p.vitality_dead_threshold)
	_mat.set_shader_parameter("vitality_healthy_threshold", p.vitality_healthy_threshold)
	_mat.set_shader_parameter("vitality_density_power", p.vitality_density_power)
	var studio_source := MaterialSyncHub.load_source_material(&"grass_tuft")
	if studio_source != null:
		MaterialSyncHub.apply_source_to_runtime(studio_source, _mat, &"grass_tuft")


func _bake_static_world_textures(map: MapData, world: WorldData) -> void:
	var hm_size: Vector2i = world.hm_size
	if hm_size.x > 0 and hm_size.y > 0:
		var scale_down := maxf(float(hm_size.x) / 1024.0, float(hm_size.y) / 640.0)
		if scale_down > 1.0:
			_field_w = clampi(int(round(float(hm_size.x) / scale_down)), 384, 1024)
			_field_h = clampi(int(round(float(hm_size.y) / scale_down)), 240, 640)
		else:
			_field_w = clampi(hm_size.x, 256, 1024)
			_field_h = clampi(hm_size.y, 160, 640)
	else:
		_field_w = clampi(map.width * 8, 256, 1024)
		_field_h = clampi(map.height * 8, 160, 640)

	var total := _field_w * _field_h
	var mask_bytes := PackedByteArray()
	mask_bytes.resize(total * 4)
	var cid_bytes := PackedByteArray()
	cid_bytes.resize(total * 2)
	cid_bytes.fill(255) # 0xFFFF = invalid cell

	var bounds := world.world_bounds
	var count := map.cell_count()
	var terr_arr := map.terrain_arr
	var hbuf: PackedFloat32Array = world.height_buffer
	var fbuf: PackedFloat32Array = world.flow_buffer
	var has_hm := hm_size.x > 0 and hm_size.y > 0 and hbuf.size() >= hm_size.x * hm_size.y
	var has_flow := hm_size.x > 0 and hm_size.y > 0 and fbuf.size() >= hm_size.x * hm_size.y
	var sea_level: float = world.sea_level
	var hm_w := hm_size.x
	var hm_h := hm_size.y

	var pslots: PackedInt32Array = world.compact_pixel_slots()
	var pcells: Array = world.compact_pixel_cells()
	var has_slots := has_hm and pslots.size() >= hm_size.x * hm_size.y and not pcells.is_empty()

	var dx_world := maxf(bounds.size.x / float(maxi(hm_w, 1)), 0.1)
	var dy_world := maxf(bounds.size.y / float(maxi(hm_h, 1)), 0.1)
	var h_scale := 2.60 * _hex_size
	var inv_2dx := h_scale / (2.0 * dx_world)
	var inv_2dy := h_scale / (2.0 * dy_world)

	for py in range(_field_h):
		var v := (float(py) + 0.5) / float(_field_h)
		var wy := bounds.position.y + v * bounds.size.y
		var hy := clampi(int(floor(v * float(hm_h))), 0, maxi(hm_h - 1, 0))
		var hy_u := maxi(hy - 1, 0)
		var hy_d := mini(hy + 1, maxi(hm_h - 1, 0))
		var row_off := py * _field_w
		for px in range(_field_w):
			var u := (float(px) + 0.5) / float(_field_w)
			var wx := bounds.position.x + u * bounds.size.x
			var p_idx := row_off + px
			var mo := p_idx * 4
			var hx := clampi(int(floor(u * float(hm_w))), 0, maxi(hm_w - 1, 0))

			# Compute static terrain slope normal XY into BA channels
			var nx := 0.0
			var ny := 0.0
			if has_hm:
				var hx_l := (hx - 1 + hm_w) % hm_w
				var hx_r := (hx + 1) % hm_w
				var sx := (hbuf[hy * hm_w + hx_r] - hbuf[hy * hm_w + hx_l]) * inv_2dx
				var sy := (hbuf[hy_d * hm_w + hx] - hbuf[hy_u * hm_w + hx]) * inv_2dy
				var inv_len := 1.0 / sqrt(sx * sx + sy * sy + 1.0)
				nx = -sx * inv_len
				ny = -sy * inv_len
			mask_bytes[mo + 2] = clampi(int(round((nx * 0.5 + 0.5) * 255.0)), 0, 255)
			mask_bytes[mo + 3] = clampi(int(round((ny * 0.5 + 0.5) * 255.0)), 0, 255)

			# Resolve warped cell index
			var cell := -1
			if has_slots:
				var slot := pslots[hy * hm_w + hx]
				if slot >= 0 and slot < pcells.size():
					var c_obj = pcells[slot]
					if c_obj != null:
						cell = int(c_obj.index)
			if cell < 0:
				var cube := HexUtils.world_to_wrapped_cube(Vector2(wx, wy), _hex_size, map.width, map.height)
				if cube.x != 2147483647:
					var off := HexUtils.cube_to_offset(cube.x, cube.y)
					cell = off.y * map.width + off.x

			if cell < 0 or cell >= count or map.is_water_arr[cell] != 0:
				continue

			var suit := _biome_grass_suitability(int(terr_arr[cell]))
			if suit.x <= 0.01:
				continue

			# Coastline 4-neighbor retreat
			var land_mask := 1.0
			if has_hm:
				var hx_l := (hx - 1 + hm_w) % hm_w
				var hx_r := (hx + 1) % hm_w
				var h_c := hbuf[hy * hm_w + hx]
				var h_min := minf(
					minf(h_c, minf(hbuf[hy * hm_w + hx_l], hbuf[hy * hm_w + hx_r])),
					minf(hbuf[hy_u * hm_w + hx], hbuf[hy_d * hm_w + hx])
				)
				if h_min <= sea_level + 0.012:
					continue
				land_mask *= smoothstep(sea_level + 0.012, sea_level + 0.038, h_min)

			# River channel retreat
			var fl := fbuf[hy * hm_w + hx] if has_flow else world.sample_flow(Vector2(wx, wy))
			if fl > 0.22:
				continue
			land_mask *= (1.0 - smoothstep(0.10, 0.22, fl))
			if land_mask <= 0.01:
				continue

			var r_val := clampi(int(round(clampf(suit.x * land_mask, 0.0, 1.0) * 255.0)), 0, 255)
			var g_val := clampi(int(round(clampf(suit.y / 1.35, 0.0, 1.0) * 255.0)), 0, 255)
			mask_bytes[mo] = r_val
			mask_bytes[mo + 1] = g_val

			var co := p_idx * 2
			cid_bytes[co] = cell & 0xFF
			cid_bytes[co + 1] = (cell >> 8) & 0xFF

	_base_static_mask = mask_bytes
	_static_mask_img = Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RGBA8, mask_bytes)
	_static_mask_tex = ImageTexture.create_from_image(_static_mask_img)
	var cid_img := Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RG8, cid_bytes)
	_cell_id_tex = ImageTexture.create_from_image(cid_img)


func set_settlement_core_buckets(buckets: PackedByteArray, _changed_cells: PackedInt32Array = PackedInt32Array()) -> void:
	if buckets == _settlement_buckets:
		return
	_settlement_buckets = buckets.duplicate()
	if _world_ready:
		_apply_settlement_mask()


func _apply_settlement_mask() -> void:
	# 每次从未盖章的 RGBA 底图开始，保留重叠聚落的混合顺序和撤销后的原值。
	var mask_bytes := _base_static_mask.duplicate()
	var cell_total := mini(_map_ref.cell_count(), _settlement_buckets.size())
	var bounds := _world_bounds
	var inv_w := 1.0 / maxf(bounds.size.x, 0.001)
	var inv_h := 1.0 / maxf(bounds.size.y, 0.001)
	var feather := SETTLEMENT_EDGE_FEATHER_HEX * _hex_size

	for idx in range(cell_total):
		var bucket := int(_settlement_buckets[idx])
		if bucket <= 0:
			continue
		var core_r := settlement_core_radius(bucket, _hex_size)
		if core_r <= 0.0:
			continue
		var cell = _map_ref.cell_at(idx)
		if cell == null:
			continue
		var center := HexUtils.cube_to_world(int(cell.q), int(cell.r), _hex_size)
		if _wrap_period_x > 0.001:
			center.x = bounds.position.x + fposmod(center.x - bounds.position.x, _wrap_period_x)
		var outer_r := core_r + feather
		var min_py := clampi(int(floor((center.y - outer_r - bounds.position.y) * inv_h * float(_field_h))), 0, _field_h - 1)
		var max_py := clampi(int(ceil((center.y + outer_r - bounds.position.y) * inv_h * float(_field_h))), 0, _field_h - 1)
		var min_px := int(floor((center.x - outer_r - bounds.position.x) * inv_w * float(_field_w)))
		var max_px := int(ceil((center.x + outer_r - bounds.position.x) * inv_w * float(_field_w)))

		for py in range(min_py, max_py + 1):
			var wy := bounds.position.y + (float(py) + 0.5) / float(_field_h) * bounds.size.y
			var dy := wy - center.y
			var dy2 := dy * dy
			for raw_px in range(min_px, max_px + 1):
				var px := posmod(raw_px, _field_w) if _wrap_period_x > 0.001 else clampi(raw_px, 0, _field_w - 1)
				var wx := bounds.position.x + (float(px) + 0.5) / float(_field_w) * bounds.size.x
				var dx := wx - center.x
				if _wrap_period_x > 0.001:
					if dx > _wrap_period_x * 0.5:
						dx -= _wrap_period_x
					elif dx < -_wrap_period_x * 0.5:
						dx += _wrap_period_x
				var dist := sqrt(dx * dx + dy2)
				if dist >= outer_r:
					continue
				var keep := smoothstep(core_r, outer_r, dist)
				var mo := (py * _field_w + px) * 4
				mask_bytes[mo] = mini(mask_bytes[mo], int(round(float(mask_bytes[mo]) * keep)))

	_static_mask_img = Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RGBA8, mask_bytes)
	_static_mask_tex.update(_static_mask_img)


static func settlement_core_radius(bucket: int, hex_size_val: float) -> float:
	if bucket <= 0:
		return 0.0
	var density := clampf(float(mini(15, bucket)) / 15.0, 0.0, 1.0)
	var spread := lerpf(SETTLEMENT_BUILDING_SPREAD_MIN, SETTLEMENT_BUILDING_SPREAD_MAX, density)
	var sc := lerpf(SETTLEMENT_BUILDING_SCALE_MIN, SETTLEMENT_BUILDING_SCALE_MAX, density)
	return (SETTLEMENT_OUTER_RING_FACTOR * spread
		+ SETTLEMENT_ART_HALF_WIDTH * sc * SETTLEMENT_BUILDING_VISUAL_SCALE) * hex_size_val


static func _biome_grass_suitability(b: int) -> Vector3:
	match b:
		29, 22: # B_FLOODPLAIN, B_DELTA
			return Vector3(1.00, 1.28, 0.10)
		12: # B_SAVANNA
			return Vector3(0.88, 1.12, 0.72)
		3: # B_GRASSLAND
			return Vector3(1.00, 0.95, 0.18)
		2: # B_PLAIN
			return Vector3(0.92, 0.72, 0.30)
		14: # B_STEPPE
			return Vector3(0.78, 0.48, 0.80)
		_:
			return Vector3.ZERO


static func resolve_wrap_aligned_step(target_step: float, wrap_period: float) -> Dictionary:
	var safe_target := maxf(target_step, 0.25)
	if wrap_period <= 0.001:
		return {
			"near_step": safe_target,
			"mid_step": safe_target * 2.0,
			"near_period_cells": 0,
			"mid_period_cells": 0,
		}
	# Ensure near_period_cells is an even integer so both S and 2S divide wrap_period_x exactly.
	var half_cells := maxi(1, int(round(wrap_period / (safe_target * 2.0))))
	var near_cells := half_cells * 2
	var near_step := wrap_period / float(near_cells)
	return {
		"near_step": near_step,
		"mid_step": near_step * 2.0,
		"near_period_cells": near_cells,
		"mid_period_cells": half_cells,
	}


static func resolve_clipmap_state(
	camera_zoom: float,
	live_rect_size: Vector2,
	grid_dims: Vector2i,
	near_step: float,
	mid_step: float,
	near_period_cells: int,
	mid_period_cells: int,
	near_zoom_start: float,
	near_zoom_full: float
) -> Dictionary:
	var need_w := live_rect_size.x * 1.12
	var need_h := live_rect_size.y * 1.12
	var near_cov_w := float(grid_dims.x) * near_step
	var near_cov_h := float(grid_dims.y) * near_step

	if camera_zoom >= near_zoom_start and near_cov_w >= need_w and near_cov_h >= need_h:
		var span := maxf(near_zoom_full - near_zoom_start, 0.05)
		var odd_fade := clampf((camera_zoom - near_zoom_start) / span, 0.0, 1.0)
		return {
			"step_world": near_step,
			"period_cells": near_period_cells,
			"odd_fade": odd_fade,
			"tier": 0,
		}

	var step_w := mid_step
	var p_cells := mid_period_cells
	var tier := 1
	# Escalate by 2x if an ultra-wide / 4K viewport exceeds mid coverage (never clip edges).
	while (float(grid_dims.x) * step_w < need_w or float(grid_dims.y) * step_w < need_h) and tier < 3:
		step_w *= 2.0
		p_cells = p_cells / 2 if (p_cells > 0 and (p_cells % 2) == 0) else 0
		tier += 1
	return {
		"step_world": step_w,
		"period_cells": p_cells,
		"odd_fade": 1.0,
		"tier": tier,
	}


static func build_radial_fan_mesh(outer_vertices: int = 8) -> ArrayMesh:
	var k := clampi(outer_vertices, 5, 16)
	var verts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	verts.resize(k + 1)
	uvs.resize(k + 1)
	colors.resize(k + 1)
	indices.resize(k * 3)

	# v0: center root anchor (COLOR.r = 0.0 -> never drifts with wind)
	verts[0] = Vector2.ZERO
	uvs[0] = Vector2(0.5, 0.5)
	colors[0] = Color(0.0, 0.0, 0.0, 1.0)

	for i in range(k):
		var ang := TAU * float(i) / float(k)
		var ca := cos(ang)
		var sa := sin(ang)
		verts[i + 1] = Vector2(ca, sa)
		uvs[i + 1] = Vector2(0.5 + 0.5 * ca, 0.5 + 0.5 * sa)
		colors[i + 1] = Color(1.0, 0.0, 0.0, 1.0)
		var next_i := (i + 1) % k
		indices[i * 3] = 0
		indices[i * 3 + 1] = i + 1
		indices[i * 3 + 2] = next_i + 1

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func build_quad_mesh() -> ArrayMesh:
	var verts := PackedVector2Array([
		Vector2(-1.0, -1.0),
		Vector2(1.0, -1.0),
		Vector2(1.0, 1.0),
		Vector2(-1.0, 1.0),
	])
	var uvs := PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(1.0, 0.0),
		Vector2(1.0, 1.0),
		Vector2(0.0, 1.0),
	])
	var colors := PackedColorArray([
		Color(1.0, 0.0, 0.0, 1.0),
		Color(1.0, 0.0, 0.0, 1.0),
		Color(1.0, 0.0, 0.0, 1.0),
		Color(1.0, 0.0, 0.0, 1.0),
	])
	var indices := PackedInt32Array([0, 1, 2, 0, 2, 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Generates an out-of-the-box 4x2 RGBA8 stylized rosette tuft atlas adhering to §3.3:
## R = radial growth height h (0 root .. 1 tip)
## G = lobe dome micro-volume (0.15 cavity .. 1.0 ridge)
## B = sub-leaf ID (0.12..0.76) or wildflower marker (>0.85)
## A = soft anti-aliased silhouette mask
static func generate_default_tuft_atlas(width: int = 256, height: int = 128) -> ImageTexture:
	var w := maxi(width, 64)
	var h := maxi(height, 32)
	var cell_w := w / 4
	var cell_h := h / 2
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)

	# 8 rosette slot descriptors: [lobe_count, base_len, width_scale, bias_x, bias_y, is_accent]
	var slots := [
		[7, 0.84, 0.34, 0.00, 0.00, false],
		[6, 0.80, 0.38, 0.03, -0.02, false],
		[8, 0.86, 0.30, -0.02, 0.02, false],
		[5, 0.76, 0.42, 0.04, 0.03, false],
		[7, 0.82, 0.33, -0.04, -0.02, false],
		[6, 0.78, 0.36, 0.02, 0.04, false],
		[6, 0.80, 0.36, 0.00, 0.00, true],
		[7, 0.84, 0.34, -0.02, 0.01, true],
	]

	for slot_idx in range(8):
		var col := slot_idx % 4
		var row := slot_idx / 4
		var desc: Array = slots[slot_idx]
		var lobes: int = int(desc[0])
		var base_len: float = float(desc[1])
		var lobe_w: float = float(desc[2])
		var bias_x: float = float(desc[3])
		var bias_y: float = float(desc[4])
		var is_accent: bool = bool(desc[5])

		# Precompute lobe directions & lengths deterministically
		var l_ang := PackedFloat32Array()
		var l_len := PackedFloat32Array()
		var l_sub := PackedFloat32Array()
		l_ang.resize(lobes)
		l_len.resize(lobes)
		l_sub.resize(lobes)
		for k in range(lobes):
			var seed_val: float = sin(float(slot_idx * 37 + k * 19 + 11) * 12.9898) * 43758.5453
			var rnd: float = seed_val - floorf(seed_val)
			var seed2: float = sin(float(slot_idx * 53 + k * 29 + 7) * 78.233) * 43758.5453
			var rnd2: float = seed2 - floorf(seed2)
			l_ang[k] = (TAU * float(k) / float(lobes)) + (rnd - 0.5) * (TAU / float(lobes) * 0.38)
			l_len[k] = base_len * lerpf(0.78, 1.04, rnd2)
			l_sub[k] = lerpf(0.14, 0.74, float(k) / float(maxi(lobes - 1, 1)))

		# Optional 3 wildflower centers for accent slots 6 & 7
		var flowers: Array[Vector3] = []
		if is_accent:
			flowers.append(Vector3(0.28, -0.18, 0.14))
			flowers.append(Vector3(-0.24, 0.22, 0.13))
			flowers.append(Vector3(0.06, 0.30, 0.11))

		for ly in range(cell_h):
			var ny := ((float(ly) + 0.5) / float(cell_h)) * 2.0 - 1.0 - bias_y
			var gy := row * cell_h + ly
			for lx in range(cell_w):
				var nx := ((float(lx) + 0.5) / float(cell_w)) * 2.0 - 1.0 - bias_x
				var gx := col * cell_w + lx
				var off := (gy * w + gx) * 4

				var best_cov := 0.0
				var best_h := 0.0
				var best_dome := 0.25
				var best_sub := 0.40

				# Soft central rosette core so roots never look pinched
				var r_center := sqrt(nx * nx + ny * ny)
				var core_cov := clampf(1.0 - smoothstep(0.18, 0.36, r_center), 0.0, 1.0)
				if core_cov > best_cov:
					best_cov = core_cov
					best_h = clampf(r_center * 0.9, 0.0, 0.35)
					best_dome = lerpf(0.45, 0.28, clampf(r_center / 0.36, 0.0, 1.0))

				# Evaluate each rounded petal/blade lobe in local rotated frame
				for k in range(lobes):
					var ca := cos(l_ang[k])
					var sa := sin(l_ang[k])
					var along := nx * ca + ny * sa
					var perp := absf(-nx * sa + ny * ca)
					if along < -0.05:
						continue
					var t := clampf(along / l_len[k], 0.0, 1.15)
					# Plump anime rounded leaf profile (widest around t=0.45, rounded tip)
					var half_w := lobe_w * sin(clampf(t, 0.0, 1.0) * PI * 0.88 + 0.16) * (1.0 - 0.18 * t)
					var d_edge := (perp - half_w) / maxf(half_w, 0.05)
					var d_tip := (along - l_len[k]) * 5.0
					var sdf := maxf(d_edge, d_tip)
					var cov := clampf(0.5 - sdf * 2.4, 0.0, 1.0)
					if cov > 0.01:
						var ridge := clampf(1.0 - (perp / maxf(half_w, 0.04)), 0.0, 1.0)
						var dome := lerpf(0.28, 0.96, sqrt(ridge) * (1.0 - 0.22 * t))
						var h_val := clampf(t * 0.95 + 0.05, 0.0, 1.0)
						# Pick the front-most / highest-dome lobe
						if cov > best_cov or (absf(cov - best_cov) < 0.08 and dome > best_dome):
							best_cov = maxf(best_cov, cov)
							best_h = h_val
							best_dome = dome
							best_sub = l_sub[k]

				# Stamp wildflower accents on top of leaves for slots 6 & 7
				if is_accent:
					for fl in flowers:
						var fdx := nx - fl.x
						var fdy := ny - fl.y
						var fd := sqrt(fdx * fdx + fdy * fdy)
						var fcov := clampf(1.0 - smoothstep(fl.z * 0.65, fl.z, fd), 0.0, 1.0)
						if fcov > 0.35:
							best_cov = maxf(best_cov, fcov)
							best_h = maxf(best_h, 0.88)
							best_dome = lerpf(0.75, 1.0, 1.0 - clampf(fd / fl.z, 0.0, 1.0))
							best_sub = 0.94

				bytes[off] = clampi(int(round(best_h * 255.0)), 0, 255)
				bytes[off + 1] = clampi(int(round(best_dome * 255.0)), 0, 255)
				bytes[off + 2] = clampi(int(round(best_sub * 255.0)), 0, 255)
				bytes[off + 3] = clampi(int(round(best_cov * 255.0)), 0, 255)

	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------------------
# F9 Live TA Tuner Panel
# ---------------------------------------------------------------------------

func _toggle_tuner_panel() -> void:
	if _tuner_panel == null or not is_instance_valid(_tuner_panel):
		_build_tuner_panel()
	if _tuner_panel != null:
		_tuner_panel.visible = not _tuner_panel.visible
		if _tuner_panel.visible:
			_sync_tuner_from_profile()
			_clamp_tuner_panel_to_viewport()
			_update_tuner_status()


func _clamp_tuner_panel_to_viewport() -> void:
	if _tuner_panel == null or not is_instance_valid(_tuner_panel):
		return
	var host_vp: Viewport = _tuner_layer.get_viewport() if _tuner_layer != null and is_instance_valid(_tuner_layer) else get_viewport()
	if host_vp == null:
		return
	var vp_size: Vector2 = host_vp.get_visible_rect().size
	var panel_size: Vector2 = _tuner_panel.size
	if panel_size.x <= 1.0 or panel_size.y <= 1.0:
		panel_size = _tuner_panel.custom_minimum_size
	var max_x: float = maxf(0.0, vp_size.x - maxf(panel_size.x, 220.0))
	var max_y: float = maxf(0.0, vp_size.y - 80.0)
	_tuner_panel.position = Vector2(
		clampf(_tuner_panel.position.x, 0.0, max_x),
		clampf(_tuner_panel.position.y, 0.0, max_y)
	)


func _on_tuner_header_gui_input(event: InputEvent) -> void:
	if _tuner_panel == null or not is_instance_valid(_tuner_panel):
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_tuner_dragging = true
				_tuner_drag_offset = mb.global_position - _tuner_panel.position
			else:
				_tuner_dragging = false
				_clamp_tuner_panel_to_viewport()
	elif event is InputEventMouseMotion and _tuner_dragging:
		var mm := event as InputEventMouseMotion
		_tuner_panel.position = mm.global_position - _tuner_drag_offset
		_clamp_tuner_panel_to_viewport()


func _build_tuner_panel() -> void:
	if _tuner_layer != null and is_instance_valid(_tuner_layer):
		return
	_tuner_layer = CanvasLayer.new()
	_tuner_layer.name = &"GrassTuftTunerLayer"
	_tuner_layer.layer = 120
	# Attach to the root viewport rather than this Node2D (which lives inside
	# the map SubViewport) so the panel renders above the HUD and receives input directly.
	var tree := get_tree()
	if tree != null and tree.root != null:
		tree.root.add_child(_tuner_layer)
	else:
		add_child(_tuner_layer)

	_tuner_panel = PanelContainer.new()
	_tuner_panel.visible = false
	_tuner_panel.position = Vector2(96.0, 96.0)
	_tuner_panel.custom_minimum_size = Vector2(360.0, 0.0)
	_tuner_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.11, 0.14, 0.18, 0.94)
	panel_style.border_color = Color(0.45, 0.56, 0.68, 0.9)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(6)
	panel_style.content_margin_left = 10.0
	panel_style.content_margin_right = 10.0
	panel_style.content_margin_top = 8.0
	panel_style.content_margin_bottom = 10.0
	_tuner_panel.add_theme_stylebox_override("panel", panel_style)
	_tuner_layer.add_child(_tuner_panel)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 6)
	_tuner_panel.add_child(root_vbox)

	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.mouse_default_cursor_shape = Control.CURSOR_MOVE
	header.gui_input.connect(_on_tuner_header_gui_input)
	root_vbox.add_child(header)

	var title := Label.new()
	title.text = "360° 插片簇草 TA 实时调参 (F9)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_PASS
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "×"
	close_btn.custom_minimum_size = Vector2(28.0, 26.0)
	close_btn.tooltip_text = "关闭面板 (F9)"
	close_btn.pressed.connect(func() -> void:
		if _tuner_panel != null and is_instance_valid(_tuner_panel):
			_tuner_panel.visible = false
	)
	header.add_child(close_btn)

	_tuner_status_label = Label.new()
	_tuner_status_label.text = "Status: idle"
	_tuner_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root_vbox.add_child(_tuner_status_label)

	var scroll := ScrollContainer.new()
	var vp_height := 720.0
	if tree != null and tree.root != null:
		vp_height = tree.root.get_visible_rect().size.y
	scroll.custom_minimum_size = Vector2(340.0, clampf(vp_height - 200.0, 280.0, 520.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 4)
	scroll.add_child(vbox)

	var p := _ensure_profile()
	var enable_cb := CheckBox.new()
	enable_cb.text = "启用插片簇草"
	enable_cb.button_pressed = p.enabled
	enable_cb.toggled.connect(func(v: bool) -> void:
		if _tuner_syncing:
			return
		p.enabled = v
		_resolve_quality_budget()
		_refresh_visibility()
	)
	vbox.add_child(enable_cb)
	_tuner_controls["enabled"] = enable_cb

	var scissor_cb := CheckBox.new()
	scissor_cb.text = "像素动漫硬切 (Alpha Scissor)"
	scissor_cb.button_pressed = p.alpha_scissor_mode
	scissor_cb.toggled.connect(func(v: bool) -> void:
		if _tuner_syncing:
			return
		p.alpha_scissor_mode = v
		if _mat != null:
			_mat.set_shader_parameter("alpha_scissor_mode", v)
	)
	vbox.add_child(scissor_cb)
	_tuner_controls["alpha_scissor_mode"] = scissor_cb

	# Mesh topology selector (9-Vert / 7-Vert / 4-Vert)
	var mesh_row := HBoxContainer.new()
	var mesh_lbl := Label.new()
	mesh_lbl.text = "网格拓扑:"
	mesh_row.add_child(mesh_lbl)
	var mesh_opt := OptionButton.new()
	mesh_opt.add_item("9-Vert Fan (高画质)", MESH_MODE_RADIAL_9)
	mesh_opt.add_item("7-Vert Fan (省22% VTF)", MESH_MODE_RADIAL_7)
	mesh_opt.add_item("4-Vert Quad (降级)", MESH_MODE_QUAD_4)
	mesh_opt.selected = p.desktop_high_mesh_mode
	mesh_opt.item_selected.connect(func(idx: int) -> void:
		if _tuner_syncing:
			return
		p.desktop_high_mesh_mode = idx
		_resolve_quality_budget()
	)
	mesh_row.add_child(mesh_opt)
	vbox.add_child(mesh_row)
	_tuner_controls["desktop_high_mesh_mode"] = mesh_opt

	var slider_specs := [
		["ground_match_strength", "贴合脚下地表色", 0.0, 1.0, 0.02],
		["blade_relief_contrast", "草叶立体明暗对比", 0.0, 0.8, 0.02],
		["base_tuft_radius_world", "簇半径", 0.4, 3.5, 0.05],
		["color_tint_strength", "地表/气候染色强度", 0.0, 1.0, 0.02],
		["density_scale", "存活密度", 0.2, 2.5, 0.05],
		["accent_tuft_chance", "野花点缀率", 0.0, 0.25, 0.005],
		["root_blend_start", "融地起点", 0.0, 0.6, 0.02],
		["root_blend_end", "融地终点", 0.1, 0.95, 0.02],
		["patch_macro_freq", "斑驳尺度", 0.005, 0.10, 0.002],
		["patch_toon_sharpness", "色阶锐度", 0.0, 1.0, 0.02],
		["ao_strength", "彩色AO强度", 0.0, 1.0, 0.02],
		["shadow_color_floor", "暗部保底Floor", 0.08, 0.45, 0.01],
		["wind_sheen_strength", "波峰暖光泽", 0.0, 1.0, 0.02],
		["wind_bend_world", "顺风偏摆", 0.0, 6.0, 0.05],
		["wind_stretch_gain", "顺风拉伸", 0.0, 0.85, 0.02],
		["wind_stepped_fps", "抽帧FPS(0=连续)", 0.0, 24.0, 1.0],
		["snow_hide_start", "积雪隐藏起点", 0.0, 0.8, 0.02],
		["snow_hide_full", "积雪全埋阈值", 0.2, 1.0, 0.02],
		["dry_golden_strength", "干旱枯黄强度", 0.0, 1.2, 0.02],
	]
	for spec in slider_specs:
		_add_slider_control(vbox, String(spec[0]), String(spec[1]), float(spec[2]), float(spec[3]), float(spec[4]))

	var export_btn := Button.new()
	export_btn.text = "导出参数到剪贴板"
	export_btn.pressed.connect(_copy_profile_to_clipboard)
	vbox.add_child(export_btn)


func _add_slider_control(parent: VBoxContainer, prop: String, label_text: String, min_v: float, max_v: float, step_v: float) -> void:
	var row := VBoxContainer.new()
	var val_lbl := Label.new()
	var p := _ensure_profile()
	var cur := float(p.get(prop))
	val_lbl.text = "%s: %.3f" % [label_text, cur]
	row.add_child(val_lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value = cur
	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = "%s: %.3f" % [label_text, v]
		if _tuner_syncing:
			return
		p.set(prop, v)
		if _mat != null and prop != "shadow_color_floor":
			_mat.set_shader_parameter(prop, v)
	)
	row.add_child(slider)
	parent.add_child(row)
	_tuner_controls[prop] = slider


func _sync_tuner_from_profile() -> void:
	if _tuner_controls.is_empty():
		return
	var p := _ensure_profile()
	_tuner_syncing = true
	for k in _tuner_controls.keys():
		var ctrl = _tuner_controls[k]
		var mat_val: Variant = _mat.get_shader_parameter(k) if (_mat != null and k != "enabled" and k != "desktop_high_mesh_mode" and k != "shadow_color_floor") else null
		if ctrl is CheckBox:
			ctrl.button_pressed = bool(mat_val) if mat_val != null else bool(p.get(k))
		elif ctrl is OptionButton:
			ctrl.selected = int(p.get(k))
		elif ctrl is HSlider:
			var val := float(mat_val) if mat_val != null else float(p.get(k))
			ctrl.value = val
			if k != "shadow_color_floor":
				p.set(k, val)
	_tuner_syncing = false


func _update_tuner_status() -> void:
	if _tuner_status_label == null or not is_instance_valid(_tuner_status_label) or _tuner_panel == null or not is_instance_valid(_tuner_panel) or not _tuner_panel.visible:
		return
	var inst_count := _built_grid.x * _built_grid.y
	var p := _ensure_profile()
	var reason := ""
	if not p.enabled:
		reason = " [已禁用]"
	elif not _world_ready:
		reason = " [世界未就绪]"
	elif not _active_tier_enabled:
		reason = " [画质档位未启用 Q=%d]" % _visual_quality
	elif not _camera_initialized:
		reason = " [相机未初始化]"
	elif _camera_zoom <= p.zoom_fade_start:
		reason = " [缩放 %.2f <= %.2f，请拉近]" % [_camera_zoom, p.zoom_fade_start]
	_tuner_status_label.text = "Pool: %dx%d (%d) | Step: %.2f | Zoom: %.2f | Fade: %.2f%s" % [
		_built_grid.x, _built_grid.y, inst_count, _last_step_world, _camera_zoom, _last_zoom_fade, reason
	]


func _copy_profile_to_clipboard() -> void:
	var p := _ensure_profile()
	var lines: Array[String] = ["[GrassVisualProfile]"]
	for k in _tuner_controls.keys():
		lines.append("%s = %s" % [k, str(p.get(k))])
	DisplayServer.clipboard_set("\n".join(lines))
