#include "country_runtime.h"
#include "country_runtime_internal.h"
#include "country_host_port.h"
#include "modifier_api.h"
#include "terrain_movement_cost.h"
#include "water_tier.h"

#include <algorithm>
#include <cmath>
#include <unordered_map>

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/string.hpp>

namespace pk {

using namespace godot;

namespace {

inline bool landform_is_passable_land(uint8_t landform) noexcept {
    // 0..3: water landforms (deep/far/coast/lake).
    // 8: PEAK, 12: VOLCANO (impassable).
    if (landform <= 3u || landform == 8u || landform == 12u) return false;
    const TerrainLandformCost c = terrain_landform_cost(landform);
    return (c.flat + c.rough) > 0;
}

Dictionary encode_tax_policy_dict(
        const CountryReadView::CellTaxPolicy &policy,
        const std::vector<std::string> *item_ids_by_kind[5]) {
    Dictionary out;
    PackedInt32Array defaults;
    PackedInt32Array default_modes;
    defaults.resize(CountryApi::TAX_KIND_COUNT);
    default_modes.resize(CountryApi::TAX_KIND_COUNT);
    for (int32_t k = 0; k < CountryApi::TAX_KIND_COUNT; ++k) {
        defaults.set(k, policy.defaults[static_cast<size_t>(k)]);
        default_modes.set(k, policy.default_modes[static_cast<size_t>(k)]);
    }
    Array overrides;
    for (const auto &entry : policy.overrides) {
        Dictionary row;
        row["kind"] = entry.kind;
        row["item"] = entry.item;
        if (entry.kind >= 0 && entry.kind < CountryApi::TAX_KIND_COUNT &&
            item_ids_by_kind[entry.kind] != nullptr &&
            entry.item >= 0 &&
            entry.item < static_cast<int32_t>(item_ids_by_kind[entry.kind]->size())) {
            row["item_id"] = String((*item_ids_by_kind[entry.kind])[static_cast<size_t>(entry.item)].c_str());
        } else {
            row["item_id"] = String();
        }
        row["rate"] = entry.rate;
        row["mode"] = entry.mode;
        overrides.append(row);
    }
    out["defaults"] = defaults;
    out["default_modes"] = default_modes;
    out["overrides"] = overrides;
    out["empty"] = policy.empty();
    return out;
}

}  // namespace

int32_t NativeCountryRuntime::country_district_limit(int32_t slot) const {
    if (slot < 0 || slot >= static_cast<int32_t>(_countries.active.size()) ||
        _countries.active[static_cast<size_t>(slot)] == 0) {
        return 1;
    }
    const int32_t era = std::max<int32_t>(0, visual_era_index_for_slot(slot));
    int32_t base_limit = 1;
    int32_t base_radius = 15;
    admin_district_era_baseline(era, base_limit, base_radius);
    int32_t bonus = 0;
    if (_modifier_runtime != nullptr) {
        const double raw = modifier_api::country_admin_district_limit_bonus(
            *_modifier_runtime, make_handle(slot));
        if (std::isfinite(raw)) {
            bonus = static_cast<int32_t>(std::floor(raw + 1e-6));
        }
    }
    return std::clamp<int32_t>(base_limit + bonus, 1, 32);
}

int32_t NativeCountryRuntime::country_district_radius_cost(int32_t slot) const {
    if (slot < 0 || slot >= static_cast<int32_t>(_countries.active.size()) ||
        _countries.active[static_cast<size_t>(slot)] == 0) {
        return 45;
    }
    const int32_t era = std::max<int32_t>(0, visual_era_index_for_slot(slot));
    int32_t base_limit = 1;
    int32_t base_radius = 45;
    admin_district_era_baseline(era, base_limit, base_radius);
    int32_t bonus = 0;
    if (_modifier_runtime != nullptr) {
        const double raw = modifier_api::country_admin_district_radius_bonus(
            *_modifier_runtime, make_handle(slot));
        if (std::isfinite(raw)) {
            bonus = static_cast<int32_t>(std::llround(raw));
        }
    }
    return std::clamp<int32_t>(base_radius + bonus, 10, 1000);
}

uint8_t NativeCountryRuntime::country_water_capability(int32_t slot) const {
    if (slot < 0 || slot >= static_cast<int32_t>(_countries.active.size()) ||
        _countries.active[static_cast<size_t>(slot)] == 0 ||
        _technology_words <= 0) {
        return ADMIN_WATER_NONE;
    }
    const size_t base = static_cast<size_t>(slot) * static_cast<size_t>(_technology_words);
    const auto has_tech = [&](int32_t tech_id) -> bool {
        if (tech_id < 0 || tech_id >= static_cast<int32_t>(_technology_ids.size())) {
            return false;
        }
        const size_t word = base + static_cast<size_t>(tech_id / 64);
        if (word >= _country_technologies.size()) return false;
        return (_country_technologies[word] & (uint64_t{1} << (tech_id % 64))) != 0ULL;
    };
    uint8_t cap = ADMIN_WATER_NONE;
    if (has_tech(_water_tech_river)) cap |= ADMIN_WATER_RIVER_INLAND;
    if (has_tech(_water_tech_shallow)) cap |= ADMIN_WATER_COASTAL;
    if (has_tech(_water_tech_far)) cap |= ADMIN_WATER_FAR_SEA;
    if (has_tech(_water_tech_deep)) cap |= ADMIN_WATER_DEEP_SEA;
    return cap;
}

int32_t NativeCountryRuntime::find_admin_district_index(int32_t district_id) const {
    if (district_id <= 0) return -1;
    for (size_t i = 0; i < _admin_districts.size(); ++i) {
        if (_admin_districts[i].district_id == district_id) {
            return static_cast<int32_t>(i);
        }
    }
    return -1;
}

int32_t NativeCountryRuntime::find_admin_district_index_by_center(
        int32_t country_slot, int32_t center_cell) const {
    if (country_slot < 0 || center_cell < 0) return -1;
    for (size_t i = 0; i < _admin_districts.size(); ++i) {
        if (_admin_districts[i].country_slot == country_slot &&
            _admin_districts[i].center_cell == center_cell) {
            return static_cast<int32_t>(i);
        }
    }
    return -1;
}

void NativeCountryRuntime::ensure_capital_district_for_slot(int32_t slot) {
    if (slot < 0 || slot >= static_cast<int32_t>(_countries.active.size()) ||
        _countries.active[static_cast<size_t>(slot)] == 0) {
        return;
    }
    if (slot >= static_cast<int32_t>(_countries.capital_cell.size())) return;
    const int32_t capital = _countries.capital_cell[static_cast<size_t>(slot)];
    if (capital < 0 || capital >= _cell_count) return;
    if (_cell_country_slot[static_cast<size_t>(capital)] != slot) return;
    if (find_admin_district_index_by_center(slot, capital) >= 0) return;

    AdminDistrict created;
    created.district_id = _next_admin_district_id++;
    created.country_slot = slot;
    created.center_cell = capital;
    created.tax_policy_id = 0u;
    _admin_districts.push_back(std::move(created));
    std::sort(_admin_districts.begin(), _admin_districts.end(),
              [](const AdminDistrict &a, const AdminDistrict &b) {
                  return a.district_id < b.district_id;
              });
}

void NativeCountryRuntime::prune_invalid_districts_for_slot(int32_t slot) {
    auto it = _admin_districts.begin();
    while (it != _admin_districts.end()) {
        if (it->country_slot != slot) {
            ++it;
            continue;
        }
        const bool country_alive =
            slot >= 0 && slot < static_cast<int32_t>(_countries.active.size()) &&
            _countries.active[static_cast<size_t>(slot)] != 0;
        const bool center_owned =
            country_alive && it->center_cell >= 0 && it->center_cell < _cell_count &&
            _cell_country_slot[static_cast<size_t>(it->center_cell)] == slot;
        if (!center_owned) {
            if (it->tax_policy_id != 0u) {
                release_cell_tax_policy(it->tax_policy_id);
            }
            it = _admin_districts.erase(it);
        } else {
            ++it;
        }
    }
}

void NativeCountryRuntime::sync_district_tax_policies_to_cells(int32_t slot) {
    if (slot < 0 || _cell_count <= 0) return;
    if (_cell_tax_policy_ids.size() != static_cast<size_t>(_cell_count)) return;

    std::unordered_map<int32_t, uint32_t> district_policy;
    bool any_custom_district_policy = false;
    for (const AdminDistrict &d : _admin_districts) {
        if (d.country_slot != slot) continue;
        district_policy[d.district_id] = d.tax_policy_id;
        if (d.tax_policy_id != 0u) any_custom_district_policy = true;
    }

    bool changed = false;
    for (int32_t cell = 0; cell < _cell_count; ++cell) {
        if (_cell_country_slot[static_cast<size_t>(cell)] != slot) continue;
        const int32_t did = (cell < static_cast<int32_t>(_cell_district_id.size()))
            ? _cell_district_id[static_cast<size_t>(cell)] : -1;
        uint32_t target_policy = 0u;
        if (did > 0) {
            const auto found = district_policy.find(did);
            if (found != district_policy.end()) {
                target_policy = found->second;
            }
        }
        // Preserve legacy per-cell tax overrides only when no district tax
        // policy is active on this country and the cell wasn't reassigned to a
        // district with an explicit policy.
        const uint32_t old_policy = _cell_tax_policy_ids[static_cast<size_t>(cell)];
        if (old_policy == target_policy) continue;
        if (!any_custom_district_policy && target_policy == 0u) continue;
        if (target_policy != 0u &&
            target_policy < _cell_tax_policy_refcounts.size()) {
            ++_cell_tax_policy_refcounts[target_policy];
        }
        _cell_tax_policy_ids[static_cast<size_t>(cell)] = target_policy;
        release_cell_tax_policy(old_policy);
        changed = true;
    }
    if (changed) {
        ++_tax_policy_version;
    }
}

void NativeCountryRuntime::refresh_district_topology_hash() {
    std::vector<int32_t> ids;
    std::vector<int32_t> centers;
    std::vector<int32_t> slots;
    ids.reserve(_admin_districts.size());
    centers.reserve(_admin_districts.size());
    slots.reserve(_admin_districts.size());
    for (const AdminDistrict &d : _admin_districts) {
        ids.push_back(d.district_id);
        centers.push_back(d.center_cell);
        slots.push_back(d.country_slot);
    }
    _district_topology_hash = compute_district_topology_hash(
        _cell_district_id, ids, centers, slots);
}

void NativeCountryRuntime::recompute_country_districts(int32_t slot) {
    if (_cell_count <= 0) return;
    if (_cell_district_id.size() != static_cast<size_t>(_cell_count)) {
        _cell_district_id.assign(static_cast<size_t>(_cell_count), -1);
    }
    if (slot < 0 || slot >= static_cast<int32_t>(_countries.active.size())) return;

    prune_invalid_districts_for_slot(slot);
    if (_countries.active[static_cast<size_t>(slot)] == 0) {
        for (int32_t c = 0; c < _cell_count; ++c) {
            if (_cell_country_slot[static_cast<size_t>(c)] == slot) {
                _cell_district_id[static_cast<size_t>(c)] = -1;
            }
        }
        refresh_district_topology_hash();
        return;
    }

    ensure_capital_district_for_slot(slot);

    std::vector<AdminDistrictSpec> specs;
    for (const AdminDistrict &d : _admin_districts) {
        if (d.country_slot == slot) {
            specs.push_back(AdminDistrictSpec{d.district_id, d.center_cell});
        }
    }
    std::sort(specs.begin(), specs.end(),
              [](const AdminDistrictSpec &a, const AdminDistrictSpec &b) {
                  return a.district_id < b.district_id;
              });

    const uint8_t water_cap = country_water_capability(slot);
    const int32_t radius = country_district_radius_cost(slot);
    solve_country_admin_districts(
        _district_topology,
        _cell_country_slot,
        slot,
        water_cap,
        radius,
        specs,
        _cell_district_id,
        nullptr);
    sync_district_tax_policies_to_cells(slot);
    refresh_district_topology_hash();
}

void NativeCountryRuntime::recompute_all_districts() {
    if (_cell_count <= 0) {
        _cell_district_id.clear();
        refresh_district_topology_hash();
        return;
    }
    _cell_district_id.assign(static_cast<size_t>(_cell_count), -1);
    // Remove districts belonging to out-of-range or inactive countries first.
    auto it = _admin_districts.begin();
    while (it != _admin_districts.end()) {
        const int32_t slot = it->country_slot;
        const bool alive = slot >= 0 &&
            slot < static_cast<int32_t>(_countries.active.size()) &&
            _countries.active[static_cast<size_t>(slot)] != 0;
        const bool owned = alive && it->center_cell >= 0 &&
            it->center_cell < _cell_count &&
            _cell_country_slot[static_cast<size_t>(it->center_cell)] == slot;
        if (!owned) {
            if (it->tax_policy_id != 0u) release_cell_tax_policy(it->tax_policy_id);
            it = _admin_districts.erase(it);
        } else {
            ++it;
        }
    }
    for (size_t slot = 0; slot < _countries.active.size(); ++slot) {
        if (_countries.active[slot] != 0) {
            recompute_country_districts(static_cast<int32_t>(slot));
        }
    }
    refresh_district_topology_hash();
}

Dictionary NativeCountryRuntime::capture_district_topology(
        const PackedInt32Array &neighbors,
        const PackedByteArray &base_landform,
        const PackedByteArray &base_vegetation,
        const PackedByteArray &has_river,
        const PackedByteArray &canal_edge_mask) {
    Dictionary out;
    if (!_configured || _cell_count <= 0) {
        out["ok"] = false;
        out["reason"] = "country_not_configured";
        return out;
    }
    if (neighbors.size() != static_cast<int64_t>(_cell_count) * 6 ||
        base_landform.size() != _cell_count ||
        base_vegetation.size() != _cell_count ||
        has_river.size() != _cell_count) {
        out["ok"] = false;
        out["reason"] = "country_district_topology_shape_invalid";
        return out;
    }
    _district_topology.cell_count = _cell_count;
    _district_topology.neighbors.resize(static_cast<size_t>(_cell_count) * 6u);
    std::copy_n(neighbors.ptr(), static_cast<size_t>(_cell_count) * 6u,
                _district_topology.neighbors.data());
    _district_topology.is_land.assign(static_cast<size_t>(_cell_count), 0u);
    _district_topology.static_land_enter_cost.assign(static_cast<size_t>(_cell_count), kTerrainCostScale);
    _district_topology.has_river.assign(static_cast<size_t>(_cell_count), 0u);
    _district_topology.water_class.assign(static_cast<size_t>(_cell_count), WATER_TIER_NONE);
    _district_topology.canal_edge_mask.assign(static_cast<size_t>(_cell_count), 0u);

    const uint8_t *lf_ptr = base_landform.ptr();
    const uint8_t *veg_ptr = base_vegetation.ptr();
    const uint8_t *riv_ptr = has_river.ptr();
    const uint8_t *canal_ptr = canal_edge_mask.size() == _cell_count
        ? canal_edge_mask.ptr() : nullptr;

    for (int32_t c = 0; c < _cell_count; ++c) {
        const size_t idx = static_cast<size_t>(c);
        const uint8_t lf = lf_ptr[c];
        const uint8_t veg = veg_ptr[c];
        const bool water_flag = idx < _is_water.size() && _is_water[idx] != 0u;
        const bool passable_land = !water_flag && landform_is_passable_land(lf);
        _district_topology.is_land[idx] = passable_land ? 1u : 0u;
        if (passable_land) {
            // Static baseline only (cover = 0) so seasonal snow/flooding never shifts borders.
            _district_topology.static_land_enter_cost[idx] =
                terrain_land_enter_cost(lf, veg, 0u);
            _district_topology.water_class[idx] = WATER_TIER_NONE;
        } else {
            _district_topology.static_land_enter_cost[idx] = kTerrainCostScale;
            _district_topology.water_class[idx] = water_tier_from_landform(lf);
        }
        _district_topology.has_river[idx] = riv_ptr[c] != 0u ? 1u : 0u;
        if (canal_ptr != nullptr) {
            _district_topology.canal_edge_mask[idx] = canal_ptr[c];
        }
    }
    ++_district_topology.revision;
    if (_bootstrapped) {
        recompute_all_districts();
        _state_hash_cache_valid = false;
    }
    out["ok"] = true;
    out["cell_count"] = _cell_count;
    out["revision"] = static_cast<int64_t>(_district_topology.revision);
    out["district_topology_hash"] = static_cast<int64_t>(_district_topology_hash);
    return out;
}

Dictionary NativeCountryRuntime::refresh_district_canals(
        const PackedByteArray &canal_edge_mask) {
    Dictionary out;
    if (!_configured || !_district_topology.valid() ||
        canal_edge_mask.size() != _cell_count) {
        out["ok"] = false;
        out["reason"] = "country_district_canals_invalid";
        return out;
    }
    std::copy_n(canal_edge_mask.ptr(), static_cast<size_t>(_cell_count),
                _district_topology.canal_edge_mask.data());
    ++_district_topology.revision;
    if (_bootstrapped) {
        recompute_all_districts();
        _state_hash_cache_valid = false;
    }
    out["ok"] = true;
    out["revision"] = static_cast<int64_t>(_district_topology.revision);
    out["district_topology_hash"] = static_cast<int64_t>(_district_topology_hash);
    return out;
}

Dictionary NativeCountryRuntime::get_country_districts_snapshot(
        int64_t country_handle) const {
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
    const auto &capitals = worker ? worker->capital_cell : _countries.capital_cell;
    const auto &owners = worker ? worker->cell_country_slot : _cell_country_slot;
    const auto &cell_dids = worker ? worker->cell_district_id : _cell_district_id;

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

    const int32_t capital = (slot < static_cast<int32_t>(capitals.size()))
        ? capitals[static_cast<size_t>(slot)] : -1;
    const int32_t limit = (worker && slot < static_cast<int32_t>(worker->country_district_limits.size()))
        ? worker->country_district_limits[static_cast<size_t>(slot)]
        : country_district_limit(slot);
    const int32_t radius = (worker && slot < static_cast<int32_t>(worker->country_district_radii.size()))
        ? worker->country_district_radii[static_cast<size_t>(slot)]
        : country_district_radius_cost(slot);

    // Count owned cells per district and uncovered cells.
    std::unordered_map<int32_t, std::vector<int32_t>> district_cells;
    PackedInt32Array uncovered_cells;
    int32_t total_owned_land = 0;
    for (int32_t c = 0; c < static_cast<int32_t>(owners.size()); ++c) {
        if (owners[static_cast<size_t>(c)] != slot) continue;
        if (c < static_cast<int32_t>(_is_water.size()) && _is_water[static_cast<size_t>(c)] != 0u) continue;
        ++total_owned_land;
        const int32_t did = (c < static_cast<int32_t>(cell_dids.size()))
            ? cell_dids[static_cast<size_t>(c)] : -1;
        if (did > 0) {
            district_cells[did].push_back(c);
        } else {
            uncovered_cells.append(c);
        }
    }

    const std::vector<std::string> *item_ids_by_kind[TAX_KIND_COUNT] = {
        &_profession_ids, &_good_ids, &_building_type_ids, &_good_ids, &_good_ids
    };

    Array districts_arr;
    if (worker) {
        for (const auto &d : worker->admin_districts) {
            if (d.country_slot != slot) continue;
            Dictionary item;
            item["district_id"] = d.district_id;
            item["country_handle"] = country_handle;
            item["center_cell"] = d.center_cell;
            item["is_capital"] = (d.center_cell >= 0 && d.center_cell == capital);
            item["name_override"] = String(d.name_override.c_str());
            const auto &cells = district_cells[d.district_id];
            PackedInt32Array cell_arr;
            cell_arr.resize(static_cast<int64_t>(cells.size()));
            for (int64_t i = 0; i < cell_arr.size(); ++i) cell_arr.set(i, cells[static_cast<size_t>(i)]);
            item["cells"] = cell_arr;
            item["cell_count"] = static_cast<int32_t>(cells.size());
            CellTaxPolicy policy;
            if (d.tax_policy_id < worker->cell_tax_policies.size()) {
                const auto &wp = worker->cell_tax_policies[d.tax_policy_id];
                policy.defaults = wp.defaults;
                policy.default_modes = wp.modes;
                for (const auto &ov : wp.overrides) {
                    policy.overrides.push_back({ov.kind, ov.item, ov.rate, ov.mode});
                }
            }
            item["tax_policy"] = encode_tax_policy_dict(policy, item_ids_by_kind);
            item["has_custom_tax"] = !policy.empty();
            districts_arr.append(item);
        }
    } else {
        for (const AdminDistrict &d : _admin_districts) {
            if (d.country_slot != slot) continue;
            Dictionary item;
            item["district_id"] = d.district_id;
            item["country_handle"] = country_handle;
            item["center_cell"] = d.center_cell;
            item["is_capital"] = (d.center_cell >= 0 && d.center_cell == capital);
            item["name_override"] = String(d.name_override.c_str());
            const auto &cells = district_cells[d.district_id];
            PackedInt32Array cell_arr;
            cell_arr.resize(static_cast<int64_t>(cells.size()));
            for (int64_t i = 0; i < cell_arr.size(); ++i) cell_arr.set(i, cells[static_cast<size_t>(i)]);
            item["cells"] = cell_arr;
            item["cell_count"] = static_cast<int32_t>(cells.size());
            const CellTaxPolicy &policy = cell_tax_policy(d.tax_policy_id);
            item["tax_policy"] = encode_tax_policy_dict(policy, item_ids_by_kind);
            item["has_custom_tax"] = !policy.empty();
            districts_arr.append(item);
        }
    }

    out["ok"] = true;
    out["country_handle"] = country_handle;
    out["country_slot"] = slot;
    out["capital_cell"] = capital;
    out["district_limit"] = limit;
    out["district_count"] = districts_arr.size();
    out["district_radius_cost"] = radius;
    out["water_capability"] = static_cast<int32_t>(country_water_capability(slot));
    out["districts"] = districts_arr;
    out["uncovered_cells"] = uncovered_cells;
    out["uncovered_cell_count"] = uncovered_cells.size();
    out["total_owned_land_cells"] = total_owned_land;
    out["district_topology_hash"] = static_cast<int64_t>(
        worker ? worker->district_topology_hash : _district_topology_hash);
    return out;
}

Dictionary NativeCountryRuntime::preview_admin_district(
        int64_t country_handle, int32_t candidate_center_cell) const {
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

    std::vector<AdminDistrictSpec> specs;
    int32_t existing_count = 0;
    int32_t max_id = 0;
    bool already_center = false;
    if (worker) {
        for (const auto &d : worker->admin_districts) {
            max_id = std::max(max_id, d.district_id);
            if (d.country_slot != slot) continue;
            ++existing_count;
            if (d.center_cell == candidate_center_cell) already_center = true;
            specs.push_back(AdminDistrictSpec{d.district_id, d.center_cell});
        }
    } else {
        for (const AdminDistrict &d : _admin_districts) {
            max_id = std::max(max_id, d.district_id);
            if (d.country_slot != slot) continue;
            ++existing_count;
            if (d.center_cell == candidate_center_cell) already_center = true;
            specs.push_back(AdminDistrictSpec{d.district_id, d.center_cell});
        }
    }

    bool can_create = true;
    std::string reject_reason;
    if (already_center) {
        can_create = false;
        reject_reason = "district_center_already_exists";
    } else if (existing_count >= limit) {
        can_create = false;
        reject_reason = "district_limit_reached";
    }

    const int32_t preview_id = max_id + 1;
    if (!already_center) {
        specs.push_back(AdminDistrictSpec{preview_id, candidate_center_cell});
    }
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
    for (int32_t c = 0; c < _cell_count; ++c) {
        if (simulated[static_cast<size_t>(c)] != preview_id) continue;
        covered_cells.append(c);
        const int32_t prev = (c < static_cast<int32_t>(current_cell_dids.size()))
            ? current_cell_dids[static_cast<size_t>(c)] : -1;
        if (prev <= 0) {
            newly_covered_cells.append(c);
        } else {
            reassigned_cells.append(c);
        }
    }

    out["ok"] = true;
    out["can_create"] = can_create;
    out["reason"] = String(reject_reason.c_str());
    out["candidate_center_cell"] = candidate_center_cell;
    out["district_limit"] = limit;
    out["district_count"] = existing_count;
    out["district_radius_cost"] = radius;
    out["covered_cells"] = covered_cells;
    out["newly_covered_cells"] = newly_covered_cells;
    out["reassigned_cells"] = reassigned_cells;
    out["covered_count"] = covered_cells.size();
    out["newly_covered_count"] = newly_covered_cells.size();
    out["reassigned_count"] = reassigned_cells.size();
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
    const int32_t did = (cell < static_cast<int32_t>(cell_dids.size()))
        ? cell_dids[static_cast<size_t>(cell)] : -1;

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
        if (worker) {
            for (const auto &d : worker->admin_districts) {
                if (d.district_id != did) continue;
                out["center_cell"] = d.center_cell;
                out["is_center"] = (d.center_cell == cell);
                out["is_capital_district"] = (d.center_cell >= 0 && d.center_cell == capital);
                out["name_override"] = String(d.name_override.c_str());
                out["has_custom_tax"] = d.tax_policy_id != 0u;
                break;
            }
        } else {
            const int32_t idx = find_admin_district_index(did);
            if (idx >= 0) {
                const AdminDistrict &d = _admin_districts[static_cast<size_t>(idx)];
                out["center_cell"] = d.center_cell;
                out["is_center"] = (d.center_cell == cell);
                out["is_capital_district"] = (d.center_cell >= 0 && d.center_cell == capital);
                out["name_override"] = String(d.name_override.c_str());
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
    PackedInt32Array cell_district_arr;
    cell_district_arr.resize(static_cast<int64_t>(_cell_count));
    for (int32_t c = 0; c < _cell_count; ++c) {
        cell_district_arr.set(
            c, c < static_cast<int32_t>(cell_dids.size())
                ? cell_dids[static_cast<size_t>(c)] : -1);
    }

    PackedInt32Array d_ids;
    PackedInt32Array d_centers;
    PackedInt32Array d_slots;
    if (worker) {
        d_ids.resize(static_cast<int64_t>(worker->admin_districts.size()));
        d_centers.resize(static_cast<int64_t>(worker->admin_districts.size()));
        d_slots.resize(static_cast<int64_t>(worker->admin_districts.size()));
        for (int64_t i = 0; i < d_ids.size(); ++i) {
            const auto &d = worker->admin_districts[static_cast<size_t>(i)];
            d_ids.set(i, d.district_id);
            d_centers.set(i, d.center_cell);
            d_slots.set(i, d.country_slot);
        }
    } else {
        d_ids.resize(static_cast<int64_t>(_admin_districts.size()));
        d_centers.resize(static_cast<int64_t>(_admin_districts.size()));
        d_slots.resize(static_cast<int64_t>(_admin_districts.size()));
        for (int64_t i = 0; i < d_ids.size(); ++i) {
            const AdminDistrict &d = _admin_districts[static_cast<size_t>(i)];
            d_ids.set(i, d.district_id);
            d_centers.set(i, d.center_cell);
            d_slots.set(i, d.country_slot);
        }
    }

    out["ok"] = true;
    out["cell_district_id"] = cell_district_arr;
    out["district_ids"] = d_ids;
    out["district_center_cells"] = d_centers;
    out["district_country_slots"] = d_slots;
    out["district_topology_hash"] = static_cast<int64_t>(
        worker ? worker->district_topology_hash : _district_topology_hash);
    return out;
}

}  // namespace pk
