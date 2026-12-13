extends "res://tests/runtime/military_purchase_window_test.gd"

# window01: a real D15 order S is pending in both PKMI/MILB and EQC1.
# Matching S alone lets a different quantity execute under the original order.
# Change only queued 37.payload0, not the military order or the receipt. Re-seal
# PKSR and PKSV so only the cross-provider join can reject this candidate.
# The real D16 38 + 39 is already folded, NOT a second authorization to deliver.
const QUEUE_SLOT := "manual_1"
const ALTERED_SLOT := "manual_2"
const ACK_SLOT := "manual_3"
var _repo: SaveRepository
var _baseline := {}
var _target := 0
var _sealed := false


func _run() -> void:
	OS.set_environment("PK_GOLDEN_DOMAINS", "1")
	var directory := ProjectSettings.globalize_path("user://purchase_reclaim_%d_%d" % [
		OS.get_process_id(), Time.get_ticks_usec()])
	_repo = SaveRepository.new(directory)
	var service := root.get_node("GameSave")
	var previous_repo = service._repository
	service._repository = _repo
	root.get_node("GameFlow").set_session({"new_game_config": _background_config().to_dictionary()})
	await _run_world(false, true)
	service.bind_runtime(null, null, null)
	_expect("D15 queued, D16 paid awaiting ACK and D17 cleaned captured", _baseline.has(17) and _target > 0)
	if _baseline.has(17) and _target > 0:
		await _cold_load(QUEUE_SLOT, 15)
		if _sealed: await _cold_load(ALTERED_SLOT, 15)
		await _cold_load(ACK_SLOT, 16)
	service._repository = previous_repo
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var service := root.get_node("GameSave")
	service.bind_runtime(host, clock, null)
	var s := MilitaryScenario.new(host, _expect)
	if not await s.ready(MAX_SLICES_PER_DAY): return {}
	var player := PlayerController.new()
	root.add_child(player)
	player.configure(null, null, host, clock, null)
	player.refresh_country_binding()
	clock.set_speed(SPEED)
	for day in range(1, 18):
		if day <= 6: s.issue_for_day(day)
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("D%d uninterrupted boundary" % day, false)
			break
		if day == 6:
			host.simulation_committed.disconnect(s._issue_military_on_boundary)
			clock.current_day = 7.0
			var order := player.request_command(&"military.force.set_target", {"mode": 0, "value": 2})
			_expect("standing force effective D7", order.get("effective_day") == 7)
		var clean := {}
		var sections: Dictionary
		if day in [15, 16]:
			var slot := QUEUE_SLOT if day == 15 else ACK_SLOT
			var saved: Dictionary = await service.request_manual_save(slot)
			_expect("D%d formal PKSV saved" % day, saved.get("ok", false))
			if not saved.get("ok", false): break
			clean = _repo.load_slot(slot)
			_expect("D%d PKSV read back" % day, clean.get("ok", false))
			if not clean.get("ok", false): break
			sections = clean.section_bytes
		else:
			sections = await _worker_sections(s.ext, day)
		if sections.is_empty(): break
		var book := _purchase_book(sections, s, day)
		if book.is_empty(): break
		# Use the window probe's independent daily custody and expense checks
		# on the uninterrupted timeline only. Never seed a cold host from them.
		_observe_day(day, book.mil, book.pod, book.eco, book.daily)
		if day < 15: continue
		_baseline[day] = book
		if day == 15:
			for id in book.mil.rows:
				if _stages.get(id) == "queued" and book.mil.rows[id].due == 16 and book.mil.rows[id].qty > 1:
					_target = id
					break
			_expect("D15 matched live PKMI/MILB and queued 37", _target > 0)
			if not _target: break
			_sealed = _repack_quantity(clean, book.mil.rows[_target].qty)
			_expect("only queued quantity and checksums differ after PKSV readback", _sealed)
		if day == 16:
			_expect("same S paid and folded with ACK pending", _stages.get(_target) == "await_ack"
				and _posted.has(_target) and _posted[_target].paid > 0 and _posted[_target].qty > 0)
		if day == 17:
			_expect("same S cleaned on uninterrupted next day", _stages.get(_target) == "cleaned")
		print("PURCHASE_RECLAIM_BASE day=", day, " S=", _target, " stage=", _stages.get(_target),
			" fill=", book.eco.rows.get(_target), " ACK=", book.pod.acks.get(_target), " received=", book.mil.received)
	player.free()
	return {}


