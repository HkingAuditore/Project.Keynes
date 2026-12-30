#include "economy_runtime_trade_includes.inc"

namespace pk {

int32_t NativeEconomyRuntime::trade_signal_clock_index(
        int32_t cell, int32_t good) const {
    const uint64_t key = (static_cast<uint64_t>(static_cast<uint32_t>(cell)) << 32) |
        static_cast<uint32_t>(good);
    const auto it = std::lower_bound(
        _trade_signal_clock_keys.begin(), _trade_signal_clock_keys.end(), key);
    return it != _trade_signal_clock_keys.end() && *it == key
        ? static_cast<int32_t>(it - _trade_signal_clock_keys.begin()) : -1;
}

int32_t NativeEconomyRuntime::ensure_trade_signal_clock_index(
        int32_t cell, int32_t good) {
    const uint64_t key = (static_cast<uint64_t>(static_cast<uint32_t>(cell)) << 32) |
        static_cast<uint32_t>(good);
    const auto it = std::lower_bound(
        _trade_signal_clock_keys.begin(), _trade_signal_clock_keys.end(), key);
    if (it != _trade_signal_clock_keys.end() && *it == key)
        return static_cast<int32_t>(it - _trade_signal_clock_keys.begin());
    const int32_t index = static_cast<int32_t>(it - _trade_signal_clock_keys.begin());
    _trade_signal_clock_keys.insert(it, key);
    _trade_signal_first_seen_day.insert(
        _trade_signal_first_seen_day.begin() + index, -1);
    _trade_signal_first_dispatch_day.insert(
        _trade_signal_first_dispatch_day.begin() + index, -1);
    _trade_signal_last_attempt_day.insert(
        _trade_signal_last_attempt_day.begin() + index, -1);
    _trade_signal_last_rejection_reason.insert(
        _trade_signal_last_rejection_reason.begin() + index, TRADE_SIGNAL_DIAG_NONE);
    _trade_signal_deadline_reported.insert(
        _trade_signal_deadline_reported.begin() + index, 0);
    return index;
}

void NativeEconomyRuntime::ensure_trade_signal_clock_keys_bulk(
        const std::vector<uint64_t> &sorted_unique_keys) {
    if (sorted_unique_keys.empty()) return;
    bool has_missing = false;
    for (const uint64_t key : sorted_unique_keys) {
        if (!std::binary_search(
                _trade_signal_clock_keys.begin(),
                _trade_signal_clock_keys.end(), key)) {
            has_missing = true;
            break;
        }
    }
    if (!has_missing) return;

    const size_t old_size = _trade_signal_clock_keys.size();
    const bool aligned =
        _trade_signal_first_seen_day.size() == old_size &&
        _trade_signal_first_dispatch_day.size() == old_size &&
        _trade_signal_last_attempt_day.size() == old_size &&
        _trade_signal_last_rejection_reason.size() == old_size &&
        _trade_signal_deadline_reported.size() == old_size;
    if (!aligned) {
        _trade_signal_clock_keys.clear();
        _trade_signal_first_seen_day.clear();
        _trade_signal_first_dispatch_day.clear();
        _trade_signal_last_attempt_day.clear();
        _trade_signal_last_rejection_reason.clear();
        _trade_signal_deadline_reported.clear();
    }

    thread_local std::vector<uint64_t> next_keys;
    thread_local std::vector<int64_t> next_first_seen;
    thread_local std::vector<int64_t> next_first_dispatch;
    thread_local std::vector<int64_t> next_last_attempt;
    thread_local std::vector<int32_t> next_rejection;
    thread_local std::vector<uint8_t> next_deadline;
    const size_t reserve_size = _trade_signal_clock_keys.size() +
        sorted_unique_keys.size();
    next_keys.clear();
    next_first_seen.clear();
    next_first_dispatch.clear();
    next_last_attempt.clear();
    next_rejection.clear();
    next_deadline.clear();
    next_keys.reserve(reserve_size);
    next_first_seen.reserve(reserve_size);
    next_first_dispatch.reserve(reserve_size);
    next_last_attempt.reserve(reserve_size);
    next_rejection.reserve(reserve_size);
    next_deadline.reserve(reserve_size);

    auto append_new = [&](uint64_t key) {
        next_keys.push_back(key);
        next_first_seen.push_back(-1);
        next_first_dispatch.push_back(-1);
        next_last_attempt.push_back(-1);
        next_rejection.push_back(TRADE_SIGNAL_DIAG_NONE);
        next_deadline.push_back(0);
    };
    auto append_old = [&](size_t index) {
        next_keys.push_back(_trade_signal_clock_keys[index]);
        next_first_seen.push_back(_trade_signal_first_seen_day[index]);
        next_first_dispatch.push_back(_trade_signal_first_dispatch_day[index]);
        next_last_attempt.push_back(_trade_signal_last_attempt_day[index]);
        next_rejection.push_back(_trade_signal_last_rejection_reason[index]);
        next_deadline.push_back(_trade_signal_deadline_reported[index]);
    };

    size_t old_cursor = 0;
    size_t requested_cursor = 0;
    while (old_cursor < _trade_signal_clock_keys.size() &&
           requested_cursor < sorted_unique_keys.size()) {
        const uint64_t old_key = _trade_signal_clock_keys[old_cursor];
        const uint64_t requested_key = sorted_unique_keys[requested_cursor];
        if (old_key < requested_key) {
            append_old(old_cursor++);
        } else if (requested_key < old_key) {
            append_new(requested_key);
            ++requested_cursor;
        } else {
            append_old(old_cursor++);
            ++requested_cursor;
        }
    }
    while (old_cursor < _trade_signal_clock_keys.size())
        append_old(old_cursor++);
    while (requested_cursor < sorted_unique_keys.size())
        append_new(sorted_unique_keys[requested_cursor++]);

    _trade_signal_clock_keys.swap(next_keys);
    _trade_signal_first_seen_day.swap(next_first_seen);
    _trade_signal_first_dispatch_day.swap(next_first_dispatch);
    _trade_signal_last_attempt_day.swap(next_last_attempt);
    _trade_signal_last_rejection_reason.swap(next_rejection);
    _trade_signal_deadline_reported.swap(next_deadline);
}

bool NativeEconomyRuntime::trade_market_good_eligible(
        int32_t market, int32_t good, int32_t &anchor) const {
    anchor = -1;
    if (good < 0 || good >= market_store().good_count.get() ||
        good >= static_cast<int32_t>(_good_trade_enabled.size()) ||
        good >= static_cast<int32_t>(_good_storage_modes.size()) ||
        _good_trade_enabled[good] == 0 || _good_storage_modes[good] != 0 ||
        market < 0 || market >= market_store().market_count.get()) {
        return false;
    }
    anchor = market_anchor_cell(market);
    if (anchor < 0 || anchor >= _cell_count.get() ||
        !good_market_available(anchor, good, true)) {
        return false;
    }
    if (_trade_topology.ready &&
        (anchor >= static_cast<int32_t>(_trade_topology.passable.size()) ||
         _trade_topology.passable[anchor] == 0 ||
         anchor >= static_cast<int32_t>(_trade_topology.component.size()) ||
         _trade_topology.component[anchor] < 0)) {
        return false;
    }
    if (anchor >= static_cast<int32_t>(_epoch_cell_country.size()) ||
        _epoch_cell_country[anchor] < 0 ||
        !market_has_living_merchant(market)) {
        return false;
    }
    return true;
}

void NativeEconomyRuntime::clear_trade_signal_clock_at(
        size_t index, bool count_resolved) {
    if (index >= _trade_signal_first_seen_day.size()) return;
    if (count_resolved && _trade_signal_first_seen_day[index] >= 0) {
        ++_trade_deficit_episodes_resolved;
    }
    _trade_signal_first_seen_day[index] = -1;
    if (index < _trade_signal_first_dispatch_day.size())
        _trade_signal_first_dispatch_day[index] = -1;
    if (index < _trade_signal_last_attempt_day.size())
        _trade_signal_last_attempt_day[index] = -1;
    if (index < _trade_signal_last_rejection_reason.size())
        _trade_signal_last_rejection_reason[index] = TRADE_SIGNAL_DIAG_NONE;
    if (index < _trade_signal_deadline_reported.size())
        _trade_signal_deadline_reported[index] = 0;
}

void NativeEconomyRuntime::clear_trade_signal_clock(
        int32_t cell, int32_t good, bool count_resolved) {
    if (cell < 0 || good < 0) return;
    const int32_t index = trade_signal_clock_index(cell, good);
    if (index < 0) return;
    clear_trade_signal_clock_at(static_cast<size_t>(index), count_resolved);
}

bool NativeEconomyRuntime::trade_signal_clock_entry_active(
        size_t index, int64_t &sat) const {
    if (index >= _trade_signal_clock_keys.size()) return false;
    const uint64_t key = _trade_signal_clock_keys[index];
    const int32_t cell = static_cast<int32_t>(key >> 32);
    const int32_t good = static_cast<int32_t>(key & 0xffffffffU);
    if (cell < 0 || cell >= _cell_count.get() ||
        good < 0 || good >= market_store().good_count.get()) {
        return false;
    }
    const int32_t market =
        static_cast<size_t>(cell) < market_store().cell_to_market.size()
            ? market_store().cell_to_market[static_cast<size_t>(cell)]
            : cell;
    int32_t anchor = -1;
    if (!trade_market_good_eligible(market, good, anchor) || anchor != cell) {
        return false;
    }
    const int64_t target = trade_local_stock_target(market, good, sat);
    const int64_t stock = market_store().stock[market_store().index(market, good)];
    return target > stock || trade_relief_pressure_q16(market, good, sat) > 0;
}

void NativeEconomyRuntime::record_trade_signal_attempt(
        int32_t cell, int32_t good, int32_t reason) {
    const int32_t index = ensure_trade_signal_clock_index(cell, good);
    if (index < 0 || index >= static_cast<int32_t>(
            _trade_signal_last_attempt_day.size())) return;
    _trade_signal_last_attempt_day[index] = _sample_day;
    if (_trade_signal_last_attempt_day[index] == _sample_day &&
        _trade_signal_last_rejection_reason[index] == TRADE_SIGNAL_DIAG_DISPATCHED &&
        reason != TRADE_SIGNAL_DIAG_DISPATCHED) return;
    _trade_signal_last_rejection_reason[index] = reason;
}

void NativeEconomyRuntime::refresh_trade_response_diagnostics() {
    _trade_signal_max_age_days = 0;
    _trade_response_deadline_misses = 0;
    _trade_unresolved_no_attempt = 0;
    _trade_unresolved_no_spread = 0;
    _trade_unresolved_margin = 0;
    _trade_unresolved_route = 0;
    _trade_unresolved_stock = 0;
    _trade_unresolved_capacity = 0;
    _trade_unresolved_cash = 0;
    _trade_unresolved_order_cap = 0;
    const size_t count = std::min({
        _trade_signal_clock_keys.size(),
        _trade_signal_first_seen_day.size(),
        _trade_signal_first_dispatch_day.size(),
        _trade_signal_deadline_reported.size(),
    });
    for (size_t index = 0; index < count; ++index) {
        const int64_t first_seen = _trade_signal_first_seen_day[index];
        if (first_seen < 0) continue;
        int64_t diag_sat = 0;
        if (!trade_signal_clock_entry_active(index, diag_sat)) {
            clear_trade_signal_clock_at(index, false);
            continue;
        }
        const int64_t age = std::max<int64_t>(0, _sample_day - first_seen);
        _trade_signal_max_age_days = std::max(_trade_signal_max_age_days, age);
        if (_trade_signal_first_dispatch_day[index] >= 0 ||
            age <= _trade_response_days.get()) continue;
        ++_trade_response_deadline_misses;
        switch (_trade_signal_last_rejection_reason[index]) {
            case TRADE_SIGNAL_DIAG_NO_SPREAD: ++_trade_unresolved_no_spread; break;
            case TRADE_SIGNAL_DIAG_MARGIN: ++_trade_unresolved_margin; break;
            case TRADE_SIGNAL_DIAG_ROUTE: ++_trade_unresolved_route; break;
            case TRADE_SIGNAL_DIAG_STOCK: ++_trade_unresolved_stock; break;
            case TRADE_SIGNAL_DIAG_CAPACITY: ++_trade_unresolved_capacity; break;
            case TRADE_SIGNAL_DIAG_CASH: ++_trade_unresolved_cash; break;
            case TRADE_SIGNAL_DIAG_ORDER_CAP: ++_trade_unresolved_order_cap; break;
            default: ++_trade_unresolved_no_attempt; break;
        }
        if (_trade_signal_deadline_reported[index] == 0) {
            _trade_signal_deadline_reported[index] = 1;
            ++_trade_response_deadline_misses_cumulative;
        }
    }
}

int32_t NativeEconomyRuntime::trade_flow_index(
        int32_t cell, int32_t good, bool create) {
    size_t lo = 0;
    size_t hi = _trade_flows.cells.size();
    while (lo < hi) {
        const size_t mid = lo + (hi - lo) / 2;
        if (_trade_flows.cells[mid] < cell ||
            (_trade_flows.cells[mid] == cell && _trade_flows.goods[mid] < good))
            lo = mid + 1;
        else
            hi = mid;
    }
    if (lo < _trade_flows.cells.size() && _trade_flows.cells[lo] == cell &&
        _trade_flows.goods[lo] == good) return static_cast<int32_t>(lo);
    if (!create) return -1;
    if (static_cast<int32_t>(_trade_flows.cells.size()) >= _trade_max_signals.get())
        return -1;
    const auto pos = static_cast<std::ptrdiff_t>(lo);
    _trade_flows.cells.insert(_trade_flows.cells.begin() + pos, cell);
    _trade_flows.goods.insert(_trade_flows.goods.begin() + pos, good);
    _trade_flows.import_ema.insert(_trade_flows.import_ema.begin() + pos, 0);
    _trade_flows.export_ema.insert(_trade_flows.export_ema.begin() + pos, 0);
    _trade_flows.period_import.insert(_trade_flows.period_import.begin() + pos, 0);
    _trade_flows.period_export.insert(_trade_flows.period_export.begin() + pos, 0);
    return static_cast<int32_t>(lo);
}

void NativeEconomyRuntime::update_trade_flow_ema() {
    int64_t sat = 0;
    const int64_t alpha = std::min<int64_t>(Q16_ONE, saturating_mul(
        _trade_flow_ema_alpha_q16.get(), std::max(1, _epoch_days.get()), sat));
    for (size_t i = 0; i < _trade_flows.cells.size(); ++i) {
        const int64_t observed_import = _trade_flows.period_import[i] /
            std::max(1, _epoch_days.get());
        const int64_t observed_export = _trade_flows.period_export[i] /
            std::max(1, _epoch_days.get());
        _trade_flows.import_ema.write_scalar(i, saturating_add(
            _trade_flows.import_ema[i], mul_div_sat(
                observed_import - _trade_flows.import_ema[i], alpha, Q16_ONE, sat), sat), market_mutation_sink());
        _trade_flows.export_ema.write_scalar(i, saturating_add(
            _trade_flows.export_ema[i], mul_div_sat(
                observed_export - _trade_flows.export_ema[i], alpha, Q16_ONE, sat), sat), market_mutation_sink());
        _trade_flows.period_import.write_scalar(i, 0, market_mutation_sink());
        _trade_flows.period_export.write_scalar(i, 0, market_mutation_sink());
    }
    _saturation_count = saturating_add(_saturation_count, sat, _saturation_count);
}

int64_t NativeEconomyRuntime::trade_transit_goods() const {
    int64_t total = 0;
    int64_t sat = 0;
    for (int32_t order = 0; order < trade_orders_store().size(); ++order) {
        if (trade_orders_store().cargo_delivered[order] != 0) continue;
        for (int32_t line = trade_orders_store().line_offsets[order];
             line < trade_orders_store().line_offsets[order + 1]; ++line)
            total = saturating_add(total, trade_orders_store().line_quantities[line], sat);
    }
    return total;
}

int64_t NativeEconomyRuntime::trade_market_population_daily_floor(
        int32_t market, int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get()) return GOODS_SCALE;
    int64_t total_pop = 0;
    auto add_cell_pop = [&](int32_t cell) {
        if (cell < 0 || cell >= _cell_count.get()) return;
        population_store().for_each_in_cell(cell, [&](int32_t slot) {
            total_pop = saturating_add(
                total_pop, std::max<int64_t>(0, population_store().population[slot]), sat);
        });
    };
    if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
        for (int32_t k = _market_cell_offsets[static_cast<size_t>(market)];
             k < _market_cell_offsets[static_cast<size_t>(market + 1)]; ++k) {
            add_cell_pop(_market_cells[static_cast<size_t>(k)]);
        }
    } else {
        add_cell_pop(market_anchor_cell(market));
    }
    return std::max<int64_t>(GOODS_SCALE, mul_div_sat(total_pop, GOODS_SCALE, 100, sat));
}

