extends RefCounted

## Collapses MapOverlayToolbar's 76px vertical icon strip into a compact top-left
## trigger button in portrait viewports, reusing MobileDirectoryDrawer for all
## overlay categories (including Resources, Biology, and Military layers).

const ViewportProfileScript = preload("res://scripts/ui/viewport_profile.gd")
const MobileDirectoryDrawerScene := preload("res://scenes/ui/mobile/mobile_directory_drawer.tscn")
const TechnologyCatalogScript = preload("res://scripts/economy/technology_catalog.gd")

const PORTRAIT_FAB_WIDTH := 54.0


static func is_portrait_collapsed(toolbar: Control) -> bool:
	if toolbar == null or not toolbar.is_inside_tree():
		return false
	var prof := ViewportProfileScript.from_control(toolbar)
	return bool(prof.get("portrait", false))


static func primary_safe_width(toolbar) -> float:
	if is_portrait_collapsed(toolbar):
		return PORTRAIT_FAB_WIDTH + UITokens.ARCHIVE_EDGE_INSET + UITokens.SPACE_SM
	var col_w: float = float(toolbar._primary_panel.size.x) \
		if toolbar._primary_panel != null and float(toolbar._primary_panel.size.x) > 0.0 \
		else float(toolbar.COLUMN_WIDTH)
	return maxf(float(toolbar.COLUMN_WIDTH), col_w) + UITokens.ARCHIVE_EDGE_INSET + UITokens.SPACE_MD


static func sync_mode(toolbar) -> void:
	if toolbar == null or toolbar._primary_panel == null:
		return
	var collapsed := is_portrait_collapsed(toolbar)
	var fab := toolbar.get_node_or_null("PortraitFab") as Button
	if fab != null:
		fab.visible = collapsed and not toolbar._board_obscured
		var has_active: bool = toolbar.has_active_overlay()
		IconButton.apply(fab, &"hud.overlay.geography", 30,
			"地图图层（已开启）" if has_active else "地图图层", true, has_active)
	if collapsed:
		toolbar._primary_panel.visible = false
		if toolbar._secondary_panel != null:
			toolbar._secondary_panel.visible = false
	elif not toolbar._board_obscured:
		toolbar._primary_panel.visible = true


static func bind_fab(toolbar) -> void:
	var fab := toolbar.get_node_or_null("PortraitFab") as Button
	if fab == null:
		return
	fab.focus_mode = Control.FOCUS_NONE
	fab.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	UIAnimation.bind_tactile_button(fab)
	fab.pressed.connect(func() -> void:
		open_mobile_drawer(toolbar, toolbar.Category.NONE))
	sync_mode(toolbar)


