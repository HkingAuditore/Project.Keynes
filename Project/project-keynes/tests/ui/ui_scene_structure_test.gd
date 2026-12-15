extends SceneTree

const THEME_PATH := "res://assets/themes/player_ui_theme.tres"
const MENU_THEME_PATH := "res://assets/themes/menu_atlas_theme.tres"
const PLAYER_THEME_PATH := "res://assets/themes/player_session_theme.tres"
const CONTROL_TYPES := ["Control", "PanelContainer", "VBoxContainer", "HBoxContainer",
	"GridContainer", "MarginContainer", "ScrollContainer", "Label", "Button",
	"TextureRect", "ColorRect", "ProgressBar", "LineEdit", "TextEdit",
	"OptionButton", "CheckBox", "CheckButton", "HSlider", "VSlider", "SpinBox",
	"TabContainer", "CenterContainer", "AspectRatioContainer", "RichTextLabel"]
# These screens intentionally materialize bounded, data-shaped rows at runtime.
const SCRIPT_EXCLUSIONS := ["debug_console.gd", "info_panel_controller.gd",
	"perf_mini_hud.gd", "perf_recorder.gd", "tile_data_recorder.gd", "world_setup.gd",
	"ideology_art.gd", "ideology_card.gd", "ideology_point_scroll.gd",
	"ideology_slot_niche.gd"]

# The existing colonization rows and ideology controls retained their constructor
# counts when the workspaces were split. Guard the new paths by type and count.
const RUNTIME_CONTROL_LIMITS := {
	"res://scripts/ui/components/colonization_map_workflow.gd": {"Label": 1},
	"res://scripts/ui/components/colonization_planner_lists.gd": {"Label": 1},
	"res://scripts/ui/components/ideology_collection_card.gd": {
		"Control": 1, "VBoxContainer": 2, "HBoxContainer": 3, "MarginContainer": 2,
		"TextureRect": 1,
	},
	"res://scripts/ui/components/ideology_slot_chrome.gd": {
		"HBoxContainer": 1, "TextureRect": 1, "ColorRect": 1,
	},
	"res://scripts/ui/components/ideology_workspace.gd": {"PanelContainer": 1},
	"res://scripts/ui/components/ideology_workspace_collection.gd": {"Button": 2},
	"res://scripts/ui/components/ideology_workspace_controls.gd": {
		"Control": 1, "VBoxContainer": 2, "HBoxContainer": 1, "Button": 1,
		"ColorRect": 1, "CenterContainer": 1,
	},
	"res://scripts/ui/components/ideology_workspace_layout.gd": {
		"Control": 3, "PanelContainer": 6, "VBoxContainer": 7, "HBoxContainer": 3,
		"MarginContainer": 4, "Button": 2, "TextureRect": 1, "ColorRect": 1,
		"CenterContainer": 1,
	},
	"res://scripts/ui/components/admin_districts_workspace.gd": {
		"HBoxContainer": 3, "Label": 9, "Button": 3,
	},
	"res://scripts/ui/components/dossier/cities_page.gd": {
		"PanelContainer": 1, "VBoxContainer": 2, "HBoxContainer": 2,
		"MarginContainer": 1, "Label": 3, "Button": 4,
	},
	"res://scripts/ui/components/economy_local_tax_view.gd": {
		"PanelContainer": 1, "VBoxContainer": 2, "MarginContainer": 1,
		"Label": 4, "Button": 1,
	},
	"res://scripts/ui/components/inspector_district_card.gd": {
		"PanelContainer": 1, "VBoxContainer": 1, "HBoxContainer": 1,
		"Label": 2, "Button": 3,
	},
}

var _failures := PackedStringArray()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_theme_contract()
	await _check_main_menu()
	await _check_world_setup()
	await _check_player_game()
	_check_component_scenes()
	_check_touch_number_pad()
	await _check_embedded_object_detail_row_values()
	_check_no_runtime_control_new()
	print("ui scene structure: %d failures" % _failures.size())
	quit(0 if _failures.is_empty() else 1)


