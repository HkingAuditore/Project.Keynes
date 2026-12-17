class_name GrassComputeLayer
extends Node2D

## Jarl-style half-resolution GPU Compute Shader 2D grass renderer (PC High only).
##
## Runs two GLSL 450 compute passes on the main RenderingDevice each visible frame:
##   Pass 1 (grass_generate.glsl): 64-thread cooperative workgroups per 16x16 half-res
##          screen tile generate world-anchored curved grass blades via PCG2D, bend them
##          with the unified SurfaceWind field, and depth-sort per pixel with atomicMax.
##   Pass 2 (grass_unpack.glsl): unpacks winning blades, shades with ecological palette +
##          shared WorldLightingField + CloudShadowField + 4-neighbor AA, and writes into
##          a Texture2DRD displayed by a single Sprite2D (zero CPU readback, zero overdraw).

const GENERATE_GLSL_PATH := "res://shaders/compute/grass_generate.glsl"
const UNPACK_GLSL_PATH := "res://shaders/compute/grass_unpack.glsl"
const GRASS_SHELL_LAYER_SCRIPT := preload("res://scripts/rendering/grass_shell_layer.gd")

@export var enabled: bool = false
@export_enum("Off:0", "Compute:1", "Shell:2") var grass_mode: int = 0
@export_range(0, 2, 1) var min_visual_quality: int = 1
@export_range(1.0, 6.0, 0.05) var zoom_fade_start: float = 1.85
@export_range(1.5, 8.0, 0.05) var zoom_fade_full: float = 3.20
@export_range(0.25, 1.0, 0.05) var resolution_scale: float = 1.00
@export_range(3.0, 28.0, 0.5) var blade_height_px: float = 15.00
@export_range(1.0, 3.0, 0.5) var blade_width_px: float = 1.50
@export_range(4, 48, 1) var max_blades_per_tile: int = 48
@export_range(0.2, 2.5, 0.05) var density_scale: float = 0.95
@export_range(0.0, 24.0, 0.5) var wind_bend_px: float = 18.50
@export_range(0.0, 6.0, 0.25) var sway_amp_px: float = 1.00
@export_range(0.12, 0.65, 0.01) var world_tile_ratio: float = 0.12
@export_range(0.4, 2.2, 0.05) var brightness_gain: float = 0.75
@export_range(0.2, 1.8, 0.05) var saturation_gain: float = 0.90
@export_range(0.0, 0.25, 0.01) var tip_warm_shift: float = 0.13
@export_range(0.0, 2.0, 0.05) var patch_contrast: float = 1.95
@export_range(0.0, 1.0, 0.02) var root_alpha: float = 0.14
@export_range(0.0, 1.0, 0.02) var tip_alpha: float = 0.62
@export_range(0.05, 0.80, 0.02) var min_light_floor: float = 0.09
@export_range(0.0, 0.85, 0.02) var aa_strength: float = 0.85
@export_range(0.0, 1.0, 0.02) var root_ao_strength: float = 0.84
@export_range(0.0, 1.2, 0.05) var sun_sss_strength: float = 0.75

var _tuner_layer: CanvasLayer
var _tuner_panel: PanelContainer
var _tuner_status_label: Label
var _tuner_controls: Dictionary = {}
var _tuner_shell_controls: Dictionary = {}
var _tuner_mode_buttons: Array[Button] = []
var _tuner_compute_box: VBoxContainer
var _tuner_shell_box: VBoxContainer
var _tuner_syncing: bool = false

var _shell_layer: Node2D
var _shell_field_tex: ImageTexture
var _shell_color_tex: ImageTexture

# Cached sparse active-grass lookup + per-cell LUT for zero-hitch (<0.5ms/frame) time-sliced refreshes
var _map_ref: MapData
var _world_ref: WorldData
var _field_w: int = 0
var _field_h: int = 0
var _field_bytes: PackedByteArray = PackedByteArray()
var _color_bytes: PackedByteArray = PackedByteArray()
var _active_pix_off: PackedInt32Array = PackedInt32Array()
var _active_cell_idx: PackedInt32Array = PackedInt32Array()
var _active_land_mask: PackedFloat32Array = PackedFloat32Array()
var _active_cells_unique: PackedInt32Array = PackedInt32Array()
# Per-cell precomputed climate LUT (indexed by cell_id)
var _cell_col_r: PackedByteArray = PackedByteArray()
var _cell_col_g: PackedByteArray = PackedByteArray()
var _cell_col_b: PackedByteArray = PackedByteArray()
var _cell_dens: PackedFloat32Array = PackedFloat32Array()
var _cell_height: PackedFloat32Array = PackedFloat32Array()
var _cell_hue_dry: PackedByteArray = PackedByteArray()
var _cell_env_ok: PackedByteArray = PackedByteArray()
var _refresh_active: bool = false
var _refresh_cursor: int = 0
const _REFRESH_PIXELS_PER_FRAME := 5000
var _last_climate_stamp: int = -1
var _climate_poll_accum: float = 0.0

var _sprite: Sprite2D
var _output_tex_rd: Texture2DRD

var _rd: RenderingDevice
var _rd_ready: bool = false
var _rd_failed: bool = false
var _gen_shader_rid: RID
var _gen_pipeline_rid: RID
var _unpack_shader_rid: RID
var _unpack_pipeline_rid: RID
var _sampler_rid: RID
var _fallback_tex_rid: RID
var _grass_field_rid: RID
var _grass_color_rid: RID
var _terrain_normal_rid: RID
var _terrain_normal_img: Image
var _gen_ubo_rid: RID
var _unpack_ubo_rid: RID
var _atomic_ssbo_rid: RID
var _atomic_ssbo_bytes: int = 0
var _output_image_rid: RID
var _out_size: Vector2i = Vector2i.ZERO

var _visual_quality: int = 2
var _camera_rect: Rect2 = Rect2()
var _camera_zoom: float = 1.0
var _camera_initialized: bool = false
var _world_bounds: Rect2 = Rect2()
var _wrap_period_x: float = 0.0
var _hex_size: float = 22.0
var _world_ready: bool = false

# Shared lighting / cloud shadow / wind sources mirrored from HexRenderer
var _surface_wind_source: Object = null
var _world_lighting_tex: Texture2D
var _world_lighting_bound: bool = false
var _world_lighting_radiance_scale: float = 2.0
var _cloud_shadow_tex: Texture2D
var _cloud_shadow_bound: bool = false
var _cloud_shadow_strength: float = 0.48
var _cloud_shadow_wrap_origin_uv: float = 0.0
var _cloud_shadow_wrap_period_uv: float = 0.0
var _tod_exposure: float = 1.0
var _tod_sun_dir: Vector3 = Vector3(0.45, -0.35, 0.82)
var _last_zoom_fade: float = 0.0
var _smooth_wind_time: float = 0.0
var _last_wind_tick_usec: int = 0


func _ready() -> void:
	z_index = 0
	visible = false
	_ensure_sprite()
	set_process_unhandled_key_input(true)
	if not RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9:
			_toggle_tuner_panel()
			get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_frame_pre_draw)
	if _tuner_layer != null and is_instance_valid(_tuner_layer):
		_tuner_layer.queue_free()
		_tuner_layer = null
	if _rd != null:
		RenderingServer.call_on_render_thread(_free_rd_resources)


func _ensure_sprite() -> void:
	if _sprite == null:
		_output_tex_rd = Texture2DRD.new()
		_sprite = Sprite2D.new()
		_sprite.name = "GrassComputeSprite"
		_sprite.centered = true
		_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_sprite.texture = _output_tex_rd
		add_child(_sprite)
	if _shell_layer == null:
		_shell_layer = GRASS_SHELL_LAYER_SCRIPT.new()
		_shell_layer.name = "GrassShellLayer"
		add_child(_shell_layer)


func _is_platform_supported() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if OS.has_feature("web") or OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		return false
	if DCFeatureFlags.is_compatibility_renderer():
		return false
	return RenderingServer.get_rendering_device() != null


