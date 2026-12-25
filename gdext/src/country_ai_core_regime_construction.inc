// Included inside anonymous namespace in country_ai_core.cpp.
// Political regime advancement and treasury-sponsored civil construction
// decisions for regimes that grant CAP_TREASURY_CONSTRUCTION (e.g. early_clan).

int32_t political_law_rank(int32_t law_idx, const RuntimeCountryPodCatalog &pod) {
    const int32_t req_tech =
        law_idx >= 0 && static_cast<size_t>(law_idx) < pod.political_regime_required_technology_ids.size()
            ? pod.political_regime_required_technology_ids[static_cast<size_t>(law_idx)] : -1;
    return req_tech >= 0 ? 1 : 0;
}

void think_political_regime(ThinkContext &ctx, const TechView &view) {
    const RuntimeCountryPodSnapshot &state = *ctx.input.state;
    const RuntimeCountryPodCatalog &pod = *ctx.input.catalog;
    const size_t regime_count = pod.political_regime_ids.size();
    if (regime_count < 2u || ctx.obs.slot < 0) return;
    const size_t slot_count = pod.political_regime_slot_ids.size();
    const bool multi_slot = slot_count > 0 &&
        state.country_political_regime_slot_laws.size() ==
            static_cast<size_t>(state.country_count) * slot_count &&
        pod.political_regime_law_slot_indices.size() == regime_count;
    const auto req_tech_of = [&](size_t idx) -> int32_t {
        return idx < pod.political_regime_required_technology_ids.size()
            ? pod.political_regime_required_technology_ids[idx] : -1;
    };
    const auto is_incompatible_with_active = [&](size_t law_idx, int32_t target_slot, size_t base) -> bool {
        if (law_idx + 1u >= pod.political_regime_incompatible_offsets.size()) return false;
        const int32_t begin = pod.political_regime_incompatible_offsets[law_idx];
        const int32_t end = pod.political_regime_incompatible_offsets[law_idx + 1u];
        for (size_t s = 0; s < slot_count; ++s) {
            if (static_cast<int32_t>(s) == target_slot) continue;
            const int32_t active_other = state.country_political_regime_slot_laws[base + s];
            for (int32_t e = begin; e < end; ++e) {
                if (pod.political_regime_incompatible_ids[static_cast<size_t>(e)] == active_other)
                    return true;
            }
        }
        return false;
    };
    if (multi_slot) {
        const size_t base = static_cast<size_t>(ctx.obs.slot) * slot_count;
        for (size_t s = 0; s < slot_count; ++s) {
            const int32_t current_idx = state.country_political_regime_slot_laws[base + s];
            if (current_idx < 0 || static_cast<size_t>(current_idx) >= regime_count) continue;
            const int32_t current_rank = political_law_rank(current_idx, pod);
            int32_t best_idx = -1;
            int32_t best_rank = current_rank;
            for (size_t i = 0; i < regime_count; ++i) {
                if (static_cast<int32_t>(i) == current_idx) continue;
                if (pod.political_regime_law_slot_indices[i] != static_cast<int32_t>(s)) continue;
                if (pod.political_regime_ids[i].empty()) continue;
                const int32_t req_tech = req_tech_of(i);
                if (req_tech >= 0 && !view.done(req_tech)) continue;
                if (is_incompatible_with_active(i, static_cast<int32_t>(s), base)) continue;
                const int32_t rank = political_law_rank(static_cast<int32_t>(i), pod);
                if (rank > best_rank) {
                    best_rank = rank;
                    best_idx = static_cast<int32_t>(i);
                }
            }
            if (best_idx >= 0) {
                CountryAiCommand &cmd = push_command(
                    ctx, static_cast<uint16_t>(CountryApi::COMMAND_SET_POLITICAL_REGIME),
                    COUNTRY_AI_MODULE_STRATEGY);
                cmd.stable_id = pod.political_regime_ids[static_cast<size_t>(best_idx)];
                CountryAiDecision &dec = push_decision(
                    ctx, COUNTRY_AI_MODULE_STRATEGY, COUNTRY_AI_OUTCOME_EMITTED,
                    best_idx, "political_regime_advance");
                dec.value = current_idx;
                return;
            }
        }
        return;
    }
    if (static_cast<size_t>(ctx.obs.slot) >= state.country_political_regime_ids.size()) return;
    const int32_t current_idx = state.country_political_regime_ids[static_cast<size_t>(ctx.obs.slot)];
    if (current_idx < 0 || static_cast<size_t>(current_idx) >= regime_count) return;
    const int32_t current_rank = political_law_rank(current_idx, pod);
    int32_t best_idx = -1;
    int32_t best_rank = current_rank;
    for (size_t i = 0; i < regime_count; ++i) {
        if (static_cast<int32_t>(i) == current_idx || pod.political_regime_ids[i].empty()) continue;
        const int32_t req_tech = req_tech_of(i);
        if (req_tech >= 0 && !view.done(req_tech)) continue;
        const int32_t rank = political_law_rank(static_cast<int32_t>(i), pod);
        if (rank > best_rank) {
            best_rank = rank;
            best_idx = static_cast<int32_t>(i);
        }
    }
    if (best_idx < 0) return;
    CountryAiCommand &cmd = push_command(
        ctx, static_cast<uint16_t>(CountryApi::COMMAND_SET_POLITICAL_REGIME),
        COUNTRY_AI_MODULE_STRATEGY);
    cmd.stable_id = pod.political_regime_ids[static_cast<size_t>(best_idx)];
    CountryAiDecision &dec = push_decision(
        ctx, COUNTRY_AI_MODULE_STRATEGY, COUNTRY_AI_OUTCOME_EMITTED,
        best_idx, "political_regime_advance");
    dec.value = current_idx;
}