func _check_touch_number_pad() -> void:
	var pad := preload("res://scenes/ui/touch_number_pad.tscn").instantiate()
	root.add_child(pad)
	var submissions := []
	pad.submitted.connect(func(value: String, mode: int) -> void:
		submissions.append([value, mode]))
	_expect("touch number pad starts hidden", not pad.visible)
	pad.open({"title": "税率", "value": "7"})
	var shortcut := InputEventKey.new()
	shortcut.pressed = true
	shortcut.keycode = KEY_5
	shortcut.shift_pressed = true
	shortcut.unicode = KEY_PERCENT
	root.push_input(shortcut)
	_expect("percent shortcut is inactive while the mode row is hidden",
		pad.get_node("%Value").text == "7" and int(pad.get("_mode")) == 0)
	pad.get_node("%Step2").pressed.emit()
	pad.get_node("%Confirm").pressed.emit()
	_expect("touch number pad applies the step and submits the value",
		submissions == [["8", 0]] and not pad.is_open())
	pad.open({"title": "定额", "value": "12", "mode": 1})
	var percent: Button = pad.get_node("%Percent")
	var absolute: Button = pad.get_node("%Absolute")
	_expect("both tax modes are reachable by keyboard",
		percent.focus_mode == Control.FOCUS_ALL and absolute.focus_mode == Control.FOCUS_ALL
		and pad.find_next_valid_focus() == percent and percent.find_next_valid_focus() == absolute)
	_expect("only the absolute mode is highlighted",
		absolute.theme_type_variation == &"PKPrimaryButton" and percent.theme_type_variation == &"PKIconButton")
	percent.pressed.emit()
	_expect("only the percent mode is highlighted after switching",
		percent.theme_type_variation == &"PKPrimaryButton" and absolute.theme_type_variation == &"PKIconButton")
	root.push_input(shortcut)
	_expect("the percent key selects the other mode without submitting",
		absolute.theme_type_variation == &"PKPrimaryButton"
		and pad.get_node("%Value").text == "0" and submissions == [["8", 0]])
	root.push_input(shortcut)
	_expect("the same key returns to the percent mode",
		percent.theme_type_variation == &"PKPrimaryButton")
	_expect("reopened touch number pad displays the current field title",
		pad.get_node("%Title").text == "定额")
	pad.get_node("%Cancel").pressed.emit()
	_expect("touch number pad cancel leaves the last submission intact",
		submissions == [["8", 0]] and not pad.is_open())
	pad.free()


