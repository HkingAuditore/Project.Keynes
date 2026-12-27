#include "economy_invariant_probe.h"
#include "economy_runtime.h"

#include <array>
#include <memory>

namespace pk {

bool EconomyInvariantProbe::run_demand_basis_cache(std::string &error) {
    auto runtime = std::make_unique<NativeEconomyRuntime>();
    auto &rt = *runtime;
    constexpr int32_t cells = 6400;
    constexpr int32_t last_cell = cells - 1;
    rt._cell_count = cells;
    rt._sample_day = 7;
    // Incomplete catalogs and overflow-prone quantities must use the full scan.
    NativeEconomyRuntime::Need need;
    need.base_qty_per_person = 1;
    if (!need.may_retain_output(47, 1)) {
        error = "retention_uncompiled_need_filtered";
        return false;
    }
    need.retention_goods = need.retention_bit(0) | need.retention_bit(127);
    if (need.may_retain_output(47, 1) || !need.may_retain_output(127, 1) ||
        !need.may_retain_output(64, 1) || !need.may_retain_output(63, 1) ||
        !need.may_retain_output(47, INT64_MAX)) {
        error = "retention_filter_collision_or_slot_bound";
        return false;
    }
    need.base_qty_per_person = INT64_MAX;
    if (!need.may_retain_output(47, 2)) {
        error = "retention_quantity_overflow_filtered";
        return false;
    }
    rt._needs.resize(2);
    rt._variants.resize(3);
    rt._needs[0].variant_count = 1;
    rt._needs[1].variant_begin = 1;
    rt._needs[1].variant_count = 2;
    rt._needs[0].quantity_env_curve = 0;
    rt._variants[1].preference_env_curve = 0;
    rt._environment_curves.resize(1);
    auto &curve = rt._environment_curves[0];
    for (int32_t &value : curve.values_q16) value = 65536;
    curve.values_q16[0] = 32768;

    using Basis = std::array<std::vector<int64_t>, 5>;
    const auto direct = [&](const NativeEconomyRuntime::EnvironmentSample &sample) {
        Basis out;
        int64_t sat = 0;
        rt.build_demand_basis(-1, sample, out[0], out[1], out[2], out[3], out[4], sat);
        return out;
    };
    const auto cached = [&](int32_t cell, const NativeEconomyRuntime::EnvironmentSample &sample) {
        Basis out;
        int64_t sat = 0;
        rt.build_demand_basis_cached(cell, -1, sample, out[0], out[1], out[2],
                                     out[3], out[4], sat);
        return out;
    };
    NativeEconomyRuntime::EnvironmentSample cold;
    cold.temperature_q16 = 0;
    const NativeEconomyRuntime::EnvironmentSample warm;
    const auto cold_basis = direct(cold);
    const auto warm_basis = direct(warm);
    if (cold_basis == warm_basis || cached(last_cell, cold) != cold_basis ||
            cached(-1, warm) != warm_basis || cached(cells, cold) != cold_basis ||
            rt._demand_basis_cache.index_bytes() != 0 ||
            rt._demand_basis_cache.values_bytes() != 0) {
        error = "demand_basis_unregistered_cell_must_compute_without_allocating_cache";
        return false;
    }

    rt.register_demand_basis_cell(last_cell);
    rt.register_demand_basis_cell(last_cell);
    rt.register_demand_basis_cell(0);
    if (rt._demand_basis_cache.slots.size() != 2 ||
            cached(last_cell, cold) != cold_basis || cached(0, warm) != warm_basis ||
            cached(last_cell, warm) != cold_basis || cached(0, cold) != warm_basis) {
        error = "demand_basis_cell_slot_reuse_or_isolation_failed";
        return false;
    }

    // The employment refresh must overwrite the ready row using the current
    // environment, while leaving the other market's first write intact.
    rt._epoch_building_cells = {last_cell};
    rt.market_store().cell_to_market.assign(cells, -1);
    rt.prepare_due_demand_basis_cache();
    if (cached(last_cell, cold) != warm_basis || cached(0, cold) != warm_basis) {
        error = "demand_basis_employment_refresh_did_not_replace_the_cached_row";
        return false;
    }

    const int64_t value_bytes = rt._demand_basis_cache.values_bytes();
    rt.clear_demand_basis_day();
    ++rt._sample_day;
    rt.register_demand_basis_cell(0);
    if (rt._demand_basis_cache.cell_to_slot[last_cell] != -1 ||
            cached(0, cold) != cold_basis || cached(last_cell, warm) != warm_basis ||
            rt._demand_basis_cache.slots.size() != 1 ||
            rt._demand_basis_cache.values_bytes() != value_bytes) {
        error = "demand_basis_new_day_reused_stale_lookup_or_values";
        return false;
    }

    // Two settlements share a market and climate, but a local modifier changes
    // the physical basket and hence the price seen by the second household.
    {
        using Runtime = NativeEconomyRuntime;
        auto preview = std::make_unique<Runtime>();
        auto &r = *preview;
        r._cell_count = 2;
        r._epoch_active = true;
        r._epoch_country_count = 1;
        r._epoch_cell_country = {0, 0};
        r._epoch_country_variant_available = {1};
        r._good_ids = {"grain"};
        r._need_ids = {"food"};
        r._signatures = {{0, 0, 0}};
        r._ethnicity_need_factor_q16 = {Runtime::Q16_ONE};
        r._plans = {{0, 1}};
        r._needs.resize(1);
        r._needs[0].stable_id = 0;
        r._needs[0].variant_count = 1;
        r._needs[0].base_qty_per_person = 1000;
        r._needs[0].wealth_lut_q16.fill(Runtime::Q16_ONE);
        r._variants.resize(1);
        r._variants[0].component_count = 1;
        r._variants[0].reference_unit_price = 1000;
        r._variants[0].wealth_lut_q16.fill(Runtime::Q16_ONE);
        r._components = {{0, Runtime::GOODS_SCALE}};
        r._local_factors.household_use = {3};
        r._local_factors.values[r._local_factors.key(1, 3)] = Runtime::Q16_ONE * 2;
        r._local_factors.cell_flags = {0, Runtime::LocalEconomyFactors::HAS_LOCAL_VALUE |
            Runtime::LocalEconomyFactors::HAS_HOUSEHOLD_USE};
        auto &market = r.market_store();
        market.market_count = 1;
        market.good_count = 1;
        market.cell_to_market = {0, 0};
        market.price = {1000};
        market.stock = {1000};
        auto &pop = r.population_store();
        pop.clear(2);
        const int32_t a = pop.allocate_slot(0, 0), b = pop.allocate_slot(1, 0);
        pop.population.write_scalar(a, 1);
        pop.population.write_scalar(b, 1);
        int64_t expected_sat = 0, actual_sat = 0;
        std::vector<int64_t> expected, actual;
        r.compute_cohort_demand_preview(b, 0, warm, nullptr, 10000, expected, expected_sat);
        {
            Runtime::LivingCostMemoScope scope(r, false, false, true);
            int64_t scratch_sat = 0;
            r.compute_cohort_demand_preview(a, 0, warm, nullptr, 10000, actual, scratch_sat);
            r.compute_cohort_demand_preview(b, 0, warm, nullptr, 10000, actual, actual_sat);
        }
        if (expected.size() != 1 || expected[0] <= 0 || expected != actual || actual_sat != expected_sat) {
            error = "demand_preview_shared_market_local_factor_mismatch";
            return false;
        }
    }
    constexpr int32_t dense_cells = 3;
    auto dense = std::make_unique<NativeEconomyRuntime>();
    dense->_cell_count = dense_cells;
    dense->_needs.resize(1);
    for (int32_t cell = 0; cell < dense_cells; ++cell)
        dense->register_demand_basis_cell(cell);
    if (dense->_demand_basis_cache.values.capacity() >
            dense_cells * dense->demand_basis_row_width()) {
        error = "demand_basis_dense_world_capacity_exceeds_its_cell_count";
        return false;
    }
    return true;
}

} // namespace pk
