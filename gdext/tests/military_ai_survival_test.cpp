// Standalone C++17: link military_core*.cpp except military_core_selftest.cpp.
// Sim substitutes for Economy at the digest/receipt boundary, not for the AI,
// commands, recruitment, embarkation or engagement settlement. No starting lots.
#include "../src/military_core_selftest.cpp"
#include <iostream>
#include <memory>

namespace {
using namespace pk;
constexpr int south = 2;
const int home = kEnclave, west = cell_at(13, 12);

#define REQUIRE_AI(expr) do { if (!(expr)) { \
    std::cerr << __func__ << ':' << __LINE__ << " failed: " #expr "\n"; return false; \
} } while (false)

// Construct the two reported daily budgets, not a reconstruction of either
// country's unlogged living cost. Single active front: 4000 / 1.25 = 3200 bp.
struct Case {
    const char *name;
    int64_t daily_tax, living, population, budget, target;
    bool admitted;
    int unemployed = 2;
    bool reset_tax = false;
    int capital_population = 0; // if split, the balance lives one cell east
};

bool advance(Sim &s, const Case &c, int through) {
    while (s.day <= through) {
        auto &d = s.dg;
        d.country_tax_received[south] = c.reset_tax && s.day >= 28 ? 0 : s.day * c.daily_tax;
        if (!s.step()) { std::cerr << s.error << '\n'; return false; }
    }
    return true;
}

bool prepare(Sim &s, const Case &c) {
    auto catalog = make_catalog();
    catalog.state_buildings[0].unlock_bit = 0;
    catalog.state_buildings[0].capacity = 4;
    catalog.units[0].attack_q16 = MILITARY_Q16 / 2;
    catalog.units[0].defense_q16 = (6 * MILITARY_Q16 + 5) / 10;
    REQUIRE_AI(s.init(make_hex_terrain(kW, kH), 20260727, catalog));
    s.day = 1;
    auto &d = s.dg;
    d.country_tax_received.assign(3, 0);
    d.country_cash.assign(3, 1000000); // fixed solvent digest, not Sim's trillion
    d.country_soldier_living_cost[0] = 14786;
    d.country_soldier_living_cost[south] = c.living;
    d.country_capital_cell[0] = west;
    d.cell_population[home] = c.population;
    if (c.capital_population) {
        const int east = cell_at(15, 12);
        d.cell_owner_slot[east] = south;
        d.cell_population[east] = c.population - c.capital_population;
        d.cell_unemployed[east] = 0;
        d.cell_population[home] = c.capital_population;
    }
    d.cell_unemployed[home] = c.unemployed;
    d.cell_population[west] = 40;
    d.cell_unemployed[west] = 2;
    // Priced offers only; stock enters through procurement receipts.
    d.market_cell = {west, home}; d.market_good = {0, 0};
    d.market_sellable = {100000, 100000}; d.market_price = {1000, 1000};
    d.cell_has_merchant.assign(d.cell_population.size(), 0);
    d.cell_has_merchant[west] = d.cell_has_merchant[home] = 1;
    REQUIRE_AI(advance(s, c, 23));
    MilitaryCommand target, group, war;
    target.value = 2;
    group.ints = {0, 1}; group.longs = {65};
    REQUIRE_AI(s.submit(MCMD_FORCE_SET_TARGET, 0, target));
    REQUIRE_AI(s.submit(MCMD_CORPS_CREATE, 0, group));
    REQUIRE_AI(advance(s, c, 27));
    REQUIRE_AI(s.army_of(0) >= 0 && s.core.country_soldiers(0) == 2);
    war.other = handle_for(south);
    REQUIRE_AI(s.submit(MCMD_WAR_DECLARE, 0, war));
    s.core.set_ai_country(south, true); // first review: (28 + 2) % 30 == 0
    REQUIRE_AI(advance(s, c, 28));
    REQUIRE_AI(s.core.at_war(0, south) && s.core._fronts.size() == 1);
    REQUIRE_AI(s.core._last_digest.country_annual_revenue[south] == (c.reset_tax ? 0 : c.daily_tax * 365));
    REQUIRE_AI(s.core.local_muster_capacity(s.dg, south) == (c.capital_population ? c.capital_population - 5 : 4));
    REQUIRE_AI(s.core.policies()[south].per_soldier_cost == c.living);
    int orders = 0;
    for (const auto &cmd : s.core._pending) {
        if (cmd.country != handle_for(south) || cmd.op != MCMD_CORPS_CREATE) continue;
        REQUIRE_AI(cmd.effective_day == 29 && cmd.ints == std::vector<int32_t>({0, 1}));
        ++orders;
    }
    REQUIRE_AI(orders == int(c.admitted) && s.core.country_soldiers(south) == 0);
    REQUIRE_AI(advance(s, c, 29));
    const auto &p = s.core.policies()[south];
    std::cout << c.name << " budget=" << p.target_value << " cost=" << p.per_soldier_cost
              << " target=" << p.effective_target << " orders=" << orders << '\n';
    REQUIRE_AI(p.target_value == c.budget && p.effective_target == c.target);
    REQUIRE_AI(!c.budget || (p.target_mode == 1 && p.mobilization == 1));
    int groups = 0;
    for (const auto &row : s.core._corps) if (row.country == handle_for(south)) {
        REQUIRE_AI(!row.is_template && !row.closing && row.quotas == std::vector<int32_t>({0, 1}));
        ++groups;
    }
    REQUIRE_AI(groups == orders && !s.core.country_soldiers(south));
    REQUIRE_AI(advance(s, c, 30));
    int64_t volunteers = 0, levies = 0;
    for (const auto &in : s.last) if (in.country_a == handle_for(south)) {
        if (in.kind == MILITARY_INTENT_ENLIST) volunteers += in.count;
        if (in.kind == MILITARY_INTENT_LEVY) levies += in.count;
    }
    REQUIRE_AI(volunteers == (c.admitted ? c.unemployed : 0));
    REQUIRE_AI(levies == (c.admitted ? 2 - c.unemployed : 0));
    REQUIRE_AI(s.army_of(south) < 0 && garrison_at(s.core, home) == volunteers + levies);
    if (!c.admitted) {
        REQUIRE_AI(advance(s, c, 32));
        REQUIRE_AI(!s.core.country_soldiers(south) && !s.enlist_by_cell[home] && s.army_of(south) < 0);
    }
    return true;
}