func _check_theme_contract() -> void:
	var theme := load(THEME_PATH) as Theme
	_expect("shared player theme loads", theme != null)
	if theme == null:
		return
	for variation in ["PKPanel", "PKInsetPanel", "PKDialog", "PKHUDPanel",
			"PKPrimaryButton", "PKIconButton", "PKTabButton", "PKMetricCard",
			"PKTitle", "PKSectionTitle", "PKMutedLabel"]:
		_expect("theme defines %s" % variation,
			not String(theme.get_type_variation_base(variation)).is_empty())
	for control_type in ["OptionButton", "CheckBox"]:
		for state in ["normal", "hover", "pressed", "disabled", "focus"]:
			_expect("theme styles %s %s" % [control_type, state],
				theme.has_stylebox(state, control_type))
	for state in ["slider", "grabber_area", "grabber_area_highlight"]:
		_expect("theme styles HSlider %s" % state,
			theme.has_stylebox(state, "HSlider"))
	for state in ["scroll", "scroll_focus", "grabber", "grabber_highlight",
			"grabber_pressed"]:
		_expect("theme styles VScrollBar %s" % state,
			theme.has_stylebox(state, "VScrollBar"))
	var session_theme := load(PLAYER_THEME_PATH) as Theme
	_expect("formal session theme loads", session_theme != null)
	if session_theme == null:
		return
	for variation in ["PKArchivePanel", "PKArchiveBand", "PKArchiveWorkbench",
			"PKArchivePage", "PKArchiveNavButton", "PKArchiveNavLabel",
			"PKPaperCard", "PKEraRewardCard", "PKEraRewardButton",
			"PKEraRewardStatus", "PKHUDPanel", "PKHUDButton", "PKHUDTab",
			"PKHUDLabel", "PKChapterTab", "PKCountryShell", "PKCountryRail",
			"PKCountryPage", "PKCountryHeader", "PKCountryNavButton",
			"PKWorkspaceStatus", "PKWorkspaceToolbar", "PKWorkspaceCanvas",
			"PKWorkspaceRail", "PKWorkspaceRailRight", "PKIdeologyStage",
			"PKEconomyLedger", "PKMenuChapterButton", "PKSealPrimaryButton",
			"PKPresetCardButton"]:
		_expect("formal session theme defines %s" % variation,
			not String(session_theme.get_type_variation_base(variation)).is_empty())
	_expect("archive ornament is scoped to the outer shell",
		session_theme.get_stylebox("panel", "PKArchivePanel") is StyleBoxTexture)
	_expect("ordinary paper cards use a quiet flat surface",
		session_theme.get_stylebox("panel", "PKPaperCard") is StyleBoxFlat)
	var archive_band := session_theme.get_stylebox(
		"panel", "PKArchiveBand") as StyleBoxFlat
	_expect("archive bands use one ruled edge instead of a boxed frame",
		archive_band != null and archive_band.border_width_bottom == 1
		and archive_band.border_width_top == 0)
	_expect("archive pages are unframed layout surfaces",
		session_theme.get_stylebox("panel", "PKArchivePage") is StyleBoxEmpty)
	_expect("archive navigation uses the dossier bitmap language",
		session_theme.get_stylebox("normal", "PKArchiveNavButton") is StyleBoxTexture
		and session_theme.get_stylebox("pressed", "PKArchiveNavButton") is StyleBoxTexture)
	var country_page := session_theme.get_stylebox(
		"panel", "PKCountryPage") as StyleBoxTexture
	_expect("country pages use quiet paper without nested outer projection",
		country_page != null and country_page.texture != null
		and country_page.texture.resource_path.ends_with("archive_material_v1/archive_page_v1.tres")
		and country_page.content_margin_left >= 24.0
		and is_zero_approx(country_page.expand_margin_bottom))
	var country_rail := session_theme.get_stylebox("panel", "PKCountryRail") as StyleBoxTexture
	_expect("country rail is a tiled leather spine",
		country_rail != null and country_rail.axis_stretch_vertical
		== StyleBoxTexture.AXIS_STRETCH_MODE_TILE)
	var country_nav := session_theme.get_stylebox(
		"normal", "PKCountryNavButton") as StyleBoxTexture
	_expect("country navigation uses pre-scaled ribbon tabs instead of stretching family bitmaps",
		country_nav != null and country_nav.texture != null
		and country_nav.texture.get_height() <= 96)
	var hud_button := session_theme.get_stylebox("normal", "PKHUDButton") as StyleBoxTexture
	var hud_pressed := session_theme.get_stylebox("pressed", "PKHUDButton") as StyleBoxTexture
	_expect("HUD buttons use a compact material distinct from the archive frame",
		hud_button != null and hud_button.texture != null
		and hud_button.texture.get_width() <= 128
		and hud_button.texture != session_theme.get_stylebox("panel", "PKArchivePanel").texture)
	_expect("pressed material is distinct and preserves content geometry",
		hud_pressed != null and hud_pressed.texture != hud_button.texture
		and hud_pressed.get_content_margin(SIDE_LEFT) == hud_button.get_content_margin(SIDE_LEFT)
		and hud_pressed.get_content_margin(SIDE_BOTTOM) == hud_button.get_content_margin(SIDE_BOTTOM))
	for variation in ["PKArchivePanel", "PKHUDInset"]:
		var shell := session_theme.get_stylebox("panel", variation) as StyleBoxTexture
		_expect("%s projection does not consume content space" % variation,
			shell != null and shell.expand_margin_left > 0.0
			and shell.expand_margin_bottom > shell.expand_margin_top)

	var hud_panel := session_theme.get_stylebox("panel", "PKHUDPanel") as StyleBoxTexture
	_expect("HUD paper stays within its layout box with usable padding",
		hud_panel != null and is_zero_approx(hud_panel.expand_margin_left)
		and is_zero_approx(hud_panel.expand_margin_bottom)
		and hud_panel.content_margin_left >= 8.0 and hud_panel.content_margin_top >= 5.0)


