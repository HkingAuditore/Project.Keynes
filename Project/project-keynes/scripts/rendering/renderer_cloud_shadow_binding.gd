extends RefCounted

static func _visual_tiles_active(host) -> bool:

	return host._world != null and host._world.visual_tiles != null \
		and bool(host._world.visual_tiles.ready) \
		and String(host._world.visual_tiles.layout.mode) == "tiled"


static func _cloud_shadow_direct_active(host) -> bool:

	return host.CloudShadowFieldScript.direct_mode_for_quality(
		host.visual_quality,
		OS.has_feature("mobile") or OS.has_feature("web"),
		host._mobile_quality_tier_define)


static func _configure_cloud_shadow_field(host) -> void:

	if host._cloud_shadow_field == null:
		return
	if host._weather_layer != null and not host._cloud_shadow_field.wind_lut_changed.is_connected(host._weather_layer.set_wind_luts):
		host._cloud_shadow_field.wind_lut_changed.connect(host._weather_layer.set_wind_luts)
	if not host._cloud_shadow_field.weather_source_changed.is_connected(host._push_cloud_shadow_material_inputs):
		host._cloud_shadow_field.weather_source_changed.connect(host._push_cloud_shadow_material_inputs)
	if not host._cloud_shadow_field.lighting_tuning_changed.is_connected(host._push_cloud_shadow_material_inputs):
		host._cloud_shadow_field.lighting_tuning_changed.connect(host._push_cloud_shadow_material_inputs)
	host._cloud_shadow_field.configure_wind_inputs(host._world, host._map)
	if not host._graphics_details.cloud_shadow_enabled():
		host._cloud_shadow_field.clear_shadow_inputs()
		_push_cloud_shadow_material_inputs(host)
		return
	if host._world == null or host._map == null:
		host._cloud_shadow_field.clear_inputs()
		_push_cloud_shadow_material_inputs(host)
		return
	var tiled = _visual_tiles_active(host)
	var direct_mode := _cloud_shadow_direct_active(host)
	if host._shader_mat == null or host._shader_mat.shader == null \
			or not host._shader_mat.shader.code.contains("#define PK_CLOUD_SHADOW_DIRECT"):
		direct_mode = false
	host._cloud_shadow_field.configure(
		host._world.world_bounds,
		host._world,
		host._map,
		host._world.visual_tiles if tiled else null,
		host._wrap_period_x(),
		host.visual_quality,
		host._mobile_quality_tier_define,
		direct_mode,
		2.0 * host.hex_size)
	host._cloud_shadow_field.set_world_time(host._world_time)
	host._cloud_shadow_field.set_night_factor(host._tod_night_factor if host.day_night_enabled else 0.0)
	host._cloud_shadow_field.set_debug_view(host.cloud_shadow_debug_view)


static func _push_cloud_shadow_material_inputs(host) -> void:

	if host._cloud_shadow_field == null:
		return
	host.RendererLightingBindings.push_cloud_shadow_material_inputs(
		host._cloud_shadow_field,
		host._shader_mat,
		host._water_mat,
		host._cloud_shadow_field.get_ambient_weight(),
		host._cloud_shadow_field.get_water_scale(),
		host._building_visual_layer,
		host._resource_visual_layer,
		host._for_each_vegetation_layer,
		host._detail_family_layer,
		host._cloud_shadow_field.is_direct_mode() and host._graphics_details.cloud_shadow_enabled(),
		host.cloud_shadow_debug_mode)
	if is_instance_valid(host._forest_canopy_layer):
		host._forest_canopy_layer.sync_shared_textures_from_terrain_material(host._shader_mat)
	if is_instance_valid(host._grass_tuft_layer):
		host._grass_tuft_layer.sync_shared_textures_from_terrain_material(host._shader_mat)
	if is_instance_valid(host._grass_compute_layer):
		var cs_has_source: bool = host._cloud_shadow_field.has_weather_source()
		var cs_tex: Texture2D = host._cloud_shadow_field.get_field_texture() if cs_has_source else null
		var cs_direct: bool = host._cloud_shadow_field.is_direct_mode() and host._graphics_details.cloud_shadow_enabled()
		host._grass_compute_layer.set_cloud_shadow_field(
			cs_tex,
			cs_direct and cs_has_source,
			host._cloud_shadow_field.get_wrap_origin_uv(),
			host._cloud_shadow_field.get_wrap_period_uv(),
			host._cloud_shadow_field.get_strength())
