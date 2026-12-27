// Keep command slices and transaction offsets together when retiring rows.
template <typename StateType, typename Predicate>
static bool compact_effect_rows(StateType &state, Predicate drop) {
    if (std::none_of(state.transactions.begin(), state.transactions.end(), drop)) return false;
    std::vector<RuntimeEffectPodCommand> commands;
    commands.reserve(state.command_arena.size());
    size_t write = 0;
    for (auto tx : state.transactions) {
        if (drop(tx)) continue;
        const auto first = state.command_arena.begin() + tx.command_begin;
        tx.command_begin = static_cast<uint32_t>(commands.size());
        commands.insert(commands.end(), first, first + tx.command_count);
        state.transactions[write++] = tx;
    }
    state.transactions.resize(write);
    state.command_arena.swap(commands);
    return true;
}

bool RuntimeEffectPodAuthority::upsert_instance(
        const RuntimeEffectPodInstanceInput &input, std::string &error) {
    error.clear();
    if (!validate_instance(input, error)) return false;
    const auto &definition = _catalog.definitions[static_cast<size_t>(input.program_id)];
    int32_t index = instance_index_for_id(input.instance_id);
    if (index < 0) {
        // Deterministically reclaim the lowest-index fully retired tombstone
        // slot before allocating a new one. Reclaiming eagerly keeps the
        // instance slab, daily plan_day scans, and EFP1 checkpoints bounded
        // across multi-decade runs without changing the save wire format.
        // Never reclaim an instance that is still referenced by any retained
        // transaction (for example a REJECTED row, a RESYNC_REQUIRED row, or an
        // uncompacted ACKED row before commit_day): EffectRuntime::apply_pod_snapshot
        // requires every transaction's source_instance_id to exist in instances.
        auto has_retained_transaction = [&](int64_t instance_id) {
            for (const auto &tx : _current.transactions) {
                if (tx.source_instance_id == instance_id) return true;
            }
            return false;
        };
        int32_t reclaim_index = -1;
        for (size_t i = 0; i < _current.instances.size(); ++i) {
            const RuntimeEffectPodInstance &candidate = _current.instances[i];
            if (candidate.active == 0 &&
                candidate.retire_requested == 0 &&
                candidate.pending_transaction_id == 0 &&
                candidate.effect_applied == 0 &&
                !has_retained_transaction(candidate.instance_id)) {
                reclaim_index = static_cast<int32_t>(i);
                break;
            }
        }
        // If the slab is full and no post-plan tombstone is free yet, a
        // same-batch never-applied retirement (active == 0, effect_applied == 0,
        // pending_transaction_id == 0, retire_requested != 0) has no downstream
        // Modifier row or in-flight transaction to undo, so it is also inert.
        if (reclaim_index < 0 && _current.instances.size() >= _instance_capacity) {
            for (size_t i = 0; i < _current.instances.size(); ++i) {
                const RuntimeEffectPodInstance &candidate = _current.instances[i];
                if (candidate.active == 0 &&
                    candidate.pending_transaction_id == 0 &&
                    candidate.effect_applied == 0 &&
                    !has_retained_transaction(candidate.instance_id)) {
                    reclaim_index = static_cast<int32_t>(i);
                    break;
                }
            }
        }
        if (reclaim_index >= 0) {
            index = reclaim_index;
            RuntimeEffectPodInstance &reclaimed =
                _current.instances[static_cast<size_t>(index)];
            _instance_id_index.erase(reclaimed.instance_id);
            reclaimed = RuntimeEffectPodInstance{};
            _instance_id_index.emplace(input.instance_id, index);
            const size_t metric_width = _catalog.metric_key_hashes.size();
            const size_t metric_begin = static_cast<size_t>(index) * metric_width;
            const size_t metric_end = metric_begin + metric_width;
            if (metric_end <= _current.metric_values.size()) {
                std::fill(_current.metric_values.begin() + static_cast<ptrdiff_t>(metric_begin),
                          _current.metric_values.begin() + static_cast<ptrdiff_t>(metric_end),
                          int64_t{0});
            }
            if (metric_end <= _current.metric_revisions.size()) {
                std::fill(_current.metric_revisions.begin() + static_cast<ptrdiff_t>(metric_begin),
                          _current.metric_revisions.begin() + static_cast<ptrdiff_t>(metric_end),
                          int64_t{0});
            }
            ++_metrics_version;
        } else {
            if (_current.instances.size() >= _instance_capacity) {
                error = "effect_pod_instance_capacity_exhausted";
                return false;
            }
            index = static_cast<int32_t>(_current.instances.size());
            _current.instances.emplace_back();
            _instance_id_index.emplace(input.instance_id, index);
            _current.metric_values.resize(
                (static_cast<size_t>(index) + 1u) * _catalog.metric_key_hashes.size());
            _current.metric_revisions.resize(
                (static_cast<size_t>(index) + 1u) * _catalog.metric_key_hashes.size());
            ++_metrics_version;
        }
    }
    RuntimeEffectPodInstance &instance = _current.instances[static_cast<size_t>(index)];
    const uint32_t metric_base = static_cast<uint32_t>(
        static_cast<size_t>(index) * _catalog.metric_key_hashes.size());
    // Re-ENSURE from Country soft-skip must not wipe an in-flight fire ACK
    // sequence. Preserve fire / ack / pending transaction identity when the
    // same (instance_id, generation) is upserted again.
    const bool same_identity =
        instance.instance_id == input.instance_id &&
        instance.generation == input.generation;
    // A one-shot has no modifier lifecycle to carry to its successor. Leaving
    // its transaction behind would serialize a reference to a vanished source.
    if (instance.instance_id == input.instance_id && instance.generation < input.generation &&
            instance.lifecycle == RuntimeEffectPodLifecycle::EVENT &&
            definition.lifecycle == RuntimeEffectPodLifecycle::EVENT) {
        compact_effect_rows(_current, [&](const auto &tx) {
            return tx.source_instance_id == instance.instance_id &&
                   tx.source_generation == instance.generation;
        });
    }
    // A managed level/location transition advances the generation while the
    // downstream Modifier row still belongs to this instance identity. Losing
    // effect_applied or an in-flight transaction here would make a later
    // condition-false evaluation look "never applied", so no REMOVE is emitted
    // and the old tier stays live. Carry the lifecycle across that replacement;
    // the next true evaluation is forced to re-fire the new generation.
    const bool managed_replacement =
        same_identity == false &&
        instance.instance_id == input.instance_id &&
        definition.managed != 0 &&
        definition.lifecycle != RuntimeEffectPodLifecycle::EVENT &&
        (instance.effect_applied != 0 ||
         instance.pending_transaction_id != 0);
    const bool carry_lifecycle = same_identity || managed_replacement;
    const uint64_t keep_fire =
        carry_lifecycle ? instance.fire_sequence : 0;
    const uint64_t keep_acked =
        carry_lifecycle ? instance.last_acked_fire_sequence : 0;
    const int64_t keep_pending_tx =
        carry_lifecycle ? instance.pending_transaction_id : 0;
    const uint64_t keep_pending_key =
        carry_lifecycle ? instance.pending_idempotency_key : 0;
    const int64_t keep_revision = instance.input_revision;
    const uint8_t keep_effect_applied =
        carry_lifecycle ? instance.effect_applied : 0;
    const int64_t keep_applied_revision =
        carry_lifecycle ? instance.applied_input_revision : 0;
    // The old generation's APPLY may still be the row that exists downstream.
    // Keep effect_applied so a false condition can remove it. A replacement
    // forces the next evaluation through needs_resync, which re-fires the new
    // tier without leaving an effect_applied=1 / applied_stack_count=0 wire
    // pair that restore() would reject.
    const int32_t keep_applied_stack_count =
        carry_lifecycle ? instance.applied_stack_count : 0;
    const bool level_changed = same_identity && instance.level != input.level;
    const uint8_t keep_needs_resync = (managed_replacement ||
        (level_changed && definition.managed != 0 && instance.effect_applied != 0))
        ? 1 : (same_identity ? instance.needs_resync : 0);
    const int64_t keep_evaluated_revision =
        same_identity && !level_changed ? instance.last_evaluated_input_revision : 0;
    // A re-ENSURE can race an explicit remove. Keep the retire request when it
    // belongs to an instance that has already applied (or has an in-flight
    // APPLY); the trailing ENSURE must not erase the only record that the row
    // still needs a REMOVE. A never-applied tombstone may still be reinstalled,
    // which is the recoverable retire/upsert ordering used by the transport.
    // The same applies when a level transition replaces the generation while a
    // REMOVE is pending.
    const uint8_t keep_retire_requested =
        carry_lifecycle && (instance.effect_applied != 0 ||
                            instance.pending_transaction_id != 0)
            ? instance.retire_requested
            : 0;
    // The latch belongs to whoever is evaluating. A same-identity re-ENSURE
    // (Country soft-skip) must not wipe it; a new generation is a new card tier
    // and starts the band over, so it takes the wire value.
    const uint8_t keep_latched = same_identity ? instance.latched : input.latched;
    instance = RuntimeEffectPodInstance{};
    instance.instance_id = input.instance_id;
    instance.generation = input.generation;
    instance.program_id = input.program_id;
    instance.source_type = input.source_type;
    instance.source_id = input.source_id;
    instance.source_handle = input.source_handle;
    instance.target_handle = input.target_handle;
    instance.target_generation = input.target_generation;
    instance.level = input.level;
    instance.magnitude_scale_q16 = input.magnitude_scale_q16;
    instance.latched = keep_latched;
    instance.metric_base = metric_base;
    instance.input_revision = keep_revision;
    instance.last_evaluated_input_revision = keep_evaluated_revision;
    instance.next_due_day = input.next_due_day;
    instance.expires_day = input.expires_day;
    instance.cadence_days = definition.cadence_days;
    instance.lifecycle = definition.lifecycle;
    instance.stack_policy = definition.stack_policy;
    instance.max_stacks = definition.max_stacks;
    instance.stack_key_hash = definition.stack_key_hash;
    instance.active = input.active ? 1 : 0;
    instance.fire_sequence = keep_fire;
    instance.effect_applied = keep_effect_applied;
    instance.applied_input_revision = keep_applied_revision;
    instance.applied_stack_count = keep_applied_stack_count;
    instance.needs_resync = keep_needs_resync;
    instance.last_acked_fire_sequence = keep_acked;
    instance.pending_transaction_id = keep_pending_tx;
    instance.pending_idempotency_key = keep_pending_key;
    instance.retire_requested = keep_retire_requested;
    if (managed_replacement) {
        for (auto &transaction : _current.transactions) {
            if (transaction.source_instance_id != input.instance_id) continue;
            transaction.source_generation = input.generation;
            const size_t begin = transaction.command_begin;
            const size_t end = std::min(
                _current.command_arena.size(),
                begin + static_cast<size_t>(transaction.command_count));
            for (size_t cmd_i = begin; cmd_i < end; ++cmd_i) {
                _current.command_arena[cmd_i].source_generation = input.generation;
            }
            const std::vector<RuntimeEffectPodCommand> cmds(
                _current.command_arena.begin() + static_cast<ptrdiff_t>(begin),
                _current.command_arena.begin() + static_cast<ptrdiff_t>(end));
            transaction.plan_hash = calculate_plan_hash(
                transaction.source_instance_id, transaction.source_generation,
                transaction.effective_day, transaction.fire_sequence, cmds);
        }
    }
    publish_current_state_or_defer();
    return true;
}

