extends RefCounted

const KitStatusText = preload("res://scripts/ui/components/colonization_kit_status_text.gd")
const PreviewCards = preload("res://scripts/ui/components/colonization_preview_cards.gd")
const PortraitLayout = preload("res://scripts/ui/components/colonization_portrait_layout.gd")
const TouchValueFieldScript = preload("res://scripts/ui/components/touch_value_field.gd")
const TouchInspectable = preload("res://scripts/ui/components/touch_inspectable.gd")
const ViewportProfile = preload("res://scripts/ui/viewport_profile.gd")

static func _ensure_touch_bindings(host) -> void:
	if not host.TouchUI.is_touch():
		return
	if host._population != null and host._population.get_line_edit().get_node_or_null("TouchValueField") == null:
		var field := TouchValueFieldScript.new()
		field.attach(host._population, {
			"title": "外派定居人数",
			"show_modes": false,
			"allow_negative": false,
			"commit": func(text: String, _m: int) -> void:
				if text.is_valid_int() or text.is_valid_float():
					host._population.value = clampf(text.to_float(),
						host._population.min_value, host._population.max_value),
		})
	if host._start != null:
		TouchInspectable.bind_disabled_reason(host._start, "暂不可出发")

static func _layout_left_panel(host) -> void:
	if not host.is_inside_tree():
		return
	_ensure_touch_bindings(host)
	var touch: bool = host.TouchUI.is_touch()
	var viewport_size := ViewportProfile.safe_size_for(host)
	host.MapWorkflow.sync_map_pick_pill(host)
	if host._state.map_pick_collapsed: return
	if PortraitLayout.apply_portrait_if_needed(host, viewport_size, touch): return
	host.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var top_y := 8.0 if touch else (PlayerTopBar.BAR_HEIGHT + 4.0)
	host.position = Vector2(UITokens.ARCHIVE_EDGE_INSET, top_y)
	var ratio = 0.48 if touch else 0.38
	var target_w = roundf(viewport_size.x * ratio)
	var compact_viewport = viewport_size.x < UITokens.ARCHIVE_BREAKPOINT_COMPACT
	if not touch:
		if compact_viewport:
			target_w = minf(maxf(target_w, 540.0), viewport_size.x - UITokens.ARCHIVE_EDGE_INSET * 2.0)
		else:
			target_w = clampf(target_w, 540.0, 680.0)
	if touch:
		target_w = clampf(target_w, 480.0, maxf(320.0, viewport_size.x - UITokens.ARCHIVE_EDGE_INSET * 2.0))
	var picking_map := touch and bool(host._target_picking or host._source_picking)
	var body = host.get_node("%Body") as BoxContainer
	var footer = host.get_node_or_null("Margin/Root/Footer") as Control
	body.visible = not picking_map
	if footer != null:
		footer.visible = not picking_map
	if picking_map and host._state.source_filter_scroll != null:
		host._state.source_filter_scroll.visible = false
	var bottom_reserve := UITokens.ARCHIVE_EDGE_INSET if touch \
		else (CountryActionBar.BAR_HEIGHT + UITokens.ARCHIVE_EDGE_INSET)
	var full_h := maxf(0.0, viewport_size.y - host.position.y - bottom_reserve)
	host.size = Vector2(minf(target_w, 520.0) if picking_map else target_w,
		118.0 if picking_map else full_h)
	var narrow = host.size.x < 520.0
	var compact_height = full_h < 620.0
	var ultra_short = full_h < 480.0
	body.vertical = narrow
	host._state.population_label.visible = false
	host._population_row.add_theme_constant_override("separation", 4 if (narrow or compact_height) else 6)
	host._apply_narrow_density(compact_viewport or picking_map)
	if compact_height and not compact_viewport and not picking_map:
		var root_box = host.get_node_or_null("Margin/Root") as VBoxContainer
		if root_box != null:
			root_box.add_theme_constant_override("separation", 2)
		body.add_theme_constant_override("separation", 6)
	var outer_margin = host.get_node_or_null("Margin") as MarginContainer
	if outer_margin != null:
		var pad_v := 2 if ultra_short else (3 if compact_height else 6)
		outer_margin.add_theme_constant_override("margin_top", pad_v)
		outer_margin.add_theme_constant_override("margin_bottom", pad_v)
	var close_btn = host.get_node_or_null("%CloseButton") as Button
	if close_btn != null:
		close_btn.custom_minimum_size = Vector2(32.0, 32.0) if compact_height else Vector2(36.0, 36.0)
	if host._state.resource_lens_button != null:
		host._state.resource_lens_button.custom_minimum_size.y = 28.0 if compact_height else 32.0
	for pop_btn in [host._state.min_population_button, host._state.half_population_button, host._state.max_population_button]:
		if pop_btn != null:
			pop_btn.custom_minimum_size.y = 28.0 if compact_height else 32.0
	if host._start != null:
		host._start.custom_minimum_size.y = 34.0 if ultra_short else (36.0 if compact_height else 40.0)
	if picking_map:
		var tools = host.get_node_or_null("%Tools") as Control
		if tools != null:
			tools.visible = false
	var list_pane = host.get_node("%ListPane") as Control
	var preview_scroll = host.get_node("%PreviewScroll") as Control
	var list_ratio := 0.42 if narrow else 0.47
	if not narrow and not touch:
		# Keep the family list readable while assigning most extra width to details.
		var width_fraction := clampf(inverse_lerp(540.0, 680.0, host.size.x), 0.0, 1.0)
		list_ratio = lerpf(0.44, 0.34, width_fraction)
	list_pane.size_flags_stretch_ratio = list_ratio
	preview_scroll.size_flags_stretch_ratio = 1.0 - list_ratio
	host.TargetProspect.paint(host)

