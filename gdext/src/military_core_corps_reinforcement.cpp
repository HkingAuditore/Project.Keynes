#include "military_core.h"
#include "military_core_internal.h"
#include "military_core_training_reservations.h"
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

// Old saves may contain several settled bodies. Keep the original command
// identity and bring the other lanes back through the existing return path.
int32_t rendezvous(const MilitaryCore &core, const MilitaryCorps &row) {
    int32_t slot = -1;
    for (const auto *list : {&row.armies, &row.incoming})
        if (!list->empty() && core.resolve_army(list->front(), slot)) return core.armies().cell[slot];
    return row.transfers.empty() ? -1 : row.transfers.front().cell;
}

void advance_batches(MilitaryCore &core, MilitaryCorps &row, const MilitaryWorldDigest &digest) {
    if (row.armies.size() > 1) {
        row.regrouping += uint32_t(row.armies.size() - 1);
        row.incoming.insert(row.incoming.end(), row.armies.begin() + 1, row.armies.end());
        row.armies.resize(1);
    }
    if (row.incoming.empty()) return;
    auto &army = core._armies;
    const auto pending = row.incoming;
    for (auto handle : pending) {
        int32_t slot = -1;
        if (!core.resolve_army(handle, slot) || core.army_lane_pending(slot) || army.engagement[slot] >= 0 ||
            !row.returns.empty()) continue;
        const auto target = rendezvous(core, row);
        if (core.exploration_is_live_for_army(slot)) core.cancel_exploration_task(slot, MILITARY_EXPLORATION_RESULT_CANCELLED);
        if (army.cell[slot] != target) {
            if (army.target_cell[slot] == target && army.path_cursor[slot] < army.path_len[slot]) continue;
            std::vector<int32_t> path;
            army.path_cursor[slot] = army.path_len[slot] = 0;
            army.target_cell[slot] = -1;
            if (core.find_path(slot, target, digest, path, true)) {
                core.assign_path(slot, path);
                army.target_cell[slot] = target;
            }
            continue;
        }
        int32_t body = -1;
        if (row.armies.empty()) {
            row.armies.push_back(handle);
            if (!row.remove_incoming(handle)) row.joined_today += army.cached_headcount[slot];
        } else if (core.resolve_army(row.armies.front(), body) && army.engagement[body] < 0 && !core.army_lane_pending(body)) {
            if (!row.remove_incoming(handle)) row.joined_today += army.cached_headcount[slot];
            core.absorb_corps_body(body, slot);
        }
    }
}

#include "military_core_transfers.inc"

// Old saves and templates may still mix service types. The largest one stays
// (ties: standing, then conscript); the others leave through the return path.
void keep_one_service(const MilitaryCore &core, MilitaryCorps &row) {
    if (row.quotas.size() <= 2) return;
    for (auto handle : row.armies) {
        int32_t slot = -1;
        if (core.resolve_army(handle, slot) && core.armies().engagement[slot] >= 0) return;
    }
    const auto rank = [&](size_t i) {
        const auto &type = core.catalog().units[size_t(row.quotas[i])];
        return std::make_tuple(row.quotas[i + 1], !type.mobilized, !type.is_default_militia);
    };
    size_t best = 0;
    for (size_t i = 2; i + 1 < row.quotas.size(); i += 2)
        if (rank(i) > rank(best)) best = i;
    row.quotas = {row.quotas[best], row.quotas[best + 1]};
}

