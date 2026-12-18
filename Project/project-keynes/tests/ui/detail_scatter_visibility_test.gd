extends SceneTree

const HexRendererScript := preload("res://scripts/rendering/hex_renderer.gd")
const ShrubLayerScript := preload("res://scripts/rendering/shrub_layer.gd")
const ChangeSetScript := preload("res://scripts/data/detail_scatter_change_set.gd")

var _checks := 0
var _failures := 0


class FakeLayer extends ShrubLayer:
	var family_mask := 1
	var prefetch := true
	var refresh_count := 0
	var affected := true
	var last_dirty_indices := PackedInt32Array()

	func detail_render_family_mask() -> int:
		return family_mask

	func detail_change_affects_profile(
			_axis_mask: int,
			_old_veg: int, _new_veg: int,
			_old_lf: int, _new_lf: int,
			_old_cover: int, _new_cover: int
	) -> bool:
		return affected

	func detail_chunk_plan_for_indices(indices: PackedInt32Array) -> Array:
		return [{
			"chunk_id": 7,
			"cell_indices": PackedInt32Array([10, 11, 12]),
			"dirty_indices": indices,
			"dirty_cells": indices.size(),
		}]

	func detail_chunk_is_in_prefetch(_chunk_id: int) -> bool:
		return prefetch

	func detail_chunk_id_for_cell(_cell_idx: int) -> int:
		return 7

	func detail_chunk_cells(_chunk_id: int) -> PackedInt32Array:
		return PackedInt32Array([10, 11, 12])

	func begin_detail_chunk_refresh() -> void:
		pass

	func refresh_chunk_for_succession(
			_chunk_id: int,
			_chunk_cells: PackedInt32Array,
			_dirty_cell_count: int = 0,
			_dirty_indices: PackedInt32Array = PackedInt32Array()
	) -> bool:
		refresh_count += 1
		last_dirty_indices = _dirty_indices.duplicate()
		return true

	func set_camera_view(_world_rect: Rect2, _center: Vector2, _zoom_value: float) -> void:
		pass


class FillLayer extends FakeLayer:
	var visited: Array[int] = []
	var period := 0.0

	func _wrap_period_x() -> float:
		return period

	func detail_chunk_id_for_cell(cell_idx: int) -> int:
		return cell_idx >> 8

	func detail_chunk_cells(chunk_id: int) -> PackedInt32Array:
		return PackedInt32Array(range(chunk_id * 256, (chunk_id + 1) * 256))

	func _chunk_world_bounds(chunk_id: int) -> Rect2:
		return Rect2(chunk_id * 100, 0, 100, 100)

	func detail_chunk_is_render_visible(chunk_id: int) -> bool:
		return chunk_id != 1

	func refresh_chunk_for_succession(chunk_id: int, cells: PackedInt32Array,
			count: int = 0, dirty: PackedInt32Array = PackedInt32Array()) -> bool:
		visited.append(chunk_id)
		return super.refresh_chunk_for_succession(chunk_id, cells, count, dirty)


func _init() -> void:
	_test_first_fill()
	_run()
	quit(0 if _failures == 0 else 1)


func _test_first_fill() -> void:
	var renderer = HexRendererScript.new()
	for i in 17:
		var layer := FillLayer.new()
		renderer.add_child(layer)
		renderer._detail_layers.append(layer)
	renderer._detail_deferred_chunks = {0: 1, 1: 1, 2: 1}
	renderer.set_camera_view(Rect2(0, 0, 300, 100), Vector2(190, 50), 1.0)
	var frames := 0
	var peak_usec := 0
	while frames < 600:
		var start := Time.get_ticks_usec()
		renderer._reactivate_deferred_detail_chunks()
		renderer._drain_detail_refresh_queue()
		peak_usec = maxi(peak_usec, Time.get_ticks_usec() - start)
		frames += 1
		if renderer._detail_deferred_chunks.is_empty() and renderer._detail_refresh_batches.is_empty() \
				and renderer._detail_refresh_queue.is_empty() and renderer._detail_plan_phase == renderer.DETAIL_PLAN_IDLE:
			break
	var tasks := 0
	var ordered := true
	for layer in renderer._detail_layers:
		tasks += layer.refresh_count
		ordered = ordered and layer.visited == [2, 0, 1] and layer.last_dirty_indices.size() == 256
	print("first fill: tasks=%d frames=%d peak_usec=%d" % [tasks, frames, peak_usec])
	_expect("one full refresh per chunk and profile, nearest visible first", tasks == 51 and ordered)
	_expect("fill releases all inflight cells", renderer._detail_scatter_state.scatter_inflight.is_empty())
	_expect("cold budget ends with the fill", not renderer._detail_scatter_state.filling_cold_chunk)
	for layer in renderer._detail_layers:
		layer.period = 300.0
	renderer._detail_deferred_chunks = {0: 1, 2: 1}
	renderer.set_camera_view(Rect2(-100, 0, 300, 100), Vector2(-10, 50), 1.0)
	_expect("nearest visible chunk across the wrap seam starts first",
		renderer._detail_scatter_state.filling_chunk_id == 2)
	renderer.queue_detail_scatter_refresh(PackedInt32Array([520]))
	for i in 100:
		renderer._reactivate_deferred_detail_chunks()
		renderer._drain_detail_refresh_queue()
		if renderer._detail_layers[0].visited.size() >= 5:
			break
	_expect("latest change during fill runs before the next cold chunk",
		renderer._detail_layers[0].visited == [2, 0, 1, 2, 2]
		and renderer._detail_layers[0].last_dirty_indices == PackedInt32Array([520]))
	renderer._detail_layers.clear()
	renderer.free()


