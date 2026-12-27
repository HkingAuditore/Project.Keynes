extends RefCounted

## Shared parts of the three military pages: four type sizes, one row style, one
## selected style, and keyed rows. A daily refresh only changes text; nodes live
## as long as the thing they show, so focus, drafts and scrolling survive.
const INK := UITokens.DOSSIER_INK
const MUTED := UITokens.DOSSIER_INK_MUTED
const OURS := UITokens.DOSSIER_VERDIGRIS
const FOE := UITokens.DOSSIER_OXBLOOD
const WARN := Color("8a5a12")
const PAPER := Color("fbf1d8")
const TITLE := 22
const VALUE := 20
const BODY := 16
const NOTE := 14
const KEY := &"row_key"
const TouchUI := preload("res://scripts/ui/touch_ui.gd")


class Rule extends Control:
	func _init() -> void:
		custom_minimum_size.y = 3
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		MilitaryPaperStyle.wobble_line(self, Vector2(0, 1), Vector2(size.x, 1),
			Color(UITokens.DOSSIER_RULE, 0.45), 1.0, 21, 0.5)


static func new_label(text: String, size: int, color: Color, kind := "body") -> Label:
	var label := UIControlParts.label()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_override("font", UITokens.UI_DISPLAY_FONT if kind == "title"
		else (UITokens.UI_FONT_BOLD if kind == "strong" else UITokens.UI_FONT))
	return label


## A sentence that may wrap instead of pushing its neighbours out of the card.
static func wrapped(text: String, size: int, color: Color, kind := "body") -> Label:
	var label := new_label(text, size, color, kind)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func say(label: Label, text: String, color := INK) -> void:
	label.text = text
	label.add_theme_color_override("font_color", color)


static func button(text: String, primary := false) -> Button:
	var item := UIControlParts.button()
	item.text = text
	item.custom_minimum_size = Vector2(96, maxf(38.0, TouchUI.units(36.0)))
	item.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	item.add_theme_font_size_override("font_size", BODY)
	if not primary:
		item.add_theme_color_override("font_focus_color", INK)
	else:
		item.theme_type_variation = &"PKSealPrimaryButton"
		item.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	return item


## The two shared rows are their own scripts; see military_kit_row/pair.gd.
static func row() -> Button:
	return load("res://scripts/ui/components/military/military_kit_row.gd").new()


static func pair() -> HBoxContainer:
	return load("res://scripts/ui/components/military/military_kit_pair.gd").new()


## One of several exclusive orders. Selected means dark ink, never red.
static func choose(item: Button, on: bool) -> void:
	if item.has_meta("on") and item.get_meta("on") == on:
		return
	item.set_meta("on", on)
	var states := ["normal", "pressed", "hover", "hover_pressed", "disabled"]
	var colors := ["font_focus_color", "font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color",
		"font_disabled_color"]
	if on:
		var ink := paper(INK, 4)
		for state in states:
			item.add_theme_stylebox_override(state, ink)
		for key in colors:
			item.add_theme_color_override(key, PAPER)
	else:
		for state in states:
			item.remove_theme_stylebox_override(state)
		for key in colors:
			item.remove_theme_color_override(key)
		item.add_theme_color_override("font_focus_color", INK)


static func select(width: float) -> OptionButton:
	var item := UIControlParts.option_button()
	item.custom_minimum_size = Vector2(width, maxf(38.0, TouchUI.units(36.0)))
	item.fit_to_longest_item = false
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	item.add_theme_font_size_override("font_size", BODY)
	return item


## `entries` maps a stable identity to its text. An open popup is never rebuilt.
static func options(item: OptionButton, entries: Dictionary, current) -> void:
	if item.get_popup().visible:
		return
	if item.get_meta("entries", {}) != entries:
		item.set_meta("entries", entries.duplicate())
		item.clear()
		for id in entries:
			item.add_item(entries[id])
			item.set_item_metadata(item.item_count - 1, id)
	for index in item.item_count:
		if item.get_item_metadata(index) == current:
			if item.selected != index:
				item.select(index)
			return
	item.select(-1)


static func chosen(item: OptionButton, fallback = 0):
	return item.get_item_metadata(item.selected) if item.selected >= 0 else fallback


static func check(text: String) -> CheckBox:
	var box := UIControlParts.check_box()
	box.text = text
	box.custom_minimum_size.y = maxf(34.0, TouchUI.units(36.0))
	box.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_theme_font_size_override("font_size", BODY)
	box.add_theme_font_override("font", UITokens.UI_FONT_BOLD)
	for state in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
		box.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for key in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		box.add_theme_color_override(key, INK)
	return box


