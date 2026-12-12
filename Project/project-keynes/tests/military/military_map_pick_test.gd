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


func _test_progress_only_update(ext: FakeExt) -> void:
	var topology: int = _manager._feed.front_snapshot_revision
	ext.snapshot.front_edge_ids = PackedInt64Array([33, 34])
	ext.snapshot.front_edge_wars = PackedInt32Array([9, 10])
	ext.snapshot.front_side_a = PackedInt32Array([1, 2])
	ext.snapshot.front_side_b = PackedInt32Array([4, 1])
	ext.snapshot.revision = 2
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
	var fixture = preload("res://tests/military/military_workspace_screenshot.gd")
	var host := RouteHost.new()
	host._country_panel = host
	host._right_panel = host
	host._player_controller = host
	host._country_view_model = host
	host.model = fixture.session_model(fixture.FixtureSession.new())
	var workspace = preload("res://scenes/ui/military_workspace.tscn").instantiate()
	root.add_child(workspace)
	host._military_workspace = workspace
	_expect(routes.open_military_dossier(host, "front", 0) and host.opened == "military"
		and host.mask == 8 and workspace.current_chapter() == "war" and workspace._selected_war == 7
		and workspace._front_command._id(workspace._front_command._front) == 32,
		"edge zero opens the second persistent command line, not the first or a dossier")
	host.opened = ""
	host.sector.war_id = 8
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
