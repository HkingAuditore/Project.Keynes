// Opening a new front: an idle corps marches to a stretch of enemy border that
// no front covers yet. The player picks the stretch, never a hex or a route.
#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>

namespace pk {

using namespace mil;

namespace {
bool cell_is_water(const MilitaryTerrainInput &terrain, int32_t cell) {
    return size_t(cell) < terrain.is_water.size() && terrain.is_water[size_t(cell)] != 0;
}
constexpr size_t kSegmentCells = 12;
constexpr int32_t kOpenFrontSearches = 64; // publication only, per observer and day
constexpr size_t kOpenFrontRows = 256;

int32_t controller_in(const MilitaryCore &core, const MilitaryWorldDigest &d, int32_t cell) {
    const int32_t slot = core.controller_of(cell);
    return slot >= 0 ? slot : (size_t(cell) < d.cell_owner_slot.size() ? d.cell_owner_slot[size_t(cell)] : -1);
}
} // namespace

int64_t MilitaryBorderSegment::id() const { return int64_t(war) << 32 | uint32_t(cells.front()); }

// Enemy land that can be walked or landed on from ground we do not hold.
// Land touching our own is already a front. The player only learns of borders
// already explored. Long borders are cut into stretches of a dozen cells.
std::vector<MilitaryBorderSegment> MilitaryCore::border_segments(const MilitaryWar &war, int32_t us,
                                                                const MilitaryWorldDigest &d) const {
    std::vector<MilitaryBorderSegment> result;
    if (!war.active || (us != war.attacker_slot && us != war.defender_slot)) return result;
    const int32_t enemy = us == war.attacker_slot ? war.defender_slot : war.attacker_slot;
    const bool player = us == _exploration_observer_slot;
    std::vector<uint8_t> open(size_t(_terrain.cell_count), 0);
    std::vector<int32_t> border;
    for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
        if (controller_in(*this, d, cell) != enemy || cell_is_water(_terrain, cell) || !passable_for(cell, us, d)) continue;
        // Our own occupied exclave is always known to us even if the exploration view lags.
        const bool own_occupied = size_t(cell) < d.cell_owner_slot.size() && d.cell_owner_slot[size_t(cell)] == us;
        if (player && !own_occupied && (size_t(cell) >= _exploration_explored_view.size() || !_exploration_explored_view[size_t(cell)])) continue;
        bool reachable = false, covered = false;
        for (int dir = 0; dir < 6; ++dir) {
            const int32_t next = _terrain.neighbors[size_t(cell) * 6 + size_t(dir)];
            if (next < 0) continue;
            const int32_t holder = controller_in(*this, d, next);
            reachable |= (cell_is_water(_terrain, next) || !at_war(us, holder)) && passable_for(next, us, d);
        }
        if (!covered) covered = std::any_of(_fronts.begin(), _fronts.end(), [&](const auto &line) {
            if (line.war != war.id || line.last_contact < _last_day - 1) return false;
            const int side = us == war.attacker_slot ? 0 : 1;
            for (uint32_t key : line.edges) {
                if ((side ? int32_t(key / 6) : _terrain.neighbors[key]) != cell) continue;
                const auto *contact = front_contact_war(key, true);
                if (contact && contact->id == war.id) return true;
            }
            return false;
        });
        if (reachable && !covered) { open[size_t(cell)] = 1; border.push_back(cell); }
    }
    for (int32_t seed : border) {
        if (!open[size_t(seed)]) continue;
        MilitaryBorderSegment segment;
        segment.war = war.id;
        segment.cells.push_back(seed);
        open[size_t(seed)] = 0;
        for (size_t head = 0; head < segment.cells.size() && segment.cells.size() < kSegmentCells; ++head) {
            for (int dir = 0; dir < 6 && segment.cells.size() < kSegmentCells; ++dir) {
                const int32_t next = _terrain.neighbors[size_t(segment.cells[head]) * 6 + size_t(dir)];
                if (next < 0 || !open[size_t(next)]) continue;
                open[size_t(next)] = 0;
                segment.cells.push_back(next);
            }
        }
        std::sort(segment.cells.begin(), segment.cells.end());
        for (int32_t cell : segment.cells) for (int dir = 0; dir < 6; ++dir) {
            const int32_t next = _terrain.neighbors[size_t(cell) * 6 + size_t(dir)];
            segment.coastal |= next >= 0 && cell_is_water(_terrain, next);
        }
        result.push_back(std::move(segment));
    }
    return result;
}

