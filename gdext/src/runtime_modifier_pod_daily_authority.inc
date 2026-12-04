bool RuntimeModifierPodAuthority::plan_day(
        int64_t day, uint64_t input_generation,
        const std::vector<RuntimeModifierPodCommand> &commands,
        const std::vector<RuntimeModifierPodCommand> &intents,
        RuntimeModifierPodSnapshot &planned_snapshot,
        std::vector<RuntimeDomainAck> &acks,
        RuntimeModifierPodReport &report,
        std::string &error,
        const std::vector<std::vector<RuntimeModifierPodCommand>> *atomic_batches,
        std::vector<uint8_t> *atomic_batch_ok,
        bool populate_snapshot_payload) {
    clear_error(error);
    report = RuntimeModifierPodReport{};
    report.generation = _current.generation;
    _plan_unchanged = false;
    if (!_configured) { error = "modifier_pod_not_configured"; set_error(report, error.c_str()); return false; }
    if (day < _current.committed_day) { error = "modifier_pod_day_regression"; set_error(report, error.c_str()); return false; }
    acks.clear();
    if (atomic_batch_ok != nullptr) atomic_batch_ok->clear();

    // Fast path for idle days: O(1) expiry_queue head check + due command scan.
    // When nothing expires and no command/intent/atomic batch is due on `day`,
    // skip the full _next = _current deep copy and snapshot vector copies.
    bool any_expiring = false;
    for (size_t d = 0; d < _current.domains.size(); ++d) {
        const DomainState &domain = _current.domains[d];
        if (!domain.expiry_queue.empty()) {
            const uint32_t front = domain.expiry_queue.front();
            if (front < domain.entries.size() &&
                domain.entries[front].modifier_handle != 0 &&
                domain.entries[front].expires_day >= 0 &&
                domain.entries[front].expires_day <= day) {
                any_expiring = true;
                break;
            }
        }
    }
    bool any_due_commands = !intents.empty() ||
        (atomic_batches != nullptr && !atomic_batches->empty());
    if (!any_due_commands) {
        for (const auto &command : commands) {
            if (command.effective_day <= day) {
                any_due_commands = true;
                break;
            }
        }
    }
    if (!any_expiring && !any_due_commands &&
        _snapshot.catalog_hash == _catalog.catalog_hash) {
        _plan_unchanged = true;
        _planned_generation = _current.generation + 1;
        _planned_day = day;
        _planned_state_hash = state_hash_with(_current, _planned_generation, _planned_day);
        planned_snapshot.abi_version = RUNTIME_MODIFIER_POD_ABI_VERSION;
        planned_snapshot.catalog_hash = _catalog.catalog_hash;
        planned_snapshot.generation = _planned_generation;
        planned_snapshot.committed_day = _planned_day;
        planned_snapshot.state_hash = _planned_state_hash;
        for (size_t i = 0; i < _current.domains.size(); ++i)
            planned_snapshot.domain_versions[i] = _current.domains[i].version;
        planned_snapshot.acks.clear();
        if (populate_snapshot_payload) {
            planned_snapshot.entries = _snapshot.entries;
            planned_snapshot.buckets = _snapshot.buckets;
        } else {
            planned_snapshot.entries.clear();
            planned_snapshot.buckets.clear();
        }
        report.generation = _planned_generation;
        report.state_hash = _planned_state_hash;
        report.ack_count = 0;
        report.completed = 1;
        report.preflight_ok = 1;
        _report = report;
        _plan_ready = true;
        return true;
    }

    _next = _current;
    std::array<bool, 4> domain_dirty{false, false, false, false};
    // Expiry is part of the plan lane. It is intentionally applied before
    // commands, matching the legacy daily boundary semantics.
    if (any_expiring) {
        for (size_t d = 0; d < _next.domains.size(); ++d) {
            DomainState &domain = _next.domains[d];
            for (size_t i = 0; i < domain.entries.size(); ++i) {
                auto &entry = domain.entries[i];
                if (entry.modifier_handle != 0 && entry.expires_day >= 0 &&
                    entry.expires_day <= day) {
                    entry.modifier_handle = 0;
                    domain.free_indices.push_back(static_cast<uint32_t>(i));
                    ++domain.version;
                    ++report.expired_entries;
                    domain_dirty[d] = true;
                }
            }
        }
    }
    struct OrderedCommand {
        RuntimeModifierPodCommand command;
        bool is_intent = false;
    };
    std::vector<OrderedCommand> ordered;
    ordered.reserve(commands.size() + intents.size());
    for (const auto &command : commands)
        if (command.effective_day <= day) ordered.push_back({command, false});
    for (const auto &intent : intents) {
        RuntimeModifierPodCommand command = intent;
        command.request_id = intent.request_id != 0 ? intent.request_id : intent.source_id;
        command.producer_id = intent.producer_id;
        command.sequence = intent.sequence;
        command.input_generation = input_generation;
        ordered.push_back({command, true});
    }
    if (intents.size() > RUNTIME_DOMAIN_INTENT_CAPACITY) {
        error = "modifier_pod_ack_capacity_exceeded";
        set_error(report, error.c_str());
        _plan_ready = false;
        return false;
    }
    std::stable_sort(ordered.begin(), ordered.end(),
        [](const OrderedCommand &a, const OrderedCommand &b) {
            return RuntimeModifierPodAuthority::command_less(a.command, b.command);
        });
    for (size_t ordered_index = 0; ordered_index < ordered.size(); ++ordered_index) {
        const auto &command = ordered[ordered_index].command;
        std::string command_error;
        bool valid = validate_command(command, command_error);
        if (valid && command.input_generation != 0 &&
            command.input_generation != input_generation) {
            valid = false;
            command_error = "modifier_pod_input_generation_stale";
        }
        RuntimeDomainAck ack;
        ack.request_id = command.request_id;
        ack.transaction_id = command.request_id;
        ack.target_handle = command.entity_handle;
        ack.target_generation = command.target_generation;
        ack.domain = static_cast<uint16_t>(RuntimeDomainId::MODIFIER);
        ack.effective_day = command.effective_day;
        ack.producer_id = command.producer_id;
        ack.sequence = command.sequence;
        bool changed = false;
        bool ok = false;
        if (valid) {
            if (command.opcode == COMMAND_APPLY) {
                ok = apply_command(_next, command, day, ack, changed, command_error);
            } else if (command.opcode == COMMAND_REMOVE) {
                ok = remove_entry(_next, command, day, ack, changed, command_error);
            } else {
                DomainState &domain = _next.domains[command.domain];
                size_t index = 0;
                if (!resolve_entry(domain, command.modifier_handle, index)) {
                    command_error = "modifier_pod_stale_generation";
                    ack.code = RuntimeDomainAckCode::STALE_GENERATION;
                } else {
                    auto &entry = domain.entries[index];
                    if (command.target_generation != 0 &&
                        command.target_generation != entry.target_generation) {
                        command_error = "modifier_pod_stale_generation";
                        ack.code = RuntimeDomainAckCode::STALE_GENERATION;
                    } else if (command.opcode == COMMAND_REFRESH) {
                        if (command.duration_days != -1 && command.duration_days <= 0) {
                            command_error = "modifier_pod_duration_invalid";
                        } else {
                            entry.applied_day = day;
                            entry.expires_day = command.duration_days < 0 ? -1 : day + command.duration_days;
                            ++domain.version;
                            changed = true;
                            ok = true;
                        }
                    } else if (command.opcode == COMMAND_SET_STACKS) {
                        const auto &definition = _catalog.definitions[static_cast<size_t>(entry.definition_id)];
                        if (command.stacks <= 0 || command.stacks > definition.max_stacks) {
                            command_error = "modifier_pod_stack_invalid";
                        } else {
                            entry.stacks = command.stacks;
                            ++domain.version;
                            changed = true;
                            ok = true;
                        }
                    } else {
                        entry.magnitude_q16 = command.magnitude_q16;
                        entry.value_q16 = command.magnitude_q16;
                        ++domain.version;
                        changed = true;
                        ok = true;
                    }
                }
            }
        }
        if (ok) {
            ++report.applied_commands;
            ack.code = RuntimeDomainAckCode::OK;
        } else {
            ++report.rejected_commands;
            if (ack.code == RuntimeDomainAckCode::OK)
                ack.code = command_error == "modifier_pod_stale_generation"
                    ? RuntimeDomainAckCode::STALE_GENERATION : RuntimeDomainAckCode::REJECTED;
        }
        const bool is_intent = ordered[ordered_index].is_intent;
        // Only Effect/cross-domain intents require domain ACKs. Host command
        // receipts remain on the existing RuntimeCommandReceipt path.
        if (is_intent) {
            if (acks.size() >= RUNTIME_DOMAIN_INTENT_CAPACITY) {
                error = "modifier_pod_ack_capacity_exceeded";
                set_error(report, error.c_str());
                _plan_ready = false;
                return false;
            }
            acks.push_back(ack);
        }
        if (changed) {
            ++report.work_units;
            if (command.domain < domain_dirty.size())
                domain_dirty[command.domain] = true;
        }
        if (is_intent && !ok) {
            error = command_error.empty() ? "modifier_pod_intent_rejected" : command_error;
            set_error(report, error.c_str());
            _plan_ready = false;
            return false;
        }
        if (!ok && error.empty()) error = command_error;
    }
    // Atomic producer batches (worker ideology transitions): every command in
    // a batch applies, or the batch is rolled back and reported as rejected.
    // They never produce Effect ACKs and never fail the shared Modifier day.
    if (atomic_batch_ok != nullptr) atomic_batch_ok->clear();
    if (atomic_batches != nullptr) {
        for (const auto &batch : *atomic_batches) {
            State backup = _next;
            uint32_t applied = 0;
            uint32_t changed_units = 0;
            bool batch_ok = true;
            for (const auto &source : batch) {
                RuntimeModifierPodCommand command = source;
                command.input_generation = input_generation;
                std::string command_error;
                RuntimeDomainAck ack;
                bool changed = false;
                bool ok = validate_command(command, command_error);
                if (ok && command.opcode == COMMAND_APPLY)
                    ok = apply_command(_next, command, day, ack, changed, command_error);
                else if (ok && command.opcode == COMMAND_REMOVE)
                    ok = remove_entry(_next, command, day, ack, changed, command_error);
                else if (ok)
                    ok = false;
                if (!ok) { batch_ok = false; break; }
                ++applied;
                if (changed) ++changed_units;
            }
            if (!batch_ok) {
                _next = std::move(backup);
                report.rejected_commands += static_cast<uint32_t>(batch.size());
            } else {
                report.applied_commands += applied;
                report.work_units += changed_units;
                if (changed_units > 0) {
                    for (const auto &source : batch) {
                        if (source.domain < domain_dirty.size())
                            domain_dirty[source.domain] = true;
                    }
                }
            }
            if (atomic_batch_ok != nullptr)
                atomic_batch_ok->push_back(batch_ok ? 1u : 0u);
        }
    }
    for (size_t d = 0; d < _next.domains.size(); ++d) {
        if (domain_dirty[d]) rebuild_expiry_queue(_next.domains[d]);
    }
    _next.generation = _current.generation + 1;
    _next.committed_day = day;
    _next.state_hash = state_hash(_next);
    if (report.work_units == 0 && report.expired_entries == 0 &&
        _snapshot.catalog_hash == _catalog.catalog_hash) {
        planned_snapshot.abi_version = RUNTIME_MODIFIER_POD_ABI_VERSION;
        planned_snapshot.catalog_hash = _catalog.catalog_hash;
        planned_snapshot.generation = _next.generation;
        planned_snapshot.committed_day = _next.committed_day;
        planned_snapshot.state_hash = _next.state_hash;
        for (size_t i = 0; i < _next.domains.size(); ++i)
            planned_snapshot.domain_versions[i] = _next.domains[i].version;
        planned_snapshot.entries = _snapshot.entries;
        planned_snapshot.buckets = _snapshot.buckets;
    } else {
        build_snapshot(_next, planned_snapshot, /*use_cached_hash=*/true);
    }
    planned_snapshot.acks = acks;
    report.generation = _next.generation;
    report.state_hash = planned_snapshot.state_hash;
    report.ack_count = static_cast<uint32_t>(acks.size());
    report.work_units += report.expired_entries;
    report.completed = 1;
    report.preflight_ok = 1;
    _report = report;
    _plan_ready = true;
    return true;
}

