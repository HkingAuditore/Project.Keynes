extends "res://tests/runtime/military_payroll_terminal_test.gd"

# H3: a historical EQC1 terminal is not a second authorization to book wages.
# Use the replay opening (D20 boards the four militia), not Economy-only transfers.
const CASES := {18: [40, "manual_1", "manual_2"], 22: [34, "manual_3", "autosave"]}
var _cases := {}
var _repo: SaveRepository


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var directory := ProjectSettings.globalize_path("user://payroll_reclaim_%d_%d" % [
		OS.get_process_id(), Time.get_ticks_usec()])
	_repo = SaveRepository.new(directory)
	var service := root.get_node("GameSave")
	service._repository = _repo
	root.get_node("GameFlow").set_session({"new_game_config": _background_config().to_dictionary()})
	await _run_world(false, true)
	service.bind_runtime(null, null, null)
	for day in CASES:
		_expect("D%d real folded A and live B captured" % day, _cases.has(day))
		if not _cases.has(day): continue
		await _load_case(_cases[day], false)
		await _load_case(_cases[day], true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var service := root.get_node("GameSave")
	service.bind_runtime(host, clock, null)
	var s := MilitaryScenario.new(host, _expect)
	if not await s.ready(MAX_SLICES_PER_DAY): return {}
	clock.set_speed(SPEED)
	var previous := {}
	for day in range(1, 23):
		s.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("D%d committed" % day, false)
			break
		if day == 20:
			host.simulation_committed.disconnect(s._issue_military_on_boundary)
		if CASES.has(day + 1):
			var archive := await _pay_archive(s.ext, day)
			if archive.is_empty(): break
			previous = _book(archive.pkmi, archive.bytes, s._player, day)
			previous["snapshot"] = s._military.country_snapshot(s._player)
		if not CASES.has(day): continue
		var saved: Dictionary = await service.request_manual_save(CASES[day][1])
		_expect("D%d formal PKSV saved" % day, saved.get("ok", false))
		if not saved.get("ok", false): break
		var clean := _repo.load_slot(CASES[day][1])
		if not clean.get("ok", false): break
		var sections: Dictionary = clean.section_bytes
		var current := _book(sections.pkmi, sections.simulation_runtime, s._player, day)
		var snap: Dictionary = s._military.country_snapshot(s._player)
		var pair := _pair(previous, current, snap, day)
		if pair.is_empty():
			print("H3_NO_PAIR day=", day, " prior=", previous.get("rows"), " current=", current.get("rows"),
				" booked=", snap.get("payroll_paid_today"))
			continue
		var sealed := _repack(clean, pair)
		_expect("D%d reloaded PKSV differs only at MILB request ID" % day, sealed)
		if not sealed: continue
		_cases[day] = pair
		print("H3_FIXTURE ", pair)
	return {}


func _pair(prior: Dictionary, now: Dictionary, snap: Dictionary, day: int) -> Dictionary:
	if not prior.has("rows") or not now.has("rows"): return {}
	# One holder only: the published delta unambiguously belongs to A.
	if prior.rows.size() != 1 or now.rows.size() != 1: return {}
	var a: Dictionary = prior.rows.values()[0]
	var b: Dictionary = now.rows.values()[0]
	var paid := int(now.paid.get(a.id, -1))
	var total := int(snap.get("spend_payroll_30", -1))
	if (a.op != CASES[day][0] or b.op != a.op or a.holder != b.holder
			or a.id >= b.id or now.live.has(a.id) or now.ops.get(a.id) != a.op
			or paid <= 0 or paid > a.amount or paid > b.amount
			or prior.snapshot.get("published_day") != day - 1 or snap.get("published_day") != day
			or snap.get("payroll_paid_today") != paid or total != prior.snapshot.spend_payroll_30 + paid):
		return {}
	return {"day": day, "a": a.id, "paid": paid, "total": total, "b": b}


func _repack(clean: Dictionary, pair: Dictionary) -> bool:
	var sections: Dictionary = clean.section_bytes.duplicate()
	var bytes: PackedByteArray = sections.pkmi.duplicate()
	bytes.encode_s64(pair.b.offset, pair.a) # Only MILB row +56. MDJ1 and all other sections stay intact.
	sections.pkmi = bytes
	var hashes := []
	var manifest: Array = clean.header.provider_manifest
	for i in manifest.size():
		if manifest[i].provider_id == "pkmi":
			hashes.append({"manifest_index": i, "bytes": var_to_bytes({"pkmi": bytes})})
	if hashes.size() != 1: return false
	var result: Array[Dictionary] = []
	var slot: String = CASES[pair.day][2]
	_repo.write_slot_background(slot, clean.header, sections, result, hashes)
	if result.size() != 1 or not result[0].get("ok", false): return false
	var check := _repo.load_slot(slot)
	if not check.get("ok", false) or check.section_bytes != sections: return false
	bytes.encode_s64(pair.b.offset, pair.b.id)
	return bytes == clean.section_bytes.pkmi


func _load_case(pair: Dictionary, changed: bool) -> void:
	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)
	var host := _create_host()
	host.runtime_economy_auto_pod_active = true
	root.add_child(host)
	host.configure(null, null, clock)
	var slot: String = CASES[pair.day][2 if changed else 1]
	var config := host.configure_session({"kind": "load_game", "slot_id": slot})
	var service := root.get_node("GameSave")
	_expect("%s passes PKSV, manifest and decode" % slot, config.get("ok", false))
	if config.get("ok", false):
		service.bind_runtime(host, clock, null)
		await host.generate_world()
		var ready := host.is_runtime_ready_for_ticks()
		var failure: Dictionary = host.last_world_generation_error
		if changed:
			var detail := (str(failure.get("summary", "")) + str(failure.get("hint", ""))).to_lower()
			print("H3_RESTORE slot=", slot, " ready=", ready, " detail=", detail)
			_expect("H3 opcode %d rejects an already booked wage before ticks" % pair.b.op,
				not ready and failure.get("stage") == "save_restore" and "payroll" in detail
				and "duplicate" not in detail and "checksum" not in detail)
		else:
			_expect("%s original restores" % slot, ready)
		if ready:
			await _observe(host, clock, pair, changed)
	_expect("%s closes" % slot, (await host.close_world()).get("ok", false))
	service.bind_runtime(null, null, null)
	host.free()
	clock.free()


