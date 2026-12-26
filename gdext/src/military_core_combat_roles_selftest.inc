// Width of the front, order of deployment and what each class is for.
bool test_combat_width(const MilitaryTerrainInput &t, std::string &report) {
    // An authored table must name all eras, stay positive and never shrink.
    const auto refuses = [&](auto change) {
        auto catalog = make_catalog();
        change(catalog.frontage);
        MilitaryCore core;
        std::string why;
        return !core.configure(std::move(catalog), 1, why) && why == "military_bad_frontage";
    };
    ST_CHECK(refuses([](auto &w) { w[0] = 0; }) && refuses([](auto &w) { w[3] = -1; }) &&
        refuses([](auto &w) { w = {10, 20, 40, 80, 150, 300, 299, 900, 1200, 1500, 1800}; }) &&
        refuses([](auto &w) { w[10] = MILITARY_MAX_FRONTAGE + 1; }), "malformed front widths are refused");
    // Deployment: guns first, up to three tenths; the rest fill the remainder.
    CombatForce mixed;
    mixed.troops = {200, 2000, 4000, 0};
    mixed.guns = {100, 3000, 100, 100 * MILITARY_Q16 / 2};
    const auto full = mil::deploy_force(mixed, 100);
    ST_CHECK(full.heads == 100 && full.attack == 700 + 900 && full.defence == 1400 + 30, "guns take three tenths of the line");
    ST_CHECK(mil::siege_ignore_q16(full) == MILITARY_Q16 / 2, "a full battery works at its rated value");
    const auto shallow = mil::deploy_force(mixed, 1000);
    ST_CHECK(shallow.heads == 300 && shallow.attack == 5000, "a wide front uses everyone");
    CombatForce battery;
    battery.guns = mixed.guns;
    ST_CHECK(mil::deploy_force(battery, 100).heads == 30 && mil::deploy_force(battery, 3).heads == 0,
        "unsupported guns cannot fill a front");
    CombatForce one;
    one.troops = {1, 1000, 1000, 0};
    ST_CHECK(mil::split_force(one, 1, 3).troops.attack == 333, "splitting one soldier keeps his fraction");

    // Depth adds staying power, never daily strength.
    const auto fight = [&](int64_t attackers, int64_t defenders, int32_t width, int64_t &gain, int64_t &tired,
                           int64_t &lost, std::string &why) {
        gain = tired = lost = 0;
        for (uint64_t seed = 1; seed <= 64; ++seed) {
            AreaDefence f;
            if (!f.init(t, seed)) { why = f.sim.error; return false; }
            f.sim.core._catalog.frontage.fill(width);
            f.army(1, f.target, 0, defenders);
            const int a = f.attack(0, 0, attackers);
            f.run();
            gain += f.progress(0) - 32768;
            tired += f.sim.core.army_max_organization_q16(a) - f.sim.core._armies.organization_q16[a];
            lost += f.sim.core._engagements[0].casualties_attacker;
        }
        return true;
    };
    std::string why;
    int64_t gain[3], tired[3], lost[3], odds[3], unused[2];
    const int64_t depth[3] = {1000, 2000, 4000};
    for (int i = 0; i < 3; ++i) ST_CHECK(fight(depth[i], 1000, 1000, gain[i], tired[i], lost[i], why), "width fixture " + why);
    ST_CHECK(gain[0] == gain[1] && gain[1] == gain[2] && lost[0] == lost[2], "crowding a front adds no strength");
    ST_CHECK(std::llabs(tired[0] - 2 * tired[1]) <= 128 && std::llabs(tired[1] - 2 * tired[2]) <= 128,
        "reserves share the strain: " + std::to_string(tired[0]) + "/" + std::to_string(tired[1]) + "/" + std::to_string(tired[2]));
    // National doctrine widens the front for its own attacks.
    int64_t narrow = 0, wide = 0;
    for (uint64_t seed = 1; seed <= 64; ++seed) for (bool doctrine : {false, true}) {
        AreaDefence f;
        ST_CHECK(f.init(t, seed), "doctrine fixture");
        f.sim.core._catalog.frontage.fill(1000);
        f.sim.dg.stat_count = MSTAT_COUNT;
        f.sim.dg.country_stat_q16.assign(f.sim.dg.country_capacity * MSTAT_COUNT, 0);
        if (doctrine) f.sim.dg.country_stat_q16[MSTAT_FRONTAGE] = 3 * MILITARY_Q16 / 2;
        f.army(1, f.target, 0, 1000);
        f.attack(0, 0, 2000);
        f.run();
        (doctrine ? wide : narrow) += f.progress(0) - 32768;
    }
    ST_CHECK(wide > narrow, "a wider front brings more of the column to bear");
    const int64_t against[3] = {1000, 1500, 2000};
    for (int i = 0; i < 3; ++i) ST_CHECK(fight(against[i], 1000, 100000, odds[i], unused[0], unused[1], why), "odds fixture " + why);
    const auto text = " 1:1=" + std::to_string(odds[0]) + " 1.5:1=" + std::to_string(odds[1]) + " 2:1=" + std::to_string(odds[2]);
    report += "Combat odds:" + text + "\n";
    ST_CHECK(odds[1] > odds[0] && odds[2] > odds[1] + (odds[1] - odds[0]) / 2, "better odds are visibly better" + text);
    return true;
}