void think_treasury_construction(ThinkContext &ctx) {
    const CountryAiCatalog &catalog = ctx.catalog;
    const RuntimeCountryPodSnapshot &state = *ctx.input.state;
    const CountryAiEconomyDigest *digest = ctx.input.economy;
    const CountryAiEconomyRow *row = ctx.obs.economy;
    if (digest == nullptr || row == nullptr ||
        catalog.treasury_build_max_per_eval <= 0 ||
        catalog.treasury_build_budget_share_bp <= 0) {
        return;
    }
    if (ctx.obs.slot < 0 ||
        static_cast<size_t>(ctx.obs.slot) >= state.country_political_regime_capabilities.size()) {
        return;
    }
    const uint32_t caps = state.country_political_regime_capabilities[static_cast<size_t>(ctx.obs.slot)];
    if ((caps & CountryApi::CAP_TREASURY_CONSTRUCTION) == 0u) return;
    const int64_t period = std::max<int64_t>(1, catalog.treasury_build_days);
    if (((ctx.input.day + ctx.obs.slot) % period) != 0) return;
    const bool food_urgent =
        row->hungry_share_q16 >= catalog.subsidy_on_hungry_share_q16 ||
        ctx.obs.essentials_q16 < catalog.research_essentials_floor_q16;
    if (!food_urgent && ctx.obs.reserve_days < catalog.treasury_build_min_reserve_days) {
        push_decision(ctx, COUNTRY_AI_MODULE_CONSTRUCTION, COUNTRY_AI_OUTCOME_SKIPPED,
                      -1, "treasury_build_low_reserve");
        return;
    }
    const int64_t surplus = ctx.obs.cash - catalog.reserve_floor_cash;
    if (surplus <= 0) {
        push_decision(ctx, COUNTRY_AI_MODULE_CONSTRUCTION, COUNTRY_AI_OUTCOME_SKIPPED,
                      -1, "treasury_build_low_cash");
        return;
    }
    int64_t budget = surplus * catalog.treasury_build_budget_share_bp / 10000;
    if (food_urgent) {
        // Under hunger pressure, allow up to 75% of surplus cash for food projects.
        budget = std::max(budget, surplus * 7500 / 10000);
    }
    if (budget <= 0) return;

    const auto &cands = digest->treasury_build_candidates;
    auto it = std::lower_bound(cands.begin(), cands.end(), ctx.obs.handle,
        [](const CountryAiTreasuryBuildCandidate &c, uint64_t h) {
            return c.country_handle < h;
        });
    if (it == cands.end() || it->country_handle != ctx.obs.handle) return;
    auto end_it = it;
    while (end_it != cands.end() && end_it->country_handle == ctx.obs.handle) ++end_it;

    const bool prefer_food =
        food_urgent || row->hungry_share_q16 >= catalog.subsidy_off_hungry_share_q16;
    std::vector<int32_t> picked_cells;
    int32_t built = 0;
    for (; built < catalog.treasury_build_max_per_eval; ++built) {
        const CountryAiTreasuryBuildCandidate *best = nullptr;
        auto choose_pass = [&](bool food_only) {
            for (auto cur = it; cur != end_it; ++cur) {
                if (!cur->valid()) continue;
                if (food_only && cur->is_food == 0) continue;
                if (cur->cash_required > budget) continue;
                if (std::find(picked_cells.begin(), picked_cells.end(), cur->cell) !=
                    picked_cells.end()) continue;
                if (best == nullptr || cur->score > best->score ||
                    (cur->score == best->score && cur->cash_required < best->cash_required) ||
                    (cur->score == best->score && cur->cash_required == best->cash_required &&
                     std::tie(cur->cell, cur->type_id) < std::tie(best->cell, best->type_id))) {
                    best = &*cur;
                }
            }
        };
        if (prefer_food) choose_pass(true);
        if (best == nullptr) choose_pass(false);
        if (best == nullptr) break;

        budget -= best->cash_required;
        picked_cells.push_back(best->cell);
        CountryAiConstructionIntent intent;
        intent.day = ctx.input.day + 1;
        intent.country_handle = ctx.obs.handle;
        intent.cell = best->cell;
        intent.type_id = best->type_id;
        intent.count = 1;
        intent.sequence = (uint64_t{0x00414942u} << 32u) |
            ((static_cast<uint64_t>(ctx.input.day) & 0xffffu) << 16u) |
            ((static_cast<uint64_t>(ctx.obs.slot) & 0xfffu) << 4u) |
            (static_cast<uint64_t>(built) & 0xfu);
        ctx.out.construction.push_back(intent);
        CountryAiDecision &dec = push_decision(
            ctx, COUNTRY_AI_MODULE_CONSTRUCTION, COUNTRY_AI_OUTCOME_EMITTED,
            best->type_id, best->is_food ? "treasury_build_food" : "treasury_build_economy");
        dec.value = best->cell;
        dec.amount = best->cash_required;
        dec.score_q16 = static_cast<int32_t>(std::min<int64_t>(best->score, INT32_MAX));
    }
}
