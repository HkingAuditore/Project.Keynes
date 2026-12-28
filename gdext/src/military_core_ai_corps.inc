// Private part of military_core_ai.cpp: how an AI country organises, posts and
// commands its corps. Everything goes through dated commands a player could
// give, and every judgement uses the outlook a player would read.

constexpr int64_t kAiWarPeriodDays = 7;

int64_t next_war_day(int64_t after_day, int32_t slot) {
    const int64_t d = std::max<int64_t>(0, after_day + 1);
    return d + (kAiWarPeriodDays - (d + slot) % kAiWarPeriodDays) % kAiWarPeriodDays;
}

int64_t barracks_posts(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t slot) {
    int64_t posts = 0;
    for (const MilitaryCellState &st : core._cell_states)
        if (owner_at(digest, st.cell) == slot) posts += core.posts_for_cell(st.cell, slot);
    return posts;
}

// What 100 heads carrying a piece cost at the cheapest home market, or -1.
int64_t gear_price(const MilitaryCore &core, const AiScratch &s, const MilitaryGear &gear, int32_t slot) {
    const int64_t unit_price = s.category_price[size_t(slot) * core._catalog.categories.size() + gear.category][1];
    return unit_price > 0 ? MILITARY_MONEY_SCALE + mul_div(gear.per_100, unit_price, MILITARY_GOODS_SCALE) : -1;
}

// A corps takes the one best service type unlocked; equipment is the best value
// for money on each rack. Shares are percent of heads for troops and basis
// points of the body for gear, indexed like the establishment wire.
std::vector<int32_t> decide_composition(const MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s,
                                        int32_t slot, uint64_t handle) {
    const auto &units = core._catalog.units;
    const auto &gear = core._catalog.gear;
    std::vector<int32_t> share(units.size() + gear.size(), 0);
    const int32_t militia = core._catalog.militia_unit;
    int32_t regular = -1, conscript = -1;
    for (int32_t u = 0; u < (int32_t)units.size(); ++u) {
        const MilitaryUnitType &t = units[(size_t)u];
        if (u == militia || !unlocked(digest, slot, t.unlock_bit)) continue;
        int32_t &pick = t.mobilized ? conscript : regular;
        if (pick < 0 || t.proficiency_q16[2] > units[(size_t)pick].proficiency_q16[2]) pick = u;
    }
    const int32_t service = regular >= 0 ? regular : conscript >= 0 ? conscript : militia;
    if (service >= 0) share[(size_t)service] = 100;

    enum { PERSONAL, SIEGE, ARMOUR, HORSE, VEHICLE, RACKS };
    int32_t best[RACKS] = {-1, -1, -1, -1, -1};
    int64_t value[RACKS] = {};
    for (int32_t g = 0; g < (int32_t)gear.size(); ++g) {
        const MilitaryGear &piece = gear[(size_t)g];
        if (!unlocked(digest, slot, piece.unlock_bit)) continue;
        const int64_t price = gear_price(core, s, piece, slot);
        if (price <= 0) continue;
        int64_t attack = piece.attack_q16, defense = piece.defense_q16;
        for (const auto &upgrade : piece.upgrades)
            if (unlocked(digest, slot, upgrade.unlock_bit)) { attack = upgrade.attack_q16; defense = upgrade.defense_q16; }
        int rack = piece.fort_ignore_q16 > 0 ? SIEGE : PERSONAL;
        int64_t gain = attack + defense - 2 * MILITARY_Q16;
        if (piece.slot == MILITARY_GEAR_ARMOUR) { rack = ARMOUR; gain = attack + defense; }
        else if (piece.slot == MILITARY_GEAR_MOBILITY) {
            rack = piece.vehicle ? VEHICLE : HORSE;
            gain = attack + piece.speed_q16 - MILITARY_Q16;
        }
        if (gain <= 0) continue;
        int64_t score = mul_div(gain, (int64_t)1 << 24, price);
        // Stay with what is already issued unless something is clearly better.
        for (const auto &group : core._corps) {
            if (group.country != handle || group.closing) continue;
            bool issued = false;
            for (size_t i = 0; i + 1 < group.mix.size(); i += 2) issued |= group.mix[i] == g;
            if (issued) { score += score / 4; break; }
        }
        if (score > value[rack]) { value[rack] = score; best[rack] = g; }
    }
    const auto issue = [&](int rack, int32_t bp) {
        if (best[rack] >= 0) share[units.size() + (size_t)best[rack]] = bp;
    };
    issue(SIEGE, 1500);
    issue(PERSONAL, best[SIEGE] >= 0 ? 8500 : 10000);
    issue(ARMOUR, 5000);
    issue(best[VEHICLE] >= 0 ? VEHICLE : HORSE, 2000);
    return share;
}

