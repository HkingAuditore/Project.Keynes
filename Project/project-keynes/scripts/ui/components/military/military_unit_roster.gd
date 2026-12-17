extends DossierChart

## 兵种名册：已解锁兵种的紧凑图形卡网格。
##
## 一张卡回答四个玩家问题——「这是什么兵、打得多狠、每天花多少、配多少比例」：
##   行1  纸贴兵种图 + 中文名 + 成军天数   ·  右端 份额% 与 ±（民兵显示「余量」）
##   行2  攻 / 防 / 速 带字标与对比条
##   行3  军饷（金币/人·日）· 供给类别图标 · 装备最低品质
##   行4  可直接点击/拖动的份额滑轨（亮区表示剩余可配空间，余量归民兵）
##
## 全部自绘：更新数值不重建节点树，也不重播生长闪烁动画；窄屏自动降列。

signal share_step(unit_id: String, delta_bp: int)
signal share_set(unit_id: String, target_bp: int)

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const UnitDetailSheet = preload("res://scripts/ui/components/military/military_unit_detail_sheet.gd")
const CARD_HEIGHT := 114.0
const MIN_CARD_WIDTH := 292.0
const MAX_COLUMNS := 3
const GAP := 8.0
const PAD := 11.0
const ICON := 34.0
const ACTION := 30.0
const ACTION_GAP := 5.0
const TRACK_HEIGHT := 8.0
const TRACK_HIT_PAD := 8.0
const EMPTY_HEIGHT := 52.0
const STEP_BP := 500
const SHIFT_STEP_BP := 2000
const TOOLTIP_WIDTH := 404.0
const TOOLTIP_STAT_WIDTH := 120.0
const TOOLTIP_STAT_HEIGHT := 50.0
const PER_100 := 100.0

var empty_text := "尚未解锁兵种"
var show_locked := false:
	set(value):
		if show_locked == value:
			return
		show_locked = value
		_rebuild()

var _all_rows: Array = []
var _rows: Array = []
var _rects: Array = []
var _hover := -1
var _hover_action := ""
var _hover_disabled := ""
var _hover_track := -1
var _drag_index := -1
var _drag_bp := -1
var _assigned_total_bp := 0
var _touch_gesture := UnitDetailSheet.GestureState.new()


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_units(rows: Array) -> void:
	_all_rows = rows if rows != null else []
	_rebuild()
	if not _has_grown:
		_start_animation()
	else:
		_grow = 1.0
		_blend = 1.0
		queue_redraw()


func row_count() -> int:
	return _rows.size()


func total_count() -> int:
	return _all_rows.size()


func card_rects() -> Array:
	return _rects.duplicate()


func _rebuild() -> void:
	_rows = []
	_assigned_total_bp = 0
	for row_value in _all_rows:
		if not row_value is Dictionary:
			continue
		var row: Dictionary = row_value
		if not bool(row.get("is_militia_row", false)):
			_assigned_total_bp += maxi(0, int(row.get("bp", 0)))
		if not show_locked and bool(row.get("locked", false)) \
				and int(row.get("bp", 0)) <= 0:
			continue
		_rows.append(row)
	if _drag_index >= _rows.size():
		_drag_index = -1
		_drag_bp = -1
	_relayout()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			_relayout()
		NOTIFICATION_MOUSE_EXIT:
			if _drag_index >= 0:
				return
			if _hover >= 0 or not _hover_action.is_empty() or not _hover_disabled.is_empty() \
					or _hover_track >= 0:
				_hover = -1
				_hover_action = ""
				_hover_disabled = ""
				_hover_track = -1
				tooltip_text = ""
				queue_redraw()


