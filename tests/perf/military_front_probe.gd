extends SceneTree

# Same script for M0 and candidate. This is a rendered MilitaryFrontLayer
# fixture, not a full map or a measurement of GPU bus bytes.
const WIDTH := 386
const HEIGHT := 259
const SEED := 99
const RESOLUTION := Vector2i(1600, 900)
const VIEW := Transform2D(Vector2(0.5, 0), Vector2(0, 0.5), Vector2(130, 60))
const CHANNELS := Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_INDEX
var _layer: MilitaryFrontLayer
var _edges := PackedInt32Array()


func _init() -> void:
	call_deferred("_run")


func _quality() -> Array:
	return [root.size.x, root.size.y, RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(), Engine.get_version_info()["string"],
		DisplayServer.window_get_vsync_mode(), root.msaa_2d, root.screen_space_aa,
		root.scaling_3d_scale, SEED, _edges.size(), RenderingServer.get_current_rendering_driver_name()]


func _publish(day: int) -> void:
	var progress := PackedByteArray()
	progress.resize(_edges.size())
	for i in progress.size():
		progress[i] = (SEED + 17 * i + 13 * day) % 255
	_layer.set_front_edges(_edges, progress)


func _run() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_video_adapter_name().is_empty():
		quit(2)
		return
	Engine.max_fps = 0
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = RESOLUTION
	root.canvas_transform = VIEW
	root.msaa_2d = Viewport.MSAA_DISABLED
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	root.scaling_3d_scale = 1.0
	var world := MapData.new(WIDTH, HEIGHT)
	var owners := PackedInt32Array()
	for row in HEIGHT:
		for col in WIDTH:
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.landform = LandformType.LF.PLAIN
			world.set_cell(cell)
			var slot := floori(col * 8.0 / WIDTH)
			owners.append(slot)
			# One east-facing side at each of the four hostile stripe boundaries.
			if slot % 2 == 0 and floori((col + 1) * 8.0 / WIDTH) == slot + 1:
				_edges.append((row * WIDTH + col) * 6)
	world.rebuild_soa_from_cells()
	_layer = MilitaryFrontLayer.new()
	root.add_child(_layer)
	_layer.configure(world, 4.0, 0.0, owners)
	_publish(0)
	for warm in 32:
		await RenderingServer.frame_post_draw
	var quality := _quality()
	var frames := []
	var previous := int(_layer.debug_snapshot()["rebuilds"])
	if _layer._mesh_inst.mesh == null:
		quit(3)
		return
	var resource := _layer._mesh_inst.mesh.get_rid()
	var drawn := Engine.get_frames_drawn()
	var last := Time.get_ticks_usec()
	for i in range(1, 241):
		if i % 8 == 0:
			_publish(i >> 3)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var snapshot := _layer.debug_snapshot()
		var mesh := _layer._mesh_inst.mesh as ArrayMesh
		if mesh == null or mesh.get_surface_count() != 1 or not snapshot["visible"] \
				or snapshot["edges"] != _edges.size() or snapshot["vertices"] != mesh.surface_get_array_len(0) \
				or root.canvas_transform != VIEW or root.get_texture().get_size() != Vector2(RESOLUTION) \
				or Engine.get_frames_drawn() != drawn + i or _quality() != quality:
			push_error("Invalid rendered military frame %d" % i)
			quit(3)
			return
		var count := int(snapshot["rebuilds"])
		var format_bits := mesh.surface_get_format(0)
		if (format_bits & CHANNELS) != CHANNELS or (format_bits & Mesh.ARRAY_FLAG_USE_2D_VERTICES) == 0 \
				or (mesh.get_rid() != resource) != (count != previous):
			push_error("Mesh channels or replacement mismatch at frame %d" % i)
			quit(4)
			return
		resource = mesh.get_rid()
		frames.append([i, now - last, count - previous, mesh.surface_get_array_len(0),
			mesh.surface_get_array_index_len(0)])
		last = now
		previous = count
	print("MIL_PERF ", JSON.stringify({"quality": quality, "frames": frames}))
	quit(0)
