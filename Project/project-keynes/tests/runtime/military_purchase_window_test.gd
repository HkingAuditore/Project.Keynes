extends "res://tests/runtime/military_payroll_terminal_test.gd"

const SaveContract := preload("res://scripts/game/save_archive_contract.gd")

# receipt-review step 1. A retained PKEC 38 alone is NOT an unclaimed fill.
# Join PKMI + MILB, PKSR/EQC1 and ECP2/PKEC from one completed worker save.
# History labels transitions and checks amounts; it never supplies a missing
# leg of a claim. No injected purchases, receipt polling, save edits or retries.
# Run with --log-file <path> and filter PURCHASE_DAY / PURCHASE_ROW / PURCHASE_SUMMARY.
const WINDOW_DAYS := 32
const PURCHASE_BASE := 1 << 40
const COMMAND_DOMAIN := 1 << 11
var _orders := {}
var _stages := {}
var _seen_queued := {}
var _observed_results := {}
var _paid_cleanups := 0
var _posted := {}
var _ack_ids := {}
var _received := 0
var _counts := {"queued": 0, "not_readable": 0, "claimable": 0, "await_ack": 0, "cleaned": 0, "rejected": 0}
var _fills := {"full": 0, "partial": 0, "zero": 0}
var _partial_windows := 0
var _same_good := false
var _goods_seen := {}


# Inherit the payroll test's _run, _run_world and _pay_archive (one request/day).
func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var s := MilitaryScenario.new(host, _expect)
	if not await s.ready(MAX_SLICES_PER_DAY): return {}
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	clock.set_speed(SPEED)
	var sampled := 0
	for day in range(1, WINDOW_DAYS + 1):
		if day <= 6: s.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("D%d committed purchase boundary" % day, false)
			break
		if day == 6:
			host.simulation_committed.disconnect(s._issue_military_on_boundary)
			clock.current_day = 7.0
			var order := player.request_command(&"military.force.set_target", {"mode": 0, "value": 2})
			_expect("standing force effective D7", order.get("effective_day") == 7)
		var archive := await _pay_archive(s.ext, day)
		if archive.is_empty(): break
		var report: Dictionary = host.get_generator().get_runtime_thread_report()
		var active: bool = report.get("economy_auto_pod_active", false) and report.get("whole_graph_requested", false) \
			and report.get("economy_pod_authority_ready", false) and not report.get("native_daily_inline", true) and report.get("economy_execution_mode_name") == "ACTIVE_ONLY"
		_expect("D%d ACTIVE worker" % day, active)
		var mil := _military_rows(archive.get("pkmi", PackedByteArray()))
		var pod := _pod_rows(archive.get("bytes", PackedByteArray()), day)
		var eco := _economy_rows(archive.get("economy_ecp2", PackedByteArray()))
		_expect("D%d checkpoint MILB/PKMI=%s PKSR/EQC1=%s ECP2/PKEC=%s" % [day, not mil.is_empty(),
			not pod.is_empty(), not eco.is_empty()], not mil.is_empty() and not pod.is_empty() and not eco.is_empty())
		if mil.is_empty() or pod.is_empty() or eco.is_empty(): break
		var daily: Dictionary = s._military.last_daily_report()
		print("PURCHASE_DAY ", JSON.stringify({"day": day, "active": active, "checksum": str(archive.checksum),
			"mode": report.get("economy_execution_mode_name"), "writer": report.get("economy_production_writer_effective"),
			"authority_ready": report.get("economy_pod_authority_ready"), "pod_day": report.get("economy_pod_committed_day"), "economy_day": eco.day, "military_day": mil.day,
			"orders": mil.rows.size(), "pending37": pod.queued.size(), "terminal37": pod.done.size(),
			"results38": eco.rows.size(), "acks39": pod.acks.size(), "received": mil.received,
			"received_delta": mil.received - _received, "booked_procurement": daily.get("booked_procurement"),
			"booked_upkeep": daily.get("booked_upkeep"), "settled_goods": daily.get("settled_purchase_goods"), "settled_cash": daily.get("settled_purchase_cash")}))
		_observe_day(day, mil, pod, eco, daily)
		sampled += 1
	player.free()
	print("PURCHASE_SUMMARY ", JSON.stringify({"days": sampled, "unique_orders": _orders.size(),
		"stage_entries": _counts, "paid_cleanups": _paid_cleanups,
		"claimable_window": "observed" if _counts.claimable else "not_observed", "folded": _fills, "partial_claimable": _partial_windows,
		"same_good_distinct_ids": _same_good, "received": _received, "cold_load": "not_exercised"}))
	_expect("all daily checkpoint joins executed", sampled == WINDOW_DAYS)
	_expect("observed a real military purchase through payment and ACK cleanup",
		_paid_cleanups > 0 and _received > 0)
	return {}


