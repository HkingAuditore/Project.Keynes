// Included by military_core_selftest.cpp. The reference retains the former
// full scan and vector operations to compare exact order and every revision.
struct ReferenceFront {
    std::vector<uint32_t> edges;
    std::vector<uint8_t> present;
    uint64_t revision = 0;
    void update(const MilitaryCore &core, const std::vector<int32_t> &cells) {
        const int32_t count = core.terrain().cell_count;
        if (present.size() < (size_t)count * 6) present.assign((size_t)count * 6, 0);
        auto owner = [&](int32_t cell) {
            const int32_t controller = core.controller_of(cell);
            return controller >= 0 ? controller : core._last_digest.cell_owner_slot[(size_t)cell];
        };
        bool changed = false;
        for (int32_t cell : cells) {
            if (cell < 0 || cell >= count) continue;
            for (int32_t dir = 0; dir < 6; ++dir) {
                const int32_t key = cell * 6 + dir;
                const int32_t next = core.terrain().neighbors[(size_t)key];
                const int32_t a = owner(cell), b = next >= 0 ? owner(next) : -1;
                const bool front = a >= 0 && b >= 0 && a != b && core.at_war(a, b);
                if (front == (present[(size_t)key] != 0)) continue;
                present[(size_t)key] = front ? 1 : 0;
                changed = true;
                if (front) edges.push_back((uint32_t)key);
                else for (size_t i = 0; i < edges.size(); ++i) {
                    if (edges[i] != (uint32_t)key) continue;
                    edges[i] = edges.back();
                    edges.pop_back();
                    break;
                }
            }
        }
        if (changed) ++revision;
    }
    void rebuild() {
        const size_t before = edges.size();
        edges.erase(std::remove_if(edges.begin(), edges.end(), [&](uint32_t key) {
            return (size_t)key >= present.size() || !present[(size_t)key];
        }), edges.end());
        if (edges.size() != before) ++revision;
        std::sort(edges.begin(), edges.end());
    }
    bool matches(const MilitaryCore &core) const {
        return edges == core._front_edges && present == core._front_edge_set &&
               revision == core._front_revision;
    }
};