// Sim provisionally accepts all requests. Replace only its Economy-side reply
// and corresponding cohort view before D31, never the Military roster.
bool settle(Sim &s, const Case &c, int accepted) {
    const auto *before = s.core.cell_state(home, false);
    REQUIRE_AI(before && before->pending_enlist == 2 && s.enlist_by_cell[home] == 2);
    int rows = 0;
    for (auto &r : s.receipts) {
        if (r.cell != home || (r.kind != MILITARY_INTENT_ENLIST && r.kind != MILITARY_INTENT_LEVY)) continue;
        REQUIRE_AI(r.committed_count == 2 && r.ok);
        r.country_handle = handle_for(south);
        r.ok = accepted > 0;
        r.committed_count = accepted;
        s.enlist_by_cell[home] -= 2 - accepted;
        if (r.kind == MILITARY_INTENT_ENLIST) s.dg.cell_unemployed[home] += 2 - accepted;
        ++rows;
    }
    REQUIRE_AI(rows == 1 && advance(s, c, 31));
    const auto *after = s.core.cell_state(home, false);
    REQUIRE_AI(after && !after->pending_enlist && s.core.country_soldiers(south) == accepted);
    const auto &ledger = s.core.report().personnel;
    const auto it = ledger.find(handle_for(south));
    REQUIRE_AI((it == ledger.end() ? 0 : it->second.recruited) == accepted);
    int64_t boarded = 0;
    for (const auto &in : s.last)
        if (in.kind == MILITARY_INTENT_ARMY_EMBARK && in.country_a == handle_for(south)) boarded += in.count;
    REQUIRE_AI(boarded == (accepted == 2 ? 1 : 0));
    REQUIRE_AI(advance(s, c, 32));
    REQUIRE_AI(s.core.country_soldiers(south) == accepted && !s.max_abs_reconcile);
    REQUIRE_AI(garrison_at(s.core, home) == accepted - boarded && s.enlist_by_cell[home] == accepted - boarded);
    const int b = s.army_of(south);
    if (!boarded) {
        REQUIRE_AI(b < 0);
        return true;
    }
    REQUIRE_AI(b >= 0 && !s.core.army_lane_pending(b) && s.core.armies().cached_headcount[b] == 1);
    return true;
}

