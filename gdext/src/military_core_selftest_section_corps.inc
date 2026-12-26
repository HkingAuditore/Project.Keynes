bool test_local_muster(const MilitaryTerrainInput &t, std::string &report) {
    auto catalog = make_catalog();
    catalog.units[0].unlock_bit = 0;
    catalog.state_buildings[0].capacity = 4;
    Sim base;
    ST_CHECK(base.init(t, 935, catalog), "local muster fixture");
    MilitaryCommand target, group;
    target.value = 80;
    group.ints = {0, 3}; group.longs = {65};
    const int home = base.dg.country_capital_cell[0];
    // A real local market at the capital and the border settlement. No depot,
    // shipment, initial stock, or transport infrastructure.
    const int border = cell_at(13, 12);
    base.dg.market_cell = {home, border}; base.dg.market_good = {0, 0};
    base.dg.market_sellable = {100000, 100000}; base.dg.market_price = {1000, 1000};
    base.dg.cell_has_merchant.assign(t.cell_count, 0);
    base.dg.cell_has_merchant[home] = base.dg.cell_has_merchant[border] = 1;
    ST_CHECK(base.submit(MCMD_FORCE_SET_TARGET, 0, target), "set national target before organization");
    {
        auto gated = base;
        gated.dg.country_unlock_bits[0] = 0;
        ST_STEP(gated, 2);
        ST_CHECK(!gated.submit(MCMD_CORPS_CREATE, 0, group) && gated.error == "technology_locked",
            "locked militia rejects corps create: " + gated.error);
        MilitaryCommand empty; empty.longs = {65};
        ST_CHECK(!gated.submit(MCMD_CORPS_CREATE, 0, empty) && gated.error == "technology_locked",
            "locked militia rejects empty corps create: " + gated.error);
        ST_CHECK(!gated.submit(MCMD_CORPS_TEMPLATE, 0, group) && gated.error == "technology_locked",
            "locked militia rejects template create: " + gated.error);
        ST_CHECK(gated.core.local_muster_capacity(gated.dg, 0) == 0, "locked militia has zero muster capacity");
        gated.lots.push_back({home, 0, 0, 1});
        ST_STEP(gated, 11);
        gated.core.prepare_mobilization_preview();
        ST_CHECK(!gated.core.country_soldiers(0) && !gated.core.policies()[0].preview[0].recruits,
            "locked militia recruits nobody even with an inherited barracks");
    }
    base.dg.country_unlock_bits[0] = 1;
    ST_STEP(base, 1);
    for (int test = 0; test < 8; ++test) {
        auto denied = base;
        auto order = group;
        if (test == 0) order.ints = {1, 3};
        if (test == 1) denied.dg.country_capital_cell[0] = -1;
        if (test == 2) denied.dg.cell_owner_slot[home] = 1;
        if (test == 3) denied.dg.cell_population[home] = 5;
        if (test == 4) denied.core.cell_state(home, true)->paused = 1;
        if (test == 5) {
            MilitaryCommand off; off.count = 0;
            ST_CHECK(denied.submit(MCMD_FORCE_SET_LEVY, 0, off), "disable local levy");
        }
        if (test == 7) {
            MilitaryCommand build; build.cell = home; build.unit_to = 0;
            ST_CHECK(denied.submit(MCMD_STATE_BUILD, 0, build), "committed barracks schedule");
        }
        ST_CHECK(denied.submit(test == 6 ? MCMD_CORPS_TEMPLATE : MCMD_CORPS_CREATE, 0, order), "muster negative order");
        ST_STEP(denied, test == 7 ? 4 : 11);
        denied.core.prepare_mobilization_preview();
        ST_CHECK(!denied.core.country_soldiers(0) && !denied.core.policies()[0].preview[0].recruits,
            "no local levy for blocked case " + std::to_string(test));
    }
    ST_CHECK(base.submit(MCMD_CORPS_CREATE, 0, group), "first militia formation");
    group.longs = {66};
    ST_CHECK(base.submit(MCMD_CORPS_CREATE, 0, group), "second formation shares the limit");
    auto dry = base;
    dry.dg.market_sellable = {0, 0};
    ST_STEP(dry, 26);
    const auto &ration = dry.core.policies()[0].coverage[MILITARY_SUPPLY_RATION];
    ST_CHECK(dry.core.country_soldiers(0) == 4 && ration.daily_need > 0 && !ration.fulfilled &&
        !dry.core._ledger_received && !dry.core.ledger_stock_total() && !dry.max_abs_reconcile,
        "no local food, no initial grant or phantom delivery");
    ST_STEP(base, 26);
    base.core.prepare_mobilization_preview();
    const auto &p = base.core.policies()[0];
    ST_CHECK(base.core.country_soldiers(0) == 4 && !base.core.posts_for_cell(home, 0) &&
        p.local_muster_limit == 4 && p.preview[0].posts_short && !p.preview[0].recruits &&
        base.core.training().empty() && base.enlist_by_cell[home] == 0,
        "field militia cannot renew the shared cap or create training posts");
    {
        auto field = base;
        auto &core = field.core;
        core.set_exploration_observer(0);
        MilitaryCommand order;
        order.country = core._corps.front().country;
        order.other = core._corps.front().id;
        order.cell = border;
        order.radius = 2;
        order.op = MCMD_CORPS_EXPLORE;
        order.count = 4;
        ST_CHECK(core.field_order_error(order), "scouting cannot take a detachment size");
        order.count = 0;
        ST_CHECK(!core.field_order_error(order), "ready corps can scout");
        ST_CHECK(field.submit(order.op, 0, order), "dispatch through sealed daily commands");
        const auto pending = core.encode();
        auto invalid = core;
        invalid._pending.back().count = -1;
        const auto malformed = invalid.encode();
        ST_CHECK(!core.restore(malformed.data(), malformed.size(), field.error) && core.encode() == pending,
            "a malformed pending field order cannot replace the roster");
        ST_STEP(field, 27);
        ST_CHECK(core._explorations.size() == 1 && core.country_soldiers(0) == 4, "scouts retain personnel");
        ST_CHECK(core.field_order_error(order), "duplicate detachment rejected");
        const auto scout_save = core.encode();
        auto cold = base;
        ST_CHECK(cold.core.restore(scout_save.data(), scout_save.size(), cold.error) && cold.core.encode() == scout_save,
            "whole corps exploration survives a cold load: " + cold.error);
        std::vector<uint8_t> seen(size_t(t.cell_count), 1);
        core.set_exploration_view(0, seen.data(), seen.size(), field.day, 1);
        ST_STEP(field, 28);
        ST_CHECK(core._explorations.front().phase == MILITARY_EXPLORATION_COMPLETE &&
            !core.field_order_error(order) && core.country_soldiers(0) == 4,
            "completed reconnaissance frees the survivors for their next mission");
        auto reorganized = base;
        auto &army = reorganized.core;
        order.op = MCMD_CORPS_SPLIT;
        order.count = 1;
        ST_CHECK(reorganized.submit(order.op, 0, order), "split enters the daily lane");
        ST_STEP(reorganized, 27);
        ST_CHECK(army._corps.size() == 3 && army._corps.back().quotas == std::vector<int32_t>({0, 1}) &&
            army.country_soldiers(0) == 4, "split moves one quota and retains personnel");
        order.op = MCMD_CORPS_MERGE;
        order.count = order.other;
        ST_CHECK(army.field_order_error(order), "no self merge");
        order.count = army._corps.back().id;
        ST_STEP(reorganized, 29);
        ST_CHECK(!army.field_order_error(order), "settled co-located corps can merge");
        army.apply_field_order(order, army.last_day());
        ST_CHECK(army._corps.size() == 2 && army._corps.front().armies.size() == 1 && army._corps.front().quotas == group.ints &&
            army.country_soldiers(0) == 4, "merge restores roster and quotas");
    }
    {
        auto broken = base;
        auto &row = broken.core._corps.front();
        row.armies.push_back(broken.core._corps.back().armies.front());
        row.quotas = {0, 3};
        broken.core._corps.pop_back();
        const auto bytes = broken.core.encode();
        ST_CHECK(!broken.core.restore(bytes.data(), bytes.size(), broken.error) && broken.error == "pkmi_corps_invalid",
            "a corps has one body");
    }
    MilitaryCommand declare; declare.other = handle_for(2);
    ST_CHECK(base.submit(MCMD_WAR_DECLARE, 0, declare), "local militia campaign");
    ST_STEP(base, 27);
    ST_CHECK(!base.core._fronts.empty(), "early frontier opens");
    MilitaryCommand deploy;
    deploy.other = base.core._fronts.front().id;
    for (const auto &group : base.core._corps) deploy.longs.push_back(group.id);
    ST_CHECK(base.submit(MCMD_CORPS_DEPLOY_BATCH, 0, deploy), "one deployment, no individual orders");
    int supplied = 0;
    while (base.day < 60) {
        if (!base.step()) ST_CHECK(false, "early campaign day: " + base.error);
        for (const auto &line : base.core._fronts) {
            const auto &food = line.supply[0][MILITARY_SUPPLY_RATION];
            if (line.id != deploy.other || food.fulfilled <= 0) continue;
            int present = 0;
            for (const auto &group : base.core._corps) for (auto member : group.armies) {
                int slot = -1;
                if (base.core.resolve_army(member, slot) && base.core._armies.cell[slot] != home &&
                    (group.activity == CORPS_HOLDING || group.activity == CORPS_ADVANCING ||
                     group.activity == CORPS_ENGAGED || group.activity == CORPS_RECOVERING))
                    present += int(base.core._armies.cached_headcount[slot]);
            }
            if (present >= 3) ++supplied;
        }
    }
    ST_CHECK(supplied > 0 && base.core._ledger_received > 0 && base.core.country_soldiers(0) == 4 &&
        !base.max_abs_reconcile && base.lots.empty(), "militia reached the front and ate without facilities: " +
        std::to_string(supplied));

    // Verify retreat stance recovery (no permanent corps_busy deadlock) and
    // service-tier scaling (militia 0%/100%, conscript 50%/100%, standing 100%)
    // + organization caps (60% / 80% / 100%).
    {
        auto tier_cat = make_catalog();
        tier_cat.units[0].is_default_militia = 1;
        tier_cat.units[0].mobilized = 1;
        tier_cat.units[0].unlock_bit = -1;
        tier_cat.units[1].is_default_militia = 0;
        tier_cat.units[1].mobilized = 1; // conscript
        tier_cat.units[1].unlock_bit = -1;
        if (tier_cat.units.size() < 3) tier_cat.units.push_back(tier_cat.units[1]);
        tier_cat.units[2].id = "standing";
        tier_cat.units[2].is_default_militia = 0;
        tier_cat.units[2].mobilized = 0;
        tier_cat.units[2].unlock_bit = -1;
        Sim tier_sim;
        ST_CHECK(tier_sim.init(t, 936, tier_cat), "service tier fixture");
        MilitaryCommand mk;
        mk.ints = {0, 20}; mk.longs = {77};
        ST_CHECK(tier_sim.submit(MCMD_CORPS_CREATE, 0, mk), "create militia corps");
        mk.ints = {1, 20}; mk.longs = {78};
        ST_CHECK(tier_sim.submit(MCMD_CORPS_CREATE, 0, mk), "create conscript corps");
        mk.ints = {2, 20}; mk.longs = {79};
        ST_CHECK(tier_sim.submit(MCMD_CORPS_CREATE, 0, mk), "create standing corps");
        ST_STEP(tier_sim, 2);
        const auto &corps = tier_sim.core._corps;
        ST_CHECK(corps.size() == 3 &&
            tier_sim.core.quota_heads(corps[0], 0) == 0 &&
            tier_sim.core.quota_heads(corps[1], 0) == 10 &&
            tier_sim.core.quota_heads(corps[2], 0) == 20,
            "peacetime service scaling: militia 0%, conscript 50%, standing 100%");
        // Verify organization caps for each service tier.
        const int32_t a0 = tier_sim.core.create_army(0, tier_sim.dg.country_capital_cell[0]);
        const int32_t a1 = tier_sim.core.create_army(0, tier_sim.dg.country_capital_cell[0]);
        const int32_t a2 = tier_sim.core.create_army(0, tier_sim.dg.country_capital_cell[0]);
        const int32_t l0 = tier_sim.core.lot_find_or_create(MILITARY_LOT_ARMY, a0, 0, 0, 256);
        const int32_t l1 = tier_sim.core.lot_find_or_create(MILITARY_LOT_ARMY, a1, 0, 1, 256);
        const int32_t l2 = tier_sim.core.lot_find_or_create(MILITARY_LOT_ARMY, a2, 0, 2, 256);
        tier_sim.core._lots.count[l0] = 10; tier_sim.core._lots.count[l1] = 10; tier_sim.core._lots.count[l2] = 10;
        tier_sim.core.refresh_army_cache(a0);
        tier_sim.core.refresh_army_cache(a1);
        tier_sim.core.refresh_army_cache(a2);
        ST_CHECK(tier_sim.core._armies.organization_q16[a0] == (MILITARY_Q16 * 60 + 50) / 100 &&
            tier_sim.core._armies.organization_q16[a1] == (MILITARY_Q16 * 80 + 50) / 100 &&
            tier_sim.core._armies.organization_q16[a2] == MILITARY_Q16,
            "organization caps: militia 60%, conscript 80%, standing 100%");
        // Verify retreat stance clears automatically when not engaged at peace.
        tier_sim.core._armies.stance[a2] = (uint8_t)MILITARY_STANCE_RETREAT;
        tier_sim.core.update_morale_org(tier_sim.dg);
        ST_CHECK(tier_sim.core._armies.stance[a2] == (uint8_t)MILITARY_STANCE_HOLD,
            "retreat stance clears automatically instead of deadlocking");
        // Declare war: all three tiers scale to 100%.
        MilitaryCommand war_cmd; war_cmd.other = handle_for(2);
        ST_CHECK(tier_sim.submit(MCMD_WAR_DECLARE, 0, war_cmd), "declare war for service tier scaling");
        ST_STEP(tier_sim, 3);
        ST_CHECK(tier_sim.core.quota_heads(tier_sim.core._corps[0], 0) == 20 &&
            tier_sim.core.quota_heads(tier_sim.core._corps[1], 0) == 20 &&
            tier_sim.core.quota_heads(tier_sim.core._corps[2], 0) == 20,
            "wartime service scaling: militia/conscript/standing all 100%");
    }
    // Verify a country with only a peacetime standby militia corps (0 active soldiers)
    // is reported as standby (not full) and can declare war to trigger auto-muster,
    // while disabling levy blocks declaration with war_no_soldiers.
    {
        auto militia_cat = make_catalog();
        militia_cat.units[0].is_default_militia = 1;
        militia_cat.units[0].mobilized = 1;
        militia_cat.units[0].unlock_bit = -1;
        Sim militia_sim;
        ST_CHECK(militia_sim.init(t, 937, militia_cat), "militia declare fixture");
        MilitaryCommand mk;
        mk.ints = {0, 20}; mk.longs = {88};
        ST_CHECK(militia_sim.submit(MCMD_CORPS_CREATE, 0, mk), "create peacetime militia corps");
        ST_STEP(militia_sim, 2);
        militia_sim.core.prepare_corps_quotes();
        ST_CHECK(militia_sim.core._corps.size() == 1 &&
            std::string(militia_sim.core._corps[0].fill_status) == "standby",
            "peacetime militia corps reports standby instead of full");
        ST_CHECK(militia_sim.core.country_soldiers(0) == 0 &&
            militia_sim.core.mobilizable_militia_quota(0) == 20 &&
            militia_sim.core.can_declare_with_force(0),
            "peacetime militia corps counts as declarable force");
        // Disabling levy must refuse war declaration when there are no active soldiers.
        militia_sim.core._policies[0].levy_enabled = 0;
        ST_CHECK(militia_sim.core.mobilizable_militia_quota(0) == 0 &&
            !militia_sim.core.can_declare_with_force(0),
            "disabled levy prevents peacetime militia declaration");
        MilitaryCommand denied_war; denied_war.other = handle_for(2); denied_war.longs = {9001};
        militia_sim.core.take_player_command_rejections();
        ST_CHECK(militia_sim.submit(MCMD_WAR_DECLARE, 0, denied_war), "submit refused militia war");
        ST_STEP(militia_sim, 3);
        const auto refused = militia_sim.core.take_player_command_rejections();
        ST_CHECK(!militia_sim.core.at_war(0, 2) && refused.size() == 1 &&
            std::string(refused[0].reason) == "war_no_soldiers",
            "disabled levy refuses war declaration with war_no_soldiers: at_war=" +
            std::to_string(militia_sim.core.at_war(0, 2)) + " count=" +
            std::to_string(refused.size()) + " reason=" +
            (refused.empty() ? std::string("none") : std::string(refused[0].reason)) +
            " soldiers=" + std::to_string(militia_sim.core.country_soldiers(0)) +
            " quota=" + std::to_string(militia_sim.core.mobilizable_militia_quota(0)));
        // Re-enabling levy allows war declaration and triggers wartime militia muster.
        militia_sim.core._policies[0].levy_enabled = 1;
        ST_CHECK(militia_sim.core.can_declare_with_force(0), "re-enabled levy restores declaration");
        MilitaryCommand war_cmd; war_cmd.other = handle_for(2);
        ST_CHECK(militia_sim.submit(MCMD_WAR_DECLARE, 0, war_cmd), "declare war with militia corps");
        ST_STEP(militia_sim, 6);
        ST_CHECK(militia_sim.core.at_war(0, 2) &&
            militia_sim.core.quota_heads(militia_sim.core._corps[0], 0) == 20 &&
            militia_sim.core.country_soldiers(0) > 0,
            "war declared with militia corps auto-musters soldiers");
    }
    return true;
}

