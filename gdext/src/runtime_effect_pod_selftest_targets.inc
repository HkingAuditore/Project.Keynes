bool RuntimeEffectPodAuthority::cell_target_self_test(std::string &error) {
    const auto fail = [&error](const char *reason) {
        error = reason;
        return false;
    };
    RuntimeEffectPodCatalog catalog;
    catalog.metric_key_hashes = {hash_text("metric")};
    // Definition 0 addresses a settlement cell, definition 1 a family. They
    // differ in nothing but target_domain, so a guard that ignores that field
    // fails one of the cases below instead of passing both.
    for (int32_t program = 0; program < 2; ++program) {
        RuntimeEffectPodDefinition definition;
        definition.key_hash = hash_text(program == 0 ? "cell.program"
                                                     : "family.program");
        definition.cadence_days = 1;
        definition.max_work = 8;
        definition.instruction_begin = 0;
        definition.instruction_count = 2;
        definition.command_begin = 0;
        definition.command_count = 1;
        definition.target_domain = program == 0 ? 2 : 0;
        catalog.definitions.push_back(definition);
    }
    RuntimeEffectPodCommandDefinition command_definition;
    command_definition.action = RuntimeEffectPodAction::MODIFIER_COMMAND;
    command_definition.domain = 0;
    command_definition.opcode = 1;
    command_definition.target_resolver = RuntimeEffectPodTargetResolver::INSTANCE;
    command_definition.value_mode = RuntimeEffectPodValueMode::CONSTANT;
    command_definition.value = Q16_ONE;
    command_definition.command_key_hash = hash_text("cell.modifier");
    catalog.commands.push_back(command_definition);
    RuntimeEffectPodInstruction constant;
    constant.op = RuntimeEffectPodInstructionOp::CONST;
    constant.value = Q16_ONE;
    catalog.instructions.push_back(constant);
    RuntimeEffectPodInstruction emit;
    emit.op = RuntimeEffectPodInstructionOp::EMIT_COMMAND;
    emit.arg0 = 0;
    catalog.instructions.push_back(emit);

    const auto install = [&error](RuntimeEffectPodAuthority &authority,
                                  int32_t program, uint64_t target_handle,
                                  int64_t instance_id,
                                  uint32_t target_generation = 1) {
        RuntimeEffectPodInstanceInput input;
        input.instance_id = instance_id;
        input.generation = 1;
        input.program_id = program;
        input.source_handle = 11;
        input.target_handle = target_handle;
        input.target_generation = target_generation;
        input.next_due_day = 0;
        return authority.upsert_instance(input, error);
    };

    // Cell 0: the case the main thread has always supported and the pod used to
    // read as "unset". Covers validation, command compilation and the EFP1 round
    // trip, because all three carried their own handle != 0 check.
    {
        RuntimeEffectPodAuthority authority;
        if (!authority.configure(catalog, error)) return false;
        if (!install(authority, 0, 0, 1))
            return fail("effect_cell_target_zero_instance_rejected");
        RuntimeEffectPodPlan plan;
        if (!authority.plan_day(0, 1, plan, error) || plan.intents.empty())
            return fail("effect_cell_target_zero_plan_failed");
        if (plan.intents.front().target_handle != 0 ||
            plan.intents.front().target_generation != 1)
            return fail("effect_cell_target_zero_handle_changed");
        if (!authority.commit_day(plan, error)) return false;
        std::vector<uint8_t> bytes;
        authority.serialize(bytes);
        RuntimeEffectPodAuthority restored;
        if (!restored.configure(catalog, error) ||
            !restored.restore(bytes.data(), bytes.size(), error))
            return fail("effect_cell_target_zero_restore_failed");
        if (restored.snapshot().instances.empty() ||
            restored.snapshot().instances.front().target_handle != 0)
            return fail("effect_cell_target_zero_restore_changed");
    }

    // A non-cell program still reads handle 0 as "unset".
    {
        RuntimeEffectPodAuthority authority;
        if (!authority.configure(catalog, error)) return false;
        if (install(authority, 1, 0, 2))
            return fail("effect_family_target_zero_accepted");
        if (error != "effect_pod_instance_invalid") return false;
    }

    // family.modifier.* puts the cell in target_generation, and EffectRuntime's
    // FAMILY adapter hands that field to the Modifier as the GROUP handle, where
    // ModifierRuntime accepts 0 for ECONOMY. So generation 0 is a real cell-0
    // target on this path -- and compile_command copies it straight through.
    {
        RuntimeEffectPodAuthority authority;
        if (!authority.configure(catalog, error)) return false;
        if (!install(authority, 1, 11, 5, 0))
            return fail("effect_family_target_generation_zero_rejected");
        RuntimeEffectPodPlan plan;
        if (!authority.plan_day(0, 1, plan, error) || plan.intents.empty())
            return fail("effect_family_target_generation_zero_plan_failed");
        if (plan.intents.front().target_generation != 0 ||
            plan.intents.front().target_handle != 11)
            return fail("effect_family_target_generation_zero_changed");
        if (!authority.commit_day(plan, error)) return false;
        std::vector<uint8_t> bytes;
        authority.serialize(bytes);
        RuntimeEffectPodAuthority restored;
        if (!restored.configure(catalog, error) ||
            !restored.restore(bytes.data(), bytes.size(), error))
            return fail("effect_family_target_generation_zero_restore_failed");
    }

    // The two exemptions are per field, not "any zero goes": a cell-domain
    // program still needs a real generation, and a family program still needs a
    // real handle.
    {
        RuntimeEffectPodAuthority authority;
        if (!authority.configure(catalog, error)) return false;
        if (install(authority, 0, 5, 6, 0))
            return fail("effect_cell_target_generation_zero_accepted");
        if (error != "effect_pod_instance_invalid") return false;
    }

    // A real cell index still works: the exemption is about which domain, not
    // about "zero is always fine".
    {
        RuntimeEffectPodAuthority authority;
        if (!authority.configure(catalog, error)) return false;
        if (!install(authority, 0, 5, 3))
            return fail("effect_cell_target_nonzero_rejected");
        RuntimeEffectPodPlan plan;
        if (!authority.plan_day(0, 1, plan, error) || plan.intents.empty() ||
            plan.intents.front().target_handle != 5)
            return fail("effect_cell_target_nonzero_plan_failed");
    }

    // STATIC 0 on a cell program is still unset -- neither STATIC nor SOURCE
    // carries a cell index, so the exemption must not leak to them. It is
    // already refused at catalog level, which this pins so the guarantee cannot
    // quietly move into (or out of) compile_command later.
    {
        RuntimeEffectPodCatalog static_catalog = catalog;
        static_catalog.commands[0].target_resolver =
            RuntimeEffectPodTargetResolver::STATIC;
        static_catalog.commands[0].static_target = 0;
        RuntimeEffectPodAuthority authority;
        if (authority.configure(static_catalog, error))
            return fail("effect_cell_target_static_zero_catalog_accepted");
        if (error != "effect_pod_command_invalid") return false;
    }
    return true;
}