// A shrinking formation keeps custody until its return receipt. A remote
// formation must reach a populated, controlled home cell before unloading.
void plan_corps_returns(MilitaryCore &core, MilitaryCorps &row, const MilitaryWorldDigest &digest,
                        int64_t &remaining_heads, int64_t &remaining_establishment) {
    auto &army = core._armies;
    std::vector<int64_t> keep(core.catalog().units.size(), 0);
    for (size_t i = 0; i < row.quotas.size(); i += 2) {
        const auto quota = core.quota_heads(row, i);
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
    if (target >= 0) return book_transfer(core, row, src, count, target, digest);
    const auto slot = core.create_army(owner, home);
    if (slot < 0) return false;
    const auto dest = core.lot_find_or_create(MILITARY_LOT_ARMY, slot, owner,
        lots.unit_type[src], lots.equip_quality_q8[src], lots.kit_q16[src], lots.partial_equipment[src]);
    if (dest < 0) { core.destroy_army(slot); return false; }
    lots.count[src] -= count;
    lots.condition_q16[dest] = lots.condition_q16[src];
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

bool MilitaryCore::corps_holds_other_service(const MilitaryCorps &row) const {
    if (row.quotas.size() > 2) return true;
    if (row.quotas.empty()) return false;
    const int32_t unit = row.quotas[0];
    for (const auto &move : row.transfers)
        if (move.heads > 0 && move.unit != unit) return true;
    bool other = false;
    for (const auto *list : {&row.armies, &row.incoming}) {
        for (auto handle : *list) {
            int32_t slot = -1;
            if (!resolve_army(handle, slot)) continue;
            military_for_each_lot(*this, MILITARY_LOT_ARMY, slot, [&](int32_t lot) {
                other |= _lots.count[lot] > 0 && _lots.unit_type[lot] != unit;
            });
        }
    }
    return other;
}

static void return_to_post(MilitaryCore &core, int32_t slot, int32_t cell, int64_t left,
                           const MilitaryCorps *row = nullptr) {
    auto &lots = core._lots;
    std::vector<int64_t> keep(core.catalog().units.size(), 0);
    if (row) {
        for (size_t i = 0; i < row->quotas.size(); i += 2)
            keep[row->quotas[i]] = core.quota_heads(*row, i);
    }
    // Return excess types first. A national stand-down can also reduce filled quotas.
    for (int pass = 0; pass < 2 && left > 0; ++pass) {
        military_for_each_lot(core, MILITARY_LOT_ARMY, slot, [&](int32_t src) {
            if (left <= 0) return;
            auto &limit = keep[lots.unit_type[src]];
            const auto retained = pass ? 0 : std::min(limit, lots.count[src]);
            limit -= retained;
            const auto count = std::min(left, lots.count[src] - retained);
            if (count <= 0) return;
            const int32_t dest = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell,
                lots.country_slot[src], lots.unit_type[src], lots.equip_quality_q8[src],
                lots.kit_q16[src], lots.partial_equipment[src]);
            if (dest < 0) return;
            const auto held = lots.count[dest];
            lots.condition_q16[dest] = int32_t((held * lots.condition_q16[dest] + count * lots.condition_q16[src]) / (held + count));
            lots.count[src] -= count;
            lots.count[dest] += count;
            left -= count;
        });
    }
    core.refresh_army_cache(slot);
    if (!core._armies.cached_headcount[slot]) core.destroy_army(slot);
}

bool MilitaryCore::settle_transfer(const MilitaryIntentReceipt &receipt) {
    if (uint32_t(receipt.source_id) != UINT32_MAX) return false;
    for (auto &row : _corps) {
        auto &moves = row.transfers;
        auto it = std::find_if(moves.begin(), moves.end(), [&](const auto &m) { return m.lane == receipt.source_id; });
        if (it == moves.end()) continue;
        const bool boarding = receipt.kind == MILITARY_INTENT_ARMY_EMBARK;
        if (it->cell != receipt.cell || it->phase != (boarding ? MilitaryTransfer::BOARDING : MilitaryTransfer::RETURNING)) return true;
        const int64_t accepted = receipt.ok ? std::clamp<int64_t>(receipt.committed_count, 0, it->heads) : 0;
        const auto returned = boarding ? it->heads - accepted : accepted;
        if (returned) deposit_transfer(*this, *it, country_slot_for_handle(row.country), MILITARY_LOT_GARRISON, it->cell, returned);
        it->heads -= returned;
        it->phase = MilitaryTransfer::TRAVELLING;
        if (!it->heads) moves.erase(it);
        return true;
    }
    return true;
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
        if (receipt.ok && count > 0) return_to_post(*this, slot, receipt.cell, count, &row);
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
        return row.closing && row.armies.empty() && row.incoming.empty() && row.transfers.empty();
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
        for (size_t i = 0; i < row.quotas.size(); i += 2) cap.establishment += quota_heads(row, i);
        cap.heads = std::min(cap.establishment, _policies[owner].effective_target);
    }
    for (auto &row : _corps) {
        keep_one_service(*this, row);
        if (row.is_template) continue;
        row.joined_today = 0;
        if (!row.closing) advance_batches(*this, row, digest);
        advance_transfers(*this, row, digest);
        if (!row.closing) prepare_corps_orders(row, digest);
        Ceiling normal;
        auto reduction = reductions.find(row.country);
        auto &cap = reduction == reductions.end() ? normal : reduction->second;
        plan_corps_returns(*this, row, digest, cap.heads, cap.establishment);
        // Returned cohorts must remain available for the next discharge sample.
        if (reduction != reductions.end()) continue;
        const auto owner = country_slot_for_handle(row.country);
        // The old service leaves completely before the new one boards.
        if (owner < 0 || row.quotas.empty() || corps_holds_other_service(row)) continue;
        std::vector<int64_t> held(_catalog.units.size(), 0);
        for (const auto &move : row.transfers) held[move.unit] += move.heads;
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
            const int64_t gap = quota_heads(row, i) - held[unit];
            if (gap > 0) needs[{owner, unit}].push_back({&row, gap});
        }
    }
    if (needs.empty()) return;
    // Reserve trainees exactly once per cell and type. Only posted soldiers
    // backed by the current economic cohort may leave their garrison.
    const mil::TrainingReservations reservations(*this);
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
        const auto locked = reservations.reserved(i);
        const auto posted = digest.cell_soldiers[cell];
        auto &limit = available.emplace(cell, posted).first->second;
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
