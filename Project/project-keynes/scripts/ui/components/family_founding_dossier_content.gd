extends RefCounted

## Builds the unified bottom shared details drawer for the currently inspected
## FamilyFoundingCard candidate: header + metrics + two-column traits & prestige ladder.

const FamilyBuffCopyScript = preload("res://scripts/family/family_buff_copy.gd")
const IconScene = preload("res://scenes/ui/icon_badge.tscn")


static func populate_shared_drawer(container: VBoxContainer, candidate: Dictionary,
		accent: Color, two_column: bool, on_close: Callable) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	if candidate.is_empty():
		return
	var bold_font := UITokens.font_with_weight(760)
	bold_font.variation_embolden = 0.6

	_add_header(container, candidate, accent, bold_font, on_close)
	var rule := UIControlParts.h_separator()
	container.add_child(rule)

	var columns := UIControlParts.grid_container()
	columns.name = "DetailsColumns"
	columns.columns = 2 if two_column else 1
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("h_separation", 14)
	columns.add_theme_constant_override("v_separation", 8)
	container.add_child(columns)

	var traits_col := UIControlParts.v_box_container()
	traits_col.name = "TraitsColumn"
	traits_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	traits_col.add_theme_constant_override("separation", 5)
	columns.add_child(traits_col)
	_add_traits_section(traits_col, candidate, bold_font)

	var effect_col := UIControlParts.v_box_container()
	effect_col.name = "EffectColumn"
	effect_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	effect_col.add_theme_constant_override("separation", 5)
	columns.add_child(effect_col)
	_add_effect_section(effect_col, candidate, bold_font)


static func _add_header(container: VBoxContainer, candidate: Dictionary,
		accent: Color, bold_font: FontVariation, on_close: Callable) -> void:
	var header := UIControlParts.h_flow_container()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("h_separation", 10)
	header.add_theme_constant_override("v_separation", 6)
	container.add_child(header)

	var icon := IconScene.instantiate() as IconBadge
	icon.custom_minimum_size = Vector2(26.0, 26.0)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(icon)
	icon.set_semantic(&"family.workspace.crest", accent)

	var title_box := UIControlParts.v_box_container()
	title_box.custom_minimum_size.x = 150.0
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 0)
	header.add_child(title_box)

	var title := UIControlParts.label()
	title.name = "DetailsTitle"
	title.text = String(candidate.get("family_name", "家族档案"))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_override("font", UITokens.dossier_font("display"))
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
	title_box.add_child(title)

	var origin := UIControlParts.label()
	origin.text = _origin_text(candidate)
	origin.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	origin.add_theme_font_size_override("font_size", 14)
	origin.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
	title_box.add_child(origin)

	var metrics := _build_metrics_row(candidate, bold_font)
	if metrics != null:
		header.add_child(metrics)

	var close_btn := UIControlParts.button()
	close_btn.name = "DetailsCloseButton"
	close_btn.text = "收起"
	close_btn.theme_type_variation = &"PKDossierChip"
	close_btn.custom_minimum_size = Vector2(64.0, 36.0)
	close_btn.add_theme_font_size_override("font_size", 15)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if on_close.is_valid():
		close_btn.pressed.connect(on_close)
	header.add_child(close_btn)


