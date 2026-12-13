extends "res://tests/family/family_synergy_and_multi_effect_test.gd"

# A dormant subscription has no live PKEF instance. Compare a real settlement
# promotion across cold restore, then save again after its generation advanced.
func _run_all() -> void:
	var pack := _single_effect_catalogs("city_founder")
	var mods: Dictionary = ModifierCatalogScript.load_default().compile_native_catalog()
	_expect("modifier catalog compiles", mods.get("ok", false))
	mods.erase("ok")
	# Only the explicit founder: a second automatic family would earn its own reward.
	var world := _setup_world(pack.catalog, pack.effect_ir, mods, 1, 750101, "AUTO", [0], [0],
		14, false, PackedStringArray(), 2, {"family_milestone_populations": PackedInt64Array([1000000])})
	_bootstrap_multi_cell_founder(world, pack.catalog, 1, 0, "gathering_ground", "gathering_ground", 220)
	_step_day(world, 0)
	for day in [1, 2]:
		var saved := _save_economy_chunks(world)
		var before := _subscription(saved.get("chunks", []))
		_expect("day %d has a single subscription at the expected generation" % day,
			before.size() == 29 and before.decode_u32(21) == day)
		if before.is_empty():
			quit(1)
			return
		if day == 1:
			_check_scratch_refusal(pack, mods, saved.chunks)
		var cold := _setup_world(pack.catalog, pack.effect_ir, mods, 1, 750101, "AUTO", [0], [0],
			14, false, PackedStringArray(), 2, {"family_milestone_populations": PackedInt64Array([1000000])})
		var eff: Dictionary = cold.restore_effect_state(world.capture_effect_state())
		var mod: Dictionary = cold.restore_modifier_domain(2, world.capture_modifier_domain(2))
		var econ := _restore_economy_chunks(cold, saved.chunks)
		_expect("day %d restores all owners" % day, eff.get("ok", false) and mod.get("ok", false) and econ.get("ok", false))
		_expect("day %d restore preserves dormant identity" % day,
			_subscription(_save_economy_chunks(cold).get("chunks", [])) == before and cold.get_economy_state_hash() == world.get_economy_state_hash())
		for ext in [world, cold]:
			var handles: PackedInt64Array = ext.get_population_cell_snapshot(0).handles
			var accepted: Dictionary = ext.submit_economy_commands({
				"opcodes": PackedInt32Array([EconomyFacade.Opcode.ADD_POPULATION]),
				"effective_days": PackedInt64Array([day]), "sequences": PackedInt64Array([day]),
				"target_handles": PackedInt64Array([handles[0]]), "i32_0": PackedInt32Array([0]),
				"i32_1": PackedInt32Array([0]), "i64_0": PackedInt64Array([500 if day == 1 else 2500]),
				"i64_1": PackedInt64Array([0])})
			_expect("promotion command accepted", accepted.get("ok", false))
			_step_day(ext, day)
			var after := _subscription(_save_economy_chunks(ext).get("chunks", []))
			_expect("one fire per promotion", after.size() == 29 and after.decode_u32(21) == day + 1)
			var tx: Dictionary = ext.poll_effect_transactions(0, 64)
			_expect("exactly one +70 command from the same subscription",
				tx.get("command_opcodes") == PackedInt32Array([15])
				and tx.get("command_values_q16") == PackedInt64Array([70])
				and tx.get("source_instance_ids") == PackedInt64Array([before.decode_s64(13)])
				and tx.get("source_generations") == PackedInt32Array([day + 1]))
			var receipt := {"transaction_ids": tx.transaction_ids, "ack_masks": tx.required_ack_masks}
			_expect("preflight", ext.preflight_effect_transactions(receipt).get("ok", false))
			_expect("commit", ext.commit_effect_transactions(receipt).get("ok", false))
			_expect("ack", ext.ack_effect_transactions(receipt).get("ok", false))
		_expect("day %d same economy and effect bytes" % day, cold.get_economy_state_hash() == world.get_economy_state_hash()
			and cold.capture_effect_state() == world.capture_effect_state())
	print("family event subscription: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _subscription(chunks: Array) -> PackedByteArray:
	for chunk: PackedByteArray in chunks:
		if chunk.decode_u16(6) == SAVE_SECTION_FAMILY_FOUNDING and chunk.size() >= 82 and chunk.decode_u32(49) == 1:
			var row := chunk.slice(chunk.size() - 29)
			if row[0] == 7:
				return row
	return PackedByteArray()

func _check_scratch_refusal(pack: Dictionary, mods: Dictionary, original: Array) -> void:
	var chunks := original.duplicate(true)
	for i in chunks.size():
		var chunk: PackedByteArray = chunks[i]
		if chunk.decode_u16(6) != 32 or chunk.decode_u32(8) == 0:
			continue
		_expect("resource scratch is never serialized as live", chunk.decode_u32(32) == 0)
		chunk.encode_u32(32, 1)
		chunks[i] = chunk
		var candidate := _setup_world(pack.catalog, pack.effect_ir, mods, 1, 750101, "AUTO", [0], [0],
			14, false, PackedStringArray(), 2, {"family_milestone_populations": PackedInt64Array([1000000])})
		var refused := _restore_economy_chunks(candidate, chunks)
		_expect("reject stale resource scratch stamp", not refused.get("ok", true)
			and refused.get("reason") == "save_resource_stock_record_invalid")
		return
	_expect("fixture contains a resource lane", false)
