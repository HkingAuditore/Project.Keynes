# country_border_mesh_test.gd
# CountryBorderLayer 的边界拓扑：边数、去重规则、wrap 副本、国色稳定性。
#
#   godot --headless --script tests/country_border_mesh_test.gd --quit
extends SceneTree

const BorderLayerScript = preload("res://scripts/rendering/country_border_layer.gd")
const WIDTH := 12
const HEIGHT := 9
const LF = LandformType.LF

var _checks := 0
var _failures := 0


func _init() -> void:
	_test_single_cell_country()
	_test_ribbons_meet_at_corners()
	_test_concave_joins()
	_test_display_pick()
	_test_chunks()
	_test_shared_border_emits_both_sides()
	_test_unowned_map_is_empty()
	_test_wrap_tiling()
	_test_country_colors()
	_test_material_and_local_pulse()
	print("country border mesh: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


## 孤立一格：6 条边全是国界，24 个顶点。
func _test_single_cell_country() -> void:
	var map := _make_map()
	map.country_slot_arr[_index_at(map, 5, 4)] = 0
	var stats := _rebuild(map, 0.0)
	_expect("an isolated cell emits all six edges", int(stats.edges) == 6)
	_expect("each edge is a four-vertex ribbon quad", int(stats.vertices) == 24)
	_expect("one country is coloured", int(stats.countries) == 1)


## 回归：相邻 ribbon 必须正好在 hex 角点汇合。
##
## 早期版本把四个顶点都沿边方向向外延伸（本意是 miter，方向反了），于是每条边
## 都越过两端角点，相邻两条在角外交叉——放大后是肉眼可见的 X。原有断言只数边数
## 和顶点数，全部照过。这里改为检查外缘端点：6 条边共 12 个外缘端点，相邻两条
## 共享角点，去重后必须正好剩 6 个；越界时会退化成 12 个互不重合的点。
func _test_ribbons_meet_at_corners() -> void:
	var map := _make_map()
	map.country_slot_arr[_index_at(map, 5, 4)] = 0
	var layer = BorderLayerScript.new()
	layer.set_hex_size(22.0)
	layer.set_horizontal_wrap(0.0)
	layer.set_player_slot(0)
	layer.rebuild(map)
	var verts := _outer_edge_endpoints(layer)
	layer.free()

	var unique: Array[Vector2] = []
	for p in verts:
		var seen := false
		for q in unique:
			if q.distance_to(p) < 0.01:
				seen = true
				break
		if not seen:
			unique.append(p)
	_expect("ribbon outer edges are emitted for all six sides", verts.size() == 12)
	_expect("adjacent ribbons meet exactly at the hex corners (no overshoot)",
		unique.size() == 6)


## 两格并排时有两个凹角。逐方向核对内外缘闭合，并检查三角形没有翻面。
func _test_concave_joins() -> void:
	for direction in range(6):
		var map := _make_map()
		var a := _index_at(map, 5, 4)
		map.country_slot_arr[a] = 0
		map.country_slot_arr[map.neighbor_index(a, direction)] = 0
		var layer := BorderLayerScript.new()
		layer.set_hex_size(22.0)
		layer.rebuild(map)
		var mesh := layer.get_node("BorderMesh") as MeshInstance2D
		var arrays := mesh.mesh.surface_get_arrays(0)
		var pts: PackedVector2Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var joined := true
		var unfolded := true
		var concave := 0
		for i in range(0, pts.size(), 4):
			var matches := 0
			for j in range(0, pts.size(), 4):
				if pts[i].distance_to(pts[j + 1]) < 0.01 and pts[i + 3].distance_to(pts[j + 2]) < 0.01:
					matches += 1
			joined = joined and matches == 1
			unfolded = unfolded and (pts[i + 1] - pts[i]).dot(pts[i + 2] - pts[i + 3]) > 0.0
			if uv[i + 3].x < 0.0:
				concave += 1
		_expect("direction %d: both sides of every join meet" % direction, joined)
		_expect("direction %d: no inverted quads" % direction, unfolded)
		_expect("direction %d: two reentrant corners" % direction, concave == 2)
		layer.free()


func _test_chunks() -> void:
	var map := _make_map(36, 24)
	var layer := BorderLayerScript.new()
	var period := HexUtils.wrap_period_x(map.width, 22.0)
	layer.set_horizontal_wrap(period)
	var field = preload("res://scripts/rendering/border_field.gd").new(Rect2(0,0,period,800),22.0,period)
	field.add_tile(PackedByteArray([128,128]), Vector2i.ONE, 0)
	map.set_meta(&"display_border_field", field)
	map.country_slot_arr.fill(0)
	var initial := layer.rebuild(map)
	_expect("one quad per owned cell per wrap copy", initial.vertices == map.cell_count() * 12)
	var samples: Dictionary = layer.country_name_samples()
	_expect("one hinterland label per owner", samples.size() == 1 and samples.has(0))
	for d in 6:
		_expect("country label stays inland", map.neighbor_index(samples[0], d) >= 0)
	var overlay := Node2D.new()
	layer.bind_overlay(overlay)
	_expect("thematic maps hide names and suppress wash",
		not layer._labels.visible and layer._shader_mat.get_shader_parameter("thematic_overlay"))
	overlay.hide()
	layer._sync_overlay()
	_expect("returning to terrain restores names and wash",
		layer._labels.visible and not layer._shader_mat.get_shader_parameter("thematic_overlay"))
	layer.bind_overlay(null)
	overlay.free()
	_expect("six spatial chunks", initial.rebuilt_chunks == 6)
	_expect("unchanged ownership skips rebuild", layer.rebuild(map).rebuilt_chunks == 0)
	var coast_uvs: PackedVector2Array = layer._chunks[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var only_frontier := true
	for uv in coast_uvs:
		only_frontier = only_frontier and absf(uv.y) == 1.0
	_expect("unclaimed edges carry no shared flags", only_frontier)
	var saved = layer._chunks[4].mesh
	for col in [5, 11, 0]:
		map.country_slot_arr[_index_at(map, col, 5)] = 1
		var partial := layer.rebuild(map)
		if col == 5:
			var uvs: PackedVector2Array = layer._chunks[0].mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
			var shared_sides := 0
			for i in range(0, uvs.size(), 4):
				var bits := int(absf(uvs[i].y)) - 1
				for d in 6:
					shared_sides += (bits >> d) & 1
			_expect("foreign enclave has six double-sided seams", shared_sides == 12)
			_expect("single-cell enclave has no country label", not layer.country_name_samples().has(1))
		_expect("only affected chunks at %d" % col, partial.rebuilt_chunks == (1 if col == 5 else 2))
		_expect("distant chunk mesh retained", layer._chunks[4].mesh == saved)
		var fresh := BorderLayerScript.new()
		fresh.set_horizontal_wrap(period)
		var all := fresh.rebuild(map)
		var same: bool = all.edges == partial.edges and all.vertices == partial.vertices
		for key in layer._chunks:
			var a: ArrayMesh = layer._chunks[key].mesh
			var b: ArrayMesh = fresh._chunks[key].mesh
			if a == null or b == null:
				same = same and a == b
			else:
				same = same and a.surface_get_arrays(0) == b.surface_get_arrays(0)
		_expect("incremental and fresh geometry agree at %d" % col, same)
		fresh.free()
	_expect("wrap copies share geometry", layer._chunks[0].nodes[1].mesh == layer._chunks[0].nodes[0].mesh)
	layer.set_player_slot(1)
	_expect("player colour change invalidates geometry", layer.rebuild(map).rebuilt_chunks == 6)
	map.country_slot_arr.fill(-1)
	_expect("last border removed", layer.rebuild(map).edges == 0 and not layer.visible)
	layer.clear()
	_expect("clear resets snapshot", layer.rebuild(map).rebuilt_chunks == 6)
	layer.free()


func _test_display_pick() -> void:
	var map := _make_map()
	var center := map.cell_at(_index_at(map, 5, 4))
	var period := HexUtils.wrap_period_x(WIDTH, 22.0)
	var p := HexUtils.cube_to_world(center.q, center.r, 22.0) + Vector2(18, 0)
	var east := map.cell_at(map.neighbor_index(center.index, 0))
	var bounds := Rect2(0, 0, period, 300)
	var field = preload("res://scripts/rendering/border_field.gd").new(bounds, 22.0, period)
	field.add_tile(PackedByteArray([176,128,176,128,176,128,176,128]), Vector2i(2,2), 0)
	_expect("without a bake the pointer uses the logical cell", HexUtils.display_cell_at(map, p, 22.0) == center)
	map.set_meta(&"display_border_field", field)
	for dx in [-period, 0.0, period]:
		_expect("baked pick crosses the old edge on copy %s" % dx,
			HexUtils.display_cell_at(map, p + Vector2(dx, 0), 22.0) == east)
	_expect("logical topology stays intact", HexUtils.world_to_wrapped_cell(map, p, 22.0) == center)
	var layout := VisualTileLayout.new()
	layout.grid_size = Vector2i(2,1)
	layout.layer_count = 2
	layout.visual_domain = bounds
	layout.interior_size = Vector2i.ONE
	layout.gutter_px = 1
	var tiled = preload("res://scripts/rendering/border_field.gd").new(bounds, 22.0, period, layout)
	for i in 2:
		var data := PackedByteArray()
		for y in 3:
			data.append_array(PackedByteArray([255,128,0,128,255,128]) if i == 0 else PackedByteArray([0,128,255,128,0,128]))
		tiled.add_tile(data, Vector2i(3,3), i)
	_expect("bilinear seam reads both tile gutters", absf(tiled.offset_at(Vector2(period * 0.5, 150)).x) < 0.001)
	_expect("western tile uses its interior", tiled.offset_at(Vector2(period * 0.25, 150)).x < -14.0)
	_expect("eastern tile uses its interior", tiled.offset_at(Vector2(period * 0.75, 150)).x > 14.0)


## 取每条 ribbon 的前两个顶点（外缘两端）。顶点按 4 个一组写入。
func _outer_edge_endpoints(layer) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var mesh_inst := layer.get_node_or_null("BorderMesh") as MeshInstance2D
	if mesh_inst == null or mesh_inst.mesh == null:
		return out
	var raw: Variant = mesh_inst.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var count: int = 0
	if raw is PackedVector2Array:
		count = (raw as PackedVector2Array).size()
	elif raw is PackedVector3Array:
		count = (raw as PackedVector3Array).size()
	for i in range(0, count, 4):
		for k in [0, 1]:
			if raw is PackedVector2Array:
				out.append((raw as PackedVector2Array)[i + k])
			else:
				var v: Vector3 = (raw as PackedVector3Array)[i + k]
				out.append(Vector2(v.x, v.y))
	return out


## 相邻两国共享的那条边由两侧各出一条 ribbon —— 这是「深色分隔线 + 两侧国色带」
## 观感的来源，也是为什么这里不做按 idx 去重。
func _test_shared_border_emits_both_sides() -> void:
	var map := _make_map()
	var a := _index_at(map, 5, 4)
	var b := map.neighbor_index(a, 0)
	map.country_slot_arr[a] = 0
	map.country_slot_arr[b] = 1
	var stats := _rebuild(map, 0.0)
	# 每格 6 条边全部临界（各自的另外 5 个邻居都无主），共享边两侧各算一条。
	_expect("both owners emit their own ribbon on the shared edge",
		int(stats.edges) == 12)
	_expect("two countries are coloured", int(stats.countries) == 2)

	# 同一个国家的两格之间不该有线。
	map.country_slot_arr[b] = 0
	var merged := _rebuild(map, 0.0)
	_expect("same-owner interior edges are suppressed", int(merged.edges) == 10)
	_expect("merged territory is a single country", int(merged.countries) == 1)


func _test_unowned_map_is_empty() -> void:
	var stats := _rebuild(_make_map(), 0.0)
	_expect("an unowned map produces no border geometry",
		int(stats.edges) == 0 and int(stats.vertices) == 0)


## 圆柱地图：mesh 复制 -period / 0 / +period 三份，边数统计按副本数归一。
func _test_wrap_tiling() -> void:
	var map := _make_map()
	map.country_slot_arr[_index_at(map, 5, 4)] = 0
	var stats := _rebuild(map, 600.0)
	_expect("wrapping bakes three tiles", int(stats.tiles) == 3)
	_expect("edge count is reported per tile", int(stats.edges) == 6)
	_expect("vertex count covers every tile", int(stats.vertices) == 72)


## 国色只依赖 slot：跨存档、跨遍历顺序稳定，且玩家国家永远是那一个固定色。
func _test_country_colors() -> void:
	var player := Color(0.96, 0.82, 0.36)
	_expect("player slot takes the reserved colour",
		BorderLayerScript.country_color(3, 3, player) == player)
	_expect("colour is a pure function of the slot",
		BorderLayerScript.country_color(7, 3, player) \
			== BorderLayerScript.country_color(7, 3, player))
	_expect("adjacent slots are visually distinct",
		BorderLayerScript.country_color(4, 3, player).h \
			!= BorderLayerScript.country_color(5, 3, player).h)
	_expect("unowned territory is fully transparent",
		BorderLayerScript.country_color(-1, 3, player).a == 0.0)


# --- 测试夹具 -------------------------------------------------

func _test_material_and_local_pulse() -> void:
	var layer = BorderLayerScript.new()
	layer.set_hex_size(22.0)
	layer.set_horizontal_wrap(600.0)
	layer.rebuild(_make_map())
	_expect("frontier uses the generated bitmap material",
		layer._shader_mat.get_shader_parameter("frontier_grain") != null)
	_expect("frontier pulse shares the cylindrical wrap period",
		is_equal_approx(float(layer._shader_mat.get_shader_parameter("frontier_wrap_period")), 600.0))
	layer.celebrate_cell(Vector2(22, 33))
	_expect("landing catch-light is local to the committed cell",
		layer._shader_mat.get_shader_parameter("frontier_pulse_center") == Vector2(22, 33)
		and is_zero_approx(float(layer._shader_mat.get_shader_parameter("frontier_pulse_age"))))
	layer.free()

func _rebuild(map: MapData, wrap_period_x: float) -> Dictionary:
	var layer = BorderLayerScript.new()
	layer.set_hex_size(22.0)
	layer.set_horizontal_wrap(wrap_period_x)
	layer.set_player_slot(0)
	var stats: Dictionary = layer.rebuild(map)
	layer.free()
	return stats


func _make_map(width := WIDTH, height := HEIGHT) -> MapData:
	var map := MapData.new(width, height)
	for row in range(height):
		for col in range(width):
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.landform = LF.PLAIN
			map.set_cell(cell)
	map.rebuild_soa_from_cells()
	return map


func _index_at(map: MapData, col: int, row: int) -> int:
	var cell := map.get_cell_by_cube(HexUtils.offset_to_cube(col, row))
	return int(cell.index) if cell != null else -1


func _expect(label: String, condition: bool) -> void:
	_checks += 1
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
