extends SceneTree

# 真 GPU：贴地植被跨两种坡向，高档逐像素变化；树冠仍只读取平坦的中心点。
const Shrubs = preload("res://scripts/rendering/shrub_layer.gd")
const Profile = preload("res://scripts/data/shrub_visual_profile.gd")
var viewport: SubViewport
var camera: Camera2D
var subject: MultiMeshInstance2D
var mat: ShaderMaterial
var style_image: Image
var checks := 0
var failures := 0
var output := "res://tmp/vegetation_pixel_normal_qa"
var flat_image: Image
var slope_image: Image

func _init() -> void:
	call_deferred("run")

func run() -> void:
	if not root.is_node_ready():
		await root.ready
	await process_frame
	output += "/" + RenderingServer.get_current_rendering_method()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
	viewport = SubViewport.new()
	viewport.size = Vector2i(256, 128)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	camera = Camera2D.new()
	camera.position = Vector2(128, 64)
	viewport.add_child(camera)
	subject = MultiMeshInstance2D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.use_custom_data = true
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE * 1.24
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform_2d(0, Transform2D(0.0, Vector2(90, 90), 0.0, Vector2(128, 64)))
	mm.set_instance_color(0, Color(0.3, 0.5, 0.22, 1))
	mm.set_instance_custom_data(0, Color(0.5, 0.5, 0.37, Shrubs.pack_form(2, 9)))
	subject.multimesh = mm
	viewport.add_child(subject)
	flat_image = Image.create(64, 32, false, Image.FORMAT_RGBA8)
	flat_image.fill(Color(0.5, 0.5, 0, 1))
	slope_image = flat_image.duplicate()
	for y in 32:
		for x in 64:
			if x < 30 or x > 33:
				slope_image.set_pixel(x, y, Color(0.12 if x < 32 else 0.88, 0.5, 0, 1))
	for variant in ["source", "family", "tiled_family", "mobile_high", "mobile_mid"]:
		_configure(variant)
		if variant == "tiled_family":
			var uniforms := mat.shader.get_shader_uniform_list().map(func(u): return String(u.name))
			_expect("vegetation keeps the horizon and releases unused sky and direction arrays",
				uniforms.has("visual_horizon_tiles") and not uniforms.has("visual_gi_sky_tiles")
				and not uniforms.has("visual_horizon_dir0_tiles") and not uniforms.has("visual_horizon_dir1_tiles"))
		mat.set_shader_parameter("terrain_normal_tex_bound", true)
		for quality in [1, 2]:
			mat.set_shader_parameter("veg_shade_quality", quality)
			_set_normals(flat_image, variant)
			var flat := await _capture(variant + "_q%d_flat" % quality)
			_set_normals(slope_image, variant)
			var sloped := await _capture(variant + "_q%d_slope" % quality)
			var delta := _difference(flat, sloped)
			var pixel_path: bool = quality == 2 and variant != "mobile_mid"
			_expect("%s q%d %s (delta %.5f)" % [variant, quality, "follows both slopes" if pixel_path else "keeps center normal", delta],
				_alpha(flat) > 50.0 and (delta > 0.0005 if pixel_path else delta < 0.00001))
			if pixel_path:
				mat.set_shader_parameter("terrain_normal_tex_bound", false)
				var unbound_slope := await _capture(variant + "_unbound_slope")
				_set_normals(flat_image, variant)
				var unbound_flat := await _capture(variant + "_unbound_flat")
				_expect(variant + " missing terrain normal is neutral", _difference(unbound_slope, unbound_flat) < 0.00001)
				mat.set_shader_parameter("terrain_normal_tex_bound", true)
				_set_normals(slope_image, variant)
				mat.set_shader_parameter("wrap_period_x", 256.0)
				var base := await _capture(variant + "_wrap_base")
				mm.set_instance_transform_2d(0, Transform2D(0.0, Vector2(90, 90), 0.0, Vector2(384, 64)))
				camera.position.x += 256.0
				camera.force_update_scroll()
				var wrapped := await _capture(variant + "_wrapped")
				_expect(variant + " wrap copy samples the same world slopes", _difference(base, wrapped) < 0.001)
				mm.set_instance_transform_2d(0, Transform2D(0.0, Vector2(90, 90), 0.0, Vector2(128, 64)))
				camera.position.x -= 256.0
				camera.force_update_scroll()
				mat.set_shader_parameter("wrap_period_x", 0.0)
		# 同一材质/合批路径内，树冠不能被高档贴地开关带入逐像素采样。
		_set_form(Profile.FORM_BROADLEAF)
		mat.set_shader_parameter("veg_shade_quality", 2)
		_set_normals(flat_image, variant)
		var canopy_flat := await _capture(variant + "_canopy_flat")
		_set_normals(slope_image, variant)
		var canopy_slopes := await _capture(variant + "_canopy_slopes")
		_expect(variant + " canopy keeps a shared center normal", _alpha(canopy_flat) > 200.0 and _difference(canopy_flat, canopy_slopes) < 0.00001)
		var tilted := flat_image.duplicate()
		tilted.fill(Color(0.88, 0.5, 0, 1))
		_set_normals(tilted, variant)
		var canopy_tilted := await _capture(variant + "_canopy_center_tilt")
		var skips_canopy_slope: bool = variant == "mobile_mid"
		_expect(variant + " canopy retains its original quality policy", _difference(canopy_flat, canopy_tilted) < 0.00001 if skips_canopy_slope else _difference(canopy_flat, canopy_tilted) > 0.002)
	# 草丛也用同一个片元路径，不能只对树冠生效。
	_configure("source")
	mat.set_shader_parameter("detail_form", Profile.FORM_GRASS)
	mat.set_shader_parameter("veg_shade_quality", 2)
	mat.set_shader_parameter("terrain_normal_tex_bound", true)
	_set_normals(flat_image, "source")
	var grass_flat := await _capture("grass_flat")
	_set_normals(slope_image, "source")
	var grass_slope := await _capture("grass_slope")
	_expect("grass also follows pixel terrain normals", _alpha(grass_flat) > 50.0 and _difference(grass_flat, grass_slope) > 0.0005)
	await _check_ground_tod()
	await _check_canopy_bounce()
	await _check_bitmap_forms()
	await _check_ordinary_ao_params()
	await _check_forest_grove()
	await _check_surface_wind()
	print("vegetation pixel normals: %d checks, %d failures; %s" % [checks, failures, output])
	viewport.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _configure(variant: String) -> void:
	style_image = null
	var prefix := ""
	if variant.contains("family"):
		prefix += "#define DETAIL_FAMILY_BATCH\n"
	if variant == "tiled_family":
		prefix += "#define MAP_VISUAL_TILED\n"
	if variant == "mobile_high":
		prefix += "#define MOBILE_QUALITY_HIGH\n"
	if variant == "mobile_mid":
		prefix += "#define MOBILE_QUALITY_MID\n"
	if variant == "bitmap_far":
		prefix += "#define PK_VEG_FAR_ONLY\n"
	if variant == "wind_direct":
		prefix += "#define PK_CLOUD_SHADOW_DIRECT\n"
	var grove := variant.begins_with("forest_grove")
	if grove:
		prefix += "#define PK_VEG_GROVE\n"
	if variant == "forest_grove_lit":
		prefix += "#define PK_VEG_GROVE_LIGHTING\n"
	if variant == "web_low_family":
		prefix += Shrubs.web_define_prefix(0, false, true)
	var shader := Shader.new()
	shader.code = prefix + Shrubs._SHADER_CODE
	mat = ShaderMaterial.new()
	mat.shader = shader
	Shrubs._bind_crown_art(mat)
	subject.material = mat
	mat.set_shader_parameter("world_origin", Vector2.ZERO)
	mat.set_shader_parameter("world_size", Vector2(256, 128))
	mat.set_shader_parameter("lut_dims", Vector2.ONE)
	mat.set_shader_parameter("dyn_lut", _texture(Color(0.6, 0.65, 0, 1)))
	mat.set_shader_parameter("eco_lut", _texture(Color(1, 0, 0, 0)))
	mat.set_shader_parameter("detail_form", Profile.FORM_GRASS)
	mat.set_shader_parameter("terrain_normal_influence", 1.0)
	mat.set_shader_parameter("terrain_valley_ao_strength", 0.0)
	mat.set_shader_parameter("wind_strength", 0.0)
	mat.set_shader_parameter("day_night_enabled", false)
	mat.set_shader_parameter("tod_debug_sun_position_enabled", true)
	mat.set_shader_parameter("tod_sun_dir", Vector3(0.8, 0, 0.6))
	if variant == "tiled_family":
		mat.set_shader_parameter("visual_domain_origin", Vector2.ZERO)
		mat.set_shader_parameter("visual_domain_size", Vector2(256, 128))
		mat.set_shader_parameter("visual_grid_size", Vector2(2, 1))
		mat.set_shader_parameter("visual_interior_size", Vector2(32, 32))
		mat.set_shader_parameter("visual_layer_size", Vector2(36, 36))
		mat.set_shader_parameter("visual_logical_resolution", Vector2(64, 32))
		mat.set_shader_parameter("visual_gutter_px", 2.0)
		var idx := Image.create(36, 36, false, Image.FORMAT_RGBA8)
		idx.fill(Color(0, 0, 0, 1))
		var indices := Texture2DArray.new()
		indices.create_from_images([idx, idx])
		mat.set_shader_parameter("visual_map_index_tiles", indices)
	else:
		mat.set_shader_parameter("map_index_atlas", _texture(Color(0, 0, 0, 1)))
	if variant.contains("family"):
		var lut := Image.create(16, 32, false, Image.FORMAT_RGBAF)
		lut.set_pixel(3, 0, Color(float(Profile.FORM_GRASS), 1.0, 0.64, 1.0))
		lut.set_pixel(4, 0, Color(0, 0, 0.38, 0.55))
		lut.set_pixel(5, 0, Color(0, 0, 1, 1))
		style_image = lut
		Shrubs.Family_materials.bind_body_style(mat, ImageTexture.create_from_image(style_image))

