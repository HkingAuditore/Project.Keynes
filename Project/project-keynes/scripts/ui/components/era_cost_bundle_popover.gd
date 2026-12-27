extends PanelContainer

## 时代晋升物资组合悬停卡片：在鼠标悬停物资小签时立即展示组合内包含的全部可计入物资（图标 + 名称）。
## 刻意不写 class_name，由 EraAdvancementPanel preload 挂载；纯只读展示、不拦截鼠标、无滚动容器。

const EDGE_MARGIN := 12.0
const ANCHOR_GAP := 8.0
const MIN_WIDTH := 240.0
const MAX_WIDTH := 420.0
const ICON_SIZE := 18.0

var _root: VBoxContainer
var _pill_style: StyleBoxFlat
var _current_title := ""
var _current_items: Array[Dictionary] = []


func _init() -> void:
	name = "EraCostBundlePopover"
	top_level = true
	z_index = 45
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	custom_minimum_size = Vector2(MIN_WIDTH, 0.0)
	_build_styles()
	_root = UIControlParts.v_box_container()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_theme_constant_override("separation", 7)
	add_child(_root)


func _build_styles() -> void:
	var surface := StyleBoxFlat.new()
	surface.bg_color = UITokens.DOSSIER_PAPER
	surface.border_color = Color(UITokens.DOSSIER_BRASS, 0.85)
	surface.set_border_width_all(1)
	surface.set_corner_radius_all(6)
	surface.content_margin_left = 12.0
	surface.content_margin_right = 12.0
	surface.content_margin_top = 10.0
	surface.content_margin_bottom = 10.0
	surface.shadow_color = Color(0.18, 0.12, 0.06, 0.28)
	surface.shadow_size = 10
	surface.shadow_offset = Vector2(0, 4)
	surface.anti_aliasing = true
	add_theme_stylebox_override("panel", surface)

	_pill_style = StyleBoxFlat.new()
	_pill_style.bg_color = UITokens.DOSSIER_PAPER_SHADE
	_pill_style.border_color = Color(UITokens.DOSSIER_RULE, 0.55)
	_pill_style.set_border_width_all(1)
	_pill_style.set_corner_radius_all(4)
	_pill_style.content_margin_left = 7.0
	_pill_style.content_margin_right = 8.0
	_pill_style.content_margin_top = 4.0
	_pill_style.content_margin_bottom = 4.0
	_pill_style.anti_aliasing = true


func show_cost(row: Dictionary, anchor_global: Rect2, viewport_rect: Rect2) -> void:
	_clear_content()
	_current_title = String(row.get("name", ""))
	var candidates: Array = row.get("candidates", [])
	_append_cost_section(row, candidates, true)
	_present_near(anchor_global, viewport_rect)


func show_overflow(rows: Array, anchor_global: Rect2, viewport_rect: Rect2) -> void:
	_clear_content()
	_current_title = "其余晋升物资"
	for i in range(rows.size()):
		if i > 0:
			var sep := UIControlParts.color_rect()
			sep.custom_minimum_size = Vector2(0.0, 1.0)
			sep.color = Color(UITokens.DOSSIER_RULE, 0.45)
			sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_root.add_child(sep)
		var row: Dictionary = rows[i]
		_append_cost_section(row, row.get("candidates", []), false)
	_present_near(anchor_global, viewport_rect)


func hide_popover() -> void:
	visible = false
	_current_title = ""
	_current_items.clear()


func current_title() -> String:
	return _current_title


func current_items() -> Array[Dictionary]:
	return _current_items


func _clear_content() -> void:
	_current_items.clear()
	for child in _root.get_children():
		_root.remove_child(child)
		child.queue_free()


