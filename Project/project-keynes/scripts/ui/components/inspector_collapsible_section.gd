extends RefCounted

static func append(panel: InspectorPanel, section: Dictionary, host: Control = null) -> VBoxContainer:
	var section_id := String(section.get("id", "section"))
	var key := "%s:%s" % [panel._current_tab, section_id]
	var collapsed := bool(panel._section_collapsed.get(key, section.get("collapsed", false)))
	panel._section_collapsed[key] = collapsed
	var root := panel.CollapsibleSectionScene.instantiate() as VBoxContainer
	var header := root.get_node("Header") as Button
	var chevron := root.get_node("Header/Row/Chevron") as IconBadge
	var icon := root.get_node("Header/Row/Icon") as IconBadge
	var label := root.get_node("Header/Row/Label") as Label
	var body := root.get_node("Body") as VBoxContainer
	var refs := {
		"summary": root.get_node("Header/Row/Summary") as Label,
		"caption": root.get_node("Body/Caption") as Label,
	}
	header.set_pressed_no_signal(not collapsed)
	icon.set_semantic(
		StringName(IconBadge.normalize_icon(section.get("icon", &"summary.overview"))),
		section.get("accent", UITokens.ACCENT)
	)
	label.text = String(section.get("title", "资料"))
	panel._apply_section_texts(refs, section)
	body.visible = not collapsed
	panel._apply_section_chevron(chevron, collapsed)
	header.toggled.connect(func(expanded: bool) -> void:
		panel._section_collapsed[key] = not expanded
		panel._apply_section_chevron(chevron, not expanded)
		body.visible = expanded
		if expanded:
			UIAnimation.crossfade(body, UITokens.ANIM_FAST)
	)
	var parent_box: Control = host if host != null else panel._content_box
	parent_box.add_child(root)
	panel._section_refs[section_id] = refs
	return body
