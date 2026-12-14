extends Control
class_name MapOverlayToolbar

const OverlayItemButtonScene := preload("res://scenes/ui/map_overlay_item_button.tscn")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")
const TouchUI = preload("res://scripts/ui/touch_ui.gd")
const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const MobileDirectoryDrawerScene := preload("res://scenes/ui/mobile/mobile_directory_drawer.tscn")

signal overlay_requested(request: Dictionary)
signal overlay_cleared()
signal submenu_visibility_changed(opened: bool)

const COLUMN_WIDTH := 76.0
const SINGLE_COL_ITEM_WIDTH := 152.0
const GRID_ITEM_WIDTH := 142.0
const ITEM_HEIGHT := 38.0
const GRID_GAP := 6.0
const MAX_RESOURCE_PANEL_HEIGHT := 420.0
const PANEL_MARGIN_TOTAL := 8.0
const PANEL_THEME_MARGIN_TOTAL := 20.0
const PRIMARY_ICON_SIZE := 48
const SECONDARY_ICON_SIZE := 22
const ITEM_FONT_SIZE := 15
const MAX_RECENT_ITEMS := 3
const RECENT_MIN_CATALOG_SIZE := 9

enum Category { NONE, GEOGRAPHY, CLIMATE, RESOURCES, BIOLOGY, TAX }

var _primary_panel: PanelContainer
var _secondary_panel: PanelContainer
var _primary_box: VBoxContainer
var _primary_clear_button: Button
var _secondary_box: GridContainer
var _resource_scroll: ScrollContainer
var _category_title: Label
var _search_input: LineEdit
var _filter_row: HBoxContainer
var _filter_buttons: Array[Button] = []
var _filter_group := "all"
var _recent_row: HBoxContainer
var _recent_divider: HSeparator
var _category := Category.NONE
var _active_request: Dictionary = {}
var _technology_ids := PackedStringArray()
var _enforce_discovery := false
var _category_buttons: Dictionary = {}
var _mode_buttons: Array[Button] = []
var _recent_buttons: Array[Button] = []
var _recent_by_category: Dictionary = {}
var _close_button: Button
var _warned_missing_icons: Dictionary = {}
var _board_obscured := false
var _mobile_drawer: Control
var _military_toolbar: Control


func _ready() -> void:
	_primary_panel = get_node_or_null("PrimaryPanel") as PanelContainer
	_secondary_panel = get_node_or_null("SecondaryPanel") as PanelContainer
	_primary_box = get_node_or_null("PrimaryPanel/Margin/PrimaryBox") as VBoxContainer
	_primary_clear_button = get_node_or_null("PrimaryPanel/Margin/PrimaryBox/PrimaryClearButton") as Button
	_category_title = get_node_or_null("SecondaryPanel/Margin/Root/Header/CategoryTitle") as Label
	_search_input = get_node_or_null("SecondaryPanel/Margin/Root/SearchInput") as LineEdit
	_filter_row = get_node_or_null("SecondaryPanel/Margin/Root/FilterRow") as HBoxContainer
	_recent_row = get_node_or_null("SecondaryPanel/Margin/Root/RecentRow") as HBoxContainer
	_recent_divider = get_node_or_null("SecondaryPanel/Margin/Root/RecentDivider") as HSeparator
	_resource_scroll = get_node_or_null("SecondaryPanel/Margin/Root/ResourceScroll") as ScrollContainer
	_secondary_box = get_node_or_null("SecondaryPanel/Margin/Root/ResourceScroll/SecondaryBox") as GridContainer
	_close_button = get_node_or_null("SecondaryPanel/Margin/Root/Header/CloseButton") as Button
	if _primary_panel == null or _secondary_panel == null or _primary_box == null \
			or _resource_scroll == null or _secondary_box == null or _close_button == null:
		push_error("MapOverlayToolbar 必须通过 map_overlay_toolbar.tscn 实例化。")
		return
	_configure_category_button(Category.GEOGRAPHY,
		_primary_box.get_node("Geography") as Button, &"hud.overlay.geography", "地理信息", "")
	_configure_category_button(Category.CLIMATE,
		_primary_box.get_node("Climate") as Button, &"hud.overlay.climate", "气候信息", "")
	_configure_category_button(Category.RESOURCES,
		_primary_box.get_node("Resources") as Button, &"hud.overlay.resources", "资源信息", "")
	_configure_category_button(Category.BIOLOGY,
		_primary_box.get_node("Biology") as Button, &"hud.overlay.biology", "生物信息", "")
	var tax_btn := _primary_box.get_node_or_null("Tax") as Button
	if tax_btn != null:
		_configure_category_button(Category.TAX, tax_btn, &"country.economy", "国家与经济", "")
	if _primary_clear_button != null:
		IconButton.apply(_primary_clear_button, &"hud.overlay.clear", 24,
			"关闭当前图层（Esc）", false, false)
		_primary_clear_button.focus_mode = Control.FOCUS_NONE
		_primary_clear_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_primary_clear_button.visible = false
		UIAnimation.bind_tactile_button(_primary_clear_button)
		_primary_clear_button.pressed.connect(clear_active_overlay)
	if _search_input != null:
		_search_input.add_theme_font_override("font", UITokens.dossier_font("sans"))
		_search_input.add_theme_font_size_override("font_size", ITEM_FONT_SIZE)
		_search_input.text_changed.connect(_on_search_changed)
		_search_input.text_submitted.connect(func(_t: String) -> void: _release_search_focus())
	if _filter_row != null:
		var specs := [["FilterAll", "all"], ["FilterA", "a"], ["FilterB", "b"]]
		for spec in specs:
			var fbtn := _filter_row.get_node_or_null(String(spec[0])) as Button
			if fbtn != null:
				fbtn.focus_mode = Control.FOCUS_NONE
				fbtn.set_meta(&"filter_key", String(spec[1]))
				fbtn.pressed.connect(_on_filter_chip_pressed.bind(String(spec[1])))
				_filter_buttons.append(fbtn)
	_close_button.text = "收起"
	_close_button.tooltip_text = "退出图层查看（Esc）"
	_close_button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	_close_button.add_theme_font_size_override("font_size", 14)
	_close_button.focus_mode = Control.FOCUS_NONE
	_close_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	UIAnimation.bind_tactile_button(_close_button)
	_close_button.pressed.connect(clear_active_overlay)
	_resource_scroll.gui_input.connect(_on_resource_scroll_gui_input)