// The establishment is the army the budget, the people and the barracks can
// carry. It exists in peace too: training follows it, so a war does not start
// with militia alone. Returns true when a new corps was ordered.
bool decide_establishment(MilitaryCore &core, const MilitaryWorldDigest &digest, const AiScratch &s, int32_t slot,
                          uint64_t handle, bool at_war_any) {
    const int64_t posts = barracks_posts(core, digest, slot);
    if (posts <= 0) return false; // a village party is mustered separately
    const int64_t people = mul_div(s.owned_pop[(size_t)slot], at_war_any ? kPopCapWarBp : kPopCapPeaceBp, 10000);
    const int64_t army = mul_div(std::min({core._policies[(size_t)slot].effective_target, std::max<int64_t>(people, 3), posts}), 9, 10);
    if (army < 2) return false;
    size_t groups = 0, lines = 0;
    for (const auto &group : core._corps)
        groups += group.country == handle && !group.closing && !group.is_template;
    for (const auto &line : core._fronts) {
        const auto *war = core.find_war_const(line.war);
        lines += war && war->active && line.last_contact == core.last_day() &&
            (war->attacker_handle == handle || war->defender_handle == handle);
    }
    // One corps should fill about one front; every front wants one of its own.
    const int32_t era = clamp32(core.militia_era(slot), 0, 10);
    const int64_t body = std::max<int64_t>(8, core._catalog.frontage[(size_t)era]);
    const size_t wanted = (size_t)clamp64(std::max<int64_t>((army + body - 1) / body, std::min<int64_t>((int64_t)lines, army / 2)),
        1, (int64_t)kMaxCorpsPerCountry);
    const size_t total = std::max(groups, wanted);
    const auto share = decide_composition(core, digest, s, slot, handle);
    const size_t unit_count = core._catalog.units.size();
    MilitaryCommand quota;
    quota.count = 1;
    const int64_t each = std::max<int64_t>(1, army / (int64_t)total);
    for (size_t unit = 0; unit < unit_count; ++unit) {
        const int64_t heads = (each * share[unit] + 50) / 100;
        if (heads <= 0) continue;
        quota.ints.push_back((int32_t)unit);
        quota.ints.push_back((int32_t)std::min<int64_t>(heads, INT32_MAX));
    }
    if (quota.ints.empty()) return false;
    for (size_t key = unit_count; key < share.size(); ++key) {
        if (share[key] <= 0) continue;
        quota.ints.push_back((int32_t)key);
        quota.ints.push_back(share[key]);
    }
    for (const auto &group : core._corps) {
        if (group.country != handle || group.closing || group.is_template) continue;
        // Small swings of the budget are not worth marching people home for.
        const auto current = military_establishment_wire(group, (int32_t)unit_count);
        bool same = current.size() == quota.ints.size();
        for (size_t i = 0; same && i < quota.ints.size(); i += 2)
            same = current[i] == quota.ints[i] && ((size_t)current[i] >= unit_count ? current[i + 1] == quota.ints[i + 1] :
                std::llabs((int64_t)current[i + 1] - quota.ints[i + 1]) * 10 <= std::max<int64_t>(10, current[i + 1]));
        if (same) continue;
        // Swapping a whole body would empty its front, so a war keeps the service it has.
        if (at_war_any && !group.armies.empty() && !group.quotas.empty() && group.quotas[0] != quota.ints[0]) continue;
        MilitaryCommand edit = quota;
        edit.op = MCMD_CORPS_EDIT;
        edit.other = group.id;
        edit.longs.assign(group.name.begin(), group.name.end());
        ai_submit(core, handle, std::move(edit));
    }
    bool created = false;
    for (; groups < wanted; ++groups) {
        MilitaryCommand cmd = quota;
        cmd.op = MCMD_CORPS_CREATE;
        if (!ai_submit(core, handle, std::move(cmd))) break;
        created = true;
    }
    return created;
}