bool RuntimeEffectPodAuthority::latch_self_test(std::string &error) {
    const auto fail = [&error](const char *reason) {
        error = reason;
        return false;
    };
    // NOT(STATE_GTE(LATCHED, Q16_ONE)): "last time did NOT pass".
    // Day 0 latched=0 -> not(false)=true  -> pass, latch 1
    // Day 1 latched=1 -> not(true) =false -> fail, latch 0
    // Day 2 latched=0 -> not(false)=true  -> pass, latch 1
    // Alternating is the point: a one-shot assertion cannot tell "the latch was
    // written" from "the condition happened to be true".
    RuntimeEffectPodCatalog catalog;
    catalog.metric_key_hashes = {};
    RuntimeEffectPodDefinition definition;
    definition.key_hash = hash_text("latch.program");
    definition.cadence_days = 1;
    definition.max_work = 8;
    definition.condition_begin = 0;
    definition.condition_count = 2;
    // No instructions and no commands, deliberately. A firing instance would
    // otherwise open a transaction, and a transaction that is not acked parks
    // the instance on `pending_transaction_id` -- day 1 would then emit nothing
    // for a reason that has nothing to do with the latch, and the fixture would
    // pass while proving the opposite of what it claims. A commandless program
    // still records pass/fail: see the fire_sequence assertions below.
    definition.instruction_begin = 0;
    definition.instruction_count = 0;
    definition.command_begin = 0;
    definition.command_count = 0;
    catalog.definitions.push_back(definition);

    RuntimeEffectPodCondition read_latch;
    read_latch.op = RuntimeEffectPodConditionOp::STATE_GTE;
    read_latch.arg0 = 5;  // STATE_LATCHED
    read_latch.value = Q16_ONE;
    catalog.conditions.push_back(read_latch);
    RuntimeEffectPodCondition negate;
    negate.op = RuntimeEffectPodConditionOp::BOOL_NOT;
    catalog.conditions.push_back(negate);

    RuntimeEffectPodAuthority authority;
    if (!authority.configure(catalog, error)) return false;
    RuntimeEffectPodInstanceInput input;
    input.instance_id = 7;
    input.generation = 1;
    input.program_id = 0;
    input.source_handle = 3;
    input.target_handle = 4;
    input.target_generation = 1;
    input.next_due_day = 0;
    if (!authority.upsert_instance(input, error))
        return fail("effect_latch_instance_rejected");

    // day 0: latched 0 -> NOT(false) = pass. latching 1.  fire_sequence 0 -> 1
    // day 1: latched 1 -> NOT(true)  = fail. latching 0.  fire_sequence stays 1
    // day 2: latched 0 -> NOT(false) = pass. latching 1.  fire_sequence 1 -> 2
    //
    // Both columns matter, and they catch different bugs:
    //   * write-back missing  -> latched stays 0, so every day passes and
    //     fire_sequence climbs 1/2/3. Caught by the latched column.
    //   * read path missing   -> STATE_GTE(LATCHED) answers 0 forever, so
    //     again every day passes. Caught by day 1 of either column.
    const uint8_t expected_latched[3] = {1, 0, 1};
    const uint64_t expected_fire_sequence[3] = {1, 1, 2};
    for (int64_t day = 0; day < 3; ++day) {
        RuntimeEffectPodPlan plan;
        // A fresh input_generation per day: the authority rejects a repeat plan
        // for the same generation, and this fixture is about the latch, not
        // about idempotent replanning. Sequential days also require committing,
        // since plan_day refuses to skip ahead of `committed_day`.
        if (!authority.plan_day(day, static_cast<uint64_t>(day + 1u), plan,
                                error))
            return fail("effect_latch_plan_failed");
        if (plan.next_snapshot.instances.empty())
            return fail("effect_latch_instance_missing_from_snapshot");
        const RuntimeEffectPodInstance &after = plan.next_snapshot.instances.front();
        if (after.latched != expected_latched[day] ||
                after.fire_sequence != expected_fire_sequence[day]) {
            error = std::string("effect_latch_oscillation_broken day=") +
                std::to_string(day) + " latched=" +
                std::to_string(after.latched) + " expected=" +
                std::to_string(expected_latched[day]) + " fire_sequence=" +
                std::to_string(after.fire_sequence) + " expected=" +
                std::to_string(expected_fire_sequence[day]);
            return false;
        }
        if (!authority.commit_day(plan, error))
            return fail("effect_latch_commit_failed");
    }
    return true;
}