bool test_front_lifecycle(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 910), "front lifecycle fixture");
    auto &core = sim.core;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    auto &owners = sim.dg.cell_owner_slot;
    owners.assign(t.cell_count, -1);
    const auto a = cell_at(5, 5), b = t.neighbors[a * 6];
    owners[a] = 0; owners[b] = 1;
    std::vector<MilitaryIntent> out;
    core._last_digest = sim.dg;
    core.update_front_cells({a, b});
    core.run_wars(sim.dg, out);
    ST_CHECK(core.front_edges().size() == 2, "single physical contact has two map directions");
    core.set_controller(a, 1);
    ST_CHECK(core.front_edges().empty(), "changing a single controller removes both map directions");
    core.clear_controller(a);
    ST_CHECK(core.front_edges().size() == 2, "releasing occupation restores both directions");
    owners[b] = -1;
    core.run_wars(sim.dg, out);
    ST_CHECK(core.front_edges().empty(), "committed ownership alone can remove a contact");
    owners[b] = 1;
    core.run_wars(sim.dg, out);
    ST_CHECK(core.front_edges().size() == 2, "committed ownership alone can restore a contact");
    auto step = [&](int day) {
        sim.dg.day = core._last_day = day;
        core.run_wars(sim.dg, out);
    };
    const int32_t middle = t.neighbors[a * 6 + 1], far = t.neighbors[a * 6 + 2];
    owners[middle] = owners[far] = 1;
    step(1);
    ST_CHECK(core._fronts.size() == 1 && core._fronts.front().edges.size() == 3, "adjacent sides form one front");
    const auto id = core._fronts.front().id;

    MilitaryCorps row;
    row.id = core._next_corps_id++; row.country = handle_for(0);
    row.name = {65}; row.quotas = {0, 10}; core._corps.push_back(row);
    MilitaryCommand deploy;
    deploy.country = row.country; deploy.op = MCMD_CORPS_ASSIGN_FRONT;
    deploy.count = row.id; deploy.other = id; deploy.effective_day = 2;
    auto foreign = deploy; foreign.country = handle_for(1);
    ST_CHECK(!core.validate_command(foreign, sim.error) && sim.error == "corps_unknown", "foreign corps refused");
    ST_CHECK(core.validate_command(deploy, sim.error), "whole corps assignment admitted");
    {
        auto team = core;
        auto second = row; second.id = team._next_corps_id++;
        team._corps.push_back(second);
        auto batch = deploy; batch.op = MCMD_CORPS_DEPLOY_BATCH; batch.count = 0;
        batch.longs = {int64_t(row.id), int64_t(second.id)}; batch.value = 52;
        ST_CHECK(team.validate_command(batch, sim.error), "two corps deploy under one order");
        team._corps.back().closing = true;
        team.apply_command(batch, 2);
        ST_CHECK(!team._corps.front().front && !team._corps.back().front &&
            team.take_player_command_rejections().size() == 1, "last closing corps blocks whole deployment");
        team._corps.back().closing = false;
        team.apply_command(batch, 2);
        ST_CHECK(team._corps.front().front == id && team._corps.back().front == id, "whole batch assigned together");
    }
    core.apply_command(deploy, 2);
    auto recall = deploy; recall.op = MCMD_CORPS_RECALL; recall.other = 0;
    ST_CHECK(core._corps[0].front == id && core.validate_command(recall, sim.error), "deployed corps may return");
    core.apply_command(recall, 2);
    ST_CHECK(!core._corps[0].front && !core.validate_command(recall, sim.error), "recall releases assignment exactly once");
    core.apply_command(deploy, 2);
    auto order = deploy; order.op = MCMD_FRONT_SET_ORDER; order.count = 4;
    ST_CHECK(!core.validate_command(order, sim.error) && sim.error == "front_bad_order", "unknown order refused");
    for (int i = 0; i < 4; ++i) {
        order.count = i;
        ST_CHECK(core.validate_command(order, sim.error), "strategy accepted");
        core.apply_command(order, 2);
        ST_CHECK(core._fronts.front().orders[0] == i && !core._fronts.front().orders[1], "strategy affects owner only");
    }
    auto priority = order; priority.op = MCMD_FRONT_SET_SUPPLY_PRIORITY;
    priority.count = 4;
    ST_CHECK(!core.validate_command(priority, sim.error) && sim.error == "front_bad_priority", "invalid priority refused");
    priority.count = 3;
    ST_CHECK(core.validate_command(priority, sim.error), "front priority accepted");
    core.apply_command(priority, 2);
    ST_CHECK(core._fronts.front().supply_priority[0] == 3 && core._fronts.front().supply_priority[1] == 1,
        "supply priority is independent per side");
    const auto home = t.neighbors[a * 6 + 3];
    owners[home] = 0;
    sim.dg.country_capital_cell[0] = home;
    const auto unit = make_exploration_army(core, 0, home, 10);
    ST_CHECK(unit >= 0, "staffed corps for automatic orders");
    auto &formation = core._armies;
    core._corps[0].armies.push_back(core.army_handle(unit));
    {
        auto book = core;
        book._last_digest = sim.dg;
        book._corps[0].front = 0;
        book._policies[0].per_soldier_cost = 17;
        book._fronts[0].orders[0] = 0;
        book._path_daily_requests = {MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY};
        auto before = book.encode();
        const auto expanded = book._report.astar_expansions;
        book.prepare_deployment_quotes(0);
        const auto &quotes = book._corps[0].deployments;
        ST_CHECK(quotes.size() == 1 && quotes[0].front == id && quotes[0].days > 0 &&
            quotes[0].daily_rations > 0 && quotes[0].daily_cost == 170, "staffed deployment quote before assigning");
        ST_CHECK(book.encode() == before && book._path_daily_requests[0] == MILITARY_PATH_REQUESTS_PER_COUNTRY_DAY &&
            book._report.astar_expansions == expanded, "quotes never spend a real order or route budget");
        const auto predicted = quotes[0].days;
        const auto predicted_food = quotes[0].daily_rations;
        {
            auto blocked = book;
            blocked._terrain.cover[a] = 5;
            blocked.prepare_deployment_quotes(0);
            const auto &q = blocked._corps[0].deployments[0];
            ST_CHECK(q.days < 0 && q.daily_rations < 0 && std::string(q.status) == "route", "unreachable contact is not an instant arrival");
            blocked._fronts[0].orders[0] = 3;
            blocked.prepare_deployment_quotes(0);
            ST_CHECK(std::string(blocked._corps[0].deployments[0].status) == "withdraw", "withdrawing order does not quote outbound movement");
            blocked._fronts[0].last_contact--;
            blocked.prepare_deployment_quotes(0);
            ST_CHECK(blocked._corps[0].deployments.empty(), "expired contact clears quotes");
        }
        book._path_daily_requests.clear();
        book._corps[0].front = id;
        book.prepare_corps_orders(book._corps[0], sim.dg);
        std::vector<int32_t> actual;
        int32_t travel = -1;
        ST_CHECK(book.preview_path(book.army_handle(unit), book._armies.target_cell[unit], actual, travel) &&
            travel == predicted, "quote follows actual assigned path");
        for (int i = 0; i < predicted; ++i) {
            ST_CHECK(book._armies.cell[unit] != a, "no early arrival");
            book.run_movement(sim.dg);
        }
        ST_CHECK(book._armies.cell[unit] == a, "staffed corps arrives on forecast day");
        // A published boundary moves to a different side of the same cell.
        // Planning against yesterday's edges used to report CONTACT_LOST on
        // every day, even while the published front stayed continuously active.
        for (bool fighting : {false, true}) {
            auto moved = book;
            auto next = sim.dg;
            const int replacement = t.neighbors[a * 6 + 5];
            next.cell_owner_slot[b] = next.cell_owner_slot[middle] = next.cell_owner_slot[far] = -1;
            next.cell_owner_slot[replacement] = 1;
            next.day = 2;
            moved._fronts[0].orders[0] = 2;
            moved._armies.supply_ratio_q16[unit] = moved._armies.ration_ratio_q16[unit] = MILITARY_Q16;
            moved._armies.organization_q16[unit] = moved._armies.morale_q16[unit] = MILITARY_Q16;
            if (fighting) {
                moved.open_engagement(a, b, unit, 1);
                moved._engagements.back().progress_q16 = MILITARY_Q16 - 1;
            }
            const auto before_move = moved.encode();
            auto cold = moved;
            ST_CHECK(cold.restore(before_move.data(), before_move.size(), sim.error), "restore before contact moves");
            std::vector<MilitaryIntent> handoff, resumed;
            ST_CHECK(moved.step_day(2, next, {}, handoff, sim.error), "moving contact day");
            ST_CHECK(cold.step_day(2, next, {}, resumed, sim.error) && cold.encode() == moved.encode(),
                "moving contact has the same cold successor and full state");
            ST_CHECK(moved._corps[0].front == id && moved._fronts[0].last_contact == 2 &&
                moved._corps[0].activity == CORPS_ADVANCING && moved._armies.target_cell[unit] == replacement &&
                moved.controller_of(b) < 0 && (!fighting || !moved._engagements.front().active),
                "move the order with today's contact; never occupy the abandoned edge");
        }
        std::vector<MilitaryIntent> consumption;
        book.run_consumption(sim.dg, consumption);
        ST_CHECK(book._fronts[0].supply[0][MILITARY_SUPPLY_RATION].daily_need == predicted_food,
            "forecast equals actual noncombat demand after arrival");
        book.prepare_deployment_quotes(0);
        ST_CHECK(quotes.empty(), "same line is not a new assignment");
        book._corps[0].front = 0;
        book.prepare_deployment_quotes(0);
        ST_CHECK(quotes.size() == 1 && quotes[0].days == 0, "already on friendly contact");
        book._corps[0].armies.clear();
        book.prepare_deployment_quotes(0);
        ST_CHECK(quotes.size() == 1 && quotes[0].days < 0 && std::string(quotes[0].status) == "empty", "no fictitious zero day for empty corps");
        book.prepare_deployment_quotes(1);
        ST_CHECK(quotes.empty(), "no cross-country deployment forecasts");
    }
    // A nearby but flooded contact must not strand an entire deployed corps.
    {
        auto routing = core;
        auto view = sim.dg;
        const auto alternate = cell_at(9, 5);
        view.cell_owner_slot[alternate] = 0;
        view.cell_owner_slot[t.neighbors[alternate * 6]] = 1;
        routing._terrain.cover[a] = 5;
        routing._fronts[0].edges.push_back(uint32_t(alternate * 6));
        routing._fronts[0].orders[0] = 0;
        routing.prepare_corps_orders(routing._corps[0], view);
        ST_CHECK(routing._armies.target_cell[unit] == alternate && routing._path_daily_requests[0] == 1,
            "one route request chooses a reachable contact rather than the nearest blocked one");
        routing._corps[0].recalling = true;
        view.cell_owner_slot[home] = 1;
        view.cell_population[alternate] = 50;
        routing.prepare_corps_orders(routing._corps[0], view);
        ST_CHECK(routing._armies.target_cell[unit] == alternate && routing._corps[0].recalling,
            "lost capital redirects recall to a controlled populated post");
    }
    auto execute = [&](int strategy) {
        order.count = strategy; core.apply_command(order, 2);
        core.prepare_corps_orders(core._corps[0], sim.dg);
        formation.move_points_q16[unit] = MILITARY_Q16 * 16;
        core.run_movement(sim.dg);
    };
    execute(0);
    {
        auto test = core;
        auto &army = test._armies;
        army.ration_ratio_q16[unit] = army.supply_ratio_q16[unit] = MILITARY_Q16;
        army.organization_q16[unit] = army.morale_q16[unit] = MILITARY_Q16;
        MilitaryCommand stale;
        stale.country = handle_for(0); stale.army = test.army_handle(unit); stale.effective_day = 2;
        stale.count = MILITARY_STANCE_HOLD; stale.cells = {a};
        for (auto op : {MCMD_ARMY_STANCE, MCMD_ARMY_AREA_CONTROL}) {
            stale.op = op;
            ST_CHECK(!test.validate_command(stale, sim.error) && sim.error == "corps_managed_army",
                "managed formations reject competing individual posture and area orders");
        }
        stale.value = 983;
        test.apply_command(stale, 2);
        const auto rejected = test.take_player_command_rejections();
        ST_CHECK(army.area_id[unit] < 0 && rejected.size() == 1 && std::string(rejected.front().reason) == "corps_managed_army",
            "execution rejects an earlier area command after the army joined a corps");
        MilitaryArea area;
        area.id = int32_t(test._areas.size()); area.active = 1; area.owner_slot = 0; area.cells = {a};
        test._areas.push_back(area);
        army.area_id[unit] = area.id;
        army.mission[unit] = MILITARY_MISSION_AREA_CONTROL;
        auto view = sim.dg;
        view.day = 8;
        test._fronts[0].last_contact = 8;
        test._fronts[0].orders[0] = 2;
        test.prepare_corps_orders(test._corps[0], view);
        const auto target = army.target_cell[unit];
        test.run_area_missions(view);
        ST_CHECK(army.area_id[unit] < 0 && army.stance[unit] == MILITARY_STANCE_ASSAULT &&
            target >= 0 && target == army.target_cell[unit] && test._fronts[0].orders[0] == 2,
            "stale area cannot override the front's assigned approach or posture");
    }
    ST_CHECK(formation.cell[unit] == a && formation.engagement[unit] < 0, "hold deploys to own side without attacking");
    formation.supply_ratio_q16[unit] = MILITARY_Q16 / 2;
    formation.ration_ratio_q16[unit] = formation.morale_q16[unit] = formation.organization_q16[unit] = MILITARY_Q16;
    execute(1);
    ST_CHECK(core._corps[0].activity == CORPS_RECOVERING && formation.engagement[unit] < 0,
             "limited advance pauses for committed supplies");
    {
        auto test = core;
        auto &group = test._corps[0];
        test._armies.morale_q16[unit] = MILITARY_Q16 / 4;
        test.prepare_corps_orders(group, sim.dg);
        ST_CHECK(group.resume_q16 == MILITARY_Q16 * 3 / 4 && group.blocked_q16[0] == MILITARY_Q16 / 2 &&
            group.blocked_q16[1] == -1 && group.blocked_q16[2] == -1 && group.blocked_q16[3] == MILITARY_Q16 / 4,
            "decision reports supply and morale without blaming rations or organization");
        const auto paused = test.encode();
        ST_CHECK(test.restore(paused.data(), paused.size(), sim.error) && test.encode() == paused,
            "paused front persists its decision-time recovery thresholds: " + sim.error);
        auto invalid = test;
        invalid._corps[0].blocked_q16[1] = invalid._corps[0].resume_q16;
        const auto bad = invalid.encode();
        ST_CHECK(!test.restore(bad.data(), bad.size(), sim.error) && test.encode() == paused,
            "a satisfied blocker cannot be installed");
        test._armies.supply_ratio_q16[unit] = test._armies.morale_q16[unit] = MILITARY_Q16 * 3 / 4;
        test.prepare_corps_orders(test._corps[0], sim.dg);
        ST_CHECK(test._corps[0].activity == CORPS_ADVANCING && !test._corps[0].resume_q16 &&
            test._corps[0].blocked_q16[3] == -1 && test._fronts[0].orders[0] == 1,
            "unchanged limited order resumes at exact threshold, clearing stale reasons");
    }
    {
        auto focused = core;
        auto objective = deploy;
        objective.op = MCMD_FRONT_SET_OBJECTIVE;
        objective.count = a;
        ST_CHECK(!focused.validate_command(objective, sim.error) && sim.error == "front_bad_objective", "friendly objective refused");
        objective.count = int64_t(far) + (int64_t(1) << 32);
        ST_CHECK(!focused.validate_command(objective, sim.error), "landmark is not truncated into a valid contact");
        objective.count = std::max(b, far);
        ST_CHECK(focused.validate_command(objective, sim.error), "opposing landmark admitted");
        focused.apply_command(objective, 2);
        focused._fronts[0].orders[0] = 2;
        focused.prepare_corps_orders(focused._corps[0], sim.dg);
        ST_CHECK(focused._armies.target_cell[unit] == objective.count && focused._fronts[0].objective[1] < 0,
            "objective beats contact index without a unit order or opponent disclosure");
        const auto bytes = focused.encode();
        auto corrupt = focused;
        corrupt._fronts[0].objective[0] = a;
        auto bad = corrupt.encode();
        ST_CHECK(!focused.restore(bad.data(), bad.size(), sim.error) && focused.encode() == bytes,
            "wrong-side objective rejected atomically");
        ST_CHECK(focused.restore(bytes.data(), bytes.size(), sim.error) && focused.encode() == bytes, "cold objective");
        auto split = focused;
        MilitaryFront::Day report_day;
        report_day.day = split._last_day; report_day.side[0].losses = 7;
        split._fronts[0].journal.push_back(report_day);
        auto view = sim.dg;
        view.day = split._last_day = 2;
        view.cell_owner_slot[middle] = -1;
        split.run_wars(view, out);
        int retained = 0, lost = 0;
        for (const auto &child : split._fronts) {
            retained += child.objective[0] == objective.count;
            lost += child.objective_notice[0] == MilitaryFront::INVALIDATED;
        }
        ST_CHECK(retained == 1 && lost == 1, "split retains only an applicable objective");
        ST_CHECK(split._fronts.size() == 2 && split._fronts[0].id == id && split._fronts[0].journal.size() == 1 &&
            split._fronts[0].journal.front().side[0].losses == 7 && split._fronts[1].journal.empty(),
            "split keeps losses on the surviving identity rather than duplicating history");
        auto secured = focused;
        secured._last_day = 2;
        secured.set_controller(int32_t(objective.count), 0);
        secured.run_wars(view, out);
        ST_CHECK(secured._fronts[0].objective[0] == -1 && secured._fronts[0].objective_notice[0] == MilitaryFront::SECURED,
            "capture retires the objective once");
        objective.count = -1;
        focused.apply_command(objective, 2);
        ST_CHECK(focused._fronts[0].objective[0] == -1 && focused._fronts[0].orders[0] == 2, "release preserves strategy");
    }
    execute(2);
    ST_CHECK(formation.engagement[unit] >= 0 && formation.stance[unit] == MILITARY_STANCE_ASSAULT,
             "full advance opens engagement through movement, without an army command");
    execute(3);
    ST_CHECK(formation.engagement[unit] < 0 && formation.cell[unit] == home && core._corps[0].front == id,
             "ordered withdrawal returns home without disbanding or losing assignment");
    order.count = 2; core.apply_command(order, 2);
    order.country = handle_for(1); order.count = 1; core.apply_command(order, 2);
    const auto before_split = core.encode();
    MilitaryCore branch = core;
    ST_CHECK(branch.restore(before_split.data(), before_split.size(), sim.error), "load before split");
    owners[middle] = -1;
    step(2);
    {
        auto isolated = branch;
        auto defender = row;
        defender.id = isolated._next_corps_id++; defender.country = handle_for(1); defender.front = id;
        const auto member = make_exploration_army(isolated, 1, middle, 9);
        ST_CHECK(member >= 0, "split reachability fixture");
        defender.armies.push_back(isolated.army_handle(member));
        isolated._corps.push_back(defender);
        const int32_t blocked = t.neighbors[core._fronts[0].edges.front()];
        isolated._terrain.cover[blocked] = 5;
        isolated._last_day = 2;
        std::vector<MilitaryIntent> ignored;
        isolated.run_wars(sim.dg, ignored);
        ST_CHECK(isolated._corps.back().front == core._fronts[1].id && isolated._corps.back().armies == defender.armies,
            "split sends the whole corps to the reachable flank instead of the blocked primary flank");
    }
    std::vector<MilitaryIntent> replay_out;
    branch._last_day = 2;
    branch.run_wars(sim.dg, replay_out);
    ST_CHECK(branch.encode() == core.encode(), "cold split reproduces orders, membership and ids");
    ST_CHECK(core._fronts.size() == 2 && core._fronts[0].id == id && core._fronts[1].orders[0] == 2 &&
             core._fronts[1].orders[1] == 1 && core._fronts[1].supply_priority[0] == 3 &&
             core._fronts[0].supply_priority[0] == 3 && core._corps.size() == 1 && core._corps[0].front == id,
             "non-adjacent sides split; both commands inherited without cloning corps");
    core._corps[0].front = core._fronts[1].id;
    auto conflict = order;
    conflict.other = core._fronts[1].id; conflict.count = 3;
    core.apply_command(conflict, 2);
    const auto absorbed = core._fronts[1].id;
    const auto after_split = core.encode();
    ST_CHECK(branch.restore(after_split.data(), after_split.size(), sim.error), "load after split");
    const auto people = core.country_soldiers(0);
    owners[middle] = 1;
    step(3);
    branch._last_day = 3;
    branch.run_wars(sim.dg, replay_out);
    ST_CHECK(branch.encode() == core.encode() && core.country_soldiers(0) == people &&
        core._corps[0].armies.size() == 1 && core._corps[0].armies[0] == core.army_handle(unit),
        "cold merge conserves all personnel and does not clone member handles");
    ST_CHECK(core._fronts[0].orders[1] == 1 && core._fronts[0].orders[0] == 2,
        "strongest overlap retains both primary commands");
    ST_CHECK(core._fronts.size() == 1 && core._corps[0].front == id, "merge remaps whole corps");
    ST_CHECK(core._fronts[0].merged_from[1] == absorbed && !core._fronts[0].merged_from[0],
        "only the affected side receives a merge conflict notice");
    branch._fronts[0].merged_from[1] = id;
    auto bad_notice = branch.encode();
    ST_CHECK(!core.restore(bad_notice.data(), bad_notice.size(), sim.error) && core._fronts[0].merged_from[1] == absorbed,
        "self-referential merge notice rejected atomically");
    core._corps[0].front = core._next_front_id;
    const auto orphan = core.encode();
    core._corps[0].front = id;
    const auto before_load_edges = core.front_edges();
    const auto saved = core.encode();
    ST_CHECK(!core.restore(orphan.data(), orphan.size(), sim.error) && sim.error == "pkmi_corps_front_invalid" &&
             core.encode() == saved, "orphan front rejected before installing any state");
    ST_CHECK(core.restore(saved.data(), saved.size(), sim.error), "restore active front: " + sim.error);
    const auto loaded = core.encode();
    const auto mismatch = std::mismatch(saved.begin(), saved.end(), loaded.begin(), loaded.end());
    ST_CHECK(saved == loaded, "front continuation mismatch at " + std::to_string(mismatch.first - saved.begin()));
    ST_CHECK(before_load_edges.size() == 8 && core.front_edges() == before_load_edges, "four contacts including home flank survive cold load");
    core.apply_command(order, 3);
    ST_CHECK(!core._fronts[0].merged_from[1], "an explicit strategy acknowledges the merge notice");
    owners[middle] = owners[far] = owners[b] = -1;
    step(4); step(5); step(6);
    ST_CHECK(core._fronts.size() == 1 && core.front_edges().empty() && core._corps[0].front == id, "three idle grace days");
    order.effective_day = 7;
    ST_CHECK(!core.validate_command(order, sim.error) && sim.error == "front_contact_lost", "dormant front rejects commands");
    owners[b] = 1; step(7);
    ST_CHECK(core._fronts.size() == 1 && core._fronts.front().id == id, "reconnection retains id");
    owners[b] = -1; step(8); step(9); step(10); step(11);
    ST_CHECK(core._fronts.empty() && !core._corps[0].front, "expired contact releases corps");
    owners[b] = 1; step(12);
    ST_CHECK(core._fronts.size() == 1 && core._fronts.front().id > id, "expired id never reused");
    order.effective_day = 13; order.value = 42;
    core.apply_command(order, 13);
    ST_CHECK(!core._player_command_rejections.empty() && core._fronts.front().orders[1] == 0,
             "expired id refused on application; replacement receives no stale order");
    core._corps[0].front = core._fronts.front().id;
    core._wars[0].active = 0;
    core.run_wars(sim.dg, out);
    ST_CHECK(core.front_edges().empty() && core._fronts.empty() && !core._corps[0].front, "peace removes contacts without waiting for a controller change");
    return true;
}

