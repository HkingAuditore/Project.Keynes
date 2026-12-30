extends RefCounted

## Navigation only. Never submits a command or selects a family, amount or reward.
static func editing_dispatch(ui: GameUIManager) -> bool:
	var planner := ui._colonization_panel
	return planner != null and (planner.visible or planner.is_target_picking() or planner.is_source_picking())


static func locate(ui: GameUIManager, player: PlayerController, action: String, cell: int, subject: int) -> String:
	if ui._map == null:
		return "等待地图载入。"
	if player.family_founding_locked() or not player.player_confirmation_reason().is_empty():
		return "请先处理待答事项。"
	if editing_dispatch(ui):
		return "派遣草稿仍在编辑，请先返回地图。"
	match action:
		"era":
			ui._on_era_indicator_pressed()
		"treasury", "tax", "industry", "strata":
			ui.open_country_section("economy", action)
			if action == "industry" and cell >= 0:
				var dossier := ui._country_panel._economy_dossier
				dossier.set_scope(cell)
				if subject >= 0:
					dossier.focus_industry_building(subject)
		"politics", "ideology", "districts", "military", "corps", "diplomacy", "trade_country", "technology":
			var section: String = {"ideology": "politics", "districts": "politics", "corps": "military", "trade_country": "diplomacy"}.get(action, action)
			var reason: String = player.panel_access.lock_reason(section)
			if not reason.is_empty():
				return reason
			ui.open_country_section(section)
			if action in ["ideology", "districts"]:
				ui._country_panel._politics_workspace.select_tab(action)
			if action == "corps":
				ui._country_panel._military_workspace.select_chapter("corps")
			if action == "trade_country":
				var workspace = ui._country_panel._diplomacy_workspace
				if workspace != null:
					if subject > 0:
						workspace.focus_country(subject)
					workspace.select_tab("market")
			if action == "technology" and subject >= 0:
				ui._country_panel._technology_workspace._focus_technology.call_deferred(subject)
		"progress":
			ui._open_dispatch_progress()
		"dispatch", "site", "population", "market", "buildings", "geography", "families", "producer", "build_pick":
			if action == "market" and cell < 0:
				ui.open_country_section("economy", "market")
				return ""
			if cell < 0 or cell >= ui._map.cell_count():
				return "地点已失效，请查看最新建议。"
			var search := ""
			if action == "producer":
				var option: Dictionary = player.panel_access.council.frame.get("research_source", {})
				if not option.is_empty() and int(option.get("cell", -1)) == cell and int(option.get("type", -1)) == subject:
					search = player._economy_facade.building_display_name(subject)
				if search.is_empty():
					return "科研供给条件已变化，请核对最新建议。"
			elif action == "build_pick":
				if subject >= 0 and player._economy_facade != null:
					search = String(player._economy_facade.building_display_name(subject))
			if action == "dispatch":
				ui._open_colonization_target(-1, 0, cell)
				return ""
			if action in ["market", "population"] and ui._country_panel != null and ui._country_panel.is_panel_open():
				ui.close_country_panel()
			player.focus_cell(cell)
			if action == "site":
				ui._open_colonization_target(cell)
				return ""
			var panel := ui._right_panel
			if panel._cell_index != cell or not panel.visible:
				player.select_cell(ui._map.cell_at(cell))
			if panel._cell_index != cell:
				return "请先结束当前地图操作。"
			if action in ["market", "population"]:
				panel.close_detail(false)
			var can_build := bool(player.panel_access.council.frame.get("can_build_civil", true))
			if not can_build and action in ["producer", "build_pick"]:
				panel.select_economy_segment("buildings")
			elif action == "producer" or (action == "build_pick" and not search.is_empty()):
				panel.open_construction_for_building("", search)
			elif action in ["population", "market", "buildings", "build_pick"]:
				panel.select_economy_segment("buildings" if action == "build_pick" else action)
			else:
				panel.select_tab(action)
		_:
			return "当前位置不可用。"
	return ""
