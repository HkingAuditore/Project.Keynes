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
             kFreeMigrationCap) != 0) {
            any_enabled = true;
            break;
        }
    }
    if (!any_enabled) return true;

    constexpr int32_t kMaxHopDist = 64;
    constexpr int32_t kFarHopDist = 128;
    constexpr int64_t kUnboundedHeadroom = std::numeric_limits<int64_t>::max() / 4;
    // Baseline attraction for an active vacancy (0.1 currency/day at MONEY_SCALE=10000).
    // Keeps cold-start zero-surplus vacancies attractive without overshadowing real wage gaps.
    static constexpr int64_t kVacancyBaseAttraction = 1000;
    static constexpr int64_t kMaxWeightScalar = 1000000000LL;
    static constexpr int64_t kMaxUtilityScalar = 100000000LL;

    struct WeightedTarget {
        size_t index = 0;
        int64_t weight = 0;
        int64_t cap = 0;
        int32_t dist = 0;
        int64_t tie_deficit = 0;
        int32_t tie_id = 0;
        int64_t assigned = 0;
    };

    auto allocate_weighted_shares = [](int64_t budget,
                                       std::vector<WeightedTarget> &targets,
                                       int64_t &sat_count) {
        if (budget <= 0 || targets.empty()) return;
        std::sort(targets.begin(), targets.end(),
                  [](const WeightedTarget &a, const WeightedTarget &b) {
                      if (a.weight != b.weight) return a.weight > b.weight;
                      if (a.dist != b.dist) return a.dist < b.dist;
                      if (a.tie_deficit != b.tie_deficit) {
                          return a.tie_deficit > b.tie_deficit;
                      }
                      return a.tie_id < b.tie_id;
                  });
        int64_t remaining = budget;
        int64_t total_weight = 0;
        int64_t max_weight = 0;
        for (const WeightedTarget &t : targets) {
            if (t.cap <= 0 || t.weight <= 0) continue;
            if (t.weight > max_weight) max_weight = t.weight;
        }
        if (max_weight <= 0) return;
        const int64_t max_allowed_each = std::max<int64_t>(
            1, kMaxWeightScalar / std::max<int64_t>(1, static_cast<int64_t>(targets.size())));
        const int64_t scale_div = max_weight > max_allowed_each
            ? (max_weight + max_allowed_each - 1) / max_allowed_each
            : 1;
        for (WeightedTarget &t : targets) {
            if (t.cap <= 0 || t.weight <= 0) {
                t.weight = 0;
                continue;
            }
            t.weight = std::max<int64_t>(1, t.weight / scale_div);
            total_weight = saturating_add(total_weight, t.weight, sat_count);
        }
        if (total_weight <= 0) return;
        for (WeightedTarget &t : targets) {
            if (t.cap <= 0 || t.weight <= 0) continue;
            const int64_t share = std::min(
                t.cap, mul_div_sat(budget, t.weight, total_weight, sat_count));
            t.assigned = share;
            remaining -= share;
        }
        for (int round = 0; round < 2 && remaining > 0; ++round) {
            bool progressed = false;
            for (WeightedTarget &t : targets) {
                if (remaining <= 0) break;
                const int64_t slack = t.cap - t.assigned;
                if (slack <= 0 || t.weight <= 0) continue;
                const int64_t give = round == 0 ? 1 : std::min(remaining, slack);
                t.assigned += give;
                remaining -= give;
                progressed = true;
            }
            if (!progressed) break;
        }
    };

    auto fnv_mix_u64 = [](uint64_t h, uint64_t v) -> uint64_t {
        h ^= v;
        h *= 1099511628211ULL;
        return h;
    };
    auto decree_weight_pct = [](int8_t decree) -> int64_t {
        return decree == 1 ? 135 : (decree == 2 ? 70 : 100);
    };
    auto compute_ht_utility = [](int64_t open_jobs,
                                 int64_t unemployed_pop,
                                 int64_t avg_net_income,
                                 int64_t avg_sat_q16,
                                 int64_t decree_pct,
                                 int64_t &sat_count) -> int64_t {
        if (open_jobs <= 0) return 0;
        const int64_t denom = saturating_add(
            saturating_add(open_jobs, std::max<int64_t>(0, unemployed_pop), sat_count),
            1, sat_count);
        const int64_t p_emp_q16 = std::clamp<int64_t>(
            mul_div_sat(open_jobs, Q16_ONE, denom, sat_count), 0, Q16_ONE);
        const int64_t pos_net = std::max<int64_t>(0, avg_net_income);
        const int64_t raw_signal = saturating_add(pos_net, kVacancyBaseAttraction, sat_count);
        const int64_t expected = mul_div_sat(raw_signal, p_emp_q16, Q16_ONE, sat_count);
        const int64_t sat_clamped = std::clamp<int64_t>(avg_sat_q16, 0, Q16_ONE);
        const int64_t sat_pct = 70 + (sat_clamped * 50) / Q16_ONE;
        return std::clamp<int64_t>(
            mul_div_sat(expected, sat_pct * decree_pct, 10000, sat_count),
            0, kMaxUtilityScalar);
    };

    const int32_t cell_count = _cell_count.get();
    const bool has_building_offsets =
        _building_cell_offsets.size() == static_cast<size_t>(cell_count + 1);
    const bool has_neighbors = _trade_topology.ready &&
        _trade_topology.neighbors.size() >= static_cast<size_t>(cell_count) * 6u;
    const int32_t district_count = static_cast<int32_t>(_district_centers.size());
    const int32_t n_eth = static_cast<int32_t>(_ethnicity_ids.size());

    // Ensure derived-only district-center distance cache matches current topology.
    uint64_t water_cap_hash = 1469598103934665603ULL;
    for (int32_t c = 0; c < country_count; ++c) {
        water_cap_hash = fnv_mix_u64(
            water_cap_hash, static_cast<uint64_t>(water_capability_for_country(c, true)));
    }
    const bool cache_valid =
        _migration_distance_cache.valid &&
        _migration_distance_cache.topology_generation == _trade_topology.topology_generation &&
        _migration_distance_cache.topology_hash == _trade_topology.topology_hash &&
        _migration_distance_cache.component_country_hash == _trade_topology.component_country_hash &&
        _migration_distance_cache.district_topology_hash == _last_district_topology_hash &&
        _migration_distance_cache.water_cap_hash == water_cap_hash &&
        _migration_distance_cache.cell_count == cell_count &&
        _migration_distance_cache.district_count == district_count;
    if (!cache_valid) {
        _migration_distance_cache = {};
        _migration_distance_cache.topology_generation = _trade_topology.topology_generation;
        _migration_distance_cache.topology_hash = _trade_topology.topology_hash;
        _migration_distance_cache.component_country_hash = _trade_topology.component_country_hash;
        _migration_distance_cache.district_topology_hash = _last_district_topology_hash;
        _migration_distance_cache.water_cap_hash = water_cap_hash;
        _migration_distance_cache.cell_count = cell_count;
        _migration_distance_cache.district_count = district_count;
        _migration_distance_cache.dist_cost.assign(
            static_cast<size_t>(district_count) * static_cast<size_t>(district_count),
            kFarHopDist);
        if (district_count > 0) {
            std::vector<int32_t> dist_scratch(static_cast<size_t>(cell_count), kFarHopDist);
            std::vector<int32_t> queue;
            queue.reserve(static_cast<size_t>(cell_count));
            for (int32_t d = 0; d < district_count; ++d) {
                const int32_t center = _district_centers[static_cast<size_t>(d)];
                _migration_distance_cache.dist_cost[
                    static_cast<size_t>(d) * static_cast<size_t>(district_count) +
                    static_cast<size_t>(d)] = 0;
                if (center < 0 || center >= cell_count || !has_neighbors) continue;
                const int32_t owner = _epoch_cell_country[static_cast<size_t>(center)];
                if (owner < 0 || owner >= country_count) continue;
                if ((_epoch_country_political_regime_capabilities[static_cast<size_t>(owner)] &
                     kFreeMigrationCap) == 0) {
                    continue;
                }
                std::fill(dist_scratch.begin(), dist_scratch.end(), kFarHopDist);
                queue.clear();
                dist_scratch[static_cast<size_t>(center)] = 0;
                queue.push_back(center);
                size_t head = 0;
                while (head < queue.size()) {
                    const int32_t cur = queue[head++];
                    const int32_t cur_d = dist_scratch[static_cast<size_t>(cur)];
                    if (cur_d >= kMaxHopDist) continue;
                    const size_t base = static_cast<size_t>(cur) * 6u;
                    for (size_t e = 0; e < 6u; ++e) {
                        const int32_t nb = _trade_topology.neighbors[base + e];
                        if (nb < 0 || nb >= cell_count) continue;
                        if (_epoch_cell_country[static_cast<size_t>(nb)] != owner) continue;
                        if (dist_scratch[static_cast<size_t>(nb)] <= cur_d + 1) continue;
                        dist_scratch[static_cast<size_t>(nb)] = cur_d + 1;
                        queue.push_back(nb);
                    }
                }
                for (int32_t od = 0; od < district_count; ++od) {
                    if (od == d) continue;
                    const int32_t oc = _district_centers[static_cast<size_t>(od)];
                    if (oc < 0 || oc >= cell_count) continue;
                    if (_epoch_cell_country[static_cast<size_t>(oc)] != owner) continue;
                    _migration_distance_cache.dist_cost[
                        static_cast<size_t>(d) * static_cast<size_t>(district_count) +
                        static_cast<size_t>(od)] = dist_scratch[static_cast<size_t>(oc)];
                }
            }
        }
        _migration_distance_cache.valid = true;
    }

    auto expected_role_gross = [&](int32_t cell, const JobRole &role,
                                   int32_t role_index) -> int64_t {
        const int32_t signal = labor_signal_index(cell, role.profession_id);
        const int64_t living_floor = signal >= 0 &&
                signal < static_cast<int32_t>(_labor_signals.role_living_cost.size())
            ? std::max(_labor_signals.base_living_cost[signal],
                       _labor_signals.role_living_cost[signal])
            : 0;
        const int64_t market_quote = signal >= 0 &&
                signal < static_cast<int32_t>(_labor_signals.contract_wage_ema.size())
            ? std::max(_labor_signals.contract_wage_ema[signal],
                       _labor_signals.paid_wage_ema[signal])
            : 0;
        const int64_t contract = role_index >= 0 &&
                role_index < static_cast<int32_t>(_building_role_contract_wage.size())
            ? std::max<int64_t>(0, _building_role_contract_wage[role_index])
            : std::max(living_floor, market_quote);
        if (contract <= 0) return 0;
        const int64_t due = role_index >= 0 &&
                role_index < static_cast<int32_t>(_building_role_base_wage_due.size())
            ? std::max<int64_t>(0, _building_role_base_wage_due[role_index])
            : 0;
        if (due <= 0) return contract;
        const int64_t paid = role_index >= 0 &&
                role_index < static_cast<int32_t>(_building_role_base_wage_paid.size())
            ? std::max<int64_t>(0, _building_role_base_wage_paid[role_index])
            : 0;
        const int64_t forecast_ratio_q16 = role_index >= 0 &&
                role_index < static_cast<int32_t>(_building_role_forecast_pay_ratio_q16.size())
            ? std::clamp<int64_t>(_building_role_forecast_pay_ratio_q16[role_index], 0, Q16_ONE)
            : Q16_ONE;
        const int64_t forecast_expected = mul_div_sat(
            contract, forecast_ratio_q16, Q16_ONE, _saturation_count);
        const int64_t fulfillment_q16 = std::clamp<int64_t>(
            mul_div_sat(paid, Q16_ONE, due, _saturation_count), 0, Q16_ONE);
        const int64_t role_expected = mul_div_sat(
            contract, fulfillment_q16, Q16_ONE, _saturation_count);
        const int64_t profession_paid = signal >= 0 &&
                signal < static_cast<int32_t>(_labor_signals.paid_wage_ema.size())
            ? std::max<int64_t>(0, _labor_signals.paid_wage_ema[signal])
            : 0;
        const int64_t blended = profession_paid > 0
            ? saturating_add(role_expected, std::min(contract, profession_paid),
                             _saturation_count) / 2
            : role_expected;
        return std::clamp<int64_t>(std::min(blended, forecast_expected), 0, contract);
    };

    auto role_living_cost = [&](int32_t cell, const JobRole &role,
                                int32_t role_index) -> int64_t {
        if (role_index >= 0 &&
            role_index < static_cast<int32_t>(_building_role_living_cost.size()) &&
            role_index < static_cast<int32_t>(_building_role_base_living_cost.size())) {
            const int64_t c = std::max(
                _building_role_base_living_cost[role_index],
                _building_role_living_cost[role_index]);
            if (c > 0) return c;
        }
        const int32_t signal = labor_signal_index(cell, role.profession_id);
        if (signal >= 0 &&
            signal < static_cast<int32_t>(_labor_signals.role_living_cost.size())) {
            return std::max(_labor_signals.base_living_cost[signal],
                            _labor_signals.role_living_cost[signal]);
        }
        return 0;
    };

    struct FleeCandidate {
        int32_t cell_local = -1;
        int32_t group_index = -1;
        int32_t fill_index = -1;
        int32_t profession_id = -1;
        int32_t ethnicity_id = -1;
        uint64_t slot_handle = 0;
        int64_t disposable = 0;
        int64_t budget = 0;
    };

    struct CellStats {
        int32_t cell = -1;
        int32_t component = 0;
        int32_t district_idx = -1;
        int64_t total_pop = 0;
        int64_t unemployed_pop = 0;
        int64_t open_jobs = 0;
        int64_t remaining_job_deficit = 0;
        int64_t carrying_k_eff = 0;
        int64_t remaining_headroom = kUnboundedHeadroom;
        int64_t remaining_relief_cap = 0;
        int64_t vacancy_disposable_sum = 0;
        int64_t vacancy_weight = 0;
        int64_t sat_weighted_sum = 0;
        int64_t utility = 0;
        int64_t decree_pct = 100;
        int8_t decree = 0;
        std::vector<uint64_t> unemployed_handles;
        std::vector<FleeCandidate> flee_candidates;

        int64_t effective_job_deficit() const {
            return std::min(remaining_job_deficit, remaining_headroom);
        }
    };

    struct MigrationNode {
        int32_t node_id = -1;
        int32_t district_idx = -1;
        int32_t anchor_cell = -1;
        int32_t component = 0;
        std::vector<size_t> cell_locals;
        int64_t total_pop = 0;
        int64_t unemployed_pop = 0;
        int64_t open_jobs = 0;
        int64_t remaining_job_deficit = 0; // Sum of per-cell effective_job_deficit().
        int64_t remaining_relief_cap = 0;
        int64_t vacancy_disposable_sum = 0;
        int64_t vacancy_weight = 0;
        int64_t sat_weighted_sum = 0;
        int64_t decree_pct = 100;
        int64_t utility = 0;

        int64_t effective_job_deficit() const {
            return std::max<int64_t>(0, remaining_job_deficit);
        }
        int64_t avg_vacancy_net() const {
            return vacancy_weight > 0 ? vacancy_disposable_sum / vacancy_weight : 0;
        }
        int64_t avg_sat_q16() const {
            return total_pop > 0
                ? std::clamp<int64_t>(sat_weighted_sum / total_pop, 0, Q16_ONE - 1)
                : Q16_ONE / 2;
        }
    };

    std::vector<int32_t> bfs_dist(static_cast<size_t>(cell_count), kFarHopDist);
    std::vector<int32_t> bfs_queue;
    bfs_queue.reserve(static_cast<size_t>(cell_count));

    for (int32_t country = 0; country < country_count; ++country) {
        if ((_epoch_country_political_regime_capabilities[static_cast<size_t>(country)] &
             kFreeMigrationCap) == 0) {
            continue;
        }
        const uint8_t water_cap = water_capability_for_country(country, true);
        std::vector<CellStats> cells;
        std::vector<int32_t> district_to_node(
            static_cast<size_t>(std::max(0, district_count)), -1);
        std::vector<MigrationNode> nodes;

        for (int32_t cell = 0; cell < cell_count; ++cell) {
            if (_epoch_cell_country[static_cast<size_t>(cell)] != country) continue;
            int32_t comp = 0;
            if (_trade_topology.ready) {
                comp = trade_component_for(cell, water_cap);
                if (comp < 0) continue;
            }
            CellStats stats;
            stats.cell = cell;
            stats.component = comp;
            stats.district_idx = district_index(cell);
            stats.decree = static_cast<size_t>(cell) < _epoch_cell_population_decree.size()
                ? _epoch_cell_population_decree[static_cast<size_t>(cell)]
                : 0;
            stats.decree_pct = decree_weight_pct(stats.decree);
            population_store().for_each_in_cell(cell, [&](int32_t slot) {
                const int64_t pop = std::max<int64_t>(0, population_store().population[slot]);
                if (pop <= 0) return;
                stats.total_pop = saturating_add(stats.total_pop, pop, _saturation_count);
                stats.sat_weighted_sum = saturating_add(
                    stats.sat_weighted_sum,
                    mul_div_sat(population_store().needs_satisfaction[slot], pop, 1,
                                _saturation_count),
                    _saturation_count);
                const int32_t sig = population_store().signature_id[slot];
                if (sig >= 0 && sig < static_cast<int32_t>(_signatures.size()) &&
                    _signatures[static_cast<size_t>(sig)].profession_id ==
                        _unemployed_profession_id) {
                    stats.unemployed_pop = saturating_add(
                        stats.unemployed_pop, pop, _saturation_count);
                    stats.unemployed_handles.push_back(
                        population_store().handle_for_slot(slot));
                }
            });
            if (static_cast<size_t>(cell) < _cell_carrying_k_eff.size() &&
                _cell_carrying_k_eff[static_cast<size_t>(cell)] > 0) {
                stats.carrying_k_eff = _cell_carrying_k_eff[static_cast<size_t>(cell)];
                stats.remaining_headroom = std::max<int64_t>(
                    0, stats.carrying_k_eff - stats.total_pop);
            }
            if (has_building_offsets) {
                int64_t job_capacity = 0;
                int64_t jobs_filled = 0;
                int64_t job_sat = 0;
                const int32_t cell_local = static_cast<int32_t>(cells.size());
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
                            const int64_t vacant = std::max<int64_t>(0, eff_cap - filled);
                            job_capacity = saturating_add(job_capacity, eff_cap, job_sat);
                            jobs_filled = saturating_add(jobs_filled, filled, job_sat);
                            if (vacant > 0) {
                                int64_t owner_sat = 0;
                                const int64_t owner_net =
                                    projected_owner_income_per_day(group, owner_sat);
                                stats.vacancy_disposable_sum = saturating_add(
                                    stats.vacancy_disposable_sum,
                                    mul_div_sat(owner_net, vacant, 1, _saturation_count),
                                    _saturation_count);
                                stats.vacancy_weight = saturating_add(
                                    stats.vacancy_weight, vacant, _saturation_count);
                            }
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
                        const int64_t vacant = std::max<int64_t>(0, eff_cap - filled);
                        job_capacity = saturating_add(job_capacity, eff_cap, job_sat);
                        jobs_filled = saturating_add(jobs_filled, filled, job_sat);
                        const int64_t gross = expected_role_gross(cell, role, fi);
                        const int64_t net = expected_after_tax_income(
                            cell, role.profession_id, gross, _saturation_count);
                        const int64_t living = role_living_cost(cell, role, fi);
                        const int64_t disposable = saturating_sub(
                            net, living, _saturation_count);
                        if (vacant > 0) {
                            stats.vacancy_disposable_sum = saturating_add(
                                stats.vacancy_disposable_sum,
                                mul_div_sat(disposable, vacant, 1, _saturation_count),
                                _saturation_count);
                            stats.vacancy_weight = saturating_add(
                                stats.vacancy_weight, vacant, _saturation_count);
                        }
                        if (filled > 0 && n_eth > 0) {
                            const int32_t starv = _starvation_satisfaction_threshold_q16;
                            for (int32_t eth = 0; eth < n_eth; ++eth) {
                                const int32_t emp_sig =
                                    signature_for_profession_ethnicity(role.profession_id, eth);
                                const int32_t unemp_sig =
                                    signature_for_profession_ethnicity(_unemployed_profession_id, eth);
                                if (emp_sig < 0 || unemp_sig < 0 || emp_sig == unemp_sig) continue;
                                const int32_t slot = population_store().find_signature(
                                    cell, static_cast<uint32_t>(emp_sig));
                                if (slot < 0 || is_merchant_slot(slot)) continue;
                                const int64_t emp_avail = std::min<int64_t>(
                                    std::max<int64_t>(0, population_store().employee_employed[slot]),
                                    std::max<int64_t>(0, population_store().population[slot]));
                                const int64_t eligible = std::min(emp_avail, filled);
                                if (eligible <= 0) continue;
                                const int32_t sat_q16 = population_store().needs_satisfaction[slot];
                                const bool starving = sat_q16 < starv;
                                const bool severe_starving = sat_q16 < starv / 2;
                                const bool negative_net = disposable < 0;
                                if (!starving && !negative_net) continue;
                                if (!(eligible >= 50 ||
                                      (negative_net && eligible >= 10) ||
                                      (severe_starving && eligible >= 2))) {
                                    continue;
                                }
                                const int64_t cap = std::max<int64_t>(1, eligible / 50);
                                stats.flee_candidates.push_back({
                                    cell_local, group_index, fi, role.profession_id,
                                    eth, population_store().handle_for_slot(slot),
                                    disposable, cap});
                            }
                        }
                    }
                }
                stats.open_jobs = std::max<int64_t>(0, job_capacity - jobs_filled);
            }
            stats.remaining_job_deficit =
                std::max<int64_t>(0, stats.open_jobs - stats.unemployed_pop);
            int64_t relief_cap = stats.total_pop > 0
                ? std::max<int64_t>(1, stats.total_pop / 20)
                : 0;
            if (stats.carrying_k_eff > 0) {
                relief_cap = std::min(relief_cap, stats.remaining_headroom);
            }
            stats.remaining_relief_cap = relief_cap;
            const int64_t avg_net = stats.vacancy_weight > 0
                ? stats.vacancy_disposable_sum / stats.vacancy_weight
                : 0;
            const int64_t avg_sat = stats.total_pop > 0
                ? std::clamp<int64_t>(stats.sat_weighted_sum / stats.total_pop, 0, Q16_ONE - 1)
                : Q16_ONE / 2;
            stats.utility = compute_ht_utility(
                stats.open_jobs, stats.unemployed_pop,
                avg_net, avg_sat, stats.decree_pct, _saturation_count);
            cells.push_back(std::move(stats));
        }
        if (cells.size() < 2) continue;

        bool any_scatter_nodes = false;
        auto append_cell_to_node = [&](MigrationNode &node, size_t ci) {
            const CellStats &cs = cells[ci];
            node.cell_locals.push_back(ci);
            node.total_pop = saturating_add(node.total_pop, cs.total_pop, _saturation_count);
            node.unemployed_pop = saturating_add(
                node.unemployed_pop, cs.unemployed_pop, _saturation_count);
            node.open_jobs = saturating_add(node.open_jobs, cs.open_jobs, _saturation_count);
            node.remaining_job_deficit = saturating_add(
                node.remaining_job_deficit, cs.effective_job_deficit(), _saturation_count);
            node.remaining_relief_cap = saturating_add(
                node.remaining_relief_cap, cs.remaining_relief_cap, _saturation_count);
            node.vacancy_disposable_sum = saturating_add(
                node.vacancy_disposable_sum, cs.vacancy_disposable_sum, _saturation_count);
            node.vacancy_weight = saturating_add(
                node.vacancy_weight, cs.vacancy_weight, _saturation_count);
            node.sat_weighted_sum = saturating_add(
                node.sat_weighted_sum, cs.sat_weighted_sum, _saturation_count);
        };

        for (size_t ci = 0; ci < cells.size(); ++ci) {
            const CellStats &cs = cells[ci];
            if (cs.district_idx >= 0 && cs.district_idx < district_count) {
                int32_t &ni = district_to_node[static_cast<size_t>(cs.district_idx)];
                if (ni < 0) {
                    ni = static_cast<int32_t>(nodes.size());
                    MigrationNode node;
                    node.node_id = ni;
                    node.district_idx = cs.district_idx;
                    node.anchor_cell = _district_centers[static_cast<size_t>(cs.district_idx)];
                    node.component = _trade_topology.ready
                        ? trade_component_for(node.anchor_cell, water_cap)
                        : 0;
                    if (node.component < 0) node.component = cs.component;
                    node.decree_pct = cs.decree_pct;
                    nodes.push_back(std::move(node));
                }
                if (cs.cell == nodes[static_cast<size_t>(ni)].anchor_cell) {
                    nodes[static_cast<size_t>(ni)].decree_pct = cs.decree_pct;
                }
                append_cell_to_node(nodes[static_cast<size_t>(ni)], ci);
            } else {
                const int64_t excess = cs.unemployed_pop - cs.open_jobs;
                const bool has_slack = excess > 0 && cs.unemployed_pop >= 2 &&
                    ((cs.total_pop > 0 && cs.unemployed_pop * 10 >= cs.total_pop) ||
                     excess >= 5);
                const bool active = has_slack ||
                    !cs.flee_candidates.empty() ||
                    cs.effective_job_deficit() > 0 ||
                    (cs.total_pop > 0 && cs.remaining_relief_cap > 0);
                if (!active) continue;
                const int32_t ni = static_cast<int32_t>(nodes.size());
                MigrationNode node;
                node.node_id = ni;
                node.district_idx = -1;
                node.anchor_cell = cs.cell;
                node.component = cs.component;
                node.decree_pct = cs.decree_pct;
                append_cell_to_node(node, ci);
                nodes.push_back(std::move(node));
                any_scatter_nodes = true;
            }
        }
        if (nodes.empty()) continue;

        for (MigrationNode &node : nodes) {
            node.utility = compute_ht_utility(
                std::max<int64_t>(0, node.open_jobs),
                node.unemployed_pop,
                node.avg_vacancy_net(),
                node.avg_sat_q16(),
                node.decree_pct,
                _saturation_count);
        }

#include "economy_runtime_domestic_migration_section_dispatch.inc"
    }
    return true;