func _check_canopy_bounce() -> void:
	_configure("source")
	_set_form(Profile.FORM_BROADLEAF)
	mat.set_shader_parameter("veg_shade_quality", 2)
	mat.set_shader_parameter("world_lighting_tex_bound", true)
	mat.set_shader_parameter("world_lighting_tex", _texture(Color(0, 0, 0, 1)))
	var neutral := await _capture("canopy_bounce_neutral")
	mat.set_shader_parameter("world_lighting_tex", _texture(Color(0.6, 0.0, 0.0, 1)))
	var bounce := await _capture("canopy_bounce_red")
	_expect("canopy responds to anchor RGB while shadow and coverage stay fixed",
		_alpha(neutral) > 50.0 and is_equal_approx(_alpha(neutral), _alpha(bounce))
		and _difference(neutral, bounce) > 0.002)


func _check_ordinary_ao_params() -> void:
	# The ordinary PC vegetation material keeps its per-pixel AO path in both the
	# medium and high runtime quality tiers. These four material parameters must
	# therefore change rendered pixels in each tier.
	_configure("source")
	mat.set_shader_parameter("terrain_normal_tex_bound", true)
	_set_normals(flat_image, "source")
	mat.set_shader_parameter("shading_enabled", 1.0)
	_set_form(Profile.FORM_BROADLEAF)
	subject.multimesh.set_instance_custom_data(0, Color(0.5, 0.5, 0.37, Shrubs.pack_form(2, 9)))
	var defaults := {
		"ground_ao_strength": 0.61,
		"ground_ao_radius": 1.26,
		"floor_shadow_strength": 0.37,
		"contact_ao_strength": 0.22,
	}
	var probes := {
		"ground_ao_strength": [0.0, 1.0],
		"ground_ao_radius": [0.1, 8.0],
		"floor_shadow_strength": [0.0, 2.0],
		"contact_ao_strength": [0.0, 1.0],
	}
	for quality in [1, 2]:
		mat.set_shader_parameter("veg_shade_quality", quality)
		for param in probes:
			for key in defaults:
				mat.set_shader_parameter(key, defaults[key])
			var values: Array = probes[param]
			mat.set_shader_parameter(param, values[0])
			var low := await _capture("ao_q%d_%s_low" % [quality, param])
			mat.set_shader_parameter(param, values[1])
			var high := await _capture("ao_q%d_%s_high" % [quality, param])
			var delta := _pixel_difference(low, high)
			_expect("PC q%d %s changes vegetation pixels (delta %.5f)" % [quality, param, delta],
				_alpha(low) > 50.0 and delta > 0.0005)


