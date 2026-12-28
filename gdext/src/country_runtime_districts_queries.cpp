#include "country_runtime.h"
#include "country_district_policy.h"
#include "country_runtime_internal.h"
#include "country_host_port.h"

#include <algorithm>
#include <vector>

#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace pk {

using namespace godot;

Dictionary NativeCountryRuntime::preview_admin_district(
        int64_t country_handle, int32_t candidate_center_cell,
        int32_t moving_district_id, bool removing) const {
    Dictionary out;
    if (!_configured || !_bootstrapped || _mode == MODE_OFF) {
        out["ok"] = false;
        out["reason"] = "country_not_bootstrapped";
        return out;
    }
    const auto worker = _simulation_host != nullptr &&
        _simulation_host->domain_is_worker_authoritative(RuntimeDomainId::COUNTRY)
        ? _simulation_host->country_asset_snapshot() : nullptr;

    const auto &active = worker ? worker->country_active : _countries.active;
    const auto &generations = worker ? worker->country_generation : _countries.generation;
    const auto &owners = worker ? worker->cell_country_slot : _cell_country_slot;
    const auto &current_cell_dids = worker ? worker->cell_district_id : _cell_district_id;
    const auto &capitals = worker ? worker->capital_cell : _countries.capital_cell;

    const uint64_t h = static_cast<uint64_t>(country_handle);
    const int32_t slot = static_cast<int32_t>(h & 0xffffffffULL);
    const uint32_t gen = static_cast<uint32_t>(h >> 32u);
    if (h == 0 || slot < 0 || slot >= static_cast<int32_t>(active.size()) ||
        active[static_cast<size_t>(slot)] == 0 ||
        generations[static_cast<size_t>(slot)] != gen) {
        out["ok"] = false;
        out["reason"] = "country_handle_invalid";
        return out;
    }
    if (!removing && (candidate_center_cell < 0 || candidate_center_cell >= _cell_count ||
        (candidate_center_cell < static_cast<int32_t>(_is_water.size()) &&
         _is_water[static_cast<size_t>(candidate_center_cell)] != 0u) ||
        owners[static_cast<size_t>(candidate_center_cell)] != slot)) {
        out["ok"] = false;
        out["can_create"] = false;
        out["reason"] = "district_center_not_owned_land";
        return out;
    }

    const int32_t limit = (worker && slot < static_cast<int32_t>(worker->country_district_limits.size()))
        ? worker->country_district_limits[static_cast<size_t>(slot)]
        : country_district_limit(slot);
    const int32_t computed_radius = country_district_radius_cost(slot);
    const int32_t radius = (worker && slot < static_cast<int32_t>(worker->country_district_radii.size()))
        ? worker->country_district_radii[static_cast<size_t>(slot)]
        : computed_radius;
    const int32_t processed_radius = worker
        ? (slot < static_cast<int32_t>(
               worker->country_district_processed_radii.size())
               ? worker->country_district_processed_radii[
                     static_cast<size_t>(slot)]
               : 0)
        : (slot < static_cast<int32_t>(
               _country_processed_district_radii.size())
               ? _country_processed_district_radii[
                     static_cast<size_t>(slot)]
               : 0);
    const int32_t retention_radius =
        district_member_retention_radius(radius, processed_radius);
    const int32_t capital = (slot >= 0 && slot < static_cast<int32_t>(capitals.size()))
        ? capitals[static_cast<size_t>(slot)] : -1;

    std::vector<AdminDistrictSpec> specs;
    int32_t existing_count = 0;
    int32_t max_id = 0;
    bool already_center = false;
    bool moving_found = false;
    bool moving_is_capital = false;
    int32_t moving_old_center = -1;

    const auto collect_spec = [&](int32_t did, int32_t d_slot, int32_t d_center) {
        max_id = std::max(max_id, did);
        if (d_slot != slot) return;
        ++existing_count;
        if (d_center == candidate_center_cell) already_center = true;
        if (moving_district_id > 0 && did == moving_district_id) {
            moving_found = true;
            moving_old_center = d_center;
            if (capital >= 0 && d_center == capital) moving_is_capital = true;
            if (!removing) specs.push_back(AdminDistrictSpec{did, candidate_center_cell});
        } else {
            specs.push_back(AdminDistrictSpec{did, d_center});
        }
    };

    if (worker) {
        for (const auto &d : worker->admin_districts) {
            collect_spec(d.district_id, d.country_slot, d.center_cell);
        }
    } else {
        for (const AdminDistrict &d : _admin_districts) {
            collect_spec(d.district_id, d.country_slot, d.center_cell);
        }
    }

    bool can_create = true;
    std::string reject_reason;
    if (moving_district_id > 0) {
        if (!moving_found) {
            can_create = false;
            reject_reason = "district_not_found";
        } else if (moving_is_capital) {
            can_create = false;
            reject_reason = "district_capital_cannot_be_removed";
        } else if (already_center) {
            can_create = false;
            reject_reason = "district_center_already_exists";
        }
    } else {
        if (already_center) {
            can_create = false;
            reject_reason = "district_center_already_exists";
        } else if (existing_count >= limit) {
            can_create = false;
            reject_reason = "district_limit_reached";
        }
    }

    const int32_t preview_id = moving_district_id > 0 ? moving_district_id : (max_id + 1);
    if (moving_district_id <= 0 && !already_center) {
        specs.push_back(AdminDistrictSpec{preview_id, candidate_center_cell});
    }
    std::sort(specs.begin(), specs.end(),
              [](const AdminDistrictSpec &a, const AdminDistrictSpec &b) {
                  return a.district_id < b.district_id;
              });

    std::vector<int32_t> simulated(static_cast<size_t>(_cell_count), -1);
    // Simulate with the same sticky-ownership rules as command execution:
    // - new seat: claims uncovered cells in reach without stealing existing districts
    // - move seat: preserves existing members, pruning only out-of-reach / disconnected
    // - remove seat: releases that district's members to independent (-1)
    AdminDistrictOverrideMap preview_locks;
    AdminDistrictManualReleaseMap manual_releases;
    if (worker) {
        for (const auto &lock : worker->cell_district_override)
            preview_locks.emplace_hint(preview_locks.end(), lock.first, lock.second);
        for (const auto &entry : worker->cell_admin_manual_release)
            manual_releases.emplace_hint(
                manual_releases.end(), entry.first, entry.second);
    } else {
        preview_locks = _cell_district_override;
        manual_releases = _cell_admin_manual_release;
    }
    const uint8_t water_cap = country_water_capability(slot);
    if (moving_district_id <= 0 && !already_center) {
        claim_uncovered_cells_for_district(
            _district_topology, owners, slot, water_cap, radius, specs,
            preview_id, preview_locks, manual_releases);
    } else if (moving_district_id > 0 && !removing && moving_found) {
        preview_locks.erase(candidate_center_cell);
        if (moving_old_center >= 0 && moving_old_center != candidate_center_cell) {
            preview_locks[moving_old_center] = moving_district_id;
        }
    }
    solve_country_admin_districts_with_overrides(
        _district_topology,
        owners,
        slot,
        water_cap,
        retention_radius,
        specs,
        preview_locks,
        simulated,
        nullptr);

    PackedInt32Array changed_cells, changed_district_ids;
    PackedInt32Array covered_cells;
    PackedInt32Array newly_covered_cells;
    PackedInt32Array reassigned_cells;
    PackedInt32Array abandoned_cells;
    for (int32_t c = 0; c < _cell_count; ++c) {
        const int32_t prev = (c < static_cast<int32_t>(current_cell_dids.size()))
            ? current_cell_dids[static_cast<size_t>(c)] : -1;
        const int32_t sim = simulated[static_cast<size_t>(c)];
        if (owners[c] != slot) continue;
        if (sim != prev && (sim > 0 || prev > 0)) {
            changed_cells.append(c);
            changed_district_ids.append(sim);
        }
        if (sim == preview_id) {
            covered_cells.append(c);
            if (prev <= 0) {
                newly_covered_cells.append(c);
            } else if (prev != preview_id) {
                reassigned_cells.append(c);
            }
        } else if (moving_district_id > 0 && prev == moving_district_id && sim <= 0) {
            abandoned_cells.append(c);
        }
    }

    out["ok"] = true;
    out["can_create"] = can_create;
    out["reason"] = String(reject_reason.c_str());
    out["moving_district_id"] = moving_district_id;
    out["candidate_center_cell"] = candidate_center_cell;
    out["district_limit"] = limit;
    out["district_count"] = existing_count;
    out["district_radius_cost"] = radius;
    out["changed_cells"] = changed_cells;
    out["changed_district_ids"] = changed_district_ids;
    out["covered_cells"] = covered_cells;
    out["newly_covered_cells"] = newly_covered_cells;
    out["reassigned_cells"] = reassigned_cells;
    out["abandoned_cells"] = abandoned_cells;
    out["covered_count"] = covered_cells.size();
    out["newly_covered_count"] = newly_covered_cells.size();
    out["reassigned_count"] = reassigned_cells.size();
    out["abandoned_count"] = abandoned_cells.size();
    return out;
}

