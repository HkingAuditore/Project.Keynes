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
	var button := hud._top_bar.get_node("%UnrestButton") as Button
	var era := Era.new()
	era._refresh_player_country_status(hud, null, economy, PLAYER)
	_expect("slot zero is valid", economy.requested == 0)
	_expect("risk is counted by city", button.visible and button.text == "离心 2")
	_expect("alert links to class welfare", hud._alert_strip.items.any(func(item):
		return item.key == "unrest" and item.label == "离心 2" and item.chapter == "strata"))
	economy.summary.unrest_cell_count = 0
	era._refresh_player_country_status(hud, null, economy, PLAYER)
	_expect("clears after de-escalation", not button.visible and hud._alert_strip.items.is_empty())
	economy.summary = {"ok": true, "country_slot": 2, "unrest_cell_count": 1}
	_expect("other slots are not shifted", MobilizationCategoryModel.unrest_count(economy, PLAYER | 2) == 1
		and economy.requested == 2)
	_expect("wrong country's publication refused", MobilizationCategoryModel.unrest_count(economy, PLAYER) == 0)
	economy.requested = -1
	_expect("absent handle does not query slot zero", MobilizationCategoryModel.unrest_count(economy, 0) == 0
		and economy.requested == -1)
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
