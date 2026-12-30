@tool
class_name MaterialCatalog
extends RefCounted

## Canonical catalog of artist-editable ShaderMaterial assets and runtime uniform filters.

const ENTRIES: Array[Dictionary] = [
	{
		"id": &"world_map",
		"label": "World Map (Terrain & GI)",
		"category": "Terrain & Water",
		"material_path": "res://materials/world_map_material.tres",
		"shader_path": "res://shaders/world_map.gdshader",
		"description": "Main hex terrain, hypsometric colors, hillshade, rivers, GI/AO, parchment.",
	},
	{
		"id": &"world_water",
		"label": "World Water",
		"category": "Terrain & Water",
		"material_path": "res://materials/world_water_material.tres",
		"shader_path": "res://shaders/world_map.gdshader",
		"description": "Ocean/lake/river water colors, waves, ripples, caustics, foam, reflections.",
	},
	{
		"id": &"world_sky",
		"label": "World Sky Background",
		"category": "Atmosphere & Lighting",
		"studio_visible": false,
		"material_path": "res://materials/world_sky_material.tres",
		"shader_path": "res://shaders/world_sky_background.gdshader",
		"description": "Sky backdrop behind the world map.",
	},
	{
		"id": &"world_lighting_composite",
		"label": "World Lighting Composite",
		"category": "Atmosphere & Lighting",
		"material_path": "res://materials/world_lighting_composite_material.tres",
		"shader_path": "res://shaders/world_lighting_composite.gdshader",
		"description": "Screen-space GI, AO, bent normal, and bounce lighting composite.",
	},
	{
		"id": &"world_gi_direct_radiance",
		"label": "Shared Lightmap: Direct Radiance",
		"category": "Atmosphere & Lighting",
		"studio_visible": false,
		"material_path": "res://materials/world_gi_direct_radiance_material.tres",
		"shader_path": "res://shaders/world_gi_direct_radiance.gdshader",
		"description": "Shared lightmap pass 1: direct sun/sky irradiance.",
	},
	{
		"id": &"world_gi_gather",
		"label": "Shared Lightmap: GI Gather & Bounce",
		"category": "Atmosphere & Lighting",
		"studio_visible": false,
		"material_path": "res://materials/world_gi_gather_material.tres",
		"shader_path": "res://shaders/world_gi_gather.gdshader",
		"description": "Shared lightmap pass 2/3: multi-bounce GI gather.",
	},
	{
		"id": &"cloud_shadow_field",
		"label": "云影场（形状与运动）",
		"category": "Atmosphere & Lighting",
		"material_path": "res://materials/cloud_shadow_field_material.tres",
		"shader_path": "res://shaders/cloud_shadow_field.gdshader",
		"description": "云影形状、覆盖、侵蚀、细节与平流速度。",
	},
	{
		"id": &"cloud_shadow_composite",
		"label": "云影照明（强度与光照）",
		"category": "Atmosphere & Lighting",
		"material_path": "res://materials/cloud_shadow_composite_material.tres",
		"shader_path": "res://shaders/cloud_shadow_composite.gdshader",
		"description": "统一控制云影强度、环境光权重和水面云影比例。",
	},
	{
		"id": &"weather_overlay",
		"label": "谷雾与内陆大气",
		"category": "Atmosphere & Lighting",
		"material_path": "res://materials/weather_overlay_material.tres",
		"shader_path": "res://shaders/weather_overlay_authoring.gdshader",
		"description": "谷雾阈值、厚度、运动、消光和内陆大气薄雾。",
	},
	{
		"id": &"map_post_composite",
		"label": "Map Post-Process (Bloom)",
		"category": "Atmosphere & Lighting",
		"material_path": "res://materials/map_post_composite_material.tres",
		"shader_path": "res://shaders/map_post_composite.gdshader",
		"description": "Fullscreen map bloom thresholds, strength, and radius.",
	},
	{
		"id": &"fog_of_war",
		"label": "Fog of War",
		"category": "Borders & Fog",
		"material_path": "res://materials/fog_of_war_material.tres",
		"shader_path": "res://shaders/fog_of_war.gdshader",
		"description": "Unexplored and shrouded map fog gradients and cloud veil.",
	},
	{
		"id": &"country_border",
		"label": "Country Borders",
		"category": "Borders & Fog",
		"material_path": "res://materials/country_border_material.tres",
		"shader_path": "res://shaders/country_border.gdshader",
		"description": "Political borders, frontier grain, and ribbon styling.",
	},
	{
		"id": &"district_border",
		"label": "District Borders",
		"category": "Borders & Fog",
		"material_path": "res://materials/district_border_material.tres",
		"shader_path": "res://shaders/district_border.gdshader",
		"description": "Administrative map ink seams and watercolor edges.",
	},
	{
		"id": &"district_surface",
		"label": "District Highlight",
		"category": "Borders & Fog",
		"material_path": "res://materials/district_surface_material.tres",
		"shader_path": "res://shaders/district_surface.gdshader",
		"description": "District hover and planning outlines.",
	},
	{
		"id": &"data_overlay",
		"label": "Data Overlay",
		"category": "Borders & Fog",
		"studio_visible": false,
		"material_path": "res://materials/data_overlay_material.tres",
		"shader_path": "res://shaders/data_overlay.gdshader",
		"description": "Map modes and cell data overlays.",
	},
	{
		"id": &"forest_canopy",
		"label": "树冠（树叶与树冠 AO）",
		"category": "Foliage & Resources",
		"material_path": "res://materials/forest_canopy_material.tres",
		"shader_path": "res://shaders/forest_canopy.gdshader",
		"description": "树冠颜色、法线、内部接触 AO 和动态光照。",
	},
	{
		"id": &"forest_canopy_shadow",
		"label": "树影（冠层投影）",
		"category": "Foliage & Resources",
		"material_path": "res://materials/forest_canopy_shadow_material.tres",
		"shader_path": "res://shaders/forest_canopy_shadow.gdshader",
		"description": "树冠投射到地面的阴影强度、长度和淡出。",
	},
	{
		"id": &"vegetation_ao",
		"label": "树下 AO 与软影",
		"category": "Foliage & Resources",
		"material_path": "res://materials/vegetation_ao_material.tres",
		"shader_path": "res://shaders/vegetation_ao_authoring.gdshader",
		"description": "普通植被的接地 AO、树下软影和枝叶接触 AO。",
	},
	{
		"id": &"grass_tuft",
		"label": "插片簇草（密度、AO与体积光）",
		"category": "Foliage & Resources",
		"material_path": "res://materials/grass_tuft_material.tres",
		"shader_path": "res://shaders/grass_tuft_instanced.gdshader",
		"description": "360° 插片簇草的密度、斑块、地表色彩贴合、根部 AO、落地接触影、3D 体积光与风动。",
	},
	{
		"id": &"resource_impostor",
		"label": "资源节点与动物",
		"category": "Foliage & Resources",
		"material_path": "res://materials/resource_impostor_material.tres",
		"shader_path": "res://shaders/resource_impostor.gdshader",
		"description": "资源节点、动物和鱼群的颜色、阴影、轮廓与气候响应。",
	},
	{
		"id": &"resource_ground_cover",
		"label": "地表覆盖与动物痕迹",
		"category": "Foliage & Resources",
		"material_path": "res://materials/resource_ground_cover_material.tres",
		"shader_path": "res://shaders/resource_ground_cover.gdshader",
		"description": "地表植物覆盖、斑块、地形贴合、动物足迹的浓度与细节。",
	},
	{
		"id": &"building_compound",
		"label": "Building Compound",
		"category": "Buildings & Trade",
		"material_path": "res://materials/building_compound_material.tres",
		"shader_path": "res://shaders/building_compound.gdshader",
		"description": "Settlement and industry building bodies.",
	},
	{
		"id": &"building_ground_decal",
		"label": "Building Ground Decal",
		"category": "Buildings & Trade",
		"studio_visible": false,
		"material_path": "res://materials/building_ground_decal_material.tres",
		"shader_path": "res://shaders/building_ground_decal.gdshader",
		"description": "Ground foundations and plaza decals under buildings.",
	},
	{
		"id": &"building_shadow",
		"label": "Building Shadow",
		"category": "Buildings & Trade",
		"studio_visible": false,
		"material_path": "res://materials/building_shadow_material.tres",
		"shader_path": "res://shaders/building_shadow.gdshader",
		"description": "Directional shadows cast by buildings.",
	},
	{
		"id": &"building_macro",
		"label": "Building Macro",
		"category": "Buildings & Trade",
		"studio_visible": false,
		"material_path": "res://materials/building_macro_material.tres",
		"shader_path": "res://shaders/building_macro.gdshader",
		"description": "Zoomed-out macro building icons/footprints.",
	},
	{
		"id": &"trade_vehicle",
		"label": "Trade Vehicles",
		"category": "Buildings & Trade",
		"studio_visible": false,
		"material_path": "res://materials/trade_vehicle_material.tres",
		"shader_path": "res://shaders/trade_vehicle.gdshader",
		"description": "Caravans, ships, and trade route vehicles.",
	},
]

