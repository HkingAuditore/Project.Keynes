extends RefCounted

const DossierSource = preload("res://scripts/ui/components/district_dossier_source.gd")

## 行政区划「划界」:在地图上点击地块,把它划入目标行政区。
##
## 前台只做三件事:把点击顺序整理成请求、向后台要预览(只读已发布帧)、把确认转发成命令。
## 范围、相邻、治所保护和费用全部由后台判定;这里不读模拟状态做任何归属判断。
##
## 状态存放在宿主的 `_district_boundary_session`(字典,空表示未在划界):
##   district_id      目标行政区
##   pending          按点击顺序排列、已被后台接受的待划入地块
##   release          待解除锁定的地块
##   view             最近一次预览结果
##   submitted        已提交、等待次日生效的地块 {cell: effective_day}
##   message          最近一次提示

const Bar = preload("res://scripts/ui/game_ui/district_boundary_bar.gd")

const REASONS := {
	"country_admin_district_assignment_not_adjacent": "与目标行政区不相邻",
	"country_admin_district_assignment_out_of_range": "超出当前治理范围",
	"country_admin_district_assignment_center_protected": "治所不可划走",
	"country_admin_district_assignment_cell_invalid": "仅可划拨己方陆地",
	"country_admin_district_assignment_noop": "该地块已属于目标行政区",
	"country_admin_district_assignment_cash_insufficient": "国库现金不足",
	"country_admin_district_not_found": "未找到目标行政区",
}


static func new_session(district_id: int) -> Dictionary:
	return {
		"district_id": district_id,
		"pending": PackedInt32Array(),
		"release": PackedInt32Array(),
		"view": {},
		"submitted": {},
		"message": "",
	}


static func is_active(host) -> bool:
	return not host._district_boundary_session.is_empty()


static func reason_cn(code: String) -> String:
	return String(REASONS.get(code, code if not code.is_empty() else "条件不满足"))


## 进入划界后第一次刷新:取治理范围与可点击的邻接地块。
static func begin(host) -> void:
	_ensure_bar(host)
	refresh(host)


static func end(host) -> void:
	host._district_boundary_session = {}
	var bar = host.get("_district_boundary_bar")
	if bar != null and is_instance_valid(bar):
		bar.dismiss()
	if host._district_hover_layer != null:
		host._district_hover_layer.set_planning_preview({})


static func refresh(host) -> void:
	if not is_active(host) or host._player_controller == null:
		return
	var session: Dictionary = host._district_boundary_session
	_expire_submitted(host, session)
	var preview: Dictionary = host._player_controller.preview_cell_assignment(
		int(session.district_id), session.pending, session.release) \
		if host._player_controller.has_method("preview_cell_assignment") else {"ok": false}
	if not bool(preview.get("ok", false)):
		session["view"] = {}
		session["message"] = "划界预览暂不可用"
		_render(host, session, {})
		return
	# 后台拒绝的地块直接从待办里剔除,并说明原因。
	session["pending"] = preview.get("accepted_assign_cells", PackedInt32Array())
	session["release"] = preview.get("accepted_release_cells", PackedInt32Array())
	var rejected: Array = preview.get("rejected", [])
	if not rejected.is_empty():
		var first: Dictionary = rejected[0]
		session["message"] = "无法划拨 #%d:%s" % [int(first.get("cell", -1)), reason_cn(String(first.get("reason", "")))]
	session["view"] = preview
	_render(host, session, preview)


## 点击地图:未选中的合法地块加入待划入,已选中的取消,已锁定的本区地块标记解除。
static func handle_map_cell(host, cell_index: int) -> bool:
	if not is_active(host):
		return false
	if cell_index < 0 or host._player_controller == null:
		return true
	var session: Dictionary = host._district_boundary_session
	_expire_submitted(host, session)
	if (session.submitted as Dictionary).has(cell_index):
		session["message"] = "该地块明日变更归属，暂时无法再次划界。"
		_render(host, session, session.view)
		return true
	session["message"] = ""
	var pending: PackedInt32Array = session.pending
	var release: PackedInt32Array = session.release
	var view: Dictionary = session.view
	var locked: PackedInt32Array = view.get("locked_cells", PackedInt32Array())
	var locked_ids: PackedInt32Array = view.get("locked_district_ids", PackedInt32Array())
	var locked_to_target := false
	for i in locked.size():
		if locked[i] == cell_index and locked_ids[i] == int(session.district_id):
			locked_to_target = true
			break
	var in_pending := pending.find(cell_index) >= 0
	var in_release := release.find(cell_index) >= 0
	if in_pending:
		pending.remove_at(pending.find(cell_index))
	elif in_release:
		release.remove_at(release.find(cell_index))
	elif locked_to_target:
		release.append(cell_index)
	else:
		pending.append(cell_index)
	session["pending"] = pending
	session["release"] = release
	refresh(host)
	return true


