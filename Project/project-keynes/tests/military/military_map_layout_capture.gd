extends SceneTree

## M5-A05/06：从仓库根目录运行（需要可用的图形设备，不能加 --headless）：
## godot --path Project/project-keynes --rendering-method gl_compatibility -s res://tests/military/military_map_layout_capture.gd
## tmp/military_ui/map_layout_<时间>_<PID>/：12 张原图、目标旗局部、report.json。
## 旧 military_map_pick_test 的 capture 只在 1280×720 保存三档战略图；
## 即使布局矩形正确，节点隐藏、空纹理或未绘制的旗面也可能漏检。
## 使用合成发布帧和真实地图图层；底图只画定位用六角网格，不代画任何军务标记。
## 像素差只证明绘制发生。人工复核剪纸质感、文字截断、引线归属及密集区辨识度。

const Plates := preload("res://scripts/rendering/military_token_nameplate.gd")
const SIZES := [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(1942, 873)]
const ZOOMS := [0.25, 0.8, 1.8]
const MODES := ["far", "middle", "near"]
const CORPS := 4294967297
const HEX := 22.0
const ORIGIN := Vector2i(40, 24)
var _map: MapData
var _viewport: SubViewport
var _layers: MilitaryMapLayers
var _folder: String
var _cases: Array[Dictionary] = []
var _errors := PackedStringArray()
var _case_id := "startup"


