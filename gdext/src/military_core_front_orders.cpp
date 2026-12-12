#include "military_core.h"
#include <algorithm>
#include <tuple>

namespace pk {
namespace {
void stop(MilitaryArmyStore &a, int32_t slot) {
    a.path_cursor[slot] = a.path_len[slot] = 0;
    a.target_cell[slot] = -1;
    a.mission[slot] = MILITARY_MISSION_NONE;
    if (a.stance[slot] != MILITARY_STANCE_EMBARKED) a.stance[slot] = MILITARY_STANCE_HOLD;
}
}

// Execute yesterday's contact against today's committed ownership. A corps
// never uses a hostile tile as a shortcut to a friendly rendezvous. Only the
// last, adjacent step of an explicitly advancing order may open combat.
void MilitaryCore::prepare_corps_orders(MilitaryCorps &row, const MilitaryWorldDigest &d) {
    const int32_t owner = country_slot_for_handle(row.country);
    if (owner < 0) return;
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
    bool all_home = true;
    row.activity = row.front && row.armies.empty() ? CORPS_AWAITING_PERSONNEL : CORPS_IDLE;
    auto report = [&](CorpsActivity state) {
        // A blocked formation must stay visible even if another is ready.
        if (row.activity == CORPS_NO_ROUTE || row.activity == CORPS_HOME_UNAVAILABLE) return;
        if (state == CORPS_NO_ROUTE || state == CORPS_HOME_UNAVAILABLE || state > row.activity) row.activity = state;
    };
    for (auto handle : row.armies) {
        int32_t s = -1;
        if (!resolve_army(handle, s)) continue;
        auto &a = _armies;
        const auto cell = a.cell[s];
        if (cell != home || a.engagement[s] >= 0) all_home = false;
        if (army_lane_pending(s) || a.stance[s] == MILITARY_STANCE_RETREAT ||
            std::any_of(row.returns.begin(), row.returns.end(), [handle](const auto &r) { return r.army == handle; })) continue;
        if (a.engagement[s] >= 0) {
            const auto index = a.engagement[s];
            const auto &e = _engagements[index];
            if (e.attacker_slot == s && (returning || !order || !front || e.war_id != front->war ||
                front->last_contact < d.day - 1)) close_engagement(index);
            else { report(CORPS_ENGAGED); continue; }
        }
        if (!returning && !front) { stop(a, s); continue; }
        if (!returning && (!war || front->last_contact < d.day - 1)) {
            stop(a, s); report(CORPS_CONTACT_LOST); continue;
        }
        int32_t target = home;
        int32_t peer = -1;
        if (returning) {
            if (home < 0 || control(home) != owner) {
                stop(a, s); report(CORPS_HOME_UNAVAILABLE); continue;
            }
            if (cell == home) { stop(a, s); continue; }
        } else {
            std::tuple<int32_t,int32_t,int32_t> best;
            for (auto key : front->edges) {
                const int32_t x = int32_t(key / 6), y = _terrain.neighbors[key];
                const auto ours = left ? x : y, theirs = left ? y : x;
                if (control(ours) != owner || control(theirs) != (left ? war->defender_slot : war->attacker_slot)) continue;
                const auto rank = std::make_tuple(cell_distance(cell, ours), ours, theirs);
                if (peer < 0 || rank < best) { best = rank; target = ours; peer = theirs; }
            }
            if (peer < 0) { stop(a, s); report(CORPS_CONTACT_LOST); continue; }
            if (target == cell) {
                if (!order) { stop(a, s); report(CORPS_HOLDING); continue; }
                const auto ready = std::min({a.supply_ratio_q16[s], a.ration_ratio_q16[s],
                                             a.organization_q16[s], a.morale_q16[s]});
                if (ready < MILITARY_Q16 * (order == 1 ? 3 : 1) / 4) {
                    stop(a, s); report(CORPS_RECOVERING); continue;
                }
                target = peer;
            }
        }
        const bool advance = target == peer;
        if (a.stance[s] != MILITARY_STANCE_EMBARKED)
            a.stance[s] = !advance ? MILITARY_STANCE_HOLD : order == 1 ? MILITARY_STANCE_ADVANCE : MILITARY_STANCE_ASSAULT;
        if (a.target_cell[s] != target || a.path_cursor[s] >= a.path_len[s]) {
            std::vector<int32_t> path;
            if (advance && step_cost_q16(cell, target, owner, d) >= 0) path.push_back(target);
            else if (advance || !find_path(s, target, d, path, true)) {
                stop(a, s);
                const bool deferred = size_t(owner) < _path_daily_requests.size() &&
                    _path_daily_requests[owner] >= MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY;
                report(deferred ? CORPS_PLANNING : CORPS_NO_ROUTE);
                continue;
            }
            assign_path(s, path);
            a.target_cell[s] = target;
        }
        report(returning ? CORPS_RETURNING : advance ? CORPS_ADVANCING : CORPS_DEPLOYING);
    }
    if (row.recalling && all_home && row.incoming.empty()) row.recalling = false;
}
} // namespace pk
