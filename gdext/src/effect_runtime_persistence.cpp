#include "effect_runtime.h"
#include "effect_runtime_internal.h"

namespace pk {

using namespace godot;

bool EffectRuntime::pod_snapshot_persistence_self_test(std::string &error) const {
    auto fail = [&](const char *reason) { error = reason; return false; };
    int32_t program = -1;
    for (int32_t i = 0; i < static_cast<int32_t>(_definitions.size()); ++i) {
        const Definition &d = _definitions[i];
        if (!uses_managed_lifecycle(d) && d.behavior_id.empty() && d.command_count > 0) {
            program = i;
            break;
        }
    }
    if (program < 0) return fail("effect_persistence_fixture_program_missing");
    const Definition &d = _definitions[program];
    const CommandDefinition &c = _command_definitions[d.command_begin];
    RuntimeEffectPodSnapshot snapshot;
    snapshot.generation = 1;
    snapshot.committed_day = 12;
    snapshot.metric_values.resize(_metric_count, 0);
    RuntimeEffectPodInstance instance;
    instance.instance_id = 42;
    instance.program_id = program;
    instance.source_handle = 7;
    instance.target_handle = 9;
    instance.target_generation = 1;
    instance.next_due_day = 20;
    instance.input_revision = 7;
    instance.last_evaluated_input_revision = 7;
    instance.fire_sequence = 3;
    instance.last_acked_fire_sequence = 3;
    instance.effect_applied = 1;
    instance.applied_input_revision = 7;
    instance.applied_stack_count = 1;
    snapshot.instances.push_back(instance);
    RuntimeEffectPodCommand command;
    command.action = static_cast<RuntimeEffectPodAction>(c.action);
    command.domain = c.domain;
    command.opcode = c.opcode;
    command.source_instance_id = 42;
    command.source_generation = 1;
    command.source_handle = 7;
    command.target_handle = 9;
    command.target_generation = 1;
    command.value = c.value;
    command.duration_days = c.duration_days;
    command.stacks = c.stacks;
    command.command_definition_id = d.command_begin;
    command.command_key_hash = RuntimeEffectPodAuthority::hash_text(c.command_key.c_str());
    command.definition_key_hash = c.definition_key.empty() ? 0
        : RuntimeEffectPodAuthority::hash_text(c.definition_key.c_str());
    command.effective_day = 12;
    command.idempotency_key = 123;
    command.payload = c.payload;
    snapshot.command_arena.push_back(command);
    RuntimeEffectPodTransaction tx;
    tx.transaction_id = 5;
    tx.source_instance_id = 42;
    tx.source_generation = 1;
    tx.effective_day = 12;
    tx.command_count = 1;
    tx.fire_sequence = 3;
    tx.input_revision = 7;
    tx.required_ack_mask = RuntimeEffectPodAuthority::adapter_ack_bit(command.action);
    tx.received_ack_mask = tx.required_ack_mask;
    tx.status = RuntimeEffectPodTransactionStatus::ACKED;
    tx.plan_hash = RuntimeEffectPodAuthority::calculate_plan_hash(42, 1, 12, 3, snapshot.command_arena);
    snapshot.transactions.push_back(tx);
    EffectRuntime candidate = *this;
    candidate.reset_runtime_state();
    candidate._country_runtime = nullptr;
    if (!candidate.apply_pod_snapshot(snapshot, error)) return false;
    const PackedByteArray canonical = candidate.capture();
    if (!bool(candidate.restore(canonical).get("ok", false)) ||
        candidate.capture() != canonical)
        return fail("effect_pod_snapshot_roundtrip_failed");
    const uint64_t activation = candidate._instances[0].activation_sequence;
    snapshot.generation = 2;
    if (!candidate.apply_pod_snapshot(snapshot, error) ||
        candidate._instances[0].activation_sequence != activation)
        return fail("effect_pod_activation_changed_on_refresh");
    // Economy may begin a claim before the next catalog snapshot is applied.
    // Its transaction and the next catalog fire must both survive the merge.
    constexpr uint64_t country_handle = uint64_t{1} << 32;
    constexpr uint64_t expedition_handle = country_handle | 1u;
    candidate.begin_executor_transaction_namespace();
    int64_t claim_transaction = 0;
    if (!candidate.enqueue_family_colonization_pod(19, 13, 19,
            country_handle, 1, expedition_handle, 1, 20, 0, error,
            &claim_transaction))
        return false;
    snapshot.generation = 3;
    snapshot.transactions[0].transaction_id = 6;
    if (!candidate.apply_pod_snapshot(snapshot, error)) return false;
    if (candidate.transaction_status_pod(claim_transaction) != PLANNED ||
            candidate.transaction_status_pod(6) != ACKED)
        return fail("effect_pod_family_claim_transaction_lost");
    // Reproduce the old bridge's exact omissions, including its original POD hash.
    // Reproduce the old bridge's exact omissions, then prove the SAVE format
    // rejects them: since the v12 bump the version gate refuses anything but
    // the current schema, so the `schema == 11` migration branch is unreachable
    // by construction. Pinning fail-closed is the only assertion that still
    // means something here; the branch itself is dead code and goes away with
    // PKEF 13.
    const PackedByteArray current = candidate.capture();
    PackedByteArray legacy = current;
    const int32_t legacy_schema = 11;
    std::memcpy(legacy.ptrw() + sizeof(uint32_t), &legacy_schema,
        sizeof(int32_t));
    const Dictionary rejected_legacy = candidate.restore(legacy);
    if (bool(rejected_legacy.get("ok", true)))
        return fail("effect_legacy_pod_save_not_rejected");
    if (candidate.capture() != current)
        return fail("effect_legacy_pod_reject_not_atomic");

    // Regression: worker POD snapshots must never drop a main-thread family
    // colonization builtin transaction even when the worker allocates the next
    // sequential catalog transaction ID (previously both counters collided at
    // tx.id == 6 and `apply_pod_snapshot` silently skipped the builtin, leaving
    // the expedition stuck in EXPEDITION_SETTLING forever).
    int64_t colo_tx_id = 0;
    std::string colo_err;
    if (!candidate.enqueue_family_colonization_pod(
            77, 13, 77, (uint64_t{1} << 32) | 1u, 1u,
            (uint64_t{2} << 32) | 3u, 2u, 397, 999ULL, colo_err,
            &colo_tx_id, true, 0) ||
        colo_tx_id < BUILTIN_TRANSACTION_ID_BASE) {
        return fail("effect_pod_colonization_builtin_id_not_disjoint");
    }
    RuntimeEffectPodTransaction tx_next = tx;
    tx_next.transaction_id = 7;
    tx_next.effective_day = 13;
    tx_next.fire_sequence = 4;
    snapshot.transactions.push_back(tx_next);
    snapshot.generation = 4;
    snapshot.committed_day = 13;
    if (!candidate.apply_pod_snapshot(snapshot, error) ||
        !candidate.has_pending_family_colonization_transactions()) {
        return fail("effect_pod_snapshot_dropped_colonization_builtin");
    }
    // A conflicting snapshot must be rejected atomically. The next valid
    // snapshot must preserve the original builtin and its ACK binding.
    const int32_t colo_index = candidate.transaction_index_for_id(colo_tx_id);
    if (colo_index < 0) return fail("effect_pod_colonization_lookup_failed");
    candidate._native_country_request_ids.push_back(101);
    candidate._native_country_ack_bindings.push_back({colo_tx_id, 0, 1, 1u << 7});
    candidate._native_country_bound_transaction_ids.insert(colo_tx_id);
    RuntimeEffectPodTransaction tx_collide = tx;
    tx_collide.transaction_id = colo_tx_id;
    tx_collide.effective_day = 14;
    tx_collide.fire_sequence = 5;
    snapshot.transactions.push_back(tx_collide);
    snapshot.generation = 5;
    snapshot.committed_day = 14;
    const auto before_collision = candidate.capture();
    if (candidate.apply_pod_snapshot(snapshot, error) ||
        error != "effect_pod_snapshot_builtin_transaction_id_collision" ||
        candidate.capture() != before_collision)
        return fail("effect_pod_snapshot_collision_not_atomic");
    error.clear();
    snapshot.transactions.back().transaction_id = 8;
    if (!candidate.apply_pod_snapshot(snapshot, error) ||
        !candidate.has_pending_family_colonization_transactions()) {
        return fail("effect_pod_snapshot_dropped_colliding_colonization");
    }
    int64_t resolved_id = 0;
    const int32_t resolved_status =
        candidate.family_colonization_transaction_status_pod(
            colo_tx_id, 77, 2u, 999ULL, &resolved_id);
    if (resolved_status == 0 || resolved_id != colo_tx_id ||
        candidate._native_country_ack_bindings.size() != 1 ||
        candidate._native_country_ack_bindings[0].transaction_id != resolved_id ||
        candidate._native_country_bound_transaction_ids.count(resolved_id) != 1) {
        return fail("effect_pod_snapshot_colonization_binding_invalid");
    }
    return true;
}

// ── M1 acceptance gate ─────────────────────────────────────────────────────
// The worker Effect POD used to derive state through its own hand-written
// switch ordered 0=level(raw) 1=fire(raw) 2=stack 3=input_revision, while this
// runtime answers 0=level*Q16 1=fire*Q16 2=input_revision(raw) 3=remaining*Q16
// 4=stack*Q16. Authored content writes thresholds in Q16 ("level >= 2" is
// 131072), so the mismatch made every state-gated card permanently false on
// the worker and true here - a silent split brain, not a crash. Nothing caught
// it because nothing compared the two.
//
// This test walks the full input matrix through both implementations and
// requires bit-identical answers, then pins the POD's capability ceilings to be
// no narrower than this runtime's. That second check is what the catalog-wide
// POD validator needed: one card above the ceiling rejects the entire catalog,
// which costs the whole twelve-domain authority graph, not just that card.
bool EffectRuntime::pod_state_parity_self_test(std::string &error) const {
    auto fail = [&](const std::string &reason) { error = reason; return false; };

    if (RuntimeEffectPodAuthority::MAX_STATE_ID < STATE_LATCHED)
        return fail("effect_pod_state_ceiling_below_main_thread");
    // OWN_TERRITORY is the widest selector kind the main thread resolves. The
    // POD forwards whatever the main thread resolved, so it must not be
    // narrower. Derived from SELECTOR_MAX_KIND instead of a hand-copied 11:
    // adding a kind used to require remembering this line, and forgetting it
    // rejects the *entire* POD catalog (one card above the ceiling poisons
    // all of them), which is how the 7/3 regression shipped.
    if (RuntimeEffectPodAuthority::MAX_SELECTOR_KIND < SELECTOR_MAX_KIND)
        return fail("effect_pod_selector_ceiling_below_main_thread");

    // state_value() reads _current_day through a const method, so evaluate the
    // main-thread answers on a copy that is pinned to the day under test.
    const int64_t day = 1000;
    EffectRuntime main_thread = *this;
    main_thread._current_day = day;

    const int32_t levels[] = {0, 1, 2, 7};
    const uint64_t fires[] = {0, 1, 5};
    const int32_t stacks[] = {0, 1, 3, 9};
    const int64_t expires[] = {-1, 0, 2, 30};
    for (const int32_t level : levels) {
        for (const uint64_t fire : fires) {
            for (const int32_t stack : stacks) {
                for (const int64_t expiry : expires) {
                    const int64_t revision = 7 + stack;
                    Instance instance;
                    instance.level = level;
                    instance.fire_sequence = fire;
                    instance.stack_count = stack;
                    instance.input_revision = revision;
                    instance.expires_day = expiry;
                    // Set the latch on both sides: if the worker's switch is
                    // missing the STATE_LATCHED case it answers 0 here while the
                    // main thread answers Q16_ONE, and the mismatch surfaces as
                    // a named failure instead of a card that behaves differently
                    // on the two authorities.
                    instance.latched = 1;
                    RuntimeEffectPodInstance pod_instance;
                    pod_instance.level = level;
                    pod_instance.fire_sequence = fire;
                    pod_instance.stack_count = stack;
                    pod_instance.input_revision = revision;
                    pod_instance.expires_day = expiry;
                    pod_instance.latched = 1;
                    for (int32_t id = 0;
                         id <= RuntimeEffectPodAuthority::MAX_STATE_ID; ++id) {
                        const int64_t main_value =
                            main_thread.state_value(instance, id);
                        const int64_t pod_value =
                            RuntimeEffectPodAuthority::state_value(
                                pod_instance, id, day);
                        if (main_value == pod_value) continue;
                        return fail("effect_pod_state_parity_mismatch id=" +
                            std::to_string(id) + " level=" +
                            std::to_string(level) + " fire=" +
                            std::to_string(fire) + " stack=" +
                            std::to_string(stack) + " expires=" +
                            std::to_string(expiry) + " main=" +
                            std::to_string(main_value) + " pod=" +
                            std::to_string(pod_value));
                    }
                }
            }
        }
    }

    // Ids 0/1/3/4 are Q16-scaled, id 2 is a raw token, id 5 is Q16 but strictly
    // 0 or Q16_ONE. Pinning that split explicitly means a future "unify the
    // scaling" cleanup fails loudly here instead of silently re-breaking every
    // authored threshold.
    Instance probe;
    probe.level = 3;
    probe.fire_sequence = 2;
    probe.stack_count = 5;
    probe.input_revision = 9;
    probe.expires_day = day + 4;
    probe.latched = 1;
    const int64_t expected[] = {3 * Q16_ONE, 2 * Q16_ONE, 9, 4 * Q16_ONE,
                                5 * Q16_ONE, Q16_ONE};
    for (int32_t id = 0; id <= STATE_LATCHED; ++id) {
        if (main_thread.state_value(probe, id) != expected[id])
            return fail("effect_state_id_scaling_changed id=" +
                std::to_string(id));
    }
    // And the cleared side: an unlatched instance must read 0, not "absent".
    probe.latched = 0;
    if (main_thread.state_value(probe, STATE_LATCHED) != 0)
        return fail("effect_state_latched_clear_is_not_zero");

    // Depth scaling of an emitted command must be identical on both threads.
    // main_thread's path calls the same helper, so a divergence can only come
    // from the constant "one depth unit multiplies the command by one" rule
    // changing on one side; assert the shape contract directly.
    if (RuntimeEffectPodAuthority::scaled_command_stacks(1, 4, 3) != 3 ||
        RuntimeEffectPodAuthority::scaled_command_stacks(2, 0, 8) != 2 ||
        RuntimeEffectPodAuthority::scaled_command_stacks(2, 3, 8) != 6 ||
        RuntimeEffectPodAuthority::scaled_command_stacks(5, 2, 0) != 1)
        return fail("effect_command_stack_scaling_changed");

    // A5: ABI 3 pinned the latch byte's meaning; ABI 4 adds the ACKed managed
    // lifecycle state. Both are version-gated so an older payload cannot be
    // mistaken for "not applied" and silently resurrect a card row.
    //
    // ABI 2 declared and serialized the byte but nothing ever populated it
    // (no producer wrote a `latched` column, the forwarder read none), so an
    // ABI-2 snapshot says "unlatched" for a latched instance. A payload from the
    // old ABI must therefore be refused by version, not read as "latch cleared".
    if (RUNTIME_EFFECT_POD_ABI_VERSION != 4u)
        return fail("effect_pod_abi_must_be_4_for_managed_lifecycle_wire");
    if (RuntimeEffectPodSnapshot{}.abi_version != 4u)
        return fail("effect_pod_snapshot_default_abi_is_stale");
    return true;
}

uint64_t EffectRuntime::persisted_plan_hash(const Transaction &tx,
        const std::vector<Command> &arena) const {
    uint64_t hash = 1469598103934665603ULL;
    const bool builtin = tx.program_id < 0;
    if (builtin) {
        hash = fnv_value(hash, tx.id);
        hash = fnv_value(hash, tx.effective_day);
    } else {
        hash = fnv_value(hash, tx.source_instance_id);
        hash = fnv_value(hash, tx.source_generation);
        hash = fnv_value(hash, tx.program_id);
        hash = fnv_value(hash, tx.effective_day);
        if (tx.instance_transition != TRANSITION_NONE) {
            hash = fnv_value(hash, tx.instance_transition);
            hash = fnv_value(hash, tx.transition_input_revision);
            hash = fnv_value(hash, tx.transition_fire_sequence);
            hash = fnv_value(hash, tx.transition_stack_count);
        }
    }
    for (uint32_t i = 0; i < tx.command_count; ++i) {
        const Command &c = arena[static_cast<size_t>(tx.command_begin) + i];
        hash = fnv_value(hash, c.action);
        hash = fnv_value(hash, c.domain);
        hash = fnv_value(hash, c.opcode);
        hash = fnv_value(hash, c.target_handle);
        hash = fnv_value(hash, c.target_generation);
        if (!builtin) {
            hash = fnv_value(hash, c.value_q16);
            hash = fnv_value(hash, c.duration_days);
            hash = fnv_value(hash, c.stacks);
            hash = fnv_value(hash, c.command_key_id);
            hash = fnv_value(hash, c.command_definition_id);
        }
        if (tx.program_id != -2)
            for (const int64_t value : c.payload) hash = fnv_value(hash, value);
        hash = fnv_value(hash, c.idempotency_key);
        if (c.external_effect_id != 0) {
            hash = fnv_value(hash, c.external_effect_id);
            hash = fnv_value(hash, c.external_source_id);
        }
    }
    return hash;
}

PackedByteArray EffectRuntime::capture() const {
    if (!_configured) return PackedByteArray();
    std::vector<uint8_t> bytes;
    append_le<uint32_t>(bytes, SAVE_MAGIC);
    append_le<int32_t>(bytes, SAVE_SCHEMA_VERSION);
    append_le<int32_t>(bytes, PROTOCOL_VERSION);
    append_le<uint64_t>(bytes, _catalog_hash);
    append_le<int64_t>(bytes, _current_day);
    append_le<int64_t>(bytes, _last_completed_day);
    append_le<int64_t>(bytes, _run_day);
    append_le<int32_t>(bytes, _run_cursor);
    append_le<int64_t>(bytes, _next_transaction_id);
    append_le<int64_t>(bytes, _acked_transaction_id);
    append_le<uint64_t>(bytes, _next_activation_sequence);
    append_le<uint32_t>(bytes, static_cast<uint32_t>(_instances.size()));
    for (const Instance &instance : _instances) {
        append_le<int64_t>(bytes, instance.id);
        append_le<uint32_t>(bytes, instance.generation);
        append_le<int32_t>(bytes, instance.program_id);
        append_le<int32_t>(bytes, instance.source_type);
        append_le<int64_t>(bytes, instance.source_id);
        append_le<uint64_t>(bytes, instance.source_handle);
        append_le<uint64_t>(bytes, instance.target_handle);
        append_le<uint32_t>(bytes, instance.target_generation);
        append_le<int32_t>(bytes, instance.level);
        append_le<int32_t>(bytes, instance.magnitude_scale_q16);
        append_le<int64_t>(bytes, instance.next_due_day);
        append_le<int64_t>(bytes, instance.input_revision);
        append_le<int64_t>(bytes, instance.last_evaluated_input_revision);
        append_le<uint64_t>(bytes, instance.fire_sequence);
        append_le<uint8_t>(bytes, instance.active);
        append_le<int32_t>(bytes, instance.source_kind);
        append_le<int32_t>(bytes, instance.target_domain);
        append_le<int32_t>(bytes, instance.operation);
        append_le<int32_t>(bytes, instance.lifecycle);
        append_le<int32_t>(bytes, instance.duration_days);
        append_le<int32_t>(bytes, instance.stack_policy);
        append_le<int32_t>(bytes, instance.max_stacks);
        append_le<int32_t>(bytes, instance.stack_count);
        append_le<int32_t>(bytes, instance.applied_stack_count);
        append_le<int32_t>(bytes, instance.priority);
        append_le<uint64_t>(bytes, instance.activation_sequence);
        append_le<int64_t>(bytes, instance.expires_day);
        append_le<uint64_t>(bytes, instance.stack_key_hash);
        append_le<uint8_t>(bytes, instance.effect_applied);
        append_le<uint8_t>(bytes, instance.retire_requested);
        append_le<int64_t>(bytes, instance.applied_input_revision);
        append_le<uint64_t>(bytes, instance.last_acked_fire_sequence);
        // Before the metric slab, not after: the slab is a variable-length tail
        // whose length is the very next field.
        append_le<uint8_t>(bytes, instance.latched);
        append_le<uint32_t>(bytes, static_cast<uint32_t>(_metric_count));
        for (int32_t metric_id = 0; metric_id < _metric_count; ++metric_id) {
            const int64_t *value = metric_ptr(instance, metric_id);
            append_le<int64_t>(bytes, value != nullptr ? *value : 0);
        }
        for (int32_t metric_id = 0; metric_id < _metric_count; ++metric_id) {
            const size_t offset = static_cast<size_t>(instance.metric_base) +
                static_cast<size_t>(metric_id);
            append_le<uint8_t>(bytes,
                offset < _metric_present.size() ? _metric_present[offset] : 0);
        }
    }
    append_le<int32_t>(bytes, _candidate_cursor);
    append_le<uint32_t>(bytes, static_cast<uint32_t>(_run_candidates.size()));
    for (const int32_t index : _run_candidates) append_le<int32_t>(bytes, index);
    append_le<uint32_t>(bytes, static_cast<uint32_t>(_transactions.size()));
    for (const Transaction &transaction : _transactions) {
        append_le<int64_t>(bytes, transaction.id);
        append_le<int64_t>(bytes, transaction.source_instance_id);
        append_le<uint32_t>(bytes, transaction.source_generation);
        append_le<int32_t>(bytes, transaction.program_id);
        append_le<int64_t>(bytes, transaction.effective_day);
        append_le<uint64_t>(bytes, transaction.plan_hash);
        append_le<uint32_t>(bytes, transaction.required_ack_mask);
        append_le<uint32_t>(bytes, transaction.received_ack_mask);
        // Native request ids are intentionally not persisted. A save taken
        // before the Modifier safe boundary must replay the transaction from
        // PLANNED so the restored runtime can submit it again idempotently.
        const int32_t persisted_status =
            transaction.status == PREFLIGHTED &&
            (_native_bound_transaction_ids.find(transaction.id) !=
                _native_bound_transaction_ids.end() ||
             _native_country_bound_transaction_ids.find(transaction.id) !=
                _native_country_bound_transaction_ids.end() ||
             _native_economy_bound_transaction_ids.find(transaction.id) !=
                _native_economy_bound_transaction_ids.end() ||
             _native_gameplay_bound_transaction_ids.find(transaction.id) !=
                _native_gameplay_bound_transaction_ids.end())
            ? PLANNED : transaction.status;
        append_le<int32_t>(bytes, persisted_status);
        append_le<int32_t>(bytes, transaction.instance_transition);
        append_le<int64_t>(bytes, transaction.transition_input_revision);
        append_le<uint64_t>(bytes, transaction.transition_fire_sequence);
        append_le<int32_t>(bytes, transaction.transition_stack_count);
        append_le<uint32_t>(bytes, transaction.command_count);
        for (uint32_t ordinal = 0; ordinal < transaction.command_count; ++ordinal) {
            const Command *command = command_at(transaction, ordinal);
            if (command == nullptr) continue;
            append_le<int32_t>(bytes, command->action);
            append_le<int32_t>(bytes, command->domain);
            append_le<int32_t>(bytes, command->opcode);
            append_le<uint64_t>(bytes, command->target_handle);
            append_le<uint32_t>(bytes, command->target_generation);
            append_le<int64_t>(bytes, command->value_q16);
            append_le<int32_t>(bytes, command->duration_days);
            append_le<int32_t>(bytes, command->stacks);
            append_le<uint64_t>(bytes, command->idempotency_key);
            append_le<int32_t>(bytes, command->command_key_id);
            append_le<int32_t>(bytes, command->command_definition_id);
            append_le<int64_t>(bytes, command->external_effect_id);
            append_le<int64_t>(bytes, command->external_source_id);
            for (int64_t value : command->payload) append_le<int64_t>(bytes, value);
        }
    }
    append_le<uint32_t>(bytes, static_cast<uint32_t>(_external_bindings.size()));
    for (const ExternalSourceBinding &binding : _external_bindings) {
        append_le<int64_t>(bytes, binding.binding_id);
        append_le<uint32_t>(bytes, binding.generation);
        append_le<int32_t>(bytes, binding.source_type);
        append_le<int64_t>(bytes, binding.source_id);
        append_le<uint64_t>(bytes, binding.target_handle);
        append_le<uint32_t>(bytes, binding.target_generation);
        append_le<int32_t>(bytes, binding.level);
        append_le<uint8_t>(bytes, binding.location);
        append_le<uint8_t>(bytes, binding.active);
        append_le<uint64_t>(bytes, binding.template_signature);
        append_le<uint64_t>(bytes, binding.program_hash);
    }
    append_le<uint64_t>(bytes, _era_reward_player_country);
    append_le<int64_t>(bytes, _era_reward_next_plan_id);
    append_le<int64_t>(bytes, _era_reward_next_generation);
    const auto write_offer = [&](const EraRewardOffer &offer) {
        append_le<int64_t>(bytes, offer.plan_id);
        append_le<int64_t>(bytes, offer.generation);
        append_le<int32_t>(bytes, offer.pool_index);
        append_le<int32_t>(bytes, offer.milestone_technology);
        append_le<uint64_t>(bytes, offer.country_handle);
        append_le<uint32_t>(bytes, offer.country_generation);
        append_le<int32_t>(bytes, offer.status);
        append_le<int32_t>(bytes, offer.selected_choice);
        append_le<int64_t>(bytes, offer.transaction_id);
        append_le<uint64_t>(bytes, offer.plan_hash);
        append_string(bytes, offer.error);
        for (const EraRewardAlternative &alternative : offer.alternatives) {
            append_le<int32_t>(bytes, alternative.option_index);
            append_le<int64_t>(bytes, alternative.weight);
            append_le<uint64_t>(bytes, alternative.target_handle);
            append_le<uint32_t>(bytes, alternative.target_generation);
            append_le<int32_t>(bytes, alternative.reason_count);
            append_string(bytes, alternative.reasons[0]);
            append_string(bytes, alternative.reasons[1]);
            append_string(bytes, alternative.target_summary);
        }
    };
    write_offer(_era_reward_offer);
    append_le<uint32_t>(bytes, static_cast<uint32_t>(_era_reward_waiting.size()));
    for (const auto &offer : _era_reward_waiting) write_offer(offer);
    const uint64_t checksum = fnv_mix(1469598103934665603ULL, bytes.data(), bytes.size());
    append_le<uint64_t>(bytes, checksum);
    append_le<uint32_t>(bytes, SAVE_END);
    PackedByteArray out;
    out.resize(bytes.size());
    if (!bytes.empty()) std::memcpy(out.ptrw(), bytes.data(), bytes.size());
    return out;
}

} // namespace pk
