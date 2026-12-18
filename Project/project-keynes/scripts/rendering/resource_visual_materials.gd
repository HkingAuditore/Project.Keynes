extends RefCounted

const ShaderVariants = preload("res://scripts/rendering/renderer_shader_variants.gd")
const WarmedShaders = preload("res://scripts/rendering/web_warmed_shaders.gd")
const BADGE_ATLAS_GRID := 8
const BADGE_CELL_PX := 64
const BADGE_ICON_PX := 54

static var _badge_atlas_key := ""
static var _badge_atlas_tex: ImageTexture
static var _badge_atlas_cells: Dictionary = {}

## Rendering bindings and profile uniforms; state stays owned by ResourceVisualLayer.

static func _sync_terrain_textures(host) -> void:
	if host._material == null or host._material_geo == null or host._world == null:
		return
	var tiles = host._world.visual_tiles
	var tiled = tiles != null and bool(tiles.ready) and String(tiles.layout.mode) == "tiled"
	var prefix = host.shader_variant_prefix(tiled, host._cloud_shadow_direct)
	var geo_prefix = prefix if host._atlas_covers_geology else host.geology_variant_prefix(tiled, host._cloud_shadow_direct)
	if tiled != host._shader_tiled or prefix != host._shader_prefix or geo_prefix != host._shader_geo_prefix:
		host._shader_tiled = tiled
		host._shader_prefix = prefix
		host._shader_geo_prefix = geo_prefix
		host._assign_variant(host._material, prefix)
		if geo_prefix == prefix:
			host._material_geo.shader = host._material.shader
		else:
			host._assign_variant(host._material_geo, geo_prefix)
	for material in host._materials():
		host._bind_terrain_textures(material, tiles, tiled)
	host._push_cloud_shadow_uniforms()

static func set_cloud_shadow_field(host, texture: Texture2D, direct_enabled: bool,
		wrap_origin_uv: float, wrap_period_uv: float) -> void:
	var changed = host._cloud_shadow_direct != direct_enabled
	host._cloud_shadow_direct = direct_enabled
	if texture != null:
		host._cloud_shadow_texture = texture
	host._cloud_shadow_wrap_origin_uv = wrap_origin_uv
	host._cloud_shadow_wrap_period_uv = maxf(wrap_period_uv, 0.0)
	if changed:
		host._sync_terrain_textures()
	host._push_cloud_shadow_uniforms()
	if host._cover != null:
		host._cover.set_cloud_shadow_field(host._cloud_shadow_texture, host._cloud_shadow_direct,
			host._cloud_shadow_wrap_origin_uv, host._cloud_shadow_wrap_period_uv)

static func _push_cloud_shadow_uniforms(host) -> void:
	for material in [host._material, host._material_geo]:
		if material == null or material.shader == null \
				or not material.shader.code.contains("#define PK_CLOUD_SHADOW_DIRECT"):
			continue
		if host._cloud_shadow_texture != null:
			material.set_shader_parameter("cloud_shadow_tex", host._cloud_shadow_texture)
		material.set_shader_parameter("cloud_shadow_field_bound",
			host._cloud_shadow_direct and host._cloud_shadow_texture != null)
		material.set_shader_parameter("cloud_shadow_strength", CloudShadowField.get_strength())
		material.set_shader_parameter("cloud_shadow_ambient_weight",
			float(MaterialSyncHub.get_param(&"cloud_shadow_composite", &"cloud_shadow_ambient_weight", 0.97)))
		material.set_shader_parameter("cloud_shadow_wrap_origin_uv", host._cloud_shadow_wrap_origin_uv)
		material.set_shader_parameter("cloud_shadow_wrap_period_uv", host._cloud_shadow_wrap_period_uv)

static func _assign_variant(host, target: ShaderMaterial, prefix: String) -> void:
	if target == null:
		return
	if prefix.is_empty():
		target.shader = host.RESOURCE_SHADER
	else:
		target.shader = WarmedShaders.variant(prefix + host.RESOURCE_SHADER.code)

static func _set_param(host, name: String, value) -> void:
	var material: ShaderMaterial = host._material
	var geology: ShaderMaterial = host._material_geo
	if material != null:
		material.set_shader_parameter(name, value)
	if geology != null:
		geology.set_shader_parameter(name, value)

static func _material_for(host, family: int) -> ShaderMaterial:
	# batch 2 = 矿物道具（rt_geology_solid）；桌面两份材质指向同一资源，等价。
	return host._material_geo if family == host.MINERAL_BATCH and host._material_geo != null else host._material

