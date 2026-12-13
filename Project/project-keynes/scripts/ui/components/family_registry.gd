extends PopupPanel
## National register: one committed country view. A row always represents a specific branch.
const Copy = preload("res://scripts/family/family_build_copy.gd")
const Crest = preload("res://scripts/ui/components/family_crest.gd")
const INK := Color("412b20")
const RUST := Color("934127")
const TEAL := Color("245c57")
const PAGE := 9
signal action(kind: String, branch: Dictionary)
var query := LineEdit.new()
var direction := OptionButton.new()
var state := OptionButton.new()
var count := Label.new()
var footer := Label.new()
var previous := Button.new()
var next := Button.new()
var entries := VBoxContainer.new()
var history := Label.new()
var rows: Array = []
var filtered: Array = []
var controls: Array[Dictionary] = []
var pinned := {}
var page := 0
var day := -1
var _version := ""

func paper(fill: Color, border: Color, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(4)
	s.set_content_margin_all(margin)
	return s

func label(parent: Control, title: String, width: int, color: Color = INK, font_size: int = 15) -> Label:
	var item := Label.new()
	item.text = title
	item.custom_minimum_size.x = width
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	item.add_theme_color_override("font_color", color)
	item.add_theme_font_size_override("font_size", font_size)
	item.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(item)
	return item

func _ready() -> void:
	var skin := Theme.new()
	for kind in ["Button", "OptionButton", "LineEdit"]:
		skin.set_color("font_color", kind, INK)
		skin.set_color("font_hover_color", kind, RUST)
		skin.set_color("font_pressed_color", kind, TEAL)
		skin.set_color("font_focus_color", kind, INK)
		skin.set_color("font_disabled_color", kind, Color("887965"))
		skin.set_color("font_placeholder_color", kind, Color("796955"))
		skin.set_color("caret_color", kind, RUST)
		skin.set_stylebox("normal", kind, paper(Color("fff4df"), Color("b79b72"), 7))
		skin.set_stylebox("hover", kind, paper(Color("fff9ec"), Color("976239"), 7))
		skin.set_stylebox("pressed", kind, paper(Color("ead4ae"), Color("98613c"), 7))
		skin.set_stylebox("disabled", kind, paper(Color("dfd3bc"), Color("c9b698"), 7))
		skin.set_stylebox("focus", kind, paper(Color.TRANSPARENT, TEAL, 7))
	theme = skin
	add_theme_stylebox_override("panel", paper(Color("f4e5c6"), Color("906132"), 14))
	var book := VBoxContainer.new()
	book.add_theme_constant_override("separation", 8)
	add_child(book)
	var top := HBoxContainer.new()
	book.add_child(top)
	label(top, "全国族谱", 132, RUST, 25)
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.add_theme_color_override("font_color", INK)
	top.add_child(count)
	var close := Button.new()
	close.text = "返回地图  ×"
	close.pressed.connect(hide)
	top.add_child(close)
	var filters := HBoxContainer.new()
	book.add_child(filters)
	query.placeholder_text = "搜索家族、城市、家风、效果或联动"
	query.clear_button_enabled = true
	query.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filters.add_child(query)
	filters.add_child(direction)
	filters.add_child(state)
	direction.add_item("全部方向")
	for text in Copy.THEMES: direction.add_item(text)
	for text in ["全部分支", "可派遣", "有协作来源", "增益生效中", "尚缺协作", "已钉选"]: state.add_item(text)
	query.text_changed.connect(reset_filter)
	direction.item_selected.connect(reset_filter)
	state.item_selected.connect(reset_filter)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	book.add_child(scroll)
	entries.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(entries)
	for i in PAGE: controls.append(make_row(i))
	history.add_theme_color_override("font_color", TEAL)
	history.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	history.mouse_filter = Control.MOUSE_FILTER_PASS
	book.add_child(history)
	var bar := HBoxContainer.new()
	book.add_child(bar)
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_theme_color_override("font_color", INK)
	bar.add_child(footer)
	previous.text = "上一页"
	next.text = "下一页"
	bar.add_child(previous)
	bar.add_child(next)
	previous.pressed.connect(change_page.bind(-1))
	next.pressed.connect(change_page.bind(1))
	about_to_popup.connect(render)
	popup_hide.connect(func(): _version = "")

func make_row(index: int) -> Dictionary:
	var sheet := PanelContainer.new()
	sheet.add_theme_stylebox_override("panel", paper(Color("fffaeb") if index % 2 == 0 else Color("f8edd6"), Color("d1b58c"), 5))
	entries.add_child(sheet)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	sheet.add_child(line)
	var seal := Crest.new()
	seal.custom_minimum_size = Vector2(46, 46)
	line.add_child(seal)
	var identity := VBoxContainer.new()
	line.add_child(identity)
	var title := label(identity, "", 186, INK, 17)
	var place := label(identity, "", 186, RUST, 14)
	var rules := VBoxContainer.new()
	rules.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(rules)
	var abilities := label(rules, "", 260, TEAL, 16)
	abilities.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	abilities.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	abilities.custom_minimum_size.y = abilities.get_line_height()
	var progress := label(rules, "", 260, INK, 14)
	var buttons := {}
	for key in ["钉选", "定位", "档案", "布局"]:
		var btn := Button.new()
		btn.text = key
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.pressed.connect(choose.bind(index, key))
		line.add_child(btn)
		buttons[key] = btn
	return {"sheet":sheet, "title":title, "place":place, "seal":seal, "abilities":abilities, "progress":progress, "buttons":buttons}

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

func _purge_rows() -> void:
	for row in controls:
		row.sheet.hide()
		for item in [row.title, row.place, row.abilities, row.progress]:
			item.text = ""
			item.tooltip_text = ""

func reset_world() -> void:
	hide()
	day = -1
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

func show_book() -> void:
	var screen := get_parent().get_viewport().get_visible_rect().size
	popup_centered_clamped(Vector2i(minf(1180, screen.x - 42), minf(820, screen.y - 60)), 0.96)
	query.call_deferred("grab_focus")

func present(view: Dictionary, pins: Dictionary, notes: Array[String]) -> void:
	if not view.get("ok", false) or int(view.day) < day: return
	pinned = pins
	history.text = "最近记录 · " + notes[0] if not notes.is_empty() else ""
	history.tooltip_text = "\n".join(notes)
	var stamp := str([view.country_handle, view.day, view.get("read_view_serial", 0), pins.keys()])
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
		if not text.is_empty(): tags.append(Copy.search_terms(key))
	if direction.selected > 0 and not tags.has(Copy.THEMES[direction.selected - 1]): return false
	var linked := false
	var active := false
	var missing := false
	for rule: Dictionary in row.build.rows:
		linked = linked or rule.provider != 0
		missing = missing or rule.provider == 0
		active = active or rule.get("stacks", 0) > 0 or rule.get("bonus_bp", 0) > 0
		tags.append(rule.combo)
	match state.selected:
		1: if row.dispatchable <= 0: return false
		2: if not linked: return false
		3: if not active: return false
		4: if not missing: return false
		5: if not pinned.has(row.stable_id): return false
	if text.is_empty(): return true
	var words := " ".join([row.name, row.city, " ".join(row.trait_names), " ".join(row.names), " ".join(tags)]).to_lower()
	for term in text.split(" ", false):
		if not words.contains(term): return false
	return true

func render() -> void:
	filtered.clear()
	var houses := {}
	var text := query.text.strip_edges().to_lower()
	for row: Dictionary in rows:
		if accepts(row, text):
			filtered.append(row)
			houses[row.stable_id] = true
	var pages := maxi(1, ceili(filtered.size() / float(PAGE)))
	page = clampi(page, 0, pages - 1)
	count.text = "第 %d 日    %d 家族 · %d 分支" % [day, houses.size(), filtered.size()] if day >= 0 else "正在读取本国族谱…"
	footer.text = "第 %d / %d 页    仅列本国分支 · 可派人数不代表路线已获准" % [page + 1, pages]
	previous.disabled = page == 0
	next.disabled = page + 1 >= pages
	for i in controls.size():
		var c := controls[i]
		var n := page * PAGE + i
		c.sheet.visible = n < filtered.size()
		if n >= filtered.size(): continue
		var row: Dictionary = filtered[n]
		c.seal.configure({"stable_id":row.stable_id, "prestige_level":row.prestige})
		c.title.text = "%s · %s" % [row.name, Copy.ROMAN[row.prestige - 1] if row.prestige in range(1, 6) else "未晋升"]
		c.place.text = "%s · %d 支 · 可派 %d" % [row.city, row.branch_count, row.dispatchable]
		var summaries := Copy.branch_lines(row.names, row.descriptions, row.get("preview", []), row.prestige)
		c.abilities.text = "\n".join(summaries) if summaries.size() else "暂无核心效果"
		var lines := Copy.build_lines(row.build)
		c.progress.text = "    ".join(lines) if lines.size() else " · ".join(row.trait_names)
		var full := "\n".join([c.title.text, c.place.text, c.abilities.text, " · ".join(row.trait_names), "\n".join(lines)])
		for item in [c.title, c.place, c.abilities, c.progress]: item.tooltip_text = full
		c.buttons["钉选"].text = "取消" if pinned.has(row.stable_id) else "钉选"
		c.buttons["钉选"].disabled = pinned.size() >= 3 and not pinned.has(row.stable_id)
		c.buttons["布局"].disabled = row.dispatchable <= 0
