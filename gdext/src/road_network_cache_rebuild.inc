// Road selection and mesh rebuild, included inside namespace pk.
static double road_half_width(double hex_size, uint8_t tier) {
    return hex_size * (tier == 3 ? 0.052 : (tier == 2 ? 0.036 : 0.024));
}

// Keep the last short approach tangent to the bridge deck, even when the
// pathfinder detours just before the bank. Never extend a landing into water.
static Vec2d bridge_landing(const TerrainField &terrain, Vec2d bank, Vec2d other,
        Vec2d core, double hex_size) {
    const double dx = bank.x - other.x;
    const double dy = bank.y - other.y;
    const double span = std::hypot(dx, dy);
    if (span < 1.0e-5) return bank;
    const double forward = ((core.x - bank.x) * dx + (core.y - bank.y) * dy) / span;
    const double reach = std::min(hex_size * 0.10, forward * 0.5);
    if (reach <= 1.0e-5) return bank;
    const Vec2d landing{bank.x + dx * reach / span, bank.y + dy * reach / span};
    if (terrain.is_wet(landing.x, landing.y) ||
            terrain.is_wet((bank.x + landing.x) * 0.5, (bank.y + landing.y) * 0.5)) return bank;
    return landing;
}

// One shortest-path tree per observed market. Edges never leave the market,
// so all trees can share a single queue and reusable flat stamp scratch columns.
static void connect_market_roads(RoadNetworkCacheState &st,
        const std::vector<int32_t> &settled, std::vector<double> &cost,
        std::vector<uint8_t> &selected, std::vector<uint8_t> &tier,
        std::vector<double> &flow, std::vector<int32_t> &selected_edges) {
    const uint32_t ep = st.next_dijk_epoch();
    using Entry = std::pair<double, int32_t>;
    std::priority_queue<Entry, std::vector<Entry>, std::greater<Entry>> queue;

    for (int32_t c : settled) {
        const int32_t root = st.market_anchor[static_cast<size_t>(c)];
        if (root < 0 || root == c || st.market_anchor[static_cast<size_t>(root)] != root ||
                st.water[static_cast<size_t>(root)] != 0 ||
                (st.settlement_era[static_cast<size_t>(c)] == 0 &&
                        st.settlement_era[static_cast<size_t>(root)] == 0) ||
                st.dijk_stamp[static_cast<size_t>(root)] == ep) {
            continue;
        }
        st.dijk_stamp[static_cast<size_t>(root)] = ep;
        st.dijk_dist[static_cast<size_t>(root)] = 0.0;
        st.dijk_prev_edge[static_cast<size_t>(root)] = -1;
        queue.emplace(0.0, root);
    }
    if (queue.empty()) return;

    std::vector<int32_t> order;
    order.reserve(settled.size() * 2U);
    while (!queue.empty()) {
        const auto [d, u] = queue.top();
        queue.pop();
        if (d > st.dijk_dist[static_cast<size_t>(u)]) continue;
        order.push_back(u);
        const int32_t u_anchor = st.market_anchor[static_cast<size_t>(u)];
        for (int32_t idx : st.cell_adj[static_cast<size_t>(u)]) {
            const PrecomputedEdge &edge = st.edges[static_cast<size_t>(idx)];
            const int32_t v = (edge.u == u) ? edge.v : edge.u;
            if (st.market_anchor[static_cast<size_t>(v)] != u_anchor) continue;
            st.ensure_edge_evaluated(idx);
            if (st.edges[static_cast<size_t>(idx)].blocked) continue;
            if (cost[static_cast<size_t>(idx)] >= 1.0e8) {
                const bool both_settled = st.settlement_tier[static_cast<size_t>(edge.u)] > 0 &&
                        st.settlement_tier[static_cast<size_t>(edge.v)] > 0;
                cost[static_cast<size_t>(idx)] = st.edges[static_cast<size_t>(idx)].base_cost *
                        (both_settled ? 1.0 : 1.45);
            }
            const double nd = d + cost[static_cast<size_t>(idx)] *
                    (selected[static_cast<size_t>(idx)] ? st.road_discount : 1.0);
            const size_t vi = static_cast<size_t>(v);
            if (st.dijk_stamp[vi] == ep && nd >= st.dijk_dist[vi]) continue;
            st.dijk_stamp[vi] = ep;
            st.dijk_dist[vi] = nd;
            st.dijk_prev_edge[vi] = idx;
            queue.emplace(nd, v);
        }
    }

    // Prune branches with no settlement. Sum each branch once, giving shared
    // approaches to the center more visual weight than individual side roads.
    std::vector<double> demand(static_cast<size_t>(st.cell_count), 0.0);
    for (auto it = order.rbegin(); it != order.rend(); ++it) {
        const int32_t v = *it;
        const int32_t idx = st.dijk_prev_edge[static_cast<size_t>(v)];
        if (idx < 0) continue;
        const int32_t v_anchor = st.market_anchor[static_cast<size_t>(v)];
        if (st.settlement_era[static_cast<size_t>(v)] > 0 ||
                (v_anchor >= 0 && st.settlement_era[static_cast<size_t>(v_anchor)] > 0)) {
            demand[static_cast<size_t>(v)] += double(st.settlement_tier[static_cast<size_t>(v)]) * 0.25;
        }
        if (demand[static_cast<size_t>(v)] <= 0.0) continue;
        const PrecomputedEdge &edge = st.edges[static_cast<size_t>(idx)];
        const int32_t parent = (edge.u == v) ? edge.v : edge.u;
        demand[static_cast<size_t>(parent)] += demand[static_cast<size_t>(v)];
        if (!selected[static_cast<size_t>(idx)]) {
            selected[static_cast<size_t>(idx)] = 1;
            selected_edges.push_back(idx);
        }
        tier[static_cast<size_t>(idx)] = std::max<uint8_t>(tier[static_cast<size_t>(idx)], 1);
        flow[static_cast<size_t>(idx)] += demand[static_cast<size_t>(v)];
    }
}