# Only these uniforms are authoring inputs of the terrain and water programs.
# Shared water/land inputs (shore, atlas tint, river palette and lighting) belong to the terrain asset.
const TERRAIN_PARAMETERS := [
	&"terrain_horizon_softness", &"terrain_horizon_strength", &"terrain_horizon_cast_floor",
	&"gi_ao_strength", &"gi_ao_floor", &"gi_ao_smoothing",
	&"gi_bent_strength", &"gi_normal_floor", &"gi_bounce_strength",
	&"terrain_ecotone_width", &"terrain_ecotone_noise", &"terrain_materials_enabled",
	&"terrain_material_world_size", &"terrain_material_albedo_strength", &"terrain_material_normal_strength",
	&"terrain_material_roughness_strength", &"slope_mapping_enabled", &"slope_rock_start",
	&"slope_rock_end", &"slope_rock_strength", &"slope_rock_normal_boost",
	&"slope_strata_uv_shift", &"slope_strata_contrast", &"slope_gully_ao_strength",
	&"tod_terrain_relief_strength", &"tod_terrain_relief_slope_gain", &"season_temp_amp",
	&"insolation_season_gain", &"vegetation_season_strength", &"dynamic_snow_strength",
	&"vegetation_axis_strength", &"cover_axis_strength", &"snowline_visual_strength",
	&"temperature_visual_strength", &"moisture_visual_strength", &"vitality_visual_strength",
	&"color_beach", &"color_lowland", &"color_hill",
	&"color_mountain", &"color_peak", &"hillshade_strength",
	&"hillshade_slope_gain", &"hillshade_dir", &"hillshade_fill_dir",
	&"terrain_normal_height_scale_hex", &"hillshade_coarse_strength", &"hillshade_coarse_softness",
		&"hillshade_detail_enabled",
		&"hillshade_detail_strength", &"terrain_erosion_strength", &"terrain_erosion_world_size",
		&"terrain_erosion_rt_enabled", &"terrain_erosion_rt_strength",
		&"terrain_erosion_rt_softness",
		&"terrain_erosion_rt_tile_world", &"terrain_erosion_rt_amplitude",
		&"terrain_erosion_rt_decode_scale",
	&"coast_smooth_strength", &"coast_smooth_width", &"coast_shore_land_bias",
	&"water_shore_wet_strength",
	&"river_strength", &"river_threshold_low", &"river_threshold_high",
	&"river_color", &"river_outline_color", &"contour_enabled",
	&"contour_step", &"contour_strength", &"contour_color",
	&"coast_halo_color", &"coast_halo_strength", &"parchment_tint",
	&"parchment_strength", &"paper_grain_strength", &"biome_tint_strength",
	&"land_albedo_saturation", &"tonemap_hue_preserve",
]
const WATER_PARAMETERS := [
	&"water_waves_enabled", &"water_fresnel_enabled", &"water_sparkle_enabled",
	&"caustics_enabled", &"shallow_transparency_enabled", &"water_flow_wave_density",
	&"water_flow_advection", &"water_flow_wave_amplitude", &"water_flow_crest_strength",
	&"water_mark_strength", &"water_mark_coverage", &"water_base_normal_strength",
	&"water_base_normal_scale", &"water_wave_shade_strength", &"water_ripple_strength",
	&"water_ripple_detail_mix", &"water_ripple_scale", &"water_flow_drift_base",
	&"water_flow_drift_current", &"water_mark_length", &"water_mark_speed",
	&"water_rough_min", &"water_rough_max", &"water_rough_scale",
	&"water_rough_coverage", &"ocean_current_strength", &"water_reflection_strength",
	&"water_sss_strength", &"water_sss_power", &"water_sss_color",
	&"caustics_strength", &"shallow_transparency_factor", &"deep_ocean_contrast",
	&"water_refract_strength", &"water_optical_depth_scale", &"water_absorption_rgb",
	&"water_seabed_normal_strength", &"water_caustics_scale", &"water_caustics_speed",
	&"water_caustics_sharpness", &"water_shore_feather_width", &"water_shore_feather_curve",
	&"deep_ocean_color_richness", &"deep_ocean_current_tint_strength", &"deep_ocean_latitude_tint_strength",
	&"deep_ocean_abyss_tint_strength", &"deep_ocean_patch_boost", &"water_cartoon_color_strength",
	&"water_calm_noise_brightness", &"water_calm_noise_tint_strength", &"water_wave_line_strength",
	&"water_domain_warp_strength", &"water_biome_blend_radius", &"water_transition_softness",
	&"estuary_plume_strength", &"lake_water_color", &"river_flow_enabled",
	&"river_flow_speed", &"river_flow_freq", &"water_wave_patch_strength",
	&"water_wave_patch_scale", &"water_detail_normal_strength", &"water_detail_normal_scale",
	&"water_detail_normal_warp", &"color_deep_ocean", &"color_mid_ocean",
	&"color_shallow", &"color_coast_water",
]
const TERRAIN_LIGHTING_PARAMETERS := [
	&"terrain_horizon_softness", &"terrain_horizon_strength", &"terrain_horizon_cast_floor",
	&"gi_ao_strength", &"gi_ao_floor", &"gi_ao_smoothing",
	&"gi_bent_strength", &"gi_normal_floor", &"gi_bounce_strength",
]
const WORLD_LIGHTING_PARAMETERS := [
	&"ptt_second_bounce_gain", &"ptt_bounce_saturation",
	&"macro_sky_gain", &"macro_sun_gain", &"macro_moon_gain",
]