static func _build_metrics_row(candidate: Dictionary, bold_font: FontVariation) -> HFlowContainer:
	var items: Array = []
	var founders := float(candidate.get("founders", 0))
	items.append(["初始", UITokens.format_compact_number_cn(founders, 0), UITokens.DOSSIER_OXBLOOD])
	var cash := preload("res://scripts/ui/components/family_founding_card_summary.gd").cash_text(candidate)
	if not cash.is_empty():
		items.append(["现金", cash, UITokens.DOSSIER_BRASS])
	var buildings := int(candidate.get("owned_buildings", 0))
	if buildings > 0:
		items.append(["产业", "%d栋" % buildings, UITokens.DOSSIER_UMBER])
	var prestige := int(candidate.get("prestige_level", 0))
	if prestige > 0:
		items.append(["威望", _prestige_roman(prestige),
			UITokens.DOSSIER_OXBLOOD if prestige >= 3 else UITokens.DOSSIER_BRASS])
	var row := UIControlParts.h_flow_container()
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 4)
	for item in items:
		var cell := UIControlParts.h_box_container()
		cell.add_theme_constant_override("separation", 3)
		row.add_child(cell)
		var cap := UIControlParts.label()
		cap.text = String(item[0])
		cap.add_theme_font_size_override("font_size", 14)
		cap.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
		cell.add_child(cap)
		var val := UIControlParts.label()
		val.text = String(item[1])
		val.add_theme_font_override("font", bold_font)
		val.add_theme_font_size_override("font_size", 14)
		val.add_theme_color_override("font_color", item[2] as Color)
		cell.add_child(val)
	return row


static func resolve_traits(candidate: Dictionary) -> Array:
	var items: Array = candidate.get("trait_items", [])
	var names: PackedStringArray = candidate.get("trait_display_names", PackedStringArray())
	var descriptions: PackedStringArray = candidate.get("trait_descriptions", PackedStringArray())
	var resolved: Array = []
	if not items.is_empty():
		for raw in items:
			if raw is Dictionary:
				resolved.append(raw)
	else:
		for index in names.size():
			resolved.append({
				"name": names[index],
				"description": descriptions[index] if index < descriptions.size() else "",
			})
	return resolved


static func _add_traits_section(column: VBoxContainer, candidate: Dictionary,
		bold_font: FontVariation) -> void:
	var heading_row := UIControlParts.h_box_container()
	heading_row.add_theme_constant_override("separation", 5)
	column.add_child(heading_row)
	_add_icon(heading_row, &"family.workspace.preferences", UITokens.DOSSIER_OXBLOOD, 16.0)
	var heading := UIControlParts.label()
	heading.text = "家风与行为偏好"
	heading.add_theme_font_override("font", bold_font)
	heading.add_theme_font_size_override("font_size", 14)
	heading.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
	heading_row.add_child(heading)

	var traits_list := UIControlParts.v_box_container()
	traits_list.name = "TraitsList"
	traits_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	traits_list.add_theme_constant_override("separation", 5)
	column.add_child(traits_list)

	var resolved := resolve_traits(candidate)
	for item in resolved:
		var row := UIControlParts.v_box_container()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 1)
		traits_list.add_child(row)
		var title_line := UIControlParts.h_flow_container()
		title_line.add_theme_constant_override("h_separation", 6)
		title_line.add_theme_constant_override("v_separation", 2)
		row.add_child(title_line)
		var name_label := UIControlParts.label()
		name_label.text = String(item.get("name", "家风"))
		name_label.add_theme_font_override("font", bold_font)
		name_label.add_theme_font_size_override("font_size", 15)
		name_label.add_theme_color_override("font_color", UITokens.DOSSIER_INK)
		title_line.add_child(name_label)
		var factor := float(item.get("factor_percent", 0.0))
		if factor > 0.0:
			var factor_label := UIControlParts.label()
			factor_label.text = "倾向 %d%%" % int(round(factor))
			factor_label.add_theme_font_override("font", bold_font)
			factor_label.add_theme_font_size_override("font_size", 14)
			factor_label.add_theme_color_override("font_color", UITokens.DOSSIER_OXBLOOD)
			title_line.add_child(factor_label)
		var axis_label := String(item.get("axis_label", "")).strip_edges()
		if not axis_label.is_empty():
			var axis := UIControlParts.label()
			axis.text = axis_label
			axis.add_theme_font_size_override("font_size", 14)
			axis.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
			title_line.add_child(axis)
		var desc := String(item.get("description", "")).strip_edges()
		if not desc.is_empty():
			var copy := _rich_copy(bold_font)
			copy.text = _emphasize(desc)
			row.add_child(copy)


