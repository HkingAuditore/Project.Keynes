extends HBoxContainer
class_name MilitaryHeadcountBar

## 手绘纸条军团人数控件：对称 − / +、可视化上限滑轨、点击数字直输。
## 展示而非说明：深绿 = 实到，黄铜 = 目标，竖刻线 = 可用上限，超上限段变朱砂红。

signal value_changed(value: float)

const MIN_CEILING := 100.0
const HARD_MAX := 2147483647.0

var min_value: float = 0.0:
	set(v):
		min_value = maxf(0.0, v)
		if _value < min_value:
			_set_internal(min_value, true)
		else:
			_sync_display()

var max_value: float = HARD_MAX:
	set(v):
		max_value = maxf(min_value, v)
		if _value > max_value:
			_set_internal(max_value, true)
		else:
			_sync_display()

var value: float:
	get:
		return _value
	set(v):
		_set_internal(v, true)

var _value: float = 0.0
var _actual: int = 0
var _available_cap: int = -1
var _unit_daily_cost: float = -1.0
var _ceiling: float = MIN_CEILING
var _dragging := false
var _editing_text := false

var _minus := UIControlParts.button()
var _plus := UIControlParts.button()
var _track := _HeadcountTrack.new()
var _readout := UIControlParts.button()
var _edit := UIControlParts.line_edit()
var _cost_box := UIControlParts.h_box_container()
var _cost_icon: TextureRect
var _cost_label := UIControlParts.label()


class _HeadcountTrack extends Control:
	var owner_bar: MilitaryHeadcountBar

	func _init() -> void:
		custom_minimum_size = Vector2(120, 32)
		size_flags_horizontal = SIZE_EXPAND_FILL
		size_flags_vertical = SIZE_SHRINK_CENTER
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		focus_mode = FOCUS_ALL

	func _gui_input(event: InputEvent) -> void:
		if owner_bar == null:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					owner_bar._dragging = true
					owner_bar._pick_from_x(mb.position.x)
					accept_event()
				elif owner_bar._dragging:
					owner_bar._dragging = false
					owner_bar._recompute_ceiling()
					queue_redraw()
					accept_event()
		elif event is InputEventMouseMotion and owner_bar._dragging:
			owner_bar._pick_from_x((event as InputEventMouseMotion).position.x)
			accept_event()
		elif event is InputEventKey and event.is_pressed():
			var key := event as InputEventKey
			var dir := int(key.keycode == KEY_RIGHT) - int(key.keycode == KEY_LEFT)
			if dir != 0:
				owner_bar._step(dir, key.shift_pressed)
				accept_event()

	func _draw() -> void:
		if owner_bar == null or size.x < 24.0:
			return
		var pad := 10.0
		var span := maxf(8.0, size.x - pad * 2.0)
		var cy := floorf(size.y * 0.5)
		var track_h := 8.0
		var track := Rect2(Vector2(pad, cy - track_h * 0.5), Vector2(span, track_h))
		var ceiling := maxf(1.0, owner_bar._ceiling)

		MilitaryPaperStyle.paper_bar(self, track, UITokens.DOSSIER_TRACK, 7, 4.0)

		# 历史兵种下限锁定区
		if owner_bar.min_value > 0.0:
			var min_r := clampf(owner_bar.min_value / ceiling, 0.0, 1.0)
			if min_r > 0.001:
				MilitaryPaperStyle.paper_bar(self,
					Rect2(track.position, Vector2(span * min_r, track_h)),
					Color(UITokens.DOSSIER_SLATE, 0.55), 3, 4.0)

		# 目标定额段（超可用上限部分画朱砂红）
		var target_r := clampf(owner_bar._value / ceiling, 0.0, 1.0)
		var cap := owner_bar._available_cap
		if target_r > 0.001:
			if cap >= 0 and owner_bar._value > float(cap):
				var cap_r := clampf(float(cap) / ceiling, 0.0, target_r)
				if cap_r > 0.001:
					MilitaryPaperStyle.paper_bar(self,
						Rect2(track.position, Vector2(span * cap_r, track_h)),
						Color(UITokens.DOSSIER_BRASS, 0.85), 11, 4.0)
				var over_x := track.position.x + span * cap_r
				var over_w := maxf(2.0, span * (target_r - cap_r))
				MilitaryPaperStyle.paper_bar(self,
					Rect2(Vector2(over_x, track.position.y), Vector2(over_w, track_h)),
					UITokens.DOSSIER_OXBLOOD, 19, 4.0)
			else:
				MilitaryPaperStyle.paper_bar(self,
					Rect2(track.position, Vector2(span * target_r, track_h)),
					Color(UITokens.DOSSIER_BRASS, 0.85), 11, 4.0)

		# 当前实到人数段（叠加在左侧）
		if owner_bar._actual > 0:
			var act_r := clampf(float(owner_bar._actual) / ceiling, 0.0, 1.0)
			if act_r > 0.001:
				MilitaryPaperStyle.paper_bar(self,
					Rect2(track.position, Vector2(span * act_r, track_h)),
					UITokens.DOSSIER_VERDIGRIS, 13, 4.0)

		# 可用兵源上限短竖刻线
		if cap > 0 and float(cap) < ceiling:
			var cap_x := pad + span * clampf(float(cap) / ceiling, 0.0, 1.0)
			draw_line(Vector2(cap_x, cy - 8.0), Vector2(cap_x, cy + 8.0),
				Color(UITokens.DOSSIER_INK_SOFT, 0.7), 1.5, true)

		# 手绘圆点手柄
		var tip := Vector2(pad + span * target_r, cy)
		var over := cap >= 0 and owner_bar._value > float(cap)
		var ink := UITokens.DOSSIER_OXBLOOD if over else UITokens.DOSSIER_INK
		draw_circle(tip + Vector2(0, 1.5), 8.5, Color(0.2, 0.1, 0, 0.18), true, -1, true)
		draw_circle(tip, 8.0, Color("fff3d4"), true, -1, true)
		draw_arc(tip, 7.0, 0.0, TAU, 20, ink, 2.2, true)
		draw_circle(tip, 2.6, ink, true, -1, true)


