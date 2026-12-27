// Independent custody book for the initially empty, single recruiting country.
// Sim settles D's requests after step_day and returns those receipts on D+1.
// Training is a reservation inside garrison lots; marching heads already belong
// to a generation-qualified army. Neither is an additional population bucket.
struct AuditedCampaign : Sim {
    std::map<uint64_t, int64_t> lanes;
    int64_t joined = 0, released = 0, lost = 0, embarked = 0, returned = 0, audited = 0, training_days = 0;

    bool fail(const std::string &what) {
        error = "personnel D" + std::to_string(day) + ": " + what;
        return false;
    }
    bool check_books() {
        std::vector<int64_t> local(enlist_by_cell.size());
        std::map<uint64_t, int64_t> actual;
        using Source = std::pair<int32_t, int32_t>;
        std::map<Source, int64_t> eligible;
        std::map<std::pair<Source, uint16_t>, int64_t> partial;
        const auto &lots = core.lots();
        for (size_t i = 0; i < lots.active.size(); ++i) {
            if (!lots.active[i] || !lots.count[i]) continue;
            if (lots.count[i] < 0 || lots.country_slot[i] != 0) return fail("unexpected lot owner or count");
            const int32_t location = lots.location[i];
            if (lots.location_kind[i] == MILITARY_LOT_GARRISON && size_t(location) < local.size()) {
                local[location] += lots.count[i];
                const Source key{location, lots.unit_type[i]};
                eligible[key] += lots.count[i];
                partial[{key, lots.partial_equipment[i]}] += lots.count[i];
            } else if (lots.location_kind[i] == MILITARY_LOT_ARMY && army_alive(core.armies(), location)) {
                actual[core.army_handle(location)] += lots.count[i];
            } else return fail("invalid lot holder");
        }
        for (const auto &group : core._corps) for (const auto &move : group.transfers)
            actual[move.lane] += move.heads;
        int64_t admissions = 0, returns = 0;
        for (const auto &group : core._corps) for (const auto &move : group.transfers) if (move.course) {
            const auto r = std::find_if(receipts.begin(), receipts.end(), [&](const auto &a) {
                return a.kind == MILITARY_INTENT_ARMY_EMBARK && a.source_id == move.lane && a.cell == move.origin;
            });
            if (r == receipts.end() || r->committed_count < 0 || r->committed_count > move.heads) return fail("induction receipt mismatch");
            admissions += r->committed_count;
            if (r->committed_count) actual[move.lane] = r->committed_count;
            else actual.erase(move.lane);
        }
        for (const auto &o : core.training()) {
            if (o.corps) {
                if (o.from_unit != -1 || o.count <= 0 || o.days_done > o.days_total ||
                    std::none_of(core._corps.begin(),core._corps.end(),[&](const auto &g){return g.id == o.corps;}))
                    return fail("invalid civilian training order");
                continue;
            }
            const Source key{o.cell, o.from_unit};
            if (o.country_slot != 0 || o.count <= 0 || (eligible[key] -= o.count) < 0 ||
                (o.source_partial_equipment && (partial[{key, o.source_partial_equipment}] -= o.count) < 0))
                return fail("training exceeds eligible residents at " + std::to_string(o.cell));
        }
        // Only returns are deferred on the Military side. Project each receipt
        // once into the check copy, never into the running roster or ledger.
        std::map<uint64_t, bool> matched;
        for (const auto &group : core._corps) for (const auto &move : group.returns) {
            if (!matched.emplace(move.army, true).second) return fail("duplicate return");
            const MilitaryIntentReceipt *ack = nullptr;
            for (const auto &r : receipts) {
                if (r.kind != MILITARY_INTENT_ARMY_DISEMBARK || r.source_id != move.army || r.cell != move.cell) continue;
                if (ack) return fail("duplicate return receipt");
                ack = &r;
            }
            if (!ack || !ack->ok || ack->committed_count != move.count || size_t(move.cell) >= local.size() ||
                move.count <= 0 || actual[move.army] < move.count) return fail("return receipt mismatch");
            if (!(actual[move.army] -= move.count)) actual.erase(move.army);
            returns += move.count;
        }
        if (local != enlist_by_cell) return fail("garrison differs from settled local cohorts");
        if (actual != lanes) return fail("lane differs from settled transfer book");
        int64_t total = 0;
        for (auto n : local) total += n;
        for (const auto &entry : lanes) total += entry.second;
        if (total != joined - released - lost || total != core.country_soldiers(0) + admissions - returns) return fail("national balance");
        return true;
    }
    bool same_books(const AuditedCampaign &other) const {
        return lanes == other.lanes && enlist_by_cell == other.enlist_by_cell && joined == other.joined &&
            released == other.released && lost == other.lost && embarked == other.embarked && returned == other.returned;
    }
    bool step() {
        if (!Sim::step()) return false;
        for (const auto &intent : last) if (intent.kind == MILITARY_INTENT_ARMY_MERGE_LANES) {
            if (lanes[intent.country_a] != intent.count) return fail("merge custody mismatch");
            lanes[intent.country_b] += intent.count;
            lanes.erase(intent.country_a);
        }
        for (const auto &r : receipts) {
            if (!r.ok) continue;
            const auto n = r.committed_count;
            switch (r.kind) {
                case MILITARY_INTENT_ENLIST:
                case MILITARY_INTENT_LEVY: joined += n; break;
                case MILITARY_INTENT_DISCHARGE: released += n; break;
                case MILITARY_INTENT_ARMY_EMBARK:
                    lanes[r.source_id] += n; embarked += n;
                    for (const auto &in : last) if (in.kind == r.kind && in.source_id == r.source_id && in.reserved) joined += n;
                    break;
                case MILITARY_INTENT_ARMY_DISEMBARK:
                case MILITARY_INTENT_CASUALTY:
                    if (!r.source_id || lanes[r.source_id] < n) return fail("overdrawn lane " + std::to_string(r.source_id));
                    if (!(lanes[r.source_id] -= n)) lanes.erase(r.source_id);
                    if (r.kind == MILITARY_INTENT_CASUALTY) lost += n;
                    else { returned += n; released += n; }
                    break;
                default: continue;
            }
            if (n <= 0) return fail("nonpositive settlement");
        }
        if (!check_books()) return false;
        ++audited;
        training_days += !core.training().empty();
        return true;
    }
    bool run_until(int64_t end) {
        while (day < end) if (!step()) return false;
        return true;
    }
};

