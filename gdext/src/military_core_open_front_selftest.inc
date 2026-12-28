// Idle corps opening fronts: overland, by sea, across a friend, and when it cannot.
bool test_front_open_and_merge(const MilitaryTerrainInput &t, std::string &report) {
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
    const int32_t u2 = make_exploration_army(core, 0, cell_at(8, 3), 15);
    ST_CHECK(u1 >= 0 && u2 >= 0, "two corps formations created");
    MilitaryCorps c1, c2;
    c1.id = core._next_corps_id++; c1.country = handle_for(0); c1.front = f1_id;
    c1.quotas = {0, 10}; c1.armies = {core.army_handle(u1)};
    c2.id = core._next_corps_id++; c2.country = handle_for(0); c2.front = 0;
    c2.quotas = {0, 15}; c2.armies = {core.army_handle(u2)};
    core._corps.push_back(c1);
    core._corps.push_back(c2);

    // The strip continues past the first front. Explored borders only.
    core.set_exploration_view(0, std::vector<uint8_t>(t.cell_count, 1).data(), t.cell_count, 1, 1);
    auto stretches = core.border_segments(core._wars.front(), 0, d);
    std::set<int32_t> offered;
    size_t listed = 0;
    for (const auto &row : stretches) { offered.insert(row.cells.begin(), row.cells.end()); listed += row.cells.size(); }
    ST_CHECK(listed == offered.size() && listed <= 17 && !offered.count(cell_at(3, 5)) && offered.count(cell_at(8, 5)),
        "the open border is cut into separate stretches, without the part already under attack");
    std::stable_partition(stretches.begin(), stretches.end(), [&](const auto &row) {
        return std::binary_search(row.cells.begin(), row.cells.end(), cell_at(8, 5)); });
    core.set_exploration_view(0, std::vector<uint8_t>(t.cell_count, 0).data(), t.cell_count, 1, 2);
    ST_CHECK(core.border_segments(core._wars.front(), 0, d).empty(), "unexplored borders are not offered to the player");
    core.set_exploration_view(0, std::vector<uint8_t>(t.cell_count, 1).data(), t.cell_count, 1, 3);
    MilitaryCommand move;
    move.op = MCMD_CORPS_OPEN_FRONT;
    move.country = handle_for(0);
    move.other = c2.id;
    move.count = stretches[0].id();
    move.effective_day = 2;
    const auto refused = [&](auto change) {
        auto bad = move;
        change(bad);
        const auto before = core.encode();
        const bool accepted = core.validate_command(bad, sim.error);
        return accepted || core.encode() != before ? std::string("accepted") : sim.error;
    };
    ST_CHECK(refused([&](auto &c) { c.other = c1.id; }) == "corps_deployed", "a corps on a front must be recalled first");
    ST_CHECK(refused([&](auto &c) { c.other = 999; }) == "corps_unknown", "unknown corps refused");
    ST_CHECK(refused([&](auto &c) { c.country = handle_for(1); }) == "corps_unknown", "another country's corps refused");
    ST_CHECK(refused([&](auto &c) { c.count = int64_t(9) << 32 | cell_at(8, 5); }) == "war_not_found", "unknown war refused");
    ST_CHECK(refused([&](auto &c) { c.count = int64_t(1) << 32 | cell_at(3, 5); }) == "front_segment_gone", "a border that is already a front refused");
    ST_CHECK(refused([&](auto &c) { c.count = int64_t(1) << 32 | cell_at(20, 5); }) == "front_segment_gone", "a place that is no border refused");
    ST_CHECK(refused([&](auto &c) { c.cells = {1}; }) == "corps_bad_order", "hex lists refused");
    // Deployed corps (c1) cannot take field orders; unassigned corps (c2) remain
    // free to manoeuvre in wartime until assigned to a front or opening one.
    for (auto op : {MCMD_CORPS_MOVE, MCMD_CORPS_HOLD, MCMD_CORPS_STOP, MCMD_CORPS_EXPLORE, MCMD_CORPS_SPLIT, MCMD_CORPS_MERGE})
        ST_CHECK(refused([&](auto &c) { c.op = op; c.other = c1.id; c.cell = cell_at(8, 5); c.radius = 1; c.count = op == MCMD_CORPS_SPLIT ? 1 : op == MCMD_CORPS_MERGE ? int64_t(c2.id) : 0; }) ==
            "front_command_required", "deployed corps refuses hex-level order in wartime");
    {
        MilitaryCommand free_move = move;
        free_move.op = MCMD_CORPS_MOVE;
        free_move.cell = cell_at(5, 5);
        free_move.count = 0;
        ST_CHECK(core.validate_command(free_move, sim.error), "unassigned corps may take field orders in wartime: " + sim.error);
    }
    ST_CHECK(core.validate_command(move, sim.error), "an idle corps may open a new front: " + sim.error);
    core.apply_command(move, 2);
    for (auto op : {MCMD_CORPS_MOVE, MCMD_CORPS_HOLD, MCMD_CORPS_STOP, MCMD_CORPS_EXPLORE, MCMD_CORPS_SPLIT, MCMD_CORPS_MERGE})
        ST_CHECK(refused([&](auto &c) { c.op = op; c.cell = cell_at(8, 5); c.radius = 1; c.count = op == MCMD_CORPS_SPLIT ? 1 : op == MCMD_CORPS_MERGE ? int64_t(c1.id) : 0; }) ==
            "front_command_required", "corps opening a front refuses hex-level order");
    const int32_t flank_target = core._armies.target_cell[u2];
    ST_CHECK(core._corps[1].opening == move.count && core._armies.path_len[u2] > 0 &&
             std::binary_search(stretches[0].cells.begin(), stretches[0].cells.end(), flank_target),
             "the staff picks the route and the landing point");
    {
        const auto bytes = core.encode();
        auto cold = core;
        ST_CHECK(cold.restore(bytes.data(), bytes.size(), sim.error) && cold._corps[1].opening == move.count &&
            cold.encode() == bytes && cold.state_hash() == core.state_hash(), "the march survives a load: " + sim.error);
        for (int64_t forged : {int64_t(-1), int64_t(5), int64_t(1) << 32 | t.cell_count}) {
            auto bad = core;
            bad._corps[1].opening = forged;
            const auto wire = bad.encode();
            ST_CHECK(!cold.restore(wire.data(), wire.size(), sim.error) && cold.encode() == bytes, "forged march refused");
        }
        auto both = core;
        both._corps[1].front = f1_id;
        const auto wire = both.encode();
        ST_CHECK(!cold.restore(wire.data(), wire.size(), sim.error) && cold.encode() == bytes, "a corps cannot hold one front and march to another");
    }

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
    ST_CHECK(core._corps[0].front == f1_id && core._corps[1].front == f2_id && !core._corps[1].opening,
             "engaging corps automatically binds to newly opened front");
    const auto f2_it = std::find_if(core._fronts.begin(), core._fronts.end(),
                                    [f2_id](const auto &f) { return f.id == f2_id; });
    ST_CHECK(f2_it != core._fronts.end() && f2_it->war == war.id && f2_it->orders[0] == 1,
             "new front belongs to same war and starts with advancing order");

    {   // Both on the same line. Keep the lock, then release a spare on weekly review.
        auto plan = core;
        auto view = d;
        view.day -= (view.day - war.id) % 7;
        for (auto &group : plan._corps) {
            group.assigned_war = war.id;
            group.front = f2_id;
            group.manual_front = true;
            group.activity = CORPS_HOLDING;
        }
        plan.dispatch_war_corps(view);
        ST_CHECK(plan._corps[0].front == f2_id, "a locked reserve stays put");
        plan._corps[0].manual_front = false;
        plan.dispatch_war_corps(view);
        ST_CHECK(plan._corps[0].front == f1_id && plan._corps[1].front == f2_id,
            "weekly review covers the empty line without abandoning the other");
    }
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

namespace {
// Country 0 lives on row 4, the enemy on rows 8 and 9, nobody in between.
struct OpenFrontWorld {
    Sim sim;
    int32_t army = -1;
    MilitaryCommand order;
    bool init(const MilitaryTerrainInput &t, bool sea) {
        if (!(sea ? sim.init(t, 88001, make_naval_catalog()) : sim.init(t, 88001))) return false;
        auto &core = sim.core;
        auto &d = sim.dg;
        d.cell_owner_slot.assign(t.cell_count, -1);
        for (int col = 2; col <= 6; ++col) d.cell_owner_slot[cell_at(col, 4)] = 0;
        for (int row : {8, 9}) for (int col = 2; col <= 6; ++col) d.cell_owner_slot[cell_at(col, row)] = 1;
        d.country_capital_cell[0] = cell_at(4, 4);
        d.country_capital_cell[1] = cell_at(4, 9);
        d.country_unlock_bits.assign(d.country_capacity, sea ? kShallowUnlock : 0ull);
        MilitaryWar war;
        war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
        war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
        core._wars.push_back(war);
        army = make_exploration_army(core, 0, cell_at(4, 4), 200);
        MilitaryCorps corps;
        corps.id = core._next_corps_id++; corps.country = handle_for(0);
        corps.quotas = {0, 200}; corps.armies = {core.army_handle(army)};
        core._corps.push_back(corps);
        d.day = core._last_day = 1;
        core._last_digest = d;
        core.set_exploration_view(0, std::vector<uint8_t>(t.cell_count, 1).data(), t.cell_count, 1, 1);
        const auto rows = core.border_segments(core._wars.front(), 0, d);
        if (rows.empty()) { sim.error = "no stretch"; return false; }
        order.op = MCMD_CORPS_OPEN_FRONT; order.country = handle_for(0); order.other = 1;
        order.count = rows[0].id(); order.effective_day = 2; order.value = 77;
        return true;
    }
    bool day() {
        auto &a = sim.core._armies;
        a.supply_ratio_q16[army] = a.ration_ratio_q16[army] = a.organization_q16[army] = a.morale_q16[army] = MILITARY_Q16;
        sim.dg.day = sim.core._last_day + 1;
        std::vector<MilitaryIntent> out;
        return sim.core.step_day(sim.dg.day, sim.dg, {}, out, sim.error);
    }
};
} // namespace

bool test_open_front_routes(const MilitaryTerrainInput &t, std::string &report) {
    {
        OpenFrontWorld w;
        ST_CHECK(w.init(t, false), "auto dispatch world");
        auto &core = w.sim.core;
        auto cmd = w.order;
        cmd.op = MCMD_CORPS_ASSIGN_WAR; cmd.count = 0; cmd.longs = {1};
        auto bad = cmd; bad.longs.push_back(1);
        ST_CHECK(!core.validate_command(bad, w.sim.error), "duplicate war assignment refused");
        bad = cmd; bad.other = 999;
        ST_CHECK(!core.validate_command(bad, w.sim.error), "unknown war refused");
        ST_CHECK(core.validate_command(cmd, w.sim.error), "assign war: " + w.sim.error);
        core.apply_command(cmd, 2);
        ST_CHECK(w.day() && core._corps[0].opening, "automatically march without a front: " + w.sim.error);
        auto cold = w;
        auto bytes = core.encode();
        ST_CHECK(cold.sim.core.restore(bytes.data(), bytes.size(), w.sim.error), "war dispatch restore: " + w.sim.error);
        while (core._fronts.empty() && core.last_day() < 90) {
            ST_CHECK(w.day() && cold.day() && cold.sim.core.encode() == core.encode(), "auto march replay: " + w.sim.error);
        }
        ST_CHECK(!core._fronts.empty() && core._corps[0].front, "autonomous contact");
        auto lock = cmd; lock.op = MCMD_CORPS_DEPLOY_BATCH; lock.other = core._corps[0].front;
        core.apply_command(lock, core.last_day());
        ST_CHECK(core._corps[0].manual_front, "manual assignment locks the corps");
        core.apply_command(cmd, core.last_day());
        ST_CHECK(!core._corps[0].manual_front, "reassigning resumes automation");
        auto stance = cmd; stance.op = MCMD_WAR_STRATEGY; stance.longs.clear(); stance.count = 4;
        ST_CHECK(!core.validate_command(stance, w.sim.error), "invalid strategy refused");
        stance.count = 0; core.apply_command(stance, core.last_day());
        ST_CHECK(w.day() && !core._fronts.empty() && !core._fronts[0].orders[0], "defensive strategy holds");
        auto manual = stance; manual.op = MCMD_FRONT_SET_ORDER; manual.other = core._fronts[0].id; manual.count = 2;
        core.apply_command(manual, core.last_day());
        core.dispatch_war_corps(w.sim.dg);
        ST_CHECK(core._fronts[0].orders[0] == 2, "manual order overrides defense");
        core._wars[0].finish(core.last_day());
        ST_CHECK(w.day() && !core._corps[0].assigned_war && !core._corps[0].front, "peace releases roster");
    }
    // Overland and across a strait: both end as a front of their own. The
    // published estimate must match what happens.
    for (bool sea : {false, true}) {
        const auto map = sea ? make_hex_terrain_with_water_band(5, 3, kLandformCoast) : t;
        OpenFrontWorld w;
        ST_CHECK(w.init(map, sea), "open front world " + w.sim.error);
        auto &core = w.sim.core;
        auto view = core;
        view.prepare_open_front_quotes(0);
        const auto &quotes = view._open_front_quotes;
        ST_CHECK(quotes.size() == 1 && quotes[0].corps.size() == 1 && quotes[0].segment.coastal == sea &&
            std::string(quotes[0].corps[0].status) == "ready" && quotes[0].corps[0].days > 0 &&
            (quotes[0].corps[0].loss_bp > 0) == sea && core.encode() == view.encode(), "a stretch is quoted without touching the world");
        ST_CHECK(quotes[0].enemy_known <= FRONT_ENEMY_SEEN && (quotes[0].enemy_known || !quotes[0].enemy_heads_min),
            "a stretch out of sight tells no numbers");
        ST_CHECK(core.validate_command(w.order, w.sim.error), "open front order " + w.sim.error);
        core.apply_command(w.order, 2);
        const int64_t began = core.last_day();
        while (core._fronts.empty() && core.last_day() < 90) ST_CHECK(w.day(), "open front day " + w.sim.error);
        const auto taken = core.last_day() - began;
        ST_CHECK(core._fronts.size() == 1 && core._corps[0].front == core._fronts[0].id && !core._corps[0].opening &&
            core._fronts[0].orders[0] == 1, std::string(sea ? "a landing" : "a march") + " opens a front and starts a steady advance");
        ST_CHECK(std::llabs(taken - quotes[0].corps[0].days) <= 1, "arrival matches the estimate: " + std::to_string(taken) + "/" +
            std::to_string(quotes[0].corps[0].days));
    }
    {   // Without the technology the sea is a wall, and the order says so.
        const auto map = make_hex_terrain_with_water_band(5, 3, kLandformCoast);
        OpenFrontWorld w;
        ST_CHECK(w.init(map, true), "locked sea world " + w.sim.error);
        auto &core = w.sim.core;
        const auto free_order = w.order;
        w.sim.dg.country_unlock_bits[0] = 0;
        core._last_digest = w.sim.dg;
        core.prepare_open_front_quotes(0);
        for (const auto &quote : core._open_front_quotes)
            ST_CHECK(std::string(quote.corps[0].status) == "route", "a shore nobody can sail to has no road");
        core.apply_command(free_order, 2);
        const auto rejected = core.take_player_command_rejections();
        ST_CHECK(rejected.size() == 1 && rejected[0].caller_sequence == 77 && std::string(rejected[0].reason) == "front_unreachable" &&
            !core._corps[0].opening && !core._armies.path_len[w.army], "a hopeless order is refused with its reason");
    }
    {   // A stretch behind a mountain wall exists but no road leads there.
        auto map = t;
        for (int col = 0; col < map.width; ++col) map.landform[cell_at(col, 6)] = 7;
        OpenFrontWorld w;
        ST_CHECK(w.init(map, false), "walled world " + w.sim.error);
        auto &core = w.sim.core;
        core.prepare_open_front_quotes(0);
        ST_CHECK(core._open_front_quotes.size() == 1 && std::string(core._open_front_quotes[0].corps[0].status) == "route",
            "no road is reported as such, not as still planning");
        core.apply_command(w.order, 2);
        const auto rejected = core.take_player_command_rejections();
        ST_CHECK(rejected.size() == 1 && std::string(rejected[0].reason) == "front_unreachable" && !core._corps[0].opening,
            "no road: refused, the corps stays idle");
    }
    {   // A third country blocks the way unless it opened its borders.
        for (bool open : {false, true}) {
            OpenFrontWorld w;
            ST_CHECK(w.init(t, false), "transit world " + w.sim.error);
            auto &core = w.sim.core;
            for (int col = 0; col < t.width; ++col) w.sim.dg.cell_owner_slot[cell_at(col, 6)] = 2;
            if (open) core.ensure_diplo_treaty(handle_for(0), handle_for(2)).open_borders = 1;
            core._last_digest = w.sim.dg;
            core.apply_command(w.order, 2);
            const bool marching = core._corps[0].opening != 0;
            while (marching && core._fronts.empty() && core.last_day() < 90) ST_CHECK(w.day(), "transit day " + w.sim.error);
            ST_CHECK(marching == open && core._fronts.empty() != open,
                open ? "a friend lets the column through" : "a closed border is not crossed");
        }
    }
    {   // The goal changes on the way.
        OpenFrontWorld w;
        ST_CHECK(w.init(t, false), "changing world " + w.sim.error);
        auto &core = w.sim.core;
        core.apply_command(w.order, 2);
        while (core._armies.cell[w.army] == cell_at(4, 4) && core.last_day() < 20) ST_CHECK(w.day(), "on the road " + w.sim.error);
        ST_CHECK(core._corps[0].opening && core._armies.cell[w.army] != cell_at(4, 4), "the column has left the capital");
        auto taken = w, peace = w;
        for (int col = 2; col <= 6; ++col) taken.sim.dg.cell_owner_slot[cell_at(col, 8)] = 0;
        ST_CHECK(taken.day() && taken.day(), "stretch taken " + taken.sim.error);
        ST_CHECK(taken.sim.core._corps[0].front && !taken.sim.core._corps[0].opening,
            "if we already hold it, the corps joins the front that formed there");
        for (int row : {8, 9}) for (int col = 2; col <= 6; ++col) w.sim.dg.cell_owner_slot[cell_at(col, row)] = 2;
        ST_CHECK(w.day(), "stretch lost " + w.sim.error);
        ST_CHECK(core._corps[0].activity == CORPS_CONTACT_LOST && !core._corps[0].front && core._armies.path_len[w.army] == 0,
            "if it is gone altogether, the corps halts and says so");
        peace.sim.core._wars[0].finish(peace.sim.core.last_day());
        ST_CHECK(peace.day(), "peace day " + peace.sim.error);
        const auto &home = peace.sim.core._corps[0];
        ST_CHECK(!home.opening && home.recalling && home.activity == CORPS_RETURNING, "peace turns the column round at once");
        for (int i = 0; i < 40 && home.recalling; ++i) ST_CHECK(peace.day(), "return day " + peace.sim.error);
        ST_CHECK(!home.recalling && peace.sim.core._armies.cell[peace.army] == cell_at(4, 4), "and it reaches the capital");
    }
    {   // An occupied exclave of our own remains openable even with a stale fog view or stale front contact.
        OpenFrontWorld w;
        ST_CHECK(w.init(t, false), "occupied exclave world " + w.sim.error);
        auto &core = w.sim.core;
        const int32_t exclave = cell_at(10, 8);
        w.sim.dg.cell_owner_slot[exclave] = 0;
        core._last_digest = w.sim.dg;
        core.set_controller(exclave, 1);
        core.set_exploration_view(0, std::vector<uint8_t>(t.cell_count, 0).data(), t.cell_count, 1, 2);
        // Simulate a stale front from yesterday whose edge once faced the exclave.
        MilitaryFront stale;
        stale.id = core._next_front_id++;
        stale.war = 1;
        stale.last_contact = core.last_day() - 1;
        for (int dir = 0; dir < 6; ++dir) {
            if (t.neighbors[size_t(cell_at(10, 7)) * 6 + size_t(dir)] == exclave)
                stale.edges.push_back(uint32_t(cell_at(10, 7)) * 6u + uint32_t(dir));
        }
        ST_CHECK(!stale.edges.empty(), "stale front fixture locates exclave edge");
        core._fronts.push_back(stale);
        const auto rows = core.border_segments(core._wars.front(), 0, w.sim.dg);
        bool has_exclave = false;
        for (const auto &seg : rows)
            has_exclave |= std::binary_search(seg.cells.begin(), seg.cells.end(), exclave);
        ST_CHECK(has_exclave, "occupied exclave of our own is offered even with stale fog and stale front");
        core.prepare_open_front_quotes(0);
        ST_CHECK(!core._open_front_quotes.empty() &&
            std::any_of(core._open_front_quotes.front().segment.cells.begin(),
                        core._open_front_quotes.front().segment.cells.end(),
                        [exclave](int32_t c) { return c == exclave; }),
            "our occupied exclave is prioritized first in open-front quotes");
        // If our own land touches the exclave, it is already covered by a normal front.
        w.sim.dg.cell_owner_slot[cell_at(10, 7)] = 0;
        core._last_digest = w.sim.dg;
        bool still_offered = false;
        for (const auto &seg : core.border_segments(core._wars.front(), 0, w.sim.dg))
            still_offered |= std::binary_search(seg.cells.begin(), seg.cells.end(), exclave);
        ST_CHECK(!still_offered, "occupied cell touching our own land belongs to an existing front");
        // If surrounded entirely by enemy land, it cannot be bypassed directly.
        w.sim.dg.cell_owner_slot[cell_at(10, 7)] = 1;
        for (int dir = 0; dir < 6; ++dir) {
            const int32_t nb = t.neighbors[size_t(exclave) * 6 + size_t(dir)];
            if (nb >= 0) w.sim.dg.cell_owner_slot[nb] = 1;
        }
        core._last_digest = w.sim.dg;
        bool surrounded_offered = false;
        for (const auto &seg : core.border_segments(core._wars.front(), 0, w.sim.dg))
            surrounded_offered |= std::binary_search(seg.cells.begin(), seg.cells.end(), exclave);
        ST_CHECK(!surrounded_offered, "exclave completely surrounded by enemy land is not bypass-offered");
    }
    return true;
}
