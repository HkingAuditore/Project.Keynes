extends Control
class_name CountryPanel

const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const CountryMobileShell = preload("res://scripts/ui/components/country_mobile_shell.gd")
const CountryDockRoutesScript = preload("res://scripts/ui/game_ui/country_dock_routes.gd")
const CountryRename = preload("res://scenes/ui/country_rename.tscn")

# Each country affair is a standalone full-bleed screen. The shell owns nothing
# but framing, so no screen inherits another domain's dossier chrome or tabs.
signal close_requested()
signal section_selected(section_id: String)
signal locate_cell_requested(cell: int)
## Same intent as `locate_cell_requested`, but for "these N cells", which is what
## a card with a per-cell selector resolves to. Kept separate because the two
## receivers differ: one selects a hex, the other paints a set.
signal target_cells_requested(cells: PackedInt32Array)
signal dock_requested()
signal undock_requested()
signal spatial_context_changed()
## 议和不再是卷宗里的内联卡：战争页只发「为这场战争开窗口」，条款与地图交割在
## MilitaryPeaceWindow 里。转发一层，和 localization / target_cells 同一个出口。
signal peace_negotiation_requested(war_id: int)
## 军事卷宗里的「档案 / 定位」：部队与战线的详情面板在右侧 InspectorPanel，
## 由 GameUIManager.open_military_dossier(kind, id, cell) 打开。
signal military_dossier_requested(kind: String, id: int, cell: int)
signal tax_paint_requested(profile: Dictionary)
signal district_planning_toggled(active: bool)
signal district_planning_requested(active: bool, moving_district_id: int)
signal district_hover_focus_changed(district_id: int)

const SECTION_DEFINITIONS := [
	{"id": "technology", "label": "科技", "title": "科技研究", "subtitle": "", "icon": &"country.technology", "hud_icon": &"hud.country.technology", "accent": UITokens.CLIMATE, "available": true},
	{"id": "politics", "label": "政务", "title": "国家政务", "subtitle": "体制、理念与行政区划", "icon": &"country.politics", "hud_icon": &"hud.country.ideology", "accent": UITokens.ACCENT, "available": true},
	{"id": "economy", "label": "经济", "title": "国民经济", "subtitle": "", "icon": &"country.economy", "hud_icon": &"hud.country.economy", "accent": UITokens.RESOURCE, "available": true},
	{"id": "military", "label": "军事", "subtitle": "", "icon": &"country.military", "hud_icon": &"hud.country.military", "accent": UITokens.RISK, "available": true},
	{"id": "diplomacy", "label": "外交", "title": "外交档案", "subtitle": "", "icon": &"country.diplomacy", "hud_icon": &"hud.country.diplomacy", "accent": UITokens.WATER, "available": true},
]
const HEADER_HEIGHT := 30.0
## Fraction of the viewport the docked shell leaves to the map. The shell is
## full-bleed by default; docking is the one state where it must not be, because
## 「定位到地块」 is only a useful answer if the player can see the hexes it
## answers with. 0.48 keeps the map readable on a 1280-wide window (~614 px)
## while the shell still fits its compact chrome.
const DOCK_MAP_SHARE := 0.48

var _dialog: Control
var _center: MarginContainer
var _section_host: MarginContainer
var _section_icon: IconBadge
var _section_title: Label
var _section_subtitle: Label
var _country_title: Label
var _country_subtitle: Label
var _country_mark: TextureRect
var _header_panel: PanelContainer
var _nav_rail: PanelContainer
var _page_surface: PanelContainer
var _nav_column: VBoxContainer
var _mobile_nav: ScrollContainer
var _nav_buttons: Dictionary = {}
var _mobile_nav_buttons: Dictionary = {}
var _technology_workspace: Control
var _economy_dossier: EconomyDossier
var _economy_workspace: Control
var _hinges: Control
var _politics_workspace: Control
var _military_workspace: Control
var _diplomacy_workspace: Control
var _model: Dictionary = {}
var _section_id := ""
var _compact := false
var _docked := false
var _closing := false
var _player_controller = null
var _country_rename: VBoxContainer
var _country_view_model = null
var _mobile_shell = CountryMobileShell.new()