// Exercise the real daily path, not a synthetic trained lot or a free army.
bool test_corps_training_and_loss(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 934), "automatic corps training fixture");
    auto &c = sim.core;
    auto &d = sim.dg;
    const int post = cell_at(5, 12);
    d.market_cell = {post, post}; d.market_good = {0, 1};
    d.market_sellable = {100000, 0}; d.market_price = {1000, 1000};
    d.cell_has_merchant[post] = 1;
    d.country_equipment_available.assign(6, 1);
    MilitaryCommand build, target, group;
    build.cell = post; build.unit_to = 0; target.value = 100;
    group.ints = {1, 40}; group.longs = {65};
    ST_CHECK(sim.submit(MCMD_STATE_BUILD, 0, build) && sim.submit(MCMD_FORCE_SET_TARGET, 0, target) &&
        sim.submit(MCMD_CORPS_CREATE, 0, group), "empty trained corps, real recruitment and posts");
    ST_STEP(sim, 25);
    auto roster = [&]() {
        int64_t count = 0;
        for (auto handle : c._corps[0].armies) {
            int slot = -1;
            if (!c.resolve_army(handle, slot)) return int64_t(-1);
            count += c._armies.cached_headcount[slot];
        }
        return count;
    };
    int64_t waiting = 0;
    for (const auto &order : c.training()) if (order.to_unit == 1 && !order.days_done) waiting += order.count;
    ST_CHECK(c._corps.size() == 1 && !roster() && waiting == 40 && c.country_soldiers(0) == 100,
        "short supply leaves exactly forty trainees at their post, no free readiness: " + std::to_string(waiting));
    {
        auto competing = sim;
        auto &school = competing.core;
        school._training.clear();
        school._corps[0].quotas = {1, 10, 2, 10};
        competing.dg.country_unlock_bits[0] = 1;
        school.lot_remove_casualties(MILITARY_LOT_GARRISON, post, 90);
        competing.dg.cell_soldiers[post] = 10;
        school.run_training(competing.dg);
        int64_t reserved = 0;
        for (const auto &o : school.training()) reserved += o.count;
        ST_CHECK(reserved == 10 && school.country_soldiers(0) == 10,
            "two training needs cannot reserve the same ten recruits twice: " + std::to_string(reserved));
    }
    const auto id = c._corps.front().id;
    d.market_sellable[1] = 10000;
    ST_STEP(sim, 26);
    const auto save = c.encode();
    Sim cold = sim;
    ST_CHECK(!c.purchase_orders().empty() && cold.core.restore(save.data(), save.size(), cold.error),
        "save while the training purchase awaits its receipt");
    bool saw_transit = false;
    for (int day = 27; day <= 50; ++day) {
        ST_STEP(sim, day); ST_STEP(cold, day);
        saw_transit |= !c._corps[0].incoming.empty();
        if (c.encode() != cold.core.encode() || c.country_soldiers(0) != 100 || sim.max_abs_reconcile)
            ST_CHECK(false, "training continuation or custody mismatch on " + std::to_string(day));
    }
    ST_CHECK(saw_transit && roster() == 40 && sim.enlist_by_cell[post] == 60 && c.training().empty(),
        "paid training goes through personnel transfer and forms a forty-person corps");
    {
        Sim edited = sim;
        MilitaryCommand change = group;
        change.other = id;
        change.ints = {1, 55};
        ST_CHECK(edited.submit(MCMD_CORPS_EDIT, 0, change), "raise trained quota without issuing army orders");
        auto strength = [&]() {
            int64_t heads = 0;
            for (auto handle : edited.core._corps.front().armies) {
                int slot = -1;
                if (!edited.core.resolve_army(handle, slot)) return int64_t(-1);
                heads += edited.core._armies.cached_headcount[slot];
            }
            return heads;
        };
        ST_STEP(edited, 51);
        ST_CHECK(strength() == 40 && !edited.core.training().empty() && edited.core.country_soldiers(0) == 100,
            "increasing the trained quota creates training demand, not ready soldiers");
        while (edited.day < 80 && edited.core._corps.front().transfers.empty()) ST_STEP(edited, edited.day + 1);
        ST_CHECK(!edited.core._corps.front().transfers.empty(), "expanded quota has an outstanding personnel transfer");
        Sim resumed = edited; // same external receipts, fresh Military authority
        resumed.core = MilitaryCore{};
        const auto in_transit = edited.core.encode();
        ST_CHECK(resumed.core.configure(make_catalog(), 934, resumed.error) && resumed.core.set_terrain(t, resumed.error) &&
            resumed.core.restore(in_transit.data(), in_transit.size(), resumed.error) && resumed.core.encode() == in_transit,
            "restore while trained replacements are travelling");
        auto duplicate = edited.core;
        auto &moves = duplicate._corps.front().transfers;
        moves.push_back(moves.front());
        const auto corrupt_transfer = duplicate.encode();
        ST_CHECK(!resumed.core.restore(corrupt_transfer.data(), corrupt_transfer.size(), resumed.error) &&
            resumed.error == "pkmi_corps_invalid" && resumed.core.encode() == in_transit,
            "duplicate transfer custody rejected without replacing the running corps");
        for (int day = int(edited.day) + 1; day <= 94; ++day) {
            if (day == 85) {
                ST_CHECK(strength() == 55 && edited.core._corps.front().armies.size() == 1, "all fifteen trained replacements arrive once");
                change.ints = {1, 20};
                ST_CHECK(edited.submit(MCMD_CORPS_EDIT, 0, change) && resumed.submit(MCMD_CORPS_EDIT, 0, change),
                    "reduce a filled quota on both timelines");
            }
            ST_STEP(edited, day); ST_STEP(resumed, day);
            if (edited.core.encode() != resumed.core.encode() || edited.core.country_soldiers(0) != 100 ||
                edited.max_abs_reconcile || resumed.max_abs_reconcile)
                ST_CHECK(false, "in-flight custody or replay mismatch on " + std::to_string(day));
        }
        ST_CHECK(strength() == 20 && edited.core._corps.front().id == id && edited.core._corps.front().transfers.empty(),
            "reduced quota returns all surplus without deleting personnel: " + std::to_string(strength()));
    }
    const auto members = c._corps[0].armies;
    const auto before_loss = c.ledger_stock_total();
    const auto returned = c._ledger_returned;
    int first_slot = -1;
    ST_CHECK(!members.empty() && c.resolve_army(members[0], first_slot) &&
        c.stock_get(MILITARY_LOT_ARMY, first_slot, 0, 0) > 0, "formation carries real stock before loss");
    {
        auto captured = c;
        const auto receiving = captured.create_army(1, post);
        const auto qty = captured.stock_get(MILITARY_LOT_ARMY, first_slot, 0, 0);
        captured.handover_army_stock(first_slot, MILITARY_LOT_ARMY, receiving, 1);
        captured.destroy_army(first_slot); captured.reconcile_ledger();
        ST_CHECK(captured.stock_get(MILITARY_LOT_ARMY, receiving, 1, 0) == qty &&
            captured.ledger_stock_total() == before_loss && captured._ledger_returned == returned &&
            !captured.report().reconcile_delta, "custody transfer does not book a second market return");
    }
    std::vector<MilitaryIntent> losses;
    for (auto handle : members) {
        int slot = -1;
        if (!c.resolve_army(handle, slot)) return false;
        c.apply_casualties(c._armies.cached_headcount[slot], slot, post, losses);
    }
    c.update_morale_org(d);
    ST_CHECK(c.country_soldiers(0) == 60 && !losses.empty() && c._corps[0].id == id &&
        c._corps[0].armies.empty() && c._corps[0].quotas == group.ints,
        "total loss removes personnel, not organization or quotas");
    for (const auto &stock : c.stocks()) if (stock.holder_kind == MILITARY_LOT_ARMY)
        ST_CHECK(false, "lost formation leaves stock bound to a recyclable slot");
    c.reconcile_ledger();
    ST_CHECK(c.ledger_stock_total() == before_loss && !c.report().reconcile_delta && c._ledger_returned == returned,
        "no supplies disappear or generate a refund on loss");
    const auto empty = c.encode();
    auto corrupt = c;
    corrupt.stock_add(MILITARY_LOT_ARMY, first_slot, 0, 0, 1);
    const auto malformed = corrupt.encode();
    ST_CHECK(!c.restore(malformed.data(), malformed.size(), sim.error) && sim.error == "pkmi_stock_army_invalid" &&
        c.encode() == empty, "reject stock attached to a freed holder without installing it");
    ST_STEP(sim, 52);
    ST_CHECK(!c.training().empty() && !roster(), "loss triggers a new training request, not instant replacements");
    ST_STEP(sim, 85);
    ST_CHECK(c._corps[0].id == id && roster() == 40 && c.country_soldiers(0) == 100 && !sim.max_abs_reconcile,
        "same organization rebuilds after real recruitment and training");
    return true;
}