func _observe_day(day: int, mil: Dictionary, pod: Dictionary, eco: Dictionary, daily: Dictionary) -> void:
	var goods := 0
	var cash := 0
	for id in mil.rows:
		var live: Dictionary = mil.rows[id]
		if not _orders.has(id):
			_orders[id] = live
			if _goods_seen.has(live.good): _same_good = true
			_goods_seen[live.good] = id
		else:
			_expect("D%d stable request %d" % [day, id], _orders[id].request == live.request and _orders[id].due == live.due)
	# An Economy-only row is never evidence of military custody.
	var sources: Dictionary = pod.queued.duplicate()
	sources.merge(pod.done)
	sources.merge(pod.acks)
	sources.merge(eco.rows)
	for id in sources:
		if not _orders.has(id):
			print("PURCHASE_ROW ", JSON.stringify({"day": day, "sequence": str(id), "stage": "unmatched",
				"queued37": pod.queued.get(id), "terminal": pod.done.get(id), "receipt38": eco.rows.get(id), "ack39": pod.acks.get(id)}))
			_expect("D%d no orphaned purchase %d in clean world" % [day, id], false)
	for id in _orders:
		var original: Dictionary = _orders[id]
		var live: Dictionary = mil.rows.get(id, {})
		var terminal: Dictionary = pod.done.get(id, {})
		var fill: Dictionary = eco.rows.get(id, {})
		var ack := int(pod.acks.get(id, 0))
		var code := int(terminal.get("code", 0))
		var outstanding := int(terminal.get("outstanding", 0))
		var stage := "inconsistent"
		var prior: String = _stages.get(id, "")
		if pod.queued.has(id):
			if not live.is_empty() and live.state == 1 and live.request == pod.queued[id] and terminal.is_empty() and fill.is_empty() and not ack:
				stage = "queued"
		elif code in [4, 5] and not outstanding and fill.is_empty() and not ack:
			stage = "rejected"
		elif code == 3 and outstanding == 38 and not fill.is_empty():
			var expected: Dictionary = original if live.is_empty() else live
			var matches: bool = fill.owner == expected.owner and fill.cell == expected.cell and fill.good == expected.good \
				and fill.qty <= expected.qty and fill.paid <= expected.limit and fill.cell >= 0 and fill.good >= 0
			if matches and not live.is_empty() and live.state == 1 and not ack:
				stage = "claimable" if fill.day <= eco.day else "not_readable"
			elif matches and live.is_empty() and ack > 0 and fill.day <= eco.day:
				stage = "await_ack"
		elif code == 3 and not outstanding and live.is_empty() and fill.is_empty() and not ack \
				and _ack_ids.has(id) and pod.ack_done.get(_ack_ids[id]) == 3:
			stage = "cleaned"
		var kind := "none"
		if not fill.is_empty():
			kind = "zero" if fill.qty == 0 else ("partial" if fill.qty < original.qty else "full")
		if prior == "cleaned" and stage == "cleaned": continue
		if prior != stage or stage != "rejected":
			print("PURCHASE_ROW ", JSON.stringify({"day": day, "sequence": str(id), "stage": stage, "previous": prior,
				"order": original, "live": not live.is_empty(), "state": live.get("state"), "queued37": pod.queued.get(id),
				"terminal": terminal, "receipt38": fill, "fill": kind, "ack39": str(ack),
				"ack_terminal": pod.ack_done.get(_ack_ids.get(id, 0))}))
		_expect("D%d consistent purchase %d" % [day, id], stage != "inconsistent")
		if stage == "inconsistent": continue
		if stage == "queued": _seen_queued[id] = true
		if not fill.is_empty():
			_expect("D%d stable 38 and due order %d" % [day, id],
				day >= original.due and _observed_results.get(id, fill) == fill)
			_observed_results[id] = fill
		if prior == "await_ack":
			_expect("D%d next-day ACK cleared %d" % [day, id], stage == "cleaned")
		if stage != prior:
			if stage == "cleaned" and _seen_queued.has(id) and _posted[id].paid > 0:
				_paid_cleanups += 1
			_counts[stage] += 1
			if stage == "claimable" and kind == "partial": _partial_windows += 1
		if stage == "await_ack":
			if not _posted.has(id):
				_posted[id] = fill
				_ack_ids[id] = ack
				_fills[kind] += 1
				goods += fill.qty
				cash += fill.paid
			else:
				_expect("stable ACK %d" % id, _posted[id] == fill and _ack_ids[id] == ack)
		if _posted.has(id):
			_expect("no reopened military order %d" % id, live.is_empty() and stage in ["await_ack", "cleaned"])
		_stages[id] = stage
	_expect("D%d PKMI new custody equals newly folded quantities" % day, mil.received - _received == goods)
	_received = mil.received
	if daily.get("path") == "native_military_skip":
		_expect("D%d idle military cannot settle" % day, daily.get("day_index") == day and goods == 0 and cash == 0)
	else:
		_expect("D%d exact newly folded goods and cash, no repeat on cleanup" % day,
			daily.get("day_index") == day and daily.get("settled_purchase_goods") == goods
			and daily.get("settled_purchase_cash") == cash and daily.get("booked_procurement", -1) + daily.get("booked_upkeep", -1) == cash)

