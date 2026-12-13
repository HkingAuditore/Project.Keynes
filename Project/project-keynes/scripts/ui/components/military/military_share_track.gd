extends HSlider

## Native keyboard, pointer and focus behaviour; pencil marks instead of a chrome rail.
var ink: Color
var index: int
var in_drag := false


func setup(unit: int) -> void:
	index = unit
	var inks := [UITokens.DOSSIER_OXBLOOD, UITokens.DOSSIER_VERDIGRIS, UITokens.DOSSIER_SLATE, UITokens.DOSSIER_UMBER]
	ink = inks[index % inks.size()]
	custom_minimum_size = Vector2(62, 34)
	size_flags_horizontal = SIZE_EXPAND_FILL
	scrollable = false
	tooltip_text = "拖动或用方向键调整百分比。其余兵种按原比例分配剩余人数。"
	for key in ["slider", "grabber_area", "grabber_area_highlight"]:
		add_theme_stylebox_override(key, StyleBoxEmpty.new())
	var blank := ImageTexture.create_from_image(Image.create_empty(18, 18, false, Image.FORMAT_RGBA8))
	for key in ["grabber", "grabber_highlight", "grabber_disabled"]:
		add_theme_icon_override(key, blank)
	drag_started.connect(func(): in_drag = true)
	drag_ended.connect(func(_changed):
		in_drag = false
		remove_meta("basis")
		remove_meta("parts"))


func _draw() -> void:
	var start := Vector2(9, floorf(size.y / 2))
	var span := Vector2(size.x - 18, 0)
	var tip := start + span * ratio
	MilitaryPaperStyle.wobble_line(self, start, start + span, UITokens.DOSSIER_TRACK, 6, index)
	for i in 5:
		var tick := start + span * (i / 4.0)
		draw_line(tick - Vector2(0, 6), tick + Vector2(0, 6), Color(ink, 0.45), 1)
	MilitaryPaperStyle.wobble_line(self, start, tip, ink, 7, index, 1.0)
	MilitaryPaperStyle.wobble_line(self, start + Vector2(1, 5), tip + Vector2(0, 3), Color(ink, 0.65), 1.5, index + 31)
	if editable:
		draw_circle(tip + Vector2(1, 2), 9, Color(0.2, 0.1, 0, 0.22), true, -1, true)
		draw_circle(tip, 9, Color("fff0c9"), true, -1, true)
		draw_arc(tip, 7, -0.4, TAU, 16, ink, 2.5, true)
		draw_circle(tip, 3, ink, true, -1, true)
