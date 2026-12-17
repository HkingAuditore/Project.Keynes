extends RefCounted

const DossierSource = preload("res://scripts/ui/components/district_dossier_source.gd")

## 政务「行政区划」地图停靠选址与迁治规划路由：
## 负责侧边停靠、自动切换行政区划叠加层、三色分层悬停实时预览（新增/划拨/迁出退回）、
## 单击锁定候选治所与地图底部二次确认浮条（可选命名、确认设立/迁治、重选、退出）。
## 手动划界（`moving_district_id < 0`，即 -目标行政区编号）复用同一套停靠、叠加层与悬停分发，
## 具体交互在 `district_boundary_brush_routes.gd`。

const BoundaryRoutes = preload("res://scripts/ui/game_ui/district_boundary_brush_routes.gd")
const PlanningBar = preload("res://scripts/ui/game_ui/district_planning_bar.gd")


static func is_active(host) -> bool:
	if host == null or not bool(host._district_planning_active):
		return false
	var hid_panel: bool = ("_district_planning_hid_country_panel" in host) \
		and bool(host.get("_district_planning_hid_country_panel"))
	return hid_panel or (host._country_panel != null and host._country_panel.is_panel_open())


static func _selected_cell(host) -> int:
	if host == null:
		return -1
	var v: Variant = host.get("_district_planning_selected_cell")
	return int(v) if v != null else -1


static func _selected_preview(host) -> Dictionary:
	if host == null:
		return {}
	var v: Variant = host.get("_district_planning_selected_preview")
	return v as Dictionary if v is Dictionary else {}


static func _set_selected(host, cell_index: int, preview: Dictionary) -> void:
	if host == null:
		return
	if "_district_planning_selected_cell" in host:
		host.set("_district_planning_selected_cell", cell_index)
	if "_district_planning_selected_preview" in host:
		host.set("_district_planning_selected_preview", preview)


static func set_active(host, active: bool, moving_district_id: int = 0) -> void:
	host._district_planning_active = active
	# 负责区分三种规划:新设治所(0)、迁治(>0)、手动划界(<0,即 -目标行政区编号)。
	var boundary_district_id := -moving_district_id if active and moving_district_id < 0 else 0
	host._district_planning_moving_id = moving_district_id if active and moving_district_id > 0 else 0
	host._district_planning_hover_cell = -1
	_set_selected(host, -1, {})
	if boundary_district_id > 0:
		_dismiss_bar(host)
		host._district_boundary_session = BoundaryRoutes.new_session(boundary_district_id)
	elif not host._district_boundary_session.is_empty():
		BoundaryRoutes.end(host)
	if host._district_hover_layer != null and host._district_hover_layer.has_method("set_planning_mode"):
		host._district_hover_layer.set_planning_mode(active)
	if active:
		if host._country_panel != null and host._country_panel.is_panel_open():
			if "_district_planning_hid_country_panel" in host:
				host.set("_district_planning_hid_country_panel", true)
			if host._country_panel.has_method("hide_for_district_planning"):
				host._country_panel.hide_for_district_planning()
			else:
				host._country_panel.visible = false
		var already_admin: bool = host._map_overlay_toolbar != null \
			and host._map_overlay_toolbar.has_method("active_mode") \
			and int(host._map_overlay_toolbar.call("active_mode")) == OverlayMode.MODE.ADMIN_DISTRICTS
		host._district_planning_enabled_overlay = not already_admin
		if not already_admin:
			host.map_overlay_requested.emit({"mode": OverlayMode.MODE.ADMIN_DISTRICTS})
		if host._cell_hover_card != null:
			host._cell_hover_card.dismiss(true)
		if boundary_district_id > 0:
			BoundaryRoutes.begin(host)
		else:
			_ensure_bar(host)
			_render_bar_idle(host)
		return
	_dismiss_bar(host)
	if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
		host._player_controller.clear_cell_highlights()
	if "_district_planning_enabled_overlay" in host and bool(host.get("_district_planning_enabled_overlay")):
		host.set("_district_planning_enabled_overlay", false)
		if host.has_signal("map_overlay_cleared"):
			host.map_overlay_cleared.emit()
	var restore_panel: bool = ("_district_planning_hid_country_panel" in host) \
		and bool(host.get("_district_planning_hid_country_panel"))
	if "_district_planning_hid_country_panel" in host:
		host.set("_district_planning_hid_country_panel", false)
	if host._country_panel != null:
		if host._country_panel.has_method("exit_district_planning"):
			host._country_panel.exit_district_planning()
		if restore_panel:
			if host._country_panel.has_method("restore_after_district_planning"):
				host._country_panel.restore_after_district_planning()
			else:
				host._country_panel.visible = true
		if host._country_panel.has_method("is_panel_open") and host._country_panel.is_panel_open() \
				and host._country_panel.has_method("is_docked") and host._country_panel.is_docked():
			host._country_panel.set_docked(false)


