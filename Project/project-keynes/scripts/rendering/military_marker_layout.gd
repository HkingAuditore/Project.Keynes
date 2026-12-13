extends RefCounted

## Geometry in canvas pixels. Keep the input rectangle separate from transparent paper edges.
const BLEED := 9
const SHADOW := Vector2(2, 3)
const POLE := Rect2(-3, -21, 19, 21)
const PAD := 3


static func paper(rect: Rect2) -> Rect2:
	return rect.grow(BLEED).merge(Rect2(rect.position + SHADOW, rect.size).grow(BLEED))


static func _free(box: Rect2, view: Rect2, labels: Array[Dictionary]) -> bool:
	if not view.encloses(box):
		return false
	var padded := box.grow(PAD)
	for other in labels:
		if padded.intersects(other.bounds) or (other.flag and padded.intersects(other.pole)):
			return false
	return true


static func _try(origin: Vector2, size: Vector2, view: Rect2, labels: Array[Dictionary],
		pos: Vector2, flag: bool) -> Dictionary:
	var rect := Rect2(origin.round(), size)
	var bounds := paper(rect)
	if not _free(bounds, view, labels):
		return {}
	var result := {"rect": rect, "bounds": bounds, "anchor": pos, "target": pos}
	if not flag:
		return result
	# Prefer the true cell. If occupied, pin the flag beside its caption and lead back to the cell.
	var y := bounds.get_center().y + 10
	for anchor in [pos, Vector2(bounds.position.x - 20, y), Vector2(bounds.end.x + 7, y)]:
		var pole := Rect2(anchor + POLE.position, POLE.size)
		if not pole.grow(PAD).intersects(bounds) and _free(pole, view, labels):
			result.anchor = anchor
			result.pole = pole
			return result
	return {}


static func place(view: Rect2, labels: Array[Dictionary], pos: Vector2, size: Vector2,
		margin: int, flag: bool, corps: bool, urgent: bool) -> Dictionary:
	var first := (view.position + Vector2.ONE * BLEED).ceil()
	var last := (view.end - Vector2.ONE * BLEED - SHADOW - size).floor()
	if first.x > last.x or first.y > last.y:
		return {}
	var step := size.y + 2 * BLEED + SHADOW.y + PAD
	var left := -size.x * 0.5
	var top := -size.y - margin
	var shifts: Array[Vector2] = []
	if flag:
		shifts.append(Vector2(30, -size.y))
		shifts.append(Vector2(-size.x - 20, -size.y))
	elif corps:
		shifts.append(Vector2(-size.x - 28, margin))
	for row in 3:
		shifts.append(Vector2(left, top - row * step))
		shifts.append(Vector2(left, margin + row * step))
	for side in [margin, -size.x - margin]:
		for dy in [0, -step, step]:
			shifts.append(Vector2(side, dy - size.y * 0.5))
	for shift in shifts:
		var origin: Vector2 = pos + shift
		origin.x = clampf(origin.x, first.x, last.x)
		var hit := _try(origin, size, view, labels, pos, flag)
		if not hit.is_empty():
			return hit
	# A crowded corner must not discard an alert or selected corps while a free lane exists.
	if urgent:
		var stride := size.x + 2 * BLEED + SHADOW.x + PAD
		var best := {}
		var distance := INF
		for y in range(int(first.y), int(last.y) + 1, int(step)):
			for x in range(int(first.x), int(last.x) + 1, int(stride)):
				var origin := Vector2(x, y)
				var d := pos.distance_squared_to(origin + size * 0.5)
				if d >= distance:
					continue
				var hit := _try(origin, size, view, labels, pos, flag)
				if not hit.is_empty():
					best = hit
					distance = d
		return best
	return {}
