extends SceneTree

## Multi-resolution & mobile-hierarchy automated QA matrix.
## Verifies 8 desktop/mobile viewports (2560x1440 down to 640x360 touch) across
## MainMenu, FamilyFoundingDialog, InspectorPanel, CountryPanel, NarrativeEventDialog,
## EraAdvancementPanel, AnnualReportWorkspace, and WorldLoadingOverlay.

const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const NarrativeDialogScript = preload("res://scripts/ui/components/narrative_event_dialog.gd")

const CASES := [
	{"name": "desktop_1440p", "size": Vector2i(2560, 1440), "touch": false, "hier": false},
	{"name": "desktop_1080p", "size": Vector2i(1920, 1080), "touch": false, "hier": false},
	{"name": "desktop_720p", "size": Vector2i(1280, 720), "touch": false, "hier": false},
	{"name": "desktop_1024", "size": Vector2i(1024, 600), "touch": false, "hier": false},
	{"name": "desktop_853x480", "size": Vector2i(853, 480), "touch": false, "hier": true},
	{"name": "mobile_20_9", "size": Vector2i(1600, 720), "touch": true, "hier": true},
	{"name": "mobile_16_9", "size": Vector2i(1280, 720), "touch": true, "hier": true},
	{"name": "mobile_360p", "size": Vector2i(640, 360), "touch": true, "hier": true},
	{"name": "mobile_portrait_20_9", "size": Vector2i(720, 1600), "touch": true, "hier": true},
	{"name": "mobile_portrait_16_9", "size": Vector2i(720, 1280), "touch": true, "hier": true},
	{"name": "mobile_portrait_narrow", "size": Vector2i(540, 960), "touch": true, "hier": true},
	{"name": "tablet_portrait", "size": Vector2i(900, 1200), "touch": true, "hier": true},
]

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		push_error("  [FAIL] %s" % label)


func _set_profile(touch: bool, sz: Vector2i) -> void:
	var settings := root.get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("ui_scaling"):
		var scaling = settings.call("ui_scaling")
		if scaling != null and scaling.has_method("set_qa_override"):
			scaling.call("set_qa_override", {
				"profile": "mobile" if touch else "desktop",
				"dpi": 440.0 if touch else 160.0,
				"layout": "fill",
				"safe_area": null,
			})
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_size = Vector2i.ZERO
	root.content_scale_factor = 1.0
	root.size = sz