static func reason_cn(code: String) -> String:
	match code.strip_edges():
		"district_center_not_owned_land", "country_admin_district_center_invalid":
			return "仅可在己方陆地格设立或迁入治所"
		"district_center_already_exists", "country_admin_district_center_exists":
			return "该地块已是行政中心，请选择其他己方陆地格"
		"district_limit_reached", "country_admin_district_limit_reached":
			return "已达行政区名额上限，推进时代或研究行政科技可扩充名额"
		"district_not_found", "country_admin_district_not_found":
			return "未找到目标行政区"
		"district_capital_cannot_be_removed", "country_admin_district_capital_protected":
			return "首都直辖区不可撤销"
		"district_capital_cannot_be_moved":
			return "首都直辖区不可迁治"
		"country_capital_target_invalid":
			return "只能把首都迁到本国的陆地"
		"country_capital_unchanged":
			return "这里已经是首都"
		"country_not_bootstrapped":
			return "国家数据尚未就绪"
		"country_handle_invalid":
			return "当前国家状态无效"
		"":
			return "条件不满足"
		_:
			return code


static func handle_hover(host, cell_index: int) -> void:
	if not is_active(host):
		return
	if BoundaryRoutes.is_active(host):
		BoundaryRoutes.handle_hover(host, cell_index)
		return
	# 已锁定候选格时保持地图三色预览与底部确认条稳定，便于玩家自由缩放地图或点击确认按钮。
	if _selected_cell(host) >= 0:
		return
	if cell_index == host._district_planning_hover_cell:
		return
	host._district_planning_hover_cell = cell_index
	if host._cell_hover_card != null:
		host._cell_hover_card.dismiss(true)
	if cell_index < 0 or host._player_controller == null:
		if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
			host._player_controller.clear_cell_highlights()
		if host._district_hover_layer != null:
			host._district_hover_layer.set_planning_preview({})
		if host._country_panel != null:
			host._country_panel.update_district_planning_preview({})
		_render_bar_idle(host)
		return

	var built := _build_preview_bundle(host, cell_index, int(host._district_planning_moving_id), false)
	_apply_preview_visuals(host, built)


static func handle_map_cell(host, cell_index: int) -> bool:
	if not is_active(host):
		return false
	if BoundaryRoutes.is_active(host):
		return BoundaryRoutes.handle_map_cell(host, cell_index)
	if cell_index < 0 or host._player_controller == null:
		return true
	var moving_id := int(host._district_planning_moving_id)
	var is_move := moving_id > 0
	var built := _build_preview_bundle(host, cell_index, moving_id, true)
	if not bool(built.get("valid", false)):
		var why := String(built.get("reason", "仅可在己方陆地格设立或迁入治所"))
		if _selected_cell(host) < 0:
			_apply_preview_visuals(host, built)
		else:
			_render_bar_error(host, String(built.get("name", "所选地块")), why, is_move)
		if host._country_panel != null:
			host._country_panel.notify_district_planning_result(false,
				"无法在此%s：%s" % ["迁治" if is_move else "设立治所", why])
		return true

	# 单击合法地块先锁定为候选治所，等待玩家在地图下方确认条二次确认后再正式提交。
	_set_selected(host, cell_index, built)
	host._district_planning_hover_cell = cell_index
	_ensure_bar(host)
	_apply_preview_visuals(host, built)
	return true


static func clear_selected_candidate(host) -> bool:
	if not is_active(host) or BoundaryRoutes.is_active(host):
		return false
	if _selected_cell(host) < 0:
		return false
	_set_selected(host, -1, {})
	host._district_planning_hover_cell = -1
	if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
		host._player_controller.clear_cell_highlights()
	if host._district_hover_layer != null:
		host._district_hover_layer.set_planning_preview({})
	if host._country_panel != null:
		host._country_panel.update_district_planning_preview({})
	var bar = host.get("_district_planning_bar")
	if bar != null and is_instance_valid(bar) and bar.has_method("clear_name_input"):
		bar.clear_name_input()
	_render_bar_idle(host)
	return true


