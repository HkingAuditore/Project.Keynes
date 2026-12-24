// What land costs at the table, and that only held land can be signed for.
bool test_peace_prices(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 71001), "peace price fixture");
    auto &core = sim.core;
    // Country 1: capital, a second city, a town and nine villages.
    const int32_t capital = cell_at(20, 10), city = cell_at(16, 10), town = cell_at(17, 10), village = cell_at(18, 10);
    std::fill(sim.dg.cell_owner_slot.begin(), sim.dg.cell_owner_slot.end(), 0);
    for (int32_t cell : {capital, city, town}) sim.dg.cell_owner_slot[cell] = 1;
    for (int i = 0; i < 9; ++i) sim.dg.cell_owner_slot[cell_at(18 + i % 3, 11 + i / 3)] = 1;
    sim.dg.cell_owner_slot[village] = 1; sim.dg.cell_owner_slot[cell_at(18, 11)] = 0;
    core._terrain.settlement_tier[capital] = core._terrain.settlement_tier[city] = 3;
    core._terrain.settlement_tier[town] = 2;
    sim.dg.country_capital_cell[1] = capital;
    core._last_digest = sim.dg;
    core._last_day = sim.dg.day = 200;
    MilitaryWar war;
    war.id = 7; war.active = 1; war.start_day = 100;
    war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    const auto price = [&](std::vector<int32_t> terms) {
        const auto quote = core.evaluate_peace(7, handle_for(0), terms, {});
        return quote.valid ? quote.price_q16 : -1;
    };
    const int64_t land = 200 + 200 + 80 + 9 * 10, one = 100 * int64_t(MILITARY_Q16);
    const auto city_price = price({MPEACE_CEDE_CELL, city, 0}), seat = price({MPEACE_CEDE_CELL, capital, 0});
    ST_CHECK(core.land_value_q16(1) == land * MILITARY_Q16 && city_price == 200 * one / land && seat == 400 * one / land,
        "a cell costs its share of the country, the capital twice that");
    ST_CHECK(price({MPEACE_CEDE_CELL, village, 0}) == 2 * MILITARY_Q16, "no land is cheaper than two points");
    const auto whole = price({MPEACE_ANNEX, 0, 0});
    ST_CHECK(whole == one && price({MPEACE_CEDE_CELL, city, 0, MPEACE_ANNEX, 0, 0}) == whole &&
        price({MPEACE_CEDE_CELL, capital, 0, MPEACE_CEDE_CELL, city, 0}) == one,
        "nothing costs more than the whole country");
    const auto refused = [&](std::vector<int32_t> terms) {
        MilitaryCommand cmd;
        cmd.op = MCMD_PEACE_PROPOSE; cmd.country = handle_for(0); cmd.other = 7; cmd.effective_day = 200;
        cmd.longs.resize(terms.size() / 3); cmd.ints = std::move(terms);
        return core.validate_command(cmd, sim.error) ? std::string() : sim.error;
    };
    const auto before = core.encode();
    ST_CHECK(refused({MPEACE_CEDE_CELL, city, 0}) == "peace_cell_not_occupied" && core.encode() == before,
        "land nobody has taken cannot be demanded");
    core.set_controller(city, 2);
    ST_CHECK(refused({MPEACE_CEDE_CELL, city, 0}) == "peace_cell_not_occupied", "a third army's prize is not ours to sign for");
    core.set_controller(city, 0);
    core.set_controller(village, 0);
    ST_CHECK(refused({MPEACE_CEDE_CELL, city, 0}).empty(), "an occupied city may be demanded");
    ST_CHECK(price({MPEACE_CEDE_CELL, city, 0, MPEACE_RETURN_OCCUPATION, village, 0}) == city_price,
        "handing back what peace returns anyway buys nothing");
    // A clear but ordinary victory: the city can actually be won at the table.
    auto &row = core._wars.back();
    row.archived_battle_q16 = 24 * MILITARY_Q16; row.score_battle_q16 = 24 * MILITARY_Q16;
    row.attacker_losses = 100; row.defender_losses = 300;
    for (int i = 0; i < 8; ++i) { std::vector<MilitaryIntent> out; core.run_wars(sim.dg, out); }
    const auto modest = core.evaluate_peace(7, handle_for(0), {MPEACE_CEDE_CELL, city, 0}, {});
    ST_CHECK(modest.valid && modest.willing_q16 < modest.price_q16, "a third of the country is not given away for a modest lead");
    core._wars.back().archived_battle_q16 = 32 * MILITARY_Q16;
    core._wars.back().score_battle_q16 = 32 * MILITARY_Q16;
    const auto deal = core.evaluate_peace(7, handle_for(0), {MPEACE_CEDE_CELL, city, 0}, {});
    const auto text = " score=" + std::to_string(core._wars.back().score_q16() / MILITARY_Q16) + " willing=" +
        std::to_string(deal.willing_q16 / MILITARY_Q16) + " price=" + std::to_string(deal.price_q16 / MILITARY_Q16);
    report += "Peace price:" + text + "\n";
    ST_CHECK(deal.valid && deal.willing_q16 >= deal.price_q16 && whole > deal.willing_q16,
        "taking a city and winning its battles is enough to keep it, not the whole country" + text);
    const int32_t expected_cas = int32_t((300 - 100) * 10 * int64_t(MILITARY_Q16) / (400 + std::max<int64_t>(200, core._wars.back().casualty_baseline)));
    ST_CHECK(core.war_score(7, 0) == -core.war_score(7, 1) && core.war_score(7, 0) == core._wars.back().score_q16() &&
        core._wars.back().score_casualties_q16() == expected_cas, "one total, seen from either side");
    return true;
}
