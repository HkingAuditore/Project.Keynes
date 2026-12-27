// Narrow front and actual headcounts from the Anjiang'an report. Keep unit
// qualities identical to isolate the gain from reserves alone.
bool test_front_density(const MilitaryTerrainInput &t, std::string &report) {
    {
        Sim current, previous, foreign;
        auto profile = make_catalog();
        profile.frontage = MilitaryCatalog{}.frontage;
        ST_CHECK(current.init(t,42,profile),"current balance profile");
        auto catalog = current.core.catalog();
        catalog.frontage = {10,20,40,80,150,300,600,900,1200,1500,1800};
        for (auto row : {std::array<int,3>{6,333,230}, {7,461,154}, {15,410,128}}) {
            catalog.landform_def_q8[row[0]] = int16_t(row[1]);
            catalog.landform_width_q8[row[0]] = int16_t(row[2]);
        }
        ST_CHECK(previous.init(t,42,catalog),"previous battle widths");
        const auto old = previous.core.encode();
        const auto stable = current.core.encode();
        ST_CHECK(!current.core.restore(old.data(),old.size(),current.error) &&
            current.error == "pkmi_catalog_mismatch" && current.core.encode() == stable,
            "refuse mismatched battle profile without replacing the world");
        auto previous_version = stable;
        previous_version[4] = uint8_t(PKMI_VERSION - 1);
        ST_CHECK(!current.core.restore(previous_version.data(),previous_version.size(),current.error) &&
            current.error == "pkmi_version_mismatch_expected_" + std::to_string(PKMI_VERSION) && current.core.encode() == stable,
            "PKMI 15 rejected before installation");
        catalog.frontage[0]++;
        ST_CHECK(foreign.init(t,42,catalog),"unrecognized balance profile");
        const auto bad = foreign.core.encode();
        ST_CHECK(!current.core.restore(bad.data(),bad.size(),current.error) &&
            current.error == "pkmi_catalog_mismatch" && current.core.encode() == stable,
            "reject unknown catalog atomically");
    }
    AreaDefence f;
    ST_CHECK(f.init(t, 42), "density fixture");
    auto &core = f.sim.core;
    auto &d = f.sim.dg;
    core._catalog.frontage.fill(64);
    std::fill(d.cell_owner_slot.begin(), d.cell_owner_slot.end(), -1);
    d.cell_owner_slot[f.from[0]] = 0;
    d.cell_owner_slot[f.target] = 1;
    f.army(0, f.from[0], 0, 422);
    f.army(1, f.target, 0, 86);
    MilitaryWar war;
    war.id = 1; war.active = 1; war.start_day = -100; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    core._wars.push_back(war);
    core._last_digest = d;
    core._front_recompute = 1;
    core.sync_fronts(d, true);
    ST_CHECK(core._fronts.size() == 1, "one contact for the reserve test");
    auto &line = core._fronts.front();
    line.orders[0] = line.orders[1] = 1;
    core.run_front_skirmishes(d, f.out);
    ST_CHECK(line.daily_push_delta_q16 > 900 && line.daily_push_delta_q16 < 1250,
        "422 vs 86 at width 64, daily Q16 delta=" + std::to_string(line.daily_push_delta_q16));
    ST_CHECK(mil::front_eighths(422,64) == 1190 && mil::front_eighths(86,64) == 600 &&
        mil::front_eighths(1000,100) == 2000 && mil::front_eighths(99,0) == 0,
        "fractional reserves and strategic cap");
    for (int n = 1; n <= 801; ++n) {
        const int expected = n <= 100 ? 8 : n <= 200 ? 4 : n <= 400 ? 2 : n <= 800 ? 1 : 0;
        if (mil::front_eighths(n,100) - mil::front_eighths(n-1,100) != expected)
            ST_CHECK(false,"nonlinear reserve boundary");
    }
    const auto &measured = core._front_plans[0].sum;
    ST_CHECK(measured.line[0].heads == 64 && measured.line[1].heads == 64 && measured.width == 64,
        "reserves add power without becoming exposed heads");
    const auto view = core.assess_front(line,0,core.military_sight(0));
    ST_CHECK(view.contacts == 1 && view.deployed == 64 && view.reserves + view.deployed == view.own_heads &&
        view.effective_power > view.opposing_power && view.win_bp > 9000 && view.win_bp < 9500,
        "published deployment and chance derived from the same forces");

    // Share one origin between two wars, including the remainder on an odd headcount.
    AreaDefence split;
    ST_CHECK(split.init(t,9),"multi-war fixture");
    auto &sc = split.sim.core;
    auto &sd = split.sim.dg;
    std::fill(sd.cell_population.begin(),sd.cell_population.end(),0);
    sd.cell_owner_slot[split.target] = 0;
    sc._catalog.frontage.fill(65);
    split.army(0,split.target,0,423);
    for (int enemy : {1,2}) {
        auto w = war;
        w.id = w.defender_slot = enemy;
        w.defender_handle = handle_for(enemy);
        sc._wars.push_back(w);
        auto &l = sc._fronts.emplace_back();
        l.id = l.war = enemy; l.last_contact = sd.day;
        for (int k = (enemy-1)*3; k < enemy*3; ++k) {
            sd.cell_owner_slot[split.from[k]] = enemy;
            l.edges.push_back(split.target*6+k);
        }
    }
    rebuild_front_topology(sc._fronts,t);
    sc.run_front_skirmishes(sd,split.out);
    const auto &one = sc._front_plans[0].sum, &two = sc._front_plans[1].sum;
    ST_CHECK(one.width+two.width == 65 && one.total[0].heads()+two.total[0].heads() == 423 &&
        one.line[0].heads+two.line[0].heads == 65,"six directions and two wars share one capacity and army");

    const auto shared = sc._cell_head[split.target];
    sc._armies.stance[shared] = MILITARY_STANCE_ASSAULT;
    sc._fronts[1].orders[0] = 0;
    sc.run_front_skirmishes(sd,split.out);
    ST_CHECK(sc._front_plans[0].sum.pushing[0] && !sc._front_plans[1].sum.pushing[0] &&
        !sc._fronts[1].daily_push_delta_q16,"an assault on the other war cannot override a held front");

    AreaDefence long_line;
    ST_CHECK(long_line.init(t,18),"long-front fixture");
    auto &lc = long_line.sim.core;
    auto &ld = long_line.sim.dg;
    std::fill(ld.cell_population.begin(),ld.cell_population.end(),0);
    lc._catalog.frontage.fill(64);
    lc._wars.push_back(war);
    auto &l = lc._fronts.emplace_back();
    l.id = l.war = 1; l.last_contact = ld.day; l.orders[1] = 0;
    for (int k = 0; k < 10; ++k) {
        const int from = cell_at(8,5+k);
        ld.cell_owner_slot[from] = 0;
        ld.cell_owner_slot[from+1] = 1;
        l.edges.push_back(from*6);
    }
    const int strong = cell_at(8,5), weak = cell_at(8,14);
    long_line.army(0,strong,0,500);
    long_line.army(0,weak,0,1);
    long_line.army(1,weak+1,0,50);
    l.objective[0] = weak+1; l.push_q16 = MILITARY_Q16;
    rebuild_front_topology(lc._fronts,t);
    lc.run_front_skirmishes(ld,long_line.out);
    const auto &long_result = lc._front_plans[0].sum;
    ST_CHECK(long_result.width == 640 && long_result.line[0].heads == 65 && long_result.best_from[0] == weak &&
        long_result.best_margin[0] < 0 && lc.controller_of(weak+1) != 0 && l.push_q16 == MILITARY_Q16,
        "ten contact widths cannot teleport a distant army into an ordered defeat");
    MilitaryFrontClash test;
    lc.measure_front(test,l,war,ld,l.orders,nullptr,0);
    ST_CHECK(test.sum.contested[0] == 1 && test.sum.contested[1] == 50 &&
        test.sum.battle_cell == weak+1, "unopposed troops cannot suffer distant battle losses");
    l.objective[0] = cell_at(9,9);
    lc.measure_front(test,l,war,ld,l.orders,nullptr,0);
    ST_CHECK(test.sum.best_target[0] == -1,"no alternate capture when the explicit objective is unstaffed");
    l.objective[0] = -1;
    lc._terrain.landform[strong+1] = 6;
    ld.cell_population[strong+1] = 100000000;
    lc.measure_front(test,l,war,ld,l.orders,nullptr,0);
    ST_CHECK(test.sum.width < 640 && test.sum.width > 576 && test.sum.local_def[1] <= 64*int64_t(MILITARY_Q16),
        "one hill only constrains one contact and its local resistance is bounded");
    lc._terrain.is_water[strong+1] = 1;
    lc.measure_front(test,l,war,ld,l.orders,nullptr,0);
    ST_CHECK(test.sum.width == 576 && test.sum.best_from[0] == weak,"water cannot serve as a breakthrough");
    return true;
}