func _ready() -> void:
	if _dialog != null:
		return
	name = "CountryPanel"
	_center = get_node_or_null("Center") as MarginContainer
	_dialog = get_node_or_null("Center/Dialog") as Control
	_nav_rail = get_node_or_null("Center/Dialog/Main/NavRail") as PanelContainer
	_nav_column = get_node_or_null("Center/Dialog/Main/NavRail/NavColumn") as VBoxContainer
	_page_surface = get_node_or_null("Center/Dialog/Main/PageSurface") as PanelContainer
	_mobile_nav = get_node_or_null("%MobileNav") as ScrollContainer
	_section_host = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/SectionHost") as MarginContainer
	_section_icon = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/SectionIcon") as IconBadge
	_section_title = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/SectionBlock/SectionTitle") as Label
	_section_subtitle = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/SectionBlock/SectionSubtitle") as Label
	_country_title = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/CountryBlock/CountryTitleRow/CountryTitle") as Label
	_country_subtitle = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/CountryBlock/CountrySubtitle") as Label
	_country_mark = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/CountryMark") as TextureRect
	_header_panel = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header") as PanelContainer
	_technology_workspace = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/SectionHost/TechnologyWorkspace") as Control
	_economy_dossier = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/SectionHost/EconomyDossier") as EconomyDossier
	_economy_workspace = _economy_dossier.economy_workspace() if _economy_dossier != null else null
	if _economy_workspace != null:
		if _economy_workspace.has_signal("locate_cell_requested"):
			_economy_workspace.locate_cell_requested.connect(func(cell: int) -> void:
				locate_cell_requested.emit(cell))
		if _economy_workspace.has_signal("tax_paint_requested"):
			_economy_workspace.tax_paint_requested.connect(func(profile: Dictionary) -> void:
				tax_paint_requested.emit(profile))
	_politics_workspace = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/SectionHost/PoliticsWorkspace") as Control
	_military_workspace = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/SectionHost/MilitaryWorkspace") as Control
	_diplomacy_workspace = get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/SectionHost/DiplomacyWorkspace") as Control
	_hinges = get_node_or_null("Center/Dialog/Hinges") as Control
	var close_button := get_node_or_null("Center/Dialog/Main/PageSurface/PageArea/Header/HeaderRow/CloseButton") as Button
	if _center == null or _dialog == null or _section_host == null \
			or _nav_rail == null or _nav_column == null or _page_surface == null \
			or _mobile_nav == null \
			or _section_icon == null or _section_title == null \
			or _section_subtitle == null or _country_title == null \
			or _country_subtitle == null or _country_mark == null or _header_panel == null \
			or _technology_workspace == null or _economy_dossier == null or _economy_workspace == null \
			or _politics_workspace == null or _military_workspace == null \
			or _diplomacy_workspace == null or _hinges == null \
			or close_button == null:
		push_error("CountryPanel 必须通过 country_panel.tscn 实例化。")
		return
	_country_mark.texture = IconCatalog.texture_for_key(&"family.workspace.crest")
	_country_mark.modulate = Color.WHITE
	_country_rename = CountryRename.instantiate()
	var title_row := _country_title.get_parent()
	var title_block := title_row.get_parent()
	title_block.add_child(_country_rename)
	title_block.move_child(_country_rename, title_row.get_index() + 1)
	var rename_button := title_row.get_node("CountryRenameButton") as Button
	IconButton.apply(rename_button, &"action.rename", IconButton.SMALL, "给国家改名，下一个结算日生效")
	_country_rename.bind_button(rename_button)
	_country_rename.set_player_controller(_player_controller)
	_setup_navigation()
	IconButton.apply(close_button, &"action.close", IconButton.SMALL, "关闭国家事务")
	close_button.pressed.connect(close_from_player)
	var compact_close := get_node("%CompactClose") as Button
	IconButton.apply(compact_close, &"action.close", IconButton.SMALL, "关闭国家事务")
	compact_close.pressed.connect(close_from_player)
	UIAnimation.bind_tactile_button(compact_close)
	for dock_path in ["%DockMapButton", "%DesktopDockMapButton"]:
		var dock_btn := get_node_or_null(dock_path) as Button
		if dock_btn != null:
			dock_btn.pressed.connect(dock_from_player)
			UIAnimation.bind_tactile_button(dock_btn)
	for restore_path in ["%RestoreFullButton", "%DesktopRestoreFullButton"]:
		var restore_btn := get_node_or_null(restore_path) as Button
		if restore_btn != null:
			restore_btn.pressed.connect(undock_from_player)
			UIAnimation.bind_tactile_button(restore_btn)
	var rail_close := get_node_or_null("%RailClose") as Button
	if rail_close != null:
		IconButton.apply_with_text(rail_close, &"action.close", "返回", IconButton.SMALL, "返回地图")
		rail_close.add_theme_color_override("font_color", Color("#3a2414"))
		rail_close.add_theme_color_override("font_hover_color", Color("#3a2414"))
		rail_close.add_theme_color_override("font_pressed_color", Color("#fff0c8"))
		rail_close.pressed.connect(close_from_player)
		UIAnimation.bind_tactile_button(rail_close)
	if not _mobile_nav.resized.is_connected(_sync_mobile_nav_width):
		_mobile_nav.resized.connect(_sync_mobile_nav_width)
	_economy_dossier.locate_cell_requested.connect(func(cell): locate_cell_requested.emit(cell))
	if _economy_dossier.has_signal("target_cells_requested"):
		_economy_dossier.target_cells_requested.connect(func(cells: PackedInt32Array) -> void:
			target_cells_requested.emit(cells))
	if _economy_dossier.has_signal("district_hover_focus_changed"):
		_economy_dossier.district_hover_focus_changed.connect(func(did: int) -> void:
			district_hover_focus_changed.emit(did))
	if _economy_dossier.has_signal("chapter_changed"):
		_economy_dossier.chapter_changed.connect(func(_ch: String) -> void:
			_sync_docked_chrome()
			spatial_context_changed.emit())
	if _technology_workspace.has_signal("target_cells_requested"):
		_technology_workspace.connect("target_cells_requested", func(cells: PackedInt32Array) -> void:
			target_cells_requested.emit(cells))
	if _economy_dossier.has_signal("open_district_tax_requested"):
		_economy_dossier.open_district_tax_requested.connect(func(did: int) -> void:
			focus_economy_district_tax(did))
	if _economy_dossier.has_signal("inspect_district_requested"):
		_economy_dossier.inspect_district_requested.connect(func(did: int) -> void:
			section_selected.emit("politics")
			focus_politics_chapter("districts", did))
	if _politics_workspace.has_signal("target_cells_requested"):
		_politics_workspace.target_cells_requested.connect(
			func(cells: PackedInt32Array): target_cells_requested.emit(cells))
	if _politics_workspace.has_signal("locate_cell_requested"):
		_politics_workspace.locate_cell_requested.connect(
			func(cell: int): locate_cell_requested.emit(cell))
	if _politics_workspace.has_signal("undock_requested"):
		_politics_workspace.undock_requested.connect(undock_from_player)
	if _politics_workspace.has_signal("open_district_tax_requested"):
		_politics_workspace.open_district_tax_requested.connect(func(did: int, page: String) -> void:
			section_selected.emit("economy")
			focus_economy_district_tax(did, page))
	if _politics_workspace.has_signal("open_district_economy_requested"):
		_politics_workspace.open_district_economy_requested.connect(
			func(did: int, center_cell: int, chapter: String) -> void:
				section_selected.emit("economy")
				focus_economy_district_overview(did, center_cell, chapter))
	if _politics_workspace.has_signal("district_planning_toggled"):
		_politics_workspace.district_planning_toggled.connect(
			func(active: bool) -> void: district_planning_toggled.emit(active))
	if _politics_workspace.has_signal("district_planning_requested"):
		_politics_workspace.district_planning_requested.connect(
			func(active: bool, moving_id: int) -> void: district_planning_requested.emit(active, moving_id))
	if _politics_workspace.has_signal("district_hover_focus_changed"):
		_politics_workspace.district_hover_focus_changed.connect(
			func(did: int) -> void: district_hover_focus_changed.emit(did))
	if _politics_workspace.has_signal("tab_changed"):
		_politics_workspace.tab_changed.connect(func(_tab: String) -> void:
			_sync_docked_chrome()
			spatial_context_changed.emit())
	# 军事面板与家族/理念同一条「作用在这些格」语义：地图侧只认信号，不认面板。
	if _military_workspace != null:
		if _military_workspace.has_signal("target_cells_requested"):
			_military_workspace.connect("target_cells_requested",
				func(cells: PackedInt32Array): target_cells_requested.emit(cells))
		if _military_workspace.has_signal("locate_cell_requested"):
			_military_workspace.connect("locate_cell_requested",
				func(cell: int): locate_cell_requested.emit(cell))
		if _military_workspace.has_signal("peace_negotiation_requested"):
			_military_workspace.connect("peace_negotiation_requested",
				func(war_id: int): peace_negotiation_requested.emit(war_id))
		if _military_workspace.has_signal("dossier_requested"):
			_military_workspace.connect("dossier_requested",
				func(kind: String, id: int, cell: int):
					military_dossier_requested.emit(kind, id, cell))
	# 外交面板只需要两个出口：定位一个格，或把某场战争交给议和窗口（与军事章的
	# 「议和」是同一条链路，外壳不再区分是谁发起的）。
	if _diplomacy_workspace != null:
		if _diplomacy_workspace.has_signal("locate_cell_requested"):
			_diplomacy_workspace.connect("locate_cell_requested",
				func(cell: int): locate_cell_requested.emit(cell))
		if _diplomacy_workspace.has_signal("peace_negotiation_requested"):
			_diplomacy_workspace.connect("peace_negotiation_requested",
				func(war_id: int): peace_negotiation_requested.emit(war_id))
	_dialog.resized.connect(_place_hinges)
	call_deferred("_update_responsive_layout")


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and _dialog != null:
		call_deferred("_update_responsive_layout")
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not visible:
		_closing = false


