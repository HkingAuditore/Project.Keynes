extends SceneTree

const Plates := preload("res://scripts/rendering/military_token_nameplate.gd")
const VIEW := Rect2(0, 0, 800, 480)
const CENTER := Vector2(400, 240)
const MEMBER := 4294967297
var _errors := 0


class Cells:
	func cell_at(cell: int) -> Dictionary:
		return {"q": cell, "r": 0}


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_errors += 1
		push_error(message)


func _fixture(count: int) -> MilitaryArmyTokenLayer:
	var layer := MilitaryArmyTokenLayer.new()
	layer._map = Cells.new()
	layer._army_count = count
	for i in count:
		layer._handle.append(MEMBER + i)
		layer._heads.append(120)
		layer._vis.append(1)
		layer._ax.append(0)
		layer._ay.append(0)
		layer._cell.append(0)
		layer._formed_count.append(0)
		layer._slot.append(0)
		layer._state.klass.append(0)
		layer._flags.append(0)
	return layer


func _layout(layer: MilitaryArmyTokenLayer) -> Array[Dictionary]:
	var camera := Transform2D(0, Vector2.ONE * layer._camera_zoom, 0, CENTER)
	var plates := Plates._layout_plates(layer, camera, VIEW)
	var boxes: Array[Rect2] = []
	for marker in layer.strategy_labels:
		boxes.append(marker.bounds)
		if marker.flag:
			boxes.append(marker.pole)
	for plate in plates:
		var rect: Rect2 = plate.rect
		var box := rect.grow_individual(1, 1, 1.5, 2)
		_check(VIEW.encloses(box), "plate shadow must fit in viewport")
		for other in boxes:
			_check(not box.grow(3).intersects(other), "plates avoid paper, poles and other plates")
		boxes.append(box)
	return plates


func _run() -> void:
	for mode in [MilitaryArmyTokenLayer.LOD_REPRESENTATIVE, MilitaryArmyTokenLayer.LOD_FORMATION]:
		_test_individual(mode)
	_test_aggregate()
	_test_budget()
	print("military nameplate layout failures: ", _errors)
	quit(1 if _errors else 0)


func _test_individual(mode: int) -> void:
	var layer := _fixture(3)
	layer._lod_mode = mode
	layer._camera_zoom = 0.8 if mode == MilitaryArmyTokenLayer.LOD_REPRESENTATIVE else 1.8
	layer.single_heads[MEMBER] = 120
	layer._vis[2] = 0
	layer._flags[2] = 18
	var plates := _layout(layer)
	_check(plates.size() == 1 and plates[0].label == "120" and plates[0].chips.is_empty(),
		"only the unrelated same-cell army keeps its number; hidden alerts stay hidden")
	layer._flags[0] = 18
	plates = _layout(layer)
	_check(plates.size() == 2 and plates[0].label == "" and plates[0].chips.size() == 2
		and plates[0].chips[1].text == "缺粮" and plates[1].label == "120", "keep alert chips without duplicate strength")
	layer.single_heads.clear()
	layer._flags[0] = 0
	layer._flags[1] = 2
	layer.strategy_labels.append({"flag": true, "bounds": Rect2(300, 257, 200, 68), "pole": Rect2(397, 200, 19, 21)})
	plates = _layout(layer)
	_check(not plates.is_empty() and plates[0].chips.size() == 1 and plates[0].label == "120"
		and plates[0].rect.get_center().y == CENTER.y,
		"a later shortage gets first choice when both vertical slots are blocked")
	_check(_layout(layer) == plates, "layout is repeatable and does not leak reservations")
	layer.strategy_labels.clear()
	layer._flags[1] = 0
	layer._cell[1] = 1
	layer._selected_cell = 1
	plates = _layout(layer)
	_check(plates.size() == 2 and plates[0].selected, "selection wins among ordinary plates")
	layer.free()


func _test_aggregate() -> void:
	var layer := _fixture(3)
	layer._lod_mode = MilitaryArmyTokenLayer.LOD_AGGREGATE
	layer._camera_zoom = 0.25
	layer.covered[MEMBER] = true
	layer.single_heads[MEMBER] = 120
	layer._cell[2] = 1
	layer._flags[2] = 2
	var feed := {"army_handle": layer._handle, "army_visible": PackedByteArray([1, 1, 1])}
	for i in layer._army_count:
		layer._vis[i] = layer.token_visibility(feed, i)
	layer._build_aggregate()
	var plates := _layout(layer)
	_check(plates.size() == 2 and plates[0].chips.size() == 1 and plates[0].label == "120"
		and plates[1].label == "120", "nearby aggregates avoid each other and exclude only the covered member")
	_check(feed.army_visible[0] == 1, "coverage never mutates published visibility")
	layer.free()


func _test_budget() -> void:
	var last := Plates.MAX_DRAWN_NAMEPLATES + 2
	var layer := _fixture(last + 1)
	layer._lod_mode = MilitaryArmyTokenLayer.LOD_REPRESENTATIVE
	layer._heads[last] = 777
	layer._ax[last] = 260
	layer.strategy_labels.append({"flag": false, "bounds": Rect2(250, 100, 300, 280)})
	var plates := _layout(layer)
	_check(plates.size() == 1 and plates[0].label == "777", "rejected rows do not spend the drawn budget")
	layer._ax[last] = NAN
	_check(_layout(layer).is_empty(), "invalid anchors never reserve space")
	layer.free()
