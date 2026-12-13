extends MenuButton
## Session notes only. Never retain a route token or submit a saved command.
const PlacementVisibility = preload("res://scripts/rendering/family_placement_visibility.gd")
var _fixed := {}
var _fixed_map := 0
var _prospect_fog := -2
var _fixed_day := -2
var _fixed_revision := -2
const Copy = preload("res://scripts/family/family_build_copy.gd")
const LAYERS := ["开拓路线", "家族分布", "目标适配", "联动来源"]
signal registry_requested
signal branch_previewed(stable: int, source: int, handle: int)
signal comparison(stable: int, source: int, handle: int, caption: String)
var layer := 0
var plans: Array[Dictionary] = []
const REMOVE_CURRENT := 300000
const CLEAR_ALL := 300001
var pending_by_sequence := {}
var _queue_notice := ""
var restoring := {}
var _remove_note := {}
var panel
var placement: Label
var hover_note: Label
var hover_target := -1
var _hover_key: Array = []
var _hover_timer := Timer.new()
var _hover_token := 0
var _preview_key := ""
var _shown_key := ""
var _roster := {}
var _branches := {}
var _terms := {}
var _search_day := -2

func publish_registry(view: Dictionary) -> void:
	if not view.is_empty():
		if not view.get("ok", false) or not view.get("country_handle", 0): return
		if view.country_handle == _roster.get("country_handle"):
			if view.day < _roster.day: return
			if view.day == _roster.day and view.get("read_view_serial", 0) < _roster.get("read_view_serial", 0): return
	_roster = view
	_branches = {}
	_terms = {}
	_refresh_rows()

func _refresh_rows() -> void:
	if not panel.visible or panel._current_tab != "quotes": return
	_refresh_seal()
	_sync_branch()
	if panel._target_cell < 0 and not panel._selected_quote.is_empty():
		var city := source_city(panel._selected_quote, panel._source_city.text)
		if panel._state.source_pick_button.text != city:
			panel._update_workflow()
			if panel._hover_family.is_empty(): panel._show_family_preview(panel._selected_quote)
	if not panel._search.text.is_empty():
		panel._apply_list_filter_sort()
	else:
		var rows := source_rows()
		for key in panel._quote_row_refs:
			panel._quote_row_refs[key].show_source_branch(rows.get(key, {}))

func display_branch(quote: Dictionary = {}) -> void:
	# The initial empty guide is painted before the menu binds to the panel.
	if panel == null: return
	_shown_key = panel._quote_key(quote) if not quote.is_empty() else ""
	_sync_branch()

func _sync_branch() -> void:
	var quote: Dictionary = panel._selected_quote
	var selected: bool = not _shown_key.is_empty() and panel.visible and panel._current_tab == "quotes" \
		and panel._quote_key(quote) == _shown_key
	var label: Label = panel._state.family_step_label
	label.visible = not selected
	panel._state.family_step_icon.visible = not selected
	label.get_node("../Arrow2").visible = not selected
	var row: Dictionary = source_rows().get(_shown_key, {}) if selected else {}
	branch_previewed.emit(row.get("stable_id", 0), quote.get("source_cell", -1), quote.get("family_handle", 0))

func preview_seal(quote: Dictionary) -> void:
	_preview_key = panel._quote_key(quote) if not quote.is_empty() else ""
	_refresh_seal()

func _refresh_seal() -> void:
	var seal = panel.get_node("%PreviewHouseCrest")
	var branch: Dictionary = source_rows().get(_preview_key, {}) if not _preview_key.is_empty() else {}
	# The signed detail and the registry are independent publications. If
	# the registry lags, use only the immutable identity from the valid
	# selected detail. Do not borrow prestige or a hovered branch's seal.
	var selected: Dictionary = panel._selected_quote
	var info: Dictionary = selected.get("placement", {})
	if panel._detail_valid and panel._target_cell >= 0 and selected.get("quote_token", 0) > 0 \
		and selected.get("family_handle", 0) != 0 and panel._quote_key(selected) == _preview_key \
		and selected.get("target_cell") == panel._target_cell and info.get("target_cell") == panel._target_cell \
		and info.get("stable_id", 0) != 0 and branch.get("stable_id") != info.stable_id:
		branch = {"stable_id":info.stable_id, "prestige":0}
	seal.visible = not branch.is_empty()
	panel._state.preview_crest.visible = branch.is_empty()
	if seal.visible: seal.configure({"stable_id":branch.stable_id, "prestige_level":branch.prestige})