namespace {

// Cells owned by `slot` that belong to a district but cannot be reached from
// its seat through cells of the same district. Used to warn when a boundary
// change leaves part of the source district stranded.
std::vector<uint8_t> stranded_district_cells(
        const AdminDistrictTopology &topology,
        const std::vector<int32_t> &owners, int32_t slot,
        const std::vector<AdminDistrictSpec> &specs,
        const std::vector<int32_t> &effective) {
    const int32_t cell_count = static_cast<int32_t>(owners.size());
    std::vector<uint8_t> stranded(static_cast<size_t>(std::max(cell_count, 0)), 0u);
    if (!topology.valid() || topology.cell_count != cell_count ||
        effective.size() != owners.size()) {
        return stranded;
    }
    std::vector<uint8_t> reached(stranded.size(), 0u);
    std::vector<int32_t> frontier;
    for (const AdminDistrictSpec &spec : specs) {
        const int32_t center = spec.center_cell;
        if (spec.district_id <= 0 || center < 0 || center >= cell_count ||
            owners[static_cast<size_t>(center)] != slot) {
            continue;
        }
        if (reached[static_cast<size_t>(center)] == 0u) {
            reached[static_cast<size_t>(center)] = 1u;
            frontier.push_back(center);
        }
    }
    for (size_t head = 0; head < frontier.size(); ++head) {
        const int32_t u = frontier[head];
        const int32_t did = effective[static_cast<size_t>(u)];
        for (int32_t dir = 0; dir < 6; ++dir) {
            const int32_t v = topology.neighbors[static_cast<size_t>(u) * 6u +
                                                 static_cast<size_t>(dir)];
            if (v < 0 || v >= cell_count || reached[static_cast<size_t>(v)] != 0u ||
                effective[static_cast<size_t>(v)] != did) {
                continue;
            }
            reached[static_cast<size_t>(v)] = 1u;
            frontier.push_back(v);
        }
    }
    for (int32_t c = 0; c < cell_count; ++c) {
        const size_t idx = static_cast<size_t>(c);
        if (owners[idx] == slot && effective[idx] > 0 && reached[idx] == 0u) {
            stranded[idx] = 1u;
        }
    }
    return stranded;
}

}  // namespace

