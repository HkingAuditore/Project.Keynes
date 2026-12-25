extends RefCounted

const AdminDistrictViewModelScript = preload("res://scripts/ui/admin_district_view_model.gd")
const DistrictNaming = preload("res://scripts/ui/admin_district_naming.gd")

static func resolve_dossier(_model: Dictionary, _player_controller) -> Dictionary:
	var dossier = _model.get("districts_dossier", {})
	if dossier is Dictionary and bool((dossier as Dictionary).get("ok", false)):
		return dossier as Dictionary
	var politics = _model.get("politics", {})
	if politics is Dictionary:
		var nested = (politics as Dictionary).get("districts_dossier", {})
		if nested is Dictionary and bool((nested as Dictionary).get("ok", false)):
			return nested as Dictionary
	var raw = _model.get("districts", {})
	if not (raw is Dictionary and bool((raw as Dictionary).get("ok", false))):
		if politics is Dictionary and politics.get("districts", null) is Dictionary:
			raw = politics.get("districts", {})
	if not (raw is Dictionary and bool((raw as Dictionary).get("ok", false))):
		if _player_controller != null and _player_controller.has_method("get_country_districts_snapshot"):
			raw = _player_controller.get_country_districts_snapshot()
	if raw is Dictionary and bool((raw as Dictionary).get("ok", false)):
		return AdminDistrictViewModelScript.build(
			int(_model.get("country_handle", 0)), null, null, null,
			raw as Dictionary, _model.get("tax_policy", {}), _model.get("fiscal", {}),
			PackedStringArray())
	return {}


static func district_names(controller) -> Dictionary:
	if controller == null or not controller.has_method("get_country_districts_snapshot"):
		return {}
	var snapshot: Dictionary = controller.get_country_districts_snapshot()
	if not bool(snapshot.get("ok", false)):
		return {}
	var settlement_names: Dictionary = {}
	var handle := int(snapshot.get("country_handle", 0))
	var eco = controller.get("_economy_facade") if "_economy_facade" in controller else null
	if eco != null and handle > 0:
		settlement_names = DistrictNaming.collect_settlement_names(eco, handle)
	return DistrictNaming.resolve_country_map(snapshot.get("districts", []), settlement_names)


static func impact_ready(view: Dictionary) -> bool:
	var impact: Dictionary = view.get("impact", {})
	return impact.get("ok", false) and not impact.get("read_view_pending", false)


## Only compare the proposal shown to the player. The publication serial and
## available cash can advance without changing the cost or the affected cells.
static func same_proposal(shown: Dictionary, fresh: Dictionary) -> bool:
	if not impact_ready(shown) or not impact_ready(fresh):
		return false
	for key in ["changed_cells", "changed_district_ids", "covered_cells", "covered_population",
			"accepted_assign_cells", "accepted_release_cells", "cascade_released_cells", "stranded_cells", "total_cost"]:
		if shown.get(key) != fresh.get(key):
			return false
	for key in ["districts", "limit", "families", "population", "settlements", "market_scope",
			"market_cells_changed", "market_count_before", "market_count_after", "market_splits", "market_merges"]:
		if shown.impact.get(key) != fresh.impact.get(key):
			return false
	return true


static func impact_text(impact: Dictionary, names: Dictionary = {}) -> String:
	if impact.get("read_view_pending", false):
		return "正在核对区内家族…"
	if not impact.get("ok", false):
		return "区划影响暂不可用"
	var parts := PackedStringArray()
	var over := false
	for row in impact.districts:
		parts.append("%s 家族 %d/%d → %d/%d" % [names.get(int(row.id), "地方辖区"),
			row.before, impact.limit, row.after, impact.limit])
		over = over or bool(row.over_limit)
	if over:
		parts.append("保留既有家族，超额区暂停新立族")
	var summary := " · ".join(parts)
	parts.clear()
	if int(impact.settlements) > 0:
		parts.append("涉及 %d 聚落、%d 人" % [impact.settlements, impact.population])
	if not impact.families.is_empty():
		var surnames := PackedStringArray()
		for raw in impact.families:
			var surname := String(raw).strip_edges()
			if not surname.is_empty():
				surnames.append(surname if surname.ends_with("氏") else surname + "氏")
		if not surnames.is_empty():
			parts.append("、".join(surnames))
	if int(impact.market_scope) == 0:
		parts.append("全国市场不变")
	elif int(impact.market_cells_changed) == 0:
		parts.append("区域市场成员不变")
	else:
		if not parts.is_empty():
			summary += ("\n" if not summary.is_empty() else "") + " · ".join(parts)
			parts.clear()
		parts.append("区域市场调整 %d 格（%d→%d 个市场）" % [impact.market_cells_changed,
			impact.market_count_before, impact.market_count_after])
		if int(impact.market_splits) > 0:
			parts.append("拆分 %d" % impact.market_splits)
		if int(impact.market_merges) > 0:
			parts.append("合并 %d" % impact.market_merges)
	return (summary + "\n" if not summary.is_empty() else "") + " · ".join(parts)


static func watch_bar(bar: Control, update: Callable) -> void:
	var timer := Timer.new()
	bar.add_child(timer)
	timer.wait_time = 0.35
	timer.timeout.connect(func() -> void:
		if bar.is_visible_in_tree():
			update.call())
	timer.start()


static func bind_removal(ws) -> void:
	var timer: Timer = ws.get_node("%RemovalPreviewTimer")
	timer.timeout.connect(func() -> void:
		if ws._armed_remove_id <= 0:
			timer.stop()
			return
		if ws._armed_remove_id != ws._selected_id or not ws.is_visible_in_tree():
			timer.stop()
			ws._disarm_actions()
			return
		confirm_removal(ws, ws._current_district(), false))
	ws._btn_dismiss_status.pressed.connect(ws._disarm_actions)


static func confirm_removal(ws, entry: Dictionary, clicked := true) -> bool:
	var did := int(ws._selected_id)
	var timer: Timer = ws.get_node("%RemovalPreviewTimer")
	if entry.is_empty() or ws._player_controller == null or did <= 0 or entry.get("is_capital", false):
		timer.stop()
		ws._disarm_actions()
		return false
	if ws._armed_reset_tax_id > 0:
		ws._disarm_actions()
	var message := "再次点击确认撤销「%s」，原辖区 %d 格将退回独立散地。" % [
		ws._effective_district_name(entry), int(entry.get("cell_count", 0))]
	var pending := false
	if ws._player_controller.has_method("preview_admin_district"):
		# -2 requests a seat removal simulation, never a command destination.
		var plan: Dictionary = ws._player_controller.preview_admin_district(-2, did)
		var impact: Dictionary = plan.get("impact", {})
		pending = bool(impact.get("read_view_pending", false))
		if not pending and (not plan.get("ok", false) or not plan.get("can_create", false) or not impact.get("ok", false)):
			timer.stop()
			ws._disarm_actions()
			ws._show_status("撤销预览已失效，请重新选择行政区。", true)
			return false
		message += impact_text(impact, district_names(ws._player_controller))
	if clicked and not pending and ws._armed_remove_id == did and ws._status_banner_text.text == message:
		timer.stop()
		return true
	ws._armed_remove_id = did
	ws._sync_remove_button()
	ws._show_status(message, false)
	if timer.is_stopped(): timer.start()
	return false
