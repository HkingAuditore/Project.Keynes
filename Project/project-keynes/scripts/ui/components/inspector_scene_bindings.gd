extends RefCounted

## Finds and checks the scene-owned controls used by the inspector.


static func bind(panel) -> Button:
	panel._kicker_label = panel.get_node_or_null("%KickerLabel") as Label
	panel._title_label = panel.get_node_or_null("%TitleLabel") as Label
	panel._subtitle_label = panel.get_node_or_null("%SubtitleLabel") as Label
	panel._state.titles_box = panel.get_node_or_null("%Titles") as Control
	panel._summary_band = panel.get_node_or_null("%Summary") as Control
	var kpi_row: Node = panel.get_node_or_null("%KpiRow")
	panel._kpi_cards.clear()
	if kpi_row != null:
		for child in kpi_row.get_children():
			if child is DossierKpiCard:
				(child as Control).custom_minimum_size = Vector2(80.0, DossierKpiCard.HEIGHT)
				panel._kpi_cards.append(child)
	panel._chapter_nav = panel.get_node_or_null("%ChapterNav") as DossierChapterNav
	panel._scroll = panel.get_node_or_null("%Scroll") as ScrollContainer
	panel._content_box = panel.get_node_or_null("%ContentBox") as VBoxContainer
	panel._state.list_shell = panel.get_node_or_null("%ListShell") as PanelContainer
	panel._list_scroll = panel.get_node_or_null("%ListScroll") as ScrollContainer
	panel._list_content = panel.get_node_or_null("%ListContent") as VBoxContainer
	panel._inspector_root = panel.get_node_or_null("%InspectorRoot") as VBoxContainer
	panel._detail_shell = panel.get_node_or_null("%DetailShell") as PanelContainer
	panel._object_detail_dialog = panel.get_node_or_null("%ObjectDetail") as ObjectDetailDialog
	panel._family_workspace = panel.get_node_or_null("%FamilyWorkspace") as FamilyWorkspace
	panel._military_dossier = panel.get_node_or_null("%MilitaryDossier") as MilitaryDossier
	panel._military_workspace = panel.get_node_or_null("%MilitaryCellWorkspace") as Control
	panel._state.military_scroll = panel.get_node_or_null("%MilitaryScroll") as ScrollContainer
	panel._state.military_content = panel.get_node_or_null("%MilitaryContent") as VBoxContainer
	panel._state.military_close_button = panel.get_node_or_null("%MilitaryCloseButton") as Button
	if panel._state.military_close_button != null:
		IconButton.apply(panel._state.military_close_button, &"action.close", IconButton.SMALL, "关闭")
	panel._construction_workspace = panel.get_node_or_null("%BuildingWorkspace") as BuildingWorkspace
	panel._clear_tax_confirmation = panel.get_node_or_null("%ClearTaxConfirmation") as ConfirmationDialog
	panel._state.build_dock = panel.get_node_or_null("%BuildDock") as PanelContainer
	panel._military_button = panel.get_node_or_null("%MilitaryButton") as Button
	if panel._military_button != null:
		panel._military_button.set_meta(&"ui_sound", &"fold")
		IconButton.configure(panel._military_button, "本地军事", true, false)
		panel._military_button.text = ""
		var mil_icon := panel._military_button.get_node_or_null("Column/Icon") as TextureRect
		if mil_icon != null:
			mil_icon.texture = IconCatalog.texture_for_key(&"country.military")
		var mil_caption := panel._military_button.get_node_or_null("Column/Caption") as Label
		if mil_caption != null:
			mil_caption.text = "军事"
			mil_caption.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
			mil_caption.add_theme_font_size_override("font_size", 12)
			mil_caption.add_theme_color_override("font_color", UITokens.HUD_INK)
	panel._build_button = panel.get_node_or_null("%BuildButton") as Button
	if panel._build_button != null:
		panel._build_button.set_meta(&"ui_sound", &"fold")
		IconButton.configure(panel._build_button, "建造（快捷键 B）", true, false)
		panel._build_button.text = ""
		var build_icon := panel._build_button.get_node_or_null("Column/Icon") as TextureRect
		if build_icon != null:
			build_icon.texture = IconCatalog.texture_for_key(&"hud.action.build")
		var build_caption := panel._build_button.get_node_or_null("Column/Caption") as Label
		if build_caption != null:
			build_caption.text = "建造"
			build_caption.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
			build_caption.add_theme_font_size_override("font_size", 12)
			build_caption.add_theme_color_override("font_color", UITokens.HUD_INK)
	panel._colonization_button = panel.get_node_or_null("%ColonizationButton") as Button
	panel._diplomacy_button = panel.get_node_or_null("%DiplomacyButton") as Button
	if panel._diplomacy_button != null:
		var touch_ui = preload("res://scripts/ui/touch_ui.gd")
		panel._diplomacy_button.set_meta(&"ui_sound", &"fold")
		panel._diplomacy_button.text = ""
		panel._diplomacy_button.custom_minimum_size = Vector2(94.0, 38.0) \
			if touch_ui.is_touch() else Vector2(88.0, 34.0)
		var diplo_icon := panel._diplomacy_button.get_node_or_null("Row/Icon") as TextureRect
		if diplo_icon != null:
			diplo_icon.texture = IconCatalog.texture_for_key(&"country.diplomacy")
		var diplo_caption := panel._diplomacy_button.get_node_or_null("Row/Caption") as Label
		if diplo_caption != null:
			diplo_caption.text = "外交"
			diplo_caption.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
			diplo_caption.add_theme_font_size_override("font_size", 13)
			diplo_caption.add_theme_color_override("font_color", UITokens.HUD_INK)
		UIAnimation.bind_tactile_button(panel._diplomacy_button)
		preload("res://scripts/ui/components/touch_inspectable.gd").bind_disabled_reason(
			panel._diplomacy_button, "外交暂未解锁")
	var close_button := panel.get_node_or_null("%CloseButton") as Button
	if panel._title_label == null or panel._subtitle_label == null or panel._kicker_label == null \
			or panel._kpi_cards.size() != 4 or panel._chapter_nav == null or panel._scroll == null \
			or panel._content_box == null or close_button == null or panel._detail_shell == null \
			or panel._object_detail_dialog == null or panel._family_workspace == null \
			or panel._construction_workspace == null:
		push_error("InspectorPanel 必须通过 inspector_panel.tscn 实例化。")
		return null
	return close_button
