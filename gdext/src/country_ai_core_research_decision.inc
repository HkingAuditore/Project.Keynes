// Alternative only. Keep every head and the procurement share, transferring
// at most a quarter of each eligible donor's weight to the closest finish.
void propose_research_weights(ThinkContext &ctx,const TechView &view) {
    const auto &s=*ctx.input.state;
    const auto &pod=*ctx.input.catalog;
    const size_t slot=ctx.obs.slot;
    const size_t base=slot*COUNTRY_AI_DOMAIN_COUNT;
    std::array<int32_t,COUNTRY_AI_DOMAIN_COUNT> weights{};
    std::array<bool,COUNTRY_AI_DOMAIN_COUNT> eligible{};
    int best=-1;
    int64_t best_cost=0;
    int total=0;
    for (int d=0;d<int(COUNTRY_AI_DOMAIN_COUNT);++d) {
        const auto lane=base+d;
        weights[d]=s.research_weights_bp[lane];
        if (weights[d]<0 || weights[d]>10000) return;
        total+=weights[d];
        if (!s.research_queue_lengths[lane] || !weights[d]) continue;
        const auto head=s.research_queues[lane*COUNTRY_AI_QUEUE_SLOTS];
        if (!view.eligible(head) || pod.technology_domains[head]!=d || ctx.input.tech->is_milestone[head]) continue;
        const auto index=slot*pod.technology_count+head;
        const auto cost=pod.technology_costs[head];
        if (index>=s.research_progress.size() || cost<=0) continue;
        const auto progress=s.research_progress[index];
        if (progress<0 || progress>=cost) continue;
        eligible[d]=true;
        const auto remaining=clamp64(cost-progress,0,CASH_EMA_LIMIT)*10000 /
            std::max(1,ctx.personality.domain_affinity_bp[d]);
        if (best<0 || remaining<best_cost) { best=d; best_cost=remaining; }
    }
    if (total!=10000 || best<0) return;
    int moved=0;
    for (int d=0;d<int(COUNTRY_AI_DOMAIN_COUNT);++d) {
        if (!eligible[d] || d==best) continue;
        const int take=weights[d]/4;
        weights[d]-=take; moved+=take;
    }
    if (!moved || 2*moved<ctx.catalog.research_weight_threshold_bp) return;
    weights[best]+=moved;
    push_command(ctx,5,COUNTRY_AI_MODULE_RESEARCH).weights_bp=weights;
    auto &decision=push_decision(ctx,COUNTRY_AI_MODULE_RESEARCH,COUNTRY_AI_OUTCOME_EMITTED,
                                 -1,"focus_domain_weights");
    decision.value=best;
    decision.amount=moved;
}

