extends SceneTree

## 军务档案的地图拾取契约：
##   1) 部队棋子优先于战线，战线优先于格选择；
##   2) 同格重叠时取兵力更大的一支；
##   3) 迷雾里看不见的外国部队不可拾取；
##   4) 同一条物理边从两侧点击得到同一个 key；
##   5) 战线扇区沿共享格展开成一段连续战线。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/military/military_map_pick_test.gd

var _layers_script: GDScript
var _feed_script: GDScript
const HEIGHT := 7
const WIDTH := 9
const HEX := 22.0
const LF = LandformType.LF

var _failures := PackedStringArray()
var _map: MapData
var _manager
var _key_ab := -1
var _key_bc := -1
var _cell_a := -1
var _cell_b := -1
var _cell_c := -1
var _cell_d := -1


class FakeExt:
	var snapshot: Dictionary = {}

	func render_snapshot(_after_revision: int) -> Dictionary:
		return snapshot


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# Load the UI after project startup so the test releases its scene resources at exit.
	_layers_script = load("res://scripts/rendering/military_map_layers.gd")
	_feed_script = load("res://scripts/rendering/military_render_feed.gd")
	_map = _make_map()
	_cell_a = _index_at(_map, 2, 3)
	_cell_b = _index_at(_map, 3, 3)
	_cell_c = _index_at(_map, 4, 3)
	_cell_d = _index_at(_map, 6, 5)
	_key_ab = _edge_key(_cell_a, _cell_b)
	_key_bc = _edge_key(_cell_b, _cell_c)
	_expect(_key_ab >= 0 and _key_bc >= 0, "front keys resolve from the map topology")

	_manager = _layers_script.new()
	get_root().add_child(_manager)
	await process_frame
	_manager.configure(_map, null, null, null, null)
	var ext := FakeExt.new()
	ext.snapshot = _build_snapshot()
	_manager._ext = ext
	_manager._feed = _feed_script.new()
	_manager._player_slot = 0
	_manager._poll()
	await process_frame

	await _test_army_wins()
	await _test_empty_cell_falls_through()
	await _test_front_edge_pick()
	await _test_canonical_key_symmetry()
	await _test_fog_gate()
	await _test_sector_expands()
	_test_front_source()
	_test_progress_only_update(ext)
	_test_command_route()
	_test_recovered_map(ext)
	await _test_strategy(ext)
	_manager.queue_free()
	await process_frame
	_finish()


func _build_snapshot() -> Dictionary:
	return {
		"ok": true,
		"available": true,
		"revision": 1,
		"armies": {
			"handle": PackedInt64Array([101, 202]),
			"owner_slot": PackedInt32Array([0, 1]),
			"cell": PackedInt32Array([_cell_a, _cell_d]),
			"prev_cell": PackedInt32Array([_cell_a, _cell_d]),
			"moved_day": PackedInt32Array([0, 0]),
			"unit_class": PackedByteArray([0, 0]),
			"headcount": PackedInt64Array([120, 80]),
			"flags": PackedInt32Array([0, 0]),
		},
		"engagements": {
			"cell_a": PackedInt32Array([_cell_a]),
			"cell_b": PackedInt32Array([_cell_b]),
			"progress_q16": PackedInt32Array([32768]),
			"attacker_slot": PackedInt32Array([0]),
			"battle": PackedByteArray([1]),
		},
		"convoys": {},
		"controller_cells": PackedInt32Array(),
		"controller_slots": PackedInt32Array(),
		"control_revision": 0,
		"front_edges": PackedInt32Array([_key_ab, _key_bc]),
		"front_progress": PackedByteArray([128, 255]),
		"front_revision": 1,
		"selected_army": 0,
	}


func _test_army_wins() -> void:
	var pick: Dictionary = _manager.pick_at_world(_cell_world(_cell_a))
	_expect(String(pick.get("kind", "")) == "army",
		"clicking a token picks the army before the front ribbon")
	_expect(int(pick.get("handle", 0)) == 101, "picked handle is the army on that cell")
	_expect(int(pick.get("cell", -1)) == _cell_a, "picked cell is the army cell")


func _test_empty_cell_falls_through() -> void:
	var pick: Dictionary = _manager.pick_at_world(_cell_world(_cell_c))
	_expect(pick.is_empty(), "a quiet cell centre belongs to cell selection, not the dossier")