// Post idle corps, set every line's order and, with a corps to spare, open
// another front. Returns true when the lines all look lost.
bool decide_war_corps(MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t slot, uint64_t handle, bool austerity) {
    struct WarLine { const MilitaryFront *front; int side; MilitaryFrontAssessment view; bool covered = false; int32_t home = 0; };
    std::vector<WarLine> lines;
    static thread_local std::vector<uint8_t> sight;
    sight.clear();
    const int32_t capital = (size_t)slot < digest.country_capital_cell.size() ? digest.country_capital_cell[(size_t)slot] : -1;
    for (const auto &line : core._fronts) {
        const auto *war = core.find_war_const(line.war);
        if (line.last_contact != core.last_day() || line.edges.empty() || !war || !war->active ||
            (war->attacker_handle != handle && war->defender_handle != handle)) continue;
        if (sight.empty()) core.fill_military_sight(slot,sight);
        WarLine row{&line, war->attacker_handle == handle ? 0 : 1};
        // Judge every line as an attack: that decides whether to attack.
        row.view = core.assess_front(line, row.side, sight, 1, false);
        row.home = INT32_MAX;
        for (auto key : line.edges) row.home = std::min(row.home, core.cell_distance(capital,
            row.side ? core._terrain.neighbors[key] : (int32_t)(key / 6)));
        lines.push_back(std::move(row));
    }
    std::vector<const MilitaryCorps *> idle;
    for (const auto &group : core._corps) {
        if (group.country != handle || group.closing || group.is_template || group.assigned_war) continue;
        if (group.front) for (auto &line : lines) line.covered |= line.front->id == group.front;
        else if (!group.opening && !group.recalling) idle.push_back(&group);
    }
    // Empty lines first, nearest to the capital. Then help where the balance
    // is close: a corps more decides an even front, not a won or lost one.
    std::vector<size_t> order;
    for (size_t i = 0; i < lines.size(); ++i) order.push_back(i);
    std::sort(order.begin(), order.end(), [&](size_t a, size_t b) {
        const auto &x = lines[a], &y = lines[b];
        if (x.covered != y.covered) return !x.covered;
        if (!x.covered && x.home != y.home) return x.home < y.home;
        // Prefer a gap over piling another corps behind a full line.
        const auto gap = [](const auto &line) {
            const auto &v = line.view;
            return v.width && v.enemy_known == FRONT_ENEMY_SEEN && v.deployed < v.width && v.enemy_heads_min > 0;
        };
        if (gap(x) != gap(y)) return gap(x);
        const int32_t dx = std::abs(x.view.share_bp - 5000), dy = std::abs(y.view.share_bp - 5000);
        return dx != dy ? dx < dy : x.front->id < y.front->id;
    });
    size_t next = 0;
    std::vector<const MilitaryCorps *> spare;
    for (const auto *group : idle) {
        const bool needed = next < order.size() && (!lines[order[next]].covered || lines[order[next]].view.verdict < FRONT_STRONG);
        // Keep one corps in hand for a new front once every line is held.
        if (!needed || (lines[order[next]].covered && spare.empty() && lines[order[next]].view.verdict >= FRONT_EVEN)) {
            spare.push_back(group);
            continue;
        }
        MilitaryCommand cmd;
        cmd.op = MCMD_CORPS_ASSIGN_FRONT;
        cmd.other = lines[order[next++]].front->id;
        cmd.count = (int64_t)group->id;
        ai_submit(core, handle, std::move(cmd));
    }
    const WarLine *best = nullptr;
    for (const auto &line : lines)
        if (line.view.verdict != FRONT_UNKNOWN && (!best || line.view.share_bp > best->view.share_bp)) best = &line;
    bool lost = !lines.empty();
    for (const auto &line : lines) {
        const auto &war = *core.find_war_const(line.front->war);
        int wish = 0;
        if (line.view.verdict == FRONT_STRONG) wish = 2;
        else if (line.view.verdict == FRONT_AHEAD) wish = 1;
        // Whoever started the war presses its best line even at even odds.
        else if (line.view.verdict == FRONT_EVEN) wish = &line == best && war.attacker_handle == handle ? 1 : std::min<int>(1, line.front->orders[line.side]);
        if (austerity) wish = 0;
        else if (ration_pressure(*line.front, line.side, core.last_day())) wish = std::max(0, wish - 1);
        lost = lost && (line.view.verdict == FRONT_UNKNOWN || line.view.verdict <= FRONT_BEHIND);
        if (line.front->orders[line.side] == wish) continue;
        MilitaryCommand cmd;
        cmd.op = MCMD_FRONT_SET_ORDER;
        cmd.other = line.front->id;
        cmd.count = wish;
        ai_submit(core, handle, std::move(cmd));
    }
    if (austerity || spare.empty()) return lost;
    // Same offers and same reachability as the player. Try the nearest few in
    // turn: a stretch without a road is refused and another gets its week.
    const auto *group = spare.front();
    int32_t army = -1;
    if (core.idle_corps_error(*group) || !core.resolve_army(group->armies.front(), army)) return lost;
    std::vector<std::pair<int32_t, int64_t>> offers;
    for (const auto &war : core._wars) {
        if (!war.active || (war.attacker_handle != handle && war.defender_handle != handle)) continue;
        for (const auto &segment : core.border_segments(war, slot, digest))
            offers.push_back({core.cell_distance(core._armies.cell[(size_t)army], segment.cells.front()), segment.id()});
    }
    if (offers.empty()) return lost;
    std::sort(offers.begin(), offers.end());
    MilitaryCommand cmd;
    cmd.op = MCMD_CORPS_OPEN_FRONT;
    cmd.other = group->id;
    cmd.count = offers[(size_t)(core.last_day() / kAiWarPeriodDays) % std::min<size_t>(3, offers.size())].second;
    ai_submit(core, handle, std::move(cmd));
    return lost;
}