Dictionary NativeCountryRuntime::preview_cell_assignment(
        int64_t country_handle, int32_t district_id,
        const PackedInt32Array &pending_cells,
        const PackedInt32Array &release_cells) const {
    Dictionary out;
    if (!_configured || !_bootstrapped || _mode == MODE_OFF) {
        out["ok"] = false;
        out["reason"] = "country_not_bootstrapped";
        return out;
    }
    const auto worker = _simulation_host != nullptr &&
        _simulation_host->domain_is_worker_authoritative(RuntimeDomainId::COUNTRY)
        ? _simulation_host->country_asset_snapshot() : nullptr;
    const auto &active = worker ? worker->country_active : _countries.active;
    const auto &generations = worker ? worker->country_generation : _countries.generation;
    const auto &owners = worker ? worker->cell_country_slot : _cell_country_slot;
    const auto &published_dids = worker ? worker->cell_district_id : _cell_district_id;
    const auto &cash = worker ? worker->country_cash : _countries.cash;

    const uint64_t h = static_cast<uint64_t>(country_handle);
    const int32_t slot = static_cast<int32_t>(h & 0xffffffffULL);
    const uint32_t gen = static_cast<uint32_t>(h >> 32u);
    if (h == 0 || slot < 0 || slot >= static_cast<int32_t>(active.size()) ||
        active[static_cast<size_t>(slot)] == 0 ||
        generations[static_cast<size_t>(slot)] != gen) {
        out["ok"] = false;
        out["reason"] = "country_handle_invalid";
        return out;
    }
    if (pending_cells.size() + release_cells.size() > 256 ||
        static_cast<int32_t>(owners.size()) != _cell_count) {
        out["ok"] = false;
        out["reason"] = "country_boundary_preview_invalid";
        return out;
    }

    std::vector<AdminDistrict> districts;
    AdminDistrictOverrideMap locks;
    AdminDistrictManualReleaseMap manual_releases;
    if (worker) {
        for (const auto &d : worker->admin_districts) {
            AdminDistrict copy;
            copy.district_id = d.district_id;
            copy.country_slot = d.country_slot;
            copy.center_cell = d.center_cell;
            districts.push_back(std::move(copy));
        }
        for (const auto &lock : worker->cell_district_override) {
            locks.emplace_hint(locks.end(), lock.first, lock.second);
        }
        for (const auto &release : worker->cell_admin_manual_release) {
            manual_releases.emplace_hint(
                manual_releases.end(), release.first, release.second);
        }
    } else {
        districts = _admin_districts;
        locks = _cell_district_override;
        manual_releases = _cell_admin_manual_release;
    }
    const int32_t computed_radius = country_district_radius_cost(slot);
    const int32_t radius = (worker && slot < static_cast<int32_t>(worker->country_district_radii.size()))
        ? worker->country_district_radii[static_cast<size_t>(slot)]
        : computed_radius;
    const int32_t processed_radius = worker
        ? (slot < static_cast<int32_t>(
               worker->country_district_processed_radii.size())
               ? worker->country_district_processed_radii[
                     static_cast<size_t>(slot)]
               : 0)
        : (slot < static_cast<int32_t>(
               _country_processed_district_radii.size())
               ? _country_processed_district_radii[
                     static_cast<size_t>(slot)]
               : 0);
    const int32_t retention_radius =
        district_member_retention_radius(radius, processed_radius);

    std::vector<AdminDistrictSpec> specs;
    int32_t target_center = -1;
    for (const AdminDistrict &d : districts) {
        if (d.country_slot == slot) {
            specs.push_back(AdminDistrictSpec{d.district_id, d.center_cell});
            if (district_id > 0 && d.district_id == district_id) {
                target_center = d.center_cell;
            }
        }
    }
    std::sort(specs.begin(), specs.end(),
              [](const AdminDistrictSpec &a, const AdminDistrictSpec &b) {
                  return a.district_id < b.district_id;
              });

    const uint8_t water_cap = country_water_capability(slot);
    std::vector<uint8_t> target_in_range;
    if (target_center >= 0) {
        compute_district_reach_mask(
            _district_topology, owners, slot, water_cap, radius,
            target_center, target_in_range, nullptr);
    } else {
        target_in_range.assign(owners.size(), 0u);
    }

    std::vector<int32_t> effective = published_dids;
    effective.resize(owners.size(), -1);
    AdminDistrictSolveResult solved;
    const auto solve = [&]() {
        solve_country_admin_districts_with_overrides(
            _district_topology, owners, slot, water_cap,
            retention_radius, specs, locks, effective, &solved);
    };
    solve();
    const AdminDistrictOverrideMap locks_before = locks;
    const std::vector<int32_t> effective_before = effective;

    Array rejected;
    PackedInt32Array accepted_release;
    PackedInt32Array accepted_assign;
    const auto reject = [&](int32_t cell, const char *op, AdminAssignmentVerdict verdict) {
        Dictionary row;
        row["cell"] = cell;
        row["op"] = String(op);
        row["reason"] = String(admin_assignment_error_code(verdict));
        rejected.append(row);
    };
    for (int64_t i = 0; i < release_cells.size(); ++i) {
        const int32_t cell = release_cells[i];
        const AdminAssignmentVerdict verdict =
            admin_district_check_release(
                _district_topology, locks, manual_releases, owners, slot,
                specs, cell);
        if (verdict != AdminAssignmentVerdict::OK) {
            reject(cell, "release", verdict);
            continue;
        }
        locks.erase(cell);
        manual_releases[cell] = slot;
        accepted_release.append(cell);
        solve();
    }
    for (int64_t i = 0; i < pending_cells.size(); ++i) {
        const int32_t cell = pending_cells[i];
        const AdminAssignmentVerdict verdict = admin_district_check_assignment(
            _district_topology, owners, slot, specs, target_in_range, effective,
            cell, district_id);
        if (verdict != AdminAssignmentVerdict::OK) {
            reject(cell, "assign", verdict);
            continue;
        }
        locks[cell] = district_id;
        manual_releases.erase(cell);
        accepted_assign.append(cell);
        solve();
    }

    PackedInt32Array cascade_released;
    {
        AdminDistrictOverrideMap expected = locks_before;
        for (int64_t i = 0; i < accepted_release.size(); ++i) expected.erase(accepted_release[i]);
        for (int64_t i = 0; i < accepted_assign.size(); ++i) expected[accepted_assign[i]] = district_id;
        for (const auto &lock : expected) {
            if (locks.find(lock.first) == locks.end()) cascade_released.append(lock.first);
        }
    }

    PackedInt32Array stranded_cells;
    PackedInt32Array changed_cells;
    PackedInt32Array changed_district_ids;
    PackedInt32Array legal_frontier;
    PackedInt32Array legal_release_cells;
    PackedInt32Array governed_cells;
    const bool full_view = pending_cells.is_empty() && release_cells.is_empty();
    for (int32_t c = 0; c < _cell_count; ++c) {
        const size_t idx = static_cast<size_t>(c);
        if (owners[idx] != slot) continue;
        if (effective[idx] != effective_before[idx]) {
            changed_cells.append(c);
            changed_district_ids.append(effective[idx]);
        }
        if (idx < target_in_range.size() && target_in_range[idx] != 0u) {
            if (full_view) governed_cells.append(c);
            if (district_id > 0 &&
                admin_district_check_assignment(_district_topology, owners, slot, specs,
                                                target_in_range, effective, c,
                                                district_id) == AdminAssignmentVerdict::OK) {
                legal_frontier.append(c);
            }
        }
        if (admin_district_check_release(
                _district_topology, locks, manual_releases, owners, slot,
                specs, c) == AdminAssignmentVerdict::OK) {
            legal_release_cells.append(c);
        }
    }

    PackedInt32Array locked_cells;
    PackedInt32Array locked_district_ids;
    for (const auto &lock : locks) {
        if (lock.first >= 0 && lock.first < _cell_count &&
            owners[static_cast<size_t>(lock.first)] == slot) {
            locked_cells.append(lock.first);
            locked_district_ids.append(lock.second);
        }
    }
    PackedInt32Array manual_release_cells;
    for (const auto &entry : manual_releases) {
        if (entry.second == slot) manual_release_cells.append(entry.first);
    }

    const int64_t change_count = accepted_assign.size() + accepted_release.size();
    const int64_t unit_cost = ADMIN_DISTRICT_BOUNDARY_CHANGE_COST;
    const int64_t treasury = slot < static_cast<int32_t>(cash.size())
        ? cash[static_cast<size_t>(slot)] : 0;
    out["ok"] = true;
    out["district_id"] = district_id;
    out["accepted_assign_cells"] = accepted_assign;
    out["accepted_release_cells"] = accepted_release;
    out["rejected"] = rejected;
    out["cascade_released_cells"] = cascade_released;
    out["stranded_cells"] = stranded_cells;
    out["changed_cells"] = changed_cells;
    out["changed_district_ids"] = changed_district_ids;
    out["legal_frontier"] = legal_frontier;
    out["legal_release_cells"] = legal_release_cells;
    out["manual_release_cells"] = manual_release_cells;
    out["locked_cells"] = locked_cells;
    out["locked_district_ids"] = locked_district_ids;
    if (full_view) out["governed_cells"] = governed_cells;
    out["change_count"] = change_count;
    out["boundary_change_cost"] = unit_cost;
    out["total_cost"] = unit_cost * change_count;
    out["cash"] = treasury;
    out["affordable"] = treasury >= unit_cost * change_count;
    out["money_scale"] = MONEY_SCALE;
    return out;
}

