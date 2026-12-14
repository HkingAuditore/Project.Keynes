extends RefCounted

## Pure geometry & state controller for portrait 3-detent bottom sheets.
## All validation/clamping methods refuse invalid inputs safely (Rule 6).

const DETENT_PEEK := &"peek"
const DETENT_HALF := &"half"
const DETENT_FULL := &"full"

const DETENT_RATIOS := {
	DETENT_PEEK: 0.14,
	DETENT_HALF: 0.48,
	DETENT_FULL: 0.88,
}

const MIN_SHEET_HEIGHT := 112.0
const DRAG_STEP_THRESHOLD := 56.0

var _detent: StringName = DETENT_HALF
var _drag_height_override := -1.0


static func normalize_detent(raw) -> StringName:
	if raw == null:
		return DETENT_HALF
	var key := StringName(String(raw).strip_edges().to_lower())
	if DETENT_RATIOS.has(key):
		return key
	return DETENT_HALF


static func ratio_for(detent_id) -> float:
	return float(DETENT_RATIOS.get(normalize_detent(detent_id), 0.48))


static func next_toggle_detent(current) -> StringName:
	var cur := normalize_detent(current)
	return DETENT_HALF if cur == DETENT_FULL else DETENT_FULL


static func step_down_detent(current) -> StringName:
	var cur := normalize_detent(current)
	if cur == DETENT_FULL:
		return DETENT_HALF
	if cur == DETENT_HALF:
		return DETENT_PEEK
	return DETENT_PEEK


static func snap_detent_for_drag(current, total_dy: float, host_height: float) -> StringName:
	var cur := normalize_detent(current)
	if not is_finite(total_dy) or host_height <= 1.0:
		return cur
	var threshold := minf(DRAG_STEP_THRESHOLD, host_height * 0.08)
	if total_dy <= -threshold:
		if cur == DETENT_PEEK:
			return DETENT_HALF
		return DETENT_FULL
	if total_dy >= threshold:
		if cur == DETENT_FULL:
			return DETENT_HALF
		return DETENT_PEEK
	return cur


## Computes a clamped bottom-sheet rectangle strictly inside the portrait host.
## Refuses non-positive host dimensions by returning an empty Rect2.
static func compute_sheet_rect(host_size: Vector2, top_bar_height: float,
		detent_id, side_margin: float = 8.0, bottom_margin: float = 8.0,
		override_height: float = -1.0) -> Rect2:
	if not is_finite(host_size.x) or not is_finite(host_size.y) \
			or host_size.x <= 1.0 or host_size.y <= 1.0:
		return Rect2()
	var safe_top := maxf(0.0, top_bar_height) + 8.0
	var safe_margin := clampf(side_margin, 0.0, host_size.x * 0.25)
	var safe_bottom := clampf(bottom_margin, 0.0, host_size.y * 0.25)
	var max_h := maxf(1.0, host_size.y - safe_top - safe_bottom)
	var min_h := minf(MIN_SHEET_HEIGHT, max_h)
	var desired_h := override_height if (is_finite(override_height) and override_height > 0.0) \
		else host_size.y * ratio_for(detent_id)
	var h := clampf(desired_h, min_h, max_h)
	var w := maxf(1.0, host_size.x - safe_margin * 2.0)
	var top_y := host_size.y - safe_bottom - h
	return Rect2(Vector2(safe_margin, top_y), Vector2(w, h))


func detent() -> StringName:
	return _detent


func set_detent(target) -> bool:
	var key := StringName(String(target).strip_edges().to_lower()) if target != null else &""
	if not DETENT_RATIOS.has(key):
		return false
	_detent = key
	_drag_height_override = -1.0
	return true


func toggle_expand() -> StringName:
	_detent = next_toggle_detent(_detent)
	_drag_height_override = -1.0
	return _detent


func apply_drag_delta(dy: float, host_height: float, top_bar_height: float) -> void:
	if not is_finite(dy) or host_height <= 1.0:
		return
	var base := _drag_height_override if _drag_height_override > 0.0 \
		else host_height * ratio_for(_detent)
	var max_h := maxf(MIN_SHEET_HEIGHT, host_height - maxf(0.0, top_bar_height) - 16.0)
	_drag_height_override = clampf(base - dy, MIN_SHEET_HEIGHT, max_h)


func finish_drag(total_dy: float, host_height: float) -> StringName:
	_detent = snap_detent_for_drag(_detent, total_dy, host_height)
	_drag_height_override = -1.0
	return _detent


func current_rect(host_size: Vector2, top_bar_height: float,
		side_margin: float = 8.0, bottom_margin: float = 8.0) -> Rect2:
	return compute_sheet_rect(host_size, top_bar_height, _detent,
		side_margin, bottom_margin, _drag_height_override)