const RUNTIME_EXACT_UNIFORMS: Dictionary = {
	&"world_origin": true,
	&"world_size": true,
	&"hex_size": true,
	&"hex_world_diameter": true,
	&"pixel_world_size": true,
	&"wrap_origin_x": true,
	&"wrap_period_x": true,
	&"wrap_x_enabled": true,
	&"wrap_origin_uv": true,
	&"wrap_period_uv": true,
	&"lut_dims": true,
	&"map_dims": true,
	&"camera_zoom": true,
	&"camera_pitch": true,
	&"camera_pitch_rad": true,
	&"visual_quality": true,
	&"day_phase": true,
	&"season_phase": true,
	&"axial_tilt_rad": true,
	&"time_sec": true,
	&"anim_time": true,
	&"wind_dir": true,
	&"wind_strength": true,
	&"gi_horizon_lut": true,
	&"cell_table": true,
	&"cell_table_size": true,
	&"cell_table_bound": true,
	&"terrain_surface_layer_count": true,
	&"frontier_wrap_period": true,
	&"ribbon_world_width": true,
	&"fog_enabled": true,
	&"fog_mask_enabled": true,
	&"render_scale": true,
	&"viewport_size": true,
	&"sun_dir": true,
	&"sun_color": true,
	&"ambient_color": true,
	&"day_night_enabled": true,
	&"daylight_height_px": true,
	&"eternal_min_elevation_rad": true,
	&"eternal_max_hour_angle_rad": true,
	&"sky_ambient_strength": true,
	&"sky_day_sh_l1": true,
	&"sky_night_sh_l1": true,
	&"sky_global_day_weight": true,
	&"ptt_gi_ready": true,
	&"macro_irradiance_enabled": true,
	&"direct_shadow_enabled": true,
	&"radiance_scale": true,
	&"tod_sun_dir": true,
	&"tod_sun_color": true,
	&"tod_ambient_color": true,
	&"tod_night_factor": true,
	&"tod_exposure": true,
	&"tod_debug_sun_position_enabled": true,
	&"tod_debug_sun_uv": true,
	&"tod_debug_sun_height_scale": true,
	&"tod_latitude_sun_enabled": true,
	&"tod_sun_relief_max_up": true,
	&"cloud_tod_tint_enabled": true,
	&"night_visibility": true,
	&"drift_uv": true,
	&"weather_lerp": true,
	&"history_dt": true,
	&"advect_dt": true,
	&"weather_cur_layer": true,
	&"weather_prev_layer": true,
	&"weather_table_size": true,
	&"weather_overlay_quality": true,
	&"weather_strength": true,
	&"overlay_mode": true,
	&"base_alpha": true,
	&"use_cell_lut": true,
	&"terrain_baked_normals": true,
	&"terrain_static_baked": true,
	&"shadow_pass": true,
	&"reduced_motion": true,
	&"fog_gray_enabled": true,
	&"fog_early_out_enabled": true,
	&"fog_gray_strength": true,
	&"fog_early_out_k": true,
	&"fog_unexplored_color": true,
	&"ocean_current_debug": true,
	&"debug_force_dyn_snow_only": true,
	&"world_time": true,
	&"sea_level": true,
	&"climate_anomaly": true,
	&"terrain_material_micro_layer": true,
	&"terrain_horizon_max_angle": true,
	&"terrain_warp_range": true,
	&"terrain_warp_amp": true,
	&"cloud_shadow_wrap_origin_uv": true,
	&"cloud_shadow_wrap_period_uv": true,
	&"cloud_noise_texel_world": true,
	&"cloud_shadow_hex_world_diameter": true,
	&"fog_quality": true,
	&"gi_size": true,
	&"page_world_span": true,
	&"halo_uv_margin": true,
	&"canopy_height_world": true,
	&"max_shadow_length_world": true,
	&"shadow_shapes": true,
	&"shadow_heights": true,
	&"shadow_height_ratio": true,
	&"shadow_max_length_ratio": true,
}

