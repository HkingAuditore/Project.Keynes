// Format a standing enemy peace proposal for MilitaryPeaceWindow review.
static Dictionary pack_incoming_peace_offer(const MilitaryCore &core, const DiplomacyProposal &offer) {
    Dictionary out;
    out["proposal_id"] = static_cast<int64_t>(offer.id);
    out["from_handle"] = static_cast<int64_t>(offer.from_handle);
    out["from_slot"] = static_cast<int64_t>(core.country_slot_for_handle(offer.from_handle));
    out["created_day"] = offer.created_day;
    Array terms;
    const size_t count = offer.ints.size() / 3;
    for (size_t i = 0; i < count; ++i) {
        const int32_t kind = offer.ints[i * 3 + 0];
        const int32_t subject = offer.ints[i * 3 + 1];
        const int64_t amount = i < offer.longs.size() ? offer.longs[i] : 0;
        Dictionary term;
        switch (kind) {
            case MPEACE_WHITE:
                term["kind"] = "white";
                break;
            case MPEACE_CEDE_CELL:
                term["kind"] = "cede";
                term["cell"] = static_cast<int64_t>(subject);
                break;
            case MPEACE_ANNEX:
                term["kind"] = "annex";
                break;
            case MPEACE_LUMP_SUM:
                term["kind"] = "lump_sum";
                term["amount"] = static_cast<double>(amount) / static_cast<double>(MILITARY_MONEY_SCALE);
                break;
            case MPEACE_INSTALLMENTS:
                term["kind"] = "installments";
                term["n"] = static_cast<int64_t>(subject);
                term["amount"] = static_cast<double>(amount) / static_cast<double>(MILITARY_MONEY_SCALE);
                break;
            case MPEACE_GOODS:
                term["kind"] = "goods";
                term["good"] = static_cast<int64_t>(subject);
                term["amount"] = static_cast<double>(amount) / static_cast<double>(MILITARY_GOODS_SCALE);
                break;
            case MPEACE_RETURN_OCCUPATION:
                term["kind"] = "return";
                term["cell"] = static_cast<int64_t>(subject);
                break;
            default:
                continue;
        }
        terms.push_back(term);
    }
    out["terms"] = terms;
    return out;
}

