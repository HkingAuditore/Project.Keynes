extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var failures := PackedStringArray()
	_check_view_model_contract(failures)
	_check_pending_family_detail_contract(failures)
	await _check_workspace_interaction(failures)
	await _check_layout_refresh_and_branch_hub(failures)
	if failures.is_empty():
		print("[family-workspace-ui] PASS")
		quit(0)
	else:
		for failure in failures:
			push_error("[family-workspace-ui] FAIL: %s" % failure)
		quit(1)


func _check_view_model_contract(failures: PackedStringArray) -> void:
	var family_theme := load("res://assets/themes/family_workspace_theme.tres") as Theme
	if family_theme == null or family_theme.default_font_size < 17:
		failures.append("family workspace typography fell below the readable size floor")
	elif not family_theme.default_font is FontVariation or \
			(family_theme.default_font as FontVariation).base_font.resource_path \
			!= "res://assets/fonts/swei/SweiGothicLegCJKsc-Regular.woff2":
		failures.append("family workspace body does not use the shared complete CJK regular font")
	if family_theme != null:
		var metric_font := family_theme.get_font("font", "FamilyMetricValue") as FontVariation
		if metric_font == null or metric_font.base_font.resource_path \
				!= "res://assets/fonts/swei/SweiGothicLegCJKsc-Bold.woff2":
			failures.append("family numeric readouts do not use the true bold face")
	if family_theme != null:
		var card_style := family_theme.get_stylebox(&"panel", &"FamilyCard")
		var summary_style := family_theme.get_stylebox(&"panel", &"FamilySummaryBand")
		if not card_style is StyleBoxTexture or not summary_style is StyleBoxTexture:
			failures.append("family cards lost their bitmap nine-patch treatment")
		else:
			var card_texture := (card_style as StyleBoxTexture).texture
			if card_texture == null or card_texture.get_width() > 1024 \
					or (card_style as StyleBoxTexture).get_texture_margin(SIDE_LEFT) > 26.0:
				failures.append("family card bitmap was not cropped/downsampled for compact corners")
	var fog_map := MapData.new(1, 1)
	fog_map.visible_arr = PackedByteArray([0])
	fog_map.explored_arr = PackedByteArray([1])
	var fog_cell := HexCell.new(0, 0)
	fog_cell.index = 0
	var fog_view_model := CellInspectorViewModel.new()
	fog_view_model.set_context(fog_map, null, null, null, 0.42, 22.0)
	if not fog_view_model.build_family_detail(fog_cell,
			{"kind": "family", "row_id": "family_17"}).is_empty():
		failures.append("explored-but-not-visible cell bypassed family detail fog gate")
	var model := CellInspectorViewModel.family_workspace_model({
		"kind": "family", "row_id": "family_17", "name": "白桥堡曾氏",
		"subtitle": "家族 · 区域 30, 30 · 新征家",
		"row": {
			"family_handle": 17, "population": "5.15万", "net_worth": "51.5万",
			"owned_buildings": "24", "founded_day": 0,
			"prestige_level": 4, "prestige_score_q16": 58982,
			"trait_rows": [
				{"id": "steady", "name": "稳固", "core": true, "value": "核心特性", "detail": "忠诚度 +20%", "effect_summary": "忠诚度 +20%"},
				{"id": "steady", "name": "稳固", "core": true, "value": "核心特性", "detail": "忠诚度 +20%", "effect_summary": "忠诚度 +20%"},
				{"id": "keeper", "name": "守护者", "core": false, "value": "附加特性"},
			],
			"behavior_rows": [
				{"id": "3:tea", "name": "茶", "axis": 3, "axis_name": "商品消费", "factor_percent": 42.0, "factor_text": "42.0%", "deviation": 58.0},
				{"id": "0:farm:legacy", "name": "农庄", "axis": 0, "axis_name": "投资", "factor_percent": 115.0, "factor_text": "115.0%", "deviation": 15.0},
				{"id": "0:farm", "name": "农庄", "axis": 0, "axis_name": "投资", "factor_percent": 172.0, "factor_text": "172.0%", "deviation": 72.0},
			],
			"effect_rows": [
				{"id": "effect:4:a", "kind": "effect", "cell": 4, "name": "丰收"},
				{"id": "effect:9:a", "kind": "effect", "cell": 9, "name": "丰收"},
			],
			"notable_person_rows": [],
			"branch_rows": [{"id": "branch:4", "cell": 4}],
		},
	})
	if model.is_empty() or int(model.get("actions", {}).get("family_handle", 0)) != 17:
		failures.append("family workspace model did not preserve family identity")
	var summary: Array = model.get("summary", [])
	if summary.size() != 4 or String(summary[0].get("value", "")) != "5.15万" \
			or String(summary[1].get("value", "")) != "51.5万":
		failures.append("Chinese compact values were not preserved in summary")
	var preferences: Array = model.get("pages", {}).get("preferences", [])
	if preferences.size() != 2 or int(preferences[0].get("axis", -1)) != 0:
		failures.append("preferences were not grouped in semantic axis order")
	elif not is_equal_approx(float(preferences[0].get("factor_percent", 0.0)), 172.0):
		failures.append("duplicate preference rows did not retain the strongest deviation")
	elif String(preferences[0].get("icon", "")).is_empty() \
			or String(preferences[0].get("delta_text", "")) != "+72%":
		failures.append("preference rows did not compute semantic icon or baseline delta")
	var traits: Array = model.get("pages", {}).get("traits", [])
	if traits.size() != 2 or not String(traits[0].get("effect_summary", "")).is_empty():
		failures.append("duplicate traits or duplicate detail/effect text were not collapsed")
	var overview: Dictionary = model.get("pages", {}).get("overview", {})
	if String((overview.get("preferences", []) as Array)[0].get("name", "")) != "农庄":
		failures.append("overview did not select the greatest baseline deviation")
	var effects: Array = model.get("pages", {}).get("effects", [])
	if effects.size() != 2 or int(effects[0].get("cell", -1)) == int(effects[1].get("cell", -1)):
		failures.append("same-name effects on different branches were collapsed")
	if not (model.get("pages", {}).get("people", []) as Array).is_empty():
		failures.append("empty notable-person state was not preserved")


