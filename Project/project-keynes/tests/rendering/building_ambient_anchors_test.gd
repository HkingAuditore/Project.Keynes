extends SceneTree

const Anchors = preload("res://scripts/rendering/ambient/building_anchors.gd")
var failed := false


class Cache extends RefCounted:
	var body := PackedFloat32Array()
	var ready := PackedInt32Array()

	func set_quality(_quality: int) -> void:
		ready = PackedInt32Array([0])

	func take_ready_chunks() -> PackedInt32Array:
		var result := ready
		ready = PackedInt32Array()
		return result

	func build_chunk(_id: int, _cap: int) -> Dictionary:
		return {"ok": true, "buffer": body, "instance_count": body.size() >> 4}


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _add(map: MapData, col: int, row: int) -> void:
	var cube := HexUtils.offset_to_cube(col, row)
	map.set_cell(HexCell.new(cube.x, cube.y))
	var pos := HexUtils.cube_to_world(cube.x, cube.y, 1.0)
	map.cell_pos_x_arr.append(pos.x)
	map.cell_pos_y_arr.append(pos.y)


func _body(index: float, form := 0, size := 1.0) -> PackedFloat32Array:
	return PackedFloat32Array([size, 0, 0, 10, 0, 2, 0, 20, 0, 0.5, 0, 0,
		5.0 / 65, 0, index, (form + 0.5) / 32.0])


func _positions() -> void:
	var map := MapData.new(32, 8)
	_add(map, 19, 3)
	_add(map, 3, 3)
	_add(map, 2, 2)
	var body := _body(0.0)
	body.append_array(_body(0.5))
	body.append_array(_body(1.0, 0, 2.0))
	body.append_array(_body(0.5, 11))
	var points := Anchors.sample(body, 4, map)
	_check(points == PackedVector4Array([Vector4(10, 17.6, 115, 0),
		Vector4(10, 17.6, 99, 0), Vector4(10, 17.6, 66, 0), Vector4(10, 17.6, 99, 8)]),
		"odd-r offsets, global partitions, adjacent hearths without random props")
	_check(Anchors.sample(body, 4, null).is_empty(), "no map")
	_check(Anchors.sample(body, 5, map).is_empty(), "short body buffer")
	for encoded in [-0.01, 1.01, NAN, INF]:
		_check(Anchors.sample(_body(encoded), 1, map).is_empty(), "invalid encoded index")
	for pos in [Vector2(-1.732, 0), Vector2(32 * sqrt(3.0), 0), Vector2(0, -1.5),
			Vector2(0, 12), Vector2(NAN, 0), Vector2(0, INF)]:
		map.cell_pos_x_arr[0] = pos.x
		map.cell_pos_y_arr[0] = pos.y
		_check(Anchors.sample(body, 1, map).is_empty(), "invalid location: %s" % pos)
	map.cell_pos_y_arr.resize(2)
	_check(Anchors.sample(_body(1), 1, map).is_empty(), "missing y")
	map.cell_pos_x_arr.clear()
	_check(Anchors.sample(body, 4, map).is_empty(), "missing x")


func _sampling() -> void:
	var map := MapData.new(768, 1)
	var body := PackedFloat32Array()
	for i in 96:
		_add(map, i * 8, 0)
		body.append_array(_body(i / 95.0, 11 if i % 2 else 0))
	var points := Anchors.sample(body, 96, map)
	_check(points.size() == 20, "16 houses and 4 stacks maximum")
	# Each stratum has a different cell, so a prefix-only scan cannot reach the tail.
	var grouped := PackedFloat32Array()
	for i in 96:
		var instance := body.slice(i * 16, (i + 1) * 16)
		for j in 256:
			grouped.append_array(instance)
	body = grouped
	var large := Anchors.sample(body, 24576, map)
	_check(not large.is_empty() and large.size() <= 20 and large == Anchors.sample(body, 24576, map),
		"bounded deterministic sampling")
	var last := 0.0
	for point in large:
		last = maxf(last, point.z)
	_check(last > 512, "samples span the buffer")


