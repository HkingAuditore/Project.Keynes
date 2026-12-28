extends SceneTree

## Interactive portrait-mode width isolation & overflow regression test.
## Exercises player actions that previously expanded windows symmetrically off-screen
## across fill (720), fit (800), dense (960), narrow (540), and 200%-scaled (360) portrait,
## plus verifies desktop landscape (1280x720) preserves multi-column layouts.

const PLAYER_THEME := preload("res://assets/themes/player_session_theme.tres")
const ViewportProfileScript := preload("res://scripts/ui/viewport_profile.gd")
const AnnualReportTokensScript := preload("res://scripts/ui/components/annual_report/annual_report_tokens.gd")
const CountryPanelScene := preload("res://scenes/ui/country_panel.tscn")
const GoodChainDialogScene := preload("res://scenes/ui/good_production_chain_dialog.tscn")
const TaxPaintBarScript := preload("res://scripts/ui/components/tax_paint_bar.gd")
const TaxPaintRoutes := preload("res://scripts/ui/game_ui/tax_paint_routes.gd")
const DistrictPlanningBarScript := preload("res://scripts/ui/game_ui/district_planning_bar.gd")
const DistrictBoundaryBarScript := preload("res://scripts/ui/game_ui/district_boundary_bar.gd")
const EraRewardDialogScene := preload("res://scenes/ui/era_reward_dialog.tscn")
const FamilyFoundingDialogScene := preload("res://scenes/ui/family/family_founding_dialog.tscn")
const FamilyRegistryScene := preload("res://scenes/ui/family_registry.tscn")
const NarrativeEventDialogScript := preload("res://scripts/ui/components/narrative_event_dialog.gd")
const ObjectDetailDialogScene := preload("res://scenes/ui/object_detail_dialog.tscn")
const ObjectTaxLaneScene := preload("res://scenes/ui/object_tax_lane.tscn")
const SettlementRenameScene := preload("res://scenes/ui/settlement_rename.tscn")
const InspectorDistrictCardScene := preload("res://scenes/ui/inspector_district_card.tscn")
const MilitaryDossierScene := preload("res://scenes/ui/military_dossier.tscn")
const MilitaryFixture := preload("res://tests/military/military_ui_fixture.gd")
const PlayerTopBarScene := preload("res://scenes/ui/player_top_bar.tscn")
const TouchNumberPadScene := preload("res://scenes/ui/touch_number_pad.tscn")
const TouchTaxSheetScene := preload("res://scenes/ui/touch_tax_sheet.tscn")

