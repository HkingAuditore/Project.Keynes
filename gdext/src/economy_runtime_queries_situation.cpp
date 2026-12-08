#include "economy_runtime.h"
#include "economy_cell_class_satisfaction.h"

#include <algorithm>
#include <array>
#include <limits>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/variant.hpp>

namespace pk {
using namespace godot;

Dictionary NativeEconomyRuntime::cell_situation_snapshot(
        const PackedInt32Array &requested_cells) const {
    // Presentation only. Keep slots 4/5 for current visible drought/flood,
    // which the map consumer reads from the published climate view.
    constexpr int32_t STRIDE = 8;
    constexpr int32_t MAX_CELLS = 128;
    Dictionary out;
    out["ok"] = false;
    out["economy_generation"] = static_cast<int64_t>(_committed_generation);
    out["sample_day"] = _last_committed_day.get();
    out["snapshot_source"] = "committed";
    out["committed"] = !_epoch_active && !_fatal;
    out["busy"] = _epoch_active;
    if (!_bootstrapped || _fatal || _epoch_active) {
        out["reason"] = !_bootstrapped ? "economy_not_bootstrapped" :
            (_fatal ? "economy_fatal" : "economy_busy_retry");
        return out;
    }
    if (requested_cells.size() > MAX_CELLS) {
        out["reason"] = "situation_cell_limit_exceeded";
        return out;
    }
    for (int32_t row = 0; row < requested_cells.size(); ++row) {
        if (requested_cells[row] < 0 || requested_cells[row] >= _cell_count.get()) {
            out["reason"] = "cell_out_of_range";
            return out;
        }
    }
    const int32_t goods = market_store().good_count.get();
    // Co-candidates on one recipe edge or one construction group can replace
    // each other. A reserved good is not a shortage while any of them is on
    // the shelf. Built once per batch.
    std::vector<std::vector<int32_t>> substitute_goods(static_cast<size_t>(std::max(0, goods)));
    std::vector<int32_t> seen_good(static_cast<size_t>(std::max(0, goods)), 0);
    int32_t seen_stamp = 0;
    auto link_substitutes = [&](const std::vector<int32_t> &group) {
        if (++seen_stamp == std::numeric_limits<int32_t>::max()) {
            std::fill(seen_good.begin(), seen_good.end(), 0);
            seen_stamp = 1;
        }
        std::vector<int32_t> unique;
        unique.reserve(group.size());
        for (const int32_t good : group) {
            if (good < 0 || good >= goods || seen_good[static_cast<size_t>(good)] == seen_stamp) {
                continue;
            }
            seen_good[static_cast<size_t>(good)] = seen_stamp;
            unique.push_back(good);
        }
        if (unique.size() < 2) return;
        for (const int32_t good : unique) {
            auto &alts = substitute_goods[static_cast<size_t>(good)];
            for (const int32_t other : unique) {
                if (other != good) alts.push_back(other);
            }
        }
    };
    {
        std::vector<int32_t> group;
        for (const ProductionInput &input : _building_inputs) {
            group.clear();
            for (int32_t c = input.candidate_begin;
                 c < input.candidate_begin + input.candidate_count; ++c) {
                if (c < 0 || c >= static_cast<int32_t>(_building_input_candidates.size())) break;
                group.push_back(_building_input_candidates[static_cast<size_t>(c)].good_id);
            }
            link_substitutes(group);
        }
        if (_building_construction_candidate_offsets.size() ==
                _building_construction_goods.size() + 1) {
            for (int32_t slot = 0; slot < static_cast<int32_t>(
                     _building_construction_goods.size()); ++slot) {
                group.clear();
                const int32_t begin = _building_construction_candidate_offsets[static_cast<size_t>(slot)];
                const int32_t end = _building_construction_candidate_offsets[static_cast<size_t>(slot) + 1];
                for (int32_t c = begin; c < end; ++c) {
                    if (c < 0 || c >= static_cast<int32_t>(
                            _building_construction_candidates.size())) break;
                    group.push_back(_building_construction_candidates[static_cast<size_t>(c)].good_id);
                }
                link_substitutes(group);
            }
        }
    }
    auto shelf_purchasable = [&](int32_t market, int32_t good) -> bool {
        if (market < 0 || good < 0 || good >= goods) return false;
        if (good < static_cast<int32_t>(_good_storage_modes.size()) &&
            _good_storage_modes[static_cast<size_t>(good)] == 1) {
            return true;
        }
        return market_store().stock[market_store().index(market, good)] > 0;
    };
    PackedByteArray flags;
    PackedInt32Array severity, causes, worst_classes, market_ids, district_ids;
    PackedInt64Array state_days;
    // Per-cell class headcount, row-major (requested cell x political class). The
    // ideology panel turns this into cell-level support: the same
    // influence-weighted stance, just with the local class mix instead of the
    // national one. Bounded by the requested cells, never a global table.
    PackedInt64Array class_population;
    PackedInt32Array mobilization_stage, mobilization_org;
    const int32_t count = static_cast<int32_t>(requested_cells.size());
    flags.resize(count);
    severity.resize(count * STRIDE);
    causes.resize(count * 3);
    causes.fill(-1);
    worst_classes.resize(count);
    worst_classes.fill(-1);
    market_ids.resize(count);
    market_ids.fill(-1);
    district_ids.resize(count);
    district_ids.fill(-1);
    state_days.resize(count);
    EconomyCellClassSatisfaction class_satisfaction(_political_class_ids.size());
    int64_t scanned_cohorts = 0, scanned_goods = 0, scanned_groups = 0;
    for (int32_t row = 0; row < count; ++row) {
        const int32_t cell = requested_cells[row];
        const int32_t base = row * STRIDE;
        state_days[row] = _cell_last_settlement_day[cell];
        int32_t mob_stage = 0;
        int32_t mob_org = 0;
        if (_stratum_mobilization.cell_offsets.size() ==
            static_cast<size_t>(_cell_count.get()) + 1u) {
            const int32_t mob_begin =
                _stratum_mobilization.cell_offsets[static_cast<size_t>(cell)];
            const int32_t mob_end =
                _stratum_mobilization.cell_offsets[static_cast<size_t>(cell) + 1u];
            for (int32_t i = mob_begin; i < mob_end; ++i) {
                const StratumMobilizationRow &mob_row =
                    _stratum_mobilization.rows[static_cast<size_t>(i)];
                if (mob_row.stage > mob_stage) mob_stage = mob_row.stage;
                if (mob_row.mobilization_q16 > mob_org)
                    mob_org = mob_row.mobilization_q16;
            }
        }
        mobilization_stage.append(mob_stage);
        mobilization_org.append(mob_org);
        class_satisfaction.clear();
        int64_t people = 0, unemployed = 0, sat = 0;
        population_store().for_each_in_cell(cell, [&](int32_t slot) {
            ++scanned_cohorts;
            const int64_t pop = std::max<int64_t>(0, population_store().population[slot]);
            if (pop <= 0) return;
            people = saturating_add(people, pop, sat);
            const int64_t employed = saturating_add(
                std::max<int64_t>(0, population_store().owner_employed[slot]),
                std::max<int64_t>(0, population_store().employee_employed[slot]), sat);
            unemployed = saturating_add(unemployed, std::max<int64_t>(0, pop - employed), sat);
            const int32_t signature = population_store().signature_id[slot];
            class_satisfaction.accumulate(_signatures[signature].profession_id,
                _profession_political_class_index, pop,
                population_store().owner_employed[slot],
                population_store().funds[slot],
                population_store().composite_satisfaction[slot], sat, saturating_add, saturating_mul);
        });
        for (const int64_t class_headcount : class_satisfaction.headcounts)
            class_population.append(class_headcount);
        const auto worst = class_satisfaction.worst(sat, saturating_add, saturating_mul, mul_div_sat);
        worst_classes[row] = worst.class_index;
        severity[base + 3] = worst.severity_q16;
        const int32_t market = market_store().cell_to_market[cell];
        market_ids[row] = market;
        district_ids[row] = market_district_id(market);
        if (people > 0) {
            severity[base + 6] = static_cast<int32_t>(std::clamp<int64_t>(
                mul_div_sat(unemployed, Q16_ONE, people, sat), 0, Q16_ONE - 1));
            // A need is short only when none of its variants can be bought.
            // One in-stock recipe covers the need, even if a sibling good is empty.
            for (const Need &need : _needs) {
                const int32_t kind = need.satisfaction_tier <= SAT_DIM_BASIC ? 0 : 2;
                bool covered = false;
                bool pressured = false;
                int32_t worst = 0;
                int32_t cause = -1;
                for (int32_t v = 0; v < need.variant_count; ++v) {
                    const VariantChoice &variant = _variants[need.variant_begin + v];
                    if (variant.component_count <= 0) continue;
                    bool variant_buyable = true;
                    for (int32_t c = 0; c < variant.component_count; ++c) {
                        ++scanned_goods;
                        const int32_t good = _components[variant.component_begin + c].good_id;
                        if (good < 0 || good >= goods) {
                            variant_buyable = false;
                            continue;
                        }
                        const int32_t shortage = market_store().last_shortage_q16[
                            market_store().index(market, good)];
                        if (shortage > 0) pressured = true;
                        if (!shelf_purchasable(market, good)) variant_buyable = false;
                        if (shortage > worst) {
                            worst = shortage;
                            cause = good;
                        }
                    }
                    if (variant_buyable) covered = true;
                }
                if (covered || !pressured || worst <= severity[base + kind]) continue;
                severity[base + kind] = worst;
                causes[row * 3 + kind] = cause;
            }
        }
        // Industrial pressure uses actual recipe/maintenance reservations,
        // not household shortage or empty inventories of unused goods.
        if (_market_signals.cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
            for (int32_t signal = _market_signals.cell_offsets[cell];
                 signal < _market_signals.cell_offsets[cell + 1]; ++signal) {
                const int32_t good = _market_signals.good_ids[signal];
                const int64_t input = static_cast<size_t>(signal) < _production_input_reserve.size()
                    ? _production_input_reserve[signal] : 0;
                const int64_t construction = static_cast<size_t>(signal) < _construction_material_reserve.size()
                    ? _construction_material_reserve[signal] : 0;
                const int64_t required = std::max(input, construction);
                if (required <= 0 || good < 0 || good >= goods) continue;
                bool substitute_buyable = false;
                if (good < static_cast<int32_t>(substitute_goods.size())) {
                    for (const int32_t alt : substitute_goods[static_cast<size_t>(good)]) {
                        if (shelf_purchasable(market, alt)) {
                            substitute_buyable = true;
                            break;
                        }
                    }
                }
                if (substitute_buyable) continue;
                const int64_t stock = std::max<int64_t>(0, market_store().stock[market_store().index(market, good)]);
                const int32_t gap = static_cast<int32_t>(std::clamp<int64_t>(
                    mul_div_sat(std::max<int64_t>(0, required - stock), Q16_ONE,
                                required, sat), 0, Q16_ONE - 1));
                if (gap > severity[base + 1]) {
                    severity[base + 1] = gap;
                    causes[row * 3 + 1] = good;
                }
            }
        }
        int64_t capacity = 0, filled = 0;
        if (_building_cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
            for (int32_t group = _building_cell_offsets[cell];
                 group < _building_cell_offsets[cell + 1]; ++group) {
                ++scanned_groups;
                group_job_totals(building_view(static_cast<size_t>(group)), capacity, filled, sat);
            }
        }
        if (capacity > 0) severity[base + 7] = static_cast<int32_t>(std::clamp<int64_t>(
            mul_div_sat(std::max<int64_t>(0, capacity - filled), Q16_ONE, capacity, sat),
            0, Q16_ONE - 1));
        uint8_t mask = 0;
        for (int32_t kind = 0; kind < STRIDE; ++kind) {
            // 25% stock/job gaps, 20% unemployment, class composite below 40%.
            const int64_t threshold = kind == 3 ? EconomyCellClassSatisfaction::DISCONTENT_THRESHOLD :
                (kind == 6 ? Q16_ONE / 5 : Q16_ONE / 4);
            if (severity[base + kind] >= threshold) mask |= static_cast<uint8_t>(1U << kind);
        }
        flags[row] = mask;
    }
    PackedStringArray class_ids;
    for (const auto &id : _political_class_ids) class_ids.push_back(String(id.c_str()));
    out["ok"] = true;
    out["cell_indices"] = requested_cells;
    out["flags"] = flags;
    out["severity_q16"] = severity;
    out["severity_stride"] = STRIDE;
    out["cause_good_ids"] = causes;
    out["worst_class_ids"] = worst_classes;
    out["class_ids"] = class_ids;
    out["class_count"] = static_cast<int32_t>(_political_class_ids.size());
    out["class_population"] = class_population;
    out["state_days"] = state_days;
    out["mobilization_stage"] = mobilization_stage;
    out["mobilization_q16"] = mobilization_org;
    out["scanned_cohorts"] = scanned_cohorts;
    out["scanned_goods"] = scanned_goods;
    out["scanned_groups"] = scanned_groups;
    out["market_ids"] = market_ids;
    out["district_ids"] = district_ids;
    return out;
}
} // namespace pk