static func confirm_selected(host, custom_name: String = "") -> bool:
	if not is_active(host) or BoundaryRoutes.is_active(host) or host._player_controller == null:
		return false
	var cell_index := _selected_cell(host)
	if cell_index < 0:
		return false
	var moving_id := int(host._district_planning_moving_id)
	var is_move := moving_id > 0
	var trimmed_name := custom_name.strip_edges()
	if not is_move and trimmed_name.to_utf8_buffer().size() >= 64:
		_render_bar_error(host, String(_selected_preview(host).get("name", "所选地块")),
			"行政区划名称过长，请精简后再确认", false)
		return false

	# 确认前再次向后台校验（防止玩家观察期间跨日导致领土或名额发生变化）。
	var fresh := _build_preview_bundle(host, cell_index, moving_id, true)
	if not bool(fresh.get("valid", false)):
		var why := String(fresh.get("reason", "条件不满足"))
		clear_selected_candidate(host)
		if host._country_panel != null:
			host._country_panel.notify_district_planning_result(false,
				"无法在此%s：%s" % ["迁治" if is_move else "设立治所", why])
		return false

	if not DossierSource.same_proposal(_selected_preview(host), fresh):
		fresh["revised"] = DossierSource.impact_ready(fresh)
		_set_selected(host, cell_index, fresh)
		_apply_preview_visuals(host, fresh)
		return false

	var cmd := PlayerController.COMMAND_ADMIN_DISTRICT_MOVE if is_move \
		else PlayerController.COMMAND_ADMIN_DISTRICT_ADD
	var payload := {"district_id": moving_id, "center_cell": cell_index} if is_move \
		else {"center_cell": cell_index, "display_name": trimmed_name}
	var res: Dictionary = host._player_controller.request_command(cmd, payload)
	var ok := bool(res.get("ok", false))
	if ok:
		_set_selected(host, -1, {})
		host._district_planning_hover_cell = -1
		if host._player_controller.has_method("clear_cell_highlights"):
			host._player_controller.clear_cell_highlights()
		if host._district_hover_layer != null:
			var eff_day: int = (int(host._world_clock.day_index()) + 1) if host._world_clock != null else -1
			host._district_hover_layer.set_planning_preview({})
			host._district_hover_layer.add_pending_seat(cell_index, eff_day,
				"待迁治所" if is_move else "待设治所")
		var bar = host.get("_district_planning_bar")
		if bar != null and is_instance_valid(bar) and bar.has_method("clear_name_input"):
			bar.clear_name_input()
	var msg := "" if ok else "无法在此%s：%s" % [
		"迁治" if is_move else "设立治所", reason_cn(String(res.get("reason", "")))]
	if host._country_panel != null:
		host._country_panel.notify_district_planning_result(ok, msg, moving_id if is_move else 0, cell_index)
	if ok and is_active(host):
		if host.has_method("_on_district_planning_toggled"):
			host._on_district_planning_toggled(false)
		else:
			set_active(host, false)
	return ok


static func _build_preview_bundle(host, cell_index: int, moving_id: int, locked: bool) -> Dictionary:
	var preview: Dictionary = host._player_controller.preview_admin_district(cell_index, moving_id) \
		if host._player_controller.has_method("preview_admin_district") else {"ok": false}
	var cell_name := _describe_candidate_cell(host, cell_index)
	var ok := bool(preview.get("ok", false))
	var can_create := bool(preview.get("can_create", ok))
	if ok and can_create:
		var covered: PackedInt32Array = preview.get("covered_cells", PackedInt32Array())
		var newly_cells: PackedInt32Array = preview.get("newly_covered_cells", PackedInt32Array())
		var reassigned_cells: PackedInt32Array = preview.get("reassigned_cells", PackedInt32Array())
		var abandoned_cells: PackedInt32Array = preview.get("abandoned_cells", PackedInt32Array())
		var newly := int(preview.get("newly_covered_count", covered.size()))
		var reassigned := int(preview.get("reassigned_count", 0))
		var abandoned := int(preview.get("abandoned_count", abandoned_cells.size()))
		var pop := float(preview.get("impact", {}).get("covered_population", 0))
		return {
			"valid": true,
			"locked": locked,
			"cell_index": cell_index,
			"name": cell_name,
			"covered_cells": covered,
			"newly_covered_cells": newly_cells if not newly_cells.is_empty() else covered,
			"reassigned_cells": reassigned_cells,
			"abandoned_cells": abandoned_cells,
			"covered_count": covered.size(),
			"newly_covered_count": newly,
			"reassigned_count": reassigned,
			"abandoned_count": abandoned,
			"covered_population": pop,
			"impact": preview.get("impact", {}),
			"changed_cells": preview.get("changed_cells", PackedInt32Array()),
			"changed_district_ids": preview.get("changed_district_ids", PackedInt32Array()),
		}
	return {
		"valid": false,
		"locked": false,
		"cell_index": cell_index,
		"name": cell_name,
		"reason": reason_cn(String(preview.get("reason", "district_center_not_owned_land"))),
	}