func source_rows() -> Dictionary:
	# Index a published page only while planning. Never request individual dossiers.
	if _roster.is_empty() or panel._controller == null: return {}
	if panel._controller.has_method("get_player_country_handle") and panel._controller.get_player_country_handle() != _roster.country_handle: return {}
	var map: MapData = panel._state.prospect_map
	if map != null:
		var frame := MapDrawnFrame.for_map(map)
		_search_day = frame.day if frame != null and frame.valid else -2
		if _search_day < 0 or _search_day != _roster.day or _roster.get("read_view_day", _roster.day) != _search_day: return {}
	if _branches.is_empty():
		for row: Dictionary in _roster.branches:
			_branches["%d:%d" % [row.cell, row.family_handle]] = row
	return _branches

# Before the first route quote the city widget may still contain the map's
# terrain fallback. Prefer the branch label on the presented registry page.
func source_city(quote: Dictionary, fallback: String) -> String:
	if panel._target_cell >= 0 or quote.is_empty(): return fallback
	var row: Dictionary = source_rows().get(panel._quote_key(quote), {})
	var city := String(row.get("city", "")).strip_edges()
	return fallback if city.is_empty() else city

func source_terms(key: String, rows: Dictionary) -> String:
	if not rows.has(key): return ""
	if not _terms.has(key): _terms[key] = Copy.branch_terms(rows[key])
	return _terms[key]

func _watch_frame() -> void:
	set_process(panel.visible)
	if not panel.visible: display_branch()

func bind(host) -> void:
	panel = host
	panel.visibility_changed.connect(_watch_frame)
	panel._search.tooltip_text = "空格组合关键词"
	panel.get_node("%PreviewHouseCrest").custom_minimum_size = Vector2(32, 32)
	set_process(false)
	add_child(_hover_timer)
	_hover_timer.one_shot = true
	_hover_timer.timeout.connect(_request_hover)
	panel.closed.connect(hover_cell.bind(-1))
	hover_note = panel.get_node("%FamilyHoverNote")
	hover_note.hide()
	hover_note.add_theme_font_size_override("font_size", 14)
	hover_note.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
	hover_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.closed.connect(preview.bind({}))
	text = "规划"
	flat = false
	theme_type_variation = &"PKDossierChip"
	custom_minimum_size = Vector2(68, 36)
	get_popup().add_theme_font_size_override("font_size", 16)
	get_popup().add_theme_color_override("font_disabled_color", UITokens.ARCHIVE_INK_MUTED)
	get_popup().about_to_popup.connect(rebuild)
	get_popup().id_pressed.connect(activate)
	panel._start.get_parent().add_child(self)
	placement = panel.get_node("%FamilyPlacement")
	placement.hide()
	placement.add_theme_font_size_override("font_size", 14)
	placement.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
	placement.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func reset() -> void:
	_preview_key = ""
	_roster = {}
	_branches = {}
	_terms = {}
	_search_day = -2
	hover_cell(-1)
	layer = 0
	pending_by_sequence.clear()
	_queue_notice = ""
	plans.clear()
	restoring = {}
	_remove_note = {}
	get_popup().hide()
	get_popup().clear()
	preview({})
	text = "规划"

func pending_here() -> bool:
	return panel._target_cell >= 0 and panel._target_cell in pending_by_sequence.values()

func settled_elsewhere(result: Dictionary, message: String) -> bool:
	var code := String(result.get("code", ""))
	var sequence := int(result.get("sequence", -1))
	if result.get("ok", false) and code == "colonization_queued":
		_queue_notice = message
		pending_by_sequence[sequence] = panel._target_cell
		panel._start.disabled = true
		return false
	# Local feedback, cancellation and travel updates are not dispatch ACKs.
	if code.is_empty() or code in ["colonization_cancel_queued", "colonization_cancelled", "CANCELLED_RETURNING"]: return false
	var previous := int(result.get("target_cell", -1))
	if pending_by_sequence.has(sequence) and (sequence >= 0 or code in ["colonization_started", "colonization_preparing", "STARTED", "PREPARING"]):
		previous = pending_by_sequence[sequence]
		pending_by_sequence.erase(sequence)
	if previous < 0 or not panel.visible or panel._target_cell == previous or panel._target_cell < 0 or panel._current_tab != "quotes": return false
	# Other expeditions can change availability, not the destination in focus.
	panel._detail_valid = false
	panel._start.disabled = true
	panel._quotes_identity = ""
	preview({})
	panel._show_quotes()
	if not result.get("ok", false):
		panel._feedback.text = "%s · %s" % [panel._cell_name(previous), message]
		panel._feedback.tooltip_text = panel._feedback.text
		panel._feedback.add_theme_color_override("font_color", UITokens.RISK)
		panel._feedback.show()
	return true

