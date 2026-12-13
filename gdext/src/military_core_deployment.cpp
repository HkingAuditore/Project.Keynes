#include "military_core.h"
#include <algorithm>

namespace pk {
// Build on the observer's publication copy only. Both the number of candidate
// pairs and new searches are bounded, independently of simulation path quotas.
void MilitaryCore::prepare_deployment_quotes(int32_t observer) {
    std::vector<MilitaryCorps *> groups;
    for (auto &g : _corps) {
        g.deployments.clear();
        if (observer >= 0 && !g.is_template && !g.closing && country_slot_for_handle(g.country) == observer)
            groups.push_back(&g);
    }
    if (groups.empty() || size_t(observer) >= _policies.size()) return;
    int32_t searches = MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY;
    int32_t pairs = 512, members = 1024;
    const auto rate = _policies[observer].per_soldier_cost;
    const auto &a = _armies;
    std::vector<int32_t> path;
    for (const auto &line : _fronts) {
        if (line.last_contact != last_day() || line.edges.empty()) continue;
        const auto *war = find_war_const(line.war);
        if (!war || !war->active || (observer != war->attacker_slot && observer != war->defender_slot)) continue;
        const bool left = observer == war->attacker_slot;
        const bool returning = line.orders[left ? 0 : 1] == 3;
        Approach goals;
        bool initialized = false;
        for (auto *group : groups) {
            if (group->front == line.id) continue;
            if (--pairs < 0) return;
            group->deployments.emplace_back();
            auto &quote = group->deployments.back();
            quote.front = line.id;
            if (returning) { quote.status = "withdraw"; continue; }
            if (group->armies.empty()) { quote.status = "empty"; continue; }
            if (!initialized) {
                goals = front_approach(line, *war, left, _last_digest);
                initialized = true;
            }
            if (goals.destinations.empty()) { quote.status = "contact"; continue; }
            int32_t days = 0;
            int64_t rations = 0, heads = 0;
            const char *blocked = nullptr;
            for (auto handle : group->armies) {
                if (--members < 0) return;
                int32_t s = -1;
                if (!resolve_army(handle, s) || a.owner_slot[s] != observer || army_lane_pending(s) ||
                    a.engagement[s] >= 0 || a.stance[s] == MILITARY_STANCE_RETREAT ||
                    std::any_of(group->returns.begin(), group->returns.end(), [handle](const auto &r) { return r.army == handle; })) {
                    blocked = "busy"; break;
                }
                if (!a.cached_headcount[s]) continue;
                const auto cell = a.cell[s];
                auto approach = [&](const std::vector<int32_t> &targets, bool staging) {
                    path.clear();
                    if (std::binary_search(targets.begin(), targets.end(), cell)) return true;
                    if (a.mission[s] != MILITARY_MISSION_AREA_CONTROL && a.path_cursor[s] < a.path_len[s] &&
                        std::binary_search(targets.begin(), targets.end(), a.target_cell[s])) {
                        for (int k = a.path_cursor[s]; k < a.path_len[s]; ++k) path.push_back(path_cell_at(s, k));
                        return path.back() == a.target_cell[s];
                    }
                    if (searches <= 0) { blocked = "planning"; return false; }
                    return find_path(s, targets.front(), _last_digest, path, true,
                        staging || targets.size() > 1 ? &targets : nullptr, &searches);
                };
                if ((goals.staging.empty() || !approach(goals.staging, true)) &&
                    (blocked || !approach(goals.destinations, false))) {
                    if (!blocked) blocked = "route";
                    break;
                }
                const auto travel = route_days(s, path);
                if (travel < 0) { blocked = "route"; break; }
                days = std::max(days, travel);
                heads += a.cached_headcount[s];
                MilitaryCampaignAccount::credit(rations, staging_rations(s, path.empty() ? cell : path.back()));
            }
            if (blocked || !heads) { quote.status = blocked ? blocked : "empty"; continue; }
            quote.days = days;
            quote.daily_rations = rations;
            if (rate > 0 && heads <= INT64_MAX / rate) quote.daily_cost = heads * rate;
            quote.status = "ready";
        }
    }
}
} // namespace pk
