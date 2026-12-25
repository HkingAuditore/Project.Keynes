// Re-equipping never disarms a body: old pieces serve until new ones arrive,
// and only what is actually carried eats supplies.
bool test_gear_changeover(const MilitaryTerrainInput &t, std::string &report) {
    MilitaryCatalog catalog = make_catalog();
    MilitaryEquipCategory guns = catalog.categories[0];
    guns.id = "guns";
    guns.good_ids = {0};
    catalog.categories.push_back(guns);
    catalog.supply_goods[MILITARY_SUPPLY_AMMUNITION] = {0};
    catalog.supply_yield_q16[MILITARY_SUPPLY_AMMUNITION] = {MILITARY_Q16};
    MilitaryGear old_piece, new_piece;
    old_piece.id = "old";
    old_piece.category = 0;
    old_piece.per_100 = 100 * MILITARY_GOODS_SCALE;
    old_piece.attack_q16 = old_piece.defense_q16 = MILITARY_Q16 * 2;
    old_piece.supply_per_100[MILITARY_SUPPLY_AMMUNITION] = 100;
    new_piece = old_piece;
    new_piece.id = "new";
    new_piece.category = 1;
    new_piece.attack_q16 = new_piece.defense_q16 = MILITARY_Q16 * 4;
    new_piece.supply_per_100[MILITARY_SUPPLY_AMMUNITION] = 1000;
    catalog.gear = {new_piece, old_piece};
    Sim sim;
    ST_CHECK(sim.init(t, 7, std::move(catalog)), "gear changeover: configure");
    MilitaryCore &core = sim.core;
    core._last_digest = sim.dg;
    const int32_t cell = sim.dg.country_capital_cell[0];
    const int32_t army = core.create_army(0, cell);
    const int32_t lot = core.lot_find_or_create((uint8_t)MILITARY_LOT_ARMY, army, 0, 1, 256, MILITARY_Q16, 0);
    ST_CHECK(army >= 0 && lot >= 0, "gear changeover: one body");
    core._lots.count[(size_t)lot] = 100;
    MilitaryCorps group;
    group.id = 1;
    group.country = handle_for(0);
    group.armies = {core.army_handle(army)};
    group.mix = {0, 10000}; // ordered: all new
    core._corps.push_back(group);
    const auto held = [&](int32_t good, uint8_t kind, int32_t holder) { return core.stock_get(kind, holder, 0, good); };
    const int64_t full = 100 * MILITARY_GOODS_SCALE;
    core.stock_add(MILITARY_LOT_ARMY, army, 0, 1, full); // still carrying the old pieces
    core.run_corps_gear(sim.dg);
    ST_CHECK(held(1, MILITARY_LOT_ARMY, army) == full && core.gear_effect(army).foot_attack_q16 == 2 * MILITARY_Q16,
             "gear changeover: nothing new yet, the old pieces still fight");
    std::array<int64_t, MILITARY_MAX_SUPPLY_CLASSES> used{}, planned{};
    core.add_gear_supply(army, 100, used, false);
    core.add_gear_supply(army, 100, planned, true);
    ST_CHECK(used[MILITARY_SUPPLY_AMMUNITION] == 100 && planned[MILITARY_SUPPLY_AMMUNITION] == 1100,
             "gear changeover: eats for what is carried, stocks for what is ordered");
    core.stock_add(MILITARY_LOT_GARRISON, cell, 0, 0, full / 4);
    core.run_corps_gear(sim.dg);
    ST_CHECK(held(0, MILITARY_LOT_ARMY, army) == full / 4 && held(1, MILITARY_LOT_ARMY, army) == full * 3 / 4 &&
                 held(1, MILITARY_LOT_GARRISON, cell) == full / 4,
             "gear changeover: only the replaced quarter goes home");
    ST_CHECK(core.gear_effect(army).foot_attack_q16 == MILITARY_Q16 * 5 / 2, "gear changeover: strength is the blend");
    core.stock_add(MILITARY_LOT_GARRISON, cell, 0, 0, full);
    core.run_corps_gear(sim.dg);
    ST_CHECK(held(1, MILITARY_LOT_ARMY, army) == 0 && held(0, MILITARY_LOT_ARMY, army) == full &&
                 core.gear_effect(army).foot_attack_q16 == 4 * MILITARY_Q16,
             "gear changeover: finished once the new pieces are all in");
    core._corps.back().mix.clear();
    core.run_corps_gear(sim.dg);
    ST_CHECK(held(0, MILITARY_LOT_ARMY, army) == 0, "gear changeover: a slot ordered empty returns everything");
    return true;
}