## 只隐藏工具栏的纸片，保留根节点给派遣等工作区管理整体可见性。
func set_board_obscured(obscured: bool) -> void:
	if _board_obscured == obscured:
		return
	_board_obscured = obscured
	if obscured:
		_release_search_focus()
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and is_ancestor_of(focused):
			get_viewport().gui_release_focus()
	_sync_board_presentation()


func _sync_board_presentation() -> void:
	for panel in [_primary_panel, _secondary_panel]:
		panel.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED \
			if _board_obscured else Control.MOUSE_BEHAVIOR_INHERITED
	UIAnimation.fade_visibility(_primary_panel, not _board_obscured,
		UITokens.ANIM_FAST if _board_obscured else UITokens.ANIM_MED)
	UIAnimation.fade_visibility(_secondary_panel,
		not _board_obscured and _category != Category.NONE,
		UITokens.ANIM_FAST if _board_obscured else UITokens.ANIM_MED)
	submenu_visibility_changed.emit(is_submenu_open())


func set_military_toolbar(toolbar: Control) -> void:
	_military_toolbar = toolbar
	toolbar.call("attach_mode_menu", _primary_box)

func _uses_mobile_drawer() -> bool:
	if not is_inside_tree():
		return false
	var prof := ViewportProfileScript.from_control(self)
	return bool(prof.get("hierarchical", false))


func is_submenu_open() -> bool:
	var drawer_open := is_instance_valid(_mobile_drawer) and bool(_mobile_drawer.call("is_open"))
	return (_category != Category.NONE and not _board_obscured) or drawer_open


func set_resource_discovery_context(
	technology_ids: PackedStringArray,
	enforce_discovery: bool = false
) -> void:
	_technology_ids = technology_ids
	_enforce_discovery = enforce_discovery
	if not _active_overlay_allowed():
		clear_active_overlay()
	if _category == Category.RESOURCES or _category == Category.BIOLOGY:
		_rebuild_secondary()


func reset_for_world() -> void:
	_active_request.clear()
	_recent_by_category.clear()
	_sync_primary_clear_visibility()
	_set_category(Category.NONE)


func capture_overlay() -> Dictionary:
	return _active_request.duplicate()

func restore_overlay(request: Dictionary) -> void:
	if _active_request == request: return
	_active_request = request.duplicate()
	if request.is_empty() or not _active_overlay_allowed():
		clear_active_overlay()
		return
	_set_category(Category.NONE)
	_sync_primary_clear_visibility()
	overlay_requested.emit(_active_request.duplicate())

func has_active_overlay() -> bool:
	return not _active_request.is_empty()