// The stretch may have grown or shrunk overnight. It is still the same offer
// while the cell it was named after is part of an uncovered stretch.
bool MilitaryCore::find_border_segment(int64_t id, int32_t us, const MilitaryWorldDigest &d,
                                       MilitaryBorderSegment &out) const {
    const auto *war = id > 0 ? find_war_const(int32_t(id >> 32)) : nullptr;
    if (!war) return false;
    const auto anchor = int32_t(uint32_t(id));
    for (auto &row : border_segments(*war, us, d)) {
        if (!std::binary_search(row.cells.begin(), row.cells.end(), anchor)) continue;
        out = std::move(row);
        return true;
    }
    return false;
}

const char *MilitaryCore::idle_corps_error(const MilitaryCorps &row) const {
    if (row.is_template) return "corps_unknown";
    if (row.closing) return "corps_closing";
    if (row.front || row.opening) return "corps_deployed";
    if (row.recalling || !row.returns.empty()) return "corps_busy";
    int32_t slot = -1;
    if (row.armies.size() != 1 || !resolve_army(row.armies.front(), slot) || _armies.cached_headcount[slot] <= 0)
        return "corps_empty";
    if (army_lane_pending(slot) || _armies.engagement[slot] >= 0 || _armies.stance[slot] == MILITARY_STANCE_RETREAT ||
        exploration_is_live_for_army(slot)) return "corps_busy";
    return nullptr;
}

const char *MilitaryCore::open_front_error(const MilitaryCommand &cmd) const {
    if (!cmd.other || cmd.count <= 0 || cmd.army || !cmd.ints.empty() || !cmd.longs.empty() || !cmd.cells.empty())
        return "corps_bad_order";
    const int32_t us = country_slot_for_handle(cmd.country);
    if (us < 0) return "command_unknown_country";
    const auto group = std::lower_bound(_corps.begin(), _corps.end(), cmd.other,
        [](const auto &row, uint64_t id) { return row.id < id; });
    if (group == _corps.end() || group->id != cmd.other || group->country != cmd.country) return "corps_unknown";
    if (group->assigned_war && group->assigned_war != (cmd.count >> 32)) return "corps_busy";
    if (const char *reason = idle_corps_error(*group)) return reason;
    const auto *war = find_war_const(int32_t(cmd.count >> 32));
    if (!war || !war->active) return "war_not_found";
    if (us != war->attacker_slot && us != war->defender_slot) return "not_a_belligerent";
    MilitaryBorderSegment segment;
    return find_border_segment(cmd.count, us, _last_digest, segment) ? nullptr : "front_segment_gone";
}

void MilitaryCore::apply_open_front(const MilitaryCommand &cmd) {
    const auto reject = [&](const char *reason) {
        if (cmd.value > 0) _player_command_rejections.push_back({"military.corps.open_front", cmd.value, reason});
    };
    if (const char *reason = open_front_error(cmd)) return reject(reason);
    auto &row = *std::lower_bound(_corps.begin(), _corps.end(), cmd.other,
        [](const auto &group, uint64_t id) { return group.id < id; });
    row.opening = cmd.count;
    if (plan_opening(row, _last_digest) != CORPS_NO_ROUTE) return;
    row.opening = 0;
    reject("front_unreachable");
}

