bool test_mobilization(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 1772, make_catalog(2000)), "mobilization: two independent budgets");
    const int post = cell_at(5, 12), foreign = cell_at(24, 12);
    sim.record_lot(post, 0);
    MilitaryCommand standing;
    standing.value = 20;
    ST_CHECK(sim.submit(MCMD_FORCE_SET_TARGET, 0, standing), "twenty standing personnel");
    {
        auto pending = sim;
        auto &c = pending.core;
        c._last_day = 15;
        auto *st = c.cell_state(post, true);
        st->pending_enlist = 2;
        std::vector<MilitaryIntent> intents;
        c.run_recruitment(pending.dg, intents);
        ST_CHECK(c.cell_state(post,false)->pending_enlist == 2,
            "sampling cannot cancel two outstanding heads before their receipts");
    }
    MilitaryCommand group;
    group.ints = {0,40}; group.longs = {65};
    ST_CHECK(sim.submit(MCMD_CORPS_CREATE,0,group), "mobilization has an assigned corps");
    auto other = sim;
    other.record_lot(foreign, 0);
    ST_STEP(sim, 13); ST_STEP(other, 13);
    const auto &p = sim.core._policies[0];
    const int64_t base_cost = p.per_soldier_cost;
    ST_CHECK(sim.core.country_soldiers(0) == 20 && base_cost > 0 && base_cost == other.core._policies[0].per_soldier_cost,
        "foreign barracks do not change our personnel estimate: " + std::to_string(p.per_soldier_cost) +
        " versus " + std::to_string(other.core._policies[0].per_soldier_cost));
    sim.core._policies[0].spend_upkeep_30 = 6000;
    sim.core.update_force_targets(sim.dg);
    ST_CHECK(p.per_soldier_cost >= base_cost + 9 && p.per_soldier_cost <= base_cost + 11,
        "only settled national repairs enter the estimate");
    {
        auto forecast = sim.core;
        const auto before = forecast.state_hash();
        forecast.prepare_mobilization_preview();
        const auto &policy = forecast._policies[0];
        const auto &peak = policy.preview[3];
        ST_CHECK(forecast.state_hash() == before && policy.preview_ready && peak.target == 40 &&
            peak.recruits == 20 && peak.employed == 0 && peak.daily_cost_delta == 20 * p.per_soldier_cost,
            "previews are pure and use the same national cost as execution");
        forecast._last_digest.cell_unemployed[post] = 4;
        forecast._last_digest.country_cash[0] = 1;
        forecast.prepare_mobilization_preview();
        ST_CHECK(peak.employed == 16 && peak.recruits == 20 && peak.cash_short,
            "preview separates forced employment loss and cash risk");
        forecast._policies[0].levy_enabled = 0;
        forecast.prepare_mobilization_preview();
        ST_CHECK(!peak.employed && peak.recruits == 4, "no employed draft without levy consent");
        forecast.cell_state(post, false)->paused = 1;
        forecast.prepare_mobilization_preview();
        ST_CHECK(!peak.recruits && peak.posts_short, "paused posts cannot promise recruits");
        auto &budget = forecast._policies[0];
        budget.mobilization = 3; budget.target_mode = 1; budget.target_value = 100 * budget.per_soldier_cost;
        for (int i = 0; i < 8; ++i) forecast.update_force_targets(sim.dg);
        ST_CHECK(budget.standing_target == 100 && budget.effective_target == 200,
            "budget target never compounds its mobilization multiplier");
        forecast._catalog.mobilization_bp.insert(forecast._catalog.mobilization_bp.end(),
            {4, 10000, 15000, 20000, 30000});
        forecast._country_era[0] = 4;
        forecast.update_force_targets(sim.dg);
        ST_CHECK(budget.effective_target == 300, "era boundary uses the new catalog row");
        budget.target_mode = 0; budget.target_value = INT64_MAX;
        forecast.update_force_targets(sim.dg);
        ST_CHECK(budget.effective_target == INT64_MAX, "large target saturates rather than changing sign");
        auto invalid_catalog = make_catalog();
        invalid_catalog.mobilization_bp = {0, 10000, 13000, 12000, 20000};
        ST_CHECK(!forecast.configure(invalid_catalog, 1, sim.error) && sim.error == "military_bad_mobilization",
            "native catalog rejects a decreasing mobilization tier");
    }
    MilitaryCommand order;
    for (int64_t invalid : {-1LL, 4LL, 4294967296LL}) {
        order.count = invalid;
        ST_CHECK(!sim.submit(MCMD_SET_MOBILIZATION, 0, order) && sim.error == "command_bad_mobilization",
            "invalid mobilization never enters the sealed queue");
    }
    order.count = 3;
    ST_CHECK(sim.submit(MCMD_SET_MOBILIZATION, 0, order) && !p.mobilization,
        "queue does not mobilize immediately");
    auto cold = sim;
    const auto pending = sim.core.encode();
    ST_CHECK(cold.core.restore(pending.data(), pending.size(), cold.error), "pending mobilization restores");
    ST_STEP(sim, 14);
    ST_CHECK(p.effective_target == 40 && p.standing_target == 20 && sim.core.country_soldiers(0) == 20,
        "mobilization raises demand, not soldiers");
    ST_STEP(sim, 19); ST_STEP(cold, 19);
    ST_CHECK(sim.core.state_hash() == cold.core.state_hash() && sim.core.country_soldiers(0) == 40 &&
        sim.enlist_by_cell[post] == 0 && sim.dg.cell_unemployed[post] == 160,
        "mobilized posts debit the labor pool once after cold load");
    auto bad = sim.core;
    bad._policies[0].mobilization = 4;
    auto bytes = bad.encode();
    const auto hash = sim.core.state_hash();
    ST_CHECK(!sim.core.restore(bytes.data(), bytes.size(), sim.error) && sim.core.state_hash() == hash,
        "bad policy refuses atomic installation");
    bad = sim.core;
    for (const auto &invalid : std::vector<std::vector<int64_t>>{{-1}, {2, 1}, std::vector<int64_t>(367, 0)}) {
        bad._policies[0].tax_history = invalid;
        bytes = bad.encode();
        ST_CHECK(!sim.core.restore(bytes.data(), bytes.size(), sim.error) && sim.error == "pkmi_bad_tax_window" &&
            sim.core.state_hash() == hash, "invalid fiscal history cannot replace the installed state");
    }
    bad = sim.core;
    auto &tax = bad._policies[0];
    ST_CHECK(tax.observe_tax(100, 1) == 36500 && tax.observe_tax(100, 2) == 18250,
        "idle day never repeats a receipt");
    for (int i = 3; i <= 365; ++i) tax.observe_tax(100, i);
    ST_CHECK(tax.observe_tax(107, 366) == 7, "first receipt expires after exactly 365 days");
    bad._last_day = 366;
    for (auto &g : bad._corps) g.history.clear(); // the fixture advanced beyond the 30-day ledger window
    bytes = bad.encode();
    auto restored_tax = sim.core;
    ST_CHECK(restored_tax.restore(bytes.data(), bytes.size(), sim.error) && restored_tax.encode() == bytes &&
        restored_tax.state_hash() == bad.state_hash() && restored_tax._policies[0].observe_tax(109, 367) == 9,
        "wrapped tax window restores in chronological order");
    ST_CHECK(tax.observe_tax(1, 367) == 0 && tax.observe_tax(2, 368) == 365 && tax.observe_tax(-1, 369) == 0 &&
        tax.observe_tax(999, 370) == 0, "missing or replaced generation cannot inherit previous receipts");
    bad = sim.core;
    bad._policies[0].paid.back().upkeep = -1;
    bytes = bad.encode();
    ST_CHECK(!sim.core.restore(bytes.data(), bytes.size(), sim.error) && sim.error == "pkmi_bad_expense_ledger" &&
        sim.core.state_hash() == hash, "negative historical payment rejects the entire load");
    {
        auto ledger = sim.core;
        for (auto &policy : ledger._policies) policy.paid = {};
        MilitaryIntentReceipt a, b, refused;
        a.kind = MILITARY_INTENT_PAY_WAGES; a.country_handle = handle_for(0); a.ok = 1; a.committed_amount = 37;
        b = a; b.kind = MILITARY_INTENT_ARMY_PAY; b.committed_amount = 13;
        refused = b; refused.ok = 0; refused.committed_amount = 100;
        ledger.reconcile_receipts({a, b, refused});
        ST_CHECK(ledger._policies[0].paid_window().payroll == 50 && !ledger._policies[1].paid_window().payroll,
            "two actual transfers, no refused or foreign payroll");
        for (int i = 1; i < 30; ++i) ledger.reconcile_receipts({});
        auto restored = sim.core;
        const auto checkpoint = ledger.encode();
        ST_CHECK(restored.restore(checkpoint.data(), checkpoint.size(), sim.error) &&
            restored.state_hash() == ledger.state_hash() && restored._policies[0].paid_window().payroll == 50,
            "thirtieth receipt day retained across load");
        restored.reconcile_receipts({});
        ST_CHECK(!restored._policies[0].paid_window().payroll, "old payment expires even on a quiet day");
    }
    bad = sim.core; order.count = -1; order.op = MCMD_SET_MOBILIZATION;
    bad._pending.push_back(order); bytes = bad.encode();
    ST_CHECK(!sim.core.restore(bytes.data(), bytes.size(), sim.error) && sim.core.state_hash() == hash,
        "bad queued order refuses atomic installation");
    order.count = 0;
    ST_CHECK(sim.submit(MCMD_SET_MOBILIZATION, 0, order), "stand down");
    ST_STEP(sim, 31);
    ST_CHECK(sim.core.country_soldiers(0) == 20 && sim.enlist_by_cell[post] == 0 &&
        sim.dg.cell_unemployed[post] == 180 && !sim.core._policies[0].demobilizing,
        "standing target restored without duplicate labor refunds");
    MilitaryCommand war, treaty;
    group.ints = {0, 40}; group.longs = {65};
    order.count = 3; war.other = handle_for(2);
    ST_CHECK(sim.submit(MCMD_SET_MOBILIZATION, 0, order) &&
        sim.submit(MCMD_WAR_DECLARE, 0, war), "same-day wartime posture and corps");
    war.other = handle_for(1);
    ST_CHECK(sim.submit(MCMD_WAR_DECLARE, 0, war), "second independent conflict");
    ST_STEP(sim, 44);
    ST_CHECK(sim.core.country_soldiers(0) == 40 && sim.enlist_by_cell[post] == 0 && sim.core._policies[0].wartime,
        "40 soldiers in the field");
    treaty.other = sim.core.war_between(0, 2);
    ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, treaty), "end first conflict");
    ST_STEP(sim, 45);
    ST_CHECK(sim.core._policies[0].mobilization == 3 && sim.core.at_war(0, 1), "no premature stand-down");
    treaty.other = sim.core.war_between(0, 1);
    ST_CHECK(sim.submit(MCMD_PEACE_PROPOSE, 0, treaty), "end final conflict");
    ST_STEP(sim, 46);
    ST_CHECK(!sim.core._policies[0].mobilization && sim.core._policies[0].demobilizing &&
        !sim.core._corps.front().returns.empty(), "last peace orders surplus personnel home");
    auto branch = sim;
    bytes = sim.core.encode();
    ST_CHECK(branch.core.restore(bytes.data(), bytes.size(), branch.error), "restore outstanding field return");
    while (sim.day < 62) {
        ST_CHECK(sim.step() && branch.step() && sim.core.state_hash() == branch.core.state_hash(),
            "demobilization replay follows the same receipts");
    }
    ST_CHECK(sim.core.country_soldiers(0) == 20 && sim.dg.cell_unemployed[post] == 180 &&
        sim.core._corps.front().quotas == group.ints && sim.enlist_by_cell[post] == 0 && !sim.max_abs_reconcile,
        "stand-down preserves establishment, refunds surplus labor exactly once and never reboards it");
    return true;
}