## Esc 语义：抽屉开着先收抽屉；抽屉已收且有图层激活时一键关闭图层。
func dismiss_submenu() -> bool:
	_release_search_focus()
	if is_instance_valid(_mobile_drawer) and bool(_mobile_drawer.call("is_open")):
		_mobile_drawer.call("close_drawer")
		return true
	if _category != Category.NONE:
		_set_category(Category.NONE)
		return true
	if has_active_overlay():
		clear_active_overlay()
		return true
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and is_ancestor_of(focused):
		get_viewport().gui_release_focus()
		return true
	return false


func clear_active_overlay() -> void:
	_on_clear_pressed()
	if _category != Category.NONE:
		_set_category(Category.NONE)


func primary_safe_width() -> float:
	var col_w := _primary_panel.size.x if _primary_panel != null and _primary_panel.size.x > 0.0 else COLUMN_WIDTH
	return maxf(COLUMN_WIDTH, col_w) + UITokens.ARCHIVE_EDGE_INSET + UITokens.SPACE_MD


func _configure_category_button(category: int, button: Button,
		icon_key: StringName, title: String, description: String) -> void:
	IconButton.apply(button, icon_key, PRIMARY_ICON_SIZE,
		tr(title) if description.is_empty() else "%s\n%s" % [tr(title), tr(description)], true, false)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	UIAnimation.bind_tactile_button(button)
	button.pressed.connect(func() -> void:
		if _uses_mobile_drawer():
			_open_mobile_layer_drawer(category)
		else:
			_set_category(Category.NONE if _category == category else category)
	)
	_category_buttons[category] = button


func _open_mobile_layer_drawer(initial_category: int) -> void:
	var host := ViewportProfileScript.modal_host_for(self)
	if host == null:
		_set_category(Category.NONE if _category == initial_category else initial_category)
		return
	if not is_instance_valid(_mobile_drawer):
		_mobile_drawer = MobileDirectoryDrawerScene.instantiate() as Control
		_mobile_drawer.name = "MobileDirectoryDrawer"
		_mobile_drawer.item_selected.connect(_on_mobile_drawer_selected)
		host.add_child(_mobile_drawer)
	var items: Array = []
	if has_active_overlay():
		items.append({"id": &"__clear__", "label": "关闭当前地图图层", "badge": "重置", "icon_key": &"hud.overlay.clear"})
	var cat_titles := {
		Category.GEOGRAPHY: "地理信息",
		Category.CLIMATE: "气候信息",
		Category.RESOURCES: "资源储量",
		Category.BIOLOGY: "生物分布",
		Category.TAX: "国家与经济",
	}
	var sections := [
		[Category.GEOGRAPHY, [
			[OverlayMode.MODE.ELEVATION, &"geography.elevation", "海拔"],
			[OverlayMode.MODE.LANDFORM, &"geography.surface", "地貌"],
			[OverlayMode.MODE.BIOME_GROUP, &"geography.terrain", "群系"],
			[OverlayMode.MODE.VEGETATION_TYPE, &"ecology.vegetation", "植被"],
		]],
		[Category.CLIMATE, [
			[OverlayMode.MODE.TEMPERATURE, &"climate.temperature", "温度"],
			[OverlayMode.MODE.HUMIDITY, &"climate.humidity", "湿度"],
			[OverlayMode.MODE.WIND_DIR, &"climate.wind", "风向"],
			[OverlayMode.MODE.OCEAN_CURRENT_DIR, &"hydrology.current", "洋流"],
		]],
		[Category.TAX, [
			[OverlayMode.MODE.ADMIN_DISTRICTS, &"metric.territory", "行政区划"],
			[OverlayMode.MODE.CELL_GDP, &"metric.treasury", "GDP"],
			[OverlayMode.MODE.POPULATION_DENSITY, &"population.crowd", "人口密度"],
			[OverlayMode.MODE.SATISFACTION, &"population.heart", "满意度"],
			[OverlayMode.MODE.AGRICULTURE_OUTPUT, &"economy.building.farm", "农业产量"],
			[OverlayMode.MODE.INDUSTRY_OUTPUT, &"economy.building.factory", "工业产量"],
		]],
	]
	if initial_category == Category.RESOURCES:
		items.append({"id": &"__hdr_res__", "label": "资源储量", "section_header": true})
		for profile in ResourceProfileRegistry.ordered():
			if profile == null or (_enforce_discovery and not ResourceProfileRegistry.discovery_visible(profile, _technology_ids)):
				continue
			var req := {"mode": OverlayMode.MODE.RESOURCE_RESERVE, "resource_id": profile.id}
			items.append({
				"id": StringName("res:" + String(profile.id)),
				"label": profile.display_name,
				"badge": "当前" if _active_request == req else "",
				"icon_key": ResourceProfileRegistry.icon_key(profile),
				"active": _active_request == req,
				"request": req,
				"category": Category.RESOURCES,
			})
	elif initial_category == Category.BIOLOGY:
		items.append({"id": &"__hdr_bio__", "label": "生物分布", "section_header": true})
		var compiled: Dictionary = TechnologyCatalogScript.compile_native_catalog() if _enforce_discovery else {}
		for entry in ResearchSignalCatalog.occupancy_overlay_entries():
			var sig_id := StringName(entry.get("id", &""))
			if _enforce_discovery and not TechnologyCatalogScript.signal_named_by_completed_technologies(String(sig_id), _technology_ids, compiled):
				continue
			var req := {"mode": OverlayMode.MODE.BIO_OCCUPANCY, "signal_id": sig_id}
			items.append({
				"id": StringName("bio:" + String(sig_id)),
				"label": String(entry.get("display_name", String(sig_id))),
				"badge": "当前" if _active_request == req else "",
				"icon_key": StringName(String(entry.get("icon_key", "ecology.growth"))),
				"active": _active_request == req,
				"request": req,
				"category": Category.BIOLOGY,
			})
	else:
		for sec in sections:
			var sec_cat: int = int(sec[0])
			items.append({"id": StringName("__hdr_%d__" % sec_cat), "label": String(cat_titles.get(sec_cat, "图层")), "section_header": true})
			for mode_entry in sec[1]:
				var req := {"mode": int(mode_entry[0])}
				items.append({
					"id": StringName("mode:%d" % int(mode_entry[0])),
					"label": String(mode_entry[2]),
					"badge": "当前" if _active_request == req else "",
					"icon_key": mode_entry[1],
					"active": _active_request == req,
					"request": req,
					"category": sec_cat,
				})
	if is_instance_valid(_military_toolbar) and _military_toolbar.visible and _military_toolbar.has_method("layer_visibility"):
		var vis: Dictionary = _military_toolbar.call("layer_visibility")
		items.append({"id": &"__hdr_mil__", "label": "军事图层", "section_header": true})
		for mitem in MilitaryMapToolbar.ITEMS:
			var lid: StringName = mitem["id"]
			var on := bool(vis.get(lid, true))
			items.append({
				"id": StringName("mil:" + String(lid)),
				"label": String(mitem["title"]),
				"badge": "显示" if on else "隐藏",
				"icon_key": mitem["icon"],
				"active": on,
				"military_layer_id": lid,
				"military_enabled": on,
			})
	_mobile_drawer.call("open_items", String(cat_titles.get(initial_category, "地图图层")), items, &"", "left")


