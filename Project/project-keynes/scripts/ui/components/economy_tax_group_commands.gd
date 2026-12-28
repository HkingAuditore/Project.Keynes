extends RefCounted

const UIAudioFeedback := preload("res://scripts/ui/ui_audio_feedback.gd")

const TAX_GROUP_BATCH_LIMIT := 256
const TAX_MODE_PERCENT_BP := 0
const TAX_MODE_ABSOLUTE := 1

var _workspace = null
var _groups_by_key: Dictionary = {}


## 公开供测试与回调使用：把组内支持 `kind` 的全部项按 256 分块提交为同一税率与口径。
func submit_group_rate(key: String, kind: String, rate_bp: int,
		mode: int = TAX_MODE_PERCENT_BP) -> Dictionary:
	var entry: Dictionary = _groups_by_key.get(key, {})
	if entry.is_empty() or _workspace == null:
		return {"ok": false, "reason": "unknown_group"}
	var controller = _workspace._player_controller
	if controller == null or not controller.has_method("request_command"):
		_workspace._set_status("暂时无法批量调整税率。", true)
		return {"ok": false, "reason": "controller_unavailable"}
	var target_ids := _target_ids_for_kind(entry, kind)
	if target_ids.is_empty():
		return {"ok": false, "reason": "empty_group"}
	var district_id: int = _workspace.selected_district_id() if _workspace.has_method("selected_district_id") else 0
	var chunks_total := 0
	var chunks_failed := 0
	var submitted := 0
	var first_reason := ""
	if district_id > 0:
		var d_res: Dictionary = EconomyWorkspace.TaxCommands.submit_district_group_command(
			_workspace, district_id, kind, target_ids, true, rate_bp, mode,
			func(item_id: String) -> void: _apply_optimistic_item(kind, item_id, rate_bp, mode, true))
		chunks_total = int(d_res.total); chunks_failed = int(d_res.failed)
		submitted = int(d_res.submitted); first_reason = String(d_res.reason)
	else:
		for chunk in _chunk_ids(target_ids):
			chunks_total += 1
			var result: Dictionary = controller.request_command(&"country.tax.set_override_group", {
				"kind": int(_workspace.TAX_KIND[kind]), "item_ids": chunk,
				"rate_basis_points": rate_bp, "tax_assessment_mode": mode})
			if not bool(result.get("ok", false)):
				chunks_failed += 1
				if first_reason.is_empty():
					first_reason = String(result.get("message", result.get("reason", "被拒")))
				continue
			submitted += chunk.size()
			for item_id in chunk: _apply_optimistic_item(kind, String(item_id), rate_bp, mode, true)
	_workspace._refresh_page()
	var header_ctrl := entry.get("header") as Control
	if chunks_failed == 0:
		_workspace._set_status("")
		UIAnimation.stamp_confirm(header_ctrl); UIAudioFeedback.play_for(header_ctrl, &"confirm")
		return {"ok": true, "submitted": submitted, "chunks": chunks_total}
	_workspace._set_status("「%s」整组设值部分失败（%s）" % [String(entry.label), first_reason], true)
	UIAnimation.reject_shake(header_ctrl); UIAudioFeedback.play_for(header_ctrl, &"close")
	return {"ok": false, "submitted": submitted, "chunks": chunks_total,
		"failed_chunks": chunks_failed, "reason": first_reason}