func _observe(host: WorldRuntimeHost, clock: WorldClock, pair: Dictionary, changed: bool) -> void:
	var s := MilitaryScenario.new(host, _expect, pair.day)
	host.simulation_committed.disconnect(s._issue_military_on_boundary)
	if not await s.ready(MAX_SLICES_PER_DAY): return
	var day := int(pair.day) + 1
	clock.set_speed(SPEED)
	_publish_day(host, clock, day)
	if not await _wait_golden_read_boundary(host, s.economy, day):
		_expect("D%d after restore commits" % day, false)
		return
	var archive := await _pay_archive(s.ext, day)
	if archive.is_empty(): return
	var book := _book(archive.pkmi, archive.bytes, s._player, day)
	var snap: Dictionary = s._military.country_snapshot(s._player)
	var b: Dictionary = pair.b
	if not book.has("paid"):
		_expect("D%d restored checkpoint decodes" % day, false)
		return
	var actual := int(book.paid.get(b.id, -1))
	print("H3_NEXT changed=", changed, " A=", pair.a, " paid_A=", pair.paid,
		" B=", b.id, " paid_B=", actual, " booked=", snap.get("payroll_paid_today"))
	_expect("D%d B actual alone enters the military books" % day,
		book.paid.get(pair.a) == pair.paid and book.ops.get(b.id) == b.op
		and not book.live.has(b.id) and not book.live.has(pair.a) and actual >= 0 and actual <= b.amount
		and snap.get("published_day") == day and snap.get("payroll_paid_today") == actual
		and snap.get("spend_payroll_30") == pair.total + actual)