func _check_workspace_interaction(failures: PackedStringArray) -> void:
	var host := Control.new()
	host.size = Vector2(960.0, 680.0)
	get_root().add_child(host)
	var workspace := (load("res://scenes/ui/family_workspace.tscn") as PackedScene) \
		.instantiate() as FamilyWorkspace
	host.add_child(workspace)
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pinned_sample := _sample_model()
	pinned_sample.actions.merge({"stable_id": 144, "cell": 4, "effects": {}})
	pinned_sample.header.prestige_level = 4
	workspace.show_family(pinned_sample, false)
	await process_frame
	if not workspace._pin_button.is_visible_in_tree() or workspace._pin_button.size.x < 40:
		failures.append("dossier needs an accessible pin button outside hidden heading")
	if workspace._pin_button.text != "钉选": failures.append("untracked family needs a clear pin action")
	workspace.set_pinned_cells({144: 8, 2: 1, 3: 1})
	if workspace._pin_button.text != "改钉此支" or workspace._pin_button.disabled:
		failures.append("another branch remains selectable with three pins")
	workspace.set_pinned_cells({144: 4})
	if workspace._pin_button.text != "取消钉选": failures.append("pin action follows this branch")
	workspace.set_pinned_cells({1: 4, 2: 1, 3: 1})
	if not workspace._pin_button.disabled: failures.append("fourth house is refused")
	workspace.set_pinned_cells({})
	var overview_effect_card := workspace.get_node("%PageHost").find_child(
		"OverviewEffects", true, false) as PanelContainer
	var overview_pref_bars := workspace.get_node("%PageHost").find_child(
		"OverviewPrefBars", true, false) as DossierBarList
	var overview_branch_meters := workspace.get_node("%PageHost").find_child(
		"OverviewBranchMeters", true, false) as InspectorMeterList
	if overview_pref_bars == null or overview_pref_bars.row_count() != 4:
		failures.append("overview preference DossierBarList was not built with 4 rows")
	if overview_branch_meters == null or overview_branch_meters.meter_count() < 2:
		failures.append("overview branch InspectorMeterList was not built")
	if overview_effect_card == null:
		failures.append("overview effect card was not built")
	else:
		var effect_grid := overview_effect_card.find_child(
			"OverviewEffectsGrid", true, false) as GridContainer
		if effect_grid == null or effect_grid.get_child_count() != 4:
			failures.append("overview effect grid did not retain all effect rows")
		if effect_grid != null:
			for item_root in effect_grid.get_children():
				var effect_name := (item_root as Control).find_child("Name", true, false) as Label
				if effect_name == null or effect_name.text_overrun_behavior != TextServer.OVERRUN_TRIM_ELLIPSIS:
					failures.append("long overview effect title can overflow its grid cell")
					break
	if workspace.get_viewport().gui_get_focus_owner() != workspace.get_node("%NavOverview"):
		failures.append("family workspace did not assign an initial keyboard focus")
	var page_area := workspace.get_node("SafeMargin/Main/PageArea") as Control
	var local_left := page_area.global_position.x - workspace.global_position.x
	var viewport_width := workspace.get_viewport_rect().size.x
	if workspace.size.x >= viewport_width * 0.75:
		var expected_left := FamilyWorkspace.RAIL_WIDTH + 28.0
		if absf(local_left - expected_left) > 2.0:
			failures.append("full-width workspace did not inset content past the book spine")
	var active_nav_label := workspace.get_node("%NavOverview/Visual").get_child(1) as Label
	if active_nav_label.get_theme_constant("outline_size") < 2:
		failures.append("active family navigation label lacks a contrast outline")
	if workspace.current_page() != "overview" or workspace.cached_page_count() != 1:
		failures.append("workspace did not lazily build the overview page")
	var overview_page := workspace.get_node("%PageHost").get_child(0) as Control
	if overview_page == null or overview_page.get_node_or_null("BottomSafeSpacer") == null:
		failures.append("family page lacks bottom scroll safe space")
	for page_id in ["traits", "preferences", "effects", "people", "branches"]:
		workspace.select_page(page_id, false)
		await process_frame
	if workspace.cached_page_count() != 6:
		failures.append("six-page navigation did not cache all page roots")
	workspace.select_page("preferences", false)
	await process_frame
	var scroll := workspace.get_node("%PageScroll") as ScrollContainer
	_check_page_horizontal_bounds(workspace, failures)
	scroll.scroll_vertical = 60
	await process_frame
	workspace.select_page("traits", false)
	workspace.select_page("preferences", false)
	await process_frame
	if scroll.scroll_vertical != 60:
		failures.append("page scroll position was not restored")
	var before_count := workspace.content_node_count()
	var refreshed := _sample_model()
	refreshed.header.prestige_progress_text = "91.0%"
	refreshed.pages.preferences[0].factor_percent = 133.0
	refreshed.pages.preferences[0].factor_text = "133.0%"
	workspace.set_model(refreshed)
	await process_frame
	if workspace.content_node_count() != before_count \
			or workspace.current_page() != "preferences":
		failures.append("same-shape refresh rebuilt nodes or reset the current page")
	host.size.x = 700.0
	await process_frame
	if not workspace.compact_navigation():
		failures.append("workspace did not fold navigation below 720px")
	host.size.x = 960.0
	await process_frame
	if workspace.compact_navigation():
		failures.append("workspace did not restore vertical navigation at wide width")
	host.queue_free()
	await process_frame


