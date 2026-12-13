extends SceneTree

const FamilyLayerScript := preload("res://scripts/rendering/vegetation_family_layer.gd")
const ShrubLayerScript := preload("res://scripts/rendering/shrub_layer.gd")
const ProfileScript := preload("res://scripts/data/shrub_visual_profile.gd")

class TrackedLayer extends FamilyLayerScript:
	var visits := 0
	func _update_entry_lod_and_visibility(key: String) -> void:
		visits += 1
		super._update_entry_lod_and_visibility(key)

var _checks := 0
var _failures := 0


func _initialize() -> void:
	call_deferred("_run_and_finish")


func _run_and_finish() -> void:
	_run()
	_check_cold_family()
	_check_local_rebuild()
	_check_wrap_reuse()
	if "--benchmark" in OS.get_cmdline_user_args():
		await _benchmark_shadows()
	# Chunk replacement queues detached rendering nodes for end-of-frame release.
	await process_frame
	if EngineDebugger.has_capture("keynes_material"):
		EngineDebugger.unregister_message_capture("keynes_material")
	print("=== vegetation family layer: %d checks, %d failures ===" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _run() -> void:
	var tree = _make_source(ProfileScript.DetailKind.TREE, 3, 0.10)
	var conifer = _make_source(ProfileScript.DetailKind.CONIFER, 2, 0.60)
	var family = FamilyLayerScript.new()
	root.add_child(family)
	family.configure([tree, conifer], true)
	# 主 family buffer 与直立植被 shadow buffer 分帧上传。
	family.set_camera_view(Rect2(-100, -100, 200, 200), Vector2.ZERO, 1.2)
	family.rebuild_all()
	_expect("repeated builds keep just one pending shadow", family._pending_shadow_uploads.size() == 1)
	family.drain_one_shadow_upload()

	_expect("same-family profiles collapse into one superchunk batch", family._entries.size() == 1)
	var entry: Dictionary = family._entries.values()[0]
	var node: MultiMeshInstance2D = entry.node
	_expect("family batch concatenates all source instances",
		node.multimesh.instance_count == 5 and family.instance_count() == 5)
	var buffer := node.multimesh.buffer
	_expect("shadow receives identical instance data without a second upload request",
		family._shadow_entries.values()[0].multimesh.buffer == buffer and not family.drain_one_shadow_upload())
	_expect("family buffer interleaves styles for deterministic LOD prefixes",
		floori(buffer[15] * 0.25) == 0 and floori(buffer[31] * 0.25) == 1)
	_expect("family packing keeps the source sub_form and element count",
		is_equal_approx(buffer[31] - 4.0, ShrubLayerScript.pack_form(ShrubLayerScript.SUB_FORM_GROVE, 9)))
	family.set_enabled(false)
	_expect("disabling family immediately hides merged geometry", not node.visible)
	family.set_enabled(true)
	_expect("reenabling restores merged geometry", node.visible)
	var canopy_lut: Image = family._style_lut.get_image()
	_expect("style LUT carries per-style top-down form and evergreen phenology",
		int(round(canopy_lut.get_pixel(3, 0).r)) == ProfileScript.FORM_BROADLEAF
		and int(round(canopy_lut.get_pixel(3, 1).r)) == ProfileScript.FORM_CONIFER
		and canopy_lut.get_pixel(3, 1).g < canopy_lut.get_pixel(3, 0).g)
	var detached_source: MultiMeshInstance2D = tree._chunk_nodes[7]
	_expect("source profile draw nodes are suppressed", not tree._chunk_nodes[7].visible and not conifer._chunk_nodes[7].visible)
	_expect("style LUT is bound to the family material", bool(family.diagnostics().get("style_lut_bound", false)))

	family.set_camera_view(Rect2(Vector2(-100, -100), Vector2(200, 200)), Vector2.ZERO, 0.34)
	_expect("overview canopy keeps the sparse prefix",
		node.visible and node.multimesh.visible_instance_count == 1)
	family.set_camera_view(Rect2(Vector2(-100, -100), Vector2(200, 200)), Vector2.ZERO, 0.95)
	_expect("near canopy reveals the complete merged batch", node.multimesh.visible_instance_count == 5)
	_expect("canopy uses one consolidated shadow batch near zoom",
		family._shadow_entries.size() == 1 and family._shadow_entries.values()[0].visible == false)
	# 阴影门槛是 1.10；上面的 0.95 应保持隐藏。
	family.set_camera_view(Rect2(Vector2(-100, -100), Vector2(200, 200)), Vector2.ZERO, 1.20)
	_expect("consolidated canopy shadow enables at zoom 1.10+",
		family._shadow_entries.values()[0].visible)

	var shrub = _make_source(ProfileScript.DetailKind.SHRUB, 2, 0.20)
	var grass = _make_source(ProfileScript.DetailKind.GRASS, 2, 0.30)
	var flower = _make_source(ProfileScript.DetailKind.ALPINE_FLOWER, 1, 0.40)
	var upright_family = FamilyLayerScript.new()
	root.add_child(upright_family)
	upright_family.configure([shrub, grass, flower], true)
	while upright_family.drain_one_shadow_upload():
		pass
	upright_family.set_camera_view(
		Rect2(Vector2(-100, -100), Vector2(200, 200)), Vector2.ZERO, 1.20)
	_expect("upright brush and mixed ground families receive shadow batches",
		upright_family._shadow_entries.size() == 2)
	var shadows_below_sources := true
	for key in upright_family._shadow_entries.keys():
		shadows_below_sources = shadows_below_sources \
			and upright_family._shadow_entries[key].z_index < upright_family._entries[key].node.z_index
	_expect("each family shadow pass stays below its vegetation batch", shadows_below_sources)
	var style_image: Image = upright_family._style_lut.get_image()
	_expect("family shadow LUT keeps grass shadow-free while upright styles cast",
		style_image.get_pixel(2, 0).r > 0.5
		and style_image.get_pixel(2, 1).r < 0.5
		and style_image.get_pixel(2, 2).r > 0.5)

	var ground_key: String = upright_family._entry_key(FamilyLayerScript.FAMILY_GROUND, 7)
	var body: MultiMesh = upright_family._entries[ground_key].node.multimesh
	var shadow_node: MultiMeshInstance2D = upright_family._shadow_entries[ground_key]
	var shadow_mm := shadow_node.multimesh
	_expect("grass never reaches the mixed shadow vertex pass",
		shadow_mm.instance_count == 1 and shadow_mm.buffer == body.buffer.slice(16, 32))
	_expect("the first visible grass does not enable the later flower shadow",
		body.visible_instance_count == 1 and not shadow_node.visible)
	upright_family.set_camera_view(Rect2(-100, -100, 200, 200), Vector2.ZERO, 2.0)
	for count in range(4):
		upright_family.apply_visible_instance_fraction(float(count) / 3.0)
		_expect("mixed shadow follows the original body prefix %d" % count,
			body.visible_instance_count == count and shadow_mm.visible_instance_count == int(count >= 2)
			and shadow_node.visible == (count >= 2))
	flower._chunk_nodes[7].multimesh.instance_count = 0
	upright_family.rebuild_source_chunk(flower, 7)
	_expect("grass-only replacement retires the old shadow immediately",
		not shadow_node.visible and shadow_mm.instance_count == 0 and not upright_family.drain_one_shadow_upload())
	upright_family.set_camera_view(Rect2(-100, -100, 200, 200), Vector2.ZERO, 2.1)
	_expect("a later camera change cannot revive an empty shadow", not shadow_node.visible)

	var mixed := [{"instance_count": 2, "style_id": 1, "buffer": buffer.slice(0, 32)},
		{"instance_count": 3, "style_id": 0, "buffer": buffer.slice(32, 80)}]
	var mask := PackedByteArray([1, 0])
	var packed := FamilyLayerScript.FamilyBatch.pack(mixed, 5, 3, mask, true)
	_expect("mixed caster indices retain the longer style tail", packed.indices == PackedInt32Array([1, 3, 4]))
	var expected: PackedFloat32Array = packed.body.slice(16, 32)
	expected.append_array(packed.body.slice(48, 80))
	_expect("mixed shadow rows preserve the full original transforms and style data", packed.shadow == expected)
	var solo: PackedFloat32Array = mixed[0].buffer
	var before := solo.duplicate()
	var single := FamilyLayerScript.FamilyBatch.pack([mixed[0]], 2, 2, mask, true)
	_expect("single style repacking preserves the source and omits non-casters",
		solo == before and single.shadow.is_empty() and single.body.size() == 32
		and single.body[15] == 4.0 + before[15])

	var cache_source = ShrubLayerScript.new()
	cache_source.profile = ProfileScript.new()
	cache_source.set_family_batch_suppressed(true)
	var cache_buffer := PackedFloat32Array()
	cache_buffer.resize(32)
	cache_buffer[0] = 1.0
	cache_buffer[5] = 1.0
	cache_buffer[16] = 1.0
	cache_buffer[21] = 1.0
	cache_source._apply_chunk_payload_direct(
		9, cache_buffer, PackedInt32Array([5, 6]), 2, 2)
	_expect("family source keeps CPU payloads without creating a GPU chunk node",
		cache_source._chunk_nodes.is_empty()
		and int(cache_source.detail_family_chunk_payload(9).instance_count) == 2)
	var replacement := PackedFloat32Array()
	replacement.resize(32)
	var replaced: Dictionary = cache_source._replace_chunk_cell_payloads(
		9, PackedInt32Array([5]), replacement, PackedInt32Array([5, 5]), 2)
	_expect("exact-cell cache replacement preserves untouched cells",
		int(replaced.instance_count) == 3
		and (replaced.cell_indices as PackedInt32Array).count(6) == 1)

	family._sources.clear()
	family.free()
	tree.free()
	_expect("freeing a source immediately releases its detached draw nodes", not is_instance_valid(detached_source))
	conifer.free()
	cache_source.free()
	upright_family._sources.clear()
	upright_family.free()
	shrub.free()
	grass.free()
	flower.free()


func _make_source(detail_kind: int, count: int, seed_base: float):
	var layer = ShrubLayerScript.new()
	var profile = ProfileScript.new()
	profile.detail_kind = detail_kind
	profile.cast_shadow_enabled = true
	layer.profile = profile
	layer._ensure_resources()
	var mm: MultiMesh = layer._prepare_chunk_multimesh(7, count, count)
	var buffer := PackedFloat32Array()
	buffer.resize(count * 16)
	for i in range(count):
		var b := i * 16
		buffer[b + 0] = 1.0
		buffer[b + 5] = 1.0
		buffer[b + 3] = float(i * 4)
		buffer[b + 7] = float(detail_kind * 3)
		buffer[b + 8] = 0.4
		buffer[b + 9] = 0.7
		buffer[b + 10] = 0.3
		buffer[b + 11] = 1.0
		buffer[b + 12] = 0.5
		buffer[b + 13] = 0.5
		buffer[b + 14] = seed_base + float(i) * 0.01
		buffer[b + 15] = ShrubLayerScript.pack_form(ShrubLayerScript.SUB_FORM_GROVE, 9)
	mm.buffer = buffer
	layer._instance_count = count
	return layer


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		printerr("  [FAIL] %s" % label)


func _benchmark_shadows() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(1920, 1080)
	view.disable_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var grass = _make_source(ProfileScript.DetailKind.GRASS, 1, 0.3)
	var flower = _make_source(ProfileScript.DetailKind.ALPINE_FLOWER, 1, 0.4)
	var family := FamilyLayerScript.new()
	view.add_child(family)
	family.configure([grass, flower], true)
	family.set_camera_view(Rect2(0, 0, 1920, 1080), Vector2(960, 540), 2.0)
	family.drain_one_shadow_upload()
	family._entries.values()[0].node.hide()
	var node: MultiMeshInstance2D = family._shadow_entries.values()[0]
	var mat := node.material as ShaderMaterial
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 1))
	var tex := ImageTexture.create_from_image(image)
	mat.set_shader_parameter("dyn_lut", tex)
	mat.set_shader_parameter("map_index_atlas", tex)
	mat.set_shader_parameter("day_night_enabled", false)
	mat.set_shader_parameter("lod_alpha", 1.0)
	var payloads := []
	for style in 2:
		var count := 24000 if style == 0 else 6000
		var data := PackedFloat32Array()
		data.resize(count * 16)
		for i in count:
			var b := i * 16
			data[b] = 10.0
			data[b + 5] = 10.0
			data[b + 3] = 10 + (i * 107) % 1900
			data[b + 7] = 10 + (i * 67) % 1060
			data[b + 12] = 0.5
			data[b + 13] = 0.5
			data[b + 15] = ShrubLayerScript.pack_form(0, 1)
		payloads.append({"instance_count": count, "style_id": style, "buffer": data})
	var batch := FamilyLayerScript.FamilyBatch.pack(payloads, 30000, 24000, family._casters, true)
	var rid := view.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var samples := {"all": [], "casters": []}
	var reference := PackedByteArray()
	for tag in ["all", "casters", "casters", "all"]:
		var data: PackedFloat32Array = batch.body if tag == "all" else batch.shadow
		node.multimesh.instance_count = data.size() / 16
		node.multimesh.buffer = data
		node.multimesh.visible_instance_count = node.multimesh.instance_count
		for frame in 20:
			await RenderingServer.frame_post_draw
		var pixels := view.get_texture().get_image().get_data()
		if reference.is_empty():
			reference = pixels
			node.hide()
			await RenderingServer.frame_post_draw
			_expect("shadow fixture visibly darkens the image", view.get_texture().get_image().get_data() != reference)
			node.show()
			for frame in 20:
				await RenderingServer.frame_post_draw
		_expect("1080p shadow pixel parity " + tag, reference == pixels)
		for frame in 60:
			await RenderingServer.frame_post_draw
			samples[tag].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	for tag in samples:
		samples[tag].sort()
		print("SHADOW_BENCH %s GPU median=%.4f ms n=120" % [tag, samples[tag][60]])
	family._sources.clear()
	view.queue_free()
	grass.free()
	flower.free()