func submit_group_clear(key: String, kind: String) -> Dictionary:
	var entry: Dictionary = _groups_by_key.get(key, {})
	if entry.is_empty() or _workspace == null:
		return {"ok": false, "reason": "unknown_group"}
	var controller = _workspace._player_controller
	if controller == null or not controller.has_method("request_command"):
		_workspace._set_status("暂时无法批量恢复默认税率。", true)
		return {"ok": false, "reason": "controller_unavailable"}
	var target_ids := _target_ids_for_kind(entry, kind)
	if target_ids.is_empty():
		return {"ok": false, "reason": "empty_group"}
	var chunks_total := 0
	var chunks_failed := 0
	var submitted := 0
	var first_reason := ""
	var district_id: int = _workspace.selected_district_id() if _workspace.has_method("selected_district_id") else 0
	var default_rate: int = _workspace._default_rate(kind)
	var default_mode: int = _workspace._default_mode(kind)
	if district_id > 0:
		var d_res: Dictionary = EconomyWorkspace.TaxCommands.submit_district_group_command(
			_workspace, district_id, kind, target_ids, false, default_rate, default_mode,
			func(item_id: String) -> void: _apply_optimistic_item(kind, item_id, default_rate, default_mode, false))
		chunks_total = int(d_res.total); chunks_failed = int(d_res.failed)
		submitted = int(d_res.submitted); first_reason = String(d_res.reason)
	else:
		for chunk in _chunk_ids(target_ids):
			chunks_total += 1
			var result: Dictionary = controller.request_command(&"country.tax.clear_override_group", {
				"kind": int(_workspace.TAX_KIND[kind]), "item_ids": chunk})
			if not bool(result.get("ok", false)):
				chunks_failed += 1
				if first_reason.is_empty():
					first_reason = String(result.get("message", result.get("reason", "被拒")))
				continue
			submitted += chunk.size()
			for item_id in chunk: _apply_optimistic_item(kind, String(item_id), default_rate, default_mode, false)
	_workspace._refresh_page()
	var header_ctrl := entry.get("header") as Control
	if chunks_failed == 0:
		_workspace._set_status("")
		UIAnimation.stamp_confirm(header_ctrl); UIAudioFeedback.play_for(header_ctrl, &"confirm")
		return {"ok": true, "submitted": submitted, "chunks": chunks_total}
	_workspace._set_status("「%s」整组重置部分失败（%s）" % [String(entry.label), first_reason], true)
	UIAnimation.reject_shake(header_ctrl); UIAudioFeedback.play_for(header_ctrl, &"close")
	return {"ok": false, "submitted": submitted, "chunks": chunks_total,
		"failed_chunks": chunks_failed, "reason": first_reason}


func _apply_optimistic_item(kind: String, item_id: String, rate_bp: int,
		mode: int, has_override: bool) -> void:
	_workspace._mark_pending(kind, item_id, rate_bp, "set" if has_override else "clear", mode)
	_workspace._submitted_tax["%s:%s" % [kind, item_id]] = {
		"rate": rate_bp, "mode": mode, "has_override": has_override}
	var card: Dictionary = _workspace._rows.get(
		"%s:%s" % [_workspace._kind_page(kind), item_id], {})
	if card.is_empty():
		return
	var spin := (card.spins as Dictionary)[kind] as SpinBox
	_workspace._set_spin_basis_points(spin, rate_bp, mode)
	spin.get_line_edit().add_theme_color_override("font_color",
		UITokens.BRASS_HIGHLIGHT if has_override else UITokens.ARCHIVE_INK_MUTED)
	(card.rates as Dictionary)[kind] = rate_bp
	(card.assessment_modes as Dictionary)[kind] = mode
	var mode_button := (card.modes as Dictionary).get(kind) as OptionButton
	if mode_button != null:
		var popup := mode_button.get_popup()
		if popup == null or not popup.visible:
			var select_index := mode_button.get_item_index(mode)
			if select_index >= 0 and mode_button.selected != select_index:
				mode_button.select(select_index)
	(card.overridden as Dictionary)[kind] = has_override
	((card.resets as Dictionary)[kind] as Button).visible = has_override
	_workspace._refresh_override_frame(card)


func _target_ids_for_kind(entry: Dictionary, kind: String) -> PackedStringArray:
	var page := String(entry.page)
	var out := PackedStringArray()
	for item_id in (entry.item_ids as PackedStringArray):
		var card: Dictionary = _workspace._rows.get("%s:%s" % [page, String(item_id)], {})
		if card.is_empty() or bool(card.get("is_default", false)):
			continue
		if (card.kinds as Array).has(kind):
			out.append(String(item_id))
	return out


static func _chunk_ids(ids: PackedStringArray) -> Array:
	var out: Array = []
	var index := 0
	while index < ids.size():
		var end := mini(index + TAX_GROUP_BATCH_LIMIT, ids.size())
		var chunk := PackedStringArray()
		for cursor in range(index, end): chunk.append(ids[cursor])
		out.append(chunk)
		index = end
	return out