func _on_mobile_drawer_selected(item_id: StringName, item: Dictionary) -> void:
	if item_id == &"__clear__":
		clear_active_overlay()
		return
	if item.has("military_layer_id") and is_instance_valid(_military_toolbar):
		var lid: StringName = item["military_layer_id"]
		var next_on := not bool(item.get("military_enabled", true))
		_military_toolbar.call("set_layer_visibility", lid, next_on)
		if _military_toolbar.has_signal("layer_toggled"):
			_military_toolbar.emit_signal("layer_toggled", lid, next_on)
		return
	var req: Dictionary = item.get("request", {})
	if not req.is_empty():
		var item_category := int(item.get("category", Category.NONE))
		_activate(req, null, String(item.get("label", "")),
			StringName(item.get("icon_key", &"system.unknown")), null, item_category)


func _set_category(category: int) -> void:
	_release_search_focus()
	_category = category
	for key in _category_buttons:
		var category_button: Button = _category_buttons[key]
		category_button.button_pressed = int(key) == category
	if _search_input != null:
		_search_input.text = ""
	_filter_group = "all"
	if _board_obscured:
		if category != Category.NONE:
			_rebuild_secondary()
		_sync_board_presentation()
		return
	if category == Category.NONE:
		if _secondary_panel.visible:
			UIAnimation.fade_slide_out(
				_secondary_panel, Vector2(-10.0, 0.0), UITokens.ANIM_FAST)
		submenu_visibility_changed.emit(false)
		return
	_rebuild_secondary()
	if not _secondary_panel.visible:
		UIAnimation.fade_slide_in(
			_secondary_panel, Vector2(-10.0, 0.0), UITokens.ANIM_FAST)
	submenu_visibility_changed.emit(true)


