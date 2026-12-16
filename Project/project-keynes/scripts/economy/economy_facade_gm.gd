extends RefCounted

## Worker-safe GM economy command builder and ingress wrapper.

const OPCODE_GM_TREASURY_CASH := 42
const OPCODE_GM_TREASURY_GOOD := 43
const OPCODE_GM_MARKET_STOCK := 44
const OPCODE_GM_SET_CELL_POPULATION := 45
const OPCODE_GM_ADJUST_BUILDING := 46

const MODE_DELTA := 0
const MODE_SET := 1

const POP_MODE_SET_TIER := 0
const POP_MODE_SET_POPULATION := 1
const POP_MODE_ADD_DELTA := 2


static func pack_batch(commands: Array[Dictionary]) -> Dictionary:
	var batch := {
		"opcodes": PackedInt32Array(),
		"effective_days": PackedInt64Array(),
		"sequences": PackedInt64Array(),
		"target_handles": PackedInt64Array(),
		"i32_0": PackedInt32Array(),
		"i32_1": PackedInt32Array(),
		"i64_0": PackedInt64Array(),
		"i64_1": PackedInt64Array(),
	}
	for command in commands:
		batch.opcodes.append(int(command.get("opcode", 0)))
		batch.effective_days.append(int(command.get("effective_day", 0)))
		batch.sequences.append(int(command.get("sequence", 0)))
		batch.target_handles.append(int(command.get("target_handle", 0)))
		batch.i32_0.append(int(command.get("i32_0", 0)))
		batch.i32_1.append(int(command.get("i32_1", 0)))
		batch.i64_0.append(int(command.get("i64_0", 0)))
		batch.i64_1.append(int(command.get("i64_1", 0)))
	return batch


static func queue_gm_commands(host, commands: Array[Dictionary]) -> Dictionary:
	if not host._configured:
		return {"ok": false, "reason": "economy facade is not configured"}
	if commands.is_empty():
		return {"ok": false, "reason": "gm_command_batch_empty"}
	var batch := pack_batch(commands)
	if host._world_ext != null and host._world_ext.has_method("queue_gm_economy_commands"):
		return host._world_ext.queue_gm_economy_commands(batch)
	return host._world_ext.submit_economy_commands(batch)


static func _parse_delta_set_mode(mode: String) -> int:
	if mode == "delta":
		return MODE_DELTA
	if mode == "set":
		return MODE_SET
	return -1


static func gm_treasury_cash(host, country_handle: int, amount_scaled: int,
		mode: String, effective_day: int, sequence: int) -> Dictionary:
	var mode_id := _parse_delta_set_mode(mode)
	if country_handle == 0 or mode_id < 0 or (mode_id == MODE_SET and amount_scaled < 0):
		return {"ok": false, "reason": "gm_treasury_cash_args_invalid"}
	var batch: Array[Dictionary] = [{
		"opcode": OPCODE_GM_TREASURY_CASH,
		"effective_day": effective_day,
		"sequence": sequence,
		"target_handle": country_handle,
		"i32_0": mode_id,
		"i32_1": 0,
		"i64_0": amount_scaled,
		"i64_1": 0,
	}]
	return queue_gm_commands(host, batch)


static func gm_treasury_good(host, country_handle: int, good_id: StringName,
		quantity_scaled: int, mode: String, effective_day: int, sequence: int) -> Dictionary:
	var mode_id := _parse_delta_set_mode(mode)
	if country_handle == 0 or mode_id < 0 or (mode_id == MODE_SET and quantity_scaled < 0):
		return {"ok": false, "reason": "gm_treasury_good_args_invalid"}
	var goods: PackedStringArray = host._catalog.get("good_ids", PackedStringArray())
	var good_idx := goods.find(String(good_id))
	if good_idx < 0:
		return {"ok": false, "reason": "unknown good id: %s" % String(good_id)}
	var batch: Array[Dictionary] = [{
		"opcode": OPCODE_GM_TREASURY_GOOD,
		"effective_day": effective_day,
		"sequence": sequence,
		"target_handle": country_handle,
		"i32_0": mode_id,
		"i32_1": good_idx,
		"i64_0": quantity_scaled,
		"i64_1": 0,
	}]
	return queue_gm_commands(host, batch)


