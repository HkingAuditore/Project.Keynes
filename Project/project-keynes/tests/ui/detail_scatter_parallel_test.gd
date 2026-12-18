extends SceneTree

const Renderer := preload("res://scripts/rendering/hex_renderer.gd")


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var large := OS.get_cmdline_user_args().has("--large")
	var width := 192 if large else 32
	var height := 160 if large else 16
	var map := MapData.new(width, height)
	for row in height:
		for col in width:
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.terrain = TerrainType.TERRAIN.MOUNTAIN
			cell.landform = LandformType.LF.MOUNTAIN if col % 3 == 0 else LandformType.LF.PLAIN
			cell.elevation = 0.65
			cell.vegetation = VegetationType.VEG.TEMPERATE_DECIDUOUS
			cell.temperature = 0.55
			cell.moisture = 0.65
			cell.vegetation_vitality = 0.9
			map.set_cell(cell)
	map.init_soa_from_bake()
	var world := WorldData.new()
	world.world_bounds = Rect2(-100, -100, width * 40, height * 36)
	var ext := DCWorldExt.new()
	var renderer := Renderer.new()
	renderer._map = map
	renderer._world = world
	for profile in load("res://data/visual/world_decoration_manifest.tres").valid_layers():
		var layer := ShrubLayer.new()
		layer.profile = profile
		layer.set_world_ext(ext)
		layer.set_chunked_multimesh_enabled(true, 16)
		layer.set_defer_initial_rebuild(true)
		layer.setup(map, world, world.world_bounds, 22.0, 0)
		renderer.add_child(layer)
		renderer._detail_layers.append(layer)
	renderer.set_camera_view(world.world_bounds, world.world_bounds.get_center(), 1.0)
	var chunks := 12 if large else 2
	for id in chunks:
		renderer._detail_deferred_chunks[id] = renderer._detail_all_family_mask()
	var start := Time.get_ticks_usec()
	var costs := []
	var tasks := 0
	var parallel := false
	var cpu := 0
	var native_ms := 0.0
	var upload_ms := 0.0
	var state = renderer._detail_scatter_state
	for frame in 600:
		var begin := Time.get_ticks_usec()
		renderer._reactivate_deferred_detail_chunks()
		renderer._drain_detail_refresh_queue()
		var elapsed := Time.get_ticks_usec() - begin
		cpu += elapsed
		costs.append(elapsed)
		native_ms += state.last_detail_encode_ms
		upload_ms += state.last_detail_upload_ms
		tasks += state.last_detail_task_count
		parallel = parallel or state.fill_group >= 0
		if renderer._detail_deferred_chunks.is_empty() and renderer._detail_refresh_queue.is_empty() \
				and renderer._detail_plan_phase == renderer.DETAIL_PLAN_IDLE:
			break
		await process_frame
	costs.sort()
	print("BENCH cells=%d tasks=%d frames=%d wall_ms=%.1f cpu_ms=%.1f p95_ms=%.2f peak_ms=%.2f encode_ms=%.1f apply_ms=%.1f" % [
		width * height, tasks, costs.size(), (Time.get_ticks_usec() - start) / 1000.0,
		cpu / 1000.0, costs[int(costs.size() * 0.95)] / 1000.0, costs[-1] / 1000.0, native_ms, upload_ms])
	var ok: bool = tasks == chunks * renderer._detail_layers.size() and state.scatter_inflight.is_empty()
	var instances := 0
	for layer in renderer._detail_layers:
		instances += layer.instance_count()
		for id in chunks:
			var previous: Dictionary = layer._chunk_assembled_payloads.get(id, {})
			ok = ok and layer.detail_chunk_has_resident_cache(id)
			layer.begin_detail_chunk_refresh()
			var refreshed: bool = layer.refresh_chunk_for_succession(id, layer.detail_chunk_cells(id))
			ok = ok and refreshed and previous == layer._chunk_assembled_payloads.get(id, {})
	print("parallel=", parallel, " serial_parity=", ok, " instances=", instances)
	if parallel:
		# 模拟换图发生在工作组提交和结果安装之间，旧任务不能写到新图层。
		for layer in renderer._detail_layers:
			layer._chunk_cell_payloads.clear()
		renderer._detail_deferred_chunks[0] = renderer._detail_all_family_mask()
		renderer._reactivate_deferred_detail_chunks()
		for i in 20:
			renderer._drain_detail_refresh_queue()
			if state.fill_group >= 0:
				break
		ok = ok and state.fill_group >= 0
		renderer._spawn_detail_layers()
		ok = ok and state.fill_group == -1 and state.scatter_inflight.is_empty() \
			and renderer._detail_refresh_queue.is_empty() and state.fill_grid_progress.is_empty()
		print("reset_during_fill=", ok)
	renderer.free()
	quit(0 if ok and instances > 0 and (parallel or OS.has_feature("web") or OS.get_processor_count() < 3) else 1)