static func _apply_narrow_density(host, narrow: bool) -> void:
	var root = host.get_node_or_null("Margin/Root") as VBoxContainer
	if root != null:
		root.add_theme_constant_override("separation", 2 if narrow else 4)
	var tools = host.get_node_or_null("%Tools") as Control
	if tools != null:
		tools.visible = not narrow
	var route = host.get_node_or_null("%RouteStepper") as Control
	if route != null:
		route.add_theme_constant_override("margin_top", 0)
		route.add_theme_constant_override("margin_bottom", 0)
	var body = host.get_node_or_null("%Body") as BoxContainer
	if body != null:
		body.add_theme_constant_override("separation", 6 if narrow else 10)
	var identity_margin = host.get_node_or_null(
		"%PreviewIdentityCard/Margin") as MarginContainer
	if identity_margin != null:
		identity_margin.add_theme_constant_override("margin_top", 0)
		identity_margin.add_theme_constant_override("margin_bottom", 0)
	var quick_margin = host.get_node_or_null(
		"%PreviewQuickRead/Margin") as MarginContainer
	if quick_margin != null:
		quick_margin.add_theme_constant_override("margin_top", 3 if narrow else 5)
		quick_margin.add_theme_constant_override("margin_bottom", 3 if narrow else 5)


static func _sync_quote_rows(host, quotes: Array, keep_population: int) -> bool:
	host._remove_note_children()
	var keep = {}
	var restored = false
	for quote_value in quotes:
		var quote: Dictionary = quote_value.duplicate(true)
		var handle = int(quote.get("family_handle", 0))
		var key = host._quote_key(quote)
		keep[key] = true
		var local: Dictionary = host._local_families.get(key, {})
		for field in ["display_name", "population", "cash_claim", "owned_buildings", "prestige_level"]:
			if local.has(field):
				quote[field] = local[field]
		if not host._local_families.has(key) and host._controller.has_method("get_family_snapshot"):
			var identity: Dictionary = host._controller.get_family_snapshot(handle)
			quote["display_name"] = identity.get("family_name", quote.get("display_name", "家族"))
		var maximum = int(quote.get("maximum_population", 0))
		var row = host._quote_row_refs.get(key) as Button
		if row == null or not is_instance_valid(row):
			row = host.FamilyRowScene.instantiate() as Button
			row.pressed.connect(host._on_reusable_quote_pressed.bind(row))
			row.mouse_entered.connect(host._on_row_preview_entered.bind(row))
			row.mouse_exited.connect(host._on_row_preview_exited.bind(row))
			row.focus_entered.connect(host._on_row_preview_entered.bind(row))
			host._list.add_child(row)
			host._quote_row_refs[key] = row
		row.set_meta("quote", quote)
		var local_people = int(quote.get("population", 0))
		var prestige_level = int(quote.get("prestige_level", 0))
		var caravan := int(quote.get("family_handle", 0)) == 0
		var dispatch_text := ("平民移民 · 可移 %s 人" if caravan else "可派 %s 人") % \
			UITokens.format_compact_number_cn(float(maximum), 0)
		row.set_compact_summary({
			"name": String(quote.get("display_name", "家族")),
			"population": local_people,
			"population_tooltip": "",
			"prestige_level": prestige_level,
			"icon": "population.crowd" if caravan else ("family.workspace.crest" if prestige_level >= 1 else "family.house"),
			"accent": UITokens.DOSSIER_VERDIGRIS if caravan else (UITokens.DOSSIER_OXBLOOD if prestige_level >= 3 else UITokens.DOSSIER_BRASS),
			"bar_ratio": clampf(float(maximum) / float(maxi(local_people, 1)), 0.0, 1.0),
			"bar_color": UITokens.DOSSIER_VERDIGRIS if maximum > 0 else UITokens.DOSSIER_OXBLOOD,
			"effect": dispatch_text,
		})
		row.disabled = maximum <= 0
		var selected = not host._selected_quote.is_empty() and host._quote_key(host._selected_quote) == key
		row.call("set_selected_state", selected)
		if selected:
			host._selected_quote = quote.duplicate(true)
			var source_index = host._source_city.get_item_index(int(quote.get("source_cell", -1)))
			if source_index >= 0:
				host._source_city.select(source_index)
			var editor = host._population.get_line_edit()
			if not host._population.has_focus() and not editor.has_focus():
				set_party(host._population, keep_population, maximum)
			restored = maximum > 0
	for handle in host._quote_row_refs.keys():
		if not keep.has(handle):
			var row = host._quote_row_refs[handle] as Node
			host._list.remove_child(row)
			row.queue_free()
			host._quote_row_refs.erase(handle)
	host._apply_list_filter_sort()
	return restored


