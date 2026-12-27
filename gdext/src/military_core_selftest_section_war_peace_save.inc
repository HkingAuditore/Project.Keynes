// Two consecutive contacts. Only the initial organization, declaration,
// deployment, strategy and treaty are issued; no per-army command is used.
bool test_front_campaign(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 777), "standing order campaign");
    const int32_t base = cell_at(11, 12), second = cell_at(15, 12);
    sim.dg.cell_owner_slot[second] = 2;
    MilitaryCommand build, target, group, declaration;
    build.cell = base; build.unit_to = 0; target.value = 100;
    group.ints = {0, 90}; group.longs = {65}; declaration.other = handle_for(2);
    ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, build) && sim.submit(MCMD_FORCE_SET_TARGET, 0, target) &&
        sim.submit(MCMD_CORPS_CREATE, 0, group), "campaign builds national quota before recruitment");
    ST_STEP(sim, 25);
    ST_CHECK(sim.core._corps.size() == 1 && !sim.core._corps[0].armies.empty() &&
        sim.core.country_soldiers(0) == 90 && sim.enlist_by_cell[base] == 0, "campaign fills only the 90 assigned posts");
    // Whom does the AI attack? 0 baseline, 1 an army hidden inland, 2 the same
    // army on the border, 3 no money, 4 nothing at all known about anyone.
    int choice[5];
    for (int mode = 0; mode < 5; ++mode) {
        auto review = sim.core;
        auto d = sim.dg;
        d.day = review._last_day = 30;
        d.country_annual_revenue[0] = 365000000;
        if (mode == 3) d.country_cash[0] = 0;
        if (mode == 4) for (int32_t c = 0; c < t.cell_count; ++c) if (d.cell_owner_slot[c] != 0) d.cell_population[c] = 0;
        if (mode == 1 || mode == 2) {
            // The baseline's victim, one cell from our border or well behind it.
            int32_t cell = -1;
            for (int32_t c = 0; c < t.cell_count && cell < 0; ++c) {
                if (d.cell_owner_slot[c] != choice[0]) continue;
                bool near = false;
                for (int dir = 0; dir < 6; ++dir) near |= t.neighbors[c * 6 + dir] >= 0 && d.cell_owner_slot[t.neighbors[c * 6 + dir]] == 0;
                if (near == (mode == 2)) cell = c;
            }
            const auto lot = review.lot_find_or_create(MILITARY_LOT_GARRISON, cell, choice[0], 0, 256);
            ST_CHECK(cell >= 0 && lot >= 0, "neighbor sighting fixture mode=" + std::to_string(mode) + " victim=" + std::to_string(choice[0]) + " cell=" + std::to_string(cell));
            review._lots.count[lot] = 10000;
        }
        // A hostile border dispute supplies a motive even in mode 4 where
        // an unseen neighbour has no measurable population or military strength.
        review.adjust_dynamic_opinion(handle_for(0), handle_for(2), -100);
        review._last_digest = d;
        review.set_ai_country(0, true);
        review._ai_next_decision_day[0] = 30;
        std::vector<MilitaryIntent> requests;
        review.run_country_ai(d, requests);
        choice[mode] = -1;
        for (const auto &cmd : review._pending) if (cmd.op == MCMD_WAR_DECLARE) {
            choice[mode] = review.country_slot_for_handle(cmd.other);
            ST_CHECK(cmd.count == MPEACE_CEDE_CELL && d.cell_owner_slot[cmd.value] == choice[mode] &&
                cmd.effective_day == 31 && cmd.value != second, "AI only claims a directly observed border cell");
        }
    }
    const auto choices = " " + std::to_string(choice[0]) + "/" + std::to_string(choice[1]) + "/" + std::to_string(choice[2]) + "/" +
        std::to_string(choice[3]) + "/" + std::to_string(choice[4]);
    ST_CHECK(choice[0] > 0 && choice[1] == choice[0], "an army it cannot see does not change its mind" + choices);
    ST_CHECK(choice[2] != choice[0], "an army on the border does" + choices);
    ST_CHECK(choice[3] == -1 && choice[4] > 0, "no war without money; an unseen neighbour is judged by its known border" + choices);
    declaration.count = MPEACE_CEDE_CELL;
    declaration.value = base;
    ST_CHECK(!sim.submit(MCMD_WAR_DECLARE, 0, declaration) && sim.error == "war_bad_claim",
        "cannot claim our own province on declaration");
    declaration.value = second;
    ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, declaration), "campaign declares war");
    ST_STEP(sim, 26);
    ST_CHECK(sim.core._fronts.size() == 1, "campaign opens one contact");
    const auto front = sim.core._fronts[0].id;
    // One isolated monthly review. The AI must issue dated commands, never
    // change a player's policy or treat missing rations as free reinforcements.
    for (int mode = 0; mode < 3; ++mode) {
        auto review = sim.core;
        auto d = sim.dg;
        d.day = review._last_day = 30;
        d.country_annual_revenue[0] = 365000000;
        d.country_cash[0] = mode == 2 ? 0 : 90000000;
        review.set_ai_country(0, true);
        review._ai_next_decision_day[0] = 30;
        auto &line = review._fronts.front();
        line.last_contact = 30;
        line.orders[0] = 1;
        line.journal.clear();
        for (int day = 26; day <= 30; ++day) {
            auto &sample = line.journal.emplace_back();
            sample.day = day; sample.side[0].heads = 30; sample.side[0].organization = MILITARY_Q16;
            sample.side[0].ration = mode == 1 ? 0 : MILITARY_Q16;
        }
        const auto before = review.encode();
        std::vector<MilitaryIntent> requests;
        review.run_country_ai(d, requests);
        auto issued = [&](int op, int tier) {
            for (const auto &cmd : review._pending)
                if (cmd.country == handle_for(0) && cmd.effective_day == 31 && cmd.op == op && cmd.count == tier) return true;
            return false;
        };
        ST_CHECK(!review._policies[0].mobilization && line.orders[0] == 1 && review._policies[2].reserve_policy == 1,
            "AI cannot mutate policies on the decision day");
        ST_CHECK(mode == 0 ? issued(MCMD_SET_MOBILIZATION, 1) && issued(MCMD_POLICY_SET_RESERVE, 2) :
            !issued(MCMD_SET_MOBILIZATION, 1) && issued(MCMD_FRONT_SET_ORDER, 0), "AI funds or restrains the campaign");
        ST_CHECK(mode != 2 || issued(MCMD_POLICY_SET_RESERVE, 0), "an empty treasury cuts the reserve target");
        auto restored = sim.core;
        const bool loaded = restored.restore(before.data(), before.size(), sim.error);
        ST_CHECK(loaded, "cold-load AI review: " + sim.error);
        std::vector<MilitaryIntent> replay;
        restored.run_country_ai(d, replay);
        ST_CHECK(requests.size() == replay.size(), "AI issues the same number of construction orders");
        ST_CHECK(restored.encode() == review.encode(), "AI reads persisted journal, not publication-only reports");
    }
    auto aims = sim.core;
    const auto original = aims.state_hash();
    aims.prepare_war_aims();
    auto &claim = aims._wars.front().aims[0];
    ST_CHECK(claim.kind == MPEACE_CEDE_CELL && claim.value == second && !claim.draft_ready &&
        claim.suggested_front == front && aims.state_hash() == original, "unoccupied inland claim guides without granting title");
    MilitaryCommand change;
    change.effective_day = sim.day; change.op = MCMD_WAR_SET_OBJECTIVE; change.other = aims._wars.front().id;
    change.count = MPEACE_LUMP_SUM; change.value = 500; change.country = handle_for(1);
    ST_CHECK(!aims.validate_command(change, sim.error) && sim.error == "not_a_belligerent", "third party cannot set war aims");
    change.country = handle_for(2); change.effective_day = sim.day;
    ST_CHECK(aims.validate_command(change, sim.error), "defender counter-demand valid");
    aims.apply_command(change, sim.day);
    aims.set_controller(second, 0);
    aims.prepare_war_aims();
    ST_CHECK(claim.draft_ready && claim.progress_bp == 10000 && aims._wars.front().aims[1].value == 500 &&
        aims._wars.front().aims[1].draft_ready && aims._last_digest.cell_owner_slot[second] == 2,
        "independent goals seed different drafts, not transfers");
    auto damaged = sim.core;
    damaged._wars.front().aims[0].value = t.cell_count;
    const auto invalid = damaged.encode();
    ST_CHECK(!sim.core.restore(invalid.data(), invalid.size(), sim.error) && sim.core.state_hash() == original,
        "out-of-world war claim refuses atomic install");
    for (const auto &terms : std::vector<std::vector<int32_t>>{
             {MPEACE_CEDE_CELL, base, 0}, {MPEACE_CEDE_CELL, second, 0, MPEACE_CEDE_CELL, second, 0},
             {MPEACE_WHITE, 0, 0, MPEACE_ANNEX, 0, 0}, {999, 0, 0}, {MPEACE_WHITE, 0},
             {MPEACE_INSTALLMENTS, -1, 0}, {MPEACE_LUMP_SUM, 0, 0}, {MPEACE_ANNEX, 0, 0}}) {
        auto refused = sim.core;
        MilitaryCommand response;
        response.country = handle_for(0); response.effective_day = sim.day;
        response.op = MCMD_PEACE_RESPOND; response.other = refused._wars.front().id; response.count = 1;
        response.ints = terms; response.longs.resize(terms.size() / 3);
        ST_CHECK(!refused.validate_command(response, sim.error), "refuse illegal counteroffer at admission");
        refused.apply_command(response, sim.day);
        ST_CHECK(refused.state_hash() == original && refused._war_intents.empty(), "invalid response leaves campaign intact");
    }
    ST_CHECK(sim.core.evaluate_peace(sim.core._wars.front().id, handle_for(0), {MPEACE_WHITE, 0, 0}, {0}).valid,
        "a territorial claim does not lock out negotiated white peace");
    {
        auto test = sim.core;
        auto &first_war = test._wars[0];
        const int64_t base_paid = first_war.account[0].paid;
        const int64_t base_consumed = first_war.account[0].consumed;
        MilitaryWar parallel = first_war; parallel.id += 1;
        parallel.defender_slot = 1; parallel.defender_handle = handle_for(1);
        test._wars.push_back(parallel);
        auto &policy = test._policies[0];
        policy.paid.front() = {3, 6, 4}; policy.consumed_today = 11;
        test.allocate_campaign_expenses(true); test.allocate_campaign_expenses(false);
        ST_CHECK(test._wars[0].account[0].paid == base_paid + 7 &&
            test._wars[1].account[0].paid == base_paid + 6 &&
            test._wars[0].account[0].consumed == base_consumed + 6 &&
            test._wars[1].account[0].consumed == base_consumed + 5,
            "concurrent wars split actual expenses once, including the integer remainder");
        std::vector<MilitaryIntent> terms;
        auto &war = test._wars.front();
        test.execute_treaty(war, {MPEACE_LUMP_SUM, 0, 0, MPEACE_CEDE_CELL, second, 0}, {999, 0}, 0, sim.day, terms);
        ST_CHECK(terms.size() == 2 && war.account[1].pending == 2 && !war.account[1].compensation &&
            !war.account[1].ceded && !war.account[0].claim_received, "signed terms are not receipts");
        for (const auto &term : terms) {
            MilitaryIntentReceipt actual;
            actual.ok = 1; actual.country_handle = term.country_a; actual.source_id = term.source_id;
            actual.kind = term.kind; actual.cell = term.cell; actual.committed_count = term.count;
            actual.committed_amount = 37;
            test.settle_treaty_transfer(actual);
        }
        ST_CHECK(!war.account[1].pending && war.account[1].promised == 999 && war.account[1].compensation == 37 &&
            war.account[1].ceded == 1 && war.account[0].claim_received && !test._wars[1].account[1].ceded,
            "partial cash and cession apply only to the signed conflict");
        test.prepare_campaign_results();
        ST_CHECK(test._campaign_results.at(handle_for(0)).front().achieved, "confirmed claim meets the objective");
        war.account[0].claim_received = 0;
        war.account[1].annexed = 1;
        test.prepare_campaign_results();
        ST_CHECK(!test._campaign_results.at(handle_for(0)).front().achieved, "annexing other land cannot satisfy a claim");
    }
    {
        auto test = sim.core;
        auto &war = test._wars.front();
        std::vector<MilitaryIntent> terms;
        test.execute_treaty(war, {MPEACE_INSTALLMENTS, 4, 0}, {100}, 0, test.last_day(), terms);
        test.sync_fronts(sim.dg, false); // normal post-treaty day boundary
        auto due = sim.dg;
        due.day = sim.day + 30;
        due.country_cash[war.defender_slot] = 100;
        test.run_reparations(due, terms);
        ST_CHECK(terms.size() == 1 && terms.front().amount == 100 && war.account[1].pending == 1,
            "installment creates one dated liability");
        const auto checkpoint = test.encode();
        auto cold = sim.core;
        const auto unchanged = cold.encode();
        std::vector<MilitaryIntent> missing;
        const bool accepted = cold.restore(checkpoint.data(), checkpoint.size(), sim.error, &missing);
        ST_CHECK(!accepted &&
            sim.error == "pkmi_installment_receipt_missing" && cold.encode() == unchanged,
            "missing country installment cannot replace a live campaign");
        auto damaged = test;
        damaged._reparations.front().pending_amount = 101;
        const auto bad = damaged.encode();
        ST_CHECK(!cold.restore(bad.data(), bad.size(), sim.error) && sim.error == "pkmi_reparation_invalid" &&
            cold.encode() == unchanged, "refuse pending amount above agreed installment atomically");
        ST_CHECK(cold.restore(checkpoint.data(), checkpoint.size(), sim.error, &terms) && cold.encode() == checkpoint,
            "unpaid installment survives a checkpoint");
        MilitaryIntentReceipt cash;
        cash.kind = MILITARY_INTENT_TRANSFER_CASH; cash.country_handle = terms.front().country_a;
        cash.source_id = terms.front().source_id; cash.ok = 1; cash.committed_amount = 37;
        test.settle_treaty_transfer(cash);
        ST_CHECK(test._reparations.size() == 1 && test._reparations[0].arrears == 63 &&
            war.account[1].compensation == 37 && !war.account[1].pending,
            "installment arrears use the actual 37, not the requested 100");
        test.prepare_campaign_results();
        const auto &summary = test._campaign_results.at(war.defender_handle).front().schedule;
        ST_CHECK(summary.remaining == 3 && summary.arrears == 63 && !summary.pending_amount &&
            summary.next_day == due.day + 30, "published liability distinguishes arrears from future installments");
        cold.settle_treaty_transfer(cash);
        ST_CHECK(cold.encode() == test.encode(), "country receipt after cold load has the same result");
        for (int i = 0; i < 3; ++i) {
            due.day += 30;
            terms.clear();
            test.run_reparations(due, terms);
            ST_CHECK(terms.size() == 1 && !war.active && terms.front().source_id != cash.source_id,
                "each installment has an independent outstanding identity");
            test.settle_treaty_transfer(cash);
            ST_CHECK(war.account[1].pending == 1 && war.account[1].compensation == 37,
                "late previous receipt cannot clear the current installment");
            cash.source_id = terms.front().source_id; cash.ok = 0; cash.committed_amount = 0;
            test.settle_treaty_transfer(cash);
            ++due.day;
            test.run_reparations(due, terms);
            ST_CHECK(war.active == (i == 2), "only confirmed arrears above three installments break peace");
            --due.day;
        }
        ST_CHECK(test._reparations.empty() && war.account[1].failed == 3 &&
            !test.truce_active(war.attacker_slot, war.defender_slot, due.day + 1),
            "final unpaid installment reopens conflict, expires bilateral truce and retires schedule");
    }
    for (int occupier : {1, 2}) {
        auto test = sim.core;
        auto &war = test._wars.front();
        war.aims[0] = {MPEACE_WHITE, 0};
        test.set_controller(base, occupier);
        std::vector<MilitaryIntent> terms;
        test.execute_treaty(war, {MPEACE_WHITE, 0, 0}, {0}, 0, sim.day, terms);
        test.clear_controller(base); // Later liberation cannot change the historical result.
        test.prepare_campaign_results();
        ST_CHECK(test._campaign_results.at(handle_for(0)).front().achieved == (occupier == 2),
            "bilateral peace does not restore land held by another participant");
    }
    MilitaryCommand deploy, strategy;
    deploy.other = strategy.other = front;
    deploy.count = sim.core._corps[0].id; strategy.count = 2;
    ST_CHECK(sim.submit(MCMD_CORPS_ASSIGN_FRONT, 0, deploy) && sim.submit(MCMD_FRONT_SET_ORDER, 0, strategy),
             "campaign gives one deployment and one strategic order");
    ST_STEP(sim, 27);
    const auto checkpoint = sim.core.encode();
    Sim cold = sim;
    ST_CHECK(cold.core.restore(checkpoint.data(), checkpoint.size(), cold.error), "deployment cold load");
    ST_CHECK(sim.core._fronts[0].journal.size() == 2 && sim.core._fronts[0].journal.back().side[0].heads == 90 &&
        !sim.core._fronts[0].journal.back().side[0].arrivals, "deployment is not reinforcement in the daily report");
    for (int bad = 0; bad < 5; ++bad) {
        auto corrupt = sim.core;
        auto &history = corrupt._fronts[0].journal;
        if (bad == 0) history.back().day = history.front().day;
        if (bad == 1) history.back().side[1].losses = -1;
        if (bad == 2) history.back().side[0].ration = MILITARY_Q16 + 1;
        if (bad == 3) history.back().control = t.cell_count + 1;
        if (bad == 4) history.back().side[1].organization = 100;
        const auto bytes = corrupt.encode();
        ST_CHECK(!cold.core.restore(bytes.data(), bytes.size(), cold.error) && cold.core.encode() == checkpoint,
            "invalid report chronology, counts or ratios refused atomically: " + std::to_string(bad));
    }
    int gains = 0;
    bool first = false;
    for (int days = 0; days < 180 && sim.core.controller_of(second) != 0; ++days) {
        ST_STEP(sim, sim.day + 1);
        ST_STEP(cold, cold.day + 1);
        if (sim.core.encode() != cold.core.encode()) {
            ST_CHECK(false, "deployment replay diverged on day " + std::to_string(sim.day));
        }
        if (sim.core.controller_of(second) != 0) {
            if (sim.core._fronts.empty() || sim.core._fronts[0].journal.empty() ||
                sim.core._fronts[0].journal.back().day != sim.dg.day || sim.dg.day != sim.core.last_day() || sim.core._fronts[0].journal.size() > 28)
                ST_CHECK(false, "campaign report lost a day or exceeded the two-window bound");
            gains += sim.core._fronts[0].journal.back().control;
        } else {
            // Final contact captured: front concludes cleanly without a disconnected ghost shell.
            if (!sim.core._fronts.empty() && !sim.core._fronts[0].journal.empty())
                gains += sim.core._fronts[0].journal.back().control;
            else
                gains += 1;
        }
        for (const auto &intent : sim.last)
            if (intent.kind == MILITARY_INTENT_TRANSFER_TERRITORY)
                ST_CHECK(false, "occupation cannot issue a Country cession before signing peace");
        if (sim.core.controller_of(kEnclave) == 0 && sim.core.controller_of(second) != 0) {
            first = true;
            if (sim.core._fronts.size() != 1 || sim.core._fronts[0].id != front ||
                sim.core._fronts[0].orders[0] != 2 || sim.core._corps[0].front != front) {
                ST_CHECK(false, "advance lost front identity, order or corps");
            }
        }
    }
    ST_CHECK(gains == 2, "two consecutive captures give exactly two control gains including last contact");
    ST_CHECK(first && sim.core.controller_of(second) == 0,
        "standing order takes two successive contacts without retargeting; activity=" +
        std::to_string(sim.core._corps[0].activity) + " first=" + std::to_string(first));
    int departing = -1;
    ST_CHECK(sim.core.resolve_army(sim.core._corps.front().armies.front(), departing), "field identity before peace");
    const auto abroad = sim.core._armies.cell[departing];
    MilitaryCommand peace;
    peace.other = sim.core.war_between(0, 2);
    ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, peace), "campaign proposes legal peace");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(!sim.core.at_war(0, 2) && sim.core._fronts.empty() && sim.core._corps.size() == 1 &&
        !sim.core._corps[0].front && sim.core._corps[0].quotas == group.ints && sim.max_abs_reconcile == 0,
        "campaign ends without dismantling the corps or leaking goods");
    const auto &summary = sim.core._wars.front();
    ST_CHECK(summary.ended == sim.dg.day && summary.campaign_days == summary.ended - summary.start_day &&
        !summary.account[1].ceded && !summary.account[0].claim_received && !summary.account[1].pending,
        "white peace does not grant a captured objective");
    {
        auto malformed = sim.core;
        malformed._wars.front().account[0].paid = -1;
        const auto invalid_account = malformed.encode();
        const auto before = sim.core.encode();
        ST_CHECK(!sim.core.restore(invalid_account.data(), invalid_account.size(), sim.error) &&
            sim.error == "pkmi_bad_campaign" && sim.core.encode() == before, "invalid war expenses refuse atomic install");
    }
    const auto returning = sim.core.encode();
    Sim peacetime = sim;
    ST_CHECK(peacetime.core.restore(returning.data(), returning.size(), peacetime.error), "restore pending withdrawal");
    const auto formation = sim.core._corps.front().armies.front();
    int32_t leader = -1;
    ST_CHECK(sim.core.resolve_army(formation, leader), "returning formation still exists");
    int nearest = -1;
    for (int cell = 0; cell < t.cell_count; ++cell) {
        if (sim.dg.cell_owner_slot[cell] != 0 || t.is_water[cell] || sim.core.controller_of(cell) > 0) continue;
        if (nearest < 0 || sim.core.cell_distance(abroad, cell) < sim.core.cell_distance(abroad, nearest)) nearest = cell;
    }
    ST_CHECK(sim.core._armies.cell[leader] == nearest && !sim.core._corps.front().recalling &&
        !sim.core.passable_for(kEnclave, 0, sim.dg) && !sim.core.exploration_passable_for(kEnclave, 0, sim.dg),
        "white peace returns the whole formation without opening borders or marching");
    for (int elapsed = 0; elapsed < 45; ++elapsed) {
        ST_STEP(sim, sim.day + 1);
        ST_STEP(peacetime, peacetime.day + 1);
        if (sim.core._armies.engagement[leader] >= 0 || sim.core.controller_of(kEnclave) >= 0 ||
            sim.core.controller_of(second) >= 0 || sim.core.at_war(0, 2))
            ST_CHECK(false, "withdrawal cannot restart a battle or retain control");
        if (sim.core.encode() != peacetime.core.encode() || sim.max_abs_reconcile || peacetime.max_abs_reconcile)
            ST_CHECK(false, "daily peacetime withdrawal or inventory divergence D" + std::to_string(sim.day));
    }
    ST_CHECK(sim.core.resolve_army(formation, leader) && sim.core._armies.cell[leader] == nearest &&
        !sim.core._corps.front().recalling && sim.core._corps.front().quotas == group.ints &&
        sim.core._armies.engagement[leader] < 0 && !sim.core._armies.path_len[leader],
        "peace returns actual troops to nearest friendly land: location=" + std::to_string(sim.core._armies.cell[leader]) +
        " activity=" + std::to_string(sim.core._corps.front().activity));
    return true;
}