// The stripe bench inserts wars directly, then touches only local rings. A
// ring can end at a stripe boundary without touching the opposite bank.
bool test_partial_front_refresh(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 99), "partial front fixture");
    auto &core = sim.core;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    auto &d = sim.dg;
    const int32_t a = cell_at(5, 5), b = cell_at(15, 5);
    d.cell_owner_slot.assign(t.cell_count, -1);
    d.cell_owner_slot[a] = d.cell_owner_slot[b + 1] = 0;
    d.cell_owner_slot[a + 1] = d.cell_owner_slot[b] = 1;
    core._last_digest = d;
    core.update_front_cells({a, a + 1, b});
    d.day = 1;
    core.sync_fronts(d, true);
    ST_CHECK(core._front_edges.size() == 3 && core._fronts.size() == 1 &&
             core._fronts[0].edges.size() == 1 && core._fronts[0].edges[0] == uint32_t(a * 6),
             "defender-only side stays on map, not in connected fronts");
    const auto id = core._fronts[0].id, revision = core._front_revision;
    const auto edges = core._front_edges;
    const auto rows = core.report().front_position_rows;
    d.day = 2;
    core.sync_fronts(d, true);
    ST_CHECK(core.report().front_position_rows == rows && core._front_edges == edges &&
             core._front_revision == revision && core._fronts.size() == 1 &&
             core._fronts[0].id == id && core._fronts[0].last_contact == d.day,
             "unchanged asymmetric contacts advance without reindexing");
    core.update_front_cells({b + 1});
    d.day = 3;
    core.sync_fronts(d, true);
    ST_CHECK(core._fronts.size() == 2 && core._fronts[0].id == id &&
             core._fronts[1].edges.size() == 1 && core._fronts[1].edges[0] == uint32_t((b + 1) * 6 + 3),
             "new attacker side forces discovery");
    return true;
}