static func _show_expeditions(host) -> void:
	host._state.reset_source_read()
	if host._current_tab != "expeditions":
		host._current_tab = "expeditions"
		host._plans.leave_comparison()
	host._title.text = "派遣进展"
	if host._tabs != null:
		host._tabs.select_tab("expeditions")
	for filter in [host._state.source_filter_scroll, host._state.source_filter_bar]:
		if filter != null:
			filter.visible = false
	host.TargetProspect.paint(host)
	host._hover_timer.stop()
	host._hover_family = ""
	host._discard_quote_rows()
	host._update_start_enabled()
	if host._controller == null:
		host._clear_list()
		host._expeditions_identity = ""
		host._set_busy_status(false)
		return
	var page = host._expedition_page()
	if ColonizationPlannerPanel.PlannerLists.redirect_empty_roster(host, page): return
	page = host._filter_expedition_page(page)
	host._economy_busy = bool(page.get("busy", false))
	if not bool(page.get("ok", false)):
		var code = String(page.get("code", "command_rejected"))
		if page.get("read_view_pending", false) or host._transient_query_failure(code, page):
			host._economy_busy = true
			host._set_busy_status(true)
			if host._has_expedition_rows():
				return
			host._clear_list()
			host._expeditions_identity = ""
			host._add_note(EconomyStatusCopy.BUSY, UITokens.ARCHIVE_INK_MUTED)
			return
		host._clear_list()
		host._expeditions_identity = ""
		host._set_busy_status(host._economy_busy)
		host._add_note(host._reason_text(code), UITokens.RISK)
		return
	var identity = host._expeditions_identity_of(page)
	if identity == host._expeditions_identity and host._has_expedition_rows():
		host._set_busy_status(host._economy_busy)
		host._refresh_expedition_detail()
		return
	host._expeditions_identity = identity
	host._set_busy_status(host._economy_busy)
	var handles: PackedInt64Array = page.get("expedition_handles", PackedInt64Array())
	if handles.is_empty():
		host._clear_list()
		host._selected_expedition = 0
		host._expedition_cancel.visible = false
		host._show_preview_cards(false, false, false, false, false)
		if host._economy_busy:
			host._add_note(EconomyStatusCopy.BUSY, UITokens.ARCHIVE_INK_MUTED)
		else:
			host._add_note("活动开拓队：无", UITokens.ARCHIVE_INK_MUTED)
		return
	host._sync_expedition_rows(page)
	host._set_busy_status(false)
	if not host._expedition_row_refs.has(host._selected_expedition):
		host._selected_expedition = int(handles[0])
	host._refresh_expedition_detail()
	if host.is_inside_tree() and not host.get_viewport().gui_get_focus_owner():
		(host._expedition_row_refs[host._selected_expedition].get_child(0) as Button).grab_focus()


static func _sync_expedition_rows(host, page: Dictionary) -> void:
	host._remove_note_children()
	var handles: PackedInt64Array = page.get("expedition_handles", PackedInt64Array())
	var families: PackedInt64Array = page.get("family_handles", PackedInt64Array())
	var populations: PackedInt64Array = page.get("populations", PackedInt64Array())
	var dues: PackedInt64Array = page.get("due_days", PackedInt64Array())
	var states: PackedInt32Array = page.get("states", PackedInt32Array())
	var keep = {}
	for index in range(handles.size()):
		var expedition_handle = int(handles[index])
		keep[expedition_handle] = true
		var family_handle = int(families[index]) if index < families.size() else 0
		var view: Dictionary = host._family_view_for(family_handle,
			int(populations[index]) if index < populations.size() else 0)
		var state = int(states[index]) if index < states.size() else 0
		var returning = state == 3
		var row_wrap = host._expedition_row_refs.get(expedition_handle) as HBoxContainer
		var row: Button
		if row_wrap == null or not is_instance_valid(row_wrap):
			row_wrap = UIControlParts.h_box_container()
			row_wrap.add_theme_constant_override("separation", UITokens.SPACE_SM)
			row = host.FamilyRowScene.instantiate() as Button
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.toggle_mode = true
			row.pressed.connect(host._on_reusable_expedition_pressed.bind(row))
			row_wrap.add_child(row)
			host._list.add_child(row_wrap)
			host._expedition_row_refs[expedition_handle] = row_wrap
		else:
			row = row_wrap.get_child(0) as Button
		row.set_meta("expedition_handle", expedition_handle)
		row.focus_neighbor_right = row.get_path_to(host._expedition_cancel)
		var party_people = int(populations[index]) if index < populations.size() else 0
		var state_label = host._state_text(state)
		var sources: PackedInt32Array = page.get("source_cells", PackedInt32Array())
		var targets: PackedInt32Array = page.get("target_cells", PackedInt32Array())
		var route_text = "%s 至 %s" % [
			host._cell_name(int(sources[index])) if index < sources.size() else "出发地",
			host._cell_name(int(targets[index])) if index < targets.size() else "目的地"]
		row.set_compact_summary({
			"name": String(view.get("display_name", "家族")),
			"population": party_people,
			"icon": "economy.building" if state == 4 else "action.history",
			"accent": UITokens.DOSSIER_BRASS if state == 4 else UITokens.DOSSIER_VERDIGRIS,
			"tag_text": state_label,
			"tag_color": UITokens.DOSSIER_OXBLOOD if returning else (
				UITokens.DOSSIER_BRASS if state == 4 else UITokens.DOSSIER_VERDIGRIS),
			"bar_ratio": 0.0,
			"bar_color": UITokens.DOSSIER_BRASS if state == 4 else UITokens.DOSSIER_VERDIGRIS,
			"badges": [{
				"text": state_label,
				"accent": UITokens.WARN if returning else UITokens.ACCENT,
			}],
			"effect": "%s  %s" % [state_label, route_text],
			"tooltip": host._expedition_row_tooltip(expedition_handle, state,
				int(dues[index]) if index < dues.size() else -1),
		})
		var anonymous_populations: PackedInt64Array = page.get(
			"anonymous_populations", PackedInt64Array())
		row.set_meta("expedition_view", {"name": String(view.get("display_name", "家族")),
			"population": int(populations[index]) if index < populations.size() else 0,
			"anonymous_population": int(anonymous_populations[index]) \
				if index < anonymous_populations.size() else 0,
			"state": state, "due_day": int(dues[index]) if index < dues.size() else -1})
	var stale: Array = []
	for handle_value in host._expedition_row_refs.keys():
		if not keep.has(handle_value):
			stale.append(handle_value)
	for handle_value in stale:
		var stale_wrap = host._expedition_row_refs[handle_value] as Node
		host._expedition_row_refs.erase(handle_value)
		if stale_wrap != null and is_instance_valid(stale_wrap):
			stale_wrap.queue_free()
	var focus_rows: Array[Button] = []
	for handle in handles:
		focus_rows.append(host._expedition_row_refs[int(handle)].get_child(0) as Button)
	host._wire_row_focus(focus_rows)


