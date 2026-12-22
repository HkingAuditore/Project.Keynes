extends RefCounted

const TOGGLE_KEY_BY_COMMAND := {
	&"military.config.auto_retrain": "auto_retrain",
	&"military.force.set_levy": "levy_enabled",
	&"military.force.set_auto_discharge": "auto_discharge",
}


## 将本地尚未被原生快照追上的乐观修改合并进 `forces`，保证暂停状态下连续调整
## 装备采购、三项开关与兵营暂停都能即时生效、可连续累加，不弹回旧值。
static func apply_pending_forces(host, raw_forces: Dictionary) -> Dictionary:
	var pending: Dictionary = host._pending_forces
	var handle := int(host._vm.country_handle())
	if handle > 0 and int(pending.get("country", 0)) != handle:
		pending.clear()
		pending["country"] = handle
	var forces := raw_forces.duplicate(false)
	for key in ["quality_policy", "auto_retrain", "levy_enabled", "auto_discharge"]:
		if not pending.has(key):
			continue
		if forces.get(key) == pending[key]:
			pending.erase(key)
		else:
			forces[key] = pending[key]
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