# PKMI v9 sections 19 and 24; MILB v6 sequence is +48, NOT personnel +56.
func _military_rows(data: PackedByteArray) -> Dictionary:
	if data.size() < 120 or data.decode_u32(0) != 0x4d494c42 or data.decode_u32(4) != 6: return {}
	var tail := 12 + data.decode_u32(8)
	var end := data.size() - 28
	if tail < 62 or tail + 36 > end or data.decode_u32(end) != 0x314a444d: return {}
	if data.decode_u32(12) != 0x494d4b50 or data.decode_u32(16) != SaveContract.PKMI_SCHEMA: return {}
	var pos := 12 + 44
	var core := {}
	var found := false
	var received := -1
	while pos + 6 <= tail:
		var section := data.decode_u16(pos)
		var length := data.decode_u32(pos + 2)
		pos += 6
		if section == 0xffff:
			if pos != tail or length != (0x494d4b50 ^ (tail - 16)): return {}
			break
		var stop := pos + length
		if stop > tail: return {}
		if section == 19:
			if length != 56: return {}
			received = data.decode_s64(pos)
		if section == 24:
			if found or length < 8 or length != 8 + 81 * data.decode_u32(pos + 4): return {}
			found = true
			pos += 8
			while pos < stop:
				var id := PURCHASE_BASE + data.decode_s64(pos + 34)
				if data.decode_u16(pos) != 6 or core.has(id): return {}
				core[id] = [data.decode_s64(pos + 10), data.decode_s32(pos + 2), data.decode_s32(pos + 6),
					data.decode_s64(pos + 18), data.decode_s64(pos + 26)]
				pos += 81
		pos = stop
	if not found or pos != tail or received < 0: return {}
	pos = tail + 36
	if pos + data.decode_u32(pos - 4) * 92 != end: return {}
	var rows := {}
	while pos < end:
		if data.decode_u32(pos) == 6 or data.decode_u32(pos + 4) == 4:
			var seq := data.decode_s64(pos + 48)
			var state := data.decode_u32(pos + 72)
			var owner := data.decode_s64(pos + 24)
			var cell := data.decode_s32(pos + 8)
			var good := data.decode_s32(pos + 12)
			var qty := data.decode_s64(pos + 32)
			var limit := data.decode_s64(pos + 40)
			var request := [owner, cell, good, qty, limit]
			if (data.decode_u32(pos) != 6 or data.decode_u32(pos + 4) != 4 or data.decode_u32(pos + 88) != 37
					or seq <= PURCHASE_BASE or seq != PURCHASE_BASE + data.decode_s64(pos + 16) or rows.has(seq)
					or state not in [1, 3] or data.decode_s64(pos + 76) != owner or core.get(seq) != request): return {}
			rows[seq] = {"request": request, "owner": owner, "cell": cell, "good": good, "qty": qty,
				"limit": limit, "state": state, "due": data.decode_s64(pos + 64)}
		pos += 92
	if rows.size() != core.size(): return {}
	return {"rows": rows, "received": received, "day": data.decode_s64(tail + 8)}


