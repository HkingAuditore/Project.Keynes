// Road selection and mesh rebuild, included inside namespace pk.
// One shortest-path tree per observed market. Edges never leave the market,
// so all trees can share a single queue and a single set of scratch columns.
static void connect_market_roads(const RoadNetworkCacheState &st,
        const std::vector<int32_t> &settled, const std::vector<double> &cost,
        std::vector<uint8_t> &selected, std::vector<uint8_t> &tier,
        std::vector<double> &flow) {
    using Entry = std::pair<double, int32_t>;
    std::priority_queue<Entry, std::vector<Entry>, std::greater<Entry>> queue;
    std::vector<double> dist(st.cell_count, std::numeric_limits<double>::infinity());
    for (int32_t c : settled) {
        const int32_t root = st.market_anchor[c];
        if (root < 0 || root == c || st.market_anchor[root] != root || st.water[root] ||
                (st.settlement_era[c] == 0 && st.settlement_era[root] == 0) || dist[root] == 0.0)
            continue;
        dist[root] = 0.0;
        queue.emplace(0.0, root);
    }
    if (queue.empty()) return;
    std::vector<int32_t> parent_edge(st.cell_count, -1), order;
    while (!queue.empty()) {
        const auto [d, u] = queue.top();
        queue.pop();
        if (d > dist[u]) continue;
        order.push_back(u);
        for (int32_t idx : st.cell_adj[u]) {
            const auto &edge = st.edges[idx];
            const int32_t v = edge.u == u ? edge.v : edge.u;
            if (st.market_anchor[v] != st.market_anchor[u]) continue;
            const double nd = d + cost[idx] * (selected[idx] ? st.road_discount : 1.0);
            if (nd >= dist[v]) continue;
            dist[v] = nd;
            parent_edge[v] = idx;
            queue.emplace(nd, v);
        }
    }
    // Prune branches with no settlement. Sum each branch once, giving shared
    // approaches to the center more visual weight than individual side roads.
    std::vector<double> demand(st.cell_count, 0.0);
    for (auto it = order.rbegin(); it != order.rend(); ++it) {
        const int32_t v = *it, idx = parent_edge[v];
        if (idx < 0) continue;
        if (st.settlement_era[v] > 0 || st.settlement_era[st.market_anchor[v]] > 0)
            demand[v] += st.settlement_tier[v] * 0.25;
        if (demand[v] <= 0.0) continue;
        const auto &edge = st.edges[idx];
        demand[edge.u == v ? edge.v : edge.u] += demand[v];
        selected[idx] = 1;
        tier[idx] = 1;
        flow[idx] += demand[v];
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

    // Collect currently known settled cells
    std::vector<int32_t> settled_cells;
    for (int32_t c = 0; c < st.cell_count; ++c) {
        if (st.settlement_tier[static_cast<size_t>(c)] > 0) {
            settled_cells.push_back(c);
        }
    }

    std::vector<double> eff_cost(E, 1.0e9);
    std::vector<uint8_t> chosen_ford(E, 0);
    std::vector<uint8_t> selected(E, 0);
    std::vector<uint8_t> tier(E, 0);
    std::vector<double> flow_score(E, 0.0);

    // 1. Initialize effective costs & run Ford NMS (Non-Maximum Suppression)
    std::vector<int32_t> river_candidates;
    for (size_t i = 0; i < E; ++i) {
        const PrecomputedEdge &pe = st.edges[i];
        if (pe.blocked) continue;
        const bool both_settled = st.settlement_tier[static_cast<size_t>(pe.u)] > 0 &&
                st.settlement_tier[static_cast<size_t>(pe.v)] > 0;
        eff_cost[i] = pe.base_cost * (both_settled ? 1.0 : 1.45);
        if (pe.has_river && both_settled) {
            river_candidates.push_back(static_cast<int32_t>(i));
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

    // 2. Sparse Static Skeleton (Kruskal MST over settled cells + sparse non-triangle loops)
    if (settled_cells.size() > 1) {
        // Static skeleton connects ONLY adjacent known post-Stone-Age settlements
        // (never crosses unsettled wilderness to connect isolated undiscovered states).
        std::vector<int32_t> direct_edges;
        for (size_t i = 0; i < E; ++i) {
            const PrecomputedEdge &pe = st.edges[i];
            if (pe.blocked) continue;
            const bool both_settled = st.settlement_tier[static_cast<size_t>(pe.u)] > 0 &&
                    st.settlement_tier[static_cast<size_t>(pe.v)] > 0;
            const bool post_stone = st.settlement_era[static_cast<size_t>(pe.u)] >= 1 ||
                    st.settlement_era[static_cast<size_t>(pe.v)] >= 1;
            if (both_settled && post_stone) {
                direct_edges.push_back(static_cast<int32_t>(i));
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

        for (int32_t idx : direct_edges) {
            const PrecomputedEdge &pe = st.edges[static_cast<size_t>(idx)];
            if (dsu.unite(pe.u, pe.v)) {
                selected[static_cast<size_t>(idx)] = 1;
                tier[static_cast<size_t>(idx)] = 1;
                ++deg[static_cast<size_t>(pe.u)];
                ++deg[static_cast<size_t>(pe.v)];
                sel_adj[static_cast<size_t>(pe.u)].push_back(idx);
                sel_adj[static_cast<size_t>(pe.v)].push_back(idx);
            }
        }

        // Add sparse secondary loops where detour is large, without tight 3-cycles or suppressed bridges
        auto selected_dist_bounded = [&](int32_t start, int32_t goal, double max_cost) -> double {
            using PQ = std::pair<double, int32_t>;
            std::priority_queue<PQ, std::vector<PQ>, std::greater<PQ>> pq;
            std::unordered_map<int32_t, double> dist;
            dist[start] = 0.0;
            pq.push({0.0, start});
            while (!pq.empty()) {
                const auto [d, u] = pq.top();
                pq.pop();
                if (d > max_cost) return max_cost + 1.0;
                if (u == goal) return d;
                if (d > dist[u]) continue;
                for (int32_t eidx : sel_adj[static_cast<size_t>(u)]) {
                    const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                    const int32_t v = (pe.u == u) ? pe.v : pe.u;
                    const double nd = d + eff_cost[static_cast<size_t>(eidx)];
                    if (nd <= max_cost) {
                        auto it = dist.find(v);
                        if (it == dist.end() || nd < it->second) {
                            dist[v] = nd;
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

            // Reject 3-cycles (triangles)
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
                selected[static_cast<size_t>(idx)] = 1;
                tier[static_cast<size_t>(idx)] = 1;
                ++deg[static_cast<size_t>(pe.u)];
                ++deg[static_cast<size_t>(pe.v)];
                sel_adj[static_cast<size_t>(pe.u)].push_back(idx);
                sel_adj[static_cast<size_t>(pe.v)].push_back(idx);
            }
        }

        // 3. Visible trade can cross market boundaries. Internal routes prefer
        //    reusing these corridors and the local skeleton wherever possible.
        for (size_t i = 0; i < E; ++i) {
            if (st.smoothed_trade_flow[i] > 0.05 && !st.edges[i].blocked) {
                selected[i] = 1;
                tier[i] = std::max<uint8_t>(tier[i], 1);
                flow_score[i] += st.smoothed_trade_flow[i] * 4.0;
            }
        }

        connect_market_roads(st, settled_cells, eff_cost, selected, tier, flow_score);

        // Compute internal arterial centrality strictly inside sel_adj (never leaves
        // contiguous settled clusters and never bridges isolated countries across wilderness).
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
            using PQ = std::pair<double, int32_t>;
            std::priority_queue<PQ, std::vector<PQ>, std::greater<PQ>> pq;
            std::unordered_map<int32_t, double> dist;
            std::unordered_map<int32_t, int32_t> prev_edge;
            std::unordered_map<int32_t, int32_t> prev_node;
            dist[src] = 0.0;
            pq.push({0.0, src});
            const double max_d = 26.0;
            while (!pq.empty()) {
                const auto [d, u] = pq.top();
                pq.pop();
                if (d > max_d) break;
                if (d > dist[u]) continue;
                for (int32_t eidx : sel_adj[static_cast<size_t>(u)]) {
                    const PrecomputedEdge &pe = st.edges[static_cast<size_t>(eidx)];
                    const int32_t v = (pe.u == u) ? pe.v : pe.u;
                    const double nd = d + eff_cost[static_cast<size_t>(eidx)] * st.road_discount;
                    if (nd <= max_d) {
                        auto it = dist.find(v);
                        if (it == dist.end() || nd < it->second) {
                            dist[v] = nd;
                            prev_edge[v] = eidx;
                            prev_node[v] = u;
                            pq.push({nd, v});
                        }
                    }
                }
            }
            for (size_t hj = hi + 1; hj < hub_cap; ++hj) {
                const int32_t dst = hubs[hj];
                if (prev_edge.find(dst) == prev_edge.end()) continue;
                const double w = double(st.settlement_tier[static_cast<size_t>(src)] +
                        st.settlement_tier[static_cast<size_t>(dst)]) * 0.25;
                int32_t cur = dst;
                while (cur != src) {
                    const int32_t eidx = prev_edge[cur];
                    flow_score[static_cast<size_t>(eidx)] += w;
                    cur = prev_node[cur];
                }
            }
        }

        // Promote to Tier 2 & Tier 3 by flow ranking with hysteresis against prev_tier
        std::vector<int32_t> flowed;
        for (size_t i = 0; i < E; ++i) {
            if (selected[i] && flow_score[i] > 0.01) flowed.push_back(static_cast<int32_t>(i));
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
    }
    st.prev_tier = tier;

    // 4. Trace/reuse terrain-hugging curves & assemble Ribbon Mesh + Bridge instances
    PackedVector2Array vertices;
    PackedVector2Array uvs;
    PackedVector2Array uv2s; // Unit lateral normal (nx, ny) for far-zoom screen-width compensation
    PackedColorArray colors;
    PackedInt32Array indices;
    PackedFloat32Array bridges;

    int32_t edge_count = 0;
    int32_t bridge_count = 0;
    const float cell_denom = float(std::max(1, st.cell_count - 1));

    // Draw Tier 1 -> Tier 2 -> Tier 3 so major trade arteries sit cleanly on top
    for (uint8_t draw_tier = 1; draw_tier <= 3; ++draw_tier) {
        for (size_t i = 0; i < E; ++i) {
            if (!selected[i] || tier[i] != draw_tier) continue;
            const PrecomputedEdge &pe = st.edges[i];
            ++edge_count;

            // Lookup or compute terrain-hugging polyline
            auto cit = st.curve_cache.find(static_cast<int32_t>(i));
            if (cit == st.curve_cache.end()) {
                ++st.cache_misses;
                const double ax = st.core_x[static_cast<size_t>(pe.u)];
                const double ay = st.core_y[static_cast<size_t>(pe.u)];
                const double bx = st.core_x[static_cast<size_t>(pe.v)] + pe.v_x_offset;
                const double by = st.core_y[static_cast<size_t>(pe.v)];
                std::vector<Vec2d> curve;
                if (pe.has_river && pe.has_banks) {
                    auto seg_a = trace_dry_segment(st.terrain, ax, ay, pe.bank_ax, pe.bank_ay, st.hex_size);
                    auto seg_b = trace_dry_segment(st.terrain, pe.bank_bx, pe.bank_by, bx, by, st.hex_size);
                    curve.reserve(seg_a.size() + seg_b.size());
                    curve.insert(curve.end(), seg_a.begin(), seg_a.end());
                    curve.insert(curve.end(), seg_b.begin(), seg_b.end());
                } else {
                    curve = trace_dry_segment(st.terrain, ax, ay, bx, by, st.hex_size);
                }
                cit = st.curve_cache.emplace(static_cast<int32_t>(i), std::move(curve)).first;
            } else {
                ++st.cache_hits;
            }

            const std::vector<Vec2d> &pts = cit->second;
            if (pts.size() < 2) continue;

            const double half_w = st.hex_size * (draw_tier == 3 ? 0.052 : (draw_tier == 2 ? 0.036 : 0.024));
            const float tier_norm = float(draw_tier) / 3.0f;
            const uint8_t era_val = std::max(st.settlement_era[static_cast<size_t>(pe.u)],
                    st.settlement_era[static_cast<size_t>(pe.v)]);
            const float era_norm = float(std::min<int>(10, int(era_val))) / 10.0f;
            const float cell_u_norm = float(pe.u) / cell_denom;
            const float cell_v_norm = float(pe.v) / cell_denom;

            // Compute cumulative arc length for UV.x
            std::vector<double> cum_len(pts.size(), 0.0);
            for (size_t k = 1; k < pts.size(); ++k) {
                cum_len[k] = cum_len[k - 1] + std::hypot(pts[k].x - pts[k - 1].x, pts[k].y - pts[k - 1].y);
            }
            const double total_len = std::max(1.0e-4, cum_len.back());

            const int32_t base_vert = static_cast<int32_t>(vertices.size());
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

                const float along = float(cum_len[k] / total_len);
                const float cell_norm = (along < 0.5f) ? cell_u_norm : cell_v_norm;
                const Color col(tier_norm, era_norm, cell_norm, 1.0f);

                vertices.push_back(Vector2(float(pts[k].x - nx * half_w), float(pts[k].y - ny * half_w)));
                uvs.push_back(Vector2(float(cum_len[k] / std::max(1.0, st.hex_size)), -1.0f));
                uv2s.push_back(Vector2(float(-nx), float(-ny)));
                colors.push_back(col);

                vertices.push_back(Vector2(float(pts[k].x + nx * half_w), float(pts[k].y + ny * half_w)));
                uvs.push_back(Vector2(float(cum_len[k] / std::max(1.0, st.hex_size)), 1.0f));
                uv2s.push_back(Vector2(float(nx), float(ny)));
                colors.push_back(col);

                if (k + 1 < pts.size()) {
                    const int32_t v0 = base_vert + int32_t(k * 2);
                    indices.push_back(v0);
                    indices.push_back(v0 + 1);
                    indices.push_back(v0 + 2);
                    indices.push_back(v0 + 1);
                    indices.push_back(v0 + 3);
                    indices.push_back(v0 + 2);
                }
            }

            // Emit compact bridge descriptor strictly spanning dry banks (bank_a -> bank_b)
            if (pe.has_river && pe.has_banks) {
                const double bdx = pe.bank_bx - pe.bank_ax;
                const double bdy = pe.bank_by - pe.bank_ay;
                const double blen = std::hypot(bdx, bdy);
                if (blen > st.hex_size * 0.06) {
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
        }
    }

    const auto t1 = std::chrono::steady_clock::now();
    st.last_rebuild_usec = std::chrono::duration_cast<std::chrono::microseconds>(t1 - t0).count();
    st.last_edge_count = edge_count;
    st.last_bridge_count = bridge_count;
    st.last_vertex_count = int32_t(vertices.size());
    st.topology_dirty = false;
    st.mesh_dirty = false;

    out["ok"] = true;
    out["changed"] = true;
    out["vertices"] = vertices;
    out["uvs"] = uvs;
    out["uv2s"] = uv2s;
    out["colors"] = colors;
    out["indices"] = indices;
    out["bridges"] = bridges;
    out["edge_count"] = edge_count;
    out["bridge_count"] = bridge_count;
    out["vertex_count"] = st.last_vertex_count;
    out["rebuild_usec"] = st.last_rebuild_usec;
    return out;
}
