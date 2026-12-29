bool test_war_devastation(const MilitaryTerrainInput &t, std::string &report) {
    // 1. Pack / unpack roundtrip and invalid input refusal (Rule 6).
    int32_t cb = -1, sb = -1, pb = -1;
    ST_CHECK(unpack_war_devastation_bp(
                 pack_war_devastation_bp(150, 250, 50), cb, sb, pb) &&
             cb == 150 && sb == 250 && pb == 50,
             "war devastation bp roundtrip");
    ST_CHECK(!unpack_war_devastation_bp(-1, cb, sb, pb),
             "refuse negative packed devastation bp");
    ST_CHECK(!unpack_war_devastation_bp(int64_t(1) << 48, cb, sb, pb),
             "refuse nonzero high bits in packed devastation bp");
    ST_CHECK(!unpack_war_devastation_bp(
                 pack_war_devastation_bp(10001, 0, 0), cb, sb, pb),
             "refuse civil_bp > 10000");
    ST_CHECK(!unpack_war_devastation_bp(
                 pack_war_devastation_bp(0, 10001, 0), cb, sb, pb),
             "refuse state_bp > 10000");
    ST_CHECK(!unpack_war_devastation_bp(
                 pack_war_devastation_bp(0, 0, 10001), cb, sb, pb),
             "refuse pop_bp > 10000");

    // 2. Fixture with one active war between slot 0 (attacker) and slot 1 (defender).
    Sim f;
    ST_CHECK(f.init(t, 4242), "war devastation fixture init");
    f.dg.cell_population.assign(t.cell_count, 5000);
    f.core._wars.emplace_back();
    MilitaryWar &war = f.core._wars.back();
    war.id = f.core.next_war_id();
    war.active = 1;
    war.attacker_slot = 0;
    war.defender_slot = 1;
    war.attacker_handle = f.core.country_handle_for_slot(0);
    war.defender_handle = f.core.country_handle_for_slot(1);
    war.start_day = 1;
    f.dg.day = 5;

    // 3. Refusal cases for emit_war_devastation.
    std::vector<MilitaryIntent> intents;
    f.core.emit_war_devastation(-1, 1, 0, 1, 2, 1000, 0, 99, f.dg, intents);
    f.core.emit_war_devastation(1, -1, 0, 1, 2, 1000, 0, 99, f.dg, intents);
    f.core.emit_war_devastation(1, 1, 0, 0, 2, 1000, 0, 99, f.dg, intents);
    f.core.emit_war_devastation(1, 1, 0, 1, 0, 1000, 0, 99, f.dg, intents);
    f.core.emit_war_devastation(1, 1, 0, 1, 4, 1000, 0, 99, f.dg, intents);
    f.core.emit_war_devastation(1, 1, 0, 1, 1, 0, 0, 99, f.dg, intents);
    ST_CHECK(intents.empty(), "emit_war_devastation refuses invalid inputs");

    // 4. Tier ordering (skirmish < battle < capture), determinism, and siege scaling.
    auto rates_for = [&](uint8_t tier, int64_t heads, int32_t siege, int32_t cell) {
        std::vector<MilitaryIntent> tmp;
        f.core.emit_war_devastation(1, cell, 0, 1, tier, heads, siege, 777, f.dg, tmp);
        int32_t c = 0, s = 0, p = 0;
        if (tmp.size() == 1) unpack_war_devastation_bp(tmp[0].count, c, s, p);
        return std::tuple<int32_t, int32_t, int32_t, int64_t>(
            c, s, p, tmp.empty() ? 0 : tmp[0].amount);
    };
    const auto [c1, s1, p1, seed1] = rates_for(1, 1000, 0, 2);
    const auto [c2, s2, p2, seed2] = rates_for(2, 1000, 0, 2);
    const auto [c3, s3, p3, seed3] = rates_for(3, 1000, 0, 2);
    ST_CHECK(c1 > 0 && c1 < c2 && c2 < c3 && s1 < s2 && s2 < s3 && p1 < p2 && p2 < p3,
             "devastation rates strictly grow skirmish < battle < capture");
    ST_CHECK(seed1 > 0 && seed2 > 0 && seed3 > 0 && seed1 != seed2 && seed2 != seed3,
             "devastation seeds are positive and distinct per tier");
    const auto [c2_repeat, s2_repeat, p2_repeat, seed2_repeat] = rates_for(2, 1000, 0, 2);
    ST_CHECK(c2 == c2_repeat && s2 == s2_repeat && p2 == p2_repeat && seed2 == seed2_repeat,
             "devastation rates and seed are deterministic");
    const auto [cs, ss, ps, seeds] = rates_for(2, 1000, MILITARY_Q16, 2);
    (void)seeds;
    ST_CHECK(cs > c2 && ss > s2 && ps > p2,
             "artillery/siege increases devastation rates");

    // 5. Fortification reduces civilian & civil building rates without reducing state rate.
    Sim fort_sim;
    ST_CHECK(fort_sim.init(t, 4242), "war devastation fort fixture init");
    MilitaryCatalog fort_cat = fort_sim.core.catalog();
    MilitaryStateBuilding fort_def;
    fort_def.role = MILITARY_STATE_FORTIFICATION;
    fort_def.tier = 1;
    fort_def.fort_bonus_q16 = MILITARY_Q16; // +100% fort bonus
    fort_cat.state_buildings.push_back(fort_def);
    std::string fort_err;
    ST_CHECK(fort_sim.core.configure(fort_cat, 4242, fort_err) &&
             fort_sim.core.set_terrain(t, fort_err),
             "fort fixture configure");
    fort_sim.dg.cell_population.assign(t.cell_count, 5000);
    fort_sim.dg.day = 5;
    MilitaryCellState fort_cell;
    fort_cell.cell = 2;
    fort_cell.fort_tier = 1;
    fort_sim.core._cell_states.push_back(fort_cell);
    std::vector<MilitaryIntent> fort_intents;
    fort_sim.core.emit_war_devastation(1, 2, 0, 1, 2, 1000, 0, 777, fort_sim.dg, fort_intents);
    int32_t cf = 0, sf = 0, pf = 0;
    ST_CHECK(fort_intents.size() == 1 &&
             unpack_war_devastation_bp(fort_intents[0].count, cf, sf, pf) &&
             cf < c2 && pf < p2 && sf == s2,
             "fortification protects civilians/civil buildings while state buildings take full rate");

    // 6. Receipt settlement credits defender losses, attacker loot, and refuses !ok / unknown country.
    MilitaryIntentReceipt bad_ok;
    bad_ok.kind = MILITARY_INTENT_WAR_DEVASTATION;
    bad_ok.ok = 0;
    bad_ok.source_id = 1;
    bad_ok.country_handle = war.attacker_handle;
    bad_ok.buildings_destroyed = 99;
    bad_ok.civilians_killed = 999;
    f.core.settle_war_devastation(bad_ok);
    ST_CHECK(war.account[1].buildings_destroyed == 0 && war.account[1].civilians_killed == 0,
             "failed devastation receipt is ignored");

    MilitaryIntentReceipt bad_country = bad_ok;
    bad_country.ok = 1;
    bad_country.country_handle = 0xDEADBEEFull;
    f.core.settle_war_devastation(bad_country);
    ST_CHECK(war.account[1].buildings_destroyed == 0 && war.account[0].loot_cash == 0,
             "unknown country devastation receipt does not credit war account");

    MilitaryIntentReceipt good;
    good.kind = MILITARY_INTENT_WAR_DEVASTATION;
    good.ok = 1;
    good.cell = 2;
    good.source_id = 1;
    good.country_handle = war.attacker_handle;
    good.buildings_destroyed = 3;
    good.civilians_killed = 42;
    good.loot_cash = 12345;
    good.loot_goods = 600;
    f.core.settle_war_devastation(good);
    ST_CHECK(war.account[1].buildings_destroyed == 3 &&
             war.account[1].civilians_killed == 42 &&
             war.account[0].loot_cash == 12345 &&
             war.account[0].loot_goods == 600,
             "devastation receipt credits defender losses and attacker loot");

    // 7. PKMI v18 roundtrip preserves devastation/loot counters; v17 is refused.
    const auto bytes = f.core.encode();
    MilitaryCore restored;
    std::string err;
    const bool ok_restore = restored.configure(f.core.catalog(), 4242, err) &&
                            restored.set_terrain(t, err) &&
                            restored.restore(bytes.data(), bytes.size(), err);
    ST_CHECK(ok_restore, "PKMI v18 roundtrip restore: " + err);
    ST_CHECK(!restored.wars().empty() &&
             restored.wars()[0].account[1].buildings_destroyed == 3 &&
             restored.wars()[0].account[1].civilians_killed == 42 &&
             restored.wars()[0].account[0].loot_cash == 12345 &&
             restored.wars()[0].account[0].loot_goods == 600,
             "PKMI v18 preserves war devastation and loot counters");
    auto v17 = bytes;
    v17[4] = 17;
    ST_CHECK(!restored.restore(v17.data(), v17.size(), err),
             "PKMI v17 save is strictly refused");
    return true;
}