func show_section(section_id: String, model: Dictionary) -> void:
	if _dialog == null:
		_ready()
	if _politics_workspace != null and _politics_workspace.has_method("set_district_planning_panel_hidden"):
		_politics_workspace.set_district_planning_panel_hidden(false)
	_model = model
	var was_open := is_panel_open() and not has_meta("_ui_active_tween")
	_closing = false
	_section_id = _normalized_section(section_id)
	_update_responsive_layout()
	_apply_section()
	visible = true
	if was_open:
		UIAnimation.crossfade(_section_host, UITokens.ANIM_FAST)
	else:
		modulate.a = 1.0
		# 窗口布局由锚点和容器负责；淡入同时取消尚未结束的关闭动画。
		UIAnimation.crossfade(self, UITokens.ANIM_MED)


func close_from_player() -> void:
	if _section_id == "politics" and _player_controller != null:
		_player_controller.dismiss_displayed_ideology_offer()
	close_panel()


func close_panel() -> void:
	if _politics_workspace != null and _politics_workspace.has_method("set_district_planning_panel_hidden"):
		_politics_workspace.set_district_planning_panel_hidden(false)
	if _country_rename != null:
		_country_rename.close()
	_mobile_shell.on_panel_closed()
	if _docked:
		_docked = false
		_sync_docked_chrome()
		if is_inside_tree():
			call_deferred("_update_responsive_layout")
		undock_requested.emit()
	if not visible or _closing:
		return
	_closing = true
	UIAnimation.fade_slide_out(self, Vector2.ZERO, UITokens.ANIM_FAST)
	close_requested.emit()


