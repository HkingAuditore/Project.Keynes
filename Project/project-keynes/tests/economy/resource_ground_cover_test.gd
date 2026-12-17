extends SceneTree

# ResourceGroundCover: LUT encoding, fog-memory only writes, throttled uploads, art contract.
const Catalog = preload("res://scripts/rendering/resource_visual_catalog.gd")
const Layer = preload("res://scripts/rendering/resource_visual_layer.gd")
const Geometry = preload("res://scripts/rendering/resource_visual_geometry.gd")
const Intel = preload("res://scripts/rendering/building_visual_intel_cache.gd")
const LayerTest = preload("res://tests/economy/resource_visual_layer_test.gd")
var checks := 0
var failures := 0

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var cover_shader_source := FileAccess.get_file_as_string(
		"res://shaders/resource_ground_cover.gdshader")
	_expect("ground cover shares fog-memory wash with terrain and props",
		cover_shader_source.contains("include \"res://shaders/include/fog_memory.gdshaderinc\"")
		and cover_shader_source.contains("pk_fog_memory_wash(out_pm / out_a, fog_k, fog_gray_strength)"))
	_expect("ground cover suppresses fragments in terrain fog early-out",
		cover_shader_source.contains("fog_early_out_enabled")
		and cover_shader_source.contains("fog_k <= fog_early_out_k"))
	var fog_memory_source := FileAccess.get_file_as_string(
		"res://shaders/include/fog_memory.gdshaderinc")
	_expect("fog memory preserves source color through multiplicative tint",
		fog_memory_source.contains("return col * mix(vec3(1.0), FOG_MEMORY_TINT, amt)"))
	_expect("animal traces use independent terrain-normal lighting",
		cover_shader_source.contains("vec3 ground_n = normalize(vec3(terrain_xy, 1.0))")
		and cover_shader_source.contains("vec3 trace_rgb = t.rgb / max(t.a, 0.0001) * ground_light")
		and cover_shader_source.contains("sample_world_lighting(map_uv)"))
	_expect("Material Studio exposes cover and animal-trace controls while hiding unused shader fields",
		MaterialCatalog.is_authoring_uniform(&"resource_ground_cover", &"cover_opacity", TYPE_FLOAT)
		and MaterialCatalog.is_authoring_uniform(&"resource_ground_cover", &"trace_noise_strength", TYPE_FLOAT)
		and not MaterialCatalog.is_authoring_uniform(&"resource_ground_cover", &"clump_strength", TYPE_FLOAT)
		and not MaterialCatalog.is_authoring_uniform(&"resource_ground_cover", &"cover_slope_fit", TYPE_FLOAT)
		and not cover_shader_source.contains("uniform float clump_strength")
		and not cover_shader_source.contains("uniform float cover_slope_fit"))
	var art := ResourceArtLibrary.shared()
	_expect("manifest v2 with 16 cover and 9 fauna layers", art.version >= 2 and art.cover_layer_count() == 16
		and art.cover_albedo != null and art.cover_albedo.get_layers() == 16 and art.cover_normal != null
		and art.fauna != null and art.fauna.get_layers() == 9 and art.fauna_count == 8)
	_expect("albedo array is imported as VRAM-compressed 2D array", art.cover_albedo is CompressedTexture2DArray)
	var styles := Catalog.entries()
	var every_plant := true
	for e in styles:
		if int(e.family) == 0 and int(e.form) != 26:
			every_plant = every_plant and art.cover_layer(e.id) >= 0 and art.cover_layer(e.id) < 13
	_expect("every wild plant species owns a generated community layer", every_plant)
	_expect("herds map to grazing traces, fish to none", art.trace_layer_for("bio.pig") == art.cover_layer("trace.mud")
		and art.trace_layer_for("bio.camel") == art.cover_layer("trace.sand")
		and art.trace_layer_for("bio.cattle") == art.cover_layer("trace.pasture") and art.trace_layer_for("marine_fish") < 0)

	var map: MapData = LayerTest.make_map(6, 4)
	var intel := Intel.new()
	intel.configure(map.cell_count())
	var layer := Layer.new()
	root.add_child(layer)
	layer.profile = load("res://data/visual/resource_default.tres").duplicate(true)
	var world := WorldData.new()
	world.world_bounds = Rect2(-30, -30, 300, 200)
	world.lut_dims = Vector2i(map.cell_count(), 1)
	_expect("layer configures with ground cover", bool(layer.configure(map, world, 22.0, intel).ok))
	var cover: ResourceGroundCover = layer.ground_cover()
	var impostor_source := MaterialSyncHub.load_source_material(&"resource_impostor")
	var original_river_threshold: Variant = impostor_source.get_shader_parameter(&"river_clear_threshold")
	var geometry_context = Geometry.Context.new(layer, false)
	_expect("resource geometry reads river clearance from the Material Studio source",
		is_equal_approx(float(geometry_context.river_clear_threshold), float(original_river_threshold)))
	MaterialSyncHub.push_param(&"resource_impostor", &"river_clear_threshold", 0.71)
	geometry_context = Geometry.Context.new(layer, false)
	_expect("river clearance edits invalidate resource geometry and reach new build slices",
		is_equal_approx(float(geometry_context.river_clear_threshold), 0.71)
		and not layer._dirty.is_empty())
	MaterialSyncHub.push_param(&"resource_impostor", &"river_clear_threshold", original_river_threshold)
	_expect("cover binds offset grid for high-quality field blending",
		bool(cover.material().get_shader_parameter("cover_grid_bound"))
		and cover.material().get_shader_parameter("cover_grid_dims") == Vector2(map.width, map.height))
	var cover_source := MaterialSyncHub.load_source_material(&"resource_ground_cover")
	_expect("canonical cover material binds sparse noise and height blending",
		is_equal_approx(float(cover.material().get_shader_parameter("cover_noise_strength")),
			float(cover_source.get_shader_parameter("cover_noise_strength")))
		and is_equal_approx(float(cover.material().get_shader_parameter("cover_noise_scale_hex")),
			float(cover_source.get_shader_parameter("cover_noise_scale_hex")))
		and is_equal_approx(float(cover.material().get_shader_parameter("cover_height_blend")),
			float(cover_source.get_shader_parameter("cover_height_blend")))
		and is_equal_approx(float(cover.material().get_shader_parameter("trace_noise_strength")),
			float(cover_source.get_shader_parameter("trace_noise_strength")))
		and is_equal_approx(float(cover.material().get_shader_parameter("trace_noise_scale_hex")),
			float(cover_source.get_shader_parameter("trace_noise_scale_hex")))
		and is_equal_approx(float(cover.material().get_shader_parameter("trace_height_blend")),
			float(cover_source.get_shader_parameter("trace_height_blend")))
		and is_equal_approx(float(cover.material().get_shader_parameter("trace_opacity")),
			float(cover_source.get_shader_parameter("trace_opacity")))
		and is_equal_approx(float(cover.material().get_shader_parameter("cover_opacity")),
			float(cover_source.get_shader_parameter("cover_opacity")))
		and is_equal_approx(float(cover.material().get_shader_parameter("far_opacity")),
			float(cover_source.get_shader_parameter("far_opacity"))))
	var exposed_cover_controls: Array[String] = [
		"plant_alpha_low", "plant_alpha_high", "plant_clump_low", "plant_clump_high",
		"cover_noise_threshold", "cover_noise_feather", "cover_noise_power",
		"cover_height_probe_hex", "cover_height_relief_low", "cover_height_relief_high",
		"trace_noise_threshold", "trace_noise_feather", "trace_noise_power",
		"trace_alpha_low", "trace_alpha_high", "trace_clump_low", "trace_clump_high",
		"trace_light_gain", "cover_saturation", "cover_gain", "cover_grade",
		"light_gain", "light_neutralize", "cover_sky_gain", "cover_sun_gain",
	]
	for uniform_name in exposed_cover_controls:
		var shader_value: Variant = cover.material().get_shader_parameter(StringName(uniform_name))
		var authored_value: Variant = cover_source.get_shader_parameter(StringName(uniform_name))
		var matches: bool = shader_value == authored_value
		if typeof(authored_value) == TYPE_FLOAT:
			matches = is_equal_approx(float(shader_value), float(authored_value))
		_expect("Material Studio source binds %s" % uniform_name, matches)
	var panel_script: Script = load("res://addons/keynes_material_studio/material_studio_panel.gd") as Script
	_expect("Material Studio has the localized ground-cover entry",
		String(MaterialCatalog.find_entry(&"resource_ground_cover").get("label", ""))
			== "地表覆盖与动物痕迹")
	if panel_script != null:
		var panel = panel_script.new()
		root.add_child(panel)
		await process_frame
		panel.call("_select_material", &"resource_ground_cover")
		panel.get("_param_search").text = "动物足迹"
		panel.call("_rebuild_param_editor")
		_expect("Material Studio search finds animal-trace tuning controls",
			panel.get("_selected_id") == &"resource_ground_cover"
			and panel.get("_params_vbox").get_child_count() > 0)
		panel.queue_free()
		await process_frame
	var original_cover_noise: Variant = cover_source.get_shader_parameter(&"cover_noise_strength")
	MaterialSyncHub.push_param(&"resource_ground_cover", &"cover_noise_strength", 0.13)
	await process_frame
	_expect("Material Studio edits update the live cover material",
		is_equal_approx(float(cover.material().get_shader_parameter("cover_noise_strength")), 0.13))
	layer.profile.ground_cover_noise_strength = 0.77
	cover.apply_profile(layer.profile)
	_expect("profile refresh cannot overwrite the Material Studio cover value",
		is_equal_approx(float(cover.material().get_shader_parameter("cover_noise_strength")), 0.13))
	MaterialSyncHub.push_param(&"resource_ground_cover", &"cover_noise_strength", original_cover_noise)
	_expect("cover sits below props in the same draw subtree", cover != null and layer.get_child(0) == cover and cover.z_index == 0 and not cover.top_level)
	layer.set_context(false, 11)
	var wheat := _index(styles, "bio.wheat")
	var maize := _index(styles, "bio.maize")
	var pig := _index(styles, "bio.pig")
	var bands := PackedByteArray()
	bands.resize(styles.size())
	bands[wheat] = 3
	bands[maize] = 2
	bands[pig] = 2
	var always := func(_s: int, _b: int) -> bool: return true
	var texel := cover.encode_cell(bands, false, 0, always)
	var r := texel.r8
	_expect("primary community is the most abundant species", r / 16 == art.cover_layer("bio.wheat") and r % 16 == art.cover_layer("bio.maize"))
	_expect("abundance channels are non-zero and ordered", texel.g8 > 0 and texel.b8 > 0 and texel.g8 >= texel.b8)
	_expect("pig herd leaves a mud trace", texel.a8 / 64 == art.cover_layer("trace.mud") - art.cover_layer("trace.pasture") + 1 and texel.a8 % 64 > 0)
	var never := func(_s: int, _b: int) -> bool: return false
	_expect("hidden herds leave no trace", cover.encode_cell(bands, false, 0, never).a8 == 0)
	_expect("water cells carry no ground cover", cover.encode_cell(bands, true, 0, always) == Color(0, 0, 0, 0))
	var cleared := cover.encode_cell(bands, false, 15, always)
	_expect("settlement core thins the wild cover", cleared.g8 < texel.g8 and cleared.g8 > 0)
	var single := PackedByteArray()
	single.resize(styles.size())
	single[maize] = 2
	var only := cover.encode_cell(single, false, 0, always)
	_expect("single species has no secondary weight", only.r8 / 16 == art.cover_layer("bio.maize") and only.b8 == 0)

	# Unobserved cells stay empty; observation writes exactly the observed cell.
	layer.prepare_frame(0.0, Vector3.UP, {})
	var empty := true
	for cell in map.cell_count():
		empty = empty and cover.read_cell(cell) == Color(0, 0, 0, 0)
	_expect("unobserved cells stay empty", empty)
	map.bio_occupancy_bits_arr[3] = 1 << int(styles[wheat].bit)
	map.publish_resource_visual_inputs(MapData.RESOURCE_VISUAL_BANDS, PackedInt32Array([3]))
	for frame in 4:
		layer._observe_until(Time.get_ticks_usec() + 20000)
	_expect("observing a wheat cell writes its community", cover.read_cell(3).r8 / 16 == art.cover_layer("bio.wheat") and cover.read_cell(3).g8 > 0)
	_expect("neighbouring empty cell stays empty", cover.read_cell(2) == Color(0, 0, 0, 0))
	_expect("change marks the LUT dirty and a forced flush uploads", cover.dirty() and cover.flush(true) and not cover.dirty())
	var uploads := int(cover.diagnostics().uploads)
	for frame in 4:
		layer._observe_until(Time.get_ticks_usec() + 20000)
		cover.flush(true)
	_expect("no upload without an observation change", int(cover.diagnostics().uploads) == uploads)
	cover.write_cell(1, Color8(16, 200, 0, 0))
	_expect("uploads are throttled", not cover.flush() and cover.dirty())
	# Layer 0 (r8 / 16 == 0, g8 > 0) must still compute non-zero edge weight against empty neighbors.
	cover.write_cell(0, Color8(0, 220, 0, 0))
	_expect("layer 0 cell computes non-zero edge weight", cover._edge_image.get_pixel(0, 0).r > 0.0)
	cover.write_cell(0, Color(0, 0, 0, 0))
	layer.set_context(true, 11)
	map.visible_arr[3] = 0
	map.bio_occupancy_bits_arr[3] = 0
	map.publish_resource_visual_inputs(MapData.RESOURCE_VISUAL_BANDS, PackedInt32Array([3]))
	for frame in 3:
		layer._observe_until(Time.get_ticks_usec() + 20000)
		layer._drain_cover_pending(Time.get_ticks_usec() + 20000)
	_expect("hidden cell keeps remembered community under fog", cover.read_cell(3).g8 > 0)
	map.visible_arr[3] = 1
	map.publish_resource_visual_inputs(MapData.RESOURCE_VISUAL_BANDS, PackedInt32Array([3]))
	for frame in 3:
		layer._observe_until(Time.get_ticks_usec() + 20000)
	_expect("re-observed extinct community is cleared", cover.read_cell(3).g8 == 0)
	layer.profile.ground_cover_enabled = false
	layer.prepare_frame(0.0, Vector3.UP, {})
	_expect("profile switch hides the cover", not cover.visible)
	var mesh := ResourceGroundCover.build_quad_mesh(Rect2(0, 0, 100, 50), 80.0)
	_expect("wrap copies: three quads", mesh.get_surface_count() == 1 and mesh.surface_get_array_len(0) == 12)
	_test_shared_neighbors()
	print("resource ground cover: %d checks, %d failures" % [checks, failures])
	layer.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)