func _worker_sections(ext: DCWorldExt, day: int) -> Dictionary:
	var archive := await _pay_archive(ext, day)
	if archive.is_empty(): return {}
	return {"pkmi": archive.pkmi, "simulation_runtime": archive.bytes, "ecp2": archive.economy_ecp2}


func _purchase_book(sections: Dictionary, s: MilitaryScenario, day: int) -> Dictionary:
	var mil := _military_rows(sections.pkmi)
	var pod := _pod_rows(sections.simulation_runtime, day)
	var eco := _economy_rows(sections.ecp2)
	var daily: Dictionary = s._military.last_daily_report()
	var report: Dictionary = s.ext.get_runtime_thread_report()
	_expect("D%d ACTIVE Economy authority" % day, report.get("economy_auto_pod_active", false)
		and report.get("economy_pod_authority_ready", false) and report.get("economy_execution_mode_name") == "ACTIVE_ONLY")
	var valid: bool = not mil.is_empty() and not pod.is_empty() and not eco.is_empty() and daily.get("day_index") == day
	_expect("D%d same-boundary purchase book decoded" % day, valid)
	if not valid: return {}
	var expenses := {}
	for key in ["day_index", "path", "settled_purchase_goods", "settled_purchase_cash", "booked_procurement", "booked_upkeep"]:
		if daily.has(key): expenses[key] = daily[key]
	return {"mil": mil, "pod": pod, "eco": eco, "daily": expenses}


# The input has already passed _pod_rows. Follow the command envelope lengths
# again to locate the field; never search for S in payloads or notifications.
func _quantity_offset(data: PackedByteArray) -> int:
	var pos := 93
	for i in data.decode_u32(89):
		pos += 52 + data.decode_u32(pos + 48)
	pos += 2084 + 4 # PCQ1 and continuation size
	if data.decode_u32(pos) != 0x31435145 or data.decode_u32(pos + 4) != 4: return -1
	var count := data.decode_u32(pos + 8)
	pos += 12
	for i in count:
		if data.decode_s64(pos) == _target and data.decode_u32(pos + 40) == 37:
			return pos + 72
		pos += 96
	return -1


func _wire_hash(data: PackedByteArray) -> int:
	var value := 1469598103934665603
	for i in range(data.size() - 8):
		value = (value ^ data[i]) * 1099511628211
	return value


func _repack_quantity(clean: Dictionary, quantity: int) -> bool:
	var sections: Dictionary = clean.section_bytes.duplicate()
	var bytes: PackedByteArray = sections.simulation_runtime.duplicate()
	var offset := _quantity_offset(bytes)
	var end := bytes.size() - 8
	if offset < 0 or bytes.decode_s64(offset) != quantity or quantity <= 1: return false
	var original := bytes.decode_s64(end)
	if _wire_hash(bytes) != original: return false
	bytes.encode_s64(offset, quantity - 1) # still positive; same good, owner, cell, S and ceiling
	bytes.encode_s64(end, _wire_hash(bytes))
	sections.simulation_runtime = bytes
	var hashes := []
	var manifest: Array = clean.header.provider_manifest
	for i in manifest.size():
		if manifest[i].provider_id == "simulation_runtime":
			hashes.append({"manifest_index": i, "bytes": var_to_bytes({"simulation_runtime": bytes})})
	if hashes.size() != 1: return false
	var result: Array[Dictionary] = []
	_repo.write_slot_background(ALTERED_SLOT, clean.header, sections, result, hashes)
	if result.size() != 1 or not result[0].get("ok", false): return false
	var check := _repo.load_slot(ALTERED_SLOT)
	if not check.get("ok", false) or check.section_bytes != sections: return false
	var proof: PackedByteArray = check.section_bytes.simulation_runtime.duplicate()
	if proof.decode_s64(offset) != quantity - 1 or proof.decode_s64(end) == original: return false
	print("PURCHASE_RECLAIM_EDIT S=", _target, " offset=", offset, " qty=", quantity, " -> ", quantity - 1,
		" checksum=", original, " -> ", proof.decode_s64(end))
	proof.encode_s64(offset, quantity)
	proof.encode_s64(end, original)
	return proof == clean.section_bytes.simulation_runtime


