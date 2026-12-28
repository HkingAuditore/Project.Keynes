#include "economy_runtime.h"
#include "economy_market_singleton.h"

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

int32_t NativeEconomyRuntime::visual_market_anchor(int32_t cell) const {
    const int32_t d = district_index(cell);
    return d < 0 ? cell : _district_centers[d];
}

int32_t NativeEconomyRuntime::district_index(int32_t cell) const {
    return cell >= 0 && static_cast<size_t>(cell) < _district_index.size() ? _district_index[cell] : -1;
}

int32_t NativeEconomyRuntime::district_id_at(int32_t cell) const {
    return district_index(cell) >= 0 ? _epoch_cell_district_id[cell] : 0;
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

bool NativeEconomyRuntime::refresh_market_geography(
        const CountryReadView::Snapshot &snapshot, bool rebuild, bool restoring, std::string &error) {
    const size_t n = static_cast<size_t>(_cell_count.get());
    if (snapshot.cell_country_slot.size() != n ||
        (!snapshot.cell_district_id.empty() && snapshot.cell_district_id.size() != n) ||
        snapshot.district_ids.size() != snapshot.district_country_slots.size() ||
        snapshot.district_ids.size() != snapshot.district_center_cells.size()) {
        error = "market_geography_invalid";
        return false;
    }
    const bool owners_changed = _market_owner_snapshot != snapshot.cell_country_slot ||
        _market_country_handles != snapshot.country_handles;
    const bool admin_changed = owners_changed || _district_index.size() != n ||
        _last_district_topology_hash != snapshot.district_topology_hash ||
        _epoch_cell_district_id != snapshot.cell_district_id;
    const bool capital_changed = _market_capital_snapshot != snapshot.country_capital_cells;
    if (admin_changed) {
        using Key = std::pair<int32_t, int32_t>;
        std::map<Key, int32_t> ids;
        for (size_t i = 0; i < snapshot.district_ids.size(); ++i) {
            const int32_t center = snapshot.district_center_cells[i];
            if (center < 0 || static_cast<size_t>(center) >= n || snapshot.cell_district_id.empty() ||
                    snapshot.cell_country_slot[center] < 0 || snapshot.district_ids[i] <= 0 ||
                    snapshot.cell_country_slot[center] != snapshot.district_country_slots[i] ||
                    snapshot.cell_district_id[center] != snapshot.district_ids[i] ||
                    !ids.emplace(Key{snapshot.cell_country_slot[center], snapshot.district_ids[i]}, center).second) {
                error = "district_center_invalid";
                return false;
            }
        }
        std::vector<int32_t> centers, index(n, -1);
        for (auto &entry : ids) {
            centers.push_back(entry.second);
            entry.second = static_cast<int32_t>(centers.size()) - 1;
        }
        _district_offsets.assign(centers.size() + 1, 0);
        for (size_t c = 0; c < n; ++c) {
            const int32_t id = snapshot.cell_district_id.empty() ? -1 : snapshot.cell_district_id[c];
            if (id > 0) {
                auto it = ids.find({snapshot.cell_country_slot[c], id});
                if (it == ids.end()) { error = "district_owner_mismatch"; return false; }
                index[c] = it->second;
                ++_district_offsets[it->second + 1];
            }
            if (_bootstrapped && visual_market_anchor(static_cast<int32_t>(c)) !=
                    (index[c] < 0 ? static_cast<int32_t>(c) : centers[index[c]]))
                mark_building_visual_cell(static_cast<int32_t>(c));
        }
        std::partial_sum(_district_offsets.begin(), _district_offsets.end(), _district_offsets.begin());
        auto next = _district_offsets;
        _district_cells.resize(next.back());
        for (size_t c = 0; c < n; ++c)
            if (index[c] >= 0) _district_cells[next[index[c]]++] = static_cast<int32_t>(c);
        _district_index.swap(index);
        _district_centers.swap(centers);
        _epoch_cell_district_id = snapshot.cell_district_id;
        _last_district_topology_hash = snapshot.district_topology_hash;
        // Reconstructing the saved district index is not a district change.
        // An extra influence review here would resample cash and satisfaction
        // before the next scheduled review on the uninterrupted timeline.
        _lineage_district_fanout_dirty = !restoring;
        _district_families.assign(_district_centers.size(), {});
        _district_reserved.assign(_district_centers.size(), 0);
    }
    if (owners_changed) {
        _market_owner_snapshot = snapshot.cell_country_slot;
        _market_country_handles = snapshot.country_handles;
    }
    if (capital_changed) _market_capital_snapshot = snapshot.country_capital_cells;
    if (!rebuild) return true;
    if (!restoring && _bootstrapped && !(national_market() ? owners_changed || capital_changed : admin_changed)) return true;
    return reconcile_market_topology(restoring, error);
}

bool NativeEconomyRuntime::reconcile_market_topology(bool restoring, std::string &error) {
    const int32_t cells = _cell_count.get();
    const int32_t goods = market_store().good_count.get();
    const bool national = national_market();
    const auto &groups = national ? _market_owner_snapshot : _district_index;
    const auto &anchors = national ? _market_capital_snapshot : _district_centers;
    std::vector<int32_t> group_to_market(national ? _market_country_handles.size() : anchors.size(), -1);
    std::vector<int32_t> new_cell_to_market(cells, -1), new_market_district_ids, new_market_anchor_cells;
    for (int32_t group : groups) {
        if (group < 0) continue;
        if (static_cast<size_t>(group) >= group_to_market.size()) { error = "invalid_market_group"; return false; }
        group_to_market[group] = 0;
    }
    for (size_t group = 0; group < group_to_market.size(); ++group) {
        if (group_to_market[group] < 0) continue;
        group_to_market[group] = static_cast<int32_t>(new_market_anchor_cells.size());
        int32_t center = group < anchors.size() ? anchors[group] : -1;
        if (center < 0 || center >= cells || groups[center] != static_cast<int32_t>(group)) center = -1;
        new_market_anchor_cells.push_back(center);
        new_market_district_ids.push_back(national ? 0 : district_id_at(center));
    }
    for (int32_t c = 0; c < cells; ++c) {
        const int32_t group = groups[c];
        if (group < 0) {
            new_cell_to_market[c] = static_cast<int32_t>(new_market_anchor_cells.size());
            new_market_anchor_cells.push_back(c);
            new_market_district_ids.push_back(0);
        } else {
            const int32_t m = group_to_market[group];
            new_cell_to_market[c] = m;
            if (new_market_anchor_cells[m] < 0) new_market_anchor_cells[m] = c;
        }
    }
    const int32_t old_market_count = market_store().market_count.get();
    const int32_t new_market_count = static_cast<int32_t>(new_market_anchor_cells.size());
    bool same = old_market_count == new_market_count && market_store().cell_to_market.size() == groups.size();
    for (int32_t c = 0; same && c < cells; ++c) same = market_store().cell_to_market[c] == new_cell_to_market[c];
    if (restoring && (!same || _market_anchor_cells != new_market_anchor_cells ||
            _market_district_ids != new_market_district_ids)) {
        error = "save_market_geography_mismatch";
        return false;
    }
    if (same) {
        if (_market_anchor_cells != new_market_anchor_cells) _trade_plan.clear_transient();
        _market_anchor_cells.swap(new_market_anchor_cells);
        _market_district_ids.swap(new_market_district_ids);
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
    std::vector<int32_t> new_price(new_matrix, 0);
    std::vector<uint16_t> new_shortage(new_matrix, 0);
    const auto &old = market_store();
    std::vector<int32_t> destination_cells(new_market_count, 0);
    for (const int32_t market : new_cell_to_market) ++destination_cells[market];
    std::vector<int32_t> face_values(goods);
    for (int32_t g = 0; g < goods; ++g) face_values[g] = monetary_face_value(g);

    // Market numbers can change even for untouched cells. Only allocate
    // weighted accumulators for destinations which actually need them.
    std::vector<int32_t> accumulator_row(new_market_count, 0);
    for (int32_t source = 0; source < old_market_count; ++source) {
        const int32_t begin = _market_cell_offsets[source];
        const int32_t count = _market_cell_offsets[source + 1] - begin;
        if (count != 1) continue;
        const int32_t cell = _market_cells[begin];
        const int32_t dest = new_cell_to_market[cell];
        const size_t first = static_cast<size_t>(source) * goods;
        if (!can_copy_market_row(count, destination_cells[dest], cell_pop[cell],
                old.stock, first, goods, GOODS_SCALE)) continue;
        accumulator_row[dest] = -1;
        const size_t target = static_cast<size_t>(dest) * goods;
        for (int32_t g = 0; g < goods; ++g) {
            new_stock[target + g] = std::max<int64_t>(0, old.stock[first + g]);
            new_demand_ema[target + g] = std::max<int64_t>(0, old.demand_ema[first + g]);
            new_price[target + g] = std::clamp<int32_t>(old.price[first + g],
                std::max<int32_t>(PRICE_NUMERIC_GUARD_MIN, face_values[g]), PRICE_NUMERIC_GUARD_MAX);
            new_shortage[target + g] = old.last_shortage_q16[first + g];
        }
    }
    int32_t rows = 0;
    for (int32_t &row : accumulator_row) if (row >= 0) row = rows++;
    const size_t scratch_size = static_cast<size_t>(rows) * goods;
    std::vector<int64_t> price_weighted_sum(scratch_size, 0);
    std::vector<int64_t> price_weight_total(scratch_size, 0);
    std::vector<int64_t> fallback_price_sum(scratch_size, 0);
    std::vector<int64_t> fallback_price_count(scratch_size, 0);
    std::vector<int64_t> shortage_weighted_sum(scratch_size, 0);
    std::vector<int64_t> shortage_weight_total(scratch_size, 0);

    // Step 1 & 2 combined: for every old market, split its goods across its
    // member cells with exact prefix-difference conservation (zero rounding loss),
    // and accumulate directly into each cell's destination new market.
    //
    // Scientific per-(market, good) allocation:
    // - Uses the cell's actual old market membership (works identically for
    //   both NATIONAL and ADMIN_DISTRICT markets; single-cell markets keep 100%).
    // - Stock weight: when the old market has published local flow
    //   (produced + consumed) for good g, blend 75% local throughput share +
    //   25% living-population share (100% flow if market has no living pop).
    //   Otherwise fall back to living population, then uniform cell count.
    // - Demand EMA weight: when the old market has published local consumption
    //   for good g, blend 75% local consumption share + 25% living-population
    //   share; otherwise fall back to living population, then uniform.
    constexpr int64_t kSplitShareScale = 1000000LL;
    std::vector<int64_t> member_flow;
    std::vector<int64_t> member_consumed;
    std::vector<int64_t> stock_weights;
    std::vector<int64_t> demand_weights;
    for (int32_t old_m = 0; old_m < old_market_count; ++old_m) {
        const int32_t c_begin = _market_cell_offsets[static_cast<size_t>(old_m)];
        const int32_t c_end = _market_cell_offsets[static_cast<size_t>(old_m) + 1U];
        const int32_t member_count = c_end - c_begin;
        if (member_count <= 0) continue;
        if (member_count == 1 && accumulator_row[new_cell_to_market[_market_cells[c_begin]]] < 0)
            continue;

        int64_t total_pop = 0;
        for (int32_t k = c_begin; k < c_end; ++k) {
            total_pop = saturating_add(
                total_pop, cell_pop[static_cast<size_t>(_market_cells[static_cast<size_t>(k)])],
                _saturation_count);
        }
        const bool use_pop = total_pop > 0;
        const int64_t pop_total_weight = use_pop ? total_pop : static_cast<int64_t>(member_count);

        member_flow.resize(static_cast<size_t>(member_count));
        member_consumed.resize(static_cast<size_t>(member_count));
        stock_weights.resize(static_cast<size_t>(member_count));
        demand_weights.resize(static_cast<size_t>(member_count));

        for (int32_t g = 0; g < goods; ++g) {
            const int64_t old_idx = market_store().index(old_m, g);
            const int64_t old_stk = std::max<int64_t>(0, market_store().stock[old_idx]);
            const int64_t old_dem = std::max<int64_t>(0, market_store().demand_ema[old_idx]);
            const int32_t old_prc = market_store().price[old_idx];
            const uint16_t old_sh = market_store().last_shortage_q16[old_idx];

            int64_t total_flow = 0;
            int64_t total_consumed = 0;
            if (member_count > 1 && !_published_goods_flow.empty()) {
                for (int32_t i = 0; i < member_count; ++i) {
                    const int32_t cell = _market_cells[static_cast<size_t>(c_begin + i)];
                    int64_t produced = 0;
                    int64_t consumed = 0;
                    if (static_cast<size_t>(cell) < _published_goods_flow.size()) {
                        const auto &rows = _published_goods_flow[static_cast<size_t>(cell)];
                        const auto it = rows.find(g);
                        if (it != rows.end()) {
                            produced = std::max<int64_t>(0, it->second.produced);
                            consumed = std::max<int64_t>(0, it->second.consumed);
                        }
                    }
                    const int64_t flow = saturating_add(produced, consumed, _saturation_count);
                    member_flow[static_cast<size_t>(i)] = flow;
                    member_consumed[static_cast<size_t>(i)] = consumed;
                    total_flow = saturating_add(total_flow, flow, _saturation_count);
                    total_consumed = saturating_add(total_consumed, consumed, _saturation_count);
                }
            }

            int64_t stock_weight_total = 0;
            int64_t demand_weight_total = 0;
            if (member_count == 1) {
                stock_weights[0] = 1;
                demand_weights[0] = 1;
                stock_weight_total = 1;
                demand_weight_total = 1;
            } else {
                for (int32_t i = 0; i < member_count; ++i) {
                    const int32_t cell = _market_cells[static_cast<size_t>(c_begin + i)];
                    const int64_t pop_w = use_pop ? cell_pop[static_cast<size_t>(cell)] : 1;
                    const int64_t pop_share = use_pop
                        ? mul_div_sat(pop_w, kSplitShareScale, total_pop, _saturation_count)
                        : 0;

                    int64_t sw = pop_w;
                    if (total_flow > 0) {
                        const int64_t flow_share = mul_div_sat(
                            member_flow[static_cast<size_t>(i)], kSplitShareScale,
                            total_flow, _saturation_count);
                        sw = use_pop
                            ? saturating_add(
                                  saturating_mul(flow_share, 3, _saturation_count),
                                  pop_share, _saturation_count)
                            : flow_share;
                    }
                    stock_weights[static_cast<size_t>(i)] = sw;
                    stock_weight_total = saturating_add(stock_weight_total, sw, _saturation_count);

                    int64_t dw = pop_w;
                    if (total_consumed > 0) {
                        const int64_t cons_share = mul_div_sat(
                            member_consumed[static_cast<size_t>(i)], kSplitShareScale,
                            total_consumed, _saturation_count);
                        dw = use_pop
                            ? saturating_add(
                                  saturating_mul(cons_share, 3, _saturation_count),
                                  pop_share, _saturation_count)
                            : cons_share;
                    }
                    demand_weights[static_cast<size_t>(i)] = dw;
                    demand_weight_total = saturating_add(demand_weight_total, dw, _saturation_count);
                }
            }

            const bool use_stock_weights = stock_weight_total > 0;
            const bool use_demand_weights = demand_weight_total > 0;
            const int64_t eff_stock_total = use_stock_weights ? stock_weight_total : pop_total_weight;
            const int64_t eff_demand_total = use_demand_weights ? demand_weight_total : pop_total_weight;

            int64_t prefix_stk_w = 0;
            int64_t prefix_dem_w = 0;
            int64_t dist_stk = 0;
            int64_t dist_dem = 0;
            for (int32_t k = c_begin; k < c_end; ++k) {
                const int32_t i = k - c_begin;
                const int32_t cell = _market_cells[static_cast<size_t>(k)];
                const int64_t pop_w = use_pop ? cell_pop[static_cast<size_t>(cell)] : 1;
                const int64_t sw = use_stock_weights ? stock_weights[static_cast<size_t>(i)] : pop_w;
                const int64_t dw = use_demand_weights ? demand_weights[static_cast<size_t>(i)] : pop_w;
                prefix_stk_w = saturating_add(prefix_stk_w, sw, _saturation_count);
                prefix_dem_w = saturating_add(prefix_dem_w, dw, _saturation_count);

                const int64_t next_stk =
                    (k + 1 == c_end)
                        ? old_stk
                        : mul_div_sat(old_stk, prefix_stk_w, eff_stock_total, _saturation_count);
                const int64_t share_stk = std::max<int64_t>(0, next_stk - dist_stk);
                dist_stk = next_stk;

                const int64_t next_dem =
                    (k + 1 == c_end)
                        ? old_dem
                        : mul_div_sat(old_dem, prefix_dem_w, eff_demand_total, _saturation_count);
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

                const size_t weighted = static_cast<size_t>(accumulator_row[new_m]) * goods + g;
                if (share_stk > 0) {
                    const int64_t w_qty = std::max<int64_t>(1, share_stk / GOODS_SCALE + 1);
                    price_weighted_sum[weighted] = saturating_add(
                        price_weighted_sum[weighted],
                        saturating_mul(static_cast<int64_t>(old_prc), w_qty, _saturation_count),
                        _saturation_count);
                    price_weight_total[weighted] = saturating_add(
                        price_weight_total[weighted], w_qty, _saturation_count);
                }
                fallback_price_sum[weighted] = saturating_add(
                    fallback_price_sum[weighted], static_cast<int64_t>(old_prc),
                    _saturation_count);
                fallback_price_count[weighted] += 1;

                const int64_t sh_w = std::max<int64_t>(1, pop_w);
                shortage_weighted_sum[weighted] = saturating_add(
                    shortage_weighted_sum[weighted],
                    saturating_mul(static_cast<int64_t>(old_sh), sh_w, _saturation_count),
                    _saturation_count);
                shortage_weight_total[weighted] = saturating_add(
                    shortage_weight_total[weighted], sh_w, _saturation_count);
            }
        }
    }

    for (int32_t m = 0; m < new_market_count; ++m) {
        if (accumulator_row[m] < 0) continue;
        for (int32_t g = 0; g < goods; ++g) {
            const size_t idx =
                static_cast<size_t>(m) * static_cast<size_t>(goods) +
                static_cast<size_t>(g);
            const size_t weighted = static_cast<size_t>(accumulator_row[m]) * goods + g;
            int64_t resolved_price = _good_default_price[static_cast<size_t>(g)];
            if (price_weight_total[weighted] > 0) {
                resolved_price = price_weighted_sum[weighted] / price_weight_total[weighted];
            } else if (fallback_price_count[weighted] > 0) {
                resolved_price = fallback_price_sum[weighted] / fallback_price_count[weighted];
            }
            resolved_price = std::max<int64_t>(resolved_price, face_values[g]);
            new_price[idx] = static_cast<int32_t>(std::clamp<int64_t>(
                resolved_price, PRICE_NUMERIC_GUARD_MIN, PRICE_NUMERIC_GUARD_MAX));
            if (shortage_weight_total[weighted] > 0) {
                const int64_t sh =
                    shortage_weighted_sum[weighted] / shortage_weight_total[weighted];
                new_shortage[idx] = static_cast<uint16_t>(
                    std::clamp<int64_t>(sh, 0, Q16_ONE));
            }
        }
    }

    // Market numbers are dense. A distant merger can renumber both endpoints
    // without changing their members, anchors or physical transport costs.
    decltype(_trade_plan.lanes) retained;
    if (!_trade_plan.lanes.empty()) {
        std::vector<int32_t> remap(old_market_count, -1);
        for (int32_t m = 0; m < old_market_count; ++m) {
            const auto first = _market_cell_offsets[m], end = _market_cell_offsets[m + 1];
            if (first == end) continue;
            const int32_t next = new_cell_to_market[_market_cells[first]];
            if (destination_cells[next] != end - first ||
                _market_anchor_cells[m] != new_market_anchor_cells[next]) continue;
            if (std::all_of(_market_cells.begin() + first, _market_cells.begin() + end,
                    [&](int32_t c) { return new_cell_to_market[c] == next; })) remap[m] = next;
        }
        for (const auto &[key, lane] : _trade_plan.lanes) {
            const int32_t a = remap[old.cell_to_market[lane.from]];
            const int32_t b = remap[old.cell_to_market[lane.to]];
            if (a >= 0 && b >= 0 && a != b)
                retained.emplace(trade_route_cache_key(a, b, static_cast<int32_t>(key >> 60)), lane);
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
    _trade_plan.lanes.swap(retained);
    reset_local_startup_demand();
    mark_market_signal_full_rebuild("market_topology_reconciled");
    mark_input_reserve_full_rebuild("market_topology_reconciled");

    if (!rebuild_market_cell_ranges(error)) return false;
    rebuild_market_merchant_ranges();
    rebuild_incremental_audit_shadow();
    mark_family_behavior_cache_dirty(FAMILY_BEHAVIOR_DIRTY_EFFECT_BINDINGS);
    _lineage_district_fanout_dirty = true;
    return true;
}

} // namespace pk
