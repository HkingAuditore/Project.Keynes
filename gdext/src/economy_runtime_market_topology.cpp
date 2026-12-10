#include "economy_runtime.h"

#include <algorithm>
#include <cstdint>
#include <limits>
#include <string>
#include <unordered_map>
#include <vector>

namespace pk {

int32_t NativeEconomyRuntime::market_anchor_cell(int32_t market) const {
    if (market >= 0 && market < static_cast<int32_t>(_market_anchor_cells.size())) {
        const int32_t anchor = _market_anchor_cells[static_cast<size_t>(market)];
        if (anchor >= 0 && anchor < _cell_count.get()) return anchor;
    }
    if (market >= 0 && static_cast<size_t>(market + 1) < _market_cell_offsets.size() &&
        _market_cell_offsets[static_cast<size_t>(market)] <
            _market_cell_offsets[static_cast<size_t>(market) + 1]) {
        return _market_cells[static_cast<size_t>(
            _market_cell_offsets[static_cast<size_t>(market)])];
    }
    return (market >= 0 && market < _cell_count.get()) ? market : -1;
}

int32_t NativeEconomyRuntime::market_district_id(int32_t market) const {
    if (market >= 0 && market < static_cast<int32_t>(_market_district_ids.size())) {
        return _market_district_ids[static_cast<size_t>(market)];
    }
    return 0;
}

void NativeEconomyRuntime::rebuild_market_merchant_ranges() {
    const int32_t mcount = std::max<int32_t>(0, market_store().market_count.get());
    _market_merchant_offsets.assign(static_cast<size_t>(mcount) + 1U, 0);
    _market_merchant_slots.clear();
    if (mcount <= 0 ||
        _market_cell_offsets.size() != static_cast<size_t>(mcount) + 1U ||
        _merchant_offsets.size() != static_cast<size_t>(_cell_count.get()) + 1U) {
        return;
    }
    _market_merchant_slots.reserve(_merchant_slots.size());
    for (int32_t market = 0; market < mcount; ++market) {
        const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(market)];
        const int32_t c_end = _market_cell_offsets[static_cast<size_t>(market) + 1U];
        for (int32_t k = c_begin; k < c_end; ++k) {
            const int32_t cell = _market_cells[static_cast<size_t>(k)];
            if (cell < 0 || cell >= _cell_count.get()) continue;
            const int32_t m_begin = _merchant_offsets[static_cast<size_t>(cell)];
            const int32_t m_end = _merchant_offsets[static_cast<size_t>(cell) + 1U];
            for (int32_t mi = m_begin; mi < m_end; ++mi) {
                const int32_t slot = _merchant_slots[static_cast<size_t>(mi)];
                if (is_merchant_slot(slot)) {
                    _market_merchant_slots.push_back(slot);
                }
            }
        }
        _market_merchant_offsets[static_cast<size_t>(market) + 1U] =
            static_cast<int32_t>(_market_merchant_slots.size());
    }
}