func _relayout() -> void:
	var width := maxf(MIN_CARD_WIDTH, size.x)
	var columns := clampi(int(floor((width + GAP) / (MIN_CARD_WIDTH + GAP))), 1, MAX_COLUMNS)
	var card_width := (width - GAP * float(columns - 1)) / float(columns)
	_rects.clear()
	for index in range(_rows.size()):
		var column := index % columns
		var row_index := index / columns
		_rects.append(Rect2(Vector2(float(column) * (card_width + GAP),
			float(row_index) * (CARD_HEIGHT + GAP)), Vector2(card_width, CARD_HEIGHT)))
	var rows_tall := ceili(float(_rows.size()) / float(columns))
	var wanted := maxf(CARD_HEIGHT, float(rows_tall) * (CARD_HEIGHT + GAP) - GAP) \
		if not _rows.is_empty() else EMPTY_HEIGHT
	if absf(custom_minimum_size.y - wanted) > 0.5:
		custom_minimum_size.y = wanted
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var pos := (event as InputEventMouseMotion).position
		if TouchUI.is_touch() and UnitDetailSheet.handle_touch_motion(self, _touch_gesture, pos):
			accept_event()
			return
		if _drag_index >= 0:
			_update_drag(pos)
			accept_event()
			return
		_update_hover(pos)
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT:
			return
		if TouchUI.is_touch():
			if button.pressed:
				_update_hover(button.position)
				_touch_gesture.reset()
				if _hover >= 0 and _hover < _rows.size():
					_touch_gesture.pressed_index = _hover
					_touch_gesture.pressed_action = _hover_action
					_touch_gesture.pressed_track = _hover_track == _hover
					_touch_gesture.press_pos = button.position
				return
			if UnitDetailSheet.handle_touch_release(self, _touch_gesture, button):
				accept_event()
			return
		if not button.pressed:
			if _drag_index >= 0:
				_finish_drag()
				accept_event()
			return
		_update_hover(button.position)
		if _hover < 0 or _hover >= _rows.size():
			return
		var row: Dictionary = _rows[_hover]
		if not _hover_action.is_empty():
			var step := SHIFT_STEP_BP if button.shift_pressed else STEP_BP
			var delta := step if _hover_action == "raise" else -step
			share_step.emit(String(row.get("id", "")), delta)
			accept_event()
			return
		if _hover_track == _hover and _can_drag_row(row):
			_drag_index = _hover
			_update_drag(button.position)
			accept_event()


func _can_drag_row(row: Dictionary) -> bool:
	if bool(row.get("is_militia_row", false)):
		return false
	if bool(row.get("locked", false)):
		return int(row.get("bp", 0)) > 0
	return true


func _max_bp_for_row(row: Dictionary) -> int:
	var current := maxi(0, int(row.get("bp", 0)))
	if bool(row.get("locked", false)):
		return current
	var others := maxi(0, _assigned_total_bp - current)
	return clampi(10000 - others, current, 10000)


func _update_drag(point: Vector2) -> void:
	if _drag_index < 0 or _drag_index >= _rows.size() or _drag_index >= _rects.size():
		return
	var row: Dictionary = _rows[_drag_index]
	var track := _track_rect(_rects[_drag_index])
	if track.size.x <= 1.0:
		return
	var ratio := clampf((point.x - track.position.x) / track.size.x, 0.0, 1.0)
	var snapped := int(round(ratio * 20.0)) * 500
	var clamped := clampi(snapped, 0, _max_bp_for_row(row))
	if clamped != _drag_bp:
		_drag_bp = clamped
		queue_redraw()


func _finish_drag() -> void:
	var idx := _drag_index
	var chosen := _drag_bp
	_drag_index = -1
	_drag_bp = -1
	if idx >= 0 and idx < _rows.size() and chosen >= 0:
		var row: Dictionary = _rows[idx]
		var unit_id := String(row.get("id", ""))
		if chosen != int(row.get("bp", 0)):
			share_set.emit(unit_id, chosen)
	queue_redraw()


func _track_rect(rect: Rect2) -> Rect2:
	return Rect2(Vector2(rect.position.x + PAD, rect.end.y - PAD - TRACK_HEIGHT),
		Vector2(rect.size.x - PAD * 2.0, TRACK_HEIGHT))


