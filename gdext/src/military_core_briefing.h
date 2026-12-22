#pragma once

#include "military_core.h"
#include <algorithm>

namespace pk {
template<class Pending>
inline void military_prepare_national_briefing(MilitaryCore &view, const Pending &pending) {
    // Core pre-books roster changes. The economic occupation changes only
    // after the structural commit; show both sides of this custody window.
    for (const auto &intent : pending) {
        if (intent.kind != MILITARY_INTENT_ENLIST && intent.kind != MILITARY_INTENT_LEVY &&
            intent.kind != MILITARY_INTENT_DISCHARGE) continue;
        const auto slot = view.country_slot_for_handle(intent.country_handle);
        if (slot < 0 || intent.count <= 0) continue;
        auto &policy = view._policies[slot];
        auto &count = intent.kind == MILITARY_INTENT_DISCHARGE ? policy.outgoing_heads : policy.enlisting_heads;
        count += std::min(intent.count, INT64_MAX - count);
    }
    view.prepare_corps_quotes();
    view.prepare_deployment_quotes(view._exploration_observer_slot);
    view.prepare_open_front_quotes(view._exploration_observer_slot);
    view.prepare_front_assessments(view._exploration_observer_slot);
    view.prepare_neighbor_outlooks(view._exploration_observer_slot);
    view.prepare_mobilization_preview();
    view.prepare_war_aims();
}

// Rebuild after the day (and on cold publication), never from UI polls. One
// row per participant and persistent front: neither edges nor goods multiply
// alerts. The report concerns assigned strength, not arrival at a contact.
inline void military_prepare_briefing(MilitaryCore &view) {
    for (auto &line : view._fronts) for (auto &side : line.brief) side = {};
    if (view._fronts.empty()) return;
    for (const auto &group : view._corps) {
        if (!group.front || group.is_template || group.closing || group.recalling) continue;
        auto line = std::lower_bound(view._fronts.begin(), view._fronts.end(), group.front,
            [](const auto &f, uint64_t id) { return f.id < id; });
        if (line == view._fronts.end() || line->id != group.front) continue;
        const auto *war = view.find_war_const(line->war);
        if (!war || !war->active || (war->attacker_handle != group.country && war->defender_handle != group.country)) continue;
        auto &row = line->brief[war->attacker_handle == group.country ? 0 : 1];
        ++row.assigned;
        for (size_t i = 1; i < group.quotas.size(); i += 2) row.target += group.quotas[i];
        for (auto handle : group.armies) {
            int32_t army;
            if (view.resolve_army(handle, army)) row.heads += view.armies().cached_headcount[army];
        }
    }
    for (auto &line : view._fronts) {
        // Identity-local samples, two disjoint calendar windows. No fabricated
        // zero-loss days in contact gaps, and no zero-ration sample on no need.
        for (const auto &sample : line.journal) {
            const auto age = view.last_day() - sample.day;
            if (age < 0 || age >= 2 * MilitaryFront::WINDOW) continue;
            for (int i : {0, 1}) {
                const auto &side = sample.side[i];
                auto &period = line.brief[i].periods[age / MilitaryFront::WINDOW];
                if (!period.samples) period.first = sample.day;
                ++period.samples;
                period.last = sample.day;
                period.control += i ? -int64_t(sample.control) : sample.control;
                period.arrivals += side.arrivals;
                period.losses += side.losses;
                period.heads = side.heads;
                period.organization = side.organization;
                if (side.ration >= 0) {
                    period.ration_sum += side.ration;
                    ++period.ration_days;
                    period.short_days += side.ration < MILITARY_Q16;
                }
            }
        }
        if (line.last_contact != view.last_day() || line.edges.empty()) continue;
        const auto *war = view.find_war_const(line.war);
        if (!war || !war->active) continue;
        for (int side : {0, 1}) {
            auto &row = line.brief[side];
            row.staff_level = !row.assigned ? 2 : (!row.heads || row.heads * 2 < row.target ? 1 : 0);
            for (int cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
                const auto &flow = line.supply[side][cls];
                if (!flow.daily_need) continue;
                if (row.focus < 0) row.focus = cls;
                if (flow.fulfilled >= flow.daily_need) continue;
                if (!row.short_classes) row.focus = cls;
                ++row.short_classes;
                if (cls == MILITARY_SUPPLY_RATION && !flow.fulfilled) row.supply_level = 2;
                else if (!row.supply_level) row.supply_level = 1;
            }
        }
    }
}
} // namespace pk