static func _materials(host) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	if host._material != null:
		out.append(host._material)
	if host._material_geo != null:
		out.append(host._material_geo)
	if host._cover != null:
		out.append(host._cover.material())
	return out

## 纯数据判定：height 纹理就绪 + flow_buffer 覆盖 hm_size 全图。调用方只传"height 来源
## 是否就绪"（tiled 是 visual_tiles.height，legacy 是 world.height_tex）。
##
## **不要**把 DCFeatureFlags.water_flowmap_enabled() 这类动画/省电开关并进来：shader 侧
## has_flow_tex 是静态河网的总闸（scals.g = has_flow_tex ? height.b : 0），关掉它等于
## 一条河都不画。移动端默认关的 flowmap 只应影响流速蠕动与环流漂移。
static func _flow_channel_ready(height_ready: bool, flow_size: int, hm_size: Vector2i) -> bool:
	if not height_ready or hm_size.x <= 0 or hm_size.y <= 0:
		return false
	return flow_size >= hm_size.x * hm_size.y


static func _bind_terrain_textures(host, target: ShaderMaterial, tiles, tiled: bool) -> void:
	if tiled:
		target.set_shader_parameter("visual_horizon_tiles", tiles.horizon)
		target.set_shader_parameter("visual_terrain_normal_tiles", tiles.terrain_normal)
		target.set_shader_parameter("visual_height_tiles", tiles.height)
		var layout = tiles.layout
		target.set_shader_parameter("visual_domain_origin", layout.visual_domain.position)
		target.set_shader_parameter("visual_domain_size", layout.visual_domain.size)
		for pair in [["visual_grid_size", layout.grid_size], ["visual_interior_size", layout.interior_size],
			["visual_layer_size", layout.layer_size], ["visual_logical_resolution", layout.logical_size]]:
			target.set_shader_parameter(pair[0], Vector2(pair[1]))
		target.set_shader_parameter("visual_gutter_px", float(layout.gutter_px))
		target.set_shader_parameter("terrain_edge_layers_bound", tiles.edge_distance != null)
		target.set_shader_parameter("visual_edge_distance_tiles", tiles.edge_distance)
	else:
		target.set_shader_parameter("terrain_horizon_tex", host._world.terrain_horizon_tex)
		target.set_shader_parameter("terrain_normal_tex", host._world.terrain_normal_tex)
		target.set_shader_parameter("height_tex", host._world.height_tex)
		target.set_shader_parameter("terrain_edge_distance_tex", host._world.terrain_edge_distance_tex)
		target.set_shader_parameter("terrain_edge_layers_bound", host._world.terrain_edge_distance_tex != null)
	var height_bound = tiles.height != null if tiled else host._world.height_tex != null
	target.set_shader_parameter("has_height_tex", height_bound)
	# [river-flow-gate 2026-11-19] 与主地形同一个数据判定：关掉流动画不等于没有河。
	# 这里若继续并进 DCFeatureFlags.water_flowmap_enabled()，移动端资源就不会再避让河道。
	target.set_shader_parameter("has_flow_tex", _flow_channel_ready(
		height_bound, host._world.flow_buffer.size(), host._world.hm_size))
	target.set_shader_parameter("sea_level", host._world.sea_level)
	target.set_shader_parameter("terrain_horizon_tex_bound", bool(tiles.horizon_ready) if tiled else host._world.terrain_horizon_tex != null)
	target.set_shader_parameter("terrain_normal_tex_bound", tiles.terrain_normal != null if tiled else host._world.terrain_normal_tex != null)

static func set_terrain_lighting(host, source: ShaderMaterial) -> void:
	if source == null or host._material == null:
		return
	host._sync_terrain_textures()
	for name in ["terrain_horizon_strength", "terrain_horizon_softness", "terrain_horizon_max_angle",
		"terrain_horizon_cast_floor", "terrain_horizon_debug_view", "gi_horizon_lut", "gi_lut_bound",
		"gi_ao_strength", "gi_ao_floor", "gi_ao_smoothing", "gi_bent_strength", "gi_normal_floor",
		"sky_ibl_bound", "sky_ambient_strength", "sky_day_sh_l1", "sky_night_sh_l1"]:
		var value = source.get_shader_parameter(name)
		if value != null:
			for material in host._materials():
				material.set_shader_parameter(name, value)

static func _fish_school_motion(quality: int, limited: bool, web: bool, web_pc_high: bool) -> bool:
	return quality == 2 and not limited and (not web or web_pc_high)


