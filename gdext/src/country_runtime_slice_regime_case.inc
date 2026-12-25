        } else if (command.opcode == COMMAND_SET_POLITICAL_REGIME) {
            int32_t slot = -1;
            if (!staged_handle(command.target_handle, slot)) {
                error = "country_handle_invalid"; break;
            }
            const auto found = _political_regime_index.find(command.stable_id);
            if (found == _political_regime_index.end()) {
                error = "political_regime_invalid"; break;
            }
            const int32_t regime = found->second;
            if (regime >= 0 &&
                static_cast<size_t>(regime) <
                    _political_regime_required_technology_ids.size()) {
                const int32_t req_tech =
                    _political_regime_required_technology_ids[static_cast<size_t>(regime)];
                if (req_tech >= 0) {
                    const auto &tech_words = batch.stage_technologies
                        ? batch.technologies : _country_technologies;
                    const size_t word_idx = static_cast<size_t>(slot) *
                        _technology_words + static_cast<size_t>(req_tech / 64);
                    const uint64_t bit = uint64_t{1} << static_cast<uint32_t>(req_tech % 64);
                    if (word_idx >= tech_words.size() ||
                        (tech_words[word_idx] & bit) == 0u) {
                        error = "political_regime_locked";
                        break;
                    }
                }
            }
            const size_t regime_slot_count = _political_regime_slot_ids.size();
            if (regime_slot_count > 0 &&
                batch.countries.political_regime_slot_laws.size() ==
                    batch.countries.active.size() * regime_slot_count) {
                const int32_t target_slot =
                    static_cast<size_t>(regime) < _political_regime_law_slot_indices.size()
                        ? _political_regime_law_slot_indices[static_cast<size_t>(regime)] : 0;
                if (target_slot < 0 || static_cast<size_t>(target_slot) >= regime_slot_count) {
                    error = "political_regime_invalid"; break;
                }
                const size_t base = static_cast<size_t>(slot) * regime_slot_count;
                bool conflict = false;
                if (static_cast<size_t>(regime + 1) < _political_regime_incompatible_offsets.size()) {
                    const int32_t begin = _political_regime_incompatible_offsets[static_cast<size_t>(regime)];
                    const int32_t end = _political_regime_incompatible_offsets[static_cast<size_t>(regime + 1)];
                    for (size_t s = 0; s < regime_slot_count && !conflict; ++s) {
                        if (static_cast<int32_t>(s) == target_slot) continue;
                        const int32_t active_other = batch.countries.political_regime_slot_laws[base + s];
                        for (int32_t e = begin; e < end; ++e) {
                            if (_political_regime_incompatible_ids[static_cast<size_t>(e)] == active_other) {
                                conflict = true;
                                break;
                            }
                        }
                    }
                }
                if (conflict) {
                    error = "political_regime_incompatible"; break;
                }
                batch.countries.political_regime_slot_laws[base + static_cast<size_t>(target_slot)] = regime;
                uint32_t combined_caps = 0u;
                for (size_t s = 0; s < regime_slot_count; ++s) {
                    const int32_t law = batch.countries.political_regime_slot_laws[base + s];
                    if (law >= 0 && static_cast<size_t>(law) < _political_regime_capability_bits.size())
                        combined_caps |= _political_regime_capability_bits[static_cast<size_t>(law)];
                }
                batch.countries.political_regime_id[static_cast<size_t>(slot)] =
                    batch.countries.political_regime_slot_laws[base];
                batch.countries.political_regime_capability_bits[static_cast<size_t>(slot)] = combined_caps;
            } else {
                batch.countries.political_regime_id[static_cast<size_t>(slot)] = regime;
                batch.countries.political_regime_capability_bits[static_cast<size_t>(slot)] =
                    regime >= 0 && static_cast<size_t>(regime) <
                        _political_regime_capability_bits.size()
                        ? _political_regime_capability_bits[static_cast<size_t>(regime)] : 0u;
            }
            ++batch.countries.state_version[static_cast<size_t>(slot)];
            mark_country(slot);
            event_country_handle = command.target_handle;
            event_new_country_slot = slot;
