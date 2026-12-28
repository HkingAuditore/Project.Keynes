#include "military_core.h"
#include <algorithm>
#include <map>
#include <numeric>
#include <tuple>

namespace pk {
namespace {
// Histories are sorted and bounded to two reporting windows. A split gives
// its history to a single child, so each absorbed sample is counted once.
void merge_history(MilitaryFront &line, const MilitaryFront &old) {
    auto &history = line.journal;
    for (const auto &row : old.journal) {
        auto it = std::lower_bound(history.begin(),history.end(),row.day,
            [](const auto &a,int64_t day) { return a.day < day; });
        if (it == history.end() || it->day != row.day) {
            history.insert(it,row);
            continue;
        }
        it->control += row.control;
        for (int s : {0,1}) {
            auto &a = it->side[s];
            const auto &b = row.side[s];
            const auto combine = [&](int32_t x,int32_t y) {
                if (x < 0) return y;
                if (y < 0 || !(a.heads+b.heads)) return x;
                return int32_t((x*a.heads+y*b.heads)/(a.heads+b.heads));
            };
            a.organization = combine(a.organization,b.organization);
            a.ration = combine(a.ration,b.ration);
            a.heads += b.heads;
            a.losses += b.losses;
            a.arrivals += b.arrivals;
        }
    }
}
uint32_t reverse_key(const MilitaryTerrainInput &terrain, uint32_t key) {
    return uint32_t(terrain.neighbors[key]) * 6 + (key % 6 + 3) % 6;
}

// War rows cannot change during one sync. Cache the symmetric lookup (including
// misses), not the directional attacker check. Collisions only evict a result.
template<class Lookup>
class ContactWars {
    struct Entry {
        int32_t lo = 1, hi = 0; // An impossible ordered pair marks an unused entry.
        const MilitaryWar *war = nullptr;
    };
    Entry entries[32];
    Lookup lookup;
public:
    explicit ContactWars(Lookup fn) : lookup(fn) {}

