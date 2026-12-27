#pragma once

#include "runtime_authoritative_domains.h"
#include "runtime_trigger_pod.h"
#include "runtime_economy_pod.h"
#include "economy_graph_kernels.h"

#include <array>
#include <functional>
#include <cstdint>
#include <string>
#include <mutex>
#include <vector>

namespace pk {

// A worker-only transaction plan for the domains that are still being moved
// behind NativeSimulationHost.  The plan owns no Godot values and is never
// exposed to the main thread.  All vectors are resident arenas allocated by
// reset(); a day only rewinds their logical sizes.
struct RuntimeDomainAuthorityPlan {
    RuntimeDayContext context{};
    std::array<RuntimeDomainReport, RUNTIME_DOMAIN_STAGE_COUNT> reports{};
    std::vector<RuntimeDomainIntent> intents;
    std::vector<RuntimeDomainAck> acks;
    uint32_t planned_mask = 0;
    uint32_t ack_required_mask = 0;
    uint32_t ack_received_mask = 0;
    uint64_t input_hash = 0;
    uint64_t base_hash = 0;
    uint64_t next_hash = 0;
    uint8_t preflight_ok = 0;
    char error[64]{};
};

struct RuntimeDomainAuthorityReport {
    std::array<RuntimeDomainReport, RUNTIME_DOMAIN_STAGE_COUNT> domains{};
    uint32_t diagnostic_planned_mask = 0;
    uint32_t diagnostic_committed_mask = 0;
    uint32_t ack_required_mask = 0;
    uint32_t ack_received_mask = 0;
    uint32_t intent_count = 0;
    uint32_t ack_count = 0;
    uint64_t state_hash = 0;
    uint64_t input_hash = 0;
    uint64_t work_units = 0;
    uint32_t changed_cells = 0;
    uint8_t preflight_ok = 0;
    uint8_t commit_ok = 0;
    char fallback_reason[64]{};
};

// Worker-only replay contract for Economy graph stages. STAGE_COUNT matches
// RUNTIME_ECONOMY_GRAPH_STAGE_COUNT (13). J2-A population/100 projection is
// retired; bodies advance through RuntimeEconomyPodAuthority.
struct RuntimeEconomyReplayReport {
    static constexpr size_t STAGE_COUNT = RUNTIME_ECONOMY_GRAPH_STAGE_COUNT;
    uint32_t completed_stage_mask = 0;
    uint32_t stage_cursor = 0;
    uint64_t input_hash = 0;
    uint64_t base_hash = 0;
    uint64_t next_hash = 0;
    uint64_t reference_hash = 0;
    uint64_t reference_generation = 0;
    int64_t reference_day = -1;
    std::array<uint64_t, STAGE_COUNT> stage_hash{};
    std::array<uint64_t, STAGE_COUNT> stage_work{};
    std::array<double, STAGE_COUNT> stage_ms{};
    uint8_t input_captured = 0;
    uint8_t committed = 0;
    uint8_t parity_ready = 0;
    uint8_t reference_captured = 0;
    uint8_t parity_compared = 0;
    uint8_t parity_matched = 0;
    char fallback_reason[64]{};
};

// Explicit aliases keep the per-domain API names stable while the concrete
// plan/commit storage is still consolidated in one bounded worker runner.
using RuntimeModifierPlan = RuntimeDomainAuthorityPlan;
using RuntimeEffectPlan = RuntimeDomainAuthorityPlan;
using RuntimeIdeologyPlan = RuntimeDomainAuthorityPlan;
using RuntimeTriggerPlan = RuntimeDomainAuthorityPlan;
using RuntimeEconomyPlan = RuntimeDomainAuthorityPlan;
using RuntimeEventsPlan = RuntimeDomainAuthorityPlan;

// Godot-free deterministic adapters for the remaining gameplay domains.  This
// is a SHADOW/validation authority: it executes a complete plan/replay/ACK
// transaction, but its capability mask is intentionally not used to unlock
// ACTIVE until each domain has passed the long A/B gate against the legacy
// reference implementation.
class RuntimeDomainAuthorityRunner {
public:
    RuntimeDomainAuthorityRunner();

    void reset(uint32_t cell_count, uint32_t country_count,
               size_t modifier_capacity = 256u,
               size_t effect_capacity = 256u,
               size_t trigger_capacity = 1024u,
               size_t event_capacity = RUNTIME_DOMAIN_EVENT_CAPACITY);

    bool plan_day(const RuntimeDayContext &context,
                  const RuntimeEnvironmentSnapshot *environment,
                  const RuntimeCountryPodSnapshot *country_snapshot,
                  RuntimeDomainAuthorityPlan &plan,
                  std::string &error);
    bool commit_day(RuntimeDomainAuthorityPlan &plan, std::string &error);
    bool accept_modifier_acks(RuntimeDomainAuthorityPlan &plan,
                              const std::vector<RuntimeDomainAck> &acks,
                              std::string &error);
    void discard_plan();

    const RuntimeDomainAuthorityReport &report() const { return _report; }
    const RuntimeEconomyReplayReport &economy_replay_report() const {
        return _economy_replay_report;
    }
    void set_economy_reference(int64_t day, uint64_t generation,
                               uint64_t state_hash) noexcept {
        _economy_reference_day = day;
        _economy_reference_generation = generation;
        _economy_reference_hash = state_hash;
    }
    const RuntimeAuthoritativeDomainStores &stores() const { return _current; }
    RuntimeAuthoritativeDomainStores &stores_for_test() { return _current; }

