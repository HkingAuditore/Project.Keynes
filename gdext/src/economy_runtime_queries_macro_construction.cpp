#include "economy_runtime.h"

#include <algorithm>
#include <map>
#include <tuple>
#include <vector>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace pk {

using namespace godot;

Dictionary NativeEconomyRuntime::treasury_construction_map_quotes(
        int64_t country_handle, int32_t type_id, int64_t count) const {
    Dictionary out;
    out["ok"] = false;
    out["country_handle"] = country_handle;
    out["type_id"] = type_id;
    out["count"] = count;
    out["snapshot_day"] = _current_day.get();
    out["nonbinding"] = true;
    if (!_bootstrapped || _fatal || _country_runtime == nullptr) {
        out["reason"] = !_bootstrapped ? "economy_not_bootstrapped" :
            (_fatal ? "economy_fatal" : "country_runtime_required");
        return out;
    }
    if (!country_reads().valid_handle(country_handle) ||
        type_id < 0 || type_id >= static_cast<int32_t>(_building_types.size()) ||
        !valid_construction_count(count)) {
        out["reason"] = "construction_target_invalid";
        return out;
    }

    // Replay admitted construction orders in settlement order so scratch cash,
    // treasury stock and market reserves match single-cell quotes exactly.
    std::vector<Command> orders;
    auto collect = [&](const auto &commands) {
        for (const Command &cmd : commands) {
            if (cmd.opcode == COMMAND_TREASURY_SPONSORED_BUILD &&
                cmd.target_handle == static_cast<uint64_t>(country_handle) &&
                cmd.i32_0 >= 0 && cmd.i32_0 < _cell_count.get() &&
                cmd.i32_1 >= 0 && cmd.i32_1 < static_cast<int32_t>(_building_types.size()) &&
                valid_construction_count(cmd.i64_0)) {
                orders.push_back(cmd);
            }
        }
    };
    collect(_pending_commands);
    {
        std::lock_guard<std::mutex> lock(_worker_command_inbox->mutex);
        collect(_worker_command_inbox->commands);
    }
    std::stable_sort(orders.begin(), orders.end(), [](const Command &a, const Command &b) {
        return std::tie(a.effective_day, a.sequence, a.i32_0, a.i32_1, a.i64_0, a.i64_1) <
               std::tie(b.effective_day, b.sequence, b.i32_0, b.i32_1, b.i64_0, b.i64_1);
    });

    const int64_t cash = country_reads().cash_for_handle(country_handle);
    int64_t available_cash = cash;
    int64_t sat = 0;
    std::vector<int64_t> treasury(_good_ids.size());
    for (size_t good = 0; good < treasury.size(); ++good) {
        treasury[good] = std::max<int64_t>(
            0, country_reads().good_for_handle(country_handle, static_cast<int32_t>(good)));
    }
    std::map<int32_t, std::vector<int64_t>> reserved_market;
    std::map<int32_t, int64_t> ordered_for_type;
    PackedInt64Array order_sequences;

    auto cost_factor_for_cell = [&](int32_t cell) -> int32_t {
        const int32_t slot = country_reads().country_slot_for_cell(cell);
        return slot >= 0 && slot < static_cast<int32_t>(
                _epoch_country_construction_cost_factor_q16.size())
            ? _epoch_country_construction_cost_factor_q16[slot] : Q16_ONE;
    };

    auto evaluate = [&](int32_t cell, int32_t id, int64_t units, bool reserve,
                        const char *&reason_out, int64_t &cash_out,
                        int64_t &market_goods_out) {
        reason_out = nullptr;
        cash_out = 0;
        market_goods_out = 0;
        const int32_t market = market_store().cell_to_market[cell];
        const bool valid = id >= 0 && id < static_cast<int32_t>(_building_types.size());
        const BuildingType *type = valid ? &_building_types[id] : nullptr;
        const bool state = valid && type->kind == 3;
        const bool allowed = state || country_controls_civil_buildings(cell);
        const bool single = state && (type->state_role == STATE_ROLE_FORTIFICATION ||
                                      type->state_role == STATE_ROLE_WAR_COLLEGE);
        const bool market_valid = market >= 0 && market < market_store().market_count.get();
        if (!valid) reason_out = "construction_target_invalid";
        else if (country_reads().country_handle_for_cell(cell) != country_handle)
            reason_out = "construction_cell_not_owned";
        else if (!allowed) reason_out = "political_regime_lacks_treasury_construction";
        else if (single && units != 1) reason_out = "construction_single_only";
        else if (!building_available(cell, id, false)) reason_out = "construction_technology_locked";
        else if (!building_constructible(cell, id, false)) reason_out = "construction_obsolete";
        else if (!evaluate_building_conditions(id, cell)) reason_out = "construction_conditions_failed";
        else if (!family_free_building_resources_legal(cell, id, units))
            reason_out = "construction_resource_unavailable";
        else if (!market_valid) reason_out = "construction_market_unavailable";
        if (reserve && reason_out != nullptr) return;
        if (!(valid && allowed && market_valid)) return;

        const int32_t factor = cost_factor_for_cell(cell);
        auto &used = reserved_market[market];
        if (used.empty()) used.resize(_good_ids.size(), 0);
        std::vector<int64_t> stock(treasury.size());
        for (int32_t good = 0; good < static_cast<int32_t>(stock.size()); ++good) {
            const auto lane = market_store().index(market, good);
            stock[good] = saturating_add(treasury[good],
                std::max<int64_t>(0, market_store().stock[lane] - used[good]), sat);
        }
        ConstructionMaterialPlan plan;
        if (!plan_construction_materials(cell, id, units, factor, plan, &treasury, &stock)) {
            if (reserve) return;
            if (reason_out == nullptr) reason_out = "construction_materials_insufficient";
            plan = ConstructionMaterialPlan{};
            for (int32_t edge = 0; edge < type->construction_count; ++edge) {
                const auto &item = _building_construction_goods[type->construction_begin + edge];
                const int64_t per_unit = std::max<int64_t>(
                    1, mul_div_sat(item.quantity, factor, Q16_ONE, sat));
                const int64_t quantity = saturating_mul(units, per_unit, sat);
                auto it = std::find(plan.good_ids.begin(), plan.good_ids.end(), item.good_id);
                if (it == plan.good_ids.end()) {
                    plan.good_ids.push_back(item.good_id);
                    plan.quantities.push_back(quantity);
                } else {
                    auto &required = plan.quantities[it - plan.good_ids.begin()];
                    required = saturating_add(required, quantity, sat);
                }
            }
        }
        GoodsBill bill;
        for (size_t i = 0; i < plan.good_ids.size(); ++i) {
            const int32_t good = plan.good_ids[i];
            const auto lane = market_store().index(market, good);
            const int64_t available = std::max<int64_t>(0, market_store().stock[lane] - used[good]);
            const int64_t supplied = std::min(plan.quantities[i], treasury[good]);
            const int64_t purchase = plan.quantities[i] - supplied;
            const int32_t unit_price = market_store().price[lane];
            market_goods_out = saturating_add(market_goods_out, purchase, sat);
            cash_out = saturating_add(cash_out, bill.add(purchase, unit_price, sat), sat);
            if (reason_out == nullptr && purchase > available)
                reason_out = "construction_materials_insufficient";
        }
        if (reason_out == nullptr && cash_out > 0 &&
            (_merchant_offsets.size() != static_cast<size_t>(_cell_count.get() + 1) ||
             _merchant_offsets[cell] >= _merchant_offsets[cell + 1])) {
            reason_out = "construction_market_unavailable";
        }
        if (reason_out == nullptr && cash_out > available_cash) {
            reason_out = "construction_treasury_cash_insufficient";
        }
        if (reserve && reason_out == nullptr) {
            available_cash -= cash_out;
            for (size_t i = 0; i < plan.good_ids.size(); ++i) {
                const int32_t good = plan.good_ids[i];
                const int64_t supplied = std::min(plan.quantities[i], treasury[good]);
                treasury[good] -= supplied;
                used[good] += plan.quantities[i] - supplied;
            }
        }
    };

    for (const Command &cmd : orders) {
        order_sequences.push_back(cmd.sequence);
        if (cmd.i32_1 == type_id) {
            ordered_for_type[cmd.i32_0] = saturating_add(
                ordered_for_type[cmd.i32_0], cmd.i64_0, sat);
        }
        const char *ignored_reason = nullptr;
        int64_t ignored_cash = 0;
        int64_t ignored_market = 0;
        evaluate(cmd.i32_0, cmd.i32_1, cmd.i64_0, true,
                 ignored_reason, ignored_cash, ignored_market);
    }

    // Pre-aggregate pending counts for this building type across all cells.
    std::map<int32_t, int64_t> pending_by_cell;
    for (const auto lot : pending_construction()) {
        if (lot.type_id == type_id) {
            pending_by_cell[lot.cell] = saturating_add(
                pending_by_cell[lot.cell], lot.count, sat);
        }
    }

    const BuildingType &target_type = _building_types[type_id];
    const int32_t n_cells = _cell_count.get();

    PackedInt32Array cells;
    PackedInt32Array district_ids;
    PackedByteArray eligible;
    PackedByteArray status;
    PackedStringArray reason_codes;
    PackedInt64Array cash_required;
    PackedInt64Array existing_counts;
    PackedInt64Array pending_counts;
    PackedInt64Array ordered_counts;
    PackedInt64Array free_labor;
    PackedInt64Array resource_reserves;
    PackedInt32Array score_q16;

    for (int32_t cell = 0; cell < n_cells; ++cell) {
        if (country_reads().country_handle_for_cell(cell) != country_handle)
            continue;
        const char *reason = nullptr;
        int64_t cell_cash = 0;
        int64_t cell_market_goods = 0;
        evaluate(cell, type_id, count, false, reason, cell_cash, cell_market_goods);

        int64_t existing = 0;
        if (_building_cell_offsets.size() == static_cast<size_t>(n_cells + 1)) {
            for (int32_t i = _building_cell_offsets[cell]; i < _building_cell_offsets[cell + 1]; ++i) {
                const auto group = building_view(static_cast<size_t>(i));
                if (group.type_id == type_id && group.count > 0)
                    existing = saturating_add(existing, group.count, sat);
            }
        }
        const int64_t pending = pending_by_cell.count(cell) ? pending_by_cell[cell] : 0;
        const int64_t ordered = ordered_for_type.count(cell) ? ordered_for_type[cell] : 0;

        int64_t labor = 0;
        if (cell < static_cast<int32_t>(_employment_unemployed_by_cell.size()) &&
            _employment_unemployed_by_cell[cell] > 0) {
            labor = _employment_unemployed_by_cell[cell];
        } else if (_unemployed_profession_id >= 0) {
            population_store().for_each_in_cell(cell, [&](int32_t slot) {
                const int32_t sig = static_cast<int32_t>(population_store().signature_id[slot]);
                if (sig >= 0 && sig < static_cast<int32_t>(_signatures.size()) &&
                    _signatures[sig].profession_id == _unemployed_profession_id) {
                    labor = saturating_add(labor, std::max<int64_t>(0, population_store().population[slot]), sat);
                }
            });
        }

        int64_t reserve_sum = 0;
        for (int32_t edge = 0; edge < target_type.resource_count; ++edge) {
            const ResourceAmount &item = _building_resources[target_type.resource_begin + edge];
            if ((item.mode != 0 && item.mode != 1) || item.quantity <= 0) continue;
            reserve_sum = saturating_add(
                reserve_sum, std::max<int64_t>(0, available_resource_amount(item, cell)), sat);
        }

        const bool is_eligible = (reason == nullptr);
        uint8_t cell_status = 0;
        int32_t cell_score = 0;
        if (is_eligible) {
            cell_status = (labor > 0) ? 2 : 1;
            // Deterministic Q16 ranking score: eligible base + labor bonus + reserve bonus - cost penalty.
            const int64_t labor_bonus = std::min<int64_t>(labor, 50000) * 64;
            const int64_t reserve_bonus = std::min<int64_t>(reserve_sum, 50000) * 16;
            const int64_t cost_penalty = std::min<int64_t>(cell_cash / 10000, 100000) * 4;
            const int64_t raw_score = (static_cast<int64_t>(cell_status) * 1000000) +
                labor_bonus + reserve_bonus - cost_penalty;
            cell_score = static_cast<int32_t>(
                std::clamp<int64_t>(raw_score, 1, std::numeric_limits<int32_t>::max()));
        }

        cells.push_back(cell);
        district_ids.push_back(district_id_at(cell));
        eligible.push_back(is_eligible ? 1 : 0);
        status.push_back(cell_status);
        reason_codes.push_back(String(reason ? reason : "ok"));
        cash_required.push_back(cell_cash);
        existing_counts.push_back(existing);
        pending_counts.push_back(pending);
        ordered_counts.push_back(ordered);
        free_labor.push_back(labor);
        resource_reserves.push_back(reserve_sum);
        score_q16.push_back(cell_score);
    }

    out["ok"] = true;
    out["treasury_cash"] = cash;
    out["available_cash"] = available_cash;
    out["reserved_cash"] = cash - available_cash;
    out["order_sequences"] = order_sequences;
    out["cells"] = cells;
    out["district_ids"] = district_ids;
    out["eligible"] = eligible;
    out["status"] = status;
    out["reason_codes"] = reason_codes;
    out["cash_required"] = cash_required;
    out["existing_counts"] = existing_counts;
    out["pending_counts"] = pending_counts;
    out["ordered_counts"] = ordered_counts;
    out["free_labor"] = free_labor;
    out["resource_reserves"] = resource_reserves;
    out["score_q16"] = score_q16;
    return out;
}

} // namespace pk
