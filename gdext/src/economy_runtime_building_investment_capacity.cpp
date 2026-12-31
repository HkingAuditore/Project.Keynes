#include "economy_runtime.h"

namespace pk {

const NativeEconomyRuntime::SharedInvestmentFlow *NativeEconomyRuntime::shared_investment_flow(
        int32_t market, int32_t good) const {
    if (market < 0 || static_cast<size_t>(market + 1) >= _market_cell_offsets.size() ||
        _market_cell_offsets[market + 1] - _market_cell_offsets[market] < 2) return nullptr;
    const auto entry = _shared_investment_flows.find(market_store().index(market, good));
    static const SharedInvestmentFlow empty;
    return entry == _shared_investment_flows.end() ? &empty : &entry->second;
}

int64_t NativeEconomyRuntime::shared_input_reserved(int32_t market, int32_t good) const {
    if (market < 0 || good < 0 || good >= market_store().good_count.get() ||
        market >= market_store().market_count.get()) return 0;
    const auto entry = _shared_investment_flows.find(market_store().index(market, good));
    return entry == _shared_investment_flows.end()
        ? 0 : std::max<int64_t>(0, entry->second.input_reserved);
}

// Only the latest live offer per (cell, good, type) enters a shared market.
// Aggregate by producer type so one national quote never scans every settlement.
void NativeEconomyRuntime::adjust_market_competitor(int32_t market,
        const InvestmentIncumbentRecord &row, bool remove) {
    auto &pool = _shared_investment_flows[
        market_store().index(market, row.output_good)].competitors;
    auto it = std::find_if(pool.begin(), pool.end(),
        [&](const auto &item) { return item.type_id == row.type_id; });
    if (it == pool.end()) {
        if (remove) return;
        pool.push_back({row.type_id, 0, 0});
        it = pool.end() - 1;
    }
    const int64_t cost = saturating_mul(row.daily_offered_capacity,
        row.settled_unit_cost, _saturation_count);
    it->quantity = saturating_add(it->quantity,
        remove ? -row.daily_offered_capacity : row.daily_offered_capacity, _saturation_count);
    it->weighted_cost = saturating_add(it->weighted_cost,
        remove ? -cost : cost, _saturation_count);
}

void NativeEconomyRuntime::prepare_shared_investment_flows() {
    _shared_investment_flows.clear();
    if (_market_signals.cell_offsets.size() != static_cast<size_t>(_cell_count.get() + 1)) return;
    // Demand EMA is already market-wide. Sum the sparse LOCAL lanes exactly once,
    // including settlements outside the investment review batch.
    for (int32_t m = 0; m < market_store().market_count.get(); ++m) {
        if (static_cast<size_t>(m + 1) >= _market_cell_offsets.size() ||
            _market_cell_offsets[m + 1] - _market_cell_offsets[m] < 2) continue;
        for (int32_t k = _market_cell_offsets[m]; k < _market_cell_offsets[m + 1]; ++k) {
            const int32_t cell = _market_cells[k];
            for (int32_t i = _market_signals.cell_offsets[cell]; i < _market_signals.cell_offsets[cell + 1]; ++i) {
                auto &flow = _shared_investment_flows[market_store().index(m, _market_signals.good_ids[i])];
                flow.business = saturating_add(flow.business, _market_signals.business_demand_ema[i], _saturation_count);
                flow.supply = saturating_add(flow.supply, _market_signals.offered_supply_ema[i], _saturation_count);
                flow.withdrawals = saturating_add(flow.withdrawals, _market_signals.realized_withdrawal_ema[i], _saturation_count);
                if (static_cast<size_t>(i) < _epoch_substitute_business_demand.size())
                    flow.substitutes = saturating_add(flow.substitutes, _epoch_substitute_business_demand[i], _saturation_count);
            }
        }
    }
    for (size_t i = 0; i < _trade_flows.cells.size(); ++i) {
        const int32_t m = market_store().cell_to_market[_trade_flows.cells[i]];
        if (!shared_investment_flow(m, _trade_flows.goods[i])) continue;
        auto &flow = _shared_investment_flows[market_store().index(m, _trade_flows.goods[i])];
        flow.exports = saturating_add(flow.exports, _trade_flows.export_ema[i], _saturation_count);
    }
}

void NativeEconomyRuntime::reserve_shared_output(int32_t cell, int32_t type_id,
        int64_t count_q16, int32_t group, int32_t owner_signature) {
    if (count_q16 <= 0 || cell < 0 || cell >= _cell_count.get() || type_id < 0 ||
        static_cast<size_t>(type_id) >= _building_types.size()) return;
    const BuildingType &type = _building_types[type_id];
    // Different types in a singleton market also compete for the same
    // demand. Isolated authority probes have no market membership index.
    if (type.output_count <= 0 ||
            static_cast<size_t>(cell) >= market_store().cell_to_market.size()) return;
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || static_cast<size_t>(market) + 1 >= _market_cell_offsets.size() ||
            _market_cell_offsets[market + 1] <= _market_cell_offsets[market]) return;
    for (int32_t i = 0; i < type.output_count; ++i) {
        const auto &output = _building_outputs[type.output_begin + i];
        if (_good_monetary_issue_values[output.good_id] > 0) continue;
        const int64_t per_unit = group >= 0 ? effective_building_output_quantity(
            building_view(static_cast<size_t>(group)), output.good_id, output.quantity,
            Q16_ONE, 1, _saturation_count) : effective_building_output_quantity_for_target(
            cell, type_id, owner_signature >= 0 ? owner_signature :
                signature_for_profession_ethnicity(type.owner_profession_id, 0),
            output.good_id, output.quantity, Q16_ONE, 1, _saturation_count);
        auto &reserved = _shared_investment_flows[market_store().index(market, output.good_id)].capacity;
        reserved = saturating_add(reserved, mul_div_sat(per_unit, count_q16, Q16_ONE,
            _saturation_count), _saturation_count);
    }
}

