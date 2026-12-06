extends RefCounted

const SHARE_FULL_BP := 10000
const TOGGLE_KEY_BY_COMMAND := {
	&"military.config.auto_retrain": "auto_retrain",
	&"military.force.set_levy": "levy_enabled",
	&"military.force.set_auto_discharge": "auto_discharge",
}


## 将本地尚未被原生快照追上的乐观修改合并进 `forces`，保证暂停状态下连续调整
## 兵种比例、装备采购、三项开关与兵营暂停都能即时生效、可连续累加，不弹回旧值。
static func apply_pending_forces(host, raw_forces: Dictionary) -> Dictionary:
	var pending: Dictionary = host._pending_forces
	var handle := int(host._vm.country_handle())
	if handle > 0 and int(pending.get("country", 0)) != handle:
		pending.clear()
		pending["country"] = handle
		host._target_pending_mode = -1
		host._target_pending_value = -1.0
	var forces := raw_forces.duplicate(false)
	for key in ["quality_policy", "auto_retrain", "levy_enabled", "auto_discharge"]:
		if not pending.has(key):
			continue
		if forces.get(key) == pending[key]:
			pending.erase(key)
		else:
			forces[key] = pending[key]
	var pending_shares: Dictionary = pending.get("shares", {})
	if not pending_shares.is_empty() and host._vm.available():
		var native_shares: Dictionary = host._vm.shares_by_unit()
		var merged_shares := native_shares.duplicate(false)
		for unit_id in pending_shares.keys():
			var wanted := int(pending_shares[unit_id])
			if int(native_shares.get(unit_id, 0)) == wanted:
				pending_shares.erase(unit_id)
			elif wanted > 0:
				merged_shares[unit_id] = wanted
			else:
				merged_shares.erase(unit_id)
		if pending_shares.is_empty():
			pending.erase("shares")
		else:
			forces["shares"] = host._vm.share_segments(merged_shares)
			forces["share_total"] = host._vm._share_total(merged_shares)
			forces["units"] = host._vm.unit_share_rows(merged_shares)
	var pending_barracks: Dictionary = pending.get("barracks_paused", {})
	if not pending_barracks.is_empty():
		var rows: Array = []
		var seen_cells := {}
		for row_value in forces.get("barracks", []):
			var row: Dictionary = (row_value as Dictionary).duplicate(false)
			var cell := int(row.get("cell", -1))
			seen_cells[cell] = true
			if pending_barracks.has(cell):
				var wanted_paused := bool(pending_barracks[cell])
				if bool(row.get("paused", false)) == wanted_paused:
					pending_barracks.erase(cell)
				else:
					row["paused"] = wanted_paused
					var disrepair := bool(row.get("disrepair", false))
					row["status"] = "失修" if disrepair else ("暂停" if wanted_paused else "招募中")
			rows.append(row)
		for cell_key in pending_barracks.keys():
			if not seen_cells.has(int(cell_key)):
				pending_barracks.erase(cell_key)
		if pending_barracks.is_empty():
			pending.erase("barracks_paused")
		forces["barracks"] = rows
	return forces


## 根据国家当前规模自适应招募滑条上限与步进：小国（几十到几百人）可按 10 人精调，
## 中后期随兵额与目标自动升档，不再在 40 人部落里拖 0..50000 滑条。
static func sync_target_slider_range(host, mode: int, current_value: float) -> void:
	var posts := float(host._vm.snapshot().get("post_count", 0))
	var soldiers := float(host._vm.snapshot().get("soldiers_total", 0))
	var per := float(host._forces.get("per_soldier_cost", 0)) / MilitaryViewModel.MONEY_SCALE
	var ceiling: float = host.HEADCOUNT_MAX if mode == 0 else host.BUDGET_MAX
	var anchor := current_value
	if mode == 0:
		anchor = maxf(anchor, maxf(posts * 1.5, soldiers * 1.5))
	else:
		var est := maxf(posts, soldiers) * (per if per > 0.0 else 0.5)
		anchor = maxf(anchor, est * 1.5)
	var tiers: Array = [
		[400.0, 1000.0, 10.0],
		[1500.0, 3000.0, 50.0],
		[6000.0, 10000.0, 100.0],
		[22000.0, 30000.0, 100.0],
		[ceiling, ceiling, 200.0],
	]
	var max_val := ceiling
	var step_val := 100.0 if mode == 0 else 50.0
	for tier in tiers:
		if anchor <= float(tier[0]):
			max_val = minf(ceiling, float(tier[1]))
			step_val = float(tier[2])
			break
	if host._target_slider.max_value < max_val or (not host._slider_dragging and absf(host._target_slider.max_value - max_val) > 0.5):
		host._target_slider.max_value = max_val
	host._target_slider.step = step_val