func has_mobile_subview() -> bool:
	return _mobile_shell.has_mobile_subview(self)


func pop_mobile_subview() -> bool:
	return _mobile_shell.pop_mobile_subview(self)


func reset_for_world() -> void:
	_docked = false
	_closing = false
	_mobile_shell.on_panel_closed()
	if _technology_workspace != null and _technology_workspace.has_method("reset_navigation"):
		_technology_workspace.reset_navigation()


func is_panel_open() -> bool:
	return visible and not _closing


func set_player_controller(controller) -> void:
	_player_controller = controller
	if _country_rename != null:
		_country_rename.set_player_controller(controller)
	if _technology_workspace != null and _technology_workspace.has_method("set_player_controller"):
		_technology_workspace.set_player_controller(controller)
	if _economy_dossier != null:
		_economy_dossier.set_player_controller(controller)
	if _politics_workspace != null and _politics_workspace.has_method("set_player_controller"):
		_politics_workspace.set_player_controller(controller)
	if _military_workspace != null and _military_workspace.has_method("set_player_controller"):
		_military_workspace.set_player_controller(controller)
	if _diplomacy_workspace != null and _diplomacy_workspace.has_method("set_player_controller"):
		_diplomacy_workspace.set_player_controller(controller)


func set_country_view_model(view_model) -> void:
	_country_view_model = view_model


func current_section() -> String:
	return _section_id


## 直接落到经济卷宗的指定章节（"overview" / "strata" …）。
## 顶栏国库/人口纸签点击时走这条路径，让「点进去看什么」和悬浮卡说的一致。
func focus_economy_chapter(chapter_id: String) -> void:
	if _economy_dossier == null or chapter_id.is_empty():
		return
	_economy_dossier.select_chapter(chapter_id)


func focus_economy_district_tax(district_id: int, tax_page: String = "income") -> void:
	if _economy_dossier == null:
		return
	if _economy_dossier.has_method("open_district_tax_editor"):
		_economy_dossier.open_district_tax_editor(district_id, tax_page)
	else:
		_economy_dossier.select_chapter("tax")


func focus_economy_district_overview(district_id: int, center_cell: int,
		chapter: String = "overview") -> void:
	if _economy_dossier == null:
		return
	if _economy_dossier.has_method("open_district_overview"):
		_economy_dossier.open_district_overview(district_id, center_cell, chapter)
	else:
		_economy_dossier.set_district_scope(district_id, center_cell)
		_economy_dossier.select_chapter(chapter)


func focus_politics_chapter(chapter_id: String, district_id: int = 0, start_boundary: bool = false) -> void:
	if _politics_workspace == null or chapter_id.is_empty():
		return
	if chapter_id == "districts" and district_id > 0 \
			and _politics_workspace.has_method("focus_district"):
		_politics_workspace.focus_district(district_id, start_boundary)
	elif _politics_workspace.has_method("select_tab"):
		_politics_workspace.select_tab(chapter_id)


func dock_from_player() -> void:
	if _docked or not supports_manual_dock():
		return
	set_docked(true)
	dock_requested.emit()


func undock_from_player() -> void:
	var was_docked := _docked
	set_docked(false)
	if was_docked:
		undock_requested.emit()


func politics_active_tab() -> String:
	return String(_politics_workspace.active_tab()) \
		if _politics_workspace != null and _politics_workspace.has_method("active_tab") else "regime"


