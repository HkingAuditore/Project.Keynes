        for (size_t oi = 0; oi < hire_order.size(); ++oi) {
            const int32_t g = hire_order[oi];
            const auto &group = cell_groups[static_cast<size_t>(g - first)];
            const BuildingType &type = _building_types[group.type_id];
            // --- owner 鎷涘嫙锛堟寜鏉ユ簮 ethnicity 淇濈暀韬唤锛屼笉瑕佹眰鍖归厤 canonical owner ethnicity锛?--
            const int64_t owner_target = group_owner_target[g - first];
            int64_t owner_need = std::max<int64_t>(0, owner_target - group.filled_owner);
            if (owner_need > 0 && group.owner_signature_id >= 0 &&
                group.owner_signature_id < static_cast<int32_t>(_signatures.size())) {
                const int32_t owner_profession =
                    _signatures[group.owner_signature_id].profession_id;
                const int32_t owner_eth_count = capture_employment_diagnostics
                    ? n_eth : static_cast<int32_t>(active_pool_eths.size());
                for (int32_t eth_i = 0; eth_i < owner_eth_count && owner_need > 0;
                     ++eth_i) {
                    const int32_t source_eth = capture_employment_diagnostics
                        ? eth_i : active_pool_eths[static_cast<size_t>(eth_i)];
                    const int32_t pool = pool_slot_for_eth(source_eth);
                    const int32_t target_sig = signature_for_profession_ethnicity(
                        owner_profession, source_eth);
                    EmploymentDiagnostic *slot = slot_diagnostic(
                        source_eth, g, -1, target_sig);
                    auto drop = [&](int32_t reason) {
                        if (slot != nullptr) slot->rejection_reason = reason;
                    };
                    if (pool < 0 || target_sig < 0) {
                        drop(pool < 0 ? EMPLOYMENT_REJECTION_POOL_MISSING
                                      : EMPLOYMENT_REJECTION_TARGET_SIGNATURE);
                        continue;
                    }
                    const int64_t avail = std::max<int64_t>(0,
                        population_store().population[pool]);
                    if (avail <= 0 || candidate_allocation(source_eth, g, -1,
                            target_sig) <= 0) {
                        drop(avail <= 0 ? EMPLOYMENT_REJECTION_POOL_EMPTY
                                        : EMPLOYMENT_REJECTION_NO_ALLOCATION);
                        continue;
                    }
                    const int64_t target_disposable = labor_expected_owner_income[
                        g - first];
                    const int64_t source_disposable =
                        unemployed_disposable_income(pool);
                    const int32_t source_profession = _signatures[
                        population_store().signature_id[pool]].profession_id;
                    const int64_t improvement = improvement_q16(
                        source_disposable, target_disposable);
                    int64_t &budget = unemployed_budget_by_eth[
                        static_cast<size_t>(source_eth)];
                    const bool source_hungry =
                        population_store().needs_satisfaction[pool] <
                            Q16_ONE / 2;
                    bool survival_food_target = false;
                    for (int32_t oi = 0; oi < type.output_count; ++oi) {
                        const int32_t good = _building_outputs[
                            type.output_begin + oi].good_id;
                        if (good >= 0 &&
                            good < static_cast<int32_t>(
                                _survival_food_good_mask.size()) &&
                            _survival_food_good_mask[good] != 0) {
                            survival_food_target = true;
                            break;
                        }
                    }
                    // Hungry cohorts switch into self-provisioning food jobs
                    // on any positive disposable quote, without waiting for
                    // the ordinary career hurdle.
                    const bool hungry_food_switch = source_hungry &&
                        survival_food_target && target_disposable > 0;
                    const bool eligible = hungry_food_switch ||
                        (target_disposable >= 0 &&
                        target_disposable >= source_disposable && improvement >=
                        transition_hurdle_q16(source_profession, owner_profession));
                    const int64_t proportional = eligible
                        ? candidate_allocation(source_eth, g, -1, target_sig) : 0;
                    const int64_t capped_take = std::min({owner_need, avail, proportional});
                    if (capped_take <= 0 || target_sig == static_cast<int32_t>(
                            population_store().signature_id[pool])) {
                        if (target_sig == static_cast<int32_t>(
                                population_store().signature_id[pool]))
                            drop(EMPLOYMENT_REJECTION_SIGNATURE_SELF);
                        else if (!eligible)
                            drop(EMPLOYMENT_REJECTION_HURDLE);
                        else
                            drop(EMPLOYMENT_REJECTION_ZERO_TAKE);
                        continue;
                    }
                    if (slot != nullptr) {
                        slot->take = capped_take;
                        slot->rejection_reason = EMPLOYMENT_REJECTION_NONE;
                    }
                    bool drained = false;
                    // A family-owned lot staffs its owner seats from the
                    // owning family before anonymous entrants.
                    uint64_t preferred_family = target_sig == group.owner_signature_id
                        ? owning_family_for_owner_hire(g, pool) : 0;
                    const bool owner_family_first = preferred_family != 0;
                    if (!owner_family_first)
                        preferred_family = preferred_family_for_cohort(
                            pool, 1, 0, owner_profession);
                    if (!move_cohort_population(pool, cell, target_sig, capped_take,
                                                error, &drained, preferred_family,
                                                owner_family_first)) {
                        return false;
                    }
                    buildings_store().filled_owner.write_scalar(g, saturating_add(
                        group.filled_owner, capped_take, _saturation_count), market_mutation_sink());
                    schedule_suspended_survival_restart(group);
                    owner_need = std::max<int64_t>(0, owner_need - capped_take);
                    const int32_t dest = population_store().find_signature(
                        cell, static_cast<uint32_t>(target_sig));
                    if (dest >= 0) {
                        population_store().owner_employed.write_scalar(dest, saturating_add(
                            population_store().owner_employed[dest], capped_take,
                            _saturation_count), market_mutation_sink());
                    }
                    budget = std::max<int64_t>(0, budget - capped_take);
                }
            }
            if (group.operating_state == 1) continue;
            // --- employee 鎷涘嫙锛堟瘡 role锛宲rofession 鍖归厤锛岃法 eth 鎸夊崌搴忓彇姹狅級---
            for (int32_t r = 0; r < type.employee_count; ++r) {
                const JobRole &role = _building_employee_roles[type.employee_begin + r];
                const int32_t p = role.profession_id;
                if (!profession_available(cell, p, true)) {
                    drop_role_diagnostics(g, r,
                        EMPLOYMENT_REJECTION_PROFESSION_UNAVAILABLE);
                    continue;
                }
                const int32_t fi = group.employee_fill_begin + r;
                int64_t gross_wage = 0;
                int64_t expected_wage = 0;
                if (fi >= 0 && static_cast<size_t>(fi) < hire_role_stamp.size() &&
                    hire_role_stamp[static_cast<size_t>(fi)] ==
                        hire_role_generation) {
                    gross_wage = hire_role_gross_cache[static_cast<size_t>(fi)];
                    expected_wage = hire_role_net_cache[static_cast<size_t>(fi)];
                } else {
                    gross_wage = expected_employee_hiring_gross(role, fi);
                    expected_wage = expected_after_tax_income(
                        cell, p, gross_wage, _saturation_count);
                }
                const int64_t role_target = planned_role_demand(
                    group, role, fi);
                int64_t need = std::max<int64_t>(0,
                    role_target - std::max<int64_t>(0, _building_employee_filled[fi]));
                if (need <= 0) continue;
                // High-wage modern employer roles may pull a bounded share
                // (up to 20% of vacancy) directly from low-return primitive
                // self-employed owners when after-tax disposable pay is at
                // least 2x their current return and their goods are not in
                // market shortage, so industrial transition proceeds even when
                // a large unemployed pool remains.
                const int32_t target_maturity =
                    static_cast<size_t>(group.type_id) < _investment_maturity_ranks.size()
                        ? _investment_maturity_ranks[static_cast<size_t>(group.type_id)]
                        : 0;
                const int64_t direct_target_cost = employee_living_cost(fi);
                const int64_t direct_target_disposable = expected_wage - direct_target_cost;
                const int32_t emp_market = (cell >= 0 &&
                        static_cast<size_t>(cell) < market_store().cell_to_market.size())
                    ? market_store().cell_to_market[cell] : -1;
                if (need > 0 && expected_wage >= direct_target_cost &&
                    direct_target_disposable > 0 && target_maturity >= 3 &&
                    p != _unemployed_profession_id && p != _merchant_profession_id &&
                    !profession_is_state_service_only(p) &&
                    profession_available(cell, p, true) &&
                    emp_market >= 0 && emp_market < market_store().market_count.get()) {
                    int64_t direct_quota = std::max<int64_t>(1, need / 5);
                    for (int32_t src_g = first; src_g < last && need > 0 && direct_quota > 0; ++src_g) {
                        if (src_g == g) continue;
                        const auto &src_snap = cell_groups[static_cast<size_t>(src_g - first)];
                        if (src_snap.operating_state != 0 || src_snap.count <= 0) continue;
                        const int64_t src_filled = std::max<int64_t>(
                            0, buildings_store().filled_owner[src_g]);
                        if (src_filled <= 0) continue;
                        const BuildingType &src_type = _building_types[src_snap.type_id];
                        if (src_type.kind == 2 || src_type.kind == 3 ||
                            src_type.employee_count != 0) continue;
                        const int32_t src_maturity =
                            static_cast<size_t>(src_snap.type_id) < _investment_maturity_ranks.size()
                                ? _investment_maturity_ranks[static_cast<size_t>(src_snap.type_id)]
                                : 0;
                        if (src_maturity > 2 || src_maturity >= target_maturity) continue;
                        const int64_t src_disposable = labor_expected_owner_income[
                            static_cast<size_t>(src_g - first)];
                        if (direct_target_disposable <
                                saturating_mul(std::max<int64_t>(1, src_disposable), 2,
                                    _saturation_count)) continue;
                        bool src_in_shortage = false;
                        for (int32_t oi = 0; oi < src_type.output_count; ++oi) {
                            const int32_t og = _building_outputs[
                                src_type.output_begin + oi].good_id;
                            if (og < 0 || og >= market_store().good_count.get()) continue;
                            if (market_store().last_shortage_q16[
                                    market_store().index(emp_market, og)] > 0) {
                                src_in_shortage = true;
                                break;
                            }
                        }
                        if (src_in_shortage) continue;
                        const int32_t src_sig = src_snap.owner_signature_id;
                        if (src_sig < 0 || src_sig >= static_cast<int32_t>(_signatures.size()))
                            continue;
                        const int32_t src_slot = population_store().find_signature(
                            cell, static_cast<uint32_t>(src_sig));
                        if (src_slot < 0 || is_merchant_slot(src_slot)) continue;
                        const int64_t src_owner_avail = std::min<int64_t>(
                            std::max<int64_t>(0, population_store().population[src_slot]),
                            std::max<int64_t>(0, population_store().owner_employed[src_slot]));
                        if (src_owner_avail <= 0) continue;
                        const int32_t src_eth = _signatures[src_sig].ethnicity_id;
                        const int32_t target_sig = signature_for_profession_ethnicity(p, src_eth);
                        if (target_sig < 0 || target_sig == src_sig) continue;
                        const int64_t per_group_cap = std::max<int64_t>(1, src_filled / 5);
                        const int64_t take = std::min({
                            need, direct_quota, src_filled, src_owner_avail, per_group_cap});
                        if (take <= 0) continue;
                        bool drained = false;
                        const uint64_t preferred_family =
                            preferred_family_for_cohort(src_slot, 1, 0, p);
                        // Decrement source owner_employed BEFORE move_cohort_population
                        // because move_cohort_population clamps employment to the new
                        // source population and may release src_slot when drained.
                        population_store().owner_employed.write_scalar(src_slot,
                            std::max<int64_t>(0, population_store().owner_employed[src_slot] - take),
                            market_mutation_sink());
                        if (!move_cohort_population(src_slot, cell, target_sig, take, error,
                                                    &drained, preferred_family)) {
                            return false;
                        }
                        buildings_store().filled_owner.write_scalar(src_g,
                            std::max<int64_t>(0, src_filled - take), market_mutation_sink());
                        _building_employee_filled.write_scalar(fi, saturating_add(
                            _building_employee_filled[fi], take, _saturation_count),
                            market_mutation_sink());
                        const int32_t dest = population_store().find_signature(
                            cell, static_cast<uint32_t>(target_sig));
                        if (dest >= 0) {
                            population_store().employee_employed.write_scalar(dest, saturating_add(
                                population_store().employee_employed[dest], take, _saturation_count),
                                market_mutation_sink());
                        }
                        need -= take;
                        direct_quota -= take;
                    }
                }
                if (need <= 0) continue;
                // 鐩爣 slot 鎸夊叿浣?eth 瀹氾紙璺?eth 鎷涘嫙锛屾寜 eth 鍗囧簭绋冲畾鍙栨睜锛夈€?
                const int32_t emp_eth_count = capture_employment_diagnostics
                    ? n_eth : static_cast<int32_t>(active_pool_eths.size());
                for (int32_t eth_i = 0; eth_i < emp_eth_count && need > 0; ++eth_i) {
                    const int32_t eth = capture_employment_diagnostics
                        ? eth_i : active_pool_eths[static_cast<size_t>(eth_i)];
                    const int32_t pool = pool_slot_for_eth(eth);
                    const int32_t target_sig = signature_for_profession_ethnicity(p, eth);
                    EmploymentDiagnostic *slot = slot_diagnostic(
                        eth, g, r, target_sig);
                    auto drop = [&](int32_t reason) {
                        if (slot != nullptr) slot->rejection_reason = reason;
                    };
                    if (pool < 0) {
                        drop(EMPLOYMENT_REJECTION_POOL_MISSING);
                        continue;
                    }
                    const int64_t avail = std::max<int64_t>(0, population_store().population[pool]);
                    if (avail <= 0) {
                        drop(EMPLOYMENT_REJECTION_POOL_EMPTY);
                        continue;
                    }
                    if (target_sig < 0) {
                        drop(EMPLOYMENT_REJECTION_TARGET_SIGNATURE);
                        continue;
                    }
                    if (target_sig == static_cast<int32_t>(population_store().signature_id[pool])) {
                        drop(EMPLOYMENT_REJECTION_SIGNATURE_SELF);
                        continue;
                    }
                    if (candidate_allocation(eth, g, r, target_sig) <= 0) {
                        drop(EMPLOYMENT_REJECTION_NO_ALLOCATION);
                        continue;
                    }
                    const int64_t target_cost = employee_living_cost(fi);
                    const int64_t target_disposable = expected_wage - target_cost;
                    const int64_t source_disposable =
                        unemployed_disposable_income(pool);
                    const int32_t source_profession = _signatures[
                        population_store().signature_id[pool]].profession_id;
                    const int64_t improvement = improvement_q16(
                        source_disposable, target_disposable);
                    const bool desperate = population_store().needs_satisfaction[pool] <
                        _starvation_satisfaction_threshold_q16;
                    const int64_t survival_floor = desperate
                        ? mul_div_sat(target_cost,
                            _starvation_satisfaction_threshold_q16, Q16_ONE,
                            _saturation_count) : target_cost;
                    int64_t &budget = unemployed_budget_by_eth[
                        static_cast<size_t>(eth)];
                    const int64_t hiring_hurdle = vacancy_adjusted_hurdle_q16(
                        transition_hurdle_q16(source_profession, p), group, fi);
                    const bool eligible = expected_wage >= survival_floor &&
                        improvement >= hiring_hurdle;
                    const int64_t proportional = eligible
                        ? candidate_allocation(eth, g, r, target_sig) : 0;
                    const int64_t take = std::min({need, avail, proportional});
                    if (take <= 0) {
                        drop(eligible
                            ? EMPLOYMENT_REJECTION_ZERO_TAKE
                            : (expected_wage < survival_floor
                                ? EMPLOYMENT_REJECTION_SURVIVAL_FLOOR
                                : EMPLOYMENT_REJECTION_HURDLE));
                        continue;
                    }
                    if (slot != nullptr) {
                        slot->take = take;
                        slot->rejection_reason = EMPLOYMENT_REJECTION_NONE;
                    }
                    bool drained = false;
                    const uint64_t preferred_family =
                        preferred_family_for_cohort(pool, 1, 0, p);
                    if (!move_cohort_population(pool, cell, target_sig, take, error,
                                                &drained, preferred_family)) {
                        return false;
                    }
                    _building_employee_filled.write_scalar(fi, saturating_add(
                        _building_employee_filled[fi], take, _saturation_count), market_mutation_sink());
                    const int32_t dest = population_store().find_signature(
                        cell, static_cast<uint32_t>(target_sig));
                    if (dest >= 0) {
                        population_store().employee_employed.write_scalar(dest, saturating_add(
                            population_store().employee_employed[dest], take, _saturation_count), market_mutation_sink());
                    }
                    need -= take;
                    budget = std::max<int64_t>(0, budget - take);
                }
            }
        }

        EconomyCostProbe::record("employment.hire_main", _current_day.get(),
                                 elapsed_ms(employment_hire_started));
        employment_mobility_started = Clock::now();
        // Zero-unemployment job-to-job mobility. Role fills are already
        // aggregate SoA counters, so pair the lowest collectible-pay source
        // roles with the highest collectible-pay vacancies. A cross-profession
        // move changes one deterministic ethnicity cohort signature; a
        // same-profession move only rebalances role fill.
        struct EmployeeRoleOpportunity {
            int32_t group = -1;
            int32_t fill_index = -1;
            int32_t profession = -1;
            int64_t disposable_income = 0;
            int64_t mobile = 0;
            int64_t demand = 0;
            int64_t take_home = 0;
        };
        thread_local std::vector<EmployeeRoleOpportunity> employee_sources;
        thread_local std::vector<EmployeeRoleOpportunity> employee_targets;
        employee_sources.clear();
        employee_targets.clear();
        if (mobility_period_q16 > 0) {
            for (int32_t group_index = first; group_index < last; ++group_index) {
                const auto &group = cell_groups[static_cast<size_t>(group_index - first)];
                if (group.cell != cell || group.count <= 0 ||
                    group.operating_state == 1 ||
                    !building_available(cell, group.type_id, true)) continue;
                const BuildingType &type = _building_types[group.type_id];
                for (int32_t role_offset = 0;
                        role_offset < type.employee_count; ++role_offset) {
                    const JobRole &role = _building_employee_roles[
                        type.employee_begin + role_offset];
                    const int32_t fill_index =
                        group.employee_fill_begin + role_offset;
                    const int64_t gross =
                        expected_employee_gross(role, fill_index);
                    const int64_t net = expected_after_tax_income(
                        cell, role.profession_id, gross, _saturation_count);
                    const int64_t living = fill_index >= 0 && fill_index <
                            static_cast<int32_t>(
                                _building_role_living_cost.size())
                        ? std::max<int64_t>(
                            0, _building_role_living_cost[fill_index]) : 0;
                    const int64_t role_demand = planned_role_demand(
                        group, role, fill_index);
                    const EmployeeRoleOpportunity opportunity{
                        group_index, fill_index, role.profession_id,
                        saturating_sub(net, living, _saturation_count), 0,
                        role_demand, net};
                    // Military v1: soldiers never transfer OUT voluntarily.
                    const bool role_is_state_service =
                        profession_is_state_service_only(role.profession_id);
                    if (!role_is_state_service &&
                        _building_employee_filled[fill_index] > 0) {
                        EmployeeRoleOpportunity source = opportunity;
                        source.mobile = mul_div_sat(
                            _building_employee_filled[fill_index],
                            mobility_period_q16, Q16_ONE, _saturation_count);
                        if (source.mobile > 0)
                            employee_sources.push_back(source);
                    }
                    if (_building_employee_filled[fill_index] < role_demand)
                        employee_targets.push_back(opportunity);
                }
            }
            std::sort(employee_sources.begin(), employee_sources.end(),
                [](const EmployeeRoleOpportunity &a,
                   const EmployeeRoleOpportunity &b) {
                    if (a.disposable_income != b.disposable_income)
                        return a.disposable_income < b.disposable_income;
                    if (a.group != b.group) return a.group < b.group;
                    return a.fill_index < b.fill_index;
                });
            std::sort(employee_targets.begin(), employee_targets.end(),
                [](const EmployeeRoleOpportunity &a,
                   const EmployeeRoleOpportunity &b) {
                    if (a.disposable_income != b.disposable_income)
                        return a.disposable_income > b.disposable_income;
                    if (a.group != b.group) return a.group < b.group;
                    return a.fill_index < b.fill_index;
                });
            size_t source_cursor = 0;
            for (const EmployeeRoleOpportunity &target : employee_targets) {
                const auto &target_group = cell_groups[static_cast<size_t>(target.group - first)];
                const BuildingType &target_type = _building_types[target_group.type_id];
                const int32_t target_role_offset = target.fill_index -
                    target_group.employee_fill_begin;
                if (target_role_offset < 0 ||
                    target_role_offset >= target_type.employee_count) continue;
                const JobRole &target_role = _building_employee_roles[
                    target_type.employee_begin + target_role_offset];
                const int64_t target_demand = planned_role_demand(
                    target_group, target_role, target.fill_index);
                const int64_t target_need = std::max<int64_t>(
                    0, target_demand - _building_employee_filled[target.fill_index]);
                if (target_need <= 0) continue;
                const int64_t target_slots = std::max<int64_t>(1,
                    saturating_mul(target_group.count,
                        target_role.slots_per_building, _saturation_count));
                const int64_t target_vacancy_q16 = mul_div_sat(
                    std::max<int64_t>(0, target_slots - _building_employee_filled[target.fill_index]),
                    Q16_ONE, target_slots, _saturation_count);
                while (source_cursor < employee_sources.size()) {
                    EmployeeRoleOpportunity &source =
                        employee_sources[source_cursor++];
                    if (source.fill_index == target.fill_index ||
                        source.mobile <= 0 ||
                        _building_employee_filled[source.fill_index] <= 0)
                        continue;
                    const int64_t improvement = improvement_q16(
                        source.disposable_income, target.disposable_income);
                    const int64_t effective_hurdle = vacancy_adjusted_hurdle_q16(
                        transition_hurdle_q16(source.profession,
                            target.profession), target_group,
                        target.fill_index);
                    const bool both_positive =
                        source.disposable_income > 0 &&
                        target.disposable_income > 0;
                    if (both_positive) {
                        if (!proportional_equilibrium_allows(
                                _building_employee_filled[source.fill_index],
                                source.demand, source.disposable_income,
                                _building_employee_filled[target.fill_index],
                                target_demand, target.disposable_income,
                                effective_hurdle)) {
                            ++_building_employee_job_hurdle_rejections;
                            continue;
                        }
                    } else if (improvement < effective_hurdle) {
                        ++_building_employee_job_hurdle_rejections;
                        continue;
                    }
                    if (source.group != target.group &&
                        owner_mobility_cooldown_active(source.group, target.group)) {
                        continue;
                    }
                    const int64_t max_batch = both_positive
                        ? 1
                        : ((target_vacancy_q16 >= Q16_ONE / 2 &&
                            improvement >= saturating_mul(effective_hurdle, 2, _saturation_count))
                           ? 2 : 1);
                    int64_t move_count = std::min({
                        source.mobile,
                        _building_employee_filled[source.fill_index],
                        target_need,
                        max_batch});
                    if (move_count <= 0) continue;
                    if (source.profession != target.profession) {
                        int32_t source_slot = -1;
                        int32_t target_signature = -1;
                        for (int32_t ethnicity = 0;
                                ethnicity < n_eth; ++ethnicity) {
                            const int32_t source_signature =
                                signature_for_profession_ethnicity(
                                    source.profession, ethnicity);
                            const int32_t candidate_slot =
                                source_signature >= 0
                                ? population_store().find_signature(
                                    cell, static_cast<uint32_t>(
                                        source_signature)) : -1;
                            if (candidate_slot < 0 ||
                                population_store().employee_employed[
                                    candidate_slot] <= 0) continue;
                            const int32_t candidate_target =
                                signature_for_profession_ethnicity(
                                    target.profession, ethnicity);
                            if (candidate_target < 0) continue;
                            if (!entry_savings_allows(candidate_slot,
                                    source.profession, target.profession))
                                continue;
                            source_slot = candidate_slot;
                            target_signature = candidate_target;
                            break;
                        }
                        if (source_slot < 0) continue;
                        move_count = std::min(move_count,
                            std::max<int64_t>(0,
                                population_store().employee_employed[source_slot]));
                        if (move_count <= 0) continue;
                        const uint64_t preferred_family =
                            preferred_family_for_cohort(
                                source_slot, move_count, 0, target.profession);
                        // Release the departing employee lane before move_cohort_population
                        // clamps employment to the reduced population; otherwise a partial
                        // move double-decrements employee_employed on source_slot.
                        population_store().employee_employed.write_scalar(source_slot,
                            std::max<int64_t>(0,
                                population_store().employee_employed[
                                    source_slot] - move_count),
                            market_mutation_sink());
                        if (!move_cohort_population(source_slot, cell,
                                target_signature, move_count, error, nullptr,
                                preferred_family)) return false;
                        const int32_t destination =
                            population_store().find_signature(
                                cell, static_cast<uint32_t>(target_signature));
                        if (destination < 0) {
                            error =
                                "employee_job_reallocation_destination_missing";
                            return false;
                        }
                        population_store().employee_employed.write_scalar(destination, saturating_add(
                                population_store().employee_employed[destination],
                                move_count, _saturation_count), market_mutation_sink());
                        _building_employee_job_profession_changes = saturating_add(
                            _building_employee_job_profession_changes,
                            move_count, _saturation_count);
                    }
                    source.mobile = std::max<int64_t>(0, source.mobile - move_count);
                    _building_employee_filled.write_scalar(source.fill_index,
                        _building_employee_filled[source.fill_index] - move_count, market_mutation_sink());
                    _building_employee_filled.write_scalar(target.fill_index, saturating_add(
                            _building_employee_filled[target.fill_index], move_count,
                            _saturation_count), market_mutation_sink());
                    if (source.group != target.group) {
                        record_owner_mobility_cooldown(source.group, target.group);
                    }
                    _building_employee_job_reallocations = saturating_add(
                        _building_employee_job_reallocations,
                        move_count, _saturation_count);
                    break;
                }
                if (source_cursor >= employee_sources.size()) break;
            }
        }