func _check_cold_family() -> void:
	var tree = _make_source(ProfileScript.DetailKind.TREE, 3, 0.10)
	var family := FamilyLayerScript.new()
	root.add_child(family)
	family.configure([tree], false)
	family.set_camera_view(Rect2(-100, -100, 200, 200), Vector2.ZERO, 1.2)
	_expect("disabled configuration creates no family style or batches",
		family._style_lut == null and family._casters.is_empty() and family._entries.is_empty()
		and family._materials.is_empty() and family._shadow_materials.is_empty()
		and family._near_meshes.is_empty() and family._mid_meshes.is_empty() and family._far_meshes.is_empty())
	_expect("disabled configuration keeps sources attached", not tree._family_batch_suppressed
		and tree._chunk_nodes[7].get_parent() == tree)
	family.set_enabled(true)
	_expect("first enable builds style, near mesh and pending shadow",
		family._style_lut != null and family._materials.size() == 1 and family._near_meshes.size() == 1
		and tree._family_batch_suppressed and family.instance_count() == 3 and family.drain_one_shadow_upload())
	family.configure([tree], false)
	_expect("reconfigure drops family resources and restores sources",
		family._style_lut == null and family._casters.is_empty() and family._materials.is_empty()
		and family._shadow_materials.is_empty() and family._entries.is_empty() and family._shadow_entries.is_empty()
		and tree._chunk_nodes[7].get_parent() == tree and not tree._family_batch_suppressed)
	family.free()
	tree.free()