Dictionary NativeCountryRuntime::get_cell_district_info(int32_t cell) const {
    Dictionary out;
    if (!_configured || !_bootstrapped || _mode == MODE_OFF ||
        cell < 0 || cell >= _cell_count) {
        out["ok"] = false;
        out["district_id"] = -1;
        return out;
    }
    const auto worker = _simulation_host != nullptr &&
        _simulation_host->domain_is_worker_authoritative(RuntimeDomainId::COUNTRY)
        ? _simulation_host->country_asset_snapshot() : nullptr;

    const auto &owners = worker ? worker->cell_country_slot : _cell_country_slot;
    const auto &cell_dids = worker ? worker->cell_district_id : _cell_district_id;
    const auto &capitals = worker ? worker->capital_cell : _countries.capital_cell;

    const int32_t owner_slot = owners[static_cast<size_t>(cell)];
    const int32_t runtime_did = (cell < static_cast<int32_t>(_cell_district_id.size()))
        ? _cell_district_id[static_cast<size_t>(cell)] : -1;
    int32_t did = (cell < static_cast<int32_t>(cell_dids.size()))
        ? cell_dids[static_cast<size_t>(cell)] : -1;
    // The worker copy can lag behind the runtime grid. A positive assignment
    // on either side means this cell is already inside a district.
    if (did <= 0 && runtime_did > 0) did = runtime_did;
    if (did <= 0) {
        const int32_t capital = (owner_slot >= 0 &&
            owner_slot < static_cast<int32_t>(capitals.size()))
            ? capitals[static_cast<size_t>(owner_slot)] : -1;
        const auto match_seat = [&](int32_t district_id, int32_t country_slot,
                                     int32_t center_cell) {
            if (district_id <= 0 || country_slot != owner_slot || center_cell < 0)
                return false;
            return center_cell == cell || (capital >= 0 && cell == capital &&
                center_cell == capital);
        };
        if (worker) {
            for (const auto &d : worker->admin_districts) {
                if (match_seat(d.district_id, d.country_slot, d.center_cell)) {
                    did = d.district_id;
                    break;
                }
            }
        }
        if (did <= 0) {
            for (const AdminDistrict &d : _admin_districts) {
                if (match_seat(d.district_id, d.country_slot, d.center_cell)) {
                    did = d.district_id;
                    break;
                }
            }
        }
    }

    out["ok"] = true;
    out["cell"] = cell;
    out["country_slot"] = owner_slot;
    out["district_id"] = did;
    out["is_covered"] = did > 0;
    out["center_cell"] = -1;
    out["is_center"] = false;
    out["is_capital_district"] = false;
    out["name_override"] = String();
    out["has_custom_tax"] = false;

    if (did > 0) {
        const int32_t capital = (owner_slot >= 0 &&
            owner_slot < static_cast<int32_t>(capitals.size()))
            ? capitals[static_cast<size_t>(owner_slot)] : -1;
        bool filled = false;
        if (worker) {
            for (const auto &d : worker->admin_districts) {
                if (d.district_id != did) continue;
                out["center_cell"] = d.center_cell;
                out["is_center"] = (d.center_cell == cell);
                out["is_capital_district"] = (d.center_cell >= 0 && d.center_cell == capital);
                out["name_override"] = String::utf8(d.name_override.c_str());
                out["has_custom_tax"] = d.tax_policy_id != 0u;
                filled = true;
                break;
            }
        }
        if (!filled) {
            const int32_t idx = find_admin_district_index(did);
            if (idx >= 0) {
                const AdminDistrict &d = _admin_districts[static_cast<size_t>(idx)];
                out["center_cell"] = d.center_cell;
                out["is_center"] = (d.center_cell == cell);
                out["is_capital_district"] = (d.center_cell >= 0 && d.center_cell == capital);
                out["name_override"] = String::utf8(d.name_override.c_str());
                out["has_custom_tax"] = d.tax_policy_id != 0u;
            }
        }
    }
    return out;
}

