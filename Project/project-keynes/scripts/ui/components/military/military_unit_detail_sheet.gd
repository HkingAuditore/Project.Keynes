extends RefCounted

## Touch-friendly interaction and detail bubble helper for MilitaryUnitRoster.
## On touchscreens, hover tooltips do not fire; tapping the unit card body
## (outside the +/- buttons and share slider track) opens TouchInfoBubble with
## the full combat, upkeep, supply, and equipment breakdown.

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const TouchTapGuard = preload("res://scripts/ui/components/touch_tap_guard.gd")
const TouchInspectable = preload("res://scripts/ui/components/touch_inspectable.gd")


class GestureState extends RefCounted:
	var pressed_index := -1
	var pressed_action := ""
	var pressed_track := false
	var press_pos := Vector2.ZERO
	var axis_state := TouchTapGuard.AXIS_UNDECIDED
	var moved := false

	func reset() -> void:
		pressed_index = -1
		pressed_action = ""
		pressed_track = false
		press_pos = Vector2.ZERO
		axis_state = TouchTapGuard.AXIS_UNDECIDED
		moved = false


static func show_unit_detail(anchor: Control, row: Dictionary, card_rect: Rect2,
		summary_text: String) -> void:
	if anchor == null or row.is_empty():
		return
	var title := String(row.get("name", "兵种"))
	if bool(row.get("locked", false)):
		title += "（未解锁）"
	var body := summary_text
	if body.begins_with(title + "\n"):
		body = body.substr(title.length() + 1)
	var global_rect := Rect2(anchor.get_global_transform() * card_rect.position, card_rect.size)
	TouchInspectable.show_at_rect(anchor, global_rect, {
		"title": title,
		"body": body,
	})


static func handle_touch_motion(roster, state: GestureState, pos: Vector2) -> bool:
	if state.pressed_index < 0:
		return false
	if state.pressed_track:
		if state.axis_state == TouchTapGuard.AXIS_UNDECIDED:
			var delta := pos - state.press_pos
			if delta.length() < TouchTapGuard.AXIS_LOCK_PX:
				return false
			if absf(delta.x) >= absf(delta.y) * TouchTapGuard.AXIS_HORIZONTAL_BIAS:
				state.axis_state = TouchTapGuard.AXIS_HORIZONTAL
				roster._drag_index = state.pressed_index
				roster._update_drag(pos)
				return true
			state.axis_state = TouchTapGuard.AXIS_VERTICAL
			state.reset()
			return false
		if state.axis_state == TouchTapGuard.AXIS_HORIZONTAL:
			roster._update_drag(pos)
			return true
		return false
	if pos.distance_to(state.press_pos) > TouchTapGuard.drag_threshold_px():
		state.moved = true
	return false


static func handle_touch_release(roster, state: GestureState, button: InputEventMouseButton) -> bool:
	if roster._drag_index >= 0:
		roster._finish_drag()
		state.reset()
		return true
	var idx := state.pressed_index
	var action := state.pressed_action
	var was_track := state.pressed_track
	var moved := state.moved
	state.reset()
	if idx < 0 or idx >= roster._rows.size() or moved:
		return false
	var row: Dictionary = roster._rows[idx]
	if not action.is_empty():
		var step: int = roster.SHIFT_STEP_BP if button.shift_pressed else roster.STEP_BP
		roster.share_step.emit(String(row.get("id", "")), step if action == "raise" else -step)
		return true
	if was_track and roster._can_drag_row(row):
		roster._drag_index = idx
		roster._update_drag(button.position)
		roster._finish_drag()
		return true
	if idx < roster._rects.size():
		show_unit_detail(roster, row, roster._rects[idx] as Rect2, format_tooltip(row, ""))
		return true
	return false


static func _per_person(value_per_100: float) -> String:
	var v := value_per_100 / 100.0
	return UITokens.format_compact_number_cn(v, 2 if v < 10.0 and absf(v - roundf(v)) > 0.005 else 0)


static func format_tooltip(row: Dictionary, action: String) -> String:
	if action == "raise":
		return "%s 编制 +5%%（Shift +20%%）" % String(row.get("name", ""))
	if action == "lower":
		return "%s 编制 −5%%（Shift −20%%）" % String(row.get("name", ""))
	var lines := PackedStringArray()
	var title := String(row.get("name", ""))
	if bool(row.get("locked", false)):
		title += "（未解锁）"
	lines.append(title)
	lines.append("攻 %.1f　防 %.1f　速 %.1f" % [
		float(row.get("attack", 0.0)), float(row.get("defense", 0.0)),
		float(row.get("speed", 0.0))])
	var days := int(row.get("training_days", 0))
	lines.append("成军 %s" % ("%d 日" % days if days > 0 else "即时"))
	if bool(row.get("is_militia_row", false)):
		lines.append("份额 %.0f%%（未分配部分）" % (float(int(row.get("bp", 0))) / 100.0))
	else:
		lines.append("份额 %.0f%%（可拖动下方轨道）" % (float(int(row.get("bp", 0))) / 100.0))
	var wage := float(row.get("wage_per_100", 0.0))
	lines.append("军饷 " + ("待结算" if wage <= 0.0
		else _per_person(wage) + " / 人·日"))
	var supply: Array = row.get("supply", [])
	if not supply.is_empty():
		var parts := PackedStringArray()
		for chip_value in supply:
			var chip: Dictionary = chip_value
			parts.append("%s %s" % [String(chip.get("label", "")),
				_per_person(float(chip.get("value", 0.0)))])
		lines.append("维护物资 · 每人每日")
		lines.append("　" + "　".join(parts))
	var equipment: Array = row.get("equipment", [])
	if not equipment.is_empty():
		lines.append("装备配备（每人）")
		for slot_value in equipment:
			var slot: Dictionary = slot_value
			var per_100 := float(slot.get("per_100", 0.0))
			lines.append("　%s Q%d　每人 %s 件" % [
				String(slot.get("label", "")), int(slot.get("quality", 1)),
				_per_person(per_100)])
	if bool(row.get("locked", false)):
		var gate := String(row.get("unlock_label", ""))
		lines.append("需研究 " + (gate if not gate.is_empty() else "军事科技"))
	return "\n".join(lines)