func _test_front_edge_pick() -> void:
	var mid: Vector2 = _manager.front_edge_anchor_world(_key_ab)
	var pick: Dictionary = _manager.pick_at_world(mid)
	_expect(String(pick.get("kind", "")) == "front", "the ribbon midpoint picks the front")
	_expect(int(pick.get("edge", -1)) == _key_ab, "the picked edge is the clicked ribbon")
	var near_end := mid + Vector2(0.0, HEX * 0.46)
	var end_pick: Dictionary = _manager.pick_at_world(near_end)
	_expect(String(end_pick.get("kind", "")) == "front" and int(end_pick.get("edge", -1)) == _key_ab,
		"clicking near the end of the front ribbon still picks the front")
	if _manager._wrap > 0.0001:
		for shift in [-_manager._wrap, _manager._wrap]:
			var wrapped_pick: Dictionary = _manager.pick_at_world(mid + Vector2(shift, 0.0))
			_expect(String(wrapped_pick.get("kind", "")) == "front" and int(wrapped_pick.get("edge", -1)) == _key_ab,
				"clicking a wrapped copy of the front ribbon picks the same front")
	var far := mid + Vector2(0.0, HEX * 1.2)
	_expect(String(_manager.pick_at_world(far).get("kind", "")) != "front",
		"clicks far from the ribbon do not steal the front")


func _test_canonical_key_symmetry() -> void:
	_expect(_edge_key(_cell_b, _cell_a) == _key_ab,
		"both sides of a physical edge resolve to one key")


func _test_fog_gate() -> void:
	_map.visible_arr[_cell_d] = 0
	_manager._feed.apply_fog(_map, true)
	# 拾取跟随"画出来的东西"：迷雾变化后要等图层把可见性推下来。
	_manager._push_layers(true)
	_expect(_manager.pick_at_world(_cell_world(_cell_d)).is_empty(),
		"an unseen foreign army cannot be picked")
	_expect(_manager.armies_at_cell(_cell_d).is_empty(),
		"the same-cell roster also hides unseen armies")
	_map.visible_arr[_cell_d] = 1
	_manager._feed.apply_fog(_map, false)
	_manager._push_layers(false)
	_expect(not _manager.armies_at_cell(_cell_d).is_empty(),
		"a visible army is listed in the same-cell roster")


func _test_sector_expands() -> void:
	var sector: Dictionary = _manager.front_sector(_key_ab)
	_expect(bool(sector.get("ok", false)), "front_sector answers for a live front edge")
	_expect(int(sector.get("edge_count", 0)) == 2,
		"the sector walks both edges of the tested front (got %d)"
			% int(sector.get("edge_count", 0)))
	_expect(int(sector.get("active_count", 0)) == 1,
		"the sector counts only the engaged edge as active")
	var engagements: Array = sector.get("engagements", [])
	_expect(engagements.size() == 1, "the sector matches the engagement on its edge")
	_expect(int(sector.get("focus_cell", -1)) >= 0, "the sector carries a focus cell")
	_expect(not sector.has("advance") and is_equal_approx(float(engagements[0].progress), 0.5),
		"report individual engagement progress, never aggregate opposite attack directions")
	var sides: Array = sector.get("sides", [])
	_expect(sides.size() >= 1, "the sector aggregates visible armies by side")
	_expect(_manager.front_sector(_key_ab + 99999).is_empty(),
		"an unknown edge yields no sector")


## 与原生一致：一条物理边由「较小格 + 方向」持有。
func _edge_key(a: int, b: int) -> int:
	var low := mini(a, b)
	var high := maxi(a, b)
	var neighbors: PackedInt32Array = _map.neighbor_indices_packed()
	for dir in 6:
		var index := low * 6 + dir
		if index < neighbors.size() and int(neighbors[index]) == high:
			return index
	return -1


func _cell_world(cell: int) -> Vector2:
	var cell_obj = _map.cell_at(int(cell))
	return HexUtils.cube_to_world(cell_obj.q, cell_obj.r, HEX)


func _make_map() -> MapData:
	var map := MapData.new(WIDTH, HEIGHT)
	for row in range(HEIGHT):
		for col in range(WIDTH):
			var cube := HexUtils.offset_to_cube(col, row)
			var cell := HexCell.new(cube.x, cube.y)
			cell.landform = LF.PLAIN
			map.set_cell(cell)
	map.rebuild_soa_from_cells()
	if map.visible_arr.size() < WIDTH * HEIGHT:
		map.visible_arr.resize(WIDTH * HEIGHT)
	map.visible_arr.fill(1)
	return map


func _index_at(map: MapData, col: int, row: int) -> int:
	var cell := map.get_cell_by_cube(HexUtils.offset_to_cube(col, row))
	return int(cell.index) if cell != null else -1


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)
	push_error(message)


func _finish() -> void:
	print("=== military map pick test: %d failures ===" % _failures.size())
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(0 if _failures.is_empty() else 1)


class FrontProbe:
	var calls := 0
	var reply := {}

	func military_front_probe() -> Dictionary:
		calls += 1
		return reply