// Three independent quotas. The player never addresses a member army. The
// bridge is Sim's deterministic stand-in, not a substitute for whole-world QA.
bool test_two_front_campaign(const MilitaryTerrainInput &terrain, std::string &report) {
    AuditedCampaign sim;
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
    // Begin with ten days on hand. The subsequent thirty-day order must
    // exceed both carried stores and consignments already on the road.
    reserve.count = 1;
    ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, build) && sim.submit(MCMD_FORCE_SET_TARGET, 0, target) &&
        sim.submit(MCMD_POLICY_SET_RESERVE, 0, reserve), "peace: open posts and buy reserves");
    const std::vector<std::vector<int32_t>> quotas = {{0, 20}, {1, 15}, {0, 15}};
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
    // 5ba956fd removed the implicit 10% post holdback. With no margin all
    // fifty posts must be filled, including the fifteen trained infantry.
    int64_t field = 0, trained = 0;
    for (const auto &group : constrained.core._corps) for (auto handle : group.armies) {
        int slot = -1;
        ST_CHECK(constrained.core.resolve_army(handle, slot), "zero-margin deployed army");
        const auto n = constrained.core._armies.cached_headcount[slot];
        field += n;
        if (group.quotas.front() == 1) trained += n;
    }
    ST_CHECK(constrained.core.country_soldiers(0) == 50 && constrained.enlist_by_cell[post] == 0 &&
        constrained.core.training().empty() && constrained.training_days > 0 && field == 50 && trained == 15,
        "zero margin deploys all fifty after training with no duplicate reservation");
    ST_STEP(sim, 25);
    ST_CHECK(core._corps.size() == 3 && !core.training().empty() && core._corps[1].armies.empty() &&
        core.country_soldiers(0) == 35 && core._fronts.empty(), "peace: equipment shortage defers trained strength");
    d.market_sellable[1] = 10000;
    ST_STEP(sim, 60);
    int64_t deployed = 0;
    for (const auto &group : core._corps) for (auto handle : group.armies) {
        int slot = -1;
        if (!core.resolve_army(handle, slot)) ST_CHECK(false, "unresolved corps member before deployment");
        deployed += core._armies.cached_headcount[slot];
    }
    ST_CHECK(deployed == 50 && sim.enlist_by_cell[post] == 0, "all quotas filled without retaining soldiers at post");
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
        MilitaryCommand strategy;
        strategy.other = line.id;
        strategy.count = side ? 0 : 2;
        ST_CHECK(sim.submit(MCMD_CORPS_DEPLOY_BATCH, 0, deploy) && sim.submit(MCMD_FRONT_SET_ORDER, 0, strategy),
            "deploy once with independent strategy");
    }
    ST_STEP(sim, 62);
    ST_CHECK(ids[0] && ids[1] && ids[0] != ids[1] && core._corps[0].front == ids[0] &&
        core._corps[1].front == ids[0] && core._corps[2].front == ids[1], "two north, one south");
    const auto save = core.encode();
    auto cold = sim;
    ST_CHECK(cold.core.restore(save.data(), save.size(), cold.error), "two-front checkpoint");
    int simultaneous = 0, hungry = 0, restored = 0, market = 0, arrivals = 0, losses = 0;
    int64_t attributed = 0;
    while (sim.day < 155) {
        // Request the full reserve at blockade onset, so both fronts need
        // deliveries even when the single mixed corps still has carried food.
        if (sim.day == 78) {
            reserve.count = 3;
            ST_CHECK(sim.submit(MCMD_POLICY_SET_RESERVE, 0, reserve) && cold.submit(MCMD_POLICY_SET_RESERVE, 0, reserve),
                "raise ration reserve before the supply interruption");
        }
        if (sim.day == 78 || sim.day == 125)
            d.market_sellable[0] = cold.dg.market_sellable[0] = sim.day == 78 ? 0 : 100000;
        // Once the blockade lifts, reopen markets at both fronts. Replacements
        // no longer travel as supply-carrying formations from the capital.
        if (sim.day == 125) {
            for (auto *view : {&d, &cold.dg}) {
                for (int cell : {cell_at(5, 7), cell_at(5, 16)}) {
                    view->cell_has_merchant[cell] = 1;
                    view->market_cell.push_back(cell);
                    view->market_good.push_back(0);
                    view->market_sellable.push_back(100000);
                    view->market_price.push_back(1000);
                }
            }
        }
        if (!sim.step() || !cold.step() || core.encode() != cold.core.encode() || !sim.same_books(cold) || sim.max_abs_reconcile || cold.max_abs_reconcile)
            ST_CHECK(false, "two-front continuation or stock discrepancy D" + std::to_string(sim.day) + sim.error + cold.error);
        if (core.report().combat_debits != cold.core.report().combat_debits)
            ST_CHECK(false, "cold combat debit identity differs");
        size_t next = 0;
        for (const auto &[index, id] : core.report().combat_debits) {
            if (index < next || index >= sim.last.size() || sim.last[index].kind != MILITARY_INTENT_CASUALTY ||
                sim.last[index].count <= 0 || !sim.last[index].source_id || !id)
                ST_CHECK(false, "combat debit must name a distinct casualty intent");
            next = index + 1;
            const auto &intent = sim.last[index];
            const auto it = std::find_if(core._corps.begin(), core._corps.end(), [id](const auto &g) { return g.id == id; });
            if (it == core._corps.end() || it->country != intent.country_a || it->history.empty() ||
                it->history.back().day != core.last_day() || it->history.back().lost < intent.count)
                ST_CHECK(false, "combat debit missing from the owning corps on the day of loss");
            attributed += intent.count;
        }
        bool present[2]{};
        for (const auto &line : core._fronts) {
            const int side = line.war == core.war_between(0, 1) ? 0 : 1;
            if (line.id != ids[side]) continue;
            if (line.orders[0] != (side ? 0 : 2))
                ST_CHECK(false, "strategy leaked across conflicts");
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
    ST_CHECK(attributed > 0 && attributed <= losses, "distinct combat debits in front journal: " + std::to_string(attributed));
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
    ST_CHECK(core._fronts.empty() && core._corps.size() == 3 && core.country_soldiers(0) == 50 &&
        !core._policies[0].demobilizing && !sim.max_abs_reconcile,
        "postwar standing roster and stock: " + std::to_string(core.country_soldiers(0)));
    for (size_t i = 0; i < quotas.size(); ++i)
        ST_CHECK(core._corps[i].quotas == quotas[i] && !core._corps[i].front && !core._corps[i].recalling,
            "organization retained and home after peace");
    auto forged = sim;
    ++forged.enlist_by_cell[post];
    ST_CHECK(!forged.check_books() && forged.error.find("garrison") != std::string::npos,
        "personnel audit rejects an unbooked local head");
    forged = sim;
    ST_CHECK(!forged.lanes.empty(), "postwar lanes remain before disbanding");
    ++forged.lanes.begin()->second;
    ST_CHECK(!forged.check_books() && forged.error.find("lane") != std::string::npos,
        "personnel audit rejects an unbooked formation head");
    MilitaryCommand discharge; discharge.count = 1;
    target.value = 10;
    for (const auto &group : core._corps) {
        MilitaryCommand remove; remove.other = group.id;
        ST_CHECK(sim.submit(MCMD_CORPS_REMOVE, 0, remove), "release postwar corps by identity");
    }
    ST_CHECK(sim.submit(MCMD_FORCE_SET_AUTO_DISCHARGE, 0, discharge) && sim.submit(MCMD_FORCE_SET_TARGET, 0, target),
        "return surplus personnel to civilian work");
    ST_STEP(sim, 241);
    forged = sim;
    auto ack = std::find_if(forged.receipts.begin(), forged.receipts.end(), [](const auto &r) {
        return r.kind == MILITARY_INTENT_ARMY_DISEMBARK;
    });
    ST_CHECK(ack != forged.receipts.end(), "return handoff exists on closing day");
    forged.receipts.erase(ack);
    ST_CHECK(!forged.check_books() && forged.error.find("return receipt") != std::string::npos,
        "pending return cannot mask a missing receipt");
    auto closing = sim;
    for (const int checkpoint_day : {241, 246}) {
        const auto bytes = core.encode();
        ST_CHECK(closing.core.restore(bytes.data(), bytes.size(), closing.error) && closing.core.encode() == bytes,
            "demobilization checkpoint D" + std::to_string(checkpoint_day) + closing.error);
        while (sim.day < (checkpoint_day == 241 ? 246 : 300)) {
            if (!sim.step() || !closing.step() || !sim.same_books(closing) || core.encode() != closing.core.encode())
                ST_CHECK(false, "demobilization divergence D" + std::to_string(sim.day) + sim.error + closing.error);
        }
    }
    ST_CHECK(sim.audited == 300 && cold.audited == 155 && sim.joined > 60 && sim.lost > 0 && sim.released >= 50 &&
        sim.embarked >= 50 && sim.returned > 0 && sim.training_days && sim.lanes.empty() && core._corps.empty() &&
        core.country_soldiers(0) == 0 && sim.joined - sim.released - sim.lost == 0,
        "daily personnel days/joined/lost/discharged/embarked/returned/end: " + std::to_string(sim.audited) + "/" +
        std::to_string(sim.joined) + "/" + std::to_string(sim.lost) + "/" + std::to_string(sim.released) + "/" +
        std::to_string(sim.embarked) + "/" + std::to_string(sim.returned) + "/" + std::to_string(core.country_soldiers(0)));
    return true;
}
