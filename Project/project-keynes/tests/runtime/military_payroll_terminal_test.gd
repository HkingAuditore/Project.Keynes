extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

# Military owns the normal requests. Three additional Economy-only transfers
# exercise the same real opcode 40 executor; they must NOT enter the MILB book.
const PAY_IDS := [81004001, 81004002, 81004003]
const LARGE_PAY := 1 << 50
const STRESS_DAY := 19
const LAST_DAY := 23


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var s := MilitaryScenario.new(host, _expect)
	if not await s.ready(MAX_SLICES_PER_DAY):
		return {}
	var military: MilitaryFacade = s._military
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	clock.set_speed(SPEED)
	var previous := {}
	var folded := {}
	var full := []
	var total := 0
	var submitted := false
	var stress_settled := -1
	var terminals := {}
	for day in range(1, LAST_DAY + 1):
		# Same opening as military_mobilization_test: keep two real soldiers
		# at the capital rather than boarding them on D20.
		if day <= 6:
			s.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("D%d committed payroll boundary" % day, false)
			break
		if day == 6:
			host.simulation_committed.disconnect(s._issue_military_on_boundary)
			clock.current_day = 7.0
			var order := player.request_command(&"military.force.set_target", {"mode": 0, "value": 2})
			_expect("D7 standing force order", order.get("effective_day") == 7)
		if day < 16:
			continue
		var archive := await _pay_archive(s.ext, day)
		if archive.is_empty():
			break
		var pending := _pending_pay(archive.pkmi, s._player)
		var ledger := _economy_ledger(archive.bytes)
		_expect("D%d MILB v6 and EQC1 v4 decode" % day, pending.has("rows") and ledger.has("terminals"))
		if not pending.has("rows") or not ledger.has("terminals"):
			break
		terminals = ledger.terminals
		if stress_settled < 0 and terminals.has(PAY_IDS[0]):
			stress_settled = day
			_expect("all three new commands commit in one FIFO drain", submitted
				and terminals.has(PAY_IDS[1]) and terminals.has(PAY_IDS[2]))
		var current: Dictionary = pending.rows
		var paid := 0
		for id in previous:
			var prior: Dictionary = previous[id]
			if current.has(id):
				_expect("D%d unchanged outstanding order %d" % [day, id], current[id] == prior)
				continue
			var terminal: Dictionary = terminals.get(id, {})
			var actual := int(terminal.get("paid", -1))
			_expect("D%d unique due terminal %d" % [day, id], not folded.has(id) and day >= prior.due
				and terminal.get("code") == 3 and terminal.get("opcode") == 40
				and actual >= 0 and actual <= prior.amount)
			folded[id] = actual
			paid += actual
			if actual == prior.amount:
				full.append(id)
		for id in current:
			_expect("D%d live military identity %d" % [day, id], not folded.has(id) and id not in PAY_IDS
				and (previous.has(id) or current[id].due == day + 1))
		total += paid
		var snap := military.country_snapshot(s._player)
		var daily := military.last_daily_report()
		_expect("D%d actual terminals equal player's daily and trailing books" % day,
			snap.get("published_day") == day and daily.get("day_index") == day
			and snap.get("payroll_paid_today") == paid and snap.get("spend_payroll_30") == total
			and daily.get("booked_payroll", -1) == daily.get("settled_payroll_cash", -2))
		if day == STRESS_DAY:
			_expect("two different fully settled military orders", full.size() >= 2 and full[0] != full[1])
			_expect("D19 live capital payroll", current.size() == 1 and snap.get("soldiers_total") == 2)
			if current.size() != 1:
				break
			var pay: Dictionary = current.values()[0]
			_expect("real capital soldier cohort", pay.cell == s._capital and pay.holder != 0)
			submitted = _submit_pay(s, pay, ledger)
		previous = current
	player.free()
	_expect("real payroll stress batch submitted", submitted)
	_expect("D%d reached" % LAST_DAY, s.ext.runtime_committed_day() == LAST_DAY)
	# The published audit precedes command drain. Require a later audit, not
	# the one preceding our transfers, and never infer wages from a cash delta.
	var audit := s.ext.get_economy_committed_audit_report()
	_expect("subsequent Economy audit balances after payroll", stress_settled > STRESS_DAY
		and audit.get("available", false) and audit.get("day", -1) > stress_settled
		and audit.get("money_error") == 0 and audit.get("audit_incomplete") == false)
	var amounts := []
	for id in PAY_IDS:
		var row: Dictionary = terminals.get(id, {})
		_expect("pay %d committed, not a rejection" % id, row.get("opcode") == 40 and row.get("code") == 3)
		amounts.append(int(row.get("paid", -1)))
	_expect("FIFO full, strictly partial, zero from depleted treasury", amounts[0] == 1
		and amounts[1] > 0 and amounts[1] < LARGE_PAY and amounts[2] == 0)
	print("PAYROLL_TERMINALS military=", folded, " extra_ids=", PAY_IDS, " actual=", amounts,
		" settled_day=", stress_settled, " audit=", audit)
	return {}