# Same PKSR v5 / PCQ1 / EQC1 v4 framing as the payroll probe. ACK payload0
# names the purchase; ACK request_id names the cleanup, not the purchase.
func _pod_rows(data: PackedByteArray, day: int) -> Dictionary:
	if data.size() < 93 or data.decode_u32(0) != 0x52534b50 or data.decode_u32(4) != 5 or data.decode_s64(16) != day: return {}
	var pos := 93
	for i in data.decode_u32(89):
		if pos + 52 > data.size(): return {}
		pos += 52 + data.decode_u32(pos + 48)
	if pos + 2088 > data.size() or data.decode_u32(pos) != 0x31514350: return {}
	pos += 2084
	var end := pos + 4 + data.decode_u32(pos)
	pos += 4
	if end > data.size() or pos + 12 > end or data.decode_u32(pos) != 0x31435145 or data.decode_u32(pos + 4) != 4: return {}
	var count := data.decode_u32(pos + 8)
	pos += 12
	if pos + count * 96 + 4 > end: return {}
	var queued := {}
	var acks := {}
	for i in count:
		var id := data.decode_s64(pos)
		var opcode := data.decode_u32(pos + 40)
		if opcode == 37:
			if queued.has(id): return {}
			queued[id] = [data.decode_s64(pos + 56), data.decode_s32(pos + 44), data.decode_s64(pos + 48),
				data.decode_s64(pos + 72), data.decode_s64(pos + 80)]
		elif opcode == 39 and data.decode_s64(pos + 80) == 0:
			var source := data.decode_s64(pos + 72)
			if acks.has(source): return {}
			acks[source] = id
		pos += 96
	pos += 4 + data.decode_u32(pos) * 113 # notifications are not authoritative
	if pos + 4 > end or pos + 4 + data.decode_u32(pos) * 113 != end: return {}
	pos += 4
	var done := {}
	var ack_done := {}
	while pos < end:
		var id := data.decode_s64(pos)
		var opcode := data.decode_u32(pos + 32)
		if opcode == 37:
			if queued.has(id) or done.has(id): return {}
			done[id] = {"code": data.decode_u32(pos + 36), "outstanding": data.decode_u8(pos + 40)}
		elif opcode == 39:
			ack_done[id] = data.decode_u32(pos + 36)
		pos += 113
	return {"queued": queued, "acks": acks, "done": done, "ack_done": ack_done}


# ECP2 ABI 4: typed envelope then (domain bit, length, blob). Follow the
# lengths, not a magic scan through arbitrary market or population data.
func _economy_rows(data: PackedByteArray) -> Dictionary:
	if data.size() < 116 or data.decode_u32(0) != 0x32504345 or data.decode_u32(4) != 4: return {}
	var mask := data.decode_u32(12)
	if not (mask & 1) or not (mask & COMMAND_DOMAIN) or (mask & (1 << 16)): return {} # no epoch resume
	var pos := 28 + data.decode_u32(24)
	if pos < 116 or pos > data.size(): return {}
	var committed := data.decode_s64(28 + 80)
	var rows := {}
	var found := false
	while pos < data.size():
		if pos + 8 > data.size(): return {}
		var domain := data.decode_u32(pos)
		var stop := pos + 8 + data.decode_u32(pos + 4)
		if stop > data.size(): return {}
		pos += 8
		if domain != COMMAND_DOMAIN:
			pos = stop
			continue
		while pos < stop:
			if pos + 16 > stop or data.decode_u32(pos) != 0x43454b50 or data.decode_u16(pos + 6) != 4: return {}
			found = true
			var count := data.decode_u32(pos + 8)
			if data.decode_u32(pos + 12) != count * 76 or pos + 16 + count * 76 > stop: return {}
			pos += 16
			for i in count:
				if data.decode_u32(pos) == 38:
					var id := data.decode_s64(pos + 12)
					var cell := data.decode_s32(pos + 28)
					var good := data.decode_s32(pos + 32)
					var qty := data.decode_s64(pos + 36)
					var paid := data.decode_s64(pos + 44)
					if rows.has(id) or qty < 0 or paid < 0 or (qty == 0) != (paid == 0): return {}
					rows[id] = {"owner": data.decode_s64(pos + 20), "day": data.decode_s64(pos + 4),
						"cell": cell, "good": good, "qty": qty, "paid": paid}
				pos += 76
	return {"day": committed, "rows": rows} if found else {}