static func _resolve_effect_items(candidate: Dictionary) -> Array:
	var raw_items: Array = candidate.get("effect_items", [])
	var resolved: Array = []
	for raw in raw_items:
		if raw is Dictionary:
			var item: Dictionary = raw
			if not String(item.get("display_name", "")).strip_edges().is_empty() \
					or not String(item.get("description", "")).strip_edges().is_empty() \
					or not (item.get("prestige_descriptions", PackedStringArray()) as PackedStringArray).is_empty():
				resolved.append(item)
	if not resolved.is_empty():
		return resolved
	var effect_name := String(candidate.get("effect_display_name", "")).strip_edges()
	var raw_desc := String(candidate.get("effect_description", "")).strip_edges()
	var tiers: PackedStringArray = candidate.get("effect_prestige_descriptions", PackedStringArray())
	if not effect_name.is_empty() or not raw_desc.is_empty() or not tiers.is_empty():
		resolved.append({
			"display_name": effect_name,
			"description": raw_desc,
			"prestige_descriptions": tiers,
		})
	return resolved


static func _add_effect_section(column: VBoxContainer, candidate: Dictionary,
		bold_font: FontVariation) -> void:
	var effect_items := _resolve_effect_items(candidate)
	var current_level := maxi(0, int(candidate.get("prestige_level", 0)))
	if effect_items.is_empty():
		_add_single_effect_block(column, {}, 0, 1, current_level, bold_font)
		return
	for idx in range(effect_items.size()):
		if idx > 0:
			var divider := UIControlParts.h_separator()
			column.add_child(divider)
		_add_single_effect_block(column, effect_items[idx] as Dictionary, idx,
			effect_items.size(), current_level, bold_font)


static func _add_single_effect_block(column: VBoxContainer, item: Dictionary,
		effect_index: int, total_effects: int, current_level: int,
		bold_font: FontVariation) -> void:
	var effect_name := String(item.get("display_name", "")).strip_edges()
	var raw_desc := String(item.get("description", "")).strip_edges()
	var tiers: PackedStringArray = item.get("prestige_descriptions", PackedStringArray())
	if tiers.is_empty() and not raw_desc.is_empty():
		tiers = FamilyBuffCopyScript.prestige_statements(raw_desc)
	var presentation := FamilyBuffCopyScript.founding_effect_rows(tiers)
	var ladder_rows: Array = presentation.get("rows", [])
	var context := String(presentation.get("context", "")).strip_edges()

	var heading_row := UIControlParts.h_box_container()
	heading_row.add_theme_constant_override("separation", 5)
	column.add_child(heading_row)
	_add_icon(heading_row, &"family.workspace.effects", UITokens.DOSSIER_VERDIGRIS, 16.0)
	var heading := UIControlParts.label()
	var prefix_label := "独特效果" if total_effects <= 1 \
		else "独特效果%s" % ["一", "二", "三"][clampi(effect_index, 0, 2)]
	heading.text = "%s · %s" % [prefix_label, (effect_name if not effect_name.is_empty() else "无")]
	if current_level > 0:
		heading.text += " (%s)" % _prestige_roman(current_level)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.add_theme_font_override("font", bold_font)
	heading.add_theme_font_size_override("font_size", 14)
	heading.add_theme_color_override("font_color", UITokens.DOSSIER_VERDIGRIS)
	heading_row.add_child(heading)

	if not context.is_empty():
		var ctx := UIControlParts.label()
		ctx.text = "生效条件：%s" % context
		ctx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ctx.add_theme_font_size_override("font_size", 14)
		ctx.add_theme_color_override("font_color", UITokens.DOSSIER_INK_MUTED)
		column.add_child(ctx)

	var tiers_box := UIControlParts.v_box_container()
	tiers_box.name = "EffectTiersBox" if effect_index == 0 else "EffectTiersBox%d" % (effect_index + 1)
	tiers_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tiers_box.add_theme_constant_override("separation", 3)
	column.add_child(tiers_box)

	if not ladder_rows.is_empty():
		for raw in ladder_rows:
			var row_data: Dictionary = raw
			var body_str := String(row_data.get("body", "")).strip_edges()
			if body_str.is_empty():
				continue
			var level := int(row_data.get("level", 1))
			var is_current := level == current_level
			var line := UIControlParts.h_box_container()
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_theme_constant_override("separation", 6)
			tiers_box.add_child(line)

			var rank := UIControlParts.panel_container()
			rank.custom_minimum_size = Vector2(30.0, 20.0)
			rank.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			rank.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var rank_style := StyleBoxFlat.new()
			rank_style.bg_color = UITokens.DOSSIER_OXBLOOD if is_current \
				else Color(UITokens.DOSSIER_OXBLOOD, 0.09)
			rank_style.border_color = UITokens.DOSSIER_OXBLOOD if is_current \
				else Color(UITokens.DOSSIER_OXBLOOD, 0.45)
			rank_style.set_border_width_all(1)
			rank_style.set_corner_radius_all(2)
			rank_style.content_margin_left = 4.0
			rank_style.content_margin_right = 4.0
			rank.add_theme_stylebox_override("panel", rank_style)
			line.add_child(rank)

			var rank_label := UIControlParts.label()
			rank_label.text = _prestige_roman(level)
			rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			rank_label.add_theme_font_override("font", bold_font)
			rank_label.add_theme_font_size_override("font_size", 14)
			rank_label.add_theme_color_override("font_color",
				UITokens.DOSSIER_PAPER if is_current else UITokens.DOSSIER_OXBLOOD)
			rank.add_child(rank_label)

			var copy := _rich_copy(bold_font)
			var highlighted := _emphasize(body_str)
			copy.text = highlighted if not is_current else "[color=#%s][b]%s[/b][/color]" % [
				UITokens.DOSSIER_OXBLOOD.to_html(false), highlighted]
			line.add_child(copy)
	elif not raw_desc.is_empty():
		var fallback := _rich_copy(bold_font)
		fallback.text = _emphasize(raw_desc)
		tiers_box.add_child(fallback)


