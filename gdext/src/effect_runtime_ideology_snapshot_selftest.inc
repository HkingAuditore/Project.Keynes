bool effect_adapter_ideology_snapshot_self_test(std::string &error) {
    error.clear();
    // Worker-owned ideology transactions (source_type == IDEOLOGY_SOURCE_TYPE)
    // installed by apply_pod_snapshot must not be treated as local
    // split-authority ideology batches: a subsequent worker managed_replacement
    // generation bump must not trigger
    // effect_pod_snapshot_ideology_transaction_id_collision, and ACKED
    // compaction on the worker must not resurrect the transaction.
    EffectRuntime adapter;
    Dictionary cfg;
    cfg["protocol_version"] = EffectRuntime::PROTOCOL_VERSION;
    PackedStringArray effect_keys;
    effect_keys.push_back("f7.ideo");
    cfg["effect_keys"] = effect_keys;
    PackedInt32Array one_i32;
    one_i32.push_back(1);
    PackedInt32Array zero_i32;
    zero_i32.push_back(0);
    PackedByteArray one_u8;
    one_u8.push_back(1);
    PackedStringArray empty_str;
    empty_str.push_back("");
    PackedInt32Array offsets;
    offsets.push_back(0);
    offsets.push_back(0);
    cfg["versions"] = one_i32;
    cfg["cadence_days"] = one_i32;
    cfg["max_work"] = one_i32;
    cfg["enabled"] = one_u8;
    cfg["behavior_keys"] = effect_keys;
    cfg["source_kinds"] = zero_i32;
    cfg["target_domains"] = zero_i32;
    cfg["operations"] = zero_i32;
    cfg["lifecycles"] = zero_i32;
    PackedInt32Array neg_one_i32;
    neg_one_i32.push_back(-1);
    cfg["duration_days"] = neg_one_i32;
    cfg["stack_policies"] = zero_i32;
    cfg["stack_keys"] = effect_keys;
    cfg["max_stacks"] = one_i32;
    cfg["priorities"] = zero_i32;
    cfg["target_selector_kinds"] = zero_i32;
    cfg["target_selector_ids"] = empty_str;
    cfg["managed_flags"] = one_u8;
    cfg["condition_offsets"] = offsets;
    cfg["instruction_offsets"] = offsets;
    cfg["command_offsets"] = offsets;
    const Dictionary cfg_result = adapter.configure(cfg);
    if (!bool(cfg_result.get("ok", false))) {
        error = "effect_adapter_ideo_configure_failed";
        return false;
    }
    auto make_ideo_snap = [](uint64_t gen, uint64_t content_ver, int64_t day,
                             uint32_t inst_gen, bool with_tx) {
        RuntimeEffectPodSnapshot snap;
        snap.abi_version = RUNTIME_EFFECT_POD_ABI_VERSION;
        snap.generation = gen;
        snap.content_version = content_ver;
        snap.committed_day = day;
        RuntimeEffectPodInstance inst;
        inst.instance_id = 777;
        inst.generation = inst_gen;
        inst.program_id = 0;
        inst.source_type = EffectRuntime::IDEOLOGY_SOURCE_TYPE;
        inst.source_id = 1;
        inst.source_handle = 1;
        inst.target_handle = 1;
        inst.target_generation = 1;
        inst.active = 1;
        snap.instances.push_back(inst);
        if (with_tx) {
            RuntimeEffectPodCommand cmd;
            cmd.action = decltype(cmd.action)::MODIFIER_COMMAND;
            cmd.domain = 0;
            cmd.opcode = 1;
            cmd.source_instance_id = 777;
            cmd.source_generation = inst_gen;
            cmd.target_handle = 1;
            cmd.target_generation = 1;
            cmd.value = 65536;
            cmd.stacks = 1;
            cmd.effective_day = day;
            snap.command_arena.push_back(cmd);
            RuntimeEffectPodTransaction tx;
            tx.transaction_id = 1;
            tx.source_instance_id = 777;
            tx.source_generation = inst_gen;
            tx.effective_day = day;
            tx.command_begin = 0;
            tx.command_count = 1;
            tx.required_ack_mask = 1;
            tx.status = decltype(tx.status)::COMMITTED;
            tx.fire_sequence = 1;
            tx.transition_stack_count = 1;
            snap.transactions.push_back(tx);
        }
        return snap;
    };
    if (!adapter.apply_pod_snapshot(make_ideo_snap(1, 1, 1, 1, true), error))
        return false;
    // Worker managed_replacement bumps generation 1 -> 2 on the same tx id.
    if (!adapter.apply_pod_snapshot(make_ideo_snap(2, 2, 2, 2, true), error))
        return false;
    // Worker compacts the ACKED transaction; adapter must not resurrect it.
    if (!adapter.apply_pod_snapshot(make_ideo_snap(3, 3, 3, 2, false), error))
        return false;
    const Dictionary rep = adapter.report();
    if (int64_t(rep.get("transactions", -1)) != 0) {
        error = "effect_adapter_ideo_resurrected_compacted_tx";
        return false;
    }
    return true;
}