static func _target_locked_cells(view: Dictionary, district_id: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var locked: PackedInt32Array = view.get("locked_cells", PackedInt32Array())
	var locked_ids: PackedInt32Array = view.get("locked_district_ids", PackedInt32Array())
	for i in locked.size():
		if i < locked_ids.size() and locked_ids[i] == district_id:
			out.append(locked[i])
	return out


static func handle_hover(host, cell_index: int) -> void:
	if not is_active(host):
		return
	var session: Dictionary = host._district_boundary_session
	var view: Dictionary = session.view
	if cell_index < 0:
		return
	var hint := ""
	var frontier: PackedInt32Array = view.get("legal_frontier", PackedInt32Array())
	var target_locked := _target_locked_cells(view, int(session.district_id))
	if frontier.has(cell_index):
		hint = "单击划入"
	elif (session.pending as PackedInt32Array).has(cell_index):
		hint = "单击取消划入"
	elif (session.release as PackedInt32Array).has(cell_index):
		hint = "单击取消移出"
	elif target_locked.has(cell_index):
		hint = "单击移出（变为独立地区）"
	if hint.is_empty() or String(session.message) == hint:
		return
	session["message"] = hint
	_render(host, session, view)


static func confirm(host) -> void:
	if not is_active(host) or host._player_controller == null:
		return
	var session: Dictionary = host._district_boundary_session
	var pending: PackedInt32Array = session.pending
	var release: PackedInt32Array = session.release
	if pending.is_empty() and release.is_empty():
		return
	var shown: Dictionary = session.view
	refresh(host)
	var fresh: Dictionary = session.view
	if not fresh.get("affordable", false) or not DossierSource.impact_ready(fresh):
		return
	if not DossierSource.same_proposal(shown, fresh) or pending != session.pending or release != session.release:
		session["message"] = "划界影响已更新，请核对后再次确认。"
		_render(host, session, fresh)
		return
	var result: Dictionary
	if pending.is_empty():
		result = host._player_controller.request_command(
			PlayerController.COMMAND_ADMIN_DISTRICT_CLEAR_CELLS, {"cells": release})
	else:
		result = host._player_controller.request_command(
			PlayerController.COMMAND_ADMIN_DISTRICT_ASSIGN_CELLS,
			{"district_id": int(session.district_id), "cells": pending, "release_cells": release})
	var effective_day := (int(host._world_clock.day_index()) + 1) if host._world_clock != null else -1
	if bool(result.get("ok", false)):
		var submitted: Dictionary = session.submitted
		for c in pending:
			submitted[int(c)] = effective_day
		for c in release:
			submitted[int(c)] = effective_day
		session["message"] = ""
		session["pending"] = PackedInt32Array()
		session["release"] = PackedInt32Array()
	else:
		session["message"] = "划界未能提交：%s" % reason_cn(String(result.get("reason", "")))
	refresh(host)


static func _expire_submitted(host, session: Dictionary) -> void:
	if host._world_clock == null:
		return
	var today := int(host._world_clock.day_index())
	var submitted: Dictionary = session.submitted
	for cell in submitted.keys():
		if today >= int(submitted[cell]):
			submitted.erase(cell)


static func _ensure_bar(host) -> void:
	var bar = host.get("_district_boundary_bar")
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
	bar = Bar.new()
	parent.add_child(bar)
	bar.move_to_front()
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 36)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	DossierSource.watch_bar(bar, func() -> void: refresh(host))
	bar.confirm_pressed.connect(func() -> void: confirm(host))
	bar.cancel_pressed.connect(func() -> void: host._on_district_planning_toggled(false))
	host.set("_district_boundary_bar", bar)


static func _render(host, session: Dictionary, view: Dictionary) -> void:
	var pending: PackedInt32Array = session.pending
	var release: PackedInt32Array = session.release
	var cascade: PackedInt32Array = view.get("cascade_released_cells", PackedInt32Array())
	var stranded: PackedInt32Array = view.get("stranded_cells", PackedInt32Array())
	var target_locked := _target_locked_cells(view, int(session.district_id))
	if host._district_hover_layer != null:
		var warn := PackedInt32Array()
		warn.append_array(release)
		warn.append_array(cascade)
		warn.append_array(stranded)
		host._district_hover_layer.set_planning_preview({
			"valid": true,
			"center_cell": -1,
			"newly_covered_cells": view.get("legal_frontier", PackedInt32Array()),
			"reassigned_cells": pending,
			"abandoned_cells": warn,
			"locked_cells": target_locked,
		})
	var bar = host.get("_district_boundary_bar")
	if bar == null or not is_instance_valid(bar):
		return
	var changes := pending.size() + release.size()
	var scale := maxi(1, int(view.get("money_scale", 10000)))
	var total_cost := int(view.get("total_cost", 0))
	var cost_units := float(total_cost) / float(scale)
	var cash_units := float(int(view.get("cash", 0))) / float(scale)
	var affordable := bool(view.get("affordable", true))
	var parts := PackedStringArray()
	parts.append("划入 %d · 移出 %d" % [pending.size(), release.size()])
	if total_cost <= 0 and int(view.get("boundary_change_cost", 0)) <= 0:
		parts.append("免费调整")
	else:
		parts.append("费用 %s · 国库 %s" % [UITokens.format_compact_number_cn(cost_units), UITokens.format_compact_number_cn(cash_units)])
	if not cascade.is_empty():
		parts.append("连带移出 %d 格" % cascade.size())
	if not stranded.is_empty():
		parts.append("原行政区将出现 %d 格飞地" % stranded.size())
	var lines := PackedStringArray([" · ".join(parts)])
	var names := DossierSource.district_names(host._player_controller)
	var impact := DossierSource.impact_text(view.get("impact", {}), names)
	if changes > 0 and not impact.is_empty():
		lines.append(impact)
	var note := String(session.message)
	if not note.is_empty():
		lines.append(note)
	if not affordable and changes > 0:
		lines.append("国库现金不足")
	bar.show_state({
		"title": "划界 · %s" % names.get(int(session.district_id), "地方辖区"),
		"meta": "\n".join(lines),
		"can_confirm": changes > 0 and affordable and DossierSource.impact_ready(view),
		"danger": not affordable and changes > 0,
		"confirm_text": "确认划界(%d 格)" % changes if changes > 0 else "确认划界",
	})