bool NativeEconomyRuntime::reconcile_market_topology(
        const std::vector<int32_t> &cell_district_id,
        const std::vector<int32_t> &district_ids,
        const std::vector<int32_t> &district_center_cells,
        uint64_t district_topology_hash,
        std::string &error) {
    const int32_t cells = _cell_count.get();
    const int32_t goods = market_store().good_count.get();
    if (cells <= 0 || goods <= 0) {
        _last_district_topology_hash = district_topology_hash;
        return true;
    }
    if (cell_district_id.size() != static_cast<size_t>(cells)) {
        _last_district_topology_hash = district_topology_hash;
        return true;
    }

    // Build deterministic mapping of new markets:
    // 1) Each active district_id (ascending) that owns >= 1 cell gets 1 shared market.
    // 2) Each uncovered cell (district_id <= 0) gets 1 single-cell local market.
    std::unordered_map<int32_t, int32_t> district_center_map;
    const size_t dcount = std::min(district_ids.size(),
                                   district_center_cells.size());
    district_center_map.reserve(dcount * 2U + 1U);
    for (size_t i = 0; i < dcount; ++i) {
        if (district_ids[i] > 0) {
            district_center_map[district_ids[i]] =
                district_center_cells[i];
        }
    }

    std::vector<int32_t> active_district_ids;
    active_district_ids.reserve(dcount);
    for (int32_t c = 0; c < cells; ++c) {
        const int32_t did = cell_district_id[static_cast<size_t>(c)];
        if (did > 0) active_district_ids.push_back(did);
    }
    std::sort(active_district_ids.begin(), active_district_ids.end());
    active_district_ids.erase(
        std::unique(active_district_ids.begin(), active_district_ids.end()),
        active_district_ids.end());

    std::vector<int32_t> new_cell_to_market(static_cast<size_t>(cells), -1);
    std::vector<int32_t> new_market_district_ids;
    std::vector<int32_t> new_market_anchor_cells;
    new_market_district_ids.reserve(static_cast<size_t>(cells));
    new_market_anchor_cells.reserve(static_cast<size_t>(cells));

    std::unordered_map<int32_t, int32_t> district_to_new_market;
    district_to_new_market.reserve(active_district_ids.size() * 2U + 1U);

    if (active_district_ids.empty()) {
        // Pure 1:1 identity layout when no administrative districts exist.
        new_market_district_ids.assign(static_cast<size_t>(cells), 0);
        new_market_anchor_cells.resize(static_cast<size_t>(cells));
        for (int32_t c = 0; c < cells; ++c) {
            new_cell_to_market[static_cast<size_t>(c)] = c;
            new_market_anchor_cells[static_cast<size_t>(c)] = c;
        }
    } else {
        for (int32_t did : active_district_ids) {
            const int32_t new_m =
                static_cast<int32_t>(new_market_district_ids.size());
            district_to_new_market[did] = new_m;
            new_market_district_ids.push_back(did);
            int32_t center = -1;
            auto it = district_center_map.find(did);
            if (it != district_center_map.end() && it->second >= 0 &&
                it->second < cells &&
                cell_district_id[static_cast<size_t>(it->second)] == did) {
                center = it->second;
            }
            new_market_anchor_cells.push_back(center);
        }
        for (int32_t c = 0; c < cells; ++c) {
            const int32_t did = cell_district_id[static_cast<size_t>(c)];
            if (did > 0) {
                const int32_t new_m = district_to_new_market[did];
                new_cell_to_market[static_cast<size_t>(c)] = new_m;
                if (new_market_anchor_cells[static_cast<size_t>(new_m)] < 0) {
                    new_market_anchor_cells[static_cast<size_t>(new_m)] = c;
                }
            } else {
                const int32_t new_m =
                    static_cast<int32_t>(new_market_district_ids.size());
                new_cell_to_market[static_cast<size_t>(c)] = new_m;
                new_market_district_ids.push_back(0);
                new_market_anchor_cells.push_back(c);
            }
        }
    }

    const int32_t old_market_count = market_store().market_count.get();
    const int32_t new_market_count =
        static_cast<int32_t>(new_market_district_ids.size());

    // Fast path: topology unchanged (same market count, identical mapping, anchors & ids).
    bool same_mapping = (old_market_count == new_market_count) &&
        market_store().cell_to_market.size() == static_cast<size_t>(cells) &&
        _market_district_ids == new_market_district_ids &&
        _market_anchor_cells == new_market_anchor_cells;
    if (same_mapping) {
        for (int32_t c = 0; c < cells; ++c) {
            if (market_store().cell_to_market[static_cast<size_t>(c)] !=
                new_cell_to_market[static_cast<size_t>(c)]) {
                same_mapping = false;
                break;
            }
        }
    }
    if (same_mapping) {
        _last_district_topology_hash = district_topology_hash;
        return true;
    }

    // Ensure old market -> cell CSR is up-to-date before splitting.
    if (_market_cell_offsets.size() != static_cast<size_t>(old_market_count) + 1U) {
        if (!rebuild_market_cell_ranges(error)) return false;
    }

    // Per-cell deterministic weights for exact conservation splitting:
    // living population if any cell in old_market has population, else uniform 1.
    std::vector<int64_t> cell_pop(static_cast<size_t>(cells), 0);
    for (int32_t c = 0; c < cells; ++c) {
        int64_t p = 0;
        population_store().for_each_in_cell(c, [&](int32_t slot) {
            p = saturating_add(p, std::max<int64_t>(0, population_store().population[slot]),
                               _saturation_count);
        });
        cell_pop[static_cast<size_t>(c)] = p;
    }

    const size_t new_matrix =
        static_cast<size_t>(new_market_count) * static_cast<size_t>(goods);
    std::vector<int64_t> new_stock(new_matrix, 0);
    std::vector<int64_t> new_demand_ema(new_matrix, 0);
    std::vector<int64_t> price_weighted_sum(new_matrix, 0);
    std::vector<int64_t> price_weight_total(new_matrix, 0);
    std::vector<int64_t> fallback_price_sum(new_matrix, 0);
    std::vector<int64_t> fallback_price_count(new_matrix, 0);
    std::vector<int64_t> shortage_weighted_sum(new_matrix, 0);
    std::vector<int64_t> shortage_weight_total(new_matrix, 0);

    // Step 1 & 2 combined: for every old market, split its goods across its
    // member cells with exact prefix-difference conservation (zero rounding loss),
    // and accumulate directly into each cell's destination new market.
    for (int32_t old_m = 0; old_m < old_market_count; ++old_m) {
        const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(old_m)];
        const int32_t c_end = _market_cell_offsets[static_cast<size_t>(old_m) + 1U];
        const int32_t member_count = c_end - c_begin;
        if (member_count <= 0) continue;

        int64_t total_pop = 0;
        for (int32_t k = c_begin; k < c_end; ++k) {
            total_pop = saturating_add(
                total_pop, cell_pop[static_cast<size_t>(_market_cells[static_cast<size_t>(k)])],
                _saturation_count);
        }
        const bool use_pop = total_pop > 0;
        const int64_t total_weight = use_pop ? total_pop : static_cast<int64_t>(member_count);

        for (int32_t g = 0; g < goods; ++g) {
            const int64_t old_idx = market_store().index(old_m, g);
            const int64_t old_stk = std::max<int64_t>(0, market_store().stock[old_idx]);
            const int64_t old_dem = std::max<int64_t>(0, market_store().demand_ema[old_idx]);
            const int32_t old_prc = market_store().price[old_idx];
            const uint16_t old_sh = market_store().last_shortage_q16[old_idx];

            int64_t prefix_w = 0;
            int64_t dist_stk = 0;
            int64_t dist_dem = 0;
            for (int32_t k = c_begin; k < c_end; ++k) {
                const int32_t cell = _market_cells[static_cast<size_t>(k)];
                const int64_t w = use_pop ? cell_pop[static_cast<size_t>(cell)] : 1;
                prefix_w += w;

                const int64_t next_stk =
                    (k + 1 == c_end)
                        ? old_stk
                        : mul_div_sat(old_stk, prefix_w, total_weight, _saturation_count);
                const int64_t share_stk = std::max<int64_t>(0, next_stk - dist_stk);
                dist_stk = next_stk;

                const int64_t next_dem =
                    (k + 1 == c_end)
                        ? old_dem
                        : mul_div_sat(old_dem, prefix_w, total_weight, _saturation_count);
                const int64_t share_dem = std::max<int64_t>(0, next_dem - dist_dem);
                dist_dem = next_dem;

                const int32_t new_m = new_cell_to_market[static_cast<size_t>(cell)];
                const size_t new_idx =
                    static_cast<size_t>(new_m) * static_cast<size_t>(goods) +
                    static_cast<size_t>(g);
                new_stock[new_idx] =
                    saturating_add(new_stock[new_idx], share_stk, _saturation_count);
                new_demand_ema[new_idx] =
                    saturating_add(new_demand_ema[new_idx], share_dem, _saturation_count);

                if (share_stk > 0) {
                    const int64_t w_qty = std::max<int64_t>(1, share_stk / GOODS_SCALE + 1);
                    price_weighted_sum[new_idx] = saturating_add(
                        price_weighted_sum[new_idx],
                        saturating_mul(static_cast<int64_t>(old_prc), w_qty, _saturation_count),
                        _saturation_count);
                    price_weight_total[new_idx] = saturating_add(
                        price_weight_total[new_idx], w_qty, _saturation_count);
                }
                fallback_price_sum[new_idx] = saturating_add(
                    fallback_price_sum[new_idx], static_cast<int64_t>(old_prc),
                    _saturation_count);
                fallback_price_count[new_idx] += 1;

                const int64_t sw = std::max<int64_t>(1, w);
                shortage_weighted_sum[new_idx] = saturating_add(
                    shortage_weighted_sum[new_idx],
                    saturating_mul(static_cast<int64_t>(old_sh), sw, _saturation_count),
                    _saturation_count);
                shortage_weight_total[new_idx] = saturating_add(
                    shortage_weight_total[new_idx], sw, _saturation_count);
            }
        }
    }

    std::vector<int32_t> new_price(new_matrix, 0);
    std::vector<uint16_t> new_shortage(new_matrix, 0);
    for (int32_t m = 0; m < new_market_count; ++m) {
        for (int32_t g = 0; g < goods; ++g) {
            const size_t idx =
                static_cast<size_t>(m) * static_cast<size_t>(goods) +
                static_cast<size_t>(g);
            const int32_t fixed_price = monetary_fixed_price(g);
            int64_t resolved_price = fixed_price > 0
                ? fixed_price
                : _good_default_price[static_cast<size_t>(g)];
            if (fixed_price <= 0) {
                if (price_weight_total[idx] > 0) {
                    resolved_price = price_weighted_sum[idx] / price_weight_total[idx];
                } else if (fallback_price_count[idx] > 0) {
                    resolved_price = fallback_price_sum[idx] / fallback_price_count[idx];
                }
            }
            new_price[idx] = static_cast<int32_t>(std::clamp<int64_t>(
                resolved_price, PRICE_NUMERIC_GUARD_MIN, PRICE_NUMERIC_GUARD_MAX));
            if (shortage_weight_total[idx] > 0) {
                const int64_t sh =
                    shortage_weighted_sum[idx] / shortage_weight_total[idx];
                new_shortage[idx] = static_cast<uint16_t>(
                    std::clamp<int64_t>(sh, 0, Q16_ONE));
            }
        }
    }

    // Atomically install the new MarketStore layout and metadata.
    market_store().market_count = new_market_count;
    market_store().price_ceilings.clear();
    market_store().price_ceilings.resize(new_market_count);
    market_store().cell_to_market.swap(new_cell_to_market);
    market_store().stock.swap(new_stock);
    market_store().price.swap(new_price);
    market_store().demand_ema.swap(new_demand_ema);
    market_store().last_shortage_q16.swap(new_shortage);
    _market_district_ids.swap(new_market_district_ids);
    _market_anchor_cells.swap(new_market_anchor_cells);

    // Resize market-matrix derived scratch buffers and clear stale route/signal caches.
    _trade_active_key_present.assign(new_matrix, 0);
    _trade_active_keys.clear();
    _trade_active_key_idle_cycles.clear();
    _trade_plan.clear_transient();
    _startup_demand_values.assign(new_matrix, 0);
    _startup_demand_stamps.assign(new_matrix, 0);
    _startup_demand_generation = 0;
    _startup_demand_touched_keys.clear();
    mark_market_signal_full_rebuild("market_topology_reconciled");
    mark_input_reserve_full_rebuild("market_topology_reconciled");

    if (!rebuild_market_cell_ranges(error)) return false;
    rebuild_market_merchant_ranges();
    rebuild_incremental_audit_shadow();
    mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_EFFECT_BINDINGS);
    _lineage_district_fanout_dirty = true;
    _last_district_topology_hash = district_topology_hash;
    return true;
}

} // namespace pk
