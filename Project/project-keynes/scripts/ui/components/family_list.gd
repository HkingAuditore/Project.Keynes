extends VBoxContainer
class_name FamilyList

const FamilyRowScene := preload("res://scenes/ui/family_row.tscn")

signal details_requested(request: Dictionary)
signal dispatch_requested(family_handle: int, source_cell: int)

var _row_refs: Dictionary = {}
var _selected_row := ""
var _search: LineEdit
const Copy := preload("res://scripts/family/family_build_copy.gd")
signal pin_requested(model: Dictionary)
signal registry_requested

const PinAction = preload("res://scripts/ui/components/family_pin_action.gd")
var _pinned_cells := {}

func set_pinned_cells(cells: Dictionary) -> void:
	_pinned_cells = cells
	for refs: Dictionary in _row_refs.values():
		var data: Dictionary = refs.dispatch.get_meta("dispatch", {})
		PinAction.describe(refs.pin, cells, data.get("stable_id", 0), data.get("source_cell", -1))

func _ready() -> void:
	_search = $Search
	_search.text_changed.connect(func(_text): _filter())
	$Registry.pressed.connect(registry_requested.emit)

func _filter() -> void:
	var text := _search.text.strip_edges().to_lower() if _search != null else ""
	var first := true
	for refs: Dictionary in _row_refs.values():
		refs.button.visible = refs.get("active", false) and (text.is_empty() or String(refs.get("search", "")).contains(text))

		if refs.button.visible:
			refs.button.focus_previous = _previous_column if first else NodePath()
			first = false

var _previous_column := NodePath()

func connect_workspace_focus(control: Control) -> void:
	if _row_refs.is_empty(): return
	var button: Button = _row_refs.values()[0].button
	_previous_column = button.get_path_to(control)
	_filter()


func set_rows(rows: Array) -> void:
	for refs: Dictionary in _row_refs.values():
		refs.button.queue_free()
	_previous_column = NodePath()
	_row_refs.clear()
	for raw in rows:
		var data: Dictionary = raw
		var row_id := String(data.get("id", "family_%d" % _row_refs.size()))
		_row_refs[row_id] = _create_row(row_id)
	update_rows(rows)


func update_rows(rows: Array) -> void:
	var active_rows := {}
	for raw in rows:
		var data: Dictionary = raw
		var row_id := String(data.get("id", ""))
		if row_id.is_empty():
			continue
		active_rows[row_id] = true
		if not _row_refs.has(row_id):
			_row_refs[row_id] = _create_row(row_id)
		_apply_row(_row_refs[row_id], data)

	# 保持现存行可见，避免日更在按下和松开之间取消点击。
	for row_id in _row_refs.keys():
		if not active_rows.has(row_id):
			var row := (_row_refs[row_id] as Dictionary).get("button") as Control
			_row_refs[row_id].active = false
			row.visible = false
	_filter()


func _create_row(row_id: String) -> Dictionary:
	var button := FamilyRowScene.instantiate() as Button
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_ALL
	UIAnimation.bind_hover_glow(button)
	button.pressed.connect(func() -> void: details_requested.emit(
		{"kind": "family", "row_id": row_id}))
	add_child(button)
	var dispatch := button.get_node("Margin/Line/DispatchButton") as Button
	dispatch.pressed.connect(func() -> void:
		var intent: Dictionary = dispatch.get_meta("dispatch", {})
		dispatch_requested.emit(int(intent.get("family_handle", 0)), int(intent.get("source_cell", -1))))
	var pin := button.get_node("Margin/Line/Pin") as Button
	pin.pressed.connect(func():
		var data: Dictionary = dispatch.get_meta("dispatch", {})
		pin_requested.emit({"row_id":row_id, "header":{"name":data.name, "prestige_level":data.prestige_level},
			"actions":{"cell":data.source_cell,"family_handle":data.family_handle,
				"stable_id":data.stable_id,"effects":data.effects}}))
	return {"pin":pin, "button": button, "icon": button.get_node("Margin/Line/Icon"),
		"name": button.get_node("Margin/Line/Identity/Name"),
		"meta": button.get_node("Margin/Line/Identity/Meta"),
		"prestige": button.get_node("Margin/Line/Prestige"), "dispatch": dispatch}


func set_selected(row_id: String) -> void:
	_selected_row = row_id
	for key in _row_refs.keys():
		var refs: Dictionary = _row_refs[key]
		(refs.get("button") as Button).set_pressed_no_signal(String(key) == row_id)


func focus_selected() -> void:
	if not _row_refs.has(_selected_row):
		return
	var button := (_row_refs[_selected_row] as Dictionary).get("button") as Button
	if button != null and button.is_visible_in_tree():
		button.grab_focus()


func _apply_row(refs: Dictionary, data: Dictionary) -> void:
	var button := refs.get("button") as Button
	refs.active = true
	var fx: Dictionary = data.get("effects", {})
	var names: PackedStringArray = fx.get("effect_display_names", [])
	var lines := Copy.build_lines(fx.get("build", {}))
	var terms := PackedStringArray([String(data.get("name", "家族")), " · ".join(names), " · ".join(data.get("traits", []))])
	if data.get("can_dispatch", false): terms.append("可派遣")
	for key in fx.get("effect_definition_keys", []):
		var index := Copy.theme_index(key)
		if index >= 0: terms.append(Copy.THEMES[index])
	terms.append_array(lines)
	refs.search = " ".join(terms).to_lower()
	refs.pin.visible = not fx.is_empty()
	PinAction.describe(refs.pin, _pinned_cells, data.get("stable_id", 0), data.get("source_cell", -1))
	button.tooltip_text = "\n".join(terms) + "\n" + "\n".join(fx.get("effect_current_descriptions", []))
	button.visible = true
	button.set_pressed_no_signal(String(data.get("id", "")) == _selected_row)
	var dispatch := refs.get("dispatch") as Button
	dispatch.set_meta("dispatch", data)
	dispatch.disabled = not bool(data.get("can_dispatch", false))
	dispatch.modulate = Color.WHITE if not dispatch.disabled else Color(0.75, 0.72, 0.68, 0.65)
	dispatch.tooltip_text = "从此城派遣该家族，再选择目的地" if not dispatch.disabled \
		else "仅本国城市且当地家族至少两人时可以派遣"
	refs.icon.visible = data.get("stable_id", 0) != 0
	if refs.icon.visible: refs.icon.configure(data)
	(refs.get("name") as Label).text = String(data.get("name", "家族"))
	# 窄行只留「族人 / 产业 / 名人」：现金和「栋」在同一行的详情页里都有，挤进来只会被截断。
	var meta := PackedStringArray(["族人 %s" % String(data.get("population", "0")),
		"产业 %s" % String(data.get("owned_buildings", "0"))])
	var notable := int(data.get("notable_people", 0))
	if notable > 0:
		meta.append("名人 %d" % notable)
	if names.size(): meta = PackedStringArray([" · ".join(names)])
	if lines.size(): meta.append(lines[0])
	(refs.get("meta") as Label).text = " · ".join(meta)
	var prestige := refs.get("prestige") as Label
	var p_text := str(data.get("prestige", "0"))
	prestige.text = "威望 %s" % p_text if not p_text.begins_with("威望") else p_text
	prestige.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if p_text != "0" else UITokens.DOSSIER_INK_MUTED)
	prestige.tooltip_text = "家族威望等级"
