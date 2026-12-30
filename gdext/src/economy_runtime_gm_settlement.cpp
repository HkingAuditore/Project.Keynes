#include "economy_runtime_includes.inc"

namespace pk {

using namespace godot;

bool NativeEconomyRuntime::apply_gm_set_cell_population(
        const Command &cmd, std::string &error, int64_t &settled_value) {
    settled_value = 0;
    const int32_t cell = cmd.i32_0;
    const int32_t mode = cmd.i32_1;
    if (cell < 0 || cell >= _cell_count.get() || mode < 0 || mode > 2) {
        ++_rejected_commands;
        return true;
    }
    if (_building_is_water.size() == static_cast<size_t>(_cell_count.get()) &&
        _building_is_water[static_cast<size_t>(cell)] != 0) {
        ++_rejected_commands;
        return true;
    }
    int64_t total_pop = 0;
    std::vector<int32_t> living_slots;
    population_store().for_each_in_cell(cell, [&](int32_t slot) {
        const int64_t pop = std::max<int64_t>(0, population_store().population[slot]);
        if (pop <= 0) return;
        total_pop = saturating_add(total_pop, pop, _saturation_count);
        living_slots.push_back(slot);
    });
    std::sort(living_slots.begin(), living_slots.end());

    int64_t target_pop = total_pop;
    if (mode == 0) {
        if (cmd.i64_0 < 0 ||
            cmd.i64_0 >= static_cast<int64_t>(_prosperity_thresholds.size())) {
            ++_rejected_commands;
            return true;
        }
        const int64_t tier = cmd.i64_0;
        const int64_t floor = std::max<int64_t>(
            0, _prosperity_thresholds[static_cast<size_t>(tier)]);
        if (tier == 0 || floor == 0) {
            target_pop = 0;
        } else {
            // Keep a modest headroom above the tier floor so same-day natural
            // mortality or starvation cannot immediately knock a newly promoted
            // city back below its target tier threshold.
            const int64_t margin = std::max<int64_t>(10, floor / 10);
            target_pop = saturating_add(floor, margin, _saturation_count);
            if (static_cast<size_t>(tier + 1) < _prosperity_thresholds.size()) {
                const int64_t next_floor =
                    _prosperity_thresholds[static_cast<size_t>(tier + 1)];
                if (next_floor > floor) {
                    target_pop = std::min(target_pop, next_floor - 1);
                }
            }
        }
    } else if (mode == 1) {
        if (cmd.i64_0 < 0) {
            ++_rejected_commands;
            return true;
        }
        target_pop = cmd.i64_0;
    } else {
        if (cmd.i64_0 >= 0) {
            target_pop = saturating_add(total_pop, cmd.i64_0, _saturation_count);
        } else {
            const int64_t take = cmd.i64_0 == std::numeric_limits<int64_t>::min()
                ? total_pop : std::min(-cmd.i64_0, total_pop);
            target_pop = total_pop - take;
        }
    }
    const int64_t delta = target_pop - total_pop;
    if (delta == 0) return true;

    if (delta > 0) {
        int32_t ethnicity = 0;
        int64_t best_eth_pop = -1;
        if (!_ethnicity_ids.empty()) {
            std::vector<int64_t> eth_pop(_ethnicity_ids.size(), 0);
            int64_t sat = 0;
            for (const int32_t slot : living_slots) {
                const int32_t sig = static_cast<int32_t>(population_store().signature_id[slot]);
                if (sig < 0 || sig >= static_cast<int32_t>(_signatures.size())) continue;
                if (signature_is_state_service_only(sig)) continue;
                const int32_t eth = _signatures[sig].ethnicity_id;
                if (eth < 0 || eth >= static_cast<int32_t>(eth_pop.size())) continue;
                eth_pop[static_cast<size_t>(eth)] = saturating_add(
                    eth_pop[static_cast<size_t>(eth)],
                    population_store().population[slot], sat);
            }
            for (size_t e = 0; e < eth_pop.size(); ++e) {
                if (eth_pop[e] > best_eth_pop && eth_pop[e] > 0) {
                    best_eth_pop = eth_pop[e];
                    ethnicity = static_cast<int32_t>(e);
                }
            }
        }
        int32_t sig = _unemployed_profession_id >= 0
            ? signature_for_profession_ethnicity(_unemployed_profession_id, ethnicity)
            : -1;
        if (sig < 0) {
            for (int32_t i = 0; i < static_cast<int32_t>(_signatures.size()); ++i) {
                if (!signature_is_state_service_only(i)) {
                    sig = i;
                    break;
                }
            }
        }
        if (sig < 0) {
            ++_rejected_commands;
            return true;
        }
        const int32_t slot = population_store().allocate_slot(
            cell, static_cast<uint32_t>(sig));
        if (slot < 0) {
            error = "gm_population_slot_allocation_failed";
            return false;
        }
        touch_accounting_slot(slot);
        audit_touch_population_lane(slot);
        const int64_t before = population_store().population[slot];
        const int64_t after = saturating_add(before, delta, _saturation_count);
        const int64_t actual = after - before;
        population_store().population.write_scalar(
            slot, after, market_mutation_sink());
        _external_population_delta = saturating_add(
            _external_population_delta, actual, _saturation_count);
        _structural_touched_cells.push_back(cell);
        int64_t repairs = 0;
        if (!ensure_merchant_invariant(cell, repairs, error)) return false;
        if (repairs > 0) {
            _merchant_repairs = saturating_add(
                _merchant_repairs, repairs, _saturation_count);
            if (!rebuild_merchant_ranges(error)) return false;
        }
        settled_value = actual;
        return true;
    }

    // Decrease population deterministically without breaking military soldier counts
    // when target_pop > 0. Keep at least 1 merchant head while target_pop > 0.
    int64_t to_remove = -delta;
    int32_t protected_merchant = -1;
    if (target_pop > 0) {
        for (const int32_t slot : living_slots) {
            if (slot_has_merchant_profession(slot)) {
                protected_merchant = slot;
                break;
            }
        }
    }
    struct RemovalEntry {
        int32_t slot = -1;
        int64_t removable = 0;
        int64_t remove = 0;
    };
    auto run_removal_pass = [&](bool include_state_service) -> int64_t {
        if (to_remove <= 0) return 0;
        std::vector<RemovalEntry> entries;
        int64_t pool = 0;
        for (const int32_t slot : living_slots) {
            const int64_t pop = std::max<int64_t>(0, population_store().population[slot]);
            if (pop <= 0) continue;
            const int32_t sig = static_cast<int32_t>(population_store().signature_id[slot]);
            if (!include_state_service && signature_is_state_service_only(sig)) continue;
            const int64_t min_keep = (slot == protected_merchant) ? 1 : 0;
            const int64_t removable = std::max<int64_t>(0, pop - min_keep);
            if (removable <= 0) continue;
            entries.push_back({slot, removable, 0});
            pool = saturating_add(pool, removable, _saturation_count);
        }
        if (pool <= 0 || entries.empty()) return 0;
        const int64_t pass_target = std::min(to_remove, pool);
        int64_t assigned = 0;
        for (RemovalEntry &entry : entries) {
            entry.remove = mul_div_sat(
                pass_target, entry.removable, pool, _saturation_count);
            if (entry.remove > entry.removable) entry.remove = entry.removable;
            assigned += entry.remove;
        }
        int64_t remainder = pass_target - assigned;
        for (RemovalEntry &entry : entries) {
            if (remainder <= 0) break;
            const int64_t spare = entry.removable - entry.remove;
            if (spare <= 0) continue;
            const int64_t add = std::min(spare, remainder);
            entry.remove += add;
            remainder -= add;
        }
        int64_t removed_now = 0;
        for (const RemovalEntry &entry : entries) {
            if (entry.remove <= 0) continue;
            touch_accounting_slot(entry.slot);
            audit_touch_population_lane(entry.slot);
            const int64_t before = population_store().population[entry.slot];
            const int64_t after = std::max<int64_t>(0, before - entry.remove);
            const int64_t actual = before - after;
            population_store().population.write_scalar(
                entry.slot, after, market_mutation_sink());
            population_store().owner_employed.write_scalar(
                entry.slot,
                std::clamp<int64_t>(population_store().owner_employed[entry.slot], 0, after),
                market_mutation_sink());
            population_store().employee_employed.write_scalar(
                entry.slot,
                std::clamp<int64_t>(
                    population_store().employee_employed[entry.slot], 0,
                    after - population_store().owner_employed[entry.slot]),
                market_mutation_sink());
            removed_now = saturating_add(removed_now, actual, _saturation_count);
            if (after == 0) {
                _structural_commands.push_back({
                    0, entry.slot, cell,
                    static_cast<int32_t>(population_store().signature_id[entry.slot]),
                    0, 0, cmd.sequence});
            }
        }
        to_remove = std::max<int64_t>(0, to_remove - removed_now);
        return removed_now;
    };

    int64_t total_removed = run_removal_pass(false);
    if (target_pop == 0 && to_remove > 0) {
        total_removed = saturating_add(
            total_removed, run_removal_pass(true), _saturation_count);
    }
    if (total_removed > 0) {
        _external_population_delta = saturating_sub(
            _external_population_delta, total_removed, _saturation_count);
        _structural_touched_cells.push_back(cell);
    }
    settled_value = -total_removed;
    return true;
}

bool NativeEconomyRuntime::apply_gm_adjust_building(
        const Command &cmd, std::string &error, int64_t &settled_value) {
    (void)error;
    settled_value = 0;
    const int32_t cell = cmd.i32_0;
    const int32_t type_id = cmd.i32_1;
    const int64_t mode = cmd.i64_1;
    if (cell < 0 || cell >= _cell_count.get() ||
        type_id < 0 || type_id >= static_cast<int32_t>(_building_types.size()) ||
        (mode != 0 && mode != 1)) {
        ++_rejected_commands;
        return true;
    }

    std::vector<int32_t> matching_groups;
    int64_t current_total = 0;
    if (_building_cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
        for (int32_t g = _building_cell_offsets[cell];
             g < _building_cell_offsets[cell + 1]; ++g) {
            if (buildings_store().type_id[g] != type_id) continue;
            const int64_t units = std::max<int64_t>(0, buildings_store().group_units[g]);
            if (units <= 0) continue;
            matching_groups.push_back(g);
            current_total = saturating_add(current_total, units, _saturation_count);
        }
    } else {
        for (size_t g = 0; g < building_count(); ++g) {
            if (buildings_store().cell[g] != cell ||
                buildings_store().type_id[g] != type_id) continue;
            const int64_t units = std::max<int64_t>(0, buildings_store().group_units[g]);
            if (units <= 0) continue;
            matching_groups.push_back(static_cast<int32_t>(g));
            current_total = saturating_add(current_total, units, _saturation_count);
        }
    }

    int64_t delta = 0;
    if (mode == 1) {
        const int64_t target = std::max<int64_t>(0, cmd.i64_0);
        delta = target - current_total;
    } else {
        delta = cmd.i64_0;
    }
    if (delta == 0) return true;

    const BuildingType &type = _building_types[type_id];
    if (delta > 0) {
        if (_building_is_water.size() == static_cast<size_t>(_cell_count.get()) &&
            _building_is_water[static_cast<size_t>(cell)] != 0) {
            ++_rejected_commands;
            return true;
        }
        int32_t owner_signature = treasury_build_owner_signature(cell, type_id);
        if (owner_signature < 0) {
            owner_signature = signature_for_profession_ethnicity(
                type.owner_profession_id, 0);
        }
        if (owner_signature < 0) {
            for (int32_t i = 0; i < static_cast<int32_t>(_signatures.size()); ++i) {
                if (_signatures[i].profession_id == type.owner_profession_id) {
                    owner_signature = i;
                    break;
                }
            }
        }
        if (owner_signature < 0) {
            ++_rejected_commands;
            return true;
        }
        append_pending_construction({
            cell, type_id, owner_signature, delta,
            _sample_day, cmd.sequence, 0, 0, 0, 0});
        trace_append(EVENT_CONSTRUCTION_STARTED, static_cast<int32_t>(_stage),
                     cell, SUBJECT_BUILDING_GROUP, owner_signature, type_id,
                     -1, delta, 0, _sample_day, cmd.sequence, nullptr);
        settled_value = delta;
        return true;
    }

    int64_t remaining = delta == std::numeric_limits<int64_t>::min()
        ? current_total : std::min(-delta, current_total);
    int64_t removed = 0;
    bool removed_empty_group = false;
    for (const int32_t g : matching_groups) {
        if (remaining <= 0) break;
        const int64_t before = std::max<int64_t>(0, buildings_store().group_units[g]);
        if (before <= 0) continue;
        const int64_t take = std::min(before, remaining);
        record_annual_event(cell, AnnualMetric::REMOVED, take);
        if (type.kind != 3) {
            remove_civil_units(g, take, false);
        } else {
            const int64_t after = before - take;
            buildings_store().group_units.write_scalar(g, after);
            const int64_t max_owner = saturating_mul(
                after, std::max<int64_t>(0, type.owner_slots_per_building),
                _saturation_count);
            if (buildings_store().filled_owner[g] > max_owner) {
                buildings_store().filled_owner.write_scalar(g, max_owner);
            }
            const int32_t emp_begin = buildings_store().employee_fill_begin[g];
            for (int32_t role = 0; role < type.employee_count; ++role) {
                const int64_t max_emp = saturating_mul(
                    after,
                    std::max<int64_t>(
                        0, _building_employee_roles[type.employee_begin + role]
                               .slots_per_building),
                    _saturation_count);
                const size_t fill_idx = static_cast<size_t>(emp_begin + role);
                if (fill_idx < _building_employee_filled.size() &&
                    _building_employee_filled[fill_idx] > max_emp) {
                    _building_employee_filled.write_scalar(
                        fill_idx, max_emp, market_mutation_sink());
                }
            }
            _investment_employment_cells.push_back(cell);
            _building_handle_index_clean = false;
        }
        if (buildings_store().group_units[g] <= 0)
            removed_empty_group = true;
        mark_building_visual_cell(cell);
        _structural_touched_cells.push_back(cell);
        trace_append(EVENT_BUILDING_DEMOLISHED, static_cast<int32_t>(_stage),
                     cell, SUBJECT_BUILDING_GROUP,
                     buildings_store().owner_signature_id[g], type_id, -1,
                     take, before, buildings_store().group_units[g],
                     cmd.sequence, nullptr);
        remaining -= take;
        removed = saturating_add(removed, take, _saturation_count);
    }
    if (removed_empty_group) note_building_group_emptied();
    settled_value = -removed;
    return true;
}

} // namespace pk
