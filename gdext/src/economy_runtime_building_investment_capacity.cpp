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
        int64_t count_q16, int32_t group) {
    if (count_q16 <= 0 || cell < 0 || cell >= _cell_count.get() || type_id < 0 ||
        static_cast<size_t>(type_id) >= _building_types.size()) return;
    const BuildingType &type = _building_types[type_id];
    // A singleton portfolio (including the isolated authority invariant probe)
    // has no shared capacity and need not have a market membership index.
    if (type.output_count <= 0 || _cell_count.get() < 2 ||
            static_cast<size_t>(cell) >= market_store().cell_to_market.size()) return;
    const int32_t market = market_store().cell_to_market[cell];
    if (market < 0 || static_cast<size_t>(market) + 1 >= _market_cell_offsets.size() ||
            _market_cell_offsets[market + 1] - _market_cell_offsets[market] < 2) return;
    for (int32_t i = 0; i < type.output_count; ++i) {
        const auto &output = _building_outputs[type.output_begin + i];
        if (_good_monetary_issue_values[output.good_id] > 0) continue;
        const int64_t per_unit = group >= 0 ? effective_building_output_quantity(
            building_view(static_cast<size_t>(group)), output.good_id, output.quantity,
            Q16_ONE, 1, _saturation_count) : effective_building_output_quantity_for_target(
            cell, type_id, signature_for_profession_ethnicity(type.owner_profession_id, 0),
            output.good_id, output.quantity, Q16_ONE, 1, _saturation_count);
        auto &reserved = _shared_investment_flows[market_store().index(market, output.good_id)].capacity;
        reserved = saturating_add(reserved, mul_div_sat(per_unit, count_q16, Q16_ONE,
            _saturation_count), _saturation_count);
    }
}

} // namespace pk