bool test_war_peace_save(const MilitaryTerrainInput &t, std::string &report, uint64_t &hash_out) {
    Sim sim;
    ST_CHECK(sim.init(t, 777), "war sim init");
    {
        auto one = sim.core, two = sim.core;
        MilitaryEvent a;
        a.day = 1; a.type = MILITARY_EVENT_BATTLE_RESOLVED; a.cell = 12; a.i0 = 0; a.i1 = 2; a.value = 10;
        auto b = a; b.cell = 13;
        auto other = b; other.cell = 14;
        one.push_event(other); one.push_event(a);
        two.push_event(b); two.push_event(other); two.push_event(a);
        ST_CHECK(two._events.size() == 3 && two._events[1].value == 10,
            "no cross-world lookup hit on a live same-day row with a different cell");
        two = sim.core;
        two.push_event(b); two.push_event(a);
        ST_CHECK(two._events.size() == 2 && two._events.front().value == 10,
            "same worker and same day must not merge another world's event into an unrelated battle");
        two.push_event(b);
        const auto page = two.events_after(0, 1);
        const auto next_page = two.events_after(page.empty() ? 0 : page.front().id, 1);
        ST_CHECK(page.size() == 1 && next_page.size() == 1 && page[0].cell == 12 && next_page[0].cell == 13 &&
            next_page[0].value == 20, "a coalesced event cannot hide an earlier unforwarded id at a page boundary");
    }
    const int32_t C = cell_at(13, 12);   // country 0, west neighbour of the enclave
    ST_CHECK(is_neighbor(t, C, kEnclave), "enclave adjacent to staging cell");
    {
        MilitaryCommand c;
        c.cell = C;
        c.unit_to = 0;
        ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, c), "state.build barracks C");
        MilitaryCommand target;
        target.value = 100;
        ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, target), "force.set_target 100");
    }
    sim.seed_local_personnel(C, 100);
    ST_STEP(sim, 21);
    ST_CHECK(sim.core.country_soldiers(0) == 100, "staging fixture conserved");
    {
        MilitaryCommand c;
        c.cell = C;
        c.ints = {0, 100};
        ST_CHECK(sim.submit(MCMD_ARMY_CREATE, 0, c), "army.create at C");
        MilitaryCommand w;
        w.other = handle_for(2);
        ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, w), "war.declare 0 -> 2");
    }
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(sim.core.at_war(0, 2) && has_event(sim.core, MILITARY_EVENT_WAR_DECLARED), "war active + WAR_DECLARED event");
    const int32_t army = sim.army_of(0);
    ST_CHECK(army >= 0, "army exists");
    {
        MilitaryCommand c;
        c.army = sim.core.army_handle(army);
        c.cell = kEnclave;
        ST_CHECK(sim.submit(MCMD_ARMY_MOVE, 0, c), "army.move into enemy cell");
    }
    bool engaged = false;
    for (int32_t k = 0; k < 90 && sim.core.controller_of(kEnclave) != 0; ++k) {
        ST_STEP(sim, sim.day + 1);
        for (const MilitaryEngagement &e : sim.core.engagements()) {
            if (e.active || e.cell_a == kEnclave || e.cell_b == kEnclave) engaged = true;
        }
    }
    ST_CHECK(engaged, "movement into enemy cell opened an engagement");
    ST_CHECK(sim.core.controller_of(kEnclave) == 0, "capture: controller of enclave is the attacker");
    ST_CHECK(has_event(sim.core, MILITARY_EVENT_CELL_CONTROL_CHANGED), "CELL_CONTROL_CHANGED event emitted");
    {
        auto branch = sim.core;
        const int war_id = branch.war_between(0, 2);
        bool recorded = false;
        for (const auto &event : branch._events) if (event.type == MILITARY_EVENT_CELL_CONTROL_CHANGED)
            recorded |= event.war_id == war_id && war_id > 0;
        ST_CHECK(recorded, "control event records war identity at emission");
        MilitaryEvent sample;
        sample.war_id = war_id; sample.day = sim.day; sample.cell = C;
        sample.type = MILITARY_EVENT_BATTLE_RESOLVED; sample.i0 = 0; sample.i1 = 2; sample.value = 4;
        branch.push_event(sample);
        const auto saved = branch.encode();
        const auto before = branch._events.size();
        ST_CHECK(branch.restore(saved.data(), saved.size(), sim.error), "restore day-local battle event index");
        branch.push_event(sample);
        ST_CHECK(branch._events.size() == before && branch._events.back().value == 8,
            "same-day coalescing survives a cold load");
        sample.war_id = war_id + 1000;
        branch.push_event(sample);
        ST_CHECK(branch._events.size() == before + 1, "a different war never merges into the same battle cell");
        const auto bad = branch.encode();
        ST_CHECK(!sim.core.restore(bad.data(), bad.size(), sim.error) && sim.error == "pkmi_event_war_invalid",
            "reject dangling war references in the event log");
    }
    ST_CHECK(sim.core.report().cells_captured > 0 || sim.core.control_revision() > 0, "control revision bumped");
    {
        MilitaryCommand formation;
        formation.op = MCMD_ARMY_CREATE;
        formation.country = handle_for(2);
        formation.cell = kEnclave;
        formation.value = 912;
        sim.core.apply_command(formation, sim.day);
        const auto rejected = sim.core.take_player_command_rejections();
        ST_CHECK(rejected.size() == 1 && rejected[0].caller_sequence == 912 &&
                     std::string(rejected[0].reason) == "cell_occupied",
                 "player formation: a foreign controller rejects a local order");
    }
    ST_STEP(sim, sim.day + 2);   // let run_wars record the full occupation
    // PKMI round trip mid-war (armies, engagements history, wars, events).
    {
        const std::vector<uint8_t> bytes = sim.core.encode();
        MilitaryCore copy;
        std::string error;
        copy.configure(make_catalog(), 777, error);
        copy.set_terrain(t, error);
        const bool ok = copy.restore(bytes.data(), bytes.size(), error);
        ST_CHECK(ok, std::string("PKMI restore ") + error);
        if (copy.state_hash() != sim.core.state_hash()) report += describe_diff(sim.core, copy);
        ST_CHECK(copy.state_hash() == sim.core.state_hash(), "PKMI restore -> identical state_hash");
        ST_CHECK(copy.encode() == bytes, "PKMI re-encode byte-identical");
    }
    {
        MilitaryCore treaty = sim.core;
        const int32_t unrelated = cell_at(25, 12);
        const int32_t occupied_home = cell_at(8, 12);
        treaty.set_controller(unrelated, 0);
        treaty.set_controller(occupied_home, 2);
        std::vector<MilitaryIntent> terms;
        treaty.execute_treaty(treaty._wars.front(), {MPEACE_CEDE_CELL, kEnclave, 0}, {0}, 0, sim.day, terms);
        ST_CHECK(terms.size() == 2 && terms[0].kind == MILITARY_INTENT_TRANSFER_TERRITORY &&
                 terms[1].kind == MILITARY_INTENT_ANNEX_COUNTRY && terms[1].country_a == handle_for(2),
                 "last-cell cession cannot leave a live country with zero territory");
        ST_CHECK(treaty.controller_of(unrelated) == 0 && treaty.controller_of(occupied_home) < 0,
                 "peace clears both parties' occupations but not an unrelated front");
    }
    std::vector<int32_t> ints = {MPEACE_CEDE_CELL, kEnclave, 0, MPEACE_ANNEX, 0, 0};
    std::vector<int64_t> longs = {0, 0};
    int32_t war_id = sim.core.war_between(0, 2);
    ST_CHECK(sim.core.evaluate_peace(war_id, handle_for(0), ints, longs).acceptance_band < 2,
        "a country is not signed away on the day it falls");
    const int64_t fallen = sim.day;
    while (sim.day < fallen + 150 && sim.core.evaluate_peace(war_id, handle_for(0), ints, longs).acceptance_band < 2)
        ST_STEP(sim, sim.day + 1);
    ST_CHECK(sim.day >= fallen + 30, "holding it for months wears its will down: " + std::to_string(sim.day - fallen));
    const MilitaryPeaceEvaluation ev = sim.core.evaluate_peace(war_id, handle_for(0), ints, longs);
    ST_CHECK(ev.valid && ev.willing_q16 >= ev.price_q16, "fully occupied enemy willing to accept cede+annex");
    {
        MilitaryCommand c;
        c.other = (uint64_t)(uint32_t)war_id;
        c.ints = ints;
        c.longs = longs;
        ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, c), "peace.propose cede+annex");
    }
    ST_STEP(sim, sim.day + 1);
    bool cede = false, annex = false;
    for (const MilitaryIntent &in : sim.last) {
        if (in.kind == MILITARY_INTENT_TRANSFER_TERRITORY && in.cell == kEnclave && in.count == 1 &&
            in.country_b == handle_for(0))
            cede = true;
        if (in.kind == MILITARY_INTENT_ANNEX_COUNTRY && in.country_a == handle_for(2) && in.country_b == handle_for(0))
            annex = true;
    }
    ST_CHECK(cede && annex, "treaty emits TRANSFER_TERRITORY + ANNEX_COUNTRY intents the same day");
    ST_CHECK(!sim.core.at_war(0, 2) && has_event(sim.core, MILITARY_EVENT_WAR_ENDED) &&
                 has_event(sim.core, MILITARY_EVENT_COUNTRY_ANNEXED),
             "war closed, WAR_ENDED + COUNTRY_ANNEXED events");
    // Bridge applies the cession (D+1) the way Country would.
    sim.dg.cell_owner_slot[(size_t)kEnclave] = 0;
    sim.dg.country_handle[2] = 0;
    ST_STEP(sim, sim.day + 10);
    {
        std::string leak = "ledger reconcile_delta == 0 throughout the war run";
        if (sim.max_abs_reconcile != 0 || sim.core.report().reconcile_delta != 0) {
            leak += " (max=" + std::to_string(sim.max_abs_reconcile) +
                    " first_leak_day=" + std::to_string(sim.first_leak_day) +
                    " live=" + std::to_string(sim.core.report().reconcile_delta) +
                    " events=" + sim.first_leak_events + ")";
        }
        ST_CHECK(sim.max_abs_reconcile == 0 && sim.core.report().reconcile_delta == 0,
                 leak.c_str());
    }
    {
        const std::vector<uint8_t> bytes = sim.core.encode();
        MilitaryCore copy;
        std::string error;
        copy.configure(make_catalog(), 777, error);
        copy.set_terrain(t, error);
        ST_CHECK(copy.restore(bytes.data(), bytes.size(), error) && copy.state_hash() == sim.core.state_hash() &&
                     copy.encode() == bytes,
                 "PKMI round trip after peace");
    }
    hash_out = sim.core.state_hash();
    return true;
}
// --- 9. auto-discharge reconciled against a partially applied Economy move
// run_recruitment removes the surplus garrison heads when it emits the
// DISCHARGE intent; the receipt must then only put back the heads Economy did
// NOT move (requested - committed). A receipt that removed them a second time
// (or a core that ignored the shortfall) leaves Military and Economy unequal.