// Fixed independent day keys, not retries or an 8192-day campaign. Freeze the
// same two confirmed formations. No order movement, attrition or resupply here.
bool exposure(Sim &s) {
    auto &core = s.core;
    const int a = s.army_of(0), b = s.army_of(south);
    REQUIRE_AI(a >= 0 && b >= 0 && core.at_war(0, south));
    REQUIRE_AI(core.armies().cell[a] == west && core.armies().cell[b] == home);
    REQUIRE_AI(core.armies().cached_headcount[a] == 1 && !core.army_lane_pending(a));
    REQUIRE_AI(core._engagements.empty() && core.battle_log().empty());
    std::vector<MilitaryIntent> none;
    core.run_engagements(s.dg, none);
    REQUIRE_AI(none.empty() && core.country_soldiers(0) == 2 && core.country_soldiers(south) == 2);
    core.open_engagement(west, home, a, south);
    REQUIRE_AI(core._engagements.size() == 1 && core.armies().engagement[b] == 0);
    REQUIRE_AI(core._engagements[0].war_id == core.war_between(0, south));
    constexpr int samples = 8192;
    int daily[2]{}, battles = 0, extra = 0, bloodless = 0;
    auto digest = s.dg;
    for (int i = 0; i < samples; ++i) {
        auto probe = std::make_unique<MilitaryCore>(core);
        digest.day = probe->_last_day = s.day + i;
        std::vector<MilitaryIntent> out;
        probe->run_engagements(digest, out);
        const auto &edge = probe->_engagements.front();
        const bool fought = edge.days_since_battle == 0;
        REQUIRE_AI(probe->battle_log().size() == size_t(fought));
        int64_t emitted[2]{};
        for (const auto &in : out) if (in.kind == MILITARY_INTENT_CASUALTY) {
            const int side = in.source_id == core.army_handle(a) ? 0 : 1;
            REQUIRE_AI(in.source_id == core.army_handle(side ? b : a) && in.count == 1);
            REQUIRE_AI(in.country_a == handle_for(side ? south : 0) && in.cell == (side ? home : west));
            emitted[side] += in.count;
        }
        for (int side : {0, 1}) {
            const auto loss = 1 - probe->armies().cached_headcount[side ? b : a];
            REQUIRE_AI(loss >= 0 && loss <= 1 && loss == emitted[side]);
            REQUIRE_AI(loss == (side ? edge.casualties_defender : edge.casualties_attacker));
            REQUIRE_AI(garrison_at(*probe, side ? home : west) == 1);
            if (!fought) daily[side] += int(loss);
        }
        if (fought) {
            ++battles;
            const auto &row = probe->battle_log().back();
            const auto additional = row.winner_losses + row.loser_losses;
            REQUIRE_AI(additional <= emitted[0] + emitted[1]);
            extra += int(additional);
            bloodless += !emitted[0] && !emitted[1];
        }
    }
    std::cout << "1v1 samples=" << samples << " nonbattle losses=" << daily[0] << '/' << daily[1]
              << " battles=" << battles << " bloodless=" << bloodless << " extra=" << extra << '\n';
    REQUIRE_AI(daily[0] > 0 && daily[1] > 0 && daily[0] + daily[1] < samples - battles);
    REQUIRE_AI(extra > 0 && bloodless > 0 && bloodless < battles);
    return true;
}

bool survival() {
    const Case cases[] = {
        {"south-like", 54354, 14786, 40, 17393, 1, false},
        {"higher tax only", 103829, 14786, 40, 33225, 2, true},
        {"one over cost limit", 54354, 8697, 40, 17393, 1, false},
        {"cost limit", 54354, 8696, 40, 17393, 2, true},
        {"population below", 54354, 8696, 19, 17393, 2, false},
        {"population limit", 54354, 8696, 20, 17393, 2, true},
        {"one local post", 54354, 8696, 40, 17393, 2, false, 2, false, 6},
        {"two local posts", 54354, 8696, 40, 17393, 2, true, 2, false, 7},
        {"tax rollback", 54354, 8696, 40, 0, 0, false, 2, true},
        {"levy not volunteers", 54354, 8696, 40, 17393, 2, true, 0},
    };
    for (const auto &c : cases) {
        auto s = std::make_unique<Sim>();
        std::cout << "case: " << c.name << '\n';
        REQUIRE_AI(prepare(*s, c));
        if (!c.admitted) continue;
        for (int accepted : {0, 1}) {
            auto branch = std::make_unique<Sim>(*s);
            REQUIRE_AI(settle(*branch, c, accepted));
        }
        if (c.daily_tax == 103829) {
            // Isolate combat from the D31 follow-up that can send the defender
            // across another edge. The unmodified AI branch is checked below.
            auto stationary = std::make_unique<Sim>(*s);
            stationary->core.set_ai_country(south, false);
            REQUIRE_AI(settle(*stationary, c, 2));
            REQUIRE_AI(exposure(*stationary));
        }
        REQUIRE_AI(settle(*s, c, 2));
        REQUIRE_AI(s->core._fronts.size() == 1);
        const auto &line = s->core._fronts.front();
        REQUIRE_AI(line.id && line.orders[1] == 1);
        REQUIRE_AI(std::any_of(s->core._corps.begin(), s->core._corps.end(), [&](const auto &row) {
            return row.country == handle_for(south) && row.front == line.id && !row.armies.empty();
        }));
    }
    return true;
}
} // namespace

int main() { return survival() ? 0 : 1; }
