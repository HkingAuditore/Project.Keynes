extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Only the two neutral border strips are staged: depopulated cells revert
## nightly, so alternate their ownership without touching people, goods or
## treasuries. No grants, forced declarations, army orders or scripted peace.
const Campaign := preload("res://tests/runtime/military_postwar_scenario.gd")
const Labor := preload("res://tests/runtime/military_mobilization_test.gd")
var _expenses := [0, 0]
var _consumed := [0, 0]
var _paid := []
var _received := 0
var _used := 0
var _identities := []
var _lines := []
var _reports := {}
var _payroll := {}
var _settled := 0
var _field := 0


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var scenario := Campaign.new(host, _expect)
	if not await scenario.ready(MAX_SLICES_PER_DAY): return {}
	var military: MilitaryFacade = scenario._military
	var map := host.current_map()
	clock.set_speed(SPEED)
	var workspace = preload("res://scenes/ui/military_workspace.tscn").instantiate()
	root.add_child(workspace)
	workspace.set_player_controller(scenario.player)
	_lines = scenario.lines
	for day in range(1, 46):
		scenario.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, scenario.economy, day):
			_expect("postwar day %d settles" % day, false)
			break
		var snap := military.country_snapshot(scenario._player)
		var ledger := military.last_daily_report()
		var books := military.report()
		await scenario.collect_day(day, MAX_SLICES_PER_DAY)
		if day < 2: continue
		_audit_accounts(day, snap, ledger, books)
		await _audit_personnel(day, snap, ledger, scenario)
		if day in [18, 19, 20, 21, 24, 27]:
			workspace.set_model({"military": {"snapshot": snap, "available": true, "map": map,
				"catalog": military.catalog(), "country_handle": scenario._player,
				"player_controller": scenario.player, "generator": host.get_generator()}})
			if day <= 20: _audit_shortage(day, snap, workspace)
			else: _audit_history(day, workspace)
		if day >= 21: _audit_peace(day, snap, scenario.wars)
	_expect("both final accounts survive to D45", _reports.size() == 2 and _payroll.has(45)
		and _payroll[12] == 0 and _payroll[20] > 0 and _payroll[45] == 0)
	print("POSTWAR expenses=", _expenses, " consumed=", _consumed, " reports=", _reports)
	workspace.queue_free()
	return {}


# Only the player raises troops in this fixture. Cross-check the global receipt
# totals against country custody; never include pending purchases as stock.
func _audit_accounts(day: int, frame: Dictionary, daily: Dictionary, books: Dictionary) -> void:
	var stock := 0
	var transit := 0
	for item in frame.supply_network.inventory:
		stock += item.local + item.warehouse + item.carriers
		transit += item.transit
	_expect("D%d inventory closes against paid deliveries and actual use" % day,
		books.ledger_received - _received == daily.settled_purchase_goods and books.ledger_consumed >= _used
		and books.ledger_stock == stock and books.ledger_transit == transit and daily.reconcile_delta == 0
		and books.ledger_received + books.ledger_intercepted_in == stock + transit + books.ledger_consumed
		+ books.ledger_intercepted_out + books.ledger_returned)
	var payment := Vector3i(frame.payroll_paid_today, frame.procurement_paid_today, frame.upkeep_paid_today)
	_payroll[day] = payment.x
	_paid.append(payment)
	if _paid.size() > 30: _paid.pop_front()
	var window := Vector3i.ZERO
	for row in _paid: window += row
	_expect("D%d receipts match all fiscal channels and trailing window" % day,
		payment.x == daily.settled_payroll_cash and payment.y + payment.z == daily.settled_purchase_cash
		and payment == Vector3i(daily.booked_payroll, daily.booked_procurement, daily.booked_upkeep)
		and window == Vector3i(frame.spend_payroll_30, frame.spend_procurement_30, frame.spend_upkeep_30))
	# Payments clear before today's commands. Consumption belongs to the new posture.
	_split(_expenses, day - 1, daily.settled_payroll_cash + daily.settled_purchase_cash)
	_split(_consumed, day, books.ledger_consumed - _used)
	_received = books.ledger_received
	_used = books.ledger_consumed


func _split(accounts: Array, day: int, amount: int) -> void:
	if day < 13 or day >= 24: return
	var second := amount if day >= 21 else amount >> 1
	accounts[0] += amount - second
	accounts[1] += second