func _check_main_menu() -> void:
	var scene := (load("res://scenes/main_menu.tscn") as PackedScene).instantiate()
	_expect("main menu inherits its atlas theme", _uses_theme(scene, MENU_THEME_PATH))
	_expect("main menu has papercut atlas backdrop", scene.has_node("Backdrop"))
	_expect("main menu has static page stack", scene.has_node("PageMargin/PageStack"))
	for page_name in ["HomePage", "NewGamePage", "LoadGamePage", "SettingsPage"]:
		_expect("main menu has %s" % page_name,
			scene.has_node("PageMargin/PageStack/%s" % page_name))
	_expect("main menu has map source option", scene.has_node("%MapSourceOption"))
	_expect("main menu has pkmap browse button", scene.has_node("%BrowsePkmapButton"))
	_expect("main menu has pkmap dialog", scene.has_node("%PkmapDialog"))
	_expect("main menu has papercut map preview", scene.has_node("%MapPreview"))
	_expect("main menu has land layout cards row", scene.has_node("%LayoutCardsRow"))
	root.add_child(scene)
	await process_frame
	_expect("main menu keeps four static pages",
		scene.get_tree().get_nodes_in_group("main_menu_pages").size() == 4)
	scene.queue_free()
	await process_frame


func _check_world_setup() -> void:
	var scene := (load("res://scenes/world_setup.tscn") as PackedScene).instantiate()
	_expect("world setup inherits shared theme", _uses_shared_theme(scene))
	_expect("world setup has static header", scene.has_node("Margin/Root/Header"))
	_expect("world setup has static responsive body",
		scene.has_node("Margin/Root/ResponsiveBody"))
	root.add_child(scene)
	await process_frame
	_expect("world setup creates reusable field rows",
		scene.get_tree().get_nodes_in_group("world_setup_field_rows").size() > 10)
	scene.queue_free()
	await process_frame


