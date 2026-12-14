extends SceneTree

const OUTPUT_DIR := "res://tmp/family_workspace_qa"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	var failures := PackedStringArray()
	for viewport_size in [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080)]:
		await _capture_inspector_integration(failures, viewport_size)
	if failures.is_empty():
		print("[family-workspace-screenshot] PASS")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _capture_inspector_integration(failures: PackedStringArray,
		viewport_size: Vector2i) -> void:
	var viewport := SubViewport.new()
	viewport.size = viewport_size
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	get_root().add_child(viewport)
	var host := Control.new()
	host.size = Vector2(viewport.size)
	host.theme = load("res://assets/themes/player_session_theme.tres") as Theme
	viewport.add_child(host)
	var map_placeholder := ColorRect.new()
	map_placeholder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_placeholder.color = Color("#9eb0b2")
	host.add_child(map_placeholder)
	var panel := (load("res://scenes/ui/inspector_panel.tscn") as PackedScene) \
		.instantiate() as InspectorPanel
	host.add_child(panel)
	panel.visible = true
	var layout := GameUIManager.inspector_layout_for_width(viewport_size.x, true, true)
	var panel_width := float(layout.panel_width)
	panel.custom_minimum_size.x = panel_width
	panel.offset_left = -panel_width - UITokens.ARCHIVE_EDGE_INSET
	panel.offset_top = 68.0
	panel.offset_right = -UITokens.ARCHIVE_EDGE_INSET
	panel.offset_bottom = -12.0
	var rows: Array = []
	for i in 12:
		rows.append({"id": "family_%d" % (17 + i), "name": "白桥堡曾氏" if i == 0 else "长河郡王氏%d" % i,
			"population": "128", "owned_buildings": "12", "cash_claim": "3.56万", "prestige": "IV"})
	panel.set_model_for_selection({"cell_index": 4,
		"header": {"kicker": "地方档案", "title": "白桥堡", "subtitle": "本国城市 · 平原 · 地块 4"},
		"kpis": [{"id": "population", "title": "人口", "value": 128, "text": "128"},
			{"id": "wealth", "title": "资金", "value": 35600, "text": "3.56万"},
			{"id": "buildings", "title": "建筑", "value": 12, "text": "12"},
			{"id": "satisfaction", "title": "满足度", "value": 0.89, "text": "89%"}],
		"tabs": [{"id": "geography", "label": "地理"}, {"id": "families", "label": "家族"}],
		"categories": {"families": {"family_rows": rows}}})
	panel.select_tab("families")
	panel.show_family_workspace(_model(), false)
	panel._family_list.set_selected("family_17")
	await process_frame
	await process_frame
	await process_frame
	var left := panel._detail_shell.get_global_rect()
	var right := panel._inspector_root.get_global_rect()
	if not panel._inspector_root.visible or left.end.x > right.position.x or \
			absf(right.size.x - 424.0) > 1.0:
		failures.append("integrated family columns overlap or hide the directory at %s" % viewport_size)
	var workspace := panel._family_workspace
	for page_id in ["overview", "traits", "preferences", "effects", "people", "branches"]:
		workspace.select_page(page_id, false)
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var scroll := workspace.get_node("%PageScroll") as ScrollContainer
		var viewport_ctrl := scroll.get_parent() as Control
		var scroll_rect := viewport_ctrl.get_global_rect() if viewport_ctrl != null else scroll.get_global_rect()
		if viewport_ctrl != null and scroll.size.x > viewport_ctrl.size.x + 1.5:
			failures.append("PageScroll escaped PageViewport at %s/%s: %.1f > %.1f" % [
				viewport_size, page_id, scroll.size.x, viewport_ctrl.size.x])
		for card in workspace.find_children("*", "PanelContainer", true, false):
			if card.is_visible_in_tree() and card.theme_type_variation == &"FamilyCard":
				var rect: Rect2 = card.get_global_rect()
				if rect.position.x < scroll_rect.position.x - 1.0 or \
						rect.end.x > scroll_rect.end.x + 1.0:
					failures.append("family card escaped its viewport at %s/%s" % [viewport_size, page_id])
				for child in card.find_children("*", "Label", true, false):
					var lbl := child as Label
					if lbl.is_visible_in_tree() and not lbl.text.is_empty():
						var lr := lbl.get_global_rect()
						if lr.position.x < scroll_rect.position.x - 1.5 or \
								lr.end.x > scroll_rect.end.x + 1.5:
							failures.append("label escaped viewport at %s/%s: %s" % [viewport_size, page_id, lbl.text.left(20)])
							break
		var image := viewport.get_texture().get_image()
		var path := "%s/family_inspector_%dx%d_%s.png" % [
			OUTPUT_DIR, viewport_size.x, viewport_size.y, page_id]
		if image == null or image.is_empty() or image.save_png(path) != OK:
			failures.append("failed to capture inspector-integrated family workspace")
		else:
			print("[family-workspace-screenshot] %s" % ProjectSettings.globalize_path(path))
	viewport.queue_free()
	await process_frame