static func cover_profile_signature(profile: ResourceVisualProfile) -> Array:
	var values: Array = [profile.enabled, profile.ground_cover_enabled,
		profile.ground_cover_opacity, profile.ground_cover_far_opacity,
		profile.animal_trace_opacity, profile.ground_cover_noise_strength,
		profile.ground_cover_noise_scale_hex, profile.ground_cover_noise_threshold,
		profile.ground_cover_noise_feather, profile.ground_cover_noise_power,
		profile.ground_cover_height_blend, profile.ground_cover_height_probe_hex,
		profile.ground_cover_height_relief_low, profile.ground_cover_height_relief_high,
		profile.ground_cover_trace_noise_strength, profile.ground_cover_trace_noise_scale_hex,
		profile.ground_cover_trace_noise_threshold, profile.ground_cover_trace_noise_feather,
		profile.ground_cover_trace_noise_power, profile.ground_cover_trace_height_blend,
		profile.ground_cover_plant_alpha_low, profile.ground_cover_plant_alpha_high,
		profile.ground_cover_plant_clump_low, profile.ground_cover_plant_clump_high,
		profile.ground_cover_trace_alpha_low, profile.ground_cover_trace_alpha_high,
		profile.ground_cover_trace_clump_low, profile.ground_cover_trace_clump_high,
		profile.ground_cover_trace_light_gain, profile.ground_cover_saturation,
		profile.ground_cover_gain, profile.ground_cover_grade,
		profile.ground_cover_light_gain, profile.ground_cover_light_neutralize,
		profile.ground_cover_sky_gain, profile.ground_cover_sun_gain]
	return values

static func _apply_profile(host) -> void:
	for name in ["vitality_dead_threshold", "vitality_power", "climate_response", "snow_response",
		"wind_strength", "animal_motion", "detailed_pixels", "simple_pixels", "fade_pixels",
		"palette_saturation", "badge_px", "decal_opacity", "submerged_opacity",
		"decal_slope_fit", "decal_ground_tint",
		"outline_strength", "contact_shadow", "cast_shadow", "luma_compress", "luma_range",
			"area_feather", "area_edge_noise", "solid_edge_softness", "decal_edge_softness",
			"decal_edge_noise", "plant_cluster_density", "river_clear_threshold"]:
		var fallback: Variant = host.profile.get(name)
		host._set_param(name, MaterialSyncHub.get_param(&"resource_impostor", StringName(name), fallback))
	for name in ["herd_size_min", "herd_size_max", "animal_length_hex", "animal_min_pixels"]:
		var fallback: Variant = host.profile.get(name)
		host._set_param(name, MaterialSyncHub.get_param(&"resource_impostor", StringName(name), fallback))
	host._set_param("herd_radius_hex", host.herd_radius_hex())
	host._set_param("fish_school_motion", _fish_school_motion(host.quality(),
		DCFeatureFlags.is_limited_render_platform(), OS.has_feature("web"),
		OS.has_feature("web") and ShaderVariants.web_pc_high_boot_enabled()))
	host._set_param("visual_quality", host.quality())
	host._set_param("filter_style", host._filter_style)
	if host._cover != null:
		host._cover.apply_profile(host.profile)
		host._cover.set_quality(host.quality(), host._mobile_tier)

static func _build_style_texture(host) -> void:
	# shader在第143-144行从X=0.25和X=0.75采样
	# 在4像素宽的纹理中：0.25→像素1(颜色)，0.75→像素3(元数据)
	var image = Image.create(4, 64, false, Image.FORMAT_RGBAF)
	host._max_style_scale = 1.0
	# Batch 2 emits only props and badges. Both use the common atlas path before
	# rt_resource(). Keep the procedural shader if any style needs its fallback.
	var art := ResourceArtLibrary.shared()
	_ensure_badge_icon_atlas(host._styles)
	host._atlas_covers_geology = host.web_min_active() and art.material != null
	for i in host._styles.size():
		var e = host._styles[i]
		var override: Dictionary = host.profile.style_overrides.get(e.id, {})
		host._max_style_scale = maxf(host._max_style_scale, float(override.get("size_scale", 1.0)))
		var material_cell = art.material_cell(e.id)
		if e.family == host.MINERAL_BATCH and material_cell < 0:
			host._atlas_covers_geology = false
		# X=0.125采样（像素0）：specular、材质图集格+1、是否绑定位图、metallic。
		image.set_pixel(0, i, Color(float(e.get("specular", 0.0)),
			float(material_cell + 1), 1.0 if material_cell >= 0 else 0.0,
			float(e.get("metallic", 0.0))))
		# X=0.25采样（像素1）：颜色数据
		var color_val = override.get("color", e.color) if override.has("color") else e.color
		image.set_pixel(1, i, color_val)
		# X=0.75采样（像素3）：元数据(form, family, sub_style, metallic)
		image.set_pixel(3, i, Color(float(e.form), float(e.family), float(e.get("sub_style", i % 4)), float(e.get("metallic", 0.0))))
		# X=0.625采样（像素2）：(徽章图标格+1, 动物/鱼图集层+1, 动物图集精灵数, -)；0 = 无位图。
		# 植物位图由 ResourceGroundCover 自己的 LUT 映射。
		var fauna_layer = art.fauna_layer(e.id)
		var badge_cell := int(_badge_atlas_cells.get(String(e.id), -1))
		image.set_pixel(2, i, Color(float(badge_cell + 1), float(fauna_layer + 1),
			float(art.fauna_count) if fauna_layer >= 0 else 0.0, 0.0))
	host._sync_terrain_textures()
	host._set_param("style_lut", ImageTexture.create_from_image(image))
	host._bind_art()