func _check_player_game() -> void:
	var scene := (load("res://scenes/player_game.tscn") as PackedScene).instantiate()
	var ui_root := scene.get_node("UI/UIRoot") as Control
	_expect("player UI root inherits the formal session theme",
		_uses_theme(ui_root, PLAYER_THEME_PATH))
	for layer in ["HUDLayer", "PanelLayer", "ModalLayer", "DebugLayer"]:
		_expect("player UI has %s" % layer, ui_root.has_node(layer))
	var debug_layer := ui_root.get_node_or_null("DebugLayer") as Control
	_expect("player debug layer keeps the legacy theme boundary",
		_uses_theme(debug_layer, THEME_PATH))
	var fixed_paths := [
		"HUDLayer/PlayerTopBar", "HUDLayer/PerfMiniHUD",
		"HUDLayer/MapOverlayToolbar", "HUDLayer/CountryActionBar",
		"HUDLayer/MapOverlayLegend", "PanelLayer/RightPanel",
		"PanelLayer/CountryPanel",
		"PanelLayer/RightPanel/Margin/Split/DetailShell/ObjectDetail",
		"PanelLayer/RightPanel/Margin/Split/DetailShell/FamilyWorkspace",
		"PanelLayer/RightPanel/Margin/Split/DetailShell/BuildingWorkspace",
		"ModalLayer/WorldLoadingOverlay",
		"ModalLayer/MilitaryPeaceWindow",
		"ModalLayer/PauseMenu"]
	for path in fixed_paths:
		_expect("player UI has static %s" % path, ui_root.has_node(path))
	_expect("modal layer renders above panel layer",
		ui_root.get_node("ModalLayer").get_index() > ui_root.get_node("PanelLayer").get_index())
	# 时代纸徽只是 HUD 装饰：与日期栏同级，画在顶栏之上、任何面板之下。
	# 它曾经独占一个高层，结果打开国家卷宗时压暗遮罩盖不住它，徽记浮在整个 UI 之上。
	var hud_layer := ui_root.get_node("HUDLayer") as Control
	var era_badge := ui_root.get_node_or_null("HUDLayer/EraIndicator") as Control
	var top_bar := ui_root.get_node_or_null("HUDLayer/PlayerTopBar") as Control
	_expect("player UI keeps the era badge inside the HUD layer",
		era_badge != null and top_bar != null)
	if era_badge != null and top_bar != null:
		_expect("era badge draws above the date bar but stays in its HUD layer",
			era_badge.get_index() > top_bar.get_index() and era_badge.get_parent() == hud_layer)
	for layer in ["PanelLayer", "ModalLayer", "DebugLayer"]:
		var cover := ui_root.get_node_or_null(layer) as Control
		_expect("%s can cover the era badge" % layer,
			cover != null and cover.get_index() > hud_layer.get_index())
	# 纸笺与晋升光带仍要压在面板层之上、模态层之下（晋升通常发生在科技卷宗里）。
	var era_layer := ui_root.get_node_or_null("EraOverlayLayer") as Control
	_expect("player UI has EraOverlayLayer carrying the era paper and its flight",
		era_layer != null and era_layer.has_node("EraTransitionFlight"))
	if era_layer != null:
		_expect("era overlay renders above panels but below modals",
			era_layer.get_index() > ui_root.get_node("PanelLayer").get_index() \
				and era_layer.get_index() < ui_root.get_node("ModalLayer").get_index())
	root.add_child(scene)
	await process_frame
	_expect("player UI keeps one fixed UIRoot", scene.get_node("UI").get_child_count() == 1)
	var board := ui_root.get_node_or_null("PanelLayer/CellBoard") as CellBoard
	_expect("the tile board starts hidden in the player panel layer", board != null and not board.visible)
	# 议和窗口：UI 管理器必须真的绑定到场景里那个实例，否则入口会静默失效。
	var ui_manager := scene.get_node_or_null("UI")
	_expect("player UI manager exposes the peace window API",
		ui_manager != null and ui_manager.has_method("open_military_peace")
		and ui_manager.has_method("handle_peace_map_cell"))
	_expect("peace window starts closed (binding reached the scene instance)",
		ui_manager != null and ui_manager.has_method("is_peace_window_open")
		and not bool(ui_manager.call("is_peace_window_open")))
	var peace_window := scene.get_node_or_null("UI/UIRoot/ModalLayer/MilitaryPeaceWindow")
	_expect("the peace window sits in the modal layer, above the panels",
		peace_window != null and peace_window.get_parent() == ui_root.get_node("ModalLayer")
		and ui_root.get_node("ModalLayer").get_index()
			> ui_root.get_node("PanelLayer").get_index())
	scene.queue_free()
	await process_frame