func _check_forest_grove() -> void:
	for variant in ["forest_grove", "forest_grove_lit"]:
		_configure(variant)
		_set_form(Profile.FORM_BROADLEAF)
		mat.set_shader_parameter("terrain_normal_tex_bound", true)
		mat.set_shader_parameter("veg_shade_quality", 2)
		_set_normals(flat_image, variant)
		var flat := await _capture(variant + "_flat")
		_set_normals(slope_image, variant)
		var slope := await _capture(variant + "_slope")
		_expect(variant + " samples the shared anchor normal, not per-pixel slopes",
			_alpha(flat) > 50.0 and _difference(flat, slope) < 0.00001)
		var tilted := flat_image.duplicate()
		tilted.fill(Color(0.88, 0.5, 0, 1))
		_set_normals(tilted, variant)
		var center_tilt := await _capture(variant + "_center_tilt")
		var uses_lighting: bool = variant == "forest_grove_lit"
		_expect(variant + " keeps its anchor-normal lighting policy",
			_difference(flat, center_tilt) > 0.002 if uses_lighting
				else _difference(flat, center_tilt) < 0.00001)


func _check_bitmap_forms() -> void:
	for variant in ["source", "bitmap_far", "web_low_family"]:
		_configure(variant)
		# Snow mounds only appear with snow. Use just enough to reveal them.
		mat.set_shader_parameter("dyn_lut", _texture(Color(0.6, 0.65, 0.22, 1.0)))
		subject.multimesh.set_instance_custom_data(0, Color(0.5, 0.5, 0.37, Shrubs.pack_form(0, 1)))
		for form in range(Profile.FORM_PEAT_TUFT + 1):
			_set_form(form)
			var sprite := await _capture("%s_form_%02d" % [variant, form])
			_expect("%s form %d has bitmap coverage" % [variant, form], _alpha(sprite) > 15.0)
			if variant == "source" and form in [Profile.FORM_GRASS, Profile.FORM_ROCK, Profile.FORM_SCREE]:
				mat.set_shader_parameter("weather_wind_boost", 1.0)
				var gust := await _capture("%s_form_%02d_gust" % [variant, form])
				mat.set_shader_parameter("weather_wind_boost", 0.0)
				var delta := _pixel_difference(sprite, gust)
				_expect("wind moves grass and leaves minerals fixed (form %d, delta %.6f)" % [form, delta],
					delta > 0.0005 if form == Profile.FORM_GRASS else delta < 0.00001)
		mat.set_shader_parameter("crown_art_bound", false)
		var missing := await _capture(variant + "_missing_bitmap")
		_expect(variant + " missing art produces no procedural body", _alpha(missing) < 0.01)


