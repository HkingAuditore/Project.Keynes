// Two countries must not compete for a single evaluation allowance. A
// superseded area also cannot retake the army after the next five-day tick.
bool test_area_orders(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 20261213), "area schedule fixture");
    auto &core = sim.core;
    auto &a = core._armies;
    core._last_digest = sim.dg;
    auto add = [&](int owner, int x) {
        const auto army = core.create_army(owner, cell_at(x, 6));
        const auto lot = core.lot_find_or_create(MILITARY_LOT_ARMY, army, owner, 0, 256);
        core._lots.count[lot] = 10;
        core.refresh_army_cache(army);
        MilitaryCommand order;
        order.op = MCMD_ARMY_AREA_CONTROL;
        order.country = handle_for(owner);
        order.army = core.army_handle(army);
        order.cells = {cell_at(x - 3, 6), cell_at(x - 1, 6)};
        core.apply_command(order, 1);
        return army;
    };
    const int first = add(0, 8);
    for (int i = 0; i < MILITARY_AREA_EVALS_PER_COUNTRY_DAY; ++i) add(0, 8);
    const int second = add(1, 25);
    sim.dg.day = 1;
    core.run_area_missions(sim.dg);
    ST_CHECK(core._report.area_evals == MILITARY_AREA_EVALS_PER_COUNTRY_DAY + 1 &&
             core._areas[a.area_id[second]].last_eval_day == 1,
             "area: a saturated country does not starve another country's first order");
    ST_CHECK(a.target_cell[first] == cell_at(7, 6) && a.path_len[first] == 1 &&
             a.mission[first] == MILITARY_MISSION_AREA_CONTROL,
             "area: nearest friendly destination has an executable route and retains standing order");
    sim.dg.day = 2;
    core.run_area_missions(sim.dg);
    ST_CHECK(core._areas[MILITARY_AREA_EVALS_PER_COUNTRY_DAY].last_eval_day == 2,
             "area: oldest deferred order is serviced first");
    {
        auto legacy = core;
        MilitaryCommand stance;
        stance.country = handle_for(0); stance.army = core.army_handle(first);
        stance.op = MCMD_ARMY_STANCE; stance.count = MILITARY_STANCE_ADVANCE;
        stance.effective_day = 2;
        ST_CHECK(legacy.validate_command(stance, sim.error), "standalone compatibility stance accepted");
        legacy.apply_command(stance, 2);
        auto next = sim.dg; next.day = 9;
        legacy.run_area_missions(next);
        const auto &army = legacy._armies;
        ST_CHECK(army.area_id[first] < 0 && army.target_cell[first] < 0 && !army.path_len[first] &&
            army.stance[first] == MILITARY_STANCE_ADVANCE, "superseded area cannot overwrite a newer explicit stance");
    }
    MilitaryCommand move;
    move.op = MCMD_ARMY_MOVE;
    move.country = handle_for(1);
    move.army = core.army_handle(second);
    move.cell = cell_at(26, 6);
    core.apply_command(move, 2);
    sim.dg.day = 8;
    core.run_area_missions(sim.dg);
    ST_CHECK(a.area_id[second] == -1 && a.target_cell[second] == move.cell &&
             a.mission[second] == MILITARY_MISSION_MOVE,
             "area: a later accepted move retires the former standing order");
    return true;
}