# Worker archive: MILB v6 + MDJ1. Track all live Economy IDs, not just this country's pay.
func _book(data: PackedByteArray, runtime: PackedByteArray, country: int, day: int) -> Dictionary:
	var ledger := _wages(runtime)
	if ledger.is_empty() or data.size() < 76 or data.decode_u32(0) != 0x4d494c42 or data.decode_u32(4) != 6:
		return {}
	var pos := 12 + data.decode_u32(8) + 36
	var end := data.size() - 28
	if (pos > end or data.decode_u32(end) != 0x314a444d or data.decode_s64(pos - 28) != day
			or pos + data.decode_u32(pos - 4) * 92 != end): return {}
	var cursor := data.decode_s64(pos - 12)
	var rows := {}
	var live := {}
	while pos < end:
		var p := pos
		pos += 92
		if data.decode_u32(p + 4) != 2: continue
		var id := data.decode_s64(p + 56)
		if id > 0: live[id] = true
		var op := data.decode_u32(p + 88)
		if op not in [34, 40] or data.decode_s64(p + 24) != country: continue
		var amount := data.decode_s64(p + 40)
		var holder := data.decode_s64(p + 76)
		if (id <= 0 or id >= cursor or rows.has(id) or amount <= 0 or holder == 0
				or data.decode_u32(p) != (5 if op == 40 else 14) or data.decode_u32(p + 72) != 1
				or data.decode_s64(p + 64) != day + 1 or ledger.ops.get(id) != op): return {}
		var queued: bool = ledger.commands.has(id)
		if queued:
			if ledger.commands[id] != [data.decode_s32(p + 8), holder, amount, country]: return {}
		elif not ledger.paid.has(id) or ledger.paid[id] > amount: return {}
		rows[id] = {"id": id, "op": op, "amount": amount, "holder": holder,
			"offset": p + 56, "queued": queued}
	ledger["rows"] = rows
	ledger["live"] = live
	return ledger


# PKSR v5 / PCQ1 / EQC1 v4. Notifications are not the terminal ledger.
func _wages(data: PackedByteArray) -> Dictionary:
	if data.size() < 93 or data.decode_u32(0) != 0x52534b50 or data.decode_u32(4) != 5: return {}
	var pos := 93
	for i in range(data.decode_u32(89)):
		if pos + 52 > data.size(): return {}
		pos += 52 + data.decode_u32(pos + 48)
	if pos + 2088 > data.size() or data.decode_u32(pos) != 0x31514350: return {}
	pos += 4 + 256 * 8 + 4 * 8
	var end := pos + 4 + data.decode_u32(pos)
	pos += 4
	if (end > data.size() or pos + 12 > end or data.decode_u32(pos) != 0x31435145
			or data.decode_u32(pos + 4) != 4): return {}
	var count := data.decode_u32(pos + 8)
	pos += 12
	if pos + count * 96 + 4 > end: return {}
	var commands := {}
	var ops := {}
	var paid := {}
	for i in count:
		var id := data.decode_s64(pos)
		ops[id] = data.decode_u32(pos + 40)
		commands[id] = [data.decode_s32(pos + 44), data.decode_s64(pos + 56),
			data.decode_s64(pos + 72), data.decode_s64(pos + 80)]
		pos += 96
	pos += 4 + data.decode_u32(pos) * 113
	if pos + 4 > end or pos + 4 + data.decode_u32(pos) * 113 != end: return {}
	pos += 4
	while pos < end:
		var id := data.decode_s64(pos)
		if ops.has(id): return {}
		ops[id] = data.decode_u32(pos + 32)
		if data.decode_u32(pos + 36) == 3 and ops[id] in [34, 40]:
			paid[id] = data.decode_s64(pos + 41)
		pos += 113
	return {"commands": commands, "ops": ops, "paid": paid}