const RUNTIME_SUFFIXES: Array[String] = [
	"_tex",
	"_bound",
	"_lut",
	"_atlas",
	"_table",
	"_debug_view",
	"_array",
	"_mask",
	"_resolution",
	"_dims",
	"_quality",
	"_debug",
]

const RUNTIME_PREFIXES: Array[String] = [
	"has_",
	"weather_front_",
	"visual_tile_",
	"vt_",
]

const RUNTIME_ONLY_BY_MATERIAL: Dictionary = {
	&"world_sky": [&"day_weight"],
	&"district_border": [&"seam_world_width", &"bevel_world_width", &"border_field", &"warp_scale", &"warp_tiled"],
	&"district_surface": [&"opacity", &"fill_alpha", &"shadow", &"border_field", &"warp_scale", &"warp_tiled"],
	&"country_border": [
		&"frontier_pulse_center", &"frontier_pulse_age", &"frontier_pulse_radius",
		&"thematic_overlay", &"border_world_width", &"cell_mesh", &"border_field", &"warp_scale", &"warp_tiled", &"frontier_wrap_period",
	],
	&"building_compound": [&"cell_count", &"geometry_alpha", &"lod_fraction", &"terrain_normal_influence"],
	&"building_ground_decal": [&"cell_count", &"terrain_normal_influence"],
	&"building_shadow": [&"cell_count", &"shadow_strength", &"lod_fraction"],
	&"building_macro": [&"atlas_pixel_size", &"terrain_normal_influence"],
	&"resource_ground_cover": [
		&"cover_taps", &"clump_strength", &"cover_slope_fit", &"lens_amount",
		&"trace_layer_base", &"terrain_normal_influence",
		&"sea_level",
	],
	&"resource_impostor": [&"sea_level", &"lens_amount", &"filter_style"],
	&"fog_of_war": [&"terrain_ecotone_width"],
	&"map_post_composite": [&"wide"],
	&"forest_canopy_shadow": [
		&"canopy_height_world", &"max_shadow_length_world", &"page_world_span", &"halo_uv_margin",
	],
	&"grass_tuft": [
		&"world_rect", &"cam_view_rect", &"node_origin_world", &"snapped_cell_origin", &"grid_step_world",
		&"wrap_period_cells", &"clipmap_odd_fade", &"zoom_fade", &"mesh_mode", &"wind_dual_wave",
		&"wind_domain", &"wind_state", &"light_cfg", &"cloud_cfg",
		&"atlas_color_mode", &"cool_meadow_tint", &"mid_meadow_tint", &"warm_meadow_tint",
		&"patch_macro_freq", &"patch_toon_sharpness", &"sub_leaf_variation",
	],
	&"trade_vehicle": [
		&"visual_seconds", &"wall_seconds", &"camera_x", &"wrap_period", &"map_width",
		&"vehicle_size", &"layer_alpha", &"travel_speed",
		&"stale_fade_seconds", &"shadow_strength", &"shadow_height_ratio",
		&"shadow_max_length_ratio", &"shadow_footprint", &"shadow_edge_softness",
		&"shadow_color", &"shadow_shapes", &"shadow_heights",
	],
}

