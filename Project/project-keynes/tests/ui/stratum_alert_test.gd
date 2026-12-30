extends SceneTree

const Era = preload("res://scripts/ui/game_ui/era_progression.gd")
const TopBar = preload("res://scenes/ui/player_top_bar.tscn")
const Chronicle = preload("res://scripts/ui/components/narrative_chronicle_panel.gd")
const PLAYER := 1 << 32

class PublishedEconomy extends RefCounted:
	var requested := -1
	var summary := {"ok": true, "country_slot": 0, "unrest_cell_count": 2,
		"stage_counts": PackedInt32Array([0, 0, 1, 3, 1])}

	func country_mobilization_summary(slot: int) -> Dictionary:
		requested = slot
		return summary

	func profession_ids() -> PackedStringArray:
		return PackedStringArray(["forager"])

	func cell_mobilization_snapshot(cell: int) -> Dictionary:
		return {"ok": true, "rows": [{"profession": 0, "stage": 3, "flags": 3 if cell == 0 else 1}]}

class Alerts extends Control:
	var items: Array = []

	func set_alerts(values: Array, _limit: int) -> void:
		items = values

class HUD extends RefCounted:
	var _top_bar: PlayerTopBar
	var _alert_strip := Alerts.new()
	var _country_view_model = null
	var _country_action_bar = null
	var _colonization_panel = null
	var _era_advancement_snapshot := {}
	var _era_offer := {}

	func _refresh_dispatch_status() -> void:
		pass
	func _refresh_status_card() -> void:
		pass

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _expect(label: String, ok: bool) -> void:
	if not ok:
		_failures += 1
		print("[FAIL] ", label)

func _card_text(record: Dictionary) -> String:
	var panel := Chronicle.new()
	var card := panel._build_record_card(record, 0)
	var labels := PackedStringArray()
	for label in card.find_children("*", "Label", true, false):
		labels.append(label.text)
	card.free()
	panel.free()
	return "\n".join(labels)