static func _resolve_badge_icon_texture(id: String) -> Texture2D:
	if id.is_empty():
		return null
	if id.begins_with("bio."):
		var bio_tex := IconCatalog.texture_for_key(StringName(id))
		if bio_tex != null:
			return bio_tex
	var candidates: Array[StringName] = [StringName("resource.%s" % id)]
	if id.ends_with("_ore"):
		candidates.append(StringName("resource.%s" % id.trim_suffix("_ore")))
	candidates.append(IconCatalog.resource_semantic(id))
	candidates.append(StringName("good.%s" % id))
	for key in candidates:
		if IconCatalog.PAPER_FILES.has(key):
			var tex := IconCatalog.texture_for_key(key)
			if tex != null:
				return tex
	return IconCatalog.texture_for_key(IconCatalog.resource_semantic(id))

static func _extract_icon_image(tex: Texture2D, sheet_cache: Dictionary) -> Image:
	if tex == null:
		return null
	if tex is AtlasTexture:
		var at := tex as AtlasTexture
		if at.atlas == null:
			return null
		var sheet: Image = sheet_cache.get(at.atlas)
		if sheet == null:
			sheet = at.atlas.get_image()
			if sheet == null or sheet.is_empty():
				return null
			if sheet.is_compressed():
				sheet.decompress()
			if sheet.get_format() != Image.FORMAT_RGBA8:
				sheet.convert(Image.FORMAT_RGBA8)
			sheet_cache[at.atlas] = sheet
		var region := Rect2i(at.region).intersection(Rect2i(Vector2i.ZERO, sheet.get_size()))
		if region.size.x <= 0 or region.size.y <= 0:
			return null
		return sheet.get_region(region)
	var img := tex.get_image()
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img

static func _ensure_badge_icon_atlas(styles: Array[Dictionary]) -> void:
	var ids := PackedStringArray()
	for e in styles:
		ids.append(String(e.id))
	var key := ",".join(ids)
	if _badge_atlas_tex != null and _badge_atlas_key == key:
		return
	_badge_atlas_key = key
	_badge_atlas_cells.clear()
	var atlas_px := BADGE_ATLAS_GRID * BADGE_CELL_PX
	var atlas := Image.create(atlas_px, atlas_px, false, Image.FORMAT_RGBA8)
	atlas.fill(Color(0.0, 0.0, 0.0, 0.0))
	var sheet_cache: Dictionary = {}
	var max_cells := BADGE_ATLAS_GRID * BADGE_ATLAS_GRID
	var built := 0
	for i in mini(styles.size(), max_cells):
		var id := String(styles[i].id)
		var tex := _resolve_badge_icon_texture(id)
		var icon := _extract_icon_image(tex, sheet_cache)
		if icon == null:
			continue
		var src_size := icon.get_size()
		var scale := float(BADGE_ICON_PX) / float(maxi(src_size.x, src_size.y))
		var dst_w := maxi(1, roundi(float(src_size.x) * scale))
		var dst_h := maxi(1, roundi(float(src_size.y) * scale))
		if dst_w != src_size.x or dst_h != src_size.y:
			icon.resize(dst_w, dst_h, Image.INTERPOLATE_LANCZOS)
		var cell_x := (i % BADGE_ATLAS_GRID) * BADGE_CELL_PX
		var cell_y := (i / BADGE_ATLAS_GRID) * BADGE_CELL_PX
		var dst_pos := Vector2i(cell_x + (BADGE_CELL_PX - dst_w) / 2, cell_y + (BADGE_CELL_PX - dst_h) / 2)
		atlas.blit_rect(icon, Rect2i(Vector2i.ZERO, Vector2i(dst_w, dst_h)), dst_pos)
		_badge_atlas_cells[id] = i
		built += 1
	if built > 0:
		atlas.generate_mipmaps()
		_badge_atlas_tex = ImageTexture.create_from_image(atlas)
	else:
		_badge_atlas_tex = null

