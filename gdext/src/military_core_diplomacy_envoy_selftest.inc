// Self-tests for envoys, payments, alliance wars and the AI's own diplomacy.

struct EnvoyCase {
    Sim sim;
    uint64_t h0 = handle_for(0), h1 = handle_for(1), h2 = handle_for(2);
    int64_t sequence = 0;
    bool init(const MilitaryTerrainInput &t, uint64_t seed) {
        if (!sim.init(t, seed)) return false;
        answer_as_ai(sim.core, 1, 2);
        for (auto &revenue : sim.dg.country_annual_revenue) revenue = 100000 * MILITARY_MONEY_SCALE;
        for (auto &cash : sim.dg.country_cash) cash = 1000000 * MILITARY_MONEY_SCALE;
        return sim.step();
    }
    // Runs one command on a day of its own; `from` acts through the core so the
    // cases do not depend on the synthetic economy.
    void run(MilitaryCore &core, uint16_t op, uint64_t from, uint64_t to, int64_t count, int64_t value = 0,
             bool caller = false) {
        MilitaryCommand cmd;
        cmd.op = op; cmd.country = from; cmd.other = to; cmd.count = count; cmd.value = value;
        if (caller) cmd.longs = {++sequence};
        core.apply_command(cmd, core.last_day());
    }
    void answer(MilitaryCore &core, const DiplomacyProposal &row, int64_t count) {
        MilitaryCommand cmd;
        cmd.op = MCMD_DIPLOMACY_RESPOND; cmd.country = row.to_handle; cmd.army = row.from_handle;
        cmd.other = row.id; cmd.count = count; cmd.value = row.kind;
        core.apply_command(cmd, core.last_day());
    }
    void pay(MilitaryCore &core, bool ok) {
        for (const auto &intent : core._war_intents) {
            if (intent.kind != MILITARY_INTENT_TRANSFER_CASH) continue;
            MilitaryIntentReceipt receipt;
            receipt.kind = intent.kind; receipt.ok = 1; receipt.source_id = intent.source_id;
            receipt.country_handle = intent.country_a; receipt.committed_amount = ok ? intent.amount : 0;
            core.reconcile_receipts({receipt});
            core.reconcile_receipts({receipt}); // a repeated receipt changes nothing
        }
        core._war_intents.clear();
    }
    static int32_t memory(const MilitaryCore &core, uint64_t from, uint64_t to) {
        const auto *row = core.find_diplo_directed(from, to);
        return row ? row->opinion_dynamic_x100 / DIPLOMACY_DYNAMIC_SCALE : 0;
    }
    static bool noted(const MilitaryCore &core, uint8_t kind) {
        return !core._diplo_notes.empty() && core._diplo_notes.back().kind == kind;
    }
};