static func _refresh_expedition_detail(host) -> void:
	if not host._expedition_row_refs.has(host._selected_expedition):
		return
	for handle in host._expedition_row_refs:
		(host._expedition_row_refs[handle].get_child(0) as Button).call(
			"set_selected_state", handle == host._selected_expedition)
	var row = host._expedition_row_refs[host._selected_expedition].get_child(0) as Button
	var view: Dictionary = row.get_meta("expedition_view", {})
	var snap: Dictionary = {}
	if host._controller.has_method("get_family_expedition_snapshot"):
		snap = host._controller.get_family_expedition_snapshot(host._selected_expedition)
	var state = int(snap.get("state", view.get("state", 0)))
	var people = int(snap.get("population", view.get("population", 0)))
	host._expedition_cancel.visible = true
	host._expedition_cancel.disabled = state == 3
	host._expedition_cancel.text = "取消筹备" if state == 4 else "召回队伍"
	host._expedition_cancel.tooltip_text = "队伍已在返程" if state == 3 else (
		"取消筹备，退回已购物资" if state == 4 else "队伍将按当前行程返程")
	host._expedition_cancel.focus_neighbor_top = host._expedition_cancel.get_path_to(row)
	host._preview_title.text = String(view.get("name", "家族"))
	var anonymous_people = int(snap.get("anonymous_population", view.get("anonymous_population", 0)))
	var family_people = int(snap.get("family_population", maxi(0, people - anonymous_people)))
	if family_people <= 0:
		host._preview_metrics.text = "移民队 %s 人（无家族）" % \
			UITokens.format_compact_number_cn(float(people), 0)
	elif anonymous_people > 0:
		host._preview_metrics.text = "队伍 %s 人 · 族人 %s · 平民 %s" % [
			UITokens.format_compact_number_cn(float(people), 0),
			UITokens.format_compact_number_cn(float(family_people), 0),
			UITokens.format_compact_number_cn(float(anonymous_people), 0)]
	else:
		host._preview_metrics.text = "派遣 %s 人" % UITokens.format_compact_number_cn(float(people), 0)
	host._preview_effects.text = host._preparing_missing_text(host._selected_expedition, state, snap, false)
	var due = int(snap.get("due_day", view.get("due_day", -1)))
	host._state.preview_route.text = "%s抵达" % WorldClock.date_text_for_day(due) if state != 4 and due >= 0 else ""
	host._paint_expedition_card(host._preview_title.text, host._preview_metrics.text,
		host._preview_effects.text, host._state.preview_route.text)
	host._state.preview_state_pill.text = host._state_text(state)
	host._state.route_ready_pill.text = host._state_text(state)
	host._state.route_ready_pill.visible = false
	(host.get_node("%RouteCardTitle") as Label).text = "筹备进展" if state == 4 else "行程状态"
	var facts: Array = []
	if snap.has("source_cell"):
		facts.append({"id": "source", "title": "出发地", "value": host._cell_name(int(snap.source_cell)), "icon": "metric.territory"})
	if snap.has("target_cell"):
		facts.append({"id": "target", "title": "目的地", "value": host._cell_name(int(snap.target_cell)), "icon": "system.target"})
	if not host._state.preview_route.text.is_empty():
		facts.append({"id": "due", "title": "预计抵达", "value": host._state.preview_route.text, "icon": "family.metric.time"})
	host._state.route_facts.set_facts(facts)
	host._state.route_facts.visible = not facts.is_empty()
	var meters: Array = []
	if state == 4:
		var bridge = int(snap.get("kit_bridge_required_units", 0))
		var materials = int(snap.get("kit_material_required_units", 0))
		var missing_bridge = int(snap.get("kit_bridge_missing_units", 0))
		var missing_materials = int(snap.get("kit_material_missing_units", 0))
		var topup_missing = maxi(0, int(snap.get("kit_topup_missing_units", 0)))
		var effective = KitStatusText._effective_missing_units(
			bridge, missing_bridge, materials, missing_materials, topup_missing)
		for data in [["total", "总进度", bridge + materials, int(effective.total)],
				["bridge", "旅途补给", bridge, int(effective.bridge)], ["materials", "开工建材", materials, int(effective.materials)]]:
			if int(data[2]) > 0:
				var percent = KitStatusText._stock_percent(int(data[2]), int(data[3]))
				meters.append({"id": data[0], "label": data[1], "value": float(percent) / 100.0,
					"value_text": "%d%%" % percent, "accent": UITokens.DOSSIER_BRASS})
	host._preview_meters.visible = not meters.is_empty()
	host._preview_meters.set_meters(meters)


static func _show_family_preview(host, quote: Dictionary, hovering: bool = false) -> void:
	if host._preview_title == null:
		return
	(host.get_node("%RouteCardTitle") as Label).text = "行程与开工包"
	host._state.route_ready_pill.visible = true
	host._preview_family = int(quote.get("family_handle", 0))
	if quote.is_empty():
		host._preview_title.text = ""
		host._preview_metrics.text = ""
		host._preview_traits.text = ""
		host._preview_preferences.text = ""
		host._preview_effects.text = ""
		host._state.preview_route.text = ""
		var meters = host.get_node_or_null("%PreviewMeters") as Control
		if meters != null:
			meters.visible = false
		host._paint_waiting_guide()
		return
	host._state.preview_hovering = hovering
	host._preview_title.text = String(quote.get("display_name", "家族"))
	var meters = host.get_node_or_null("%PreviewMeters") as Control
	if meters != null:
		meters.visible = false
	var preview_source = int(quote.get("source_cell", host._source_filter))
	var key = host._quote_key(quote)
	var preview: Dictionary = host._preview_cache.get(key, {})
	if preview.is_empty():
		if host._preview_family == 0:
			# 无家族移民没有家族档案可读，摘要直接用报价口径。
			preview = {"ok": true, "traits": {},
				"branch": {"populations": int(quote.get("maximum_population", 0)),
					"owned_buildings": "—", "cash_claims": 0}}
		elif host._controller != null and host._controller.has_method("get_family_dispatch_preview"):
			preview = host._controller.get_family_dispatch_preview(host._preview_family, preview_source)
		else:
			preview = {"ok": true, "traits": {}}
			if host._controller != null and host._controller.has_method("get_family_traits"):
				preview["traits"] = host._controller.get_family_traits(host._preview_family)
	var preview_pending := PreviewCards._is_preview_pending(preview)
	if bool(preview.get("ok", false)) and not preview_pending:
		host._preview_cache[key] = preview
		host._clear_pending_quote_reads(&"preview")
	elif preview_pending:
		host._schedule_preview_retry()
		if not bool(preview.get("ok", false)):
			preview = {"ok": true, "branch": {},
				"traits": {"read_view_pending": true},
				"effects": {"read_view_pending": true},
				"read_view_pending": true}
	if not bool(preview.get("ok", false)):
		host._preview_metrics.text = String(preview.get("message", "当地分支详情暂不可用。"))
		host._preview_traits.text = ""
		host._preview_preferences.text = ""
		host._preview_effects.text = ""
		host._state.preview_route.text = ""
		host._paint_waiting_guide()
		return
	var branch: Dictionary = preview.get("branch", {})
	if host._preview_family == 0:
		host._preview_metrics.text = "当地平民 %s 人 · 可移 %s 人