Dictionary NativeCountryRuntime::get_world_district_overlay_snapshot() const {
    Dictionary out;
    if (!_configured || !_bootstrapped || _mode == MODE_OFF) {
        out["ok"] = false;
        return out;
    }
    const auto worker = _simulation_host != nullptr &&
        _simulation_host->domain_is_worker_authoritative(RuntimeDomainId::COUNTRY)
        ? _simulation_host->country_asset_snapshot() : nullptr;

    const auto &cell_dids = worker ? worker->cell_district_id : _cell_district_id;
    const auto &owners = worker ? worker->cell_country_slot : _cell_country_slot;
    const auto &capitals = worker ? worker->capital_cell : _countries.capital_cell;

    PackedInt32Array cell_district_arr;
    PackedInt32Array cell_owner_arr;
    cell_district_arr.resize(static_cast<int64_t>(_cell_count));
    cell_owner_arr.resize(static_cast<int64_t>(_cell_count));
    for (int32_t c = 0; c < _cell_count; ++c) {
        cell_district_arr.set(
            c, c < static_cast<int32_t>(cell_dids.size())
                ? cell_dids[static_cast<size_t>(c)] : -1);
        cell_owner_arr.set(
            c, c < static_cast<int32_t>(owners.size())
                ? owners[static_cast<size_t>(c)] : -1);
    }

    PackedInt32Array capital_arr;
    capital_arr.resize(static_cast<int64_t>(capitals.size()));
    for (size_t s = 0; s < capitals.size(); ++s) {
        capital_arr.set(static_cast<int64_t>(s), capitals[s]);
    }

    PackedInt32Array d_ids;
    PackedInt32Array d_centers;
    PackedInt32Array d_slots;
    PackedStringArray d_names;
    if (worker) {
        const int64_t d_count = static_cast<int64_t>(worker->admin_districts.size());
        d_ids.resize(d_count);
        d_centers.resize(d_count);
        d_slots.resize(d_count);
        d_names.resize(d_count);
        for (int64_t i = 0; i < d_count; ++i) {
            const auto &d = worker->admin_districts[static_cast<size_t>(i)];
            d_ids.set(i, d.district_id);
            d_centers.set(i, d.center_cell);
            d_slots.set(i, d.country_slot);
            d_names.set(i, String::utf8(d.name_override.c_str()));
        }
    } else {
        const int64_t d_count = static_cast<int64_t>(_admin_districts.size());
        d_ids.resize(d_count);
        d_centers.resize(d_count);
        d_slots.resize(d_count);
        d_names.resize(d_count);
        for (int64_t i = 0; i < d_count; ++i) {
            const AdminDistrict &d = _admin_districts[static_cast<size_t>(i)];
            d_ids.set(i, d.district_id);
            d_centers.set(i, d.center_cell);
            d_slots.set(i, d.country_slot);
            d_names.set(i, String::utf8(d.name_override.c_str()));
        }
    }

    // Manually locked cells, for the map to mark. Only the published frame is read.
    PackedInt32Array locked_arr;
    if (worker) {
        for (const auto &lock : worker->cell_district_override) locked_arr.append(lock.first);
    } else {
        for (const auto &lock : _cell_district_override) locked_arr.append(lock.first);
    }
    PackedInt32Array manual_release_arr;
    if (worker) {
        for (const auto &release : worker->cell_admin_manual_release)
            manual_release_arr.append(release.first);
    } else {
        for (const auto &release : _cell_admin_manual_release)
            manual_release_arr.append(release.first);
    }

    out["ok"] = true;
    out["locked_cells"] = locked_arr;
    out["manual_release_cells"] = manual_release_arr;
    out["cell_district_id"] = cell_district_arr;
    out["cell_owner_slot"] = cell_owner_arr;
    out["country_capital_cells"] = capital_arr;
    out["district_ids"] = d_ids;
    out["district_center_cells"] = d_centers;
    out["district_country_slots"] = d_slots;
    out["district_name_overrides"] = d_names;
    out["district_topology_hash"] = static_cast<int64_t>(
        worker ? worker->district_topology_hash : _district_topology_hash);
    return out;
}

}  // namespace pk
