extends RefCounted

## 物资产业链图谱弹窗的挂载、唤起与跳转路由（营造 / 产业）。
## 独立成协作者以保持 GameUIManager 与 country_routes 精简。

const ChainDialogScene := preload("res://scenes/ui/good_production_chain_dialog.tscn")
const ChainViewModelScript := preload("res://scripts/ui/good_production_chain_view_model.gd")
const InlinePolicyScript := preload("res://scripts/ui/components/dossier/dossier_inline_policy.gd")


static func bind_ui(host) -> void:
	if host == null:
		return
	var dialog := _ensure_dialog(host)
	if dialog == null:
		return
	if host._right_panel != null and host._right_panel.has_signal("good_chain_requested"):
		var cb := Callable(host, "_on_good_chain_requested")
		if not host._right_panel.good_chain_requested.is_connected(cb):
			host._right_panel.good_chain_requested.connect(cb)
	var dossier := _economy_dossier(host)
	if dossier != null and dossier.has_signal("good_chain_requested"):
		var cb := Callable(host, "_on_good_chain_requested")
		if not dossier.good_chain_requested.is_connected(cb):
			dossier.good_chain_requested.connect(cb)


static func is_open(host) -> bool:
	if host == null or host._good_chain_dialog == null:
		return false
	return bool(host._good_chain_dialog.is_open())


static func close(host) -> void:
	if host != null and host._good_chain_dialog != null:
		host._good_chain_dialog.close_dialog()


static func open_good_chain(host, good_id: String, context: Dictionary = {}) -> void:
	if host == null or good_id.strip_edges().is_empty():
		return
	var dialog := _ensure_dialog(host)
	if dialog == null:
		return
	var generator = host._generator
	if generator == null or not generator.has_method("get_economy_facade"):
		return
	var economy_facade = generator.get_economy_facade()
	var country_facade = generator.get_country_facade() if generator.has_method("get_country_facade") else null
	var player_handle := _player_country_handle(host)
	var selected_cell_idx := int(host._selected_cell.index) if host._selected_cell != null else -1
	var dossier := _economy_dossier(host)
	var dossier_vm = dossier.get("_vm") if dossier != null else null

	var vm := ChainViewModelScript.new()
	if not vm.configure_from_facades(economy_facade, country_facade, player_handle, selected_cell_idx, dossier_vm):
		return
	dialog.open_for_good(vm, good_id, context)


static func on_building_jump_requested(
		host,
		action: String,
		type_id: int,
		_stable_id: String,
		sector_id: String,
		building_name: String
) -> void:
	if host == null:
		return
	close(host)
	if action == "industry":
		host.open_country_section("economy", "industry")
		var dossier := _economy_dossier(host)
		if dossier != null and dossier.has_method("focus_industry_building"):
			dossier.focus_industry_building(type_id)
			dossier.call_deferred("focus_industry_building", type_id)
		return

	if action == "construction":
		if host._country_panel != null and host._country_panel.is_panel_open():
			host.close_country_panel()
		var target_cell := _resolve_construction_cell(host, type_id)
		var switched_cell := false
		if target_cell >= 0 and (host._selected_cell == null or int(host._selected_cell.index) != target_cell):
			if host._player_controller != null and host._map != null:
				var cell = host._map.cell_at(target_cell)
				if cell != null:
					host._player_controller.select_cell(cell)
					switched_cell = true
		if host._right_panel != null and host._right_panel.has_method("open_construction_for_building"):
			if switched_cell:
				host._right_panel.call_deferred("open_construction_for_building", sector_id, building_name)
			else:
				host._right_panel.open_construction_for_building(sector_id, building_name)


static func _ensure_dialog(host) -> GoodProductionChainDialog:
	if host._good_chain_dialog != null and is_instance_valid(host._good_chain_dialog):
		return host._good_chain_dialog
	var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
	if modal_layer == null:
		return null
	var dialog := ChainDialogScene.instantiate() as GoodProductionChainDialog
	modal_layer.add_child(dialog)
	dialog.building_jump_requested.connect(func(action: String, type_id: int, stable_id: String, sector_id: String, building_name: String) -> void:
		on_building_jump_requested(host, action, type_id, stable_id, sector_id, building_name))
	host._good_chain_dialog = dialog
	return dialog


static func _economy_dossier(host) -> EconomyDossier:
	if host == null or host._country_panel == null:
		return null
	return host._country_panel.get_node_or_null(
		"Center/Dialog/Main/PageSurface/PageArea/SectionHost/EconomyDossier") as EconomyDossier


static func _player_country_handle(host) -> int:
	if host._player_controller != null and host._player_controller.has_method("player_country_handle"):
		return int(host._player_controller.player_country_handle())
	if host._country_view_model != null and host._country_view_model.has_method("player_country_handle"):
		return int(host._country_view_model.player_country_handle())
	return 0


static func _resolve_construction_cell(host, type_id: int) -> int:
	var handle := _player_country_handle(host)
	var country_facade = host._generator.get_country_facade() \
		if host._generator != null and host._generator.has_method("get_country_facade") else null
	if host._selected_cell != null and handle > 0 and country_facade != null \
			and country_facade.has_method("cell_summary"):
		var summary: Dictionary = country_facade.cell_summary(int(host._selected_cell.index))
		if bool(summary.get("owned", false)) and int(summary.get("country_handle", 0)) == handle:
			return int(host._selected_cell.index)

	var dossier := _economy_dossier(host)
	var dossier_vm = dossier.get("_vm") if dossier != null else null
	if dossier_vm != null and type_id >= 0:
		var eval: Dictionary = InlinePolicyScript.evaluate_construction_sites(dossier_vm, type_id)
		if bool(eval.get("ok", false)) and int(eval.get("best_cell", -1)) >= 0:
			return int(eval.get("best_cell", -1))

	if handle > 0 and country_facade != null and country_facade.has_method("snapshot"):
		var snap: Dictionary = country_facade.snapshot(handle)
		var capital := int(snap.get("capital_cell", -1))
		if capital >= 0:
			return capital
	if dossier_vm != null:
		var cells: PackedInt32Array = InlinePolicyScript.scoped_owned_cells(dossier_vm)
		if not cells.is_empty():
			return int(cells[0])
	return int(host._selected_cell.index) if host._selected_cell != null else -1