不带家族：落地后仍是本地无家族人口
不占目的地家族名额，也不产生族人" % [
			UITokens.format_compact_number_cn(float(quote.get("population", 0)), 0),
			UITokens.format_compact_number_cn(float(quote.get("maximum_population", 0)), 0)]
	else:
		var residents := int(branch.get("populations", quote.get("population", 0)))
		host._preview_metrics.text = "当地族人 %s · 可派 %s
威望 %s · 全族产业 %s
全族资金归属 %s" % [
			UITokens.format_compact_number_cn(residents, 0) if residents > 0 else "—",
			UITokens.format_compact_number_cn(float(quote.get("maximum_population", 0)), 0),
			str(branch.get("prestige_levels", quote.get("prestige_level", "—"))),
			str(branch.get("owned_buildings", quote.get("owned_buildings", "—"))),
			UITokens.format_compact_number_cn(float(branch.get("cash_claims", quote.get("cash_claim", 0))) / 10000.0, 2)]
	var traits: Dictionary = preview.get("traits", {})
	# 只替换预览副本的显示列，原始偏好仍由原生家族运行时持有。
	traits = traits.duplicate()
	var behavior_preferences = PackedStringArray()
	var visible_preferences = PackedStringArray()
	for behavior: Dictionary in preview.get("behavior_rows", []):
		var preference := String(behavior.get("name", ""))
		behavior_preferences.append(preference)
		var availability := String(behavior.get("availability_text", ""))
		if not availability.is_empty():
			preference += "（%s）" % availability
		visible_preferences.append(preference)
	traits["behavior_selector_display_names"] = behavior_preferences
	# 面板只展示最显著的几项偏好，需要可用性、轴与权重，不能只有名字。
	traits["behavior_rows"] = preview.get("behavior_rows", [])
	var effects: Dictionary = preview.get("effects", {})
	# 分支效果是即时读取的优先来源。暂停或发布帧尚未到达时，
	# 用家族档案中已编译的效果清单保持决策信息完整。
	var branch_effect_names: PackedStringArray = effects.get("effect_display_names", PackedStringArray())
	if not bool(effects.get("ok", true)) or branch_effect_names.is_empty():
		effects = effects.duplicate(true)
		if PreviewCards._is_read_pending(traits):
			effects["read_view_pending"] = true
		effects["effect_display_names"] = traits.get("effect_display_names", PackedStringArray())
		effects["effect_descriptions"] = traits.get("bound_effect_descriptions",
		traits.get("descriptions", PackedStringArray()))
		effects["effect_current_descriptions"] = effects.get("effect_descriptions", PackedStringArray())
	else:
		# 分支侧效果可能只返回当前绑定项，补入家族档案已编译的其余效果名称。
		effects = effects.duplicate(true)
		var all_effect_names: PackedStringArray = effects.get("effect_display_names", PackedStringArray())
		for trait_effect_name in traits.get("effect_display_names", PackedStringArray()):
			if not all_effect_names.has(String(trait_effect_name)):
				all_effect_names.append(String(trait_effect_name))
		effects["effect_display_names"] = all_effect_names
	effects = PreviewCards._merge_effect_ownership(effects, traits, branch, branch_effect_names)
	var row = host._quote_row_refs.get(host._quote_key(quote)) as ColonizationFamilyRow
	if row != null and not preview_pending:
		row.apply_preview_summary(traits, effects)
	var names: PackedStringArray = traits.get("display_names", PackedStringArray())
	var descriptions: PackedStringArray = traits.get("descriptions", PackedStringArray())
	var core: PackedByteArray = traits.get("core", PackedByteArray())
	var lines = PackedStringArray()
	for i in range(names.size()):
		lines.append("%s · %s
%s" % ["核心" if i < core.size() and core[i] != 0 else "附加",
			names[i], descriptions[i] if i < descriptions.size() else ""])
	host._preview_traits.text = "特性
" + "

".join(lines) if not lines.is_empty() else "特性：无"
	var preferences: PackedStringArray = visible_preferences
	host._preview_preferences.text = "行为偏好