func _same_route(p: Dictionary, q: Dictionary) -> bool:
	return not p.is_empty() and p.family == q.get("family_handle") and p.source == q.get("source_cell") and p.target == q.get("target_cell")

func initial_population(quote: Dictionary, maximum: int) -> int:
	# Consume once, even if a late response selects another route.
	var note := restoring
	restoring = {}
	return note.population if _same_route(note, quote) else maximum

func _current_note() -> Dictionary:
	if panel._current_tab != "quotes": return {}
	if not restoring.is_empty() and restoring.target == panel._target_cell and restoring.family == panel._family_filter:
		return restoring
	for p in plans:
		if p.target == panel._target_cell and _same_route(p, panel._selected_quote): return p
	return {}

func _can_add() -> bool:
	var q: Dictionary = panel._selected_quote
	var info: Dictionary = q.get("placement", {})
	return panel._current_tab == "quotes" and panel._detail_valid and panel._target_cell >= 0 \
		and info.get("target_cell") == panel._target_cell and q.get("target_cell") == panel._target_cell \
		and info.get("stable_id", 0) != 0 and q.get("family_handle", 0) != 0 and not pending_here()

func _route_titles() -> PackedStringArray:
	# Terrain descriptions need not be unique. Add location IDs only on collision.
	var titles := PackedStringArray()
	var seen := {}
	for p in plans:
		var title := "%s → %s" % [p.title, panel._cell_name(p.target)]
		titles.append(title)
		seen[title] = seen.has(title)
	for i in plans.size():
		if seen[titles[i]]:
			titles[i] += "（%d→%d）" % [plans[i].source + 1, plans[i].target + 1]
	return titles

func rebuild() -> void:
	var menu := get_popup()
	menu.clear()
	_remove_note = _current_note()
	if _remove_note.is_empty():
		menu.add_item("加入当前规划", 0)
		menu.set_item_disabled(0, not _can_add())
	else:
		menu.add_item("移除此项", REMOVE_CURRENT)
	var titles := _route_titles()
	for i in plans.size():
		var p := plans[i]
		var state := "需重新报价"
		var q: Dictionary = panel._selected_quote
		if p.target in pending_by_sequence.values():
			state = "目标排队中"
		elif is_same(p, _remove_note) and q.get("quote_token", 0) > 0:
			if p.population > q.get("maximum_population", 0): state = "等待人口"
			elif panel._detail_valid and not panel._start.disabled and int(panel._population.value) == p.population \
					and q.get("placement", {}).get("stable_id") == p.stable:
				state = "可派遣"
		menu.add_item("%s · %d人 · %s" % [titles[i], p.population, state], i + 1)
	if plans.size() > 1 or (plans.size() == 1 and _remove_note.is_empty()): menu.add_item("清空规划", CLEAR_ALL)
	menu.add_separator()
	menu.add_item("全国族谱", 200000)
	menu.add_separator()
	for i in LAYERS.size():
		menu.add_radio_check_item(LAYERS[i], 100000 + i)
		menu.set_item_checked(menu.item_count - 1, i == layer)

