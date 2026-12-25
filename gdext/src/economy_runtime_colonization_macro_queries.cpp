#include "economy_runtime.h"

#include <algorithm>
#include <limits>
#include <vector>

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>

namespace pk {

using namespace godot;

Dictionary NativeEconomyRuntime::colonization_frontier_prospects(
        int64_t country_handle, const uint8_t *visible, int32_t visible_count,
        int32_t resource_filter_id) const {
    Dictionary out;
    out["ok"] = false;
    out["country_handle"] = country_handle;
    out["snapshot_day"] = _current_day.get();
    out["nonbinding"] = true;
    if (!_bootstrapped || _fatal || _country_runtime == nullptr ||
        !country_reads().valid_handle(country_handle)) {
        out["reason"] = !_bootstrapped ? "economy_not_bootstrapped" :
            (_fatal ? "economy_fatal" : "colonization_country_invalid");
        return out;
    }
    const int32_t n_cells = _cell_count.get();
    const bool use_vis = (visible != nullptr && visible_count == n_cells);
    const int32_t n_res = static_cast<int32_t>(_resource_ids.size());
    const bool topology_ready =
        _trade_topology.passable.size() == static_cast<size_t>(n_cells) &&
        _trade_topology.ready;
    const bool has_neighbors =
        _trade_topology.neighbors.size() == static_cast<size_t>(n_cells) * 6u;

    PackedInt32Array cells;
    PackedInt32Array habitability_q16;
    PackedInt32Array primary_resource_ids;
    PackedInt64Array resource_reserves;
    PackedByteArray adjacent_owned;

    for (int32_t cell = 0; cell < n_cells; ++cell) {
        if (use_vis && visible[cell] == 0) continue;
        if (country_reads().country_handle_for_cell(cell) != 0) continue;
        if (topology_ready && _trade_topology.passable[cell] == 0) continue;

        int32_t best_res = -1;
        int64_t best_amount = 0;
        if (resource_filter_id >= 0 && resource_filter_id < n_res) {
            ResourceAmount probe{};
            probe.resource_id = resource_filter_id;
            probe.mode = 0;
            probe.quantity = 1;
            const int64_t amt = std::max<int64_t>(0, available_resource_amount(probe, cell));
            if (amt <= 0) continue;
            best_res = resource_filter_id;
            best_amount = amt;
        } else {
            for (int32_t r = 0; r < n_res; ++r) {
                ResourceAmount probe{};
                probe.resource_id = r;
                probe.mode = 0;
                probe.quantity = 1;
                const int64_t amt = std::max<int64_t>(0, available_resource_amount(probe, cell));
                if (amt > best_amount) {
                    best_amount = amt;
                    best_res = r;
                }
            }
        }

        uint8_t adj = 0;
        if (has_neighbors) {
            const size_t base = static_cast<size_t>(cell) * 6u;
            for (size_t e = 0; e < 6u; ++e) {
                const int32_t nb = _trade_topology.neighbors[base + e];
                if (nb >= 0 && nb < n_cells &&
                    country_reads().country_handle_for_cell(nb) == country_handle) {
                    adj = 1;
                    break;
                }
            }
        }

        int32_t hab = 0;
        if (cell < static_cast<int32_t>(_cell_carrying_k_eff.size()) &&
            _cell_carrying_k_eff[cell] > 0) {
            hab = static_cast<int32_t>(
                std::min<int64_t>(_cell_carrying_k_eff[cell], 65536000));
        } else if (cell < static_cast<int32_t>(_cell_carrying_k_geo.size()) &&
                   _cell_carrying_k_geo[cell] > 0) {
            hab = static_cast<int32_t>(
                std::min<int64_t>(_cell_carrying_k_geo[cell], 65536000));
        }

        cells.push_back(cell);
        habitability_q16.push_back(hab);
        primary_resource_ids.push_back(best_res);
        resource_reserves.push_back(best_amount);
        adjacent_owned.push_back(adj);
    }

    out["ok"] = true;
    out["cells"] = cells;
    out["habitability_q16"] = habitability_q16;
    out["primary_resource_ids"] = primary_resource_ids;
    out["resource_reserves"] = resource_reserves;
    out["adjacent_owned"] = adjacent_owned;
    return out;
}

Dictionary NativeEconomyRuntime::domestic_migration_candidates(
        int64_t country_handle, int32_t anchor_cell, bool is_pull_mode) const {
    Dictionary out;
    out["ok"] = false;
    out["country_handle"] = country_handle;
    out["anchor_cell"] = anchor_cell;
    out["is_pull_mode"] = is_pull_mode;
    out["snapshot_day"] = _current_day.get();
    out["nonbinding"] = true;
    if (!_bootstrapped || _fatal || _country_runtime == nullptr ||
        !country_reads().valid_handle(country_handle)) {
        out["reason"] = !_bootstrapped ? "economy_not_bootstrapped" :
            (_fatal ? "economy_fatal" : "colonization_country_invalid");
        return out;
    }
    const int32_t n_cells = _cell_count.get();
    if (anchor_cell < 0 || anchor_cell >= n_cells ||
        country_reads().country_handle_for_cell(anchor_cell) != country_handle) {
        out["reason"] = "colonization_target_invalid";
        return out;
    }

    static constexpr int64_t kDefaultSafetyFloor = 200;
    int64_t sat = 0;

    PackedInt32Array cells;
    PackedInt32Array district_ids;
    PackedInt64Array total_population;
    PackedInt64Array unemployed_population;
    PackedInt64Array safety_floor;
    PackedInt64Array safe_surplus;
    PackedInt64Array carrying_headroom;

    for (int32_t cell = 0; cell < n_cells; ++cell) {
        if (cell == anchor_cell) continue;
        if (country_reads().country_handle_for_cell(cell) != country_handle) continue;

        int64_t total_pop = 0;
        int64_t unemp_pop = 0;
        population_store().for_each_in_cell(cell, [&](int32_t slot) {
            const int64_t pop = std::max<int64_t>(0, population_store().population[slot]);
            total_pop = saturating_add(total_pop, pop, sat);
            if (_unemployed_profession_id >= 0) {
                const int32_t sig = static_cast<int32_t>(population_store().signature_id[slot]);
                if (sig >= 0 && sig < static_cast<int32_t>(_signatures.size()) &&
                    _signatures[sig].profession_id == _unemployed_profession_id) {
                    unemp_pop = saturating_add(unemp_pop, pop, sat);
                }
            }
        });
        if (unemp_pop == 0 && cell < static_cast<int32_t>(_employment_unemployed_by_cell.size())) {
            unemp_pop = std::max<int64_t>(0, _employment_unemployed_by_cell[cell]);
        }

        const int64_t guarded_pool = std::max<int64_t>(0, total_pop - kDefaultSafetyFloor);
        const int64_t surplus = std::min(unemp_pop > 0 ? unemp_pop : guarded_pool, guarded_pool);

        int64_t k_cap = 0;
        if (cell < static_cast<int32_t>(_cell_carrying_k_eff.size()) &&
            _cell_carrying_k_eff[cell] > 0) {
            k_cap = _cell_carrying_k_eff[cell];
        } else if (cell < static_cast<int32_t>(_cell_carrying_k_geo.size()) &&
                   _cell_carrying_k_geo[cell] > 0) {
            k_cap = _cell_carrying_k_geo[cell];
        }
        const int64_t headroom = std::max<int64_t>(0, k_cap - total_pop);

        if (is_pull_mode && surplus <= 0) continue;
        if (!is_pull_mode && headroom <= 0 && k_cap > 0) continue;

        cells.push_back(cell);
        district_ids.push_back(district_id_at(cell));
        total_population.push_back(total_pop);
        unemployed_population.push_back(unemp_pop);
        safety_floor.push_back(kDefaultSafetyFloor);
        safe_surplus.push_back(surplus);
        carrying_headroom.push_back(headroom);
    }

    out["ok"] = true;
    out["cells"] = cells;
    out["district_ids"] = district_ids;
    out["total_population"] = total_population;
    out["unemployed_population"] = unemployed_population;
    out["safety_floor"] = safety_floor;
    out["safe_surplus"] = safe_surplus;
    out["carrying_headroom"] = carrying_headroom;
    return out;
}

} // namespace pk
