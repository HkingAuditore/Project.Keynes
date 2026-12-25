extends VBoxContainer

## 对外税率：在对某国的整体贸易政策之外，给单种货物另定税率。
## 倍率乘在本国原有进出口税率上；对方按其中的高税计入好感。

const Validation = preload("res://scripts/game/player_command_validation.gd")
const RATES := [[0, "免税"], [5000, "减半"], [10000, "照原税率"], [20000, "加倍"], [30000, "三倍"], [50000, "五倍"]]

@onready var _country: OptionButton = %TariffCountry
@onready var _good: Button = %TariffGood
@onready var _rate: OptionButton = %TariffRate
@onready var _apply: Button = %TariffApply
@onready var _table: DossierLedgerTable = %TariffTable
@onready var _status: Label = %TariffStatus

var _player_controller = null
var _signature := 0
var _rows := {}
var _relations_cache := {}
var _cached_unlocked_ids := {}
var _cached_traded_ids := {}
var _cached_has_unlock_filter := false


func _ready() -> void:
	for rate in RATES:
		_rate.add_item(rate[1], rate[0])
	_rate.select(3)
	_table.set_columns([
		{"id": "country", "label": "国家", "kind": "text", "expand": true, "min_width": 90.0},
		{"id": "good", "label": "物资", "kind": "text", "expand": true, "min_width": 90.0},
		{"id": "rate", "label": "税率", "kind": "text", "width": 92.0},
		{"id": "actions", "label": "", "kind": "actions", "width": 34.0, "sortable": false},
	], "country", false)
	_table.empty_text = ""
	_table.row_action.connect(_on_row_action)
	_country.item_selected.connect(_on_country_selected)
	_apply.pressed.connect(_submit)
	UIAnimation.bind_tactile_button(_apply)


func set_player_controller(controller) -> void:
	if _player_controller == controller:
		return
	if _player_controller != null and _player_controller.has_signal("command_settled") \
			and _player_controller.command_settled.is_connected(_on_settled):
		_player_controller.command_settled.disconnect(_on_settled)
	_player_controller = controller
	if controller != null and controller.has_signal("command_settled"):
		controller.command_settled.connect(_on_settled)


func refresh(vm: EconomyDossierViewModel = null) -> void:
	var relations := _relations()
	visible = not relations.is_empty()
	if not visible:
		return
	_relations_cache = relations
	var economy = _player_controller.get_economy_facade()
	var countries = _player_controller.get_country_facade()
	if vm != null:
		_extract_vm_context(vm)
	var signature := hash([relations, _good.item_count, _cached_unlocked_ids, _cached_traded_ids])
	if signature == _signature:
		return
	_signature = signature
	var chosen := _country.get_selected_id()
	_country.clear()
	_rows.clear()
	var rows: Array = []
	var all_tariff_goods := {}
	for slot in relations:
		var handle := int(relations[slot].handle)
		var country := CountryMapQuery.country_name(countries, handle)
		_country.add_item(country, int(slot))
		_country.set_item_metadata(_country.item_count - 1, handle)
		if int(slot) == chosen:
			_country.select(_country.item_count - 1)
		var goods: Dictionary = relations[slot].get("tariff_goods", {})
		for good in goods:
			var good_idx := int(good)
			all_tariff_goods[good_idx] = true
			var id := "%d:%d" % [slot, good_idx]
			_rows[id] = {"target": handle, "good": good_idx}
			rows.append({"id": id, "tooltip": "恢复为对%s的整体政策" % country, "cells": {
				"country": {"text": country}, "good": {"text": String(economy.good_display_name(good_idx))},
				"rate": {"text": rate_text(int(goods[good]))}, "actions": {}},
				"actions": [{"id": "clear", "icon": "action.close", "tooltip": "取消单独定税"}]})
	_refresh_good_picker(economy, all_tariff_goods)
	_table.visible = not rows.is_empty()
	_table.set_rows(rows)


func _extract_vm_context(vm: EconomyDossierViewModel) -> void:
	var unlocked := {}
	var has_filter := false
	var shell := vm.shell_model()
	var presentation: Dictionary = shell.get("tax_presentation", {})
	if bool(presentation.get("ok", false)):
		var import_pres: Dictionary = presentation.get("import", {})
		if import_pres.has("unlocked"):
			has_filter = true
			for item in import_pres.get("unlocked", []):
				if item is Dictionary:
					var sid := String((item as Dictionary).get("id", ""))
					if not sid.is_empty():
						unlocked[sid] = true
	var traded := {}
	var trade := vm.trade_model()
	if bool(trade.get("ok", false)):
		for row in trade.get("goods", []):
			if row is Dictionary:
				traded[int((row as Dictionary).get("id", -1))] = true
	_cached_unlocked_ids = unlocked
	_cached_traded_ids = traded
	_cached_has_unlock_filter = has_filter


