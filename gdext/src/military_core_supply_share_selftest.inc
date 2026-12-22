// Scarce supplies are shared between formations by need. The order in which
// formations were raised must not decide which of them eats.
bool test_supply_shares(const MilitaryTerrainInput &t, std::string &report) {
    struct Result { int64_t big = 0, small = 0, spent = 0; };
    const int32_t market = cell_at(13, 10);
    // Two formations beside one homeland market. `big_first` only swaps the
    // order in which they were created.
    const auto run = [&](bool big_first, int64_t sellable, int64_t cash, int64_t big_held,
                         Result &out, std::string &error) {
        Sim sim;
        if (!sim.init(t, 61001)) { error = sim.error; return false; }
        auto &core = sim.core;
        auto &view = sim.dg;
        view.market_cell = {market};
        view.market_good = {0};
        view.market_sellable = {sellable};
        view.market_price = {1000};
        view.cell_has_merchant.assign(view.cell_owner_slot.size(), 0);
        view.cell_has_merchant[market] = 1;
        view.country_cash[0] = cash;
        core.ensure_country_slot(handle_for(0));
        int32_t big = -1, small = -1;
        for (bool first : {true, false}) {
            const bool now_big = first == big_first;
            (now_big ? big : small) = make_exploration_army(core, 0, market, now_big ? 300 : 100);
        }
        if (big < 0 || small < 0) { error = "army fixture"; return false; }
        if (big_held) core.stock_add(MILITARY_LOT_ARMY, big, 0, 0, big_held);
        std::vector<MilitaryIntent> intents;
        core.run_procurement(view, intents);
        std::map<std::pair<int32_t, int32_t>, int> rows;
        for (const auto &order : core.purchase_orders()) {
            if (order.dest_kind != MILITARY_LOT_ARMY || order.stock_good != 0) continue;
            if (++rows[{order.dest, order.intent.cell}] > 1) { error = "one market billed twice"; return false; }
            (order.dest == big ? out.big : out.small) += order.intent.count;
            out.spent += order.intent.amount;
        }
        return true;
    };
    std::string error;
    constexpr int64_t RICH = 1LL << 40;
    Result plenty;
    ST_CHECK(run(true, RICH, RICH, 0, plenty, error), "supply shares: plenty " + error);
    ST_CHECK(plenty.small > 0 && plenty.big == plenty.small * 3, "full reserve follows headcount: " +
        std::to_string(plenty.big) + "/" + std::to_string(plenty.small));
    const int64_t days = make_catalog().reserve_days[1];
    const int64_t day_small = plenty.small / days, day_all = day_small * 4;
    for (bool big_first : {true, false}) {
        // Half a day of food for both: same share of a day, nobody goes first.
        Result r;
        ST_CHECK(run(big_first, day_all, RICH, 0, r, error), "supply shares: hunger " + error);
        ST_CHECK(r.big + r.small == day_all / 2 && std::abs(r.big - r.small * 3) <= 4,
            "half a day of food is split by mouths: " + std::to_string(r.big) + "/" + std::to_string(r.small));
        // The big formation still carries today's food. The hungry one is fed
        // for today first, then the rest follows the remaining gaps.
        r = {};
        ST_CHECK(run(big_first, day_small * 2, RICH, day_small * 3, r, error), "supply shares: carried " + error);
        ST_CHECK(r.small == day_small && !r.big, "today's empty stomachs come before reserves: " +
            std::to_string(r.big) + "/" + std::to_string(r.small));
        // Money short, goods plentiful: 1000 per 1000 units, so cash == goods.
        r = {};
        ST_CHECK(run(big_first, RICH, day_all / 2, 0, r, error), "supply shares: cash " + error);
        ST_CHECK(r.spent <= day_all / 2 && r.spent >= day_all / 2 - 4 && std::abs(r.big - r.small * 3) <= 4,
            "short funds are split by need: " + std::to_string(r.big) + "/" + std::to_string(r.small));
    }
    return true;
}