func _test_front_source() -> void:
	var model := MilitaryViewModel.new()
	var probe := FrontProbe.new()
	var snap := {}
	var data := {"military": {"snapshot": snap, "player_controller": probe}}
	probe.reply = {"ok": true, "keys": PackedInt32Array([_key_ab]), "progress": PackedByteArray([128])}
	model.configure(data)
	var rows := model.front_rows()
	_expect(rows.size() == 1 and probe.calls == 1, "missing keys query the published front")
	_expect(snap.is_empty(), "projection never mutates the source frame")
	snap["front_edge_keys"] = PackedInt32Array()
	model.configure(data)
	_expect(model.front_rows().is_empty() and model._front_queried and probe.calls == 1,
		"explicit empty front is peace, not a request to probe")
	snap.merge({"front_edge_keys": PackedInt32Array([_key_ab, _key_bc]),
		"front_edge_wars": PackedInt32Array([7, 9])}, true)
	model.configure(data)
	var selected := model.front_rows(9)
	_expect(selected.size() == 1 and selected[0].edge_key == _key_bc and model.front_rows(8).is_empty(),
		"two wars in the same zone are filtered before grouping")
	snap["front_edge_wars"] = PackedInt32Array([9, 9])
	snap["front_edge_ids"] = PackedInt64Array([33, 34])
	_expect(model.front_rows(9).size() == 2, "two disconnected fronts in one zone stay distinct")
	snap["front_edge_ids"] = PackedInt64Array([33, 33])
	_expect(model.front_rows(9).size() == 1 and model.front_rows(9)[0].edges == 2, "same front across multiple edges")
	snap["front_edge_ids"] = PackedInt64Array([33])
	_expect(model.front_rows().is_empty() and not model._front_queried, "misaligned front ids refused")
	snap.erase("front_edge_ids")
	snap["front_edge_wars"] = PackedInt32Array([9])
	_expect(model.front_rows().is_empty() and not model._front_queried, "misaligned war ids are refused")
	snap.clear()
	probe.reply["ok"] = false
	model.configure(data)
	_expect(model.front_rows().is_empty() and not model._front_queried, "failed probe is not peace")
	snap["front_edge_keys"] = "corrupt"
	model.configure(data)
	_expect(model.front_rows().is_empty() and not model._front_queried and probe.calls == 2,
		"malformed snapshot is not silently replaced by another frame")


	snap.clear()
	snap.merge({"published_day": 8, "published_revision": 4})
	probe.reply.merge({"ok": true, "published_day": 9, "published_revision": 4}, true)
	model.configure(data)
	_expect(model.front_rows().is_empty() and not model._front_queried, "future map probe is not today's front")


func _test_progress_only_update(ext: FakeExt) -> void:
	var topology: int = _manager._feed.front_snapshot_revision
	ext.snapshot.front_edge_ids = PackedInt64Array([33, 34])
	ext.snapshot.front_edge_wars = PackedInt32Array([9, 10])
	ext.snapshot.front_side_a = PackedInt32Array([1, 2])
	ext.snapshot.front_side_b = PackedInt32Array([4, 1])
	ext.snapshot.revision = 2
	ext.snapshot.published_day = 8
	ext.snapshot.published_revision = 4
	ext.snapshot.front_progress = PackedByteArray([192, 255])
	ext.snapshot.engagements.progress_q16 = PackedInt32Array([49152])
	ext.snapshot.engagements.attacker_slot = PackedInt32Array([1])
	_manager._poll()
	_expect(_manager._feed.front_snapshot_revision == topology, "progress leaves geometry index intact")
	_expect(_manager._feed.front_edge_progress[0] == 192 and _manager.front_layer._progress[0] == 192,
		"progress reaches feed and ribbon without a border change")
	var sector: Dictionary = _manager.front_sector(_key_ab)
	var model := MilitaryViewModel.new()
	model.configure({})
	_expect(sector.front_id == 33 and sector.war_id == 9 and sector.edge_count == 1
		and sector.owners == PackedInt32Array([1, 4]), "explicit controllers override sovereignty and isolate other wars")
	_expect(_manager.front_layer._side_a[0] == 1 and _manager.front_layer._side_b[0] == 4,
		"ribbon uses the actual attacker on unchanged geometry")
	_expect(sector.get("published_day") == 8 and sector.get("published_revision") == 4,
		"map sector carries the publication identity, not the selection revision")
	model.configure({"military": {"snapshot": {"published_day": 9, "published_revision": 4}}})
	_expect(model.front_dossier(sector).is_empty(), "a stale sector cannot enter a new dossier")
	model.configure({"military": {"snapshot": {"published_day": 8, "published_revision": 4}}})
	var report := model.front_dossier(sector)
	_expect(not String(report.front.footnote).contains("推进"), "enemy attack is not friendly advance")
	ext.snapshot.revision = 3
	ext.snapshot.front_progress = PackedByteArray([255, 255])
	ext.snapshot.engagements = {}
	_manager._poll()
	_expect(_manager.front_sector(_key_ab).active_count == 0, "ending combat clears stationary front")