func set_visual_quality(q: int) -> void:
	_visual_quality = clampi(q, 0, 2)
	_refresh_visibility()


func clear_world() -> void:
	_world_ready = false
	_map_ref = null
	_world_ref = null
	_field_bytes = PackedByteArray()
	_color_bytes = PackedByteArray()
	_active_pix_off = PackedInt32Array()
	_active_cell_idx = PackedInt32Array()
	_active_land_mask = PackedFloat32Array()
	_active_cells_unique = PackedInt32Array()
	_refresh_active = false
	_refresh_cursor = 0
	_terrain_normal_img = null
	_last_climate_stamp = -1
	visible = false


func configure_world(map: MapData, world: WorldData, hex_size_value: float, wrap_period: float) -> void:
	if map == null or world == null or map.cell_count() <= 0:
		clear_world()
		return
	_hex_size = maxf(hex_size_value, 4.0)
	_world_bounds = world.world_bounds
	_wrap_period_x = maxf(wrap_period, 0.0)
	if not _is_platform_supported():
		_world_ready = false
		visible = false
		return

	_map_ref = map
	_world_ref = world
	_build_field_lookup(map, world)
	var built := _bake_dynamic_grass_field_images(map)
	if built.is_empty():
		_world_ready = false
		visible = false
		return
	_last_climate_stamp = int(world.weather_lut_update_usec)
	_world_ready = true
	_ensure_sprite()
	_shell_field_tex = ImageTexture.create_from_image(built["field"])
	_shell_color_tex = ImageTexture.create_from_image(built["color"])
	if _shell_layer != null:
		_shell_layer.set_field_textures(_shell_field_tex, _shell_color_tex)
	RenderingServer.call_on_render_thread(
		_upload_grass_field_on_render_thread.bind(built["field"], built["color"], _terrain_normal_img))
	_refresh_visibility()


func set_surface_wind_source(source: Object) -> void:
	_surface_wind_source = source


func set_world_lighting_inputs(tex: Texture2D, bound: bool, radiance_scale: float) -> void:
	_world_lighting_tex = tex
	_world_lighting_bound = bound and tex != null
	_world_lighting_radiance_scale = radiance_scale


func set_cloud_shadow_field(texture: Texture2D, direct_enabled: bool,
		wrap_origin_uv: float, wrap_period_uv: float, strength: float = 0.48) -> void:
	_cloud_shadow_tex = texture
	_cloud_shadow_bound = direct_enabled and texture != null
	_cloud_shadow_wrap_origin_uv = wrap_origin_uv
	_cloud_shadow_wrap_period_uv = maxf(wrap_period_uv, 0.0)
	_cloud_shadow_strength = strength


func set_tod_exposure(value: float) -> void:
	_tod_exposure = clampf(value, 0.1, 4.0)


func set_tod_sun_dir(dir: Vector3) -> void:
	if dir.length_squared() > 0.0001:
		_tod_sun_dir = dir.normalized()


func set_camera_view(world_rect: Rect2, _center: Vector2, zoom_value: float) -> void:
	_camera_rect = world_rect
	_camera_zoom = clampf(zoom_value, 0.01, 16.0)
	_camera_initialized = world_rect.size.x > 0.0 and world_rect.size.y > 0.0
	_refresh_visibility()


func _refresh_visibility() -> void:
	var mode_ok := enabled and grass_mode != 0
	var compute_blocked := (grass_mode == 1 and _rd_failed)
	if not _is_platform_supported() or not mode_ok or not _world_ready \
			or not _camera_initialized or compute_blocked or _visual_quality < min_visual_quality:
		visible = false
		_last_zoom_fade = 0.0
		if _sprite != null:
			_sprite.visible = false
		if _shell_layer != null:
			_shell_layer.visible = false
		_update_tuner_status(_out_size)
		return
	var fade := smoothstep(zoom_fade_start, maxf(zoom_fade_full, zoom_fade_start + 0.05), _camera_zoom)
	_last_zoom_fade = fade
	visible = fade > 0.005
	if _sprite != null:
		_sprite.visible = visible and grass_mode == 1
	if _shell_layer != null:
		_shell_layer.visible = visible and grass_mode == 2
	_update_tuner_status(_out_size)


func _process(delta: float) -> void:
	if not visible or _last_zoom_fade <= 0.005:
		return
	if _refresh_active:
		_step_incremental_grass_refresh()
		return
	# Poll daily climate updates (throttled to >=1.5s) and start a zero-hitch time-sliced refresh.
	_climate_poll_accum += delta
	if _climate_poll_accum >= 1.5 and _map_ref != null and _world_ref != null:
		_climate_poll_accum = 0.0
		var cur_stamp := int(_world_ref.weather_lut_update_usec)
		if cur_stamp != _last_climate_stamp:
			_last_climate_stamp = cur_stamp
			_start_incremental_grass_refresh()