void NativeEconomyRuntime::reserve_shared_input(int32_t cell, int32_t type_id,
        int64_t count_q16, int32_t group) {
    if (count_q16 <= 0 || cell < 0 || cell >= _cell_count.get() || type_id < 0 ||
        static_cast<size_t>(type_id) >= _building_types.size()) return;
    const BuildingType &type = _building_types[type_id];
    if (type.input_count <= 0 ||
            static_cast<size_t>(cell) >= market_store().cell_to_market.size()) return;
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || market >= market_store().market_count.get()) return;
    const int32_t output_factor_q16 = group >= 0
        ? building_view(static_cast<size_t>(group)).output_factor_q16
        : static_cast<int32_t>(Q16_ONE);
    for (int32_t i = 0; i < type.input_count; ++i) {
        const ProductionInput &input = _building_inputs[type.input_begin + i];
        if (std::clamp<int64_t>(input.required_q16, 0, Q16_ONE) < Q16_ONE) continue;
        int32_t best_good = -1;
        int64_t best_daily = 0;
        int64_t best_cost = std::numeric_limits<int64_t>::max();
        for (int32_t c = input.candidate_begin;
             c < input.candidate_begin + input.candidate_count; ++c) {
            const InputCandidate &candidate = _building_input_candidates[c];
            if (candidate.good_id < 0 ||
                candidate.good_id >= market_store().good_count.get() ||
                !good_input_candidate_available(cell, candidate.good_id, true))
                continue;
            const int64_t numerator = saturating_add(
                saturating_mul(input.quantity, Q16_ONE, _saturation_count),
                std::max<int32_t>(1, candidate.efficiency_q16) - 1,
                _saturation_count);
            const int64_t physical_daily = effective_production_input_quantity(
                cell, candidate.good_id,
                numerator / std::max<int32_t>(1, candidate.efficiency_q16),
                _saturation_count, output_factor_q16, type_id);
            const int64_t lane = market_store().index(market, candidate.good_id);
            const int64_t unit_cost = mul_div_sat(
                physical_daily, market_store().price[lane], GOODS_SCALE,
                _saturation_count);
            if (unit_cost < best_cost) {
                best_cost = unit_cost;
                best_good = candidate.good_id;
                best_daily = physical_daily;
            }
        }
        if (best_good < 0 || best_daily <= 0) continue;
        auto &reserved = _shared_investment_flows[
            market_store().index(market, best_good)].input_reserved;
        reserved = saturating_add(reserved, mul_div_sat(best_daily, count_q16, Q16_ONE,
            _saturation_count), _saturation_count);
    }
}

} // namespace pk