bool test_diplomacy_envoys(const MilitaryTerrainInput &t, std::string &report) {
    EnvoyCase c;
    ST_CHECK(c.init(t, 31), "envoys: harness");
    const auto &base = c.sim.core;

    { // Treaties wait for the player and are signed only by the answer.
        auto w = base;
        c.run(w, MCMD_DIPLOMACY_ALLIANCE, c.h1, c.h0, 1);
        c.run(w, MCMD_DIPLOMACY_ALLIANCE, c.h1, c.h0, 1);
        ST_CHECK(w._diplo_proposals.size() == 1 && !w.are_allies(0, 1), "envoys: one proposal per pair and kind, nothing signed");
        const auto row = w._diplo_proposals.front();
        auto accepted = w, refused = w, lapsed = w, stale = w, forged = w;
        c.answer(accepted, row, 1);
        ST_CHECK(accepted.are_allies(0, 1) && accepted.has_open_borders(0, 1) && accepted._diplo_proposals.empty() &&
            c.noted(accepted, DIPLO_NOTE_SIGNED), "envoys: acceptance signs");
        const auto after = accepted.state_hash();
        c.answer(accepted, row, 0);
        ST_CHECK(accepted.state_hash() == after, "envoys: a handled proposal cannot be answered again");
        c.answer(refused, row, 0);
        ST_CHECK(!refused.are_allies(0, 1) && c.memory(refused, c.h1, c.h0) == 0 && c.noted(refused, DIPLO_NOTE_REFUSED) &&
            refused.find_diplo_directed(c.h1, c.h0)->refused_until[2] == base.last_day() + 180,
            "envoys: refusal costs nothing and is remembered for 180 days");
        c.answer(lapsed, row, 2);
        ST_CHECK(lapsed._diplo_proposals.empty() && lapsed._diplo_notes.empty(), "envoys: a lapsed envoy leaves quietly");
        stale.ensure_diplo_directed(c.h0, c.h1).embargo = 1;
        c.answer(stale, row, 1);
        ST_CHECK(!stale.are_allies(0, 1) && c.noted(stale, DIPLO_NOTE_VOID), "envoys: conditions are checked again before signing");
        const auto original = forged.state_hash();
        auto theirs = row; theirs.to_handle = c.h2;
        c.answer(forged, theirs, 0);
        theirs = row; theirs.id = 99;
        c.answer(forged, theirs, 0);
        ST_CHECK(forged.state_hash() == original, "envoys: forged answers change nothing");
        w.ensure_diplo_directed(c.h0, c.h1).embargo = 1;
        w.withdraw_void_proposals(w.last_day());
        ST_CHECK(w._diplo_proposals.empty(), "envoys: a proposal that became impossible is withdrawn");
    }
    { // Queue bound: three ordinary envoys; war matters still get through.
        auto w = base;
        c.run(w, MCMD_DIPLOMACY_OPEN_BORDERS, c.h1, c.h0, 1);
        c.run(w, MCMD_DIPLOMACY_NON_AGGRESSION, c.h1, c.h0, 1);
        c.run(w, MCMD_DIPLOMACY_ALLIANCE, c.h1, c.h0, 1);
        c.run(w, MCMD_DIPLOMACY_OPEN_BORDERS, c.h2, c.h0, 1);
        ST_CHECK(w._diplo_proposals.size() == 3, "envoys: ordinary queue is bounded");
    }
    { // Gifts: goodwill follows the receipt, halves when repeated, never on failure.
        auto w = base;
        const int64_t cost = w.gift_cost(0, 2);
        ST_CHECK(cost == 8000 * MILITARY_MONEY_SCALE && w.gift_cost(0, 0) == 1000 * MILITARY_MONEY_SCALE &&
            w.gift_cost(0, 3) == 0, "gifts: 1/3/8% of our income in whole currency");
        const int32_t gain = w.gift_gain(0, 1, cost, w.last_day());
        c.run(w, MCMD_DIPLOMACY_GIFT, c.h0, c.h1, 2, 0, true);
        ST_CHECK(w._war_intents.size() == 1 && w._war_intents[0].count == 1 && w._war_intents[0].amount == cost &&
            c.memory(w, c.h1, c.h0) == 0 && w.take_player_command_rejections().empty(), "gifts: no goodwill and no answer before the money");
        auto failed = w;
        c.pay(failed, false);
        const auto refused = failed.take_player_command_rejections();
        ST_CHECK(c.memory(failed, c.h1, c.h0) == 0 && failed._diplo_payments.empty() && refused.size() == 1 && !refused[0].ok &&
            std::string(refused[0].reason) == "diplomacy_payment_failed" && c.noted(failed, DIPLO_NOTE_PAYMENT_FAILED),
            "gifts: a failed payment earns nothing and is reported once");
        c.pay(w, true);
        const auto rows = w.take_player_command_rejections();
        ST_CHECK(gain == 15 && c.memory(w, c.h1, c.h0) == gain && rows.size() == 1 && rows[0].ok &&
            rows[0].caller_sequence == c.sequence, "gifts: goodwill arrives once, with the money");
        ST_CHECK(w.gift_gain(0, 1, cost, w.last_day()) == gain / 2 && w.gift_gain(0, 1, cost, w.last_day() + 365) == gain,
            "gifts: repeats inside a year halve");
        c.run(w, MCMD_DIPLOMACY_GIFT, c.h0, c.h1, 2); c.pay(w, true);
        ST_CHECK(w.gift_gain(0, 1, cost, w.last_day()) == gain / 4, "gifts: and halve again");
        // Unequal incomes stay separated (9:1 ratio) and overpaying is capped at the receiver's annual income.
        auto rich = base;
        rich._country_annual_revenue[0] = 3270000 * MILITARY_MONEY_SCALE;
        rich._country_annual_revenue[1] = 363000 * MILITARY_MONEY_SCALE;
        const int32_t g0 = rich.gift_gain(0, 1, rich.gift_cost(0, 1, 0), rich.last_day());
        const int32_t g1 = rich.gift_gain(0, 1, rich.gift_cost(0, 1, 1), rich.last_day());
        const int32_t g2 = rich.gift_gain(0, 1, rich.gift_cost(0, 1, 2), rich.last_day());
        ST_CHECK(g0 == 16 && g1 == 23 && g2 == 28 && g0 < g1 && g1 < g2,
            "gifts: 9:1 income gap keeps all three tiers distinct");
        auto giant = base;
        giant._country_annual_revenue[0] = 5000000 * MILITARY_MONEY_SCALE;
        giant._country_annual_revenue[1] = 100000 * MILITARY_MONEY_SCALE;
        ST_CHECK(giant.gift_cost(0, 1, 0) == 50000 * MILITARY_MONEY_SCALE &&
            giant.gift_cost(0, 1, 1) == 100000 * MILITARY_MONEY_SCALE &&
            giant.gift_cost(0, 1, 2) == 100000 * MILITARY_MONEY_SCALE &&
            giant.gift_gain(0, 1, giant.gift_cost(0, 1, 0), giant.last_day()) == 27 &&
            giant.gift_gain(0, 1, giant.gift_cost(0, 1, 1), giant.last_day()) == 30 &&
            giant.gift_gain(0, 1, giant.gift_cost(0, 1, 2), giant.last_day()) == 30,
            "gifts: extreme income gap caps cost at receiver annual income");
        auto unknown_rev = base;
        unknown_rev._country_annual_revenue[1] = 0;
        ST_CHECK(unknown_rev.gift_cost(0, 1, 2) == 8000 * MILITARY_MONEY_SCALE &&
            unknown_rev.gift_gain(0, 1, unknown_rev.gift_cost(0, 1, 0), unknown_rev.last_day()) == 4 &&
            unknown_rev.gift_gain(0, 1, unknown_rev.gift_cost(0, 1, 1), unknown_rev.last_day()) == 8 &&
            unknown_rev.gift_gain(0, 1, unknown_rev.gift_cost(0, 1, 2), unknown_rev.last_day()) == 15,
            "gifts: missing receiver income falls back to giver income");
        auto tiny_rev = base;
        tiny_rev._country_annual_revenue[1] = MILITARY_MONEY_SCALE / 2;
        ST_CHECK(tiny_rev.gift_cost(0, 1, 0) == MILITARY_MONEY_SCALE,
            "gifts: sub-unit positive receiver income still costs one whole unit");
        auto broke = base;
        broke._last_digest.country_cash[0] = cost - 1;
        c.run(broke, MCMD_DIPLOMACY_GIFT, c.h0, c.h1, 2, 0, true);
        ST_CHECK(broke._war_intents.empty() && std::string(broke.take_player_command_rejections()[0].reason) == "gift_treasury_short",
            "gifts: refused without cover");
        auto offered = base;
        c.run(offered, MCMD_DIPLOMACY_GIFT, c.h1, c.h0, 0);
        ST_CHECK(offered._diplo_proposals.size() == 1 && offered._diplo_payments.empty(), "gifts: a player may decline");
        const auto proposal_id = offered._diplo_proposals.front().id;
        c.answer(offered, c.h0 ? offered._diplo_proposals.front() : DiplomacyProposal{}, 1);
        ST_CHECK(offered._diplo_payments.size() == 1 && c.memory(offered, c.h0, c.h1) == 0, "gifts: accepting starts the payment");
        const auto payment_id = offered._diplo_payments.front().id;
        ST_CHECK(offered.report().orders.envoy_answers.size() == 1 && offered.report().orders.envoy_answers[0].proposal == proposal_id &&
            offered.report().orders.envoy_answers[0].payment == payment_id && offered.report().orders.envoy_payments.empty(),
            "gifts: decision links an incoming proposal to one unpaid transfer");
        auto unpaid = offered;
        c.pay(unpaid, false);
        ST_CHECK(unpaid.report().orders.envoy_payments.size() == 1 && !unpaid.report().orders.envoy_payments[0].paid,
            "gifts: a mismatched amount cannot confirm a transfer");
        c.pay(offered, true);
        ST_CHECK(offered.report().orders.envoy_payments.size() == 1 && offered.report().orders.envoy_payments[0].paid &&
            offered.report().orders.envoy_payments[0].payment == payment_id, "gifts: duplicate receipt publishes one payment");
        ST_CHECK(c.memory(offered, c.h0, c.h1) > 0, "gifts: received goodwill is ours toward them");
    }
    { // Paid treaties: price closes the gap; money and signature share one fate.
        auto w = base;
        const auto answer = w.evaluate_treaty_acceptance(0, 1, DIPLO_TREATY_NON_AGGRESSION, w._last_digest);
        w.adjust_dynamic_opinion(c.h1, c.h0, -answer.score - 12);
        const auto cold = w.evaluate_treaty_acceptance(0, 1, DIPLO_TREATY_NON_AGGRESSION, w._last_digest);
        const DiplomacyTradeItem pact{DIPLO_ITEM_TREATY, 0, DIPLO_TREATY_NON_AGGRESSION, 0};
        const int64_t price = w.evaluate_trade_offer(0, 1, {pact}, w._last_digest).cash_to_balance;
        ST_CHECK(cold.score == -12 && price > MILITARY_MONEY_SCALE, "deals: a reluctant partner quotes cash");
        const auto propose = [&](MilitaryCore &world, int64_t amount) {
            MilitaryCommand cmd;
            cmd.op = MCMD_DIPLOMACY_TRADE_PROPOSE; cmd.country = c.h0; cmd.other = c.h1;
            cmd.value = ++c.sequence; cmd.effective_day = world.last_day();
            if (!MilitaryCore::encode_trade_items({pact, {DIPLO_ITEM_CASH, 0, 0, amount}}, cmd.ints, cmd.longs) ||
                !world.submit(cmd, c.sim.error)) return false;
            world.apply_due_commands(world.last_day());
            return true;
        };
        auto blocked = w;
        blocked.ensure_diplo_directed(c.h0, c.h1).embargo = 1;
        blocked.ensure_diplo_directed(c.h1, c.h0).embargo = 1;
        const DiplomacyTradeItem borders{DIPLO_ITEM_TREATY, 0, DIPLO_TREATY_OPEN_BORDERS, 0};
        const DiplomacyTradeItem ours{DIPLO_ITEM_LIFT_EMBARGO, 0, 0, 0};
        const DiplomacyTradeItem theirs{DIPLO_ITEM_LIFT_EMBARGO, 1, 0, 0};
        ST_CHECK(!blocked.evaluate_trade_offer(0, 1, {borders, ours}, blocked._last_digest).valid,
                 "trade: every embargo must be lifted");
        const auto lifted = blocked.evaluate_trade_offer(0, 1, {borders, ours, theirs}, blocked._last_digest);
        ST_CHECK(lifted.valid && (lifted.accepted || lifted.cash_to_balance > 0) && blocked.any_embargo_between(0, 1),
                 "trade: complete lift is negotiable without changing the previewed world");
        auto renewing = w;
        renewing.sign_treaty(DIPLO_TREATY_NON_AGGRESSION, c.h0, c.h1, renewing.last_day());
        ST_CHECK(!renewing.evaluate_trade_offer(0, 1, {pact}, renewing._last_digest).valid,
                 "trade: early renewal refused");
        renewing.ensure_diplo_treaty(c.h0, c.h1).non_aggression_until = renewing.last_day() + DIPLOMACY_RENEWAL_DAYS;
        ST_CHECK(renewing.evaluate_trade_offer(0, 1, {pact}, renewing._last_digest).valid,
                 "trade: renewal at window boundary admitted");
        auto cheap = w;
        ST_CHECK(propose(cheap, price - MILITARY_MONEY_SCALE), "deals: submit below quote");
        const auto refused = cheap.take_player_command_rejections();
        ST_CHECK(cheap._diplo_payments.empty() && refused.size() == 1 && !refused.front().ok,
                 "deals: one coin short is refused, nothing paid");
        ST_CHECK(propose(w, price), "deals: submit exact table quote");
        ST_CHECK(w._diplo_payments.size() == 1 && !w.nap_treaty_active(0, 1, w.last_day()) &&
            w.war_eligibility(1, 0, w.last_day()).barrier == DIPLO_WAR_DEAL_PENDING, "deals: unsigned until paid, and no war meanwhile");
        c.run(w, MCMD_DIPLOMACY_TRADE_STANCE, c.h0, c.h1, DIPLO_TRADE_EMBARGO);
        ST_CHECK(!w.has_embargo(0, 1), "deals: no embargo while the money travels");
        auto failed = w;
        c.pay(failed, false);
        ST_CHECK(!failed.nap_treaty_active(0, 1, failed.last_day()) && failed._diplo_payments.empty() &&
            failed.war_eligibility(1, 0, failed.last_day()).barrier == DIPLO_WAR_ALLOWED, "deals: no money, no treaty");
        c.pay(w, true);
        ST_CHECK(w.nap_treaty_active(0, 1, w.last_day()) && w.take_player_command_rejections().size() == 1, "deals: paid and signed");
    }
    { // Trade stance is one decision.
        auto w = base;
        const auto stance = [&](int64_t value) { c.run(w, MCMD_DIPLOMACY_TRADE_STANCE, c.h0, c.h1, value, 0, true); };
        stance(DIPLO_TRADE_EMBARGO);
        ST_CHECK(w.has_embargo(0, 1), "trade: embargo");
        stance(DIPLO_TRADE_FAVOUR);
        ST_CHECK(!w.has_embargo(0, 1) && w.bilateral_tariff_default_bp(0, 1) == 5000 &&
            w.compute_opinion(1, 0, w._last_digest).trade_and_tariff == 10, "trade: lifting and favouring together");
        w._last_digest.country_untaxed_trade = {1, 0, 0};
        ST_CHECK(w.compute_opinion(1, 0, w._last_digest).trade_and_tariff == 0, "trade: halving nothing is no favour");
        stance(DIPLO_TRADE_RESTRICT);
        ST_CHECK(w.bilateral_tariff_default_bp(0, 1) == 20000 && w.compute_opinion(1, 0, w._last_digest).trade_and_tariff == -5,
            "trade: restriction");
        for (const auto &row : w.take_player_command_rejections())
            ST_CHECK(row.ok && std::string(row.command) == "diplomacy.set_trade_stance", "trade: every order answered");
        MilitaryCommand bad;
        bad.op = MCMD_DIPLOMACY_TRADE_STANCE; bad.country = c.h0; bad.other = c.h1; bad.count = 4; bad.effective_day = 9;
        ST_CHECK(!w.validate_command(bad, c.sim.error), "trade: unknown stance refused at admission");
        bad.op = MCMD_DIPLOMACY_GIFT; bad.count = 3;
        ST_CHECK(!w.validate_command(bad, c.sim.error), "gifts: unknown size refused at admission");
        bad.op = MCMD_DIPLOMACY_DEAL; bad.count = 1; bad.value = MILITARY_MONEY_SCALE;
        ST_CHECK(!w.validate_command(bad, c.sim.error), "deals: retired opcode cannot bypass trade admission");
    }
    { // Pact expiry reminds once, whether or not idle days were skipped.
        auto w = base;
        w.sign_treaty(DIPLO_TREATY_NON_AGGRESSION, c.h0, c.h1, w.last_day());
        const int64_t end = w.non_aggression_until(0, 1);
        auto skipped = w;
        w._diplo_notes.clear(); skipped._diplo_notes.clear();
        for (int64_t day = end - 100; day < end; ++day) w.run_diplomacy_daily(day, day - 1, c.sim.dg);
        ST_CHECK(w._diplo_notes.size() == 1 && c.noted(w, DIPLO_NOTE_EXPIRING), "pacts: one reminder");
        skipped.run_diplomacy_daily(end - 40, end - 200, c.sim.dg);
        ST_CHECK(skipped._diplo_notes.size() == 1, "pacts: a skipped threshold still reminds");
        c.run(w, MCMD_DIPLOMACY_NON_AGGRESSION, c.h0, c.h1, 1);
        w._last_day = end - 50; w.adjust_dynamic_opinion(c.h1, c.h0, 90);
        c.run(w, MCMD_DIPLOMACY_NON_AGGRESSION, c.h0, c.h1, 1);
        ST_CHECK(w.non_aggression_until(0, 1) == end - 50 + DIPLOMACY_NON_AGGRESSION_DAYS, "pacts: renewed near the end");
    }
    { // Save: every waiting stage survives; damaged rows install nothing.
        auto w = base;
        c.run(w, MCMD_DIPLOMACY_ALLIANCE, c.h1, c.h0, 1);
        c.run(w, MCMD_DIPLOMACY_GIFT, c.h0, c.h2, 1, 0, true);
        w.note_diplomacy(DIPLO_NOTE_REFUSED, c.h2, c.h0, 1, 0, w.last_day());
        w._war_intents.clear(); // already handed to Country by the end of a day
        const auto good = w.encode();
        const auto intent = [&](int64_t amount) {
            MilitaryIntent row;
            row.kind = MILITARY_INTENT_TRANSFER_CASH; row.country_a = c.h0; row.amount = amount;
            row.source_id = w._diplo_payments.front().source();
            return std::vector<MilitaryIntent>{row};
        };
        const auto waiting = intent(w._diplo_payments.front().amount), wrong = intent(1);
        const std::vector<MilitaryIntent> none;
        MilitaryCore cold;
        ST_CHECK(cold.configure(w.catalog(), 31, c.sim.error) && cold.set_terrain(t, c.sim.error) &&
            cold.restore(good.data(), good.size(), c.sim.error, &waiting) && cold.state_hash() == w.state_hash() &&
            cold.encode() == good, "envoys: proposals, payments and records round-trip");
        const auto kept = cold.state_hash();
        ST_CHECK(!cold.restore(good.data(), good.size(), c.sim.error, &none) && cold.state_hash() == kept,
            "envoys: a payment without its receipt is refused");
        ST_CHECK(!cold.restore(good.data(), good.size(), c.sim.error, &wrong) && cold.state_hash() == kept,
            "envoys: a payment of another amount is refused");
        const auto refused = [&](const auto &damage) {
            auto bad = w;
            damage(bad);
            const auto bytes = bad.encode();
            return !cold.restore(bytes.data(), bytes.size(), c.sim.error, &waiting) &&
                c.sim.error == "pkmi_diplomacy_invalid" && cold.state_hash() == kept;
        };
        ST_CHECK(refused([](auto &b) { b._diplo_proposals.push_back(b._diplo_proposals.front()); }), "envoys: duplicate id refused");
        ST_CHECK(refused([](auto &b) { auto row = b._diplo_proposals.front(); row.id = b._next_proposal_id++; b._diplo_proposals.push_back(row); }),
            "envoys: duplicate proposal refused");
        ST_CHECK(refused([](auto &b) { b._diplo_proposals.front().id = b._next_proposal_id; }), "envoys: unissued id refused");
        ST_CHECK(refused([](auto &b) { b._diplo_proposals.front().war_id = 7; }), "envoys: dangling war refused");
        ST_CHECK(refused([](auto &b) { b._diplo_proposals.front().created_day = b._last_day + 1; }), "envoys: future date refused");
        ST_CHECK(refused([](auto &b) { b._diplo_proposals.front().from_handle += uint64_t(1) << 40; }), "envoys: unknown sender refused");
        ST_CHECK(refused([](auto &b) { b._diplo_payments.front().gain = 21; }), "envoys: impossible goodwill refused");
        ST_CHECK(refused([](auto &b) { b._diplo_notes.front().kind = 200; }), "envoys: unknown record refused");
        ST_CHECK(refused([](auto &b) { b._diplo_directed.front().gift_streak = 3; b._diplo_directed.front().last_gift_day = -1; }),
            "envoys: gift history without a gift refused");
    }
    return true;
}