func _run() -> void:
	await process_frame
	for c in CASES:
		var cname := String(c.name)
		var sz: Vector2i = c.size
		var touch := bool(c.touch)
		var hier := bool(c.hier)
		_set_profile(touch, sz)
		await process_frame
		await process_frame
		var prof: Dictionary = ViewportProfileScript.from_size(Vector2(sz), touch, "auto")
		_expect("%s: ViewportProfile hierarchical=%s" % [cname, hier],
			bool(prof.get("hierarchical", false)) == hier)
		await _check_family_founding(cname, sz)
		await _check_narrative_dialog(cname, sz)
		await _check_loading_overlay(cname, sz)
		await _check_annual_report(cname, sz)
		await _check_era_panel(cname, sz)
		await _check_country_panel(cname, sz, hier)
		await _check_inspector_panel(cname, sz, hier)
		await _check_pause_menu(cname, sz)
		await _check_main_menu(cname, sz)
	await _check_live_rotation_roundtrip()
	print("multires_matrix_qa: %d checks, %d failures" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _check_live_rotation_roundtrip() -> void:
	_set_profile(true, Vector2i(1600, 720))
	await process_frame
	var host := _make_host(Vector2i(1600, 720))
	var panel := (load("res://scenes/ui/country_panel.tscn") as PackedScene).instantiate() as Control
	host.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.call("show_section", "economy", {"country_name": "测试国", "territory_count": 12, "current_day": 5})
	await process_frame
	_expect("rotation_roundtrip: starts in economy landscape",
		String(panel.call("current_section")) == "economy" and panel.visible)
	# Rotate Landscape -> Portrait
	_set_profile(true, Vector2i(720, 1600))
	host.custom_minimum_size = Vector2(720, 1600)
	host.size = Vector2(720, 1600)
	await process_frame
	await process_frame
	var prect: Rect2 = panel.call("layout_diagnostics").get("dialog_rect", Rect2())
	_expect("rotation_roundtrip: portrait preserves economy section and fits 720x1600 (%s)" % prect,
		String(panel.call("current_section")) == "economy" and panel.visible
		and prect.end.x <= 722.0 and prect.end.y <= 1602.0)
	_expect("rotation_roundtrip: portrait CountryPanel defaults to full screen (%s)" % prect,
		not bool(panel.call("is_portrait_half_sheet")) and prect.position.y <= 100.0)
	# Collapse to bottom half and restore full screen
	panel._mobile_shell.set_portrait_expanded(panel, false)
	await process_frame
	await process_frame
	var hrect: Rect2 = panel.call("layout_diagnostics").get("dialog_rect", Rect2())
	_expect("rotation_roundtrip: collapsed portrait CountryPanel sits in bottom half (%s)" % hrect,
		bool(panel.call("is_portrait_half_sheet")) and hrect.position.y >= 700.0)
	panel._mobile_shell.set_portrait_expanded(panel, true)
	await process_frame
	await process_frame
	var erect: Rect2 = panel.call("layout_diagnostics").get("dialog_rect", Rect2())
	_expect("rotation_roundtrip: restored portrait CountryPanel fills screen (%s)" % erect,
		not bool(panel.call("is_portrait_half_sheet")) and erect.position.y <= 100.0)
	_expect("rotation_roundtrip: pop_mobile_subview does not collapse default full-screen portrait panel",
		not bool(panel.call("pop_mobile_subview")) and not bool(panel.call("is_portrait_half_sheet")))
	await process_frame
	await process_frame
	# Dock in portrait -> bottom half visible
	panel.call("set_docked", true)
	await process_frame
	await process_frame
	var drect: Rect2 = panel.call("layout_diagnostics").get("dialog_rect", Rect2())
	_expect("rotation_roundtrip: portrait docked CountryPanel sits in bottom half (%s)" % drect,
		bool(panel.call("is_docked")) and drect.position.y >= 700.0 and drect.end.y <= 1602.0)
	# Rotate Portrait -> Landscape
	panel.call("set_docked", false)
	_set_profile(true, Vector2i(1600, 720))
	host.custom_minimum_size = Vector2(1600, 720)
	host.size = Vector2(1600, 720)
	await process_frame
	await process_frame
	var lrect: Rect2 = panel.call("layout_diagnostics").get("dialog_rect", Rect2())
	_expect("rotation_roundtrip: returning to landscape preserves section and fits 1600x720 (%s)" % lrect,
		String(panel.call("current_section")) == "economy" and panel.visible
		and lrect.end.x <= 1602.0 and lrect.end.y <= 722.0)
	host.queue_free()
	await process_frame


func _make_host(sz: Vector2i) -> Control:
	var host := Control.new()
	host.name = "UIRoot"
	host.size = Vector2(sz)
	host.custom_minimum_size = Vector2(sz)
	host.theme = load("res://assets/themes/player_session_theme.tres") as Theme
	var modal := Control.new()
	modal.name = "ModalLayer"
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(modal)
	root.add_child(host)
	return host


func _check_family_founding(cname: String, sz: Vector2i) -> void:
	var host := _make_host(sz)
	var dlg := (load("res://scenes/ui/family/family_founding_dialog.tscn") as PackedScene).instantiate() as Control
	host.add_child(dlg)
	dlg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dlg.call("present_offer", {
		"offer_id": 1, "generation": 1,
		"cell": 730,
		"settlement_name": "孟菲斯",
		"milestone_population": 60,
		"cell_population": 75,
		"candidates": [
			{"id": "a", "name": "陈氏", "trait_name": "务农世家", "trait_summary": "农业产出 +5%", "profession": "农民"},
			{"id": "b", "name": "周氏", "trait_name": "工匠世家", "trait_summary": "制造效率 +5%", "profession": "工匠"},
			{"id": "c", "name": "林氏", "trait_name": "商贾世家", "trait_summary": "贸易利润 +5%", "profession": "商人"},
		],
	})
	await process_frame
	await process_frame
	var surface := dlg.find_child("ArchiveSurface", true, false) as Control
	var scroll := dlg.find_child("CardsScroll", true, false) as ScrollContainer
	var rect := surface.get_global_rect() if surface != null else Rect2()
	_expect("%s/FamilyFounding: surface fits inside viewport (%s in %s)" % [cname, rect, sz],
		surface != null and rect.size.x >= 280.0 and rect.end.x <= float(sz.x) + 2.0
		and rect.end.y <= float(sz.y) + 2.0)
	_expect("%s/FamilyFounding: CardsScroll non-collapsed (h=%.0f)" % [cname, scroll.size.y if scroll != null else 0.0],
		scroll != null and scroll.size.y >= 100.0)
	host.queue_free()
	await process_frame


func _check_narrative_dialog(cname: String, sz: Vector2i) -> void:
	var host := _make_host(sz)
	var dlg := NarrativeDialogScript.new() as Control
	host.add_child(dlg)
	dlg.call("present_offer", {
		"offer_id": 1, "offer_generation": 1, "cell_idx": 12,
		"title": "河谷丰收与商队过境的漫长史诗事件标题",
		"date_text": "6年2月15日",
		"body_text": "连绵细雨润泽河谷，两岸农田颗粒归仓，远道而来的商队沿河泊岸，集市人声鼎沸。".repeat(4),
		"options": [
			{"text": "开仓迎商并减免三日市税", "eligible": true, "outcomes": [{"outcome_title": "市集繁荣", "effect_summaries": ["贸易活跃 +10%"]}]},
			{"text": "照常征税充实国库", "eligible": true, "outcomes": [{"outcome_title": "国库丰盈", "effect_summaries": ["现金 +500"]}]},
		],
	})
	await create_timer(0.10).timeout
	var sheet := dlg.find_child("MainSheet", true, false) as Control
	var scroll := dlg.find_child("ContentScroll", true, false) as ScrollContainer
	var rect := sheet.get_global_rect() if sheet != null else Rect2()
	_expect("%s/Narrative: sheet fits viewport (%s in %s)" % [cname, rect, sz],
		sheet != null and rect.size.x <= float(sz.x) + 2.0 and rect.size.y <= float(sz.y) + 2.0)
	_expect("%s/Narrative: scroll readable (h=%.0f)" % [cname, scroll.size.y if scroll != null else 0.0],
		scroll != null and scroll.size.y >= 64.0)
	host.queue_free()
	await process_frame


func _check_loading_overlay(cname: String, sz: Vector2i) -> void:
	var host := _make_host(sz)
	var ov := (load("res://scenes/ui/world_loading_overlay.tscn") as PackedScene).instantiate() as Control
	host.add_child(ov)
	ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.call("show_failure_detailed", "生成失败：内存不足或参数超出限制", "detail line\n".repeat(12))
	await process_frame
	await process_frame
	var card := ov.get_node_or_null("Center/Card") as Control
	var actions := ov.get_node_or_null("Center/Card/Content/FailureActions")
	var rect := card.get_global_rect() if card != null else Rect2()
	_expect("%s/LoadingOverlay: FailureActions is HFlowContainer" % cname, actions is HFlowContainer)
	_expect("%s/LoadingOverlay: failure card fits viewport (%s in %s)" % [cname, rect, sz],
		card != null and rect.position.x >= -1.0 and rect.end.x <= float(sz.x) + 2.0
		and rect.position.y >= -1.0 and rect.end.y <= float(sz.y) + 2.0)
	host.queue_free()
	await process_frame


func _check_annual_report(cname: String, sz: Vector2i) -> void:
	var host := _make_host(sz)
	var ws := (load("res://scenes/ui/annual_report_workspace.tscn") as PackedScene).instantiate() as Control
	host.add_child(ws)
	ws.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ws.call("present", {
		"available": true, "id": 1, "year": 2, "country_name": "测试王国",
		"grade": "B", "score": 78.5, "complete": true,
		"chapters": [{"title": "经济总览", "number": 1, "lead": "本年国力稳步提升。",
			"rows": [{"label": "年度 GDP", "current": "12.4万", "previous": "10.1万", "delta": "+2.3万", "direction": 1}],
			"details": ["详细附注。"], "figures": [{"label": "GDP", "text": "12.4万", "unit": "银币"}],
			"visuals": [], "has_previous": true}],
	}, false)
	await process_frame
	await process_frame
	var cover := ws.find_child("Cover", true, false) as Control
	var close_btn: Button = null
	for btn in ws.find_children("*", "Button", true, false):
		if (btn as Button).text.strip_edges() == "关闭":
			close_btn = btn as Button
			break
	_expect("%s/AnnualReport: cover allows scroll passthrough" % cname,
		cover == null or cover.mouse_filter == Control.MOUSE_FILTER_PASS)
	var rect := close_btn.get_global_rect() if close_btn != null else Rect2()
	_expect("%s/AnnualReport: close button inside viewport (%s in %s)" % [cname, rect, sz],
		close_btn != null and close_btn.is_visible_in_tree()
		and rect.end.x <= float(sz.x) + 2.0 and rect.end.y <= float(sz.y) + 2.0)
	host.queue_free()
	await process_frame


func _check_era_panel(cname: String, sz: Vector2i) -> void:
	var host := _make_host(sz)
	var panel := (load("res://scenes/ui/era_advancement_panel.tscn") as PackedScene).instantiate() as Control
	host.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.call("set_reward_available", true)
	panel.call("open", {
		"ok": true, "current_era_index": 0, "current_era_name": "石器时代",
		"next_era_index": 1, "next_era_name": "农耕时代", "status": "purchasing",
		"conditions": [{"key": "pop", "label": "人口", "current": 4000, "target": 3000, "met": true, "text": "4000/3000"}],
		"conditions_met": 1, "conditions_required": 1, "can_start": false,
		"costs": [{"good_id": "logs", "name": "原木", "required": 1000, "in_treasury": 500, "ratio": 0.5}],
		"progress": 0.5, "buffs_preview": PackedStringArray(["农业产出 +4%", "建造效率 +5%"]),
		"budget": {"national_daily": 1000, "era_daily": 500, "treasury_share_bp": 200, "research_share_bp": 5000},
	}, {"country_name": "测试国", "gdp": "12万", "per_capita_gdp": "12", "territory": "8",
		"cpi": "1.0×", "ppi": "1.0×", "satisfaction": "80%", "living_standard": "温饱", "alerts": []})
	await create_timer(0.24).timeout
	var srect: Rect2 = panel.call("sheet_rect")
	_expect("%s/EraPanel: sheet fits horizontally (%s in %s)" % [cname, srect, sz],
		srect.position.x >= -1.0 and srect.end.x <= float(sz.x) + 2.0)
	var action_btn := panel.get_node("%Action") as Control
	var reward_btn := panel.get_node("%RewardLink") as Control
	if action_btn != null and reward_btn != null and action_btn.visible and reward_btn.visible:
		_expect("%s/EraPanel: reward button does not overlap action button" % cname,
			reward_btn.position.x >= 0.0 and reward_btn.position.x + reward_btn.size.x <= action_btn.position.x + 1.0)
	host.queue_free()
	await process_frame


func _check_country_panel(cname: String, sz: Vector2i, hier: bool) -> void:
	var host := _make_host(sz)
	var panel := (load("res://scenes/ui/country_panel.tscn") as PackedScene).instantiate() as Control
	host.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.call("show_section", "economy", {"available": true, "country_name": "测试国", "current_day": 5})
	await process_frame
	await process_frame
	var nav: Dictionary = panel.call("navigation_report")
	_expect("%s/CountryPanel: hierarchical_header=%s (nav=%s)" % [cname, hier, nav],
		bool(nav.get("hierarchical_header", false)) == hier
		and (not hier or not bool(nav.get("desktop_visible", true))))
	host.queue_free()
	await process_frame


func _check_inspector_panel(cname: String, sz: Vector2i, hier: bool) -> void:
	var host := _make_host(sz)
	var panel := (load("res://scenes/ui/inspector_panel.tscn") as PackedScene).instantiate() as Control
	host.add_child(panel)
	panel.visible = true
	panel.size = Vector2(minf(float(sz.x), 460.0), float(sz.y))
	panel.call("set_model_for_selection", {
		"cell_index": 7, "header": {"kicker": "区域 1, 1", "title": "沃野城", "subtitle": "测试国"},
		"kpis": [], "tabs": [
			{"id": "geography", "label": "地理", "icon": "geo"},
			{"id": "population", "label": "人口", "icon": "population.crowd"},
		],
		"categories": {
			"geography": {"sections": [{"id": "s1", "title": "地貌", "metrics": [{"id": "m1", "title": "地形", "value": "平原"}]}]},
			"population": {"metrics": [{"id": "p1", "title": "人口", "value": "100"}]},
		},
	})
	await process_frame
	_expect("%s/Inspector: is_mobile_hierarchical=%s" % [cname, hier],
		bool(panel.call("is_mobile_hierarchical")) == hier)
	host.queue_free()
	await process_frame


func _check_pause_menu(cname: String, sz: Vector2i) -> void:
	var host := _make_host(sz)
	var menu := (load("res://scenes/ui/pause_menu.tscn") as PackedScene).instantiate() as Control
	host.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await process_frame
	menu.call("open")
	await create_timer(0.22).timeout
	var frame := menu.get_node_or_null("Center/Frame") as Control
	var rect := frame.get_global_rect() if frame != null else Rect2()
	var cx := rect.position.x + rect.size.x * 0.5
	var cy := rect.position.y + rect.size.y * 0.5
	_expect("%s/PauseMenu: main frame stays centered and inside viewport (%s in %s)" % [cname, rect, sz],
		frame != null and rect.position.x >= -1.0 and rect.end.x <= float(sz.x) + 2.0
		and rect.position.y >= -1.0 and rect.end.y <= float(sz.y) + 2.0
		and absf(cx - float(sz.x) * 0.5) <= 4.0 and absf(cy - float(sz.y) * 0.5) <= 4.0)
	menu.call("_show_settings")
	await process_frame
	await process_frame
	var srect := frame.get_global_rect() if frame != null else Rect2()
	var scx := srect.position.x + srect.size.x * 0.5
	var scy := srect.position.y + srect.size.y * 0.5
	_expect("%s/PauseMenu: settings frame stays centered and inside viewport (%s in %s)" % [cname, srect, sz],
		frame != null and srect.position.x >= -1.0 and srect.end.x <= float(sz.x) + 2.0
		and srect.position.y >= -1.0 and srect.end.y <= float(sz.y) + 2.0
		and absf(scx - float(sz.x) * 0.5) <= 4.0 and absf(scy - float(sz.y) * 0.5) <= 4.0)
	host.queue_free()
	await process_frame


func _check_main_menu(cname: String, sz: Vector2i) -> void:
	var menu := (load("res://scenes/main_menu.tscn") as PackedScene).instantiate() as Control
	root.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	menu.call("_show_settings")
	await process_frame
	await process_frame
	var apply_btn := menu.get_node_or_null("%ApplySettingsButton") as Control
	var shell_opt := menu.find_child("UIShell", true, false) as OptionButton
	var arect := apply_btn.get_global_rect() if apply_btn != null else Rect2()
	_expect("%s/MainMenu: UIShell selector populated" % cname,
		shell_opt != null and shell_opt.item_count == 3)
	_expect("%s/MainMenu: Apply button visible inside viewport (%s in %s)" % [cname, arect, sz],
		apply_btn != null and apply_btn.is_visible_in_tree()
		and arect.end.x <= float(sz.x) + 2.0 and arect.end.y <= float(sz.y) + 2.0)
	menu.queue_free()
	await process_frame
