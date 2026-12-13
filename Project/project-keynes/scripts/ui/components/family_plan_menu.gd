extends MenuButton
## Session notes only. Never retain a route token or submit a saved command.
const LAYERS := ["开拓路线", "家族分布", "目标适配", "联动来源"]
signal registry_requested
signal comparison(stable: int, source: int, handle: int, caption: String)
var layer := 0
var plans: Array[Dictionary] = []
var pending_by_sequence := {}
var panel
var placement := Label.new()

func bind(host) -> void:
	panel = host
	panel.closed.connect(preview.bind({}))
	text = "规划"
	tooltip_text = "保存地点与家族；再次选取时重新询价，不占用物资"
	get_popup().about_to_popup.connect(rebuild)
	get_popup().id_pressed.connect(activate)
	panel._start.get_parent().add_child(self)
	panel._start.get_parent().get_parent().add_child(placement)
	placement.hide()
	placement.add_theme_font_size_override("font_size", 14)
	placement.add_theme_color_override("font_color", UITokens.ARCHIVE_INK_MUTED)
	placement.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func reset() -> void:
	layer = 0
	pending_by_sequence.clear()
	plans.clear()
	preview({})
	text = "规划"

func pending_here() -> bool:
	return panel._target_cell >= 0 and panel._target_cell in pending_by_sequence.values()

func settled_elsewhere(result: Dictionary, message: String) -> bool:
	var code := String(result.get("code", ""))
	var sequence := int(result.get("sequence", -1))
	if result.get("ok", false) and code == "colonization_queued":
		pending_by_sequence[sequence] = panel._target_cell
		panel._start.disabled = true
		return false
	# Local feedback, cancellation and travel updates are not dispatch ACKs.
	if code.is_empty() or code in ["colonization_cancel_queued", "colonization_cancelled", "CANCELLED_RETURNING"]: return false
	var previous := int(result.get("target_cell", -1))
	if pending_by_sequence.has(sequence) and (sequence >= 0 or code == "colonization_started"):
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

func rebuild() -> void:
	var menu := get_popup()
	menu.clear()
	menu.add_item("加入当前规划", 0)
	menu.set_item_disabled(0, not panel._detail_valid or panel._target_cell < 0 or not panel._selected_quote.has("placement"))
	for i in plans.size():
		var p := plans[i]
		var state := "需重新报价"
		var q: Dictionary = panel._selected_quote
		if panel._detail_valid and panel._target_cell == p.target and q.get("source_cell") == p.source and q.get("placement", {}).get("stable_id") == p.stable:
			state = "等待人口" if panel._population.value > q.get("maximum_population", 0) else ("需重新报价" if panel._start.disabled else "可派遣")
		menu.add_item("%s → %s · %s" % [p.title, panel._cell_name(p.target), state], i + 1)
	if plans.size(): menu.add_item("清空规划", plans.size() + 1)
	menu.add_item("全国族谱 · 比较各城分支", 200000)
	menu.add_separator("地图图层")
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
	if id > plans.size():
		plans.clear()
		text = "规划"
		return
	if id == 0:
		var q: Dictionary = panel._selected_quote
		if not panel._detail_valid or not q.has("placement") or int(q.placement.target_cell) != panel._target_cell: return
		# A note reserves nothing. The signed detail already includes the house
		# identity; a second async snapshot can still be pending on the first click.
		# Revalidate that identity and requote when reopening the draft below.
		if not q.placement.get("stable_id", 0) or not q.get("family_handle", 0): return
		for p in plans:
			if p.stable == q.placement.stable_id and p.source == q.source_cell and p.target == panel._target_cell: return
		plans.append({"stable":q.placement.stable_id, "family":q.family_handle, "source":q.source_cell,
			"title":q.get("display_name", "家族"), "target":panel._target_cell})
		text = "规划 %d" % plans.size()
		return
	var p := plans[id - 1]
	# Restoring a draft only opens a quote. Validate the returned identity
	# at the point the detail would enable dispatch, not via a second stream.
	panel.open_target(p.target, p.family, p.source)

func matches_draft(detail: Dictionary, quote: Dictionary) -> bool:
	for p in plans:
		if p.family == quote.get("family_handle") and p.source == quote.get("source_cell") and p.target == quote.get("target_cell"):
			return detail.get("placement", {}).get("stable_id", 0) == p.stable
	return true

func preview(q: Dictionary) -> void:
	placement.hide()
	var info: Dictionary = q.get("placement", {})
	if info.is_empty() or info.get("target_cell", -1) != panel._target_cell or panel._target_cell < 0:
		comparison.emit(0, -1, 0, "")
		return
	var lines := PackedStringArray()
	if info.known:
		lines.append("制造类建筑组 %d" % info.manufacturing_groups)
		for row: Dictionary in info.potential.rows:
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
		lines.append("目的地产业与家族协作情况未知")
	var departure: Dictionary = info.get("departure", {})
	if not departure.is_empty():
		var name_text := String(departure.get("provider_surname", ""))
		var partner := "同乡远拓 · " + (name_text + "氏协作" if not name_text.is_empty() else "出发城协作")
		if not departure.provider: partner = "未形成同乡远拓"
		lines.append("%s · 成功开拓后反哺 %d 日" % [partner, departure.duration_days])
	placement.text = "  /  ".join(lines)
	placement.visible = true
	# Put the actionable condition first; the full quote remains on the planner.
	var caption := String(panel._cell_name(panel._target_cell)) + " · " + lines[lines.size() - 1]
	comparison.emit(info.get("stable_id", 0), q.get("source_cell", -1), q.get("family_handle", 0), caption)
