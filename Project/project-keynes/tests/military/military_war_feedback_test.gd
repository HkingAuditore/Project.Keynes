extends SceneTree

## 战事反馈契约：首帧只记基线；同一场会战只报一次；占领与失守按控制者变化判定，
## 无战事时的控制变化不报；合并提示累加；战线只在争夺格周围鼓向守方。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/military/military_war_feedback_test.gd
##
## 加 `-- shot=<png>`（非 headless）输出一张合成地图的反馈画面。

const WIDTH := 9
const HEIGHT := 7
const HEX := 34.0

var _failures := PackedStringArray()
var _map: MapData


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_map = _make_map()
	_test_notices()
	_test_toast()
	await _test_layers()
	print("=== military war feedback test: %d failures ===" % _failures.size())
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(0 if _failures.is_empty() else 1)


func _test_notices() -> void:
	var notices = load("res://scripts/rendering/military_war_notices.gd").new()
	var a := _index(2, 3)
	var b := _index(3, 3)
	var owners := PackedInt32Array()
	owners.resize(WIDTH * HEIGHT)
	owners.fill(-1)
	owners[a] = 0
	owners[b] = 1
	var neighbors: PackedInt32Array = _map.neighbor_indices_packed()
	var front := {"id": PackedInt64Array([31]), "battle_cell": PackedInt32Array([b]),
		"battle_age": PackedInt32Array([0]), "battle_won": PackedInt32Array([1]),
		"battle_our_losses": PackedInt32Array([12]), "battle_enemy_losses": PackedInt32Array([30])}
	var none := PackedInt32Array()
	_expect(notices.observe(10, 0, front, none, none, owners, neighbors).is_empty(),
		"first frame is a baseline, an old battle is not replayed")
	var aged := front.duplicate(true)
	aged.battle_age = PackedInt32Array([1])
	_expect(notices.observe(11, 0, aged, none, none, owners, neighbors).is_empty(),
		"the same battle is not reported the next day")
	var report: Dictionary = notices.observe(14, 0, front, none, none, owners, neighbors)
	_expect(report.get("battles", []).size() == 1 and report.battles[0].toward == a
		and report.battles[0].enemy == 30, "a new battle carries losses and the facing cell")
	var calm := {"id": PackedInt64Array([31])}
	report = notices.observe(15, 0, calm, PackedInt32Array([b]), PackedInt32Array([0]), owners, neighbors)
	_expect(report.get("captures", []).size() == 1 and report.captures[0].gained
		and report.captures[0].from == a, "occupying an enemy cell is a capture from our side")
	report = notices.observe(16, 0, calm, none, none, owners, neighbors)
	_expect(report.get("captures", []).size() == 1 and not report.captures[0].gained,
		"the enemy retaking it is a loss")
	notices.observe(17, 0, {}, none, none, owners, neighbors)
	notices.observe(18, 0, {}, none, none, owners, neighbors)
	_expect(notices.observe(19, 0, {}, PackedInt32Array([b]), PackedInt32Array([0]), owners,
		neighbors).is_empty(), "a control change without any war is not a capture")
	_expect(notices.observe(5, 0, front, none, none, owners, neighbors).is_empty(),
		"loading an earlier day rebuilds the baseline")
	_expect(notices.observe(6, 1, front, none, none, owners, neighbors).is_empty(),
		"switching the observed country rebuilds the baseline")


func _test_toast() -> void:
	var toast = load("res://scripts/ui/components/research_toast.gd").new()
	toast.show_war_report(1, 0, ["青川"], [])
	toast.show_war_report(0, 1, ["河谷"], ["白石"])
	var texts: PackedStringArray = toast.visible_texts()
	_expect(texts.size() == 1 and texts[0] == "战报　会战 1 胜 1 负 · 占领 河谷 等 2 地 · 失守 白石",
		"war notes merge into one: %s" % str(texts))
	toast.free()


