extends RefCounted

## 地图「税务刷涂模式」路由协作者（由 GameUIManager 持有状态，零模拟状态所有权）。
##
## 负责：
## - 打开/关闭底部 TaxPaintBar 浮条并自动叠加税务专题图；
## - 拦截地图点击与连续划选（只接受己方领土），通过 PlayerController.highlight_cells 高亮待刷选区；
## - 提交前捕获被改动地块的旧本地政策快照，支持一键撤销上次批量刷涂。

const TaxPaintBarScript = preload("res://scripts/ui/components/tax_paint_bar.gd")
const TaxProfileStoreScript = preload("res://scripts/ui/tax_profile_store.gd")


static func open_tax_paint(host, initial_profile: Dictionary = {}) -> void:
	if host._player_controller == null:
		return
	var bar := _ensure_bar(host)
	if bar == null:
		return
	if host._country_panel != null and host._country_panel.is_panel_open():
		host.close_country_panel()
	if host._colonization_panel != null and host._colonization_panel.visible:
		host._colonization_panel.close_panel()
	host._suppress_ui_for_dispatch()
	var state := _state(host)
	state["active"] = true
	state["selected_cells"] = PackedInt32Array()
	state["selected_map"] = {}
	bar.open_with_profile(initial_profile)
	bar.set_undo_available(not (state.get("undo_snapshots", []) as Array).is_empty())
	bar.set_status("点击己方地块加入/移出选区（PC 可 Shift+拖拽，或点「连续画笔」划选）。")
	_layout_bar(host, bar)
	_sync_highlight(host)
	_activate_reference_overlay(host, bar.call("current_reference_overlay_mode"))


static func close_tax_paint(host) -> void:
	var state := _state(host)
	if not bool(state.get("active", false)):
		return
	state["active"] = false
	state["selected_cells"] = PackedInt32Array()
	state["selected_map"] = {}
	var bar := state.get("bar") as Control
	if is_instance_valid(bar):
		bar.close_bar()
	if host._player_controller != null and host._player_controller.has_method("clear_cell_highlights"):
		host._player_controller.clear_cell_highlights()
	host._on_dispatch_closed()


static func is_tax_paint_open(host) -> bool:
	var state := _state(host)
	return bool(state.get("active", false))


static func is_continuous_stroke(host) -> bool:
	var state := _state(host)
	if not bool(state.get("active", false)):
		return false
	var bar := state.get("bar") as Control
	return is_instance_valid(bar) and bar.is_continuous_stroke()


static func handle_tax_paint_map_cell(host, cell_idx: int, add_only: bool = false) -> bool:
	if not is_tax_paint_open(host):
		return false
	if cell_idx < 0 or not _is_player_owned_cell(host, cell_idx):
		return true
	var state := _state(host)
	var selected_map: Dictionary = state.get("selected_map", {})
	if selected_map.has(cell_idx):
		if add_only:
			return true
		selected_map.erase(cell_idx)
	else:
		selected_map[cell_idx] = true
	state["selected_map"] = selected_map
	var packed := PackedInt32Array()
	for key in selected_map.keys():
		packed.append(int(key))
	packed.sort()
	state["selected_cells"] = packed
	var bar := state.get("bar") as Control
	if is_instance_valid(bar):
		bar.set_selected_count(packed.size())
	_sync_highlight(host)
	return true


static func _on_apply_requested(host) -> void:
	var state := _state(host)
	var cells: PackedInt32Array = state.get("selected_cells", PackedInt32Array())
	var bar := state.get("bar") as Control
	if cells.is_empty() or not is_instance_valid(bar) or host._player_controller == null:
		return
	var brush: Dictionary = bar.call("current_brush")
	var undo_batch := _capture_undo_snapshots(host, cells)
	var result: Dictionary = {}
	var mode := String(brush.get("mode", TaxPaintBarScript.BRUSH_PROFILE))
	if mode == TaxPaintBarScript.BRUSH_ERASER:
		result = host._player_controller.request_command(&"country.tax.cells.clear_all", {
			"cells": cells,
		})
	elif mode == TaxPaintBarScript.BRUSH_SINGLE:
		var single_profile := {
			"clear_existing": false,
			"defaults": [{
				"kind": String(brush.get("kind", "consumption")),
				"rate": int(brush.get("rate", 0)),
				"mode": int(brush.get("assessment_mode", 0)),
			}],
			"overrides": [],
		}
		result = host._player_controller.request_command(&"country.tax.cells.apply_profile", {
			"cells": cells,
			"profile": single_profile,
		})
	else:
		result = host._player_controller.request_command(&"country.tax.cells.apply_profile", {
			"cells": cells,
			"profile": brush.get("profile", {}),
		})
	if bool(result.get("ok", false)):
		state["undo_snapshots"] = undo_batch
		bar.set_undo_available(not undo_batch.is_empty())
		bar.set_status("已选 %d 个地块，可继续刷涂或撤销。" % cells.size())
		_clear_selection(host)
	else:
		bar.set_status("无法调税：%s" % String(result.get("message", result.get("reason", "未知原因"))))


