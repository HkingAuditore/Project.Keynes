#include "economy_authority_transfer.h"
#include "economy_runtime.h"
#include "runtime_economy_pod.h"

#include <algorithm>

namespace pk {
namespace {
template <typename T> class RestoreValue final {
    T &target;
    T previous;
public:
    RestoreValue(T &value, T replacement) : target(value), previous(value) {
        target = replacement;
    }
    ~RestoreValue() { target = previous; }
    RestoreValue(const RestoreValue &) = delete;
    RestoreValue &operator=(const RestoreValue &) = delete;
};
}

bool EconomyAuthorityTransfer::service_country_requests(NativeEconomyRuntime &runtime,
        uint32_t max_requests, std::string &error) {
    return runtime.service_country_economy_asset_peer(max_requests, error);
}

int64_t EconomyAuthorityTransfer::sample_day(const NativeEconomyRuntime &runtime) noexcept {
    return runtime._sample_day;
}

bool EconomyAuthorityTransfer::capture(NativeEconomyRuntime &runtime,
        RuntimeEconomyEcp2State &out, std::string &error, uint32_t flags,
        const CountryIdentity *country) {
    if (country == nullptr) return runtime.capture_ecp2_authority(out, error, flags);
    RestoreValue<bool> override(runtime._save_country_identity_override, true);
    RestoreValue<uint64_t> generation(runtime._save_country_generation, country->generation);
    RestoreValue<uint64_t> hash(runtime._save_country_state_hash, country->state_hash);
    return runtime.capture_ecp2_authority(out, error, flags);
}

bool EconomyAuthorityTransfer::restore_before_country(NativeEconomyRuntime &runtime,
        const RuntimeEconomyEcp2State &state, std::string &error) {
    RestoreValue<bool> defer(runtime._accept_stale_country_identity, true);
    // The session already rebound the regenerated map before executor startup.
    // Applying the same archive again clears that derived graph. Preserve this
    // same-world binding across the owner handoff; a plain archive restore still
    // clears it and must bind its own map explicitly.
    auto topology = runtime._trade_topology;
    // Procurement requests queued after the archive restore (PKAI re-sends the
    // AI's research shares) are newer than the archive; the re-apply clears the
    // inbox, so carry them across ahead of anything queued meanwhile.
    auto &inbox = *runtime._procurement_inbox;
    decltype(inbox.updates) updates;
    uint64_t next_order;
    {
        std::lock_guard<std::mutex> lock(inbox.mutex);
        updates.swap(inbox.updates);
        next_order = inbox.next_order;
    }
    // Same handoff rule for player settlement renames queued after staging.
    auto &rename_inbox = *runtime._settlement_rename_inbox;
    decltype(rename_inbox.pending) pending_renames;
    uint64_t next_rename_order;
    {
        std::lock_guard<std::mutex> lock(rename_inbox.mutex);
        pending_renames.swap(rename_inbox.pending);
        next_rename_order = rename_inbox.next_order;
    }
    const bool restored = runtime.apply_ecp2_authority(state, error);
    {
        std::lock_guard<std::mutex> lock(inbox.mutex);
        // The staged archive and the executor archive contain the same older
        // orders. Only requests queued since staging belong to this handoff.
        for (auto &update : updates)
            if (!restored || update.order >= inbox.next_order)
                inbox.updates.push_back(std::move(update));
        inbox.next_order = std::max(inbox.next_order, next_order);
    }
    {
        std::lock_guard<std::mutex> lock(rename_inbox.mutex);
        for (auto &entry : pending_renames)
            if (!restored || entry.order >= rename_inbox.next_order)
                rename_inbox.pending.push_back(std::move(entry));
        rename_inbox.next_order = std::max(rename_inbox.next_order, next_rename_order);
    }
    runtime._trade_topology = std::move(topology);
    if (restored) runtime._trade_topology.component_country_hash = 0;
    return restored;
}

bool EconomyAuthorityTransfer::verify_after_country(const NativeEconomyRuntime &runtime,
        std::string &error) {
    return runtime.verify_deferred_country_identity(error);
}

bool EconomyAuthorityTransfer::bind_restored_owner(NativeEconomyRuntime &runtime,
        RuntimeEconomyPodAuthority &authority, std::string &error) {
    // Startup only: no executor is running. Future queued commands must not
    // prevent restoring the requested owner of the already committed state.
    if (!runtime.formula_owned_bound()) {
        RuntimeEconomyLedgerState ledger;
        runtime.capture_committed_ledger_state(ledger);
        if (!authority.import_and_publish_committed_ledger(std::move(ledger), error) ||
            !runtime.bind_formula_owned_state(authority.state(), error)) return false;
    }
    runtime.flush_formula_owned_domain_mirrors();
    // restore_before_country() ran before _effect_pod_authority and the EFFECT
    // worker authority grant were installed, so reconcile_family_branch_effects
    // queried an empty main-thread EffectRuntime there. Reconcile bindings again
    // now that Effect POD state, transport queue, Country replica, and formula
    // owner are all bound.
    runtime._family_effect_bindings.clear();
    runtime._family_effect_binding_by_instance.clear();
    runtime._family_effect_instances_by_branch.clear();
    runtime._family_effect_instances_by_cell.clear();
    runtime._family_modifier_bindings.clear();
    for (int32_t branch = 0; branch < static_cast<int32_t>(
             runtime.family_influences().active.size()); ++branch) {
        if (runtime.family_influences().active[branch] == 0) continue;
        runtime.reconcile_family_branch_effects(
            runtime.family_influences().handle_for_index(branch), false);
    }
    runtime.rebuild_family_owned_output_csr();
    runtime.rebuild_family_policy_scalars();
    runtime.mark_family_behavior_cache_dirty(
        NativeEconomyRuntime::FAMILY_BEHAVIOR_DIRTY_EFFECT_BINDINGS);
    runtime.rebuild_family_behavior_cache();
    if (!authority.publish_owned_committed_mirror(runtime.committed_generation(),
            runtime.current_day(), error)) return false;
    authority.set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
    return true;
}
} // namespace pk