static func _update_target_readout(host) -> void:
	var budget_mode: bool = host._mode_budget.button_pressed
	var per := float(host._forces.get("per_soldier_cost", 0)) / MilitaryViewModel.MONEY_SCALE
	var value: float = host._target_slider.value
	host._target_value_icon.visible = budget_mode
	host._cost_icon.visible = not budget_mode and per > 0.0
	if budget_mode:
		host._target_value.text = "%s / 日" % UITokens.format_compact_number_cn(value, 1)
		host._cost_caption.text = "约维持 %s 人" % (UITokens.format_compact_number_cn(
			value / per, 0) if per > 0.0 else "—")
		host._cost_value.text = ""
	else:
		host._target_value.text = "%s 人" % UITokens.format_compact_number_cn(value, 1)
		host._cost_caption.text = "日军费约" if per > 0.0 else ""
		host._cost_value.text = UITokens.format_compact_number_cn(value * per, 1) if per > 0.0 else ""
	MoneyDisplay.apply_icon(host._target_value_icon, 20)
	MoneyDisplay.apply_icon(host._cost_icon, 14)


static func _on_target_value_changed(host, _value: float) -> void:
	_update_target_readout(host)
	if host._slider_dragging:
		return
	if host._target_commit_timer != null:
		host._target_commit_timer.start()


static func _on_target_drag_ended(host, _changed_value: bool) -> void:
	host._slider_dragging = false
	_commit_target(host)


static func _commit_target(host) -> void:
	if host._target_commit_timer != null:
		host._target_commit_timer.stop()
	_submit_target(host, 1 if host._mode_budget.button_pressed else 0)


static func step_target(host, direction: int) -> void:
	var mode := 1 if host._mode_budget.button_pressed else 0
	var ceiling: float = host.BUDGET_MAX if mode == 1 else host.HEADCOUNT_MAX
	var step := maxf(1.0, float(host._target_slider.step))
	var next := clampf(host._target_slider.value + float(direction) * step, 0.0, ceiling)
	if next > host._target_slider.max_value:
		sync_target_slider_range(host, mode, next * 1.2)
	host._target_slider.set_value_no_signal(next)
	_update_target_readout(host)
	_commit_target(host)


static func set_target_to_barracks(host) -> void:
	var posts := float(host._vm.snapshot().get("post_count", 0))
	if posts <= 0.0:
		return
	host._mode_headcount.set_pressed_no_signal(true)
	host._mode_budget.set_pressed_no_signal(false)
	sync_target_slider_range(host, 0, posts)
	host._target_slider.set_value_no_signal(clampf(posts, 0.0, host.HEADCOUNT_MAX))
	_update_target_readout(host)
	_submit_target(host, 0)


static func _on_target_mode(host, mode: int) -> void:
	host._mode_headcount.set_pressed_no_signal(mode == 0)
	host._mode_budget.set_pressed_no_signal(mode == 1)
	var current_mode: int = host._target_pending_mode if host._target_pending_mode >= 0 \
		else int(host._forces.get("target_mode", 0))
	if mode == current_mode:
		return
	var per := float(host._forces.get("per_soldier_cost", 0)) / MilitaryViewModel.MONEY_SCALE
	var converted: float = host._target_slider.value
	if per > 0.0:
		converted = host._target_slider.value * per if mode == 1 else host._target_slider.value / per
	sync_target_slider_range(host, mode, converted)
	host._target_slider.set_value_no_signal(clampf(converted, 0.0, host._target_slider.max_value))
	_update_target_readout(host)
	_submit_target(host, mode)


static func _submit_target(host, mode: int) -> void:
	var value: float = host._target_slider.value
	if mode == host._target_pending_mode and is_equal_approx(value, host._target_pending_value):
		return
	var raw := int(round(value * MilitaryViewModel.MONEY_SCALE)) if mode == 1 else int(round(value))
	host._target_pending_mode = mode
	host._target_pending_value = value
	var result: Dictionary = host._request(
		host.PlayerControllerScript.COMMAND_MILITARY_FORCE_TARGET, {"mode": mode, "value": raw})
	if bool(result.get("ok", false)):
		return
	host._target_pending_mode = -1
	host._target_pending_value = -1.0


static func on_quality_policy(host, policy: int) -> void:
	var prev_exists: bool = host._pending_forces.has("quality_policy")
	var prev_val = host._pending_forces.get("quality_policy")
	host._pending_forces["quality_policy"] = policy
	host._mode_quality_sync(policy)
	var result: Dictionary = host._request(
		host.PlayerControllerScript.COMMAND_MILITARY_QUALITY_POLICY, {"policy": policy})
	if not bool(result.get("ok", false)):
		if prev_exists:
			host._pending_forces["quality_policy"] = prev_val
		else:
			host._pending_forces.erase("quality_policy")
		if host._vm.available():
			host._refresh_forces()


