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
        if (!core.army_lane_pending(slot) && army.engagement[slot] < 0) {
            if (army.cell[slot] == target) {
                army.path_len[slot] = army.path_cursor[slot] = 0;
                army.target_cell[slot] = -1;
                army.mission[slot] = MILITARY_MISSION_NONE;
                row.armies.push_back(handle);
                continue;
            }
            if (army.target_cell[slot] != target || army.path_cursor[slot] >= army.path_len[slot]) {
                army.path_len[slot] = army.path_cursor[slot] = 0;
                army.target_cell[slot] = -1;
                std::vector<int32_t> route;
                if (core.find_path(slot, target, digest, route)) {
                    core.assign_path(slot, route);
                    army.target_cell[slot] = target;
                }
            }
        }
        row.incoming[keep++] = handle;
    }
    row.incoming.resize(keep);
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
        if (!core.find_path(slot, target, digest, route)) {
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

void MilitaryCore::settle_corps_embark(int32_t slot, int64_t committed) {
    const auto pending = army_lane_pending(slot);
    if (committed >= pending || !corps_member(army_handle(slot))) return;
    int64_t left = pending - std::max<int64_t>(0, committed);
    const int32_t cell = _armies.cell[slot];
    military_for_each_lot(*this, MILITARY_LOT_ARMY, slot, [&](int32_t src) {
        const auto count = std::min(left, _lots.count[src]);
        if (count <= 0) return;
        const int32_t dest = lot_find_or_create(MILITARY_LOT_GARRISON, cell,
            _lots.country_slot[src], _lots.unit_type[src], _lots.equip_quality_q8[src],
            _lots.kit_q16[src], _lots.partial_equipment[src]);
        if (dest < 0) return;
        _lots.count[src] -= count;
        _lots.count[dest] += count;
        left -= count;
    });
    refresh_army_cache(slot);
    if (!_armies.cached_headcount[slot]) destroy_army(slot);
}

void MilitaryCore::run_corps_reinforcement(const MilitaryWorldDigest &digest) {
    if (_corps.empty()) return;
    using Key = std::pair<int32_t, int32_t>; // owner, unit
    std::map<Key, std::vector<Need>> needs;
    for (auto &row : _corps) {
        if (row.is_template) continue;
        advance_batches(*this, row, digest);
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
        int64_t supply = std::min(limit, _lots.count[i] - locked);
        for (int priority = 2; supply > 0 && priority >= 0; --priority) {
            auto &group = found->second;
            int64_t total = 0;
            for (const auto &n : group) if (n.row->priority == priority) total += n.missing;
            if (!total) continue;
            const int64_t pool = std::min(total, supply);
            int64_t remainder = pool;
            for (auto &n : group) if (n.row->priority == priority) {
                n.share = mil::mul_div(pool, n.missing, total);
                remainder -= n.share;
            }
            for (auto &n : group) {
                if (n.row->priority != priority || !n.missing) continue;
                if (remainder && n.share < n.missing) { ++n.share; --remainder; }
                if (!n.share || !embark(*this, *n.row, i, n.share, digest)) continue;
                n.missing -= n.share;
                supply -= n.share;
                limit -= n.share;
            }
        }
    }
}
} // namespace pk