func _on_frame_pre_draw() -> void:
	if not visible or _last_zoom_fade <= 0.005 or not is_inside_tree():
		return
	# Snapshot shared GPU resources & SurfaceWind directly from runtime source (no editor-only API).
	var wind_bound := false
	var wind_domain := Vector4(0.0, 0.0, 1.0, 1.0)
	var wind_phase := 0.0
	var wind_time := 0.0
	var wind_tex: Texture2D = null
	var wind_rs_rid := RID()
	if _surface_wind_source != null and bool(_surface_wind_source.get("_native_configured")) \
			and int(_surface_wind_source.get("_step_count")) > 0:
		var wtex: Texture2D = _surface_wind_source.get("_texture") as Texture2D
		if wtex != null:
			wind_tex = wtex
			wind_rs_rid = wtex.get_rid()
			var dom: Rect2 = _surface_wind_source.get("_domain")
			wind_domain = Vector4(dom.position.x, dom.position.y,
				1.0 / maxf(dom.size.x, 0.0001), 1.0 / maxf(dom.size.y, 0.0001))
			wind_phase = clampf(float(_surface_wind_source.get("_phase")), 0.0, 1.0)
			wind_bound = wind_rs_rid.is_valid()
	var now_usec := Time.get_ticks_usec()
	if _last_wind_tick_usec > 0:
		var dt := clampf(float(now_usec - _last_wind_tick_usec) * 1e-6, 0.0, 0.05)
		_smooth_wind_time += dt
	_last_wind_tick_usec = now_usec
	wind_time = _smooth_wind_time

	var vp := get_viewport()
	if vp == null:
		return
	var vp_rect := vp.get_visible_rect()
	var vp_size := Vector2i(vp_rect.size)
	if vp_size.x < 16 or vp_size.y < 16:
		return

	# Compute exact live world-space camera rect directly from this frame's canvas transform
	# (never rely on throttled view_changed signals that lag behind fast panning).
	var inv_xform := (vp.get_canvas_transform() * get_global_transform()).affine_inverse()
	var p0 := inv_xform * vp_rect.position
	var p1 := inv_xform * (vp_rect.position + vp_rect.size)
	var live_rect := Rect2(
		Vector2(minf(p0.x, p1.x), minf(p0.y, p1.y)),
		Vector2(absf(p1.x - p0.x), absf(p1.y - p0.y))
	)
	if live_rect.size.x <= 0.001 or live_rect.size.y <= 0.001:
		live_rect = _camera_rect

	const OVERSCAN_FRAC := 0.12
	var pad := live_rect.size * OVERSCAN_FRAC
	var dispatch_rect := Rect2(live_rect.position - pad, live_rect.size + pad * 2.0)

	if grass_mode == 2:
		if _shell_layer != null:
			_shell_layer.sync_frame(
				dispatch_rect, _world_bounds, _wrap_period_x, _last_zoom_fade,
				wind_tex, wind_bound, wind_domain, wind_phase, wind_time,
				_world_lighting_tex, _world_lighting_bound, _world_lighting_radiance_scale,
				_cloud_shadow_tex, _cloud_shadow_bound, _cloud_shadow_strength,
				_cloud_shadow_wrap_origin_uv, _cloud_shadow_wrap_period_uv, _tod_exposure
			)
		_update_tuner_status(Vector2i.ZERO)
		return

	if _sprite == null:
		return
	var overscan_scale := 1.0 + 2.0 * OVERSCAN_FRAC
	var target_size := Vector2i(
		maxi(int(round(float(vp_size.x) * resolution_scale * overscan_scale)), 64),
		maxi(int(round(float(vp_size.y) * resolution_scale * overscan_scale)), 64)
	)
	# Snap dispatch_rect origin to the world-space pixel grid so blades do not shimmer when panning.
	var world_per_px := dispatch_rect.size / Vector2(maxf(float(target_size.x), 1.0), maxf(float(target_size.y), 1.0))
	if world_per_px.x > 0.0001 and world_per_px.y > 0.0001:
		dispatch_rect.position = Vector2(
			floor(dispatch_rect.position.x / world_per_px.x) * world_per_px.x,
			floor(dispatch_rect.position.y / world_per_px.y) * world_per_px.y
		)
	_sprite.position = dispatch_rect.get_center()
	_sprite.scale = world_per_px

	var wl_rs_rid := _world_lighting_tex.get_rid() if (_world_lighting_bound and _world_lighting_tex != null) else RID()
	var cs_rs_rid := _cloud_shadow_tex.get_rid() if (_cloud_shadow_bound and _cloud_shadow_tex != null) else RID()

	var frame_data := {
		"target_size": target_size,
		"cam_rect": dispatch_rect,
		"world_bounds": _world_bounds,
		"wrap_period_x": _wrap_period_x,
		"wind_bound": wind_bound and wind_rs_rid.is_valid(),
		"wind_domain": wind_domain if wind_domain is Vector4 else Vector4(0.0, 0.0, 1.0, 1.0),
		"wind_phase": wind_phase,
		"wind_time": wind_time,
		"wind_rs_rid": wind_rs_rid,
		"wl_rs_rid": wl_rs_rid,
		"wl_bound": _world_lighting_bound and wl_rs_rid.is_valid(),
		"wl_scale": _world_lighting_radiance_scale,
		"cs_rs_rid": cs_rs_rid,
		"cs_bound": _cloud_shadow_bound and cs_rs_rid.is_valid(),
		"cs_strength": _cloud_shadow_strength,
		"cs_wrap_origin": _cloud_shadow_wrap_origin_uv,
		"cs_wrap_period": _cloud_shadow_wrap_period_uv,
		"zoom_fade": _last_zoom_fade,
		"camera_zoom": _camera_zoom,
		"tod_exposure": _tod_exposure,
		"world_tile_size": maxf(_hex_size * world_tile_ratio, 2.5),
		"max_blades": max_blades_per_tile,
		"blade_h_px": blade_height_px,
		"blade_w_px": blade_width_px,
		"wind_bend_px": wind_bend_px,
		"sway_amp_px": sway_amp_px,
		"density_scale": density_scale,
		"brightness_gain": brightness_gain,
		"saturation_gain": saturation_gain,
		"tip_warm_shift": tip_warm_shift,
		"patch_contrast": patch_contrast,
		"root_alpha": root_alpha,
		"tip_alpha": tip_alpha,
		"min_light_floor": min_light_floor,
		"aa_strength": aa_strength,
		"root_ao_strength": root_ao_strength,
		"sun_sss_strength": sun_sss_strength,
		"sun_dir": _tod_sun_dir,
	}
	RenderingServer.call_on_render_thread(_dispatch_on_render_thread.bind(frame_data))
	_update_tuner_status(target_size)


func _build_field_lookup(map: MapData, world: WorldData) -> void:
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
	_field_bytes = PackedByteArray()
	_field_bytes.resize(total * 4)
	_color_bytes = PackedByteArray()
	_color_bytes.resize(total * 4)
	_active_pix_off = PackedInt32Array()
	_active_cell_idx = PackedInt32Array()
	_active_land_mask = PackedFloat32Array()
	_active_cells_unique = PackedInt32Array()
	_refresh_active = false
	_refresh_cursor = 0

	var bounds := world.world_bounds
	var count := map.cell_count()
	var terr_arr := map.terrain_arr
	var seen_cell := PackedByteArray()
	seen_cell.resize(count)
	var hbuf: PackedFloat32Array = world.height_buffer
	var fbuf: PackedFloat32Array = world.flow_buffer
	var has_hm := hm_size.x > 0 and hm_size.y > 0 and hbuf.size() >= hm_size.x * hm_size.y
	var has_flow := hm_size.x > 0 and hm_size.y > 0 and fbuf.size() >= hm_size.x * hm_size.y
	var sea_level: float = world.sea_level

	# Use exact terrain-warped pixel->cell slots when available so grass hugs curved coastlines 1:1.
	var pslots: PackedInt32Array = world.compact_pixel_slots()
	var pcells: Array = world.compact_pixel_cells()
	var has_slots := has_hm and pslots.size() >= hm_size.x * hm_size.y and not pcells.is_empty()
	var hm_w := hm_size.x
	var hm_h := hm_size.y

	for py in range(_field_h):
		var v := (float(py) + 0.5) / float(_field_h)
		var wy := bounds.position.y + v * bounds.size.y
		var hy := clampi(int(floor(v * float(hm_h))), 0, maxi(hm_h - 1, 0))
		var hy_u := maxi(hy - 1, 0)
		var hy_d := mini(hy + 1, maxi(hm_h - 1, 0))
		for px in range(_field_w):
			var u := (float(px) + 0.5) / float(_field_w)
			var wx := bounds.position.x + u * bounds.size.x
			var p_idx := py * _field_w + px
			var hx := clampi(int(floor(u * float(hm_w))), 0, maxi(hm_w - 1, 0))

			# 1) Resolve exact warped cell index (fallback to hex cube lookup)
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
			# Only track pixels belonging to grass-bearing biomes (skips 80%+ ocean/forest/desert/mountain pixels!)
			if _biome_grass_suitability(int(terr_arr[cell])).x <= 0.01:
				continue

			# 2) Exact coastline clip + shoreline inset from continuous height_buffer vs sea_level.
			#    Check immediate 4-neighbors so tall/wind-bent grass tips never overhang into ocean water.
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

			# 3) Smooth river bank fade
			if has_flow:
				var fl := fbuf[hy * hm_w + hx]
				if fl > 0.22:
					continue
				land_mask *= (1.0 - smoothstep(0.10, 0.22, fl))
			else:
				var fl := world.sample_flow(Vector2(wx, wy))
				if fl > 0.22:
					continue
				land_mask *= (1.0 - smoothstep(0.10, 0.22, fl))

			if land_mask <= 0.01:
				continue

			_active_pix_off.append(p_idx * 4)
			_active_cell_idx.append(cell)
			_active_land_mask.append(land_mask)
			if seen_cell[cell] == 0:
				seen_cell[cell] = 1
				_active_cells_unique.append(cell)

	_cell_col_r.resize(count)
	_cell_col_g.resize(count)
	_cell_col_b.resize(count)
	_cell_dens.resize(count)
	_cell_height.resize(count)
	_cell_hue_dry.resize(count)
	_cell_env_ok.resize(count)

	# Precompute static RG8 terrain slope normal map once per world from continuous height_buffer
	# (aligned 1:1 with world_ext_bake.cpp: N = normalize(-dh/dx, -dh/dy, 1), height scale = 2.6 * hex_size).
	var norm_bytes := PackedByteArray()
	norm_bytes.resize(total * 2)
	if has_hm:
		var dx_world := maxf(bounds.size.x / float(hm_w), 0.1)
		var dy_world := maxf(bounds.size.y / float(hm_h), 0.1)
		var h_scale := 2.60 * _hex_size
		var inv_2dx := h_scale / (2.0 * dx_world)
		var inv_2dy := h_scale / (2.0 * dy_world)
		for py in range(_field_h):
			var v := (float(py) + 0.5) / float(_field_h)
			var hy := clampi(int(floor(v * float(hm_h))), 0, maxi(hm_h - 1, 0))
			var hy_u := maxi(hy - 1, 0)
			var hy_d := mini(hy + 1, maxi(hm_h - 1, 0))
			var row_off := py * _field_w
			for px in range(_field_w):
				var u := (float(px) + 0.5) / float(_field_w)
				var hx := clampi(int(floor(u * float(hm_w))), 0, maxi(hm_w - 1, 0))
				var hx_l := (hx - 1 + hm_w) % hm_w
				var hx_r := (hx + 1) % hm_w
				var sx := (hbuf[hy * hm_w + hx_r] - hbuf[hy * hm_w + hx_l]) * inv_2dx
				var sy := (hbuf[hy_d * hm_w + hx] - hbuf[hy_u * hm_w + hx]) * inv_2dy
				var inv_len := 1.0 / sqrt(sx * sx + sy * sy + 1.0)
				var nx := clampf(-sx * inv_len, -1.0, 1.0)
				var ny := clampf(-sy * inv_len, -1.0, 1.0)
				var ni := (row_off + px) * 2
				norm_bytes[ni] = int(round((nx * 0.5 + 0.5) * 255.0))
				norm_bytes[ni + 1] = int(round((ny * 0.5 + 0.5) * 255.0))
	else:
		norm_bytes.fill(128)
	_terrain_normal_img = Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RG8, norm_bytes)


