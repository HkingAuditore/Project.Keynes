#include "military_core.h"
#include <algorithm>
#include <map>

namespace pk {
namespace {
struct QuoteLine {
    const MilitaryFront *line;
    const MilitaryWar *war;
    bool left;
    bool initialized = false;
    MilitaryCore::Approach goals;
    // Routes depend on the observer, origin and goal set, not on speed,
    // accrued movement or strength. An empty entry is a failed search.
    std::map<std::pair<int32_t, bool>, std::vector<int32_t>> routes;
};
} // namespace

// Build on the observer's publication copy only. Both the number of candidate
// pairs and new searches are bounded, independently of simulation path quotas.
void MilitaryCore::prepare_deployment_quotes(int32_t observer) {
    std::vector<MilitaryCorps *> groups;
    for (auto &g : _corps) {
        g.deployments.clear();
        if (!_fronts.empty() && observer >= 0 && !g.is_template && !g.closing && country_slot_for_handle(g.country) == observer)
            groups.push_back(&g);
    }
    if (groups.empty() || size_t(observer) >= _policies.size()) return;
    int32_t searches = MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY;
    int32_t pairs = 512, members = 1024;
    const auto rate = _policies[observer].per_soldier_cost;
    const auto &a = _armies;
    std::vector<int32_t> existing;
    std::vector<QuoteLine> lines;
    const auto day = uint64_t(std::max<int64_t>(0, last_day()));
    // Rotate the scan itself, before truncation, so contacts beyond the
    // pair cap are still eligible. Every group leads once per large sweep.
    const size_t line_start = _fronts.size() > size_t(searches) ? day / groups.size() % _fronts.size() : 0;
    for (size_t i = 0; i < _fronts.size(); ++i) {
        const auto &line = _fronts[(line_start + i) % _fronts.size()];
        if (line.last_contact != last_day() || line.edges.empty()) continue;
        const auto *war = find_war_const(line.war);
        if (!war || !war->active || (observer != war->attacker_slot && observer != war->defender_slot)) continue;
        lines.push_back({&line, war, observer == war->attacker_slot, false, {}, {}});
        // At most one skipped current assignment per group.
        if (lines.size() > size_t(pairs)) break;
    }
    if (lines.empty()) return;
    // Schedule by committed day, never by wall time or UI polling. Typically
    // one search buys one origin on one line. Advance an entire such cohort
    // each day. Shift the cohort boundary on the next sweep too: a costly
    // multi-army group must not permanently crowd out its immediate neighbor.
    const size_t stride = std::max<size_t>(1, size_t(searches) / lines.size());
    const size_t blocks = (groups.size() + stride - 1) / stride;
    const size_t first = (day % blocks * stride + day / blocks % groups.size()) % groups.size();
    std::rotate(groups.begin(), groups.begin() + first, groups.end());
    // Each group gets a turn at all lines before the next group.
    for (auto *group : groups) {
        for (auto &candidate : lines) {
            const auto &line = *candidate.line;
            const bool returning = line.orders[candidate.left ? 0 : 1] == 3;
            if (group->front == line.id) continue;
            if (--pairs < 0) return;
            group->deployments.emplace_back();
            auto &quote = group->deployments.back();
            quote.front = line.id;
            if (returning) { quote.status = "withdraw"; continue; }
            if (group->armies.empty()) { quote.status = "empty"; continue; }
            auto &goals = candidate.goals;
            if (!candidate.initialized) {
                goals = front_approach(line, *candidate.war, candidate.left, _last_digest);
                candidate.initialized = true;
            }
            if (goals.destinations.empty()) { quote.status = "contact"; continue; }
            int32_t days = 0;
            int64_t rations = 0, now = 0, heads = 0;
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
                const std::vector<int32_t> *path = nullptr;
                auto approach = [&](const std::vector<int32_t> &targets, bool staging) {
                    existing.clear();
                    path = &existing;
                    if (std::binary_search(targets.begin(), targets.end(), cell)) return true;
                    if (a.mission[s] != MILITARY_MISSION_AREA_CONTROL && a.path_cursor[s] < a.path_len[s] &&
                        std::binary_search(targets.begin(), targets.end(), a.target_cell[s])) {
                        for (int k = a.path_cursor[s]; k < a.path_len[s]; ++k) existing.push_back(path_cell_at(s, k));
                        return existing.back() == a.target_cell[s];
                    }
                    const auto key = std::make_pair(cell, staging);
                    auto &routes = candidate.routes;
                    const auto found = routes.find(key);
                    if (found != routes.end()) {
                        path = &found->second;
                        return !path->empty();
                    }
                    if (searches <= 0) { blocked = "planning"; return false; }
                    auto &route = routes[key];
                    path = &route;
                    return find_path(s, targets.front(), _last_digest, route, true,
                        staging || targets.size() > 1 ? &targets : nullptr, &searches, false, true);
                };
                if ((goals.staging.empty() || !approach(goals.staging, true)) &&
                    (blocked || !approach(goals.destinations, false))) {
                    if (!blocked) blocked = "route";
                    break;
                }
                const auto travel = route_days(s, *path);
                if (travel < 0) { blocked = "route"; break; }
                days = std::max(days, travel);
                heads += a.cached_headcount[s];
                MilitaryCampaignAccount::credit(now, staging_rations(s, cell));
                MilitaryCampaignAccount::credit(rations, staging_rations(s, path->empty() ? cell : path->back()));
            }
            if (blocked || !heads) { quote.status = blocked ? blocked : "empty"; continue; }
            quote.days = days;
            quote.daily_rations = rations;
            quote.ration_delta = rations - now;
            if (rate > 0 && heads <= INT64_MAX / rate) quote.daily_cost = heads * rate;
            quote.status = "ready";
        }
    }
}
} // namespace pk
