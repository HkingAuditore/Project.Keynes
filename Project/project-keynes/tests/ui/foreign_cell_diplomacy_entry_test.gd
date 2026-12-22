extends SceneTree

## 外国地块检视器直达外交档案的排版、门控与目标国家聚焦回归测试。
##
##   godot --headless --path Project/project-keynes \
##     -s res://tests/ui/foreign_cell_diplomacy_entry_test.gd
##   带渲染截图核查（勿加 --headless）：
##   godot --path Project/project-keynes \
##     -s res://tests/ui/foreign_cell_diplomacy_entry_test.gd -- --screenshot

const INSPECTOR_SCENE := "res://scenes/ui/inspector_panel.tscn"
const DIPLOMACY_SCENE := "res://scenes/ui/diplomacy_workspace.tscn"
const THEME_PATH := "res://assets/themes/player_session_theme.tres"
const DiplomacyFixture = preload("res://tests/ui/diplomacy_workspace_test.gd")

var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var take_shot := OS.get_cmdline_user_args().has("--screenshot")
	await _test_inspector_foreign_diplomacy_entry(take_shot)
	await _test_diplomacy_focus_country_async_and_mobile()
	print("=== foreign cell diplomacy entry: %d failures ===" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _expect(label: String, ok: bool) -> void:
	if ok:
		print("  [PASS] %s" % label)
	else:
		print("  [FAIL] %s" % label)
		_failures.append(label)


func _cell_model(cell_idx: int, subtitle: String, diplo_action: Dictionary,
		colonize: bool = false) -> Dictionary:
	return {
		"cell_index": cell_idx,
		"default_tab": "geography",
		"header": {
			"kicker": "区域 14, 9",
			"title": "大马士革 · 兴旺" if not colonize else "平原 · 温带草原",
			"subtitle": subtitle,
			"settlement_rename": {},
		},
		"kpis": [
			{"id": "kpi_pop", "title": "人口", "icon": &"metric.population",
				"kind": "count", "value": 4200.0, "caption": "定居"},
			{"id": "kpi_gdp", "title": "产值", "icon": &"metric.gdp",
				"kind": "text", "text": "18.4 万", "caption": "年产"},
			{"id": "kpi_sat", "title": "满意度", "icon": &"metric.satisfaction",
				"kind": "percent", "value": 0.72, "caption": "平稳"},
			{"id": "kpi_emp", "title": "就业", "icon": &"metric.employment",
				"kind": "percent", "value": 0.89, "caption": "充足"},
		],
		"colonization_action": {"available": colonize, "kind": "colonize"},
		"diplomacy_action": diplo_action,
		"construction_action": {"available": false},
		"military_action": {"available": false},
		"tabs": [{"id": "geography", "label": "地理", "icon": &"terrain.land"}],
		"categories": {
			"geography": {
				"notes": ["气候温和，商道交汇。"],
				"metrics": [
					{"id": "m_temp", "label": "年均温", "text": "16.4 ℃"},
					{"id": "m_moist", "label": "湿度", "text": "中等"},
				],
			},
		},
	}


func _test_inspector_foreign_diplomacy_entry(take_shot: bool) -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.size = Vector2(1280.0, 720.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.18, 0.22, 0.20, 1.0)
	root.add_child(bg)

	var panel := (load(INSPECTOR_SCENE) as PackedScene).instantiate() as InspectorPanel
	root.add_child(panel)
	panel.visible = true
	panel.set_compact_detail_mode(false)
	panel.position = Vector2(804.0, 64.0)
	panel.size = Vector2(460.0, 620.0)

	var emitted: Array = []
	panel.open_country_diplomacy_requested.connect(func(handle: int, slot: int) -> void:
		emitted.append({"handle": handle, "slot": slot}))

	# 1. 外国领土（外交已解锁）：显示在 SubtitleRow 内，紧邻副标题国名，不挤压主标题。
	panel.set_model_for_selection(_cell_model(42, "奥斯曼帝国", {
		"visible": true,
		"available": true,
		"country_handle": 2048,
		"country_slot": 2,
		"country_name": "奥斯曼帝国",
		"reason": "",
	}))
	await process_frame
	await process_frame

	var btn := panel._diplomacy_button
	var btn_icon := btn.get_node_or_null("Row/Icon") as TextureRect
	var sub_row := panel._subtitle_label.get_parent() as HBoxContainer
	_expect("foreign cell shows DiplomacyButton inside SubtitleRow",
		btn != null and btn.visible and not btn.disabled
		and btn_icon != null and btn_icon.texture != null
		and sub_row != null and sub_row.visible and btn.get_parent() == sub_row)
	_expect("DiplomacyButton sits below TitleLabel without crowding header width",
		btn.global_position.y >= panel._title_label.global_position.y + panel._title_label.size.y - 2.0
		and panel._inspector_root.get_combined_minimum_size().x <= 460.0)
	var close_btn := panel.get_node_or_null("%CloseButton") as Button
	_expect("DiplomacyButton right edge aligns with CloseButton right edge",
		close_btn != null
		and absf((btn.global_position.x + btn.size.x) - (close_btn.global_position.x + close_btn.size.x)) <= 2.0)
	_expect("DiplomacyButton stays inside panel bounds",
		btn.global_position.x + btn.size.x <= panel.global_position.x + panel.size.x + 1.0)

	if take_shot:
		await RenderingServer.frame_post_draw
		var img := get_root().get_texture().get_image()
		if img != null:
			var crop := img.get_region(Rect2i(780, 40, 500, 320))
			crop.save_png("D:/Godot/ProjectKeynes/foreign_inspector_desktop.png")
			print("  [SHOT] saved foreign_inspector_desktop.png")

	btn.pressed.emit()
	_expect("clicking DiplomacyButton emits country handle and slot",
		emitted.size() == 1 and int(emitted[0].handle) == 2048 and int(emitted[0].slot) == 2)

	# 2. 外交未解锁：按钮可见但禁用，保留解锁原因 tooltip，点击不发射信号。
	panel.apply_live_patch({
		"diplomacy_action": {
			"visible": true,
			"available": false,
			"country_handle": 2048,
			"country_slot": 2,
			"country_name": "奥斯曼帝国",
			"reason": "需先研发「外交使节」",
		},
	})
	await process_frame
	_expect("locked diplomacy keeps button visible, disabled, with reason tooltip",
		btn.visible and btn.disabled and btn.tooltip_text.contains("外交使节"))
	btn.pressed.emit()
	_expect("locked DiplomacyButton does not emit signal", emitted.size() == 1)

	# 3. 切换为本国领土：按钮隐藏，副标题行仍正常显示。
	panel.set_model_for_selection(_cell_model(43, "大秦 · 本国领土", {
		"visible": false, "available": false,
	}))
	await process_frame
	_expect("player-owned cell hides DiplomacyButton while keeping SubtitleRow",
		not btn.visible and sub_row.visible and panel._subtitle_label.visible)

	# 4. 切换为无主地：开拓按钮可见，外交按钮隐藏。
	panel.set_model_for_selection(_cell_model(44, "无主之地", {
		"visible": false, "available": false,
	}, true))
	await process_frame
	_expect("unowned cell shows ColonizationButton and hides DiplomacyButton",
		panel._colonization_button.visible and not btn.visible)

	root.queue_free()
	await process_frame


func _test_diplomacy_focus_country_async_and_mobile() -> void:
	var root := Control.new()
	root.size = Vector2(640.0, 960.0)
	root.theme = load(THEME_PATH) as Theme
	get_root().add_child(root)

	var ws := (load(DIPLOMACY_SCENE) as PackedScene).instantiate() as DiplomacyWorkspace
	root.add_child(ws)
	ws.size = Vector2(640.0, 960.0)
	await process_frame

	# 先模拟 open_country_section 的异步 loading 态，再调用 focus_country。
	ws.set_model({"available": false, "loading": true, "reason": "载入中…"})
	ws.focus_country(DiplomacyFixture.NEIGHBOUR_HANDLE, DiplomacyFixture.NEIGHBOUR_SLOT)
	_expect("focus_country preserves target while loading",
		ws.current_chapter() == "countries"
		and ws.selected_country() == DiplomacyFixture.NEIGHBOUR_HANDLE)

	# 紧接着在 <200ms 内送入真实模型，应立刻刷新（不被节流卡住）并选中目标国家。
	var fake_model: Dictionary = DiplomacyFixture.fixture_model()
	ws.refresh_model(fake_model)
	await process_frame
	_expect("refresh_model after loading immediately selects focused country",
		ws.current_chapter() == "countries"
		and ws.selected_country() == DiplomacyFixture.NEIGHBOUR_HANDLE)
	_expect("narrow viewport auto-drills into focused country sheet",
		ws.has_mobile_subview())

	root.queue_free()
	await process_frame