func _model() -> Dictionary:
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
			"id": "effect:4:harvest", "kind": "effect", "cell": 4,
			"settlement_name": "白桥堡", "title": "丰收", "name": "丰收",
			"prestige_level": 4, "prestige_label": "IV",
			"value": "稀有效果 · 威望 IV", "detail": "本地粮食与农牧产出提高 20.0%，灾年减产幅度减轻。",
			"tier_statements": [
				"威望Ⅰ：本地粮食与农牧产出提高 5.0%。",
				"威望Ⅱ：本地粮食与农牧产出提高 10.0%。",
				"威望Ⅲ：本地粮食与农牧产出提高 15.0%。",
				"威望Ⅳ：本地粮食与农牧产出提高 20.0%。",
				"威望Ⅴ：本地粮食与农牧产出提高 25.0%。",
			],
		},
		{
			"id": "effect:9:trade", "kind": "effect", "cell": 9,
			"settlement_name": "河港城", "title": "商路通达", "name": "商路通达",
			"prestige_level": 3, "prestige_label": "III",
			"value": "效果 · 威望 III", "detail": "本地商队贸易周转效率提高 18.0%。",
			"tier_statements": [
				"威望Ⅰ：本地商队贸易周转效率提高 6.0%。",
				"威望Ⅱ：本地商队贸易周转效率提高 12.0%。",
				"威望Ⅲ：本地商队贸易周转效率提高 18.0%。",
				"威望Ⅳ：本地商队贸易周转效率提高 24.0%。",
				"威望Ⅴ：本地商队贸易周转效率提高 30.0%。",
			],
		},
	]
	var branches := [
		{
			"id": "branch:4", "cell": 4, "settlement_name": "白桥堡", "location_label": "白桥堡（地块 4）",
			"country_name": "东境王国", "is_origin": true, "is_home": true, "is_current": true,
			"is_player_owned": true, "is_visible": true, "unexplored": false, "fog_hidden": false,
			"prestige_level": 4, "prestige_label": "IV", "prestige_percent": 89.0, "prestige_text": "89.0%",
			"target_level": 5, "target_label": "V", "review_streak": 1, "review_required": 2,
			"population_count": 31200, "population_count_text": "3.12万 人",
			"population_share_q16": 42598, "population_share_text": "65.0%",
			"cash_share_q16": 47185, "cash_share_text": "72.0%",
			"building_share_q16": 45875, "building_share_text": "70.0%",
			"satisfaction_percent": 91.2, "satisfaction_text": "91.2%",
			"dispatchable_population": 18, "can_dispatch": true, "dispatch_blocked_reason": "",
			"owned_building_count": 15, "building_summaries": ["白桥庄园 ×6", "粮仓 ×4", "磨坊 ×3", "织坊 ×2"],
			"notable_people": [
				{"id": "person:1", "name": "曾雷金德", "profession": "地主", "building": "白桥庄园"},
				{"id": "person:3", "name": "曾贝里克", "profession": "工匠", "building": "白桥铁坊"},
			],
			"notable_count": 2, "has_active_effect": true,
			"active_effect_lines": ["已生效 · 丰收  本地粮食与农牧产出 +20.0%"],
			"synergy_lines": ["◆ 联渠共耕 · 协助河港城王氏"],
			"branch_effects": {"build": {"applied_names": PackedStringArray(["丰收"])}},
		},
		{
			"id": "branch:9", "cell": 9, "settlement_name": "河港城", "location_label": "河港城（地块 9）",
			"country_name": "东境王国", "is_origin": false, "is_home": false, "is_current": false,
			"is_player_owned": true, "is_visible": true, "unexplored": false, "fog_hidden": false,
			"prestige_level": 3, "prestige_label": "III", "prestige_percent": 64.0, "prestige_text": "64.0%",
			"target_level": 4, "target_label": "IV", "review_streak": 2, "review_required": 2,
			"population_count": 14800, "population_count_text": "1.48万 人",
			"population_share_q16": 16384, "population_share_text": "25.0%",
			"cash_share_q16": 13107, "cash_share_text": "20.0%",
			"building_share_q16": 14417, "building_share_text": "22.0%",
			"satisfaction_percent": 86.4, "satisfaction_text": "86.4%",
			"dispatchable_population": 7, "can_dispatch": true, "dispatch_blocked_reason": "",
			"owned_building_count": 7, "building_summaries": ["河港商栈 ×4", "船坞 ×2", "仓库 ×1"],
			"notable_people": [
				{"id": "person:2", "name": "曾沃米", "profession": "商人", "building": "河港商栈"},
			],
			"notable_count": 1, "has_active_effect": true,
			"active_effect_lines": ["已生效 · 商路通达  本地商队贸易周转效率 +18.0%"],
			"synergy_lines": [],
			"branch_effects": {"build": {"applied_names": PackedStringArray(["商路通达"])}},
		},
		{
			"id": "branch:15", "cell": 15, "settlement_name": "铁岭镇", "location_label": "铁岭镇（地块 15）",
			"country_name": "东境王国", "is_origin": false, "is_home": false, "is_current": false,
			"is_player_owned": true, "is_visible": true, "unexplored": false, "fog_hidden": false,
			"prestige_level": 1, "prestige_label": "I", "prestige_percent": 28.0, "prestige_text": "28.0%",
			"target_level": 2, "target_label": "II", "review_streak": 0, "review_required": 2,
			"population_count": 3800, "population_count_text": "3,800 人",
			"population_share_q16": 4587, "population_share_text": "7.0%",
			"cash_share_q16": 3932, "cash_share_text": "6.0%",
			"building_share_q16": 5242, "building_share_text": "8.0%",
			"dispatchable_population": 0, "can_dispatch": false, "dispatch_blocked_reason": "当地暂无可外派族人",
			"owned_building_count": 2, "building_summaries": ["采矿营地 ×2"],
			"notable_people": [], "notable_count": 0, "has_active_effect": false,
			"active_effect_lines": [], "synergy_lines": [],
			"branch_effects": {"build": {}},
		},
		{
			"id": "branch:27", "cell": 27, "settlement_name": "西海港", "location_label": "西海港（地块 27）",
			"country_name": "西海联邦", "is_origin": false, "is_home": false, "is_current": false,
			"is_player_owned": false, "is_visible": true, "unexplored": false, "fog_hidden": true,
			"prestige_level": 1, "prestige_label": "I", "prestige_percent": 14.0, "prestige_text": "14.0%",
			"target_level": 2, "target_label": "II", "review_streak": 0, "review_required": 2,
			"population_count": 1700, "population_count_text": "1,700 人",
			"population_share_q16": 1966, "population_share_text": "3.0%",
			"cash_share_q16": 1310, "cash_share_text": "2.0%",
			"building_share_q16": 0, "building_share_text": "0.0%",
			"dispatchable_population": -1, "can_dispatch": false, "dispatch_blocked_reason": "域外据点不可从本国派遣",
			"owned_building_count": 0, "building_summaries": [],
			"notable_people": [], "notable_count": 0, "has_active_effect": false,
			"active_effect_lines": [], "synergy_lines": [],
			"branch_effects": {"build": {}},
		},
	]
	var people := [
		{"id": "person:1", "name": "曾雷金德", "role": "产业所有者", "profession": "地主", "building": "白桥庄园", "settlement_name": "白桥堡", "value": "地主 · 产业所有者", "net_worth_text": "28.4万", "cash_claim_text": "16.0万", "equity_share_text": "55.0%", "attributed_asset_text": "12.4万", "net_cashflow_text": "+1,240", "satisfaction_text": "92.0%", "income_val": 1820.0, "expense_val": 580.0, "income_text": "1,820", "expense_text": "580"},
		{"id": "person:2", "name": "曾沃米", "role": "产业所有者", "profession": "商人", "building": "河港商栈", "settlement_name": "河港城", "value": "商人 · 产业所有者", "net_worth_text": "15.2万", "cash_claim_text": "9.8万", "equity_share_text": "30.0%", "attributed_asset_text": "5.4万", "net_cashflow_text": "+680", "satisfaction_text": "88.5%", "income_val": 1120.0, "expense_val": 440.0, "income_text": "1,120", "expense_text": "440"},
		{"id": "person:3", "name": "曾贝里克", "role": "产业雇员", "profession": "工匠", "building": "白桥铁坊", "settlement_name": "白桥堡", "value": "工匠 · 产业雇员", "net_worth_text": "7.9万", "cash_claim_text": "6.2万", "equity_share_text": "15.0%", "attributed_asset_text": "1.7万", "net_cashflow_text": "+210", "satisfaction_text": "84.0%", "income_val": 520.0, "expense_val": 310.0, "income_text": "520", "expense_text": "310"},
	]
	return {
		"kind": "family_workspace", "row_id": "family_17",
		"header": {
			"name": "白桥堡曾氏（2）",
			"subtitle": "当前分支：白桥堡（本宅） · 东境王国 · 共 4 处据点",
			"prestige_level": 4, "prestige_label": "IV",
			"prestige_progress_text": "89.0%", "prestige_percent": 89.0,
			"origin_cell": 4, "home_cell": 4, "current_cell": 4,
			"branch_count": 4, "transit_population": 120,
		},
		"summary": [
			{"label": "本家族人口", "value": "5.15万", "caption": "4 分支 · 3 名人 · 120 在途", "icon": "family.metric.population"},
			{"label": "净资产", "value": "51.5万", "caption": "现金 32.0万 · 产 19.5万", "icon": "family.metric.wealth", "money": true},
			{"label": "产业数", "value": "24", "caption": "名下控股建筑", "icon": "family.metric.buildings"},
			{"label": "创立时间", "value": "1年1月1日", "caption": "起源 · 白桥堡", "icon": "family.metric.time"},
		],
		"pages": {
			"overview": {
				"traits": traits.slice(0, 3),
				"preferences": [
					{"id": "0:farm", "name": "农庄投资", "axis": 0, "axis_name": "投资", "value": "172.0%", "factor_percent": 172.0},
					{"id": "1:merchant", "name": "商人从业", "axis": 1, "axis_name": "职业", "value": "158.0%", "factor_percent": 158.0},
					{"id": "2:food", "name": "温饱消费", "axis": 2, "axis_name": "需求", "value": "127.5%", "factor_percent": 127.5},
					{"id": "3:tea", "name": "精制茗茶", "axis": 3, "axis_name": "商品消费", "value": "68.0%", "factor_percent": 68.0},
				],
				"effects": effects,
				"branches": branches.slice(0, 3),
				"people": people,
			},
			"traits": traits,
			"preferences": [
				{"id": "2:food", "name": "温饱饮食", "axis": 2, "axis_name": "需求", "factor_percent": 127.5, "factor_text": "127.5%"},
				{"id": "0:farm", "name": "农庄", "axis": 0, "axis_name": "投资", "factor_percent": 140.0, "factor_text": "140.0%"},
				{"id": "1:merchant", "name": "商人", "axis": 1, "axis_name": "职业", "factor_percent": 158.0, "factor_text": "158.0%"},
				{"id": "3:tea", "name": "茗茶", "axis": 3, "axis_name": "商品消费", "factor_percent": 68.0, "factor_text": "68.0%"},
			],
			"effects": effects,
			"people": people,
			"branches": branches,
		},
		"actions": {
			"family_handle": 17, "stable_id": 144, "cell": 4,
			"effects": {"build": {"applied_names": PackedStringArray(["丰收"])}},
		},
	}