static func _apply_preview_visuals(host, built: Dictionary) -> void:
	var valid := bool(built.get("valid", false))
	var locked := bool(built.get("locked", false))
	var cell_index := int(built.get("cell_index", -1))
	var is_move := int(host._district_planning_moving_id) > 0
	if valid:
		if host._district_hover_layer != null:
			host._district_hover_layer.set_planning_preview({
				"valid": true,
				"center_cell": cell_index,
				"newly_covered_cells": built.get("newly_covered_cells", PackedInt32Array()),
				"reassigned_cells": built.get("reassigned_cells", PackedInt32Array()),
				"abandoned_cells": built.get("abandoned_cells", PackedInt32Array()),
			})
		elif host._player_controller.has_method("highlight_cells"):
			host._player_controller.highlight_cells(built.get("covered_cells", PackedInt32Array()), false)
		if host._country_panel != null:
			host._country_panel.update_district_planning_preview({
				"valid": true,
				"locked": locked,
				"name": String(built.get("name", "己方领土")),
				"covered_count": int(built.get("covered_count", 0)),
				"newly_covered_count": int(built.get("newly_covered_count", 0)),
				"reassigned_count": int(built.get("reassigned_count", 0)),
				"abandoned_count": int(built.get("abandoned_count", 0)),
				"covered_population": float(built.get("covered_population", 0.0)),
			})
		_render_bar_preview(host, built, is_move)
	else:
		if host._player_controller.has_method("clear_cell_highlights"):
			host._player_controller.clear_cell_highlights()
		if host._district_hover_layer != null:
			host._district_hover_layer.set_planning_preview({
				"valid": false,
				"center_cell": cell_index,
			})
		if host._country_panel != null:
			host._country_panel.update_district_planning_preview({
				"valid": false,
				"locked": false,
				"name": String(built.get("name", "所选地块")),
				"reason": String(built.get("reason", "条件不满足")),
			})
		_render_bar_error(host, String(built.get("name", "所选地块")),
			String(built.get("reason", "条件不满足")), is_move)


static func _ensure_bar(host) -> void:
	var bar = host.get("_district_planning_bar")
	if bar != null and is_instance_valid(bar):
		if bar.has_method("move_to_front"):
			bar.move_to_front()
		return
	var parent: Node = null
	if host is Node:
		parent = (host as Node).get_node_or_null("UIRoot/ModalLayer")
	if parent == null and host._cell_hover_card != null:
		parent = host._cell_hover_card.get_parent()
	if parent == null:
		return
	bar = PlanningBar.new()
	parent.add_child(bar)
	bar.move_to_front()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 36)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.confirm_pressed.connect(func(custom_name: String) -> void: confirm_selected(host, custom_name))
	DossierSource.watch_bar(bar, func() -> void:
		if not is_active(host) or BoundaryRoutes.is_active(host):
			return
		var selected := _selected_cell(host)
		var target := selected if selected >= 0 else int(host._district_planning_hover_cell)
		if target < 0:
			return
		var refreshed := _build_preview_bundle(host, target, int(host._district_planning_moving_id), selected >= 0)
		if selected >= 0:
			_set_selected(host, selected, refreshed)
		_apply_preview_visuals(host, refreshed))
	bar.reselect_pressed.connect(func() -> void: clear_selected_candidate(host))
	bar.cancel_pressed.connect(func() -> void: host._on_district_planning_toggled(false))
	host.set("_district_planning_bar", bar)


static func _dismiss_bar(host) -> void:
	var bar = host.get("_district_planning_bar")
	if bar != null and is_instance_valid(bar):
		bar.dismiss()


