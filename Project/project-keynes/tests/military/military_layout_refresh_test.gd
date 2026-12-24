extends SceneTree

## M5-W06 复现：旧 place 在 3832×2152 视口、140×46 标签时每次回退遍历
## 23×30 格；sync 按 revision 重排；_layout_plates 每次绘制都重新量字和占位。
## 计数和旧布局对照不依赖机器速度，不以墙钟时间作为断言。
const Layout := preload("res://scripts/rendering/military_marker_layout.gd")
const Plates := preload("res://scripts/rendering/military_token_nameplate.gd")
const VIEW := Rect2(4, 4, 3832, 2152)
const SIZE := Vector2(140, 46)
var _errors := 0
var _map = self
var token_layer = self
var _lod_mode := 1
var _layer_visibility := {"route": true, "area": true}
var _wrap := 0.0
var _feed: Dictionary


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, why: String) -> void:
	if not ok:
		_errors += 1
		push_error(why)


func _run() -> void:
	_test_fallback()
	_test_strategy()
	_test_plates()
	print("military layout refresh failures: ", _errors)
	quit(1 if _errors else 0)


# Frozen row-major oracle: ties belong to the topmost, then leftmost slot.
func _reference(view: Rect2, labels: Array[Dictionary], pos: Vector2) -> Rect2:
	var first := (view.position + Vector2(9, 9)).ceil()
	var last := (view.end - Vector2(11, 12) - SIZE).floor()
	var distance := INF
	var best := Rect2()
	for y in range(int(first.y), int(last.y) + 1, 70):
		for x in range(int(first.x), int(last.x) + 1, 163):
			var rect := Rect2(Vector2(x, y), SIZE)
			var d := pos.distance_squared_to(rect.get_center())
			if d < distance and Layout._free(Layout.paper(rect), view, labels):
				distance = d
				best = rect
	return best


func _test_fallback() -> void:
	var total_visited := 0
	for pos in [VIEW.get_center(), Vector2(9, 10), Vector2(3830, 2150), Vector2(1794.5, 1016)]:
		var labels: Array[Dictionary] = [{"bounds": Rect2(pos - Vector2(195, 215), Vector2(390, 430)), "flag": false}]
		for i in 12:
			var expected := _reference(VIEW, labels, pos)
			var stats := {}
			var hit := Layout.place(VIEW, labels, pos, SIZE, 18, false, false, true, stats)
			_check(hit.get("rect", Rect2()) == expected and expected.has_area(), "nearest grid result changed at %s / %d" % [pos, i])
			_check(stats.get("visited", 0) > 0 and stats.get("visited", 690) < 160, "fallback must prune distant slots: %s" % stats)
			total_visited += stats.visited
			labels.append({"bounds": Layout.paper(expected), "flag": false})
	print("4K marker fallback: visited=", total_visited, " exhaustive=", 48 * 23 * 30)
	var blocked: Array[Dictionary] = [{"bounds": Rect2(0, 0, 340, 150), "flag": false}]
	_check(Layout.place(Rect2(0, 0, 340, 150), blocked, Vector2(12, 12), SIZE, 18, false, true, true).is_empty(),
		"no room must never produce a phantom pick")
	var exhausted := {}
	var saturated_stats := {}
	var small := Rect2(0, 0, 340, 150)
	Layout.place(small, blocked, Vector2(12, 12), SIZE, 18, false, false, true, saturated_stats, exhausted)
	_check(saturated_stats.get("visited", 0) == 4, "first miss must prove that all four slots are occupied")
	var repeat := Layout.place(small, blocked, Vector2(250, 50), SIZE, 18, false, false, true, saturated_stats, exhausted)
	_check(repeat.is_empty() and saturated_stats.get("visited", -1) == 0, "do not rescan a saturated grid")
	# Releasing the reservation starts a new layout; previously impossible slots are valid again.
	exhausted.clear()
	blocked.clear()
	_check(not Layout.place(small, blocked, Vector2(12, 12), SIZE, 18, false, false, true, saturated_stats, exhausted).is_empty(),
		"negative cache cannot outlive its reservations")


func front_edge_anchor_world(_edge: int) -> Vector2:
	return root.get_visible_rect().get_center()


