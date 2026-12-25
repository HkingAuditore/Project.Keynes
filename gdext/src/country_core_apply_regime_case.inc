    case 28: { // set political law in its owning slot; stable_id carries the catalog key
        if (!country_core_validate_target(state, command, slot, error)) return false;
        const std::string key = copy_fixed(command.stable_id);
        const auto found = std::find(catalog.political_regime_ids.begin(),
                                     catalog.political_regime_ids.end(), key);
        if (key.empty() || found == catalog.political_regime_ids.end()) {
            error = "political_regime_invalid";
            return false;
        }
        const int32_t regime = static_cast<int32_t>(
            found - catalog.political_regime_ids.begin());
        if (regime >= 0 &&
            static_cast<size_t>(regime) <
                catalog.political_regime_required_technology_ids.size()) {
            const int32_t req_tech =
                catalog.political_regime_required_technology_ids[static_cast<size_t>(regime)];
            if (req_tech >= 0) {
                const uint32_t tech_u = static_cast<uint32_t>(req_tech);
                const size_t word_idx = static_cast<size_t>(slot) *
                    state.technology_words + tech_u / 64u;
                const uint64_t mask = uint64_t{1} << (tech_u % 64u);
                if (tech_u >= state.technology_count ||
                    word_idx >= state.country_technologies.size() ||
                    (state.country_technologies[word_idx] & mask) == 0u) {
                    error = "political_regime_locked";
                    return false;
                }
            }
        }
        const size_t regime_slot_count = catalog.political_regime_slot_ids.size();
        if (regime_slot_count > 0 &&
            state.country_political_regime_slot_laws.size() ==
                static_cast<size_t>(state.country_count) * regime_slot_count) {
            const int32_t target_slot =
                static_cast<size_t>(regime) < catalog.political_regime_law_slot_indices.size()
                    ? catalog.political_regime_law_slot_indices[static_cast<size_t>(regime)] : 0;
            if (target_slot < 0 || static_cast<size_t>(target_slot) >= regime_slot_count) {
                error = "political_regime_invalid";
                return false;
            }
            const size_t base = static_cast<size_t>(slot) * regime_slot_count;
            if (static_cast<size_t>(regime + 1) < catalog.political_regime_incompatible_offsets.size()) {
                const int32_t begin = catalog.political_regime_incompatible_offsets[static_cast<size_t>(regime)];
                const int32_t end = catalog.political_regime_incompatible_offsets[static_cast<size_t>(regime + 1)];
                for (size_t s = 0; s < regime_slot_count; ++s) {
                    if (static_cast<int32_t>(s) == target_slot) continue;
                    const int32_t active_other = state.country_political_regime_slot_laws[base + s];
                    for (int32_t e = begin; e < end; ++e) {
                        if (catalog.political_regime_incompatible_ids[static_cast<size_t>(e)] == active_other) {
                            error = "political_regime_incompatible";
                            return false;
                        }
                    }
                }
            }
            state.country_political_regime_slot_laws[base + static_cast<size_t>(target_slot)] = regime;
            uint32_t combined_caps = 0u;
            for (size_t s = 0; s < regime_slot_count; ++s) {
                const int32_t law = state.country_political_regime_slot_laws[base + s];
                if (law >= 0 && static_cast<size_t>(law) < catalog.political_regime_capability_bits.size())
                    combined_caps |= catalog.political_regime_capability_bits[static_cast<size_t>(law)];
            }
            state.country_political_regime_ids[static_cast<size_t>(slot)] =
                state.country_political_regime_slot_laws[base];
            state.country_political_regime_capabilities[static_cast<size_t>(slot)] = combined_caps;
        } else {
            state.country_political_regime_ids[static_cast<size_t>(slot)] = regime;
            state.country_political_regime_capabilities[static_cast<size_t>(slot)] =
                regime >= 0 && static_cast<size_t>(regime) <
                    catalog.political_regime_capability_bits.size()
                    ? catalog.political_regime_capability_bits[static_cast<size_t>(regime)]
                    : 0u;
        }
        ++state.country_state_version[static_cast<size_t>(slot)];
        plan.header.dirty_families |= RUNTIME_DIRTY_COUNTRY_STATE;
        return true;
    }