bool RuntimeEffectPodAuthority::slot_reclamation_self_test(std::string &error) {
    const auto fail = [&error](const char *reason) {
        error = reason;
        return false;
    };
    RuntimeEffectPodCatalog reclaim_catalog;
    reclaim_catalog.max_instances = 2;
    reclaim_catalog.metric_key_hashes = {hash_text("reclaim_metric")};
    RuntimeEffectPodDefinition reclaim_def;
    reclaim_def.key_hash = hash_text("reclaim_fixture");
    reclaim_def.cadence_days = 10;
    reclaim_def.max_work = 16;
    reclaim_def.managed = 1;
    reclaim_catalog.definitions.push_back(reclaim_def);
    RuntimeEffectPodAuthority reclaim_auth;
    if (!reclaim_auth.configure(reclaim_catalog, error)) {
        return fail("effect_reclaim_configure_failed");
    }
    auto make_reclaim_input = [](int64_t id, int64_t due_day) {
        RuntimeEffectPodInstanceInput in;
        in.instance_id = id;
        in.generation = 1;
        in.program_id = 0;
        in.source_handle = 1;
        in.target_handle = 1;
        in.target_generation = 1;
        in.next_due_day = due_day;
        in.active = true;
        return in;
    };
    if (!reclaim_auth.upsert_instance(make_reclaim_input(101, 5), error) ||
        !reclaim_auth.upsert_instance(make_reclaim_input(102, 5), error)) {
        return fail("effect_reclaim_fill_failed");
    }
    if (!reclaim_auth.set_metric(101, 1, 0, 11, 777, error) ||
        !reclaim_auth.set_metric(102, 1, 0, 12, 888, error)) {
        return fail("effect_reclaim_metric_failed");
    }
    // A production checkpoint at the old ceiling must continue past it.
    {
        auto old_catalog = reclaim_catalog;
        old_catalog.max_instances = 4096;
        old_catalog.metric_key_hashes.clear();
        for (uint64_t key = 1; key <= 128; ++key)
            old_catalog.metric_key_hashes.push_back(key);
        RuntimeEffectPodAuthority old;
        if (!old.configure(old_catalog, error)) return false;
        {
            RuntimeEffectPodAuthority::MutationBatchGuard guard(old);
            for (int id = 1; id <= 4096; ++id)
                if (!old.upsert_instance(make_reclaim_input(id, 5), error)) return false;
        }
        std::vector<uint8_t> bytes;
        old.serialize(bytes);
        auto expanded = old_catalog;
        expanded.max_instances = 16384;
        RuntimeEffectPodAuthority upgraded;
        if (!upgraded.configure(expanded, error) ||
            !upgraded.restore(bytes.data(), bytes.size(), error))
            return fail("effect_capacity_upgrade_restore_failed");
        {
            RuntimeEffectPodAuthority::MutationBatchGuard guard(upgraded);
            for (int id = 4097; id <= 8193; ++id)
                if (!upgraded.upsert_instance(make_reclaim_input(id, 5), error)) return false;
        }
        upgraded.serialize(bytes);
        RuntimeEffectPodAuthority cold;
        if (!cold.configure(expanded, error) ||
            !cold.restore(bytes.data(), bytes.size(), error) ||
            cold.snapshot().instances.size() != 8193 ||
            cold.snapshot().deterministic_state_hash != upgraded.snapshot().deterministic_state_hash)
            return fail("effect_expanded_metric_roundtrip_failed");
    }
    // Capacity gate must refuse when all slots are live.
    std::string cap_error;
    if (reclaim_auth.upsert_instance(make_reclaim_input(103, 5), cap_error) ||
        cap_error != "effect_pod_instance_capacity_exhausted") {
        return fail("effect_reclaim_live_capacity_not_refused");
    }
    // Retire id=101 and advance a day so it becomes a fully dead tombstone.
    if (!reclaim_auth.remove_instance(101, 1, error)) {
        return fail("effect_reclaim_remove_failed");
    }
    RuntimeEffectPodPlan reclaim_plan;
    if (!reclaim_auth.plan_day(0, 1, reclaim_plan, error) ||
        !reclaim_auth.commit_day(reclaim_plan, error)) {
        return fail("effect_reclaim_plan_failed");
    }
    // Serialize/restore parity across slot reclamation.
    std::vector<uint8_t> reclaim_bytes;
    reclaim_auth.serialize(reclaim_bytes);
    RuntimeEffectPodAuthority reclaim_restored;
    if (!reclaim_restored.configure(reclaim_catalog, error) ||
        !reclaim_restored.restore(reclaim_bytes.data(), reclaim_bytes.size(), error)) {
        return fail("effect_reclaim_restore_failed");
    }
    if (!reclaim_auth.upsert_instance(make_reclaim_input(103, 5), error) ||
        !reclaim_restored.upsert_instance(make_reclaim_input(103, 5), error)) {
        return fail("effect_reclaim_reuse_failed");
    }
    const auto &snap_after = reclaim_auth.snapshot();
    if (snap_after.instances.size() != 2u ||
        snap_after.instances[0].instance_id != 103 ||
        snap_after.instances[0].input_revision != 0 ||
        snap_after.instances[1].instance_id != 102 ||
        snap_after.metric_values.size() != 2u ||
        snap_after.metric_values[0] != 0 ||
        snap_after.metric_revisions[0] != 0 ||
        snap_after.metric_values[1] != 888 ||
        snap_after.deterministic_state_hash !=
            reclaim_restored.snapshot().deterministic_state_hash) {
        return fail("effect_reclaim_state_or_hash_mismatch");
    }
    // Same-batch never-applied retirement at capacity must also be reclaimable.
    if (!reclaim_auth.remove_instance(103, 1, error) ||
        !reclaim_auth.upsert_instance(make_reclaim_input(104, 5), error)) {
        return fail("effect_reclaim_same_batch_failed");
    }
    if (reclaim_auth.snapshot().instances.size() != 2u ||
        reclaim_auth.snapshot().instances[0].instance_id != 104) {
        return fail("effect_reclaim_same_batch_slot_mismatch");
    }

    // Never reclaim a tombstone slot while a retained transaction (REJECTED or
    // uncompacted ACKED) still references its instance_id; otherwise
    // EffectRuntime::apply_pod_snapshot fails with
    // effect_pod_snapshot_transaction_source_missing.
    RuntimeEffectPodCatalog tx_reclaim_catalog;
    tx_reclaim_catalog.max_instances = 2;
    tx_reclaim_catalog.metric_key_hashes = {hash_text("tx_reclaim_metric")};
    RuntimeEffectPodDefinition event_def;
    event_def.key_hash = hash_text("tx_reclaim_event");
    event_def.cadence_days = 1;
    event_def.max_work = 16;
    event_def.managed = 1;
    event_def.lifecycle = RuntimeEffectPodLifecycle::EVENT;
    event_def.instruction_begin = 0;
    event_def.instruction_count = 2;
    event_def.command_begin = 0;
    event_def.command_count = 1;
    tx_reclaim_catalog.definitions.push_back(event_def);
    RuntimeEffectPodCommandDefinition event_cmd;
    event_cmd.action = RuntimeEffectPodAction::MODIFIER_COMMAND;
    event_cmd.domain = 0;
    event_cmd.opcode = 1;
    event_cmd.target_resolver = RuntimeEffectPodTargetResolver::INSTANCE;
    event_cmd.value_mode = RuntimeEffectPodValueMode::STACK_TOP;
    event_cmd.duration_days = -1;
    event_cmd.stacks = 1;
    event_cmd.command_key_hash = hash_text("tx_reclaim_cmd");
    tx_reclaim_catalog.commands.push_back(event_cmd);
    RuntimeEffectPodInstruction push_one;
    push_one.op = static_cast<RuntimeEffectPodInstructionOp>(1); // CONST
    push_one.value = 65536;
    tx_reclaim_catalog.instructions.push_back(push_one);
    RuntimeEffectPodInstruction emit_zero;
    emit_zero.op = RuntimeEffectPodInstructionOp::EMIT_COMMAND;
    emit_zero.arg0 = 0;
    tx_reclaim_catalog.instructions.push_back(emit_zero);

    // Replacing a one-shot event must not leave a command for the old
    // generation in the next checkpoint. Same-generation ENSURE must keep it.
    {
        RuntimeEffectPodAuthority events, reloaded;
        RuntimeEffectPodPlan fire;
        auto source = make_reclaim_input(206, 0);
        if (!events.configure(tx_reclaim_catalog, error) ||
            !events.upsert_instance(source, error) || !events.plan_day(0, 1, fire, error) ||
            !events.commit_day(fire, error) || !events.upsert_instance(source, error) ||
            events.snapshot().transactions.size() != 1)
            return fail("event_same_generation_lost_pending_command");
        source.generation = 2;
        if (!events.upsert_instance(source, error) || !events.snapshot().transactions.empty())
            return fail("event_replacement_left_stale_command");
        std::vector<uint8_t> bytes;
        events.serialize(bytes);
        if (!reloaded.configure(tx_reclaim_catalog, error) ||
            !reloaded.restore(bytes.data(), bytes.size(), error) ||
            !reloaded.snapshot().transactions.empty())
            return fail("event_replacement_restore_failed");
    }

    // Subcase A: REJECTED transaction retains a reference to a retired EVENT
    // instance; reclaiming its slot must be refused.
    RuntimeEffectPodAuthority rejected_auth;
    if (!rejected_auth.configure(tx_reclaim_catalog, error) ||
        !rejected_auth.upsert_instance(make_reclaim_input(201, 0), error) ||
        !rejected_auth.upsert_instance(make_reclaim_input(202, 5), error)) {
        return fail("effect_reclaim_rejected_setup_failed");
    }
    RuntimeEffectPodPlan rej_plan;
    if (!rejected_auth.plan_day(0, 1, rej_plan, error) ||
        !rejected_auth.commit_day(rej_plan, error) ||
        rej_plan.intents.empty()) {
        return fail("effect_reclaim_rejected_fire_failed");
    }
    RuntimeDomainAck rej_ack;
    rej_ack.request_id = rej_plan.intents.front().request_id;
    rej_ack.transaction_id = rej_plan.intents.front().request_id;
    rej_ack.target_handle = rej_plan.intents.front().target_handle;
    rej_ack.target_generation = rej_plan.intents.front().target_generation;
    rej_ack.domain = rej_plan.intents.front().target_domain;
    rej_ack.code = RuntimeDomainAckCode::REJECTED;
    rej_ack.effective_day = rej_plan.intents.front().effective_day;
    rej_ack.producer_id = rej_plan.intents.front().producer_id;
    rej_ack.sequence = rej_plan.intents.front().sequence;
    if (!rejected_auth.apply_ack(rej_ack, error)) {
        return fail("effect_reclaim_rejected_ack_failed");
    }
    // Day 1 retires the fired EVENT instance (active=0, retire_requested=0,
    // pending_transaction_id=0, effect_applied=0) while keeping the REJECTED tx.
    RuntimeEffectPodPlan rej_plan_day1;
    if (!rejected_auth.plan_day(1, 2, rej_plan_day1, error) ||
        !rejected_auth.commit_day(rej_plan_day1, error)) {
        return fail("effect_reclaim_rejected_retire_failed");
    }
    std::string rej_cap_error;
    if (rejected_auth.upsert_instance(make_reclaim_input(203, 5), rej_cap_error) ||
        rej_cap_error != "effect_pod_instance_capacity_exhausted") {
        return fail("effect_reclaim_allowed_while_rejected_tx_referenced");
    }

    // Subcase B: uncompacted ACKED transaction before next commit_day must
    // block reclamation, and once commit_day compacts it, reclamation succeeds.
    RuntimeEffectPodAuthority acked_auth;
    if (!acked_auth.configure(tx_reclaim_catalog, error) ||
        !acked_auth.upsert_instance(make_reclaim_input(204, 0), error) ||
        !acked_auth.upsert_instance(make_reclaim_input(205, 5), error)) {
        return fail("effect_reclaim_acked_setup_failed");
    }
    RuntimeEffectPodPlan ack_plan;
    if (!acked_auth.plan_day(0, 1, ack_plan, error) ||
        !acked_auth.commit_day(ack_plan, error) ||
        ack_plan.intents.empty()) {
        return fail("effect_reclaim_acked_fire_failed");
    }
    RuntimeDomainAck ok_ack;
    ok_ack.request_id = ack_plan.intents.front().request_id;
    ok_ack.transaction_id = ack_plan.intents.front().request_id;
    ok_ack.target_handle = ack_plan.intents.front().target_handle;
    ok_ack.target_generation = ack_plan.intents.front().target_generation;
    ok_ack.domain = ack_plan.intents.front().target_domain;
    ok_ack.code = RuntimeDomainAckCode::OK;
    ok_ack.effective_day = ack_plan.intents.front().effective_day;
    ok_ack.producer_id = ack_plan.intents.front().producer_id;
    ok_ack.sequence = ack_plan.intents.front().sequence;
    if (!acked_auth.apply_ack(ok_ack, error)) {
        return fail("effect_reclaim_acked_apply_failed");
    }
    std::string ack_cap_error;
    if (acked_auth.upsert_instance(make_reclaim_input(206, 5), ack_cap_error) ||
        ack_cap_error != "effect_pod_instance_capacity_exhausted") {
        return fail("effect_reclaim_allowed_before_acked_tx_compacted");
    }
    RuntimeEffectPodPlan ack_plan_day1;
    if (!acked_auth.plan_day(1, 2, ack_plan_day1, error) ||
        !acked_auth.commit_day(ack_plan_day1, error)) {
        return fail("effect_reclaim_acked_compact_failed");
    }
    if (!acked_auth.upsert_instance(make_reclaim_input(206, 5), error) ||
        acked_auth.snapshot().instances[0].instance_id != 206) {
        return fail("effect_reclaim_after_acked_compact_failed");
    }
    return true;
}
