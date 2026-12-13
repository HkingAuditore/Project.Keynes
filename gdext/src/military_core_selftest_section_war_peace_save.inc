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
        sim.core.country_soldiers(0) == 100, "campaign auto-recruits and fills without manual embark");
    ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, declaration), "campaign declares war");
    ST_STEP(sim, 26);
    ST_CHECK(sim.core._fronts.size() == 1, "campaign opens one contact");
    const auto front = sim.core._fronts[0].id;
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
        if (sim.core._fronts.empty() || sim.core._fronts[0].journal.empty() ||
            sim.core._fronts[0].journal.back().day != sim.dg.day || sim.dg.day != sim.core.last_day() || sim.core._fronts[0].journal.size() > 28)
            ST_CHECK(false, "campaign report lost a day or exceeded the two-window bound");
        gains += sim.core._fronts[0].journal.back().control;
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
    MilitaryCommand peace;
    peace.other = sim.core.war_between(0, 2);
    ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, peace), "campaign proposes legal peace");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(!sim.core.at_war(0, 2) && sim.core._fronts.empty() && sim.core._corps.size() == 1 &&
        !sim.core._corps[0].front && sim.core._corps[0].quotas == group.ints && sim.max_abs_reconcile == 0,
        "campaign ends without dismantling the corps or leaking goods");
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
    ST_STEP(sim, 21);
    ST_CHECK(sim.core.country_soldiers(0) == 100, "staging garrison recruited");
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