func _lifecycle() -> void:
	var layer := BuildingVisualLayer.new()
	var cache := Cache.new()
	cache.body = _body(0)
	layer._visual_cache = cache
	layer._quad_mesh = BuildingVisualLayer._make_quad_mesh()
	layer._shadow_hull_mesh = BuildingVisualLayer._make_shadow_hull_mesh()
	layer.set_visual_quality(2)
	layer._upload_chunk_buffers(0)
	_check(layer.ambient_anchors.is_empty(), "upload without map")
	layer._map = MapData.new(8, 4)
	_add(layer._map, 6, 1)
	layer._upload_chunk_buffers(0)
	if not BuildingVisualLayer.LivingWorld.enabled(2):
		_check(layer.ambient_anchors.is_empty(), "restricted platform")
		layer.free()
		return
	layer._upload_chunk_buffers(0)
	_check(layer.ambient_revision == 1 and layer.ambient_anchors.has(0) and layer.ambient_bounds.has(0), "identical upload")
	layer.set_visual_quality(0)
	layer._upload_chunk_buffers(0)
	_check(layer.ambient_revision == 2 and layer.ambient_anchors.is_empty() and layer.ambient_bounds.is_empty(), "low quality clears")
	layer.set_visual_quality(2)
	layer._poll_ready_chunks()
	layer._process_upload_queue()
	_check(layer.ambient_revision == 3 and layer.ambient_anchors.has(0), "resident re-open")
	layer._map.cell_pos_x_arr.clear()
	layer._upload_chunk_buffers(0)
	_check(layer.ambient_revision == 4 and layer.ambient_anchors.is_empty(), "invalid replacement")
	layer._map.cell_pos_x_arr.append(6.5 * sqrt(3.0))
	layer._upload_chunk_buffers(0)
	layer._remove_chunk(0)
	_check(layer.ambient_revision == 6 and layer.ambient_anchors.is_empty() and layer.ambient_bounds.is_empty(), "eviction")
	layer._upload_chunk_buffers(0)
	layer._map = null
	layer._upload_chunk_buffers(0)
	_check(layer.ambient_revision == 8 and layer.ambient_anchors.is_empty(), "lost map")
	layer.free()


func _quays() -> void:
	var map := MapData.new(8, 4)
	_add(map, 0, 1)
	_add(map, 7, 1)
	map._build_indices()
	map.is_water_arr = PackedByteArray([1, 0])
	var decal := _body(1.0)
	decal[0] = 0.0 # isolate quay boat from cargo
	decal[15] = 13.5 / 16.0
	var result := PackedVector4Array()
	Anchors.append_ground(result, decal, 1, map, 22.0)
	_check(result.size() == 1 and result[0].is_equal_approx(Vector4(0.5 * sqrt(3.0) * 22, 33, 15, 9)),
		"quay uses source offset and wrapped water neighbor, not internal index")
	result.clear()
	map.is_water_arr[0] = 0
	Anchors.append_ground(result, decal, 1, map, 22.0)
	_check(result.is_empty(), "inland quay must not spawn a boat")
	map.is_water_arr[0] = 1
	Anchors.append_ground(result, decal, 2, map, 22.0)
	decal[15] = 12.5 / 16.0
	Anchors.append_ground(result, decal, 1, map, 22.0)
	_check(result.is_empty(), "short buffer and non-quay decals rejected")


func _streets() -> void:
	var map := MapData.new(8, 4)
	_add(map, 2, 1)
	var road := _body(0.0)
	road[0] = 0
	road[4] = 5
	road[1] = -0.3
	road[5] = 0
	road[15] = 1.5 / 16
	var points := PackedVector4Array()
	Anchors.append_ground(points, road + road, 2, map, 22)
	_check(points == PackedVector4Array([Vector4(10, 20, 10, 10.25)]), "deduplicate parallel streets, vertical axis")
	var crossing := road.duplicate()
	crossing[0] = 5
	crossing[4] = 0
	crossing[1] = 0
	crossing[5] = 0.3
	points.clear()
	Anchors.append_ground(points, road + crossing + road, 3, map, 22)
	_check(points == PackedVector4Array([Vector4(10, 20, 10, 10.25), Vector4(10, 20, 10, 10)]), "two axes only")
	points.clear()
	Anchors.append_ground(points, road, 1, map, 44)
	_check(points.is_empty(), "street too short at double scale")
	var plaza := _body(0, 0, 2.0)
	plaza[15] = 0.5 / 16
	plaza[9] = 0
	plaza[4] = 2
	plaza[1] = -2
	Anchors.append_ground(points, plaza, 1, map, 22)
	_check(points.size() == 1 and points[0].is_equal_approx(Vector4(11.1, 18.9, 10, 11.125)), "diagonal awning at plaza edge")
	points.clear()
	for kind in [0, 4, 10]:
		var reserved := plaza.duplicate()
		reserved[15] = (kind + 0.5) / 16
		reserved[9] = 1
		Anchors.append_ground(points, reserved, 1, map, 22)
	road[14] = -1
	Anchors.append_ground(points, road, 1, map, 22)
	_check(points.is_empty(), "fire, mud, pool and bad source must stay clear")
	var decals := PackedFloat32Array()
	for i in 80:
		decals.append_array(plaza)
	Anchors.append_ground(points, decals, 80, map, 22)
	_check(points.size() == 16, "bounded ground decorations")


func _initialize() -> void:
	_streets()
	_quays()
	_positions()
	_sampling()
	_lifecycle()
	print("building ambient anchors: ", not failed)
	quit(1 if failed else 0)