bool test_diplomacy_alliance_war(const MilitaryTerrainInput &t, std::string &report) {
    EnvoyCase c;
    ST_CHECK(c.init(t, 57), "alliance war: harness");
    auto ready = c.sim.core;
    for (int32_t slot : {0, 1, 2}) {
        const auto lot = ready.lot_find_or_create(MILITARY_LOT_GARRISON, cell_at(4 + slot * 10, 10), slot, 0, 256);
        ready._lots.count[(size_t)lot] = 100;
    }
    ready.sign_treaty(DIPLO_TREATY_ALLIANCE, c.h0, c.h1, ready.last_day());
    ready._diplo_notes.clear();
    const auto last_event = [](const MilitaryCore &core) { return core._events.back(); };

    { // The player is asked, never enlisted.
        auto w = ready;
        c.run(w, MCMD_WAR_DECLARE, c.h2, c.h1, 0);
        ST_CHECK(w.at_war(1, 2) && !w.at_war(0, 2) && w._diplo_proposals.size() == 1 &&
            w._diplo_proposals[0].kind == DIPLO_PROPOSE_CALL_TO_ARMS && w._diplo_proposals[0].from_handle == c.h1,
            "alliance war: a player receives a call instead of a war");
        const auto call = w._diplo_proposals.front();
        auto joined = w, refused = w, ended = w;
        c.answer(joined, call, 1);
        const auto &sub = joined.wars().back();
        ST_CHECK(joined.at_war(0, 2) && sub.lead_war_id == call.war_id && sub.join_reason == WAR_JOIN_ALLY_DEFENSIVE &&
            sub.coalition_id == joined.wars().front().coalition_id &&
            last_event(joined).i3 == military_war_reason(WAR_JOIN_ALLY_DEFENSIVE, call.war_id), "alliance war: joining names the reason");
        c.answer(refused, call, 0);
        ST_CHECK(!refused.at_war(0, 2) && !refused.are_allies(0, 1) && c.memory(refused, c.h1, c.h0) == 15 - 40 &&
            refused.alliance_cooldown_until(0, 1) == refused.last_day() + 180 && c.noted(refused, DIPLO_NOTE_STAYED_OUT),
            "alliance war: refusing a defence costs 40 and the alliance");
        ended.find_war(call.war_id)->finish(ended.last_day());
        c.answer(ended, call, 1);
        ST_CHECK(!ended.at_war(0, 2) && c.noted(ended, DIPLO_NOTE_VOID), "alliance war: a finished war cannot be joined");
        ended.withdraw_void_proposals(ended.last_day());
        ST_CHECK(ended._diplo_proposals.empty(), "alliance war: its call is withdrawn");
        const auto bytes = w.encode();
        MilitaryCore cold;
        ST_CHECK(cold.configure(w.catalog(), 57, c.sim.error) && cold.set_terrain(t, c.sim.error) &&
            cold.restore(bytes.data(), bytes.size(), c.sim.error) && cold.state_hash() == w.state_hash(), "alliance war: a waiting call round-trips");
    }
    { // Attack: refusing costs 15 and keeps the alliance.
        auto w = ready;
        c.run(w, MCMD_WAR_DECLARE, c.h1, c.h2, 0);
        const auto call = w._diplo_proposals.front();
        c.answer(w, call, 0);
        ST_CHECK(call.join_reason == WAR_JOIN_ALLY_OFFENSIVE && w.are_allies(0, 1) && c.memory(w, c.h1, c.h0) == 0,
            "alliance war: refusing an attack costs 15 and keeps the alliance");
    }
    { // AI allies decide by the same rules and pay the same price.
        auto keen = ready, cold = ready;
        c.run(keen, MCMD_WAR_DECLARE, c.h2, c.h0, 0);
        ST_CHECK(keen.at_war(1, 2) && c.noted(keen, DIPLO_NOTE_JOINED), "alliance war: a friendly AI defends us");
        cold.adjust_dynamic_opinion(c.h1, c.h0, -150);
        c.run(cold, MCMD_WAR_DECLARE, c.h2, c.h0, 0);
        ST_CHECK(!cold.at_war(1, 2) && !cold.are_allies(0, 1) && c.noted(cold, DIPLO_NOTE_STAYED_OUT),
            "alliance war: an estranged AI stays out and loses the alliance");
    }
    { // Peace offers: stored, checked again, and each ally answers for itself.
        auto w = ready;
        c.run(w, MCMD_WAR_DECLARE, c.h2, c.h1, 0);
        c.answer(w, w._diplo_proposals.front(), 1); // 0 joins against 2
        const int32_t lead = w.war_between(1, 2), ours = w.war_between(0, 2);
        MilitaryCommand offer;
        offer.op = MCMD_PEACE_PROPOSE; offer.country = c.h2; offer.other = uint64_t(ours);
        offer.ints = {MPEACE_WHITE, 0, 0}; offer.longs = {0};
        auto direct = w;
        direct.apply_command(offer, direct.last_day());
        ST_CHECK(direct.at_war(0, 2) && direct.peace_offer(ours, c.h0), "peace: an AI offer waits for the player");
        auto refused = direct;
        c.answer(refused, *refused.peace_offer(ours, c.h0), 0);
        ST_CHECK(refused.at_war(0, 2) && refused._diplo_proposals.empty(), "peace: refused");
        c.answer(direct, *direct.peace_offer(ours, c.h0), 1);
        ST_CHECK(!direct.at_war(0, 2) && direct.at_war(1, 2) && direct.truce_active(0, 2, direct.last_day() + 1),
            "peace: accepted offer ends only our war");
        // The principals settle; our own war is offered to us, not signed for us.
        std::vector<MilitaryIntent> out;
        w.execute_treaty(*w.find_war(lead), {MPEACE_WHITE, 0, 0}, {0}, 2, w.last_day(), out);
        ST_CHECK(!w.at_war(1, 2) && w.at_war(0, 2) && w.peace_offer(ours, c.h0), "peace: the coalition's end is offered to each ally");
        c.answer(w, *w.peace_offer(ours, c.h0), 1);
        ST_CHECK(!w.at_war(0, 2), "peace: the ally may leave too");
    }
    { // Two AI allies follow their principal out when neither side is winning.
        auto w = ready;
        w.set_ai_country(0, true);
        c.run(w, MCMD_WAR_DECLARE, c.h2, c.h0, 0);
        ST_CHECK(w.at_war(0, 2) && w.at_war(1, 2), "coalition: both fight");
        std::vector<MilitaryIntent> out;
        w.execute_treaty(*w.find_war(w.war_between(0, 2)), {MPEACE_WHITE, 0, 0}, {0}, 0, w.last_day(), out);
        ST_CHECK(!w.at_war(1, 2), "coalition: AI allies settle on even terms");
    }
    return true;
}