func _check_page_horizontal_bounds(workspace: FamilyWorkspace,
		failures: PackedStringArray) -> void:
	var scroll := workspace.get_node("%PageScroll") as ScrollContainer
	var viewport_ctrl := scroll.get_parent() as Control
	var bounds_rect := viewport_ctrl.get_global_rect() if viewport_ctrl != null else scroll.get_global_rect()
	if viewport_ctrl != null and scroll.size.x > viewport_ctrl.size.x + 1.5:
		failures.append("PageScroll expanded past PageViewport: %.1f > %.1f" % [scroll.size.x, viewport_ctrl.size.x])
	for card in workspace.find_children("*", "PanelContainer", true, false):
		var panel := card as PanelContainer
		if not panel.is_visible_in_tree() or panel.theme_type_variation != &"FamilyCard":
			continue
		var card_rect := panel.get_global_rect()
		if card_rect.position.x < bounds_rect.position.x - 1.0 or \
				card_rect.end.x > bounds_rect.end.x + 1.0:
			failures.append("family card escaped the horizontal page viewport")
			return


func _sample_model() -> Dictionary:
	var preferences: Array = []
	for index in range(14):
		preferences.append({
			"id": "0:item_%d" % index, "name": "产业 %d" % index,
			"axis": 0, "axis_name": "投资", "factor_percent": 110.0 + index,
			"factor_text": "%.1f%%" % (110.0 + index), "deviation": 10.0 + index,
		})
	return {
		"kind": "family_workspace", "row_id": "family_17",
		"header": {"name": "白桥堡曾氏", "subtitle": "家族 · 区域 30, 30 · 新征家", "prestige_label": "IV", "prestige_progress_text": "89.0%"},
		"summary": [
			{"label": "本家族人口", "value": "5.15万", "icon": "family.metric.population"},
			{"label": "净资产", "value": "51.5万", "icon": "family.metric.wealth"},
			{"label": "产业数", "value": "24", "icon": "family.metric.buildings"},
			{"label": "创立时间", "value": "1年1月1日", "icon": "family.metric.time"},
		],
		"pages": {
			"overview": {"traits": [], "preferences": preferences.slice(0, 4), "effects": [
				{"id": "effect:4:harvest", "kind": "effect", "cell": 4,
					"title": "地块 1753 · 时代鼓舞 · 威望 IV · 资源转化效率提高8%",
					"value": "当地产业持续获得资源转化效率与产量加成"},
				{"id": "effect:5:harvest", "kind": "effect", "cell": 5,
					"title": "地块 1754 · 时代鼓舞 · 威望 IV · 资源转化效率提高8%",
					"value": "当地产业持续获得资源转化效率与产量加成"},
				{"id": "effect:6:harvest", "kind": "effect", "cell": 6,
					"title": "地块 1755 · 时代鼓舞 · 威望 IV · 资源转化效率提高8%",
					"value": "当地产业持续获得资源转化效率与产量加成"},
				{"id": "effect:7:harvest", "kind": "effect", "cell": 7,
					"title": "地块 1756 · 时代鼓舞 · 威望 IV · 资源转化效率提高8%",
					"value": "当地产业持续获得资源转化效率与产量加成"}],
				"people": []},
			"traits": [{"id": "steady", "name": "稳固", "kind_label": "核心特性", "detail": "家族成员忠诚度自然提升。", "effect_summary": "忠诚度 +55.7%"}],
			"preferences": preferences,
			"effects": [{"id": "effect:4:harvest", "kind": "effect", "cell": 4, "title": "丰收", "value": "产量 +20%", "detail": "当地产业持续增产。"}],
			"people": [{"id": "person:8", "name": "曾平", "role": "产业所有者", "profession": "工匠", "building": "纺织作坊"}],
			"branches": [{"id": "branch:4", "cell": 4, "prestige_label": "IV", "prestige_text": "89.0%", "population_share_text": "52.9%", "cash_share_text": "48.0%", "building_share_text": "25.8%", "target_label": "V", "review_streak": 1}],
		},
		"actions": {"family_handle": 17},
	}


