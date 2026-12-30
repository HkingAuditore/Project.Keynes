extends RefCounted

## Navigation only. Never submits a command or selects a family, amount or reward.
static func editing_dispatch(ui: GameUIManager) -> bool:
	var planner := ui._colonization_panel
	return planner != null and (planner.visible or planner.is_target_picking() or planner.is_source_picking())

static func locate(ui: GameUIManager, player: PlayerController, action: String, cell: int, subject: int) -> String:
	if ui._map == null: return "等待地图载入。"
	if player.family_founding_locked() or not player.player_confirmation_reason().is_empty():
		return "请先处理待答事项。"
	if editing_dispatch(ui): return "派遣草稿仍在编辑，请先返回地图。"
	match action:
		"annual":
			var start := 0
			while true:
				var list: Dictionary = player._runtime_host.annual_report_history(start, 64)
				var rows: Array = list.get("reports", [])
				for row in rows:
					if int(row.get("year", -1)) == subject:
						player._annual_report_flow._show(int(row.id), false)
						return ""
				if rows.size() < 64: break
				start += rows.size()
			return "这一年的年报尚未生成或未收录。"
		"era": ui._on_era_indicator_pressed()
		"treasury", "tax", "market", "industry", "strata":
			ui.open_country_section("economy", action)
			if action in ["market", "industry"] and cell >= 0:
				var dossier := ui._country_panel._economy_dossier
				dossier.set_scope(cell)
				if action == "industry" and subject >= 0: dossier.focus_industry_building(subject)
		"politics", "ideology", "districts", "military", "corps", "diplomacy", "technology":
			var section: String = {"ideology":"politics", "districts":"politics", "corps":"military"}.get(action, action)
			var reason: String = player.panel_access.lock_reason(section)
			if not reason.is_empty(): return reason
			ui.open_country_section(section)
			if action in ["ideology", "districts"]: ui._country_panel._politics_workspace.select_tab(action)
			if action == "corps": ui._country_panel._military_workspace.select_chapter("corps")
			if action == "technology" and subject >= 0:
				ui._country_panel._technology_workspace._focus_technology.call_deferred(subject)
		"progress": ui._open_dispatch_progress()
		"dispatch", "site", "population", "buildings", "geography", "families", "producer":
			if cell < 0 or cell >= ui._map.cell_count(): return "地点已失效，请查看最新的候选。"
			var search := ""
			if action == "producer":
				for goal in player.panel_access.council.frame.get("goals", []):
					var option: Dictionary = goal.get("research_source", {})
					if not option.is_empty() and option.cell == cell and option.type == subject:
						search = player._economy_facade.building_display_name(subject)
				if search.is_empty(): return "科研供给条件已变化，请核对最新建议。"
			if action == "dispatch":
				ui._open_colonization_target(-1, 0, cell)
				return ""
			player.focus_cell(cell)
			if action == "site":
				ui._open_colonization_target(cell)
				return ""
			var panel := ui._right_panel
			if panel._cell_index != cell or not panel.visible: player.select_cell(ui._map.cell_at(cell))
			if panel._cell_index != cell: return "请先结束当前地图操作。"
			if action == "producer": panel.open_construction_for_building("", search)
			elif action in ["population", "buildings"]: panel.select_economy_segment(action)
			else: panel.select_tab(action)
		_: return "当前位置不可用。"
	return ""
