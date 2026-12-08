extends RefCounted

## 政务「行政区划」地图停靠选址与迁治规划路由：
## 负责侧边停靠、自动切换行政区划叠加层、三色分层悬停实时预览（新增/划拨/迁出退回）与点击落印设立或迁治。
## 手动划界（`moving_district_id < 0`，即 -目标行政区编号）复用同一套停靠、叠加层与悬停分发，
## 具体交互在 `district_boundary_brush_routes.gd`。

const BoundaryRoutes = preload("res://scripts/ui/game_ui/district_boundary_brush_routes.gd")


static func is_active(host) -> bool:
	return bool(host._district_planning_active) and host._country_panel != null \
		and host._country_panel.is_panel_open()


static func set_active(host, active: bool, moving_district_id: int = 0) -> void:
	host._district_planning_active = active
	# 负责区分三种规划:新设治所(0)、迁治(>0)、手动划界(<0,即 -目标行政区编号)。
	var boundary_district_id := -moving_district_id if active and moving_district_id < 0 else 0
	host._district_planning_moving_id = moving_district_id if active and moving_district_id > 0 else 0
	if boundary_district_id > 0:
		host._district_boundary_session = BoundaryRoutes.new_session(boundary_district_id)
	elif not host._district_boundary_session.is_empty():
		BoundaryRoutes.end(host)
	host._district_planning_hover_cell = -1
	if host._district_hover_layer != null:
		host._district_hover_layer.set_planning_mode(active)
	if active:
		if host._country_panel != null and host._country_panel.is_panel_open():
			host._country_panel.set_docked(true)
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
		return
	if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
		host._player_controller.clear_cell_highlights()
	if host._district_planning_enabled_overlay:
		host._district_planning_enabled_overlay = false
		host.map_overlay_cleared.emit()
	if host._country_panel != null:
		host._country_panel.exit_district_planning()
		if host._country_panel.is_panel_open() and host._country_panel.is_docked():
			host._country_panel.set_docked(false)


static func reason_cn(code: String) -> String:
	match code.strip_edges():
		"district_center_not_owned_land":
			return "仅可在己方陆地格设立或迁入治所"
		"district_center_already_exists":
			return "该地块已是行政中心，请选择其他己方陆地格"
		"district_limit_reached":
			return "已达行政区名额上限，推进时代或研究行政科技可扩充名额"
		"district_not_found":
			return "未找到目标行政区"
		"district_capital_cannot_be_removed":
			return "首都直辖区不可撤销"
		"district_capital_cannot_be_moved":
			return "首都直辖区不可迁治"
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
		return

	var moving_id := int(host._district_planning_moving_id)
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
		if host._district_hover_layer != null:
			host._district_hover_layer.set_planning_preview({
				"valid": true,
				"center_cell": cell_index,
				"newly_covered_cells": newly_cells if not newly_cells.is_empty() else covered,
				"reassigned_cells": reassigned_cells,
				"abandoned_cells": abandoned_cells,
			})
		elif host._player_controller.has_method("highlight_cells"):
			host._player_controller.highlight_cells(covered, false)
		var newly := int(preview.get("newly_covered_count", covered.size()))
		var reassigned := int(preview.get("reassigned_count", 0))
		var abandoned := int(preview.get("abandoned_count", abandoned_cells.size()))
		var pop := float(preview.get("covered_population", 0.0))
		if pop <= 0.0 and not covered.is_empty():
			pop = _estimate_covered_population(host, covered)
		if host._country_panel != null:
			host._country_panel.update_district_planning_preview({
				"valid": true,
				"name": cell_name,
				"covered_count": covered.size(),
				"newly_covered_count": newly,
				"reassigned_count": reassigned,
				"abandoned_count": abandoned,
				"covered_population": pop,
			})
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
				"name": cell_name,
				"reason": reason_cn(String(preview.get("reason", "district_center_not_owned_land"))),
			})


static func _describe_candidate_cell(host, cell_index: int) -> String:
	var landform := "所选地块"
	var river := false
	if host._map != null and cell_index >= 0 and cell_index < host._map.cell_count():
		var c = host._map.cell_at(cell_index)
		if c != null:
			landform = LandformType.name_cn(c.landform)
			river = bool(c.has_river)
	var sname := ""
	if host._generator != null and host._generator.has_method("get_economy_facade"):
		var eco = host._generator.get_economy_facade()
		if eco != null and eco.has_method("cell_summary"):
			var s: Dictionary = eco.cell_summary(cell_index)
			if bool(s.get("name_active", false)):
				sname = String(s.get("settlement_name", "")).strip_edges()
	var parts := PackedStringArray()
	if not sname.is_empty():
		parts.append(sname)
	parts.append(landform)
	if river:
		parts.append("临河")
	return " · ".join(parts)


static func _estimate_covered_population(host, covered: PackedInt32Array) -> float:
	if host == null or host._generator == null or not host._generator.has_method("get_economy_facade"):
		return 0.0
	var eco = host._generator.get_economy_facade()
	if eco == null or not eco.has_method("cell_summary"):
		return 0.0
	var total := 0.0
	for c in covered:
		var s: Dictionary = eco.cell_summary(int(c))
		total += float(s.get("population", 0.0))
	return total


static func handle_map_cell(host, cell_index: int) -> bool:
	if not is_active(host):
		return false
	if BoundaryRoutes.is_active(host):
		return BoundaryRoutes.handle_map_cell(host, cell_index)
	if cell_index < 0 or host._player_controller == null:
		return true
	var moving_id := int(host._district_planning_moving_id)
	var is_move := moving_id > 0
	if host._player_controller.has_method("preview_admin_district"):
		var preview: Dictionary = host._player_controller.preview_admin_district(cell_index, moving_id)
		if not bool(preview.get("ok", false)) or not bool(preview.get("can_create", false)):
			var why := reason_cn(String(preview.get("reason", "district_center_not_owned_land")))
			if host._country_panel != null:
				host._country_panel.notify_district_planning_result(false,
					"无法在此%s：%s" % ["迁治" if is_move else "设立治所", why])
			return true

	var cmd := PlayerController.COMMAND_ADMIN_DISTRICT_MOVE if is_move \
		else PlayerController.COMMAND_ADMIN_DISTRICT_ADD
	var payload := {"district_id": moving_id, "center_cell": cell_index} if is_move \
		else {"center_cell": cell_index}
	var res: Dictionary = host._player_controller.request_command(cmd, payload)
	var ok := bool(res.get("ok", false))
	if ok:
		host._district_planning_hover_cell = -1
		if host._player_controller.has_method("clear_cell_highlights"):
			host._player_controller.clear_cell_highlights()
		if host._district_hover_layer != null:
			var eff_day: int = (int(host._world_clock.day_index()) + 1) if host._world_clock != null else -1
			host._district_hover_layer.set_planning_preview({})
			host._district_hover_layer.add_pending_seat(cell_index, eff_day,
				"待迁治所" if is_move else "待设治所")
	var msg := ("已落印迁治至 #%d，原特化税率与区名完整保留，次日生效。" % cell_index if is_move
		else "已落印设立新行政中心，次日生效。") if ok \
		else ("无法在此%s：%s" % ["迁治" if is_move else "设立治所", reason_cn(String(res.get("reason", "")))])
	if host._country_panel != null:
		host._country_panel.notify_district_planning_result(ok, msg, moving_id if is_move else 0, cell_index)
	return true