class RouteHost:
	const COUNTRY_DIRTY_MILITARY := 8
	var _country_panel: Object
	var _player_controller: Object
	var _country_view_model: Object
	var _right_panel: Object
	var _military_workspace: Object
	var opened := ""
	var mask := 0
	var sector := {"front_id": 32, "war_id": 7}
	var model: Dictionary

	func military_front_sector(_edge): return sector
	func get_player_country_handle(): return 0x100000000
	func invalidate_cache(value): mask = value
	func build(_section): return model
	func open_country_section(section): opened = section
	func is_panel_open(): return false
	func _military_dossier_payload(_kind, _id, _cell): return {}


func _test_command_route() -> void:
	var routes = preload("res://scripts/ui/game_ui/selected_cell_routes.gd")
	var fixture = preload("res://tests/military/military_fixture_base.gd")
	var host := RouteHost.new()
	host._country_panel = host
	host._right_panel = host
	host._player_controller = host
	host._country_view_model = host
	host.model = fixture.session_model(fixture.FixtureSession.new())
	var workspace = preload("res://scenes/ui/military_workspace.tscn").instantiate()
	root.add_child(workspace)
	host._military_workspace = workspace
	var page = workspace._situation
	_expect(routes.open_military_dossier(host, "front", 0) and host.opened == "military"
		and host.mask == 8 and workspace.current_chapter() == "situation" and page.selected() == [7, 32],
		"edge zero opens the second persistent front, not the first or a dossier")
	_expect(routes.open_military_dossier(host, "corps", 101) and workspace.current_chapter() == "corps"
		and workspace._corps_page._selected == 101, "map corps opens its sheet")
	workspace._corps_page._front.pressed.emit()
	_expect(workspace.current_chapter() == "situation" and page.selected() == [7, 31], "a posted corps leads to its own front")
	_expect(routes.open_military_dossier(host, "supply_front", 0) and page.selected() == [7, 32]
		and page._card._toggle.button_pressed, "logistics edge opens the report of the right front")
	_expect(routes.open_military_dossier(host, "supply_corps", 101) and page.selected() == [7, 31],
		"logistics corps goes to the report of its own front")
	host.opened = ""
	_expect(not routes.open_military_dossier(host, "corps", 404) and host.opened.is_empty(), "missing corps does not open a different one")
	host.sector.war_id = 8
	_expect(not routes.open_military_dossier(host, "supply_front", 0) and host.opened.is_empty(),
		"logistics rejects an unrelated war instead of opening a different supply report")
	_expect(not routes.open_military_dossier(host, "front", 0) and host.opened.is_empty(),
		"unrelated war cannot redirect to a similarly numbered front")
	host.sector.war_id = 7
	host.model.military.snapshot.country = 0x300000001
	_expect(not routes.open_military_dossier(host, "front", 0) and host.opened.is_empty(),
		"other country's frame cannot open commands")
	workspace.queue_free()
	host._country_panel = null
	host._right_panel = null
	host._player_controller = null
	host._country_view_model = null


func _test_recovered_map(ext: FakeExt) -> void:
	var frame := ext.snapshot
	frame.revision = 4
	frame.front_revision = 2
	frame.control_revision = 1
	frame.controller_cells = PackedInt32Array([_cell_a])
	frame.controller_slots = PackedInt32Array([3])
	_manager._poll()
	_expect(_manager.occupation_layer._occupier[_cell_a] == 3 and not _manager.front_sector(_key_ab).is_empty(),
		"precondition: visible occupation and cached edge")
	ext.snapshot = {"ok": false}
	_manager._poll()
	_expect(_manager.front_sector(_key_ab).is_empty(), "missing publication cannot be picked")
	frame.controller_cells = PackedInt32Array([_cell_b])
	frame.front_edges = PackedInt32Array([_key_bc])
	frame.front_progress = PackedByteArray([255])
	frame.front_edge_ids = PackedInt64Array([34])
	frame.front_edge_wars = PackedInt32Array([10])
	frame.front_side_a = PackedInt32Array([2])
	frame.front_side_b = PackedInt32Array([1])
	ext.snapshot = frame
	_manager._poll()
	_expect(_manager.occupation_layer._occupier[_cell_a] == -1 and _manager.occupation_layer._occupier[_cell_b] == 3,
		"restored occupation excludes previous frame's controller")
	_expect(_manager.front_sector(_key_ab).is_empty() and _manager.front_sector(_key_bc).get("front_id") == 34,
		"same-revision recovery drops the old edge index")


