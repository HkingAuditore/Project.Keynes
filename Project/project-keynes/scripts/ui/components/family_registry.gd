extends PopupPanel
## National register: one committed country view. A row always represents a specific branch.
const Copy = preload("res://scripts/family/family_build_copy.gd")
const Row = preload("res://scenes/ui/family_registry_row.tscn")
const INK := Color("412b20")
const RUST := Color("934127")
const TEAL := Color("245c57")
const PAGE := 9
const PinAction = preload("res://scripts/ui/components/family_pin_action.gd")
signal action(kind: String, branch: Dictionary)
@onready var query: LineEdit = $Book/Filters/Query
@onready var direction: OptionButton = $Book/Filters/Direction
@onready var state: OptionButton = $Book/Filters/State
@onready var count: Label = $Book/Top/Count
@onready var footer: Label = $Book/Bar/Footer
@onready var previous: Button = $Book/Bar/Previous
@onready var next: Button = $Book/Bar/Next
@onready var entries: VBoxContainer = $Book/Scroll/Entries
@onready var history: Label = $Book/History
var rows: Array = []
var filtered: Array = []
var controls: Array[Dictionary] = []
var pinned := {}
var page := 0
var day := -1
var serial := -1
var _version := ""

func paper(fill: Color, border: Color, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(margin)
	return s

func label(item: Label, title: String, width: int, color: Color = INK, font_size: int = 15) -> Label:
	item.text = title
	item.custom_minimum_size.x = width
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.add_theme_color_override("font_color", color)
	item.add_theme_font_size_override("font_size", font_size)
	item.mouse_filter = Control.MOUSE_FILTER_PASS
	return item

# Preserve the compact pin board skin independently of this book.
func pin_theme() -> Theme:
	var skin := Theme.new()
	skin.set_color("font_color", "Button", INK)
	skin.set_color("font_hover_color", "Button", RUST)
	skin.set_color("font_pressed_color", "Button", TEAL)
	skin.set_color("font_focus_color", "Button", INK)
	skin.set_color("font_disabled_color", "Button", Color("887965"))
	skin.set_stylebox("normal", "Button", paper(Color("fff4df"), Color("b79b72"), 7))
	skin.set_stylebox("hover", "Button", paper(Color("fff9ec"), Color("976239"), 7))
	skin.set_stylebox("pressed", "Button", paper(Color("ead4ae"), Color("98613c"), 7))
	skin.set_stylebox("disabled", "Button", paper(Color("dfd3bc"), Color("c9b698"), 7))
	skin.set_stylebox("focus", "Button", paper(Color.TRANSPARENT, TEAL, 7))
	return skin

func _ready() -> void:
	var book: VBoxContainer = $Book
	book.add_theme_constant_override("separation", 8)
	label($Book/Top/Title, "全国族谱", 132, INK, 30)
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.add_theme_color_override("font_color", INK)
	var close: Button = $Book/Top/Close
	close.text = "×"
	close.tooltip_text = "关闭"
	close.pressed.connect(hide)
	query.placeholder_text = "搜索族谱"
	query.clear_button_enabled = true
	query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	direction.add_item("全部方向")
	for text in Copy.THEMES: direction.add_item(text)
	for text in ["全部分支", "可派遣", "有协作来源", "效果生效中", "尚缺协作", "已钉选", "协助其他家族"]: state.add_item(text)
	query.text_changed.connect(reset_filter)
	direction.item_selected.connect(reset_filter)
	state.item_selected.connect(reset_filter)
	var scroll: ScrollContainer = $Book/Scroll
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in PAGE: controls.append(make_row(i))
	history.add_theme_color_override("font_color", TEAL)
	history.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	history.mouse_filter = Control.MOUSE_FILTER_PASS
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_theme_color_override("font_color", INK)
	previous.text = "上一页"
	next.text = "下一页"
	previous.pressed.connect(change_page.bind(-1))
	next.pressed.connect(change_page.bind(1))
	about_to_popup.connect(render)
	popup_hide.connect(func():
		_version = ""
		$Book.stop_turn()
		for c in controls: $Book.reset_crest(c.seal))

func make_row(index: int) -> Dictionary:
	var sheet := Row.instantiate() as PanelContainer
	sheet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sheet.add_theme_stylebox_override("panel", $Book.slips[index % 2])
	entries.add_child(sheet)
	var line := sheet.get_node("Line") as Container
	var seal := line.get_node("Seal") as Control
	seal.custom_minimum_size = Vector2(60, 46)
	var title := label(line.get_node("Identity/Title"), "", 170, INK, 17)
	var place := label(line.get_node("Identity/Place"), "", 170, RUST, 14)
	var rules := line.get_node("Rules") as VBoxContainer
	rules.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var abilities := label(line.get_node("Rules/Abilities"), "", 260, TEAL, 15)
	abilities.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	abilities.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	abilities.custom_minimum_size.y = abilities.get_line_height()
	var progress := label(line.get_node("Rules/Progress"), "", 260, INK, 14)
	progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	progress.max_lines_visible = 2
	var buttons := {}
	var actions := {"钉选":"Pin", "定位":"Locate", "档案":"Archive", "布局":"Plan"}
	for key in actions:
		var btn := line.get_node(actions[key]) as Button
		btn.text = key
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.pressed.connect(choose.bind(index, key))
		buttons[key] = btn
	$Book.bind_row(line)
	return {"sheet":sheet, "line":line, "title":title, "place":place, "seal":seal, "abilities":abilities, "progress":progress, "buttons":buttons}

func choose(index: int, kind: String) -> void:
	var position_in_list := page * PAGE + index
	if position_in_list >= filtered.size(): return
	var branch: Dictionary = filtered[position_in_list]
	if kind != "钉选": hide()
	action.emit(kind, branch)

func reset_filter(_value: Variant) -> void:
	page = 0
	entries.get_parent().scroll_vertical = 0
	render()

func change_page(delta: int) -> void:
	entries.get_parent().scroll_vertical = 0
	page += delta
	render()
	$Book.turn_page(delta)

func _purge_rows() -> void:
	for row in controls:
		row.sheet.hide()
		for item in [row.title, row.place, row.abilities, row.progress]:
			item.text = ""
			item.tooltip_text = ""

func reset_world() -> void:
	hide()
	day = -1
	serial = -1
	pinned.clear()
	_version = ""
	rows.clear()
	_purge_rows()
	filtered.clear()
	page = 0
	query.clear()
	direction.select(0)
	state.select(0)
	history.text = ""
	history.tooltip_text = ""

func _apply_responsive_metrics(narrow: bool) -> void:
	$Book.apply_compact(narrow)
	var id_w := 132.0 if narrow else 170.0
	var rules_w := 160.0 if narrow else 260.0
	var seal_sz := Vector2(48, 40) if narrow else Vector2(60, 46)
	var pin_w := 74.0 if narrow else 82.0
	var btn_w := 54.0 if narrow else 62.0
	for c in controls:
		(c.seal as Control).custom_minimum_size = seal_sz
		(c.title as Control).custom_minimum_size.x = id_w
		(c.place as Control).custom_minimum_size.x = id_w
		(c.abilities as Control).custom_minimum_size.x = rules_w
		(c.progress as Control).custom_minimum_size.x = rules_w
		for key in c.buttons:
			(c.buttons[key] as Control).custom_minimum_size.x = pin_w if key == "钉选" else btn_w


func show_book() -> void:
	var screen := ViewportProfile.safe_size_for(self)
	if screen.x <= 1.0 or screen.y <= 1.0:
		screen = get_parent().get_viewport().get_visible_rect().size
	var narrow := ViewportProfile.is_portrait_size(screen) or screen.x < 920.0
	_apply_responsive_metrics(narrow)
	var pad_x := 16.0 if narrow else 42.0
	var pad_y := 24.0 if narrow else 60.0
	popup_centered_clamped(Vector2i(int(minf(1180.0, maxf(280.0, screen.x - pad_x))),
		int(minf(820.0, maxf(320.0, screen.y - pad_y)))), 0.96)
	$Book.turn_page(1)
	query.call_deferred("grab_focus")

func present(view: Dictionary, pins: Dictionary, notes: Array[String]) -> void:
	if not view.get("ok", false) or int(view.day) < day: return
	var incoming := int(view.get("read_view_serial", 0))
	if view.day == day and incoming < serial: return
	serial = incoming
	pinned = PinAction.cells(pins)
	history.text = notes[0] if not notes.is_empty() else ""
	history.visible = not notes.is_empty()
	history.tooltip_text = "\n".join(notes) if notes.size() > 1 else ""
	var stamp := str([view.country_handle, view.day, view.get("read_view_serial", 0), pinned])
	if stamp == _version: return
	_version = stamp
	day = view.day
	rows = view.branches.duplicate()
	rows.sort_custom(func(a, b): return a.stable_id < b.stable_id if a.stable_id != b.stable_id else a.cell < b.cell)
	render()

func accepts(row: Dictionary, text: String) -> bool:
	var tags := PackedStringArray()
	for key in row.effect_keys:
		var theme_index := Copy.theme_index(key)
		if theme_index >= 0: tags.append(Copy.THEMES[theme_index])
	if direction.selected > 0 and not tags.has(Copy.THEMES[direction.selected - 1]): return false
	var linked := false
	var missing := false
	for rule: Dictionary in row.build.rows:
		linked = linked or rule.provider != 0
		missing = missing or rule.provider == 0
	match state.selected:
		1: if row.dispatchable <= 0: return false
		2: if not linked: return false
		3: if not Copy.has_active(row.build): return false
		4: if not missing: return false
		5: if pinned.get(row.stable_id, -1) != row.cell: return false
		6: if row.build.get("assists", []).is_empty(): return false
	if text.is_empty(): return true
	var words := Copy.branch_terms(row)
	for term in text.split(" ", false):
		if not words.contains(term): return false
	return true

func _overflow_label(item: Label) -> String:
	var width := item.get_theme_font("font").get_string_size(item.text, HORIZONTAL_ALIGNMENT_LEFT, -1, item.get_theme_font_size("font_size")).x
	return item.text if width > item.custom_minimum_size.x else ""

func render() -> void:
	filtered.clear()
	var houses := {}
	var text := query.text.strip_edges().to_lower()
	for row: Dictionary in rows:
		if accepts(row, text):
			filtered.append(row)
			houses[row.stable_id] = true
	$Book/Empty.visible = filtered.is_empty()
	$Book/Empty.text = "载入中…" if day < 0 else ("尚未立族" if rows.is_empty() else "无匹配分支")
	var pages := maxi(1, ceili(filtered.size() / float(PAGE)))
	page = clampi(page, 0, pages - 1)
	count.text = "" if filtered.is_empty() else "%d 家族" % houses.size()
	if houses.size() != filtered.size(): count.text += " · %d 分支" % filtered.size()
	$Book/Bar.visible = pages > 1
	footer.text = "%d / %d" % [page + 1, pages] if pages > 1 else ""
	previous.disabled = page == 0
	next.disabled = page + 1 >= pages
	var shown_traits := {}
	for i in controls.size():
		var c := controls[i]
		var n := page * PAGE + i
		c.sheet.visible = n < filtered.size()
		if n >= filtered.size(): continue
		var row: Dictionary = filtered[n]
		var selected: bool = pinned.get(row.stable_id,-1) == row.cell
		var paper_index := 2 if selected else i % 2
		if c.sheet.get_theme_stylebox("panel") != $Book.slips[paper_index]:
			c.sheet.add_theme_stylebox_override("panel", $Book.slips[paper_index])
		c.buttons["钉选"].theme_type_variation = &"RegisterPKPrimaryButton" if selected else &"RegisterPKHUDButton"
		c.seal.configure({"stable_id":row.stable_id, "prestige_level":row.prestige})
		c.title.text = "%s · %s" % [row.name, Copy.ROMAN[row.prestige - 1] if row.prestige in range(1, 6) else "未晋升"]
		c.place.text = "%s · 可派 %d" % [row.city, row.dispatchable]
		var summary := Copy.compact_branch(row.names, row.descriptions, row.get("preview", []), row.prestige, row.build, row.get("effect_keys", []))
		if state.selected == 3 and summary.rules.size() == 1 and row.build.get("applied_keys", []).size() == 1:
			summary.rules[0] = String(summary.rules[0]).trim_prefix("已生效 · ")
		c.abilities.text = "\n".join(summary.rules) if not summary.rules.is_empty() else "暂无核心效果"
		var traits := " · ".join(row.trait_names)
		var lines: PackedStringArray = summary.status
		var show_traits: bool = row.build.rows.is_empty() and not traits.is_empty() and shown_traits.get(row.stable_id, "") != traits
		if show_traits:
			lines.append(traits)
			shown_traits[row.stable_id] = traits
		c.progress.text = "    ".join(lines)
		c.progress.visible = not lines.is_empty()
		c.title.tooltip_text = _overflow_label(c.title)
		c.place.tooltip_text = "%s · %d 支" % [row.city, row.branch_count] if row.branch_count > 1 else _overflow_label(c.place)
		c.abilities.tooltip_text = "" if show_traits else traits
		c.progress.tooltip_text = "\n".join(lines) if lines.size() > 2 else _overflow_label(c.progress)
		PinAction.describe(c.buttons["钉选"], pinned, row.stable_id, row.cell)
		c.buttons["布局"].disabled = row.dispatchable <= 0