func supports_manual_dock() -> bool:
	return CountryDockRoutesScript.supports_manual_dock(_section_id, politics_active_tab())


func desired_dock_overlay_mode() -> int:
	return CountryDockRoutesScript.desired_overlay_mode(_section_id, politics_active_tab(), _economy_dossier)


func focused_dock_district_id() -> int:
	return int(_economy_dossier.focused_district_id()) \
		if _section_id == "economy" and _economy_dossier != null and _economy_dossier.has_method("focused_district_id") else 0


## Dock the shell beside the map instead of over it.
##
## Only 「定位」 turns this on, and it exists for exactly one reason: a card's
## hit set is a thing you look at on the map, so closing the shell to reveal it
## threw away the card the player was reading. Docked, the map stays visible on
## the left, the highlight persists, and clicking another card repaints it
## without ever leaving the workspace.
##
## Docking also forces the compact chrome, because the shell is now narrower
## than the responsive breakpoint assumes. `_update_responsive_layout` derives
## that from the same `DOCK_MAP_SHARE`, so there is one place that decides what
## "docked is too narrow" means.
func set_docked(enabled: bool) -> void:
	if _docked == enabled:
		return
	var prev_left := _center.offset_left if _center != null else 16.0
	_docked = enabled
	_sync_docked_chrome()
	_update_responsive_layout()
	if _center != null and is_visible_in_tree() and not UIAnimation.reduced_motion():
		var target_left := _center.offset_left
		if absf(target_left - prev_left) > 4.0:
			_center.offset_left = prev_left
			var tw := create_tween()
			tw.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(_center, "offset_left", target_left, 0.18)


func _sync_docked_chrome() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE if _docked else Control.MOUSE_FILTER_STOP
	var scrim := get_node_or_null("Scrim") as Control
	if scrim != null:
		scrim.visible = not _docked
		scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE if _docked else Control.MOUSE_FILTER_STOP
	if _dialog != null:
		_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	var can_dock := not _docked and supports_manual_dock()
	var dock_btn := get_node_or_null("%DockMapButton") as Control
	if dock_btn != null:
		dock_btn.visible = can_dock
	var desktop_dock_btn := get_node_or_null("%DesktopDockMapButton") as Control
	if desktop_dock_btn != null:
		desktop_dock_btn.visible = can_dock
	var restore_btn := get_node_or_null("%RestoreFullButton") as Control
	if restore_btn != null:
		restore_btn.visible = _docked
	var desktop_restore_btn := get_node_or_null("%DesktopRestoreFullButton") as Control
	if desktop_restore_btn != null:
		desktop_restore_btn.visible = _docked
	if _politics_workspace != null and _politics_workspace.has_method("set_docked_state"):
		_politics_workspace.set_docked_state(_docked)


func is_docked() -> bool:
	return _docked


func is_district_planning_active() -> bool:
	return visible and _section_id == "politics" and _politics_workspace != null \
		and _politics_workspace.has_method("is_district_planning_active") \
		and bool(_politics_workspace.is_district_planning_active())


func hide_for_district_planning() -> void:
	if _politics_workspace != null and _politics_workspace.has_method("set_district_planning_panel_hidden"):
		_politics_workspace.set_district_planning_panel_hidden(true)
	visible = false


func restore_after_district_planning() -> void:
	if _politics_workspace != null and _politics_workspace.has_method("set_district_planning_panel_hidden"):
		_politics_workspace.set_district_planning_panel_hidden(false)
	visible = true


func exit_district_planning() -> void:
	if _politics_workspace != null and _politics_workspace.has_method("set_district_planning_panel_hidden"):
		_politics_workspace.set_district_planning_panel_hidden(false)
	if _politics_workspace != null and _politics_workspace.has_method("set_district_planning_mode"):
		_politics_workspace.set_district_planning_mode(false, false)


func update_district_planning_preview(info: Dictionary) -> void:
	if _politics_workspace != null and _politics_workspace.has_method("update_district_planning_preview"):
		_politics_workspace.update_district_planning_preview(info)


func notify_district_planning_result(ok: bool, msg: String, moved_id: int = 0, new_center: int = -1) -> void:
	if _politics_workspace != null and _politics_workspace.has_method("notify_district_planning_result"):
		_politics_workspace.notify_district_planning_result(ok, msg, moved_id, new_center)


func notify_district_command_settled(command_id: StringName, result: Dictionary) -> void:
	if _politics_workspace != null and _politics_workspace.has_method("notify_district_command_settled"):
		_politics_workspace.notify_district_command_settled(command_id, result)


## Pure geometry, so the dock can be asserted without a live viewport: the
## shell's left edge, in viewport pixels, with `anchors_preset = 15` on the
## dialog. Split out because `_dialog.offset_left` cannot be read before
## `_ready` has run, and a layout rule that can only be checked by eye is a
## layout rule that drifts.
static func docked_offset_left(viewport_width: float) -> float:
	return maxf(16.0, viewport_width * (1.0 - DOCK_MAP_SHARE))


