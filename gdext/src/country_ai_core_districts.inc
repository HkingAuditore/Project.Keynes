        // Deterministic AI administrative district placement: when free district
        // slots exist and uncovered territory reaches threshold, pick the highest
        // local-population uncovered cell deterministically.
        if (!first && (day % std::max<int64_t>(1, catalog.strategy_days) == 0)) {
            int32_t limit = 1;
            if (obs.slot >= 0 &&
                obs.slot < static_cast<int32_t>(state.country_district_limits.size()) &&
                state.country_district_limits[static_cast<size_t>(obs.slot)] > 0) {
                limit = state.country_district_limits[static_cast<size_t>(obs.slot)];
            }
            int32_t current_districts = 0;
            for (const auto &d : state.admin_districts) {
                if (d.country_slot == obs.slot) ++current_districts;
            }
            if (current_districts < limit &&
                static_cast<size_t>(obs.slot + 1) < state.territory_offsets.size()) {
                const int32_t begin = state.territory_offsets[static_cast<size_t>(obs.slot)];
                const int32_t end = state.territory_offsets[static_cast<size_t>(obs.slot + 1)];
                int32_t uncovered_count = 0;
                int32_t best_cell = -1;
                int64_t best_score = -1;
                static const std::vector<int64_t> empty;
                const auto &cell_pop = input.economy ? input.economy->cell_population : empty;
                const auto facts_at = [&](size_t c) -> uint8_t {
                    return input.economy && c < input.economy->district_facts.size()
                        ? input.economy->district_facts[c] : 0;
                };
                for (int32_t ei = begin; ei < end && ei < static_cast<int32_t>(state.territory_cells.size()); ++ei) {
                    const int32_t c = state.territory_cells[static_cast<size_t>(ei)];
                    if (c < 0 || c >= static_cast<int32_t>(state.cell_count)) continue;
                    if (c < static_cast<int32_t>(state.cell_district_id.size()) &&
                        state.cell_district_id[static_cast<size_t>(c)] > 0) {
                        continue;
                    }
                    ++uncovered_count;
                    int64_t score = (c < static_cast<int32_t>(cell_pop.size()))
                        ? cell_pop[static_cast<size_t>(c)] * 2 : 0;
                    const auto facts = facts_at(c);
                    // One uncovered tile carries 100 points in the existing heuristic.
                    if ((facts & CountryAiEconomyDigest::FAMILY_ROOM) && (facts & CountryAiEconomyDigest::MILESTONE)) score += 100;
                    if (input.neighbors != nullptr &&
                        static_cast<size_t>(c) * 6u + 5u < input.neighbors->size()) {
                        for (int32_t dir = 0; dir < 6; ++dir) {
                            const int32_t nb = (*input.neighbors)[static_cast<size_t>(c) * 6u + static_cast<size_t>(dir)];
                            if (nb < 0 || nb >= static_cast<int32_t>(state.cell_count)) continue;
                            if (state.cell_country_slot[static_cast<size_t>(nb)] != obs.slot) continue;
                            if (nb < static_cast<int32_t>(state.cell_district_id.size()) &&
                                state.cell_district_id[static_cast<size_t>(nb)] > 0) {
                                continue;
                            }
                            const auto nearby = facts_at(nb);
                            if ((facts & CountryAiEconomyDigest::REGIONAL) && (nearby & CountryAiEconomyDigest::REGIONAL)) score += 100;
                            if ((facts & CountryAiEconomyDigest::SECTORS) && (nearby & CountryAiEconomyDigest::SECTORS & ~facts)) score += 50;
                            score += 100 + ((nb < static_cast<int32_t>(cell_pop.size()))
                                ? cell_pop[static_cast<size_t>(nb)] : 0);
                        }
                    }
                    if (best_cell < 0 || score > best_score ||
                        (score == best_score && c < best_cell)) {
                        best_cell = c;
                        best_score = score;
                    }
                }
                if (uncovered_count >= 3 && best_cell >= 0) {
                    CountryAiCommand &cmd = push_command(
                        ctx,
                        static_cast<uint16_t>(CountryApi::COMMAND_ADD_ADMIN_DISTRICT),
                        COUNTRY_AI_MODULE_STRATEGY);
                    cmd.cell = best_cell;
                    auto &dec = push_decision(
                        ctx, COUNTRY_AI_MODULE_STRATEGY,
                        COUNTRY_AI_OUTCOME_EMITTED,
                        best_cell, "admin_district_expand");
                    dec.score_q16 = static_cast<int32_t>(std::min<int64_t>(best_score, INT32_MAX));
                }
            }
        }
