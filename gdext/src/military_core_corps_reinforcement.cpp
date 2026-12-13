#include "military_core.h"
#include "military_core_internal.h"
#include <algorithm>
#include <map>
#include <tuple>

namespace pk {
namespace {
struct Need {
    MilitaryCorps *row;
    int64_t missing;
    int64_t share = 0;
};

// The first settled formation is the rendezvous, not the recipient. If it
// vanishes the next surviving formation becomes the rendezvous automatically.
int32_t rendezvous(const MilitaryCore &core, const MilitaryCorps &row) {
    for (const auto *list : {&row.armies, &row.incoming}) {
        for (auto handle : *list) {
            int32_t slot = -1;
            if (core.resolve_army(handle, slot)) return core.armies().cell[slot];
        }
    }
    return -1;
}

void advance_batches(MilitaryCore &core, MilitaryCorps &row, const MilitaryWorldDigest &digest) {
    const int32_t target = rendezvous(core, row);
    auto &army = core._armies;
    size_t keep = 0;
    for (auto handle : row.incoming) {
        int32_t slot = -1;
        if (!core.resolve_army(handle, slot)) continue;
        if (!core.army_lane_pending(slot) && army.engagement[slot] < 0 &&
            std::none_of(row.returns.begin(), row.returns.end(), [handle](const auto &m) { return m.army == handle; })) {
            if (army.cell[slot] == target) {
                army.path_len[slot] = army.path_cursor[slot] = 0;
                army.target_cell[slot] = -1;
                army.mission[slot] = MILITARY_MISSION_NONE;
                row.joined_today += army.cached_headcount[slot];
                row.armies.push_back(handle);
                continue;
            }
            if (army.target_cell[slot] != target || army.path_cursor[slot] >= army.path_len[slot]) {
                army.path_len[slot] = army.path_cursor[slot] = 0;
                army.target_cell[slot] = -1;
                std::vector<int32_t> route;
                if (core.find_path(slot, target, digest, route, true)) {
                    core.assign_path(slot, route);
                    army.target_cell[slot] = target;
                }
            }
        }
        row.incoming[keep++] = handle;
    }
    row.incoming.resize(keep);
}

// A shrinking formation keeps custody until its return receipt. A remote
// formation must reach a populated, controlled home cell before unloading.
void plan_corps_returns(MilitaryCore &core, MilitaryCorps &row, const MilitaryWorldDigest &digest,
                        int64_t &remaining_heads, int64_t &remaining_establishment) {
    auto &army = core._armies;
    std::vector<int64_t> keep(core.catalog().units.size(), 0);
    for (size_t i = 0; i < row.quotas.size(); i += 2) {
        const auto quota = row.quotas[i + 1];
        // During stand-down apportion a temporary ceiling in stable corps/unit
        // order. Carry the remainder so rounding never destroys the final seat.
        auto &limit = keep[row.quotas[i]];
        limit = quota;
        if (remaining_establishment > 0) {
            limit = mil::mul_div(remaining_heads, quota, remaining_establishment);
            remaining_heads -= limit;
            remaining_establishment -= quota;
        }
    }
    const int32_t owner = core.country_slot_for_handle(row.country);
    if (row.armies.empty() && row.incoming.empty()) return;
    auto friendly = [&](int32_t cell) {
        return size_t(cell) < digest.cell_owner_slot.size() && digest.cell_owner_slot[cell] == owner &&
            size_t(cell) < digest.cell_population.size() && digest.cell_population[cell] > 0 &&
            (core.controller_of(cell) < 0 || core.controller_of(cell) == owner);
    };
    for (const auto *list : {&row.armies, &row.incoming}) {
        for (auto handle : *list) {
            int32_t slot = -1;
            if (!core.resolve_army(handle, slot)) continue;
            int64_t excess = 0;
            military_for_each_lot(core, MILITARY_LOT_ARMY, slot, [&](int32_t lot) {
                auto &left = keep[core._lots.unit_type[lot]];
                const int64_t held = std::min(left, core._lots.count[lot]);
                left -= held;
                excess += core._lots.count[lot] - held;
            });
            if (!excess || army.engagement[slot] >= 0 || core.army_lane_pending(slot) ||
                std::any_of(row.returns.begin(), row.returns.end(),
                    [handle](const auto &move) { return move.army == handle; })) continue;
            const int32_t cell = army.cell[slot];
            if (!friendly(cell)) {
                if (friendly(army.target_cell[slot]) && army.path_cursor[slot] < army.path_len[slot]) continue;
                army.path_len[slot] = army.path_cursor[slot] = 0;
                army.target_cell[slot] = -1;
                std::vector<int32_t> candidates;
                for (int32_t to = 0; to < core.terrain().cell_count; ++to)
                    if (friendly(to)) candidates.push_back(to);
                std::vector<int32_t> path;
                if (!candidates.empty() && core.find_path(slot, candidates.front(), digest, path, true,
                        candidates.size() > 1 ? &candidates : nullptr) && !path.empty()) {
                    army.target_cell[slot] = path.back();
                    core.assign_path(slot, path);
                }
                continue;
            }
            army.path_len[slot] = army.path_cursor[slot] = 0;
            army.mission[slot] = MILITARY_MISSION_NONE;
            army.target_cell[slot] = -1;
            row.returns.push_back({handle, cell, excess});
            core.emit_army_lane_intent(MILITARY_INTENT_ARMY_DISEMBARK, slot, cell, excess);
        }
    }
}

// A batch owns a single quality-preserving lot and a real Economy lane. Do
// not move it until the D+1 receipt has confirmed custody of the cohort.
bool embark(MilitaryCore &core, MilitaryCorps &row, size_t src, int64_t count,
            const MilitaryWorldDigest &digest) {
    auto &lots = core._lots;
    const auto home = lots.location[src], owner = lots.country_slot[src];
    const auto target = rendezvous(core, row);
    const auto slot = core.create_army(owner, home);
    if (slot < 0) return false;
    if (target >= 0 && target != home) {
        std::vector<int32_t> route;
        if (!core.find_path(slot, target, digest, route, true)) {
            core.destroy_army(slot);
            return false;
        }
    }
    const auto dest = core.lot_find_or_create(MILITARY_LOT_ARMY, slot, owner,
        lots.unit_type[src], lots.equip_quality_q8[src], lots.kit_q16[src], lots.partial_equipment[src]);
    if (dest < 0) { core.destroy_army(slot); return false; }
    lots.count[src] -= count;
    lots.count[dest] += count;
    core._armies.reinforce_enabled[slot] = 0;
    core.refresh_army_cache(slot);
    row.incoming.push_back(core.army_handle(slot));
    core.emit_army_lane_intent(MILITARY_INTENT_ARMY_EMBARK, slot, home, count);
    return true;
}
} // namespace

bool MilitaryCore::corps_member(uint64_t handle) const {
    if (!handle) return false;
    for (const auto &row : _corps)
        for (const auto *list : {&row.armies, &row.incoming})
            if (std::find(list->begin(), list->end(), handle) != list->end()) return true;
    return false;
}

static void return_to_post(MilitaryCore &core, int32_t slot, int32_t cell, int64_t left) {
    military_for_each_lot(core, MILITARY_LOT_ARMY, slot, [&](int32_t src) {
        const auto count = std::min(left, core._lots.count[src]);
        if (count <= 0) return;
        const int32_t dest = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell,
            core._lots.country_slot[src], core._lots.unit_type[src], core._lots.equip_quality_q8[src],
            core._lots.kit_q16[src], core._lots.partial_equipment[src]);
        if (dest < 0) return;
        core._lots.count[src] -= count;
        core._lots.count[dest] += count;
        left -= count;
    });
    core.refresh_army_cache(slot);
    if (!core._armies.cached_headcount[slot]) core.destroy_army(slot);
}