func _append_cost_section(row: Dictionary, candidates: Array, show_bar: bool) -> void:
	var done := bool(row.get("done", false))
	var is_sig := bool(row.get("era_signature", false))
	var header := UIControlParts.h_box_container()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 10)
	_root.add_child(header)

	var title := UIControlParts.label()
	title.text = ("◆ " if is_sig else "") + String(row.get("name", ""))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color",
		UITokens.DOSSIER_BRASS.darkened(0.25) if is_sig else UITokens.DOSSIER_INK)
	header.add_child(title)

	var readout := UIControlParts.label()
	readout.text = "国库 %s / 需求 %s" % [String(row.get("stock_text", "0")),
		String(row.get("required_text", "0"))]
	readout.add_theme_font_override("font", UITokens.dossier_font("numeral"))
	readout.add_theme_font_size_override("font_size", 13)
	readout.add_theme_color_override("font_color",
		UITokens.DOSSIER_VERDIGRIS if done else UITokens.DOSSIER_INK_SOFT)
	header.add_child(readout)

	if show_bar:
		var track := UIControlParts.control()
		track.custom_minimum_size = Vector2(0.0, 3.0)
		track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ratio := clampf(float(row.get("ratio", 0.0)), 0.0, 1.0)
		var fill_color := UITokens.DOSSIER_VERDIGRIS if done else UITokens.DOSSIER_BRASS
		track.draw.connect(func() -> void:
			track.draw_rect(Rect2(Vector2.ZERO, track.size), UITokens.DOSSIER_TRACK)
			if ratio > 0.0:
				track.draw_rect(Rect2(Vector2.ZERO, Vector2(track.size.x * ratio, track.size.y)),
					fill_color))
		_root.add_child(track)

	if candidates.size() > 1:
		var caption := UIControlParts.label()
		caption.text = ("本时代新产 · 仅计入以下同代代表产品（共 %d 种可互替）" if is_sig \
			else "配套物资组合 · 以下任意物资均可计入（共 %d 种）") % candidates.size()
		caption.add_theme_font_override("font", UITokens.dossier_font("sans"))
		caption.add_theme_font_size_override("font_size", 12)
		caption.add_theme_color_override("font_color",
			UITokens.DOSSIER_BRASS.darkened(0.22) if is_sig else UITokens.DOSSIER_INK_MUTED)
		_root.add_child(caption)

		var grid := UIControlParts.grid_container()
		grid.columns = 1 if candidates.size() <= 2 else (2 if candidates.size() <= 6 else 3)
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 5)
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_root.add_child(grid)

		for raw in candidates:
			var item: Dictionary = raw
			_current_items.append(item)
			grid.add_child(_build_good_pill(item))
	else:
		if is_sig:
			var sig_note := UIControlParts.label()
			sig_note.text = "本时代新产 · 须由本时代最新工艺生产，不接受旧物资替代"
			sig_note.add_theme_font_override("font", UITokens.dossier_font("sans"))
			sig_note.add_theme_font_size_override("font_size", 12)
			sig_note.add_theme_color_override("font_color", UITokens.DOSSIER_BRASS.darkened(0.22))
			_root.add_child(sig_note)
		var good_id := String(row.get("good_id", ""))
		if not good_id.is_empty():
			var single := {
				"good_id": good_id,
				"name": String(row.get("name", good_id)),
				"icon": StringName(row.get("icon", IconCatalog.good_semantic(good_id))),
			}
			_current_items.append(single)
	if show_bar:
		for text in row.get("route_notes", PackedStringArray()):
			var note := UIControlParts.label()
			note.text = text
			note.mouse_filter = Control.MOUSE_FILTER_IGNORE
			note.custom_minimum_size.x = 292.0
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.add_theme_font_override("font", UITokens.dossier_font("sans"))
			note.add_theme_font_size_override("font_size", 13)
			note.add_theme_color_override("font_color", UITokens.DOSSIER_INK_SOFT)
			_root.add_child(note)


func _build_good_pill(item: Dictionary) -> PanelContainer:
	var pill := UIControlParts.panel_container()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pill.add_theme_stylebox_override("panel", _pill_style)

	var hbox := UIControlParts.h_box_container()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 6)
	pill.add_child(hbox)

	var icon := IconBadge.new()
	icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.set_semantic(StringName(item.get("icon", &"system.unknown")))
	hbox.add_child(icon)

	var label := UIControlParts.label()
	label.text = String(item.get("name", ""))
	label.add_theme_font_override("font", UITokens.dossier_font("sans"))
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	hbox.add_child(label)

	return pill


func _present_near(anchor_global: Rect2, viewport_rect: Rect2) -> void:
	visible = true
	reset_size()
	var desired := get_combined_minimum_size()
	var card_w := clampf(desired.x, MIN_WIDTH, MAX_WIDTH)
	size = Vector2(card_w, desired.y)
	var x := anchor_global.position.x + (anchor_global.size.x - size.x) * 0.5
	x = clampf(x, viewport_rect.position.x + EDGE_MARGIN,
		maxf(viewport_rect.position.x + EDGE_MARGIN, viewport_rect.end.x - EDGE_MARGIN - size.x))
	var y := anchor_global.end.y + ANCHOR_GAP
	if y + size.y > viewport_rect.end.y - EDGE_MARGIN:
		y = anchor_global.position.y - ANCHOR_GAP - size.y
	y = clampf(y, viewport_rect.position.y + EDGE_MARGIN,
		maxf(viewport_rect.position.y + EDGE_MARGIN, viewport_rect.end.y - EDGE_MARGIN - size.y))
	position = Vector2(roundf(x), roundf(y))
