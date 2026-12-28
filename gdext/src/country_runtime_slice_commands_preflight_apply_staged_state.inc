    const int32_t live_country_count =
        static_cast<int32_t>(_countries.active.size());
    const auto live_country_active = [&](int32_t slot) -> bool {
        return slot >= 0 && slot < live_country_count &&
               _countries.active[static_cast<size_t>(slot)] != 0;
    };
    const auto staged_country_alive = [&](int32_t slot) -> bool {
        return slot >= 0 &&
               slot < static_cast<int32_t>(batch.countries.active.size()) &&
               batch.countries.active[static_cast<size_t>(slot)] != 0;
    };
    const auto staged_technology_ready = [&](int32_t slot) -> bool {
        if (!staged_country_alive(slot) || _technology_words <= 0) return false;
        const size_t required =
            static_cast<size_t>(slot + 1) *
            static_cast<size_t>(_technology_words);
        return required <= batch.technologies.size();
    };
    const auto staged_has_technology =
        [&](int32_t slot, int32_t technology_id) -> bool {
            if (technology_id < 0 ||
                technology_id >= static_cast<int32_t>(_technology_ids.size()) ||
                !staged_technology_ready(slot)) {
                return false;
            }
            const size_t word =
                static_cast<size_t>(slot) *
                    static_cast<size_t>(_technology_words) +
                static_cast<size_t>(technology_id / 64);
            return word < batch.technologies.size() &&
                   (batch.technologies[word] &
                    (uint64_t{1} << (technology_id % 64))) != 0ULL;
        };
    const auto staged_country_era_index = [&](int32_t slot) -> int32_t {
        if (!staged_technology_ready(slot)) {
            if (!live_country_active(slot)) return 0;
            return std::max<int32_t>(
                0, visual_era_index_for_slot(slot));
        }
        int32_t era = 0;
        for (int32_t i = 0;
             i < static_cast<int32_t>(
                     _technology_era_milestone_indices.size());
             ++i) {
            const int32_t technology =
                _technology_era_milestone_indices[static_cast<size_t>(i)];
            if (staged_has_technology(slot, technology)) era = i;
        }
        return era;
    };
    const auto staged_country_water_capability =
        [&](int32_t slot) -> uint8_t {
            if (!staged_technology_ready(slot)) {
                return live_country_active(slot)
                    ? country_water_capability(slot)
                    : ADMIN_WATER_NONE;
            }
            uint8_t capability = ADMIN_WATER_NONE;
            if (staged_has_technology(slot, _water_tech_river))
                capability |= ADMIN_WATER_RIVER_INLAND;
            if (staged_has_technology(slot, _water_tech_shallow))
                capability |= ADMIN_WATER_COASTAL;
            if (staged_has_technology(slot, _water_tech_far))
                capability |= ADMIN_WATER_FAR_SEA;
            if (staged_has_technology(slot, _water_tech_deep))
                capability |= ADMIN_WATER_DEEP_SEA;
            return capability;
        };
    const auto staged_country_district_limit = [&](int32_t slot) -> int32_t {
        if (!staged_country_alive(slot)) return 1;
        int32_t era_limit = 1;
        int32_t era_radius = kAdminDistrictDefaultRadiusCost;
        admin_district_era_baseline(
            staged_country_era_index(slot), era_limit, era_radius);
        const int32_t baseline = std::clamp<int32_t>(era_limit, 1, 32);
        if (!live_country_active(slot)) return baseline;
        // The worker refreshes a country's bonus-inclusive limit before the
        // command loop, then takes max(era baseline, stored limit) per command.
        return std::clamp<int32_t>(
            std::max(baseline, country_district_limit(slot)), 1, 32);
    };
    const auto staged_country_district_radius = [&](int32_t slot) -> int32_t {
        if (!staged_country_alive(slot)) {
            return kAdminDistrictDefaultRadiusCost;
        }
        int32_t era_limit = 1;
        int32_t era_radius = kAdminDistrictDefaultRadiusCost;
        admin_district_era_baseline(
            staged_country_era_index(slot), era_limit, era_radius);
        const double raw_bonus = live_country_active(slot)
            ? country_district_radius_bonus_for_slot(slot)
            : 0.0;
        const double bonus = std::isfinite(raw_bonus) ? raw_bonus : 0.0;
        return std::clamp<int32_t>(
            era_radius + static_cast<int32_t>(std::llround(bonus)), 10, 1000);
    };
    const auto staged_country_member_retention_radius =
        [&](int32_t slot) -> int32_t {
            const int32_t effective =
                staged_country_district_radius(slot);
            if (!live_country_active(slot) || slot < 0 ||
                slot >= static_cast<int32_t>(
                    _country_processed_district_radii.size())) {
                return effective;
            }
            const int32_t processed = _country_processed_district_radii[
                static_cast<size_t>(slot)];
            if (processed < 10) return effective;
            return std::max<int32_t>(
                effective, std::clamp<int32_t>(processed, 10, 1000));
        };