func _check_local_rebuild() -> void:
	var tree = _make_source(ProfileScript.DetailKind.TREE, 3, 0.10)
	var rows: PackedFloat32Array = tree._chunk_nodes[7].multimesh.buffer
	for i in range(8, 135):
		tree._prepare_chunk_multimesh(i, 3, 3).buffer = rows
	var layer := TrackedLayer.new()
	root.add_child(layer)
	layer.configure([tree], true)
	layer.set_camera_view(Rect2(-100, -100, 200, 200), Vector2.ZERO, 2.0)
	while layer.drain_one_shadow_upload():
		pass
	var before := layer.diagnostics()
	_expect("128 resident canopy batches", before.visible_batches == 128 and before.shadow_batches == 128)
	layer.visits = 0
	var samples := PackedInt64Array()
	for i in 51:
		var start := Time.get_ticks_usec()
		layer.rebuild_source_chunk(tree, 7)
		samples.append(Time.get_ticks_usec() - start)
		layer.drain_one_shadow_upload()
	samples.sort()
	print("LOCAL_REBUILD_US median=", samples[25], " visits=", layer.visits)
	_expect("one visit per local rebuild", layer.visits == 51)
	var after := layer.diagnostics()
	for field in ["instances", "visible_instances", "visible_batches", "shadow_batches", "wrap_batches", "lod0_batches"]:
		_expect("local replacements preserve " + field, before[field] == after[field])
	tree._chunk_nodes[7].multimesh.instance_count = 0
	layer.rebuild_source_chunk(tree, 7)
	var reduced := layer.diagnostics()
	_expect("empty replacement subtracts only its own instances", layer.instance_count() == 381
		and reduced.visible_instances == 381 and reduced.shadow_batches == 127)
	layer.apply_visible_instance_fraction(0.0)
	_expect("budget still affects all entries", layer.diagnostics().visible_batches == 0)
	layer._sources.clear()
	layer.free()
	tree.free()