// Plans (or replans) the march. Leaves the corps untouched when there is no way.
CorpsActivity MilitaryCore::plan_opening(MilitaryCorps &row, const MilitaryWorldDigest &d) {
    int32_t slot = -1;
    const int32_t us = country_slot_for_handle(row.country);
    MilitaryBorderSegment segment;
    if (us < 0 || row.armies.empty() || !resolve_army(row.armies.front(), slot) ||
        !find_border_segment(row.opening, us, d, segment)) return CORPS_NO_ROUTE;
    if (size_t(us) < _path_daily_requests.size() && _path_daily_requests[us] >= MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY)
        return CORPS_PLANNING;
    std::vector<int32_t> path;
    if (!find_path(slot, segment.cells.front(), d, path, true, &segment.cells, nullptr, true) || path.empty())
        return CORPS_NO_ROUTE;
    assign_path(slot, path);
    _armies.target_cell[slot] = path.back();
    if (_armies.stance[slot] != MILITARY_STANCE_EMBARKED) _armies.stance[slot] = MILITARY_STANCE_ADVANCE;
    return CORPS_DEPLOYING;
}

// Daily upkeep of a march to a new front. The corps never picks another enemy
// border by itself: it joins a neighbouring front, keeps marching, or halts.
void MilitaryCore::advance_opening(MilitaryCorps &row, int32_t slot, const MilitaryWorldDigest &d) {
    auto &a = _armies;
    const int32_t us = country_slot_for_handle(row.country);
    const auto *war = find_war_const(int32_t(row.opening >> 32));
    const auto halt = [&](CorpsActivity state) {
        a.path_cursor[slot] = a.path_len[slot] = 0;
        a.target_cell[slot] = -1;
        a.mission[slot] = MILITARY_MISSION_NONE;
        if (a.stance[slot] != MILITARY_STANCE_EMBARKED) a.stance[slot] = MILITARY_STANCE_HOLD;
        row.activity = state;
    };
    if (!war) return halt(CORPS_CONTACT_LOST);
    MilitaryBorderSegment segment;
    if (!find_border_segment(row.opening, us, d, segment)) {
        // Someone reached it first. Join the front that now covers the place,
        // or the nearest one of the same war.
        const auto anchor = int32_t(uint32_t(row.opening));
        const MilitaryFront *best = nullptr;
        int32_t nearest = INT32_MAX;
        for (const auto &line : _fronts) {
            if (line.war != war->id || line.last_contact < d.day - 1 || line.edges.empty()) continue;
            int32_t distance = INT32_MAX;
            for (auto key : line.edges) distance = std::min({distance, cell_distance(anchor, int32_t(key / 6)),
                cell_distance(anchor, _terrain.neighbors[key])});
            if (distance < nearest) { nearest = distance; best = &line; }
        }
        // Passing through a dormant day must not send it across the map.
        if (best && nearest <= int32_t(kSegmentCells)) { row.front = best->id; row.opening = 0; }
        return halt(best && row.front ? CORPS_DEPLOYING : CORPS_CONTACT_LOST);
    }
    const bool marching = a.mission[slot] == MILITARY_MISSION_MOVE && a.path_cursor[slot] < a.path_len[slot] &&
        std::binary_search(segment.cells.begin(), segment.cells.end(), a.target_cell[slot]);
    if (marching) { row.activity = CORPS_DEPLOYING; return; }
    const auto state = plan_opening(row, d);
    if (state == CORPS_DEPLOYING) row.activity = state;
    else halt(state);
}