func _check_surface_wind() -> void:
	_configure("wind_direct")
	var source := Shrubs.new()
	subject.multimesh.mesh = Shrubs.ShrubScatter._build_shrub_mesh(source)
	source.free()
	mat.set_shader_parameter("wind_strength", 1.0)
	# 每段各 4 行，第三段为风车积分角度，植被只消费前两段。
	var field := Image.create(8, 12, false, Image.FORMAT_RGBA8)
	field.fill(Color8(255, 128, 255, 128))
	for y in 8:
		for x in 8:
			var east := (x < 4) == (y < 4)
			field.set_pixel(x, y, Color8(255 if east else 1, 128, 255, 255))
	var wind := ImageTexture.create_from_image(field)
	RenderingServer.global_shader_parameter_set("surface_wind_tex", wind)
	RenderingServer.global_shader_parameter_set("surface_wind_domain", Vector4(0, 0, 1.0 / 256.0, 1.0 / 128.0))
	RenderingServer.global_shader_parameter_set("surface_wind_bound", true)
	for form in [Profile.FORM_GRASS, Profile.FORM_REED, Profile.FORM_SHRUB,
			Profile.FORM_BROADLEAF, Profile.FORM_CONIFER, Profile.FORM_PALM, Profile.FORM_ROCK, Profile.FORM_SCREE]:
		_set_form(form)
		subject.multimesh.set_instance_custom_data(0, Color(0.25, 0.5, 0.37, Shrubs.pack_form(0, 1)))
		RenderingServer.global_shader_parameter_set("surface_wind_phase", 0.0)
		var right := await _capture("wind_%d_right" % form)
		RenderingServer.global_shader_parameter_set("surface_wind_phase", 1.0)
		var left := await _capture("wind_%d_left" % form)
		var diff := _pixel_difference(right, left)
		var rigid: bool = form in [Profile.FORM_ROCK, Profile.FORM_SCREE]
		_expect("local wind response form %d (delta %.6f)" % [form, diff],
			_alpha(right) > 15.0 and (diff < 0.00001 if rigid else diff > 0.001))
		if form == Profile.FORM_GRASS:
			var root_rect := Rect2i(125, 61, 6, 6)
			_expect("grass roots remain fixed while leaf tips bend", _alpha(right.get_region(root_rect)) > 5.0
				and _pixel_difference(right.get_region(root_rect), left.get_region(root_rect)) < 0.00001)
			RenderingServer.global_shader_parameter_set("surface_wind_phase", 0.0)
			subject.multimesh.set_instance_custom_data(0, Color(0.75, 0.5, 0.37, Shrubs.pack_form(0, 1)))
			var other := await _capture("wind_spatial_left")
			_expect("the same local wind in either weather slice bends the same way",
				_pixel_difference(other, left) < 0.00001)
	_set_form(Profile.FORM_GRASS)
	field.fill_rect(Rect2i(0, 0, 8, 8), Color8(128, 128, 255, 255))
	wind.update(field)
	var still := await _capture("wind_still")
	RenderingServer.global_shader_parameter_set("surface_wind_time", 7.0)
	var later := await _capture("wind_still_later")
	_expect("calm grass stays still even with residual pressure and a moving clock",
		_alpha(still) > 15.0 and _pixel_difference(still, later) < 0.00001)
	RenderingServer.global_shader_parameter_set("surface_wind_bound", false)
	RenderingServer.global_shader_parameter_set("surface_wind_time", 0.0)
	RenderingServer.global_shader_parameter_set("surface_wind_phase", 0.0)
	RenderingServer.global_shader_parameter_set("surface_wind_domain", Vector4(0, 0, 1, 1))
	RenderingServer.global_shader_parameter_set("surface_wind_tex", null)