func _check_component_scenes() -> void:
	var expectations := {
		"res://scenes/ui/inspector_panel.tscn": "Margin/Split/InspectorRoot/ContentShell/ContentMargin/Scroll/ContentBox",
		"res://scenes/ui/country_panel.tscn": "Center/Dialog/Main/PageSurface/PageArea/SectionHost/EconomyDossier",
		"res://scenes/ui/military_workspace.tscn": "Root/PageViewport/PageColumn/PageStack/WarPage/WarGrid/FrontCard/FrontColumn/FrontList",
		"res://scenes/ui/diplomacy_workspace.tscn": "Root/PageViewport/PageColumn/PageStack/WarsPage/WarsGrid/WarSheetCard/WarSheetColumn/ScoreList",
		"res://scenes/ui/military_war_card.tscn": "Box/Parts",
		"res://scenes/ui/military_peace_card.tscn": "Box/Footer/Action",
		"res://scenes/ui/military_peace_window.tscn": "Frame/Box/Scroll/Body/TermsNote/TermsBox/CedeScroll/CedingList",
		"res://scenes/ui/economy_dossier.tscn": "FinanceHost/EconomyWorkspace",
		"res://scenes/ui/economy_workspace.tscn": "Viewport/Column/Ledger/LedgerColumn/Scroll/Flow",
		"res://scenes/ui/technology_workspace.tscn": "Root/Main/DetailHost/Body/Detail",
		"res://scenes/ui/technology_overview_view.tscn": "",
		"res://scenes/ui/object_detail_dialog.tscn": "Center/Dialog/Body/Scroll/Content",
		"res://scenes/ui/building_workspace.tscn": "Margin/Body/ListArea/Scroll/Groups/Rows",
		"res://scenes/ui/building_option_row.tscn": "Row/MetaLine/Meta",
		"res://scenes/ui/object_good_dossier.tscn": "OperationsPage/OrdersCard/Box/TradeOrdersTable",
		"res://scenes/ui/family_workspace.tscn": "SafeMargin/Main/PageArea/PageViewport/PageScroll/PageHost",
		"res://scenes/ui/archival_surface.tscn": "Frame/Margin/Column/Body",
		"res://scenes/ui/era_reward_dialog.tscn": "Popup/Rewards/Margin/Column/CardsScroll/CardGrid",
		"res://scenes/ui/era_reward_choice.tscn": "Margin/Row/Choose",
		"res://scenes/ui/world_loading_overlay.tscn": "Center/Card/Content/Progress",
		"res://scenes/ui/map_overlay_toolbar.tscn": "SecondaryPanel/Margin/Root/ResourceScroll/SecondaryBox",
		"res://scenes/ui/map_overlay_legend.tscn": "Margin/Root/Vector/Wheel",
		"res://scenes/ui/pause_menu.tscn": "Center/Frame/Panel/Rows",
		"res://scenes/ui/papercut_map_preview.tscn": "Margin/Column/CanvasFrame/MapCanvas",
		"res://scenes/ui/land_layout_card.tscn": "Margin/VBox/Emblem",
	}
	for scene_path in expectations:
		var packed := load(scene_path) as PackedScene
		var scene := packed.instantiate()
		var required_path := String(expectations[scene_path])
		_expect("%s has complete fixed tree" % scene_path,
			required_path.is_empty() or scene.has_node(required_path))
		if scene_path.ends_with("country_panel.tscn"):
			_expect("country shell has seam hinges", scene.has_node("Center/Dialog/Hinges/HingeMiddle"))
			_expect("country shell mounts the diplomacy workspace",
				scene.has_node("Center/Dialog/Main/PageSurface/PageArea/SectionHost/DiplomacyWorkspace"))
			# 定位到地块 must not close the shell any more, which only works if
			# the shell can stop being full-bleed. These checks pin the dock's
			# geometry rule rather than a rendered frame: a layout that can only
			# be judged by eye is one that drifts back to full-bleed unnoticed.
			for width in [1280.0, 1920.0]:
				var left: float = scene.docked_offset_left(width)
				var map_share: float = left / width
				_expect("docked shell leaves the map ~%.0f%% of a %d-wide window (got %.3f)"
						% [(1.0 - scene.DOCK_MAP_SHARE) * 100.0, int(width), map_share],
					map_share >= scene.DOCK_MAP_SHARE - 0.02)
			_expect("docked offset never collapses to the margin floor",
				scene.docked_offset_left(100.0) >= 16.0)
			_expect("the shell starts undocked",
				not bool(scene.layout_diagnostics().get("docked", true)))
			scene.set_docked(true)
			_expect("set_docked flips the reported state",
				bool(scene.layout_diagnostics().get("docked", false)))
			scene.set_docked(false)
			_expect("set_docked(false) restores the full-bleed shell",
				not bool(scene.layout_diagnostics().get("docked", true)))
		if scene_path.ends_with("economy_dossier.tscn"):
			for page_name in ["OverviewPage", "StrataPage", "IndustryPage", "MarketPage",
					"CitiesPage"]:
				_expect("economy dossier has %s" % page_name,
					scene.has_node("PageViewport/PageColumn/PageStack/%s" % page_name))
			# 合并章：投资风向折进产业页、贸易折进市场页，不再各自占一个章节节点。
			_expect("investment section is folded into the industry chapter",
				scene.has_node("PageViewport/PageColumn/PageStack/IndustryPage/InvestmentSection"))
			_expect("trade section is folded into the market chapter",
				scene.has_node("PageViewport/PageColumn/PageStack/MarketPage/TradeSection"))
			var page_stack := scene.get_node("PageViewport/PageColumn/PageStack")
			_expect("economy dossier keeps five chapter pages",
				page_stack.get_child_count() == 5)
			_expect("economy dossier KPI strip scrolls with the chapter",
				scene.has_node("PageViewport/PageColumn/KpiStrip/KpiRow/Kpi4"))
			_expect("economy dossier carries the annual GDP band",
				scene.has_node("PageViewport/PageColumn/GdpBand/GdpCanvas"))
			# 横幅是页头第一块：排在 KPI 条之前，打开卷宗第一眼就看得到。
			var page_column := scene.get_node("PageViewport/PageColumn")
			_expect("annual GDP band precedes the KPI strip",
				page_column.get_node("GdpBand").get_index()
					< page_column.get_node("KpiStrip").get_index())
		if scene_path.ends_with("economy_workspace.tscn"):
			_expect("economy workspace has tax sub-tabs", scene.has_node("Viewport/Column/TaxTabs"))
			_expect("economy workspace has treasury insights", scene.has_node("Viewport/Column/Insights"))
		if scene_path.ends_with("era_reward_dialog.tscn"):
			_expect("era reward dialog has three stable choices",
				scene.has_node("Popup/Rewards/Margin/Column/CardsScroll/CardGrid/Card0")
				and scene.has_node("Popup/Rewards/Margin/Column/CardsScroll/CardGrid/Card1")
				and scene.has_node("Popup/Rewards/Margin/Column/CardsScroll/CardGrid/Card2"))
			_expect("era reward dialog keeps a bottom status line",
				scene.has_node("Popup/Rewards/Margin/Column/Status"))
		scene.free()