func _update_hover(point: Vector2) -> void:
	var hit := -1
	var action := ""
	var track_hit := -1
	for index in range(_rects.size()):
		var rect: Rect2 = _rects[index]
		if rect.has_point(point):
			hit = index
			action = _action_at(index, point)
			if action.is_empty() and _can_drag_row(_rows[index]):
				var track_zone := _track_rect(rect).grow_individual(4.0, TRACK_HIT_PAD, 4.0, 6.0)
				if track_zone.has_point(point):
					track_hit = index
			break
	var disabled := ""
	if hit >= 0 and action.is_empty():
		disabled = _disabled_action_at(hit, point)
	if hit == _hover and action == _hover_action and disabled == _hover_disabled \
			and track_hit == _hover_track:
		return
	_hover = hit
	_hover_action = action
	_hover_disabled = disabled
	_hover_track = track_hit
	if hit < 0:
		tooltip_text = ""
	elif not disabled.is_empty():
		tooltip_text = _disabled_reason(_rows[hit], disabled)
	elif track_hit >= 0:
		tooltip_text = "拖动或点击轨道调整 %s 编制（按 5%% 步进）" % String(_rows[hit].get("name", ""))
	else:
		tooltip_text = _tooltip(_rows[hit], action)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
		if hit >= 0 and (not action.is_empty() or track_hit >= 0) else Control.CURSOR_ARROW
	queue_redraw()


func _make_custom_tooltip(for_text: String) -> Object:
	if _hover < 0 or _hover >= _rows.size() or _drag_index >= 0:
		return null
	return _build_unit_tooltip(_rows[_hover], for_text, _hover_action)


func _build_unit_tooltip(row: Dictionary, fallback_text: String, action: String) -> Control:
	var panel := UIControlParts.panel_container()
	panel.name = "MilitaryUnitTooltip"
	panel.theme_type_variation = &"PKPaperPopup"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(TOOLTIP_WIDTH, 0.0)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN

	var column := UIControlParts.v_box_container()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(column)

	var header := UIControlParts.h_box_container()
	header.add_theme_constant_override("separation", 9)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(header)
	var emblem := IconBadge.new()
	emblem.custom_minimum_size = Vector2(36, 36)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	emblem.set_icon(String(row.get("icon", "military.unit.line")),
		row.get("color", UITokens.DOSSIER_BRASS))
	header.add_child(emblem)
	var identity := UIControlParts.v_box_container()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.add_theme_constant_override("separation", 2)
	header.add_child(identity)
	identity.add_child(_tooltip_label(String(row.get("name", "")), 18,
		UITokens.DOSSIER_INK, "sans_strong", TextServer.AUTOWRAP_OFF))
	var days := int(row.get("training_days", 0))
	var share := int(round(float(int(row.get("bp", 0))) / 100.0))
	var share_text := "剩余补足" if bool(row.get("is_militia_row", false)) else "编制"
	identity.add_child(_tooltip_label(
		"成军 %s · %s %d%%" % ["即时" if days <= 0 else "%d 日" % days, share_text, share],
		14, UITokens.DOSSIER_INK_MUTED, "sans", TextServer.AUTOWRAP_OFF))
	column.add_child(_tooltip_rule())

	var attack := float(row.get("attack", 0.0))
	var defense := float(row.get("defense", 0.0))
	var speed := float(row.get("speed", 0.0))
	var top := maxf(attack, maxf(defense, speed))
	var stats := UIControlParts.h_box_container()
	stats.add_theme_constant_override("separation", 6)
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(stats)
	var stat_specs := [
		{"label": "攻击", "value": attack,
			"ratio": 0.0 if top <= 0.0 else attack / top, "color": UITokens.DOSSIER_OXBLOOD},
		{"label": "防御", "value": defense,
			"ratio": 0.0 if top <= 0.0 else defense / top, "color": UITokens.DOSSIER_VERDIGRIS},
		{"label": "速度", "value": speed,
			"ratio": 0.0 if top <= 0.0 else speed / top, "color": UITokens.DOSSIER_BRASS},
	]
	for spec in stat_specs:
		stats.add_child(_tooltip_stat(spec))

	var wage := float(row.get("wage_per_100", 0.0))
	var wage_value := "待结算" if wage <= 0.0 else _per_person(wage) + " / 人·日"
	column.add_child(_tooltip_cost_row("军饷", wage_value, UITokens.DOSSIER_OXBLOOD))

	var supply: Array = row.get("supply", [])
	if not supply.is_empty():
		column.add_child(_tooltip_label("维护物资 · 每人每日", 14,
			UITokens.DOSSIER_INK_MUTED, "sans_strong", TextServer.AUTOWRAP_OFF))
		for chip_value in supply:
			var chip: Dictionary = chip_value
			column.add_child(_tooltip_resource_row(String(chip.get("label", "")),
				"%s / 人·日" % _per_person(float(chip.get("value", 0.0))),
				String(chip.get("icon", "military.army.supply")), UITokens.DOSSIER_OXBLOOD))

	var equipment: Array = row.get("equipment", [])
	if not equipment.is_empty():
		column.add_child(_tooltip_label("装备配备 · 每人", 14,
			UITokens.DOSSIER_INK_MUTED, "sans_strong", TextServer.AUTOWRAP_OFF))
		for slot_value in equipment:
			var slot: Dictionary = slot_value
			column.add_child(_tooltip_resource_row(
				"%s Q%d" % [String(slot.get("label", "")), int(slot.get("quality", 1))],
				"%s 件 / 人" % _per_person(float(slot.get("per_100", 0.0))),
				String(slot.get("icon", "military.army.supply")), UITokens.DOSSIER_UMBER))

	if bool(row.get("locked", false)):
		var gate := String(row.get("unlock_label", ""))
		column.add_child(_tooltip_label("需研究 " + (gate if not gate.is_empty() else "军事科技"),
			14, UITokens.DOSSIER_OXBLOOD, "sans_strong", TextServer.AUTOWRAP_OFF))
	elif not action.is_empty() or not _hover_disabled.is_empty() or _hover_track >= 0:
		column.add_child(_tooltip_label(fallback_text, 14,
			UITokens.DOSSIER_INK_MUTED, "sans", TextServer.AUTOWRAP_OFF))
	return panel


