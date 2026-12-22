// Early settlements start with 40 residents. Previously the daily 8/1000
// and even the largest battle 800/10000 both truncated to zero for 8 heads.
// Sample independent one-day fights, not ever-shrinking synthetic armies.
bool test_small_engagement_losses(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 20261213), "small engagement fixture");
    auto &core = sim.core;
    const int from = cell_at(8, 10), to = cell_at(9, 10);
    const int a = core.create_army(0, from), b = core.create_army(1, to);
    for (int army : {a, b}) {
        const int lot = core.lot_find_or_create(MILITARY_LOT_ARMY, army, army == b, 0, 256);
        ST_CHECK(lot >= 0, "small engagement lot");
        core._lots.count[lot] = 8;
        core.refresh_army_cache(army);
    }
    sim.dg.day = core._last_day = 3;
    core._last_digest = sim.dg;
    core.open_engagement(from, to, a, 1);
    const auto start = core.encode();
    int64_t daily[2]{}, battle = 0, sampled = 0;
    bool books_match = true;
    for (int day = 3; day < 515; ++day) {
        if (!core.restore(start.data(), start.size(), sim.error)) { report += sim.error; return false; }
        sim.dg.day = core._last_day = day;
        std::vector<MilitaryIntent> out;
        core.run_engagements(sim.dg, out);
        const auto &edge = core._engagements[0];
        const bool fought = edge.days_since_battle == 0;
        sampled += fought;
        if (fought) {
            if (core.battle_log().size() != 1) return false;
            const auto &row = core.battle_log().back();
            battle += row.winner_losses + row.loser_losses;
        }
        for (int army : {a, b}) {
            const int64_t loss = 8 - core._armies.cached_headcount[army];
            int64_t emitted = 0;
            for (const auto &intent : out)
                if (intent.kind == MILITARY_INTENT_CASUALTY && intent.source_id == core.army_handle(army))
                    emitted += intent.count;
            books_match = books_match && loss >= 0 && loss <= (fought ? 2 : 1) && emitted == loss &&
                loss == (army == a ? edge.casualties_attacker : edge.casualties_defender);
            if (!fought) daily[army == b] += loss;
        }
    }
    ST_CHECK(books_match, "small engagement roster, edge and economic intent agree");
    const auto counts = " daily=" + std::to_string(daily[0]) + "/" + std::to_string(daily[1]) +
        " battle=" + std::to_string(battle) + " in " + std::to_string(sampled);
    ST_CHECK(daily[0] && daily[1] && daily[0] + daily[1] < 80 && battle && sampled,
        "small engagement must retain fractional risk without a compulsory casualty" + counts);
    report += "Small engagement:" + counts + "\n";
    Sim solo;
    ST_CHECK(solo.init(t, 20261213), "fractional strength fixture");
    auto &c = solo.core;
    solo.dg.cell_population[to] = 0;
    solo.dg.cell_owner_slot[to] = 1;
    solo.dg.day = c._last_day = 3;
    c._catalog.units[0].attack_q16 = MILITARY_Q16 / 2;
    const auto scout = c.create_army(0, from);
    const auto row = c.lot_find_or_create(MILITARY_LOT_ARMY, scout, 0, 0, 256);
    c._lots.count[row] = 1;
    c.refresh_army_cache(scout);
    c.open_engagement(from, to, scout, 1);
    std::vector<MilitaryIntent> intents;
    c.run_engagements(solo.dg, intents);
    ST_CHECK(c._engagements[0].progress_q16 > 32768, "one half-strength member advances on an empty edge");
    // Two incoming edges divide the only defending formation between them.
    Sim shared;
    ST_CHECK(shared.init(t, 1234), "shared defender fixture");
    auto &battle_core = shared.core;
    shared.dg.day = battle_core._last_day = 3;
    shared.dg.cell_population[to] = 0;
    shared.dg.cell_owner_slot[to] = 1;
    for (int cell : {from, to, to + 1}) {
        const int slot = battle_core.create_army(cell == to, cell);
        const int lot = battle_core.lot_find_or_create(MILITARY_LOT_ARMY, slot, cell == to, 0, 256);
        battle_core._lots.count[lot] = 10000;
        battle_core.refresh_army_cache(slot);
    }
    battle_core.open_engagement(from, to, 0, 1);
    battle_core.open_engagement(to + 1, to, 2, 1);
    intents.clear();
    battle_core.run_engagements(shared.dg, intents);
    const auto &edges = battle_core._engagements;
    ST_CHECK(edges.size() == 2 && edges[0].casualties_defender > 0 && edges[1].casualties_defender > 0 &&
        edges[0].casualties_attacker > 0 && edges[1].casualties_attacker > 0 &&
        edges[0].casualties_defender + edges[1].casualties_defender == 10000 - battle_core._armies.cached_headcount[1],
        "one defender answers both edges and every loss is booked once");
    Sim equal;
    ST_CHECK(equal.init(t, 1234), "parallel corps fixture");
    auto &joint = equal.core;
    equal.dg.day = joint._last_day = 3;
    equal.dg.cell_population[to] = 0;
    equal.dg.cell_owner_slot[to] = 1;
    for (int i = 0; i < 4; ++i) {
        const int side = i / 2;
        const int slot = joint.create_army(side, side ? to : from);
        const int lot = joint.lot_find_or_create(MILITARY_LOT_ARMY, slot, side, 0, 256);
        joint._lots.count[lot] = 5000;
        joint.refresh_army_cache(slot);
        if (!side) joint.open_engagement(from, to, slot, 1);
    }
    intents.clear();
    joint.run_engagements(equal.dg, intents);
    for (int first : {0, 2}) {
        const auto x = 5000 - joint._armies.cached_headcount[first];
        const auto y = 5000 - joint._armies.cached_headcount[first + 1];
        ST_CHECK(x > 0 && y > 0 && x >= y && x - y <= 1 && x + y == (first ?
            joint._engagements[0].casualties_defender : joint._engagements[0].casualties_attacker),
            "equally staffed corps share losses, including later arrivals");
    }
    // An emptied leader cannot occupy territory. A surviving participant
    // may take over; an uninvolved formation on the same cell may not.
    for (int reserve : {0, 1}) {
        Sim depleted;
        ST_CHECK(depleted.init(t, 42), "empty leader fixture");
        auto &field = depleted.core;
        depleted.dg.cell_owner_slot[to] = 1;
        const int lead = field.create_army(0, from);
        field.open_engagement(from, to, lead, 1);
        const int other = field.create_army(0, from);
        const int units = field.lot_find_or_create(MILITARY_LOT_ARMY, other, 0, 0, 256);
        field._lots.count[units] = 1;
        field.refresh_army_cache(other);
        if (reserve) field.open_engagement(from, to, other, 1);
        intents.clear();
        field.capture_cell(0, depleted.dg, intents);
        ST_CHECK((field.controller_of(to) == 0) == bool(reserve) && field._armies.cell[lead] == from &&
            field._armies.cell[other] == (reserve ? to : from) && !field._engagements[0].active,
            "only surviving participants may take control");
    }
    // A positive home modifier must not turn a one-head force negative when
    // adding the Q16 identity. Then exercise a sum beyond signed 64-bit range.
    for (int extreme : {0, 1}) {
        Sim limits;
        ST_CHECK(limits.init(t, 20261213), "extreme Q16 fixture");
        auto &world = limits.core;
        auto &d = limits.dg;
        d.day = world._last_day = 3;
        d.cell_owner_slot[from] = 0;
        d.cell_owner_slot[to] = 1;
        d.cell_population[to] = extreme ? INT64_MAX : 0;
        d.stat_count = MSTAT_COUNT;
        d.country_stat_q16.assign(d.country_capacity * MSTAT_COUNT, 0);
        if (!extreme) d.country_stat_q16[MSTAT_RULE_HOME_GROUND] = INT32_MAX;
        const int unit = world.create_army(0, from);
        const int lot = world.lot_find_or_create(MILITARY_LOT_ARMY, unit, 0, 0, 256);
        ST_CHECK(lot >= 0, "extreme Q16 lot");
        world._lots.count[lot] = 1;
        world.refresh_army_cache(unit);
        world.open_engagement(from, to, unit, 1);
        intents.clear();
        world.run_engagements(d, intents);
        const auto progress = world._engagements.front().progress_q16;
        ST_CHECK(extreme ? progress < 32768 : progress > 32768,
            "positive extreme local resistance and home bonus retain their direction");
    }
    // Equal saturation on both sides must preserve the odds. Two 16-head
    // formations per side exercise both the product and the side accumulator.
    {
        Sim balanced;
        ST_CHECK(balanced.init(t, 20261213), "symmetric saturated engagement");
        auto &world = balanced.core;
        auto &d = balanced.dg;
        d.day = world._last_day = 3;
        d.cell_population[to] = 0;
        d.cell_owner_slot[from] = 0;
        d.cell_owner_slot[to] = 1;
        d.stat_count = MSTAT_COUNT;
        d.country_stat_q16.assign(d.country_capacity * MSTAT_COUNT, 0);
        world._catalog.units[0].attack_q16 = world._catalog.units[0].defense_q16 = INT32_MAX;
        world._catalog.units[0].unit_class = MILITARY_CLASS_MOBILE; // no line bonus: even odds
        for (int side : {0, 1}) {
            for (auto stat : {MSTAT_ATTACK, MSTAT_DEFENSE, MSTAT_RULE_HOME_GROUND})
                d.country_stat_q16[side * MSTAT_COUNT + stat] = INT32_MAX;
            for (int i = 0; i < 2; ++i) {
                const int slot = world.create_army(side, side ? to : from);
                const int lot = world.lot_find_or_create(MILITARY_LOT_ARMY, slot, side, 0, 256);
                ST_CHECK(lot >= 0, "symmetric extreme lot");
                world._lots.count[lot] = 16;
                world.refresh_army_cache(slot);
                if (!side) world.open_engagement(from, to, slot, 1);
            }
        }
        auto ordinary = balanced;
        ordinary.core._catalog.units[0].attack_q16 = ordinary.core._catalog.units[0].defense_q16 = MILITARY_Q16;
        ordinary.dg.stat_count = 0;
        std::vector<MilitaryIntent> normal;
        ordinary.core.run_engagements(ordinary.dg, normal);
        intents.clear();
        world.run_engagements(d, intents);
        ST_CHECK(world._engagements[0].progress_q16 == ordinary.core._engagements[0].progress_q16 &&
            world._armies.organization_q16 == ordinary.core._armies.organization_q16 &&
            world._armies.cached_headcount == ordinary.core._armies.cached_headcount,
            "symmetric extreme strengths retain equal odds, exposure and organization cost");
    }
    // open_engagement can transfer a leader (see test_performance_engagements).
    // Compare against opening only its final edge: the abandoned side must
    // neither drain organization nor inflict a phantom loss on its defender.
    Sim switched;
    ST_CHECK(switched.init(t, 1234), "reassigned leader fixture");
    switched.dg.day = switched.core._last_day = 3;
    const int other_target = from - 1;
    for (int cell : {from, to, other_target}) {
        const int owner = cell == from ? 0 : 1;
        switched.dg.cell_owner_slot[cell] = owner;
        switched.dg.cell_population[cell] = 0;
        const int slot = switched.core.create_army(owner, cell);
        const int lot = switched.core.lot_find_or_create(MILITARY_LOT_ARMY, slot, owner, 0, 256);
        ST_CHECK(lot >= 0, "reassigned leader lot");
        switched.core._lots.count[lot] = 10000;
        switched.core.refresh_army_cache(slot);
    }
    auto single = switched;
    auto joined = switched;
    auto &both = switched.core;
    both.open_engagement(from, to, 0, 1);
    both.open_engagement(from, other_target, 0, 1);
    single.core.open_engagement(from, other_target, 0, 1);
    intents.clear();
    std::vector<MilitaryIntent> reference;
    both.run_engagements(switched.dg, intents);
    single.core.run_engagements(single.dg, reference);
    ST_CHECK(both._engagements.size() == 2 && !both._engagements[0].active &&
        both._armies.engagement[1] == -1 && !both._engagements[0].casualties_defender &&
        both._armies.cached_headcount == single.core._armies.cached_headcount &&
        both._armies.organization_q16 == single.core._armies.organization_q16 &&
        both.battle_log().size() == single.core.battle_log().size() && intents.size() == reference.size(),
        "a reassigned leader fights once, leaving no phantom engagement or economic loss");
    auto &retained = joined.core;
    const int ally = retained.create_army(0, from);
    const int ally_lot = retained.lot_find_or_create(MILITARY_LOT_ARMY, ally, 0, 0, 256);
    ST_CHECK(ally_lot >= 0, "remaining participant lot");
    retained._lots.count[ally_lot] = 10000;
    retained.refresh_army_cache(ally);
    retained.open_engagement(from, to, 0, 1);
    retained.open_engagement(from, to, ally, 1);
    retained.open_engagement(from, other_target, 0, 1);
    const auto before = retained.encode();
    MilitaryCore cold;
    ST_CHECK(cold.configure(make_catalog(), 1234, joined.error) && cold.set_terrain(t, joined.error) &&
        cold.restore(before.data(), before.size(), joined.error), "reassigned attack checkpoint");
    intents.clear();
    reference.clear();
    retained.run_engagements(joined.dg, intents);
    cold.run_engagements(joined.dg, reference);
    ST_CHECK(retained._engagements[0].attacker_slot == ally && retained._engagements[0].casualties_attacker > 0 &&
        retained._armies.cached_headcount[0] == single.core._armies.cached_headcount[0] &&
        retained._armies.organization_q16[0] == single.core._armies.organization_q16[0] &&
        retained.encode() == cold.encode() && retained.state_hash() == cold.state_hash(),
        "remaining attacker continues without charging the departed leader, including cold replay");
    return true;
}
#include "military_core_area_defence_selftest.inc"
#include "military_core_combat_roles_selftest.inc"