void MilitaryCore::settle_corps_return(const MilitaryIntentReceipt &receipt) {
    int32_t slot = -1;
    if (!resolve_army(receipt.source_id, slot)) return;
    if (_armies.scout[slot] == SCOUT_RETURN_PENDING && receipt.cell == _armies.cell[slot]) {
        _armies.scout[slot] = SCOUT_READY;
        if (receipt.ok && receipt.committed_count == 1) return_to_post(*this, slot, receipt.cell, 1);
        return;
    }
    for (auto &row : _corps) {
        auto it = std::find_if(row.returns.begin(), row.returns.end(), [&](const auto &move) {
            return move.army == receipt.source_id && move.cell == receipt.cell;
        });
        if (it == row.returns.end()) continue;
        const auto count = std::min(it->count, receipt.committed_count);
        row.returns.erase(it);
        if (receipt.ok && count > 0) return_to_post(*this, slot, receipt.cell, count);
        return;
    }
}

void MilitaryCore::settle_corps_embark(int32_t slot, int64_t committed) {
    const auto pending = army_lane_pending(slot);
    if (committed >= pending || (!_armies.scout[slot] && !corps_member(army_handle(slot)))) return;
    return_to_post(*this, slot, _armies.cell[slot], pending - std::max<int64_t>(0, committed));
}