bool RuntimeModifierPodAuthority::commit_day(RuntimeModifierPodSnapshot &planned_snapshot,
                                             std::string &error) {
    clear_error(error);
    if (!_plan_ready) { error = "modifier_pod_plan_missing"; return false; }
    if (_plan_unchanged) {
        if (planned_snapshot.catalog_hash != _catalog.catalog_hash ||
            planned_snapshot.generation != _planned_generation ||
            planned_snapshot.state_hash != _planned_state_hash) {
            error = "modifier_pod_snapshot_invalid";
            _plan_ready = false;
            _plan_unchanged = false;
            return false;
        }
        _current.generation = _planned_generation;
        _current.committed_day = _planned_day;
        _current.state_hash = _planned_state_hash;
        _snapshot.generation = _planned_generation;
        _snapshot.committed_day = _planned_day;
        _snapshot.state_hash = _planned_state_hash;
        _snapshot.acks.clear();
        _plan_ready = false;
        _plan_unchanged = false;
        return true;
    }
    if (planned_snapshot.catalog_hash != _catalog.catalog_hash ||
        planned_snapshot.generation != _next.generation ||
        planned_snapshot.state_hash != _next.state_hash) {
        error = "modifier_pod_snapshot_invalid";
        _plan_ready = false;
        return false;
    }
    _current = std::move(_next);
    _snapshot = std::move(planned_snapshot);
    _plan_ready = false;
    return true;
}

void RuntimeModifierPodAuthority::discard_plan() {
    if (!_plan_unchanged) _next = _current;
    _plan_unchanged = false;
    _plan_ready = false;
}