// Alternate overlapping worlds on one thread. Adjacent sides of different
// wars must not join, and ties must retain deterministic identity.
bool test_front_side_index(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 910), "side-index fixture");
    const int center = cell_at(5, 5);
    const uint32_t key = uint32_t(center * 6);
    auto &owners = sim.dg.cell_owner_slot;
    owners.assign(t.cell_count, -1);
    owners[center] = 0;
    std::vector<MilitaryIntent> out;
    for (int sample = 0; sample < 2; ++sample) {
        auto world = sim.core;
        for (int opponent : {1, 2}) {
            MilitaryWar war;
            war.id = opponent; war.active = 1; war.attacker_slot = 0; war.defender_slot = opponent;
            war.attacker_handle = handle_for(0); war.defender_handle = handle_for(opponent);
            world._wars.push_back(war);
        }
        for (int dir = 0; dir < 6; ++dir) owners[t.neighbors[key + dir]] = 1 + ((dir + sample) % 2);
        sim.dg.day = world._last_day = 1;
        world.run_wars(sim.dg, out);
        ST_CHECK(world._fronts.size() == 6, "alternating enemies share vertices but not a front");
        for (int i = 0; i < 6; ++i) {
            const auto &line = world._fronts[i];
            ST_CHECK(line.edges.size() == 1 && line.edges[0] == key + i && line.war == 1 + ((i + sample) % 2),
                "same-thread worlds retain canonical side ordering and their own wars");
        }
        const auto donor = world._fronts[0].id;
        world._fronts[0].orders[0] = 2;
        owners[t.neighbors[key + 1]] = owners[t.neighbors[key]];
        sim.dg.day = world._last_day = 2;
        world.run_wars(sim.dg, out);
        const auto &merged = world._fronts[0];
        ST_CHECK(merged.id == donor && merged.orders[0] == 2 && merged.edges.size() == 3 && merged.edges[0] == key &&
            merged.edges[1] == key + 1 && merged.edges[2] == key + 2, "equal-score merge retains lowest existing identity and order");
    }
    return true;
}