func _audit_personnel(day: int, frame: Dictionary, daily: Dictionary, scenario: MilitaryScenario) -> void:
	var pop := await _published_economy(scenario.economy.population_cell_snapshot.bind(scenario._capital), day)
	_settled += daily.settled_recruits - daily.settled_discharges
	_field += daily.settled_embarked - daily.settled_disembarked
	var resident := Labor._profession_population(pop, "soldier")
	var lanes := 0
	var merging := 0
	for army in scenario._military.armies(scenario._player):
		var detail: Dictionary = scenario._military.army(army.handle)
		lanes += detail.lane_population
		merging += detail.personnel_pending
	_expect("D%d economy lane, employment, requests and roster agree" % day, pop.read_view_day == day
		and resident == 0 and lanes + merging == _field and _field == _settled and not daily.settled_casualties
		and frame.soldiers_total == _settled and not frame.soldiers_garrisoned and not frame.enlisting_heads and not frame.outgoing_heads)
	_expect("D%d two organizations preserved" % day, frame.corps.size() == 2)
	if frame.corps.size() != 2: return
	for i in 2:
		var group: Dictionary = frame.corps[i]
		if day == 2: _identities.append(group.id)
		var deployed := day >= 14 and day < (21 if i == 0 else 24)
		_expect("D%d corps %d keeps identity, establishment and assignment" % [day, i],
			group.id == _identities[i] and group.int_pairs == PackedInt32Array([scenario._militia, i + 1])
			and group.front_id == (_lines[i] if deployed else 0) and not group.closing)
	_expect("D%d mobilization follows last peace only" % day, frame.mobilization == (3 if day >= 13 and day < 24 else 0))
	match day:
		12: _expect("peacetime militia remains civilian", resident == 0 and lanes == 0 and not frame.enlisting_heads)
		14: _expect("three completed seats still have no military identity", not _settled and not frame.armies.size()
			and frame.corps[0].ready_heads == 1 and frame.corps[1].ready_heads == 2)
		15: _expect("three recruits join their two organizations directly", daily.settled_recruits == 3 and merging == 3
			and frame.corps[0].actual_heads == 1 and frame.corps[1].actual_heads == 2 and not lanes)
		16: _expect("custody settles without a second recruitment", not daily.settled_recruits and lanes == 3 and not merging)
		24: _expect("last treaty requests a field return before discharge", frame.demobilizing and frame.corps[0].returning_heads == 1 and frame.corps[1].returning_heads == 2 and lanes == 3)
		25: _expect("both organizations release all three militia", daily.settled_disembarked == 3 and daily.settled_discharges == 3)
	if day >= 26:
		_expect("D%d no repeated discharge, recall or reboarding" % day, not frame.demobilizing and _settled == 0
			and not daily.settled_discharges and lanes == 0 and resident == 0 and not frame.corps[0].recalling and not frame.corps[1].recalling)


func _audit_shortage(day: int, frame: Dictionary, workspace) -> void:
	_expect("D%d two distinct active fronts" % day, frame.fronts.size() == 2)
	for line in frame.fronts:
		_expect("staffed line has consumption", line.active and line.assigned_corps == 1 and line.supply_flow.size() == 1)
		if line.supply_flow.is_empty(): continue
		var food: Dictionary = line.supply_flow[0]
		_expect("open the actual supply report", workspace.open_logistics(line.front_id)
			and workspace._situation.selected()[1] == line.front_id)
		var details = workspace._situation._card._details
		var detail := " ".join(details._short.get_children().map(func(row): return row.key.text + row.value.text)) if details._short.visible else ""
		match day:
			18: _expect("zero procurement is not a transport shortage", not food.fulfilled and food.remaining > 0
				and food.reasons == {"funds": food.remaining} and "口粮" in detail and "军费不足" in detail)
			19: _expect("restored appropriation creates orders only", not food.fulfilled and food.local_orders > 0
				and not food.remaining and not "军费不足" in detail)
			20: _expect("settled purchase supplies the line", food.fulfilled == food.daily_need and food.daily_need > 0
				and not food.local_orders and not "口粮" in detail)


func _audit_peace(day: int, frame: Dictionary, wars: Array) -> void:
	var finished := 1 if day < 24 else 2
	_expect("D%d separate peace dates" % day, frame.wars.size() == 2 - finished
		and frame.fronts.size() == 2 - finished and frame.war_summaries.size() == finished)
	for row in frame.war_summaries:
		var index := wars.find(row.war_id)
		_expect("report belongs to the finished conflict", index >= 0 and index < finished)
		if index < 0 or index >= finished: continue
		if not _reports.has(index): _reports[index] = row.duplicate(true)
		_expect("D%d war %d exact and frozen" % [day, index], row == _reports[index]
			and row.spending == _expenses[index] and row.consumed == _consumed[index]
			and row.joined == index + 1 and row.end_day == 21 + index * 3 and row.days == row.end_day - 13
			and row.achieved and not row.pending and not row.unconfirmed and not row.losses)


func _audit_history(day: int, workspace) -> void:
	workspace.select_chapter("situation")
	var report = workspace._situation._neighbors._campaigns
	if day < 24: return # another war still fills the page
	_expect("D%d white peace has no empty terms" % day, report.is_visible_in_tree()
		and not report._terms.visible and report._terms.text.is_empty())
	if day == 24:
		_expect("latest campaign has two real arrivals", report._older.visible and "24 日" in report._title.text
			and "补员到队 2 人" in report._people.text and not "损失" in report._people.text)
		report._older.pressed.emit()
	_expect("D%d earlier report retains selection and one arrival" % day,
		"21 日" in report._title.text and "补员到队 1 人" in report._people.text and not "损失" in report._people.text)
