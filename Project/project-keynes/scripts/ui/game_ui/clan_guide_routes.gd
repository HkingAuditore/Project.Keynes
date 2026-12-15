extends RefCounted

## 定位只走正式选格、卷宗、营造和派遣入口。所有购买和派遣均由玩家确认。
const SEGMENTS := {"population":"population", "market":"market", "buildings":"buildings", "production":"buildings"}
const FINANCE := {"treasury":"treasury", "tax":"tax", "review":"tax"}
const SECTIONS := ["technology", "politics", "military", "diplomacy"]


static func cell_for(guide, id: String) -> int:
	if id == "production" and guide.built_cell >= 0:
		return guide.built_cell
	if id == "settlement":
		return guide.new_cell
	return guide.home


static func locate(ui: GameUIManager, guide, id: String) -> String:
	var player = ui._player_controller
	if player == null or ui._map == null:
		return "等待聚落载入。"
	if player.family_founding_locked():
		var markers = ui.get_node("UIRoot/HUDLayer/DecisionMarkerLayer")
		if not ui._family_founding_dialog.is_offer_open():
			markers._family_marker.pressed.emit()
		elif ui._family_founding_dialog.is_collapsed():
			ui._family_founding_dialog.set_collapsed(false)
		return "先选择一户家族。比较家风的适用条件，再确认立族。"
	if not player.player_confirmation_reason().is_empty():
		return "请先处理当前待答事项。"
	if ui._colonization_panel.visible:
		if id == "land":
			ui._open_dispatch_progress()
			return ""
		if id == "dispatch":
			if ui._colonization_panel._current_tab != "quotes":
				ui._colonization_panel._on_tab_selected("quotes")
			return ""
		return "请先关闭开拓窗口，保留当前计划。"
	if id in SECTIONS:
		var reason: String = player.panel_access.lock_reason(id)
		if reason.is_empty():
			ui.open_country_section(id)
		return reason
	if FINANCE.has(id):
		ui.open_country_section("economy", FINANCE[id])
		return ""
	if ui._country_panel.is_panel_open():
		ui.close_country_panel()
	if id == "land":
		ui._open_dispatch_progress()
		return ""
	if id == "settlement" and guide.new_cell < 0:
		return "先完成一次开拓，再来看看新聚落。"
	var index := cell_for(guide, id)
	if index < 0 or index >= ui._map.cell_count():
		return "请选择一处自己的聚落。"
	if id == "dispatch":
		ui._open_colonization_target(-1, 0, index)
		return ""
	var panel := ui._right_panel
	if panel._cell_index != index or not panel.visible:
		player.select_cell(ui._map.cell_at(index))
	if panel._cell_index != index:
		return "请结束地图上的当前操作，再定位聚落。"
	panel.close_detail(false)
	if SEGMENTS.has(id):
		panel.select_economy_segment(SEGMENTS[id])
	elif id == "families":
		panel.select_tab("families")
	elif id == "build":
		panel.select_economy_segment("buildings")
		panel.open_construction_for_building("", "")
	elif id == "settlement":
		panel.select_tab("geography")
	else:
		panel.select_tab("overview")
	return ""


static func building_row(panel: InspectorPanel, guide) -> Dictionary:
	if panel._building_list == null or panel._cell_index != guide.built_cell:
		return {}
	var category: Dictionary = panel._model.get("categories", {}).get("economy", {})
	for row: Dictionary in category.get("building_rows", []):
		if row.get("building_type_id") == guide.built_type and row.get("visible", true):
			return row
	return {}


static func default_tax_editor(ui: GameUIManager) -> SpinBox:
	var workspace = ui._country_panel._economy_dossier.economy_workspace()
	for card: Dictionary in workspace._rows.values():
		if card.get("is_default", false):
			for spin: SpinBox in card.spins.values():
				if spin.is_visible_in_tree() and spin.editable:
					return spin
	return null


static func target(ui: GameUIManager, guide, id: String) -> Control:
	var country := ui._country_panel
	if id in SECTIONS or FINANCE.has(id):
		if not country.is_panel_open():
			return null
		if FINANCE.has(id):
			if country.current_section() == "economy" and country._economy_dossier.current_chapter() == FINANCE[id]:
				var workspace := country._economy_dossier.economy_workspace() as EconomyWorkspace
				if not workspace._model.get("available", false):
					return null
				if id == "tax":
					return default_tax_editor(ui)
				if id == "review":
					return workspace._tax_card
				var nav := country._economy_dossier._chapter_nav
				return nav if nav.is_visible_in_tree() else workspace
		elif country.current_section() == id:
			if country._section_title.is_visible_in_tree():
				return country._section_title
			# 紧凑布局收起国家页标题，改为标记当前可见的卷宗。
			return {"technology": country._technology_workspace, "politics": country._politics_workspace,
				"military": country._military_workspace, "diplomacy": country._diplomacy_workspace}[id]
		return null
	if id in ["dispatch", "land"]:
		var planner := ui._colonization_panel
		if not planner.visible:
			return null
		if id == "land":
			return planner._tabs if planner._current_tab == "expeditions" else null
		return planner._start if planner._start.is_visible_in_tree() else planner._tabs
	var panel := ui._right_panel
	if not panel.visible or country.is_panel_open() or panel._cell_index != cell_for(guide, id):
		return null
	if id == "build" and panel.building_workspace_open():
		var workspace := panel._construction_workspace
		for row in workspace._rows_by_id.values():
			if row is BuildingOptionRow and row._build.is_visible_in_tree() and not row._build.disabled:
				return row._build
		return workspace._sector_nav
	if id == "families" and panel.current_tab() == "families":
		return panel._chapter_nav if panel._chapter_nav.is_visible_in_tree() else panel._family_list
	if id in ["home", "settlement"]:
		return panel._title_label
	if SEGMENTS.has(id) and panel.current_tab() == "economy" and panel.economy_segment() == SEGMENTS[id]:
		var list = {"population": panel._cohort_list, "market": panel._market_list,
			"buildings": panel._building_list}[SEGMENTS[id]]
		if list is Control and list.is_visible_in_tree():
			return list
	return null