func _run() -> void:
	var economy := PublishedEconomy.new()
	var hud := HUD.new()
	hud._top_bar = TopBar.instantiate()
	root.add_child(hud._top_bar)
	var button := hud._top_bar.get_node_or_null("%UnrestButton")
	var era := Era.new()
	era._refresh_player_country_status(hud, null, economy, PLAYER)
	_expect("slot zero is valid", economy.requested == 0)
	_expect("top bar omits duplicate unrest button", button == null)
	_expect("alert links to unrest cell jump", hud._alert_strip.items.any(func(item):
		return item.key == "unrest" and item.label == "离心 2" and item.route == "unrest_cell"))
	economy.summary.unrest_cell_count = 0
	era._refresh_player_country_status(hud, null, economy, PLAYER)
	_expect("clears after de-escalation", hud._alert_strip.items.is_empty())
	economy.summary = {"ok": true, "country_slot": 2, "unrest_cell_count": 1}
	_expect("other slots are not shifted", MobilizationCategoryModel.unrest_count(economy, PLAYER | 2) == 1
		and economy.requested == 2)
	_expect("wrong country's publication refused", MobilizationCategoryModel.unrest_count(economy, PLAYER) == 0)
	economy.requested = -1
	_expect("absent handle does not query slot zero", MobilizationCategoryModel.unrest_count(economy, 0) == 0
		and economy.requested == -1)
	_test_unrest_cell_navigation(era)
	var capital: Dictionary = MobilizationCategoryModel.by_profession(economy, 0).forager
	var city: Dictionary = MobilizationCategoryModel.by_profession(economy, 1).forager
	var names := {3: PackedStringArray(["采猎渔民"])}
	_expect("capital protests do not predict secession", capital.is_capital and "不会独立" in capital.tooltip
		and "叛乱" not in capital.tooltip and "不会独立" in MobilizationCategoryModel.escalation_insight(names, true).text)
	_expect("other cities show risk", not city.is_capital and "脱离风险" in city.tooltip
		and "可能脱离" in MobilizationCategoryModel.escalation_insight(names).text)
	var notice := _card_text({"notice_only": true, "title": "工匠坊主 · 示威", "settlement_name": "临江",
		"day": 14, "cell_idx": 9, "event_id": "unrest.stage.3"})
	_expect("chronicle shows the stage and location without a fictitious choice",
		"工匠坊主 · 示威" in notice and "临江" in notice and "选择" not in notice)
	var crisis := _card_text({"title": "临江·叛乱危机", "crisis_results": [
		{"cell": 9, "independence_pending": true}, {"cell": 9, "independence_pending": true}]})
	_expect("several revolting professions count as one seceding city",
		"1 座城市发生 2 起叛乱" in crisis and "1 处即将独立" in crisis)
	hud._top_bar.free()
	hud._alert_strip.free()
	print("stratum HUD: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)


class NavCountryFacade extends RefCounted:
	var cells := PackedInt32Array([7, 12, 3])
	func snapshot(_handle: int) -> Dictionary:
		return {"ok": true, "territory_cells": cells}


class NavEconomyFacade extends RefCounted:
	var summary := {}
	var by_cell := {}
	func country_mobilization_summary(_slot: int) -> Dictionary:
		return summary
	func cell_mobilization_snapshot(cell: int) -> Dictionary:
		return by_cell.get(cell, {"ok": true, "rows": []})


class NavController extends RefCounted:
	var country_facade
	var economy_facade
	var focused: Array[int] = []
	var selected: Array[int] = []
	func get_player_country_handle() -> int:
		return PLAYER
	func get_country_facade():
		return country_facade
	func get_economy_facade():
		return economy_facade
	func focus_cell(cell: int) -> void:
		focused.append(cell)
	func select_cell(cell) -> void:
		selected.append(int(cell.index))


class NavMap extends RefCounted:
	func cell_at(idx: int) -> Dictionary:
		return {"index": idx}


class NavRightPanel extends RefCounted:
	var visible := true
	var _cell_index := -1
	var segments: Array[String] = []
	func select_economy_segment(seg: String) -> void:
		segments.append(seg)


class NavHost extends RefCounted:
	var _player_controller
	var _map := NavMap.new()
	var _right_panel := NavRightPanel.new()
	var country_closed := 0
	var fallback_opened := 0
	func close_country_panel() -> void:
		country_closed += 1
	func open_country_section(_section: String, _chapter: String = "") -> void:
		fallback_opened += 1


func _test_unrest_cell_navigation(era) -> void:
	var country := NavCountryFacade.new()
	var economy := NavEconomyFacade.new()
	# Wrong country publication must be refused even when territory_cells has stage >= 3 rows.
	economy.summary = {"ok": true, "country_slot": 99, "unrest_cell_count": 2, "top_cells": [{"cell": 12, "stage": 3}]}
	economy.by_cell = {
		3: {"ok": true, "rows": [{"profession": 0, "stage": 4}]},
		7: {"ok": true, "rows": [{"profession": 0, "stage": 1}]},
		12: {"ok": true, "rows": [{"profession": 0, "stage": 3}]},
	}
	_expect("unrest_cells refuses wrong country slot",
		MobilizationCategoryModel.unrest_cells(country, economy, PLAYER).is_empty())
	# top_cells truncated by stage 1-2 rows still finds all stage >= 3 owned cells in sorted order.
	economy.summary = {"ok": true, "country_slot": 0, "unrest_cell_count": 2, "top_cells": [{"cell": 7, "stage": 1}]}
	var cells := MobilizationCategoryModel.unrest_cells(country, economy, PLAYER)
	_expect("unrest_cells falls back to territory scan when top_cells is incomplete",
		cells.size() == 2 and cells[0] == 3 and cells[1] == 12)
	var controller := NavController.new()
	controller.country_facade = country
	controller.economy_facade = economy
	var host := NavHost.new()
	host._player_controller = controller
	era.on_hud_alert_activated(host, "unrest", {"route": "unrest_cell"})
	era.on_hud_alert_activated(host, "unrest", {"route": "unrest_cell"})
	era.on_hud_alert_activated(host, "unrest", {"route": "unrest_cell"})
	_expect("clicking unrest alert closes country panel and cycles unrest cells",
		host.country_closed == 3 and controller.focused == [3, 12, 3]
		and controller.selected == [3, 12, 3] and host.fallback_opened == 0)