// Relations of one country with every other, read from the published copy.
static void publish_diplomacy_views(const MilitaryCore &core, Dictionary &out, int32_t slot,
        int64_t published_day) {
    // ---- bilateral diplomacy & opinion view (other_slot -> Dictionary) ----
    Dictionary diplomacy;
    const MilitaryWorldDigest &view_digest = core._last_digest;
    const int64_t view_day = std::max<int64_t>({0, core.last_day(), published_day});
    const auto neighbours = core.neighbour_slots(slot, view_digest);
    const int32_t n_slots = static_cast<int32_t>(core._policy_handle.size());
    // Each dossier includes the target's own partners, including the observer.
    std::vector<Dictionary> partners(n_slots);
    for (const auto &treaty : core.diplomacy_treaties()) {
        const int32_t a = core.country_slot_for_handle(treaty.handle_a);
        const int32_t b = core.country_slot_for_handle(treaty.handle_b);
        if (a < 0 || b < 0 || a >= n_slots || b >= n_slots || a == b) continue;
        Array kinds;
        for (const auto kind : {DIPLO_TREATY_OPEN_BORDERS, DIPLO_TREATY_NON_AGGRESSION,
                                DIPLO_TREATY_ALLIANCE, DIPLO_TREATY_DEFENSIVE_PACT,
                                DIPLO_TREATY_TRADE_AGREEMENT}) {
            if (core.treaty_in_force(a, b, kind, view_day)) kinds.push_back(int64_t(kind));
        }
        if (kinds.is_empty()) continue;
        partners[a][b] = kinds;
        partners[b][a] = kinds;
    }
    auto pack_accept = [&](int32_t other_slot, uint8_t kind) {
        const bool standing = core.treaty_in_force(slot, other_slot, kind, view_day);
        const bool renew = standing && core.treaty_renewable(slot, other_slot, kind, view_day);
        const bool lift = kind != DIPLO_TREATY_NON_AGGRESSION && core.any_embargo_between(slot, other_slot);
        const auto ev = core.evaluate_treaty_acceptance(slot, other_slot, kind, view_digest, &neighbours, lift);
        Dictionary d;
        d["renew"] = renew;
        d["accepted"] = ev.accepted;
        d["score"] = static_cast<int64_t>(ev.score);
        d["threshold"] = static_cast<int64_t>(ev.threshold);
        d["reason"] = String(ev.primary_reason);
        Dictionary factors;
        for (const DiplomacyFactor &factor : ev.factors) factors[String(factor.code)] = factor.delta;
        d["factors"] = factors;
        if (!standing || renew) {
            std::vector<DiplomacyTradeItem> items = {{DIPLO_ITEM_TREATY, 0, kind, 0}};
            if (lift && core.has_embargo(slot, other_slot)) items.push_back({DIPLO_ITEM_LIFT_EMBARGO, 0, 0, 0});
            if (lift && core.has_embargo(other_slot, slot)) items.push_back({DIPLO_ITEM_LIFT_EMBARGO, 1, 0, 0});
            const auto quote = core.evaluate_trade_offer(slot, other_slot, items, view_digest, &neighbours);
            const bool human = core.human_country(other_slot);
            d["accepted"] = quote.valid && !lift && (human || quote.accepted);
            d["negotiable"] = quote.valid && (human || quote.accepted || quote.cash_to_balance > 0);
            d["lift_embargo"] = lift;
            d["cash_to_balance"] = human ? int64_t(0) : quote.cash_to_balance;
            d["reason"] = String(quote.reason);
        }
        return d;
    };
    std::map<uint64_t, Array> history;
    const uint64_t us = core.country_handle_for_slot(slot);
    for (auto note = core._diplo_notes.rbegin(); note != core._diplo_notes.rend(); ++note) {
        if (note->from_handle != us && note->to_handle != us) continue;
        Array &rows = history[note->from_handle == us ? note->to_handle : note->from_handle];
        if (rows.size() >= 12 || note->kind == DIPLO_NOTE_EXPIRING) continue;
        Dictionary row;
        row["day"] = note->day;
        row["kind"] = int32_t(note->kind);
        row["detail"] = int32_t(note->detail);
        row["ours"] = note->from_handle == us;
        row["value"] = note->value;
        rows.push_back(row);
    }
    std::map<uint64_t, Array> envoys;
    for (const DiplomacyProposal &proposal : core._diplo_proposals)
        if (proposal.to_handle == us) envoys[proposal.from_handle].push_back(int64_t(proposal.id));
    for (int32_t other = 0; other < n_slots; ++other) {
        if (other == slot) continue;
        const uint64_t other_h = core.country_handle_for_slot(other);
        if (!other_h) continue;
        const DiplomacyOpinionBreakdown their_op = core.compute_opinion(other, slot, view_digest, &neighbours);
        const DiplomacyOpinionBreakdown our_op = core.compute_opinion(slot, other, view_digest, &neighbours);
        Dictionary breakdown;
        breakdown["base_affinity"] = static_cast<int64_t>(their_op.base_affinity);
        breakdown["border_friction"] = static_cast<int64_t>(their_op.border_friction);
        breakdown["power_balance"] = static_cast<int64_t>(their_op.power_balance);
        breakdown["common_enemies"] = static_cast<int64_t>(their_op.common_enemies);
        breakdown["common_allies"] = static_cast<int64_t>(their_op.common_allies);
        breakdown["treaty_bonus"] = static_cast<int64_t>(their_op.treaty_bonus);
        breakdown["trade_and_tariff"] = static_cast<int64_t>(their_op.trade_and_tariff);
        breakdown["war_and_truce"] = static_cast<int64_t>(their_op.war_and_truce);
        breakdown["dynamic_events"] = static_cast<int64_t>(their_op.dynamic_events);
        Dictionary goods_map;
        Dictionary export_goods_map;
        for (const DiplomacyGoodTariff &g : core.bilateral_good_tariffs(slot, other)) {
            if (g.import_mult_bp != DIPLOMACY_TARIFF_UNSET) {
                goods_map[static_cast<int64_t>(g.good_id)] = static_cast<int64_t>(g.import_mult_bp);
            }
            if (g.export_mult_bp != DIPLOMACY_TARIFF_UNSET) {
                export_goods_map[static_cast<int64_t>(g.good_id)] = static_cast<int64_t>(g.export_mult_bp);
            }
        }
        Dictionary entry;
        entry["handle"] = static_cast<int64_t>(other_h);
        entry["opinion"] = static_cast<int64_t>(their_op.total);
        entry["our_opinion"] = static_cast<int64_t>(our_op.total);
        entry["opinion_breakdown"] = breakdown;
        entry["open_borders"] = core.has_open_borders(slot, other);
        entry["non_aggression"] = core.nap_treaty_active(slot, other, view_day);
        entry["non_aggression_until"] = core.non_aggression_until(slot, other);
        entry["nap_cooldown_until"] = core.nap_cooldown_until(slot, other);
        entry["alliance_cooldown_until"] = core.alliance_cooldown_until(slot, other);
        entry["defensive_pact"] = core.has_defensive_pact(slot, other);
        entry["defensive_pact_cooldown_until"] = core.defensive_pact_cooldown_until(slot, other);
        entry["trade_agreement"] = core.has_trade_agreement(slot, other, view_day);
        entry["trade_agreement_until"] = core.trade_agreement_until(slot, other);
        entry["trade_agreement_cooldown_until"] = core.trade_agreement_cooldown_until(slot, other);
        entry["reputation"] = static_cast<int64_t>(core.country_reputation(us));
        entry["their_reputation"] = static_cast<int64_t>(core.country_reputation(other_h));
        const DiplomacyDirectedRow *us_dir = core.find_diplo_directed(us, other_h);
        const DiplomacyDirectedRow *them_dir = core.find_diplo_directed(other_h, us);
        entry["embargo_lift_lock_until"] = us_dir ? us_dir->embargo_lift_lock_until : int64_t(-1);
        entry["tariff_lock_until"] = us_dir ? us_dir->tariff_lock_until : int64_t(-1);
        entry["tariff_lock_max_bp"] = static_cast<int64_t>(us_dir ? us_dir->tariff_lock_max_bp : DIPLOMACY_TARIFF_MAX_BP);
        entry["their_embargo_lift_lock_until"] = them_dir ? them_dir->embargo_lift_lock_until : int64_t(-1);
        entry["their_tariff_lock_until"] = them_dir ? them_dir->tariff_lock_until : int64_t(-1);
        entry["their_tariff_lock_max_bp"] = static_cast<int64_t>(them_dir ? them_dir->tariff_lock_max_bp : DIPLOMACY_TARIFF_MAX_BP);
        // An order given now executes tomorrow at the earliest.
        const auto war = core.war_eligibility(slot, other, view_day + 1);
        entry["war_reason"] = String(war.reason());
        entry["war_blocked_until"] = war.until_day;
        entry["alliance"] = core.are_allies(slot, other);
        entry["embargo_by_us"] = core.has_embargo(slot, other);
        entry["embargo_by_them"] = core.has_embargo(other, slot);
        entry["tariff_default_bp"] = static_cast<int64_t>(core.bilateral_tariff_default_bp(slot, other));
        entry["export_tariff_default_bp"] = static_cast<int64_t>(core.bilateral_export_tariff_default_bp(slot, other));
        entry["their_tariff_default_bp"] = static_cast<int64_t>(core.bilateral_tariff_default_bp(other, slot));
        entry["their_export_tariff_default_bp"] = static_cast<int64_t>(core.bilateral_export_tariff_default_bp(other, slot));
        entry["tariff_goods"] = goods_map;
        entry["export_tariff_goods"] = export_goods_map;
        Array allies, attacking_allies, gift_costs, gift_gains;
        for (const auto &[ally, defensive] : core.war_call_candidates(slot, other, view_day + 1))
            (defensive ? allies : attacking_allies).push_back(ally);
        entry["attacking_ally_slots"] = attacking_allies;
        for (int32_t tier = 0; tier < 3; ++tier) {
            const int64_t cost = core.gift_cost(slot, other, tier);
            gift_costs.push_back(cost);
            gift_gains.push_back(core.gift_gain(slot, other, cost, view_day));
        }
        const char *gift_reason = core.gift_block_reason(slot, other, core.gift_cost(slot, other, 0));
        entry["ally_slots"] = allies;
        entry["treaty_partners"] = partners[other];
        entry["gift_costs"] = gift_costs;
        entry["gift_opinion"] = gift_gains;
        entry["gift_reason"] = String(gift_reason ? gift_reason : "");
        entry["renewal_days"] = DIPLOMACY_RENEWAL_DAYS;
        entry["treasury"] = core.last_country_cash(slot);
        entry["envoys"] = envoys[other_h].size();
        entry["envoy_ids"] = envoys[other_h];
        entry["history"] = history[other_h];
        entry["accept_open_borders"] = pack_accept(other, DIPLO_TREATY_OPEN_BORDERS);
        entry["accept_non_aggression"] = pack_accept(other, DIPLO_TREATY_NON_AGGRESSION);
        entry["accept_alliance"] = pack_accept(other, DIPLO_TREATY_ALLIANCE);
        entry["accept_defensive_pact"] = pack_accept(other, DIPLO_TREATY_DEFENSIVE_PACT);
        entry["accept_trade_agreement"] = pack_accept(other, DIPLO_TREATY_TRADE_AGREEMENT);
        diplomacy[static_cast<int64_t>(other)] = entry;
    }
    out["diplomacy"] = diplomacy;
    out["diplomacy_reputation"] = static_cast<int64_t>(core.country_reputation(us));
}