func _check_embedded_object_detail_row_values() -> void:
	var cases := [
		{
			"kind": "cohort",
			"name": "商人",
			"needles": PackedStringArray(["32 人", "61.8%", "+0.12/人"]),
			"row": {
				"population": "32 人",
				"cohort_identity": "本地人口",
				"wealth": "1.2",
				"satisfaction": "61.8%",
				"living_standard": "温饱",
				"worst_dimension": "税负",
				"income": "+0.12",
				"expense": "−0.08",
				"net": "+0.04",
				"satisfaction_rows": [
					{"name": "温饱", "value": "61.8%", "visible": true},
				],
				"income_rows": [
					{"name": "居民销售", "value": "+0.12/人", "visible": true},
				],
				"expense_rows": [
					{"name": "生活消费", "value": "−0.08/人", "visible": true},
				],
				"demand_rows": [
					{"name": "野味", "value": "0.123 单位/人/日", "visible": true},
				],
			},
		},
		{
			"kind": "building",
			"name": "采集营地",
			"needles": PackedStringArray(["2 栋", "+0.40"]),
			"row": {
				"count": "2 栋",
				"status": "运转",
				"profit": "+0.40",
				"job_rows": [
					{"name": "业主岗位", "value": "2 / 2", "visible": true},
				],
			},
		},
		{
			"kind": "family",
			"name": "长安李氏",
			"needles": PackedStringArray(["12 人", "3.50"]),
			"row": {
				"population": "12 人",
				"notable_people": 1,
				"owned_buildings": "1",
				"cash_claim": "3.50",
				"productive_asset_value": "1.00",
				"net_worth": "4.50",
				"founded_day": 1,
				"decline_reviews": 0,
				"prestige_level": 1,
				"prestige_score": "4.2%",
			},
		},
		{
			"kind": "good",
			"name": "原木",
			"needles": PackedStringArray(["120 单位", "0.80"]),
			"row": {
				"stock_plain": "120 单位",
				"price": "0.80",
				"delta": "+2",
			},
		},
		{
			"kind": "resource",
			"name": "木材",
			"needles": PackedStringArray(["0.42", "可开采"]),
			"row": {
				"value": "0.42",
				"density": "中",
				"delta": "+0.01",
				"extractable": true,
			},
		},
	]
	for case_value in cases:
		var case: Dictionary = case_value
		var host := Control.new()
		host.clip_contents = true
		host.custom_minimum_size = Vector2(320, 720)
		host.size = Vector2(320, 720)
		root.add_child(host)
		var dialog := (load("res://scenes/ui/object_detail_dialog.tscn") as PackedScene).instantiate() as ObjectDetailDialog
		host.add_child(dialog)
		dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		dialog.set_embedded(true)
		dialog.show_details({
			"kind": String(case.kind),
			"name": String(case.name),
			"icon": "resource",
			"row": case.row,
		})
		await process_frame
		await process_frame
		await process_frame
		var host_rect := host.get_global_rect()
		var needles: PackedStringArray = case.needles
		for needle in needles:
			var label := _find_value_label(dialog, needle)
			_expect("%s detail shows %s" % [String(case.kind), needle], label != null)
			if label == null:
				continue
			_expect("%s value %s has layout size" % [String(case.kind), needle],
				label.size.x >= 8.0 and label.size.y >= 8.0)
			_expect("%s value %s stays inside the embedded column" % [
				String(case.kind), needle],
				host_rect.grow(1.0).encloses(label.get_global_rect()))
		host.queue_free()
		await process_frame