func _check_ground_tod() -> void:
	# Climate is uniform: moving only the climate anchor must not move high-quality
	# ground lighting. The patch itself straddles the real Earth daylight terminator.
	for variant in ["source", "family", "tiled_family", "mobile_high"]:
		_configure(variant)
		mat.set_shader_parameter("veg_shade_quality", 2)
		_set_normals(flat_image, variant)
		mat.set_shader_parameter("day_night_enabled", true)
		mat.set_shader_parameter("tod_debug_sun_uv", Vector2(0.25, 0.5))
		var mm := subject.multimesh
		mm.set_instance_custom_data(0, Color(0.3, 0.5, 0.37, Shrubs.pack_form(2, 9)))
		var west := await _capture(variant + "_tod_anchor_west")
		mm.set_instance_custom_data(0, Color(0.7, 0.5, 0.37, Shrubs.pack_form(2, 9)))
		var east := await _capture(variant + "_tod_anchor_east")
		_expect(variant + " ground TOD follows pixels, not climate anchor", _difference(west, east) < 0.00001)
		_expect(variant + " one patch crosses the terminator", _luma(west, 0, 128) > _luma(west, 128, 256) * 1.4)
		mm.set_instance_custom_data(0, Color(0.5, 0.5, 0.37, Shrubs.pack_form(2, 9)))
		mat.set_shader_parameter("tod_debug_sun_uv", Vector2(0.5, 0.5))
		var noon := await _capture(variant + "_tod_noon")
		mat.set_shader_parameter("tod_debug_sun_uv", Vector2(0.0, 0.5))
		var night := await _capture(variant + "_tod_night")
		_expect(variant + " ground night dims and cools", _luma(noon, 0, 256) > _luma(night, 0, 256) * 1.5
			and _blue_ratio(night) > _blue_ratio(noon))
		mat.set_shader_parameter("wrap_period_x", 256.0)
		var base := await _capture(variant + "_tod_wrap_base")
		mm.set_instance_transform_2d(0, Transform2D(0.0, Vector2(90, 90), 0.0, Vector2(384, 64)))
		camera.position.x += 256.0
		camera.force_update_scroll()
		var wrapped := await _capture(variant + "_tod_wrap_copy")
		_expect(variant + " wrapped ground retains its TOD", _difference(base, wrapped) < 0.001)
		mm.set_instance_transform_2d(0, Transform2D(0.0, Vector2(90, 90), 0.0, Vector2(128, 64)))
		camera.position.x -= 256.0
		camera.force_update_scroll()
		mat.set_shader_parameter("wrap_period_x", 0.0)
		# Horizon shadow crosses the patch while its climate anchor is unchanged.
		if variant != "mobile_high":
			var horizon := flat_image.duplicate()
			for y in horizon.get_height():
				for x in horizon.get_width():
					horizon.set_pixel(x, y, Color.WHITE if x < 32 else Color(0, 0, 0, 0))
			_set_raster(horizon, variant, "terrain_horizon_tex", "visual_horizon_tiles")
			mat.set_shader_parameter("terrain_horizon_tex_bound", true)
			mat.set_shader_parameter("day_night_enabled", false)
			mat.set_shader_parameter("terrain_horizon_debug_view", 2)
			var shadow := await _capture(variant + "_pixel_horizon")
			_expect(variant + " horizon visibility follows pixels", _luma(shadow, 128, 256) > _luma(shadow, 0, 128) * 1.5)
			mat.set_shader_parameter("terrain_horizon_debug_view", 0)
			var gi_lut := PackedVector3Array()
			for i in 16:
				var h := float(i) / 15.0 * 1.309
				gi_lut.append(Vector3(pow(cos(h), 2), sin(h), cos(h)))
			mat.set_shader_parameter("gi_horizon_lut", gi_lut)
			mat.set_shader_parameter("gi_lut_bound", true)
			mat.set_shader_parameter("terrain_horizon_strength", 0.0)
			mat.set_shader_parameter("sun_shade_strength", 0.0)
			var gi := await _capture(variant + "_pixel_gi")
			_expect(variant + " sky GI follows pixels without direct light", _luma(gi, 128, 256) > _luma(gi, 0, 128) * 1.2)
			mat.set_shader_parameter("gi_lut_bound", false)
			mat.set_shader_parameter("terrain_horizon_strength", 0.9)
			mat.set_shader_parameter("sun_shade_strength", 0.55)
			mat.set_shader_parameter("terrain_horizon_tex_bound", false)
			mat.set_shader_parameter("day_night_enabled", true)
		# Existing tree TOD remains per-instance, even within a mixed family shader.
		_set_form(Profile.FORM_BROADLEAF)
		mat.set_shader_parameter("tod_debug_sun_uv", Vector2(0.25, 0.5))
		mm.set_instance_custom_data(0, Color(0.3, 0.5, 0.37, Shrubs.pack_form(2, 9)))
		var tree_day := await _capture(variant + "_tree_day")
		mm.set_instance_custom_data(0, Color(0.7, 0.5, 0.37, Shrubs.pack_form(2, 9)))
		var tree_night := await _capture(variant + "_tree_night")
		_expect(variant + " tree retains shared anchor TOD", _difference(tree_day, tree_night) > 0.002)
		mm.set_instance_custom_data(0, Color(0.5, 0.5, 0.37, Shrubs.pack_form(2, 9)))