func _check_wrap_reuse() -> void:
	var tree = _make_source(ProfileScript.DetailKind.TREE, 3, 0.10)
	root.add_child(tree)
	tree._map = MapData.new(60, 40)
	tree._state.chunk_world_bounds_cache[7] = Rect2(0, 0, 100, 100)
	tree._camera_view_initialized = true
	var period: float = tree._wrap_period_x()
	var source: MultiMeshInstance2D = tree._chunk_nodes[7]
	source.show()
	tree._camera_view_rect = Rect2(period, 0, 100, 100)
	for i in 3:
		tree._sync_chunk_wrap_nodes(7)
	var nodes: Array = tree._chunk_wrap_nodes[7]
	_expect("right-only wrap creates exactly one node in the right slot",
		nodes.size() == 2 and nodes[0] == null and is_instance_valid(nodes[1])
		and nodes[1].visible and nodes[1].position == Vector2(period, 0.0)
		and nodes[1].multimesh == source.multimesh)
	tree._camera_view_rect = Rect2(-period, 0, 100, 100)
	tree._sync_chunk_wrap_nodes(7)
	_expect("crossing to the left reuses the group without a stale right copy",
		nodes[0].visible and nodes[0].position == Vector2(-period, 0.0) and not nodes[1].visible)
	source.hide()
	tree._sync_chunk_wrap_nodes(7)
	_expect("hidden chunks hide both copies", not nodes[0].visible and not nodes[1].visible)
	var samples := PackedInt64Array()
	for i in 31:
		var start := Time.get_ticks_usec()
		for j in 1000:
			tree._sync_chunk_wrap_nodes(7)
		samples.append(Time.get_ticks_usec() - start)
	samples.sort()
	print("HIDDEN_WRAP_1000_US median=", samples[15])
	tree.free()
