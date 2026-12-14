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
		if other.has("command_pin") and padded.grow(22).has_point(other.command_pin):
			return false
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
		margin: int, flag: bool, corps: bool, urgent: bool, stats = null, exhausted = null) -> Dictionary:
	if stats != null:
		stats["visited"] = 0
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
	if not urgent:
		return {}
	# Only the fallback grid is independent of the anchor. Always try local
	# positions first. The caller owns this cache for one append-only pass.
	if not flag and exhausted != null and exhausted.has(size):
		return {}
	var stride := size.x + 2 * BLEED + SHADOW.x + PAD
	var result := _nearest(first, last, Vector2(int(stride), int(step)), view, labels, pos, size, flag, stats)
	if result.is_empty() and not flag and exhausted != null:
		exhausted[size] = true
	return result


# Same grid and row-major tie break as exhaustive search. On either side of
# the anchor, distance increases monotonically: stop at the first free column
# per half-row, then discard all rows beyond the best known distance.
static func _nearest(first: Vector2, last: Vector2, pitch: Vector2, view: Rect2,
		labels: Array[Dictionary], pos: Vector2, size: Vector2, flag: bool, stats) -> Dictionary:
	var limit := Vector2i(((last - first) / pitch).floor())
	var split := Vector2i(((pos - first - size * 0.5) / pitch).floor()).clamp(Vector2i(-1, -1), limit)
	var best := {}
	var distance := INF
	var winner := Vector2.INF
	var visited := 0
	for vertical in [-1, 1]:
		var row := split.y if vertical < 0 else split.y + 1
		while row >= 0 and row <= limit.y:
			var y := first.y + row * pitch.y
			if pos.distance_squared_to(Vector2(pos.x, y + size.y * 0.5)) > distance:
				break
			for horizontal in [-1, 1]:
				var col := split.x if horizontal < 0 else split.x + 1
				while col >= 0 and col <= limit.x:
					var origin := Vector2(first.x + col * pitch.x, y)
					var d := pos.distance_squared_to(origin + size * 0.5)
					visited += 1
					if d > distance:
						break
					var hit := _try(origin, size, view, labels, pos, flag)
					if not hit.is_empty():
						if d < distance or y < winner.y or (y == winner.y and origin.x < winner.x):
							best = hit
							distance = d
							winner = origin
						break
					col += horizontal
			row += vertical
	if stats != null:
		stats["visited"] = visited
	return best