func _index(styles: Array[Dictionary], id: String) -> int:
	for i in styles.size():
		if styles[i].id == id:
			return i
	return -1

func _expect(label: String, ok: bool) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("[%s] %s" % ["PASS" if ok else "FAIL", label])

# The dummy renderer does not retain MultiMesh transform buffers for readback.
# Observe the actual upload payload in every run and compare it to GPU-backed
# readback too whenever a rendering device is present.
class UploadProbe extends ResourceGroundCover:
	var submitted := PackedFloat32Array()

	func _upload_instances(transforms: PackedFloat32Array) -> void:
		submitted = transforms
		super._upload_instances(transforms)

	func uploaded_transform(i: int) -> Transform2D:
		var at := i * 8
		return Transform2D(Vector2(submitted[at], submitted[at + 4]),
			Vector2(submitted[at + 1], submitted[at + 5]), Vector2(submitted[at + 3], submitted[at + 7]))


func _test_shared_neighbors() -> void:
	var cover := UploadProbe.new()
	root.add_child(cover)
	var neighbors := PackedInt32Array([1, -1, -1, -1, -1, -1, 0, 2, -1, -1, -1, -1, 1, -1, -1, -1, -1, -1])
	cover.configure(Catalog.entries(), 10.0, Vector2i(3, 1), Rect2(0, 0, 80, 40), 80.0,
		null, null, neighbors, Vector2i(3, 1), PackedInt32Array([0, 0, 1, 0, 2, 0]))
	var mesh := cover._multi_mesh
	var plant := Color8(0, 220, 0, 0)
	cover.write_cell(0, plant)
	cover.write_cell(2, Color8(0, 0, 0, 1))
	cover.flush(true)
	_expect("plant and trace share one neighbor across wraps", mesh.instance_count == 3 and cover._wrap_copies[0].multimesh == mesh)
	cover.write_cell(0, Color(0, 0, 0, 0))
	cover.flush(true)
	var positions := []
	for i in mesh.instance_count:
		var uploaded := cover.uploaded_transform(i)
		positions.append(roundi(uploaded.origin.x / (10.0 * sqrt(3.0))))
		if DisplayServer.get_name() != "headless":
			_expect("rendered transform matches submitted position", mesh.get_instance_transform_2d(i).is_equal_approx(uploaded))
	positions.sort()
	_expect("shared neighbor survives removal with exact remaining positions", positions == [1, 2])
	cover.write_cell(2, Color(0, 0, 0, 0))
	cover.write_cell(0, plant)
	cover.flush(true)
	_expect("remove and reinsert between uploads", mesh.instance_count == 2)
	cover.clear_cells()
	cover.flush(true)
	_expect("clear removes all references", mesh.instance_count == 0)
	cover.write_cell(1, plant)
	cover.flush(true)
	_expect("reuse after clear rebuilds both neighbors", mesh.instance_count == 3)
	var exact := true
	for mask in [0, 1, 3, 2, 6, 7, 5, 4, 0]:
		var before := mesh.instance_count
		var expected := []
		for cell in 3:
			cover.write_cell(cell, plant if mask & (1 << cell) else Color(0, 0, 0, 0))
			if mask & (7 << cell >> 1):
				expected.append(cell)
		exact = exact and mesh.instance_count == before
		cover.flush(true)
		var actual := []
		if mesh.instance_count > 0:
			exact = exact and cover.submitted.size() == mesh.instance_count * 8
		for i in mesh.instance_count:
			var pose := cover.uploaded_transform(i)
			if DisplayServer.get_name() != "headless":
				exact = exact and mesh.get_instance_transform_2d(i).is_equal_approx(pose)
			var cell := roundi(pose.origin.x / (10.0 * sqrt(3.0)))
			actual.append(cell)
			exact = exact and pose.is_equal_approx(Transform2D(0.0, Vector2(10.0 * sqrt(3.0) * cell, 0)))
		actual.sort()
		exact = exact and actual == expected
	_expect("every occupancy mask matches the full union only at flush", exact)
	cover.queue_free()