static func build_drawer_items(toolbar, initial_category: int) -> Array:
	var items: Array = []
	var cat_titles := {
		toolbar.Category.GEOGRAPHY: "地理与气候",
		toolbar.Category.RESOURCES: "资源储量",
		toolbar.Category.BIOLOGY: "生物分布",
		toolbar.Category.TAX: "国家与经济",
		toolbar.Category.MILITARY: "军事视角",
	}
	if initial_category == toolbar.Category.NONE:
		items.append({"id": &"__cat_res__", "label": "资源储量图层 ›", "badge": "目录", "icon_key": &"hud.overlay.resources"})
		items.append({"id": &"__cat_bio__", "label": "生物分布图层 ›", "badge": "目录", "icon_key": &"hud.overlay.biology"})
	var sections := [
		[toolbar.Category.GEOGRAPHY, toolbar.GEOGRAPHY_MODES + toolbar.CLIMATE_MODES],
		[toolbar.Category.TAX, [
			[OverlayMode.MODE.ADMIN_DISTRICTS, &"metric.territory", "行政区划"],
			[OverlayMode.MODE.CELL_GDP, &"metric.treasury", "GDP"],
			[OverlayMode.MODE.POPULATION_DENSITY, &"population.crowd", "人口密度"],
			[OverlayMode.MODE.SATISFACTION, &"population.heart", "满意度"],
			[OverlayMode.MODE.AGRICULTURE_OUTPUT, &"economy.building.farm", "农业产量"],
			[OverlayMode.MODE.INDUSTRY_OUTPUT, &"economy.building.factory", "工业产量"],
		]],
	]
	if initial_category == toolbar.Category.RESOURCES:
		items.append({"id": &"__hdr_res__", "label": "资源储量", "section_header": true})
		for profile in ResourceProfileRegistry.ordered():
			if profile == null or (toolbar._enforce_discovery and not ResourceProfileRegistry.discovery_visible(profile, toolbar._technology_ids)):
				continue
			var req := {"mode": OverlayMode.MODE.RESOURCE_RESERVE, "resource_id": profile.id}
			items.append({
				"id": StringName("res:" + String(profile.id)),
				"label": profile.display_name,
				"badge": "当前" if toolbar._active_request == req else "",
				"icon_key": ResourceProfileRegistry.icon_key(profile),
				"active": toolbar._active_request == req,
				"request": req,
				"category": toolbar.Category.RESOURCES,
			})
	elif initial_category == toolbar.Category.BIOLOGY:
		items.append({"id": &"__hdr_bio__", "label": "生物分布", "section_header": true})
		var compiled: Dictionary = TechnologyCatalogScript.compile_native_catalog() if toolbar._enforce_discovery else {}
		for entry in ResearchSignalCatalog.occupancy_overlay_entries():
			var sig_id := StringName(entry.get("id", &""))
			if toolbar._enforce_discovery and not TechnologyCatalogScript.signal_named_by_completed_technologies(String(sig_id), toolbar._technology_ids, compiled):
				continue
			var req := {"mode": OverlayMode.MODE.BIO_OCCUPANCY, "signal_id": sig_id}
			items.append({
				"id": StringName("bio:" + String(sig_id)),
				"label": String(entry.get("display_name", String(sig_id))),
				"badge": "当前" if toolbar._active_request == req else "",
				"icon_key": StringName(String(entry.get("icon_key", "ecology.growth"))),
				"active": toolbar._active_request == req,
				"request": req,
				"category": toolbar.Category.BIOLOGY,
			})
	else:
		for sec in sections:
			var sec_cat: int = int(sec[0])
			if initial_category != toolbar.Category.NONE and sec_cat != initial_category:
				continue
			items.append({"id": StringName("__hdr_%d__" % sec_cat), "label": String(cat_titles.get(sec_cat, "图层")), "section_header": true})
			for mode_entry in sec[1]:
				var req := {"mode": int(mode_entry[0])}
				items.append({
					"id": StringName("mode:%d" % int(mode_entry[0])),
					"label": String(mode_entry[2]),
					"badge": "当前" if toolbar._active_request == req else "",
					"icon_key": mode_entry[1],
					"active": toolbar._active_request == req,
					"request": req,
					"category": sec_cat,
				})
	if initial_category in [toolbar.Category.NONE, toolbar.Category.MILITARY] \
			and is_instance_valid(toolbar._military_toolbar) \
			and toolbar._military_toolbar.has_method("layer_visibility"):
		var mil_avail: bool = bool(toolbar._military_toolbar.visible)
		if mil_avail:
			var vis: Dictionary = toolbar._military_toolbar.call("layer_visibility")
			var active_mode: int = toolbar._military_toolbar.current_mode()
			items.append({"id": &"__hdr_mil__", "label": "军事显示与图层", "section_header": true})
			for mode_idx in MilitaryMapToolbar.MODES.size():
				var mode_on := mode_idx == active_mode
				items.append({
					"id": StringName("mil_mode:%d" % mode_idx),
					"label": String(MilitaryMapToolbar.MODES[mode_idx]),
					"badge": "当前" if mode_on else "",
					"icon_key": MilitaryMapToolbar.MODE_ICONS[mode_idx],
					"active": mode_on,
					"military_mode_index": mode_idx,
				})
			for mitem in MilitaryMapToolbar.ITEMS:
				var lid: StringName = mitem["id"]
				var on := bool(vis.get(lid, bool(mitem.get("default", true))))
				items.append({
					"id": StringName("mil:" + String(lid)),
					"label": String(mitem["title"]),
					"badge": "显示" if on else "隐藏",
					"icon_key": mitem["icon"],
					"active": on,
					"military_layer_id": lid,
					"military_enabled": on,
				})
	if not items.is_empty() and toolbar.has_active_overlay():
		items.append({"id": &"__clear__", "label": "关闭当前地图图层", "badge": "重置", "icon_key": &"hud.overlay.clear"})
	return items


static func open_mobile_drawer(toolbar, initial_category: int) -> void:
	var host := ViewportProfileScript.modal_host_for(toolbar)
	if host == null:
		toolbar._set_category(toolbar.Category.NONE if toolbar._category == initial_category else initial_category)
		return
	if not is_instance_valid(toolbar._mobile_drawer):
		toolbar._mobile_drawer = MobileDirectoryDrawerScene.instantiate() as Control
		toolbar._mobile_drawer.name = "MobileDirectoryDrawer"
		toolbar._mobile_drawer.item_selected.connect(toolbar._on_mobile_drawer_selected)
		host.add_child(toolbar._mobile_drawer)
	var cat_titles := {
		toolbar.Category.GEOGRAPHY: "地理与气候",
		toolbar.Category.RESOURCES: "资源储量",
		toolbar.Category.BIOLOGY: "生物分布",
		toolbar.Category.TAX: "国家与经济",
		toolbar.Category.MILITARY: "军事视角",
	}
	var items := build_drawer_items(toolbar, initial_category)
	if items.is_empty():
		return
	var active_id := &""
	for it in items:
		if bool((it as Dictionary).get("active", false)):
			active_id = it["id"]
			break
	var title := "地图图层" if initial_category == toolbar.Category.NONE else String(cat_titles.get(initial_category, "地图图层"))
	toolbar._mobile_drawer.call("open_items", title, items, active_id, "left")
	toolbar.submenu_visibility_changed.emit(true)