// A corps is an organization, not an army spawn. Quotas never mint personnel.
bool test_corps(const MilitaryTerrainInput &t, std::string &report) {
    Sim sim;
    ST_CHECK(sim.init(t, 932), "corps fixture");
    MilitaryCommand create;
    create.ints = {0, 60, 1, 20}; create.longs = {0x6a21, 0x677f}; create.count = 1;
    ST_CHECK(sim.submit(MCMD_CORPS_TEMPLATE, 0, create), "save quota template");
    ST_STEP(sim, sim.day + 1);
    auto &rows = sim.core._corps;
    ST_CHECK(rows.size() == 1 && rows[0].is_template, "template committed");
    MilitaryCommand copy;
    copy.other = rows[0].id; copy.count = 2; copy.longs = {0x7532};
    ST_CHECK(!sim.submit(MCMD_CORPS_CREATE, 1, copy), "foreign template rejected");
    ST_CHECK(sim.submit(MCMD_CORPS_CREATE, 0, copy), "create from template without cell");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(rows.size() == 2 && rows[1].quotas == create.ints && rows[1].priority == 2 &&
        rows[1].armies.empty() && rows[1].name[0] == 0x7532, "copy is independent and starts empty");
    create.other = rows[0].id;
    create.ints = {0, 40, 0, 50};
    ST_CHECK(!sim.submit(MCMD_CORPS_EDIT, 0, create), "duplicate unit rejected");
    create.ints = {0, 30};
    ST_CHECK(sim.submit(MCMD_CORPS_EDIT, 0, create), "edit template");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(rows[1].quotas[1] == 60 && rows[0].quotas[1] == 30, "editing template cannot change corps");
    {
        Sim batch = sim;
        ST_CHECK(batch.submit(MCMD_CORPS_CREATE, 0, copy), "second corps for bulk template");
        ST_STEP(batch, batch.day + 1);
        auto &groups = batch.core._corps;
        MilitaryCommand change;
        change.other = groups[0].id; change.ints = groups[0].quotas;
        change.longs = {int64_t(groups[1].id), int64_t(groups[2].id)};
        for (auto bad : {std::vector<int64_t>{}, {2, 2}, {3, 2}, {1, 2}, {2, 404}}) {
            auto rejected = change; rejected.longs = bad;
            ST_CHECK(!batch.submit(MCMD_CORPS_APPLY_TEMPLATE, 0, rejected), "reject invalid bulk targets");
        }
        ST_CHECK(!batch.submit(MCMD_CORPS_APPLY_TEMPLATE, 1, change), "reject foreign template batch");
        groups[2].quotas = {0, 75};
        auto quoted = batch.core;
        quoted._policies[0].per_soldier_cost = 100;
        const auto before_quote = quoted.encode();
        quoted.prepare_corps_quotes();
        ST_CHECK(quoted._corps[0].quota_daily_cost == 3000 && quoted._corps[1].quota_daily_cost == 8000 &&
            quoted._corps[2].quota_daily_cost == 7500 && quoted.encode() == before_quote,
            "full quota quote uses settled cost estimate and is not continuation state");
        quoted._policies[0].per_soldier_cost = INT64_MAX;
        quoted.prepare_corps_quotes();
        ST_CHECK(quoted._corps[0].quota_daily_cost == -1, "unrepresentable quote is unavailable, not free");
        change.value = 91;
        ST_CHECK(batch.submit(MCMD_CORPS_APPLY_TEMPLATE, 0, change), "admit one bulk template");
        auto drift = batch;
        drift.core._corps[0].quotas = {0, 123};
        ST_STEP(drift, drift.day + 1);
        ST_CHECK(drift.core._corps[1].quotas[1] == 60 && drift.core._corps[2].quotas[1] == 75 &&
            drift.core.take_player_command_rejections().size() == 1, "changed quote rejects entire template batch");
        auto stale = batch;
        stale.core._corps.pop_back();
        ST_STEP(stale, stale.day + 1);
        ST_CHECK(stale.core._corps[1].quotas[1] == 60 && stale.core.take_player_command_rejections().size() == 1,
            "last missing target cannot leave a partially applied template");
        const auto bytes = batch.core.encode();
        auto cold = batch;
        ST_CHECK(cold.core.restore(bytes.data(), bytes.size(), cold.error), "restore pending batch: " + cold.error);
        auto malformed = batch;
        malformed.core._pending.back().longs = {2, 2};
        const auto corrupt = malformed.core.encode();
        ST_CHECK(!cold.core.restore(corrupt.data(), corrupt.size(), cold.error) && cold.core.encode() == bytes,
            "malformed pending batch rejected without installation");
        ST_STEP(batch, batch.day + 1); ST_STEP(cold, cold.day + 1);
        ST_CHECK(groups[1].quotas == change.ints && groups[2].quotas == change.ints && groups[1].priority == 2 &&
            groups[1].name[0] == 0x7532 && groups[1].armies.empty() && batch.core.encode() == cold.core.encode(),
            "copied quotas only; batch retains identity, priority and continuation");
    }
    {
        Sim historic = sim;
        auto &old = historic.core._corps.back();
        old.quotas = {0, 10, 2, 8};
        MilitaryCommand edit;
        edit.other = old.id;
        edit.ints = {0, 12, 2, 8};
        ST_CHECK(historic.submit(MCMD_CORPS_EDIT, 0, edit), "retain a locked historical quota when editing other lines");
        ST_STEP(historic, historic.day + 1);
        ST_CHECK(old.quotas == edit.ints, "locked quota survived execution revalidation");
        edit.ints.back() = 9;
        ST_CHECK(!historic.submit(MCMD_CORPS_EDIT, 0, edit), "cannot raise locked historical quota");
        MilitaryCommand duplicate;
        duplicate.other = old.id;
        ST_CHECK(!historic.submit(MCMD_CORPS_CREATE, 0, duplicate), "copy is not an exception to the technology gate");
        edit.ints.back() = 4;
        ST_CHECK(historic.submit(MCMD_CORPS_EDIT, 0, edit), "locked historical quota may be reduced");
        ST_STEP(historic, historic.day + 1);
        ST_CHECK(old.quotas == edit.ints, "locked quota reduction committed");
        const auto post = cell_at(5, 12);
        auto &c = historic.core;
        const auto lot = c.lot_find_or_create(MILITARY_LOT_GARRISON, post, 0, 2, 256);
        c._lots.count[lot] = historic.dg.cell_soldiers[post] = 5;
        c.run_corps_reinforcement(historic.dg);
        ST_CHECK(c._lane_intents.empty() && c._lots.count[lot] == 5, "existing trained soldiers cannot fill a locked quota");
        historic.dg.country_unlock_bits[0] = 1;
        c.run_corps_reinforcement(historic.dg);
        ST_CHECK(c._lane_intents.size() == 1 && c._lane_intents.front().count == 4 && c._lots.count[lot] == 1,
            "restoring eligibility resumes reinforcement up to the reduced quota");
    }
    auto bytes = sim.core.encode();
    MilitaryCore restored;
    std::string error;
    ST_CHECK(restored.configure(make_catalog(), 932, error) && restored.set_terrain(t, error) &&
        restored.restore(bytes.data(), bytes.size(), error) && restored.encode() == bytes &&
        restored.state_hash() == sim.core.state_hash(), "corps identity, name and quotas round trip");
    MilitaryCommand remove;
    remove.other = rows.back().id;
    ST_CHECK(sim.submit(MCMD_CORPS_REMOVE, 0, remove) && sim.submit(MCMD_CORPS_CREATE, 0, {}), "replace corps");
    ST_STEP(sim, sim.day + 1);
    ST_CHECK(rows.size() == 2 && rows.back().id > remove.other && rows.back().quotas.empty(), "IDs never reused");
    Sim pool;
    ST_CHECK(pool.init(t, 933), "corps personnel fixture");
    auto &core = pool.core;
    auto &view = pool.dg;
    const int32_t origin = cell_at(5, 12), remote = cell_at(11, 12);
    MilitaryCommand quota;
    quota.count = 2; quota.ints = {0, 5};
    ST_CHECK(pool.submit(MCMD_CORPS_CREATE, 0, quota), "priority corps");
    quota.count = 1; quota.ints = {0, 10};
    ST_CHECK(pool.submit(MCMD_CORPS_CREATE, 0, quota) && pool.submit(MCMD_CORPS_CREATE, 0, quota),
        "two equal priority corps");
    ST_STEP(pool, 1);
    auto &roster = core._corps;
    const auto lot = core.lot_find_or_create(MILITARY_LOT_GARRISON, origin, 0, 0, 256);
    core._lots.count[lot] = view.cell_soldiers[origin] = 14;
    MilitaryTrainingOrder training;
    training.id = core._next_id++; training.to_unit = 1; training.days_total = 20;
    training.cell = origin; training.country_slot = 0; training.from_unit = 0; training.count = 2;
    core._training.push_back(training);
    core.run_corps_reinforcement(view);
    ST_CHECK(core._lane_intents.size() == 3 && core._lane_intents[0].count == 5 &&
        core._lane_intents[1].count == 4 && core._lane_intents[2].count == 3 &&
        core._lots.count[lot] == 2 && core.country_soldiers(0) == 14,
        "trained pool excludes trainees, honors priority then stable remainder without creating soldiers");
    const auto in_flight = core.encode();
    ST_CHECK(restored.configure(make_catalog(), 933, error) && restored.set_terrain(t, error) &&
        restored.restore(in_flight.data(), in_flight.size(), error) && restored.encode() == in_flight &&
        restored._corps[1].incoming == roster[1].incoming, "pending batches survive restore");
    MilitaryCommand order;
    order.army = roster[1].incoming.front(); order.cell = remote;
    ST_CHECK(!pool.submit(MCMD_ARMY_MOVE, 0, order) && pool.error == "corps_managed_army",
        "a player cannot commandeer a replacement batch");
    core.run_corps_reinforcement(view);
    ST_CHECK(core._lane_intents.size() == 3 && roster[1].armies.empty(), "no repeated allocation before receipts");
    std::vector<MilitaryIntentReceipt> acks;
    for (const auto &in : core._lane_intents) {
        MilitaryIntentReceipt ack;
        ack.kind = in.kind; ack.cell = in.cell; ack.source_id = in.source_id;
        ack.ok = acks.size() < 2; ack.committed_count = ack.ok ? in.count : 0;
        acks.push_back(ack);
    }
    core._lane_intents.clear();
    core.reconcile_receipts(acks);
    ST_CHECK(core._lots.count[lot] == 5 && roster[2].incoming.empty() && core.country_soldiers(0) == 14,
        "failed embark returns original lot to garrison");
    view.cell_soldiers[origin] = 5;
    core._training[0].count = 5;
    core.run_corps_reinforcement(view);
    ST_CHECK(roster[0].armies.size() == 1 && roster[1].armies.size() == 1 && roster[2].armies.empty(),
        "receipt graduates same-cell batches exactly once");
    const auto distant = core.lot_find_or_create(MILITARY_LOT_GARRISON, remote, 0, 0, 256);
    core._lots.count[distant] = view.cell_soldiers[remote] = 30;
    core.run_corps_reinforcement(view);
    ST_CHECK(roster[0].incoming.empty() && roster[1].transfers.size() == 1 && roster[1].incoming.empty() &&
        roster[2].incoming.size() == 1 && core._lots.count[distant] == 14,
        "additional replacements have no action slot");
    const auto batch = roster[1].transfers.front().lane;
    int32_t moving = -1, lead = -1;
    ST_CHECK(!core.resolve_army(batch, moving) && core.resolve_army(roster[1].armies.front(), lead), "only the corps can act");
    auto ack = acks.front(); ack.source_id = batch; ack.committed_count = 6; ack.cell = remote;
    core.reconcile_receipts({ack});
    core.run_corps_reinforcement(view);
    const auto &transfer = roster[1].transfers.front();
    ST_CHECK(!transfer.path.empty() && transfer.path.back() == origin && transfer.cell == remote, "remote personnel take a route");
    {
        auto published = core;
        const auto before = published.encode();
        published.prepare_corps_quotes();
        const int days = published.transfer_days(transfer, 0);
        ST_CHECK(days > 0 && published._corps[1].fill_days == days + 1 && published.encode() == before,
            "forecast includes the rendezvous phase without mutating the save");
        published._armies.cell[lead] = cell_at(6, 12);
        published.prepare_corps_quotes();
        ST_CHECK(published._corps[1].fill_days == -1, "stale rendezvous cannot promise an arrival date");
    }
    core._armies.cell[lead] = cell_at(6, 12);
    core.rebuild_cell_index();
    core.run_corps_reinforcement(view);
    ST_CHECK(roster[1].transfers.size() == 1 && !transfer.path.empty() && transfer.path.back() == cell_at(6, 12) &&
        transfer.lane == batch && core.country_soldiers(0) == 44, "retargeting preserves transfer custody");
    MilitaryCommand close;
    close.op = MCMD_CORPS_REMOVE; close.country = handle_for(0); close.other = roster[1].id;
    core.apply_corps(close);
    core._lane_intents.clear();
    core.run_corps_reinforcement(view);
    ST_CHECK(roster[1].closing && roster[1].returns.size() == 1 && roster[1].transfers.size() == 1 && core.country_soldiers(0) == 44,
        "disband retains the moving batch and settled members until return receipts");
    const auto returning = core.encode();
    ST_CHECK(restored.restore(returning.data(), returning.size(), error) && restored.encode() == returning &&
        restored._corps[1].returns.size() == 1 && restored._corps[1].transfers.size() == 1, "in-flight disband survives save");
    auto rejected = roster[1].returns.front();
    MilitaryIntentReceipt reject;
    reject.kind = MILITARY_INTENT_ARMY_DISEMBARK; reject.source_id = rejected.army;
    reject.cell = rejected.cell; reject.ok = 0;
    core.reconcile_receipts({reject});
    ST_CHECK(roster[1].returns.empty() && roster[1].transfers.size() == 1 && core.country_soldiers(0) == 44 &&
        core.corps_member(rejected.army), "failed return cannot erase soldiers or dissolve their corps");
    Sim recycle;
    ST_CHECK(recycle.init(t, 936), "recycled formation fixture");
    ST_STEP(recycle, 1);
    auto &rc = recycle.core;
    const int old_slot = rc.create_army(0, origin);
    const int old_lot = rc.lot_find_or_create(MILITARY_LOT_ARMY, old_slot, 0, 0, 256);
    rc.destroy_army(old_slot);
    const int new_slot = rc.create_army(0, origin);
    const int new_lot = rc.lot_find_or_create(MILITARY_LOT_ARMY, new_slot, 0, 0, 256);
    rc._lots.count[new_lot] = 1;
    rc.refresh_army_cache(new_slot);
    ST_CHECK(old_slot == new_slot && old_lot == new_lot && rc._lots.active[new_lot] &&
        rc._armies.cached_headcount[new_slot] == 1, "reused formation must not book personnel into a dead lot");
    Sim fragments;
    ST_CHECK(fragments.init(t, 934), "fragmented national pool");
    quota.count = 1; quota.ints = {0, 5};
    ST_CHECK(fragments.submit(MCMD_CORPS_CREATE, 0, quota) && fragments.submit(MCMD_CORPS_CREATE, 0, quota),
        "equal claims against small posts");
    ST_STEP(fragments, 1);
    auto &fc = fragments.core;
    for (int cell : {origin, remote}) {
        fragments.dg.cell_owner_slot[cell] = 0;
        const int posted = fc.lot_find_or_create(MILITARY_LOT_GARRISON, cell, 0, 0, 256);
        fc._lots.count[posted] = fragments.dg.cell_soldiers[cell] = 2;
    }
    fc.run_corps_reinforcement(fragments.dg);
    ST_CHECK(fc._corps[0].incoming.size() == 1 && fc._corps[1].incoming.size() == 1 && fc.country_soldiers(0) == 4,
        "two one-person surpluses split nationally instead of repeatedly favoring the first corps");
    Sim scouting;
    ST_CHECK(scouting.init(t, 937), "scout custody fixture");
    ST_STEP(scouting, 1);
    auto &sc = scouting.core;
    sc._last_digest.cell_owner_slot[origin] = 0;
    sc._last_digest.cell_soldiers[origin] = 2;
    const int guard = sc.lot_find_or_create(MILITARY_LOT_GARRISON, origin, 0, 0, 256);
    sc._lots.count[guard] = 1;
    MilitaryCommand scout;
    scout.country = handle_for(0); scout.op = MCMD_SCOUT_CREATE; scout.cell = origin;
    ST_CHECK(sc.scout_error(scout), "a stale digest cannot send the last posted soldier away");
    sc._lots.count[guard] = 2;
    sc.apply_command(scout, 2);
    ST_CHECK(sc._lane_intents.size() == 1 && sc._lots.count[guard] == 1, "one scout boards");
    MilitaryIntentReceipt receipt;
    receipt.kind = MILITARY_INTENT_ARMY_EMBARK; receipt.cell = origin;
    receipt.source_id = sc._lane_intents.back().source_id; receipt.ok = 0;
    int slot = -1;
    sc.reconcile_receipts({receipt});
    ST_CHECK(!sc.resolve_army(receipt.source_id, slot) && sc._lots.count[guard] == 2,
        "rejected scout returns to the original post");
    sc.apply_command(scout, 3);
    receipt.source_id = sc._lane_intents.back().source_id; receipt.ok = 1; receipt.committed_count = 1;
    sc.reconcile_receipts({receipt});
    scout.op = MCMD_SCOUT_STATION; scout.army = receipt.source_id;
    sc.apply_command(scout, 4);
    ST_CHECK(sc.resolve_army(scout.army, slot) && sc.scout_error(scout) && sc._lots.count[guard] == 1,
        "scout stays in custody until the return is committed");
    const auto unloading = sc.encode();
    ST_CHECK(restored.restore(unloading.data(), unloading.size(), error) && restored.encode() == unloading,
        "pending scout return survives a cold load");
    receipt.kind = MILITARY_INTENT_ARMY_DISEMBARK; receipt.ok = 0; receipt.committed_count = 0;
    sc.reconcile_receipts({receipt});
    ST_CHECK(sc.resolve_army(scout.army, slot) && !sc.scout_error(scout), "failed return keeps a live scout");
    sc.apply_command(scout, 5);
    receipt.ok = 1; receipt.committed_count = 1;
    sc.reconcile_receipts({receipt}); restored.reconcile_receipts({receipt});
    ST_CHECK(!sc.resolve_army(scout.army, slot) && sc._lots.count[guard] == 2 && restored._lots.count[guard] == 2,
        "both timelines settle the same return exactly once");
    return true;
}