# Daily ticks only patch the visible workspace; long-lived controls stay alive
# so fast-forward never destroys a button or treasury row mid-read.
func refresh_summary(model: Dictionary) -> void:
	if not visible:
		return
	_model = model
	_apply_country_identity()
	if _section_id == "technology" and _technology_workspace != null:
		_technology_workspace.refresh_research(model)
		return
	if _section_id == "economy" and _economy_dossier != null:
		_economy_dossier.refresh_model(model)
		return
	if _section_id == "politics" and _politics_workspace != null:
		_politics_workspace.refresh_model(model)
		return
	if _section_id == "military" and _military_workspace != null:
		_military_workspace.refresh_model(model)
		return
	if _section_id == "diplomacy" and _diplomacy_workspace != null:
		_diplomacy_workspace.refresh_model(model)
		return
	_apply_section()


func layout_diagnostics() -> Dictionary:
	return {
		"visible": visible,
		"docked": _docked,
		"dialog_rect": Rect2(_dialog.global_position, _dialog.size) if _dialog != null else Rect2(),
		"viewport_rect": get_viewport().get_visible_rect() if is_inside_tree() else Rect2(),
		"window_size": get_window().size if get_window() != null else Vector2i.ZERO,
	}


func navigation_report() -> Dictionary:
	return {
		"desktop_visible": _nav_rail != null and _nav_rail.visible,
		"mobile_visible": (_mobile_nav != null and _mobile_nav.visible) \
			or _mobile_shell.is_header_visible(),
		"hierarchical_header": _mobile_shell.is_header_visible(),
		"active": _section_id,
		"desktop_count": _nav_buttons.size(),
		"mobile_count": _mobile_nav_buttons.size(),
	}


func _apply_section() -> void:
	var definition := _definition_for(_section_id)
	var accent: Color = definition.get("accent", UITokens.ACCENT)
	_section_icon.set_semantic(definition.get("icon", &"country.affairs"), accent)
	# `label` is the two-character rail caption, so all five tabs share one text
	# width; `title` keeps the longer page heading. Both fall back to `label`.
	_section_title.text = String(definition.get("title", definition.get("label", "国家")))
	_section_subtitle.text = String(definition.get("subtitle", ""))
	_section_title.add_theme_color_override("font_color", accent.lerp(UITokens.ARCHIVE_INK, 0.55))
	_apply_country_identity()
	_update_navigation_state()
	_sync_docked_chrome()
	var technology_open := _section_id == "technology"
	var economy_open := _section_id == "economy"
	var politics_open := _section_id == "politics"
	var military_open := _section_id == "military"
	var diplomacy_open := _section_id == "diplomacy"
	_technology_workspace.visible = technology_open
	_economy_dossier.visible = economy_open
	_politics_workspace.visible = politics_open
	_military_workspace.visible = military_open
	_diplomacy_workspace.visible = diplomacy_open
	if technology_open:
		if _technology_workspace.has_method("set_player_controller"):
			_technology_workspace.set_player_controller(_player_controller)
		_technology_workspace.set_model(_model)
		# [touch-compact] 子面板类型可能换过（经济卷宗/科技工作区各自有自己的 compact
		# 实现），这里统一按能力调用，避免 "Nonexistent function 'set_compact'" 刷屏。
		if _technology_workspace.has_method("set_compact"):
			_technology_workspace.set_compact(_compact)
		_mobile_shell.update_header(self)
		return
	if economy_open:
		_economy_dossier.set_player_controller(_player_controller)
		if _economy_dossier.has_method("set_compact"):
			_economy_dossier.set_compact(_compact)
		_economy_dossier.set_model(_model)
		_mobile_shell.update_header(self)
		return
	if politics_open:
		if _politics_workspace.has_method("set_player_controller"):
			_politics_workspace.set_player_controller(_player_controller)
		_politics_workspace.set_model(_model)
		if _politics_workspace.has_method("set_compact"):
			_politics_workspace.set_compact(_compact)
		_mobile_shell.update_header(self)
		return
	if military_open:
		if _military_workspace.has_method("set_player_controller"):
			_military_workspace.set_player_controller(_player_controller)
		_military_workspace.set_model(_model)
		if _military_workspace.has_method("set_compact"):
			_military_workspace.set_compact(_compact)
		_mobile_shell.update_header(self)
		return
	if diplomacy_open:
		if _diplomacy_workspace.has_method("set_player_controller"):
			_diplomacy_workspace.set_player_controller(_player_controller)
		_diplomacy_workspace.set_model(_model)
		if _diplomacy_workspace.has_method("set_compact"):
			_diplomacy_workspace.set_compact(_compact)
		_mobile_shell.update_header(self)
		return