bool test_performance_front(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 2026111501), "front position fixture");
    auto &core = sim.core;
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    core._last_digest = sim.dg;
    std::vector<int32_t> all;
    for (int32_t cell = 0; cell < t.cell_count; ++cell) {
        core._last_digest.cell_owner_slot[(size_t)cell] = cell % 2;
        all.push_back(cell);
    }
    ReferenceFront reference;
    reference.update(core, all);
    core.update_front_cells(all);
    ST_CHECK(reference.matches(core) && !core._front_edges.empty(), "front initial order and revision");
    for (int32_t step = 0; step < 180; ++step) {
        const int32_t cell = (step * 29) % t.cell_count;
        core._cell_controller[(size_t)cell] = (step / 11) % 2;
        const std::vector<int32_t> touched{cell, -1, (cell + 1) % t.cell_count, cell, t.cell_count};
        reference.update(core, touched);
        core.update_front_cells(touched);
        ST_CHECK(reference.matches(core), "front swap-pop order and per-call revision match scan");
        if (step % 7 == 0) {
            reference.rebuild();
            core.front_rebuild(sim.dg);
            ST_CHECK(reference.matches(core), "front daily sort preserves subsequent position lookup");
        }
    }
    ST_CHECK(core.report().front_position_lookups > 0 &&
                 core.report().front_removal_fallback_rows == 0,
             "unique front removals do not scan the edge vector");
    // Front arrays are not saved. Nevertheless keep the historical behavior
    // for duplicate/stale derived rows, including removing only the first hit.
    const uint32_t repeated = core._front_edges.front();
    uint32_t retained_duplicate = repeated;
    for (uint32_t key : core._front_edges) if (key / 6 != repeated / 6) {
        retained_duplicate = key;
        break;
    }
    core._front_edges.push_back(repeated);
    core._front_edges.push_back(retained_duplicate);
    core._front_edges.push_back((uint32_t)t.cell_count * 6 + 1);
    core._front_edge_pos.clear();
    reference.edges = core._front_edges;
    const int32_t cell = (int32_t)repeated / 6;
    const int32_t next = t.neighbors[repeated];
    core._cell_controller[(size_t)cell] = core.controller_of(next) >= 0 ?
        core.controller_of(next) : core._last_digest.cell_owner_slot[(size_t)next];
    reference.update(core, {cell}); core.update_front_cells({cell});
    ST_CHECK(reference.matches(core) && core.report().front_removal_fallback_rows > 0,
             "duplicate front removes first matching row with original swap-pop");
    reference.rebuild(); core.front_rebuild(sim.dg);
    ST_CHECK(reference.matches(core) &&
                 std::count(core._front_edges.begin(), core._front_edges.end(), retained_duplicate) == 2,
             "front compaction drops stale rows without deduplicating active keys");
    const auto bytes = core.encode();
    auto invalid = bytes; invalid[0] ^= 1;
    const auto positions = core._front_edge_pos;
    ST_CHECK(!core.restore(invalid.data(), invalid.size(), sim.error) &&
                 positions == core._front_edge_pos && reference.matches(core),
             "failed restore leaves front position index untouched");
    ST_CHECK(core.restore(bytes.data(), bytes.size(), sim.error) && core.encode() == bytes &&
                 core._front_edges.empty() && core._front_edge_pos.empty(),
             "successful restore preserves bytes and discards front positions");
    core.update_front_cells({0, 1});
    ST_CHECK(core.set_terrain(t, sim.error) && core._front_edge_pos.empty() && core._front_edges.empty(),
             "same-topology terrain refresh clears front positions");
    core.reset_state();
    ST_CHECK(core._front_edge_pos.empty(), "reset clears front positions");
    return true;
}