func _luma(image: Image, from_x: int, to_x: int) -> float:
	var total := 0.0
	var weight := 0.0
	for y in image.get_height():
		for x in range(from_x, to_x):
			var c := image.get_pixel(x, y)
			total += (c.r * 0.299 + c.g * 0.587 + c.b * 0.114) * c.a
			weight += c.a
	return total / maxf(weight, 0.001)

func _blue_ratio(image: Image) -> float:
	var red := 0.0
	var blue := 0.0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			red += c.r * c.a
			blue += c.b * c.a
	return blue / maxf(red, 0.001)

func _set_form(form: int) -> void:
	mat.set_shader_parameter("detail_form", form)
	if style_image != null:
		var entry := style_image.get_pixel(3, 0)
		entry.r = float(form)
		style_image.set_pixel(3, 0, entry)
		Shrubs.Family_materials.bind_body_style(mat, ImageTexture.create_from_image(style_image))

func _set_normals(image: Image, variant: String) -> void:
	_set_raster(image, variant, "terrain_normal_tex", "visual_terrain_normal_tiles")

func _set_raster(image: Image, variant: String, legacy_param: String, tiled_param: String) -> void:
	if variant != "tiled_family":
		mat.set_shader_parameter(legacy_param, ImageTexture.create_from_image(image))
		return
	var layers: Array[Image] = []
	for tile in 2:
		var part := Image.create(36, 36, false, Image.FORMAT_RGBA8)
		for y in 36:
			for x in 36:
				part.set_pixel(x, y, image.get_pixel(clampi(tile * 32 + x - 2, 0, 63), clampi(y - 2, 0, 31)))
		layers.append(part)
	var texture := Texture2DArray.new()
	texture.create_from_images(layers)
	mat.set_shader_parameter(tiled_param, texture)

func _texture(color: Color) -> ImageTexture:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)

func _capture(label: String) -> Image:
	for frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	image.save_png(output + "/" + label + ".png")
	return image

func _difference(a: Image, b: Image) -> float:
	var sum := 0.0
	for y in a.get_height():
		for x in a.get_width():
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			sum += (absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b)) * minf(p.a, q.a)
	return sum / float(a.get_width() * a.get_height())

func _pixel_difference(a: Image, b: Image) -> float:
	# Include alpha: ground AO and soft shadows change floor coverage, which
	# _difference() intentionally ignores when one side is transparent.
	var sum := 0.0
	for y in a.get_height():
		for x in a.get_width():
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			sum += absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) + absf(p.a - q.a)
	return sum / float(a.get_width() * a.get_height())

func _alpha(image: Image) -> float:
	var sum := 0.0
	for y in image.get_height():
		for x in image.get_width():
			sum += image.get_pixel(x, y).a
	return sum

func _expect(label: String, passed: bool) -> void:
	checks += 1
	if not passed:
		failures += 1
	print("[PASS] " if passed else "[FAIL] ", label)