    const MilitaryWar *operator()(int32_t a, int32_t b) {
        const int32_t lo = std::min(a, b), hi = std::max(a, b);
        auto &entry = entries[(uint32_t(lo) * 4u + uint32_t(hi)) % 32u];
        if (entry.lo != lo || entry.hi != hi) entry = {lo, hi, lookup(a, b)};
        return entry.war;
    }
};

template<class Lookup>
const MilitaryWar *attacker_contact(const MilitaryCore &core, const MilitaryWorldDigest &digest, uint32_t key,
                                    Lookup &wars) {
    const auto &t = core.terrain();
    if (key >= t.neighbors.size()) return nullptr;
    const auto a = int32_t(key / 6), b = t.neighbors[key];
    if (b < 0) return nullptr;
    const auto country = [&](int32_t c) {
        const auto ctrl = core.controller_of(c);
        return ctrl >= 0 || size_t(c) >= digest.cell_owner_slot.size() ? ctrl : digest.cell_owner_slot[c];
    };
    // Same priority as front_contact_war. Activity and orientation are checked
    // on each edge, only the symmetric territory-pair lookup is cached.
    if (!(size_t(a) < t.is_water.size() && t.is_water[a]) && !(size_t(b) < t.is_water.size() && t.is_water[b])) {
        const auto left = country(a), right = country(b);
        if (left >= 0 && right >= 0 && left != right) {
            if (const auto *war = wars(left,right); war && war->active)
                return left == war->attacker_slot && core.passable_for(a,-1,digest) && core.passable_for(b,-1,digest) ? war : nullptr;
        }
    }
    return core.front_contact_war(key, false);
}

// Two hex sides that share a vertex also share one of its three cells. Group
// contacts by cell *within the same war*, never by a translated region name.
template<class Lookup>
std::vector<MilitaryFront> connected(const MilitaryCore &core, const MilitaryWorldDigest &d,
                                     std::vector<int32_t> &sides, Lookup &wars) {
    // A directed hex side has one incident war. Store one-based edge rows
    // during union, then signed component rows for the overlap pass below.
    sides.resize(core.terrain().neighbors.size(), 0);
    std::vector<size_t> parent;
    std::vector<std::pair<int32_t, uint32_t>> edges;
    parent.reserve(core.front_edges().size() / 2);
    edges.reserve(core.front_edges().size() / 2);
    auto root = [&](size_t i) {
        while (parent[i] != i) { parent[i] = parent[parent[i]]; i = parent[i]; }
        return i;
    };
    for (uint32_t key : core.front_edges()) {
        const auto *war = attacker_contact(core, d, key, wars);
        if (!war) continue;
        const size_t i = edges.size();
        parent.push_back(i);
        edges.emplace_back(war->id, key);
        for (auto side : {key, reverse_key(core.terrain(), key)}) {
            if (!sides[side]) sides[side] = int32_t(i + 1);
            for (auto delta : {1u, 5u}) {
                const auto adjacent = side / 6 * 6 + (side % 6 + delta) % 6;
                const auto neighbor = sides[adjacent];
                if (!neighbor || edges[neighbor - 1].first != war->id) continue;
                const auto x = root(i), y = root(neighbor - 1);
                parent[std::max(x, y)] = std::min(x, y);
            }
        }
    }
    std::vector<int32_t> rows(parent.size());
    int32_t count = 0;
    for (size_t i = 0; i < parent.size(); ++i) {
        // Union always chooses the lower root: its row already exists.
        rows[i] = parent[i] == i ? ++count : rows[parent[i]];
    }
    std::vector<MilitaryFront> fronts(count);
    for (size_t i = 0; i < edges.size(); ++i) {
        const auto key = edges[i].second;
        auto &f = fronts[rows[i] - 1];
        f.war = edges[i].first;
        f.last_contact = d.day;
        f.edges.push_back(key);
        sides[key] = rows[i];
        sides[reverse_key(core.terrain(), key)] = -rows[i];
    }
    return fronts;
}
} // namespace

void MilitaryCore::restore_front_geometry() {
    for (const auto &front : _fronts) {
        if (front.last_contact != _last_day) continue;
        for (auto key : front.edges) {
            for (auto directed : {key, reverse_key(_terrain, key)}) {
                _front_edge_set[directed] = 1;
                _front_edges.push_back(directed);
            }
        }
    }
    if (_front_edges.empty()) return;
    std::sort(_front_edges.begin(), _front_edges.end());
    _front_edge_pos.assign(_front_edge_set.size(), -1);
    for (size_t i = 0; i < _front_edges.size(); ++i) _front_edge_pos[_front_edges[i]] = int32_t(i);
}

void MilitaryCore::sync_fronts(const MilitaryWorldDigest &digest, bool has_war) {
    if (!has_war) {
        if (!_front_edges.empty()) ++_front_revision;
        for (auto key : _front_edges) _front_edge_set[key] = 0;
        _front_edges.clear(); _front_edge_pos.clear(); _fronts.clear();
        for (auto &row : _corps) {
            bool foreign_ground = false;
            const int32_t owner = country_slot_for_handle(row.country);
            if (!row.is_template && !row.closing && owner >= 0) {
                for (auto h : row.armies) {
                    int32_t s = -1;
                    if (!resolve_army(h, s)) continue;
                    const int32_t c = _armies.cell[s];
                    const int32_t ctrl = controller_of(c);
                    const int32_t eff = ctrl >= 0 ? ctrl : (size_t(c) < digest.cell_owner_slot.size() ? digest.cell_owner_slot[c] : -1);
                    if (eff >= 0 && eff != owner) { foreign_ground = true; break; }
                }
            }
            if (row.front || row.opening || foreign_ground) { row.front = row.opening = 0; row.recalling = true; }
        }
        _front_recompute = 0;
        return;
    }
    if (_front_recompute) {
        std::vector<int32_t> cells(_terrain.cell_count);
        std::iota(cells.begin(), cells.end(), 0);
        update_front_cells(cells);
        _front_recompute = 0;
    }
    // Static geometry must not reassign a corps just because it moved near
    // another disconnected front. Check orientation too: control may change
    // without changing the set of undirected contacts.
    size_t covered = 0;
    bool stable = true;
    auto controller = [&](int32_t cell) {
        const auto actual = controller_of(cell);
        return actual >= 0 ? actual : (size_t(cell) < digest.cell_owner_slot.size() ? digest.cell_owner_slot[cell] : -1);
    };
    // Resolve control before matching: taking the last enemy contact can leave
    // no successor at all. Keep the result through the disconnection grace.
    for (auto &f : _fronts) {
        const auto *war = find_war_const(f.war);
        if (!war || !war->active) continue;
        for (int side : {0, 1}) {
            auto &cell = f.objective[side];
            if (cell < 0) continue;
            const int slot = controller(cell);
            if (slot == (side ? war->attacker_slot : war->defender_slot)) continue;
            f.objective_notice[side] = slot == (side ? war->defender_slot : war->attacker_slot)
                ? MilitaryFront::SECURED : MilitaryFront::INVALIDATED;
            cell = -1;
        }
    }
    for (const auto &f : _fronts) {
        const auto *war = find_war_const(f.war);
        if (!war || !war->active || digest.day - f.last_contact > 1) { stable = false; break; }
        for (auto key : f.edges) {
            if (!_front_edge_set[key] || front_contact_war(key, false) != war) {
                stable = false; break;
            }
            covered += 2;
        }
        if (!stable) break;
    }
    ContactWars contact_wars([this](int32_t a, int32_t b) {
        return find_war_const(war_between(a, b));
    });
    if (stable && std::is_sorted(_front_edges.begin(), _front_edges.end())) {
        bool complete = covered == _front_edges.size();
        // A partial refresh can reach only one bank of an existing border.
        // Count the exact connected() input, not presumed reverse keys. All
        // old attacker keys were verified above, so equal counts exclude any
        // new contact. Retain overlap voting if a corps could be reassigned.
        if (!complete && std::none_of(_corps.begin(), _corps.end(), [](const auto &row) { return row.front != 0; })) {
            size_t attackers = 0;
            for (auto key : _front_edges) {
                if (attacker_contact(*this, digest, key, contact_wars) && ++attackers > covered / 2) break;
            }
            complete = attackers == covered / 2;
        }
        if (complete) {
            for (auto &f : _fronts) f.last_contact = digest.day;
            attach_engaging_corps_to_fronts({});
            return;
        }
    }
    front_rebuild(digest);
    // Shared endpoints preserve identity on a one-cell advance. The six
    // incident sides replace a tree lookup per cell and one per exact side.
    static thread_local std::vector<int32_t> sides;
    auto next = connected(*this, digest, sides, contact_wars);
    std::vector<std::map<size_t, int64_t>> overlap(_fronts.size());
    std::vector<std::tuple<int64_t, size_t, size_t>> matches;
    for (size_t i = 0; i < _fronts.size(); ++i) {
        const auto &old = _fronts[i];
        for (auto key : old.edges) {
            for (int32_t cell : {int32_t(key / 6), _terrain.neighbors[key]}) {
                int32_t seen[6];
                int count = 0;
                for (int dir = 0; dir < 6; ++dir) {
                    const auto row = std::abs(sides[size_t(cell) * 6 + dir]);
                    if (!row || next[row - 1].war != old.war || std::find(seen, seen + count, row) != seen + count) continue;
                    seen[count++] = row;
                    overlap[i][row - 1] += sides[key] == row ? 4 : 1;
                }
            }
        }
        for (auto [j, score] : overlap[i]) matches.emplace_back(-score, i, j);
    }
    // Clear only written sides before this thread can inspect another world.
    for (const auto &f : next) for (auto key : f.edges) {
        sides[key] = 0;
        sides[reverse_key(_terrain, key)] = 0;
    }
    std::sort(matches.begin(), matches.end());
    std::vector<bool> claimed(_fronts.size(), false), inherited(next.size(), false);
    auto inherit_focus = [&](MilitaryFront &child, const MilitaryFront &parent, int side, bool survivor) {
        const auto cell = parent.objective[side];
        child.objective[side] = -1;
        child.objective_notice[side] = survivor ? parent.objective_notice[side] : MilitaryFront::NONE;
        if (cell < 0) return;
        if (child.faces(side, cell, _terrain.neighbors)) child.objective[side] = cell;
        else child.objective_notice[side] = MilitaryFront::INVALIDATED;
    };
    for (auto [score, i, j] : matches) {
        auto &front = next[j];
        if (!inherited[j]) {
            for (int side : {0, 1}) {
                inherit_focus(front, _fronts[i], side, false);
                front.orders[side] = _fronts[i].orders[side];
            }
            inherited[j] = true;
        }
        if (claimed[i] || front.id) continue;
        front.id = _fronts[i].id;
        // Split main survivor inherits push axis, battle state, score ledger & journal;
        // split siblings inherit orders only and start fresh at 50/50.
        front.push_q16 = _fronts[i].push_q16;
        front.daily_push_delta_q16 = _fronts[i].daily_push_delta_q16;
        front.battle_meter_q16 = _fronts[i].battle_meter_q16;
        front.days_since_battle = _fronts[i].days_since_battle;
        front.last_battle_cell = _fronts[i].last_battle_cell;
        front.last_battle_winner = _fronts[i].last_battle_winner;
        front.last_battle_delta_q16 = _fronts[i].last_battle_delta_q16;
        front.last_battle_losses[0] = _fronts[i].last_battle_losses[0];
        front.last_battle_losses[1] = _fronts[i].last_battle_losses[1];
        front.focus_target_cell[0] = _fronts[i].focus_target_cell[0];
        front.focus_target_cell[1] = _fronts[i].focus_target_cell[1];
        front.posture = _fronts[i].posture;
        front.score_battle_q16 = _fronts[i].score_battle_q16;
        front.score_occupation_q16 = _fronts[i].score_occupation_q16;
        front.losses[0] = _fronts[i].losses[0];
        front.losses[1] = _fronts[i].losses[1];
        front.cells_captured[0] = _fronts[i].cells_captured[0];
        front.cells_captured[1] = _fronts[i].cells_captured[1];
        front.control_today = _fronts[i].control_today;
        front.journal = std::move(_fronts[i].journal);
        claimed[i] = true;
    }
    std::vector<uint64_t> newly_opened;
    for (size_t j = 0; j < next.size(); ++j) {
        auto &f = next[j];
        if (!f.id) {
            f.id = _next_front_id++;
            if (!inherited[j]) newly_opened.push_back(f.id);
        }
    }
    // Preserve an unacknowledged notice only on the surviving identity. In a
    // simultaneous split and merge, compare against the actual ID donor, not
    // the first candidate (its ID may have been claimed by another child).
    for (auto [score, i, j] : matches) {
        auto &f = next[j];
        if (f.id != _fronts[i].id) continue;
        for (int side : {0, 1}) {
            inherit_focus(f, _fronts[i], side, true);
            f.orders[side] = _fronts[i].orders[side];
            f.manual_order[side] = _fronts[i].manual_order[side];
            f.merged_from[side] = _fronts[i].merged_from[side];
        }
    }
    for (auto [score, i, j] : matches) {
        auto &f = next[j];
        // All candidate children already have donors. Credit this history
        // once to its best overlap, even when other children share a vertex.
        if (claimed[i]) continue;
        // Merge: absorb absorbed front's score ledger & blend push axis by edge weight.
        const int64_t w_keep = std::max<int64_t>(1, int64_t(f.edges.size()));
        const int64_t w_add = std::max<int64_t>(1, int64_t(_fronts[i].edges.size()));
        f.push_q16 = int32_t((int64_t(f.push_q16) * w_keep + int64_t(_fronts[i].push_q16) * w_add) / (w_keep + w_add));
        f.battle_meter_q16 = std::max(f.battle_meter_q16, _fronts[i].battle_meter_q16);
        f.score_battle_q16 = int32_t(std::clamp<int64_t>(int64_t(f.score_battle_q16) + _fronts[i].score_battle_q16, -40 * MILITARY_Q16, 40 * MILITARY_Q16));
        f.score_occupation_q16 = int32_t(std::clamp<int64_t>(int64_t(f.score_occupation_q16) + _fronts[i].score_occupation_q16, -60 * MILITARY_Q16, 60 * MILITARY_Q16));
        f.losses[0] += _fronts[i].losses[0];
        f.losses[1] += _fronts[i].losses[1];
        f.cells_captured[0] += _fronts[i].cells_captured[0];
        f.cells_captured[1] += _fronts[i].cells_captured[1];
        f.control_today += _fronts[i].control_today;
        merge_history(f,_fronts[i]);
        for (int side : {0,1}) {
            if (f.objective[side] < 0 && _fronts[i].objective_notice[side] == MilitaryFront::SECURED)
                f.objective_notice[side] = MilitaryFront::SECURED;
        }
        claimed[i] = true;
        for (int side : {0, 1})
            if (f.objective[side] != _fronts[i].objective[side] ||
                f.orders[side] != _fronts[i].orders[side]) f.merged_from[side] = _fronts[i].id;
    }
    std::map<uint64_t, std::vector<MilitaryCorps *>> assigned;
    for (auto &row : _corps) if (row.front) assigned[row.front].push_back(&row);
    for (size_t i = 0; i < _fronts.size(); ++i) {
        auto &old = _fronts[i];
        auto *war = find_war(old.war);
        if (overlap[i].empty()) {
            // Immediate conclusion: archive front ledger into its war, no ghost shell.
            if (war) {
                war->archived_battle_q16 = int32_t(std::clamp<int64_t>(
                    int64_t(war->archived_battle_q16) + old.score_battle_q16, -40 * MILITARY_Q16, 40 * MILITARY_Q16));
                war->archived_occupation_q16 = int32_t(std::clamp<int64_t>(
                    int64_t(war->archived_occupation_q16) + old.score_occupation_q16, -60 * MILITARY_Q16, 60 * MILITARY_Q16));
            }
            const auto group = assigned.find(old.id);
            if (group != assigned.end()) {
                for (auto *member : group->second) {
                    member->front = 0;
                    member->manual_front = false;
                    if (!war || !war->active) member->recalling = true;
                    else member->activity = CORPS_IDLE;
                }
            }
            continue;
        }
        const auto group = assigned.find(old.id);
        if (group == assigned.end()) continue;
        for (auto *member : group->second) {
            auto &row = *member;
            if (!war || !war->active) { row.front = 0; row.recalling = true; continue; }
            if (overlap[i].size() == 1) {
                row.front = next[overlap[i].begin()->first].id;
                continue;
            }
            // Each occupied origin votes with actual heads for its cheapest
            // reachable successor. Shared landing cells credit every incident
            // child. In-transit replacements follow the corps, not vice versa.
            const bool left = row.country == war->attacker_handle;
            std::map<int32_t, std::vector<size_t>> landing;
            for (const auto &pair : overlap[i]) {
                for (auto key : next[pair.first].edges) {
                    auto &children = landing[left ? int32_t(key / 6) : _terrain.neighbors[key]];
                    if (children.empty() || children.back() != pair.first) children.push_back(pair.first);
                }
            }
            std::vector<int32_t> goals;
            for (const auto &entry : landing) goals.push_back(entry.first);
            std::map<int32_t, std::pair<int32_t, int64_t>> origins;
            for (auto handle : row.armies) {
                int32_t slot = -1;
                if (!resolve_army(handle, slot)) continue;
                auto &origin = origins[_armies.cell[slot]];
                origin.first = slot;
                origin.second += _armies.cached_headcount[slot];
            }
            std::map<size_t, int64_t> supported;
            for (const auto &[cell, origin] : origins) {
                if (goals.empty()) break;
                std::vector<int32_t> path;
                if (!find_path(origin.first, goals.front(), digest, path, true, &goals)) continue;
                for (auto child : landing.at(path.empty() ? cell : path.back())) supported[child] += origin.second;
            }
            uint64_t successor = 0;
            std::tuple<int64_t, bool, int64_t, int64_t, uint64_t> best;
            for (auto [j, score] : overlap[i]) {
                const auto &f = next[j];
                int64_t distance = 0;
                for (const auto &entry : origins) {
                    int32_t nearest = INT32_MAX;
                    for (auto key : f.edges) {
                        const auto cell = left ? int32_t(key / 6) : _terrain.neighbors[key];
                        nearest = std::min(nearest, cell_distance(entry.first, cell));
                    }
                    distance += nearest;
                }
                const auto focus = old.objective[left ? 0 : 1];
                const bool misses = focus >= 0 && !f.faces(left ? 0 : 1, focus, _terrain.neighbors);
                auto rank = std::make_tuple(-supported[j], misses, distance, -score, f.id);
                if (!successor || rank < best) { best = rank; successor = f.id; }
            }
            row.front = successor;
            if (!successor) row.manual_front = false;
            if (!successor) row.activity = CORPS_CONTACT_LOST;
        }
    }
    std::sort(next.begin(), next.end(), [](const auto &a, const auto &b) { return a.id < b.id; });
    _fronts = std::move(next);
    rebuild_front_topology(_fronts, _terrain);
    attach_engaging_corps_to_fronts(newly_opened);
}

void MilitaryCore::attach_engaging_corps_to_fronts(const std::vector<uint64_t> &newly_opened) {
    if (_fronts.empty()) return;
    auto is_new = [&](uint64_t fid) {
        return std::find(newly_opened.begin(), newly_opened.end(), fid) != newly_opened.end();
    };
    for (auto &row : _corps) {
        if (row.is_template || row.closing || row.recalling || row.front) continue;
        const int32_t owner = country_slot_for_handle(row.country);
        if (owner < 0) continue;
        MilitaryFront *matched = nullptr;
        for (auto handle : row.armies) {
            int32_t s = -1;
            if (!resolve_army(handle, s)) continue;
            const int32_t eng_idx = _armies.engagement[s];
            if (eng_idx >= 0 && size_t(eng_idx) < _engagements.size() && _engagements[eng_idx].active) {
                const auto &e = _engagements[eng_idx];
                const auto *war = find_war_const(e.war_id);
                if (!war || !war->active) continue;
                if (war->attacker_slot != owner && war->defender_slot != owner) continue;
                for (auto &f : _fronts) {
                    if (f.war != e.war_id || (row.assigned_war && row.assigned_war != f.war)) continue;
                    for (uint32_t key : f.edges) {
                        const int32_t x = int32_t(key / 6), y = _terrain.neighbors[key];
                        if ((x == e.cell_a && y == e.cell_b) || (x == e.cell_b && y == e.cell_a)) {
                            matched = &f;
                            break;
                        }
                    }
                    if (matched) break;
                }
                if (matched) break;
            }
            const bool contacted_today =
                std::find(_corps_contact_armies_today.begin(), _corps_contact_armies_today.end(), handle) !=
                _corps_contact_armies_today.end();
            if (contacted_today || row.opening != 0) {
                const int32_t cell = _armies.cell[s];
                for (auto &f : _fronts) {
                    if (row.assigned_war && row.assigned_war != f.war) continue;
                    if (!contacted_today && !is_new(f.id)) continue;
                    const auto *war = find_war_const(f.war);
                    if (!war || !war->active) continue;
                    if (war->attacker_slot != owner && war->defender_slot != owner) continue;
                    const bool left = (war->attacker_slot == owner);
                    for (uint32_t key : f.edges) {
                        const int32_t ours = left ? int32_t(key / 6) : _terrain.neighbors[key];
                        if (ours == cell) {
                            matched = &f;
                            break;
                        }
                    }
                    if (matched) break;
                }
                if (matched) break;
            }
        }
        if (!matched) continue;
        row.front = matched->id;
        row.opening = 0;
    }
}
} // namespace pk