func _precompute_active_cells_lut(map: MapData) -> void:
	var terr_arr := map.terrain_arr
	var vit_arr := map.vegetation_vitality_arr
	var moist_arr := map.moisture_arr
	var temp_arr := map.temp_arr
	var snow_arr := map.snow_cover_arr
	var pack_arr := map.snowpack_arr
	var has_vit := vit_arr.size()
	var has_moist := moist_arr.size()
	var has_temp := temp_arr.size()
	var has_snow := snow_arr.size()
	var has_pack := pack_arr.size()

	for i in range(_active_cells_unique.size()):
		var cell := _active_cells_unique[i]
		var b := int(terr_arr[cell])
		var vit := float(vit_arr[cell]) if cell < has_vit else 0.7
		var moist := float(moist_arr[cell]) if cell < has_moist else 0.5
		var temp := float(temp_arr[cell]) if cell < has_temp else 0.55
		var snow := float(snow_arr[cell]) if cell < has_snow else 0.0
		if cell < has_pack:
			snow = maxf(snow, float(pack_arr[cell]))

		var eco_col := _biome_grass_color(b, temp, moist, vit)
		var frost_w := clampf((snow - 0.01) / 0.08, 0.0, 1.0)
		eco_col = eco_col.lerp(Color(0.68, 0.64, 0.48), frost_w * 0.75)
		_cell_col_r[cell] = int(round(clampf(eco_col.r, 0.0, 1.0) * 255.0))
		_cell_col_g[cell] = int(round(clampf(eco_col.g, 0.0, 1.0) * 255.0))
		_cell_col_b[cell] = int(round(clampf(eco_col.b, 0.0, 1.0) * 255.0))

		var suit := _biome_grass_suitability(b)
		var snow_free := 1.0 - clampf((snow - 0.025) / 0.08, 0.0, 1.0)
		var temp_ok := clampf((temp - 0.08) / 0.14, 0.0, 1.0)
		var env_ok := snow_free * temp_ok
		if suit.x <= 0.01 or env_ok <= 0.01:
			_cell_dens[cell] = 0.0
			_cell_height[cell] = 0.0
			_cell_hue_dry[cell] = 0
			_cell_env_ok[cell] = 0
			continue

		var vit_factor := clampf((vit - 0.12) / 0.58, 0.0, 1.0)
		_cell_dens[cell] = clampf(suit.x * vit_factor * env_ok, 0.0, 1.0)

		var moist_h := mix_f(0.46, 1.22, clampf((moist - 0.14) / 0.62, 0.0, 1.0))
		var temp_cold_w := clampf((temp - 0.10) / 0.38, 0.0, 1.0)
		var temp_warm_boost := clampf((temp - 0.45) / 0.35, 0.0, 1.0) * 0.12
		var dry_heat_stress := clampf((temp - 0.82) / 0.18, 0.0, 1.0) * clampf((0.40 - moist) / 0.30, 0.0, 1.0)
		var temp_h := mix_f(0.45, 1.0, temp_cold_w) + temp_warm_boost - dry_heat_stress * 0.20
		var vit_h := mix_f(0.48, 1.08, vit_factor)
		var snow_h := mix_f(0.35, 1.0, snow_free)
		_cell_height[cell] = clampf((suit.y * moist_h * temp_h * vit_h * snow_h) / 1.4, 0.0, 1.0)

		var green_support := clampf((moist - 0.20) / 0.45, 0.0, 1.0) * vit_factor * env_ok
		var hue_dry := clampf(mix_f(1.0 - green_support, suit.z, 0.45), 0.0, 1.0)
		_cell_hue_dry[cell] = int(round(hue_dry * 255.0))
		_cell_env_ok[cell] = int(round(clampf(env_ok, 0.0, 1.0) * 255.0))


func _write_active_grass_slice(start_i: int, end_i: int) -> void:
	for i in range(start_i, end_i):
		var idx := _active_pix_off[i]
		var cell := _active_cell_idx[i]
		var lm := _active_land_mask[i]
		_color_bytes[idx] = _cell_col_r[cell]
		_color_bytes[idx + 1] = _cell_col_g[cell]
		_color_bytes[idx + 2] = _cell_col_b[cell]
		_color_bytes[idx + 3] = 255

		var dens := _cell_dens[cell] * lm
		if dens <= 0.005:
			_field_bytes[idx] = 0
			_field_bytes[idx + 1] = 0
			_field_bytes[idx + 2] = 0
			_field_bytes[idx + 3] = 0
			continue
		var shore_h := 0.35 + 0.65 * lm
		var hm := _cell_height[cell] * shore_h
		_field_bytes[idx] = int(round(dens * 255.0))
		_field_bytes[idx + 1] = int(round(hm * 255.0))
		_field_bytes[idx + 2] = _cell_hue_dry[cell]
		_field_bytes[idx + 3] = _cell_env_ok[cell]


func _start_incremental_grass_refresh() -> void:
	if _map_ref == null or _field_w <= 0 or _field_h <= 0:
		return
	_precompute_active_cells_lut(_map_ref)
	_refresh_cursor = 0
	_refresh_active = true
	_step_incremental_grass_refresh()


func _step_incremental_grass_refresh() -> void:
	var n := _active_pix_off.size()
	if n <= 0:
		_refresh_active = false
		return
	var end_i := mini(_refresh_cursor + _REFRESH_PIXELS_PER_FRAME, n)
	_write_active_grass_slice(_refresh_cursor, end_i)
	_refresh_cursor = end_i
	if _refresh_cursor >= n:
		_refresh_active = false
		var f_img := Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RGBA8, _field_bytes)
		var c_img := Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RGBA8, _color_bytes)
		if _shell_field_tex != null:
			_shell_field_tex.update(f_img)
		if _shell_color_tex != null:
			_shell_color_tex.update(c_img)
		RenderingServer.call_on_render_thread(
			_upload_grass_field_on_render_thread.bind(f_img, c_img))


func _bake_dynamic_grass_field_images(map: MapData) -> Dictionary:
	if _field_w <= 0 or _field_h <= 0:
		return {}
	_precompute_active_cells_lut(map)
	_write_active_grass_slice(0, _active_pix_off.size())
	return {
		"field": Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RGBA8, _field_bytes),
		"color": Image.create_from_data(_field_w, _field_h, false, Image.FORMAT_RGBA8, _color_bytes),
	}