class _PendingFamilyEconomyFacade extends RefCounted:
	var pending_subqueries := true
	func family_cell_snapshot(_cell_idx: int, _offset: int = 0, _limit: int = 64) -> Dictionary:
		return {
			"ok": true,
			"cell_idx": 0,
			"family_handles": PackedInt64Array([17]),
			"surnames": PackedStringArray(["黄"]),
			"family_names": PackedStringArray(["塞维利亚黄氏"]),
			"surname_disambiguators": PackedInt32Array([0]),
			"populations": PackedInt64Array([39]),
			"cash_claims": PackedInt64Array([335100]),
			"attributed_asset_values": PackedInt64Array([0]),
			"estimated_net_worths": PackedInt64Array([335100]),
			"owned_buildings": PackedInt64Array([3]),
			"notable_person_counts": PackedInt32Array([4]),
			"prestige_levels": PackedInt32Array([0]),
			"prestige_scores_q16": PackedInt32Array([0]),
			"founded_days": PackedInt32Array([0]),
			"decline_review_counts": PackedInt32Array([0]),
		}
	func family_snapshot(_family_handle: int) -> Dictionary:
		if pending_subqueries:
			return {"ok": false, "read_view_pending": true}
		return {"ok": true, "family_name": "塞维利亚黄氏", "population": 39}
	func family_notable_people(_family_handle: int, _offset: int = 0, _limit: int = 16) -> Dictionary:
		if pending_subqueries:
			return {"ok": false, "read_view_pending": true}
		return {"ok": true, "person_handles": PackedInt64Array([8])}
	func notable_person_snapshot(_person_handle: int) -> Dictionary:
		if pending_subqueries:
			return {"ok": false, "read_view_pending": true}
		return {
			"ok": true, "full_name": "黄平", "job_kind": 1,
			"profession_display_name": "工匠", "profession_stable_id": "artisan",
			"building_type_display_name": "纺织作坊", "cell_idx": 0,
			"notable_since_day": 0, "cash_claim": 10000, "attributed_asset_value": 0,
			"estimated_net_worth": 10000, "family_equity_share_q32": 0,
			"epoch_job_income": 0, "epoch_business_result": 0,
			"epoch_consumption_expense": 0, "epoch_tax": 0,
			"needs_satisfaction_q16": 65536,
		}
	func get_family_traits(_family_handle: int) -> Dictionary:
		if pending_subqueries:
			return {"ok": false, "read_view_pending": true}
		return {
			"ok": true,
			"trait_keys": PackedStringArray(["steady"]),
			"display_names": PackedStringArray(["稳固"]),
			"core": PackedByteArray([1]),
			"strength_q16": PackedInt32Array([65536]),
			"descriptions": PackedStringArray(["忠诚度提升"]),
			"effect_display_names": PackedStringArray(["忠诚度提升"]),
			"behavior_axes": PackedInt32Array([2]),
			"behavior_selector_stable_ids": PackedStringArray(["food"]),
			"behavior_selector_display_names": PackedStringArray(["食物"]),
			"behavior_factors_q16": PackedInt32Array([98304]),
		}
	func family_branches(_family_handle: int, _offset: int = 0, _limit: int = 64) -> Dictionary:
		if pending_subqueries:
			return {"ok": false, "read_view_pending": true}
		return {"ok": true, "cell_indices": PackedInt32Array([0])}
	func get_family_branch_effects(_family_handle: int, _cell_idx: int) -> Dictionary:
		if pending_subqueries:
			return {"ok": false, "read_view_pending": true}
		return {
			"ok": true, "prestige_level": 1, "prestige_score_q16": 32768,
			"effect_keys": PackedStringArray(["harvest"]),
			"effect_display_names": PackedStringArray(["丰收"]),
			"effect_descriptions": PackedStringArray(["增产"]),
		}


class _PendingFamilyGenerator extends RefCounted:
	var facade := _PendingFamilyEconomyFacade.new()
	func get_economy_facade():
		return facade


func _check_pending_family_detail_contract(failures: PackedStringArray) -> void:
	var map := MapData.new(1, 1)
	map.visible_arr = PackedByteArray([1])
	var cell := HexCell.new(0, 0)
	cell.index = 0
	var generator := _PendingFamilyGenerator.new()
	var vm := CellInspectorViewModel.new()
	vm.set_context(map, generator, null, null, 0.42, 22.0)
	var request := {"kind": "family", "row_id": "family_17"}
	var pending_payload: Dictionary = vm.build_family_detail(cell, request)
	if not bool(pending_payload.get("data_pending", false)):
		failures.append("pending family subqueries must report data_pending instead of opening an empty dossier")
	generator.facade.pending_subqueries = false
	var ready_payload: Dictionary = vm.build_family_detail(cell, request)
	if bool(ready_payload.get("data_pending", false)):
		failures.append("ready family subqueries must not remain data_pending")
	var pages: Dictionary = ready_payload.get("pages", {})
	if (pages.get("people", []) as Array).is_empty():
		failures.append("ready family dossier lost notable people: %s" % str(pages))
	if (pages.get("traits", []) as Array).is_empty():
		failures.append("ready family dossier lost traits: %s" % str(pages))
	if (pages.get("preferences", []) as Array).is_empty():
		failures.append("ready family dossier lost preferences: %s" % str(pages))


