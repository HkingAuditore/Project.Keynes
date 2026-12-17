extends VBoxContainer

## 科技总览里的全局加成清单。分组和数值由 TechnologyGlobalBonuses 算好，
## 这里只负责排成可滚动的纸面行。没有加成时整节不出现。

const IconBadgeScene := preload("res://scenes/ui/icon_badge.tscn")

var _signature := -1


func set_groups(groups: Array, signature: int) -> void:
	var scroll := get_parent() as ScrollContainer
	var has_rows := false
	for group_value in groups:
		if not ((group_value as Dictionary).get("items", []) as Array).is_empty():
			has_rows = true
			break
	if scroll != null:
		scroll.visible = has_rows
	if not has_rows:
		if _signature != 0:
			_signature = 0
			_clear()
		return
	if signature == _signature:
		return
	_signature = signature
	_clear()
	var heading := UIControlParts.label()
	heading.text = "全局加成"
	heading.theme_type_variation = &"PKDossierHeading"
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(heading)
	var show_group_titles := groups.size() > 1
	for group_value in groups:
		var group: Dictionary = group_value
		var items: Array = group.get("items", [])
		if items.is_empty():
			continue
		if show_group_titles:
			var title := UIControlParts.label()
			title.text = String(group.get("title", ""))
			title.theme_type_variation = &"PKDossierKicker"
			title.autowrap_mode = TextServer.AUTOWRAP_OFF
			title.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(title)
		for item_value in items:
			add_child(_row(item_value))


func bonus_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	for child in get_children():
		var row := child as HBoxContainer
		if row == null:
			continue
		var name_label := row.get_node_or_null("Name") as Label
		var value_label := row.get_node_or_null("Value") as Label
		if name_label == null or value_label == null:
			continue
		lines.append("%s %s" % [name_label.text, value_label.text])
	return lines


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.free()


func _row(item: Dictionary) -> HBoxContainer:
	var row := UIControlParts.h_box_container()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var accent := UITokens.DOSSIER_VERDIGRIS if bool(item.get("beneficial", false)) \
		else UITokens.CLIMATE
	var icon := IconBadgeScene.instantiate() as IconBadge
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(22, 22)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	icon.set_semantic(StringName(item.get("icon", &"metric.technology")), accent)
	var name_label := UIControlParts.label()
	name_label.name = "Name"
	name_label.text = String(item.get("label", ""))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.theme_type_variation = &"PKDossierBody"
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.clip_text = true
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var value_label := UIControlParts.label()
	value_label.name = "Value"
	value_label.text = String(item.get("value", ""))
	value_label.theme_type_variation = &"PKDossierCaption"
	value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_label.add_theme_color_override("font_color", accent)
	row.add_child(value_label)
	return row
