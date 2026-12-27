// Exercise the consumer independently of the authority's plan and wire tests.
static bool modifier_snapshot_install_test(const ModifierRuntime &configured, std::string &error) {
    RuntimeModifierPodCatalog catalog;
    if (!configured.export_pod_catalog(catalog, error) || catalog.definitions.empty()) return false;
    ModifierRuntime view = configured;
    view.reset_runtime_state(16);
    RuntimeModifierPodSnapshot snapshot;
    snapshot.catalog_hash = view.catalog_hash();
    snapshot.generation = 1;
    snapshot.committed_day = 17;
    const int32_t domain = catalog.definitions.front().domain;
    snapshot.domain_versions[domain] = 3;
    // Retired slots leave holes. Handle generation order need not be slot order.
    for (uint32_t index : {37u, 0u, 257u, 4u}) {
        RuntimeModifierPodEntry entry;
        entry.definition_id = 0;
        entry.domain = static_cast<uint16_t>(domain);
        entry.modifier_handle = (uint64_t(300 - index) << 32) | index;
        entry.source_id = index + 1;
        entry.stacks = 1;
        entry.applied_day = 9;
        entry.expires_day = index == 0 ? -1 : 20;
        snapshot.entries.push_back(entry);
    }
    std::vector<uint8_t> installed, after;
    if (!view.apply_pod_snapshot(snapshot, error) ||
        !view.serialize_domain(domain, installed, error)) return false;
    // A failed replacement must leave the installed data and cursor intact.
    snapshot.generation = 2;
    ++snapshot.domain_versions[domain];
    snapshot.entries.back().modifier_handle = (uint64_t(301) << 32) | 37;
    if (view.apply_pod_snapshot(snapshot, error) || error != "modifier_pod_snapshot_duplicate_slot") {
        error = "modifier_snapshot_duplicate_not_rejected";
        return false;
    }
    snapshot.entries.back().modifier_handle = 4;
    if (view.apply_pod_snapshot(snapshot, error) || error != "modifier_pod_snapshot_handle_invalid") {
        error = "modifier_snapshot_invalid_generation_not_rejected";
        return false;
    }
    if (view.pod_snapshot_generation() != 1 || !view.serialize_domain(domain, after, error) ||
        installed != after) {
        error = "modifier_snapshot_failed_install_changed_state";
        return false;
    }
    if (!view.restore_domain(domain, installed, error) ||
        !view.serialize_domain(domain, after, error)) return false;
    if (installed != after) {
        error = "modifier_snapshot_roundtrip_changed_bytes";
        return false;
    }
    // Same cardinality does not imply equal keys. Exercise replacements, a
    // reordered input, duplicate keys (last wins), and complete removal.
    if (catalog.stats.empty()) { error = "modifier_snapshot_missing_test_stat"; return false; }
    const auto &stat = catalog.stats.front();
    const double base = stat.min_value;
    const double delta = (stat.max_value - base) / 4.0;
    RuntimeModifierPodBucket a;
    a.domain = static_cast<uint16_t>(stat.domain);
    a.scope = ModifierRuntime::ENTITY;
    a.scope_id = 21;
    a.sum_add = delta;
    auto b = a;
    b.scope_id = 22;
    auto c = b;
    c.scope_id = 23;
    c.sum_add = 2 * delta;
    snapshot.entries.clear();
    auto install = [&](std::initializer_list<RuntimeModifierPodBucket> buckets,
                       double x, double y, double z) {
        ++snapshot.generation;
        ++snapshot.domain_versions[stat.domain];
        snapshot.buckets = buckets;
        if (!view.apply_pod_snapshot(snapshot, error)) return false;
        const auto value = [&](uint64_t id) {
            return view.effective_value_with_front(stat.domain, 0, id, 0, base, nullptr);
        };
        if (value(21) != base + x || value(22) != base + y || value(23) != base + z) {
            error = "modifier_snapshot_bucket_replacement";
            return false;
        }
        return true;
    };
    if (!install({a, b}, delta, delta, 0)) return false;
    b.sum_add = 2 * delta;
    if (!install({a, b}, delta, 2 * delta, 0) ||
        !install({a, c}, delta, 0, 2 * delta) ||
        !install({c, a}, delta, 0, 2 * delta)) return false;
    b.scope_id = 21;
    if (!install({a, b}, 2 * delta, 0, 0) || !install({}, 0, 0, 0)) return false;
    const std::string family_key = "family.city.production_boost";
    const int32_t family_id = view.definition_id_for_key(family_key);
    if (family_id >= 0) {
        RuntimeModifierPodEntry entry;
        entry.definition_id = family_id;
        entry.domain = ModifierRuntime::ECONOMY;
        entry.scope = ModifierRuntime::GROUP;
        entry.source_type = 0x46414d494c59ULL;
        entry.group_handle = 7;
        entry.stacks = 1;
        auto replace = [&](uint32_t slot, uint64_t source, int32_t magnitude) {
            entry.modifier_handle = (uint64_t(1) << 32) | slot;
            entry.source_id = source;
            entry.magnitude_q16 = magnitude;
            snapshot.entries = {entry};
            ++snapshot.generation;
            ++snapshot.domain_versions[entry.domain];
            if (!view.apply_pod_snapshot(snapshot, error)) return false;
            if (view.family_group_effect_magnitude(family_key, 7, source) != magnitude ||
                view.family_group_effect_magnitude(family_key, 7, 3 - source) != -1) {
                error = "modifier_snapshot_source_index_replacement";
                return false;
            }
            return true;
        };
        if (!replace(1, 1, 18000) || !replace(1, 1, 19000) ||
            !replace(5, 1, 20000) || !replace(5, 2, 21000)) return false;
    }
    return true;
}
