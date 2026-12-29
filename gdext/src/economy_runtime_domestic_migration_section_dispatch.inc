        // Compute distance vector from `src_node` to every node in `nodes`.
        // District-to-district uses the O(1) cached matrix; BFS runs only when scatter nodes exist.
        std::vector<int32_t> node_dists(nodes.size(), kFarHopDist);
        auto compute_node_dists = [&](size_t src_ni) {
            std::fill(node_dists.begin(), node_dists.end(), kFarHopDist);
            node_dists[src_ni] = 0;
            const MigrationNode &src = nodes[src_ni];
            if (src.district_idx >= 0 && district_count > 0) {
                const size_t row = static_cast<size_t>(src.district_idx) *
                                   static_cast<size_t>(district_count);
                for (size_t di = 0; di < nodes.size(); ++di) {
                    if (di == src_ni) continue;
                    const int32_t od = nodes[di].district_idx;
                    if (od >= 0 && od < district_count) {
                        node_dists[di] = _migration_distance_cache.dist_cost[
                            row + static_cast<size_t>(od)];
                    }
                }
                if (!any_scatter_nodes) return;
            }
            if (!has_neighbors || src.anchor_cell < 0 || src.anchor_cell >= cell_count) {
                return;
            }
            std::fill(bfs_dist.begin(), bfs_dist.end(), kFarHopDist);
            bfs_queue.clear();
            bfs_dist[static_cast<size_t>(src.anchor_cell)] = 0;
            bfs_queue.push_back(src.anchor_cell);
            size_t head = 0;
            while (head < bfs_queue.size()) {
                const int32_t cur = bfs_queue[head++];
                const int32_t cur_d = bfs_dist[static_cast<size_t>(cur)];
                if (cur_d >= kMaxHopDist) continue;
                const size_t base = static_cast<size_t>(cur) * 6u;
                for (size_t e = 0; e < 6u; ++e) {
                    const int32_t nb = _trade_topology.neighbors[base + e];
                    if (nb < 0 || nb >= cell_count) continue;
                    if (_epoch_cell_country[static_cast<size_t>(nb)] != country) continue;
                    if (bfs_dist[static_cast<size_t>(nb)] <= cur_d + 1) continue;
                    bfs_dist[static_cast<size_t>(nb)] = cur_d + 1;
                    bfs_queue.push_back(nb);
                }
            }
            for (size_t di = 0; di < nodes.size(); ++di) {
                if (di == src_ni) continue;
                if (src.district_idx >= 0 && nodes[di].district_idx >= 0) continue;
                const int32_t ac = nodes[di].anchor_cell;
                if (ac >= 0 && ac < cell_count) {
                    node_dists[di] = bfs_dist[static_cast<size_t>(ac)];
                }
            }
        };

        auto move_unemployed_cell_to_cell = [&](CellStats &src_c, CellStats &dst_c,
                                                int64_t want) -> bool {
            int64_t remaining = want;
            for (size_t i = 0; i < src_c.unemployed_handles.size() && remaining > 0; ++i) {
                int32_t slot = -1;
                if (!population_store().valid_handle(src_c.unemployed_handles[i], slot)) {
                    continue;
                }
                if (population_store().active[slot] == 0) continue;
                const int64_t avail = std::max<int64_t>(0, population_store().population[slot]);
                if (avail <= 0) continue;
                const int64_t take = std::min(avail, remaining);
                const int32_t sig = population_store().signature_id[slot];
                bool drained = false;
                if (!move_cohort_population(slot, dst_c.cell, sig, take, error, &drained)) {
                    return false;
                }
                remaining -= take;
                src_c.unemployed_pop = std::max<int64_t>(0, src_c.unemployed_pop - take);
                src_c.total_pop = std::max<int64_t>(0, src_c.total_pop - take);
                dst_c.unemployed_pop = saturating_add(dst_c.unemployed_pop, take, _saturation_count);
                dst_c.total_pop = saturating_add(dst_c.total_pop, take, _saturation_count);
                if (dst_c.carrying_k_eff > 0) {
                    dst_c.remaining_headroom = std::max<int64_t>(
                        0, dst_c.carrying_k_eff - dst_c.total_pop);
                }
                if (src_c.carrying_k_eff > 0) {
                    src_c.remaining_headroom = std::max<int64_t>(
                        0, src_c.carrying_k_eff - src_c.total_pop);
                }
            }
            return true;
        };

        auto pick_dest_cells = [&](MigrationNode &dst_node, int64_t send,
                                   bool for_vacancy,
                                   std::vector<WeightedTarget> &out_targets) {
            out_targets.clear();
            for (const size_t ci : dst_node.cell_locals) {
                const CellStats &cs = cells[ci];
                const int64_t cap = for_vacancy ? cs.effective_job_deficit() : cs.remaining_relief_cap;
                if (cap <= 0) continue;
                const int64_t w = for_vacancy
                    ? std::max<int64_t>(1, saturating_mul(cap, std::max<int64_t>(1, cs.utility / 100 + 1), _saturation_count))
                    : std::max<int64_t>(1, cap);
                out_targets.push_back({ci, w, cap, 0, cap, cs.cell, 0});
            }
            allocate_weighted_shares(send, out_targets, _saturation_count);
        };

        auto dispatch_unemployed_to_node = [&](MigrationNode &src_node,
                                               MigrationNode &dst_node,
                                               int64_t send,
                                               bool for_vacancy) -> bool {
            if (send <= 0) return true;
            std::vector<WeightedTarget> dst_picks;
            pick_dest_cells(dst_node, send, for_vacancy, dst_picks);
            std::vector<size_t> src_order = src_node.cell_locals;
            std::sort(src_order.begin(), src_order.end(), [&](size_t a, size_t b) {
                const int64_t ea = cells[a].unemployed_pop - cells[a].open_jobs;
                const int64_t eb = cells[b].unemployed_pop - cells[b].open_jobs;
                if (ea != eb) return ea > eb;
                return cells[a].cell < cells[b].cell;
            });
            size_t si_cur = 0;
            for (const WeightedTarget &dt : dst_picks) {
                int64_t need = dt.assigned;
                if (need <= 0) continue;
                CellStats &dst_c = cells[dt.index];
                while (need > 0 && si_cur < src_order.size()) {
                    CellStats &src_c = cells[src_order[si_cur]];
                    const int64_t excess = src_c.unemployed_pop - src_c.open_jobs;
                    if (excess <= 0 || src_c.cell == dst_c.cell) {
                        ++si_cur;
                        continue;
                    }
                    const int64_t take = std::min(need, excess);
                    const int64_t before_eff = dst_c.effective_job_deficit();
                    const int64_t before = src_c.unemployed_pop;
                    if (!move_unemployed_cell_to_cell(src_c, dst_c, take)) return false;
                    const int64_t moved = before - src_c.unemployed_pop;
                    if (moved <= 0) {
                        ++si_cur;
                        continue;
                    }
                    need -= moved;
                    if (for_vacancy) {
                        dst_c.remaining_job_deficit = std::max<int64_t>(
                            0, dst_c.remaining_job_deficit - moved);
                        const int64_t eff_drop = std::max<int64_t>(
                            0, before_eff - dst_c.effective_job_deficit());
                        dst_node.remaining_job_deficit = std::max<int64_t>(
                            0, dst_node.remaining_job_deficit - eff_drop);
                    } else {
                        dst_c.remaining_relief_cap = std::max<int64_t>(
                            0, dst_c.remaining_relief_cap - moved);
                        dst_node.remaining_relief_cap = std::max<int64_t>(
                            0, dst_node.remaining_relief_cap - moved);
                    }
                    src_node.unemployed_pop = std::max<int64_t>(0, src_node.unemployed_pop - moved);
                    src_node.total_pop = std::max<int64_t>(0, src_node.total_pop - moved);
                    dst_node.unemployed_pop = saturating_add(
                        dst_node.unemployed_pop, moved, _saturation_count);
                    dst_node.total_pop = saturating_add(
                        dst_node.total_pop, moved, _saturation_count);
                }
            }
            return true;
        };

        // 3. Macro pass: unemployed flow + starving/loss-making employee flight + relief diffusion.
        for (size_t si = 0; si < nodes.size(); ++si) {
            MigrationNode &src = nodes[si];
            const int64_t excess = src.unemployed_pop - src.open_jobs;
            const bool has_unemp_slack =
                excess > 0 && src.unemployed_pop >= 2 &&
                ((src.total_pop > 0 && src.unemployed_pop * 10 >= src.total_pop) ||
                 excess >= 5);
            bool has_flee = false;
            for (const size_t ci : src.cell_locals) {
                if (!cells[ci].flee_candidates.empty()) {
                    has_flee = true;
                    break;
                }
            }
            if (!has_unemp_slack && !has_flee) continue;

            compute_node_dists(si);

            // 3a. Harris-Todaro weighted allocation for excess unemployed.
            int64_t out_budget = 0;
            if (has_unemp_slack) {
                out_budget = std::max<int64_t>(1, excess / 10);
                if (src.decree_pct == 70) {
                    int64_t dsat = 0;
                    out_budget = saturating_add(out_budget, std::max<int64_t>(1, out_budget / 2), dsat);
                }
                out_budget = std::min(out_budget, excess);

                std::vector<WeightedTarget> targets;
                for (size_t di = 0; di < nodes.size(); ++di) {
                    if (di == si) continue;
                    const MigrationNode &dst = nodes[di];
                    if (dst.component != src.component) continue;
                    const int64_t cap = dst.effective_job_deficit();
                    if (cap <= 0 || dst.utility <= 0) continue;
                    const int32_t dist = node_dists[di];
                    const int64_t raw_gain = dst.utility - src.utility;
                    const int64_t eff_gain = raw_gain > 0
                        ? raw_gain
                        : std::max<int64_t>(1, dst.utility / 4);
                    const int64_t weight = std::max<int64_t>(
                        1, (eff_gain * 100) / (static_cast<int64_t>(dist) + 1));
                    targets.push_back({di, weight, cap, dist, cap, dst.anchor_cell, 0});
                }
                allocate_weighted_shares(out_budget, targets, _saturation_count);
                for (const WeightedTarget &t : targets) {
                    if (t.assigned <= 0) continue;
                    if (!dispatch_unemployed_to_node(src, nodes[t.index], t.assigned, true)) {
                        return false;
                    }
                    out_budget -= t.assigned;
                }
            }

            // 3b. Fleeing ordinary employees (starving or negative disposable net income).
            if (has_flee) {
                for (const size_t ci : src.cell_locals) {
                    CellStats &src_c = cells[ci];
                    for (const FleeCandidate &fc : src_c.flee_candidates) {
                        if (fc.budget <= 0) continue;
                        const int64_t base_floor = std::max<int64_t>(0, fc.disposable);
                        std::vector<WeightedTarget> targets;
                        for (size_t di = 0; di < nodes.size(); ++di) {
                            if (di == si) continue;
                            const MigrationNode &dst = nodes[di];
                            if (dst.component != src.component) continue;
                            const int64_t cap = dst.effective_job_deficit();
                            if (cap <= 0 || dst.utility <= base_floor) continue;
                            const int32_t dist = node_dists[di];
                            const int64_t gain = dst.utility - base_floor;
                            const int64_t weight = std::max<int64_t>(
                                1, (gain * 100) / (static_cast<int64_t>(dist) + 1));
                            targets.push_back({di, weight, cap, dist, cap, dst.anchor_cell, 0});
                        }
                        if (targets.empty()) continue;
                        allocate_weighted_shares(fc.budget, targets, _saturation_count);
                        for (const WeightedTarget &t : targets) {
                            if (t.assigned <= 0) continue;
                            MigrationNode &dst_node = nodes[t.index];
                            std::vector<WeightedTarget> dst_picks;
                            pick_dest_cells(dst_node, t.assigned, true, dst_picks);
                            for (const WeightedTarget &dp : dst_picks) {
                                int64_t want = dp.assigned;
                                if (want <= 0) continue;
                                int32_t live_slot = -1;
                                if (!population_store().valid_handle(fc.slot_handle, live_slot) ||
                                    population_store().active[live_slot] == 0 ||
                                    is_merchant_slot(live_slot)) {
                                    break;
                                }
                                const int64_t live_filled = fc.fill_index >= 0 &&
                                        fc.fill_index < static_cast<int32_t>(_building_employee_filled.size())
                                    ? std::max<int64_t>(0, _building_employee_filled[static_cast<size_t>(fc.fill_index)])
                                    : 0;
                                const int64_t live_emp = std::min<int64_t>(
                                    std::max<int64_t>(0, population_store().employee_employed[live_slot]),
                                    std::max<int64_t>(0, population_store().population[live_slot]));
                                const int64_t take = std::min({want, live_filled, live_emp});
                                if (take <= 0) break;
                                const int32_t unemp_sig = signature_for_profession_ethnicity(
                                    _unemployed_profession_id, fc.ethnicity_id);
                                if (unemp_sig < 0) break;
                                CellStats &dst_c = cells[dp.index];
                                // Release employee fill before cohort move to avoid double decrement.
                                _building_employee_filled.write_scalar(
                                    fc.fill_index,
                                    _building_employee_filled[static_cast<size_t>(fc.fill_index)] - take,
                                    market_mutation_sink());
                                population_store().employee_employed.write_scalar(
                                    live_slot,
                                    std::max<int64_t>(0, population_store().employee_employed[live_slot] - take),
                                    market_mutation_sink());
                                const int64_t before_eff = dst_c.effective_job_deficit();
                                bool drained = false;
                                if (!move_cohort_population(live_slot, dst_c.cell, unemp_sig,
                                                            take, error, &drained)) {
                                    return false;
                                }
                                src_c.total_pop = std::max<int64_t>(0, src_c.total_pop - take);
                                src.total_pop = std::max<int64_t>(0, src.total_pop - take);
                                dst_c.unemployed_pop = saturating_add(dst_c.unemployed_pop, take, _saturation_count);
                                dst_c.total_pop = saturating_add(dst_c.total_pop, take, _saturation_count);
                                dst_c.remaining_job_deficit = std::max<int64_t>(
                                    0, dst_c.remaining_job_deficit - take);
                                if (dst_c.carrying_k_eff > 0) {
                                    dst_c.remaining_headroom = std::max<int64_t>(
                                        0, dst_c.carrying_k_eff - dst_c.total_pop);
                                }
                                if (src_c.carrying_k_eff > 0) {
                                    src_c.remaining_headroom = std::max<int64_t>(
                                        0, src_c.carrying_k_eff - src_c.total_pop);
                                }
                                const int64_t eff_drop = std::max<int64_t>(
                                    0, before_eff - dst_c.effective_job_deficit());
                                dst_node.unemployed_pop = saturating_add(
                                    dst_node.unemployed_pop, take, _saturation_count);
                                dst_node.total_pop = saturating_add(
                                    dst_node.total_pop, take, _saturation_count);
                                dst_node.remaining_job_deficit = std::max<int64_t>(
                                    0, dst_node.remaining_job_deficit - eff_drop);
                            }
                        }
                    }
                }
            }

            // 3c. Relief diffusion fallback when high unemployment persists (>= 20%).
            if (out_budget <= 0 || src.total_pop <= 0 ||
                src.unemployed_pop * 5 < src.total_pop) {
                continue;
            }
            const int64_t src_rate_bp = (src.unemployed_pop * 10000) / src.total_pop;
            int64_t relief_budget = std::max<int64_t>(1, out_budget / 2);
            std::vector<WeightedTarget> relief_targets;
            for (size_t di = 0; di < nodes.size(); ++di) {
                if (di == si) continue;
                const MigrationNode &dst = nodes[di];
                if (dst.component != src.component) continue;
                if (dst.total_pop <= 0 || dst.remaining_relief_cap <= 0) continue;
                if (dst.total_pop * 2 > src.total_pop) continue;
                const int64_t dst_rate_bp = (dst.unemployed_pop * 10000) / dst.total_pop;
                if (dst_rate_bp + 1000 > src_rate_bp) continue;
                const int32_t dist = node_dists[di];
                const int64_t weight = std::max<int64_t>(
                    1, (src_rate_bp - dst_rate_bp) / (static_cast<int64_t>(dist) + 1));
                relief_targets.push_back({
                    di, weight, dst.remaining_relief_cap, dist,
                    dst.remaining_relief_cap, dst.anchor_cell, 0});
            }
            allocate_weighted_shares(relief_budget, relief_targets, _saturation_count);
            for (const WeightedTarget &t : relief_targets) {
                if (t.assigned <= 0) continue;
                if (!dispatch_unemployed_to_node(src, nodes[t.index], t.assigned, false)) {
                    return false;
                }
            }
        }
