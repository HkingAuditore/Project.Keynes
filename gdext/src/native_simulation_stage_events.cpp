#include "native_simulation_day_context.h"
#include <algorithm>
#include <chrono>
#include <cstring>

namespace pk {
bool NativeSimulationHost::stage_events(DayExecution &day, RuntimeDomainPlan &stage) {
    auto &plan = day.plan;
    auto &commit = day.commit;
    auto &climate_authority_requested = day.climate_authority_requested;
    auto &active_climate_ok = day.active_climate_ok;
    if (stage.domain == RuntimeDomainId::EVENTS &&
        _mode.load(std::memory_order_acquire) ==
            RuntimeSimulationMode::ACTIVE &&
        (_requested_authority_mask.load(std::memory_order_acquire) &
         runtime_domain_mask(RuntimeDomainId::EVENTS)) != 0u) {
        // ACTIVE Events is the production journal and consumer-cursor
        // owner. A rejected packet is receipted and consumed; only a
        // plan/commit failure holds COMMIT at the sealed day.
        // Do not commit the day's Events journal until every requested
        // upstream domain (notably EFFECT, GAMEPLAY_EFFECT and ECONOMY) has
        // completed for this day. Otherwise an Economy fiscal-peer retry
        // would lock `_events_last_processed_day` on attempt 1 and silently
        // drop all Economy gameplay facts drained on attempt 2.
        constexpr uint32_t kEventsUpstreamMask =
            runtime_domain_mask(RuntimeDomainId::INPUT_CAPTURE) |
            runtime_domain_mask(RuntimeDomainId::CLIMATE) |
            runtime_domain_mask(RuntimeDomainId::COUNTRY) |
            runtime_domain_mask(RuntimeDomainId::TRIGGER_INPUT) |
            runtime_domain_mask(RuntimeDomainId::IDEOLOGY) |
            runtime_domain_mask(RuntimeDomainId::EFFECT) |
            runtime_domain_mask(RuntimeDomainId::MODIFIER) |
            runtime_domain_mask(RuntimeDomainId::GAMEPLAY_EFFECT) |
            runtime_domain_mask(RuntimeDomainId::ECONOMY);
        const uint32_t upstream_requested =
            _requested_authority_mask.load(std::memory_order_acquire) &
            kEventsUpstreamMask;
        const bool upstream_ready =
            (!climate_authority_requested || active_climate_ok) &&
            (commit.completed_domain_mask & upstream_requested) ==
                upstream_requested;
        if (!upstream_ready) {
            if (!day.gameplay_event_commands.empty()) {
                if (_staged_gameplay_event_day != plan.context.day) {
                    _staged_gameplay_event_commands.clear();
                    _staged_gameplay_event_day = plan.context.day;
                }
                _staged_gameplay_event_commands.insert(
                    _staged_gameplay_event_commands.end(),
                    std::make_move_iterator(day.gameplay_event_commands.begin()),
                    std::make_move_iterator(day.gameplay_event_commands.end()));
                day.gameplay_event_commands.clear();
            }
            stage.completed = 0;
            return true;
        }
        if (_staged_gameplay_event_day == plan.context.day &&
            !_staged_gameplay_event_commands.empty()) {
            _staged_gameplay_event_commands.insert(
                _staged_gameplay_event_commands.end(),
                std::make_move_iterator(day.gameplay_event_commands.begin()),
                std::make_move_iterator(day.gameplay_event_commands.end()));
            day.gameplay_event_commands.swap(_staged_gameplay_event_commands);
            _staged_gameplay_event_commands.clear();
            _staged_gameplay_event_day = -1;
        } else if (_staged_gameplay_event_day != plan.context.day) {
            _staged_gameplay_event_commands.clear();
            _staged_gameplay_event_day = -1;
        }
        const bool events_ok = run_day_events(day, plan.context.day);
        if (_events_pod_event_count.load(std::memory_order_relaxed) > 0u) {
            stage.dirty_families = RUNTIME_DIRTY_EVENTS;
            commit.dirty_families |= stage.dirty_families;
        }
        stage.work_units =
            _events_pod_event_count.load(std::memory_order_relaxed);
        commit.work_units += stage.work_units;
        if (!events_ok) {
            stage.completed = 0;
            commit.preflight_ok = 0;
            return true;
        }
        forward_committed_events_to_trigger(plan.context.day);
        stage.completed = 1;
        commit.completed_domain_mask |=
            runtime_domain_mask(RuntimeDomainId::EVENTS);
        ++commit.completed_stage_count;
        if (stage.work_units > 0u) {
            _active_evidence_mask.fetch_or(
                runtime_domain_mask(RuntimeDomainId::EVENTS),
                std::memory_order_release);
        }
        return true;
    }
    return true;
}
} // namespace pk