static func _bind_art(host) -> void:
	var art = ResourceArtLibrary.shared()
	host._set_param("art_fauna_bound", art.fauna != null)
	if art.fauna != null:
		host._set_param("art_fauna", art.fauna)
	host._set_param("art_material_bound", art.material != null)
	if art.material != null:
		host._set_param("art_material", art.material)
	host._set_param("art_badge_icons_bound", _badge_atlas_tex != null)
	if _badge_atlas_tex != null:
		host._set_param("art_badge_icons", _badge_atlas_tex)

# 外部帧参数可能包含同名键。保持原先纹理、记忆与光照的覆盖顺序。
const RESOURCE_OVERRIDES := ["dyn_lut", "enum_lut", "has_dynamic_lut", "eco_lut", "has_ecology_lut"]
const COVER_OVERRIDES := ["dyn_lut", "enum_lut", "has_dynamic_lut", "memory_lut", "fog_enabled", "tod_sun_dir"]

## The clock can move each frame while the wind, lighting and bound textures stay the same.
static func sync_frame_bindings(host, time: float, sun: Vector3, state: Dictionary) -> void:
	var dyn: Texture2D = host._world.dyn_lut_tex if host._world != null else null
	var eco: Texture2D = host._world.eco_lut_tex if host._world != null else null
	var enums: Texture2D = host._world.enum_lut_tex if host._world != null else null
	var resource: ShaderMaterial = host._material
	var geology: ShaderMaterial = host._material_geo
	var cover: ResourceGroundCover = host._cover
	var ground := cover.material() if cover != null else null
	var previous: Dictionary = host._last_frame_bindings
	if ground != null:
		ground.set_shader_parameter("world_time", time)
	# 材质实例与 Shader 均可能独立替换。缓存只持有本层当前绑定的资源。
	var rebind: bool = previous.is_empty() or previous.resource != resource \
		or previous.geology != geology or previous.ground != ground \
		or previous.resource_shader != resource.shader or previous.geology_shader != geology.shader \
		or (ground != null and previous.cover_shader != ground.shader)
	var textures_changed: bool = rebind or previous.dyn != dyn or previous.enums != enums \
		or previous.eco != eco or (ground != null and (previous.fog != host._fog \
		or previous.memory != host._memory_texture or previous.memory_only != cover.memory_climate_only))
	if textures_changed:
		_set_param(host, "dyn_lut", dyn)
		_set_param(host, "has_dynamic_lut", dyn != null)
		_set_param(host, "enum_lut", enums)
		_set_param(host, "eco_lut", eco)
		_set_param(host, "has_ecology_lut", eco != null)
		if ground != null:
			ground.set_shader_parameter("dyn_lut", dyn)
			ground.set_shader_parameter("has_dynamic_lut", dyn != null and not cover.memory_climate_only)
			ground.set_shader_parameter("enum_lut", enums)
			ground.set_shader_parameter("memory_lut", host._memory_texture)
			ground.set_shader_parameter("fog_enabled", host._fog)
		previous.merge({"resource": resource, "geology": geology, "ground": ground,
			"resource_shader": resource.shader, "geology_shader": geology.shader,
			"cover_shader": ground.shader if ground != null else null,
			"dyn": dyn, "enums": enums, "eco": eco, "fog": host._fog,
			"memory": host._memory_texture, "memory_only": cover != null and cover.memory_climate_only}, true)
	# 光照与风只遍历一次，三个材质共用同一份快照。调用方可原地更新 state。
	if not rebind and previous.sun == sun and previous.state == state:
		return
	var old: Dictionary = previous.get("state", {})
	for name in state:
		var value: Variant = state[name]
		if not rebind and old.has(name) and old[name] == value:
			continue
		if name not in RESOURCE_OVERRIDES:
			_set_param(host, name, value)
		if ground != null and name not in COVER_OVERRIDES:
			ground.set_shader_parameter(name, value)
	if rebind or previous.sun != sun or old.has("tod_sun_dir") != state.has("tod_sun_dir"):
		if not state.has("tod_sun_dir"):
			_set_param(host, "tod_sun_dir", sun)
		if ground != null:
			ground.set_shader_parameter("tod_sun_dir", sun)
	previous.sun = sun
	previous.state = state.duplicate()