bool RuntimeEffectPodAuthority::remove_instance(int64_t instance_id,
                                                uint32_t generation,
                                                std::string &error) {
    error.clear();
    const int32_t index = instance_index(instance_id, generation);
    if (index < 0) { error = "effect_pod_instance_stale_generation"; return false; }
    auto &instance = _current.instances[static_cast<size_t>(index)];
    const auto &definition =
        _catalog.definitions[static_cast<size_t>(instance.program_id)];
    // An explicit retire must undo what the instance actually applied. Let the
    // next plan emit a REMOVE transaction; planning handles inactive tombstones
    // while their pending transaction is live, and the ACK clears lifecycle
    // state. Unmanaged instances keep the old immediate tombstone behaviour.
    if (definition.managed != 0 &&
        definition.lifecycle != RuntimeEffectPodLifecycle::EVENT &&
        (instance.effect_applied != 0 ||
         instance.pending_transaction_id != 0)) {
        instance.retire_requested = 1;
        publish_current_state_or_defer();
        return true;
    }
    if (definition.lifecycle == RuntimeEffectPodLifecycle::EVENT &&
        instance.pending_transaction_id != 0) {
        instance.retire_requested = 1;
        publish_current_state_or_defer();
        return true;
    }
    instance.active = 0;
    if (definition.lifecycle == RuntimeEffectPodLifecycle::EVENT) {
        instance.effect_applied = 0;
        instance.applied_input_revision = 0;
        instance.applied_stack_count = 0;
        instance.retire_requested = 0;
    } else {
        instance.retire_requested = 1;
    }
    publish_current_state_or_defer();
    return true;
}