func activate(id: int) -> void:
	if id == 200000:
		registry_requested.emit()
		return
	if id >= 100000 and id < 100000 + LAYERS.size():
		layer = id - 100000
		panel._publish_planning_context()
		return
	if id == REMOVE_CURRENT:
		if _remove_note.is_empty() or not is_same(_remove_note, _current_note()): return
		if is_same(restoring, _remove_note): restoring = {}
		plans.erase(_remove_note)
		_remove_note = {}
		text = "规划 %d" % plans.size() if not plans.is_empty() else "规划"
		return
	if id == CLEAR_ALL:
		plans.clear()
		restoring = {}
		text = "规划"
		return
	if id < 0 or id > plans.size(): return
	if id == 0:
		var q: Dictionary = panel._selected_quote
		if not _can_add(): return
		# A note reserves nothing. The signed detail already includes the house
		# identity; a second async snapshot can still be pending on the first click.
		# Revalidate that identity and requote when reopening the draft below.
		for p in plans:
			if p.stable == q.placement.stable_id and p.source == q.source_cell and p.target == panel._target_cell: return
		plans.append({"stable":q.placement.stable_id, "family":q.family_handle, "source":q.source_cell,
			"title":q.get("display_name", "家族"), "target":panel._target_cell, "population":int(panel._population.value)})
		text = "规划 %d" % plans.size()
		return
	var p := plans[id - 1]
	# Restoring a draft only opens a quote. Validate the returned identity
	# at the point the detail would enable dispatch, not via a second stream.
	panel.open_target(p.target, p.family, p.source, 0, p)

func matches_draft(detail: Dictionary, quote: Dictionary) -> bool:
	for p in plans:
		if _same_route(p, quote):
			return detail.get("placement", {}).get("stable_id", 0) == p.stable
	return true

func leave_comparison() -> void:
	display_branch()
	hover_cell(-1)
	preview({})
	# Pending dispatch belongs to its target and remains marked in the draft menu.
	if pending_here() and panel._feedback.text == _queue_notice:
		panel._feedback.hide()
	var shortcut = panel._state.view_expeditions_button
	if shortcut != null and shortcut.visible:
		shortcut.hide()
		panel._feedback.hide()

func preview(q: Dictionary) -> void:
	if panel._current_tab == "quotes" and not _preview_key.is_empty(): _refresh_seal()
	var map: MapData = panel._state.prospect_map
	_fixed = q if panel._current_tab == "quotes" and q.has("placement") and map != null else {}
	_fixed_map = map.get_instance_id() if map != null else 0
	_render_fixed(MapDrawnFrame.for_map(map))

func _render_fixed(frame: MapDrawnFrame) -> void:
	_fixed_day = frame.day if frame != null and frame.valid else -2
	_fixed_revision = frame.vision_revision if frame != null and frame.valid else -2
	var q := _fixed
	var info := PlacementVisibility.project(frame, q.get("placement", {}), q.get("source_cell", -1), panel._target_cell)
	if info.is_empty():
		placement.hide()
		placement.text = ""
		comparison.emit(0, -1, 0, "")
		return
	var lines := conditions(info)
	placement.text = "  /  ".join(lines)
	placement.visible = not hover_note.visible
	var caption := String(panel._cell_name(panel._target_cell))
	if info.known or info.get("departure", {}).size() > 0: caption += " · " + lines[lines.size() - 1]
	comparison.emit(info.get("stable_id", 0), q.get("source_cell", -1), q.get("family_handle", 0), caption)

