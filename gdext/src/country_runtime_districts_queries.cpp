#include "country_runtime.h"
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
        int32_t moving_district_id) const {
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
    if (candidate_center_cell < 0 || candidate_center_cell >= _cell_count ||
        (candidate_center_cell < static_cast<int32_t>(_is_water.size()) &&
         _is_water[static_cast<size_t>(candidate_center_cell)] != 0u) ||
        owners[static_cast<size_t>(candidate_center_cell)] != slot) {
        out["ok"] = false;
        out["can_create"] = false;
        out["reason"] = "district_center_not_owned_land";
        return out;
    }

    const int32_t limit = (worker && slot < static_cast<int32_t>(worker->country_district_limits.size()))
        ? worker->country_district_limits[static_cast<size_t>(slot)]
        : country_district_limit(slot);
    const int32_t radius = (worker && slot < static_cast<int32_t>(worker->country_district_radii.size()))
        ? worker->country_district_radii[static_cast<size_t>(slot)]
        : country_district_radius_cost(slot);
    const int32_t capital = (slot >= 0 && slot < static_cast<int32_t>(capitals.size()))
        ? capitals[static_cast<size_t>(slot)] : -1;

    std::vector<AdminDistrictSpec> specs;
    int32_t existing_count = 0;
    int32_t max_id = 0;
    bool already_center = false;
    bool moving_found = false;
    bool moving_is_capital = false;

    const auto collect_spec = [&](int32_t did, int32_t d_slot, int32_t d_center) {
        max_id = std::max(max_id, did);
        if (d_slot != slot) return;
        ++existing_count;
        if (d_center == candidate_center_cell) already_center = true;
        if (moving_district_id > 0 && did == moving_district_id) {
            moving_found = true;
            if (capital >= 0 && d_center == capital) moving_is_capital = true;
            specs.push_back(AdminDistrictSpec{did, candidate_center_cell});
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
    std::vector<int32_t> costs;
    solve_country_admin_districts(
        _district_topology,
        owners,
        slot,
        country_water_capability(slot),
        radius,
        specs,
        simulated,
        &costs);

    PackedInt32Array covered_cells;
    PackedInt32Array newly_covered_cells;
    PackedInt32Array reassigned_cells;
    PackedInt32Array abandoned_cells;
    for (int32_t c = 0; c < _cell_count; ++c) {
        const int32_t prev = (c < static_cast<int32_t>(current_cell_dids.size()))
            ? current_cell_dids[static_cast<size_t>(c)] : -1;
        const int32_t sim = simulated[static_cast<size_t>(c)];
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

    out["ok"] = true;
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
