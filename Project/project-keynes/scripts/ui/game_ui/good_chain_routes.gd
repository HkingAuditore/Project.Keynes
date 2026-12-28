extends RefCounted

## 物资产业链图谱弹窗的挂载、唤起与跳转路由（产业）。
## 独立成协作者以保持 GameUIManager 与 country_routes 精简。

static func bind_ui(host) -> void:
	if host == null:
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
	var economy_facade = _economy_facade(host)
	if economy_facade == null:
		return
	var country_facade = _country_facade(host)
	var player_handle := _player_country_handle(host)
	var selected_cell_idx := int(host._selected_cell.index) if host._selected_cell != null else -1
	var dossier := _economy_dossier(host)
	var dossier_vm = dossier.get("_vm") if dossier != null else null

	var vm = load("res://scripts/ui/good_production_chain_view_model.gd").new()
	if not vm.configure_from_facades(economy_facade, country_facade, player_handle, selected_cell_idx, dossier_vm):
		return
	dialog.open_for_good(vm, good_id, context)


static func on_building_jump_requested(
		host,
		action: String,
		type_id: int,
		stable_id: String,
		_sector_id: String,
		_building_name: String
) -> void:
	if host == null or action != "industry":
		return
	close(host)
	host.open_country_section("economy", "industry")
	var dossier := _economy_dossier(host)
	if dossier != null and not stable_id.is_empty() and host._country_panel.has_method("has_technology_origin") and host._country_panel.has_technology_origin():
		dossier.focus_technology_subject("building", stable_id)
		return
	if dossier != null and dossier.has_method("focus_industry_building"):
		dossier.focus_industry_building(type_id)
		dossier.call_deferred("focus_industry_building", type_id)


static func _ensure_dialog(host) -> Control:
	if host._good_chain_dialog != null and is_instance_valid(host._good_chain_dialog):
		return host._good_chain_dialog
	var modal_layer := host.get_node_or_null("UIRoot/ModalLayer") as Control
	if modal_layer == null:
		return null
	var scene := load("res://scenes/ui/good_production_chain_dialog.tscn") as PackedScene
	var dialog := scene.instantiate() as Control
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


## GameUIManager 没有 _generator。世界绑定时门面已经落在运行时字段上，
## 未绑定时再向玩家会话要同一对门面。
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


static func _player_country_handle(host) -> int:
	if host._player_controller != null:
		if host._player_controller.has_method("get_player_country_handle"):
			return int(host._player_controller.get_player_country_handle())
		if host._player_controller.has_method("player_country_handle"):
			return int(host._player_controller.player_country_handle())
	if host._country_view_model != null and host._country_view_model.has_method("player_country_handle"):
		return int(host._country_view_model.player_country_handle())
	return 0
