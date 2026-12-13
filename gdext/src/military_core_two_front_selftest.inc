// Three independent quotas. The player never addresses a member army. The
// bridge is Sim's deterministic stand-in, not a substitute for whole-world QA.
bool test_two_front_campaign(const MilitaryTerrainInput &terrain, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(terrain, 2077), "north/south campaign fixture");
    auto &core = sim.core;
    auto &d = sim.dg;
    const int post = cell_at(5, 12);
    for (int cell = 0; cell < terrain.cell_count; ++cell) {
        const int row = cell / kW;
        d.cell_owner_slot[cell] = row < 7 ? 1 : row >= 17 ? 2 : 0;
    }
    d.country_capital_cell = {post, cell_at(5, 3), cell_at(5, 20)};
    d.market_cell = {post, post}; d.market_good = {0, 1};
    d.market_sellable = {100000, 0}; d.market_price = {1000, 1000};
    d.cell_has_merchant.assign(terrain.cell_count, 0); d.cell_has_merchant[post] = 1;
    d.country_equipment_available.assign(6, 1);
    MilitaryCommand build, target, reserve;
    build.cell = post; build.unit_to = 0; target.value = 60; // 50 field posts plus 10 retained at home
    reserve.count = 3;
    ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, build) && sim.submit(MCMD_FORCE_SET_TARGET, 0, target) &&
        sim.submit(MCMD_POLICY_SET_RESERVE, 0, reserve), "peace: open posts and buy reserves");
    const std::vector<std::vector<int32_t>> quotas = {{0, 20}, {1, 15}, {0, 10, 1, 5}};
    int letter = 65;
    for (const auto &quota : quotas) {
        MilitaryCommand group; group.ints = quota; group.longs = {letter++};
        ST_CHECK(sim.submit(MCMD_CORPS_CREATE, 0, group), "peace: distinct organization");
    }
    auto constrained = sim;
    target.value = 50;
    ST_CHECK(constrained.submit(MCMD_FORCE_SET_TARGET, 0, target), "second opening has no national reserve margin");
    ST_STEP(constrained, 25);
    constrained.dg.market_sellable[1] = 10000;
    ST_STEP(constrained, 60);
    ST_CHECK(constrained.core.country_soldiers(0) == 50 && constrained.enlist_by_cell[post] >= 1 &&
        constrained.core.training().size() == 1 && constrained.core.training().front().count == 1,
        "zero margin leaves a local reserve and one trainee, not fifty deployed soldiers");
    ST_STEP(sim, 25);
    ST_CHECK(core._corps.size() == 3 && !core.training().empty() && core._corps[1].armies.empty() &&
        core.country_soldiers(0) == 60 && core._fronts.empty(), "peace: equipment shortage defers trained strength");
    d.market_sellable[1] = 10000;
    ST_STEP(sim, 60);
    int64_t deployed = 0;
    for (const auto &group : core._corps) for (auto handle : group.armies) {
        int slot = -1;
        if (!core.resolve_army(handle, slot)) ST_CHECK(false, "unresolved corps member before deployment");
        deployed += core._armies.cached_headcount[slot];
    }
    ST_CHECK(deployed == 50 && sim.enlist_by_cell[post] == 10, "all quotas filled, ten retained at post");
    ST_CHECK(core.training().empty() && !core._corps[0].armies.empty() && !core._corps[1].armies.empty() &&
        !core._corps[2].armies.empty() && core._ledger_received > 0 && !sim.max_abs_reconcile,
        "peace: delivered purchases and training staff all three corps");
    // Losses must never be staged through a local cohort: the battle cell can
    // be empty, or contain soldiers belonging to the other country.
    int casualty_slot = -1;
    const auto casualty_handle = core._corps.front().armies.front();
    ST_CHECK(core.resolve_army(casualty_handle, casualty_slot), "loss source");
    std::vector<MilitaryIntent> loss_rows;
    core.emit_army_personnel_loss(casualty_slot, 1, 3, 3, loss_rows);
    ST_CHECK(loss_rows.size() == 1 && loss_rows[0].kind == MILITARY_INTENT_CASUALTY &&
        loss_rows[0].source_id == casualty_handle && loss_rows[0].count == 3, "dead must not disembark into a local garrison");
    loss_rows.clear();
    core.emit_army_personnel_loss(casualty_slot, 1, 10, 4, loss_rows);
    ST_CHECK(loss_rows.size() == 2 && loss_rows[0].kind == MILITARY_INTENT_CASUALTY && loss_rows[0].count == 4 &&
        loss_rows[1].kind == MILITARY_INTENT_ARMY_DISEMBARK && loss_rows[1].count == 6 &&
        loss_rows[1].source_id == casualty_handle, "only routed survivors disembark");
    {
        auto finance = sim;
        MilitaryIntentReceipt wage;
        wage.kind = MILITARY_INTENT_ARMY_PAY; wage.source_id = casualty_handle;
        wage.country_handle = handle_for(0); wage.ok = 1; wage.committed_amount = 37;
        finance.receipts.push_back(wage);
        wage.ok = 0; wage.committed_amount = 100; finance.receipts.push_back(wage);
        wage.ok = 1; wage.source_id += uint64_t(1) << 32; finance.receipts.push_back(wage);
        ST_STEP(finance, 61);
        auto &book = finance.core;
        book.prepare_corps_quotes();
        ST_CHECK(book._corps[0].recent.payroll == 37 && !book._corps[1].recent.payroll,
            "corps payroll rejects refused and recycled-handle rows");
        const auto checkpoint = book.encode();
        auto forged = book;
        auto &history = forged._corps[0].history;
        history.push_back(history.back());
        auto bad = forged.encode();
        ST_CHECK(!book.restore(bad.data(), bad.size(), finance.error) && finance.error == "pkmi_corps_invalid" &&
            book.encode() == checkpoint, "duplicate corps history day rejected atomically");
        history.pop_back(); history.back().payroll = -1; bad = forged.encode();
        ST_CHECK(!book.restore(bad.data(), bad.size(), finance.error) && finance.error == "pkmi_corps_invalid" &&
            book.encode() == checkpoint, "negative corps payroll rejected atomically");
        ST_CHECK(book.restore(checkpoint.data(), checkpoint.size(), finance.error), "corps payroll checkpoint");
        ST_STEP(finance, 90);
        book.prepare_corps_quotes();
        ST_CHECK(book._corps[0].recent.payroll == 37, "corps payroll still present on day thirty");
        ST_STEP(finance, 91);
        book.prepare_corps_quotes();
        ST_CHECK(!book._corps[0].recent.payroll, "corps payroll expires on day thirty-one");
    }
    MilitaryCommand mobilize; mobilize.count = 3;
    ST_CHECK(sim.submit(MCMD_SET_MOBILIZATION, 0, mobilize), "mobilize once for both fronts");
    for (int enemy : {1, 2}) {
        MilitaryCommand declare; declare.other = handle_for(enemy);
        ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, declare), "declare independent conflict");
    }
    ST_STEP(sim, 61);
    ST_CHECK(core._fronts.size() == 2, "two separate boundaries: " + std::to_string(core._fronts.size()));
    uint64_t ids[2]{};
    for (const auto &line : core._fronts) {
        const int side = line.war == core.war_between(0, 1) ? 0 : 1;
        ids[side] = line.id;
        MilitaryCommand deploy; deploy.other = line.id;
        for (int i = side ? 2 : 0; i < (side ? 3 : 2); ++i) deploy.longs.push_back(core._corps[i].id);
        MilitaryCommand strategy, priority;
        strategy.other = priority.other = line.id;
        strategy.count = side ? 0 : 2; priority.count = side ? 1 : 3;
        ST_CHECK(sim.submit(MCMD_CORPS_DEPLOY_BATCH, 0, deploy) && sim.submit(MCMD_FRONT_SET_ORDER, 0, strategy) &&
            sim.submit(MCMD_FRONT_SET_SUPPLY_PRIORITY, 0, priority), "deploy once with independent strategy and priority");
    }
    ST_STEP(sim, 62);
    ST_CHECK(ids[0] && ids[1] && ids[0] != ids[1] && core._corps[0].front == ids[0] &&
        core._corps[1].front == ids[0] && core._corps[2].front == ids[1], "two north, one south");
    const auto save = core.encode();
    auto cold = sim;
    ST_CHECK(cold.core.restore(save.data(), save.size(), cold.error), "two-front checkpoint");
    int simultaneous = 0, hungry = 0, restored = 0, market = 0, arrivals = 0, losses = 0;
    while (sim.day < 155) {
        if (sim.day == 78 || sim.day == 125)
            d.market_sellable[0] = cold.dg.market_sellable[0] = sim.day == 78 ? 0 : 100000;
        if (!sim.step() || !cold.step() || core.encode() != cold.core.encode() || sim.max_abs_reconcile || cold.max_abs_reconcile)
            ST_CHECK(false, "two-front continuation or stock discrepancy D" + std::to_string(sim.day));
        bool present[2]{};
        for (const auto &line : core._fronts) {
            const int side = line.war == core.war_between(0, 1) ? 0 : 1;
            if (line.id != ids[side]) continue;
            if (line.orders[0] != (side ? 0 : 2) || line.supply_priority[0] != (side ? 1 : 3))
                ST_CHECK(false, "strategy or priority leaked across conflicts");
            present[side] = !line.journal.empty() && line.journal.back().side[0].heads > 0;
            const auto &flow = line.supply[0][MILITARY_SUPPLY_RATION];
            if (present[side]) {
                arrivals += int(line.journal.back().side[0].arrivals);
                losses += int(line.journal.back().side[0].losses);
            }
            int64_t reasons = 0;
            for (const auto blocked : flow.blocked) reasons += blocked;
            if (reasons != flow.remaining) ST_CHECK(false, "every unserved ration attributed exactly once");
            if (sim.day > 78 && sim.day <= 125 && flow.remaining > 0) {
                ++hungry;
                market += flow.blocked[MilitaryFront::SupplyFlow::MARKET] > 0;
            }
            if (sim.day > 125 && flow.fulfilled > 0) ++restored;
        }
        simultaneous += present[0] && present[1];
    }
    ST_CHECK(market && arrivals && losses, "market shortage, arrivals, losses: " + std::to_string(market) + "/" +
        std::to_string(arrivals) + "/" + std::to_string(losses));
    ST_CHECK(simultaneous == 93 && hungry == 94 && restored, "autonomous two-front days / shortages / recovery: " +
        std::to_string(simultaneous) + "/" + std::to_string(hungry) + "/" + std::to_string(restored));
    for (int enemy : {1, 2}) {
        MilitaryCommand peace; peace.other = core.war_between(0, enemy);
        ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, peace), "peace by conflict");
        ST_STEP(sim, sim.day + 1);
        ST_CHECK(!core.at_war(0, enemy) && core._policies[0].mobilization == (enemy == 1 ? 3 : 0),
            "last peace, not first peace, stands down");
    }
    ST_STEP(sim, 240);
    ST_CHECK(core._fronts.empty() && core._corps.size() == 3 && core.country_soldiers(0) == 60 &&
        !core._policies[0].demobilizing && !sim.max_abs_reconcile,
        "postwar standing roster and stock: " + std::to_string(core.country_soldiers(0)));
    for (size_t i = 0; i < quotas.size(); ++i)
        ST_CHECK(core._corps[i].quotas == quotas[i] && !core._corps[i].front && !core._corps[i].recalling,
            "organization retained and home after peace");
    return true;
}