func _rebuild_secondary() -> void:
	for child in _secondary_box.get_children():
		_secondary_box.remove_child(child)
		child.queue_free()
	_mode_buttons.clear()
	_clear_recent_row()

	if _category_title != null:
		var titles := {
			Category.GEOGRAPHY: "地理",
			Category.CLIMATE: "气候",
			Category.RESOURCES: "资源",
			Category.BIOLOGY: "生物",
			Category.TAX: "国家与经济",
		}
		_category_title.text = String(titles.get(_category, "图层"))
	var is_wide_catalog := _category == Category.RESOURCES or _category == Category.BIOLOGY
	_secondary_box.columns = 2 if is_wide_catalog else 1
	if _search_input != null:
		_search_input.visible = is_wide_catalog

	match _category:
		Category.GEOGRAPHY:
			_add_mode_button(OverlayMode.MODE.ELEVATION, &"geography.elevation", "海拔", "")
			_add_mode_button(OverlayMode.MODE.LANDFORM, &"geography.surface", "地貌", "")
			_add_mode_button(OverlayMode.MODE.BIOME_GROUP, &"geography.terrain", "群系", "")
			_add_mode_button(OverlayMode.MODE.VEGETATION_TYPE, &"ecology.vegetation", "植被", "")
		Category.CLIMATE:
			_add_mode_button(OverlayMode.MODE.TEMPERATURE, &"climate.temperature", "温度", "")
			_add_mode_button(OverlayMode.MODE.HUMIDITY, &"climate.humidity", "湿度", "")
			_add_mode_button(OverlayMode.MODE.WIND_DIR, &"climate.wind", "风向", "")
			_add_mode_button(OverlayMode.MODE.OCEAN_CURRENT_DIR, &"hydrology.current", "洋流", "")
		Category.RESOURCES:
			_add_resource_buttons()
		Category.BIOLOGY:
			_add_biology_buttons()
		Category.TAX:
			_add_mode_button(OverlayMode.MODE.ADMIN_DISTRICTS, &"metric.territory", "行政区划", "")
			_add_mode_button(OverlayMode.MODE.CELL_GDP, &"metric.treasury", "GDP", "")
			_add_mode_button(OverlayMode.MODE.POPULATION_DENSITY, &"population.crowd", "人口密度", "")
			_add_mode_button(OverlayMode.MODE.SATISFACTION, &"population.heart", "满意度", "")
			_add_mode_button(OverlayMode.MODE.AGRICULTURE_OUTPUT, &"economy.building.farm", "农业产量", "")
			_add_mode_button(OverlayMode.MODE.INDUSTRY_OUTPUT, &"economy.building.factory", "工业产量", "")

	if _search_input != null:
		_search_input.visible = is_wide_catalog and _mode_buttons.size() > 6
	_configure_filter_row(is_wide_catalog)
	if is_wide_catalog and _mode_buttons.size() >= RECENT_MIN_CATALOG_SIZE:
		_rebuild_recent_row()
	_sync_primary_clear_visibility()
	_apply_secondary_geometry()
	call_deferred("_configure_scrollbar")


func _apply_secondary_geometry() -> void:
	if _secondary_panel == null or _resource_scroll == null:
		return
	var cols := maxi(1, _secondary_box.columns)
	var visible_count := 0
	for btn in _mode_buttons:
		if is_instance_valid(btn) and btn.visible:
			visible_count += 1
	var item_w := GRID_ITEM_WIDTH if cols > 1 else SINGLE_COL_ITEM_WIDTH
	var item_h := ITEM_HEIGHT
	var rows := ceili(float(maxi(visible_count, 1)) / float(cols))
	var extra_top := 34.0 + 6.0
	if _search_input != null and _search_input.visible:
		extra_top += 34.0 + 6.0
	if _filter_row != null and _filter_row.visible:
		extra_top += 36.0 + 6.0
	if _recent_row != null and _recent_row.visible:
		extra_top += 34.0 + 12.0
	var list_height := float(rows) * item_h + float(maxi(rows - 1, 0)) * GRID_GAP
	var fixed_height := 22.0 + extra_top
	var vp_h := get_viewport_rect().size.y if is_inside_tree() else 720.0
	var safe_h := maxf(item_h * 2.0 + fixed_height, vp_h - global_position.y - 104.0)
	var max_panel_h := minf(MAX_RESOURCE_PANEL_HEIGHT, safe_h)
	var needs_scroll := (fixed_height + list_height) > max_panel_h
	var scroll_h := minf(list_height, maxf(item_h, max_panel_h - fixed_height))
	var panel_height := fixed_height + scroll_h
	var bar_extra := (TouchUI.units(16.0) if TouchUI.is_touch() else 10.0) if needs_scroll else 0.0
	var grid_w := float(cols) * item_w + float(maxi(cols - 1, 0)) * GRID_GAP
	var sec_width := grid_w + PANEL_MARGIN_TOTAL + PANEL_THEME_MARGIN_TOTAL + bar_extra
	if _primary_panel != null and TouchUI.is_touch():
		var pri_w := maxf(COLUMN_WIDTH, _primary_panel.size.x)
		_primary_panel.custom_minimum_size.x = pri_w
		_secondary_panel.offset_left = pri_w + 10.0
		_secondary_panel.offset_right = pri_w + 10.0 + sec_width
	else:
		_secondary_panel.offset_right = _secondary_panel.offset_left + sec_width
	_secondary_panel.custom_minimum_size = Vector2(sec_width, panel_height)
	_secondary_panel.size = Vector2(sec_width, panel_height)
	_secondary_panel.offset_bottom = panel_height
	UIAnimation.refresh_rest_position(_secondary_panel)
	_resource_scroll.custom_minimum_size = Vector2(grid_w + bar_extra, scroll_h)