const WEATHER_OVERLAY_PARAMETERS: Array[StringName] = [
	&"cloud_opacity_scale", &"weather_warp_freq", &"weather_warp_amp",
	&"cloud_tod_tint_enabled", &"cloud_tod_exposure_scale",
	&"valley_fog_humidity_start", &"valley_fog_humidity_full", &"valley_fog_humidity_gamma",
	&"valley_fog_wind_calm", &"valley_fog_wind_disperse", &"valley_fog_wind_floor",
	&"valley_fog_depression_weight", &"valley_fog_base_potential", &"valley_fog_flat_thickness",
	&"valley_fog_valley_thickness", &"valley_fog_elev_min", &"valley_fog_elev_max",
	&"valley_fog_edge_start", &"valley_fog_edge_full", &"valley_fog_extinction",
	&"valley_fog_opacity", &"valley_fog_top_offset", &"valley_fog_noise_height",
	&"valley_fog_noise_period_hex", &"valley_fog_drift", &"valley_fog_filament_strength",
	&"valley_fog_side_light", &"valley_fog_far_opacity", &"valley_fog_shared_light_strength",
	&"valley_fog_detail", &"valley_fog_debug", &"atmosphere_haze_opacity",
	&"atmosphere_haze_strength", &"atmosphere_height_base", &"atmosphere_height_top",
	&"atmosphere_height_falloff", &"atmosphere_valley_boost", &"atmosphere_humidity_weight",
	&"atmosphere_sun_scatter", &"atmosphere_far_opacity", &"atmosphere_color",
]