bool RuntimeEffectPodAuthority::set_metric(int64_t instance_id, uint32_t generation,
                                           int32_t metric_id, int64_t revision,
                                           int64_t value, std::string &error) {
    error.clear();
    const int32_t index = instance_index(instance_id, generation);
    if (index < 0) { error = "effect_pod_metric_stale_generation"; return false; }
    if (metric_id < 0 || metric_id >= static_cast<int32_t>(_catalog.metric_key_hashes.size()) ||
        revision < 0) {
        error = "effect_pod_metric_invalid";
        return false;
    }
    auto &instance = _current.instances[static_cast<size_t>(index)];
    const size_t offset = static_cast<size_t>(instance.metric_base) +
        static_cast<size_t>(metric_id);
    if (offset >= _current.metric_values.size()) {
        error = "effect_pod_metric_slab_invalid";
        return false;
    }
    if (revision < _current.metric_revisions[offset]) return true;
    // `metric_revisions` is the per-column CHANGE watermark, not "highest
    // revision seen": it feeds deterministic_state_hash and the EFP1 payload,
    // so advancing it for an unchanged value would republish the snapshot and
    // read downstream as a real input change. Revision 0 means "never
    // observed" -- every producer starts at day * 4 + 1.
    if (_current.metric_revisions[offset] != 0 &&
            _current.metric_values[offset] == value)
        return true;
    const int64_t prev_revision = _current.metric_revisions[offset];
    const int64_t prev_value = _current.metric_values[offset];
    _current.metric_revisions[offset] = revision;
    _current.metric_values[offset] = value;
    const bool cache_synced = (_nonzero_metrics_cache_version == _metrics_version);
    ++_metrics_version;
    if (cache_synced) {
        auto update_nonzero = [](std::vector<uint32_t> &indices, uint32_t pos,
                                 int64_t before, int64_t after) {
            if ((before == 0) == (after == 0)) return;
            auto it = std::lower_bound(indices.begin(), indices.end(), pos);
            if (after != 0) {
                if (it == indices.end() || *it != pos) indices.insert(it, pos);
            } else {
                if (it != indices.end() && *it == pos) indices.erase(it);
            }
        };
        const uint32_t pos = static_cast<uint32_t>(offset);
        update_nonzero(_nonzero_metric_revision_indices, pos, prev_revision, revision);
        update_nonzero(_nonzero_metric_value_indices, pos, prev_value, value);
        _nonzero_metrics_cache_version = _metrics_version;
    }
    instance.input_revision = std::max(instance.input_revision, revision);
    publish_current_state_or_defer();
    return true;
}

