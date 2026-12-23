extends VBoxContainer

## 对外税率：在对某国的整体贸易政策之外，给单种货物另定税率。
## 倍率乘在本国原有进出口税率上；对方按其中的高税计入好感。

const Validation = preload("res://scripts/game/player_command_validation.gd")
const RATES := [[0, "免税"], [5000, "减半"], [10000, "照原税率"], [20000, "加倍"], [30000, "三倍"], [50000, "五倍"]]

@onready var _country: OptionButton = %TariffCountry
@onready var _good: OptionButton = %TariffGood
@onready var _rate: OptionButton = %TariffRate
@onready var _apply: Button = %TariffApply
@onready var _table: DossierLedgerTable = %TariffTable
@onready var _status: Label = %TariffStatus

var _player_controller = null
var _signature := 0
var _rows := {}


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


func refresh() -> void:
	var relations := _relations()
	visible = not relations.is_empty()
	if not visible:
		return
	var economy = _player_controller.get_economy_facade()
	var countries = _player_controller.get_country_facade()
	var signature := hash([relations, _good.item_count])
	if signature == _signature:
		return
	_signature = signature
	if _good.item_count == 0:
		var ids: PackedStringArray = economy.good_ids()
		for index in ids.size():
			_good.add_item(String(economy.good_display_name(index)), index)
	var chosen := _country.get_selected_id()
	_country.clear()
	_rows.clear()
	var rows: Array = []
	for slot in relations:
		var handle := int(relations[slot].handle)
		var country := CountryMapQuery.country_name(countries, handle)
		_country.add_item(country, int(slot))
		_country.set_item_metadata(_country.item_count - 1, handle)
		if int(slot) == chosen:
			_country.select(_country.item_count - 1)
		var goods: Dictionary = relations[slot].get("tariff_goods", {})
		for good in goods:
			var id := "%d:%d" % [slot, good]
			_rows[id] = {"target": handle, "good": int(good)}
			rows.append({"id": id, "tooltip": "恢复为对%s的整体政策" % country, "cells": {
				"country": {"text": country}, "good": {"text": String(economy.good_display_name(int(good)))},
				"rate": {"text": rate_text(int(goods[good]))}, "actions": {}},
				"actions": [{"id": "clear", "icon": "action.close", "tooltip": "取消单独定税"}]})
	_table.visible = not rows.is_empty()
	_table.set_rows(rows)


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