// Who an AI deals with: neighbours, capitals within reach, and only players
// who have already found it.
bool test_diplomacy_contact(const MilitaryTerrainInput &t, std::string &report) {
    EnvoyCase c;
    ST_CHECK(c.init(t, 77), "contact: harness");
    auto w = c.sim.core;
    auto dg = c.sim.dg;
    DiplomacyAiView view;
    view.adjacent.assign(3, 0);
    dg.country_capital_cell = {cell_at(2, 2), cell_at(20, 2), cell_at(2, 30)};
    const int32_t near = w.cell_distance(dg.country_capital_cell[0], dg.country_capital_cell[1]);
    const int32_t far = w.cell_distance(dg.country_capital_cell[0], dg.country_capital_cell[2]);
    ST_CHECK(near <= 24 && w.diplomatic_contact(1, 0, view, dg), "contact: a capital within reach");
    ST_CHECK(far <= 24 || !w.diplomatic_contact(2, 0, view, dg), "contact: none across the world");
    view.adjacent[0] = 1;
    ST_CHECK(w.diplomatic_contact(2, 0, view, dg), "contact: neighbours always");
    std::vector<uint8_t> seen((size_t)t.cell_count, 0);
    w.set_exploration_observer(0);
    w.set_exploration_view(0, seen.data(), seen.size(), w.last_day(), 1);
    ST_CHECK(!w.diplomatic_contact(1, 0, view, dg) && w.diplomatic_contact(1, 2, view, dg) == (w.cell_distance(
        dg.country_capital_cell[1], dg.country_capital_cell[2]) <= 24), "contact: an undiscovered country stays silent toward the player only");
    for (size_t cell = 0; cell < seen.size(); ++cell) if (dg.cell_owner_slot[cell] == 1) { seen[cell] = 1; break; }
    w.set_exploration_view(0, seen.data(), seen.size(), w.last_day(), 2);
    ST_CHECK(w.diplomatic_contact(1, 0, view, dg), "contact: one known border post is enough");
    return true;
}