static func on_toggle(host, enabled: bool, command: StringName) -> void:
	var key := String(TOGGLE_KEY_BY_COMMAND.get(command, ""))
	var prev_exists: bool = not key.is_empty() and host._pending_forces.has(key)
	var prev_val = host._pending_forces.get(key) if prev_exists else null
	if not key.is_empty():
		host._pending_forces[key] = enabled
	var result: Dictionary = host._request(command, {"enabled": enabled})
	if not bool(result.get("ok", false)) and not key.is_empty():
		if prev_exists:
			host._pending_forces[key] = prev_val
		else:
			host._pending_forces.erase(key)
		if host._vm.available():
			host._refresh_forces()


static func on_barracks_action(host, cell: int, action_id: String) -> void:
	var paused := action_id == "pause"
	var pending_map: Dictionary = host._pending_forces.get("barracks_paused", {})
	var prev_exists := pending_map.has(cell)
	var prev_val = pending_map.get(cell)
	pending_map[cell] = paused
	host._pending_forces["barracks_paused"] = pending_map
	if host._vm.available():
		host._refresh_forces()
	var result: Dictionary = host._request(
		host.PlayerControllerScript.COMMAND_MILITARY_BARRACKS,
		{"cell": cell, "paused": paused})
	if not bool(result.get("ok", false)):
		if prev_exists:
			pending_map[cell] = prev_val
		else:
			pending_map.erase(cell)
		if pending_map.is_empty():
			host._pending_forces.erase("barracks_paused")
		if host._vm.available():
			host._refresh_forces()


static func _on_roster_step(host, unit_id: String, delta_bp: int) -> void:
	var current := _current_unit_bp(host, unit_id)
	var others := _other_units_bp(host, unit_id)
	var ceiling := maxi(0, SHARE_FULL_BP - others)
	var target := clampi(current + delta_bp, 0, ceiling)
	if target == current:
		return
	set_unit_share(host, unit_id, target)


static func set_unit_share(host, unit_id: String, desired_bp: int) -> void:
	if unit_id.is_empty():
		return
	var current := _current_unit_bp(host, unit_id)
	var others := _other_units_bp(host, unit_id)
	var target := clampi(desired_bp, 0, maxi(0, SHARE_FULL_BP - others))
	if target == current:
		return
	var pending_shares: Dictionary = host._pending_forces.get("shares", {})
	var prev_exists := pending_shares.has(unit_id)
	var prev_val = pending_shares.get(unit_id)
	pending_shares[unit_id] = target
	host._pending_forces["shares"] = pending_shares
	_apply_local_share_preview(host, unit_id, target)
	var result: Dictionary = host._request(
		host.PlayerControllerScript.COMMAND_MILITARY_CONFIG_SHARES,
		{"unit": unit_id, "bp": target})
	if bool(result.get("ok", false)):
		return
	if prev_exists:
		pending_shares[unit_id] = prev_val
	else:
		pending_shares.erase(unit_id)
	if pending_shares.is_empty():
		host._pending_forces.erase("shares")
	if host._vm.available():
		host._refresh_forces()


static func clear_all_shares(host) -> void:
	var units_to_clear: Array[String] = []
	for unit in host._forces.get("units", []):
		if bool(unit.get("is_militia_row", false)):
			continue
		if int(unit.get("bp", 0)) > 0:
			units_to_clear.append(String(unit.get("id", "")))
	for unit_id in units_to_clear:
		set_unit_share(host, unit_id, 0)


static func _on_share_bar_clicked(host, unit_id: String, ratio: float) -> void:
	if unit_id.is_empty() or unit_id == "militia":
		return
	var current := _current_unit_bp(host, unit_id)
	if current <= 0:
		return
	var snapped := int(round(float(current) * clampf(ratio, 0.0, 1.0) / 100.0)) * 100
	set_unit_share(host, unit_id, snapped)


static func _current_unit_bp(host, unit_id: String) -> int:
	for unit in host._forces.get("units", []):
		if String(unit.get("id", "")) == unit_id:
			return int(unit.get("bp", 0))
	return 0


static func _other_units_bp(host, unit_id: String) -> int:
	var others := 0
	for unit in host._forces.get("units", []):
		if bool(unit.get("is_militia_row", false)):
			continue
		if String(unit.get("id", "")) != unit_id:
			others += maxi(0, int(unit.get("bp", 0)))
	return others


static func _apply_local_share_preview(host, unit_id: String, target: int) -> void:
	if host._vm.available():
		host._refresh_forces()
		return
	# 离线单测夹具（直接塞 _forces 而未配置 _vm）：原地更新 _forces，让连续点击可累加。
	var total := 0
	for unit in host._forces.get("units", []):
		if bool(unit.get("is_militia_row", false)):
			continue
		if String(unit.get("id", "")) == unit_id:
			unit["bp"] = target
		total += maxi(0, int(unit.get("bp", 0)))
	host._forces["share_total"] = total
	for unit in host._forces.get("units", []):
		if bool(unit.get("is_militia_row", false)):
			unit["bp"] = maxi(0, SHARE_FULL_BP - total)
		else:
			unit["can_raise"] = total < SHARE_FULL_BP and not bool(unit.get("locked", false))