int64_t reference_garrison_heads(const MilitaryCore &core, int32_t cell, int32_t owner) {
    int64_t heads = 0;
    for (size_t i = 0; i < core._lots.active.size(); ++i) {
        if (core._lots.active[i] && core._lots.location_kind[i] == MILITARY_LOT_GARRISON &&
            core._lots.location[i] == cell && (owner < 0 || core._lots.country_slot[i] == owner))
            heads += core._lots.count[i];
    }
    return heads;
}

bool test_performance_garrison(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 2026111502), "garrison index fixture");
    auto &core = sim.core;
    const int32_t cell = 9;
    const int32_t a = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 0, 0, 256);
    const int32_t b = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 1, 0, 256);
    const int32_t retired = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 0, 1, 256);
    core._lots.count[(size_t)a] = 7; core._lots.count[(size_t)b] = 13;
    core._lots.active[(size_t)retired] = 0;
    core._lots.count[(size_t)retired] = 99;
    core._lots.free_list.push_back(retired);
    const int32_t army = core.create_army(0, cell);
    for (int32_t i = 0; i < 50; ++i) {
        const int32_t row = core.lot_find_or_create(MILITARY_LOT_ARMY, army, 0, 0, (int16_t)(256 + 32 * i));
        core._lots.count[(size_t)row] = 100;
    }
    const int32_t inactive = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 0, 1, 4096);
    core._lots.active[(size_t)inactive] = 0;
    core._lots.count[(size_t)inactive] = 99;
    core._lots.free_list.push_back(inactive);
    core._report = MilitaryReport();
    const auto bytes = core.encode();
    for (int32_t owner : {-1, 0, 1, 2})
        ST_CHECK(core.garrison_heads_at(cell, owner) == reference_garrison_heads(core, cell, owner),
                 "indexed garrison keeps owner active kind location filters and sum");
    ST_CHECK(core.report().garrison_scan_fallbacks == 0 && core.report().garrison_lots_visited <= 12 &&
                 core.encode() == bytes,
             "garrison query visits only cell rows without changing continuation bytes");
    ST_CHECK(core.garrison_heads_at(cell + 1, -1) == 0 &&
                 core.report().garrison_lots_visited <= 12, "empty cell visits no unrelated army lots");
    core._lots.count[(size_t)a] = -7;
    ST_CHECK(core.garrison_heads_at(cell, -1) == 6, "garrison sum does not add a positive-count filter");
    core._lots.count[(size_t)a] = 7;
    // Accepted PKMI permits missing membership and a linked row whose actual
    // location differs. Queries must still scan them and must not repair bytes.
    for (int32_t mode = 0; mode < 3; ++mode) {
        ST_CHECK(core.restore(bytes.data(), bytes.size(), sim.error), "garrison restore complete lists");
        if (mode == 0) military_lot_index_unlink(core, a);
        if (mode == 1) core._lots.location[(size_t)a] = cell + 1;
        if (mode == 2) core._lot_index_ok = false;
        const auto legacy = core.encode();
        ST_CHECK(core.restore(legacy.data(), legacy.size(), sim.error), "incomplete garrison index remains accepted");
        for (int32_t target : {cell, cell + 1})
            ST_CHECK(core.garrison_heads_at(target, -1) == reference_garrison_heads(core, target, -1),
                     "accepted incomplete continuation retains full-scan answer");
        ST_CHECK(core.report().garrison_scan_fallbacks == 2 && core.encode() == legacy,
                 "fallback leaves incomplete saved index byte-for-byte unchanged");
        military_lot_index_rebuild(core);
        core._report = MilitaryReport();
        ST_CHECK(core.garrison_heads_at(cell, -1) == reference_garrison_heads(core, cell, -1) &&
                     core.report().garrison_scan_fallbacks == 0,
                 "existing index rebuild restores complete lookup after slot/location changes");
    }
    core.reset_state();
    ST_CHECK(!core._lot_garrison_lookup_complete, "reset discards garrison completeness proof");
    return true;
}