func _find_value_label(node: Node, needle: String) -> Control:
	if node is Label and String(node.name) == "Value" \
			and (node as Label).visible \
			and String((node as Label).text).find(needle) >= 0:
		return node as Control
	if node is DossierKpiCard and (node as Control).visible:
		var card := node as DossierKpiCard
		if card.value_text().find(needle) >= 0 or card.tooltip_text.find(needle) >= 0:
			return card
	if node is DossierStackedBar and (node as Control).visible:
		var bar := node as DossierStackedBar
		if bar.tooltip_text.find(needle) >= 0 or bar.total_text.find(needle) >= 0:
			return bar
	for child in node.get_children():
		var found := _find_value_label(child, needle)
		if found != null:
			return found
	return null


func _check_no_runtime_control_new() -> void:
	var files := PackedStringArray()
	_collect_scripts("res://scripts/ui", files)
	for path in files:
		if SCRIPT_EXCLUSIONS.has(path.get_file()):
			continue
		var source := FileAccess.get_file_as_string(path)
		var limits: Dictionary = RUNTIME_CONTROL_LIMITS.get(path, {})
		for type_name in CONTROL_TYPES:
			var constructor := RegEx.create_from_string("\\b%s\\s*\\.\\s*new\\s*\\(" % type_name)
			var allowed: int = limits.get(type_name, 0)
			_expect("%s uses at most %d runtime %s constructors" % [path, allowed, type_name],
				constructor.search_all(source).size() <= allowed)


func _collect_scripts(path: String, output: PackedStringArray) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		var child := path.path_join(entry)
		if dir.current_is_dir():
			_collect_scripts(child, output)
		elif entry.ends_with(".gd"):
			output.append(child)
		entry = dir.get_next()
	dir.list_dir_end()


func _uses_shared_theme(control: Control) -> bool:
	return _uses_theme(control, THEME_PATH)


func _uses_theme(control: Control, theme_path: String) -> bool:
	return control != null and control.theme != null \
		and control.theme.resource_path == theme_path


func _expect(label: String, condition: bool) -> void:
	print("  [%s] %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_failures.append(label)