Dictionary NativeRoadNetworkCache::rebuild_if_dirty() {
    Dictionary out;
    RoadNetworkCacheState &st = *_state;
    if (!st.configured) {
        out["ok"] = false;
        out["changed"] = false;
        return out;
    }
    if (!st.topology_dirty && !st.mesh_dirty) {
        out["ok"] = true;
        out["changed"] = false;
        return out;
    }

    const auto t0 = std::chrono::steady_clock::now();
    const size_t E = st.edges.size();

    std::vector<int32_t> settled_cells;
    settled_cells.reserve(256);
    for (int32_t c = 0; c < st.cell_count; ++c) {
        if (st.settlement_tier[static_cast<size_t>(c)] > 0) {
            settled_cells.push_back(c);
        }
    }

    // Collect candidate edges incident to settled cells or active trade flows (lazy evaluation)
    const uint32_t mark_ep = st.next_edge_mark_epoch();
    std::vector<int32_t> candidate_edges;
    candidate_edges.reserve(settled_cells.size() * 4U + st.active_trade_edges.size());
    for (int32_t c : settled_cells) {
        for (int32_t eidx : st.cell_adj[static_cast<size_t>(c)]) {
            if (st.edge_mark[static_cast<size_t>(eidx)] != mark_ep) {
                st.edge_mark[static_cast<size_t>(eidx)] = mark_ep;
                st.ensure_edge_evaluated(eidx);
                if (!st.edges[static_cast<size_t>(eidx)].blocked) {
                    candidate_edges.push_back(eidx);
                }
            }
        }
    }
    for (int32_t eidx : st.active_trade_edges) {
        if (st.edge_mark[static_cast<size_t>(eidx)] != mark_ep) {
            st.edge_mark[static_cast<size_t>(eidx)] = mark_ep;
            st.ensure_edge_evaluated(eidx);
            if (!st.edges[static_cast<size_t>(eidx)].blocked) {
                candidate_edges.push_back(eidx);
            }
        }
    }

    std::vector<double> eff_cost(E, 1.0e9);
    std::vector<uint8_t> chosen_ford(E, 0);
    std::vector<uint8_t> selected(E, 0);
    std::vector<uint8_t> tier(E, 0);
    std::vector<double> flow_score(E, 0.0);

    // 1. Initialize effective costs & run Ford NMS on candidate river edges
    std::vector<int32_t> river_candidates;
    for (int32_t idx : candidate_edges) {
        const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
        const bool both_settled = st.settlement_tier[static_cast<size_t>(pe.u)] > 0 &&
                st.settlement_tier[static_cast<size_t>(pe.v)] > 0;
        eff_cost[static_cast<size_t>(idx)] = pe.base_cost * (both_settled ? 1.0 : 1.45);
        if (pe.has_river && both_settled) {
            river_candidates.push_back(idx);
        }
    }

    std::sort(river_candidates.begin(), river_candidates.end(), [&](int32_t a, int32_t b) {
        const PrecomputedEdge &ea = st.edges[static_cast<size_t>(a)];
        const PrecomputedEdge &eb = st.edges[static_cast<size_t>(b)];
        const double sa = ea.wet_len - double(st.settlement_tier[static_cast<size_t>(ea.u)] +
                st.settlement_tier[static_cast<size_t>(ea.v)]) * (st.hex_size * 0.035);
        const double sb = eb.wet_len - double(st.settlement_tier[static_cast<size_t>(eb.u)] +
                st.settlement_tier[static_cast<size_t>(eb.v)]) * (st.hex_size * 0.035);
        if (sa != sb) return sa < sb;
        return a < b;
    });

    const double excl_dist = (double(st.ford_exclusion_radius) + 0.25) * (st.inradius * 2.0);
    std::vector<int32_t> kept_fords;
    for (int32_t idx : river_candidates) {
        const PrecomputedEdge &re = st.edges[static_cast<size_t>(idx)];
        bool suppressed = false;
        if (st.ford_exclusion_radius > 0) {
            for (int32_t cf_idx : kept_fords) {
                const PrecomputedEdge &cf = st.edges[static_cast<size_t>(cf_idx)];
                double dx = re.ford_x - cf.ford_x;
                if (st.terrain.wrap_x > 1.0e-6) {
                    if (dx > st.terrain.wrap_x * 0.5) dx -= st.terrain.wrap_x;
                    else if (dx < -st.terrain.wrap_x * 0.5) dx += st.terrain.wrap_x;
                }
                if (std::hypot(dx, re.ford_y - cf.ford_y) <= excl_dist) {
                    suppressed = true;
                    break;
                }
            }
        }
        if (!suppressed) {
            kept_fords.push_back(idx);
            chosen_ford[static_cast<size_t>(idx)] = 1;
        } else {
            eff_cost[static_cast<size_t>(idx)] *= 4.2;
        }
    }

    std::vector<int32_t> selected_edges;
    selected_edges.reserve(candidate_edges.size());

    // 2. Sparse Static Skeleton + Observed Market Trees + Visible Trade Corridors
    if (settled_cells.size() > 1) {
        std::vector<int32_t> direct_edges;
        direct_edges.reserve(candidate_edges.size());
        for (int32_t idx : candidate_edges) {
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            const bool both_settled = st.settlement_tier[static_cast<size_t>(pe.u)] > 0 &&
                    st.settlement_tier[static_cast<size_t>(pe.v)] > 0;
            const bool post_stone = st.settlement_era[static_cast<size_t>(pe.u)] >= 1 ||
                    st.settlement_era[static_cast<size_t>(pe.v)] >= 1;
            if (both_settled && post_stone) {
                direct_edges.push_back(idx);
            }
        }
        std::sort(direct_edges.begin(), direct_edges.end(), [&](int32_t a, int32_t b) {
            if (eff_cost[static_cast<size_t>(a)] != eff_cost[static_cast<size_t>(b)]) {
                return eff_cost[static_cast<size_t>(a)] < eff_cost[static_cast<size_t>(b)];
            }
            return a < b;
        });

        Dsu dsu(st.cell_count);
        std::vector<uint8_t> deg(static_cast<size_t>(st.cell_count), 0);
        std::vector<std::vector<int32_t>> sel_adj(static_cast<size_t>(st.cell_count));

        auto add_selected_edge = [&](int32_t idx, uint8_t init_tier) {
            if (selected[static_cast<size_t>(idx)]) return;
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            selected[static_cast<size_t>(idx)] = 1;
            tier[static_cast<size_t>(idx)] = std::max(tier[static_cast<size_t>(idx)], init_tier);
            selected_edges.push_back(idx);
            ++deg[static_cast<size_t>(pe.u)];
            ++deg[static_cast<size_t>(pe.v)];
            sel_adj[static_cast<size_t>(pe.u)].push_back(idx);
            sel_adj[static_cast<size_t>(pe.v)].push_back(idx);
        };

        for (int32_t idx : direct_edges) {
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            if (dsu.unite(pe.u, pe.v)) {
                add_selected_edge(idx, 1);
            }
        }

        auto selected_dist_bounded = [&](int32_t start, int32_t goal, double max_cost) -> double {
            const uint32_t ep = st.next_dijk_epoch();
            using PQ = std::pair<double, int32_t>;
            std::priority_queue<PQ, std::vector<PQ>, std::greater<PQ>> pq;
            st.dijk_stamp[static_cast<size_t>(start)] = ep;
            st.dijk_dist[static_cast<size_t>(start)] = 0.0;
            pq.push({0.0, start});
            while (!pq.empty()) {
                const auto [d, u] = pq.top();
                pq.pop();
                if (d > max_cost) return max_cost + 1.0;
                if (u == goal) return d;
                if (d > st.dijk_dist[static_cast<size_t>(u)]) continue;
                for (int32_t eidx : sel_adj[static_cast<size_t>(u)]) {
                    const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                    const int32_t v = (pe.u == u) ? pe.v : pe.u;
                    const double nd = d + eff_cost[static_cast<size_t>(eidx)];
                    if (nd <= max_cost) {
                        const size_t vi = static_cast<size_t>(v);
                        if (st.dijk_stamp[vi] != ep || nd < st.dijk_dist[vi]) {
                            st.dijk_stamp[vi] = ep;
                            st.dijk_dist[vi] = nd;
                            pq.push({nd, v});
                        }
                    }
                }
            }
            return max_cost + 1.0;
        };

        for (int32_t idx : direct_edges) {
            if (selected[static_cast<size_t>(idx)]) continue;
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            if (pe.has_river && !chosen_ford[static_cast<size_t>(idx)]) continue;
            if (deg[static_cast<size_t>(pe.u)] >= 4 || deg[static_cast<size_t>(pe.v)] >= 4) continue;

            bool shares_tri = false;
            for (int32_t eu : sel_adj[static_cast<size_t>(pe.u)]) {
                const int32_t w = (st.edges[static_cast<size_t>(eu)].u == pe.u)
                        ? st.edges[static_cast<size_t>(eu)].v : st.edges[static_cast<size_t>(eu)].u;
                for (int32_t ev : sel_adj[static_cast<size_t>(pe.v)]) {
                    const int32_t w2 = (st.edges[static_cast<size_t>(ev)].u == pe.v)
                            ? st.edges[static_cast<size_t>(ev)].v : st.edges[static_cast<size_t>(ev)].u;
                    if (w == w2) {
                        shares_tri = true;
                        break;
                    }
                }
                if (shares_tri) break;
            }
            if (shares_tri) continue;

            const double thresh = eff_cost[static_cast<size_t>(idx)] * 2.15;
            if (selected_dist_bounded(pe.u, pe.v, thresh) > thresh) {
                add_selected_edge(idx, 1);
            }
        }

        // 3. Visible trade can cross market boundaries. Internal market routes reuse
        //    these corridors and the local skeleton wherever possible.
        for (int32_t eidx : st.active_trade_edges) {
            const size_t i = static_cast<size_t>(eidx);
            if (st.smoothed_trade_flow[i] > 0.05 && !st.edges[i].blocked) {
                add_selected_edge(eidx, 1);
                flow_score[i] += st.smoothed_trade_flow[i] * 4.0;
            }
        }

        connect_market_roads(st, settled_cells, eff_cost, selected, tier, flow_score, selected_edges);

        // Internal arterial centrality strictly inside sel_adj using flat stamp Dijkstra
        std::vector<int32_t> hubs;
        for (int32_t c : settled_cells) {
            if (st.settlement_tier[static_cast<size_t>(c)] >= 2 &&
                    !sel_adj[static_cast<size_t>(c)].empty()) {
                hubs.push_back(c);
            }
        }
        std::sort(hubs.begin(), hubs.end(), [&](int32_t a, int32_t b) {
            if (st.settlement_tier[static_cast<size_t>(a)] != st.settlement_tier[static_cast<size_t>(b)]) {
                return st.settlement_tier[static_cast<size_t>(a)] > st.settlement_tier[static_cast<size_t>(b)];
            }
            return a < b;
        });
        const size_t hub_cap = std::min<size_t>(hubs.size(), 28U);
        for (size_t hi = 0; hi < hub_cap; ++hi) {
            const int32_t src = hubs[hi];
            const uint32_t ep = st.next_dijk_epoch();
            using PQ = std::pair<double, int32_t>;
            std::priority_queue<PQ, std::vector<PQ>, std::greater<PQ>> pq;
            st.dijk_stamp[static_cast<size_t>(src)] = ep;
            st.dijk_dist[static_cast<size_t>(src)] = 0.0;
            st.dijk_prev_edge[static_cast<size_t>(src)] = -1;
            st.dijk_prev_node[static_cast<size_t>(src)] = -1;
            pq.push({0.0, src});
            const double max_d = 26.0;
            while (!pq.empty()) {
                const auto [d, u] = pq.top();
                pq.pop();
                if (d > max_d) break;
                if (d > st.dijk_dist[static_cast<size_t>(u)]) continue;
                for (int32_t eidx : sel_adj[static_cast<size_t>(u)]) {
                    const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                    const int32_t v = (pe.u == u) ? pe.v : pe.u;
                    const double nd = d + eff_cost[static_cast<size_t>(eidx)] * st.road_discount;
                    if (nd <= max_d) {
                        const size_t vi = static_cast<size_t>(v);
                        if (st.dijk_stamp[vi] != ep || nd < st.dijk_dist[vi]) {
                            st.dijk_stamp[vi] = ep;
                            st.dijk_dist[vi] = nd;
                            st.dijk_prev_edge[vi] = eidx;
                            st.dijk_prev_node[vi] = u;
                            pq.push({nd, v});
                        }
                    }
                }
            }
            for (size_t hj = hi + 1; hj < hub_cap; ++hj) {
                const int32_t dst = hubs[hj];
                const size_t di = static_cast<size_t>(dst);
                if (st.dijk_stamp[di] != ep || st.dijk_prev_edge[di] < 0) continue;
                const double w = double(st.settlement_tier[static_cast<size_t>(src)] +
                        st.settlement_tier[di]) * 0.25;
                int32_t cur = dst;
                while (cur != src && cur >= 0) {
                    const int32_t eidx = st.dijk_prev_edge[static_cast<size_t>(cur)];
                    if (eidx < 0) break;
                    flow_score[static_cast<size_t>(eidx)] += w;
                    cur = st.dijk_prev_node[static_cast<size_t>(cur)];
                }
            }
        }

        // Promote to Tier 2 & Tier 3 by flow ranking with hysteresis against prev_tier
        std::vector<int32_t> flowed;
        flowed.reserve(selected_edges.size());
        for (int32_t eidx : selected_edges) {
            if (flow_score[static_cast<size_t>(eidx)] > 0.01) flowed.push_back(eidx);
        }
        std::sort(flowed.begin(), flowed.end(), [&](int32_t a, int32_t b) {
            if (flow_score[static_cast<size_t>(a)] != flow_score[static_cast<size_t>(b)]) {
                return flow_score[static_cast<size_t>(a)] > flow_score[static_cast<size_t>(b)];
            }
            return a < b;
        });
        const size_t n_trunk = std::max<size_t>(1U, static_cast<size_t>(std::round(double(flowed.size()) * 0.22)));
        const size_t n_trunk_hold = static_cast<size_t>(std::round(double(flowed.size()) * 0.30));
        const size_t n_reg = std::max<size_t>(n_trunk + 1U, static_cast<size_t>(std::round(double(flowed.size()) * 0.52)));
        const size_t n_reg_hold = static_cast<size_t>(std::round(double(flowed.size()) * 0.62));
        for (size_t rank = 0; rank < flowed.size(); ++rank) {
            const size_t idx = static_cast<size_t>(flowed[rank]);
            const uint8_t pt = st.prev_tier[idx];
            if (rank < n_trunk || (pt == 3 && rank < n_trunk_hold)) {
                tier[idx] = 3;
            } else if (rank < n_reg || (pt >= 2 && rank < n_reg_hold)) {
                tier[idx] = 2;
            }
        }
    } else {
        for (int32_t eidx : st.active_trade_edges) {
            const size_t i = static_cast<size_t>(eidx);
            if (st.smoothed_trade_flow[i] > 0.05 && !st.edges[i].blocked) {
                selected[i] = 1;
                tier[i] = 1;
                selected_edges.push_back(eidx);
            }
        }
    }
    // Skip mesh rebuild when emitted visual signature is unchanged
    std::sort(selected_edges.begin(), selected_edges.end());
    std::vector<EmittedEdgeSig> next_sig;
    next_sig.reserve(selected_edges.size());
    for (int32_t eidx : selected_edges) {
        const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
        const uint8_t era_val = std::max(st.settlement_era[static_cast<size_t>(pe.u)],
                st.settlement_era[static_cast<size_t>(pe.v)]);
        next_sig.push_back({eidx, tier[static_cast<size_t>(eidx)], era_val});
    }
    if (st.has_emitted_once && next_sig == st.last_emitted_sig) {
        st.topology_dirty = false;
        st.mesh_dirty = false;
        out["ok"] = true;
        out["changed"] = false;
        out["edge_count"] = st.last_edge_count;
        out["bridge_count"] = st.last_bridge_count;
        out["vertex_count"] = st.last_vertex_count;
        return out;
    }
    out["changed_road_cells"] = changed_road_cells(st, next_sig, tier);
    st.prev_tier = tier;
    st.has_emitted_once = true;
    st.last_emitted_sig = std::move(next_sig);

    // 4. Trace/reuse terrain-hugging curves, merge continuous same-tier degree-2 chains for
    //    tangent-continuous smoothing across nodes, and bake Ribbon Mesh + Bridges.
    auto get_or_build_edge_curve = [&](int32_t eidx) -> const std::vector<Vec2d> & {
        auto cit = st.curve_cache.find(eidx);
        if (cit != st.curve_cache.end()) {
            ++st.cache_hits;
            return cit->second;
        }
        ++st.cache_misses;
        const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
        const double ax = st.core_x[static_cast<size_t>(pe.u)];
        const double ay = st.core_y[static_cast<size_t>(pe.u)];
        const double bx = st.core_x[static_cast<size_t>(pe.v)] + pe.v_x_offset;
        const double by = st.core_y[static_cast<size_t>(pe.v)];
        std::vector<Vec2d> curve;
        if (pe.has_river && pe.has_banks) {
            const Vec2d bank_a{pe.bank_ax, pe.bank_ay}, bank_b{pe.bank_bx, pe.bank_by};
            const Vec2d a = bridge_landing(st.terrain, bank_a, bank_b, {ax, ay}, st.hex_size);
            const Vec2d b = bridge_landing(st.terrain, bank_b, bank_a, {bx, by}, st.hex_size);
            auto seg_a = trace_dry_segment(st.terrain, ax, ay, a.x, a.y, st.hex_size);
            auto seg_b = trace_dry_segment(st.terrain, b.x, b.y, bx, by, st.hex_size);
            curve.reserve(seg_a.size() + seg_b.size() + 2);
            curve.insert(curve.end(), seg_a.begin(), seg_a.end());
            if (a.x != bank_a.x || a.y != bank_a.y) curve.push_back(bank_a);
            if (b.x != bank_b.x || b.y != bank_b.y) curve.push_back(bank_b);
            curve.insert(curve.end(), seg_b.begin(), seg_b.end());
        } else {
            curve = trace_dry_segment(st.terrain, ax, ay, bx, by, st.hex_size);
        }
        return st.curve_cache.emplace(eidx, std::move(curve)).first->second;
    };

    MeshChunkBuilder global_mesh;
    std::unordered_map<uint64_t, MeshChunkBuilder> chunk_meshes;
    PackedFloat32Array bridges;

    auto chunk_key_for_pt = [&](double wx, double wy) -> uint64_t {
        const int32_t cx = int32_t(std::floor(wx / st.chunk_world_size));
        const int32_t cy = int32_t(std::floor(wy / st.chunk_world_size));
        return (static_cast<uint64_t>(static_cast<uint32_t>(cx)) << 32U) |
                static_cast<uint64_t>(static_cast<uint32_t>(cy));
    };

    const float cell_denom = float(std::max(1, st.cell_count - 1));
    const int32_t edge_count = int32_t(selected_edges.size());
    int32_t bridge_count = 0;

    // The same, final centerline feeds the ribbon, settlement frontage and
    // trade vehicles. Each directed CSR slice owns both ends, including seams.
    PackedInt32Array edge_cells, edge_offsets;
    PackedVector2Array edge_points;
    PackedFloat32Array edge_half_widths;
    edge_offsets.push_back(0);
    auto append_edge = [&](int32_t from, int32_t to, uint8_t draw_tier,
            const std::vector<Vec2d> &pts, size_t first, size_t last) {
        edge_cells.push_back(from);
        edge_cells.push_back(to);
        edge_half_widths.push_back(float(road_half_width(st.hex_size, draw_tier)));
        for (size_t k = first; k <= last; ++k) {
            edge_points.push_back(Vector2(float(pts[k].x), float(pts[k].y)));
        }
        edge_offsets.push_back(int32_t(edge_points.size()));
    };

    auto emit_ribbon_polyline = [&](const std::vector<Vec2d> &pts,
            const std::vector<float> &pt_cell_norm, uint8_t draw_tier, uint8_t era, int chain_len) {
        if (pts.size() < 2) return;
        const double half_w = road_half_width(st.hex_size, draw_tier);
        const float tier_norm = float(draw_tier) / 3.0f;
        const float era_norm = float(std::min<int>(10, era)) / 10.0f;

        MeshChunkBuilder *dst = &global_mesh;
        if (st.chunked_output) {
            const Vec2d &mid_pt = pts[pts.size() / 2];
            dst = &chunk_meshes[chunk_key_for_pt(mid_pt.x, mid_pt.y)];
            // Terrain curves are immutable until configure(). The ordered
            // directed chains plus their styles determine all mesh buffers.
            dst->chains.push_back(chain_len);
            dst->chains.push_back(draw_tier);
            dst->chains.push_back(era);
            for (int64_t i = edge_cells.size() - 2 * chain_len; i < edge_cells.size(); ++i) {
                dst->chains.push_back(edge_cells[i]);
            }
        }

        std::vector<double> cum_len(pts.size(), 0.0);
        for (size_t k = 1; k < pts.size(); ++k) {
            cum_len[k] = cum_len[k - 1] + std::hypot(pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y);
        }

        const int32_t base_vert = static_cast<int32_t>(dst->vertices.size());
        for (size_t k = 0; k < pts.size(); ++k) {
            Vec2d dir{1.0, 0.0};
            if (k == 0) {
                dir = {pts[1].x - pts[0].x, pts[1].y - pts[0].y};
            } else if (k + 1 == pts.size()) {
                dir = {pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y};
            } else {
                dir = {pts[k + 1].x - pts[k - 1].x, pts[k + 1].y - pts[k - 1].y};
            }
            const double dlen = std::hypot(dir.x, dir.y);
            const double nx = dlen > 1.0e-5 ? (-dir.y / dlen) : 0.0;
            const double ny = dlen > 1.0e-5 ? (dir.x / dlen) : 1.0;

            const Color col(tier_norm, era_norm, pt_cell_norm[k], 1.0f);
            dst->vertices.push_back(Vector2(float(pts[k].x - nx * half_w), float(pts[k].y - ny * half_w)));
            dst->uvs.push_back(Vector2(float(cum_len[k] / std::max(1.0, st.hex_size)), -1.0f));
            dst->uv2s.push_back(Vector2(float(-nx), float(-ny)));
            dst->colors.push_back(col);

            dst->vertices.push_back(Vector2(float(pts[k].x + nx * half_w), float(pts[k].y + ny * half_w)));
            dst->uvs.push_back(Vector2(float(cum_len[k] / std::max(1.0, st.hex_size)), 1.0f));
            dst->uv2s.push_back(Vector2(float(nx), float(ny)));
            dst->colors.push_back(col);

            if (k + 1 < pts.size()) {
                const int32_t v0 = base_vert + int32_t(k * 2);
                dst->indices.push_back(v0);
                dst->indices.push_back(v0 + 1);
                dst->indices.push_back(v0 + 2);
                dst->indices.push_back(v0 + 1);
                dst->indices.push_back(v0 + 3);
                dst->indices.push_back(v0 + 2);
            }
        }
    };

    std::vector<uint8_t> edge_emitted(E, 0);
    for (uint8_t draw_tier = 1; draw_tier <= 3; ++draw_tier) {
        std::vector<int32_t> tier_edges;
        for (int32_t eidx : selected_edges) {
            if (tier[static_cast<size_t>(eidx)] == draw_tier) {
                tier_edges.push_back(eidx);
            }
        }
        if (tier_edges.empty()) continue;

        std::unordered_map<int32_t, std::vector<int32_t>> chain_adj;
        for (int32_t eidx : tier_edges) {
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
            if (std::fabs(pe.v_x_offset) < 1.0e-3 && !pe.has_river) {
                chain_adj[pe.u].push_back(eidx);
                chain_adj[pe.v].push_back(eidx);
            }
        }

        auto emit_single_edge = [&](int32_t eidx) {
            edge_emitted[static_cast<size_t>(eidx)] = 1;
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
            const std::vector<Vec2d> &pts = get_or_build_edge_curve(eidx);
            if (pts.size() < 2) return;

            const uint8_t era_val = std::max(st.settlement_era[static_cast<size_t>(pe.u)],
                    st.settlement_era[static_cast<size_t>(pe.v)]);
            const float era_norm = float(std::min<int>(10, int(era_val))) / 10.0f;
            const float cell_u_norm = float(pe.u) / cell_denom;
            const float cell_v_norm = float(pe.v) / cell_denom;
            std::vector<float> pt_cells(pts.size());
            const size_t half_n = pts.size() / 2;
            for (size_t k = 0; k < pts.size(); ++k) {
                pt_cells[k] = (k < half_n) ? cell_u_norm : cell_v_norm;
            }
            append_edge(pe.u, pe.v, draw_tier, pts, 0, pts.size() - 1);
            emit_ribbon_polyline(pts, pt_cells, draw_tier, era_val, 1);

            if (pe.has_river && pe.has_banks) {
                const double bdx = pe.bank_bx - pe.bank_ax;
                const double bdy = pe.bank_by - pe.bank_ay;
                const double blen = std::hypot(bdx, bdy);
                if (blen > st.hex_size * 0.06) {
                    const double half_w = road_half_width(st.hex_size, draw_tier);
                    const float bx = float(0.5 * (pe.bank_ax + pe.bank_bx));
                    const float by = float(0.5 * (pe.bank_ay + pe.bank_by));
                    const float ux = float(bdx / blen);
                    const float uy = float(bdy / blen);
                    const float bhl = float(blen * 0.5 + st.hex_size * 0.03);
                    const float bhw = float(std::max(half_w * 1.45, st.hex_size * 0.045));
                    bridges.push_back(bx);
                    bridges.push_back(by);
                    bridges.push_back(ux);
                    bridges.push_back(uy);
                    bridges.push_back(bhl);
                    bridges.push_back(bhw);
                    bridges.push_back(era_norm);
                    bridges.push_back(cell_u_norm);
                    ++bridge_count;
                }
            }
        };

        for (int32_t eidx : tier_edges) {
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
            if (std::fabs(pe.v_x_offset) >= 1.0e-3 || pe.has_river) {
                emit_single_edge(eidx);
            }
        }

        auto trace_and_emit_chain = [&](int32_t start_node, int32_t first_edge) {
            std::vector<Vec2d> chain_pts;
            std::vector<float> chain_cells;
            std::vector<uint8_t> pinned;
            uint8_t max_era = 0;

            int32_t cur_node = start_node;
            int32_t cur_edge = first_edge;
            constexpr int max_chain = 6;
            int32_t nodes[max_chain + 1] = {start_node};
            size_t boundaries[max_chain + 1] = {};
            int chain_len = 0;

            while (cur_edge >= 0 && !edge_emitted[static_cast<size_t>(cur_edge)] && chain_len < max_chain) {
                edge_emitted[static_cast<size_t>(cur_edge)] = 1;
                const PrecomputedEdge &pe = st.edges[static_cast<size_t>(cur_edge)];
                const bool forward = (pe.u == cur_node);
                const int32_t next_node = forward ? pe.v : pe.u;
                max_era = std::max(max_era, std::max(st.settlement_era[static_cast<size_t>(pe.u)],
                        st.settlement_era[static_cast<size_t>(pe.v)]));

                const std::vector<Vec2d> &seg = get_or_build_edge_curve(cur_edge);
                const float cu = float(cur_node) / cell_denom;
                const float cv = float(next_node) / cell_denom;
                const size_t sn = seg.size();
                const size_t start_k = chain_pts.empty() ? 0U : 1U;
                for (size_t k = start_k; k < sn; ++k) {
                    const size_t sk = forward ? k : (sn - 1U - k);
                    chain_pts.push_back(seg[sk]);
                    chain_cells.push_back((k < sn / 2) ? cu : cv);
                    pinned.push_back(0);
                }

                cur_node = next_node;
                ++chain_len;
                nodes[chain_len] = next_node;
                boundaries[chain_len] = chain_pts.size() - 1;
                // Every arm, including a different tier or an independent
                // bridge, must land on precisely the same local plaza.
                pinned.back() = 1;
                auto it = chain_adj.find(cur_node);
                if (it == chain_adj.end() || it->second.size() != 2U) break;
                const int32_t cand0 = it->second[0];
                const int32_t cand1 = it->second[1];
                cur_edge = (cand0 == cur_edge) ? cand1 : cand0;
            }

            if (chain_pts.size() >= 2) {
                pinned.front() = 1;
                pinned.back() = 1;
                if (chain_len >= 2) {
                    smooth_chain_junctions(st.terrain, chain_pts, pinned, 2);
                }
                for (int n = 0; n < chain_len; ++n) {
                    append_edge(nodes[n], nodes[n + 1], draw_tier, chain_pts,
                            boundaries[n], boundaries[n + 1]);
                }
                emit_ribbon_polyline(chain_pts, chain_cells, draw_tier, max_era, chain_len);
            }
        };

        for (const auto &kv : chain_adj) {
            if (kv.second.size() == 2U) continue;
            for (int32_t eidx : kv.second) {
                if (!edge_emitted[static_cast<size_t>(eidx)]) {
                    trace_and_emit_chain(kv.first, eidx);
                }
            }
        }
        for (int32_t eidx : tier_edges) {
            if (!edge_emitted[static_cast<size_t>(eidx)]) {
                const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                trace_and_emit_chain(pe.u, eidx);
            }
        }
    }

    int32_t total_verts = int32_t(global_mesh.vertices.size());
    int32_t chunk_count = 0;
    if (st.chunked_output) {
        Array chunks_arr;
        for (auto &kv : chunk_meshes) {
            MeshChunkBuilder &cb = kv.second;
            if (cb.vertices.is_empty() || cb.indices.is_empty()) continue;
            total_verts += int32_t(cb.vertices.size());
            ++chunk_count;
            Dictionary cd;
            cd["key"] = int64_t(kv.first);
            cd["chains"] = cb.chains;
            cd["vertices"] = cb.vertices;
            cd["uvs"] = cb.uvs;
            cd["uv2s"] = cb.uv2s;
            cd["colors"] = cb.colors;
            cd["indices"] = cb.indices;
            chunks_arr.push_back(cd);
        }
        out["chunks"] = chunks_arr;
    } else {
        out["vertices"] = global_mesh.vertices;
        out["uvs"] = global_mesh.uvs;
        out["uv2s"] = global_mesh.uv2s;
        out["colors"] = global_mesh.colors;
        out["indices"] = global_mesh.indices;
    }

    Dictionary geometry;
    index_road_geometry(geometry, edge_cells, st.cell_count);

    const auto t1 = std::chrono::steady_clock::now();
    st.last_rebuild_usec = std::chrono::duration_cast<std::chrono::microseconds>(t1 - t0).count();
    st.last_edge_count = edge_count;
    st.last_bridge_count = bridge_count;
    st.last_vertex_count = total_verts;
    st.last_chunk_count = chunk_count;
    st.topology_dirty = false;
    st.mesh_dirty = false;

    out["ok"] = true;
    out["changed"] = true;
    geometry["edge_cells"] = edge_cells;
    geometry["edge_offsets"] = edge_offsets;
    geometry["edge_points"] = edge_points;
    geometry["edge_half_widths"] = edge_half_widths;
    out["geometry"] = geometry;
    out["bridges"] = bridges;
    out["edge_count"] = edge_count;
    out["bridge_count"] = bridge_count;
    out["vertex_count"] = st.last_vertex_count;
    out["chunk_count"] = chunk_count;
    out["rebuild_usec"] = st.last_rebuild_usec;
    return out;
}