func _submit_pay(s: MilitaryScenario, pay: Dictionary, ledger: Dictionary) -> bool:
	for id in PAY_IDS:
		if ledger.ids.has(id):
			_expect("unused Economy payroll identity %d" % id, false)
			return false
	var ids := PackedInt64Array(PAY_IDS)
	var result := s.ext.submit_economy_pod_commands({
		"request_ids": ids, "opcodes": PackedInt32Array([40, 40, 40]),
		"target_cells": PackedInt32Array([pay.cell, pay.cell, pay.cell]),
		"target_cohorts": PackedInt64Array([pay.holder, pay.holder, pay.holder]),
		"payload0s": PackedInt64Array([1, LARGE_PAY, LARGE_PAY]),
		"payload1s": PackedInt64Array([s._player, s._player, s._player]),
	})
	return result.get("ok", false) and result.get("accepted_request_ids") == ids


func _pay_archive(ext: DCWorldExt, day: int) -> Dictionary:
	var key := 930040000 + day
	var archive := {}
	if ext.request_runtime_save(key).get("ok", false):
		for _slice in range(MAX_SLICES_PER_DAY):
			archive = ext.poll_runtime_save(key)
			if archive.get("ready", false) or not archive.get("ok", false):
				break
			await process_frame
	var ok: bool = archive.get("ready", false) and archive.get("ok", false) and archive.get("committed_day") == day
	_expect("D%d same worker checkpoint for Economy and Military" % day, ok)
	return archive if ok else {}


# Read only. The military section includes the MDJ1 tail in a worker checkpoint.
func _pending_pay(data: PackedByteArray, country: int) -> Dictionary:
	if data.size() < 76 or data.decode_u32(0) != 0x4d494c42 or data.decode_u32(4) != 6:
		return {}
	var pos := 12 + data.decode_u32(8) + 36
	var end := data.size() - 28
	if pos > end or data.decode_u32(end) != 0x314a444d or pos + data.decode_u32(pos - 4) * 92 != end:
		return {}
	var rows := {}
	while pos < end:
		if data.decode_s64(pos + 24) == country and data.decode_u32(pos) == 5:
			var id := data.decode_s64(pos + 56)
			if (id <= 0 or rows.has(id) or data.decode_u32(pos + 4) != 2
					or data.decode_u32(pos + 72) != 1 or data.decode_u32(pos + 88) != 40
					or data.decode_s64(pos + 40) <= 0):
				return {}
			rows[id] = {"amount": data.decode_s64(pos + 40), "due": data.decode_s64(pos + 64),
				"holder": data.decode_s64(pos + 76), "cell": data.decode_s32(pos + 8)}
		pos += 92
	return {"rows": rows}


# PKSR v5: variable envelopes, PCQ1, then a length-prefixed EQC1 v4.
# Skip consumable notifications; only the immutable terminal table carries
# authoritative payroll_paid. poll_economy_pod_receipts omits that field.
func _economy_ledger(data: PackedByteArray) -> Dictionary:
	if data.size() < 93 or data.decode_u32(0) != 0x52534b50 or data.decode_u32(4) != 5:
		return {}
	var pos := 93
	for i in range(data.decode_u32(89)):
		if pos + 52 > data.size(): return {}
		pos += 52 + data.decode_u32(pos + 48)
	if pos + 2088 > data.size() or data.decode_u32(pos) != 0x31514350: return {}
	pos += 4 + 256 * 8 + 4 * 8
	var end := pos + 4 + data.decode_u32(pos)
	pos += 4
	if end > data.size() or pos + 12 > end or data.decode_u32(pos) != 0x31435145 or data.decode_u32(pos + 4) != 4:
		return {}
	pos += 8
	var ids := {}
	var commands := data.decode_u32(pos)
	pos += 4
	if pos + commands * 96 + 4 > end: return {}
	for i in range(commands):
		ids[data.decode_s64(pos)] = true
		pos += 96
	pos += 4 + data.decode_u32(pos) * 113
	if pos + 4 > end or pos + 4 + data.decode_u32(pos) * 113 != end: return {}
	pos += 4
	var terminals := {}
	while pos < end:
		var id := data.decode_s64(pos)
		if ids.has(id): return {}
		ids[id] = true
		if data.decode_u32(pos + 32) == 40:
			terminals[id] = {"opcode": 40, "code": data.decode_u32(pos + 36), "paid": data.decode_s64(pos + 41)}
		pos += 113
	return {"ids": ids, "terminals": terminals}
