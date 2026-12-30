extends VBoxContainer

## An optional fold in the first annual chapter. Opening it does not acknowledge
## the report, dismiss other notifications or interrupt the current reader.
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const PAGE := 8
var _review: Dictionary
var _toggle: Button
var _notes: VBoxContainer
var _more: Button
var _next := 0

func setup(review: Dictionary, measure: float) -> void:
	_review = review
	custom_minimum_size.x = measure
	size_flags_horizontal = SIZE_SHRINK_BEGIN
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 12)
	_toggle = _button("CouncilYearToggle", _fold)
	_toggle.tooltip_text = "查看这一年结案的决定、结果和当时的建议"
	add_child(_toggle)
	_notes = VBoxContainer.new()
	_notes.name = "CouncilYearNotes"
	_notes.mouse_filter = MOUSE_FILTER_IGNORE
	_notes.add_theme_constant_override("separation", 16)
	add_child(_notes)
	_notes.hide()
	_caption()

func _button(node_name: String, callback: Callable) -> Button:
	var button := UIControlParts.button()
	button.name = node_name
	button.set_meta(&"ui_sound", &"fold")
	button.focus_mode = FOCUS_ALL
	button.custom_minimum_size.y = maxf(44, TouchUI.units(44.0)) if TouchUI.is_touch() else 44.0
	button.add_theme_font_override("font", UITokens.annual_font("label"))
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_color_override("font_color", UITokens.CHRONICLE_RED)
	button.add_theme_color_override("font_hover_color", UITokens.CHRONICLE_INK)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_PAPER)
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, UITokens.chronicle_button_style(state))
	button.pressed.connect(callback)
	return button

func _line(parent: Control, text: String, color: Color, heading := false) -> void:
	if text.is_empty(): return
	var label := UIControlParts.label()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", UITokens.annual_font("label" if heading else "body"))
	label.add_theme_font_size_override("font_size", 18 if heading else 16)
	label.add_theme_constant_override("line_spacing", 5)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)

func _caption() -> void:
	var mode := "收起" if _notes.visible else "查阅"
	_toggle.text = "%s第 %d 年施政记录" % [mode, int(_review.year) + 1]

func _fold() -> void:
	_notes.visible = not _notes.visible
	_caption()
	if not _notes.visible or _notes.get_child_count() > 0: return
	_line(_notes, "按结案年份汇总，含已归档事项。", UITokens.CHRONICLE_MUTED)
	_line(_notes, "\n".join(_review.summary), UITokens.CHRONICLE_INK)
	if _review.entries.is_empty():
		_line(_notes, "本年明细已全部归档。", UITokens.CHRONICLE_MUTED)
		return
	_more = _button("CouncilYearMore", _append_page)
	_notes.add_child(_more)
	_append_page()

func _append_page() -> void:
	var entries: Array = _review.entries
	for i in range(_next, mini(entries.size(), _next + PAGE)):
		var item: Dictionary = entries[i]
		var block := VBoxContainer.new()
		block.name = "Decision%d" % item.id
		block.add_theme_constant_override("separation", 6)
		block.mouse_filter = MOUSE_FILTER_IGNORE
		_notes.add_child(block)
		_line(block, item.title + ("　永久保留" if item.kept else ""), UITokens.CHRONICLE_RED, true)
		_line(block, item.result, UITokens.CHRONICLE_INK)
		_line(block, item.evidence, UITokens.CHRONICLE_PENCIL_BLUE)
		_next = i + 1
	_notes.move_child(_more, -1)
	_more.visible = _next < entries.size()
	_more.text = "继续查阅（余 %d 件）" % (entries.size() - _next)