func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)

	_minus.text = "−"
	_minus.custom_minimum_size = Vector2(34, 34)
	_minus.focus_mode = FOCUS_ALL
	_minus.pressed.connect(func(): _step(-1, Input.is_key_pressed(KEY_SHIFT)))
	add_child(_minus)

	_track.owner_bar = self
	add_child(_track)

	_plus.text = "+"
	_plus.custom_minimum_size = Vector2(34, 34)
	_plus.focus_mode = FOCUS_ALL
	_plus.pressed.connect(func(): _step(1, Input.is_key_pressed(KEY_SHIFT)))
	add_child(_plus)

	_readout.theme_type_variation = &"PKDossierChip"
	_readout.tooltip_text = "点人数可直接输入，回车确认"
	_readout.custom_minimum_size = Vector2(74, 34)
	_readout.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_readout.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_readout.add_theme_font_override("font", UITokens.dossier_font("numeral"))
	_readout.add_theme_font_size_override("font_size", 16)
	_readout.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	_readout.add_theme_color_override("font_hover_color", UITokens.DOSSIER_OXBLOOD)
	_readout.pressed.connect(_begin_text_edit)
	add_child(_readout)

	_edit.visible = false
	_edit.custom_minimum_size = Vector2(74, 34)
	_edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_edit.select_all_on_focus = true
	_edit.text_submitted.connect(_commit_text_edit)
	_edit.focus_exited.connect(func():
		if _editing_text:
			_commit_text_edit(_edit.text))
	add_child(_edit)

	_cost_box.visible = false
	_cost_box.add_theme_constant_override("separation", 3)
	_cost_icon = UIControlParts.texture_rect()
	_cost_icon.custom_minimum_size = Vector2(14, 14)
	_cost_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_cost_icon.size_flags_vertical = SIZE_SHRINK_CENTER
	MoneyDisplay.apply_icon(_cost_icon, 14)
	_cost_box.add_child(_cost_icon)
	_cost_label.theme_type_variation = &"PKDossierCaption"
	_cost_label.size_flags_vertical = SIZE_SHRINK_CENTER
	_cost_box.add_child(_cost_label)
	add_child(_cost_box)

	for btn in [_minus, _plus]:
		btn.theme_type_variation = &"PKDossierChip"
		UIAnimation.bind_tactile_button(btn)
	_recompute_ceiling()
	_sync_display()


