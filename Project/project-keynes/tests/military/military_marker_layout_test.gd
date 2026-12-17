extends SceneTree

## Screen geometry and picking without native simulation or a running campaign.
var _errors := 0
var _map = self
var token_layer = self


func cell_count() -> int:
	return 10


func _cell_world(_cell_id: int, _reference: float) -> Vector2:
	return Vector2(320, 180)


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		_errors += 1
		push_error(message)


func _run() -> void:
	var layer = load("res://scripts/rendering/military_strategy_layer.gd").new()
	root.add_child(layer)
	layer._view = Rect2(4, 4, 1272, 712)
	for mode in 3:
		var zoom: float = [0.25, 0.8, 1.8][mode]
		var center := Vector2(640, 360)
		var camera := Transform2D(0, Vector2.ONE * zoom, 0, center - Vector2(320, 180) * zoom)
		for point in [center, Vector2(6, 9), Vector2(1274, 711)]:
			layer.reset()
			layer.lod = mode
			layer._transform = camera
			for i in 5:
				layer._place(point, "战线 #%d" % i, "口粮断供", {"kind": "front", "edge": i}, false, true, false, 2)
			layer._place(point, "北方军团", "120 人", {"kind": "corps", "id": 4294967297}, true, false)
			_check(layer.labels.size() == 6, "dense severe lines and selected corps remain accessible")
			_check_layout(layer, camera)
		layer.reset()
		layer._fronts = {"id": [11, 12, 13], "edge": [0, 6, 12], "objective": [3, 3, 4]}
		layer._line_order = PackedInt32Array([0, 1, 2])
		layer._finish_lines(self, 12)
		_check(layer.labels.size() == 2, "merge shared objectives but not distinct nearby cells")
		var objectives := {}
		for item in layer.labels:
			_check(item.flag and item.title == "战略目标", "objectives use the shared map caption")
			objectives[item.pick.edge] = item.focus
		_check(objectives == {6: true, 12: false}, "chosen front owns shared objective")
		_check_layout(layer, camera)
		layer.reset()
		_check(layer.pick_at(Vector2(320, 180)).is_empty(), "reset removes all hit targets")
	layer.free()
	print("military marker layout failures: ", _errors)
	quit(1 if _errors else 0)


func _check_layout(layer, camera: Transform2D) -> void:
	var occupied: Array[Rect2] = []
	for item in layer.labels:
		var rect: Rect2 = item.rect
		var paper := rect.grow(9).merge(Rect2(rect.position + Vector2(2, 3), rect.size).grow(9))
		var world := camera.affine_inverse() * rect.get_center()
		_check(layer.pick_at(world) == item.pick, "visible paper picks its own stable identity")
		occupied.append(paper)
		if item.flag:
			var pole := Rect2(item.anchor - Vector2(3, 21), Vector2(19, 21))
			_check(layer.pick_at(camera.affine_inverse() * pole.get_center()) == item.pick, "flag picks its own edge")
			occupied.append(pole)
	for i in occupied.size():
		_check(layer._view.encloses(occupied[i]), "paper, shadow and flag stay on screen")
		for j in i:
			_check(not occupied[i].intersects(occupied[j]), "painted bounds must not overlap")