var _checks := 0
var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _expect(label: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("  [PASS] %s" % label)
		return
	var msg := "%s%s" % [label, (" (%s)" % detail if not detail.is_empty() else "")]
	_failures.append(msg)
	push_error("  [FAIL] %s" % msg)


func _inside_width(ctrl: Control, host_w: float, tol: float = 2.0) -> bool:
	if ctrl == null or not ctrl.is_visible_in_tree():
		return true
	var rect := ctrl.get_global_rect()
	return rect.position.x >= -tol and rect.end.x <= host_w + tol


func _rect_info(ctrl: Control) -> String:
	if ctrl == null:
		return "null"
	var r := ctrl.get_global_rect()
	return "x=[%.1f..%.1f] w=%.1f" % [r.position.x, r.end.x, r.size.x]


func _mount_host(sz: Vector2) -> Control:
	root.size = Vector2i(int(sz.x), int(sz.y))
	var host := Control.new()
	host.name = "UIRoot"
	host.theme = PLAYER_THEME
	host.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	host.position = Vector2.ZERO
	host.size = sz
	root.add_child(host)
	return host


func _settle(frames: int = 3) -> void:
	for _i in range(frames):
		await process_frame


func _run() -> void:
	await _test_country_panel_interactive()
	await _test_good_production_chain_breadcrumbs()
	await _test_tax_paint_and_district_bars()
	await _test_era_reward_and_family_founding()
	await _test_family_registry_portrait()
	await _test_narrative_and_inspector_overflows()
	await _test_player_top_bar_portrait()
	await _test_touch_popups_and_annual_report()
	print("portrait_width_overflow_test: %d checks, %d failures" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _test_country_panel_interactive() -> void:
	for vp in [Vector2(540, 960), Vector2(720, 1600), Vector2(800, 1600), Vector2(960, 1600)]:
		var host := _mount_host(vp)
		var panel := CountryPanelScene.instantiate() as CountryPanel
		host.add_child(panel)
		panel.visible = true
		panel.show_section("economy", {"country_name": "测试大帝国", "current_day": 120})
		await _settle(4)

		var dialog := panel.get_node("Center/Dialog") as Control
		var initial_w := dialog.get_global_rect().size.x
		var tag := "%dx%d" % [int(vp.x), int(vp.y)]

		_expect("CountryPanel(%s) compact enabled in portrait" % tag, panel._compact)
		_expect("CountryPanel(%s) initial Dialog fits viewport" % tag,
			_inside_width(dialog, vp.x), _rect_info(dialog))

		# Screenshot exact repro: EconomyDossier -> tax chapter -> select custom-tax district
		var dossier := panel.get_node("%EconomyDossier") as EconomyDossier
		var top_bar := dossier.get_node("TopBar") as BoxContainer
		var scope_opt := dossier.get_node("%ScopeOption") as OptionButton
		var badge := dossier.get_node("%ScopeTaxBadge") as Label
		var reset_tax := dossier.get_node("%ScopeTaxReset") as Button
		var reset_scope := dossier.get_node("%ScopeReset") as Button
		var back_pol := dossier.get_node("%ScopeBackPolitics") as Button
		scope_opt.clear()
		scope_opt.add_item("全国")
		scope_opt.add_item("首都直辖区 · 特化（超长自定义行政区名称）")
		scope_opt.select(1)
		badge.text = "特化税制 · 12 项覆写"
		badge.visible = true
		reset_tax.visible = true
		reset_scope.visible = true
		back_pol.visible = true
		dossier._sync_scope_box_layout()
		await _settle(3)

		_expect("EconomyDossier(%s) TopBar stacks vertically" % tag, top_bar.vertical)
		_expect("EconomyDossier(%s) custom district does not widen CountryPanel" % tag,
			_inside_width(dialog, vp.x) and absf(dialog.get_global_rect().size.x - initial_w) <= 2.0,
			"before=%.1f after=%s" % [initial_w, _rect_info(dialog)])

		# TechnologyWorkspace: switch to MODE_FOCUS (科技树)
		panel.show_section("technology", {"country_name": "测试大帝国", "current_day": 120})
		await _settle(3)
		var tech := panel.get_node("%TechnologyWorkspace")
		var endow_btn := tech.get_node("Root/Toolbar/Row/EndowmentFilter") as Control
		tech._set_mode(1) # MODE_FOCUS
		await _settle(3)
		_expect("TechnologyWorkspace(%s) hides EndowmentFilter in MODE_FOCUS" % tag,
			not endow_btn.visible)
		_expect("TechnologyWorkspace(%s) MODE_FOCUS keeps Dialog & rails inside viewport" % tag,
			_inside_width(dialog, vp.x) and _inside_width(tech.get_node("Root") as Control, vp.x),
			"dialog=%s root=%s" % [_rect_info(dialog), _rect_info(tech.get_node("Root") as Control)])

		# Politics -> AdminDistrictsWorkspace: 20-char name + coarse drawer + rename row
		panel.show_section("politics", {"country_name": "测试大帝国", "current_day": 120})
		await _settle(3)
		var districts := panel.get_node("Center/Dialog/Main/PageSurface/PageArea/SectionHost/PoliticsWorkspace/Root/Pages/Districts")
		districts.visible = true
		(districts.get_node("%DetailTitle") as Label).text = "神圣帝国皇都直辖特设自由贸易与行政核心区"
		(districts.get_node("%InlineRenameRow") as Control).visible = true
		(districts.get_node("%CoarseTaxDrawer") as Control).visible = true
		(districts.get_node("%BaselineHint") as Label).text = "全国默认税率 12.50% · 本区特化覆写 8 项"
		districts._apply_layout_mode()
		await _settle(3)
		_expect("AdminDistricts(%s) stacks MainSplit vertically" % tag,
			(districts.get_node("%MainSplit") as BoxContainer).vertical)
		_expect("AdminDistricts(%s) long name + coarse drawer stays inside viewport" % tag,
			_inside_width(dialog, vp.x), _rect_info(dialog))

		# Military: every page keeps to the portrait width with real content.
		panel.show_section("military", MilitaryFixture.model(MilitaryFixture.Session.new()))
		var mil := panel.get_node("%MilitaryWorkspace")
		for chapter in mil.chapter_ids():
			mil.select_chapter(chapter)
			await _settle(3)
			_expect("Military %s(%s) fits" % [chapter, tag],
				mil._pages[chapter].get_combined_minimum_size().x <= mil.size.x + 1.0,
				"%s > %s" % [mil._pages[chapter].get_combined_minimum_size(), mil.size])
		_expect("Military tiers(%s) use at most two columns" % tag, mil._readiness._tiers.columns <= 2)
		_expect("MilitaryWorkspace(%s) stays inside viewport" % tag,
			_inside_width(dialog, vp.x), _rect_info(dialog))

		# Diplomacy: single-column grids even in dense 960px portrait
		panel.show_section("diplomacy", {"country_name": "测试大帝国", "current_day": 120})
		await _settle(3)
		var dip := panel.get_node("%DiplomacyWorkspace")
		_expect("DiplomacyWorkspace(%s) trade stances fold to 2 columns in portrait" % tag,
			(dip.get_node("%Stances") as GridContainer).columns == 2)
		_expect("DiplomacyWorkspace(%s) stays inside viewport" % tag,
			_inside_width(dialog, vp.x), _rect_info(dialog))

		host.queue_free()
		await _settle(2)

	# Desktop 1280x720 sanity: EconomyDossier TopBar stays horizontal
	var desk := _mount_host(Vector2(1280, 720))
	var dpanel := CountryPanelScene.instantiate() as CountryPanel
	desk.add_child(dpanel)
	dpanel.visible = true
	dpanel.show_section("economy", {"country_name": "桌面测试国", "current_day": 10})
	await _settle(4)
	var ddossier := dpanel.get_node("%EconomyDossier") as EconomyDossier
	_expect("Desktop 1280x720 EconomyDossier TopBar stays horizontal",
		not (ddossier.get_node("TopBar") as BoxContainer).vertical)
	desk.queue_free()
	await _settle(2)


func _test_good_production_chain_breadcrumbs() -> void:
	for vp in [Vector2(540, 960), Vector2(720, 1600)]:
		var host := _mount_host(vp)
		var dlg := GoodChainDialogScene.instantiate() as GoodProductionChainDialog
		host.add_child(dlg)
		dlg.visible = true
		dlg._fit_dialog_size()
		await _settle(2)
		var dialog_box := dlg.get_node("%Dialog") as Control
		var before_w := dialog_box.get_global_rect().size.x
		# Simulate 7 consecutive hops with long names
		dlg._history = [
			"原始铁矿石", "精炼高炉粗铁", "特级军工合金钢",
			"精密蒸汽机械组件", "重型装甲野战火炮", "帝国远征军补给包", "现代工业综合体"
		]
		dlg._rebuild_breadcrumbs()
		await _settle(3)
		var close_btn := dlg.get_node("%CloseButton") as Control
		_expect("GoodChainDialog(%dx%d) 7 breadcrumbs stay inside viewport & do not widen dialog" % [int(vp.x), int(vp.y)],
			_inside_width(dialog_box, vp.x) and _inside_width(close_btn, vp.x)
			and absf(dialog_box.get_global_rect().size.x - before_w) <= 2.0,
			"before=%.1f dialog=%s close=%s" % [before_w, _rect_info(dialog_box), _rect_info(close_btn)])
		host.queue_free()
		await _settle(2)


func _test_tax_paint_and_district_bars() -> void:
	for vp in [Vector2(540, 960), Vector2(720, 1600)]:
		var host := _mount_host(vp)
		var modal_layer := Control.new()
		modal_layer.name = "ModalLayer"
		modal_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		host.add_child(modal_layer)

		var paint_bar := TaxPaintBarScript.new()
		modal_layer.add_child(paint_bar)
		paint_bar.open_with_profile({
			"id": "long_custom",
			"name": "超长特区免税与工业补贴联合税制方案（含十二项覆写）",
			"clear_existing": true,
			"defaults": {"income": {"rate": 500, "mode": 0}},
			"overrides": [],
		})
		TaxPaintRoutes._layout_bar(host, paint_bar)
		await _settle(3)
		_expect("TaxPaintBar(%dx%d) with long profile fits inside viewport" % [int(vp.x), int(vp.y)],
			_inside_width(paint_bar, vp.x), _rect_info(paint_bar))

		var plan_bar := DistrictPlanningBarScript.new()
		modal_layer.add_child(plan_bar)
		plan_bar.show_state({
			"title": "锁定新治所选址 · 首都东北部工业谷地第 128 号核心地块",
			"meta": "预计辐射覆盖 34 格（新增 18 格，改划 16 格），涵盖总人口 14.2 万，国库设立费用 2500",
			"can_confirm": true,
			"locked": true,
			"allow_name": true,
			"confirm_text": "确认设立新治所",
		})
		await _settle(3)
		_expect("DistrictPlanningBar(%dx%d) locked state fits inside viewport" % [int(vp.x), int(vp.y)],
			_inside_width(plan_bar, vp.x), _rect_info(plan_bar))
		var plan_independent := plan_bar.find_child(
			"BtnKeepIndependent", true, false) as Button
		_expect("DistrictPlanningBar(%dx%d) reuses action scene without keep-independent" % [int(vp.x), int(vp.y)],
			plan_independent != null and not plan_independent.visible)

		var bound_bar := DistrictBoundaryBarScript.new()
		modal_layer.add_child(bound_bar)
		bound_bar.show_state({
			"title": "划界 · 首都直辖行政区划 #1（手动调整辖区归属）",
			"meta": "已勾选 14 格 · 改划费用 4,200 · 国库现金 12,800 · 所有地块均与治所连通",
			"can_confirm": true,
			"danger": false,
			"confirm_text": "确认划界(14 格)",
			"independent_mode": true,
		})
		await _settle(3)
		_expect("DistrictBoundaryBar(%dx%d) selected state fits inside viewport" % [int(vp.x), int(vp.y)],
			_inside_width(bound_bar, vp.x), _rect_info(bound_bar))
		var bound_independent := bound_bar.find_child(
			"BtnKeepIndependent", true, false) as Button
		_expect("DistrictBoundaryBar(%dx%d) shows the pressed keep-independent mode" % [int(vp.x), int(vp.y)],
			bound_independent != null and bound_independent.visible
			and bound_independent.button_pressed)

		host.queue_free()
		await _settle(2)


func _test_era_reward_and_family_founding() -> void:
	# EraRewardDialog on 800x1600 (fit portrait) must use 1 column, not 3-col overflow
	var host := _mount_host(Vector2(800, 1600))
	var era_dlg := EraRewardDialogScene.instantiate()
	host.add_child(era_dlg)
	era_dlg.visible = true
	era_dlg._layout_popup()
	await _settle(3)
	var popup := era_dlg.get_node("%Popup") as Control
	var grid := era_dlg.get_node("%CardGrid") as GridContainer
	_expect("EraRewardDialog(800x1600) uses 1 column in portrait", grid.columns == 1, "cols=%d" % grid.columns)
	_expect("EraRewardDialog(800x1600) Popup stays inside viewport",
		_inside_width(popup, 800.0), _rect_info(popup))
	host.queue_free()
	await _settle(2)

	# FamilyFoundingDialog across 540x960 and 800x1600 with details expanded
	var sample_offer := {
		"offer_id": 1, "generation": 1, "cell_index": 12,
		"settlement_name": "帝国首府", "population": 25000, "pending_count": 3,
		"candidates": [
			{
				"family_name": "奥古斯都商业世家", "founders": 420, "owned_buildings": 8,
				"prestige_level": 3, "cash": 45000000,
				"trait_items": [{"name": "重商厚利", "factor_percent": 135, "axis_label": "商贸与资本积累偏好"}],
			},
			{"family_name": "铁砧工匠行会", "founders": 380, "owned_buildings": 5, "prestige_level": 2},
			{"family_name": "金穗农庄联盟", "founders": 510, "owned_buildings": 6, "prestige_level": 1},
		],
	}
	for vp in [Vector2(540, 960), Vector2(800, 1600)]:
		var fhost := _mount_host(vp)
		var fdlg := FamilyFoundingDialogScene.instantiate()
		fhost.add_child(fdlg)
		fdlg.set_safe_area(Rect2(Vector2(8, 8), vp - Vector2(16, 16)))
		fdlg.present_offer(sample_offer)
		await _settle(3)
		fdlg._on_details_requested(0)
		await _settle(3)
		var surface := fdlg.get_node("ArchiveSurface") as Control
		var max_cols := 1 if vp.x < 600.0 else 2
		_expect("FamilyFoundingDialog(%dx%d) columns <= %d" % [int(vp.x), int(vp.y), max_cols],
			fdlg._stage_columns <= max_cols, "cols=%d" % fdlg._stage_columns)
		_expect("FamilyFoundingDialog(%dx%d) with expanded details stays inside viewport" % [int(vp.x), int(vp.y)],
			_inside_width(surface, vp.x), _rect_info(surface))
		fhost.queue_free()
		await _settle(2)


func _test_family_registry_portrait() -> void:
	for vp in [Vector2(540, 960), Vector2(720, 1600)]:
		var host := _mount_host(vp)
		var reg := FamilyRegistryScene.instantiate()
		host.add_child(reg)
		reg.present({
			"ok": true, "country_handle": 1, "day": 30, "read_view_serial": 1,
			"branches": [{
				"stable_id": 101, "cell": 7, "name": "黑铁商社", "prestige": 3,
				"city": "北境冶炼重镇", "dispatchable": 2, "branch_count": 3,
				"names": ["矿业精通"], "descriptions": ["提升所有矿场效率"],
				"trait_names": ["重商", "勤勉"], "effect_keys": ["mining"],
				"build": {"rows": [], "assists": []},
			}],
		}, {}, ([] as Array[String]))
		reg.show_book()
		await _settle(4)
		var reg_w := float(reg.size.x)
		var first_row: Dictionary = reg.controls[0]
		var all_btns_inside := true
		for key in first_row.buttons:
			var btn := first_row.buttons[key] as Control
			var br := btn.get_global_rect()
			if br.position.x < -2.0 or br.end.x > reg_w + 2.0:
				all_btns_inside = false
		_expect("FamilyRegistry(%dx%d) fits viewport and keeps all 4 row action buttons inside popup" % [int(vp.x), int(vp.y)],
			reg_w <= vp.x + 2.0 and all_btns_inside, "reg_w=%.1f vp_w=%.1f" % [reg_w, vp.x])
		reg.hide()
		host.queue_free()
		await _settle(2)


func _test_narrative_and_inspector_overflows() -> void:
	var vp := Vector2(540, 960)
	var host := _mount_host(vp)

	# NarrativeEventDialog with long ineligible reason + error
	var ndlg := NarrativeEventDialogScript.new()
	host.add_child(ndlg)
	ndlg.present_offer({
		"instance_id": 1, "event_id": "test_ev", "title": "行省商路争端与税收改革议案",
		"body": "沿海商会与内地行会就关税减免爆发激烈争执，需要中央裁断。",
		"quote_speaker": "皇家财政委员会首席特派员兼帝国税务总监",
		"quote_text": "若不及时裁决，本季度商路恐将受阻。",
		"options": [{
			"text": "全面减免沿海行省过境税并补贴运力",
			"eligible": false,
			"ineligible_reason": "需要国库现金储备不少于 50,000 金币且已解锁现代海运与关税法规科技",
			"outcomes": [{"outcome_title": "商路繁荣", "effect_summaries": ["贸易量 +15%"]}],
		}],
	})
	ndlg.show_error("提交抉择失败：当前国家状态已变更，请重新核对前置条件并重试。")
	await _settle(3)
	_expect("NarrativeEventDialog(540x960) long ineligible_reason + error stays inside viewport",
		_inside_width(ndlg._main_sheet, vp.x), _rect_info(ndlg._main_sheet))
	ndlg.queue_free()

	# SettlementRename error + InspectorDistrictCard coarse drawer + ObjectTaxLane rejection + MilitaryDossier note
	var box := VBoxContainer.new()
	box.size = Vector2(524, 800)
	host.add_child(box)

	var rename := SettlementRenameScene.instantiate()
	box.add_child(rename)
	(rename.get_node("RenameRow") as Control).visible = true
	var rstatus := rename.get_node("RenameStatus") as Label
	rstatus.text = "改名失败：名称包含非法字符或与现有聚落重名，请重新输入不超过二十字的名称。"
	rstatus.visible = true

	var dcard := InspectorDistrictCardScene.instantiate()
	box.add_child(dcard)
	(dcard.get_node("Body/TaxSection") as Control).visible = true
	(dcard.get_node("Body/TaxSection/CoarseDrawer") as Control).visible = true
	(dcard.get_node("Body/TaxSection/CoarseDrawer/Col/TopRow/KindTitle") as Label).text = "就地粗调：全国及区划交易税"
	(dcard.get_node("Body/TaxSection/CoarseDrawer/Col/TopRow/BaselineLabel") as Label).text = "全国默认 10.0% · 本区特化"

	var tlane := ObjectTaxLaneScene.instantiate()
	box.add_child(tlane)
	(tlane.get_node("Box/Note") as Label).text = "调税命令已被拒绝：单日变动幅度超过允许上限，或当前国库余额不足以支付高额负税补贴。"

	var mdossier := MilitaryDossierScene.instantiate()
	mdossier.custom_minimum_size = Vector2(0, 300)
	box.add_child(mdossier)
	(mdossier.get_node("%Note") as Label).text = "正在向敌方前沿阵地执行长途侦察与补给线警戒任务，预计 6 日后抵达目标区域并建立前哨。"

	await _settle(3)
	_expect("Inspector children(540x960) min widths stay <= 524px",
		rename.get_combined_minimum_size().x <= 524.0
		and dcard.get_combined_minimum_size().x <= 524.0
		and tlane.get_combined_minimum_size().x <= 524.0
		and mdossier.get_node("%Sheet").get_combined_minimum_size().x <= 524.0,
		"rename=%.1f dcard=%.1f tlane=%.1f mdossier=%.1f" % [
			rename.get_combined_minimum_size().x, dcard.get_combined_minimum_size().x,
			tlane.get_combined_minimum_size().x, mdossier.get_node("%Sheet").get_combined_minimum_size().x])

	host.queue_free()
	await _settle(2)


func _test_player_top_bar_portrait() -> void:
	var vp := Vector2(540, 960)
	var host := _mount_host(vp)
	var bar := PlayerTopBarScene.instantiate() as PlayerTopBar
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 0.0
	bar.offset_right = 0.0
	host.add_child(bar)
	bar.set_country_status(1234000.0, true, 856000, true)
	bar.set_country_status_direction(12000.0, true, 0.72)
	bar.set_unrest_status(3)
	bar.set_dispatch_status(1, 2, 0)
	await _settle(4)
	_expect("PlayerTopBar(540x960) all Row 2 widgets stay inside 540px",
		_inside_width(bar, vp.x), _rect_info(bar))
	host.queue_free()
	await _settle(2)


func _test_touch_popups_and_annual_report() -> void:
	var vp := Vector2(360, 780)
	var host := _mount_host(vp)
	var pad := TouchNumberPadScene.instantiate()
	host.add_child(pad)
	pad.open({"title": "超长税率调节标题：首都直辖区特种工业营业税", "value": "12.5", "suffix": "%", "show_modes": true})
	await _settle(3)
	var paper := pad.get_node("Center/Paper") as Control
	_expect("TouchNumberPad(360x780 zoomed portrait) stays inside 360px",
		_inside_width(paper, vp.x), _rect_info(paper))

	var sheet := TouchTaxSheetScene.instantiate()
	host.add_child(sheet)
	sheet.open_for_card("首都直辖区 · 精炼铁交易税", [
		{"kind": "consumption", "label": "交易税", "value_text": "-20", "mode": 0, "hint": "", "can_reset": true},
		{"kind": "import", "label": "进口税", "value_text": "15", "mode": 0, "hint": "", "can_reset": false},
		{"kind": "export", "label": "出口税", "value_text": "10", "mode": 0, "hint": "", "can_reset": false},
	], 0)
	await _settle(3)
	var drawer := sheet.get_node("%Drawer") as Control
	_expect("TouchTaxSheet(360x780 zoomed portrait) stays inside 360px",
		_inside_width(drawer, vp.x), _rect_info(drawer))

	for test_vp in [Vector2(360, 780), Vector2(400, 800), Vector2(540, 960), Vector2(720, 1600), Vector2(960, 1600)]:
		var m := AnnualReportTokensScript.measure(test_vp)
		var p := AnnualReportTokensScript.paper_padding(test_vp)
		var pw := AnnualReportTokensScript.paper_width(test_vp)
		_expect("AnnualReportTokens(%dx%d) measure+2*pad <= paper_width <= vp.x" % [int(test_vp.x), int(test_vp.y)],
			m + 2.0 * p <= pw + 0.5 and pw <= test_vp.x,
			"m=%.1f p=%.1f pw=%.1f" % [m, p, pw])

	host.queue_free()
	await _settle(2)