func _run() -> void:
	var changes = ChangeSetScript.new()
	changes.generation = 3
	changes.append_change(
		10,
		ChangeSetScript.AXIS_VEGETATION | ChangeSetScript.AXIS_COVER,
		2, 7, 4, 4, 0, 1
	)
	_expect("change set keeps aligned packed arrays", changes.is_well_formed() and changes.size() == 1)
	var copy = changes.duplicate_set()
	_expect("change set duplicate preserves generation and values",
		copy.generation == 3 and copy.cell_indices[0] == 10 and copy.new_vegetation[0] == 7)

	var renderer = HexRendererScript.new()
	renderer.detail_scatter_enqueue_coalesce_ms = 0.0
	renderer.detail_scatter_refresh_apply_budget_ms = 0.0
	renderer.detail_scatter_refresh_chunks_per_frame = 1
	var ground := FakeLayer.new()
	ground.family_mask = 1
	ground.affected = false
	ground.prefetch = false
	var canopy := FakeLayer.new()
	canopy.family_mask = 1 << 2
	canopy.affected = true
	canopy.prefetch = false
	var canopy_unaffected := FakeLayer.new()
	canopy_unaffected.family_mask = 1 << 2
	canopy_unaffected.affected = false
	canopy_unaffected.prefetch = false
	renderer.add_child(ground)
	renderer.add_child(canopy)
	renderer.add_child(canopy_unaffected)
	renderer._detail_layers = [ground, canopy, canopy_unaffected]

	renderer.queue_detail_scatter_changes(changes)
	var deferred: Dictionary = renderer.detail_scatter_refresh_report()
	_expect("offscreen chunk is stale without queued render work",
		int(deferred.get("stale_superchunks", 0)) == 1
		and int(deferred.get("queued_tasks", 0)) == 0
		and ground.refresh_count == 0 and canopy.refresh_count == 0
		and canopy_unaffected.refresh_count == 0)

	ground.prefetch = true
	canopy.prefetch = true
	canopy_unaffected.prefetch = true
	renderer.set_camera_view(Rect2(Vector2.ZERO, Vector2(640, 360)), Vector2(320, 180), 1.0)
	renderer._drain_detail_refresh_queue()
	_expect("entering prefetch rebuilds only the affected render family",
		ground.refresh_count == 0 and canopy.refresh_count == 1
		and canopy_unaffected.refresh_count == 0)
	_expect("same-family unaffected profile is not rebuilt",
		canopy_unaffected.refresh_count == 0)
	_expect("deferred superchunk is consumed once", renderer._detail_deferred_chunks.is_empty())

	renderer.queue_detail_scatter_changes(changes)
	var newer = changes.duplicate_set()
	newer.generation = 4
	renderer.queue_detail_scatter_changes(newer)
	renderer._drain_detail_refresh_queue()
	_expect("resident superchunk forwards only exact dirty cells",
		canopy.refresh_count == 2
		and canopy.last_dirty_indices == PackedInt32Array([10]))
	_expect("new generation arriving in-flight is retained for one latest-state rerun",
		not renderer._detail_refresh_batches.is_empty())
	renderer._drain_detail_refresh_queue()
	_expect("in-flight latest-state rerun executes exactly once",
		canopy.refresh_count == 3 and renderer._detail_refresh_batches.is_empty())

	renderer._detail_layers.clear()
	renderer.free()
	print("=== detail scatter visibility: %d checks, %d failures ===" % [_checks, _failures])


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
	else:
		_failures += 1
		printerr("  [FAIL] %s" % label)
