extends "res://tests/runtime/background_daily_military_replay_test.gd"

const Campaign := preload("res://tests/runtime/military_postwar_scenario.gd")


func _checkpoint_days() -> Array:
	return [23, 24, 25, 27]


func _replay_scenario(host: WorldRuntimeHost, restored_day: int) -> MilitaryScenario:
	return Campaign.new(host, _expect, restored_day)


func _check_checkpoint(_host: WorldRuntimeHost, scenario: RefCounted, day: int) -> void:
	var frame: Dictionary = scenario._military.country_snapshot(scenario._player)
	_expect("D%d nonempty cash and physical custody at save" % day, frame.spend_payroll_30 > 0
		and frame.spend_procurement_30 > 0 and scenario._military.report().ledger_stock > 0)
	match day:
		23: _expect("second offer sealed before final peace", frame.wars.size() == 1 and frame.mobilization == 3)
		24: _expect("pending return retained", frame.corps[0].returning_heads == 1
			and frame.corps[1].returning_heads == 2 and frame.demobilizing)
		25: _expect("all three militia returned to civilian employment", not frame.outgoing_heads and not frame.soldiers_total
			and scenario._military.last_daily_report().settled_discharges == 3)
		27: _expect("no second personnel release", not frame.soldiers_total and not frame.outgoing_heads
			and not scenario._military.last_daily_report().settled_discharges)


func _summary(host: WorldRuntimeHost, ext: Object, day: int) -> Dictionary:
	var row := await super._summary(host, ext, day)
	var generator := host.get_generator()
	var home := int(generator.gameplay_start_report().cell)
	var country := int(ext.get_country_cell_summary(home).country_handle)
	var state: Dictionary = generator.get_military_facade().country_snapshot(country)
	row["accounts"] = [state.war_summaries, state.supply_network.inventory, state.payroll_paid_today,
		state.procurement_paid_today, state.upkeep_paid_today, state.soldiers_total, state.outgoing_heads]
	for group in state.corps:
		row.accounts.append([group.id, group.int_pairs, group.actual_heads, group.incoming_heads,
			group.returning_heads, group.front_id, group.recalling])
	return row
