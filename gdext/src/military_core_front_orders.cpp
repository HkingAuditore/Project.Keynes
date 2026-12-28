#include "military_core.h"
#include <algorithm>
#include <tuple>

namespace pk {
namespace {
void stop(MilitaryArmyStore &a, int32_t slot) {
    a.path_cursor[slot] = a.path_len[slot] = 0;
    a.target_cell[slot] = -1;
    a.move_points_q16[slot] = 0;
    a.mission[slot] = MILITARY_MISSION_NONE;
    if (a.stance[slot] != MILITARY_STANCE_EMBARKED) a.stance[slot] = MILITARY_STANCE_HOLD;
}
}

MilitaryCore::Approach MilitaryCore::front_approach(const MilitaryFront &line, const MilitaryWar &conflict,
        bool left, const MilitaryWorldDigest &d) const {
    Approach result;
    auto &staging = result.staging;
    auto &destinations = result.destinations;
    auto &contacts = result.contacts;
    const int owner = left ? conflict.attacker_slot : conflict.defender_slot;
    const int order = line.orders[left ? 0 : 1];
    int32_t focus = (order == 1 || order == 2) ? line.objective[left ? 0 : 1] : -1;
    // Explicit line landmarks win. A national claim only biases a previously
    // authorized advance, never redeploys a formation or changes its order.
    if (focus < 0 && (order == 1 || order == 2)) {
        const auto &aim = conflict.aims[left ? 0 : 1];
        if (aim.kind == MPEACE_CEDE_CELL && size_t(aim.value) < d.cell_owner_slot.size() &&
            d.cell_owner_slot[aim.value] == (left ? conflict.defender_slot : conflict.attacker_slot) &&
            controller_of(int32_t(aim.value)) != owner) focus = int32_t(aim.value);
    }
    auto control = [&](int32_t cell) {
        const int32_t slot = controller_of(cell);
        return slot >= 0 ? slot : (size_t(cell) < d.cell_owner_slot.size() ? d.cell_owner_slot[cell] : -1);
    };
    auto has_army = [&](int32_t cell, int32_t country) {
        if (cell < 0 || size_t(cell) >= _cell_head.size()) return false;
        for (int32_t s = _cell_head[cell]; s >= 0; s = _armies.next_in_cell[s])
            if (_armies.active[s] && _armies.owner_slot[s] == country && _armies.cached_headcount[s] > 0) return true;
        return false;
    };
    const int enemy = left ? conflict.defender_slot : conflict.attacker_slot;
    for (auto key : line.edges) {
        const int32_t x = int32_t(key / 6), y = _terrain.neighbors[key];
        const auto ours = left ? x : y, theirs = left ? y : x;
        const bool own_side = control(ours) == owner || has_army(ours, owner);
        const bool enemy_side = control(theirs) == enemy || has_army(theirs, enemy);
        if (enemy_side && (own_side || has_active_engagement_by(ours, theirs, owner)))
            contacts.emplace_back(ours, theirs);
        else if (own_side && has_active_engagement_by(theirs, ours, enemy))
            destinations.push_back(ours);
    }
    std::sort(contacts.begin(), contacts.end());
    if (focus >= 0 && order == 2) {
        int32_t nearest = INT32_MAX;
        for (auto [ours, theirs] : contacts) {
            if (step_cost_q16(ours, theirs, owner, d) < 0) continue;
            const int32_t distance = cell_distance(theirs, focus);
            if (distance < nearest) { nearest = distance; staging.clear(); }
            if (distance == nearest) staging.push_back(ours);
        }
    }
    for (auto [ours, theirs] : contacts)
        destinations.push_back(ours);
    std::sort(destinations.begin(), destinations.end());
    destinations.erase(std::unique(destinations.begin(), destinations.end()), destinations.end());
    result.focus = focus;
    return result;
}

// Execute inherited orders against today's committed contact. A corps
// never uses a hostile tile as a shortcut to a friendly rendezvous. Only the
// last, adjacent step of an explicitly advancing order may open combat.
void MilitaryCore::prepare_corps_orders(MilitaryCorps &row, const MilitaryWorldDigest &d) {
    row.resume_q16 = 0;
    row.blocked_q16.fill(-1);
    const int32_t owner = country_slot_for_handle(row.country);
    if (owner < 0) return;
    // The war it marched for is over: turn round today, on the ordinary way home.
    if (row.opening) {
        const auto *cause = find_war_const(int32_t(row.opening >> 32));
        if (!cause || !cause->active) { row.opening = 0; row.recalling = true; }
    }
    const MilitaryFront *front = nullptr;
    const MilitaryWar *war = nullptr;
    if (row.front) {
        const auto it = std::lower_bound(_fronts.begin(), _fronts.end(), row.front,
            [](const auto &f, uint64_t id) { return f.id < id; });
        if (it != _fronts.end() && it->id == row.front) {
            front = &*it;
            war = find_war_const(front->war);
        }
    }
    const bool left = war && war->attacker_handle == row.country;
    const int order = front ? front->orders[left ? 0 : 1] : 0;
    const bool returning = row.recalling || order == 3 || (war && !war->active);
    const int32_t home = size_t(owner) < d.country_capital_cell.size() ? d.country_capital_cell[owner] : -1;
    auto control = [&](int32_t cell) {
        const int32_t slot = controller_of(cell);
        return slot >= 0 ? slot : (size_t(cell) < d.cell_owner_slot.size() ? d.cell_owner_slot[cell] : -1);
    };
    Approach approach;
    if (!returning && front && war) approach = front_approach(*front, *war, left, d);
    const auto focus = approach.focus;
    const auto &contacts = approach.contacts;
    const auto &staging = approach.staging;
    auto &destinations = approach.destinations;
    const bool capital_available = returning && size_t(home) < d.cell_owner_slot.size() &&
        d.cell_owner_slot[home] == owner && control(home) == owner && passable_for(home, owner, d);
    if (returning && !capital_available) {
        for (int32_t c = 0; c < _terrain.cell_count; ++c)
            if (size_t(c) < d.cell_owner_slot.size() && d.cell_owner_slot[c] == owner && control(c) == owner &&
                size_t(c) < d.cell_population.size() && d.cell_population[c] > 0 && passable_for(c, owner, d))
                destinations.push_back(c);
    } else if (returning) destinations.push_back(home);
    const auto is_goal = [&](int32_t c) { return std::binary_search(destinations.begin(), destinations.end(), c); };
    bool all_home = true;
    const bool waiting = row.assigned_war && !row.front && !row.opening;
    row.activity = (row.front || waiting) && row.armies.empty() ? CORPS_AWAITING_PERSONNEL :
        waiting && (row.activity == CORPS_NO_ROUTE || row.activity == CORPS_PLANNING) ? row.activity : CORPS_IDLE;
    auto report = [&](CorpsActivity state) {
        // A blocked formation must stay visible even if another is ready.
        if (row.activity == CORPS_NO_ROUTE || row.activity == CORPS_HOME_UNAVAILABLE) return;
        if (state == CORPS_NO_ROUTE || state == CORPS_HOME_UNAVAILABLE || state > row.activity) row.activity = state;
    };
    for (auto handle : row.armies) {
        int32_t s = -1;
        if (!resolve_army(handle, s)) continue;
        auto &a = _armies;
        // Detach stale area ownership before any early return, including
        // recovery, combat and withdrawal. Never reuse its path as a front route.
        if (a.area_id[s] >= 0) {
            a.area_id[s] = -1;
            if (a.mission[s] == MILITARY_MISSION_AREA_CONTROL) {
                a.mission[s] = MILITARY_MISSION_NONE;
                a.target_cell[s] = -1;
                a.path_len[s] = a.path_cursor[s] = 0;
            }
        }
        const auto cell = a.cell[s];
        if (returning && (!is_goal(cell) || a.engagement[s] >= 0)) all_home = false;
        if (a.stance[s] == MILITARY_STANCE_RETREAT) { report(CORPS_RECOVERING); continue; }
        if (std::any_of(row.returns.begin(), row.returns.end(), [handle](const auto &r) { return r.army == handle; })) {
            if (returning) report(CORPS_RETURNING);
            continue;
        }
        if (army_lane_pending(s)) continue;
        if (a.engagement[s] >= 0) {
            const auto index = a.engagement[s];
            const auto &e = _engagements[index];
            const int far = cell == e.cell_a ? e.cell_b : e.cell_a;
            if (e.attacker_slot == s && (returning || !order || !front || e.war_id != front->war ||
                front->last_contact < d.day - 1 || e.attacker_side_cell != cell ||
                !std::binary_search(contacts.begin(), contacts.end(), std::make_pair(cell, far))))
                close_engagement(index);
            else { report(CORPS_ENGAGED); continue; }
        }
        if (row.opening && !returning) { advance_opening(row, s, d); continue; }
        if (!returning && !row.front && !row.closing && !row.assigned_war) {
            if (a.mission[s] == MILITARY_MISSION_MOVE ||
                a.mission[s] == MILITARY_MISSION_EXPLORE) continue;
        }
        if (exploration_is_live_for_army(s))
            cancel_exploration_task(s, MILITARY_EXPLORATION_RESULT_CANCELLED);
        if (!returning && !front) { stop(a, s); continue; }
        if (!returning && (!war || front->last_contact < d.day - 1)) {
            stop(a, s); report(CORPS_CONTACT_LOST); continue;
        }
        if (destinations.empty()) {
            stop(a, s); report(returning ? CORPS_HOME_UNAVAILABLE : CORPS_CONTACT_LOST); continue;
        }
        bool advance = is_goal(cell);
        int32_t target = a.target_cell[s];
        // A full advance prefers a friendly approach to the landmark. Never
        // reroute through hostile territory or abandon other reachable contacts.
        bool approaching = false;
        if (!staging.empty() && !std::binary_search(staging.begin(), staging.end(), cell)) {
            approaching = std::binary_search(staging.begin(), staging.end(), target) && a.path_cursor[s] < a.path_len[s];
            if (!approaching) {
                std::vector<int32_t> path;
                if (find_path(s, staging.front(), d, path, true, &staging, nullptr, false, true) && !path.empty()) {
                    target = path.back();
                    assign_path(s, path);
                    approaching = true;
                }
            }
            if (approaching) advance = false;
        }
        if (advance) {
            if (returning) { stop(a, s); continue; }
            if (!order) { stop(a, s); report(CORPS_HOLDING); continue; }
            const int32_t threshold = MILITARY_Q16 * (order == 1 ? 3 : 1) / 4;
            const int32_t max_org = std::max(1, army_max_organization_q16(s));
            const int32_t norm_org = int32_t(std::min<int64_t>(MILITARY_Q16,
                int64_t(a.organization_q16[s]) * MILITARY_Q16 / max_org));
            const int32_t factors[] = {a.supply_ratio_q16[s], a.ration_ratio_q16[s],
                                       norm_org, a.morale_q16[s]};
            bool blocked = false;
            for (size_t i = 0; i < row.blocked_q16.size(); ++i) {
                if (factors[i] >= threshold) continue;
                auto &lowest = row.blocked_q16[i];
                const auto value = std::max(0, factors[i]);
                if (lowest < 0 || value < lowest) lowest = value;
                blocked = true;
            }
            if (blocked) {
                row.resume_q16 = threshold;
                stop(a, s); report(CORPS_RECOVERING); continue;
            }
            auto edge = std::lower_bound(contacts.begin(), contacts.end(), std::make_pair(cell, -1));
            while (edge != contacts.end() && edge->first == cell && step_cost_q16(cell, edge->second, owner, d) < 0) ++edge;
            if (edge == contacts.end() || edge->first != cell) { stop(a, s); report(CORPS_NO_ROUTE); continue; }
            target = edge->second;
            if (focus >= 0) {
                for (++edge; edge != contacts.end() && edge->first == cell; ++edge)
                    if (cell_distance(edge->second, focus) < cell_distance(target, focus) &&
                        step_cost_q16(cell, edge->second, owner, d) >= 0) target = edge->second;
            }
            if (a.target_cell[s] != target || a.path_cursor[s] >= a.path_len[s]) assign_path(s, {target});
        } else if (!approaching && (!is_goal(target) || a.path_cursor[s] >= a.path_len[s])) {
            std::vector<int32_t> path;
            const bool deferred = size_t(owner) < _path_daily_requests.size() &&
                _path_daily_requests[owner] >= MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY;
            if (deferred || !find_path(s, destinations.front(), d, path, true,
                destinations.size() > 1 ? &destinations : nullptr, nullptr, false, !returning) || path.empty()) {
                stop(a, s); report(deferred ? CORPS_PLANNING : CORPS_NO_ROUTE); continue;
            }
            target = path.back();
            assign_path(s, path);
        }
        a.target_cell[s] = target;
        if (a.stance[s] != MILITARY_STANCE_EMBARKED)
            a.stance[s] = !advance ? MILITARY_STANCE_HOLD : order == 1 ? MILITARY_STANCE_ADVANCE : MILITARY_STANCE_ASSAULT;
        report(returning ? CORPS_RETURNING : advance ? CORPS_ADVANCING : CORPS_DEPLOYING);
    }
    if (row.recalling && all_home && row.incoming.empty() && row.returns.empty()) row.recalling = false;
}
} // namespace pk