// Equal budgets on open ground, in the mountains and against a walled city.
// Shipped era-5 units (line infantry, dragoons, field artillery) at the
// default market price of their equipment, per hundred soldiers.
bool test_combat_roles(const MilitaryTerrainInput &t, std::string &report) {
    // 0 foot, 1 horse, 2 guns: attack, defence, siege, relative cost.
    constexpr int64_t cost[3] = {552, 618, 988};
    const auto run = [&](const std::array<int, 3> &mix, bool attacking, int ground, int64_t &gain, std::string &why) {
        gain = 0;
        int64_t price = 0;
        for (int i = 0; i < 3; ++i) price += mix[i] * cost[i];
        for (uint64_t seed = 1; seed <= 128; ++seed) {
            AreaDefence f;
            if (!f.init(t, seed)) { why = f.sim.error; return false; }
            auto &core = f.sim.core;
            auto &units = core._catalog.units;
            core._catalog.frontage.fill(300);
            for (auto &unit : units) unit.slot_count = 0;
            units[0].is_default_militia = 0; core._catalog.militia_unit = -1;
            units[0].attack_q16 = 8 * MILITARY_Q16; units[0].defense_q16 = 13 * MILITARY_Q16 / 2;
            units[1].unit_class = MILITARY_CLASS_MOBILE;
            units[1].attack_q16 = 17 * MILITARY_Q16 / 2; units[1].defense_q16 = 5 * MILITARY_Q16;
            units[2].attack_q16 = 17 * MILITARY_Q16 / 2; units[2].defense_q16 = 2 * MILITARY_Q16;
            units[2].fortification_ignore_q16 = MILITARY_Q16 / 2;
            if (ground == 1) core._terrain.landform[f.target] = 7;
            if (ground == 2) core._terrain.settlement_tier[f.target] = 4;
            const auto field = [&](bool attack, int unit, int64_t heads) {
                if (!heads) return;
                if (attack) f.attack(0, unit, heads); else f.army(1, f.target, unit, heads);
            };
            for (int unit = 0; unit < 3; ++unit) field(attacking, unit, 300 * cost[0] * mix[unit] / price);
            field(!attacking, 0, 300);
            f.run();
            gain += (attacking ? 1 : -1) * (f.progress(0) - 32768);
        }
        return true;
    };
    const std::array<int, 3> mixes[3] = {{10, 0, 0}, {4, 6, 0}, {7, 0, 3}};
    static const char *names[3] = {"foot", "horse", "guns"}, *grounds[3] = {"plain", "mountain", "city"};
    int best_attack[3], best_defence[3];
    std::string table;
    for (int ground = 0; ground < 3; ++ground) for (bool attacking : {true, false}) {
        int64_t score[3];
        std::string why;
        for (int i = 0; i < 3; ++i) ST_CHECK(run(mixes[i], attacking, ground, score[i], why), "roles fixture " + why);
        const int best = int(std::max_element(score, score + 3) - score);
        (attacking ? best_attack : best_defence)[ground] = best;
        table += std::string(" ") + grounds[ground] + (attacking ? " attack" : " defence") + "[" + names[best] + "]=" +
            std::to_string(score[0]) + "/" + std::to_string(score[1]) + "/" + std::to_string(score[2]);
    }
    report += "Combat roles:" + table + "\n";
    ST_CHECK(best_attack[2] == 2, "guns open a walled city" + table);
    ST_CHECK(best_defence[0] == 0 && best_defence[1] == 0, "foot soldiers hold a line best" + table);
    ST_CHECK(best_attack[0] != best_attack[2] || best_attack[1] != best_attack[2], "no single attacking mix wins everywhere" + table);
    return true;
}

