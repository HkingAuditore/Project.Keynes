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
	var margin := button.get_node("Margin") as MarginContainer
	var card := margin.get_node("Card") as VBoxContainer
	# Button 不参与子控件排版，换行或隐藏摘要后同步实际卡高。
	margin.minimum_size_changed.connect(func() -> void:
		button.custom_minimum_size.y = margin.get_combined_minimum_size().y)
	var dispatch := card.get_node("Line/DispatchButton") as Button
	dispatch.pressed.connect(func() -> void:
		var intent: Dictionary = dispatch.get_meta("dispatch", {})
		dispatch_requested.emit(int(intent.get("family_handle", 0)), int(intent.get("source_cell", -1))))
	var pin := card.get_node("Line/Pin") as Button
	pin.pressed.connect(func():
		var data: Dictionary = dispatch.get_meta("dispatch", {})
		pin_requested.emit({"row_id":row_id, "header":{"name":data.name, "prestige_level":data.prestige_level},
			"actions":{"cell":data.source_cell,"family_handle":data.family_handle,
				"stable_id":data.stable_id,"effects":data.effects}}))
	return {"pin":pin, "button": button, "icon": card.get_node("Line/Icon"),
		"name": card.get_node("Line/Identity/Name"),
		"meta": card.get_node("Meta"), "traits": card.get_node("Traits"),
		"effect_title": card.get_node("EffectTitle"), "detail": card.get_node("Detail"),
		"effects": card.get_node("Detail/Effects"),
		"prestige": card.get_node("Line/Identity/Prestige"), "dispatch": dispatch}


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
	var preview := PackedStringArray()
	for tiers in fx.get("effect_prestige_descriptions", []):
		preview.append(tiers[0] if not tiers.is_empty() else "")
	var summary := Copy.compact_branch(names, fx.get("effect_current_descriptions", []),
		preview, data.get("prestige_level", 0), fx.get("build", {}), fx.get("effect_definition_keys", []))
	var lines: PackedStringArray = summary.rules
	for i in lines.size():
		lines[i] = lines[i].replace("威望Ⅰ解锁 · ", "威望Ⅰ · ").replace("Ⅰ档预览 · ", "威望Ⅰ · ") \
			.replace("当本地聚落等级提升时，等级提升的本地块 · ", "聚落升级时，本城")
	lines.append_array(summary.status)
	var traits: PackedStringArray = data.get("traits", [])
	var descriptions: PackedStringArray = data.get("trait_descriptions", [])
	var family_style := "、".join(traits)
	if traits.size() == 1 and not descriptions.is_empty() and not descriptions[0].is_empty():
		family_style += " · " + Copy.trait_text({"description": descriptions[0]})
	refs.traits.visible = not family_style.is_empty()
	refs.traits.text = "家风　" + family_style
	refs.effect_title.visible = not lines.is_empty()
	var detail := lines.duplicate()
	var title := "分支动态"
	if not names.is_empty():
		var parts := lines[0].split("  ", true, 1)
		title = parts[0]
		if parts.size() == 2: detail[0] = parts[1]
		else: detail.remove_at(0)
	refs.effect_title.text = "效果　" + title
	refs.detail.visible = not detail.is_empty()
	refs.effects.text = "\n".join(detail)
	var terms := PackedStringArray([String(data.get("name", "家族")), " · ".join(names), family_style])
	if data.get("can_dispatch", false): terms.append("可派遣")
	for key in fx.get("effect_definition_keys", []):
		var index := Copy.theme_index(key)
		if index >= 0: terms.append(Copy.THEMES[index])
	terms.append_array(descriptions)
	terms.append_array(lines)
	refs.search = " ".join(terms).to_lower()
	refs.pin.visible = not fx.is_empty()
	PinAction.describe(refs.pin, _pinned_cells, data.get("stable_id", 0), data.get("source_cell", -1))
	var tooltip := PackedStringArray([terms[0]])
	if not traits.is_empty(): tooltip.append("家风　" + "、".join(traits))
	tooltip.append_array(descriptions)
	tooltip.append_array(lines)
	button.tooltip_text = "\n".join(tooltip)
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
	var meta := PackedStringArray(["族人 %s" % String(data.get("population", "0")),
		"产业 %s" % String(data.get("owned_buildings", "0"))])
	var notable := int(data.get("notable_people", 0))
	if notable > 0:
		meta.append("名人 %d" % notable)
	if data.has("cash_claim"):
		meta.append("现金 %s" % data.cash_claim)
	(refs.get("meta") as Label).text = " · ".join(meta)
	var prestige := refs.get("prestige") as Label
	var p_text := str(data.get("prestige", "0"))
	prestige.text = "威望 %s" % p_text if not p_text.begins_with("威望") else p_text
	prestige.add_theme_color_override("font_color",
		UITokens.DOSSIER_OXBLOOD if p_text != "0" else UITokens.DOSSIER_INK_MUTED)
	prestige.tooltip_text = "家族威望等级"