void MilitaryCore::run_corps_reinforcement(const MilitaryWorldDigest &digest) {
    if (_corps.empty()) return;
    _corps.erase(std::remove_if(_corps.begin(), _corps.end(), [](const auto &row) {
        return row.closing && row.armies.empty() && row.incoming.empty();
    }), _corps.end());
    using Key = std::pair<int32_t, int32_t>; // owner, unit
    std::map<Key, std::vector<Need>> needs;
    struct Ceiling { int64_t heads = 0, establishment = 0; };
    std::map<uint64_t, Ceiling> reductions;
    for (const auto &row : _corps) {
        if (row.is_template || row.closing) continue;
        const auto owner = country_slot_for_handle(row.country);
        if (owner < 0 || !_policies[owner].demobilizing) continue;
        auto &cap = reductions[row.country];
        for (size_t i = 1; i < row.quotas.size(); i += 2) cap.establishment += row.quotas[i];
        cap.heads = std::min(cap.establishment, _policies[owner].effective_target);
    }
    for (auto &row : _corps) {
        if (row.is_template) continue;
        row.joined_today = 0;
        if (!row.closing) advance_batches(*this, row, digest);
        if (!row.closing) prepare_corps_orders(row, digest);
        Ceiling normal;
        auto reduction = reductions.find(row.country);
        auto &cap = reduction == reductions.end() ? normal : reduction->second;
        plan_corps_returns(*this, row, digest, cap.heads, cap.establishment);
        // Returned cohorts must remain available for the next discharge sample.
        if (reduction != reductions.end()) continue;
        const auto owner = country_slot_for_handle(row.country);
        if (owner < 0 || row.quotas.empty()) continue;
        std::vector<int64_t> held(_catalog.units.size(), 0);
        for (const auto *list : {&row.armies, &row.incoming}) {
            for (auto handle : *list) {
                int32_t slot = -1;
                if (!resolve_army(handle, slot)) continue;
                military_for_each_lot(*this, MILITARY_LOT_ARMY, slot, [&](int32_t lot) {
                    held[_lots.unit_type[lot]] += _lots.count[lot];
                });
            }
        }
        for (size_t i = 0; i < row.quotas.size(); i += 2) {
            const auto unit = row.quotas[i];
            if (!mil::unlocked(digest, owner, _catalog.units[unit].unlock_bit)) continue;
            const int64_t gap = row.quotas[i + 1] - held[unit];
            if (gap > 0) needs[{owner, unit}].push_back({&row, gap});
        }
    }
    if (needs.empty()) return;
    // Reserve trainees exactly once per cell and type. Only posted soldiers
    // backed by the current economic cohort may leave their garrison.
    std::map<std::tuple<int32_t, int32_t, int32_t>, int64_t> reserved;
    for (const auto &order : _training)
        reserved[{order.cell, order.country_slot, order.from_unit}] += order.count;
    struct Source { size_t lot; int64_t free; };
    std::map<Key, std::vector<Source>> sources;
    std::map<int32_t, int64_t> available;
    for (size_t i = 0; i < _lots.active.size(); ++i) {
        if (!_lots.active[i] || _lots.location_kind[i] != MILITARY_LOT_GARRISON || _lots.count[i] <= 0) continue;
        const auto cell = _lots.location[i], owner = _lots.country_slot[i];
        const int32_t unit = _lots.unit_type[i];
        auto found = needs.find({owner, unit});
        if (found == needs.end() || size_t(cell) >= digest.cell_soldiers.size() ||
            size_t(cell) >= digest.cell_owner_slot.size() || digest.cell_owner_slot[cell] != owner ||
            (controller_of(cell) >= 0 && controller_of(cell) != owner)) continue;
        auto &training = reserved[{cell, owner, unit}];
        const auto locked = std::min(training, _lots.count[i]);
        training -= locked;
        const auto posted = digest.cell_soldiers[cell];
        auto &limit = available.emplace(cell, posted - std::max<int64_t>(1, posted / 10)).first->second;
        const auto free = std::min(limit, _lots.count[i] - locked);
        if (free <= 0) continue;
        sources[found->first].push_back({i, free});
        // One cell reserve shared across all unit types and qualities.
        limit -= free;
    }
    for (auto &[key, posts] : sources) {
        auto &group = needs.at(key);
        int64_t supply = 0;
        for (const auto &post : posts) supply += post.free;
        for (int priority = 2; supply > 0 && priority >= 0; --priority) {
            int64_t total = 0;
            for (const auto &n : group) if (n.row->priority == priority) total += n.missing;
            if (!total) continue;
            // Round only once for this national pool. Stable corps ids break
            // ties independently of the number or order of garrison lots.
            const int64_t pool = std::min(total, supply);
            int64_t remainder = pool;
            for (auto &n : group) if (n.row->priority == priority) {
                n.share = mil::mul_div(pool, n.missing, total);
                remainder -= n.share;
            }
            size_t first = 0;
            for (auto &n : group) {
                if (n.row->priority != priority) continue;
                if (remainder && n.share < n.missing) { ++n.share; --remainder; }
                while (first < posts.size() && !posts[first].free) ++first;
                for (size_t j = first; j < posts.size() && n.share; ++j) {
                    auto &post = posts[j];
                    const auto take = std::min(post.free, n.share);
                    if (take <= 0 || !embark(*this, *n.row, post.lot, take, digest)) continue;
                    post.free -= take;
                    n.share -= take;
                    supply -= take;
                }
            }
        }
    }
}
} // namespace pk