bool test_breakthrough(const MilitaryTerrainInput &t, std::string &report) {
    // Take a cell with half the column mounted, then push on from it.
    AreaDefence f;
    ST_CHECK(f.init(t, 7), "breakthrough fixture");
    auto &core = f.sim.core;
    auto riders = make_catalog();
    riders.units[1].unit_class = MILITARY_CLASS_MOBILE;
    riders.units[1].slot_count = 0;
    ST_CHECK(core.configure(riders, 7, f.sim.error) && core.set_terrain(t, f.sim.error), "mounted catalog " + f.sim.error);
    for (int slot : {0, 1}) core.ensure_country_slot(handle_for(slot));
    core._last_day = 3;
    const int lead = f.attack(0, 0, 50);
    f.attack(0, 1, 50);
    core.capture_cell(0, f.sim.dg, f.out);
    ST_CHECK(core._breakthroughs.size() == 1 && core._breakthroughs[0].cell == f.target &&
        core._breakthroughs[0].bonus_q16 == MilitaryBreakthrough::MAX_Q16 / 2 && core._breakthroughs[0].until_day == 8,
        "half a mounted column earns half the opening");
    const auto bytes = core.encode();
    MilitaryCore cold;
    std::string why;
    ST_CHECK(cold.configure(riders, 7, why) && cold.set_terrain(t, why) &&
        cold.restore(bytes.data(), bytes.size(), why) && cold.encode() == bytes && cold.state_hash() == core.state_hash(),
        "an unspent opening survives a load: " + why);
    const auto refuses = [&](auto change) {
        auto bad = core;
        change(bad._breakthroughs);
        const auto wire = bad.encode();
        return !cold.restore(wire.data(), wire.size(), why) && why == "pkmi_bad_breakthrough" && cold.encode() == bytes;
    };
    ST_CHECK(refuses([](auto &rows) { rows[0].bonus_q16 = MilitaryBreakthrough::MAX_Q16 + 1; }) &&
        refuses([](auto &rows) { rows[0].until_day += 1; }) && refuses([](auto &rows) { rows[0].until_day = 1; }) &&
        refuses([](auto &rows) { rows[0].cell = 1 << 30; }) && refuses([](auto &rows) { rows[0].country = 0; }) &&
        refuses([](auto &rows) { rows.push_back(rows[0]); }), "forged openings are refused");
    int next[2] = {-1, -1};
    for (int dir = 0, n = 0; dir < 6 && n < 2; ++dir) {
        const int cell = core._terrain.neighbors[f.target * 6 + dir];
        if (cell != f.from[0]) { f.sim.dg.cell_owner_slot[cell] = 1; next[n++] = cell; }
    }
    auto stale = core;
    core.open_engagement(f.target, next[0], lead, 1);
    ST_CHECK(core._engagements.back().progress_q16 == 32768 + MilitaryBreakthrough::MAX_Q16 / 2 && core._breakthroughs.empty(),
        "the next attack starts ahead");
    core.open_engagement(f.target, next[1], lead, 1);
    ST_CHECK(core._engagements.back().progress_q16 == 32768, "the opening is spent once");
    f.sim.dg.day = stale._last_day = 8;
    std::vector<MilitaryIntent> ignored;
    stale.run_engagements(f.sim.dg, ignored);
    stale.open_engagement(f.target, next[0], lead, 1);
    ST_CHECK(stale._breakthroughs.empty() && stale._engagements.back().progress_q16 == 32768, "the opening closes after five days");
    AreaDefence foot;
    ST_CHECK(foot.init(t, 7), "foot capture fixture");
    foot.attack(0, 0, 100);
    foot.sim.core.capture_cell(0, foot.sim.dg, foot.out);
    ST_CHECK(foot.sim.core._breakthroughs.empty(), "foot soldiers open nothing");
    return true;
}
