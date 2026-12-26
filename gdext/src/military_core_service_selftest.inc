// One corps, one service type, and the whole-body strength published for it.
bool test_corps_service(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 958), "service fixture");
    ST_STEP(sim, 1);
    auto &core = sim.core;
    const int32_t home = sim.dg.country_capital_cell[0];
    MilitaryCommand mixed;
    mixed.ints = {0, 3, 1, 5};
    ST_CHECK(!sim.submit(MCMD_CORPS_CREATE, 0, mixed) && sim.error == "corps_mixed_service",
        "a mixed corps cannot be created");
    ST_CHECK(!sim.submit(MCMD_CORPS_TEMPLATE, 0, mixed) && sim.error == "corps_mixed_service",
        "a mixed template cannot be saved");
    const auto raise = [&](int32_t unit, int64_t heads) {
        const int32_t army = core.create_army(0, home);
        const int32_t lot = core.lot_find_or_create(MILITARY_LOT_ARMY, army, 0, unit, 256);
        core._lots.count[lot] = heads;
        core.refresh_army_cache(army);
        core._corps.emplace_back();
        auto &row = core._corps.back();
        row.id = core._next_corps_id++;
        row.country = handle_for(0);
        row.quotas = {unit, int32_t(heads)};
        row.armies = {core.army_handle(army)};
        return army;
    };
    const int32_t first = raise(0, 4);
    raise(1, 4);
    MilitaryCommand merge;
    merge.op = MCMD_CORPS_MERGE;
    merge.country = handle_for(0);
    merge.other = core._corps[0].id;
    merge.count = core._corps[1].id;
    const char *refused = core.field_order_error(merge);
    ST_CHECK(refused && std::string(refused) == "corps_mixed_service", "different services cannot merge");

    MilitaryCommand change;
    change.other = core._corps[0].id;
    change.ints = {1, 5};
    core._engagements.emplace_back();
    core._armies.engagement[first] = 0;
    ST_CHECK(!sim.submit(MCMD_CORPS_EDIT, 0, change) && sim.error == "corps_changeover_engaged",
        "a corps in combat cannot change service");
    core._corps[0].quotas = {0, 3, 1, 5};
    core.run_corps_reinforcement(sim.dg);
    ST_CHECK(core._corps[0].quotas.size() == 4, "an old mixed corps is not reorganised in combat");
    core._armies.engagement[first] = -1;
    core._engagements.clear();

    core._corps.pop_back();
    auto &row = core._corps.front();
    row.quotas = {1, 5};
    const int32_t trained = core.lot_find_or_create(MILITARY_LOT_GARRISON, home, 0, 1, 256);
    core._lots.count[trained] = 5;
    sim.dg.cell_owner_slot[home] = 0;
    sim.dg.cell_soldiers[home] = 5;
    sim.dg.cell_population[home] = 100;
    core._lane_intents.clear();
    core.run_corps_reinforcement(sim.dg);
    ST_CHECK(row.returns.size() == 1 && row.returns[0].count == 4 && core._lane_intents.size() == 1 &&
        core._lane_intents[0].kind == MILITARY_INTENT_ARMY_DISEMBARK && core._lots.count[trained] == 5,
        "the old service leaves before any new soldier boards");
    MilitaryIntentReceipt left;
    left.kind = MILITARY_INTENT_ARMY_DISEMBARK;
    left.source_id = row.returns[0].army;
    left.cell = row.returns[0].cell;
    left.ok = 1;
    left.committed_count = 4;
    core._lane_intents.clear();
    core.reconcile_receipts({left});
    ST_CHECK(row.armies.empty() && !core.corps_holds_other_service(row), "the old body is fully discharged");
    core.run_corps_reinforcement(sim.dg);
    ST_CHECK(core._lane_intents.size() == 1 && core._lane_intents[0].kind == MILITARY_INTENT_ARMY_EMBARK &&
        core._lane_intents[0].count == 5, "the new service then boards");

    row.quotas = {0, 5, 1, 5};
    core.run_corps_reinforcement(sim.dg);
    ST_CHECK(row.quotas == std::vector<int32_t>({1, 5}), "an old mixed corps keeps one service, regulars on a tie");

    const int32_t body = raise(1, 6);
    auto &full = core._corps.back();
    full.quotas = {1, 10};
    const auto under = core.corps_strength(full);
    ST_CHECK(under.now > 0 && under.short_heads > 0 &&
        under.now + under.short_heads + under.short_gear + under.short_condition == under.full,
        "shortfalls account for the whole gap to full strength");
    ST_CHECK(core.army_power(body) == under.now, "a single body is as strong as its corps");
    core._armies.morale_q16[body] /= 2;
    const auto shaken = core.corps_strength(full);
    ST_CHECK(shaken.now < under.now && shaken.full == under.full && shaken.short_condition > under.short_condition,
        "low morale reduces current strength, not the establishment");
    return true;
}
