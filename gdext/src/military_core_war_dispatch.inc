// Called after contact inheritance and before corps movement. Only the assigned
// side delegates its orders. Manual deployments retain their line until it ends.
void MilitaryCore::release_war_corps() {
    for (auto &g : _corps) if (g.assigned_war) {
        const auto *war = find_war_const(g.assigned_war);
        if (war && war->active && !g.closing && !g.recalling) {
            if (!g.front) g.manual_front = false;
            continue;
        }
        g.assigned_war = 0;
        g.manual_front = false;
        g.front = g.opening = 0;
        g.recalling = !g.closing;
    }
}

void MilitaryCore::dispatch_war_corps(const MilitaryWorldDigest &d) {
    if (std::none_of(_corps.begin(), _corps.end(), [](const auto &g) { return g.assigned_war; })) return;
    std::map<std::pair<int32_t, uint64_t>, std::vector<MilitaryCorps *>> groups;
    for (auto &g : _corps) if (g.assigned_war) groups[{g.assigned_war, g.country}].push_back(&g);
    for (const auto &[key, roster] : groups) {
        const auto &war = *find_war_const(key.first);
        const int side = key.second == war.attacker_handle ? 0 : 1;
        const int us = side ? war.defender_slot : war.attacker_slot;
        const auto strategy = war.strategy[side];
        struct Target {
            const MilitaryFront *line;
            MilitaryFrontAssessment view;
            int64_t heads = 0;
            int units = 0;
        };
        std::vector<Target> targets;
        std::vector<uint8_t> sight;
        for (auto &f : _fronts) {
            if (f.war != war.id || f.edges.empty() || f.last_contact < d.day - 1) continue;
            if (sight.empty()) fill_military_sight(us, sight);
            auto view = assess_front(f, side, sight, 1, false);
            if (!f.manual_order[side]) {
                int order = 0;
                if (strategy == 3) order = 2;
                else if (strategy == 2) order = view.verdict >= FRONT_AHEAD ? 2 : 1;
                else if (strategy == 1 && (view.verdict >= FRONT_AHEAD ||
                        (!side && (view.verdict == FRONT_EVEN || view.verdict == FRONT_UNKNOWN)))) order = 1;
                if (strategy < 3 && order && ration_pressure(f, side, d.day - 1)) --order;
                f.orders[side] = uint8_t(order);
            }
            if (f.orders[side] != 3) targets.push_back({&f, view});
        }
        std::vector<MilitaryCorps *> available;
        for (auto *g : roster) {
            if (!strategy && g->opening) g->opening = 0;
            if (!g->manual_front && (g->activity == CORPS_NO_ROUTE || g->activity == CORPS_CONTACT_LOST)) {
                g->front = g->opening = 0;
            }
            int s = -1;
            if (g->armies.empty() || !resolve_army(g->armies.front(), s)) continue;
            if (g->front) {
                for (auto &t : targets) if (t.line->id == g->front) {
                    t.heads += _armies.cached_headcount[s];
                    ++t.units;
                }
            } else if (!idle_corps_error(*g)) {
                if (g->activity != CORPS_NO_ROUTE || d.day % 7 == int64_t(g->id % 7)) available.push_back(g);
            }
        }
        // Once a week a stationary surplus formation can cover a new gap.
        // Keep the last defender, engaged troops and all player locks in place.
        if (d.day % 7 == war.id % 7 && targets.size() > 1) {
            for (auto *g : roster) {
                if (!g->manual_front && g->front && g->activity == CORPS_HOLDING && g->returns.empty())
                    available.push_back(g);
            }
        }
        std::vector<MilitaryBorderSegment> segments;
        bool scanned = false;
        int searches = 64;
        // Rotate search priority by day so a fixed search budget also serves later corps.
        if (!available.empty()) std::rotate(available.begin(), available.begin() + d.day % available.size(), available.end());
        for (auto *g : available) {
            int s = -1;
            if (!resolve_army(g->armies.front(), s)) continue;
            const int here = _armies.cell[s];
            Target *source = nullptr;
            if (g->front) {
                for (auto &t : targets) if (t.line->id == g->front) source = &t;
                if (!source || source->units <= 1 || _armies.engagement[s] >= 0 || army_lane_pending(s)) continue;
            } else g->activity = CORPS_IDLE;
            // Commit each selection before ranking the next corps. A full line
            // can still receive reserves when it is losing or under assault.
            std::vector<std::tuple<int, int, int, uint64_t, Target *>> choices;
            for (auto &t : targets) {
                if (source && t.units) continue;
                const auto &v = t.view;
                const bool threatened = v.verdict == FRONT_WEAK || v.verdict == FRONT_BEHIND;
                if (t.units && strategy < 3 && !threatened && v.width && t.heads >= v.width) continue;
                int distance = INT32_MAX;
                for (auto edge : t.line->edges) distance = std::min(distance,
                    cell_distance(here, side ? _terrain.neighbors[edge] : int32_t(edge / 6)));
                choices.emplace_back(!t.units ? 0 : threatened ? 1 : 2, t.units, distance, t.line->id, &t);
            }
            std::sort(choices.begin(), choices.end());
            for (auto &choice : choices) {
                auto &t = *std::get<4>(choice);
                auto goals = front_approach(*t.line, war, !side, d).destinations;
                if (goals.empty()) continue;
                if (!std::binary_search(goals.begin(), goals.end(), here)) {
                    if (searches <= 0) { g->activity = CORPS_PLANNING; break; }
                    std::vector<int32_t> route;
                    if (!find_path(s, goals.front(), d, route, true, &goals, &searches, false, true)) continue;
                }
                if (source) {
                    --source->units;
                    source->heads -= _armies.cached_headcount[s];
                    _armies.move_points_q16[s] = 0;
                }
                g->front = t.line->id;
                ++t.units;
                t.heads += _armies.cached_headcount[s];
                break;
            }
            if (g->front || g->activity == CORPS_PLANNING) continue;
            if (!choices.empty()) g->activity = CORPS_NO_ROUTE;
            if (!strategy || (!targets.empty() && choices.empty() && strategy == 1)) continue;
            if (!scanned) { segments = border_segments(war, us, d); scanned = true; }
            std::vector<std::pair<int, int64_t>> offers;
            for (const auto &seg : segments) {
                if (std::any_of(roster.begin(), roster.end(), [&](auto *other) { return other->opening == seg.id(); })) continue;
                offers.emplace_back(cell_distance(here, seg.cells.front()), seg.id());
            }
            std::sort(offers.begin(), offers.end());
            if (segments.empty() && targets.empty()) g->activity = CORPS_NO_ROUTE;
            for (auto offer : offers) {
                g->opening = offer.second;
                g->activity = plan_opening(*g, d);
                if (g->activity != CORPS_NO_ROUTE) break;
                g->opening = 0;
            }
        }
    }
}
