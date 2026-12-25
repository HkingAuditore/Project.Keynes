#include "economy_runtime.h"
#include "economy_cohort_move_cash.h"
#include "economy_runtime_internal_external_types.inc"

#include <algorithm>

namespace pk {

int64_t NativeEconomyRuntime::plan_cohort_move_cash(int32_t source_slot,
        int32_t destination_cell, int64_t moved_population,
        uint64_t preferred_family_handle, bool preferred_family_strict,
        bool *will_drain_out, int32_t target_profession) {
    if (will_drain_out != nullptr) *will_drain_out = false;
    if (source_slot < 0 ||
        source_slot >= static_cast<int32_t>(population_store().active.size()))
        return 0;
    const int64_t source_pop = std::max<int64_t>(0,
        population_store().population[source_slot]);
    const int64_t move_pop = std::min(std::max<int64_t>(0, moved_population), source_pop);
    if (move_pop == 0) return 0;
    if (will_drain_out != nullptr) *will_drain_out = move_pop == source_pop;
    const int64_t source_funds = std::max<int64_t>(0,
        population_store().funds[source_slot]);
    if (family_memberships().empty()) {
        // No family lanes anywhere: the whole cohort is anonymous and the move
        // is the plain per-capita share (same as before the split existed).
        return cohort_move_cash(source_funds, source_pop, move_pop, false, 0, 0,
            0, 0, _saturation_count, mul_div_sat);
    }
    // Same split the write performs: resolve the family/anonymous parties
    // first, then let the shared rule turn that split into cash.
    const int64_t anonymous_moved = plan_family_membership_move(source_slot,
        destination_cell, move_pop, preferred_family_handle, preferred_family_strict,
        target_profession);
    int64_t family_claim = 0;
    int64_t family_people = 0;
    int64_t moved_claim = 0;
    for (int32_t edge : _family_edge_scratch) {
        family_people += std::max<int64_t>(0, family_memberships()[edge].people);
        family_claim += std::max<int64_t>(0, family_memberships()[edge].cash_claim);
    }
    for (const FamilyMovePlanRow &row : _family_move_plan)
        moved_claim = saturating_add(moved_claim, row.claim, _saturation_count);
    const bool family_plan_valid = move_pop < source_pop &&
        !_family_edge_scratch.empty();
    const int64_t anonymous_people = std::max<int64_t>(0, source_pop - family_people);
    return cohort_move_cash(source_funds, source_pop, move_pop, family_plan_valid,
        moved_claim, family_claim, anonymous_moved, anonymous_people,
        _saturation_count, mul_div_sat);
}

bool NativeEconomyRuntime::move_cohort_population(int32_t source, int32_t dest_cell,
                                                   int32_t dest_signature,
                                                   int64_t requested_pop,
                                                   std::string &error,
                                                   bool *source_drained_out,
                                                   uint64_t preferred_family_handle,
                                                   bool preferred_family_strict) {
    if (source_drained_out != nullptr) *source_drained_out = false;
    const int32_t source_cell = population_store().page_cell[source / COHORT_PAGE_SIZE];
    const int64_t source_handle = static_cast<int64_t>(population_store().handle_for_slot(source));
    const int32_t cmd_cell = dest_cell;
    const int32_t cmd_signature = dest_signature;
    const int64_t source_pop = std::max<int64_t>(0, population_store().population[source]);
    const int64_t move_pop = std::min(std::max<int64_t>(0, requested_pop), source_pop);
    if (move_pop == 0) return true;
    _structural_touched_cells.push_back(source_cell);
    _structural_touched_cells.push_back(cmd_cell);
    // Money follows people: family members carry their per-capita claim,
    // anonymous movers the per-capita anonymous remainder. Resolved through the
    // shared rule so the portfolio replay and the investment pre-write gate
    // compute exactly this transfer (economy_cohort_move_cash.h).
    bool will_drain = false;
    const int32_t target_profession =
        cmd_signature >= 0 && cmd_signature < static_cast<int32_t>(_signatures.size())
            ? _signatures[static_cast<size_t>(cmd_signature)].profession_id
            : -1;
    const int64_t move_funds = plan_cohort_move_cash(source, cmd_cell, move_pop,
        preferred_family_handle, preferred_family_strict, &will_drain,
        target_profession);
    (void)will_drain;
    const int64_t move_income = move_pop == source_pop
                                    ? population_store().epoch_income[source]
                                    : mul_div_sat(population_store().epoch_income[source], move_pop, source_pop,
                                                  _saturation_count);
    const int64_t move_expense = move_pop == source_pop
                                     ? population_store().epoch_expense[source]
                                     : mul_div_sat(population_store().epoch_expense[source], move_pop, source_pop,
                                                   _saturation_count);
    const int64_t move_in_kind = move_pop == source_pop
                                     ? population_store().epoch_in_kind_income[source]
                                     : mul_div_sat(population_store().epoch_in_kind_income[source],
                                                   move_pop, source_pop, _saturation_count);
    const int64_t move_ema = move_pop == source_pop
                                 ? population_store().income_ema[source]
                                 : mul_div_sat(population_store().income_ema[source], move_pop, source_pop,
                                               _saturation_count);
    const int64_t move_residual = move_pop == source_pop
                                      ? population_store().demography_residual[source]
                                      : mul_div_sat(population_store().demography_residual[source], move_pop,
                                                    source_pop, _saturation_count);
    const int64_t move_tax_paid = move_pop == source_pop
                                      ? population_store().epoch_tax_paid[source]
                                      : mul_div_sat(population_store().epoch_tax_paid[source],
                                                    move_pop, source_pop, _saturation_count);
    const int64_t move_subsidy = move_pop == source_pop
                                     ? population_store().epoch_subsidy_received[source]
                                     : mul_div_sat(population_store().epoch_subsidy_received[source],
                                                   move_pop, source_pop, _saturation_count);
    const int64_t move_baseline_ema = move_pop == source_pop
                                          ? population_store().income_baseline_ema[source]
                                          : mul_div_sat(population_store().income_baseline_ema[source],
                                                        move_pop, source_pop, _saturation_count);
    const uint16_t move_satisfaction = population_store().needs_satisfaction[source];
    const uint16_t move_composite = population_store().composite_satisfaction[source];
    const uint8_t move_worst_dimension = population_store().worst_dimension_id[source];

    const int64_t source_population_before = population_store().population[source];
    const int64_t source_funds_before = population_store().funds[source];
    const int64_t source_income_before = population_store().epoch_income[source];
    const int64_t source_expense_before = population_store().epoch_expense[source];
    const int64_t source_ema_before = population_store().income_ema[source];
    const int64_t source_residual_before = population_store().demography_residual[source];

    const int32_t destination = population_store().allocate_slot(cmd_cell, static_cast<uint32_t>(cmd_signature));
    if (destination < 0) {
        _family_move_plan.clear();
        error = "structural_destination_allocation_failed";
        return false;
    }
    const int64_t destination_pop_before = population_store().population[destination];
    if ((move_pop == source_pop && slot_has_merchant_profession(source)) ||
        (destination_pop_before == 0 && slot_has_merchant_profession(destination)))
        _merchant_ranges_dirty = true;
    const int64_t destination_funds_before = population_store().funds[destination];
    const int64_t destination_income_before = population_store().epoch_income[destination];
    const int64_t destination_expense_before = population_store().epoch_expense[destination];
    const int64_t destination_ema_before = population_store().income_ema[destination];
    const int64_t destination_residual_before = population_store().demography_residual[destination];
    touch_accounting_slot(destination);
    audit_touch_population_lane(destination);
    const int64_t destination_handle = static_cast<int64_t>(
        population_store().handle_for_slot(destination));
    population_store().population.write_scalar(destination, saturating_add(destination_pop_before, move_pop,
                                                         _saturation_count), market_mutation_sink());
    population_store().funds.write_scalar(destination, saturating_add(population_store().funds[destination], move_funds,
                                                    _saturation_count), market_mutation_sink());
    population_store().epoch_income.write_scalar(destination, saturating_add(
        population_store().epoch_income[destination], move_income, _saturation_count), market_mutation_sink());
    population_store().epoch_expense.write_scalar(destination, saturating_add(
        population_store().epoch_expense[destination], move_expense, _saturation_count), market_mutation_sink());
    population_store().epoch_in_kind_income.write_scalar(destination, saturating_add(
        population_store().epoch_in_kind_income[destination], move_in_kind, _saturation_count), market_mutation_sink());
    population_store().income_ema.write_scalar(destination, saturating_add(population_store().income_ema[destination],
                                                         move_ema, _saturation_count), market_mutation_sink());
    population_store().demography_residual.write_scalar(destination, saturating_add(
        population_store().demography_residual[destination], move_residual, _saturation_count), market_mutation_sink());
    population_store().epoch_tax_paid.write_scalar(destination, saturating_add(
        population_store().epoch_tax_paid[destination], move_tax_paid, _saturation_count), market_mutation_sink());
    population_store().epoch_subsidy_received.write_scalar(destination, saturating_add(
        population_store().epoch_subsidy_received[destination], move_subsidy, _saturation_count), market_mutation_sink());
    population_store().income_baseline_ema.write_scalar(destination, saturating_add(
        population_store().income_baseline_ema[destination], move_baseline_ema,
        _saturation_count), market_mutation_sink());
    // Satisfaction is an intensive per-capita quantity, so merging two cohorts
    // blends it by population rather than summing it.
    const int64_t merged_pop = population_store().population[destination];
    const auto blend_satisfaction = [&](uint16_t destination_value,
                                        uint16_t incoming_value) -> uint16_t {
        if (merged_pop <= 0) return static_cast<uint16_t>(Q16_ONE - 1);
        const int64_t weighted = saturating_add(
            mul_div_sat(destination_value, destination_pop_before, 1, _saturation_count),
            mul_div_sat(incoming_value, move_pop, 1, _saturation_count),
            _saturation_count);
        return static_cast<uint16_t>(
            std::clamp<int64_t>(weighted / merged_pop, 0, Q16_ONE - 1));
    };
    population_store().needs_satisfaction.write_scalar(destination, blend_satisfaction(
        population_store().needs_satisfaction[destination], move_satisfaction), market_mutation_sink());
    population_store().composite_satisfaction.write_scalar(destination, blend_satisfaction(
        population_store().composite_satisfaction[destination], move_composite), market_mutation_sink());
    {
        const size_t destination_base =
            static_cast<size_t>(destination) * static_cast<size_t>(SAT_DIM_COUNT);
        const size_t source_base =
            static_cast<size_t>(source) * static_cast<size_t>(SAT_DIM_COUNT);
        for (int32_t dim = 0; dim < SAT_DIM_COUNT; ++dim) {
            population_store().satisfaction_dims.write_scalar(destination_base + static_cast<size_t>(dim), blend_satisfaction(
                    population_store().satisfaction_dims[destination_base +
                                                  static_cast<size_t>(dim)],
                    population_store().satisfaction_dims[source_base + static_cast<size_t>(dim)]), market_mutation_sink());
        }
    }
    if (destination_pop_before <= 0)
        population_store().worst_dimension_id.write_scalar(destination, move_worst_dimension, market_mutation_sink());

    audit_touch_population_lane(source);
    population_store().population.write_scalar(source, population_store().population[source] - (move_pop), market_mutation_sink());
    population_store().clamp_employment_to_population(source, market_mutation_sink());
    population_store().funds.write_scalar(source, population_store().funds[source] - (move_funds), market_mutation_sink());
    population_store().epoch_income.write_scalar(source, population_store().epoch_income[source] - (move_income), market_mutation_sink());
    population_store().epoch_expense.write_scalar(source, population_store().epoch_expense[source] - (move_expense), market_mutation_sink());
    population_store().epoch_in_kind_income.write_scalar(source, population_store().epoch_in_kind_income[source] - (move_in_kind), market_mutation_sink());
    population_store().income_ema.write_scalar(source, population_store().income_ema[source] - (move_ema), market_mutation_sink());
    population_store().epoch_tax_paid.write_scalar(source, population_store().epoch_tax_paid[source] - (move_tax_paid), market_mutation_sink());
    population_store().epoch_subsidy_received.write_scalar(source, population_store().epoch_subsidy_received[source] - (move_subsidy), market_mutation_sink());
    population_store().income_baseline_ema.write_scalar(source, population_store().income_baseline_ema[source] - (move_baseline_ema), market_mutation_sink());
    population_store().demography_residual.write_scalar(source, population_store().demography_residual[source] - (move_residual), market_mutation_sink());
    if (!family_memberships().empty())
        move_family_membership(source, destination, move_funds);
    if (population_store().population[source] == 0) {
        // Any rounding residue is money, not an implicit burn.
        const int64_t residue_funds = population_store().funds[source];
        const int64_t country_handle = _country_runtime == nullptr ? 0
            : country_reads().country_handle_for_cell(source_cell);
        int64_t moved = 0;
        std::string cohort_cash_error;
        if (!coordinate_country_cohort_cash(
                source, country_handle,
                CountryApi::ECONOMY_ASSET_CASH_FROM_COHORT,
                residue_funds, moved, cohort_cash_error)) {
            error = cohort_cash_error.empty()
                ? "country_treasury_residue_transfer_failed" : cohort_cash_error;
            return false;
        }
        if (moved != residue_funds) {
            // Same gate soft-unavailable path as STRUCTURAL_REMOVE_EMPTY:
            // keep residual funds on the drained slot until Country peer opens.
            if (moved == 0 &&
                (cohort_cash_error == "country_economy_operation_gate_closed" ||
                 cohort_cash_error == "country_cohort_cash_treasury_unowned" ||
                 cohort_cash_error == "country_cohort_cash_negative_balance")) {
                if (source_drained_out != nullptr) *source_drained_out = false;
                return true;
            }
            error = "country_treasury_residue_transfer_failed";
            return false;
        }
        _structural_funds_to_treasury = saturating_add(
            _structural_funds_to_treasury, residue_funds, _saturation_count);
        population_store().funds.write_scalar(source, 0, market_mutation_sink());
        population_store().release_slot(source);
        population_store().reclaim_empty_pages(source_cell);
        if (source_drained_out != nullptr) *source_drained_out = true;
    }
    std::vector<EventLeg> legs;
    if (trace_detail_for_cell(source_cell) || trace_detail_for_cell(cmd_cell)) {
        legs.push_back({FIELD_COHORT_POPULATION, SUBJECT_COHORT, source_handle, -1,
                        source_population_before, source_population_before - move_pop});
        legs.push_back({FIELD_COHORT_FUNDS, SUBJECT_COHORT, source_handle, -1,
                        source_funds_before, source_funds_before - move_funds});
        legs.push_back({FIELD_COHORT_EPOCH_INCOME, SUBJECT_COHORT, source_handle, -1,
                        source_income_before, source_income_before - move_income});
        legs.push_back({FIELD_COHORT_EPOCH_EXPENSE, SUBJECT_COHORT, source_handle, -1,
                        source_expense_before, source_expense_before - move_expense});
        legs.push_back({FIELD_COHORT_INCOME_EMA, SUBJECT_COHORT, source_handle, -1,
                        source_ema_before, source_ema_before - move_ema});
        legs.push_back({FIELD_COHORT_DEMOGRAPHY_RESIDUAL, SUBJECT_COHORT,
                        source_handle, -1, source_residual_before,
                        source_residual_before - move_residual});
        legs.push_back({FIELD_COHORT_POPULATION, SUBJECT_COHORT, destination_handle, -1,
                        destination_pop_before, population_store().population[destination]});
        legs.push_back({FIELD_COHORT_FUNDS, SUBJECT_COHORT, destination_handle, -1,
                        destination_funds_before, population_store().funds[destination]});
        legs.push_back({FIELD_COHORT_EPOCH_INCOME, SUBJECT_COHORT, destination_handle, -1,
                        destination_income_before, population_store().epoch_income[destination]});
        legs.push_back({FIELD_COHORT_EPOCH_EXPENSE, SUBJECT_COHORT, destination_handle, -1,
                        destination_expense_before, population_store().epoch_expense[destination]});
        legs.push_back({FIELD_COHORT_INCOME_EMA, SUBJECT_COHORT, destination_handle, -1,
                        destination_ema_before, population_store().income_ema[destination]});
        legs.push_back({FIELD_COHORT_DEMOGRAPHY_RESIDUAL, SUBJECT_COHORT,
                        destination_handle, -1, destination_residual_before,
                        population_store().demography_residual[destination]});
    }
    trace_append(EVENT_STRUCTURAL_CHANGE,
                 static_cast<int32_t>(Stage::STRUCTURAL_COMMIT), source_cell,
                 SUBJECT_COHORT, source_handle, cmd_signature, cmd_cell,
                 move_pop, move_funds, source_cell, cmd_cell,
                 legs.empty() ? nullptr : &legs);
    if (source_cell != cmd_cell) {
        if (source_cell >= 0 && source_cell < static_cast<int32_t>(_cell_moved_out.size()))
            _cell_moved_out[static_cast<size_t>(source_cell)] =
                saturating_add(_cell_moved_out[static_cast<size_t>(source_cell)],
                    move_pop, _saturation_count);
        if (cmd_cell >= 0 && cmd_cell < static_cast<int32_t>(_cell_moved_in.size()))
            _cell_moved_in[static_cast<size_t>(cmd_cell)] =
                saturating_add(_cell_moved_in[static_cast<size_t>(cmd_cell)],
                    move_pop, _saturation_count);
    }
    return true;
}

bool NativeEconomyRuntime::run_domestic_free_migration(std::string &error) {
    if (_unemployed_profession_id < 0 || _cell_count.get() <= 0 ||
        _epoch_country_count <= 0 ||
        _epoch_country_political_regime_capabilities.empty() ||
        _epoch_cell_country.size() < static_cast<size_t>(_cell_count.get())) {
        return true;
    }

    const int32_t country_count = std::min<int32_t>(
        _epoch_country_count,
        static_cast<int32_t>(_epoch_country_political_regime_capabilities.size()));
    bool any_enabled = false;
    for (int32_t country = 0; country < country_count; ++country) {
        if ((_epoch_country_political_regime_capabilities[static_cast<size_t>(country)] &
             CountryApi::CAP_DOMESTIC_FREE_MIGRATION) != 0) {
            any_enabled = true;
            break;
        }
    }
    if (!any_enabled) return true;

    struct CellMigrationStats {
        int32_t cell = -1;
        int32_t component = 0;
        int64_t total_pop = 0;
        int64_t unemployed_pop = 0;
        int64_t open_jobs = 0;
        int64_t remaining_job_deficit = 0;
        int64_t remaining_relief_cap = 0;
        std::vector<int32_t> unemployed_slots;
    };

    const int32_t cell_count = _cell_count.get();
    const bool has_building_offsets =
        _building_cell_offsets.size() == static_cast<size_t>(cell_count + 1);
    const bool has_neighbors = _trade_topology.ready &&
        _trade_topology.neighbors.size() >= static_cast<size_t>(cell_count) * 6u;
    std::vector<int32_t> cell_to_local(static_cast<size_t>(cell_count), -1);

    for (int32_t country = 0; country < country_count; ++country) {
        if ((_epoch_country_political_regime_capabilities[static_cast<size_t>(country)] &
             CountryApi::CAP_DOMESTIC_FREE_MIGRATION) == 0) {
            continue;
        }
        const uint8_t water_cap = water_capability_for_country(country, true);
        std::vector<CellMigrationStats> cells;
        for (int32_t cell = 0; cell < cell_count; ++cell) {
            if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
            int32_t comp = 0;
            if (_trade_topology.ready) {
                comp = trade_component_for(cell, water_cap);
                if (comp < 0) continue;
            }
            CellMigrationStats stats;
            stats.cell = cell;
            stats.component = comp;
            population_store().for_each_in_cell(cell, [&](int32_t slot) {
                const int64_t pop = std::max<int64_t>(
                    0, population_store().population[slot]);
                if (pop <= 0) return;
                stats.total_pop = saturating_add(
                    stats.total_pop, pop, _saturation_count);
                const int32_t sig = population_store().signature_id[slot];
                if (sig >= 0 && sig < static_cast<int32_t>(_signatures.size()) &&
                    _signatures[static_cast<size_t>(sig)].profession_id ==
                        _unemployed_profession_id) {
                    stats.unemployed_pop = saturating_add(
                        stats.unemployed_pop, pop, _saturation_count);
                    stats.unemployed_slots.push_back(slot);
                }
            });
            if (has_building_offsets) {
                int64_t job_capacity = 0;
                int64_t jobs_filled = 0;
                int64_t job_sat = 0;
                for (int32_t group_index = _building_cell_offsets[cell];
                     group_index < _building_cell_offsets[cell + 1];
                     ++group_index) {
                    const auto group = building_view(static_cast<size_t>(group_index));
                    if (group.count <= 0 || group.operating_state == 1 ||
                        group.wage_suspended != 0 || group.severe_loss_cycles > 0) {
                        continue;
                    }
                    if (group.type_id < 0 ||
                        group.type_id >= static_cast<int32_t>(_building_types.size()) ||
                        !building_available(cell, group.type_id, true)) {
                        continue;
                    }
                    const BuildingType &type = _building_types[group.type_id];
                    // State/military buildings recruit through military enlistment,
                    // not ordinary labor migration.
                    if (type.kind == 3) continue;
                    const int64_t active_cap_q16 = std::max<int64_t>(
                        group.last_capacity_q16, group.purchase_intent_capacity_q16);
                    const int64_t util_q16 = active_cap_q16 > 0
                        ? std::min<int64_t>(Q16_ONE, active_cap_q16)
                        : Q16_ONE;
                    if (type.owner_slots_per_building > 0) {
                        const int32_t owner_prof =
                            group.owner_signature_id >= 0 &&
                                    group.owner_signature_id <
                                        static_cast<int32_t>(_signatures.size())
                                ? _signatures[static_cast<size_t>(group.owner_signature_id)]
                                      .profession_id
                                : type.owner_profession_id;
                        if (!profession_is_state_service_only(owner_prof)) {
                            const int64_t raw_cap = saturating_mul(
                                group.count, type.owner_slots_per_building, job_sat);
                            const int64_t filled = std::max<int64_t>(0, group.filled_owner);
                            const int64_t eff_cap = std::max<int64_t>(
                                filled, mul_div_sat(raw_cap, util_q16, Q16_ONE, job_sat));
                            job_capacity = saturating_add(job_capacity, eff_cap, job_sat);
                            jobs_filled = saturating_add(jobs_filled, filled, job_sat);
                        }
                    }
                    for (int32_t r = 0; r < type.employee_count; ++r) {
                        const JobRole &role = _building_employee_roles[type.employee_begin + r];
                        if (profession_is_state_service_only(role.profession_id)) continue;
                        const int32_t fi = group.employee_fill_begin + r;
                        const int64_t filled = fi >= 0 &&
                                fi < static_cast<int32_t>(_building_employee_filled.size())
                            ? std::max<int64_t>(0, _building_employee_filled[static_cast<size_t>(fi)])
                            : 0;
                        const int64_t raw_cap = saturating_mul(
                            group.count, std::max<int64_t>(0, role.slots_per_building), job_sat);
                        const int64_t eff_cap = std::max<int64_t>(
                            filled, mul_div_sat(raw_cap, util_q16, Q16_ONE, job_sat));
                        job_capacity = saturating_add(job_capacity, eff_cap, job_sat);
                        jobs_filled = saturating_add(jobs_filled, filled, job_sat);
                    }
                }
                stats.open_jobs = std::max<int64_t>(0, job_capacity - jobs_filled);
            }
            stats.remaining_job_deficit =
                std::max<int64_t>(0, stats.open_jobs - stats.unemployed_pop);
            // Smooth per-epoch cap for non-vacancy low-density absorption,
            // bounded by effective carrying capacity headroom so diffusion
            // never dumps unemployed pops into starving/over-capacity cells.
            int64_t relief_cap =
                stats.total_pop > 0
                    ? std::max<int64_t>(1, stats.total_pop / 20)
                    : 0;
            if (static_cast<size_t>(cell) < _cell_carrying_k_eff.size() &&
                _cell_carrying_k_eff[static_cast<size_t>(cell)] > 0) {
                const int64_t headroom = std::max<int64_t>(
                    0, _cell_carrying_k_eff[static_cast<size_t>(cell)] - stats.total_pop);
                relief_cap = std::min(relief_cap, headroom);
            }
            stats.remaining_relief_cap = relief_cap;
            cells.push_back(std::move(stats));
        }
        if (cells.size() < 2) continue;

        for (size_t i = 0; i < cells.size(); ++i) {
            cell_to_local[static_cast<size_t>(cells[i].cell)] = static_cast<int32_t>(i);
        }

        // Bounded deterministic BFS over domestic cells to prefer nearer destinations.
        constexpr int32_t MAX_HOP_DIST = 64;
        constexpr int32_t FAR_HOP_DIST = 128;
        std::vector<int32_t> hop_dist(cells.size(), FAR_HOP_DIST);
        std::vector<size_t> bfs_queue;
        bfs_queue.reserve(cells.size());
        auto compute_hop_distances = [&](size_t src_local) {
            std::fill(hop_dist.begin(), hop_dist.end(), FAR_HOP_DIST);
            hop_dist[src_local] = 0;
            if (!has_neighbors) return;
            bfs_queue.clear();
            bfs_queue.push_back(src_local);
            size_t head = 0;
            while (head < bfs_queue.size()) {
                const size_t cur = bfs_queue[head++];
                const int32_t cur_d = hop_dist[cur];
                if (cur_d >= MAX_HOP_DIST) continue;
                const int32_t cur_cell = cells[cur].cell;
                const size_t base = static_cast<size_t>(cur_cell) * 6u;
                for (size_t e = 0; e < 6u; ++e) {
                    const int32_t nb = _trade_topology.neighbors[base + e];
                    if (nb < 0 || nb >= cell_count) continue;
                    const int32_t nb_local = cell_to_local[static_cast<size_t>(nb)];
                    if (nb_local < 0) continue;
                    if (hop_dist[static_cast<size_t>(nb_local)] <= cur_d + 1) continue;
                    hop_dist[static_cast<size_t>(nb_local)] = cur_d + 1;
                    bfs_queue.push_back(static_cast<size_t>(nb_local));
                }
            }
        };

        auto move_unemployed_between = [&](CellMigrationStats &src,
                                           CellMigrationStats &dst,
                                           int64_t want) -> bool {
            int64_t remaining = want;
            for (size_t i = 0; i < src.unemployed_slots.size() && remaining > 0; ++i) {
                const int32_t slot = src.unemployed_slots[i];
                if (slot < 0 ||
                    slot >= static_cast<int32_t>(population_store().active.size()) ||
                    population_store().active[slot] == 0) {
                    continue;
                }
                const int64_t avail = std::max<int64_t>(
                    0, population_store().population[slot]);
                if (avail <= 0) continue;
                const int64_t take = std::min(avail, remaining);
                const int32_t sig = population_store().signature_id[slot];
                bool drained = false;
                if (!move_cohort_population(slot, dst.cell, sig, take, error,
                                            &drained)) {
                    return false;
                }
                remaining -= take;
                src.unemployed_pop = std::max<int64_t>(0, src.unemployed_pop - take);
                src.total_pop = std::max<int64_t>(0, src.total_pop - take);
                dst.unemployed_pop = saturating_add(
                    dst.unemployed_pop, take, _saturation_count);
                dst.total_pop = saturating_add(
                    dst.total_pop, take, _saturation_count);
            }
            return true;
        };

        // Pass 1: pull domestic excess unemployed toward domestic cells with net
        // active open building vacancies in the same reachable component, weighted
        // by proximity so nearby job centers attract labor before distant ones.
        std::vector<size_t> vacancy_dests;
        for (size_t i = 0; i < cells.size(); ++i) {
            if (cells[i].remaining_job_deficit > 0) vacancy_dests.push_back(i);
        }

        for (size_t si = 0; si < cells.size(); ++si) {
            CellMigrationStats &src = cells[si];
            const int64_t excess = src.unemployed_pop - src.open_jobs;
            if (excess <= 0 || src.unemployed_pop < 2) continue;
            // Require meaningful slack (either >= 10% unemployment or >= 5 excess).
            const bool has_slack =
                (src.total_pop > 0 && src.unemployed_pop * 10 >= src.total_pop) ||
                excess >= 5;
            if (!has_slack) continue;
            int64_t out_budget = std::max<int64_t>(1, excess / 10);
            const int8_t src_pop_decree =
                static_cast<size_t>(src.cell) < _epoch_cell_population_decree.size()
                    ? _epoch_cell_population_decree[static_cast<size_t>(src.cell)] : 0;
            if (src_pop_decree == 2) {
                int64_t decree_sat = 0;
                out_budget = saturating_add(out_budget, std::max<int64_t>(1, out_budget / 2), decree_sat);
            }
            out_budget = std::min(out_budget, excess);

            auto pop_decree_weight = [&](int32_t c) -> int64_t {
                const int8_t d = static_cast<size_t>(c) < _epoch_cell_population_decree.size()
                    ? _epoch_cell_population_decree[static_cast<size_t>(c)] : 0;
                return d == 1 ? 135 : (d == 2 ? 70 : 100);
            };

            compute_hop_distances(si);
            std::vector<size_t> local_vacancy_dests;
            local_vacancy_dests.reserve(vacancy_dests.size());
            for (const size_t di : vacancy_dests) {
                if (di == si) continue;
                if (cells[di].component != src.component) continue;
                if (cells[di].remaining_job_deficit <= 0) continue;
                local_vacancy_dests.push_back(di);
            }
            std::sort(local_vacancy_dests.begin(), local_vacancy_dests.end(),
                      [&](size_t a, size_t b) {
                          const int64_t da = static_cast<int64_t>(hop_dist[a]) + 1;
                          const int64_t db = static_cast<int64_t>(hop_dist[b]) + 1;
                          // Compare remaining_job_deficit * decree_weight / (hop + 1) without float division.
                          const int64_t lhs = cells[a].remaining_job_deficit * pop_decree_weight(cells[a].cell) * db;
                          const int64_t rhs = cells[b].remaining_job_deficit * pop_decree_weight(cells[b].cell) * da;
                          if (lhs != rhs) return lhs > rhs;
                          if (hop_dist[a] != hop_dist[b]) return hop_dist[a] < hop_dist[b];
                          if (cells[a].remaining_job_deficit != cells[b].remaining_job_deficit) {
                              return cells[a].remaining_job_deficit > cells[b].remaining_job_deficit;
                          }
                          return cells[a].cell < cells[b].cell;
                      });

            for (const size_t di : local_vacancy_dests) {
                if (out_budget <= 0) break;
                CellMigrationStats &dst = cells[di];
                if (dst.remaining_job_deficit <= 0) continue;
                const int64_t send =
                    std::min(out_budget, dst.remaining_job_deficit);
                if (send <= 0) continue;
                if (!move_unemployed_between(src, dst, send)) return false;
                dst.remaining_job_deficit -= send;
                out_budget -= send;
            }

            // Pass 2: if high unemployment persists (>= 20%), gently diffuse
            // excess unemployed to nearer, sparser, under-capacity, lower-unemployment
            // settled domestic cells in the same reachable component.
            if (out_budget <= 0 || src.total_pop <= 0 ||
                src.unemployed_pop * 5 < src.total_pop) {
                continue;
            }
            int64_t relief_budget = std::max<int64_t>(1, out_budget / 2);
            std::vector<size_t> relief_dests;
            for (size_t di = 0; di < cells.size(); ++di) {
                if (di == si) continue;
                const CellMigrationStats &dst = cells[di];
                if (dst.component != src.component) continue;
                if (dst.total_pop <= 0 || dst.remaining_relief_cap <= 0) continue;
                if (dst.total_pop * 2 > src.total_pop) continue;
                // dst unemployment rate must be at least 10pp lower than src.
                const int64_t src_rate_bp =
                    (src.unemployed_pop * 10000) / src.total_pop;
                const int64_t dst_rate_bp =
                    (dst.unemployed_pop * 10000) / dst.total_pop;
                if (dst_rate_bp + 1000 > src_rate_bp) continue;
                relief_dests.push_back(di);
            }
            std::sort(relief_dests.begin(), relief_dests.end(),
                      [&](size_t a, size_t b) {
                          if (hop_dist[a] != hop_dist[b]) {
                              return hop_dist[a] < hop_dist[b];
                          }
                          if (cells[a].total_pop != cells[b].total_pop) {
                              return cells[a].total_pop < cells[b].total_pop;
                          }
                          return cells[a].cell < cells[b].cell;
                      });
            for (const size_t di : relief_dests) {
                if (relief_budget <= 0) break;
                CellMigrationStats &dst = cells[di];
                const int64_t send =
                    std::min(relief_budget, dst.remaining_relief_cap);
                if (send <= 0) continue;
                if (!move_unemployed_between(src, dst, send)) return false;
                dst.remaining_relief_cap -= send;
                relief_budget -= send;
            }
        }
        for (size_t i = 0; i < cells.size(); ++i) {
            cell_to_local[static_cast<size_t>(cells[i].cell)] = -1;
        }
    }
    return true;
}


// Country/Economy asset backpressure surfaced from inside a cursor-driven
// stage drain. The cursor has not advanced past the failing command, so the
// same command replays on the next pulse. Drain the peer queue on the way out
// so Country-origin terminals keep landing while this stage is parked;
// otherwise the Country plan window that caused the park can never close.

} // namespace pk
