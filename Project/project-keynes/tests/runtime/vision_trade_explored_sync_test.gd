extends "res://tests/runtime/background_daily_self_sufficiency_test.gd"

## Regression test for executor vision -> Economy explored visibility sync.
## Reproduces the manual_1.pksv failure mode where the main-thread map.explored_arr
## stays all zero while _executor_vision->frame->explored marks an adjacent AI
## country cell as explored. Verifies Economy records symmetric player<->AI contact
## in _country_trade_contact (section 39 of ECP2).


class StaleDisplayHost extends WorldRuntimeHost:
	func apply_runtime_vision_display() -> Dictionary:
		return {"ok": false, "reason": "test_stale_display"}


func _create_host() -> WorldRuntimeHost:
	return StaleDisplayHost.new()


func _run() -> void:
	await _run_world(false, true)
	_finish()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	var generator := host.get_generator()
	var country = generator.get_country_facade()
	var economy = generator.get_economy_facade()
	var ext: DCWorldExt = generator.get_data_core_world_ext()
	var map := host.current_map()
	var start := int(generator.gameplay_start_report().get("cell", -1))
	var player_handle := int(country.cell_summary(start).get("country_handle", 0))
	var player_slot := int(map.country_slot_arr[start])
	_expect("trade explored fixture has valid player start",
		start >= 0 and player_handle != 0 and player_slot >= 0)
	if start < 0 or player_handle == 0 or player_slot < 0:
		return {}

	# Keep the main-thread fog arrays completely zeroed to mimic a stale snapshot.
	var empty_explored := PackedByteArray()
	empty_explored.resize(map.cell_count())
	empty_explored.fill(0)
	map.explored_arr = empty_explored.duplicate()
	map.physical_visible_arr = empty_explored.duplicate()

	clock.set_speed(SPEED)
	_publish_day(host, clock, 1)
	if not await _wait_golden_read_boundary(host, economy, 1):
		_expect("day 1 settles with stale display", false)
		return {}

	var initial_frame: Dictionary = ext.get_runtime_vision_frame(-1)
	_expect("fog of war is enabled in executor vision",
		bool(initial_frame.get("fog_enabled", false)))

	var target := _find_undiscovered_foreign_border(map, initial_frame.get("explored_arr", PackedByteArray()), player_slot)
	var ai_slot := int(target.get("ai_slot", -1))
	var ai_cell := int(target.get("ai_cell", -1))
	var post_cell := int(target.get("post_cell", -1))
	_expect("found undiscovered AI country with adjacent unowned land",
		ai_slot >= 0 and ai_slot != player_slot and ai_cell >= 0 and post_cell >= 0)
	if ai_slot < 0 or ai_cell < 0 or post_cell < 0:
		return {}

	var claim: Dictionary = country.transfer_territory(post_cell, player_handle, 4, 960001, true)
	_expect("outpost claim sealed for day 4",
		bool(claim.get("ok", false)) and int(claim.get("effective_day", -1)) == 4)

	var cycle_days := maxi(1, int(ext.get_economy_report().get("market_cycle_days", 2)))
	var target_day := maxi(12, 4 + cycle_days * 2 + 2)
	for day in range(2, target_day + 1):
		_publish_day(host, clock, day)
		if not await _wait_golden_read_boundary(host, economy, day):
			_expect("day %d settles" % day, false)
			return {}

	var final_frame: Dictionary = ext.get_runtime_vision_frame(-1)
	var frame_explored: PackedByteArray = final_frame.get("explored_arr", PackedByteArray())
	_expect("executor vision explored the adjacent AI cell",
		ai_cell < frame_explored.size() and int(frame_explored[ai_cell]) != 0)
	_expect("main-thread explored array stayed zero",
		int(map.explored_arr[ai_cell]) == 0)

	var econ_report: Dictionary = ext.get_economy_report()
	_expect("economy trade vision gate is active",
		bool(econ_report.get("trade_vision_gated", false)))

	var req: Dictionary = generator.request_runtime_save(1)
	_expect("runtime save request accepted (%s)" % String(req.get("code", "")),
		bool(req.get("ok", false)))
	var ecp2_bytes := PackedByteArray()
	if bool(req.get("ok", false)):
		for _frame in range(600):
			var polled: Dictionary = generator.poll_runtime_save(1)
			if bool(polled.get("ready", false)):
				ecp2_bytes = polled.get("economy_ecp2", PackedByteArray())
				break
			if not bool(polled.get("ok", true)) and not bool(polled.get("pending", false)):
				_expect("runtime save failed: %s" % JSON.stringify(polled), false)
				break
			await process_frame
	_expect("ecp2 captured from runtime save (bytes=%d)" % ecp2_bytes.size(), not ecp2_bytes.is_empty())
	if ecp2_bytes.is_empty():
		return {}

	var contact_info := _read_country_trade_contact(ecp2_bytes)
	_expect("parsed section 39 _country_trade_contact cleanly (remaining=%d)" % int(contact_info.get("remaining", -1)),
		bool(contact_info.get("ok", false)) and int(contact_info.get("remaining", -1)) == 0)
	var stride := int(contact_info.get("stride", 0))
	var matrix: PackedByteArray = contact_info.get("matrix", PackedByteArray())
	var valid_indices := stride > maxi(player_slot, ai_slot) and matrix.size() == stride * stride
	_expect("trade contact matrix covers both player and AI slots", valid_indices)
	var p_to_ai := 0
	var ai_to_p := 0
	if valid_indices:
		p_to_ai = int(matrix[player_slot * stride + ai_slot])
		ai_to_p = int(matrix[ai_slot * stride + player_slot])
	_expect("Economy recorded player->AI trade contact from executor vision explored state",
		p_to_ai != 0 and ai_to_p != 0)
	print("VISION_TRADE_EXPLORED_SYNC day=%d player_slot=%d ai_slot=%d post_cell=%d ai_cell=%d frame_explored=%d map_explored=%d contact=%d/%d stride=%d" % [
		target_day, player_slot, ai_slot, post_cell, ai_cell,
		int(frame_explored[ai_cell]), int(map.explored_arr[ai_cell]),
		p_to_ai, ai_to_p, stride
	])
	return {}