static func _render_bar_idle(host) -> void:
	var bar = host.get("_district_planning_bar")
	if bar == null or not is_instance_valid(bar):
		return
	var is_move := int(host._district_planning_moving_id) > 0
	bar.show_state({
		"title": "地图迁治 · 请选择新治所地块" if is_move else "设立新行政区 · 请选择治所地块",
		"meta": "悬停己方陆地格预览辐射范围，单击锁定候选格后在此确认（次日生效）",
		"can_confirm": false,
		"locked": false,
		"allow_name": false,
		"danger": false,
		"confirm_text": "确认迁治" if is_move else "确认设立",
	})


static func _render_bar_preview(host, built: Dictionary, is_move: bool) -> void:
	var bar = host.get("_district_planning_bar")
	if bar == null or not is_instance_valid(bar):
		return
	var locked := bool(built.get("locked", false))
	var cell_name := String(built.get("name", "己方领土"))
	var covered := int(built.get("covered_count", 0))
	var newly := int(built.get("newly_covered_count", 0))
	var reassigned := int(built.get("reassigned_count", 0))
	var abandoned := int(built.get("abandoned_count", 0))
	var pop := float(built.get("covered_population", 0.0))
	var parts := PackedStringArray([
		"预计管辖 %d 格" % covered,
		"新归区散地 %d 格" % newly,
	])
	if reassigned > 0:
		parts.append("改划邻区 %d 格" % reassigned)
	if abandoned > 0:
		parts.append("迁出退回散地 %d 格" % abandoned)
	parts.append("覆盖人口 %s" % UITokens.format_compact_number_cn(pop))
	var lines := PackedStringArray([" · ".join(parts)])
	var changes := DossierSource.impact_text(built.get("impact", {}),
		DossierSource.district_names(host._player_controller))
	if not changes.is_empty():
		lines.append(changes)
	if built.get("revised", false):
		lines.append("区划影响已更新，请核对后再次确认。")
	else:
		lines.append("点其他己方格可切换对比，确认后次日生效" if locked else "单击地图锁定此选址")
	var prefix := ("确认迁治至" if locked else "迁治预览") if is_move \
		else ("确认设立治所" if locked else "选址预览")
	bar.show_state({
		"title": "%s · %s" % [prefix, cell_name],
		"meta": "\n".join(lines),
		"can_confirm": locked and DossierSource.impact_ready(built),
		"locked": locked,
		"allow_name": locked and not is_move,
		"danger": false,
		"confirm_text": "确认迁治" if is_move else "确认设立",
	})


static func _render_bar_error(host, cell_name: String, why: String, is_move: bool) -> void:
	var bar = host.get("_district_planning_bar")
	if bar == null or not is_instance_valid(bar):
		return
	var locked := _selected_cell(host) >= 0
	bar.show_state({
		"title": "%s — 无法在此%s" % [cell_name, "迁治" if is_move else "设立治所"],
		"meta": why,
		"can_confirm": false,
		"locked": locked,
		"allow_name": locked and not is_move,
		"danger": true,
		"confirm_text": "确认迁治" if is_move else "确认设立",
	})


## GameUIManager 没有 _generator。世界绑定时经济门面已经落在 _economy_runtime_facade。
static func _economy_facade(host):
	if host == null:
		return null
	var bound = host.get("_economy_runtime_facade")
	if bound != null:
		return bound
	var controller = host.get("_player_controller")
	if controller != null and controller.has_method("get_economy_facade"):
		return controller.get_economy_facade()
	return null


static func _population_summary(host, cell_index: int) -> Dictionary:
	if cell_index < 0:
		return {}
	var eco = _economy_facade(host)
	if eco == null:
		return {}
	var summary: Variant = {}
	if eco.has_method("population_cell_summary"):
		summary = eco.population_cell_summary(cell_index)
	elif eco.has_method("cell_summary"):
		summary = eco.cell_summary(cell_index)
	if not (summary is Dictionary) or not bool((summary as Dictionary).get("ok", true)):
		return {}
	return summary as Dictionary


static func _describe_candidate_cell(host, cell_index: int) -> String:
	var landform := "所选地块"
	var river := false
	var map = host.get("_map") if host != null else null
	if map != null and cell_index >= 0 and cell_index < map.cell_count():
		var c = map.cell_at(cell_index)
		if c != null:
			landform = LandformType.name_cn(c.landform)
			river = bool(c.has_river)
	var s := _population_summary(host, cell_index)
	var sname := ""
	if bool(s.get("settlement_name_active", s.get("name_active", false))):
		sname = String(s.get("settlement_name", "")).strip_edges()
	var parts := PackedStringArray()
	if not sname.is_empty():
		parts.append(sname)
	parts.append(landform)
	if river:
		parts.append("临河")
	return " · ".join(parts)