static func conditions(info: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if info.known:
		lines.append("制造类建筑组 %d" % info.manufacturing_groups)
		for row: Dictionary in info.potential.rows:
			if row.get("unknown", false):
				lines.append(String(row.combo) + " · 来源未知")
				continue
			var surname := String(row.get("provider_surname", ""))
			var origin := (surname + "氏 · ") if not surname.is_empty() else ""
			var reason := "缺少协作条件"
			match row.rule_id:
				"loom": reason = "等待跨地区到货" if row.provider else "缺少生效的六衢商驿"
				"canals": reason = "邻格水利可覆盖" if row.provider else ("缺少邻格降雨水利" if row.get("floodplain", false) else "需要洪泛平原")
			if int(row.get("workshop_days", 0)) > 0:
				reason += " · 实业经营 +%d日" % row.workshop_days
			lines.append(String(row.combo) + " · " + origin + reason)
	else:
		lines.append("产业与协作未知")
	var departure: Dictionary = info.get("departure", {})
	if not departure.is_empty():
		var name_text := String(departure.get("provider_surname", ""))
		var partner := "同乡远拓 · " + (name_text + "氏协作" if not name_text.is_empty() else "出发城协作")
		if not departure.provider: partner = "未形成同乡远拓"
		lines.append("%s · 开拓反哺 %d 日" % [partner, departure.duration_days])
	return lines

# Hover is a separate read cursor. It never writes the pinned target, route,
# signed quote, population control or dispatch command.
func hover_cell(cell: int) -> void:
	_hover_timer.stop()
	_hover_token = 0
	if hover_note.visible:
		hover_note.hide()
		placement.visible = panel._current_tab == "quotes" and panel._detail_valid and not placement.text.is_empty()
	hover_target = cell
	_hover_key = _current_key()
	_watch_frame()
	if not _hover_key.is_empty(): _hover_timer.start(0.16)

func _current_key() -> Array:
	if hover_target < 0 or not panel.visible or panel._current_tab != "quotes" or panel._controller == null: return []
	var map: MapData = panel._state.prospect_map
	var frame := MapDrawnFrame.for_map(map)
	if frame == null or not frame.valid or hover_target >= map.cell_count(): return []
	if VisionSolver.displayed_fog_state(map, hover_target) != VisionSolver.FOG_VISIBLE: return []
	var q: Dictionary = panel._selected_quote
	var family := int(q.get("family_handle", panel._family_filter))
	var source := int(q.get("source_cell", panel._source_filter))
	if family == 0 or source < 0 or hover_target in [source, panel._target_cell]: return []
	return [map.get_instance_id(), frame.day, frame.vision_revision, hover_target, family, source,
		int(q.get("placement", {}).get("stable_id", 0)), int(panel._population.value)]

func _process(_delta: float) -> void:
	if not panel.visible:
		set_process(false)
		return
	var map: MapData = panel._state.prospect_map
	if not _fixed.is_empty() and (map == null or map.get_instance_id() != _fixed_map or panel._current_tab != "quotes"):
		preview({})
	if panel._current_tab == "quotes" and map != null:
		var frame := MapDrawnFrame.for_map(map)
		var day := frame.day if frame != null and frame.valid else -2
		var revision := frame.vision_revision if frame != null and frame.valid else -2
		var fog := CellHoverViewModel.map_knowledge(map, panel._target_cell)
		if fog != _prospect_fog:
			_prospect_fog = fog
			if panel._target_cell >= 0:
				panel._state.target_button.text = panel._cell_name(panel._target_cell)
				panel.TargetProspect.paint(panel)
		if not _fixed.is_empty() and (day != _fixed_day or revision != _fixed_revision): _render_fixed(frame)
		if not _roster.is_empty() and day != _search_day:
			_search_day = day
			_refresh_rows()
	if hover_target >= 0 and _current_key() != _hover_key: hover_cell(hover_target)

func _request_hover() -> void:
	if _hover_key.is_empty() or _current_key() != _hover_key: return
	var day: int = _hover_key[1]
	var family: int = _hover_key[4]
	var source: int = _hover_key[5]
	if not _hover_token:
		var page: Dictionary = panel._controller.get_family_colonization_quotes(hover_target, family, source, 0, 1)
		if _waiting(page, day): return
		if not page.get("ok", false) or page.get("target_cell") != hover_target: return
		if page.get("family_handles", []).size() != 1 or page.family_handles[0] != family: return
		if page.get("source_cells", []).size() != 1 or page.source_cells[0] != source: return
		if page.get("quote_tokens", []).size() != 1: return
		_hover_token = page.quote_tokens[0]
	var detail: Dictionary = panel._controller.get_family_colonization_quote_detail(_hover_token, _hover_key[7])
	if _waiting(detail, day): return
	var info: Dictionary = detail.get("placement", {})
	if not detail.get("ok", false) or detail.get("quote_token") != _hover_token or detail.get("target_cell") != hover_target: return
	if detail.get("family_handle") != family or detail.get("source_cell") != source: return
	if info.get("target_cell") != hover_target or info.get("day") != day: return
	if _hover_key[6] and _hover_key[6] != info.get("stable_id"): return
	info = PlacementVisibility.project(MapDrawnFrame.for_map(panel._state.prospect_map), info, source, hover_target)
	if info.is_empty(): return
	hover_note.text = "预览 · %s · %d 日  /  %s" % [panel._cell_name(hover_target), detail.travel_days, "  /  ".join(conditions(info))]
	placement.hide()
	hover_note.show()

func _waiting(row: Dictionary, day: int) -> bool:
	if row.get("busy", false) or row.get("pending", false) or row.get("read_view_pending", false) or row.get("read_view_day", day) < day:
		_hover_timer.start(0.10)
		return true
	return row.get("read_view_day", day) != day
