// Same observer and approaches, different march speeds and headcounts. Check
// every result against an independent one-corps, one-front publication.
bool test_deployment_density(const MilitaryTerrainInput &terrain, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(terrain, 910), "multi-line deployment fixture");
    auto &book = sim.core;
    book._last_digest = sim.dg;
    auto &owners = book._last_digest.cell_owner_slot;
    owners.assign(terrain.cell_count, 0);
    MilitaryWar war;
    war.id = 1; war.active = 1; war.attacker_slot = 0; war.defender_slot = 1;
    war.attacker_handle = handle_for(0); war.defender_handle = handle_for(1);
    book._wars.push_back(war);
    book._policies[0].per_soldier_cost = 17;
    for (int i = 0; i < 4; ++i) {
        MilitaryFront line;
        line.id = book._next_front_id++; line.last_contact = book.last_day(); line.war = war.id;
        auto edge = uint32_t(cell_at(13, 3 + 5 * i) * 6);
        line.edges.push_back(edge);
        owners[terrain.neighbors[edge]] = 1;
        book._fronts.push_back(line);
    }
    for (int i = 0; i < 64; ++i) {
        int unit = make_exploration_army(book, 0, cell_at(4, 3 + i % 8), 10 + i);
        if (unit < 0) { report += "FAIL deployment fixture army allocation\n"; return false; }
        book._armies.cached_speed_q16[unit] = MILITARY_Q16 * (1 + i / 8);
        MilitaryCorps group;
        group.id = book._next_corps_id++; group.country = war.attacker_handle;
        group.quotas = {0, 10 + i}; group.armies = {book.army_handle(unit)};
        book._corps.push_back(group);
    }
    const auto before = book.encode();
    book.prepare_deployment_quotes(0);
    int ready = 0, exact = 0;
    auto single = book;
    for (const auto &group : book._corps) {
        for (const auto &quote : group.deployments) {
            if (quote.days < 0) continue;
            ++ready;
            single._corps = {group};
            const auto index = quote.front - book._fronts.front().id;
            if (index >= book._fronts.size()) return false;
            single._fronts = {book._fronts[index]};
            single.prepare_deployment_quotes(0);
            if (single._corps.front().deployments.size() != 1) return false;
            const auto &one = single._corps.front().deployments.front();
            if (one.days == quote.days && one.daily_cost == quote.daily_cost && one.daily_rations == quote.daily_rations) ++exact;
        }
    }
    report += "deployment density: ready=" + std::to_string(ready) + "/256 exact=" + std::to_string(exact) + "\n";
    ST_CHECK(ready == 256 && exact == ready, "eight origins cover all four lines without sharing speed, costs or rations");
    ST_CHECK(book._corps[0].deployments[0].days > book._corps[56].deployments[0].days && book.encode() == before,
        "co-located slow and fast formations keep separate arrival dates without changing PKMI");
    // New publication, same IDs. Every origin is unique, so only 32 of
    // these pairs can be searched. Later lines must not be starved by #1.
    for (int i = 0; i < 64; ++i) {
        int32_t army = -1;
        if (!book.resolve_army(book._corps[i].armies[0], army)) return false;
        book._armies.cell[army] = cell_at(2 + i / 8, 3 + i % 8);
    }
    book.prepare_deployment_quotes(0);
    int served[4] = {};
    int waiting = 0;
    for (const auto &group : book._corps) for (const auto &q : group.deployments) {
        if (q.days >= 0) ++served[q.front - book._fronts.front().id];
        else if (std::string(q.status) == "planning" && q.daily_cost == -1 && q.daily_rations == -1) ++waiting;
    }
    ST_CHECK(waiting == 224 && std::all_of(std::begin(served), std::end(served), [](int n) { return n == 8; }),
        "four lines share the unchanged 32-search cap; no stale totals for unpriced groups");
    bool seen[64][4] = {};
    for (int day = 0; day < 8; ++day) {
        book._last_digest.day = book._last_day = day;
        for (auto &line : book._fronts) line.last_contact = day;
        book.prepare_deployment_quotes(0);
        for (int i = 0; i < 64; ++i) for (const auto &q : book._corps[i].deployments)
            if (q.days >= 0) seen[i][q.front - book._fronts.front().id] = true;
    }
    int covered = 0;
    for (auto &row : seen) for (bool value : row) covered += value;
    ST_CHECK(covered == 256, "oversubscribed origins all receive a turn across eight committed days");
    // Synthetic fan-out exercises the scan cap, not map segmentation.
    book._corps.resize(1);
    auto prototype = book._fronts.front();
    book._fronts.assign(520, prototype);
    book._last_digest.day = book._last_day = 519;
    for (size_t i = 0; i < book._fronts.size(); ++i) {
        book._fronts[i].id = i + 1;
        book._fronts[i].last_contact = book._last_day;
    }
    book.prepare_deployment_quotes(0);
    const auto &limited = book._corps.front().deployments;
    ST_CHECK(limited.size() == 512 && limited.front().front == 520 && limited.front().days >= 0,
        "candidate window rotates before truncation and never grows past 512");
    return true;
}