func _check_layout_refresh_and_branch_hub(failures: PackedStringArray) -> void:
	# 1. Projection contract: subtitle keeps branch context, net worth marks money icon, transit caption appended.
	var projected := CellInspectorViewModel.family_workspace_model({
		"kind": "family", "row_id": "family_17", "name": "斯巴达赵氏（2）",
		"subtitle": "家族 · 区域 12, 8",
		"row": {
			"family_handle": 17, "stable_id": 144, "source_cell": 8,
			"origin_cell": 4, "home_cell": 4, "transit_population": 6,
			"population": "124", "net_worth": "3.42万", "cash_claim": "2.10万",
			"owned_buildings": "7", "founded_day": 512,
			"prestige_level": 3, "prestige_score_q16": 45875,
			"branch_rows": [
				{"id": "branch:4", "cell": 4, "settlement_name": "斯巴达", "country_name": "伯罗奔尼撒", "is_origin": true, "is_home": true, "is_player_owned": true},
				{"id": "branch:8", "cell": 8, "settlement_name": "雅典", "country_name": "伯罗奔尼撒", "is_current": true, "is_player_owned": true},
			],
		},
	})
	var proj_header: Dictionary = projected.get("header", {})
	if not String(proj_header.get("subtitle", "")).contains("雅典") \
			or not String(proj_header.get("subtitle", "")).contains("共 2 处据点"):
		failures.append("projected subtitle lost current branch location or branch count: %s" % String(proj_header.get("subtitle", "")))
	var proj_summary: Array = projected.get("summary", [])
	if proj_summary.size() < 2 or not bool(proj_summary[1].get("money", false)):
		failures.append("net worth summary KPI did not mark money coin icon")
	if not String(proj_summary[0].get("caption", "")).contains("在途"):
		failures.append("population summary caption omitted in-transit members")

	# 2. Standalone map distribution overlay visibility (without active colonization planner).
	var route_layer := ColonizationRouteLayer.new()
	route_layer.set_family_overlay({"layer": 1, "family": 17})
	if not route_layer.visible:
		failures.append("family distribution overlay stayed invisible when colonization planner is closed")
	route_layer.set_family_overlay({})
	if route_layer.visible:
		failures.append("clearing family distribution overlay did not hide the route layer")
	route_layer.free()

	# 3. Real FamilyWorkspace checks at narrow desktop width (620px) and wide width (900px).
	var host := Control.new()
	host.size = Vector2(620.0, 700.0)
	host.theme = load("res://assets/themes/player_session_theme.tres") as Theme
	get_root().add_child(host)
	var workspace := (load("res://scenes/ui/family_workspace.tscn") as PackedScene) \
		.instantiate() as FamilyWorkspace
	host.add_child(workspace)
	workspace.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var model := _rich_sample_model()
	workspace.show_family(model, false)
	await process_frame
	await process_frame

	# Header subtitle is NOT clobbered by active build status; build status moves to tooltip.
	var subtitle := workspace.get_node("%Subtitle") as Label
	if not subtitle.text.contains("雅典") or subtitle.text.contains("已生效"):
		failures.append("header subtitle was clobbered by build status: %s" % subtitle.text)
	if not subtitle.tooltip_text.contains("植树造林"):
		failures.append("active build lines were not preserved in subtitle tooltip")
	var p_plate := workspace.get_node("%PrestigePlate") as Control
	var p_caption := workspace.get_node("%PrestigeCaption") as Label
	var p_value := workspace.get_node("%PrestigeValue") as Label
	if p_caption.text != "威望 III" or p_value.text != "72.0%" \
			or p_plate.get_global_rect().end.x > p_caption.get_global_rect().position.x + 2.0:
		failures.append("prestige badge text overlaps emblem or lost Roman rank: %s / %s" % [p_caption.text, p_value.text])

	# Overview focuses on current branch (cell 8) and shows full branch count (4, not capped at 3).
	var overview_branch_card := workspace.get_node("%PageHost").find_child(
		"OverviewBranches", true, false) as PanelContainer
	if overview_branch_card == null:
		failures.append("overview branch card missing in rich model")
	else:
		var br_meta := overview_branch_card.find_child("BranchMetaLabel", true, false) as Label
		if br_meta == null or not br_meta.text.contains("雅典"):
			failures.append("overview branch card did not focus on current actions.cell branch: %s" % (br_meta.text if br_meta != null else ""))
		if br_meta == null or not br_meta.text.contains("4"):
			failures.append("overview branch card capped total branches instead of showing 4: %s" % (br_meta.text if br_meta != null else ""))

	# Check ALL 6 pages stay strictly inside PageViewport horizontal bounds at BOTH 620px (narrow) and 900px (wide 1920x1080).
	for test_width in [620.0, 900.0]:
		host.size.x = test_width
		await process_frame
		for page_id in ["overview", "traits", "preferences", "effects", "people", "branches"]:
			workspace.select_page(page_id, false)
			await process_frame
			await process_frame
			_check_page_horizontal_bounds(workspace, failures)
			_check_card_children_horizontal_bounds(workspace, "%s@%.0f" % [page_id, test_width], failures)
	host.size.x = 620.0
	await process_frame

	# Traits page: verify badges stay compact and descriptions survive live refresh without corruption.
	workspace.select_page("traits", false)
	await process_frame
	var refreshed := _rich_sample_model()
	refreshed.header.prestige_progress_text = "74.0%"
	workspace.set_model(refreshed)
	await process_frame
	_check_page_horizontal_bounds(workspace, failures)
	_check_card_children_horizontal_bounds(workspace, "traits_after_refresh", failures)
	var traits_page := workspace._page_cache.get("traits") as Control
	var trait_cards := workspace._find_cards(traits_page)
	if trait_cards.size() != 4:
		failures.append("expected 4 trait cards, got %d" % trait_cards.size())
	else:
		for card in trait_cards:
			var refs: Dictionary = card.get_meta("refs", {})
			var kind_lbl := refs.get("kind") as Label
			var detail_lbl := refs.get("detail") as Label
			var badges_host := refs.get("badges_host") as Control
			if kind_lbl == null or kind_lbl.size.x < 20.0:
				failures.append("trait kind value label collapsed to zero width")
			if detail_lbl == null or detail_lbl.text.strip_edges().is_empty():
				failures.append("live refresh wiped trait detail description")
			if badges_host != null:
				for pill_node in badges_host.get_children():
					var pill := pill_node as Label
					if pill != null and pill.text.length() > 16:
						failures.append("trait badge pill was overwritten with prose: %s" % pill.text)

	# Effects page: verify clean city title, compact status, and TierLadder active tier update.
	workspace.select_page("effects", false)
	await process_frame
	var effects_page := workspace._page_cache.get("effects") as Control
	var effect_cards := workspace._find_cards(effects_page)
	if effect_cards.is_empty():
		failures.append("effects page rendered no cards")
	else:
		var eff_refs: Dictionary = effect_cards[0].get_meta("refs", {})
		var eff_title := eff_refs.get("title") as Label
		var eff_status := eff_refs.get("status") as Label
		if eff_title == null or eff_title.text.contains("地块"):
			failures.append("named city effect leaked raw cell id: %s" % (eff_title.text if eff_title != null else ""))
		if eff_status == null or eff_status.text.length() > 18 or eff_status.size.x < 20.0:
			failures.append("effect status label corrupted or collapsed: %s (w=%.1f)" % [
				eff_status.text if eff_status != null else "", eff_status.size.x if eff_status != null else 0.0])
	var promoted := _rich_sample_model()
	promoted.pages.effects[0].prestige_level = 4
	promoted.pages.effects[0].prestige_label = "IV"
	promoted.pages.effects[0].value = "稀有效果 · 威望 IV"
	workspace.set_model(promoted)
	await process_frame
	effects_page = workspace._page_cache.get("effects") as Control
	effect_cards = workspace._find_cards(effects_page)
	if not effect_cards.is_empty():
		var ladder := effect_cards[0].find_child("TierLadder", true, false) as Control
		if ladder == null or ladder.get_child_count() < 4 \
				or (ladder.get_child(3) as Control).theme_type_variation != &"FamilyTierActive":
			failures.append("effect tier ladder did not highlight tier IV after promotion")

	# Branches page: master-detail selection, filters, and all 5 action signals + close cleanup.
	workspace.select_page("branches", false)
	await process_frame
	await process_frame
	var branches_page := workspace._page_cache.get("branches") as Control
	var ledger := branches_page.find_child("BranchPageLedger", true, false) as DossierLedgerTable
	var detail_card := branches_page.find_child("SelectedBranchCard", true, false) as PanelContainer
	if ledger == null or detail_card == null:
		failures.append("master-detail branch page missing ledger or detail card")
	else:
		if ledger._rows.size() != 4:
			failures.append("branch ledger expected 4 rows, got %d" % ledger._rows.size())
		var filter_dom := branches_page.find_child("FilterDomestic", true, false) as Button
		var filter_disp := branches_page.find_child("FilterDispatchable", true, false) as Button
		var filter_all := branches_page.find_child("FilterAll", true, false) as Button
		filter_dom.pressed.emit()
		await process_frame
		if ledger._rows.size() != 3:
			failures.append("domestic filter expected 3 rows, got %d" % ledger._rows.size())
		filter_disp.pressed.emit()
		await process_frame
		if ledger._rows.size() != 2:
			failures.append("dispatchable filter expected 2 rows, got %d" % ledger._rows.size())
		filter_all.pressed.emit()
		await process_frame
		if ledger._rows.size() != 4:
			failures.append("all filter did not restore 4 rows")

		var located := []
		var inspected := []
		var pinned := []
		var dispatched := []
		var dist_events := []
		var registry_queries := []
		workspace.branch_locate_requested.connect(func(c: int) -> void: located.append(c))
		workspace.branch_inspect_requested.connect(func(h: int, c: int) -> void: inspected.append([h, c]))
		workspace.pin_requested.connect(func(m: Dictionary) -> void: pinned.append(int(m.get("actions", {}).get("cell", -1))))
		workspace.colonization_requested.connect(func(h: int, c: int) -> void: dispatched.append([h, c]))
		workspace.branch_distribution_toggled.connect(func(h: int, on: bool) -> void: dist_events.append([h, on]))
		workspace.registry_requested.connect(func(q: String) -> void: registry_queries.append(q))

		ledger.row_selected.emit("branch:12")
		await process_frame
		var sel_title := detail_card.find_child("Title", true, false) as Label
		if sel_title == null or sel_title.text != "科林斯":
			failures.append("selecting ledger row did not update SelectedBranchCard: %s" % (sel_title.text if sel_title != null else ""))
		var branch_kicker := detail_card.find_child("BranchKicker", true, false) as Label
		if branch_kicker == null or not branch_kicker.text.contains("斯巴达赵氏（2）") \
				or not branch_kicker.text.contains("科林斯"):
			failures.append("selected branch identity strip is unclear: %s" % (branch_kicker.text if branch_kicker != null else ""))
		(detail_card.find_child("LocateBranchBtn", true, false) as Button).pressed.emit()
		(detail_card.find_child("InspectBranchBtn", true, false) as Button).pressed.emit()
		(detail_card.find_child("PinBranchBtn", true, false) as Button).pressed.emit()
		(detail_card.find_child("DispatchBranchBtn", true, false) as Button).pressed.emit()
		var dist_btn := branches_page.find_child("BranchMapDistributionBtn", true, false) as Button
		dist_btn.button_pressed = true
		(branches_page.find_child("BranchOpenRegistryBtn", true, false) as Button).pressed.emit()
		await process_frame
		if located != [12] or not workspace.visible:
			failures.append("branch locate did not emit cell 12 while keeping dossier open")
		if inspected != [[17, 12]]:
			failures.append("branch inspect did not emit [17, 12]: %s" % str(inspected))
		if pinned != [12]:
			failures.append("branch pin did not target selected cell 12: %s" % str(pinned))
		if dispatched != [[17, 12]]:
			failures.append("branch dispatch did not emit [17, 12]: %s" % str(dispatched))
		if dist_events != [[17, true]]:
			failures.append("distribution toggle did not emit [17, true]: %s" % str(dist_events))
		if registry_queries != ["斯巴达赵氏（2）"]:
			failures.append("registry shortcut did not pre-fill family name: %s" % str(registry_queries))

		# Closing workspace must clear the active distribution overlay.
		workspace.hide_immediately()
		if dist_events.back() != [0, false]:
			failures.append("closing workspace did not clear distribution overlay: %s" % str(dist_events))

	host.queue_free()
	await process_frame