func _apply_country_identity() -> void:
	var country_name := String(_model.get("country_name", "")).strip_edges()
	_country_title.text = country_name
	if _country_rename != null:
		_country_rename.set_current_name(country_name)
	_country_subtitle.text = _country_summary_line()


func refresh_country_name() -> void:
	if not visible or _country_view_model == null:
		return
	var country_name := String(_country_view_model.published_country_name()).strip_edges()
	if country_name.is_empty():
		return
	_model["country_name"] = country_name
	_apply_country_identity()
	_mobile_shell.update_header(self)


func _normalized_section(section_id: String) -> String:
	if section_id == "ideology":
		section_id = "politics"
	var definition := _definition_for(section_id)
	return section_id if bool(definition.get("available", false)) else "technology"


func _definition_for(section_id: String) -> Dictionary:
	for definition in SECTION_DEFINITIONS:
		if String(definition.id) == section_id:
			return definition
	return {}


func _setup_navigation() -> void:
	for definition in SECTION_DEFINITIONS:
		var section_id := String(definition.id)
		var node_name := section_id.capitalize()
		var desktop := _nav_column.get_node_or_null(node_name) as Button
		var mobile := _mobile_nav.get_node_or_null(
			"Buttons/%s" % node_name) as Button
		if desktop == null or mobile == null:
			continue
		var available := bool(definition.available)
		desktop.focus_mode = Control.FOCUS_NONE
		desktop.disabled = not available
		desktop.tooltip_text = String(definition.subtitle)
		var nav_icon_key: StringName = definition.get("hud_icon", definition.icon)
		var icon := desktop.get_node("Row/Icon") as TextureRect
		icon.texture = IconCatalog.texture_for_key(nav_icon_key)
		icon.modulate = Color.WHITE if available else Color(0.76, 0.72, 0.64, 0.48)
		var caption := desktop.get_node("Row/Caption") as Label
		caption.text = String(definition.label)
		mobile.focus_mode = Control.FOCUS_NONE
		mobile.disabled = not available
		mobile.tooltip_text = String(definition.subtitle)
		mobile.icon = IconCatalog.texture_for_key(nav_icon_key)
		mobile.add_theme_constant_override("icon_max_width", 22)
		if available:
			desktop.pressed.connect(_request_section.bind(section_id))
			mobile.pressed.connect(_request_section.bind(section_id))
		_nav_buttons[section_id] = desktop
		_mobile_nav_buttons[section_id] = mobile


func _request_section(section_id: String) -> void:
	if section_id == _section_id:
		return
	section_selected.emit(section_id)


func _update_navigation_state() -> void:
	for section_id in _nav_buttons:
		var desktop := _nav_buttons[section_id] as Button
		var mobile := _mobile_nav_buttons.get(section_id) as Button
		var active: bool = String(section_id) == _section_id
		if desktop != null and not desktop.disabled:
			desktop.button_pressed = active
		var caption := desktop.get_node_or_null("Row/Caption") as Label \
			if desktop != null else null
		if caption != null:
			caption.add_theme_color_override("font_color",
				Color("#fff0c8") if active else (
					Color("#3a2414") if not desktop.disabled else Color("#8a7a62")))
		var icon := desktop.get_node_or_null("Row/Icon") as TextureRect if desktop != null else null
		if icon != null and not desktop.disabled:
			icon.modulate = Color(1.08, 1.05, 0.98, 1.0) if active else Color.WHITE
		if mobile != null and not mobile.disabled:
			mobile.button_pressed = active


func _country_summary_line() -> String:
	var parts := PackedStringArray()
	var territory := int(_model.get("territory_count", 0))
	var technologies := int(_model.get("technology_count", 0))
	var day := int(_model.get("current_day", -1))
	if territory > 0:
		parts.append("领土 %d" % territory)
	if technologies > 0:
		parts.append("科技 %d" % technologies)
	if day >= 0:
		parts.append("第 %d 日" % day)
	return " · ".join(parts)


## 手机横排导航的按钮铺满：ScrollContainer 不会撑满子节点，必须手动把 HBox 的
## custom_minimum_size.x 对齐到滚动区宽度（内容比容器窄时）。窗口窄到放不下最小宽时，
## 保持最小宽并让横向滚动生效。
func _sync_mobile_nav_width() -> void:
	if _mobile_nav == null or not _mobile_nav.visible:
		return
	var buttons := _mobile_nav.get_node_or_null("Buttons") as Control
	if buttons == null:
		return
	var need := 0.0
	for child in buttons.get_children():
		if child is Control:
			need += (child as Control).get_combined_minimum_size().x
	need += float(maxi(buttons.get_child_count() - 1, 0)) * 4.0
	buttons.custom_minimum_size.x = maxf(_mobile_nav.size.x, need)