func _find_undiscovered_foreign_border(map: MapData, explored: PackedByteArray, player_slot: int) -> Dictionary:
	var explored_country := {}
	for cell in range(map.cell_count()):
		var owner := int(map.country_slot_arr[cell])
		if owner >= 0 and owner != player_slot and cell < explored.size() and int(explored[cell]) != 0:
			explored_country[owner] = true
	var neighbors := map.neighbor_indices_packed()
	for cell in range(map.cell_count()):
		var owner := int(map.country_slot_arr[cell])
		if owner < 0 or owner == player_slot or explored_country.has(owner):
			continue
		if cell < explored.size() and int(explored[cell]) != 0:
			continue
		for side in range(6):
			var nb := int(neighbors[cell * 6 + side])
			if nb >= 0 and not map.is_water_arr[nb] and int(map.country_slot_arr[nb]) < 0:
				return {"ai_slot": owner, "ai_cell": cell, "post_cell": nb}
	return {}


func _read_country_trade_contact(ecp2: PackedByteArray) -> Dictionary:
	if ecp2.size() < 28:
		return {"ok": false, "reason": "ecp2_too_short"}
	var buf := StreamPeerBuffer.new()
	buf.big_endian = false
	buf.data_array = ecp2
	buf.seek(24)
	var env_size := buf.get_u32()
	buf.seek(28 + env_size)
	var sec39 := PackedByteArray()
	while buf.get_position() + 8 <= ecp2.size():
		var _dbit := buf.get_u32()
		var plen := buf.get_u32()
		var d_end := buf.get_position() + plen
		if d_end > ecp2.size():
			return {"ok": false, "reason": "domain_truncated"}
		while buf.get_position() + 16 <= d_end:
			var magic := buf.get_partial_data(4)[1] as PackedByteArray
			if magic != "PKEC".to_ascii_buffer():
				break
			var _cs := buf.get_u16()
			var csec := buf.get_u16()
			var _crecs := buf.get_u32()
			var cplen := buf.get_u32()
			if buf.get_position() + cplen > d_end:
				return {"ok": false, "reason": "chunk_truncated"}
			if csec == 39:
				sec39 = buf.get_partial_data(cplen)[1] as PackedByteArray
				break
			buf.seek(buf.get_position() + cplen)
		if not sec39.is_empty():
			break
		buf.seek(d_end)
	if sec39.size() < 24:
		return {"ok": false, "reason": "section_39_missing"}
	var w := StreamPeerBuffer.new()
	w.big_endian = false
	w.data_array = sec39
	# Skip 24-byte section 39 header to reach CheckpointWriter payload.
	w.seek(24)
	var _topo_hash := w.get_u64()
	var _topo_gen := w.get_u64()
	var _phase := w.get_32()
	var _scan_cur := w.get_64()
	var _route_cur := w.get_32()
	var _cth := w.get_u64()
	var _tgen2 := w.get_u64()
	var _rc_cth := w.get_u64()
	var _rc_tgen := w.get_u64()
	var rs_act := w.get_u8()
	var _rs_src := w.get_32()
	var _rs_acc := w.get_32()
	var _rs_pend := w.get_32()
	var _rs_exp := w.get_32()
	var _comp_scans := w.get_64()
	# scan_cells (i32), scan_goods (i32), scan_inbound (i64)
	var n_sc := w.get_u32(); w.seek(w.get_position() + n_sc * 4)
	var n_sg := w.get_u32(); w.seek(w.get_position() + n_sg * 4)
	var n_si := w.get_u32(); w.seek(w.get_position() + n_si * 8)
	# route_cache open-addressing table
	var rc_size := w.get_u32()
	while true:
		var slot := w.get_u32()
		if slot == rc_size:
			break
		w.seek(w.get_position() + 8 + 4 + 4 + 4)
	# sources, destinations (each trade_signal = 4+4+4+4+8+4+4 = 32 bytes)
	var n_src := w.get_u32(); w.seek(w.get_position() + n_src * 32)
	var n_dst := w.get_u32(); w.seek(w.get_position() + n_dst * 32)
	# working/ready/deferred candidates (each trade_candidate = 169 bytes)
	for _i in range(3):
		var n_cand := w.get_u32()
		w.seek(w.get_position() + n_cand * 169)
	if rs_act != 0:
		for elem_size in [8, 4, 4, 4, 1, 4, 4]:
			var n_ws := w.get_u32()
			w.seek(w.get_position() + n_ws * elem_size)
		var _search_stamp := w.get_u32()
		var n_heap := w.get_u32()
		w.seek(w.get_position() + n_heap * 12)
	# active_keys: u64 + u8 = 9 bytes
	var n_ak := w.get_u32()
	w.seek(w.get_position() + n_ak * 9)
	# signal_history: u64 + i64*3 + i32 + u8 = 37 bytes
	var n_sh := w.get_u32()
	w.seek(w.get_position() + n_sh * 37)
	# colonization/era/military demand pairs (16 bytes each)
	for _i in range(3):
		var n_dem := w.get_u32()
		w.seek(w.get_position() + n_dem * 16)
	var _res_good := w.get_32()
	var n_res := w.get_u32()
	w.seek(w.get_position() + n_res * 8)
	var stride := w.get_32()
	var n_ct := w.get_u32()
	var matrix := w.get_partial_data(n_ct)[1] as PackedByteArray
	return {
		"ok": true,
		"stride": stride,
		"matrix": matrix,
		"remaining": sec39.size() - w.get_position(),
	}