func _check_card_children_horizontal_bounds(workspace: FamilyWorkspace,
		context_label: String, failures: PackedStringArray) -> void:
	var scroll := workspace.get_node("%PageScroll") as ScrollContainer
	var viewport_ctrl := scroll.get_parent() as Control
	var scroll_rect := viewport_ctrl.get_global_rect() if viewport_ctrl != null else scroll.get_global_rect()
	for card in workspace.find_children("*", "PanelContainer", true, false):
		var panel := card as PanelContainer
		if not panel.is_visible_in_tree() or panel.theme_type_variation != &"FamilyCard":
			continue
		for child in panel.find_children("*", "Label", true, false):
			var lbl := child as Label
			if not lbl.is_visible_in_tree() or lbl.text.is_empty():
				continue
			var r := lbl.get_global_rect()
			if r.position.x < scroll_rect.position.x - 1.5 or r.end.x > scroll_rect.end.x + 1.5:
				failures.append("label escaped horizontal bounds on %s: %s (%.1f..%.1f vs %.1f..%.1f)" % [
					context_label, lbl.text.left(20), r.position.x, r.end.x,
					scroll_rect.position.x, scroll_rect.end.x])
				return


func _rich_sample_model() -> Dictionary:
	var branches := [
		{
			"id": "branch:4", "cell": 4, "settlement_name": "斯巴达", "location_label": "斯巴达（地块 4）",
			"country_name": "伯罗奔尼撒", "is_origin": true, "is_home": true, "is_current": false,
			"is_player_owned": true, "is_visible": true, "unexplored": false, "fog_hidden": false,
			"prestige_level": 4, "prestige_label": "IV", "prestige_percent": 89.0, "prestige_text": "89.0%",
			"target_level": 5, "target_label": "V", "review_streak": 1, "review_required": 2,
			"population_count": 58, "population_count_text": "58 人",
			"population_share_q16": 30801, "population_share_text": "47.0%",
			"cash_share_q16": 34078, "cash_share_text": "52.0%",
			"building_share_q16": 32768, "building_share_text": "50.0%",
			"dispatchable_population": 12, "can_dispatch": true, "dispatch_blocked_reason": "",
			"owned_building_count": 4, "building_summaries": ["橄榄园 ×2", "织坊 ×1", "粮仓 ×1"],
			"notable_people": [{"id": "person:1", "name": "赵仲谋", "profession": "地主", "building": "橄榄园"}],
			"notable_count": 1, "has_active_effect": true,
			"active_effect_lines": ["已生效 · 植树造林  本地木材与林产产出 +12%"],
			"synergy_lines": ["◆ 联渠共耕 · 协助雅典赵氏"],
			"branch_effects": {"build": {"applied_names": PackedStringArray(["植树造林"])}},
		},
		{
			"id": "branch:8", "cell": 8, "settlement_name": "雅典", "location_label": "雅典（地块 8）",
			"country_name": "伯罗奔尼撒", "is_origin": false, "is_home": false, "is_current": true,
			"is_player_owned": true, "is_visible": true, "unexplored": false, "fog_hidden": false,
			"prestige_level": 3, "prestige_label": "III", "prestige_percent": 72.0, "prestige_text": "72.0%",
			"target_level": 4, "target_label": "IV", "review_streak": 2, "review_required": 2,
			"population_count": 37, "population_count_text": "37 人",
			"population_share_q16": 19660, "population_share_text": "30.0%",
			"cash_share_q16": 18350, "cash_share_text": "28.0%",
			"building_share_q16": 19660, "building_share_text": "30.0%",
			"dispatchable_population": 0, "can_dispatch": false, "dispatch_blocked_reason": "当地暂无可外派族人",
			"owned_building_count": 2, "building_summaries": ["船坞 ×1", "商栈 ×1"],
			"notable_people": [{"id": "person:2", "name": "赵季成", "profession": "商人", "building": "商栈"}],
			"notable_count": 1, "has_active_effect": true,
			"active_effect_lines": ["已生效 · 植树造林  本地木材与林产产出 +9%"],
			"synergy_lines": [],
			"branch_effects": {"build": {"applied_names": PackedStringArray(["植树造林"])}},
		},
		{
			"id": "branch:12", "cell": 12, "settlement_name": "科林斯", "location_label": "科林斯（地块 12）",
			"country_name": "伯罗奔尼撒", "is_origin": false, "is_home": false, "is_current": false,
			"is_player_owned": true, "is_visible": true, "unexplored": false, "fog_hidden": false,
			"prestige_level": 2, "prestige_label": "II", "prestige_percent": 48.0, "prestige_text": "48.0%",
			"target_level": 3, "target_label": "III", "review_streak": 0, "review_required": 2,
			"population_count": 21, "population_count_text": "21 人",
			"population_share_q16": 11141, "population_share_text": "17.0%",
			"cash_share_q16": 9830, "cash_share_text": "15.0%",
			"building_share_q16": 9830, "building_share_text": "15.0%",
			"dispatchable_population": 4, "can_dispatch": true, "dispatch_blocked_reason": "",
			"owned_building_count": 1, "building_summaries": ["铁坊 ×1"],
			"notable_people": [{"id": "person:3", "name": "赵叔明", "profession": "工匠", "building": "铁坊"}],
			"notable_count": 1, "has_active_effect": false,
			"active_effect_lines": ["威望 II · 植树造林  本地木材与林产产出 +6%"],
			"synergy_lines": [],
			"branch_effects": {"build": {}},
		},
		{
			"id": "branch:20", "cell": 20, "settlement_name": "底比斯", "location_label": "底比斯（地块 20）",
			"country_name": "维奥蒂亚同盟", "is_origin": false, "is_home": false, "is_current": false,
			"is_player_owned": false, "is_visible": true, "unexplored": false, "fog_hidden": true,
			"prestige_level": 1, "prestige_label": "I", "prestige_percent": 22.0, "prestige_text": "22.0%",
			"target_level": 2, "target_label": "II", "review_streak": 0, "review_required": 2,
			"population_count": 8, "population_count_text": "8 人",
			"population_share_q16": 3932, "population_share_text": "6.0%",
			"cash_share_q16": 3276, "cash_share_text": "5.0%",
			"building_share_q16": 3276, "building_share_text": "5.0%",
			"dispatchable_population": -1, "can_dispatch": false, "dispatch_blocked_reason": "域外据点不可从本国派遣",
			"owned_building_count": 0, "building_summaries": [],
			"notable_people": [], "notable_count": 0, "has_active_effect": false,
			"active_effect_lines": [], "synergy_lines": [],
			"branch_effects": {"build": {}},
		},
	]
	var traits := [
		{"id": "diet", "name": "尚肉轻蔬", "kind_label": "核心特性", "core": true,
			"detail": "蛋白质需求的消费量增加 32.5%，蔬果需求的消费量减少 16.2%"},
		{"id": "tax_sense", "name": "税策机敏", "kind_label": "附加特性", "core": false,
			"detail": "投资决策对税收与补贴差异的敏感度增加 51.2%"},
		{"id": "relief", "name": "济困扶危", "kind_label": "附加特性", "core": false,
			"detail": "当地生活必需品短缺时，投资生产能够满足食物、家庭能源或居住维护需要的物资的建筑的可能性增加。"},
		{"id": "trend", "name": "随波逐流", "kind_label": "附加特性", "core": false,
			"detail": "家族成员转入本地近期最热门职业的可能性增加。"},
	]
	var effects := [
		{
			"id": "effect:8:reforest", "kind": "effect", "cell": 8,
			"settlement_name": "雅典", "title": "植树造林", "name": "植树造林",
			"prestige_level": 3, "prestige_label": "III",
			"value": "稀有效果 · 威望 III", "detail": "当地林业与木材转化效率持续提高 9%。",
			"tier_statements": [
				"威望Ⅰ：当地林业产出提高 3%。",
				"威望Ⅱ：当地林业产出提高 6%。",
				"威望Ⅲ：当地林业产出提高 9%。",
				"威望Ⅳ：当地林业产出提高 12%。",
				"威望Ⅴ：当地林业产出提高 15%。",
			],
		},
	]
	var prefs := [
		{"id": "0:farm", "name": "橄榄园", "axis": 0, "axis_name": "投资", "factor_percent": 152.0, "factor_text": "152.0%", "deviation": 52.0, "delta_text": "+52%"},
		{"id": "2:protein", "name": "蛋白质需求", "axis": 2, "axis_name": "需求", "factor_percent": 132.5, "factor_text": "132.5%", "deviation": 32.5, "delta_text": "+33%"},
		{"id": "2:produce", "name": "蔬果需求", "axis": 2, "axis_name": "需求", "factor_percent": 83.8, "factor_text": "83.8%", "deviation": 16.2, "delta_text": "-16%"},
		{"id": "1:artisan", "name": "工匠从业", "axis": 1, "axis_name": "职业", "factor_percent": 128.0, "factor_text": "128.0%", "deviation": 28.0, "delta_text": "+28%"},
	]
	var people := [
		{"id": "person:1", "name": "赵仲谋", "role": "产业所有者", "profession": "地主", "building": "橄榄园", "settlement_name": "斯巴达",
			"net_worth_text": "1.62万", "cash_claim_text": "9,200", "equity_share_text": "47.0%", "attributed_asset_text": "7,000",
			"net_cashflow_text": "+420", "satisfaction_text": "91.0%", "income_val": 640.0, "expense_val": 220.0, "income_text": "640", "expense_text": "220"},
		{"id": "person:2", "name": "赵季成", "role": "产业所有者", "profession": "商人", "building": "商栈", "settlement_name": "雅典",
			"net_worth_text": "1.18万", "cash_claim_text": "7,400", "equity_share_text": "35.0%", "attributed_asset_text": "4,400",
			"net_cashflow_text": "+290", "satisfaction_text": "86.5%", "income_val": 480.0, "expense_val": 190.0, "income_text": "480", "expense_text": "190"},
		{"id": "person:3", "name": "赵叔明", "role": "产业所有者", "profession": "工匠", "building": "铁坊", "settlement_name": "科林斯",
			"net_worth_text": "6,200", "cash_claim_text": "4,400", "equity_share_text": "18.0%", "attributed_asset_text": "1,800",
			"net_cashflow_text": "+110", "satisfaction_text": "82.0%", "income_val": 260.0, "expense_val": 150.0, "income_text": "260", "expense_text": "150"},
	]
	return {
		"kind": "family_workspace", "row_id": "family_17",
		"header": {
			"name": "斯巴达赵氏（2）",
			"subtitle": "当前分支：雅典 · 伯罗奔尼撒 · 共 4 处据点",
			"prestige_level": 3, "prestige_label": "III",
			"prestige_progress_text": "72.0%", "prestige_percent": 72.0,
			"origin_cell": 4, "home_cell": 4, "current_cell": 8,
			"branch_count": 4, "transit_population": 6,
		},
		"summary": [
			{"label": "本家族人口", "value": "124", "caption": "4 分支 · 3 名人 · 6 在途", "icon": "family.metric.population"},
			{"label": "净资产", "value": "3.42万", "caption": "现金 2.10万 · 产 1.32万", "icon": "family.metric.wealth", "money": true},
			{"label": "产业数", "value": "7", "caption": "名下控股建筑", "icon": "family.metric.buildings"},
			{"label": "创立时间", "value": "2年5月26日", "caption": "起源 · 斯巴达", "icon": "family.metric.time"},
		],
		"pages": {
			"overview": {
				"traits": traits.slice(0, 3),
				"preferences": prefs,
				"effects": effects,
				"branches": branches.slice(0, 3),
				"people": people,
			},
			"traits": traits,
			"preferences": prefs,
			"effects": effects,
			"people": people,
			"branches": branches,
		},
		"actions": {
			"family_handle": 17, "stable_id": 144, "cell": 8,
			"effects": {"build": {"applied_names": PackedStringArray(["植树造林"])}},
		},
	}