func _test_strategy(ext: FakeExt) -> void:
	var frame := _build_snapshot()
	frame.revision = 5
	frame.front_revision = 3
	frame.observer_slot = 0
	frame.front_edge_ids = PackedInt64Array([31, 32])
	frame.front_edge_wars = PackedInt32Array([7, 7])
	frame.front_side_a = PackedInt32Array([0, 0])
	frame.front_side_b = PackedInt32Array([1, 1])
	frame.corps_map = {"id": PackedInt64Array([4294967297]), "front": PackedInt64Array([31]),
		"heads": PackedInt64Array([120]), "target": PackedInt64Array([150]), "cell": PackedInt32Array([_cell_a]),
		"offsets": PackedInt32Array([0, 1]), "members": PackedInt64Array([101]), "activity": PackedInt32Array([3]),
		"organization_q16": PackedInt32Array([32768]), "supply_q16": PackedInt32Array([49152]),
		"name": PackedStringArray(["北方军团"])}
	frame.front_map = {"id": frame.front_edge_ids, "war": frame.front_edge_wars, "edge": frame.front_edges,
		"order": PackedInt32Array([1, 0]), "objective": PackedInt32Array([_cell_b, -1]),
		"heads": PackedInt64Array([120, 0]), "assigned": PackedInt32Array([1, 0]),
		"classes": 6, "need": PackedInt64Array([90,0,0,0,0,0,0,0,0,0,0,0]), "gap": PackedInt64Array([40,0,0,0,0,0,0,0,0,0,0,0])}
	frame.front_map.staff_alert = PackedInt32Array([0, 2])
	frame.front_map.supply_alert = PackedInt32Array([1, 0])
	frame.front_map.daily = PackedInt64Array([50,0,0,0,0,0,0,0,0,0,0,0])
	frame.front_map.fulfilled = PackedInt64Array([23,0,0,0,0,0,0,0,0,0,0,0])
	frame.front_map.focus_class = PackedInt32Array([0,-1])
	ext.snapshot = frame
	var layer = _manager.strategy_layer
	_expect(not layer.detailed and not _manager.layer_visibility().hidden, "default is ordinary map")
	_manager.set_layer_visibility(&"detailed", true)
	var original := root.canvas_transform
	var old_size := root.size
	root.size = Vector2i(1280, 720)
	var center := root.get_visible_rect().get_center()
	for mode in 3:
		var zoom: float = [0.25, 0.8, 1.8][mode]
		root.canvas_transform = Transform2D(0, Vector2.ONE * zoom, 0, center - _cell_world(_cell_a) * zoom)
		_manager.token_layer._lod_mode = mode
		_manager._poll()
		if "capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var path := ProjectSettings.globalize_path("res://../../tmp/military_ui").simplify_path()
			DirAccess.make_dir_recursive_absolute(path)
			var image := root.get_texture().get_image()
			_expect(image.save_png(path.path_join("strategy_%d.png" % mode)) == OK, "capture strategic zoom %d" % mode)
		var titles := ""
		var corps := 0
		for item in layer.labels:
			titles += item.title + item.detail
			if item.flag:
				_expect(item.detail == "" and item.rect.size.y <= 30 and "战线" not in item.title, "compact objective")
				var flag_world: Vector2 = root.canvas_transform.affine_inverse() * item.rect.get_center()
				var pole: Vector2 = root.canvas_transform.affine_inverse() * (item.anchor + Vector2(5, -14))
				_expect(_manager.pick_at_world(pole).get("edge") == frame.front_edges[0], "flag art opens its line")
				_expect(_manager.pick_at_world(flag_world).get("edge") == frame.front_edges[0], "flag opens its line")
			if item.pick.kind == "front":
				_expect(not item.detail.begins_with("0 人") and "120" not in item.detail, "no empty or duplicated strength")
			if item.pick.kind == "front" and not item.flag:
				var shortage: bool = item.pick.edge == frame.front_edges[0]
				_expect(item.get("supply_badge", -1) == (1 if shortage else 0),
					"partial supply has a crate; uncovered front does not, zoom %s" % zoom)
				var seal_world: Vector2 = root.canvas_transform.affine_inverse() * (item.rect.position + Vector2(23, 14))
				_expect(_manager.pick_at_world(seal_world).get("edge") == item.pick.edge, "badge is part of the existing front pick")
			if item.level:
				var width: float = UITokens.UI_FONT_BOLD.get_string_size(item.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
				_expect(width <= item.rect.size.x - 48, "severity badge must not clip the strategic order: " + item.title)
			for other in layer.labels:
				if not is_same(other, item):
					_expect(not item.rect.intersects(other.rect), "strategy labels avoid one another")
			if item.pick.kind == "corps":
				corps += 1
				var world: Vector2 = root.canvas_transform.affine_inverse() * item.rect.get_center()
				_expect(_manager.pick_at_world(world).get("id") == 4294967297, "label picks stable 64-bit corps at zoom %s" % zoom)
		_expect(layer.labels[0].level == 2 and layer.labels[1].level == 1,
			"severe line receives space before ordinary warnings and objective flags")
		_expect(corps == 1 and "口粮只到 46%" in titles and "口粮缺 40" not in titles and "无人驻守" in titles and "目标" in titles,
			"simultaneous nearby fronts keep their warning and landmark at zoom %s: %s" % [zoom, titles])
		_expect(("补给 75%" in titles) == (mode > 0) and ("组织度 50%" in titles) == (mode == 2), "zoom changes presentation only")
		_expect((_manager.token_layer._vis[0] == 0) == (mode == 0) and _manager._feed.army_visible[0] == 1,
			"distant marker replaces only its own token, not the published visibility")
		_expect(_manager.token_layer.single_heads.get(101) == 120 and not _manager.token_layer.single_heads.has(202),
			"only the sole member is represented by the corps strength")
		var layouts: int = layer.layouts
		_manager._poll()
		_expect(layer.layouts == layouts, "unchanged publication and camera reuse layout")
	var grouped := frame.duplicate(true)
	grouped.corps_map.heads[0] = 200
	grouped.corps_map.member_heads = PackedInt64Array([200])
	grouped.corps_map.member_tasks = PackedInt32Array([0])
	grouped.revision += 1
	ext.snapshot = grouped
	_manager._poll()
	var flags: Array = layer.labels.filter(func(item): return item.pick.kind == "corps")
	_expect(flags.size() == 1 and "200 / 150" in flags[0].detail
		and not layer.covered.has(101) and layer.covered_plates.has(101) and _manager.token_layer._vis[0] == 1,
		"near zoom keeps formation sprites visible while suppressing duplicate nameplate")
	grouped.corps_map.member_tasks[0] = 3
	grouped.armies.cell[0] = _cell_d
	grouped.corps_map.cell[0] = _cell_d
	grouped.revision += 1
	_manager._poll()
	flags = layer.labels.filter(func(item): return item.pick.kind == "corps")
	_expect(flags.size() == 1 and flags[0].pick.id == 4294967297 and flags[0].pick.cell == _cell_d
		and "侦查中" in flags[0].detail and "200 / 150" in flags[0].detail,
		"all scouts share the sole corps marker at its new position")
	for flag in flags:
		var button: Vector2 = flag.rect.position + Vector2(flag.rect.size.x - 25, 13)
		var action: Dictionary = _manager.pick_at_world(root.canvas_transform.affine_inverse() * button)
		_expect(action == flag.pick, "command button selects the displayed position")
		var pin: Vector2 = flag.anchor
		var world := root.canvas_transform.affine_inverse() * (pin + Vector2(10, 0))
		var hit: Dictionary = _manager.pick_at_world(world)
		_expect(hit.get("id") == 4294967297 and hit.get("cell") == flag.pick.cell,
			"the whole corps pin is clickable away from the paper label")
	_manager.set_layer_visibility(&"detailed", false)
	_expect(layer.labels.size() == 1 and layer.labels[0].has("compact"), "ordinary map draws one compact button")
	_expect(not layer.covered.has(101) and layer.covered_plates.has(101) and _manager.token_layer._vis[0] == 1,
		"compact near zoom keeps friendly formation sprites visible and suppresses duplicate nameplate")
	var plates_script := preload("res://scripts/rendering/military_token_nameplate.gd")
	var near_plates := plates_script._layout_plates(_manager.token_layer, root.canvas_transform, root.get_visible_rect())
	_expect(near_plates.all(func(plate): return int(plate.slot) != 0),
		"compact near zoom hides friendly nameplate while leaving foreign nameplates")
	_manager.token_layer._lod_mode = MilitaryArmyTokenLayer.LOD_REPRESENTATIVE
	_manager._poll()
	_expect(layer.covered.has(101) and not layer.covered_plates.has(101) and _manager.token_layer._vis[0] == 0,
		"compact mid zoom still hides paper token under the command badge")
	_manager.token_layer._lod_mode = MilitaryArmyTokenLayer.LOD_FORMATION
	_manager._poll()
	for item in layer.labels:
		var point: Vector2 = item.command_pin
		_expect(_manager.pick_at_world(root.canvas_transform.affine_inverse() * point) == item.pick, "compact pin keeps corps and cell")
		layer.markers.hover(layer, point, 0.1)
		_expect(not layer.markers.card_visible, "brief hover does not open a card")
		layer.markers.hover(layer, point, 0.11)
		_expect(layer.markers.card_visible, "settled hover opens the card")
		layer.markers.hover(layer, Vector2.INF, 0.0)
		_expect(not layer.markers.card_visible, "leaving the pin closes the card")
	grouped.corps_map.routes = {101: PackedInt32Array([_cell_b])}
	grouped.corps_map.scouting_areas = {101: PackedInt32Array([_cell_d, _cell_b])}
	grouped.corps_map.scouting_targets = {101: _cell_b}
	grouped.revision += 1
	_manager._poll()
	_expect(layer.markers.paths.is_empty() and layer.markers.area.is_empty(), "ordinary map keeps unselected orders hidden")
	_manager.select_corps(4294967297)
	_expect(layer.markers.paths.size() == 2 and layer.markers.area.size() == 2 and layer.markers.targets.size() == 1,
		"selection exposes route, scout area and target")
	_expect(layer.labels.all(func(item): return item.focus), "one highlighted corps")
	_manager.select_corps(0)
	_expect(layer.markers.paths.is_empty() and layer.markers.area.is_empty(), "clearing selection removes mission overlays")
	var previous_lod: int = layer.lod
	layer.lod = 0
	layer.labels.clear()
	for id in [23, 24]:
		layer.markers.place(layer, center, {"kind": "corps", "id": id, "cell": _cell_a, "scout": false}, 0, 2, "待命")
	_expect(layer.labels.size() == 1 and layer.labels[0].stack.size() == 2, "distant adjacent corps share a marker")
	layer.lod = previous_lod
	layer._stamp.clear()
	_manager._poll()
	_manager.set_layer_visibility(&"hidden", true)
	_expect(not layer.visible and _manager.pick_at_world(_manager.army_anchor_world(101)).is_empty(), "hidden markers do not consume clicks")
	_manager.set_layer_visibility(&"hidden", false)
	_manager.set_layer_visibility(&"detailed", true)
	frame.revision = grouped.revision + 1
	ext.snapshot = frame
	_manager._poll()
	_manager.set_layer_visibility(&"armies", false)
	_expect(_manager.token_layer.single_heads.is_empty(), "hiding corps releases number plates immediately")
	_expect("120 人" in layer.labels[1].detail, "front keeps strength without the corps layer")
	_manager.set_layer_visibility(&"armies", true)
	var previous: Dictionary = _manager.layer_visibility()
	_manager.set_layer_visibility(&"logistics", true)
	var info := ""
	var picks := []
	for item in layer.labels:
		info += item.title + item.detail
		if item.pick.kind == "supply_front":
			_expect(item.get("supply_badge", -1) == (1 if item.pick.edge == frame.front_edges[0] else 0),
				"logistics preserves alert type independently of sorted row order")
		if item.pick.kind in ["supply_front", "supply_corps"]:
			picks.append(item.pick.kind)
			var world: Vector2 = root.canvas_transform.affine_inverse() * item.rect.get_center()
			_expect(_manager.pick_at_world(world).kind == item.pick.kind, "logistics label has a dedicated pick route")
	_expect(picks.count("supply_front") == 2 and picks.count("supply_corps") == 1,
		"every front and corps reports its own supply")
	_expect("46%" in info and "0.023/0.05" in info and not "目标" in info,
		"logistics shows actual daily use rather than purchasing gap: " + info)
	if "capture" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_expect(image.save_png(ProjectSettings.globalize_path("res://../../tmp/military_ui/logistics.png").simplify_path()) == OK, "capture logistics")
	_manager.set_layer_visibility(&"logistics", false)
	_expect(previous == _manager.layer_visibility(), "closing logistics restores layer choices")
	_manager.select_corps(4294967297)
	_expect(layer._anchors.size() == 1 and layer._ribbon.size() == 1, "selection marks distribution and assigned line")
	_manager.set_layers_enabled(false)
	_expect(not layer.visible and _manager.pick_at_world(_cell_world(_cell_a)).is_empty(), "hidden markers cannot steal clicks")
	_manager.set_layers_enabled(true)
	_test_map_density(layer, frame, ext, center)
	frame.revision = 6
	frame.corps_map.offsets[1] = 2
	_manager._poll()
	_expect(layer.labels.is_empty() and not layer.selected, "bad CSR cannot retain selections or markers")
	frame.revision = 7
	frame.corps_map.offsets[1] = 1
	frame.observer_slot = 1
	_manager._poll()
	_expect(layer.labels.is_empty() and _manager._feed.corps_map.is_empty(), "foreign command columns never enter the layout")
	frame.revision = 8
	frame.observer_slot = 0
	var handles := PackedInt64Array()
	var owners := PackedInt32Array()
	var cells := PackedInt32Array()
	for i in 2048:
		handles.append(5000 + i)
		owners.append(1)
		cells.append(_cell_d)
	handles.append(101)
	owners.append(0)
	cells.append(_cell_a)
	frame.armies = {"handle": handles, "owner_slot": owners, "cell": cells}
	_manager._poll()
	_expect(_manager._feed.army_count == 2048 and layer._groups.get("id") == frame.corps_map.id,
		"paper token cap must not remove the observer's strategic corps or fronts")
	_manager.set_layer_visibility(&"logistics", true)
	frame.revision = 9
	var fulfilled: PackedInt64Array = frame.front_map.fulfilled
	frame.front_map.fulfilled = PackedInt64Array([1])
	_manager._poll()
	_expect(layer.labels.is_empty(),
		"truncated daily use invalidates all logistics markers")
	frame.revision = 10
	frame.front_map.fulfilled = fulfilled
	frame.front_map.focus_class[0] = 6
	_manager._poll()
	_expect(layer.labels.is_empty(), "unknown class cannot index into a neighboring front's daily use")
	_manager.set_layer_visibility(&"logistics", false)
	var recovered := ""
	for label in layer.labels:
		recovered += label.detail
	_expect("人" in recovered and not "只到" in recovered,
		"broken logistics hides its numbers, not the valid command columns")
	frame.revision = 11
	frame.front_map.staff_alert[0] = 3
	_manager._poll()
	_expect(layer.labels.is_empty(), "unknown severity cannot silently look healthy")
	root.canvas_transform = original
	root.size = old_size


func _test_map_density(layer, frame: Dictionary, ext: FakeExt, center: Vector2) -> void:
	var camera := root.canvas_transform
	var edge_offset: Vector2 = _manager.front_edge_anchor_world(frame.front_edges[0]) - _cell_world(_cell_a)
	# Make the viewport narrower than one world, otherwise the nearest
	# wrapped copy correctly remains visible when panning past the edge.
	var scale_x := maxf(1.8, center.x * 2.5 / maxf(_manager._wrap, 1.0)) if _manager._wrap > 0 else 1.8
	root.canvas_transform = Transform2D(0, Vector2.ONE * scale_x, 0, Vector2(-2, center.y) - _cell_world(_cell_a) * scale_x)
	_manager._poll()
	_expect(edge_offset.x > 0 and layer.single_heads.is_empty() and "120 人" in layer.labels[1].detail,
		"offscreen corps cannot remove the visible front strength")
	root.canvas_transform = camera
	var test := frame.duplicate(true)
	test.revision = 51
	test.front_map.objective[1] = _cell_a
	test.front_map.heads[0] = 200
	test.front_map.assigned[0] = 2
	test.armies.owner_slot[1] = 0
	test.armies.cell[1] = _cell_a
	var g: Dictionary = test.corps_map
	for key in ["id", "front", "heads", "target", "cell", "activity", "organization_q16", "supply_q16", "name"]:
		g[key].append(g[key][0])
	g.name[1] = "南方军团"
	g.id[1] += 1
	g.heads[1] = 80
	g.offsets.append(2)
	g.members.append(202)
	ext.snapshot = test
	var initial := root.canvas_transform
	for zoom in [0.25, 0.8, 1.8]:
		_manager.token_layer._lod_mode = [0.25, 0.8, 1.8].find(zoom)
		for point in [center, Vector2(6, center.y), Vector2(center.x, 9)]:
			root.canvas_transform = Transform2D(0, Vector2.ONE * zoom, 0, point - _cell_world(_cell_a) * zoom)
			_manager._poll()
			_expect(layer.labels.size() >= 2 and layer.labels[0].level == 2 and layer.labels[1].level == 1,
				"flags and selection cannot displace either urgent line")
			_expect("200 人" in layer.labels[1].detail, "multi-corps line retains total")
			for item in layer.labels:
				_expect(layer._view.encloses(item.rect), "edge markers stay inside screen")
				for other in layer.labels:
					if not is_same(item, other):
						_expect(not item.rect.intersects(other.rect), "crowded labels do not overlap")
	root.canvas_transform = initial
	test.revision += 1
	g.members = PackedInt64Array([101, 202])
	g.offsets = PackedInt32Array([0, 2, 2])
	g.cell[1] = -1
	g.heads = PackedInt64Array([200, 0])
	_manager._poll()
	_expect(not layer._groups.is_empty() and layer.single_heads.is_empty(), "two members retain individual strength")
	ext.snapshot = frame