bool test_performance_garrison_candidates(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 2026111503), "garrison candidates fixture");
    auto &core = sim.core;
    for (int32_t cell : {19, 5, 29, 5}) {
        const int32_t row = core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, cell % 3, 0, 256);
        core._lots.count[(size_t)row] = 10;
    }
    const auto complete = core.encode();
    std::vector<int32_t> actual, expected;
    auto dense_candidates = [&]() {
        expected.clear();
        for (size_t cell = 0; cell < core._lot_cell_head.size(); ++cell)
            if (core._lot_cell_head[cell] >= 0) expected.push_back((int32_t)cell);
    };
    for (int32_t mode = 0; mode < 3; ++mode) {
        ST_CHECK(core.restore(complete.data(), complete.size(), sim.error), "garrison candidates restore");
        const int32_t row = core._lot_cell_head[19];
        if (mode == 1) {
            core._lots.active[(size_t)row] = 0;
            core._lots.free_list.push_back(row);
        }
        if (mode == 2) core._lots.location[(size_t)row] = 31;
        const auto continuation = core.encode();
        ST_CHECK(core.restore(continuation.data(), continuation.size(), sim.error),
                 "inactive or misplaced linked garrison continuation remains accepted");
        dense_candidates();
        ST_CHECK(military_garrison_candidate_cells(core, actual) && actual == expected &&
                     actual == std::vector<int32_t>({5, 19, 29}) && core.encode() == continuation,
                 "sparse candidates retain every nonempty head in ascending cell order");
    }
    core._lot_index_ok = false;
    const auto lazy = core.encode();
    ST_CHECK(!military_garrison_candidate_cells(core, actual) && core.encode() == lazy,
             "unready candidate query preserves original lazy-rebuild timing");
    ST_CHECK(core.restore(complete.data(), complete.size(), sim.error), "candidate malformed-shape fixture");
    core._lot_cell_head.pop_back();
    ST_CHECK(!military_garrison_candidate_cells(core, actual), "candidate shape mismatch retains dense pass");
    // A false saved index may still have heads. The original dense pass first
    // rebuilds at the first nonempty old head, so newly discovered earlier cells
    // are intentionally not revisited during that call.
    Sim lazy_sim;
    ST_CHECK(lazy_sim.init(t, 2026111504), "candidate lazy procurement fixture");
    auto &lazy_core = lazy_sim.core;
    std::fill(lazy_sim.dg.cell_owner_slot.begin(), lazy_sim.dg.cell_owner_slot.end(), 0);
    lazy_sim.dg.market_cell = {2, 5}; lazy_sim.dg.market_good = {0, 0};
    lazy_sim.dg.market_sellable = {1000000, 1000000}; lazy_sim.dg.market_price = {1000, 1000};
    for (int32_t cell : {2, 5}) {
        const int32_t row = lazy_core.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 0, 0, 256);
        lazy_core._lots.count[(size_t)row] = 10;
    }
    lazy_core._lot_cell_head[2] = -1;
    lazy_core._lot_index_ok = false;
    const auto legacy = lazy_core.encode();
    ST_CHECK(lazy_core.restore(legacy.data(), legacy.size(), lazy_sim.error), "lazy procurement continuation accepted");
    std::vector<MilitaryIntent> out;
    lazy_core.run_procurement(lazy_sim.dg, out);
    bool later_purchased = false, earlier_purchased = false;
    for (const auto &purchase : lazy_core._purchase_orders) {
        later_purchased |= purchase.dest == 5;
        earlier_purchased |= purchase.dest == 2;
    }
    ST_CHECK(later_purchased && !earlier_purchased && lazy_core._lot_index_ok,
             "lazy procurement still skips cells discovered before the first old nonempty head");
    return true;
}

