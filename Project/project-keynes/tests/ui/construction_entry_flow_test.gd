extends SceneTree

## 地块建造直达、切格保活、双栏对照、政体门控与本地决策上下文回归测试。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/ui/construction_entry_flow_test.gd

const INSPECTOR_SCENE := "res://scenes/ui/inspector_panel.tscn"
const ACTION_BAR_SCENE := "res://scenes/ui/country_action_bar.tscn"
const THEME_PATH := "res://assets/themes/player_ui_theme.tres"
const ConstructionContext := preload("res://scripts/ui/cell_inspector/construction_context.gd")
const SelectedCellRoutes := preload("res://scripts/ui/game_ui/selected_cell_routes.gd")
const HUDLayout := preload("res://scripts/ui/game_hud_layout.gd")

var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_desktop_header_sticky_and_wing_flow()
	await _test_object_detail_return_and_regime_patch()
	await _test_regime_private_entry_card()
	await _test_mobile_header_build_return_level()
	await _test_hotkey_route_gates()
	await _test_build_dock_and_action_bar_layout_1280()
	await _test_mobile_landscape_and_portrait_build_dock_and_sheet()
	_test_construction_context_helpers()
	print("=== construction entry flow: %d failures ===" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _test_desktop_header_sticky_and_wing_flow() -> void:
	var root := Control.new()
	root.size = Vector2(1920.0, 1080.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true
	panel.set_compact_detail_mode(false)
	panel.set_list_wing_enabled(true)
	panel.custom_minimum_size.x = 880.0
	panel.size = Vector2(880.0, 720.0)

	var page_requests: Array = []
	panel.construction_page_requested.connect(func(sector: String, search: String, sort_id: String, offset: int) -> void:
		page_requests.append({"cell": panel._cell_index, "sector": sector, "search": search, "sort": sort_id, "offset": offset}))

	panel.set_model_for_selection(_cell_model(10, true, true))
	await process_frame
	var dock := panel._state.build_dock as PanelContainer
	var caption := panel._build_button.get_node_or_null("Column/Caption") as Label
	var dock_icon := panel._build_button.get_node_or_null("Column/Icon") as TextureRect
	_expect("bottom-left BuildDock appears with custom icon and 建造 caption",
		dock != null and dock.visible and panel._build_button != null
		and not panel._build_button.disabled and caption != null and caption.text == "建造"
		and dock_icon != null and dock_icon.texture != null
		and dock.global_position.x < panel.global_position.x)
	_expect("ColonizationButton stays PKPrimaryButton without top-right header crowding",
		panel._colonization_button.visible
		and panel._colonization_button.theme_type_variation == &"PKPrimaryButton")
	_expect("InspectorPanel keeps <= 460px minimum width with BuildDock",
		panel._inspector_root.get_combined_minimum_size().x <= 460.0)
	var grid_1280 := GameUIManager.inspector_layout_for_width(1280.0, true, false, false, true)
	var grid_1920 := GameUIManager.inspector_layout_for_width(1920.0, true, false, false, true)
	_expect("building grid expands while reserving at least 320 px for the map",
		is_equal_approx(float(grid_1280.get("panel_width", 0.0)), 880.0)
		and is_equal_approx(float(grid_1920.get("panel_width", 0.0)), 1000.0)
		and float(grid_1280.map_width) >= 320.0)

	# 切到建筑页签并确认宽屏 ListShell 打开。
	panel.select_tab("buildings")
	await process_frame
	_expect("buildings tab opens ListShell on wide screen before construction opens",
		panel.list_wing_open() and panel._list_content.get_child_count() > 0)

	# 点页头「建造」钮：展开 BuildingWorkspace，宽屏 ListShell 收起并把行迁入右栏 ContentBox。
	panel._build_button.pressed.emit()
	await process_frame
	_expect("header BuildButton opens BuildingWorkspace and syncs toggle state",
		panel.building_workspace_open() and panel._build_button.button_pressed)
	_expect("opening BuildingWorkspace hides ListShell and keeps rows visible in ContentBox",
		not panel.list_wing_open() and panel._list_content.get_child_count() == 0
		and panel._building_list != null and panel._building_list.is_visible_in_tree()
		and panel._content_box.is_ancestor_of(panel._building_list))
	_expect("opening BuildingWorkspace emits initial page request", page_requests.size() == 1)

	# 模拟玩家在建造目录里切换部门与排序。
	panel.set_construction_model(_workspace_model(10, "manufacturing", "cost", "坊"))
	await process_frame

	# 开着建造目录切换右栏页签：绝不关闭建造目录，且地理自然资源行进右栏 ContentBox。
	panel.select_tab("geography")
	await process_frame
	_expect("switching right-hand tab keeps BuildingWorkspace open",
		panel.building_workspace_open() and panel._build_button.button_pressed)
	_expect("geography resources render in ContentBox while BuildingWorkspace is open",
		panel._list_content.get_child_count() == 0 and panel._resource_list != null
		and panel._content_box.is_ancestor_of(panel._resource_list))

	# 切到经济分段也不关闭建造目录。
	panel.select_tab("economy")
	await process_frame
	panel.select_economy_segment("market")
	await process_frame
	_expect("switching economy segment keeps BuildingWorkspace open",
		panel.building_workspace_open())

	# 切到另一块本国可建格：保活并沿用部门/排序/搜索词，重算新地块报价。
	page_requests.clear()
	panel.set_model_for_selection(_cell_model(22, true, true))
	await process_frame
	_expect("switching to another player buildable cell keeps BuildingWorkspace open",
		panel.building_workspace_open() and panel._build_button.button_pressed)
	_expect("sticky switch preserves sector, sort, search and resets offset to 0",
		page_requests.size() == 1 and int(page_requests[0]["cell"]) == 22
		and String(page_requests[0]["sector"]) == "manufacturing"
		and String(page_requests[0]["sort"]) == "cost"
		and String(page_requests[0]["search"]) == "坊"
		and int(page_requests[0]["offset"]) == 0)

	# 切到非本国/无建造权地块：自动关闭建造目录并隐藏左下角建造停靠钮。
	panel.set_model_for_selection(_cell_model(33, false, false))
	await process_frame
	_expect("switching to non-buildable cell closes BuildingWorkspace and hides BuildDock",
		not panel.building_workspace_open() and not dock.visible)
	_expect("ColonizationButton stays PKPrimaryButton when BuildDock is hidden",
		panel._colonization_button.theme_type_variation == &"PKPrimaryButton")
	_expect("toggle_building_workspace refuses on non-buildable cell",
		not panel.toggle_building_workspace() and not panel.building_workspace_open())

	# 隐藏整个 InspectorPanel 时，top-level BuildDock 也必须立刻随之隐藏。
	panel.set_model_for_selection(_cell_model(10, true, true))
	await process_frame
	panel.visible = false
	await process_frame
	_expect("hiding InspectorPanel also hides top-level BuildDock", not dock.visible)
	panel.visible = true
	await process_frame

	# 切回可建格，打开再关闭 BuildingWorkspace：宽屏 ListShell 正常恢复。
	panel.set_model_for_selection(_cell_model(10, true, true))
	panel.select_tab("buildings")
	await process_frame
	panel.toggle_building_workspace()
	await process_frame
	panel.toggle_building_workspace()
	await process_frame
	_expect("closing BuildingWorkspace restores wide-screen ListShell",
		not panel.building_workspace_open() and panel.list_wing_open()
		and panel._list_content.get_child_count() > 0)

	root.queue_free()
	await process_frame


func _test_object_detail_return_and_regime_patch() -> void:
	var root := Control.new()
	root.size = Vector2(1920.0, 1080.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true
	panel.set_model_for_selection(_cell_model(10, true, true))
	await process_frame

	panel.toggle_building_workspace()
	await process_frame
	panel.show_object_detail(_object_detail_payload())
	await process_frame
	_expect("opening ObjectDetail switches DetailShell away from BuildingWorkspace",
		panel.detail_open() and not panel.building_workspace_open()
		and not panel._build_button.button_pressed)

	# 玩家主动关闭对象详情：自动恢复建造目录。
	panel.close_detail(true)
	await process_frame
	_expect("closing ObjectDetail restores BuildingWorkspace when opened from construction mode",
		panel.building_workspace_open() and panel._build_button.button_pressed)

	# 程序静默关闭（notify=false）时不复活建造目录。
	panel.show_object_detail(_object_detail_payload())
	await process_frame
	panel.close_detail(false)
	await process_frame
	_expect("silent close_detail(false) does not resurrect BuildingWorkspace",
		not panel.detail_open() and not panel.building_workspace_open())

	# 政体切换导致实时补丁失去国库建造权：立即关闭建造目录并隐藏按钮。
	panel.toggle_building_workspace()
	await process_frame
	panel.apply_live_patch({
		"construction_action": {"available": false, "player_owned": true, "regime_allowed": false, "target_cell": 10},
	})
	await process_frame
	_expect("live patch revoking treasury construction closes BuildingWorkspace and hides BuildDock",
		not panel.building_workspace_open() and not panel._state.build_dock.visible)

	root.queue_free()
	await process_frame


func _test_regime_private_entry_card() -> void:
	var root := Control.new()
	root.size = Vector2(1280.0, 720.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true

	var tax_districts: Array = []
	var regime_opens := [0]
	panel.open_country_business_tax_requested.connect(func(did: int) -> void: tax_districts.append(did))
	panel.open_country_regime_requested.connect(func() -> void: regime_opens[0] += 1)

	var model := _cell_model(10, true, false)
	model["categories"]["buildings"]["construction_entry"] = {
		"visible": true, "available": false, "mode": "regime_private",
		"title": "民间自主建造",
		"hint": "「古典自由主义」不开放国库民用建造，可用营业税引导投资（国防建筑请在军事页建造）",
		"district_id": 5,
	}
	panel.set_model_for_selection(model)
	panel.select_tab("buildings")
	await process_frame

	var entry := _find_node_by_name(panel._content_box, "ConstructionEntry")
	_expect("regime_private renders construction guidance card", entry != null)
	if entry != null:
		var open_btn := entry.get_node_or_null("%OpenButton") as Button
		var tax_btn := entry.get_node_or_null("%TaxButton") as Button
		var sec_btn := entry.get_node_or_null("%SecondaryButton") as Button
		_expect("regime_private hides build button and shows business tax & regime buttons",
			open_btn != null and not open_btn.visible
			and tax_btn != null and tax_btn.is_visible_in_tree() and not tax_btn.disabled and tax_btn.text == "调营业税"
			and sec_btn != null and sec_btn.is_visible_in_tree() and sec_btn.text == "查看体制")
		tax_btn.pressed.emit()
		sec_btn.pressed.emit()
		_expect("regime_private buttons emit district business-tax and regime signals",
			tax_districts == [5] and int(regime_opens[0]) == 1)

	root.queue_free()
	await process_frame


func _test_mobile_header_build_return_level() -> void:
	var root := Control.new()
	root.name = "UIRoot"
	root.size = Vector2(640.0, 360.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true
	panel.size = Vector2(580.0, 340.0)
	panel.set_model_for_selection(_cell_model(10, true, true))
	await process_frame
	_expect("mobile viewport enters hierarchical mode", panel.is_mobile_hierarchical())

	# 在 L1 页头直接点「建造」→ 进入 L3；切到另一个可建格保持 L3；点返回直接回到 L1。
	panel._build_button.pressed.emit()
	await process_frame
	_expect("mobile L1 header BuildButton opens BuildingWorkspace at L3",
		panel.building_workspace_open() and panel.can_go_back_mobile_step())
	panel.set_model_for_selection(_cell_model(20, true, true))
	await process_frame
	_expect("mobile sticky switch to buildable cell keeps L3 BuildingWorkspace",
		panel.building_workspace_open())
	panel.go_back_mobile_step()
	await process_frame
	_expect("mobile back from L1-opened BuildingWorkspace returns directly to L1",
		not panel.building_workspace_open() and not panel.can_go_back_mobile_step())

	root.queue_free()
	await process_frame


func _test_hotkey_route_gates() -> void:
	var root := Control.new()
	root.size = Vector2(1280.0, 720.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true
	panel.set_model_for_selection(_cell_model(10, true, true))
	await process_frame

	var host := HotkeyHostStub.new(panel)
	host.country_open = true
	_expect("B hotkey route refuses while country panel is open",
		not SelectedCellRoutes.toggle_selected_cell_construction(host)
		and not panel.building_workspace_open())

	host.country_open = false
	_expect("B hotkey route opens BuildingWorkspace on buildable player cell",
		SelectedCellRoutes.toggle_selected_cell_construction(host)
		and panel.building_workspace_open())
	_expect("B hotkey route closes BuildingWorkspace on second press",
		SelectedCellRoutes.toggle_selected_cell_construction(host)
		and not panel.building_workspace_open())

	# 无国库建造权政体下的本国格：不打开窗口，但弹出轻量提示且使用「建造」术语。
	panel.set_model_for_selection(_cell_model(10, true, false))
	await process_frame
	host.messages.clear()
	_expect("B hotkey on private-regime player cell shows guidance message and keeps workspace closed",
		SelectedCellRoutes.toggle_selected_cell_construction(host)
		and not panel.building_workspace_open()
		and host.messages.size() == 1
		and String(host.messages[0]).contains("建造")
		and not String(host.messages[0]).contains("营造"))

	root.queue_free()
	await process_frame


func _test_build_dock_and_action_bar_layout_1280() -> void:
	var root := Control.new()
	root.size = Vector2(1280.0, 720.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var bar := (load(ACTION_BAR_SCENE) as PackedScene).instantiate() as CountryActionBar
	root.add_child(bar)
	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true

	var layout := HUDLayout.new()
	layout._viewport = get_root()
	layout._ui_root = root
	layout._right_panel = panel
	layout._country_action_bar = bar

	panel.set_model_for_selection(_cell_model(10, true, true))
	panel.select_tab("buildings")
	for _i in range(3):
		layout._layout_right_panel()
		await process_frame
	var dock := panel._state.build_dock as Control
	_expect("1280x720 with ListShell: BuildDock visible and never overlaps CountryActionBar",
		dock != null and dock.visible and bar.visible
		and not dock.get_global_rect().intersects(bar.get_global_rect()))

	panel.toggle_building_workspace()
	panel.set_construction_model(_workspace_model(10, "manufacturing", "recommended", ""))
	for _i in range(3):
		layout._layout_right_panel()
		await process_frame
	_expect("1280x720 slim construction: InspectorRoot shrinks to 340px and workspace gets >= 340px",
		panel._inspector_root.size.x <= 344.0 and panel._detail_shell.size.x >= 340.0
		and not dock.get_global_rect().intersects(bar.get_global_rect()))

	# 确认已删除旧的「建造新建筑 → 选择项目」重复入口卡（visible=false 时不渲染该卡）。
	var hidden_model := _cell_model(10, true, true)
	hidden_model["categories"]["buildings"]["construction_entry"] = {
		"visible": false, "available": true, "mode": "hidden", "title": "建造新建筑",
	}
	panel.set_model_for_selection(hidden_model)
	panel.select_tab("buildings")
	await process_frame
	_expect("hidden construction_entry renders no duplicate entry card in buildings tab",
		_find_node_by_name(panel._content_box, "ConstructionEntry") == null)

	root.queue_free()
	await process_frame


func _test_mobile_landscape_and_portrait_build_dock_and_sheet() -> void:
	# 1. 纯几何函数校验（含非法输入拒绝）
	_expect("mobile_landscape_sheet_width refuses non-positive and NaN widths",
		is_equal_approx(HUDLayout.mobile_landscape_sheet_width(0.0, false), HUDLayout.RIGHT_PANEL_WIDTH)
		and is_equal_approx(HUDLayout.mobile_landscape_sheet_width(-200.0, true, false, true), HUDLayout.RIGHT_PANEL_WIDTH)
		and is_equal_approx(HUDLayout.mobile_landscape_sheet_width(NAN, false), HUDLayout.RIGHT_PANEL_WIDTH))
	var land_dossier_1600 := HUDLayout.mobile_landscape_sheet_width(1600.0, false)
	var land_build_1600 := HUDLayout.mobile_landscape_sheet_width(1600.0, true, false, true)
	var land_build_1280 := HUDLayout.mobile_landscape_sheet_width(1280.0, true, false, true)
	_expect("mobile landscape dossier keeps 460px width at 1600px",
		is_equal_approx(land_dossier_1600, 460.0))
	_expect("mobile landscape construction panel stays compact and leaves map room at 1600/1280px",
		is_equal_approx(land_build_1600, 740.0)
		and land_build_1280 >= 520.0 and land_build_1280 <= 740.0
		and (1280.0 - 20.0 - land_build_1280) >= HUDLayout.MAP_REMAINING_MIN_WIDTH)

	# 2. 横屏移动端场景（强制 hierarchical 模式验证 1600x720）
	var prev_shell_env := OS.get_environment("PK_UI_SHELL_MODE")
	OS.set_environment("PK_UI_SHELL_MODE", "hierarchical")
	var land_root := Control.new()
	land_root.name = "UIRoot"
	land_root.size = Vector2(1600.0, 720.0)
	land_root.theme = load(THEME_PATH) as Theme
	get_root().add_child(land_root)

	var land_panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	land_root.add_child(land_panel)
	land_panel.visible = true

	var land_layout := HUDLayout.new()
	land_layout._viewport = get_root()
	land_layout._ui_root = land_root
	land_layout._right_panel = land_panel

	land_panel.set_model_for_selection(_cell_model(10, true, true))
	for _i in range(3):
		land_layout._layout_right_panel()
		await process_frame
	var land_dock := land_panel._state.build_dock as Control
	_expect("mobile landscape 1600x720 dossier stays 460px and BuildDock attaches to panel left edge",
		is_equal_approx(land_panel.size.x, 460.0)
		and land_dock != null and land_dock.visible
		and absf(land_dock.global_position.x - (land_panel.global_position.x - 72.0)) <= 1.5
		and land_dock.global_position.x > 500.0)

	land_panel.toggle_building_workspace()
	land_panel.set_construction_model(_workspace_model(10, "agriculture", "recommended", ""))
	for _i in range(3):
		land_layout._layout_right_panel()
		await process_frame
	_expect("mobile landscape 1600x720 construction panel does not cover full screen and BuildDock follows panel",
		is_equal_approx(land_panel.size.x, 740.0)
		and land_dock.visible
		and absf(land_dock.global_position.x - (land_panel.global_position.x - 72.0)) <= 1.5)

	land_root.queue_free()
	await process_frame
	OS.set_environment("PK_UI_SHELL_MODE", prev_shell_env)

	# 3. 竖屏移动端场景（720x1600）：建造按钮在面板上方、不压顶栏，建造面板可切半屏并恢复档位
	var port_root := Control.new()
	port_root.name = "UIRoot"
	port_root.size = Vector2(720.0, 1600.0)
	port_root.theme = load(THEME_PATH) as Theme
	get_root().add_child(port_root)

	var port_panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	port_root.add_child(port_panel)
	port_panel.visible = true

	var port_layout := HUDLayout.new()
	port_layout._viewport = get_root()
	port_layout._ui_root = port_root
	port_layout._right_panel = port_panel
	port_layout.bind_portrait_sheet_signals(port_panel)

	port_panel.set_model_for_selection(_cell_model(10, true, true))
	for _i in range(3):
		port_layout._layout_right_panel()
		await process_frame
	var port_dock := port_panel._state.build_dock as Control
	var inline_build := port_panel._inspector_root.get_node_or_null("Header/Row/PortraitBuildButton") as Button
	_expect("portrait 720x1600 embeds build button in Header and hides floating BuildDock",
		port_dock != null and not port_dock.visible
		and inline_build != null and inline_build.visible
		and is_zero_approx(port_panel.build_dock_portrait_top_reserve()))

	port_panel.toggle_building_workspace()
	port_panel.set_construction_model(_workspace_model(10, "agriculture", "recommended", ""))
	for _i in range(3):
		port_layout._layout_right_panel()
		await process_frame
	var handle := port_panel._mobile_stack._sheet_handle as Control
	_expect("portrait construction opens full sheet below top bar with visible drag handle",
		port_panel.building_workspace_open()
		and port_layout._portrait.sheet().detent() == &"full"
		and not port_dock.visible
		and port_panel.global_position.y >= PlayerTopBar.BAR_HEIGHT
		and handle != null and handle.is_visible_in_tree())

	# 在建造面板打开时切换半屏：必须生效，不被 layout_right_panel 强制锁回 full。
	port_layout.handle_portrait_sheet_toggle()
	await process_frame
	_expect("portrait construction sheet can toggle to half detent to view map",
		port_layout._portrait.sheet().detent() == &"half")

	# 切回 full 再关闭建造面板：自动恢复到打开前的 half 档位。
	port_layout.handle_portrait_sheet_toggle()
	await process_frame
	port_panel.toggle_building_workspace()
	for _i in range(3):
		port_layout._layout_right_panel()
		await process_frame
	_expect("closing portrait construction restores previous half detent",
		not port_panel.building_workspace_open()
		and port_layout._portrait.sheet().detent() == &"half")

	port_root.queue_free()
	await process_frame


func _test_construction_context_helpers() -> void:
	GoodProfileRegistry.ensure_loaded()
	var counts := ConstructionContext.existing_and_pending_counts({
		"building_counts_by_type": PackedInt64Array([0, 3, 1]),
		"construction_type_ids": PackedInt32Array([1, 2, 1]),
		"construction_counts": PackedInt64Array([1, 2, 1]),
	})
	_expect("existing_and_pending_counts aggregates built and queued counts",
		int((counts["existing"] as Dictionary).get(1, 0)) == 3
		and int((counts["pending"] as Dictionary).get(1, 0)) == 2
		and int((counts["pending"] as Dictionary).get(2, 0)) == 2)

	var market := {
		"ok": true,
		"good_ids": PackedStringArray(["lumber", "logs"]),
		"price": PackedInt32Array([128000, 90000]),
		"cost_anchor_price": PackedInt32Array([100000, 100000]),
		"shortage_q16": PackedInt32Array([13107, 0]),
		"good_technology_available": PackedByteArray([1, 1]),
	}
	var signals := ConstructionContext.market_signal_by_good(market)
	var out_sig := ConstructionContext.primary_output_market_signal(
		{"output_good_ids": PackedStringArray(["lumber"])}, signals)
	_expect("primary_output_market_signal formats shortage/price deviation",
		String(out_sig.get("text", "")).contains("+28%")
		and String(out_sig.get("tone", "")) == "good")

	# 空快照输入必须完全不改 preview（保住旧桩测试契约）。
	var raw_preview := {
		"outputs": [{"name": "木材", "text": "0.5/日"}],
		"inputs": [{"name": "原木", "text": "1/日"}],
		"jobs": [{"name": "工匠", "detail": "业主", "text": "×1"}],
	}
	var untouched := ConstructionContext.enrich_preview(
		raw_preview.duplicate(true), {"output_good_ids": PackedStringArray(["lumber"])}, {}, {})
	_expect("enrich_preview is a no-op when market and population snapshots are empty",
		not (untouched["outputs"][0] as Dictionary).has("detail")
		and String((untouched["jobs"][0] as Dictionary).get("detail", "")) == "业主")

	# 有真实市场与人口快照时，补全本地市价与失业提示。
	var enriched := ConstructionContext.enrich_preview(
		raw_preview.duplicate(true),
		{"output_good_ids": PackedStringArray(["lumber"]), "input_good_ids": PackedStringArray(["logs"])},
		signals,
		{"ok": true, "population": 500, "employed_population": 320, "unemployed_population": 180,
			"job_capacity": 350, "jobs_filled": 320, "job_openings": 30})
	_expect("enrich_preview adds local price and labor context when snapshots are present",
		String((enriched["outputs"][0] as Dictionary).get("detail", "")).contains("市价")
		and String((enriched["outputs"][0] as Dictionary).get("detail", "")).contains("缺货")
		and String((enriched["jobs"][0] as Dictionary).get("detail", "")).contains("本地失业 180"))

	_expect("regime_display_name resolves catalog Chinese names",
		ConstructionContext.regime_display_name({"political_regime_key": "classical_liberalism"}) == "古典自由主义")


func _cell_model(cell_idx: int, player_owned: bool, regime_allowed: bool) -> Dictionary:
	return {
		"cell_index": cell_idx,
		"default_tab": "overview",
		"header": {"kicker": "区域 1, %d" % cell_idx, "title": "聚落 %d" % cell_idx, "subtitle": "测试国"},
		"kpis": [],
		"colonization_action": {
			"available": true,
			"kind": "relocate" if player_owned else "colonize",
			"target_cell": cell_idx,
			"reason": "",
		},
		"construction_action": {
			"available": player_owned and regime_allowed,
			"player_owned": player_owned,
			"regime_allowed": regime_allowed,
			"target_cell": cell_idx,
		},
		"tabs": [
			{"id": "overview", "label": "总览", "icon": "summary.overview"},
			{"id": "geography", "label": "地理", "icon": "geo"},
			{"id": "economy", "label": "经济", "icon": "metric.goods"},
			{"id": "buildings", "label": "建筑", "icon": "building"},
		],
		"categories": {
			"overview": {"metrics": [{"id": "ov_1", "title": "人口", "value": "500"}]},
			"geography": {
				"sections": [
					{"id": "physical_geography", "title": "地貌与地表", "metrics": [{"id": "m1", "title": "地貌", "value": "平原"}]},
					{"id": "natural_resources", "title": "自然资源", "resource_rows": [
						{"id": "iron", "name": "铁矿", "value": "120", "density": "丰富",
							"delta": "", "extractable": true, "accent": UITokens.RESOURCE,
							"icon": "resource", "visible": true}]},
				],
			},
			"economy": {
				"economy_segment": "population",
				"economy_segments": [
					{"id": "population", "label": "人口"},
					{"id": "market", "label": "物资"},
					{"id": "buildings", "label": "建筑"},
				],
				"cohort_rows": [
					{"id": "cohort_1", "name": "农民", "population": "100 人",
						"wealth": "10", "net": "+1", "living_standard": "温饱",
						"satisfaction": "80.0%", "visible": true},
				],
			},
			"buildings": {
				"metrics": [{"id": "building_total", "title": "建筑总数", "value": "2 栋"}],
				"construction_entry": {"title": "建造新建筑", "available": player_owned and regime_allowed, "mode": "build"},
				"building_rows": [
					{"id": "b_1", "name": "农田", "count": "2", "owner": "业主 · 农民",
						"status": "正常", "profit": "+5", "visible": true},
				],
			},
		},
	}


func _workspace_model(cell_idx: int, sector: String, sort_id: String, search: String) -> Dictionary:
	return {
		"available": true, "message": "", "data_pending": false,
		"cell": cell_idx, "sector": sector, "search": search, "sort": sort_id,
		"offset": 0, "limit": 16, "total": 1, "sector_total": 1,
		"header": {"kicker": "建造目录", "title": "新建建筑", "subtitle": "平原 · 国库出资，缺料市购"},
		"sectors": [
			{"id": "agriculture", "label": "农业", "icon": "economy.building.farm", "count": 1, "question": "农业 · 1 项可建造", "selected": sector == "agriculture"},
			{"id": "manufacturing", "label": "制造", "icon": "economy.building.factory", "count": 1, "question": "制造 · 1 项可建造", "selected": sector == "manufacturing"},
		],
		"sorts": [
			{"id": "recommended", "label": "推荐", "selected": sort_id == "recommended", "tooltip": ""},
			{"id": "cost", "label": "造价", "selected": sort_id == "cost", "tooltip": ""},
			{"id": "newest", "label": "最新", "selected": sort_id == "newest", "tooltip": ""},
		],
		"items": [{
			"building_id": "weaving", "type_id": 1, "name": "织造工坊",
			"icon": "economy.building.workshop", "eligible": true, "blocked": false,
			"reason_code": "ok", "reason_text": "", "materials_text": "木材 2",
			"cash_required": 10000, "cash_text": "1", "days": 3, "tooltip": "",
		}],
		"page_label": "1–1 / 1",
		"query": {"sector": sector, "search": search, "sort": sort_id, "offset": 0},
	}


func _object_detail_payload() -> Dictionary:
	return {
		"kind": "building", "name": "农田", "icon": &"economy.building.farm",
		"row": {"id": "b_1", "count": "2", "status": "正常", "owner": "业主 · 农民",
			"profit": "+5", "job_rows": [], "production_rows": []},
	}


func _find_node_by_name(root: Node, target_name: String) -> Node:
	if root == null:
		return null
	if root.name == target_name:
		return root
	for child in root.get_children():
		var found := _find_node_by_name(child, target_name)
		if found != null:
			return found
	return null


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)


class CountryPanelStub extends RefCounted:
	var open := false
	func is_panel_open() -> bool:
		return open


class HotkeyHostStub extends RefCounted:
	var _right_panel: InspectorPanel
	var _selected_cell: Variant = {"index": 10}
	var _country_panel := CountryPanelStub.new()
	var _pause_menu: Control = null
	var _colonization_panel: Control = null
	var _gm_console: Variant = null
	var messages: Array = []
	var country_open := false:
		set(value):
			country_open = value
			_country_panel.open = value

	func _init(panel: InspectorPanel) -> void:
		_right_panel = panel

	func is_peace_window_open() -> bool: return false
	func is_era_reward_modal_open() -> bool: return false
	func is_family_founding_modal_open() -> bool: return false
	func is_narrative_event_modal_open() -> bool: return false
	func is_era_panel_open() -> bool: return false
	func is_era_ceremony_playing() -> bool: return false
	func _layout_right_panel() -> void: pass
	func show_transient_message(msg: String) -> void: messages.append(msg)
