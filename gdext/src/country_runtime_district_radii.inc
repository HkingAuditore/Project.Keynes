void NativeCountryRuntime::reset_country_district_radius_bonus_freeze() {
    _country_district_radius_bonus_day =
        std::numeric_limits<int64_t>::min();
    _country_district_radius_bonuses.clear();
}

void NativeCountryRuntime::freeze_country_district_radius_bonuses(
        int64_t day) {
    if (_country_district_radius_bonus_day == day) return;
    const size_t country_count = _countries.active.size();
    _country_district_radius_bonuses.assign(country_count, 0.0);
    if (_modifier_runtime != nullptr) {
        for (int32_t slot = 0;
             slot < static_cast<int32_t>(country_count); ++slot) {
            if (_countries.active[static_cast<size_t>(slot)] == 0u) continue;
            _country_district_radius_bonuses[static_cast<size_t>(slot)] =
                modifier_api::country_admin_district_radius_bonus(
                    *_modifier_runtime, make_handle(slot));
        }
    }
    _country_district_radius_bonus_day = day;
}

double NativeCountryRuntime::country_district_radius_bonus_for_slot(
        int32_t slot) const {
    if (slot < 0 ||
        slot >= static_cast<int32_t>(_countries.active.size()) ||
        _countries.active[static_cast<size_t>(slot)] == 0u) {
        return 0.0;
    }
    const size_t index = static_cast<size_t>(slot);
    if (_country_district_radius_bonus_day !=
        std::numeric_limits<int64_t>::min()) {
        return index < _country_district_radius_bonuses.size()
            ? _country_district_radius_bonuses[index]
            : 0.0;
    }
    if (_modifier_runtime != nullptr) {
        return modifier_api::country_admin_district_radius_bonus(
            *_modifier_runtime, make_handle(slot));
    }
    return 0.0;
}

void NativeCountryRuntime::refresh_country_district_radii_effective() {
    const size_t country_count = _countries.active.size();
    _country_district_radii.resize(country_count, 0);
    bool changed = false;
    for (int32_t slot = 0;
         slot < static_cast<int32_t>(country_count); ++slot) {
        int32_t radius = kAdminDistrictDefaultRadiusCost;
        if (_countries.active[static_cast<size_t>(slot)] != 0u) {
            const int32_t era =
                std::max<int32_t>(0, visual_era_index_for_slot(slot));
            const double bonus =
                country_district_radius_bonus_for_slot(slot);
            radius = effective_district_radius(era, bonus);
        }
        const size_t index = static_cast<size_t>(slot);
        if (_country_district_radii[index] == radius) continue;
        _country_district_radii[index] = radius;
        changed = true;
    }
    if (changed) _state_hash_cache_valid = false;
}

int32_t NativeCountryRuntime::country_district_radius_cost(
        int32_t slot) const {
    if (slot < 0 || slot >= static_cast<int32_t>(_countries.active.size()) ||
        _countries.active[static_cast<size_t>(slot)] == 0u) {
        return kAdminDistrictDefaultRadiusCost;
    }
    const size_t index = static_cast<size_t>(slot);
    if (index < _country_district_radii.size() &&
        _country_district_radii[index] >= 10) {
        return std::clamp<int32_t>(_country_district_radii[index], 10, 1000);
    }
    const int32_t era = std::max<int32_t>(0, visual_era_index_for_slot(slot));
    const double bonus = country_district_radius_bonus_for_slot(slot);
    return effective_district_radius(era, bonus);
}

int32_t NativeCountryRuntime::country_district_member_retention_radius(
        int32_t slot) const {
    const int32_t effective = country_district_radius_cost(slot);
    if (slot < 0 ||
        slot >= static_cast<int32_t>(
            _country_processed_district_radii.size())) {
        return effective;
    }
    return district_member_retention_radius(
        effective,
        _country_processed_district_radii[static_cast<size_t>(slot)]);
}

int32_t NativeCountryRuntime::reconcile_country_district_radii() {
    if (!_bootstrapped || _countries.active.empty()) return 0;
    refresh_country_district_radii_effective();
    const size_t country_count = _countries.active.size();
    _country_district_radii.resize(country_count, 0);
    _country_processed_district_radii.resize(country_count, 0);

    bool processed_changed = false;
    int32_t changed_countries = 0;
    for (int32_t slot = 0;
         slot < static_cast<int32_t>(country_count); ++slot) {
        const size_t index = static_cast<size_t>(slot);
        const int32_t current =
            std::clamp<int32_t>(_country_district_radii[index], 10, 1000);
        const int32_t previous =
            _country_processed_district_radii[index];
        if (previous <= 0) {
            _country_processed_district_radii[index] = current;
            processed_changed = true;
            continue;
        }
        if (current == previous) continue;
        _country_processed_district_radii[index] = current;
        processed_changed = true;
        if (_countries.active[index] == 0u) continue;
        if (current > previous && !_admin_districts.empty()) {
            std::vector<AdminDistrictSpec> specs;
            for (const AdminDistrict &district : _admin_districts) {
                if (district.country_slot == slot) {
                    specs.push_back(
                        AdminDistrictSpec{district.district_id,
                                          district.center_cell});
                }
            }
            std::sort(specs.begin(), specs.end(),
                      [](const AdminDistrictSpec &lhs,
                         const AdminDistrictSpec &rhs) {
                          return lhs.district_id < rhs.district_id;
                      });
            claim_uncovered_cells_for_country(
                _district_topology, _cell_country_slot, slot,
                country_water_capability(slot), current, specs,
                _cell_district_override, _cell_admin_manual_release);
        }
        recompute_country_districts(slot);
        ++_countries.state_version[index];
        ++changed_countries;
    }
    if (processed_changed || changed_countries > 0) {
        _state_hash_cache_valid = false;
    }
    // A legacy baseline is a real state transition even when it changes no
    // district membership; its serialized radius and state hash still move.
    return processed_changed && changed_countries == 0 ? 1 : changed_countries;
}