func _test_strategy() -> void:
	var old_size := root.size
	root.size = Vector2i(1280, 720)
	var layer = load("res://scripts/rendering/military_strategy_layer.gd").new()
	root.add_child(layer)
	layer.detailed = true
	var g := {"name": PackedStringArray(), "offsets": PackedInt32Array([0])}
	for key in ["id", "members", "front", "target", "heads"]:
		g[key] = PackedInt64Array()
	for key in ["cell", "activity", "organization_q16", "supply_q16"]:
		g[key] = PackedInt32Array()
	var goods := PackedInt64Array()
	goods.resize(6)
	var f := {"id": PackedInt64Array([31]), "heads": PackedInt64Array([0]), "need": goods,
		"gap": goods, "classes": 6, "objective": PackedInt32Array([-1]), "staff_alert": PackedInt32Array([2])}
	for key in ["war", "edge", "order", "assigned", "supply_alert"]:
		f[key] = PackedInt32Array([0])
	_feed = {"ok": true, "player_slot": 0, "revision": 1, "strategy_cells": {}, "corps_map": g,
		"front_map": f, "front_ids": f.id, "front_edge_key": f.edge, "front_wars": PackedInt32Array([0])}
	layer.sync(self, true, true, false)
	var saved: Array = layer.labels
	_check(saved.size() == 1 and saved[0].level == 2, "fixture must publish a serious front")
	for i in 8:
		_feed = _feed.duplicate(true)
		_feed.revision += 1
		layer.sync(self, true, true, false)
	_check(layer.layouts == 1 and is_same(saved, layer.labels), "unchanged publication content must reuse hit boxes")
	_feed.front_map.order[0] = 1
	_feed.revision += 1
	layer.sync(self, true, true, false)
	_check(layer.layouts == 2 and layer.labels.size() == 1 and "有限推进" in layer.labels[0].title, "in-place column edit invalidates")
	if not layer.labels.is_empty():
		var point: Vector2 = layer.labels[0].rect.get_center()
		_check(layer.pick_at(point).get("edge") == 0, "edge zero stays pickable")
		_feed.front_wars[0] = 99
		_feed.revision += 1
		layer.sync(self, true, true, false)
		_check(layer.labels.is_empty() and layer.pick_at(point).is_empty(), "identity mismatch must invalidate picks")
		_feed.front_wars[0] = 0
		_feed.revision += 1
		layer.sync(self, true, true, false)
		_check(layer.labels.size() == 1, "valid frame recovers")
	var count: int = layer.layouts
	_lod_mode = 2
	layer.sync(self, true, true, false)
	_check(layer.layouts == count + 1, "LOD invalidates unchanged publication")
	layer.position += Vector2(30, 0)
	layer.sync(self, true, true, false)
	_check(layer.layouts == count + 2, "camera transform invalidates unchanged publication")
	layer.sync(self, true, false, false)
	_check(layer.labels.is_empty(), "hiding fronts invalidates hit boxes")
	layer.sync(self, true, true, false)
	_check(layer.labels.size() == 1, "showing fronts restores markers")
	_feed.ok = false
	layer.sync(self, true, true, false)
	_check(layer.labels.is_empty(), "invalid feed must release all markers")
	_feed.ok = true
	layer.sync(self, true, true, false)
	_check(layer.labels.size() == 1, "same revision must recover after failed publication")
	layer.free()
	root.size = old_size


func _test_plates() -> void:
	var layer := MilitaryArmyTokenLayer.new()
	layer._lod_mode = MilitaryArmyTokenLayer.LOD_REPRESENTATIVE
	layer._army_count = 1
	layer._vis = PackedByteArray([1])
	layer._ax = PackedFloat32Array([300])
	layer._ay = PackedFloat32Array([220])
	layer._handle = PackedInt64Array([4294967297])
	layer._heads = PackedInt64Array([120])
	layer._cell = PackedInt32Array([5])
	layer._slot = PackedInt32Array([0])
	layer._flags = PackedInt32Array([0])
	layer._state.klass = PackedByteArray([0])
	var camera := Transform2D.IDENTITY
	var first := Plates._layout_plates(layer, camera, VIEW)
	_check(first.size() == 1 and is_same(first, Plates._layout_plates(layer, camera, VIEW)), "same draw inputs reuse plate layout")
	layer._ax[0] += 30
	var moved := Plates._layout_plates(layer, camera, VIEW)
	_check(moved.size() == 1 and first.size() == 1 and moved[0].rect.position.x == first[0].rect.position.x + 30, "moving anchor invalidates")
	layer.single_heads[4294967297] = 120
	_check(Plates._layout_plates(layer, camera, VIEW).is_empty(), "single-member suppression invalidates")
	layer.single_heads.clear()
	layer.covered_plates[4294967297] = true
	_check(Plates._layout_plates(layer, camera, VIEW).is_empty(), "covered_plates suppresses duplicate nameplate while keeping token visible")
	layer.covered_plates.clear()
	layer.single_heads[4294967297] = 120
	layer._flags[0] = 2
	var alert := Plates._layout_plates(layer, camera, VIEW)
	_check(alert.size() == 1 and alert[0].label == "" and alert[0].chips.size() == 1, "alert chip survives suppression")
	layer.strategy_labels.append({"bounds": VIEW, "flag": false})
	_check(Plates._layout_plates(layer, camera, VIEW).is_empty(), "strategy reservations invalidate")
	layer.strategy_labels[0].bounds = Rect2(50, 50, 20, 20)
	_check(Plates._layout_plates(layer, camera, VIEW).size() == 1, "mutated reservations invalidate")
	camera.origin.x = -1000
	_check(Plates._layout_plates(layer, camera, VIEW).is_empty(), "camera pan invalidates")
	camera.origin = Vector2(300, 240)
	layer._lod_mode = MilitaryArmyTokenLayer.LOD_AGGREGATE
	layer._map = self
	layer._build_aggregate()
	var far := Plates._layout_plates(layer, camera, VIEW)
	_check(far.size() == 1 and far[0].label == "120" and is_same(far, Plates._layout_plates(layer, camera, VIEW)),
		"aggregate layout reuses its own positions, not single-member suppression")
	layer._state.agg_heads[0] = 175
	var changed := Plates._layout_plates(layer, camera, VIEW)
	_check(changed.size() == 1 and changed[0].label == "175", "aggregate count change invalidates")
	layer.free()


func cell_at(_index: int) -> Dictionary:
	return {"q": 0, "r": 0}
