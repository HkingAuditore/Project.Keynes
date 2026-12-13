extends "res://tests/military/military_maintenance_conservation_test.gd"

## The construction bill is a one-off economy transaction, not daily military
## upkeep. Check each against its own receipt; compare both across a cold load.
var _days: Array = []
var _construction: Array = []
var _checkpoint_day := -1
var _restored := false
var _building_id := ""
var _build_sequence := -1
var _paid := [0, 0, 0]
const CATEGORIES := ["payroll", "procurement", "upkeep"]


func _run() -> int:
	_logger = ErrorCounter.new()
	OS.add_logger(_logger)
	await _section_world()
	_expect("fiscal fixture is complete", _skips.is_empty() and _checkpoint_day > 30
		and _day == _checkpoint_day + POST_RESTORE_DAYS and _days.size() == _day)
	_expect("requested checkpoint path ran", _restored == (OS.get_environment("PK_MILITARY_CHECKPOINT") == "1"))
	_expect("nonzero material notification emitted", _construction.size() == 1
		and _construction[0].cash > 0 and _construction[0].goods > 0)
	_expect("nonzero upkeep emitted", _paid[2] > 0)
	_expect("positive wages and purchases settled", _paid[0] > 0 and _paid[1] > 0)
	print("MILITARY_WORLD_FISCAL=" + JSON.stringify({"construction": _construction,
		"restored": _restored, "checkpoint": _checkpoint_day, "daily": _days, "paid": _paid}))
	if is_instance_valid(_host):
		var closed := await _host.close_world()
		_expect("fiscal world closes", closed.get("ok", false))
		root.get_node("GameSave").bind_runtime(null, null, null)
		_host.free()
		_clock.free()
	return _finish()


func _build_state_building(index: int) -> Dictionary:
	_econ.construction_command_settled.connect(_record_bill)
	var result := super._build_state_building(index)
	_build_sequence = _seq
	_building_id = result.get("economy_building", "")
	_expect("real construction admitted", result.get("ok", false) and not _building_id.is_empty())
	return result


func _record_bill(receipt: Dictionary) -> void:
	if receipt.sequence != _build_sequence:
		return
	_expect("construction settled for the ordered country, cell and building", receipt.ok
		and receipt.country_handle == _player and receipt.cell_idx == _capital
		and receipt.building_id == _building_id and receipt.settled_day >= receipt.effective_day)
	_construction.append({"day": receipt.settled_day, "id": receipt.receipt_id, "cash": receipt.cash_paid,
		"goods": receipt.market_goods_used + receipt.treasury_goods_used})


func _checkpoint_world(start: Dictionary, cargo: Array, quantity: int, prior_received: int) -> bool:
	_checkpoint_day = _day
	if OS.get_environment("PK_MILITARY_CHECKPOINT") != "1":
		return true
	_restored = await super._checkpoint_world(start, cargo, quantity, prior_received)
	return _restored


func _advance_to(target_day: int) -> bool:
	while _day < target_day:
		if not await super._advance_to(_day + 1):
			return false
		var daily: Dictionary = _facade.last_daily_report()
		var view: Dictionary = _facade.country_snapshot(_player)
		var cash: int = _country.treasury_snapshot(_player).cash
		_expect("same-day military publication D%d" % _day, daily.ok and daily.day_index == _day and view.published_day == _day)
		if daily.path == "native_military_skip":
			# should_run prohibits idle days until the last paid day leaves the window.
			var empty := true
			for j in range(maxi(0, _days.size() - 30), _days.size()):
				empty = empty and _days[j].paid == [0, 0, 0]
			for category in CATEGORIES:
				empty = empty and view.get(category + "_paid_today", 0) == 0 and view.get("spend_" + category + "_30", 0) == 0
			_expect("idle day has no outstanding expenses D%d" % _day, empty)
			_days.append({"day": _day, "cash": cash, "idle": true, "paid": [0, 0, 0]})
			continue
		var row := {"day": _day, "cash": cash,
			"wages": daily.settled_payroll_cash, "orders": daily.settled_purchase_cash,
			"goods": daily.settled_purchase_goods, "paid": [], "window": []}
		# In this fixture only the player incurs military costs.
		var matches: bool = daily.booked_payroll == row.wages \
			and daily.booked_procurement + daily.booked_upkeep == row.orders \
			and daily.maintenance_spend == daily.booked_upkeep
		for i in CATEGORIES.size():
			var key: String = CATEGORIES[i]
			var amount: int = view[key + "_paid_today"]
			var rolling := amount
			for j in range(maxi(0, _days.size() - 29), _days.size()):
				rolling += int(_days[j].paid[i])
			matches = matches and amount >= 0 and daily["booked_" + key] == amount \
				and view["spend_" + key + "_30"] == rolling
			row.paid.append(amount)
			row.window.append(view["spend_" + key + "_30"])
			_paid[i] += amount
		_days.append(row)
		_expect("receipts, postings and player rolling totals D%d" % _day, matches, "" if matches else str(row))
	return true