static func _per_person(per_100_value: float) -> String:
	var value := per_100_value / PER_100
	if value <= 0.0:
		return "0"
	if value >= 0.01:
		return UITokens.format_compact_number_cn(value, 2)
	return UITokens.format_compact_number_cn(value, 4)


static func _tooltip_cost_row(label_text: String, value_text: String,
		accent: Color) -> HBoxContainer:
	var row := UIControlParts.h_box_container()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := IconBadge.new()
	icon.custom_minimum_size = Vector2(16, 16)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_icon("military.ledger.wage", accent)
	row.add_child(icon)
	var label := _tooltip_label(label_text, 14, UITokens.DOSSIER_INK,
		"sans_strong", TextServer.AUTOWRAP_OFF)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var value := _tooltip_label(value_text, 14, UITokens.DOSSIER_INK,
		"sans_strong", TextServer.AUTOWRAP_OFF)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	return row


static func _tooltip_label(text: String, size: int, color: Color,
		font_kind: String = "sans",
		wrap: TextServer.AutowrapMode = TextServer.AUTOWRAP_WORD_SMART) -> Label:
	var label := UIControlParts.label()
	label.text = text
	label.add_theme_font_override("font", UITokens.dossier_font(font_kind))
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = wrap
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


static func _tooltip_surface_style(accent: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(accent, 0.10)
	style.border_color = Color(accent, 0.36)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	return style


static func _tooltip_stat(spec: Dictionary) -> PanelContainer:
	var card := UIControlParts.panel_container()
	card.custom_minimum_size = Vector2(TOOLTIP_STAT_WIDTH, TOOLTIP_STAT_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _tooltip_surface_style(spec.color))
	var column := UIControlParts.v_box_container()
	column.add_theme_constant_override("separation", 2)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	column.add_child(_tooltip_label(String(spec.label), 14,
		UITokens.DOSSIER_INK_MUTED, "sans", TextServer.AUTOWRAP_OFF))
	var value_line := UIControlParts.h_box_container()
	value_line.add_theme_constant_override("separation", 5)
	value_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_line.add_child(_tooltip_label("%.1f" % float(spec.value), 17,
		UITokens.DOSSIER_INK, "sans_strong", TextServer.AUTOWRAP_OFF))
	var bar := UIControlParts.progress_bar()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = clampf(float(spec.ratio), 0.0, 1.0)
	bar.custom_minimum_size = Vector2(36.0, 6.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = UITokens.DOSSIER_TRACK
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = spec.color
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	value_line.add_child(bar)
	column.add_child(value_line)
	return card


static func _tooltip_resource_row(label_text: String, value_text: String,
		icon_key: String, accent: Color) -> HBoxContainer:
	var row := UIControlParts.h_box_container()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := IconBadge.new()
	icon.custom_minimum_size = Vector2(16, 16)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_icon(icon_key, accent)
	row.add_child(icon)
	var label := _tooltip_label(label_text, 14, UITokens.DOSSIER_INK,
		"sans", TextServer.AUTOWRAP_OFF)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var value := _tooltip_label(value_text, 14, UITokens.DOSSIER_INK,
		"sans_strong", TextServer.AUTOWRAP_OFF)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.custom_minimum_size.x = 104.0
	row.add_child(value)
	return row


static func _tooltip_rule() -> HSeparator:
	var rule := UIControlParts.h_separator()
	rule.add_theme_constant_override("separation", 4)
	rule.add_theme_color_override("separator", UITokens.DOSSIER_RULE)
	return rule


func _disabled_action_at(index: int, point: Vector2) -> String:
	for entry in _action_rects(index):
		if bool(entry.get("enabled", true)):
			continue
		if (entry.rect as Rect2).has_point(point):
			return String(entry.id)
	return ""


func _disabled_reason(row: Dictionary, action: String) -> String:
	if bool(row.get("locked", false)):
		var gate := String(row.get("unlock_label", ""))
		return "需研究 %s 才能编入" % (gate if not gate.is_empty() else "军事科技")
	if action == "raise":
		return "编制已满 100%"
	return "%s 当前未分配份额" % String(row.get("name", ""))


func _action_rects(index: int) -> Array:
	if index < 0 or index >= _rects.size():
		return []
	var row: Dictionary = _rows[index]
	if bool(row.get("is_militia_row", false)):
		return []
	var rect: Rect2 = _rects[index]
	var locked := bool(row.get("locked", false))
	var bp := _displayed_bp(index, row)
	var can_raise := not locked and bool(row.get("can_raise", true))
	var can_lower := bp > 0
	var top := rect.position.y + PAD - 2.0
	var right := rect.end.x - PAD
	var btn := 34.0 if TouchUI.is_touch() else ACTION
	var gap := 8.0 if TouchUI.is_touch() else ACTION_GAP
	return [
		{"id": "raise", "enabled": can_raise,
			"rect": Rect2(Vector2(right - btn, top), Vector2(btn, btn))},
		{"id": "lower", "enabled": can_lower,
			"rect": Rect2(Vector2(right - btn * 2.0 - gap, top), Vector2(btn, btn))},
	]


func _action_at(index: int, point: Vector2) -> String:
	var pad := 3.0 if TouchUI.is_touch() else 0.0
	for entry in _action_rects(index):
		if not bool(entry.get("enabled", true)):
			continue
		if (entry.rect as Rect2).grow(pad).has_point(point):
			return String(entry.id)
	return ""


func _displayed_bp(index: int, row: Dictionary) -> int:
	if index == _drag_index and _drag_bp >= 0:
		return _drag_bp
	if bool(row.get("is_militia_row", false)) and _drag_index >= 0 and _drag_bp >= 0:
		var dragged_old := int(_rows[_drag_index].get("bp", 0))
		var next_total := _assigned_total_bp - dragged_old + _drag_bp
		return maxi(0, 10000 - next_total)
	return maxi(0, int(row.get("bp", 0)))


# ── drawing ──────────────────────────────────────────────────────────────

func _draw() -> void:
	if _rows.is_empty():
		_text(Vector2(0.0, 24.0), empty_text, 14, UITokens.DOSSIER_INK_MUTED,
			"sans", HORIZONTAL_ALIGNMENT_CENTER, size.x)
		return
	for index in range(mini(_rects.size(), _rows.size())):
		_draw_card(index, _rects[index], _rows[index])


func _draw_card(index: int, rect: Rect2, row: Dictionary) -> void:
	var locked := bool(row.get("locked", false))
	var is_militia := bool(row.get("is_militia_row", false))
	var share_bp := _displayed_bp(index, row)
	var active_share := share_bp > 0
	var accent: Color = row.get("color", UITokens.DOSSIER_BRASS)
	var bg_alpha := 0.16 if locked else (0.50 if active_share else 0.28)
	draw_rect(rect, Color(UITokens.DOSSIER_PAPER_DEEP, bg_alpha))
	if index == _hover or index == _drag_index:
		draw_rect(rect, UITokens.DOSSIER_HOVER)
	var border_color := Color(accent, 0.72) if (active_share and not locked and not is_militia) \
		else Color(UITokens.DOSSIER_RULE, 0.55)
	draw_rect(rect, border_color, false, 1.0)
	draw_rect(Rect2(rect.position, Vector2(4.0, rect.size.y)),
		Color(accent, 0.30 if locked else (1.0 if active_share else 0.45)))
	var ui_alpha := 0.45 if locked else 1.0
	# ── 行1：图标 / 名字 / 成军天数 / 份额 + ± ──────────────────────────
	var icon_rect := Rect2(rect.position + Vector2(PAD, PAD - 2.0), Vector2(ICON, ICON))
	IconCatalog.draw_icon(self, StringName(row.get("icon", "military.unit.line")),
		icon_rect, ui_alpha)
	var text_x := icon_rect.end.x + 8.0
	var actions := _action_rects(index)
	var share_right := rect.end.x - PAD - 2.0
	if actions.size() >= 2:
		share_right = float((actions[1].rect as Rect2).position.x) - 8.0
	elif is_militia:
		var badge_w := 38.0
		var badge_rect := Rect2(Vector2(rect.end.x - PAD - badge_w, rect.position.y + PAD + 1.0),
			Vector2(badge_w, 22.0))
		_rounded_bar(badge_rect, Color(UITokens.DOSSIER_RULE, 0.28), 3.0)
		_text(Vector2(badge_rect.position.x, badge_rect.position.y + 15.0), "余量", 13,
			UITokens.DOSSIER_INK_MUTED, "sans", HORIZONTAL_ALIGNMENT_CENTER, badge_w)
		share_right = badge_rect.position.x - 6.0
	var share_text := "%d%%" % int(round(float(share_bp) / 100.0))
	var share_color := Color(UITokens.DOSSIER_OXBLOOD if (active_share and not is_militia)
		else UITokens.DOSSIER_INK, ui_alpha)
	_text(Vector2(share_right - 40.0, rect.position.y + 24.0), share_text, 15,
		share_color, "sans_strong", HORIZONTAL_ALIGNMENT_RIGHT, 40.0)
	if locked:
		IconCatalog.draw_icon(self, &"technology.state.locked",
			Rect2(Vector2(share_right - 56.0, rect.position.y + 10.0), Vector2(14.0, 14.0)),
			0.75)
	var name_room := share_right - (58.0 if locked else 42.0) - text_x - 4.0
	var name := String(row.get("name", ""))
	var days := int(row.get("training_days", 0))
	var suffix := " %d日" % days if days > 0 else ""
	var suffix_width := _text_width(suffix, 13) if not suffix.is_empty() else 0.0
	_text(Vector2(text_x, rect.position.y + 24.0),
		_fit_text(name, 15, maxf(44.0, name_room - suffix_width), "sans_strong"), 15,
		Color(UITokens.DOSSIER_INK, ui_alpha), "sans_strong")
	var name_w := _text_width(name, 15, "sans_strong")
	if not suffix.is_empty() and name_w + suffix_width < name_room:
		_text(Vector2(text_x + name_w, rect.position.y + 24.0),
			suffix, 13, Color(UITokens.DOSSIER_INK_MUTED, ui_alpha))
	_draw_actions(actions, index)
	# ── 行2：攻 / 防 / 速（清晰汉字标 + 数值 + 对比条）───────────────────
	var stats_top := rect.position.y + 47.0
	var inner := rect.size.x - PAD * 2.0
	var group := (inner - 16.0) / 3.0
	_draw_stat(Vector2(rect.position.x + PAD, stats_top), group,
		"攻", float(row.get("attack", 0.0)),
		float(row.get("attack_ratio", 0.0)), UITokens.DOSSIER_OXBLOOD, locked)
	_draw_stat(Vector2(rect.position.x + PAD + group + 8.0, stats_top), group,
		"防", float(row.get("defense", 0.0)),
		float(row.get("defense_ratio", 0.0)), UITokens.DOSSIER_VERDIGRIS, locked)
	_draw_stat(Vector2(rect.position.x + PAD + (group + 8.0) * 2.0, stats_top), group,
		"速", float(row.get("speed", 0.0)),
		float(row.get("speed_ratio", 0.0)), UITokens.DOSSIER_BRASS, locked)
	# ── 行3：军饷 / 供给 / 装备 ─────────────────────────────────────────
	var chips_baseline := rect.position.y + 81.0
	var chips_x := rect.position.x + PAD
	chips_x = _draw_wage(chips_x, chips_baseline, row, locked)
	var equip_width := _equipment_width(row)
	for chip_value in row.get("supply", []):
		if chips_x + 20.0 + equip_width > rect.end.x - PAD:
			break
		var chip: Dictionary = chip_value
		IconCatalog.draw_icon(self, StringName(chip.get("icon", "")),
			Rect2(Vector2(chips_x, chips_baseline - 13.0), Vector2(14.0, 14.0)), ui_alpha * 0.9)
		chips_x += 17.0
	_draw_equipment(chips_x, chips_baseline, rect, row, locked, equip_width)
	# ── 行4：可直接拖动的份额滑轨 ──────────────────────────────────────
	_draw_share_track(index, rect, row, share_bp, accent, ui_alpha)


func _draw_share_track(index: int, rect: Rect2, row: Dictionary, share_bp: int,
		accent: Color, ui_alpha: float) -> void:
	var track := _track_rect(rect)
	var draggable := _can_drag_row(row)
	var hot := index == _hover_track or index == _drag_index
	_rounded_bar(track, Color(UITokens.DOSSIER_TRACK, 0.85), 3.0)
	if draggable:
		var ceiling_ratio := clampf(float(_max_bp_for_row(row)) / 10000.0, 0.0, 1.0)
		if ceiling_ratio < 0.999:
			# 浅亮区标出当前剩余可分配上限，让玩家一眼看出最多能拖到哪里。
			var avail := Rect2(track.position, Vector2(track.size.x * ceiling_ratio, track.size.y))
			_rounded_bar(avail, Color(UITokens.DOSSIER_PAPER, 0.65), 3.0)
	var fill := clampf(float(share_bp) / 10000.0, 0.0, 1.0) * _grow
	if fill > 0.001:
		_rounded_bar(Rect2(track.position, Vector2(track.size.x * fill, track.size.y)),
			Color(accent, ui_alpha), 3.0)
	if draggable and (hot or index == _hover):
		var thumb_x := clampf(track.position.x + track.size.x * fill,
			track.position.x + 5.0, track.end.x - 5.0)
		var thumb_center := Vector2(thumb_x, track.position.y + track.size.y * 0.5)
		draw_circle(thumb_center, 6.0 if hot else 4.5, UITokens.DOSSIER_PAPER)
		draw_arc(thumb_center, 6.0 if hot else 4.5, 0.0, TAU, 16,
			UITokens.DOSSIER_OXBLOOD if index == _drag_index else UITokens.DOSSIER_BRASS, 1.8, true)


func _draw_actions(actions: Array, card_index: int) -> void:
	for entry in actions:
		var rect: Rect2 = entry.rect
		var id := String(entry.id)
		var glyph := "+" if id == "raise" else "−"
		if not bool(entry.get("enabled", true)):
			draw_rect(rect, Color(UITokens.DOSSIER_PAPER_DEEP, 0.25))
			draw_rect(rect, Color(UITokens.DOSSIER_RULE, 0.40), false, 1.0)
			_text(Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + 6.0),
				glyph, 17, Color(UITokens.DOSSIER_INK_MUTED, 0.38),
				"sans_strong", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)
			continue
		var active := id == _hover_action and card_index == _hover
		draw_rect(rect, UITokens.DOSSIER_BRASS if active
			else Color(UITokens.DOSSIER_PAPER, 0.90))
		draw_rect(rect, UITokens.DOSSIER_OXBLOOD if active
			else Color(UITokens.DOSSIER_RULE, 0.80), false, 1.0)
		_text(Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + 6.0),
			glyph, 17,
			UITokens.DOSSIER_PAPER_DEEP if active else UITokens.DOSSIER_INK,
			"sans_strong", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)


