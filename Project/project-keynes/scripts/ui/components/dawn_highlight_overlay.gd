extends Control

## 河谷黎明高对比动态高亮层：绘制 UI 双层脉冲框、弹跳指向箭头、地图脉冲圈与城市名标签。
const BUBBLE_BG := Color("231c15", 0.96)
const BUBBLE_BORDER := Color("ffca52")
const HIGHLIGHT_OUTER := Color("ffcf48")
const HIGHLIGHT_INNER := Color("ffdc5e")
const HIGHLIGHT_INK := Color("1f150c", 0.92)
const TEXT_PRIMARY := Color("fff5d8")
const TEXT_REASON := Color("dfd0b6")
const TEXT_CUE := Color("f2cb72")
const TEXT_MUTED := Color("bfa988")

var coach


static func build_bubble(host) -> void:
	var panel := PanelContainer.new()
	panel.name = "DawnBubble"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(248, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = BUBBLE_BG
	style.border_color = BUBBLE_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 14
	style.content_margin_right = 12
	style.content_margin_top = 9
	style.content_margin_bottom = 11
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 10
	style.shadow_offset = Vector2(0, 4)
	panel.add_theme_stylebox_override("panel", style)
	host.book.add_child(panel)
	host.bubble_panel = panel

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	host._bubble_box = box

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_child(top_row)

	var chapter := Label.new()
	chapter.add_theme_font_override("font", UITokens.dossier_font("sans"))
	chapter.add_theme_font_size_override("font_size", 11)
	chapter.add_theme_color_override("font_color", TEXT_MUTED)
	chapter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chapter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(chapter)
	host.chapter_label = chapter

	var corner := HBoxContainer.new()
	corner.add_theme_constant_override("separation", 2)
	corner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top_row.add_child(corner)

	host._skip_btn = make_corner_button("跳过", host._on_skip_pressed)
	host._skip_btn.tooltip_text = "跳过当前这一步"
	corner.add_child(host._skip_btn)

	host._close_btn = make_corner_button("×", host._on_close_pressed)
	host._close_btn.tooltip_text = "收起引导（可随时从角落恢复）"
	corner.add_child(host._close_btn)

	var instr := Label.new()
	instr.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	instr.add_theme_font_size_override("font_size", 16)
	instr.add_theme_color_override("font_color", TEXT_PRIMARY)
	instr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	instr.custom_minimum_size.x = 200
	box.add_child(instr)
	host.instruction = instr
	host.bubble = instr

	var reason := Label.new()
	reason.add_theme_font_override("font", UITokens.dossier_font("sans"))
	reason.add_theme_font_size_override("font_size", 13)
	reason.add_theme_color_override("font_color", TEXT_REASON)
	reason.add_theme_constant_override("line_spacing", 2)
	reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reason.hide()
	box.add_child(reason)
	host.reason_label = reason

	var data := Label.new()
	data.add_theme_font_override("font", UITokens.dossier_font("sans"))
	data.add_theme_font_size_override("font_size", 13)
	data.add_theme_color_override("font_color", HIGHLIGHT_INNER)
	data.add_theme_constant_override("line_spacing", 3)
	data.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	data.hide()
	box.add_child(data)
	host.data_label = data

	var cue := Label.new()
	cue.add_theme_font_override("font", UITokens.dossier_font("sans"))
	cue.add_theme_font_size_override("font_size", 12)
	cue.add_theme_color_override("font_color", TEXT_CUE)
	cue.add_theme_constant_override("line_spacing", 2)
	cue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cue.hide()
	box.add_child(cue)
	host.cue_label = cue

	host.primary = make_action_button("", host._act, true)
	host.primary.button_down.connect(func(): host.pressed_action = host.action)
	host.primary.hide()
	box.add_child(host.primary)

	host.restore_tax_btn = make_action_button("恢复调整前的税率", host._restore_tax, false)
	host.restore_tax_btn.hide()
	box.add_child(host.restore_tax_btn)

	var dec := HBoxContainer.new()
	dec.add_theme_constant_override("separation", 8)
	dec.add_child(make_action_button("再投资一次", host._decide.bind("build"), true))
	dec.add_child(make_action_button("先查税负", host._decide.bind("treasury"), false))
	dec.hide()
	box.add_child(dec)
	host._decision_row = dec

	var ans := HBoxContainer.new()
	ans.add_theme_constant_override("separation", 6)
	for label_text in ["需求多", "供给多", "一样多"]:
		var choice := make_action_button(label_text, host._answer.bind(ans.get_child_count()), false)
		choice.button_down.connect(func(): host.pressed_question = host.shown_question.duplicate())
		ans.add_child(choice)
	ans.hide()
	box.add_child(ans)
	host.answers = ans
	panel.hide()


static func build_offscreen_button(host) -> void:
	var btn := Button.new()
	btn.name = "DawnOffscreenArrow"
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	btn.add_theme_font_size_override("font_size", 15)
	for state in ["normal", "hover", "pressed"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color("3a2b18", 0.96) if state != "hover" else Color("523c1f", 0.98)
		st.border_color = HIGHLIGHT_INNER
		st.set_border_width_all(2)
		st.set_corner_radius_all(18)
		st.content_margin_left = 14
		st.content_margin_right = 14
		st.content_margin_top = 7
		st.content_margin_bottom = 7
		btn.add_theme_stylebox_override(state, st)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		btn.add_theme_color_override(c, TEXT_PRIMARY)
	btn.pressed.connect(host._on_offscreen_pressed)
	btn.hide()
	host.book.add_child(btn)
	host.offscreen_btn = btn


static func make_corner_button(text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", UITokens.dossier_font("sans"))
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", TEXT_MUTED)
	btn.add_theme_color_override("font_hover_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_pressed_color", HIGHLIGHT_INNER)
	for state in ["normal", "hover", "pressed", "focus"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color.TRANSPARENT if state == "normal" else Color("ffffff", 0.12)
		st.set_corner_radius_all(4)
		st.content_margin_left = 5
		st.content_margin_right = 5
		st.content_margin_top = 2
		st.content_margin_bottom = 2
		btn.add_theme_stylebox_override(state, st)
	btn.pressed.connect(callback)
	return btn


static func make_action_button(text: String, callback: Callable, emphasized: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size.y = 36
	btn.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	btn.add_theme_font_size_override("font_size", 14)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var st := StyleBoxFlat.new()
		if emphasized:
			st.bg_color = Color("b63a2b") if state == "normal" else (Color("cc4736") if state == "hover" else Color("8f2c20"))
			st.border_color = HIGHLIGHT_INNER
		else:
			st.bg_color = Color("3a2f24") if state == "normal" else (Color("4e4031") if state == "hover" else Color("2c231b"))
			st.border_color = Color("8f7958")
		st.set_border_width_all(1)
		st.set_corner_radius_all(6)
		st.content_margin_left = 10
		st.content_margin_right = 10
		st.content_margin_top = 5
		st.content_margin_bottom = 5
		btn.add_theme_stylebox_override(state, st)
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		btn.add_theme_color_override(c, TEXT_PRIMARY)
	btn.pressed.connect(callback)
	return btn


func _ready() -> void:
	name = "DawnHighlightOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if coach == null or not coach._is_active():
		return
	var pulse := 0.5 + 0.5 * sin(coach._pulse_time * 5.2)
	var bounce := 6.0 * absf(sin(coach._pulse_time * 5.2))
	if UIAnimation.reduced_motion():
		pulse = 0.7
		bounce = 0.0

	var local_xform: Transform2D = get_global_transform_with_canvas().affine_inverse()

	# 1. 高对比双层脉冲 UI 高亮框
	if coach._has_highlight and coach._highlight_rect.has_area():
		var r := Rect2(local_xform * coach._highlight_rect.position, coach._highlight_rect.size)
		var glow_expand := 3.0 + pulse * 6.0
		var glow_color := Color(HIGHLIGHT_OUTER.r, HIGHLIGHT_OUTER.g, HIGHLIGHT_OUTER.b, 0.22 + 0.35 * (1.0 - pulse))
		draw_rect(r.grow(glow_expand), glow_color, false, 4.0)
		draw_rect(r.grow(2.0), HIGHLIGHT_INK, false, 5.5)
		draw_rect(r.grow(1.0), HIGHLIGHT_INNER, false, 3.0)
		_draw_corner_ticks(r.grow(3.0), HIGHLIGHT_INNER)

	# 2. 地图地块双层脉冲圈 + 弹跳向下箭头 + 真实城市名标签
	if not coach.pins.is_empty():
		var markers = coach.ui.get_node_or_null("UIRoot/HUDLayer/DecisionMarkerLayer")
		if markers != null:
			var font := UITokens.dossier_font("sans_strong")
			var previous := Vector2.INF
			for cell in coach.pins:
				if cell < 0 or cell >= coach.ui._map.explored_arr.size() or not coach.ui._map.explored_arr[cell]:
					continue
				var center: Vector2 = local_xform * markers._screen_center(cell)
				if not Rect2(Vector2.ZERO, size).has_point(center):
					continue
				if previous.is_finite() and coach.last_step == "land":
					for direction in 6:
						if coach.ui._map.neighbor_index(coach.guide.home, direction) == cell:
							draw_dashed_line(previous, center, HIGHLIGHT_INNER, 3.5, 8.0)
				previous = center
				var outer_r := 36.0 + pulse * 12.0
				var outer_col := Color(HIGHLIGHT_OUTER.r, HIGHLIGHT_OUTER.g, HIGHLIGHT_OUTER.b, 0.65 * (1.0 - pulse * 0.6))
				draw_arc(center, outer_r, 0, TAU, 48, outer_col, 3.5, true)
				draw_arc(center, 34.0, 0, TAU, 48, HIGHLIGHT_INK, 7.0, true)
				draw_arc(center, 34.0, 0, TAU, 48, HIGHLIGHT_INNER, 3.5, true)
				_draw_pointer_arrow(center + Vector2(0, -40.0 - bounce), Vector2.DOWN)
				var label_text: String = coach.pins[cell]
				var width: float = font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
				var pos := center + Vector2(-width * 0.5, 56.0)
				var tag_rect := Rect2(pos - Vector2(9, 17), Vector2(width + 18, 25))
				draw_rect(tag_rect, BUBBLE_BG)
				draw_rect(tag_rect, BUBBLE_BORDER, false, 1.5)
				draw_string(font, pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, TEXT_PRIMARY)

	# 3. 气泡与目标之间的弹跳指向箭头
	if coach._has_arrow and coach._arrow_dir.length_squared() > 0.1 and coach._has_highlight:
		var tip: Vector2 = local_xform * coach._arrow_tip - coach._arrow_dir * bounce
		_draw_pointer_arrow(tip, coach._arrow_dir)


func _draw_corner_ticks(r: Rect2, color: Color) -> void:
	var arm := minf(10.0, minf(r.size.x, r.size.y) * 0.3)
	var corners := [
		[r.position, Vector2(arm, 0), Vector2(0, arm)],
		[Vector2(r.end.x, r.position.y), Vector2(-arm, 0), Vector2(0, arm)],
		[Vector2(r.position.x, r.end.y), Vector2(arm, 0), Vector2(0, -arm)],
		[r.end, Vector2(-arm, 0), Vector2(0, -arm)],
	]
	for c in corners:
		draw_line(c[0], c[0] + c[1], color, 3.0)
		draw_line(c[0], c[0] + c[2], color, 3.0)


func _draw_pointer_arrow(tip: Vector2, dir: Vector2) -> void:
	var d := dir.normalized()
	var perp := Vector2(-d.y, d.x)
	var base := tip - d * 13.0
	var pts := PackedVector2Array([tip, base + perp * 9.0, base - perp * 9.0])
	var outline_pts := PackedVector2Array([tip + d * 2.0, base - d * 1.5 + perp * 11.0, base - d * 1.5 - perp * 11.0])
	draw_colored_polygon(outline_pts, HIGHLIGHT_INK)
	draw_colored_polygon(pts, HIGHLIGHT_INNER)