" + "、".join(preferences) if not preferences.is_empty() else ""
	var effect_names: PackedStringArray = effects.get("effect_display_names", PackedStringArray())
	var effect_copy: PackedStringArray = effects.get("effect_current_descriptions", effects.get("effect_descriptions", PackedStringArray()))
	lines.clear()
	for i in range(effect_names.size()):
		lines.append(String(effect_names[i]) + ("
" + String(effect_copy[i]) if i < effect_copy.size() else ""))
	host._preview_effects.text = "当地效果
" + "

".join(lines) if not lines.is_empty() else ""
	host._paint_identity_card(quote, branch, hovering, traits, effects)
	host._paint_trait_card(traits)
	host._paint_effect_card(effects if not effects.is_empty() else traits)
	ColonizationPlannerPanel.QuoteDetails.preview_route(host, quote, hovering)


static func _update_preview_route(host, quote: Dictionary) -> void:
	host._plans.preview(quote)
	if host._target_cell < 0:
		host._state.preview_route.text = ""
		host._paint_route_card(quote)
		return
	host._state.preview_route.text = "目的地 · %s
预计 %d 日抵达
%s" % [host._cell_name(host._target_cell),
		int(quote.get("travel_days", 1)), host._kit_summary_text(quote)]
	if bool(quote.get("kit_partial", false)):
		host._state.preview_route.text += "
" + ("物资不足，将先在源地筹备。" if bool(quote.get("kit_place_buildings", false)) else "仅携带当前可用的基础物资。")
	host._paint_route_card(quote)


static func _bind_atlas_shell(host) -> void:
	host._header_icon = host.get_node_or_null("%HeaderIcon") as IconBadge
	host._state.route_stepper = host.get_node_or_null("%RouteStepper") as Control
	host._state.source_pick_button = host.get_node_or_null("%SourcePickButton") as Button
	host._state.family_step_label = host.get_node_or_null("%FamilyStepLabel") as Label
	host._state.source_step_icon = host.get_node_or_null("%SourceStepIcon") as IconBadge
	host._state.family_step_icon = host.get_node_or_null("%FamilyStepIcon") as IconBadge
	host._state.target_step_icon = host.get_node_or_null("%TargetStepIcon") as IconBadge
	host._city_picker = host.get_node_or_null("%CityPickerPane") as Control
	host._state.city_cards_box = host.get_node_or_null("%CityCardsBox") as VBoxContainer
	host._state.population_slider = host.get_node_or_null("%PopulationSlider") as HSlider
	host._state.max_population_button = host.get_node_or_null("%MaxPopButton") as Button
	host._state.guide_card = host.get_node_or_null("%PreviewGuideCard") as Control
	host._state.guide_icon = host.get_node_or_null("%GuideIcon") as IconBadge
	host._state.guide_title = host.get_node_or_null("%GuideTitle") as Label
	host._state.guide_facts = host.get_node_or_null("%GuideFacts") as InspectorFactGrid
	host._state.guide_notes = host.get_node_or_null("%GuideNotes") as InspectorNoteList
	host._state.identity_card = host.get_node_or_null("%PreviewIdentityCard") as Control
	if host._state.identity_card != null:
		var frame = host.get_theme_stylebox("panel", &"MenuChapterNormal")
		if frame is StyleBoxTexture:
			var textured = (frame as StyleBoxTexture).duplicate() as StyleBoxTexture
			textured.modulate_color = Color(1.0, 0.985, 0.93, 0.98)
			host._state.identity_card.add_theme_stylebox_override("panel", textured)
	host._state.preview_crest = host.get_node_or_null("%PreviewCrest") as IconBadge
	host._state.preview_origin = host.get_node_or_null("%PreviewOriginSub") as Label
	host._state.preview_state_pill = host.get_node_or_null("%PreviewStatePill") as Label
	host._state.preview_trait_summary = host.get_node_or_null("%PreviewTraitSummary") as RichTextLabel
	host._state.preview_effect_summary = host.get_node_or_null("%PreviewEffectSummary") as RichTextLabel
	host._state.preview_facts = host.get_node_or_null("%PreviewFactGrid") as InspectorFactGrid
	host._preview_meters = host.get_node_or_null("%PreviewMeters") as InspectorMeterList
	host._state.detail_section = host.get_node_or_null("%PreviewDetailSection") as Control
	host._state.route_block = host.get_node_or_null("%RouteBlock") as Control
	host._state.route_card_icon = host.get_node_or_null("%RouteCardIcon") as IconBadge
	host._state.route_ready_pill = host.get_node_or_null("%RouteReadyPill") as Label
	host._state.route_facts = host.get_node_or_null("%RouteFactGrid") as InspectorFactGrid
	host._state.kit_badges = host.get_node_or_null("%KitBadges") as BadgeRow
	host._state.kit_prof_kicker = host.get_node_or_null("%KitProfKicker") as Label
	host._state.kit_prof_badges = host.get_node_or_null("%KitProfBadges") as BadgeRow
	host._state.route_notes = host.get_node_or_null("%RouteNotes") as InspectorNoteList
	host._state.source_filter_scroll = host.get_node_or_null("%SourceFilterScroll") as ScrollContainer
	host._state.source_filter_bar = host.get_node_or_null("%SourceFilterBar") as BoxContainer
	host._state.traits_block = host.get_node_or_null("%TraitsBlock") as Control
	host._state.traits_head = host.get_node_or_null("%TraitsHead") as Control
	host._state.traits_box = host.get_node_or_null("%TraitsVisualBox") as VBoxContainer
	host._state.trait_rows = host.get_node_or_null("%TraitRows") as ColonizationDetailRows
	host._state.pref_rows = host.get_node_or_null("%PrefRows") as ColonizationDetailRows
	host._state.effects_block = host.get_node_or_null("%EffectsBlock") as Control
	host._state.effects_head = host.get_node_or_null("%EffectsHead") as Control
	host._state.effects_box = host.get_node_or_null("%EffectsVisualBox") as VBoxContainer
	host._state.effect_rows = host.get_node_or_null("%EffectRows") as ColonizationDetailRows
	host._set_shell_icon(host._header_icon, &"family.house", UITokens.DOSSIER_OXBLOOD)
	host._set_shell_icon(host.get_node_or_null("%SearchIcon") as IconBadge, &"summary.overview", UITokens.DOSSIER_UMBER)
	host._set_shell_icon(host.get_node_or_null("%SortIcon") as IconBadge, &"trend.flat", UITokens.DOSSIER_UMBER)
	host._set_shell_icon(host._state.source_step_icon, &"metric.territory", UITokens.DOSSIER_VERDIGRIS)
	host._set_shell_icon(host._state.family_step_icon, &"family.house", UITokens.DOSSIER_BRASS)
	host._set_shell_icon(host._state.target_step_icon, &"system.target", UITokens.DOSSIER_BRASS)
	host._set_shell_icon(host.get_node_or_null("%CityPinIcon") as IconBadge, &"metric.territory", UITokens.DOSSIER_VERDIGRIS)
	host._set_shell_icon(host.get_node_or_null("%PopIcon") as IconBadge, &"family.metric.population", UITokens.DOSSIER_OXBLOOD)
	host._set_shell_icon(host._state.guide_icon, &"metric.territory", UITokens.DOSSIER_OXBLOOD)
	host._set_shell_icon(host.get_node_or_null("%TraitIcon") as IconBadge, &"family.workspace.preferences", UITokens.DOSSIER_OXBLOOD)
	host._set_shell_icon(host.get_node_or_null("%EffectIcon") as IconBadge, &"family.workspace.effects", UITokens.DOSSIER_VERDIGRIS)
	host._set_shell_icon(host.get_node_or_null("%TraitsCardIcon") as IconBadge, &"technology.milestone", UITokens.DOSSIER_OXBLOOD)
	host._set_shell_icon(host.get_node_or_null("%EffectsCardIcon") as IconBadge, &"ecology.growth", UITokens.DOSSIER_VERDIGRIS)
	host._set_shell_icon(host._state.route_card_icon, &"system.target", UITokens.DOSSIER_BRASS)
	if host._state.source_pick_button != null and not host._state.source_pick_button.pressed.is_connected(host._on_source_pick_pressed):
		host._state.source_pick_button.pressed.connect(host._on_source_pick_pressed)
	if host._state.population_slider != null and not host._state.population_slider.value_changed.is_connected(host._on_population_slider_changed):
		host._state.population_slider.value_changed.connect(host._on_population_slider_changed)
	if host._state.max_population_button != null and not host._state.max_population_button.pressed.is_connected(host._on_max_population_pressed):
		host._state.max_population_button.pressed.connect(host._on_max_population_pressed)
	if host._state.traits_box != null and host._state.trait_rows == null:
		host._state.trait_rows = host.DetailRowsScript.new()
		host._state.traits_box.add_child(host._state.trait_rows)
	if host._state.effects_box != null and host._state.effect_rows == null:
		host._state.effect_rows = host.DetailRowsScript.new()
		host._state.effects_box.add_child(host._state.effect_rows)
	host.TargetProspect.bind_controls(host)
	host._paint_waiting_guide()


static func _set_shell_icon(host, icon: IconBadge, key: StringName, accent: Color) -> void:
	if icon != null:
		icon.set_semantic(key, accent)


# Keep the authoritative limit for half/full presets. A saved intent can be
# temporarily above the limit, but must never become a smaller order by itself.
static func set_party(field: SpinBox, people: int, maximum: int) -> void:
	field.set_value_no_signal(field.min_value)
	field.allow_greater = people > maximum
	field.max_value = maxi(1, maximum)
	field.set_value_no_signal(maxi(1, people))

static func _sync_population_slider(host) -> void:
	if host._state.population_slider == null or host._population == null:
		return
	# Lowering the slider limit emits value_changed; do not feed it back as a user edit.
	host._state.population_slider.set_value_no_signal(host._state.population_slider.min_value)
	host._state.population_slider.min_value = host._population.min_value
	host._state.population_slider.max_value = maxf(host._population.min_value, host._population.max_value)
	host._state.population_slider.set_value_no_signal(host._population.value)


static func _refresh_route_stepper(host, source_name: String, family_name: String) -> void:
	if host._state.source_pick_button == null:
		return
	var stage = host.map_stage()
	host._state.source_pick_button.disabled = host._source_first
	if host._source_first or host._source_filter >= 0:
		host._state.source_pick_button.text = source_name
	elif host._source_picking:
		host._state.source_pick_button.text = "正在选出发城"
	else:
		host._state.source_pick_button.text = "从左侧选择出发地" if host._directory_mode else "点地图选出发城"
	host._state.source_pick_button.tooltip_text = "出发城已锁定" if host._source_first \
		else "也可直接点地图上的青绿环"
	if host._state.family_step_label != null:
		var waiting_family = host._selected_quote.is_empty()
		host._state.family_step_label.text = "待选世家" if waiting_family else family_name
		host._state.family_step_label.add_theme_color_override("font_color",
			UITokens.ARCHIVE_INK_MUTED if waiting_family else UITokens.DOSSIER_OXBLOOD)
	# 高亮当前这一步：地图点击就落在这里，玩家一眼能看出“现在点地图会发生什么”。
	host._tint_step(host._state.source_pick_button, stage == &"source", host._source_filter >= 0)
	host._tint_step(host._state.target_button, stage == &"target", host._target_cell >= 0)
	host._set_shell_icon(host._state.source_step_icon, &"metric.territory",
		UITokens.DOSSIER_BRASS if host._source_filter >= 0 else UITokens.DOSSIER_VERDIGRIS)
	host._set_shell_icon(host._state.family_step_icon, &"family.house",
		UITokens.DOSSIER_OXBLOOD if not host._selected_quote.is_empty() else UITokens.ARCHIVE_INK_MUTED)
	host._set_shell_icon(host._state.target_step_icon, &"system.target",
		UITokens.DOSSIER_BRASS if host._target_cell >= 0 else UITokens.ARCHIVE_INK_MUTED)
	host._state.family_step_icon.visible = host._state.family_step_label.visible


static func _tint_step(host, button: Button, active: bool, chosen: bool) -> void:
	if button == null:
		return
	var color = UITokens.DOSSIER_OXBLOOD if active else (
		UITokens.ARCHIVE_INK if chosen else UITokens.ARCHIVE_INK_MUTED)
	button.add_theme_color_override("font_color", color)
	button.add_theme_color_override("font_hover_color", color)
	button.add_theme_color_override("font_pressed_color", UITokens.DOSSIER_OXBLOOD)


static func _refresh_city_cards(host) -> void:
	if host._state.city_cards_box == null or host._source_city == null:
		return
	var show_picker = host._current_tab == "quotes" and not host._source_first and not host._directory_mode \
		and host._source_city.item_count > 1 and (host._source_filter < 0 or host._source_picking)
	if host._city_picker != null:
		host._city_picker.visible = show_picker
	if not show_picker:
		return
	var prompt = host.get_node_or_null("%CityPromptLabel") as Label
	if prompt != null:
		prompt.text = "正在地图上点选出发城，也可点击卡片" if host._source_picking \
			else "选择地图上的青绿环或下方城市卡片"
	if host._state.city_cards_identity != host._source_cities_identity:
		host._state.city_cards_identity = host._source_cities_identity
		for child in host._state.city_cards_box.get_children():
			host._state.city_cards_box.remove_child(child)
			child.queue_free()
		host._state.city_card_buttons.clear()
		for index in range(1, host._source_city.item_count):
			var card = host.FamilyRowScene.instantiate() as Button
			var city_name = host._source_city.get_item_text(index)
			card.set_compact_summary({
				"name": city_name,
				"population_text": "出发",
				"population_tooltip": "选择这座城作为出发地",
				"effect": "点击卡片，或点地图上的青绿环",
				"icon": "metric.territory",
				"accent": UITokens.DOSSIER_VERDIGRIS,
				"tag_text": "可出发",
				"tag_color": UITokens.DOSSIER_VERDIGRIS,
				"bar_ratio": 1.0,
				"bar_color": UITokens.DOSSIER_VERDIGRIS,
			})
			card.set_meta("source_index", index)
			card.pressed.connect(host._on_city_card_pressed.bind(card))
			host._state.city_cards_box.add_child(card)
			host._state.city_card_buttons.append(card)
	for card in host._state.city_card_buttons:
		if not is_instance_valid(card):
			continue
		var index = int(card.get_meta("source_index", -1))
		card.set_pressed_no_signal(index >= 0 and host._source_city.get_item_id(index) == host._source_filter)


static func _show_preview_cards(host, guide: bool, identity: bool, route: bool,
		traits: bool, effects: bool) -> void:
	host.TargetProspect.paint(host)
	if host._state.guide_card != null:
		host._state.guide_card.visible = guide
	if host._state.identity_card != null:
		host._state.identity_card.visible = identity
	if host._state.detail_section != null:
		host._state.detail_section.visible = route or traits or effects
	if host._state.route_block != null:
		host._state.route_block.visible = route
	if not route and host._state.route_facts != null:
		host._state.route_facts.visible = false
	if not identity and host._state.preview_facts != null:
		host._state.preview_facts.visible = false
	if host._state.traits_block != null:
		host._state.traits_block.visible = traits and host._state.family_details_expanded
	if host._state.effects_block != null:
		host._state.effects_block.visible = effects and host._state.family_details_expanded
	if host._state.route_block != null:
		var body = host._state.route_block.get_parent()
		(body.get_node("RouteHead") as Control).visible = route
		(body.get_node("TraitsHead") as Control).visible = traits or effects
		(body.get_node("EffectsHead") as Control).visible = effects and host._state.family_details_expanded
	_sync_family_detail_fold(host)

static func _sync_family_detail_fold(host) -> void:
	var expanded: bool = host._state.family_details_expanded
	if host._state.family_detail_toggle != null:
		host._state.family_detail_toggle.text = "收起" if expanded else "展开"
	if host._state.traits_block != null and host._state.traits_head != null:
		var has_traits: bool = host._state.trait_rows != null and host._state.trait_rows.row_count() > 0
		host._state.traits_block.visible = expanded and has_traits
	if host._state.effects_block != null and host._state.effects_head != null:
		var has_effects: bool = host._state.effect_rows != null and host._state.effect_rows.row_count() > 0
		host._state.effects_head.visible = expanded and has_effects
		host._state.effects_block.visible = expanded and has_effects

static func _paint_waiting_guide(host) -> void: PreviewCards._paint_waiting_guide(host)
static func _paint_identity_card(host, quote: Dictionary, branch: Dictionary, hovering: bool, traits: Dictionary, effects: Dictionary) -> void: PreviewCards._paint_identity_card(host, quote, branch, hovering, traits, effects)
static func _paint_quick_read(host, traits: Dictionary, effects: Dictionary) -> void: PreviewCards._paint_quick_read(host, traits, effects)
static func _pulse_identity_card(host, hovering: bool) -> void: PreviewCards._pulse_identity_card(host, hovering)
static func _paint_trait_card(host, traits: Dictionary) -> void: PreviewCards._paint_trait_card(host, traits)
static func _paint_effect_card(host, effects: Dictionary) -> void: PreviewCards._paint_effect_card(host, effects)
static func _preview_party_count(host, quote: Dictionary) -> float: return PreviewCards._preview_party_count(host, quote)
static func _paint_route_card(host, quote: Dictionary) -> void: PreviewCards._paint_route_card(host, quote)
static func _kit_badge_items(host, quote: Dictionary) -> Array: return PreviewCards._kit_badge_items(host, quote)
static func _paint_expedition_card(host, title: String, metrics: String, effects: String, route: String) -> void: PreviewCards._paint_expedition_card(host, title, metrics, effects, route)