func _draw_stat(origin: Vector2, group: float, tag: String, value: float,
		ratio: float, color: Color, locked: bool) -> void:
	var ui_alpha := 0.45 if locked else 1.0
	_text(Vector2(origin.x, origin.y + 12.0), tag, 13,
		Color(UITokens.DOSSIER_INK_MUTED, ui_alpha), "sans_strong")
	var num_x := origin.x + 16.0
	var number_width := 28.0
	_text(Vector2(num_x, origin.y + 12.0), "%.1f" % value, 13,
		Color(UITokens.DOSSIER_INK, ui_alpha), "sans_strong", HORIZONTAL_ALIGNMENT_LEFT,
		number_width)
	var bar_left := num_x + number_width + 2.0
	var bar_width := maxf(12.0, group - (bar_left - origin.x) - 2.0)
	var bar := Rect2(Vector2(bar_left, origin.y + 5.0), Vector2(bar_width, 5.0))
	_rounded_bar(bar, UITokens.DOSSIER_TRACK, 2.0)
	_rounded_bar(Rect2(bar.position, Vector2(bar_width * clampf(ratio, 0.0, 1.0) * _grow, 5.0)),
		Color(color, ui_alpha * 0.85), 2.0)


func _draw_wage(left: float, baseline: float, row: Dictionary, locked: bool) -> float:
	var wage := float(row.get("wage_per_100", 0.0))
	var ui_alpha := 0.45 if locked else 1.0
	if wage <= 0.0:
		_text(Vector2(left, baseline), "军饷待结算", 13,
			Color(UITokens.DOSSIER_INK_MUTED, ui_alpha))
		return left + _text_width("军饷待结算", 13) + 10.0
	var per_person := wage / PER_100
	var text := UITokens.format_compact_number_cn(per_person,
		2 if per_person < 10.0 and absf(per_person - roundf(per_person)) > 0.005 else 0)
	var width := _money_text(Vector2(left, baseline), text, 13,
		Color(UITokens.DOSSIER_INK, ui_alpha), "sans_strong")
	var unit := "/人·日"
	_text(Vector2(left + width + 1.0, baseline), unit, 13,
		Color(UITokens.DOSSIER_INK_MUTED, ui_alpha))
	return left + width + _text_width(unit, 13) + 10.0


func _equipment_width(row: Dictionary) -> float:
	var slots: Array = row.get("equipment", [])
	return float(slots.size()) * 38.0


func _draw_equipment(left: float, baseline: float, rect: Rect2, row: Dictionary,
		locked: bool, needed: float) -> void:
	var slots: Array = row.get("equipment", [])
	if slots.is_empty():
		return
	var right := rect.end.x - PAD
	if left + needed > right:
		return
	var ui_alpha := 0.45 if locked else 1.0
	var cursor := right - needed
	for slot_value in slots:
		var slot: Dictionary = slot_value
		IconCatalog.draw_icon(self, StringName(slot.get("icon", "")),
			Rect2(Vector2(cursor, baseline - 12.0), Vector2(14.0, 14.0)), ui_alpha * 0.9)
		_text(Vector2(cursor + 15.0, baseline), String(slot.get("quality_text", "")), 13,
			Color(UITokens.DOSSIER_INK_MUTED, ui_alpha))
		cursor += 38.0


# ── tooltip ──────────────────────────────────────────────────────────────

static func _tooltip(row: Dictionary, action: String) -> String:
	return UnitDetailSheet.format_tooltip(row, action)