func _refresh_good_picker(economy, all_tariff_goods: Dictionary) -> void:
	if not _good.has_method("set_goods"):
		return
	var categories := GoodCategoryTable.load_default()
	var cat_order: Array[Dictionary] = []
	if categories != null:
		for i in range(categories.category_count()):
			if not categories.is_shown_in_board(i):
				continue
			cat_order.append({
				"id": categories.category_id(i),
				"name": categories.category_name(i),
			})
	var current_tariffed := _selected_country_tariff_goods()
	var ids: PackedStringArray = economy.good_ids()
	var entries: Array[Dictionary] = []
	for index in range(ids.size()):
		var stable_id := String(ids[index])
		var profile = GoodProfileRegistry.profile_by_id(stable_id)
		var tradeable := profile == null \
			or (bool(profile.trade_enabled) and String(profile.storage_mode) != "cycle_flow")
		var cat_idx := categories.category_index_for(stable_id) if categories != null else -1
		if not tradeable and not all_tariff_goods.has(index):
			continue
		if categories != null and cat_idx >= 0 and not categories.is_shown_in_board(cat_idx) \
				and not all_tariff_goods.has(index):
			continue
		var cat_id := categories.category_id(cat_idx) if categories != null and cat_idx >= 0 else "consumer"
		var cat_name := categories.category_name(cat_idx) if categories != null and cat_idx >= 0 else "其他"
		var is_traded := _cached_traded_ids.has(index)
		var is_tariffed := current_tariffed.has(index)
		var is_unlocked := (not _cached_has_unlock_filter) \
			or _cached_unlocked_ids.has(stable_id) \
			or is_traded or all_tariff_goods.has(index)
		entries.append({
			"id": index,
			"stable_id": stable_id,
			"name": String(economy.good_display_name(index)),
			"category_id": cat_id,
			"category_name": cat_name,
			"unlocked": is_unlocked,
			"traded": is_traded,
			"has_tariff": is_tariffed,
		})
	_good.set_goods(entries, cat_order, _cached_has_unlock_filter)


func _selected_country_tariff_goods() -> Dictionary:
	var out := {}
	if _country.selected < 0:
		return out
	var slot := _country.get_selected_id()
	if not _relations_cache.has(slot):
		return out
	var goods: Dictionary = _relations_cache[slot].get("tariff_goods", {})
	for good in goods:
		out[int(good)] = true
	return out


func _on_country_selected(_index: int) -> void:
	if _good != null and _good.has_method("set_tariffed_good_ids"):
		_good.set_tariffed_good_ids(_selected_country_tariff_goods())


static func rate_text(mult_bp: int) -> String:
	for rate in RATES:
		if rate[0] == mult_bp:
			return rate[1]
	return "原税率的 %d%%" % (mult_bp / 100)


## 只列已发现的国家，与外交名录同一条规则。
func _relations() -> Dictionary:
	if _player_controller == null or not _player_controller.has_method("_military_facade") \
			or _player_controller.get_economy_facade() == null:
		return {}
	var military = _player_controller._military_facade()
	var host = _player_controller.get("_runtime_host")
	if military == null or host == null or not host.has_method("current_map"):
		return {}
	var raw = military.country_snapshot(_player_controller.get_player_country_handle()).get("diplomacy", {})
	var known := CountryMapQuery.discovered_slots(host.current_map())
	var out := {}
	if raw is Dictionary:
		for slot in raw:
			if known.has(int(slot)):
				out[int(slot)] = raw[slot]
	return out


func _submit() -> void:
	if _country.selected >= 0 and _good.selected >= 0:
		_send({"target": int(_country.get_selected_metadata()), "good": _good.get_selected_id(),
			"mult_bp": _rate.get_selected_id()})


func _on_row_action(id: Variant, action: String) -> void:
	if action == "clear" and _rows.has(id):
		_send((_rows[id] as Dictionary).merged({"mult_bp": -1}))


func _send(args: Dictionary) -> void:
	var result: Dictionary = _player_controller.request_command(Validation.COMMAND_DIPLOMACY_TARIFF_GOOD, args)
	_say("已递交，次日生效" if result.get("ok", false) else String(result.get("message", "暂时无法修改税率。")))


func _on_settled(id: StringName, result: Dictionary) -> void:
	if id != Validation.COMMAND_DIPLOMACY_TARIFF_GOOD:
		return
	_say("" if result.get("ok", false) else "税率未改：%s" % String(result.get("message", "")))
	if is_visible_in_tree():
		refresh()


func _say(text: String) -> void:
	_status.text = text
	_status.visible = not text.is_empty()