func set_value_no_signal(v: float) -> void:
	_set_internal(v, false)


## 注入上下文参照（实到人数、本国可用兵源上限、单人日军费），只用于视觉标尺，不产生说明文字。
func set_context(actual: int, available_cap: int, unit_daily_cost: float = -1.0) -> void:
	_actual = maxi(0, actual)
	_available_cap = available_cap
	_unit_daily_cost = unit_daily_cost
	if not _dragging:
		_recompute_ceiling()
	_sync_display()


func _step_size() -> int:
	var ref := maxf(_value, maxf(float(_actual), float(maxi(0, _available_cap))))
	# 小规模编组逐人调整，两种控件共用这套刻度。
	if ref < 100.0:
		return 1
	if ref < 200.0:
		return 10
	if ref < 1000.0:
		return 50
	if ref < 5000.0:
		return 100
	return 200


func _step(direction: int, boost: bool) -> void:
	var delta := _step_size() * (5 if boost else 1) * direction
	var next := clampf(roundf(_value) + float(delta), min_value, max_value)
	if next > _ceiling:
		_ceiling = _nice_ceiling(next * 1.25)
	_set_internal(next, true)


func _pick_from_x(x: float) -> void:
	var pad := 10.0
	var span := maxf(8.0, _track.size.x - pad * 2.0)
	var ratio := clampf((x - pad) / span, 0.0, 1.0)
	var raw := ratio * _ceiling
	var snap := float(maxi(1, _step_size() / 2 if _ceiling <= 300.0 else _step_size()))
	var snapped := roundf(raw / snap) * snap
	if ratio <= 0.01:
		snapped = min_value
	_set_internal(clampf(snapped, min_value, max_value), true)


func _recompute_ceiling() -> void:
	var anchor := maxf(_value * 1.25, float(_actual) * 1.5)
	if _available_cap > 0:
		anchor = maxf(anchor, float(_available_cap) * 1.35)
	_ceiling = _nice_ceiling(maxf(MIN_CEILING, anchor))


static func _nice_ceiling(raw: float) -> float:
	if raw <= 100.0:
		return 100.0
	if raw <= 500.0:
		return ceilf(raw / 50.0) * 50.0
	if raw <= 2000.0:
		return ceilf(raw / 100.0) * 100.0
	if raw <= 10000.0:
		return ceilf(raw / 500.0) * 500.0
	return ceilf(raw / 1000.0) * 1000.0


func _set_internal(v: float, emit: bool) -> void:
	var clamped := clampf(roundf(v), min_value, max_value)
	var changed := not is_equal_approx(clamped, _value)
	_value = clamped
	if not _dragging and _value > _ceiling:
		_recompute_ceiling()
	_sync_display()
	if emit and changed:
		value_changed.emit(_value)


func _sync_display() -> void:
	var n := int(roundf(_value))
	var over := _available_cap >= 0 and n > _available_cap
	_readout.text = "%d 人" % n
	_readout.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if over else UITokens.DOSSIER_INK)
	_minus.disabled = _value <= min_value
	_plus.disabled = _value >= max_value
	if _unit_daily_cost >= 0.0 and n > 0:
		_cost_box.visible = true
		_cost_label.text = "%s/日" % UITokens.format_compact_number_cn(float(n) * _unit_daily_cost, 1)
	else:
		_cost_box.visible = false
	_track.queue_redraw()


func _begin_text_edit() -> void:
	_editing_text = true
	_readout.visible = false
	_edit.text = str(int(roundf(_value)))
	_edit.visible = true
	_edit.grab_focus()
	_edit.select_all()


func _commit_text_edit(raw_text: String) -> void:
	if not _editing_text:
		return
	_editing_text = false
	_edit.visible = false
	_readout.visible = true
	var cleaned := raw_text.strip_edges()
	if cleaned.is_valid_int():
		_set_internal(float(cleaned.to_int()), true)
	elif cleaned.is_valid_float():
		_set_internal(cleaned.to_float(), true)
	_recompute_ceiling()
	_sync_display()