// Ten years of three AI neighbours: they must act, stay bounded, not flicker,
// and replay byte for byte from a checkpoint.
bool test_diplomacy_ai(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 9001), "diplomacy ai: harness");
    for (auto &revenue : sim.dg.country_annual_revenue) revenue = 100000 * MILITARY_MONEY_SCALE;
    for (auto &cash : sim.dg.country_cash) cash = 1000000 * MILITARY_MONEY_SCALE;
    for (int32_t slot : {1, 2}) sim.core.set_ai_country(slot, true);
    for (int32_t slot : {0, 1, 2}) {
        const int32_t cell = cell_at(4 + slot * 10, 10);
        sim.enlist_by_cell[(size_t)cell] = 100;
    }
    int32_t offers = 0, signed_treaties = 0;
    std::map<std::tuple<uint64_t, uint64_t, uint8_t>, int64_t> since;
    uint64_t seen_note = 0, seen_offer = 0;
    MilitaryCore cold;
    ST_CHECK(cold.configure(sim.core.catalog(), 9001, sim.error) && cold.set_terrain(t, sim.error), "diplomacy ai: second world");
    for (int64_t day = 0; day < 3650; ++day) {
        if (!sim.step()) ST_CHECK(false, "diplomacy ai: step");
        // Continue from a save beside the live world for four AI decisions.
        if (day % 900 == 450) {
            Sim other = sim;
            const auto bytes = sim.core.encode();
            if (!cold.restore(bytes.data(), bytes.size(), sim.error)) ST_CHECK(false, "diplomacy ai: restore " + sim.error);
            other.core = cold;
            Sim live = sim;
            for (int64_t ahead = 0; ahead < 120; ++ahead) {

                if (!live.step() || !other.step() || live.core.state_hash() != other.core.state_hash())
                    ST_CHECK(false, "diplomacy ai: a restored world diverged after " + std::to_string(ahead) + " days");
            }
        }
        for (const auto &row : sim.core._diplo_proposals) if (row.id > seen_offer) { seen_offer = row.id; ++offers; }
        for (const auto &note : sim.core._diplo_notes) {
            if (note.id <= seen_note) continue;
            seen_note = note.id;
            const auto key = std::make_tuple(std::min(note.from_handle, note.to_handle), std::max(note.from_handle, note.to_handle), note.detail);
            if (note.kind == DIPLO_NOTE_SIGNED) { ++signed_treaties; since[key] = note.day; }
            if (note.kind == DIPLO_NOTE_BROKEN && note.day - since[key] < 365)
                ST_CHECK(false, "diplomacy ai: a treaty was broken within a year");
        }
        // The player takes every second offer, a month after it arrives.
        while (!sim.core._diplo_proposals.empty() && day - sim.core._diplo_proposals.front().created_day >= 30) {
            const auto row = sim.core._diplo_proposals.front();
            MilitaryCommand cmd;
            cmd.op = MCMD_DIPLOMACY_RESPOND; cmd.army = row.from_handle; cmd.other = row.id;
            cmd.count = int64_t(row.id % 2); cmd.value = row.kind;
            sim.core.respond_proposal([&] { cmd.country = row.to_handle; return cmd; }(), sim.core.last_day());
        }
    }
    ST_CHECK(offers >= 1 && offers <= 40, "diplomacy ai: envoys come, but not more than four a year: " + std::to_string(offers));
    char line[160];
    std::snprintf(line, sizeof(line), "diplomacy ai: 10 years, %d offers, %d treaties with the player, %d wars\n", offers,
                  signed_treaties, (int)sim.core.wars().size());
    report += line;
    { // War desire avoids double-counting size deterrence; AI breaks stale hostile NAPs only after a year.
        EnvoyCase c;
        ST_CHECK(c.init(t, 9002), "war desire: harness");
        auto w = c.sim.core;
        DiplomacyAiView view;
        view.adjacent = {0, 1, 0};
        view.sighted = {0, 100, 0};
        view.prize = {0, 5, 0};
        view.total_pop = {1000, 1300, 1000};
        view.total_cells = {10, 13, 10};
        view.own_pop = 1000;
        view.own_cells = 10;
        view.strength = 150;
        // 1.5x strength (+22), +5 prize, single size penalty (-4 for 1.3x), neutral/slightly cool opinion -> willing.
        w.adjust_dynamic_opinion(c.h0, c.h1, -10);
        ST_CHECK(w.war_desire(0, 1, view, w._last_digest) > 0,
                 "war desire: 1.5x strength vs mildly larger rival crosses threshold");
        // Strictly weaker than estimated enemy strength -> refused.
        view.strength = 99;
        ST_CHECK(w.war_desire(0, 1, view, w._last_digest) == 0,
                 "war desire: weaker attacker is refused");
        view.strength = 150;
        // An enemy ally deters the same borderline attack (-15).
        w.sign_treaty(DIPLO_TREATY_ALLIANCE, c.h1, c.h2, w.last_day());
        ST_CHECK(w.war_desire(0, 1, view, w._last_digest) == 0,
                 "war desire: enemy ally deters borderline attack");
        w.ensure_diplo_treaty(c.h1, c.h2).alliance = 0;

        // NAP break guard: refused inside 1 year, executed after 1 year when hostile.
        w.sign_treaty(DIPLO_TREATY_NON_AGGRESSION, c.h0, c.h1, w.last_day());
        w.adjust_dynamic_opinion(c.h0, c.h1, -80);
        w.run_diplomacy_ai(0, c.h0, view, w._last_digest);
        bool queued_break = false;
        for (const auto &cmd : w._pending)
            if (cmd.op == MCMD_DIPLOMACY_NON_AGGRESSION && cmd.country == c.h0 && cmd.other == c.h1 && cmd.count == 0)
                queued_break = true;
        ST_CHECK(!queued_break, "diplomacy ai: does not break a fresh NAP within a year");
        w._pending.clear();
        w._last_day += 365;
        w.run_diplomacy_ai(0, c.h0, view, w._last_digest);
        for (const auto &cmd : w._pending)
            if (cmd.op == MCMD_DIPLOMACY_NON_AGGRESSION && cmd.country == c.h0 && cmd.other == c.h1 && cmd.count == 0)
                queued_break = true;
        ST_CHECK(queued_break, "diplomacy ai: breaks a hostile NAP once past the 1-year minimum");
    }
    return true;
}