static func _add_icon(parent: Node, key: StringName, color: Color, icon_size: float) -> void:
	var icon := IconScene.instantiate() as IconBadge
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(icon)
	icon.set_semantic(key, color)


static func _rich_copy(bold_font: FontVariation) -> RichTextLabel:
	var copy := UIControlParts.rich_text_label()
	copy.bbcode_enabled = true
	copy.fit_content = true
	copy.scroll_active = false
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_font_override("normal_font", UITokens.dossier_font("sans"))
	copy.add_theme_font_override("bold_font", bold_font)
	copy.add_theme_font_size_override("normal_font_size", 14)
	copy.add_theme_font_size_override("bold_font_size", 14)
	copy.add_theme_color_override("default_color", UITokens.DOSSIER_INK_SOFT)
	return copy


static func _origin_text(candidate: Dictionary) -> String:
	var parts := PackedStringArray()
	var building := String(candidate.get("building_display_name", "")).strip_edges()
	var profession := String(candidate.get("owner_profession_display_name", "")).strip_edges()
	if not building.is_empty():
		parts.append(building)
	if not profession.is_empty():
		parts.append(profession)
	return " · ".join(parts) if not parts.is_empty() else "待立新族"


static func _emphasize(value: String) -> String:
	var safe := value.replace("[", "[lb]")
	var regex := RegEx.new()
	regex.compile("[+-]?[0-9]+(?:\\.[0-9]+)?%?")
	var matches := regex.search_all(safe)
	for index in range(matches.size() - 1, -1, -1):
		var found := matches[index]
		var highlighted := "[b][color=#%s]%s[/color][/b]" % [
			UITokens.DOSSIER_OXBLOOD.to_html(false), found.get_string()]
		safe = safe.substr(0, found.get_start()) + highlighted + safe.substr(found.get_end())
	return safe


static func _prestige_roman(level: int) -> String:
	return ["—", "Ⅰ", "Ⅱ", "Ⅲ", "Ⅳ", "Ⅴ"][clampi(level, 0, 5)]
