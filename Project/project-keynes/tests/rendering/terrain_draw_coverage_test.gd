extends SceneTree

const CoverageMesh = preload("res://scripts/rendering/terrain_coverage_mesh.gd")
const FogCoverage = preload("res://scripts/rendering/fog_terrain_coverage.gd")
const FogMesh = preload("res://scripts/rendering/terrain_fog_mesh.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_depth_retirement()
	_check_latitude_rows()
	_check_owner_memory()
	_check_pixel_slots()
	_check_rectangles()
	_check_fog_coverage()
	_check_partial_mesh()
	print("terrain draw coverage: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_depth_retirement() -> void:
	var world := WorldData.new()
	var baker := MapBaker.new()
	var count := 2048 * 1214
	world.water_depth_buffer.resize(count)
	world.water_depth_buffer[0] = 123
	baker.retire_web_surface_inputs(world)
	_expect(world.water_depth_buffer.size() == count and world.water_depth_buffer[0] == 123, "preserve missing depth fallback")
	var texture := ImageTexture.create_from_image(Image.create(8, 4, false, Image.FORMAT_RGBA8))
	world.water_depth_tex = texture
	var before := OS.get_static_memory_usage()
	baker.retire_web_surface_inputs(world)
	print("depth bytes released: ", before - OS.get_static_memory_usage())
	_expect(world.water_depth_tex == texture and world.water_depth_buffer.is_empty(), "retain uploaded texture alone")
	baker.retire_web_surface_inputs(world)
	_expect(world.water_depth_tex == texture, "repeat retirement")


func _check_latitude_rows() -> void:
	const Sampler = preload("res://scripts/rendering/data_overlay_cell_sampler.gd")
	var world := WorldData.new()
	var cell := HexCell.new()
	world.derived_size = Vector2i(3, 3)
	var values := PackedFloat32Array([0, 0, 0, 0.37, 0.37, 0.37, 1, 1, 1])
	world.latitude_buffer = values
	world.cell_pixel_lists[cell] = PackedInt32Array([5])
	_expect(Sampler._cell_latitude(cell, world, values, 9) == values[5], "full latitude field")
	world.compact_native_latitude_rows()
	var rows := world.latitude_buffer
	_expect(rows.size() == 3, "one float per native latitude row")
	for i in values.size():
		world.cell_pixel_lists[cell] = PackedInt32Array([i])
		_expect(Sampler._cell_latitude(cell, world, rows, rows.size()) == values[i], "exact latitude %d" % i)
	for i in [-1, 9]:
		world.cell_pixel_lists[cell] = PackedInt32Array([i])
		_expect(Sampler._cell_latitude(cell, world, rows, rows.size()) == Sampler._latitude_hint(cell), "invalid latitude index")


func _check_rectangles() -> void:
	var mask := PackedByteArray([1, 1, 0, 1, 1, 0, 0, 1, 1, 1])
	var offsets := PackedFloat32Array([-72.0, 0.0, 72.0])
	var result := CoverageMesh._emit_mesh(mask, 5, 2, 0.0, -2.0, 72.0, 19.0, 16.0, offsets)
	_expect(result.ok and result.blocks == 7, "merging preserves the coverage block count")
	_expect(result.triangles == 18, "three runs, two triangles each, three wrap copies")
	var arrays: Array = result.mesh.surface_get_arrays(0)
	var vertices: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	_expect(indices.size() == result.triangles * 3, "stats report actual index count")
	var runs: Array[Rect2] = [
		Rect2(0.0, -2.0, 32.0, 16.0),
		Rect2(48.0, -2.0, 24.0, 16.0),
		Rect2(32.0, 14.0, 40.0, 3.0),
	]
	for copy in range(offsets.size()):
		for run in range(runs.size()):
			var rect := runs[run]
			rect.position.x += offsets[copy]
			var index := 4 * (copy * runs.size() + run)
			_expect(vertices[index] == rect.position and vertices[index + 2] == rect.end,
				"run %d/%d preserves the hole and clipped edge" % [copy, run])
	var empty := CoverageMesh._emit_mesh(PackedByteArray([0]), 1, 1, 0.0, 0.0,
		16.0, 16.0, 16.0, PackedFloat32Array([0.0]))
	_expect(empty.triangles == 0 and empty.mesh.get_surface_count() == 0, "empty layer submits no mesh")


func _check_fog_coverage() -> void:
	const DIMS := Vector2i(16, 12)
	const HEX_SIZE := 22.0
	var aux := PackedByteArray()
	aux.resize(DIMS.x * DIMS.y * 4)
	var center := HexUtils.cube_to_world(3, 6, HEX_SIZE)
	var view := Rect2(center - Vector2(15.0, 15.0), Vector2(30.0, 30.0))
	var target := (6 * DIMS.x + 6) * 4
	aux[target] = 12
	aux[target + 1] = 255
	_expect(FogCoverage.new(aux, DIMS).covers(view, HEX_SIZE),
		"opaque fog accepts k=12 and ignores the water depth channel")
	aux[target] = 13
	_expect(not FogCoverage.new(aux, DIMS).covers(view, HEX_SIZE),
		"one partially transparent cell blocks skipping the ground")
	aux[target] = 0
	aux[(6 * DIMS.x + 8) * 4] = 255
	_expect(not FogCoverage.new(aux, DIMS).covers(view, HEX_SIZE),
		"a possible sample beyond the screen edge keeps the terrain")
	aux[(6 * DIMS.x + 8) * 4] = 0
	aux[(6 * DIMS.x + 15) * 4] = 255
	var coverage = FogCoverage.new(aux, DIMS)
	_expect(coverage.covers(view, HEX_SIZE), "an explored cell outside the candidate range is safe")
	var seam := Rect2(-24.0, center.y - 15.0, 48.0, 30.0)
	_expect(not coverage.covers(seam, HEX_SIZE), "the west edge can sample the last column")
	seam.position.x += HexUtils.wrap_period_x(DIMS.x, HEX_SIZE)
	_expect(not coverage.covers(seam, HEX_SIZE), "the east copy uses the same visibility bytes")
	_expect(coverage.covers(Rect2(0.0, -160.0, 30.0, 30.0), HEX_SIZE),
		"north padding beyond the candidate range is opaque")
	_expect(not FogCoverage.new(PackedByteArray(), DIMS).covers(view, HEX_SIZE),
		"until publication provides a complete table, draw the terrain")


func _check_partial_mesh() -> void:
	var vertices := PackedVector2Array([
		Vector2(-16.0, 0.0), Vector2(112.0, 0.0),
		Vector2(112.0, 16.0), Vector2(-16.0, 16.0),
	])
	var regions: Array[Rect2] = [
		Rect2(-32.0, -32.0, 64.0, 64.0),
		Rect2(80.0, 0.0, 64.0, 64.0),
	]
	var mesh := FogMesh.clip(vertices, regions)
	_expect(mesh.get_surface_count() == 1, "the exposed regions share one mesh")
	var arrays := mesh.surface_get_arrays(0)
	var kept: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
	_expect(kept.size() == 8 and arrays[Mesh.ARRAY_INDEX].size() == 12,
		"one terrain quad yields two disjoint draw quads")
	_expect(kept[0] == Vector2(-16.0, 0.0) and kept[2] == Vector2(32.0, 16.0)
		and kept[4] == Vector2(80.0, 0.0) and kept[6] == Vector2(112.0, 16.0),
		"clipping keeps both exposed spans and removes the covered middle")
	_expect(FogMesh.clip(vertices, []).get_surface_count() == 0,
		"no exposed spans yields no draw")


func _expect(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(message)


func _check_pixel_slots() -> void:
	var world := WorldData.new()
	var cells := [HexCell.new(), HexCell.new()]
	cells[0].index = 0
	cells[1].index = 1
	cells[0].terrain = TerrainType.TERRAIN.PLAIN
	cells[1].terrain = TerrainType.TERRAIN.OCEAN
	var slots := PackedInt32Array([0, 0, 0, 0, 1, 1, 1, -1, 0, 0, 0, 0, 1, 1, 1, -1])
	var reference := WorldData.new()
	world.derived_size = Vector2i(8, 2)
	reference.derived_size = world.derived_size
	reference.publish_pixel_lookup_indices(slots, cells, 16, 2, false)
	world.publish_pixel_lookup_indices(slots, cells, 16, 2, true)
	_expect(world.compact_owner_slots() == slots, "dense raster exposes owners without wide columns")
	if world.compact_owner_slots() == slots:
		var lut := PackedByteArray([1, 3, 5, 7, 8, 9, 10, 11])
		for size in [Vector2i(8, 2), Vector2i(5, 1), Vector2i(9, 3)]:
			for data in [world, reference]:
				data.lut_dims = Vector2i(2, 1)
				data.ptt_gi_size = size
				PttGiBaker.refresh_albedo(data, lut, DCWorldExt.new() if data == world else null)
			_expect(world.ptt_albedo_bytes.size() == size.x * size.y * 4
				and world.ptt_albedo_bytes == reference.ptt_albedo_bytes and world._owner_indices.is_empty()
				and world._owner_present.is_empty(), "sampled albedo matches full ownership %s" % size)
		var changed := slots.duplicate()
		changed.fill(1)
		world.publish_pixel_lookup_indices(changed, cells, 16, 2, true)
		PttGiBaker.refresh_albedo(world, lut, DCWorldExt.new())
		_expect(world.ptt_albedo_bytes[0] == 8, "same-size rebake refreshes cached GI owners")
		world.publish_pixel_lookup_indices(slots, cells, 16, 2, true)
		world.retire_pixel_object_lookup()
		_expect(world.compact_owner_slots() == slots and world.pixel_lookup_size() == 0,
			"numeric slots survive retirement without object references")
		world.pixel_owner_indices[0] = 4294967296
		_expect(world.compact_owner_slots().is_empty() and world.pixel_owner_indices[0] == 4294967296
			and world.pixel_owner_present == reference.pixel_owner_present, "editing legacy columns supersedes slots")
		world.publish_pixel_lookup_indices(slots, cells, 16, 2, true)
	_expect(world.pixel_owner_indices == reference.pixel_owner_indices and world.pixel_owner_present == reference.pixel_owner_present,
		"compact owner columns preserve the absent sentinel and cell zero")
	var baker := MapBaker.new()
	var map := MapData.new(2, 1)
	baker._ensure_ocean_pixel_to_cell_index(map, world)
	_expect(baker._ocean_pixel_to_cell_idx == slots, "ocean and wind consume the same signed slots")
	_expect(CoverageMesh._world_water_mask(world, 16) == CoverageMesh._world_water_mask(reference, 16),
		"compact water classification preserves padding")
	cells[1].terrain = TerrainType.TERRAIN.PLAIN
	_expect(CoverageMesh._world_water_mask(world, 16) == CoverageMesh._world_water_mask(reference, 16),
		"coverage uses the current terrain even after publication")
	cells[1].terrain = TerrainType.TERRAIN.OCEAN
	for wrap in [0.0, 128.0]:
		var bounds := Rect2(0, 0, 128, 32)
		var expected := CoverageMesh.build(reference, bounds, wrap)
		var result := CoverageMesh.build(world, bounds, wrap)
		_expect(expected.ok and result.ok and expected.land_vertices == result.land_vertices
			and expected.water_vertices == result.water_vertices, "coverage vertices match wrap=%s" % wrap)
	_expect(world.pixel_lookup_size() == 16 and world._pixel_slots == slots and world._pixel_objects.is_empty(),
		"coverage and ocean setup never expand a pixel-sized object table")
	world.retire_pixel_object_lookup()
	_expect(world.pixel_lookup_size() == 0 and world._pixel_cells.is_empty() and world._pixel_slots.is_empty()
		and world.pixel_owner_indices == reference.pixel_owner_indices and baker._ocean_pixel_to_cell_idx == slots,
		"retirement keeps published numeric owners and ocean raster input")
	world.publish_pixel_lookup_indices(slots, cells, 16, 2, true)
	var saved: HexCell = cells[0]
	cells[0] = null
	slots[0] = 1
	_expect(world.pixel_to_cell_lookup == reference.pixel_to_cell_lookup and world._pixel_slots.is_empty(),
		"legacy access expands the original publication once")
	cells[0] = saved
	world.publish_pixel_lookup_indices(slots, cells, 16, 2, true)
	world.invalidate_pixel_owner_snapshot()
	_expect(world.pixel_owner_indices.is_empty() and world.pixel_to_cell_lookup[0] == cells[1],
		"explicit invalidation preserves the editable legacy object table")
	world.publish_pixel_lookup_indices(slots, cells, 16, 2, true)
	world.pixel_to_cell_lookup = [saved]
	_expect(world.pixel_lookup_size() == 1 and world.pixel_owner_present.is_empty() and world._pixel_slots.is_empty(),
		"direct replacement discards deferred rows")
	cells[0].index = 4294967296
	world.publish_pixel_lookup_indices(PackedInt32Array([0, 7, -2]), cells, 3, 2, true)
	_expect(world._pixel_slots.is_empty() and world.pixel_owner_indices[0] == 4294967296
		and world.pixel_owner_present == PackedByteArray([1, 0, 0]), "noncanonical cell ids use exact object fallback")
	cells[0].index = 0
	world.publish_pixel_lookup_indices(PackedInt32Array([0, -2, 2]), cells, 3, 2, true)
	_expect(world._pixel_slots.is_empty() and world.pixel_to_cell_lookup == [saved, null, null], "bad slots cannot reach native raster")
	world.publish_pixel_lookup_indices(slots, cells, 1, 2, true)
	_expect(world.pixel_to_cell_lookup == [null], "short or oversized inputs retain null fallback")


func _check_owner_memory() -> void:
	var world := WorldData.new()
	var cell := HexCell.new()
	cell.index = 0
	var slots := PackedInt32Array()
	slots.resize(2048 * 1214)
	world.cell_first_px_arr = PackedInt32Array([0])
	world.cell_px_count_arr = PackedInt32Array([slots.size()])
	world.flat_px_indices_arr.resize(slots.size())
	world.flat_px_indices_arr[0] = 3
	var before := OS.get_static_memory_usage()
	var start := Time.get_ticks_usec()
	world.publish_pixel_lookup_indices(slots, [cell], slots.size(), 1, true)
	var delta := OS.get_static_memory_usage() - before
	print("owner bytes=", delta, " time_us=", Time.get_ticks_usec() - start)
	_expect(delta < slots.size(), "canonical snapshot must avoid per-pixel Variant array and duplicate CSR pixels")
	world.derived_size = Vector2i(2048, 1214)
	MapBaker.new().prewarm_dynamic_axis_caches(MapData.new(1, 1), world)
	_expect(not world._pixel_ranges.is_empty(), "cache readiness must not expand reverse pixel lists")
	world.retire_pixel_object_lookup()
	world.flat_px_indices_arr[0] = 7
	world.cell_first_px_arr[0] = 1
	_expect(world.first_cell_pixel(cell) == 3 and world.first_cell_pixel(HexCell.new()) == -1
		and not world._pixel_ranges.is_empty(), "first pixel reads keep ranges compact")
	_expect(world.cell_pixel_lists[cell][0] == 3, "reverse lists preserve publication across edits and retirement")
	world.cell_pixel_lists[cell][0] = 9
	_expect(world.cell_pixel_lists[cell][0] == 9, "legacy dictionary stays editable")
	_expect(world.first_cell_pixel(cell) == 9 and world._range_pixels.is_empty(), "release snapshot on expansion")
	world.cell_first_px_arr[0] = 0
	world.publish_pixel_lookup_indices(slots, [cell], slots.size(), 1, true)
	world.cell_pixel_lists = {}
	_expect(world.first_cell_pixel(cell) == -1 and world._range_pixels.is_empty(), "replacing lists discards ranges")