static func get_entries() -> Array[Dictionary]:
	return ENTRIES


static func find_entry(material_id: StringName) -> Dictionary:
	for entry in ENTRIES:
		if entry.get("id", &"") == material_id:
			return entry
	return {}


static func is_runtime_uniform(uniform_name: StringName, uniform_type: int = -1) -> bool:
	if uniform_type == TYPE_OBJECT:
		# Sampler2D / Texture uniforms bound dynamically by bakers/layers
		return false if _is_artist_texture(uniform_name) else true
	if uniform_type >= TYPE_PACKED_BYTE_ARRAY:
		return true
	if RUNTIME_EXACT_UNIFORMS.has(uniform_name):
		return true
	var s := String(uniform_name)
	for prefix in RUNTIME_PREFIXES:
		if s.begins_with(prefix):
			return true
	for suffix in RUNTIME_SUFFIXES:
		if s.ends_with(suffix):
			return true
	return false


static func is_cloud_shadow_material(material_id: StringName) -> bool:
	return material_id == &"cloud_shadow_field" or material_id == &"cloud_shadow_composite"


static func is_surface_material(material_id: StringName) -> bool:
	return material_id == &"world_map" or material_id == &"world_water"


static func copies_authoring_uniform(material_id: StringName, parameter: StringName, type: int) -> bool:
	return is_authoring_uniform(material_id, parameter, type) \
		and (material_id != &"world_map" or parameter not in TERRAIN_LIGHTING_PARAMETERS)