int64_t NativeEconomyRuntime::trade_arbitrage_stock_cap(
        int32_t market, int32_t good, int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get() || good < 0 ||
        good >= market_store().good_count.get() || _good_storage_modes[good] != 0) {
        return 0;
    }
    const int64_t default_price = good < static_cast<int32_t>(_good_default_price.size())
        ? std::max<int64_t>(0, _good_default_price[static_cast<size_t>(good)]) : 0;
    if (default_price <= 0) return 0;
    const int64_t index = market_store().index(market, good);
    const int64_t current_price = std::max<int64_t>(0, market_store().price[index]);
    // Only open arbitrage import room above the normal deficit horizon when local
    // price is meaningfully elevated (>= 1.25x catalog default price).
    if (saturating_mul(current_price, 4, sat) < saturating_mul(default_price, 5, sat)) {
        return 0;
    }
    int64_t demand = std::max<int64_t>(0, market_store().demand_ema[index]);
    int64_t realized = 0;
    auto accumulate_cell = [&](int32_t cell) {
        const int32_t signal = market_signal_index(cell, good);
        if (signal < 0) return;
        demand = saturating_add(
            demand, std::max<int64_t>(0, _market_signals.business_demand_ema[signal]), sat);
        realized = saturating_add(
            realized, std::max<int64_t>(0, _market_signals.realized_withdrawal_ema[signal]), sat);
    };
    if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
        for (int32_t k = _market_cell_offsets[static_cast<size_t>(market)];
             k < _market_cell_offsets[static_cast<size_t>(market + 1)]; ++k) {
            accumulate_cell(_market_cells[static_cast<size_t>(k)]);
        }
    } else {
        const int32_t anchor = market_anchor_cell(market);
        if (anchor >= 0) accumulate_cell(anchor);
    }
    demand = saturating_add(demand, std::max<int64_t>(0,
        epoch_procurement_demand_daily_for_market(market, good)), sat);
    int64_t latent_soft_daily = 0;
    if (demand <= 0 && realized <= 0 &&
        _building_cell_offsets.size() ==
            static_cast<size_t>(_cell_count.get() + 1) &&
        !_building_types.empty() && !_building_inputs.empty()) {
        // A profitable installed producer can have zero realized purchases
        // precisely because the local input price has made soft-tool use
        // uneconomic. Its planned activity is still a structural use for the
        // SKU, so expose a bounded arbitrage target without manufacturing
        // household demand, business EMA, or a shortage episode.
        auto accumulate_soft = [&](int32_t cell) {
            if (cell < 0 || cell >= _cell_count.get()) return;
            for (int32_t group_index = _building_cell_offsets[cell];
                 group_index < _building_cell_offsets[cell + 1]; ++group_index) {
                const auto group = building_view(
                    static_cast<size_t>(group_index));
                if (group.cell != cell || group.count <= 0 ||
                    group.operating_state != 0 ||
                    group.purchase_intent_capacity_q16 <= 0 ||
                    group.type_id < 0 ||
                    group.type_id >= static_cast<int32_t>(_building_types.size()) ||
                    !building_available(cell, group.type_id, true)) {
                    continue;
                }
                const BuildingType &type = _building_types[group.type_id];
                const int64_t intent_q16 = std::clamp<int64_t>(
                    group.purchase_intent_capacity_q16, 0, Q16_ONE);
                const bool target_available =
                    market_store().stock[market_store().index(market, good)] > 0 ||
                    good_input_candidate_available(cell, good, true);
                if (!target_available) continue;
                for (int32_t edge = 0; edge < type.input_count; ++edge) {
                    const ProductionInput &input =
                        _building_inputs[type.input_begin + edge];
                    const int64_t required = std::clamp<int64_t>(
                        input.required_q16, 0, Q16_ONE);
                    if (required <= 0 || required >= Q16_ONE) continue;
                    // Any locally unlocked soft-input candidate can open
                    // arbitrage discovery, not only the substitute currently
                    // ranked first. A cheaper stocked substitute can otherwise
                    // hide a valid high-price lane from the planner entirely.
                    int64_t physical_daily = 0;
                    for (int32_t cursor = input.candidate_begin;
                         cursor < input.candidate_begin + input.candidate_count;
                         ++cursor) {
                        if (cursor < 0 || cursor >= static_cast<int32_t>(
                                _building_input_candidates.size())) {
                            continue;
                        }
                        const InputCandidate &candidate =
                            _building_input_candidates[cursor];
                        if (candidate.good_id != good) continue;
                        if (cursor < static_cast<int32_t>(
                                _building_input_candidate_physical_daily.size())) {
                            physical_daily =
                                _building_input_candidate_physical_daily[cursor];
                        }
                        if (physical_daily <= 0) {
                            const int32_t efficiency =
                                std::max<int32_t>(1, candidate.efficiency_q16);
                            physical_daily = mul_div_sat(
                                input.quantity, Q16_ONE, efficiency, sat);
                            if (mul_div_sat(physical_daily, efficiency,
                                    Q16_ONE, sat) < input.quantity) {
                                ++physical_daily;
                            }
                        }
                        break;
                    }
                    if (physical_daily <= 0) continue;
                    const int64_t per_building = mul_div_sat(
                        physical_daily, intent_q16, Q16_ONE, sat);
                    latent_soft_daily = saturating_add(latent_soft_daily,
                        saturating_mul(per_building, group.count, sat), sat);
                }
            }
        };
        if (static_cast<size_t>(market + 1) < _market_cell_offsets.size()) {
            for (int32_t k = _market_cell_offsets[static_cast<size_t>(market)];
                 k < _market_cell_offsets[static_cast<size_t>(market + 1)]; ++k) {
                accumulate_soft(_market_cells[static_cast<size_t>(k)]);
            }
        } else {
            accumulate_soft(market_anchor_cell(market));
        }
    }
    const int64_t active_daily = std::max({demand, realized, latent_soft_daily});
    if (active_daily <= 0) return 0;
    int64_t base_daily = active_daily;
    if (current_price >= saturating_mul(default_price, 2, sat)) {
        base_daily = std::max(base_daily, trade_market_population_daily_floor(market, sat));
    }
    const int64_t price_mult_q16 = std::clamp<int64_t>(
        mul_div_sat(current_price, Q16_ONE, default_price, sat),
        Q16_ONE, saturating_mul(Q16_ONE, 2, sat));
    const int64_t adjusted_daily = mul_div_sat(base_daily, price_mult_q16, Q16_ONE, sat);
    const int64_t arb_days_q16 = std::min<int64_t>(
        _good_target_inventory_days_q16[good], saturating_mul(30, Q16_ONE, sat));
    const int64_t cap = mul_div_sat(adjusted_daily, arb_days_q16, Q16_ONE, sat);
    return std::max<int64_t>(0, cap);
}

int64_t NativeEconomyRuntime::trade_relative_spread_stock_cap(
        int32_t market, int32_t good, int64_t source_price,
        int64_t destination_price, int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get() || good < 0 ||
        good >= market_store().good_count.get() || _good_storage_modes[good] != 0 ||
        source_price <= 0 || destination_price < saturating_mul(source_price, 2, sat)) {
        return 0;
    }
    const int64_t daily = std::max<int64_t>(
        0, market_store().demand_ema[market_store().index(market, good)]);
    if (daily <= 0) return 0;
    const int64_t spread_days_q16 = std::min<int64_t>(
        _good_target_inventory_days_q16[good], saturating_mul(30, Q16_ONE, sat));
    return std::max<int64_t>(0, mul_div_sat(daily, spread_days_q16, Q16_ONE, sat));
}

int64_t NativeEconomyRuntime::trade_escrow_cash() const {
    int64_t total = 0;
    int64_t sat = 0;
    for (int64_t cash : trade_orders_store().cash_escrow)
        total = saturating_add(total, cash, sat);
    return total;
}

} // namespace pk