func _configure_scrollbar() -> void:
	if not is_instance_valid(_resource_scroll):
		return
	var bar := _resource_scroll.get_v_scroll_bar()
	if TouchUI.is_touch():
		TouchUI.widen_scrollbars(_resource_scroll, {"scrollbar_dp": 20.0})
	else:
		bar.custom_minimum_size.x = 6.0
	bar.mouse_filter = Control.MOUSE_FILTER_STOP


func _on_resource_scroll_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN
	]:
		accept_event()


func layout_diagnostics() -> Dictionary:
	var scroll_bar := _resource_scroll.get_v_scroll_bar() \
		if is_instance_valid(_resource_scroll) else null
	return {
		"category": _category,
		"secondary_visible": is_instance_valid(_secondary_panel) and _secondary_panel.visible,
		"secondary_rect": Rect2(_secondary_panel.global_position, _secondary_panel.size) \
			if is_instance_valid(_secondary_panel) else Rect2(),
		"secondary_height": _secondary_panel.size.y \
			if is_instance_valid(_secondary_panel) else 0.0,
		"scroll_max": scroll_bar.max_value if scroll_bar != null else 0.0,
		"scroll_page": scroll_bar.page if scroll_bar != null else 0.0,
		"close_visible": is_instance_valid(_close_button) and _close_button.visible,
	}


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready() \
			and is_instance_valid(_secondary_panel) and _category != Category.NONE:
		call_deferred("_apply_secondary_geometry")


func _add_mode_button(
		mode: int,
		icon_key: StringName,
		title: String,
		description: String,
		extra_request: Dictionary = {}
) -> void:
	var request := {"mode": mode, "resource_id": &""}
	request.merge(extra_request, true)
	var button := _make_item_button(icon_key, title, description, SINGLE_COL_ITEM_WIDTH, null)
	var active_match := int(_active_request.get("mode", -1)) == mode
	if active_match and extra_request.has("tax_kind"):
		active_match = String(_active_request.get("tax_kind", "")) == String(extra_request.get("tax_kind", ""))
	button.button_pressed = active_match
	button.set_meta(&"overlay_title", title)
	button.set_meta(&"overlay_request", request.duplicate())
	button.pressed.connect(func() -> void:
		_activate(request, button, title, icon_key, null)
	)
	_secondary_box.add_child(button)
	_mode_buttons.append(button)


func _add_resource_buttons() -> void:
	for profile in ResourceProfileRegistry.ordered():
		if profile == null:
			continue
		if _enforce_discovery and not ResourceProfileRegistry.discovery_visible(
				profile, _technology_ids):
			continue
		var icon_key := ResourceProfileRegistry.icon_key(profile)
		var label := String(profile.display_name)
		var button := _make_item_button(
			icon_key, label, "%s储量" % label, GRID_ITEM_WIDTH, profile.icon
		)
		if profile.icon == null and icon_key == &"system.unknown" \
				and not _warned_missing_icons.has(profile.id):
			_warned_missing_icons[profile.id] = true
			push_warning("MapOverlayToolbar: resource '%s' has no registered icon" % profile.id)
		var request := {
			"mode": OverlayMode.MODE.RESOURCE_RESERVE,
			"resource_id": profile.id,
		}
		button.button_pressed = _active_request == request
		button.set_meta(&"overlay_title", label)
		button.set_meta(&"overlay_request", request.duplicate())
		var is_renewable := float(profile.gen_self) > 0.0 or float(profile.gen_base) > 0.0
		button.set_meta(&"filter_group", "a" if is_renewable else "b")
		button.pressed.connect(func() -> void:
			_activate(request, button, label, icon_key, profile.icon)
		)
		_secondary_box.add_child(button)
		_mode_buttons.append(button)