class Publication:
	var frame: Dictionary

	func render_snapshot(_revision: int) -> Dictionary:
		return frame


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless" or RenderingServer.get_video_adapter_name().is_empty():
		_fail("必须使用图形渲染器，不能以无头模式验收截图")
		quit(2)
		return
	var base := ProjectSettings.globalize_path("res://../../tmp/military_ui").simplify_path()
	_folder = base.path_join("map_layout_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()])
	print("M5 map capture: ", _folder)
	if DirAccess.make_dir_recursive_absolute(_folder) != OK:
		_fail("无法创建输出目录")
		quit(2)
		return
	_build_map()
	_viewport = SubViewport.new()
	_viewport.size = SIZES[0]
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	var grid := Node2D.new()
	grid.draw.connect(_draw_grid.bind(grid))
	_viewport.add_child(grid)
	_layers = MilitaryMapLayers.new()
	_viewport.add_child(_layers)
	_layers.set_process(false)
	_layers.configure(_map, null, null, null, null)
	var source := Publication.new()
	source.frame = _snapshot()
	_layers._ext = source
	_layers._feed = MilitaryRenderFeed.new()
	_layers._player_slot = 0
	_layers._apply_player_slot()
	_layers.set_fog_override_for_tests(0)
	for size in SIZES:
		for mode in ZOOMS.size():
			await _capture(size, mode)
	var report := FileAccess.open(_folder.path_join("report.json"), FileAccess.WRITE)
	if report == null:
		_fail("无法写入验收报告")
	else:
		report.store_string(JSON.stringify({"renderer": RenderingServer.get_video_adapter_name(),
			"fixture": "synthetic publication / production military layers", "cases": _cases,
			"errors": _errors, "manual_review": "剪纸旗面、文字裁切、引线归属、拥挤区可读性"}, "\t"))
		report.close()
	print("M5 map screenshots: %d/12, failures: %d" % [_cases.size(), _errors.size()])
	_viewport.queue_free()
	await process_frame
	quit(0 if _errors.is_empty() and _cases.size() == SIZES.size() * ZOOMS.size() else 1)


func _fail(reason: String) -> void:
	var message := "%s: %s" % [_case_id, reason]
	_errors.append(message)
	push_error(message)


func _build_map() -> void:
	_map = MapData.new(81, 49)
	for row in 49:
		for col in 81:
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.landform = LandformType.LF.PLAIN
			_map.set_cell(cell)
	_map.rebuild_soa_from_cells()
	_map.visible_arr.resize(_map.cell_count())
	_map.visible_arr.fill(1)


func _draw_grid(canvas: Node2D) -> void:
	var corners := PackedVector2Array()
	for i in 7:
		corners.append(Vector2.DOWN.rotated(i * TAU / 6.0) * HEX)
	canvas.draw_rect(Rect2(-5000, -5000, 12000, 12000), Color("444f4b"))
	for i in _map.cell_count():
		var cell = _map.cell_at(i)
		var center := HexUtils.cube_to_world(cell.q, cell.r, HEX)
		canvas.draw_set_transform(center)
		canvas.draw_polyline(corners, Color("5d6a61"), 1.0, true)
	canvas.draw_set_transform(Vector2.ZERO)


func _cell(x: int, y: int) -> int:
	return _map.get_cell_by_cube(HexUtils.offset_to_cube(ORIGIN.x + x, ORIGIN.y + y)).index


func _edge(x: int, y: int) -> int:
	var a := _cell(x, y)
	var b := _cell(x + 1, y)
	var neighbors := _map.neighbor_indices_packed()
	for side in 6:
		var key := mini(a, b) * 6 + side
		if neighbors[key] == maxi(a, b):
			return key
	_fail("夹具缺少相邻接触边")
	return -1


func _snapshot() -> Dictionary:
	# 同一组坐标跨三档复用。两线争用同一目标，第三线无人覆盖；军团仅一个成员。
	var cells := PackedInt32Array([_cell(0, 0), _cell(-6, 3), _cell(-5, 3), _cell(-6, 4),
		_cell(5, 3), _cell(6, 3), _cell(-21, -9), _cell(-20, -9), _cell(22, 10)])
	var moved := PackedInt32Array()
	moved.resize(cells.size())
	var armies := {"handle": PackedInt64Array([101, 102, 103, 104, 105, 106, 107, 108, 109]),
		"owner_slot": PackedInt32Array([0, 0, 0, 0, 1, 1, 0, 0, 1]), "cell": cells,
		"prev_cell": cells, "moved_day": moved, "unit_class": PackedByteArray([0, 1, 2, 0, 0, 1, 0, 2, 1]),
		"headcount": PackedInt64Array([120, 360, 142, 270, 510, 93, 830, 215, 415]),
		"flags": PackedInt32Array([0, 18, 0, 1, 0, 4, 2, 0, 16])}
	var corps := {"id": PackedInt64Array([CORPS]), "front": PackedInt64Array([31]),
		"heads": PackedInt64Array([120]), "target": PackedInt64Array([150]), "cell": PackedInt32Array([cells[0]]),
		"offsets": PackedInt32Array([0, 1]), "members": PackedInt64Array([101]), "activity": PackedInt32Array([3]),
		"organization_q16": PackedInt32Array([32768]), "supply_q16": PackedInt32Array([49152]),
		"name": PackedStringArray(["北方军团"])}
	var edges := PackedInt32Array([_edge(0, 0), _edge(1, 0), _edge(-1, 0)])
	var ids := PackedInt64Array([31, 32, 33])
	var wars := PackedInt32Array([7, 7, 7])
	var goods := PackedInt64Array()
	goods.resize(18)
	var target := _cell(7, -5)
	var fronts := {"id": ids, "war": wars, "edge": edges, "order": PackedInt32Array([1, 0, 0]),
		"objective": PackedInt32Array([target, target, -1]), "priority": PackedInt32Array([2, 1, 1]),
		"heads": PackedInt64Array([120, 360, 0]), "assigned": PackedInt32Array([1, 1, 0]),
		"classes": 6, "need": goods, "gap": goods, "staff_alert": PackedInt32Array([1, 0, 2]),
		"supply_alert": PackedInt32Array([0, 2, 0])}
	return {"ok": true, "available": true, "revision": 1, "observer_slot": 0, "armies": armies,
		"corps_map": corps, "front_map": fronts, "front_edges": edges, "front_edge_ids": ids,
		"front_edge_wars": wars, "front_side_a": PackedInt32Array([0, 0, 0]),
		"front_side_b": PackedInt32Array([1, 1, 1]), "front_progress": PackedByteArray([95, 148, 50]),
		"front_revision": 1, "control_revision": 0, "engagements": {}, "convoys": {}}


func _capture(size: Vector2i, mode: int) -> void:
	_case_id = "%dx%d_%s" % [size.x, size.y, MODES[mode]]
	var zoom: float = ZOOMS[mode]
	var origin := _map.cell_at(_cell(0, 0))
	var center := HexUtils.cube_to_world(origin.q, origin.r, HEX)
	_viewport.size = size
	_viewport.canvas_transform = Transform2D(0, Vector2.ONE * zoom, 0, Vector2(size) * 0.5 - center * zoom)
	var tokens := _layers.token_layer
	tokens.set_zoom_override_for_tests(zoom)
	tokens.set_lod_override_for_tests(mode)
	_layers.poll_snapshot()
	_layers.select_corps(CORPS)
	# 让棋子执行 _process 更新聚合和缩放，再等待 GPU 完成这一帧。
	await process_frame
	await RenderingServer.frame_post_draw
	var before := _errors.size()
	var full := _read_image(size)
	if full == null:
		return
	_save(full, _case_id + ".png")
	var result := {"case": _case_id, "zoom": zoom, "image": _case_id + ".png", "markers": [], "plates": []}
	_cases.append(result)
	var strategy := _layers.strategy_layer
	var overlay := tokens._nameplates
	if overlay == null or not overlay.is_visible_in_tree() or not strategy.is_visible_in_tree():
		_fail("真实战略层或部队铭牌节点不可见")
		return
	var view := Rect2(Vector2.ZERO, Vector2(size))
	var plates := Plates._layout_plates(tokens, overlay.get_global_transform_with_canvas(), view)
	if strategy.lod != mode or tokens._lod_mode != mode or not is_equal_approx(tokens._camera_zoom, zoom):
		_fail("实际 LOD 或缩放与验收档位不同")
	# 只切绘制节点，不切图层开关：禁止重新排版填补空位，保证相减的是同一帧内容。
	var layouts: int = strategy.layouts
	strategy.hide()
	await RenderingServer.frame_post_draw
	var no_strategy := _read_image(size)
	strategy.show()
	overlay.hide()
	await RenderingServer.frame_post_draw
	var no_plates := _read_image(size)
	overlay.show()
	if no_strategy == null or no_plates == null:
		return
	if layouts != strategy.layouts:
		_fail("像素对照期间发生了战略重排")
	var occupied: Array[Rect2] = []
	var edges := {}
	var flags := 0
	var groups := 0
	var severe := 0
	for item in strategy.labels:
		var rect: Rect2 = item.rect
		var pixels := _changed(full, no_strategy, rect)
		var entry := {"title": item.title, "detail": item.detail, "rect": str(rect), "pick": item.pick,
			"severity": item.level, "pixels": pixels, "bounds": str(item.bounds)}
		result.markers.append(entry)
		_reserve(item.bounds, occupied, view, item.title)
		if pixels < rect.get_area() * 0.2:
			_fail("战略标签缺少实际绘制像素：%s (%d)" % [item.title, pixels])
		_pick(rect.get_center(), item.pick)
		if item.flag:
			flags += 1
			_reserve(item.pole, occupied, view, "目标旗")
			_pick(item.anchor + Vector2(5, -14), item.pick)
			var face := Rect2(item.anchor + Vector2(2, -19), Vector2(12, 10))
			entry.flag_pixels = _changed(full, no_strategy, face)
			entry.pole = str(item.pole)
			entry.target = str(item.target)
			if entry.flag_pixels < 15 or item.pick.edge != _edge(0, 0):
				_fail("共享目标旗面缺失或未指向选中军团战线")
			var crop := _region(item.pole.grow(10), size)
			if crop.has_area():
				entry.crop = "%s_flag_%d.png" % [_case_id, flags]
				_save(full.get_region(crop), entry.crop)
		elif item.pick.kind == "corps":
			groups += 1
			if item.pick.id != CORPS or not item.focus:
				_fail("选中军团标识不符")
		elif item.pick.kind == "front":
			edges[item.pick.edge] = true
			var outage: bool = item.pick.edge == _edge(1, 0)
			if item.get("supply_badge", -1) != (2 if outage else 0):
				_fail("断供与兵员告警混淆：" + item.title)
			if outage:
				# The tear must separate two inked halves even in grayscale. Sample
				# the box body, away from the light lid and diagonal wooden braces.
				var badge_origin := Vector2i(rect.position.round())
				var left := full.get_pixelv(badge_origin + Vector2i(11, 17)).get_luminance()
				var seam := full.get_pixelv(badge_origin + Vector2i(23, 17)).get_luminance()
				var right := full.get_pixelv(badge_origin + Vector2i(34, 17)).get_luminance()
				if seam - maxf(left, right) < 0.35:
					_fail("断供货箱缺少可辨认的撕裂轮廓：" + item.title)
				_pick(rect.position + Vector2(23, 14), item.pick)
			if item.level == 2:
				severe += 1
				var badge := Rect2(rect.position + Vector2(8, 5), Vector2(30, 17))
				entry.badge_pixels = _changed(full, no_strategy, badge)
				if entry.badge_pixels < 100:
					_fail("严重告警区域没有绘制：" + item.title)
	if edges.size() != 3 or severe != 2 or groups != 1 or flags != 1 or strategy.labels.size() != 5:
		_fail("预期三条战线（两条严重）、一个军团和一面共享目标旗，实际 %d/%d/%d/%d" % [edges.size(), severe, groups, flags])
	if plates.size() < 2:
		_fail("普通部队铭牌不足两张，不能验收相互避让")
	for plate in plates:
		var rect: Rect2 = plate.rect
		var pixels := _changed(full, no_plates, rect)
		result.plates.append({"label": plate.label, "rect": str(rect), "pixels": pixels})
		_reserve(rect.grow_individual(1, 1, 1.5, 2), occupied, view, "铭牌 " + plate.label)
		if plate.label == "120" or pixels < rect.get_area() * 0.3:
			_fail("军团人数重复或铭牌未实际绘出：%s (%d)" % [plate.label, pixels])
	result.failures = _errors.size() - before
	if _errors.size() > before:
		_save(no_strategy, _case_id + "_without_strategy.png")
		_save(no_plates, _case_id + "_without_plates.png")
	print("%s: markers=%d plates=%d errors=%d" % [_case_id, strategy.labels.size(), plates.size(), _errors.size() - before])


func _pick(screen: Vector2, expected: Dictionary) -> void:
	var world := _viewport.canvas_transform.affine_inverse() * screen
	var actual := _layers.pick_at_world(world)
	if actual != expected:
		_fail("拾取 %s：预期 %s，实际 %s" % [screen, expected, actual])


func _reserve(box: Rect2, occupied: Array[Rect2], view: Rect2, title: String) -> void:
	if not view.encloses(box):
		_fail("%s 越界 %s" % [title, box])
	for other in occupied:
		if box.intersects(other):
			_fail("%s 重叠 %s / %s" % [title, box, other])
	occupied.append(box)


func _region(rect: Rect2, size: Vector2i) -> Rect2i:
	var low := Vector2i(rect.position.floor())
	return Rect2i(low, Vector2i(rect.end.ceil()) - low).intersection(Rect2i(Vector2i.ZERO, size))


func _changed(full: Image, reference: Image, rect: Rect2) -> int:
	var region := _region(rect, full.get_size())
	var count := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var diff := full.get_pixel(x, y) - reference.get_pixel(x, y)
			if maxf(absf(diff.r), maxf(absf(diff.g), absf(diff.b))) > 0.08:
				count += 1
	return count


func _read_image(size: Vector2i) -> Image:
	var image := _viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != size:
		_fail("视口回读为空或像素尺寸不符")
		return null
	return image


func _save(image: Image, filename: String) -> void:
	var error := image.save_png(_folder.path_join(filename))
	if error != OK:
		_fail("写入 %s 失败：%s" % [filename, error_string(error)])