void think_research(ThinkContext &ctx, TechView &view) {
    const CountryAiCatalog &catalog = ctx.catalog;
    const RuntimeCountryPodCatalog &pod = *ctx.input.catalog;
    const RuntimeCountryPodSnapshot &state = *ctx.input.state;
    const CountryAiTechIndex &index = *ctx.input.tech;
    const CountryAiAgendaDef &agenda = catalog.agendas[ctx.mem.agenda];
    ctx.mem.last_research_day = ctx.input.day;
    if (!pod.research_conditions_complete) {
        push_decision(ctx, COUNTRY_AI_MODULE_RESEARCH, COUNTRY_AI_OUTCOME_SKIPPED, -1,
                      "research_conditions_missing");
        return;
    }
    if (ctx.action.research==4) {
        propose_research_weights(ctx,view);
        return;
    }
    const auto affinity = [&](int32_t tech) {
        const int32_t domain = pod.technology_domains[static_cast<size_t>(tech)];
        const int32_t bp = domain >= 0 && domain < static_cast<int32_t>(COUNTRY_AI_DOMAIN_COUNT)
            ? ctx.personality.domain_affinity_bp[static_cast<size_t>(domain)] : 10000;
        return std::max(1, bp);
    };
    struct Want { int32_t tech; int32_t priority; int64_t effective; };
    std::vector<Want> wants;
    const auto want = [&](int32_t tech, int32_t priority, int64_t effective) {
        for (Want &w : wants) {
            if (w.tech != tech) continue;
            if (std::tie(priority, effective) < std::tie(w.priority, w.effective)) {
                w.priority = priority;
                w.effective = effective;
            }
            return;
        }
        wants.push_back({tech, priority, effective});
    };
    const int32_t goal = ctx.milestones.goal;
    std::array<int32_t, 3> top{{-1, -1, -1}};
    std::array<int32_t, 3> top_score{{0, 0, 0}};
    if (goal >= 0) {
        if (view.available(goal)) want(goal, 0, 0);
        struct Candidate { int32_t tech; int64_t effective; };
        std::vector<Candidate> candidates;
        const int32_t begin = pod.milestone_offsets[static_cast<size_t>(goal)];
        const int32_t end = pod.milestone_offsets[static_cast<size_t>(goal + 1)];
        for (int32_t edge = begin; edge < end; ++edge) {
            const int32_t tech = pod.milestone_candidates[static_cast<size_t>(edge)];
            if (tech < 0 || tech >= static_cast<int32_t>(pod.technology_count) || view.done(tech))
                continue;
            const int64_t remaining = view.remaining_closure_cost(index, tech);
            candidates.push_back({tech, remaining * 10000 / affinity(tech)});
        }
        std::sort(candidates.begin(), candidates.end(), [](const Candidate &l, const Candidate &r) {
            return std::tie(l.effective, l.tech) < std::tie(r.effective, r.tech);
        });
        const size_t take = std::min(candidates.size(), static_cast<size_t>(
            std::max(0, ctx.milestones.gap + (agenda.era_focus ? 1 : 0))));
        for (size_t i = 0; i < std::min<size_t>(3, candidates.size()); ++i) {
            top[i] = candidates[i].tech;
            top_score[i] = static_cast<int32_t>(clamp64(candidates[i].effective, 0,
                std::numeric_limits<int32_t>::max()));
        }
        std::vector<uint64_t> visited(index.words, 0);
        std::vector<int32_t> stack;
        int32_t visits = 0;
        for (size_t c = 0; c < take; ++c) {
            stack.clear();
            stack.push_back(candidates[c].tech);
            while (!stack.empty() && visits < catalog.research_frontier_visit_limit) {
                const int32_t node = stack.back();
                stack.pop_back();
                if (TechView::test(visited, 0, node)) continue;
                visited[static_cast<size_t>(node / 64)] |= uint64_t{1} << (node % 64);
                ++visits;
                if (view.done(node) || view.pending(node) || view.is_queued(node)) continue;
                if (view.available(node)) {
                    want(node, agenda.era_focus ? 1 : 2, candidates[c].effective);
                    continue;
                }
                const int32_t entry = static_cast<size_t>(node) < pod.entry_milestone_indices.size()
                    ? pod.entry_milestone_indices[static_cast<size_t>(node)] : -1;
                if (entry >= 0 && !view.done(entry)) stack.push_back(entry);
                const int32_t pb = pod.prerequisite_offsets[static_cast<size_t>(node)];
                const int32_t pe = pod.prerequisite_offsets[static_cast<size_t>(node + 1)];
                for (int32_t e = pe - 1; e >= pb; --e) {
                    const int32_t prereq = pod.prerequisites[static_cast<size_t>(e)];
                    if (prereq >= 0 && prereq < static_cast<int32_t>(pod.technology_count) &&
                        !view.done(prereq))
                        stack.push_back(prereq);
                }
            }
        }
    }
    // Ensure AI countries unlock foundational military technologies (war bands / standing army)
    // once their prerequisites are met instead of staying militarily unarmed indefinitely.
    if (pod.technology_effect_key_hashes.size() == pod.technology_count) {
        static const uint64_t kWarBandsHash = runtime_text_hash("technology.tech.military.war_bands");
        static const uint64_t kStandingArmyHash = runtime_text_hash("technology.tech.military.standing_army");
        for (int32_t tech = 0; tech < static_cast<int32_t>(pod.technology_count); ++tech) {
            const uint64_t key_hash = pod.technology_effect_key_hashes[static_cast<size_t>(tech)];
            if (key_hash != kWarBandsHash && key_hash != kStandingArmyHash) continue;
            if (!view.available(tech)) continue;
            const int64_t effective = std::max<int64_t>(0, pod.technology_costs[static_cast<size_t>(tech)]) *
                10000 / affinity(tech);
            want(tech, 1, effective);
        }
    }
    if (wants.empty()) {
        for (int32_t tech = 0; tech < static_cast<int32_t>(pod.technology_count); ++tech) {
            if (index.is_milestone[static_cast<size_t>(tech)] != 0 && tech != goal) continue;
            if (!view.available(tech)) continue;
            // Empty at entry, unique IDs in ascending order. Searching the
            // growing list for duplicates here made the fallback quadratic.
            wants.push_back({tech, 3, std::max<int64_t>(0, pod.technology_costs[static_cast<size_t>(tech)]) *
                              10000 / affinity(tech)});
        }
    }
    // Explicit alternatives should change what receives points, not merely
    // append different work behind the same active head. RULES is unchanged.
    // The fourth experiment keeps the original queue and changes only funding.
    const bool focus = ctx.action.research >= 0 && ctx.action.research < 3;
    const size_t country_base = static_cast<size_t>(ctx.obs.slot) * COUNTRY_AI_DOMAIN_COUNT;
    if (focus) {
        for (uint32_t d = 0; d < COUNTRY_AI_DOMAIN_COUNT; ++d) {
            const size_t lane = country_base + d;
            for (uint32_t i = 1; i < state.research_queue_lengths[lane]; ++i) {
                const int32_t tech = state.research_queues[lane * COUNTRY_AI_QUEUE_SLOTS + i];
                if (!view.eligible(tech) || pod.technology_domains[tech] != static_cast<int32_t>(d) ||
                    (index.is_milestone[tech] && tech != goal)) continue;
                const size_t at = static_cast<size_t>(ctx.obs.slot) * pod.technology_count + tech;
                const int64_t progress = at < state.research_progress.size() ? state.research_progress[at] : 0;
                const int64_t cost = std::max<int64_t>(0, pod.technology_costs[tech]);
                const int64_t remaining = cost - clamp64(progress, 0, cost);
                want(tech, tech == goal ? 0 : progress > 0 ? 2 : 3,
                     clamp64(remaining, 0, CASH_EMA_LIMIT) * 10000 / affinity(tech));
            }
        }
    }
    std::sort(wants.begin(), wants.end(), [](const Want &l, const Want &r) {
        return std::tie(l.priority, l.effective, l.tech) < std::tie(r.priority, r.effective, r.tech);
    });
    std::array<int32_t, COUNTRY_AI_DOMAIN_COUNT> lengths{};
    for (uint32_t d = 0; d < COUNTRY_AI_DOMAIN_COUNT; ++d)
        lengths[d] = state.research_queue_lengths[country_base + d];
    int32_t enqueued = 0, rank = 0;
    for (const Want &w : wants) {
        if (enqueued >= catalog.research_max_enqueue_per_eval) break;
        const int32_t domain = pod.technology_domains[static_cast<size_t>(w.tech)];
        if (domain < 0 || domain >= static_cast<int32_t>(COUNTRY_AI_DOMAIN_COUNT)) continue;
        const bool move = focus && view.is_queued(w.tech);
        if (!move && lengths[domain] >= static_cast<int32_t>(COUNTRY_AI_QUEUE_SLOTS)) continue;
        if (focus && lengths[domain] > 0) {
            const auto head = state.research_queues[(country_base + domain) * COUNTRY_AI_QUEUE_SLOTS];
            if (head < 0 || static_cast<size_t>(head) >= index.is_milestone.size() ||
                index.is_milestone[head]) continue;
            // An eligible starter head (nominal cost zero) can finish as soon
            // as the first points arrive. Don't bury it under a long project.
            // Only the speculative front insert/MOVE path is filtered here.
            if (pod.technology_costs[head]==0 && view.eligible(head)) continue;
        }
        if (focus && rank++ != ctx.action.research) continue;
        CountryAiCommand &command = push_command(ctx, move ? 8 : 6, COUNTRY_AI_MODULE_RESEARCH);
        command.aux = w.tech;
        command.domain = domain;
        command.position = (w.priority == 0 || (focus && lengths[domain] > 0)) ? 0 : -1;
        if (!move) ++lengths[domain];
        view.mark_queued(w.tech);
        ++enqueued;
        CountryAiDecision &decision = push_decision(ctx, COUNTRY_AI_MODULE_RESEARCH,
            COUNTRY_AI_OUTCOME_EMITTED, w.tech,
            move ? "prioritize_queued" : w.priority == 0 ? "enqueue_milestone" :
            (w.priority <= 2 ? "enqueue_goal_path" : "enqueue_fallback"));
        decision.value = goal;
        decision.amount = w.effective;
        decision.alt_subject = top;
        decision.alt_score_q16 = top_score;
        if (focus) break;
    }
    // Weights follow the queued cost per domain so no domain starves while
    // another domain idles.
    std::array<int64_t, COUNTRY_AI_DOMAIN_COUNT> demand{};
    int32_t queued_total = 0;
    for (int32_t tech = 0; tech < static_cast<int32_t>(pod.technology_count); ++tech) {
        if (!view.is_queued(tech)) continue;
        const int32_t domain = pod.technology_domains[static_cast<size_t>(tech)];
        if (domain < 0 || domain >= static_cast<int32_t>(COUNTRY_AI_DOMAIN_COUNT)) continue;
        demand[static_cast<size_t>(domain)] += std::max<int64_t>(1,
            pod.technology_costs[static_cast<size_t>(tech)]);
        ++queued_total;
    }
    ctx.obs.queued_techs = queued_total;
    std::array<int32_t, COUNTRY_AI_DOMAIN_COUNT> weights{};
    if (country_ai_normalize_weights(demand, weights)) {
        int32_t diff = 0;
        for (uint32_t d = 0; d < COUNTRY_AI_DOMAIN_COUNT; ++d)
            diff += std::abs(weights[d] - state.research_weights_bp[country_base + d]);
        if (diff >= catalog.research_weight_threshold_bp) {
            CountryAiCommand &command = push_command(ctx, 5, COUNTRY_AI_MODULE_RESEARCH);
            command.weights_bp = weights;
            CountryAiDecision &decision = push_decision(ctx, COUNTRY_AI_MODULE_RESEARCH,
                COUNTRY_AI_OUTCOME_EMITTED, -1, "set_weights");
            decision.value = diff;
            for (uint32_t i = 0; i < 3; ++i) {
                decision.alt_subject[i] = static_cast<int32_t>(i);
                decision.alt_score_q16[i] = weights[i];
            }
            decision.amount = weights[3];
        }
    }
    // Daily budget: a fixed share of discretionary cash spread over a horizon,
    // planned whether or not anything is queued yet (the queue above fills
    // from the same evaluation). Economy procurement turns the share of cash
    // into the epoch's research reservation, so the AI never writes an
    // absolute daily amount.
    const int64_t cash = ctx.obs.cash;
    const int64_t burn = std::max<int64_t>(0, -ctx.mem.cash_delta_ema);
    const int64_t floor = catalog.reserve_floor_cash +
        clamp64(burn, 0, CASH_EMA_LIMIT) * catalog.reserve_target_days / 4;
    const int64_t discretionary = std::max<int64_t>(0, cash - floor);
    int64_t share = agenda.research_share_bp;
    share = share * (5000 + ctx.personality.risk_bp) / 10000;
    int64_t target = clamp64(discretionary, 0, CASH_EMA_LIMIT * 100) / 10000 * share /
        std::max(1, catalog.research_budget_horizon_days);
    const CountryAiEconomyRow *row = ctx.obs.economy;
    if (row == nullptr || row->essentials_q16 < catalog.research_essentials_floor_q16 ||
        row->hungry_share_q16 >= catalog.research_hungry_share_max_q16) {
        target = 0;
    } else {
        const int64_t fiscal =
            clamp64(row->tax_paid, 0, CASH_EMA_LIMIT) / 10000 * catalog.research_tax_share_bp +
            clamp64(row->population, 0, CASH_EMA_LIMIT) * catalog.research_per_capita_budget;
        target = std::min(target, fiscal);
        const int64_t full = catalog.research_load_full_q16;
        const int64_t zero = catalog.research_load_zero_q16;
        const int64_t load = row->carrying_load_q16;
        if (load >= zero) target = 0;
        else if (load > full)
            target = clamp64(target, 0, CASH_EMA_LIMIT) * (zero - load) / (zero - full);
    }
    // The food and load gates only lower the share to its floor: a starter
    // colony sits above the load cut-off for months and would otherwise never
    // research at all.
    const int64_t cash_unit = std::max<int64_t>(1, cash / 10000);
    int32_t share_bp = static_cast<int32_t>(clamp64(
        (clamp64(target, 0, CASH_EMA_LIMIT * 100) + cash_unit - 1) / cash_unit,
        std::max(0, catalog.research_min_share_bp),
        std::max(catalog.research_min_share_bp, catalog.research_max_share_bp)));
    if (ctx.action.research >= 0) {
        // Never raise the rule-derived fiscal/food/load ceiling.
        if (ctx.action.research == 3) share_bp = std::max(0, catalog.research_min_share_bp);
    }
    const int32_t previous = ctx.mem.research_share_bp;
    const int64_t delta = std::abs(static_cast<int64_t>(share_bp) - previous);
    if (previous < 0 || (share_bp != previous &&
            (previous == 0 || share_bp == 0 ||
             delta * 10000 >= static_cast<int64_t>(catalog.research_budget_change_bp) *
                                  std::max<int64_t>(1, previous)))) {
        CountryAiProcurementIntent intent;
        intent.day = ctx.input.day;
        intent.country_handle = ctx.obs.handle;
        intent.research_share_bp = share_bp;
        intent.sequence = (static_cast<uint64_t>(ctx.input.day) << 12) |
                          static_cast<uint64_t>(ctx.obs.slot & 0xfff);
        ctx.out.procurement.push_back(intent);
        ctx.mem.research_share_bp = share_bp;
        CountryAiDecision &decision = push_decision(ctx, COUNTRY_AI_MODULE_RESEARCH,
            COUNTRY_AI_OUTCOME_EMITTED, -1, "set_research_share");
        decision.amount = target;
        decision.value = share_bp;
    }
    const uint8_t auto_purchase = state.research_auto_purchase[static_cast<size_t>(ctx.obs.slot)];
    if (auto_purchase == 0 && share_bp > 0) {
        CountryAiCommand &command = push_command(ctx, 9, COUNTRY_AI_MODULE_RESEARCH);
        command.aux = 1;
        CountryAiDecision &decision = push_decision(ctx, COUNTRY_AI_MODULE_RESEARCH,
            COUNTRY_AI_OUTCOME_EMITTED, -1, "enable_auto_purchase");
        decision.value = 1;
    }
}