func _cold_load(slot: String, day: int) -> void:
	var clock := WorldClock.new()
	clock.auto_start = false
	root.add_child(clock)
	clock.set_process(false)
	var host := _create_host()
	host.runtime_economy_auto_pod_active = true
	root.add_child(host)
	host.configure(null, null, clock)
	var config := host.configure_session({"kind": "load_game", "slot_id": slot})
	var service := root.get_node("GameSave")
	_expect("%s passes PKSV, manifest and decode" % slot, config.get("ok", false))
	if config.get("ok", false):
		service.bind_runtime(host, clock, null)
		await host.generate_world()
		var ready := host.is_runtime_ready_for_ticks()
		var failure: Dictionary = host.last_world_generation_error
		var detail := str(failure.get("summary", "")) + " " + str(failure.get("hint", ""))
		print("PURCHASE_RECLAIM_LOAD slot=", slot, " ready=", ready, " detail=", detail)
		if slot == ALTERED_SLOT:
			_expect("D15 mismatched queued purchase refused before ticks by the PKMI join",
				not ready and failure.get("stage") == "save_restore" and "pkmi_purchase_order_mismatch" in detail
				and "checksum" not in detail.to_lower())
		else:
			_expect("%s unmodified PKSV restores" % slot, ready)
			if ready: await _compare_continuation(host, clock, day)
	_expect("%s closes" % slot, (await host.close_world()).get("ok", false))
	service.bind_runtime(null, null, null)
	host.free()
	clock.free()


func _compare_continuation(host: WorldRuntimeHost, clock: WorldClock, saved_day: int) -> void:
	var s := MilitaryScenario.new(host, _expect, saved_day)
	host.simulation_committed.disconnect(s._issue_military_on_boundary)
	if not await s.ready(MAX_SLICES_PER_DAY): return
	_expect("restored exact committed day", s.ext.runtime_committed_day() == saved_day)
	clock.set_speed(SPEED)
	for day in range(saved_day + 1, 18):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, s.economy, day):
			_expect("D%d after restore commits" % day, false)
			return
		var sections := await _worker_sections(s.ext, day)
		if sections.is_empty(): return
		var book := _purchase_book(sections, s, day)
		if book.is_empty(): return
		var expected: Dictionary = _baseline[day]
		print("PURCHASE_RECLAIM_NEXT from=", saved_day, " day=", day, " S=", _target,
			" received=", book.mil.received, " daily=", book.daily, " terminal=", book.pod.done.get(_target),
			" fill=", book.eco.rows.get(_target), " ack=", book.pod.acks.get(_target))
		_expect("D%d from D%d same orders, terminals, receipts and custody as uninterrupted" % [day, saved_day],
			book == expected)
		if day == 17:
			var ack := int(_baseline[16].pod.acks.get(_target, 0))
			_expect("D17 original ACK committed, no remaining claim", ack > 0 and book.pod.ack_done.get(ack) == 3
				and book.pod.done.get(_target) == {"code": 3, "outstanding": 0} and not book.pod.acks.has(_target)
				and not book.mil.rows.has(_target) and not book.pod.queued.has(_target) and not book.eco.rows.has(_target))
			# Account for independent new orders rather than assuming D17 is idle.
			var goods := 0
			var cash := 0
			for id in _baseline[16].mil.rows:
				if not book.pod.acks.has(id): continue
				var fill: Dictionary = book.eco.rows.get(id, {})
				_expect("D17 new ACK has its own 38 for %d" % id, not fill.is_empty())
				goods += int(fill.get("qty", -1))
				cash += int(fill.get("paid", -1))
			_expect("D17 only new fills enter custody and expenses, not D16 again",
				book.mil.received - _baseline[16].mil.received == goods and book.daily.get("settled_purchase_goods") == goods
				and book.daily.get("settled_purchase_cash") == cash
				and book.daily.get("booked_procurement", -1) + book.daily.get("booked_upkeep", -1) == cash)