static func _biome_grass_color(b: int, temp: float, moist: float, vit: float) -> Color:
	# Distinct ecological sRGB base colors per biome (aligned with terrain palette).
	var lush := Color(0.40, 0.64, 0.22)
	var dry := Color(0.76, 0.66, 0.30)
	match b:
		3, 29, 22: # B_GRASSLAND, B_FLOODPLAIN, B_DELTA — bright emerald meadow
			lush = Color(0.42, 0.68, 0.22)
			dry = Color(0.72, 0.67, 0.30)
		2, 23: # B_PLAIN, B_OASIS — sunlit yellow-green plain
			lush = Color(0.52, 0.69, 0.26)
			dry = Color(0.80, 0.71, 0.34)
		12: # B_SAVANNA — warm golden savanna grass
			lush = Color(0.68, 0.67, 0.25)
			dry = Color(0.86, 0.72, 0.32)
		14: # B_STEPPE — ochre/wheat dry steppe
			lush = Color(0.62, 0.62, 0.28)
			dry = Color(0.82, 0.69, 0.36)
		10, 16, 28: # B_SWAMP, B_MANGROVE, B_MOOR — deep blue-green sedge
			lush = Color(0.28, 0.56, 0.28)
			dry = Color(0.54, 0.56, 0.30)
		4, 11: # B_FOREST, B_JUNGLE — rich woodland fern green
			lush = Color(0.30, 0.58, 0.20)
			dry = Color(0.58, 0.56, 0.26)
		5, 15, 27: # B_HILL, B_SHRUBLAND, B_CHAPARRAL — warm olive highland
			lush = Color(0.50, 0.60, 0.25)
			dry = Color(0.76, 0.62, 0.34)
		13: # B_TAIGA — cool pine-moss green
			lush = Color(0.34, 0.52, 0.28)
			dry = Color(0.58, 0.54, 0.34)
		8: # B_TUNDRA — muted lichen / brownish-olive tundra
			lush = Color(0.48, 0.52, 0.34)
			dry = Color(0.64, 0.54, 0.38)
		_:
			lush = Color(0.56, 0.60, 0.30)
			dry = Color(0.76, 0.66, 0.38)

	var green_w := clampf((moist - 0.18) / 0.50, 0.0, 1.0) * clampf((vit - 0.10) / 0.60, 0.0, 1.0)
	var c := dry.lerp(lush, green_w)
	# Cold regions shift toward cool olive-grey; stressed low-vitality shifts toward dry straw.
	var cold_w := 1.0 - clampf((temp - 0.18) / 0.28, 0.0, 1.0)
	c = c.lerp(Color(0.52, 0.54, 0.40), cold_w * 0.45)
	var stress_w := 1.0 - clampf((vit - 0.10) / 0.45, 0.0, 1.0)
	c = c.lerp(Color(0.70, 0.60, 0.36), stress_w * 0.55)
	return c


static func mix_f(a: float, b: float, t: float) -> float:
	return a + (b - a) * t


static func _biome_grass_suitability(b: int) -> Vector3:
	# Strictly restrict grass generation to open grass/plain/steppe/savanna/floodplain/delta biomes.
	# Returns Vector3(density, biome_height_base, dry_hue_bias); all other biomes return ZERO.
	# biome_height_base is further modulated by local moisture, temperature, vitality and snow.
	match b:
		29, 22: # B_FLOODPLAIN, B_DELTA — fertile riparian tall meadow / reed-grass
			return Vector3(1.00, 1.28, 0.10)
		12: # B_SAVANNA — tall tropical elephant-grass savanna
			return Vector3(0.88, 1.12, 0.72)
		3: # B_GRASSLAND — lush temperate meadow
			return Vector3(1.00, 0.95, 0.18)
		2: # B_PLAIN — open medium-short grass plain
			return Vector3(0.92, 0.72, 0.30)
		14: # B_STEPPE — short arid steppe grass
			return Vector3(0.78, 0.48, 0.80)
		_:
			return Vector3.ZERO


# ─── Render-thread RenderingDevice lifecycle ──────────────────────────────

func _ensure_rd_on_render_thread() -> bool:
	if _rd_ready:
		return true
	if _rd_failed:
		return false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		_rd_failed = true
		return false

	_gen_shader_rid = _compile_compute_shader(GENERATE_GLSL_PATH)
	_unpack_shader_rid = _compile_compute_shader(UNPACK_GLSL_PATH)
	if not _gen_shader_rid.is_valid() or not _unpack_shader_rid.is_valid():
		_rd_failed = true
		return false
	_gen_pipeline_rid = _rd.compute_pipeline_create(_gen_shader_rid)
	_unpack_pipeline_rid = _rd.compute_pipeline_create(_unpack_shader_rid)

	var s_state := RDSamplerState.new()
	s_state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s_state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	s_state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT
	s_state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler_rid = _rd.sampler_create(s_state)

	var fb_fmt := RDTextureFormat.new()
	fb_fmt.width = 1
	fb_fmt.height = 1
	fb_fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fb_fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fb_fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_fallback_tex_rid = _rd.texture_create(fb_fmt, RDTextureView.new(), [PackedByteArray([128, 128, 128, 255])])

	var zero_gen := PackedByteArray()
	zero_gen.resize(7 * 16)
	_gen_ubo_rid = _rd.uniform_buffer_create(zero_gen.size(), zero_gen)
	var zero_unpack := PackedByteArray()
	zero_unpack.resize(9 * 16)
	_unpack_ubo_rid = _rd.uniform_buffer_create(zero_unpack.size(), zero_unpack)

	_rd_ready = true
	return true


func _compile_compute_shader(res_path: String) -> RID:
	var raw := FileAccess.get_file_as_string(res_path)
	if raw.is_empty():
		push_error("[GrassComputeLayer] Failed to read compute shader: %s" % res_path)
		return RID()
	# Strip #[compute] Godot resource marker if present before passing to RDShaderSource.
	var body := raw.replace("#[compute]\n", "").replace("#[compute]\r\n", "")
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.set_stage_source(RenderingDevice.SHADER_STAGE_COMPUTE, body)
	var spirv := _rd.shader_compile_spirv_from_source(src)
	var err := spirv.get_stage_compile_error(RenderingDevice.SHADER_STAGE_COMPUTE)
	if not err.is_empty():
		push_error("[GrassComputeLayer] Compile error in %s:\n%s" % [res_path, err])
		return RID()
	return _rd.shader_create_from_spirv(spirv)


func _upload_grass_field_on_render_thread(field_img: Image, color_img: Image, normal_img: Image = null) -> void:
	if not _ensure_rd_on_render_thread() or field_img == null or color_img == null:
		return
	if _grass_field_rid.is_valid():
		_rd.free_rid(_grass_field_rid)
		_grass_field_rid = RID()
	if _grass_color_rid.is_valid():
		_rd.free_rid(_grass_color_rid)
		_grass_color_rid = RID()
	var fmt := RDTextureFormat.new()
	fmt.width = field_img.get_width()
	fmt.height = field_img.get_height()
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	_grass_field_rid = _rd.texture_create(fmt, RDTextureView.new(), [field_img.get_data()])
	_grass_color_rid = _rd.texture_create(fmt, RDTextureView.new(), [color_img.get_data()])
	if normal_img != null:
		if _terrain_normal_rid.is_valid():
			_rd.free_rid(_terrain_normal_rid)
			_terrain_normal_rid = RID()
		var nfmt := RDTextureFormat.new()
		nfmt.width = normal_img.get_width()
		nfmt.height = normal_img.get_height()
		nfmt.format = RenderingDevice.DATA_FORMAT_R8G8_UNORM
		nfmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
		nfmt.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
		_terrain_normal_rid = _rd.texture_create(nfmt, RDTextureView.new(), [normal_img.get_data()])