bool test_front_open_and_merge_by_corps_move(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 20261222), "corps open/merge front fixture");
    auto &core = sim.core;
    auto &d = sim.dg;
    // Country 0 holds row 4, cols 2..4; Country 1 holds row 5, cols 2..10 (contiguous enemy strip).
    // Initial border is ONLY between (2..4, 4) and (2..4, 5) -> 1 front (F1).
    // Row 4 cols 5..10 are unowned land, so a corps can march around to (8, 4) and engage (8, 5)
    // to open a disconnected second front (F2) in the SAME war.
    d.cell_owner_slot.assign(t.cell_count, -1);
    for (int col = 2; col <= 4; ++col) d.cell_owner_slot[cell_at(col, 4)] = 0;
    for (int col = 2; col <= 10; ++col) {
        d.cell_owner_slot[cell_at(col, 5)] = 1;
        d.cell_owner_slot[cell_at(col, 6)] = 1;
    }
    d.country_capital_cell[0] = cell_at(3, 4);
    d.country_capital_cell[1] = cell_at(6, 6);
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    std::vector<MilitaryIntent> out;
    d.day = core._last_day = 1;
    core.run_wars(d, out);
    ST_CHECK(core._fronts.size() == 1, "initial war has one contiguous front");
    const uint64_t f1_id = core._fronts.front().id;

    // Two corps: corps 1 guards F1; corps 2 is ordered via MCMD_CORPS_MOVE to engage disconnected (8, 5).
    const int32_t u1 = make_exploration_army(core, 0, cell_at(3, 4), 10);
    const int32_t u2 = make_exploration_army(core, 0, cell_at(4, 4), 15);
    ST_CHECK(u1 >= 0 && u2 >= 0, "two corps formations created");
    MilitaryCorps c1, c2;
    c1.id = core._next_corps_id++; c1.country = handle_for(0); c1.front = f1_id;
    c1.quotas = {0, 10}; c1.armies = {core.army_handle(u1)};
    c2.id = core._next_corps_id++; c2.country = handle_for(0); c2.front = 0;
    c2.quotas = {0, 15}; c2.armies = {core.army_handle(u2)};
    core._corps.push_back(c1);
    core._corps.push_back(c2);

    const int32_t flank_target = cell_at(8, 5);
    MilitaryCommand move;
    move.op = MCMD_CORPS_MOVE;
    move.country = handle_for(0);
    move.other = c2.id;
    move.cell = flank_target;
    move.effective_day = 2;
    ST_CHECK(core.validate_command(move, sim.error), "wartime corps.move to disconnected hostile cell admitted: " + sim.error);
    core.apply_command(move, 2);
    ST_CHECK(core._armies.target_cell[u2] == flank_target && core._armies.path_len[u2] > 0 &&
             core._armies.stance[u2] == MILITARY_STANCE_ADVANCE,
             "corps.move plans safe bypass route and sets advance stance");

    // Verify route does not step onto any hostile cell before the final step.
    for (int32_t k = 0; k + 1 < core._armies.path_len[u2]; ++k) {
        const int32_t step_cell = core._path_cells[core._armies.path_offset[u2] + k];
        ST_CHECK(d.cell_owner_slot[step_cell] != 1, "bypass path avoids hostile cells before target");
    }

    // Advance days until corps 2 engages flank_target.
    bool opened_second_front = false;
    uint64_t f2_id = 0;
    for (int day = 2; day <= 30; ++day) {
        d.day = day;
        core._armies.supply_ratio_q16[u2] = core._armies.ration_ratio_q16[u2] = MILITARY_Q16;
        core._armies.organization_q16[u2] = core._armies.morale_q16[u2] = MILITARY_Q16;
        std::vector<MilitaryIntent> step_out;
        ST_CHECK(core.step_day(day, d, {}, step_out, sim.error), "step day " + std::to_string(day) + ": " + sim.error);
        if (core._fronts.size() == 2) {
            opened_second_front = true;
            for (const auto &f : core._fronts) {
                if (f.id != f1_id) f2_id = f.id;
            }
            break;
        }
    }
    ST_CHECK(opened_second_front && f2_id != 0, "engaging disconnected hostile cell opens a second front in the same war");
    ST_CHECK(core._corps[0].front == f1_id && core._corps[1].front == f2_id,
             "engaging corps automatically binds to newly opened front");
    const auto f2_it = std::find_if(core._fronts.begin(), core._fronts.end(),
                                    [f2_id](const auto &f) { return f.id == f2_id; });
    ST_CHECK(f2_it != core._fronts.end() && f2_it->war == war.id && f2_it->orders[0] == 1,
             "new front belongs to same war and starts with advancing order");

    // PKMI save/restore round-trip while engagement-backed front is active.
    const auto saved = core.encode();
    MilitaryCore cold = core;
    ST_CHECK(cold.restore(saved.data(), saved.size(), sim.error) && cold.encode() == saved,
             "engagement-backed second front round-trips cleanly through PKMI");

    // Next day must keep the engagement/front alive (not closed by prepare_corps_orders).
    d.day = core.last_day() + 1;
    std::vector<MilitaryIntent> next_out;
    ST_CHECK(core.step_day(d.day, d, {}, next_out, sim.error) && core._fronts.size() == 2 &&
             core._corps[1].front == f2_id,
             "second front and corps binding persist across the following day");

    // Capture the intervening cells between F1 and F2 so the two fronts meet and merge.
    for (int col = 4; col <= 8; ++col) core.set_controller(cell_at(col, 5), 0);
    d.day = core.last_day() + 1;
    next_out.clear();
    ST_CHECK(core.step_day(d.day, d, {}, next_out, sim.error), "merge step day");
    ST_CHECK(core._fronts.size() == 1 && core._corps[0].front == core._fronts[0].id &&
             core._corps[1].front == core._fronts[0].id,
             "meeting fronts merge into one front and consolidate both corps (fronts=" +
             std::to_string(core._fronts.size()) + ")");
    return true;
}