uint32_t RuntimeEffectPodAuthority::reschedule_unfired_due_instances(
        int64_t committed_day) {
    if (!_configured || committed_day < 0 || _plan_ready) return 0;
    const int64_t next_day = committed_day + 1;
    uint32_t nudged = 0;
    for (auto &instance : _current.instances) {
        if (instance.active == 0 || instance.fire_sequence != 0) continue;
        if (instance.next_due_day < 0) continue;
        // Never-fired instances must land on the next sequential plan day.
        // They may sit on the already-closed committed day (late ENSURE) or
        // far in the future after a cadence-days failure backoff (technology
        // programs author cadence_days=3650).
        if (instance.next_due_day == next_day) continue;
        instance.next_due_day = next_day;
        ++nudged;
    }
    if (nudged == 0) return 0;
    ++_content_version;
    _current.deterministic_state_hash = compute_state_hash(_current);
    build_snapshot(_current, _snapshot);
    rebuild_report();
    return nudged;
}

uint32_t RuntimeEffectPodAuthority::catchup_fire_never_fired_instances(
        int64_t fire_day, std::vector<RuntimeDomainIntent> &out_intents,
        std::string &error) {
    error.clear();
    if (!_configured || fire_day < 0 || _plan_ready) return 0;
    // Only catch up the immediate next Effect day. Firing further ahead would
    // desync committed_day sequencing for the real plan_day lane.
    if (_current.committed_day < 0 || fire_day != _current.committed_day + 1)
        return 0;
    uint32_t fired = 0;
    std::vector<RuntimeEffectPodCommand> emitted;
    emitted.reserve(16);
    for (size_t instance_index_value = 0;
         instance_index_value < _current.instances.size(); ++instance_index_value) {
        RuntimeEffectPodInstance &instance =
            _current.instances[instance_index_value];
        if (instance.active == 0 || instance.fire_sequence != 0) continue;
        if (instance.pending_transaction_id != 0) continue;
        if (instance.next_due_day < 0 || instance.next_due_day > fire_day)
            continue;
        if (instance.program_id < 0 ||
            instance.program_id >= static_cast<int32_t>(_catalog.definitions.size())) {
            error = "effect_pod_program_invalid";
            return fired;
        }
        const auto &definition =
            _catalog.definitions[static_cast<size_t>(instance.program_id)];
        if (definition.enabled == 0) {
            instance.next_due_day = fire_day + 1;
            continue;
        }
        if (instance.retire_requested != 0) {
            if (definition.managed == 0) {
                instance.active = 0;
                instance.retire_requested = 0;
                continue;
            }
            // A never-applied instance (or one-shot EVENT) has no downstream
            // reversible Modifier row to remove. Retire the row now so a later
            // ENSURE cannot resurrect it.
            if (instance.effect_applied == 0 ||
                definition.lifecycle == RuntimeEffectPodLifecycle::EVENT) {
                instance.active = 0;
                instance.effect_applied = 0;
                instance.applied_input_revision = 0;
                instance.applied_stack_count = 0;
                instance.retire_requested = 0;
                instance.next_due_day = fire_day + 1;
                continue;
            }
            RuntimeEffectPodTransaction transaction;
            if (!append_retirement_transaction(
                    _current, definition, instance, fire_day, emitted,
                    transaction, error)) {
                return fired;
            }
            _current.transactions.back().status =
                RuntimeEffectPodTransactionStatus::COMMITTED;
            append_transaction_intents(_current, definition, instance,
                                       transaction, out_intents);
            ++fired;
            continue;
        }
        const ManagedLifecycleDecision decision = evaluate_managed_lifecycle(
            definition, instance, _current, fire_day);
        if (decision == ManagedLifecycleDecision::RETIRE) {
            RuntimeEffectPodTransaction transaction;
            if (!append_retirement_transaction(
                    _current, definition, instance, fire_day, emitted,
                    transaction, error)) {
                return fired;
            }
            _current.transactions.back().status =
                RuntimeEffectPodTransactionStatus::COMMITTED;
            append_transaction_intents(_current, definition, instance,
                                       transaction, out_intents);
            ++fired;
            continue;
        }
        if (decision == ManagedLifecycleDecision::IDLE) {
            instance.last_evaluated_input_revision = instance.input_revision;
            instance.next_due_day = fire_day + 1;
            continue;
        }
        emitted.clear();
        if (!execute_program(definition, instance, _current, fire_day, emitted,
                             error)) {
            return fired;
        }
        if (emitted.empty()) {
            instance.last_evaluated_input_revision = instance.input_revision;
            if (definition.command_count > 0) {
                instance.next_due_day = fire_day + 1;
                continue;
            }
            instance.fire_sequence += 1u;
            instance.next_due_day =
                fire_day + std::max<int32_t>(1, definition.cadence_days);
            ++fired;
            continue;
        }
        RuntimeEffectPodTransaction transaction;
        if (!schedule_application(_current, definition, instance, fire_day,
                                  emitted, transaction, error)) {
            return fired;
        }
        // Mirror commit_day: catch-up emits are already live on _current.
        _current.transactions.back().status =
            RuntimeEffectPodTransactionStatus::COMMITTED;
        append_transaction_intents(_current, definition, instance,
                                   transaction, out_intents);
        ++fired;
    }
    if (fired == 0) return 0;
    _current.generation += 1u;
    ++_content_version;
    _current.deterministic_state_hash = compute_state_hash(_current);
    build_snapshot(_current, _snapshot);
    rebuild_report();
    return fired;
}