static func paper(color: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12
	style.content_margin_right = 12
	return style


static func sheet() -> MilitaryFramePanel:
	var card := MilitaryFramePanel.new()
	card.content_margin = Vector4(22, 16, 22, 14)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return card


static func hbox(gap: int) -> HBoxContainer:
	var box := UIControlParts.h_box_container()
	box.add_theme_constant_override("separation", gap)
	return box


static func vbox(gap: int) -> VBoxContainer:
	var box := UIControlParts.v_box_container()
	box.add_theme_constant_override("separation", gap)
	return box


static func flow(gap: int) -> HFlowContainer:
	var box := UIControlParts.h_flow_container()
	box.add_theme_constant_override("h_separation", gap)
	box.add_theme_constant_override("v_separation", 6)
	return box


static func scroll(content: Control) -> ScrollContainer:
	var area := UIControlParts.scroll_container()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	area.follow_focus = true
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.add_child(content)
	return area


## Tall windows: the card ends where its content ends instead of stretching a
## hole into its middle. `extra` is what its scroll areas still hide.
static func hug(card: Control, room: float, extra: float) -> void:
	card.custom_minimum_size.y = 0.0
	var need := card.get_combined_minimum_size().y + extra
	var tall := need < room
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if tall else Control.SIZE_EXPAND_FILL
	card.custom_minimum_size.y = need if tall else 0.0


static func hidden_height(area: ScrollContainer) -> float:
	if not area.visible: return 0.0
	return maxf(0.0, (area.get_child(0) as Control).get_combined_minimum_size().y - area.custom_minimum_size.y)


static func gap() -> Control:
	var space := UIControlParts.control()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return space


static func column(label: Label, width: float) -> Label:
	label.custom_minimum_size.x = width
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


## Keep one node per key, in the given order. `update.call(node, key)` runs for
## every row on every refresh; `make` only for keys seen for the first time.
static func rows(box: Container, keys: Array, make: Callable, update: Callable) -> void:
	var live := {}
	for child in box.get_children():
		var key = child.get_meta(KEY) if child.has_meta(KEY) else null
		if key in keys and not live.has(key):
			live[key] = child
		else:
			box.remove_child(child)
			child.queue_free()
	for index in keys.size():
		var key = keys[index]
		var node: Control = live.get(key)
		if node == null:
			node = make.call(key)
			node.set_meta(KEY, key)
			box.add_child(node)
		if node.get_index() != index:
			box.move_child(node, index)
		update.call(node, key)


static func heads(count) -> String:
	return UITokens.format_compact_number_cn(float(count), 2 if int(count) >= 10000 else 0)


static func percent(q16) -> String:
	return "%d%%" % clampi(int(float(q16) * 100.0 / 65536.0), 0, 100)


static func signed(value: float, digits := 0) -> String:
	return ("+" if value >= 0 else "－") + UITokens.format_compact_number_cn(absf(value), digits)


## Ratios are presentation only. A missing value has no track.
class Gauge extends Control:
	var fraction := -1.0
	var ink := OURS

	func _init(width := 60) -> void:
		custom_minimum_size = Vector2(width, 12)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func display(value: float, color := OURS) -> void:
		if fraction == value and ink == color: return
		fraction = value
		ink = color
		queue_redraw()

	func _draw() -> void:
		if fraction < 0: return
		var track := Rect2(0, 2, size.x, 8)
		draw_rect(track, Color(INK, 0.15))
		track.size.x *= clampf(fraction, 0.0, 1.0)
		if track.size.x > 0: draw_rect(track, ink)
		for i in range(1, 4):
			var x := floorf(size.x * i / 4.0)
			draw_line(Vector2(x, 2), Vector2(x, 10), Color(PAPER, 0.7))


static func illustrate(item: Button, key: StringName) -> void:
	item.icon = IconCatalog.texture_for_key(key)
	item.add_theme_constant_override("icon_max_width", 23)


static func metric(key: String, hint: String, width := 0) -> HBoxContainer:
	var box := hbox(5)
	box.custom_minimum_size.x = width
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	box.tooltip_text = hint
	var badge := MilitaryPaperStyle.sticker(key, 26)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(badge)
	var value := new_label("", BODY, INK, "strong")
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(value)
	return box