    bool configure_trigger_pod(const RuntimeTriggerPodCatalog &catalog,
                               std::string &error);
    bool queue_trigger_command(const RuntimeTriggerCommand &command,
                               std::string &error);
    bool trigger_pod_configured() const;
    bool read_trigger_snapshot(RuntimeTriggerSnapshot &snapshot, std::string &error) const;
    bool copy_trigger_snapshot(RuntimeTriggerSnapshot &out, std::string &error) const;
    // H8 ACTIVE Trigger stage. Same authority object the SHADOW probe uses; the
    // difference is that ACTIVE supplies real peer ACKs and reads the committed
    // snapshot back out for the main-thread write-back ring. `intents` is filled
    // from the plan even when the commit fails, because an incomplete ACK
    // barrier is exactly the case where the caller must publish them.
    // Called synchronously with _trigger_mutex held. Only the transport may be
    // touched here. Never re-enter an authority or acquire the control mutex.
    using TriggerAckDrain = std::function<bool(const std::vector<RuntimeTriggerEffectIntent> &,
                                               std::vector<RuntimeDomainAck> &)>;
    bool run_trigger_active_day(int64_t day, uint64_t input_generation,
                                std::vector<RuntimeDomainAck> &acks,
                                std::vector<RuntimeTriggerEffectIntent> &intents,
                                RuntimeTriggerSnapshot &snapshot,
                                uint32_t &required_ack_count,
                                uint64_t &state_hash, double &replay_ms,
                                std::string &error, const TriggerAckDrain &drain = {});
    RuntimeTriggerPodDiagnostics trigger_pod_diagnostics() const;
    bool set_trigger_reference_frame(int64_t day, uint64_t input_hash,
                                     uint64_t state_hash, uint64_t effect_hash,
                                     std::string &error);
    const RuntimeTriggerPodCatalog &trigger_catalog() const { return _trigger_catalog; }
    bool encode_trigger_save(RuntimeTriggerPodSaveSection &section,
                             std::string &error) const;
    bool restore_trigger_save(const RuntimeTriggerPodSaveSection &section,
                              const RuntimeTriggerPodCatalog &catalog,
                              std::string &error);

    // This mask is deliberately diagnostic-only.  Returning zero prevents a
    // caller from accidentally treating the probe as an ACTIVE capability.
    static constexpr uint32_t capability_mask() { return 0u; }
    static bool self_test(std::string &error);

private:
    RuntimeDomainReport run_input_capture(const RuntimeDayContext &context,
                                          const RuntimeEnvironmentSnapshot *environment,
                                          uint64_t &input_hash) const;
    RuntimeDomainReport run_climate(const RuntimeDayContext &context,
                                    const RuntimeEnvironmentSnapshot *environment,
                                    uint64_t &work_units,
                                    uint32_t &changed_cells);
    RuntimeDomainReport run_country(const RuntimeDayContext &context,
                                    const RuntimeCountryPodSnapshot *snapshot,
                                    uint64_t &work_units);
    RuntimeDomainReport run_trigger_input(const RuntimeDayContext &context,
                                          uint64_t &work_units);
    RuntimeDomainReport run_ideology(const RuntimeDayContext &context,
                                     uint64_t &work_units);
    RuntimeDomainReport run_effect(const RuntimeDayContext &context,
                                   uint64_t &work_units);
    RuntimeDomainReport run_modifier(const RuntimeDayContext &context,
                                     uint64_t &work_units);
    RuntimeDomainReport run_gameplay_effect(const RuntimeDayContext &context,
                                            uint64_t &work_units);
    RuntimeDomainReport run_economy(const RuntimeDayContext &context,
                                    const RuntimeEnvironmentSnapshot *environment,
                                    uint64_t &work_units,
                                    uint32_t &changed_cells);
    RuntimeDomainReport run_events(const RuntimeDayContext &context,
                                   uint64_t &work_units);
    RuntimeDomainReport run_visual(const RuntimeDayContext &context) const;
    RuntimeDomainReport run_commit(const RuntimeDayContext &context) const;

    void set_report_error(RuntimeDomainReport &report, const char *reason) const;
    // Returns false when the bounded ACK arena is exhausted.  Capacity
    // exhaustion is a transaction failure and must never be interpreted as an
    // empty ACK set (which would accidentally satisfy the barrier).
    bool add_ack(RuntimeDomainAuthorityPlan &plan, uint16_t domain,
                 uint64_t transaction_id, uint64_t target_handle,
                 int64_t day, RuntimeDomainAckCode code);
    static uint64_t hash_mix(uint64_t value, uint64_t input) noexcept;

    RuntimeAuthoritativeDomainStores _current;
    RuntimeAuthoritativeDomainStores _next;
    RuntimeDomainAuthorityPlan *_active_plan = nullptr;
    RuntimeDomainAuthorityReport _report{};
    RuntimeEconomyReplayReport _economy_replay_report{};
    RuntimeEconomyPodAuthority _economy_pod_authority;
    int64_t _economy_reference_day = -1;
    uint64_t _economy_reference_generation = 0;
    uint64_t _economy_reference_hash = 0;
    std::vector<RuntimeDomainIntent> _intents;
    std::vector<RuntimeDomainAck> _acks;
    std::vector<RuntimeEventRecord> _event_scratch;
    std::vector<uint64_t> _distinct_scratch;
    mutable std::mutex _trigger_mutex;
    RuntimeTriggerPodAuthority _trigger_authority;
    RuntimeTriggerPodCatalog _trigger_catalog;
    RuntimeTriggerPodPlan _trigger_plan;
    bool _trigger_configured = false;
    bool _plan_ready = false;
};

} // namespace pk