static func _on_undo_requested(host) -> void:
	var state := _state(host)
	var undo_batch: Array = state.get("undo_snapshots", [])
	var bar := state.get("bar") as Control
	if undo_batch.is_empty() or host._player_controller == null:
		return
	var restored := 0
	for entry_value in undo_batch:
		var entry: Dictionary = entry_value
		var cell_idx := int(entry.get("cell", -1))
		var profile: Dictionary = entry.get("profile", {})
		if cell_idx < 0:
			continue
		var res: Dictionary
		if profile.is_empty() or ((profile.get("defaults", []) as Array).is_empty() \
				and (profile.get("overrides", []) as Array).is_empty()):
			res = host._player_controller.request_command(&"country.tax.cell.clear_all", {"cell": cell_idx})
		else:
			var restore_prof := profile.duplicate(true)
			restore_prof["clear_existing"] = true
			res = host._player_controller.request_command(&"country.tax.cells.apply_profile", {
				"cells": PackedInt32Array([cell_idx]),
				"profile": restore_prof,
			})
		if bool(res.get("ok", false)):
			restored += 1
	state["undo_snapshots"] = []
	if is_instance_valid(bar):
		bar.set_undo_available(false)
		bar.set_status("已撤销上次刷涂，恢复 %d 个地块的原本地税制（次日生效）。" % restored)


static func _clear_selection(host) -> void:
	var state := _state(host)
	state["selected_cells"] = PackedInt32Array()
	state["selected_map"] = {}
	var bar := state.get("bar") as Control
	if is_instance_valid(bar):
		bar.set_selected_count(0)
	_sync_highlight(host)


static func _sync_highlight(host) -> void:
	if host._player_controller == null or not host._player_controller.has_method("highlight_cells"):
		return
	var state := _state(host)
	var cells: PackedInt32Array = state.get("selected_cells", PackedInt32Array())
	host._player_controller.highlight_cells(cells, false)


static func _capture_undo_snapshots(host, cells: PackedInt32Array) -> Array:
	var facade = _country_facade(host)
	if facade == null or not facade.has_method("cell_tax_policy_snapshot"):
		return []
	var out: Array = []
	for cell_idx in cells:
		var policy: Dictionary = facade.cell_tax_policy_snapshot(int(cell_idx))
		out.append({
			"cell": int(cell_idx),
			"profile": TaxProfileStoreScript.extract_from_policy(policy, "撤销快照"),
		})
	return out


static func _is_player_owned_cell(host, cell_idx: int) -> bool:
	var facade = _country_facade(host)
	if facade == null or not facade.has_method("cell_tax_policy_snapshot"):
		return false
	var policy: Dictionary = facade.cell_tax_policy_snapshot(cell_idx)
	if not bool(policy.get("ok", false)):
		return false
	var player_handle := _player_country_handle(host)
	return player_handle > 0 and int(policy.get("country_handle", 0)) == player_handle


static func _player_country_handle(host) -> int:
	if host._player_controller != null:
		if host._player_controller.has_method("get_player_country_handle"):
			return int(host._player_controller.get_player_country_handle())
		if host._player_controller.has_method("player_country_handle"):
			return int(host._player_controller.player_country_handle())
	return 0


## GameUIManager 没有 _generator。世界绑定时门面已经落在运行时字段上，
## 未绑定时再向玩家会话要同一门面。
static func _country_facade(host):
	if host == null:
		return null
	var bound = host.get("_country_runtime_facade")
	if bound != null:
		return bound
	var controller = host.get("_player_controller")
	if controller != null and controller.has_method("get_country_facade"):
		return controller.get_country_facade()
	return null


static func _activate_reference_overlay(host, mode: int) -> void:
	if host == null:
		return
	if mode == OverlayMode.MODE.NONE:
		if host.has_signal("map_overlay_cleared"):
			host.map_overlay_cleared.emit()
		return
	if host.has_signal("map_overlay_requested"):
		host.map_overlay_requested.emit({"mode": mode})


static func _ensure_bar(host) -> Control:
	var state := _state(host)
	var bar := state.get("bar") as Control
	if is_instance_valid(bar):
		return bar
	var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
	if modal_layer == null:
		return null
	bar = TaxPaintBarScript.new()
	bar.name = "TaxPaintBar"
	modal_layer.add_child(bar)
	bar.reference_overlay_changed.connect(func(mode: int) -> void:
		if is_tax_paint_open(host):
			_activate_reference_overlay(host, mode))
	bar.apply_requested.connect(func() -> void: _on_apply_requested(host))
	bar.undo_requested.connect(func() -> void: _on_undo_requested(host))
	bar.clear_selection_requested.connect(func() -> void: _clear_selection(host))
	bar.close_requested.connect(func() -> void: close_tax_paint(host))
	modal_layer.resized.connect(func() -> void:
		if is_instance_valid(bar) and bar.visible:
			_layout_bar(host, bar))
	state["bar"] = bar
	return bar


static func _layout_bar(host, bar: Control) -> void:
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.grow_horizontal = Control.GROW_DIRECTION_END
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var safe_sz := ViewportProfile.safe_size_for(bar)
	var vp_w: float = safe_sz.x if safe_sz.x > 1.0 else (
		float(host.get_viewport_rect().size.x) if host.has_method("get_viewport_rect") else 1280.0)
	var max_w := maxf(240.0, vp_w - 16.0)
	var w := clampf(vp_w - 24.0, minf(320.0, max_w), minf(760.0, max_w))
	bar.offset_left = -w * 0.5
	bar.offset_right = w * 0.5
	bar.offset_bottom = -16.0
	bar.offset_top = -16.0 - maxf(120.0, bar.get_combined_minimum_size().y)


static func _state(host) -> Dictionary:
	if not host.has_meta(&"_tax_paint_state"):
		host.set_meta(&"_tax_paint_state", {})
	return host.get_meta(&"_tax_paint_state") as Dictionary
