extends RefCounted
## Geometry only. A branch slip and the cell board can occupy opposite sides of the map.
const CARD_SIZE := Vector2(320.0, 176.0)
const POINTER_OFFSET := Vector2(16.0, 18.0)
const EDGE_MARGIN := 6.0
const TOUCH_LIFT_PX := 56.0
# Paper expands 8–10 px past the Control, with a 3 px shadow.
const PAPER_GAP := 14.0


# A held touch or stationary mouse must not search every corner on each frame.
var _key: Array = []
var _result := Rect2()

func resolve(pointer: Vector2, viewport: Vector2, safe: Rect2, size: Vector2,
		touch: bool, board: Rect2, pins: Rect2) -> Rect2:
	var key := [pointer, viewport, safe, size, touch, board, pins]
	if key != _key:
		_key = key
		_result = _solve(pointer, viewport, safe, size, touch, board, pins)
	return _result


static func _solve(pointer: Vector2, viewport: Vector2, safe: Rect2, size: Vector2,
		touch: bool, board: Rect2, pins: Rect2) -> Rect2:
	var preferred := placement_rect_for_touch(pointer, viewport, safe, size) if touch else placement_rect(pointer, viewport, safe, size)
	if not preferred.has_area(): return preferred
	preferred.position = avoid_overlap(preferred.position, size, board, safe)
	if not pins.has_area(): return preferred
	var pin_bounds := pins.grow(PAPER_GAP)
	var board_bounds := board.grow(PAPER_GAP) if board.has_area() else Rect2()
	if not preferred.intersects(pin_bounds) and not preferred.intersects(board_bounds) and not preferred.has_point(pointer):
		return preferred
	# Mirror the short-screen touch fallback, but keep both horizontal insets.
	if touch and safe.size.y < size.y + EDGE_MARGIN * 2:
		safe.position.y = 0
		safe.size.y = viewport.y
	var bounds := safe.grow(-EDGE_MARGIN)
	var clearance := POINTER_OFFSET if not touch else Vector2(22, TOUCH_LIFT_PX)
	var tip := Rect2(pointer - clearance, clearance * 2)
	var xs := [preferred.position.x, tip.position.x - size.x, tip.end.x]
	var ys := [preferred.position.y, tip.position.y - size.y, tip.end.y]
	# The nearest legal corner lies on a projected obstacle edge or the preferred axis.
	for obstacle in [board, pins]:
		if not obstacle.has_area(): continue
		xs.append(obstacle.position.x - size.x - PAPER_GAP)
		xs.append(obstacle.end.x + PAPER_GAP)
		ys.append(obstacle.position.y - size.y - PAPER_GAP)
		ys.append(obstacle.end.y + PAPER_GAP)
	var result := Rect2()
	var best := INF
	for x: float in xs:
		for y: float in ys:
			var pos := Vector2(x, y).clamp(bounds.position, bounds.end - size)
			var distance := pos.distance_squared_to(preferred.position)
			if distance >= best: continue
			var rect := Rect2(pos, size)
			if rect.intersects(tip) or rect.intersects(pin_bounds): continue
			if rect.intersects(board_bounds): continue
			best = distance
			result = rect
	return result


static func flow_height(items: HFlowContainer, available: float, fallback := 0.0) -> float:
	var width := 0.0
	var lines := 0
	var separation := float(items.get_theme_constant("h_separation"))
	for entry in items.get_children():
		if not entry.visible: continue
		var w: float = entry.get_combined_minimum_size().x
		if w < 1.0 and fallback > 0.0: w = fallback
		var gap := separation if width > 0 else 0.0
		if lines == 0 or width + gap + w > available:
			lines += 1
			width = w
		else:
			width += gap + w
	return float(lines * 20 + maxi(0, lines - 1) * items.get_theme_constant("v_separation"))


## 与避让矩形相交时，把卡片推到它右侧；右边放不下再退到左侧；两边都放不下就
## 保持原位（宁可重叠也不飞出屏幕）。
static func avoid_overlap(origin: Vector2, size: Vector2, avoid: Rect2,
		safe: Rect2) -> Vector2:
	if avoid.size.x <= 0.0 or avoid.size.y <= 0.0:
		return origin
	if not Rect2(origin, size).intersects(avoid):
		return origin
	var right := avoid.end.x + POINTER_OFFSET.x
	if right + size.x <= safe.end.x - EDGE_MARGIN:
		return Vector2(right, origin.y)
	var left := avoid.position.x - size.x - POINTER_OFFSET.x
	if left >= safe.position.x + EDGE_MARGIN:
		return Vector2(left, origin.y)
	return origin


static func fits_right_of(edge: float, safe: Rect2, card_width: float = CARD_SIZE.x) -> bool:
	return edge + POINTER_OFFSET.x + card_width <= safe.end.x - EDGE_MARGIN


## 指针右下偏移；右侧/下方不够就翻到另一侧，最后夹进安全区。
## 安全区比卡片还小（极小窗口）时返回空矩形 = 不出卡。
static func placement_rect(pointer: Vector2, viewport: Vector2, safe: Rect2, card_size: Vector2 = CARD_SIZE) -> Rect2:
	if viewport.x <= 0.0 or viewport.y <= 0.0:
		return Rect2()
	if safe.size.x < card_size.x + EDGE_MARGIN * 2.0 \
			or safe.size.y < card_size.y + EDGE_MARGIN * 2.0:
		return Rect2()
	var pos := pointer + POINTER_OFFSET
	if pos.x + card_size.x > safe.end.x:
		pos.x = pointer.x - card_size.x - POINTER_OFFSET.x
	if pos.y + card_size.y > safe.end.y:
		pos.y = pointer.y - card_size.y - POINTER_OFFSET.y
	pos.x = clampf(pos.x, safe.position.x + EDGE_MARGIN, safe.end.x - card_size.x - EDGE_MARGIN)
	pos.y = clampf(pos.y, safe.position.y + EDGE_MARGIN, safe.end.y - card_size.y - EDGE_MARGIN)
	return Rect2(pos, card_size)


## 触摸长按摆位：水平居中并抬至按下点上方 TOUCH_LIFT_PX；安全区较矮时回退视口纵界。
static func placement_rect_for_touch(pointer: Vector2, viewport: Vector2, safe: Rect2,
		card_size: Vector2 = CARD_SIZE) -> Rect2:
	if viewport.x <= 0.0 or viewport.y <= 0.0 or safe.size.x < card_size.x + EDGE_MARGIN * 2.0:
		return Rect2()
	var y_min := safe.position.y + EDGE_MARGIN
	var y_max := safe.end.y - card_size.y - EDGE_MARGIN
	if y_max < y_min:
		if viewport.y < card_size.y + EDGE_MARGIN * 2.0:
			return Rect2()
		y_min = EDGE_MARGIN
		y_max = viewport.y - card_size.y - EDGE_MARGIN
	var above := pointer.y - TOUCH_LIFT_PX - card_size.y
	var below := pointer.y + TOUCH_LIFT_PX
	var y := below if above < y_min and below <= y_max else above
	var pos := Vector2(
		clampf(pointer.x - card_size.x * 0.5, safe.position.x + EDGE_MARGIN, safe.end.x - card_size.x - EDGE_MARGIN),
		clampf(y, y_min, y_max))
	return Rect2(pos, card_size)