func _add_biology_buttons() -> void:
	var compiled: Dictionary = TechnologyCatalogScript.compile_native_catalog()
	for entry in ResearchSignalCatalog.occupancy_overlay_entries():
		var signal_id := String(entry.get("id", ""))
		if _enforce_discovery and not TechnologyCatalogScript.signal_named_by_completed_technologies(
				signal_id, _technology_ids, compiled):
			continue
		var display_name := String(entry.get("display_name", ""))
		var icon_key := entry.get("icon_key", &"system.unknown") as StringName
		var button := _make_item_button(icon_key, display_name, "", GRID_ITEM_WIDTH, null)
		if not IconCatalog.has_icon(icon_key):
			var species_id := StringName(entry.get("id", ""))
			if not _warned_missing_icons.has(species_id):
				_warned_missing_icons[species_id] = true
				push_warning("MapOverlayToolbar: species '%s' has no registered icon" % species_id)
		var request := {
			"mode": OverlayMode.MODE.BIO_OCCUPANCY,
			"resource_id": &"",
			"signal_id": entry.get("id", &""),
		}
		button.button_pressed = _active_request == request
		button.set_meta(&"overlay_title", display_name)
		button.set_meta(&"overlay_request", request.duplicate())
		button.set_meta(&"filter_group", _biology_filter_group(signal_id, String(icon_key)))
		button.pressed.connect(func() -> void:
			_activate(request, button, display_name, icon_key, null)
		)
		_secondary_box.add_child(button)
		_mode_buttons.append(button)


func _make_item_button(icon_key: StringName, title: String, description: String,
		width: float, custom_icon: Texture2D) -> Button:
	var button := OverlayItemButtonScene.instantiate() as Button
	button.custom_minimum_size = Vector2(width, ITEM_HEIGHT)
	button.add_theme_font_override("font", UITokens.dossier_font("sans_strong"))
	button.add_theme_font_size_override("font_size", ITEM_FONT_SIZE)
	var tip := tr(title) if description.is_empty() else "%s\n%s" % [tr(title), tr(description)]
	if custom_icon != null:
		button.icon = custom_icon
		button.text = tr(title)
		button.tooltip_text = tip
		button.expand_icon = true
		button.icon_max_width = SECONDARY_ICON_SIZE
	else:
		IconButton.apply_with_text(button, icon_key, tr(title), SECONDARY_ICON_SIZE, tip)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	UIAnimation.bind_tactile_button(button)
	return button


func _configure_filter_row(is_wide_catalog: bool) -> void:
	if _filter_row == null:
		return
	var show := is_wide_catalog and _mode_buttons.size() > 6
	_filter_row.visible = show
	if not show:
		return
	var labels := ["全部", "生态", "矿产"] if _category == Category.RESOURCES else ["全部", "植物", "动物"]
	for i in range(mini(_filter_buttons.size(), labels.size())):
		var btn := _filter_buttons[i]
		btn.text = labels[i]
		btn.set_pressed_no_signal(String(btn.get_meta(&"filter_key", "all")) == _filter_group)


func _on_filter_chip_pressed(key: String) -> void:
	_filter_group = key
	for btn in _filter_buttons:
		btn.set_pressed_no_signal(String(btn.get_meta(&"filter_key", "all")) == key)
	_apply_filter()


func _on_search_changed(_query: String) -> void:
	_apply_filter()


func _apply_filter() -> void:
	var needle := _search_input.text.strip_edges().to_lower() if _search_input != null else ""
	for button in _mode_buttons:
		if not is_instance_valid(button):
			continue
		var label := String(button.get_meta(&"overlay_title", button.text)).to_lower()
		var grp := String(button.get_meta(&"filter_group", "all"))
		var group_ok := _filter_group == "all" or grp == _filter_group
		button.visible = group_ok and (needle.is_empty() or label.contains(needle))
	_apply_secondary_geometry()


static func _biology_filter_group(signal_id: String, icon_key: String) -> String:
	var s := (signal_id + " " + icon_key).to_lower()
	for kw in ["animal", "livestock", "cattle", "sheep", "horse", "camel", "pig", "goat",
			"poultry", "deer", "game", "fish", "whale", "fur", "elephant", "yak", "llama", "fauna"]:
		if s.contains(kw):
			return "b"
	return "a"


func _release_search_focus() -> void:
	if _search_input != null and _search_input.has_focus():
		_search_input.release_focus()