func _apply_rail_density(compact_rail: bool) -> void:
	if _nav_rail == null or _nav_column == null:
		return
	_nav_rail.custom_minimum_size.x = 132.0 if compact_rail else 196.0
	var brand := _nav_column.get_node_or_null("Brand") as Control
	var rule := _nav_column.get_node_or_null("BrandRule") as Control
	if brand != null:
		brand.visible = not compact_rail
	if rule != null:
		rule.visible = not compact_rail
	for button in _nav_buttons.values():
		var btn := button as Button
		if btn == null:
			continue
		btn.custom_minimum_size.y = 50.0 if compact_rail else 52.0
		var row := btn.get_node_or_null("Row") as Control
		if row != null:
			row.offset_left = 14.0 if compact_rail else 28.0
			row.offset_right = -10.0 if compact_rail else -18.0
	var rail_close := get_node_or_null("%RailClose") as Control
	if rail_close != null:
		rail_close.visible = compact_rail


func _update_responsive_layout() -> void:
	if _dialog == null or _center == null:
		return
	var viewport_size := get_viewport_rect().size
	var touch := TouchUI.is_touch()
	# 触摸全屏模式（未停靠定位）：面板直接贴齐安全区铺满可视区，压住外围重复底栏与顶栏，
	# 把上下 170 设计像素的黄金纵向空间全数归还给国家工作区。桌面档保持原边距零变化。
	if _docked:
		_center.offset_left = docked_offset_left(viewport_size.x)
		_center.offset_top = 8.0 if touch else 80.0
		_center.offset_right = -8.0 if touch else -16.0
		_center.offset_bottom = -8.0 if touch else -90.0
	elif touch:
		_center.offset_left = 8.0
		_center.offset_top = 8.0
		_center.offset_right = -8.0
		_center.offset_bottom = -8.0
	else:
		_center.offset_left = 16.0
		_center.offset_top = 80.0
		_center.offset_right = -16.0
		_center.offset_bottom = -90.0
	var available_height := viewport_size.y - _center.offset_top + _center.offset_bottom
	var shell_width := viewport_size.x - _center.offset_left + _center.offset_right
	_compact = shell_width < 900.0 or available_height < 520.0 or TouchUI.is_short_viewport()
	_dialog.custom_minimum_size = Vector2.ZERO
	# 20:9 手机横屏全屏打开时（shell_width >= 900），横向极宽而纵向极缺：
	# 启用 132px 紧凑左竖向书脊 + 隐藏顶部桌面 Header，使纵向导航开销降为 0px！
	# 仅在停靠半屏（_docked）或窄窗口（shell_width < 900）下切换为顶部单行 MobileHeader。
	var use_touch_rail := touch and not _docked and shell_width >= 900.0
	var mobile_nav_mode := not use_touch_rail and (_compact or touch)
	_nav_rail.visible = not mobile_nav_mode
	_apply_rail_density(use_touch_rail)
	_mobile_nav.visible = mobile_nav_mode
	(_mobile_nav.get_parent() as Control).visible = mobile_nav_mode
	var compact_close := get_node_or_null("%CompactClose") as Control
	if compact_close != null:
		compact_close.visible = mobile_nav_mode
	_sync_docked_chrome()
	_sync_mobile_nav_width.call_deferred()
	_header_panel.visible = not _compact and not use_touch_rail
	_country_title.add_theme_font_size_override("font_size", 22 if _compact else 30)
	var country_block := _country_title.get_parent() as Control
	if country_block != null:
		country_block.custom_minimum_size.x = 150.0 if _compact else 240.0
	_section_subtitle.visible = not _compact
	if _technology_workspace != null:
		_technology_workspace.set_compact(_compact)
	if _economy_dossier != null:
		_economy_dossier.set_compact(_compact)
	if _politics_workspace != null:
		_politics_workspace.set_compact(_compact)
	if _military_workspace != null and _military_workspace.has_method("set_compact"):
		_military_workspace.set_compact(_compact)
	if _diplomacy_workspace != null and _diplomacy_workspace.has_method("set_compact"):
		_diplomacy_workspace.set_compact(_compact)
	_mobile_shell.sync(self)
	_place_hinges()


# 铜铰链压在书脊与纸页的接缝上；紧凑布局没有书脊，铰链随之隐藏。
func _place_hinges() -> void:
	if _hinges == null or _nav_rail == null:
		return
	_hinges.visible = _nav_rail.visible
	if not _hinges.visible:
		return
	var seam := _nav_rail.size.x
	var height := _dialog.size.y
	var ratios := [0.18, 0.5, 0.82]
	var children := _hinges.get_children()
	for i in range(mini(children.size(), ratios.size())):
		var hinge := children[i] as Control
		hinge.position = Vector2(seam - hinge.size.x * 0.5,
			round(height * float(ratios[i]) - hinge.size.y * 0.5))