func _ensure_targets_on_render_thread(target_size: Vector2i) -> void:
	if _out_size == target_size and _atomic_ssbo_rid.is_valid() and _output_image_rid.is_valid():
		return
	if _atomic_ssbo_rid.is_valid():
		_rd.free_rid(_atomic_ssbo_rid)
	if _output_image_rid.is_valid():
		_output_tex_rd.texture_rd_rid = RID()
		_rd.free_rid(_output_image_rid)

	_out_size = target_size
	_atomic_ssbo_bytes = target_size.x * target_size.y * 4
	var empty_buf := PackedByteArray()
	empty_buf.resize(_atomic_ssbo_bytes)
	_atomic_ssbo_rid = _rd.storage_buffer_create(_atomic_ssbo_bytes, empty_buf)

	var out_fmt := RDTextureFormat.new()
	out_fmt.width = target_size.x
	out_fmt.height = target_size.y
	out_fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	out_fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	out_fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_output_image_rid = _rd.texture_create(out_fmt, RDTextureView.new())
	_output_tex_rd.texture_rd_rid = _output_image_rid


func _dispatch_on_render_thread(data: Dictionary) -> void:
	if not _ensure_rd_on_render_thread() or not _grass_field_rid.is_valid():
		return
	var target_size: Vector2i = data["target_size"]
	_ensure_targets_on_render_thread(target_size)

	var cam_rect: Rect2 = data["cam_rect"]
	var wb: Rect2 = data["world_bounds"]
	var wd: Vector4 = data["wind_domain"]

	var wind_rd := _resolve_rd_tex(data["wind_rs_rid"])
	var wl_rd := _resolve_rd_tex(data["wl_rs_rid"])
	var cs_rd := _resolve_rd_tex(data["cs_rs_rid"])
	var wind_ok: bool = bool(data["wind_bound"]) and wind_rd != _fallback_tex_rid
	var wl_ok: bool = bool(data["wl_bound"]) and wl_rd != _fallback_tex_rid
	var cs_ok: bool = bool(data["cs_bound"]) and cs_rd != _fallback_tex_rid

	var gen_floats := PackedFloat32Array([
		cam_rect.position.x, cam_rect.position.y, cam_rect.size.x, cam_rect.size.y,
		wb.position.x, wb.position.y, wb.size.x, wb.size.y,
		wd.x, wd.y, wd.z, wd.w,
		0.0, float(data["wrap_period_x"]), float(data["wind_phase"]), float(data["wind_time"]),
		float(target_size.x), float(target_size.y), float(data["zoom_fade"]), 1.0 if wind_ok else 0.0,
		float(data["world_tile_size"]), float(data["max_blades"]), float(data["blade_h_px"]), float(data["blade_w_px"]),
		float(data["wind_bend_px"]), float(data["sway_amp_px"]), float(data["density_scale"]), float(data["camera_zoom"]),
	])
	var gen_bytes := gen_floats.to_byte_array()
	_rd.buffer_update(_gen_ubo_rid, 0, gen_bytes.size(), gen_bytes)

	var sdir: Vector3 = data["sun_dir"]
	var unpack_floats := PackedFloat32Array([
		cam_rect.position.x, cam_rect.position.y, cam_rect.size.x, cam_rect.size.y,
		wb.position.x, wb.position.y, wb.size.x, wb.size.y,
		0.0, float(data["wrap_period_x"]), 1.0 if wl_ok else 0.0, float(data["wl_scale"]),
		1.0 if cs_ok else 0.0, float(data["cs_strength"]), float(data["cs_wrap_origin"]), float(data["cs_wrap_period"]),
		float(target_size.x), float(target_size.y), float(data["zoom_fade"]), float(data["tod_exposure"]),
		float(data["brightness_gain"]), float(data["saturation_gain"]), float(data["tip_warm_shift"]), float(data["patch_contrast"]),
		float(data["root_alpha"]), float(data["tip_alpha"]), float(data["min_light_floor"]), float(data["aa_strength"]),
		sdir.x, sdir.y, sdir.z, float(data["sun_sss_strength"]),
		float(data["root_ao_strength"]), float(data["wind_time"]), 0.0, 0.0,
	])
	var unpack_bytes := unpack_floats.to_byte_array()
	_rd.buffer_update(_unpack_ubo_rid, 0, unpack_bytes.size(), unpack_bytes)

	_rd.buffer_clear(_atomic_ssbo_rid, 0, _atomic_ssbo_bytes)

	# Pass 1: Generate & atomicMax depth rasterize
	var gen_u0 := _make_storage_uniform(0, _atomic_ssbo_rid)
	var gen_u1 := _make_sampler_uniform(1, _grass_field_rid)
	var gen_u2 := _make_sampler_uniform(2, wind_rd)
	var gen_u3 := _make_ubo_uniform(3, _gen_ubo_rid)
	var gen_set := _rd.uniform_set_create([gen_u0, gen_u1, gen_u2, gen_u3], _gen_shader_rid, 0)

	var cl1 := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl1, _gen_pipeline_rid)
	_rd.compute_list_bind_uniform_set(cl1, gen_set, 0)
	_rd.compute_list_dispatch(cl1, int(ceili(float(target_size.x) / 16.0)), int(ceili(float(target_size.y) / 16.0)), 1)
	_rd.compute_list_end()

	# Pass 2: Unpack, shade & AA -> Texture2DRD
	var un_u0 := _make_storage_uniform(0, _atomic_ssbo_rid)
	var un_u1 := _make_sampler_uniform(1, _grass_field_rid)
	var un_u2 := _make_sampler_uniform(2, wl_rd)
	var un_u3 := _make_sampler_uniform(3, cs_rd)
	var un_u4 := _make_image_uniform(4, _output_image_rid)
	var un_u5 := _make_ubo_uniform(5, _unpack_ubo_rid)
	var un_u6 := _make_sampler_uniform(6, _grass_color_rid if _grass_color_rid.is_valid() else _fallback_tex_rid)
	var un_u7 := _make_sampler_uniform(7, _terrain_normal_rid if _terrain_normal_rid.is_valid() else _fallback_tex_rid)
	var unpack_set := _rd.uniform_set_create([un_u0, un_u1, un_u2, un_u3, un_u4, un_u5, un_u6, un_u7], _unpack_shader_rid, 0)

	var cl2 := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl2, _unpack_pipeline_rid)
	_rd.compute_list_bind_uniform_set(cl2, unpack_set, 0)
	_rd.compute_list_dispatch(cl2, int(ceili(float(target_size.x) / 8.0)), int(ceili(float(target_size.y) / 8.0)), 1)
	_rd.compute_list_end()

	_rd.free_rid(gen_set)
	_rd.free_rid(unpack_set)


func _resolve_rd_tex(rs_rid: RID) -> RID:
	if not rs_rid.is_valid():
		return _fallback_tex_rid
	var rd_rid := RenderingServer.texture_get_rd_texture(rs_rid)
	return rd_rid if rd_rid.is_valid() else _fallback_tex_rid