func _clear_recent_row() -> void:
	_recent_buttons.clear()
	if _recent_row == null:
		return
	for child in _recent_row.get_children():
		_recent_row.remove_child(child)
		child.queue_free()
	_recent_row.visible = false
	if _recent_divider != null:
		_recent_divider.visible = false


func _rebuild_recent_row() -> void:
	if _recent_row == null:
		return
	var entries: Array = _recent_by_category.get(_category, [])
	if entries.is_empty():
		_recent_row.visible = false
		if _recent_divider != null:
			_recent_divider.visible = false
		return
	for raw in entries:
		var item: Dictionary = raw
		var req: Dictionary = item.get("request", {})
		var label := String(item.get("title", ""))
		var icon_key: StringName = item.get("icon_key", &"system.unknown")
		var custom_icon: Texture2D = item.get("custom_icon", null)
		var btn := _make_item_button(icon_key, label, "最近查看", 80.0, custom_icon)
		btn.custom_minimum_size = Vector2(80.0, 34.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.button_pressed = _active_request == req
		btn.pressed.connect(func() -> void:
			_activate(req, btn, label, icon_key, custom_icon)
		)
		_recent_row.add_child(btn)
		_recent_buttons.append(btn)
	_recent_row.visible = not _recent_buttons.is_empty()
	if _recent_divider != null:
		_recent_divider.visible = _recent_row.visible


func _record_recent(request: Dictionary, title: String, icon_key: StringName,
		custom_icon: Texture2D, category: int = -1) -> void:
	var target_category := _category if category < 0 else category
	if target_category != Category.RESOURCES and target_category != Category.BIOLOGY:
		return
	var list: Array = _recent_by_category.get(target_category, [])
	var next: Array = [{"request": request.duplicate(), "title": title,
		"icon_key": icon_key, "custom_icon": custom_icon}]
	for raw in list:
		var existing: Dictionary = raw
		if existing.get("request", {}) != request and next.size() < MAX_RECENT_ITEMS:
			next.append(existing)
	_recent_by_category[target_category] = next


func _activate(request: Dictionary, _source: Button, title: String = "",
		icon_key: StringName = &"system.unknown", custom_icon: Texture2D = null,
		recent_category: int = -1) -> void:
	# 再次点击当前已激活的图层直接退出（Toggle-Off），保持二级选单开启方便继续切换。
	if _active_request == request:
		_on_clear_pressed()
		return
	_active_request = request.duplicate()
	var target_category := _category if recent_category < 0 else recent_category
	_record_recent(request, title, icon_key, custom_icon, target_category)
	for button in _mode_buttons:
		if is_instance_valid(button):
			button.button_pressed = button.get_meta(&"overlay_request", {}) == _active_request
	var is_wide_catalog := _category == Category.RESOURCES or _category == Category.BIOLOGY
	if is_wide_catalog and _mode_buttons.size() >= RECENT_MIN_CATALOG_SIZE:
		_clear_recent_row()
		_rebuild_recent_row()
		_apply_secondary_geometry()
	_sync_primary_clear_visibility()
	overlay_requested.emit(_active_request.duplicate())


func _on_clear_pressed() -> void:
	var was_active := not _active_request.is_empty()
	_active_request.clear()
	for button in _mode_buttons:
		if is_instance_valid(button):
			button.button_pressed = false
	for button in _recent_buttons:
		if is_instance_valid(button):
			button.button_pressed = false
	_sync_primary_clear_visibility()
	if was_active:
		overlay_cleared.emit()
	else:
		overlay_cleared.emit()


func _sync_primary_clear_visibility() -> void:
	var active := not _active_request.is_empty()
	if _primary_clear_button != null:
		_primary_clear_button.visible = active
	if _close_button != null:
		_close_button.visible = true
		_close_button.text = "关闭图层" if active else "收起"


func _active_overlay_allowed() -> bool:
	if _active_request.is_empty() or not _enforce_discovery:
		return true
	var mode := int(_active_request.get("mode", OverlayMode.MODE.NONE))
	if mode == OverlayMode.MODE.RESOURCE_RESERVE:
		var resource_id := StringName(_active_request.get("resource_id", &""))
		for profile in ResourceProfileRegistry.ordered():
			if profile != null and profile.id == resource_id:
				return ResourceProfileRegistry.discovery_visible(profile, _technology_ids)
		return false
	if mode == OverlayMode.MODE.BIO_OCCUPANCY:
		var compiled: Dictionary = TechnologyCatalogScript.compile_native_catalog()
		return TechnologyCatalogScript.signal_named_by_completed_technologies(
			String(_active_request.get("signal_id", "")), _technology_ids, compiled)
	return true
