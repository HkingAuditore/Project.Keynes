// The founding grant mixes the target cell into its identity; sibling grants
// can use a branch-only identity. Neither shape can be inferred from PKEF:
// an EVENT_ONCE instance is absent before its first fire and retires on ACK.
int64_t NativeEconomyRuntime::family_binding_id(int32_t branch,
        const std::string &key, int32_t target_cell) const {
    uint64_t id = trace_hash_mix(1469598103934665603ULL,
        static_cast<uint64_t>(family_influences().stable_id[branch]));
    id = trace_hash_mix(id, static_cast<uint32_t>(family_influences().cell[branch]));
    if (target_cell >= 0) id = trace_hash_mix(id, static_cast<uint32_t>(target_cell));
    uint64_t definition = 1469598103934665603ULL;
    for (unsigned char ch : key) definition = trace_hash_mix(definition, ch);
    return static_cast<int64_t>(trace_hash_mix(id, definition) & 0x7fffffffffffffffULL);
}

std::vector<NativeEconomyRuntime::EventSubscription>
NativeEconomyRuntime::capture_family_events() const {
    std::vector<EventSubscription> rows;
    for (const auto &binding : _family_effect_bindings) {
        if (!binding.independent_event) continue;
        rows.push_back({binding.branch_handle, family_effect_id_for_key(binding.definition_key),
            binding.instance_id, binding.generation, binding.strength_q16});
    }
    return rows;
}

bool NativeEconomyRuntime::prepare_family_events() {
    const auto &rows = _restore.family_events;
    if (rows.size() != static_cast<size_t>(_restore.expected_family_events)) return false;
    std::set<std::pair<uint64_t, int32_t>> seen;
    std::unordered_set<int64_t> ids;
    for (const auto &row : rows) {
        int32_t branch = -1, family = -1;
        const auto &key = _family_effect_keys[static_cast<size_t>(row.effect_id)];
        if (!family_influences().valid_handle(row.branch_handle, branch) ||
                !effect_api::independent_family_event(_effect_runtime, key) ||
                !ids.insert(row.instance_id).second ||
                !seen.emplace(row.branch_handle, row.effect_id).second) return false;
        const int32_t cell = family_influences().cell[branch];
        if (!families_store().valid_handle(family_influences().family_handle[branch], family) ||
                cell < 0 || cell >= _cell_count.get() ||
                (row.instance_id != family_binding_id(branch, key, cell) &&
                 row.instance_id != family_binding_id(branch, key, -1))) return false;
        bool valid_strength = false;
        for (int32_t tier = 0; tier <= 5; ++tier)
            valid_strength |= row.strength_q16 == family_effect_prestige_magnitude_q16(row.effect_id, tier);
        if (!valid_strength) return false;
    }
    return true;
}

bool NativeEconomyRuntime::install_family_events(const std::vector<EventSubscription> &events) {
    // Reconciliation probes active EFFECT instances. Replace only independent
    // subscriptions with the exact saved order/generation. Never submit a fire.
    for (size_t i = _family_effect_bindings.size(); i > 0; --i)
        if (_family_effect_bindings[i - 1].independent_event) remove_family_effect_binding(i - 1);
    for (const auto &row : events) {
        if (row.effect_id < 0 || static_cast<size_t>(row.effect_id) >= _family_effect_keys.size() ||
                _family_effect_binding_by_instance.count(row.instance_id)) return false;
        int32_t branch = -1;
        const auto &key = _family_effect_keys[static_cast<size_t>(row.effect_id)];
        MetricMask mask;
        if (!family_influences().valid_handle(row.branch_handle, branch) ||
                !effect_api::independent_family_event(_effect_runtime, key, &mask)) return false;
        const uint64_t target = family_influences().family_handle[branch];
        add_family_effect_binding({row.branch_handle, key, row.strength_q16, row.instance_id,
            row.generation, 0, target, static_cast<uint32_t>(target >> 32U), mask});
    }
    return true;
}
