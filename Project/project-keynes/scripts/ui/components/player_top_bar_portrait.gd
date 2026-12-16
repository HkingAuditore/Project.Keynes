extends RefCounted

## Dual-row portrait layout helper for PlayerTopBar.
## Keeps landscape (and 700/800 wide landscape desktop tests) 100% single-row (80px),
## and cleanly moves CountryStatus + DispatchButton onto Row 2 in portrait viewports.

const SINGLE_ROW_HEIGHT := 80.0
const TWO_ROW_HEIGHT := 86.0
const PORTRAIT_TWO_ROW_MAX_WIDTH := 860.0
const ULTRA_NARROW_TWO_ROW_WIDTH := 660.0
const HIDE_DAY_NIGHT_WIDTH := 580.0


static func should_use_two_rows(host_width: float, viewport_size: Vector2) -> bool:
	if host_width <= 1.0:
		return false
	var portrait := viewport_size.y > viewport_size.x and viewport_size.x > 0.0
	if portrait and host_width < PORTRAIT_TWO_ROW_MAX_WIDTH:
		return true
	return host_width < ULTRA_NARROW_TWO_ROW_WIDTH


static func desired_bar_height(two_rows: bool) -> float:
	return TWO_ROW_HEIGHT if two_rows else SINGLE_ROW_HEIGHT


static func sync_rows(bar, two_rows: bool, host_width: float) -> bool:
	if bar == null:
		return false
	var row1 := bar.get_node_or_null("%Row") as HBoxContainer
	var row2 := bar.get_node_or_null("%PortraitStatusRow") as HBoxContainer
	var status := bar.get_node_or_null("%CountryStatus") as Control
	var dispatch := bar.get_node_or_null("%DispatchButton") as Control
	if row1 == null or row2 == null or status == null:
		return false
	var target_parent: Node = row2 if two_rows else row1
	var changed := row2.visible != two_rows
	if status.get_parent() != target_parent:
		status.reparent(target_parent, false)
		changed = true
	if dispatch != null and dispatch.get_parent() != target_parent:
		dispatch.reparent(target_parent, false)
		changed = true
	if not two_rows:
		# Restore canonical landscape order: DateBlock(0), CountryStatus(1), DispatchButton(2), Spacer(3), ControlsDock(4)
		var date_btn: Node = bar.get_node_or_null("%DateBlock")
		var base_idx: int = date_btn.get_index() + 1 if date_btn != null and date_btn.get_parent() == row1 else 1
		row1.move_child(status, mini(base_idx, row1.get_child_count() - 1))
		if dispatch != null:
			row1.move_child(dispatch, mini(base_idx + 1, row1.get_child_count() - 1))
	row2.visible = two_rows
	var portrait_margin := bar.get_node_or_null("%PortraitStatusMargin") as MarginContainer
	var narrow_portrait := two_rows and host_width < 600.0
	if portrait_margin != null:
		portrait_margin.visible = two_rows
		if two_rows:
			var side_m := 6 if narrow_portrait else 12
			portrait_margin.add_theme_constant_override("margin_left", side_m)
			portrait_margin.add_theme_constant_override("margin_right", side_m)
			portrait_margin.add_theme_constant_override("margin_top", 44)
			portrait_margin.add_theme_constant_override("margin_bottom", 4)
	row2.add_theme_constant_override("separation", 3 if narrow_portrait else 6)
	if status is HBoxContainer:
		(status as HBoxContainer).add_theme_constant_override("separation", 3 if narrow_portrait else 6)
	if dispatch is Button:
		var dbtn := dispatch as Button
		dbtn.clip_text = narrow_portrait
		dbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if narrow_portrait else TextServer.OVERRUN_NO_TRIMMING
		if narrow_portrait:
			dbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			dbtn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var margin := bar.get_node_or_null("Margin") as MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_top", 4 if two_rows else 16)
		margin.add_theme_constant_override("margin_bottom", 44 if two_rows else 4)
	var day_night := bar.get_node_or_null("%DayNightButton") as Control
	if day_night != null:
		day_night.visible = not (two_rows and host_width < HIDE_DAY_NIGHT_WIDTH)
	var divider := bar.get_node_or_null("Margin/Row/ControlsDock/Controls/Divider") as Control
	if divider != null and day_night != null:
		divider.visible = day_night.visible
	var btn_h := 36.0 if two_rows else 48.0
	var btn_w := 38.0 if (two_rows and host_width < 640.0) else (40.0 if two_rows else 48.0)
	for path in ["%PauseButton", "%DayNightButton", "%SetupButton"]:
		var btn := bar.get_node_or_null(path) as Control
		if btn != null:
			btn.custom_minimum_size = Vector2(btn_w, btn_h)
	var speed_btn := bar.get_node_or_null("%SpeedCycleButton") as Control
	if speed_btn != null:
		speed_btn.custom_minimum_size = Vector2(48.0 if (two_rows and host_width < 640.0) else (52.0 if two_rows else 60.0), btn_h)
	var date_block := bar.get_node_or_null("%DateBlock") as Control
	if date_block != null:
		date_block.custom_minimum_size.y = btn_h
	for s_path in ["%TreasuryButton", "%PopulationButton"]:
		var sb := bar.get_node_or_null(s_path) as Control
		if sb != null:
			sb.custom_minimum_size.y = 34.0 if two_rows else 50.0
	var target_h := desired_bar_height(two_rows)
	if not is_equal_approx(float(bar.custom_minimum_size.y), target_h):
		bar.custom_minimum_size.y = target_h
		changed = true
	if is_zero_approx(float(bar.anchor_top)) and is_zero_approx(float(bar.anchor_bottom)):
		bar.offset_bottom = float(bar.offset_top) + target_h
	return changed