static func is_authoring_uniform(material_id: StringName, parameter: StringName, type: int) -> bool:
	if material_id == &"world_map":
		return parameter in TERRAIN_PARAMETERS
	if material_id == &"world_water":
		return parameter in WATER_PARAMETERS
	if material_id == &"weather_overlay":
		return parameter in WEATHER_OVERLAY_PARAMETERS
	if material_id == &"world_lighting_composite":
		return parameter in WORLD_LIGHTING_PARAMETERS
	if parameter == &"" or is_runtime_uniform(parameter, type):
		return false
	if is_cloud_shadow_material(material_id):
		return type == TYPE_FLOAT and String(parameter).begins_with("cloud_shadow_")
	if material_id == &"forest_canopy" and parameter in [
			&"wind_time", &"snow_amount", &"normal_enabled", &"ao_enabled", &"world_lighting_radiance_scale",
	]:
		return false
	if material_id == &"forest_canopy_shadow" and parameter in [&"shadow_enabled", &"world_lighting_radiance_scale"]:
		return false
	return not is_studio_hidden_uniform(material_id, parameter)


## Uniforms that are visible on the canonical cloud-shadow materials only.
## Other shaders consume these values from the shared cloud-shadow binding and
## editing their copies would be overwritten on the next runtime refresh.
static func is_studio_hidden_uniform(material_id: StringName, uniform_name: StringName) -> bool:
	var runtime_only: Array = RUNTIME_ONLY_BY_MATERIAL.get(material_id, [])
	if uniform_name in runtime_only:
		return true
	if uniform_name == &"ambient_floor" and (material_id == &"world_map" or material_id == &"world_water"):
		# Terrain/water use compile-time AMBIENT_FLOOR_LAND/WATER constants.
		# The uniform only belongs to vegetation shaders, so showing it here is
		# misleading and editing it has no runtime consumer.
		return true
	if String(uniform_name).begins_with("cloud_shadow_"):
		return material_id != &"cloud_shadow_field" and material_id != &"cloud_shadow_composite"
	return false


static func _is_artist_texture(uniform_name: StringName) -> bool:
	var s := String(uniform_name)
	return s == "paper_grain_tex" or s == "cloud_noise_tex"