func _make_storage_uniform(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.binding = binding
	u.add_id(rid)
	return u


func _make_ubo_uniform(binding: int, rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	u.binding = binding
	u.add_id(rid)
	return u


func _make_sampler_uniform(binding: int, tex_rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(_sampler_rid)
	u.add_id(tex_rid)
	return u


func _make_image_uniform(binding: int, img_rid: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(img_rid)
	return u


func _free_rd_resources() -> void:
	if _rd == null:
		return
	if _output_tex_rd != null:
		_output_tex_rd.texture_rd_rid = RID()
	for rid in [
		_gen_pipeline_rid, _unpack_pipeline_rid,
		_gen_shader_rid, _unpack_shader_rid,
		_sampler_rid, _fallback_tex_rid, _grass_field_rid, _grass_color_rid, _terrain_normal_rid,
		_gen_ubo_rid, _unpack_ubo_rid,
		_atomic_ssbo_rid, _output_image_rid,
	]:
		if rid.is_valid():
			_rd.free_rid(rid)
	_rd_ready = false


# ─── In-Game Live Parameter Tuner (Press F9 to Toggle, A/B Compute vs Shell) ──

const _TUNER_DEFAULTS := {
	"enabled": true,
	"grass_mode": 1,
	"min_visual_quality": 1,
	"resolution_scale": 1.00,
	"blade_height_px": 15.00,
	"blade_width_px": 1.50,
	"max_blades_per_tile": 48,
	"density_scale": 0.95,
	"world_tile_ratio": 0.12,
	"zoom_fade_start": 1.85,
	"zoom_fade_full": 3.20,
	"wind_bend_px": 18.50,
	"sway_amp_px": 1.00,
	"brightness_gain": 0.75,
	"saturation_gain": 0.90,
	"tip_warm_shift": 0.13,
	"patch_contrast": 1.95,
	"root_alpha": 0.14,
	"tip_alpha": 0.62,
	"min_light_floor": 0.09,
	"aa_strength": 0.85,
	"root_ao_strength": 0.84,
	"sun_sss_strength": 0.75,
}

const _SHELL_DEFAULTS := {
	"shell_count": 10,
	"shell_height_world": 4.5,
	"tuft_density": 1.65,
	"blade_thickness": 0.62,
	"blade_taper": 1.15,
	"density_scale": 1.0,
	"wind_bend_world": 3.2,
	"sway_amp_world": 0.85,
	"brightness_gain": 1.05,
	"saturation_gain": 1.0,
	"root_ao": 0.68,
	"tip_warm_shift": 0.08,
	"patch_contrast": 0.75,
	"root_alpha": 0.45,
	"tip_alpha": 0.88,
	"edge_softness": 0.14,
	"min_light_floor": 0.22,
}


func _toggle_tuner_panel() -> void:
	if _tuner_layer == null or not is_instance_valid(_tuner_layer):
		_build_tuner_panel()
		_tuner_layer.visible = true
	else:
		_tuner_layer.visible = not _tuner_layer.visible
	if _tuner_layer != null and _tuner_layer.visible:
		_sync_tuner_controls()
		_update_tuner_status(_out_size)


func _set_grass_mode(mode: int) -> void:
	grass_mode = clampi(mode, 0, 2)
	enabled = (grass_mode != 0)
	_sync_tuner_controls()
	_refresh_visibility()


func _add_tuner_sliders(parent: VBoxContainer, specs: Array, target: Object, store: Dictionary) -> void:
	for spec in specs:
		if spec[0] == "section":
			var sec := Label.new()
			sec.text = String(spec[1])
			sec.add_theme_font_size_override("font_size", 12)
			sec.add_theme_color_override("font_color", Color(0.95, 0.86, 0.55))
			parent.add_child(sec)
			continue
		var prop: String = spec[1]
		var label_text: String = spec[2]
		var min_v: float = spec[3]
		var max_v: float = spec[4]
		var step_v: float = spec[5]
		var is_int: bool = spec[6]

		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 1)
		parent.add_child(row)

		var top := HBoxContainer.new()
		row.add_child(top)
		var name_lbl := Label.new()
		name_lbl.text = label_text
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 12)
		top.add_child(name_lbl)

		var val_lbl := Label.new()
		val_lbl.add_theme_font_size_override("font_size", 12)
		val_lbl.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
		top.add_child(val_lbl)

		var slider := HSlider.new()
		slider.min_value = min_v
		slider.max_value = max_v
		slider.step = step_v
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(slider)

		slider.value_changed.connect(func(v: float) -> void:
			val_lbl.text = "%d" % int(round(v)) if is_int else "%.2f" % v
			if _tuner_syncing or target == null:
				return
			if is_int:
				target.set(prop, int(round(v)))
			else:
				target.set(prop, v)
			_refresh_visibility()
		)
		store[prop] = {"slider": slider, "label": val_lbl, "is_int": is_int}


func _build_tuner_panel() -> void:
	_ensure_sprite()
	_tuner_layer = CanvasLayer.new()
	_tuner_layer.name = "GrassComputeTunerLayer"
	_tuner_layer.layer = 128
	get_tree().root.add_child(_tuner_layer)

	_tuner_panel = PanelContainer.new()
	_tuner_panel.anchor_left = 0.0
	_tuner_panel.anchor_right = 0.0
	_tuner_panel.anchor_top = 0.0
	_tuner_panel.anchor_bottom = 0.0
	_tuner_panel.offset_left = 16.0
	_tuner_panel.offset_right = 376.0
	_tuner_panel.offset_top = 72.0
	_tuner_panel.offset_bottom = 700.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.09, 0.11, 0.90)
	style.border_color = Color(0.45, 0.65, 0.42, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	_tuner_panel.add_theme_stylebox_override("panel", style)
	_tuner_layer.add_child(_tuner_panel)

	var root_vb := VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 6)
	_tuner_panel.add_child(root_vb)

	var header := HBoxContainer.new()
	root_vb.add_child(header)
	var title := Label.new()
	title.text = "草地实时调试 A/B (F9 收起)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.82, 0.96, 0.78))
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "×"
	close_btn.custom_minimum_size = Vector2(26, 24)
	close_btn.pressed.connect(func() -> void:
		if _tuner_layer != null:
			_tuner_layer.visible = false
	)
	header.add_child(close_btn)

	_tuner_status_label = Label.new()
	_tuner_status_label.add_theme_font_size_override("font_size", 11)
	_tuner_status_label.add_theme_color_override("font_color", Color(0.75, 0.80, 0.85))
	root_vb.add_child(_tuner_status_label)

	# Mode switcher: Off / Compute / Shell
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	root_vb.add_child(mode_row)
	_tuner_mode_buttons.clear()
	var mode_names := ["关闭", "Compute 草", "Shell 壳层草"]
	for i in range(3):
		var mb := Button.new()
		mb.text = mode_names[i]
		mb.toggle_mode = true
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		mb.pressed.connect(func() -> void:
			_set_grass_mode(idx)
		)
		mode_row.add_child(mb)
		_tuner_mode_buttons.append(mb)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_vb.add_child(scroll)

	var list_vb := VBoxContainer.new()
	list_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vb.add_theme_constant_override("separation", 6)
	scroll.add_child(list_vb)

	# Shared zoom & quality gates
	var shared_specs := [
		["section", "── 通用缩放与画质门控 ──"],
		["slider", "zoom_fade_start", "淡入起始缩放", 0.60, 5.00, 0.05, false],
		["slider", "zoom_fade_full", "完全显现缩放", 1.00, 6.00, 0.05, false],
		["slider", "min_visual_quality", "最低画质门槛", 0.0, 2.0, 1.0, true],
	]
	_add_tuner_sliders(list_vb, shared_specs, self, _tuner_controls)

	# Compute mode sliders
	_tuner_compute_box = VBoxContainer.new()
	_tuner_compute_box.add_theme_constant_override("separation", 5)
	list_vb.add_child(_tuner_compute_box)
	var compute_specs := [
		["section", "── Compute 形态与密度 ──"],
		["slider", "resolution_scale", "分辨率倍率", 0.30, 1.00, 0.05, false],
		["slider", "blade_height_px", "草叶高度 (px)", 2.0, 28.0, 0.5, false],
		["slider", "blade_width_px", "草叶宽度 (px)", 1.0, 3.0, 0.5, false],
		["slider", "max_blades_per_tile", "单格最大草数", 4.0, 48.0, 1.0, true],
		["slider", "density_scale", "密度倍率", 0.15, 2.50, 0.05, false],
		["slider", "world_tile_ratio", "草格间距比", 0.12, 0.65, 0.01, false],
		["section", "── Compute 色彩 / 光照 / AO / 风 ──"],
		["slider", "brightness_gain", "整体明度", 0.40, 2.20, 0.05, false],
		["slider", "saturation_gain", "饱和度", 0.20, 1.80, 0.05, false],
		["slider", "tip_warm_shift", "草尖暖黄偏移", 0.00, 0.25, 0.01, false],
		["slider", "patch_contrast", "草甸斑纹对比", 0.00, 2.00, 0.05, false],
		["slider", "root_ao_strength", "草根 AO 深度", 0.00, 1.00, 0.02, false],
		["slider", "sun_sss_strength", "阳光透射 / 光泽", 0.00, 1.20, 0.05, false],
		["slider", "root_alpha", "草根透明度", 0.00, 1.00, 0.02, false],
		["slider", "tip_alpha", "草尖透明度", 0.00, 1.00, 0.02, false],
		["slider", "min_light_floor", "暗部最低亮度", 0.05, 0.80, 0.02, false],
		["slider", "aa_strength", "边缘抗锯齿强度", 0.00, 0.85, 0.02, false],
		["slider", "wind_bend_px", "风吹倒伏幅度", 0.0, 24.0, 0.5, false],
		["slider", "sway_amp_px", "微颤摆幅", 0.0, 6.0, 0.25, false],
	]
	_add_tuner_sliders(_tuner_compute_box, compute_specs, self, _tuner_controls)

	# Shell mode sliders
	_tuner_shell_box = VBoxContainer.new()
	_tuner_shell_box.add_theme_constant_override("separation", 5)
	list_vb.add_child(_tuner_shell_box)
	var shell_specs := [
		["section", "── Shell 壳层形态与密度 ──"],
		["slider", "shell_count", "壳层数量", 2.0, 20.0, 1.0, true],
		["slider", "shell_height_world", "壳层高度 (世界)", 0.5, 16.0, 0.25, false],
		["slider", "tuft_density", "草丛密度频率", 0.40, 4.50, 0.05, false],
		["slider", "blade_thickness", "草叶粗细", 0.20, 1.30, 0.02, false],
		["slider", "blade_taper", "草尖锥度", 0.30, 2.50, 0.05, false],
		["slider", "density_scale", "生态覆盖倍率", 0.15, 2.50, 0.05, false],
		["slider", "edge_softness", "边缘柔化", 0.02, 0.40, 0.01, false],
		["section", "── Shell 色彩 / AO / 风 ──"],
		["slider", "brightness_gain", "整体明度", 0.40, 2.20, 0.05, false],
		["slider", "saturation_gain", "饱和度", 0.20, 1.80, 0.05, false],
		["slider", "root_ao", "草根亮度 (防黑点)", 0.20, 1.10, 0.02, false],
		["slider", "tip_warm_shift", "草尖暖黄偏移", 0.00, 0.25, 0.01, false],
		["slider", "patch_contrast", "草甸斑块对比", 0.00, 1.00, 0.05, false],
		["slider", "root_alpha", "草根透明度", 0.00, 1.00, 0.02, false],
		["slider", "tip_alpha", "草尖透明度", 0.00, 1.00, 0.02, false],
		["slider", "min_light_floor", "暗部最低亮度", 0.05, 0.80, 0.02, false],
		["slider", "wind_bend_world", "风吹倒伏幅度", 0.0, 12.0, 0.25, false],
		["slider", "sway_amp_world", "微颤摆幅", 0.0, 4.0, 0.10, false],
	]
	_add_tuner_sliders(_tuner_shell_box, shell_specs, _shell_layer, _tuner_shell_controls)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	root_vb.add_child(btn_row)

	var copy_btn := Button.new()
	copy_btn.text = "复制当前参数"
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_btn.pressed.connect(func() -> void:
		var summary := _format_tuner_params()
		DisplayServer.clipboard_set(summary)
		print("[GrassComputeLayer] Params copied:\n" + summary)
		copy_btn.text = "已复制到剪贴板!"
		get_tree().create_timer(1.5).timeout.connect(func() -> void:
			if is_instance_valid(copy_btn):
				copy_btn.text = "复制当前参数"
		)
	)
	btn_row.add_child(copy_btn)

	var reset_btn := Button.new()
	reset_btn.text = "恢复默认"
	reset_btn.pressed.connect(func() -> void:
		var keep_mode := grass_mode
		for k in _TUNER_DEFAULTS.keys():
			set(k, _TUNER_DEFAULTS[k])
		if _shell_layer != null:
			for sk in _SHELL_DEFAULTS.keys():
				_shell_layer.set(sk, _SHELL_DEFAULTS[sk])
		grass_mode = keep_mode
		enabled = (grass_mode != 0)
		_sync_tuner_controls()
		_refresh_visibility()
	)
	btn_row.add_child(reset_btn)

	_sync_tuner_controls()


func _sync_tuner_controls() -> void:
	_tuner_syncing = true
	for i in range(_tuner_mode_buttons.size()):
		_tuner_mode_buttons[i].button_pressed = (i == grass_mode)
	if _tuner_compute_box != null:
		_tuner_compute_box.visible = (grass_mode == 1)
	if _tuner_shell_box != null:
		_tuner_shell_box.visible = (grass_mode == 2)
	for k in _tuner_controls.keys():
		var ctrl: Dictionary = _tuner_controls[k]
		var v := float(get(k))
		ctrl["slider"].value = v
		ctrl["label"].text = "%d" % int(round(v)) if bool(ctrl["is_int"]) else "%.2f" % v
	if _shell_layer != null:
		for sk in _tuner_shell_controls.keys():
			var sctrl: Dictionary = _tuner_shell_controls[sk]
			var sv := float(_shell_layer.get(sk))
			sctrl["slider"].value = sv
			sctrl["label"].text = "%d" % int(round(sv)) if bool(sctrl["is_int"]) else "%.2f" % sv
	_tuner_syncing = false


func _update_tuner_status(target_size: Vector2i) -> void:
	if _tuner_status_label == null or not is_instance_valid(_tuner_status_label):
		return
	if _tuner_layer == null or not _tuner_layer.visible:
		return
	var mode_str := "OFF" if grass_mode == 0 else ("COMPUTE %dx%d" % [target_size.x, target_size.y] if grass_mode == 1 else "SHELL x%d" % (_shell_layer.shell_count if _shell_layer != null else 0))
	var warn := ""
	if not _world_ready:
		warn = " [地图未就绪]"
	elif _visual_quality < min_visual_quality:
		warn = " [画质Q%d<门槛%d,请调低门槛]" % [_visual_quality, min_visual_quality]
	elif grass_mode != 0 and _camera_zoom <= zoom_fade_start:
		warn = " [缩放%.2f<=起始%.2f,请拉近]" % [_camera_zoom, zoom_fade_start]
	var wt := 0.0
	if _surface_wind_source != null:
		wt = float(_surface_wind_source.get("_visual_time"))
	_tuner_status_label.text = "%s | zoom:%.2f | wt:%.1f | Q:%d%s" % [
		mode_str, _camera_zoom, wt, _visual_quality, warn
	]


func _format_tuner_params() -> String:
	var lines: PackedStringArray = []
	var mode_name := "OFF" if grass_mode == 0 else ("COMPUTE" if grass_mode == 1 else "SHELL")
	lines.append("# Grass Mode: %s (grass_mode = %d)" % [mode_name, grass_mode])
	lines.append("zoom_fade_start = %.2f" % zoom_fade_start)
	lines.append("zoom_fade_full = %.2f" % zoom_fade_full)
	lines.append("min_visual_quality = %d" % min_visual_quality)
	if grass_mode == 2 and _shell_layer != null:
		for sk in _SHELL_DEFAULTS.keys():
			var sv = _shell_layer.get(sk)
			lines.append("%s = %.2f" % [sk, sv] if sv is float else "%s = %s" % [sk, str(sv)])
	else:
		for k in _TUNER_DEFAULTS.keys():
			if k in ["enabled", "grass_mode", "zoom_fade_start", "zoom_fade_full", "min_visual_quality"]:
				continue
			var val = get(k)
			lines.append("%s = %.2f" % [k, val] if val is float else "%s = %s" % [k, str(val)])
	return "\n".join(lines)