func _test_layers() -> void:
	var shot := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("shot="):
			shot = argument.trim_prefix("shot=")
	var world := Node2D.new()
	root.add_child(world)
	var camera := Camera2D.new()
	world.add_child(camera)
	var centre := _index(4, 3)
	var cell = _map.cell_at(centre)
	camera.position = HexUtils.cube_to_world(cell.q, cell.r, HEX)
	camera.zoom = Vector2(2.2, 2.2)
	camera.make_current()

	var front = load("res://scripts/rendering/military_front_layer.gd").new()
	world.add_child(front)
	var owners := PackedInt32Array()
	owners.resize(WIDTH * HEIGHT)
	for i in owners.size():
		owners[i] = 0 if HexUtils.cube_to_offset(_map.cell_at(i).q, _map.cell_at(i).r).x < 4 else 1
	front.configure(_map, HEX, 0.0, owners)
	var neighbors: PackedInt32Array = _map.neighbor_indices_packed()
	var keys := PackedInt32Array()
	var progress := PackedByteArray()
	var bulge := PackedInt32Array()
	var side_a := PackedInt32Array()
	var side_b := PackedInt32Array()
	var ids := PackedInt64Array()
	for i in owners.size():
		for dir in 6:
			var next := neighbors[i * 6 + dir]
			if next <= i or owners[next] == owners[i]:
				continue
			keys.append(i * 6 + dir)
			progress.append(190)
			var toward_target := 16000 if next == centre else (-16000 if i == centre else 0)
			bulge.append(toward_target if owners[i] == 0 else 0)
			side_a.append(owners[i])
			side_b.append(owners[next])
			ids.append(31)
	front.set_front_edges(keys, progress, side_a, side_b, ids, PackedInt32Array(), PackedInt32Array())
	for frame in 2:
		await process_frame
	var flat: PackedVector2Array = front._mesh_inst.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	front.set_front_progress(progress, side_a, side_b, PackedInt32Array(), bulge)
	for frame in 2:
		await process_frame
	var bent: PackedVector2Array = front._mesh_inst.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_expect(_right_edge(bent) > _right_edge(flat) + HEX * 0.15,
		"the line bulges into the defender's cell")

	var fx = load("res://scripts/rendering/military_war_fx_layer.gd").new()
	world.add_child(fx)
	fx.configure(_map, camera, HEX, 0.0)
	fx.set_player_slot(0)
	var west := _index(3, 3)
	fx.set_flags(PackedInt32Array([_index(3, 1)]), PackedInt32Array([1]))
	fx.play({"player": 0, "captures": [{"cell": _index(4, 5), "from": _index(3, 5), "slot": 0}],
		"battles": [{"cell": centre, "toward": west, "won": true,
			"title": "青川 会战获胜", "detail": "我损 12 · 敌损 30"}]})
	_expect(fx.active_effects() == 2, "capture sweep and battle popup are live")
	for frame in 24:
		await process_frame
	if not shot.is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(shot)
	fx.clear()
	_expect(fx.active_effects() == 0, "rebinding drops live effects")
	world.free()


func _right_edge(points: PackedVector2Array) -> float:
	# 只看争夺格所在那一排附近的顶点。
	var cell = _map.cell_at(_index(4, 3))
	var centre := HexUtils.cube_to_world(cell.q, cell.r, HEX)
	var out := -INF
	for point in points:
		# 合成地图左右环绕，远处的接缝边不参与取样。
		if absf(point.y - centre.y) < HEX * 0.3 and point.x < centre.x + HEX * 1.5:
			out = maxf(out, point.x)
	return out


func _make_map() -> MapData:
	var map := MapData.new(WIDTH, HEIGHT)
	for row in range(HEIGHT):
		for col in range(WIDTH):
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.landform = LandformType.LF.PLAIN
			map.set_cell(cell)
	map.rebuild_soa_from_cells()
	return map


func _index(col: int, row: int) -> int:
	return int(_map.get_cell_by_cube(HexUtils.offset_to_cube(col, row)).index)


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)
	push_error(message)
