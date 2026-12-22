extends RefCounted

## Applies published data and selection changes to the inspector view.


static func _apply_header(panel, header: Dictionary, _live_patch: bool) -> void:
	panel._kicker_label.text = String(header.get("kicker", ""))
	panel._title_label.text = String(header.get("title", "地块"))
	panel._title_label.tooltip_text = panel._title_label.text
	panel._fit_title_font()
	panel._subtitle_label.text = String(header.get("subtitle", ""))
	panel._subtitle_label.tooltip_text = panel._subtitle_label.text
	panel._subtitle_label.visible = not panel._subtitle_label.text.is_empty()
	_sync_subtitle_row_visibility(panel)
	if panel._settlement_rename != null:
		panel._settlement_rename.apply_header(header.get("settlement_rename", {}))


## 长地名不截断：按可用宽度自动降字号（34 → 18），短名回到 34。
## 只在标题栏宽度变化或换地块时重算；缩字号只改高度不改宽度，不会自激。
static func _fit_title_font(panel) -> void:
	if panel._title_label == null:
		return
	var available: float = panel._title_label.size.x
	if available <= 1.0:
		return
	var font: Font = panel._title_label.get_theme_font("font")
	if font == null:
		return
	var text: String = panel._title_label.text
	if text.is_empty():
		panel._title_label.add_theme_font_size_override("font_size", panel.TITLE_FONT_BASE)
		return
	var size: int = panel.TITLE_FONT_BASE
	while size > panel.TITLE_FONT_MIN and font.get_string_size(
			text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x > available:
		size -= 2
	panel._title_label.add_theme_font_size_override("font_size", size)


## KPI 卡片固定 4 张：多余的隐藏，补丁只改值（卡片自带数值补间）。
## 数值相同的补丁不重启动画，避免每日刷新时卡片反复闪动。
static func _apply_kpis(panel, kpis: Array, live_patch: bool) -> void:
	if panel._summary_band != null:
		panel._summary_band.visible = not kpis.is_empty()
	var visible_count := mini(kpis.size(), panel._kpi_cards.size())
	for i in range(panel._kpi_cards.size()):
		var card := panel._kpi_cards[i] as DossierKpiCard
		card.visible = i < visible_count
		card.show_divider = i < visible_count - 1
		if i >= visible_count:
			continue
		var data: Dictionary = kpis[i]
		var signature := "%s|%s|%s|%s|%s|%s|%s" % [String(data.get("id", "")),
			String(data.get("title", "")), String(data.get("kind", "")),
			str(data.get("value", "")), String(data.get("text", "")),
			String(data.get("caption", "")), String(data.get("tone", ""))]
		var slot := "kpi_%d" % i
		if live_patch and String(panel._kpi_values.get(slot, "")) == signature:
			continue
		panel._kpi_values[slot] = signature
		card.set_metric(data)



static func _apply_colonization_action(panel, action: Dictionary) -> void:
	if panel._colonization_button == null:
		return
	var available := bool(action.get("available", false))
	var kind := String(action.get("kind", "colonize"))
	panel._colonization_button.visible = available
	panel._colonization_button.disabled = not available
	panel._colonization_button.theme_type_variation = &"PKPrimaryButton"
	panel._colonization_button.text = "迁徙" if kind == "relocate" else "开拓"
	if available:
		panel._colonization_button.tooltip_text = "向此地派遣家族分支迁徙" \
			if kind == "relocate" else "派遣境内家族分支开拓这块无主地"
	else:
		panel._colonization_button.tooltip_text = String(action.get("reason", ""))


static func _apply_diplomacy_action(panel, action: Dictionary) -> void:
	if panel._diplomacy_button == null:
		return
	var show := bool(action.get("visible", false))
	var available := show and bool(action.get("available", false))
	var country_name := String(action.get("country_name", "")).strip_edges()
	panel._diplomacy_button.visible = show
	panel._diplomacy_button.disabled = not available
	panel._diplomacy_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
		if available else Control.CURSOR_ARROW
	var diplo_icon := panel._diplomacy_button.get_node_or_null("Row/Icon") as TextureRect
	if diplo_icon != null:
		diplo_icon.modulate = Color.WHITE if available else Color(0.76, 0.72, 0.64, 0.48)
	var diplo_caption := panel._diplomacy_button.get_node_or_null("Row/Caption") as Label
	if diplo_caption != null:
		diplo_caption.modulate = Color.WHITE if available else Color(0.76, 0.72, 0.64, 0.62)
	if available:
		panel._diplomacy_button.tooltip_text = ("打开「%s」的外交档案" % country_name) \
			if not country_name.is_empty() else "打开外交档案"
	else:
		panel._diplomacy_button.tooltip_text = String(action.get("reason", "外交暂未解锁"))
	_sync_subtitle_row_visibility(panel)


static func _sync_subtitle_row_visibility(panel) -> void:
	if panel._subtitle_label == null:
		return
	var row := panel._subtitle_label.get_parent() as Control
	if row == null or row == panel._state.titles_box:
		return
	var diplo_visible: bool = panel._diplomacy_button != null and panel._diplomacy_button.visible
	var show_row: bool = panel._subtitle_label.visible or diplo_visible
	row.visible = show_row
	var band := row.get_parent() as Control
	if band != null and band.name == "SubtitleBand":
		band.visible = show_row


static func _apply_construction_action(panel, _action: Dictionary) -> void:
	panel.DetailWorkspaces.sync_build_dock(panel)



static func _sync_kpi_density(panel) -> void:
	if panel._inspector_root == null:
		return
	var dense: bool = panel._inspector_root.size.y > 1.0 \
		and panel._inspector_root.size.y < panel.DENSE_KPI_MAX_HEIGHT
	for card_value in panel._kpi_cards:
		(card_value as DossierKpiCard).dense = dense


static func set_model(panel, model: Dictionary, _rebuild_visible: bool = true) -> void:
	panel.set_model_for_selection(model)



static func set_player_controller(panel, controller) -> void:
	panel._player_controller = controller
	if panel._settlement_rename != null:
		panel._settlement_rename.set_player_controller(controller)
	if panel._object_detail_dialog != null:
		panel._object_detail_dialog.set_player_controller(controller)
	if panel._family_workspace != null:
		panel._family_workspace.set_player_controller(controller)



static func set_model_for_selection(panel, model: Dictionary) -> void:
	if panel._content_box == null:
		panel._ready()
	var new_cell_index := int(model.get("cell_index", -1))
	var cell_changed: bool = new_cell_index != panel._cell_index
	# 面板已经开着并显示着另一格时，换格应停在当前页签（新格有这个页签才行），
	# 只有面板刚打开或新格没有该页签时才落到默认页签。
	# A fog placeholder has no tabs. The first published model for that same
	# cell must choose its default, not inherit the placeholder's fallback.
	var had_tabs: bool = not panel._model.get("tabs", []).is_empty()
	var choose_default: bool = not had_tabs or (cell_changed and not panel.visible)
	var construction_action: Dictionary = model.get("construction_action", {})
	var military_action: Dictionary = model.get("military_action", {})
	var keep_construction: bool = cell_changed and panel.building_workspace_open() \
		and bool(construction_action.get("available", false))
	var keep_military: bool = cell_changed and panel.military_workspace_open() \
		and bool(military_action.get("available", false))
	if cell_changed:
		panel._state.scroll_by_tab.clear()
		panel._state.list_scroll_by_tab.clear()
		panel._pending_tax.clear()
		panel._draft_tax.clear()
		panel._state.deferred_object_detail_payload.clear()
		panel._state.return_to_construction_after_detail = false
		panel._state.return_to_military_after_detail = false
		panel._section_collapsed.clear()
		panel._kpi_values.clear()
		if not keep_construction and not keep_military:
			panel.close_detail(false)
		panel._state.construction_model = {}
		panel._state.military_cell_model = {}
		panel._cell_index = new_cell_index
		if panel._scroll != null:
			panel._scroll.scroll_vertical = 0
		if panel._list_scroll != null:
			panel._list_scroll.scroll_vertical = 0
	panel._model = model
	if panel._model.is_empty():
		panel._apply_diplomacy_action({})
		_apply_construction_action(panel, {})
		panel._publish_population_discontent({})
		return
	panel._apply_header(panel._model.get("header", {}), false)
	if cell_changed and panel.visible and panel.is_inside_tree():
		UIAnimation.crossfade(panel._state.titles_box, UITokens.ANIM_FAST)
	panel._apply_colonization_action(panel._model.get("colonization_action", {}))
	panel._apply_diplomacy_action(panel._model.get("diplomacy_action", {}))
	_apply_construction_action(panel, panel._model.get("construction_action", {}))
	panel._apply_kpis(panel._model.get("kpis", []), not cell_changed)
	var tabs: Array = panel._model.get("tabs", [])
	var preferred_tab := String(panel._model.get("default_tab", ""))
	if choose_default and not preferred_tab.is_empty() \
			and panel._has_tab(tabs, preferred_tab):
		panel._current_tab = preferred_tab
	elif not panel._has_tab(tabs, panel._current_tab):
		panel._current_tab = preferred_tab if not preferred_tab.is_empty() and panel._has_tab(tabs, preferred_tab) else "geography"
	# 页签集合会随视野状态变化（未探索 0 个 / 已探索 1 个 / 可见 5 个），
	# 所以按签名判断是否需要重设章节索引。
	var signature: String = panel._tabs_signature(tabs)
	if signature != panel._state.tabs_signature_cache:
		panel._state.tabs_signature_cache = signature
		panel._chapter_nav.set_chapters(panel._chapter_spec(tabs), panel._current_tab)
	else:
		panel._chapter_nav.select(panel._current_tab, false)
	panel._chapter_nav.visible = tabs.size() > 1
	if not tabs.is_empty():
		panel._request_tab_data_if_missing(panel._current_tab)
	panel._render_content(false)
	panel._mobile_stack.on_model_applied(panel, cell_changed)
	if keep_construction:
		panel.DetailWorkspaces.refresh_building_workspace_for_new_cell(panel)
	if keep_military:
		panel.DetailWorkspaces.refresh_military_workspace_for_new_cell(panel)
	if cell_changed:
		panel._animate_content_in()



static func apply_live_patch(panel, patch: Dictionary) -> void:
	if patch.is_empty() or panel._content_box == null:
		return
	if patch.has("header"):
		var header: Dictionary = patch.get("header", {})
		panel._model["header"] = header
		panel._apply_header(header, true)
	if patch.has("diplomacy_action"):
		var diplo_action: Dictionary = patch.get("diplomacy_action", {})
		panel._model["diplomacy_action"] = diplo_action
		panel._apply_diplomacy_action(diplo_action)
	if patch.has("kpis"):
		var kpis: Array = patch.get("kpis", [])
		panel._model["kpis"] = kpis.duplicate()
		panel._apply_kpis(kpis, true)
	if patch.has("construction_action"):
		var action: Dictionary = patch.get("construction_action", {})
		panel._model["construction_action"] = action
		_apply_construction_action(panel, action)
		if not bool(action.get("available", false)) and panel.building_workspace_open():
			panel.close_detail(false)
	if patch.has("military_action"):
		var mil_action: Dictionary = patch.get("military_action", {})
		panel._model["military_action"] = mil_action
		_apply_construction_action(panel, mil_action)
		if not bool(mil_action.get("available", false)) and panel.military_workspace_open():
			panel.close_detail(false)
	var patch_tab := String(patch.get("tab_id", ""))
	if not patch.has("category"):
		return
	if patch_tab != "":
		panel.set_tab_category(patch_tab, patch.get("category", {}))
	if patch_tab != panel._current_tab:
		return
	var category: Dictionary = (panel._model.get("categories", {}) as Dictionary).get(patch_tab, {})
	if panel._category_structure(category) != panel._state.content_structure:
		panel._render_content(false)
	else:
		panel._apply_category_patch(category)
		panel._publish_population_discontent(category)



static func apply_published_gdp(panel, gdp_kpi: Dictionary) -> void:
	if gdp_kpi.is_empty() or panel._content_box == null:
		return
	var kpis: Array = (panel._model.get("kpis", []) as Array).duplicate()
	if kpis.is_empty():
		return
	var target_id := String(gdp_kpi.get("id", "kpi_gdp"))
	for i in range(kpis.size()):
		var item = kpis[i]
		if item is Dictionary and String((item as Dictionary).get("id", "")) == target_id:
			kpis[i] = gdp_kpi
			panel._model["kpis"] = kpis
			panel._apply_kpis(kpis, true)
			return



static func set_tab_category(panel, tab_id: String, category: Dictionary) -> void:
	if tab_id == "" or category.is_empty():
		return
	var categories: Dictionary = panel._model.get("categories", {})
	# 忙碌是暂态，不能用它覆盖已经显示的已提交内容。
	if bool(category.get("data_pending", false)) and categories.has(tab_id) \
			and not bool((categories[tab_id] as Dictionary).get("data_pending", false)):
		return
	categories[tab_id] = category
	panel._model["categories"] = categories


static func _publish_population_discontent(panel, category: Dictionary) -> void:
	var show_discontent: bool = panel._current_tab == "population" \
		or (panel._current_tab == "economy" and panel.economy_segment() == "population")
	panel._state.presented_population_discontent = category.get("class_discontent", {}) \
		if show_discontent else {}
	panel._emit_population_discontent()



static func _emit_population_discontent(panel) -> void:
	if panel._inspector_root != null and panel._inspector_root.is_visible_in_tree() \
			and not panel._state.presented_population_discontent.is_empty():
		panel.population_discontent_changed.emit(panel._cell_index, panel._state.presented_population_discontent)
	else:
		panel.population_discontent_changed.emit(-1, {})


## 切页或换格后正文逐块淡入：每块错开 28ms，总时长不超过约 0.3s。
static func _animate_content_in(panel) -> void:
	if not panel.visible or not panel.is_inside_tree():
		return
	UIAnimation.stagger_children_in(panel._content_box, 0.028, 8, UITokens.ANIM_FAST)


static func _on_tab_selected(panel, tab_id: String) -> void:
	if panel._scroll != null:
		panel._state.scroll_by_tab[panel._current_tab] = panel._scroll.scroll_vertical
	if panel._list_scroll != null:
		panel._state.list_scroll_by_tab[panel._current_tab] = panel._list_scroll.scroll_vertical
	if panel.detail_open() and not panel.building_workspace_open() and not panel.military_workspace_open():
		panel.close_detail()
	panel._current_tab = tab_id
	var default_tab := String(panel._model.get("default_tab", ""))
	if default_tab == "overview" or default_tab == "population":
		panel._state.last_settled_tab = tab_id
	elif default_tab == "geography":
		panel._state.last_wild_tab = tab_id
	if panel._chapter_nav != null:
		panel._chapter_nav.select(tab_id)
	panel.tab_data_requested.emit(tab_id)
	panel._render_content(false)
	panel._mobile_stack.on_tab_selected(panel, tab_id)
	panel.call_deferred("_restore_tab_scroll", tab_id)
	panel._animate_content_in()



static func _restore_tab_scroll(panel, tab_id: String) -> void:
	if tab_id != panel._current_tab:
		return
	if panel._scroll != null:
		panel._scroll.scroll_vertical = int(panel._state.scroll_by_tab.get(tab_id, 0))
	if panel._list_scroll != null:
		panel._list_scroll.scroll_vertical = int(panel._state.list_scroll_by_tab.get(tab_id, 0))


static func reset_for_world(panel) -> void:
	panel._model.clear()
	panel._cell_index = -1
	panel._current_tab = "geography"
	panel._publish_population_discontent({})
	panel._state.scroll_by_tab.clear()
	panel._state.list_scroll_by_tab.clear()
	panel._state.last_settled_tab = ""
	panel._state.last_wild_tab = ""
	panel._state.economy_segment = "population"
	panel._state.economy_focus_armed = false
	panel._state.economy_focus_row = ""
	panel._state.economy_focus_kind = ""
	panel._state.economy_focus_open = false
	panel._state.last_construction_sector = ""
	panel._state.last_construction_sort = "recommended"
	panel._state.last_construction_search = ""
	panel._state.return_to_construction_after_detail = false
	panel._state.return_to_military_after_detail = false
	panel._state.military_cell_model = {}
	_apply_construction_action(panel, {})
	panel._pending_tax.clear()
	panel._draft_tax.clear()
	panel.close_detail(false)
	if panel._military_dossier != null:
		panel._military_dossier.clear()
	panel._directory_available = true
	panel._state.has_list_wing = false
	panel._state.tabs_signature_cache = ""
	panel._section_collapsed.clear()
	panel._kpi_values.clear()
	panel._clear_block_controls()
	if panel._list_content != null:
		for child in panel._list_content.get_children():
			panel._list_content.remove_child(child)
			child.queue_free()
	if panel._state.list_shell != null:
		panel._state.list_shell.visible = false
	panel._notify_list_wing_changed()
	if panel._chapter_nav != null:
		panel._chapter_nav.set_chapters([], "")
	if panel._scroll != null:
		panel._scroll.scroll_vertical = 0
	if panel._list_scroll != null:
		panel._list_scroll.scroll_vertical = 0


static func _render_content(panel, reset_scroll: bool) -> void:
	panel._capture_tax_drafts()
	for child in panel._content_box.get_children():
		panel._content_box.remove_child(child)
		child.queue_free()
	if panel._list_content != null:
		for child in panel._list_content.get_children():
			panel._list_content.remove_child(child)
			child.queue_free()
	panel._clear_block_controls()
	panel._tax_context = {}
	panel._tax_editors.clear()
	panel._page_tax_editors.clear()
	panel._page_tax_section = null
	panel._reset_tax_button = null
	var categories: Dictionary = panel._model.get("categories", {})
	var data: Dictionary = categories.get(panel._current_tab, {})
	panel._state.content_structure = panel._category_structure(data)
	panel._build_category_content(data)
	panel._rebuild_tax_editor_registry()
	panel._restore_tax_drafts()
	if reset_scroll:
		if panel._scroll != null:
			panel._scroll.scroll_vertical = 0
		if panel._list_scroll != null:
			panel._list_scroll.scroll_vertical = 0
	panel._sync_split_layout()
	panel._notify_list_wing_changed()
	panel._publish_population_discontent(data)
	_apply_economy_focus(panel)


static func _open_economy_segment(panel) -> void:
	if panel.detail_open() and not panel.building_workspace_open() and not panel.military_workspace_open():
		panel.close_detail(false)
	if panel._current_tab != "economy":
		if panel._has_tab(panel._model.get("tabs", []), "economy"):
			_on_tab_selected(panel, "economy")
		return
	panel.tab_data_requested.emit("economy")
	_render_content(panel, false)


static func _apply_economy_focus(panel) -> void:
	if not panel._state.economy_focus_armed or panel._current_tab != "economy":
		return
	panel._state.economy_focus_armed = false
	var row_id := String(panel._state.economy_focus_row)
	var kind := String(panel._state.economy_focus_kind)
	if row_id.is_empty():
		var picked := _urgent_economy_row(panel)
		row_id = String(picked.get("row_id", ""))
		kind = String(picked.get("kind", ""))
	if row_id.is_empty():
		return
	var request := {"kind": kind, "row_id": row_id}
	if kind == "cohort":
		var cohort = _row_data(panel._cohort_list, row_id)
		request["profession_id"] = String(cohort.get("profession_id", ""))
	if panel._state.economy_focus_open:
		panel._request_object_detail(request)
	else:
		for list in [panel._cohort_list, panel._market_list, panel._building_list]:
			if list != null and list.has_method("set_selected"):
				list.set_selected(row_id)


static func _urgent_economy_row(panel) -> Dictionary:
	match panel.economy_segment():
		"market":
			return _lowest_or_highest(panel._market_list, "shortage_float", true, "good")
		"buildings":
			return _halted_building(panel._building_list)
		_:
			return _lowest_or_highest(panel._cohort_list, "satisfaction_float", false, "cohort")


static func _row_data(list, row_id: String) -> Dictionary:
	if list == null or not ("_row_data" in list):
		return {}
	var data: Dictionary = list._row_data
	return data.get(row_id, {})


static func _lowest_or_highest(list, field: String, highest: bool, kind: String) -> Dictionary:
	if list == null or not ("_row_data" in list):
		return {}
	var rows: Dictionary = list._row_data
	if rows.is_empty():
		return {}
	var best_id := ""
	var best := -INF if highest else INF
	for row_id in rows.keys():
		var row: Dictionary = rows[row_id]
		if not bool(row.get("visible", true)):
			continue
		var value := float(row.get(field, 0.0))
		if best_id.is_empty() or (highest and value > best) or (not highest and value < best):
			best = value
			best_id = String(row_id)
	if best_id.is_empty():
		return {}
	return {"row_id": best_id, "kind": kind}


static func _halted_building(list) -> Dictionary:
	if list == null or not ("_row_data" in list):
		return {}
	var rows: Dictionary = list._row_data
	if rows.is_empty():
		return {}
	var fallback := ""
	for row_id in rows.keys():
		var row: Dictionary = rows[row_id]
		if not bool(row.get("visible", true)):
			continue
		if fallback.is_empty():
			fallback = String(row_id)
		if String(row.get("status", "")).contains("停产"):
			return {"row_id": String(row_id), "kind": "building"}
	if fallback.is_empty():
		return {}
	return {"row_id": fallback, "kind": "building"}



static func _request_tab_data_if_missing(panel, tab_id: String) -> void:
	var categories: Dictionary = panel._model.get("categories", {})
	if not categories.has(tab_id):
		panel.tab_data_requested.emit(tab_id)



static func _category_structure(panel, data: Dictionary) -> String:
	return panel.InspectorStructure._category_structure(data)



static func _tabs_signature(panel, tabs: Array) -> String:
	return panel.InspectorStructure._tabs_signature(tabs)



static func _has_tab(panel, tabs: Array, tab_id: String) -> bool:
	for raw in tabs:
		var tab: Dictionary = raw
		if String(tab.get("id", "")) == tab_id:
			return true
	return false