static func gm_treasury_goods_batch(host, country_handle: int, items: Array[Dictionary],
		effective_day: int, sequence_start: int) -> Dictionary:
	if country_handle == 0 or items.is_empty():
		return {"ok": false, "reason": "gm_treasury_good_batch_invalid"}
	var goods: PackedStringArray = host._catalog.get("good_ids", PackedStringArray())
	var batch: Array[Dictionary] = []
	var seq := sequence_start
	for item in items:
		var good_id := String(item.get("good_id", ""))
		var good_idx := goods.find(good_id)
		var qty := int(item.get("quantity_scaled", 0))
		var mode_id := _parse_delta_set_mode(String(item.get("mode", "delta")))
		if good_idx < 0 or mode_id < 0 or (mode_id == MODE_SET and qty < 0):
			return {"ok": false, "reason": "gm_treasury_good_args_invalid"}
		if mode_id == MODE_DELTA and qty == 0:
			continue
		batch.append({
			"opcode": OPCODE_GM_TREASURY_GOOD,
			"effective_day": effective_day,
			"sequence": seq,
			"target_handle": country_handle,
			"i32_0": mode_id,
			"i32_1": good_idx,
			"i64_0": qty,
			"i64_1": 0,
		})
		seq += 1
	if batch.is_empty():
		return {"ok": true, "effective_day": effective_day, "accepted": 0}
	return queue_gm_commands(host, batch)


static func gm_market_stock(host, cell_idx: int, good_id: StringName,
		quantity_scaled: int, mode: String, effective_day: int, sequence: int) -> Dictionary:
	var mode_id := _parse_delta_set_mode(mode)
	if cell_idx < 0 or mode_id < 0 or (mode_id == MODE_SET and quantity_scaled < 0):
		return {"ok": false, "reason": "gm_market_stock_args_invalid"}
	var goods: PackedStringArray = host._catalog.get("good_ids", PackedStringArray())
	var good_idx := goods.find(String(good_id))
	if good_idx < 0:
		return {"ok": false, "reason": "unknown good id: %s" % String(good_id)}
	var batch: Array[Dictionary] = [{
		"opcode": OPCODE_GM_MARKET_STOCK,
		"effective_day": effective_day,
		"sequence": sequence,
		"target_handle": 0,
		"i32_0": cell_idx,
		"i32_1": good_idx,
		"i64_0": quantity_scaled,
		"i64_1": mode_id,
	}]
	return queue_gm_commands(host, batch)


static func gm_set_settlement_tier(host, cell_idx: int, tier: int,
		effective_day: int, sequence: int) -> Dictionary:
	if cell_idx < 0 or tier < 0:
		return {"ok": false, "reason": "gm_settlement_tier_args_invalid"}
	var batch: Array[Dictionary] = [{
		"opcode": OPCODE_GM_SET_CELL_POPULATION,
		"effective_day": effective_day,
		"sequence": sequence,
		"target_handle": 0,
		"i32_0": cell_idx,
		"i32_1": POP_MODE_SET_TIER,
		"i64_0": tier,
		"i64_1": 0,
	}]
	return queue_gm_commands(host, batch)


static func gm_set_cell_population(host, cell_idx: int, amount: int, mode: String,
		effective_day: int, sequence: int) -> Dictionary:
	var pop_mode := POP_MODE_SET_POPULATION if mode == "set" \
		else (POP_MODE_ADD_DELTA if mode == "delta" else -1)
	if cell_idx < 0 or pop_mode < 0 or (pop_mode == POP_MODE_SET_POPULATION and amount < 0):
		return {"ok": false, "reason": "gm_cell_population_args_invalid"}
	var batch: Array[Dictionary] = [{
		"opcode": OPCODE_GM_SET_CELL_POPULATION,
		"effective_day": effective_day,
		"sequence": sequence,
		"target_handle": 0,
		"i32_0": cell_idx,
		"i32_1": pop_mode,
		"i64_0": amount,
		"i64_1": 0,
	}]
	return queue_gm_commands(host, batch)


static func gm_adjust_building(host, cell_idx: int, building_id: StringName,
		count: int, mode: String, effective_day: int, sequence: int) -> Dictionary:
	var mode_id := _parse_delta_set_mode(mode)
	var type_id: int = host.building_type_id(building_id)
	if cell_idx < 0 or type_id < 0 or mode_id < 0 or (mode_id == MODE_SET and count < 0):
		return {"ok": false, "reason": "gm_building_args_invalid"}
	var batch: Array[Dictionary] = [{
		"opcode": OPCODE_GM_ADJUST_BUILDING,
		"effective_day": effective_day,
		"sequence": sequence,
		"target_handle": 0,
		"i32_0": cell_idx,
		"i32_1": type_id,
		"i64_0": count,
		"i64_1": mode_id,
	}]
	return queue_gm_commands(host, batch)