// Runs on the publication copy only. Unfinished searches say so; the UI must
// never read "not computed yet" as "cannot be reached".
void MilitaryCore::prepare_open_front_quotes(int32_t observer) {
    _open_front_quotes.clear();
    if (observer < 0 || size_t(observer) >= _policies.size() || !country_at_war(observer)) return;
    std::vector<const MilitaryCorps *> groups;
    for (const auto &row : _corps)
        if (country_slot_for_handle(row.country) == observer && !idle_corps_error(row)) groups.push_back(&row);
    std::vector<MilitaryBorderSegment> segments;
    for (const auto &war : _wars)
        for (auto &row : border_segments(war, observer, _last_digest)) segments.push_back(std::move(row));
    if (segments.empty()) return;
    // Always surface and quote segments that include our own occupied territory first.
    std::stable_partition(segments.begin(), segments.end(), [&](const MilitaryBorderSegment &seg) {
        return std::any_of(seg.cells.begin(), seg.cells.end(), [&](int32_t cell) {
            return size_t(cell) < _last_digest.cell_owner_slot.size() &&
                _last_digest.cell_owner_slot[size_t(cell)] == observer;
        });
    });
    const auto sight = military_sight(observer);
    int32_t searches = kOpenFrontSearches;
    std::map<std::pair<int32_t, size_t>, std::vector<int32_t>> routes;
    // A different pair leads every day, so each one is eventually computed.
    const size_t turn = size_t(std::max<int64_t>(0, _last_day)) * size_t(kOpenFrontSearches);
    for (size_t s = 0; s < segments.size() && _open_front_quotes.size() < kOpenFrontRows; ++s) {
        MilitaryOpenFrontQuote quote;
        quote.segment = segments[s];
        const auto *war = find_war_const(quote.segment.war);
        size_t seen = 0;
        for (int32_t cell : quote.segment.cells) if (sight[size_t(cell)]) {
            ++seen;
            quote.enemy_heads_min += visible_heads(cell, war->attacker_slot == observer ? war->defender_slot : war->attacker_slot);
        }
        quote.enemy_known = !seen ? FRONT_ENEMY_HIDDEN : seen < quote.segment.cells.size() ? FRONT_ENEMY_PARTIAL : FRONT_ENEMY_SEEN;
        for (size_t g = 0; g < groups.size(); ++g) quote.corps.push_back({groups[g]->id});
        _open_front_quotes.push_back(std::move(quote));
    }
    const size_t pairs = _open_front_quotes.size() * groups.size();
    std::vector<int32_t> origins;
    std::vector<MilitaryOpenFrontQuote::Offer *> priced;
    for (size_t i = 0; i < pairs; ++i) {
        const size_t at = (turn + i) % pairs, s = at / groups.size(), g = at % groups.size();
        auto &offer = _open_front_quotes[s].corps[g];
        int32_t slot = -1;
        resolve_army(groups[g]->armies.front(), slot);
        const auto key = std::make_pair(_armies.cell[slot], s);
        auto route = routes.find(key);
        if (route == routes.end()) {
            if (searches <= 0) continue; // stays "planning"
            route = routes.emplace(key, std::vector<int32_t>()).first;
            const auto &cells = segments[s].cells;
            find_path(slot, cells.front(), _last_digest, route->second, true, &cells, &searches, true);
        }
        if (route->second.empty()) { offer.status = "route"; continue; }
        // The persistent front opens as soon as the corps reaches the staging cell adjacent to the enemy border.
        std::vector<int32_t> approach(route->second.begin(), route->second.end() - 1);
        offer.days = approach.empty() ? 0 : route_days(slot, approach);
        offer.status = offer.days >= 0 ? "ready" : "route";
        offer.landing = route->second.back();
        offer.loss_bp = approach.empty() ? 0 : route_loss_bp(slot, approach, offer.days);
        origins.push_back(approach.empty() ? _armies.cell[slot] : approach.back());
        priced.push_back(&offer);
    }
    // One search from home answers every staging cell.
    if (origins.empty()) return;
    const auto supply = supply_efficiency_bp(observer, origins);
    for (size_t i = 0; i < priced.size(); ++i) priced[i]->supply_bp = supply[i];
}

// Share of the column lost to weather, terrain and the sea before contact.
int32_t MilitaryCore::route_loss_bp(int32_t slot, const std::vector<int32_t> &path, int32_t days) const {
    if (path.empty() || days <= 0) return 0;
    int64_t rate = 0; // bp100 per day, averaged over the cells crossed
    for (int32_t cell : path) {
        if (cell_is_water(_terrain, cell)) { rate += 2000; continue; }
        const auto of = [cell](const auto &table, const auto &column) -> int64_t {
            const size_t kind = column[size_t(cell)];
            return kind < table.size() ? table[kind] : 0;
        };
        rate += mul_div(of(_catalog.landform_attrition_bp100, _terrain.landform) +
            of(_catalog.vegetation_attrition_bp100, _terrain.vegetation) +
            of(_catalog.cover_attrition_bp100, _terrain.cover), MILITARY_Q16,
            stat_q16(_last_digest, _armies.owner_slot[slot], MSTAT_ATTRITION));
    }
    return int32_t(std::min<int64_t>(10000, rate * days / int64_t(path.size()) / 100));
}

} // namespace pk
