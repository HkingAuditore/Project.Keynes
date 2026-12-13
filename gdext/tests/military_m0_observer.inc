// Read-only M0 observer. In the bdc208c19 source archive insert this include
// as the first line of write_trace(const pk::Sim &sim); compare stdout with
// the uninstrumented 150-day reference. The CSV goes to stderr only.
{
    const auto &core = sim.core;
    const auto &army = core.armies();
    int64_t field[3] = {}, groups[3] = {}, moving = 0;
    for (size_t i = 0; i < army.active.size(); ++i) if (army.active[i]) {
        const int slot = army.owner_slot[i];
        ++groups[slot]; field[slot] += army.cached_headcount[i];
        moving += army.path_cursor[i] < army.path_len[i];
    }
    int64_t wars = 0, engaged = 0, orders = 0, quantity = 0, ceiling = 0;
    for (const auto &w : core.wars()) wars += w.active != 0;
    for (const auto &e : core.engagements()) engaged += e.active != 0;
    for (const auto &i : sim.last) if (i.kind == pk::MILITARY_INTENT_PROCURE_GOOD) {
        ++orders; quantity += i.count; ceiling += i.amount;
    }
    if (sim.day == 1) std::cerr << "day,roster0,roster1,roster2,armies0,armies1,armies2,field0,field1,field2,paths,wars,edges,engaged,battles,orders,requested,ceiling,inventory_delta,hash\n";
    std::cerr << sim.day - 1;
    for (int slot = 0; slot < 3; ++slot) std::cerr << ',' << core.country_soldiers(slot);
    for (auto n : groups) std::cerr << ',' << n;
    for (auto n : field) std::cerr << ',' << n;
    std::cerr << ',' << moving << ',' << wars << ',' << core.front_edges().size() << ',' << engaged
        << ',' << core.report().battles_fought << ',' << orders << ',' << quantity << ',' << ceiling
        << ',' << core.report().reconcile_delta << ',' << core.state_hash() << '\n';
}
