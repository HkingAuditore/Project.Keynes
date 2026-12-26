// PKMI section 29. Older schemas are refused, not migrated.
// Written after wars and policies, so both can be checked against here.
// Envoys, money and records: everything must name countries and wars that exist.
bool read_diplomacy_envoys(Reader &r, MilitaryCore &tmp) {
    tmp._next_proposal_id = r.u64();
    tmp._next_payment_id = r.u64();
    tmp._next_note_id = r.u64();
    const uint32_t proposals = r.u32();
    if (!r.ok() || !tmp._next_proposal_id || !tmp._next_payment_id || !tmp._next_note_id ||
        (tmp._next_payment_id & DIPLOMACY_PAYMENT_SOURCE) || proposals > r.section_remaining() / 54) return false;
    const auto known = [&](uint64_t a, uint64_t b) {
        return a != b && tmp.country_slot_for_handle(a) >= 0 && tmp.country_slot_for_handle(b) >= 0;
    };
    uint64_t last = 0;
    for (uint32_t i = 0; i < proposals; ++i) {
        DiplomacyProposal row;
        row.id = r.u64();
        row.kind = r.u8();
        row.join_reason = r.u8();
        row.from_handle = r.u64();
        row.to_handle = r.u64();
        row.created_day = r.i64();
        row.war_id = r.i32();
        row.amount = r.i64();
        const uint32_t ints = r.u32();
        if (!r.ok() || ints > r.section_remaining() / 4) return false;
        for (uint32_t k = 0; k < ints; ++k) row.ints.push_back(r.i32());
        const uint32_t longs = r.u32();
        if (!r.ok() || longs > r.section_remaining() / 8) return false;
        for (uint32_t k = 0; k < longs; ++k) row.longs.push_back(r.i64());
        if (!r.ok() || row.id <= last || row.id >= tmp._next_proposal_id || row.kind < DIPLO_PROPOSE_OPEN_BORDERS ||
            row.kind > DIPLO_PROPOSE_TRADE || !known(row.from_handle, row.to_handle) || row.created_day < 0 ||
            row.created_day > tmp._last_day) return false;
        last = row.id;
        const bool wartime = row.kind == DIPLO_PROPOSE_PEACE || row.kind == DIPLO_PROPOSE_CALL_TO_ARMS;
        const bool peace = row.kind == DIPLO_PROPOSE_PEACE;
        const bool trade = row.kind == DIPLO_PROPOSE_TRADE;
        const MilitaryWar *war = wartime ? tmp.find_war_const(row.war_id) : nullptr;
        const auto party = [&](uint64_t handle) { return war->attacker_handle == handle || war->defender_handle == handle; };
        if (wartime ? !war || !war->active || !party(row.from_handle) || party(row.to_handle) != peace
                    : row.war_id != -1) return false;
        if (row.kind == DIPLO_PROPOSE_CALL_TO_ARMS ? row.join_reason != WAR_JOIN_ALLY_OFFENSIVE &&
                row.join_reason != WAR_JOIN_ALLY_DEFENSIVE : row.join_reason != 0) return false;
        if ((row.kind == DIPLO_PROPOSE_GIFT) != (row.amount > 0) || row.amount < 0) return false;
        if (peace || trade) {
            if (row.ints.empty() || row.ints.size() != row.longs.size() * 3) return false;
            if (trade) {
                std::vector<DiplomacyTradeItem> decoded;
                if (!MilitaryCore::decode_trade_items(row.ints, row.longs, decoded)) return false;
            }
        } else if (!row.ints.empty() || !row.longs.empty()) {
            return false;
        }
        for (const auto &other : tmp._diplo_proposals)
            if (other.kind == row.kind && other.from_handle == row.from_handle && other.to_handle == row.to_handle &&
                other.war_id == row.war_id) return false;
        tmp._diplo_proposals.push_back(std::move(row));
    }
    const uint32_t payments = r.u32();
    if (!r.ok() || payments > r.section_remaining() / 65) return false;
    last = 0;
    for (uint32_t i = 0; i < payments; ++i) {
        DiplomacyPayment row;
        row.id = r.u64();
        row.treaty = r.u8();
        row.from_handle = r.u64();
        row.to_handle = r.u64();
        row.amount = r.i64();
        row.gain = r.i32();
        row.caller = r.i64();
        row.proposer_handle = r.u64();
        row.target_handle = r.u64();
        const uint32_t item_count = r.u32();
        if (!r.ok() || item_count > DIPLOMACY_TRADE_MAX_ITEMS || item_count > r.section_remaining() / 14) return false;
        for (uint32_t k = 0; k < item_count; ++k) {
            DiplomacyTradeItem it;
            it.kind = r.u8();
            it.side = r.u8();
            it.subject = r.i32();
            it.amount = r.i64();
            if (!r.ok() || it.kind < DIPLO_ITEM_CASH || it.kind > DIPLO_ITEM_TARIFF_CAP || it.side > 1) return false;
            row.trade_items.push_back(it);
        }
        const bool is_bundle = row.treaty == DIPLO_PAYMENT_TRADE_BUNDLE;
        const bool valid_treaty = is_bundle || row.treaty <= DIPLO_TREATY_TRADE_AGREEMENT;
        if (!r.ok() || row.id <= last || row.id >= tmp._next_payment_id || !valid_treaty ||
            !known(row.from_handle, row.to_handle) || row.amount <= 0 || row.caller < -1 ||
            (row.treaty ? row.gain != 0 : row.gain < 1 || row.gain > 20)) return false;
        if (is_bundle) {
            if (!known(row.proposer_handle, row.target_handle) || row.trade_items.empty()) return false;
        } else if (row.proposer_handle != 0 || row.target_handle != 0 || !row.trade_items.empty()) {
            return false;
        }
        last = row.id;
        tmp._diplo_payments.push_back(std::move(row));
    }
    const uint32_t notes = r.u32();
    if (!r.ok() || notes > DIPLOMACY_NOTE_CAPACITY || notes > r.section_remaining() / 42) return false;
    last = 0;
    for (uint32_t i = 0; i < notes; ++i) {
        DiplomacyNote row;
        row.id = r.u64();
        row.day = r.i64();
        row.kind = r.u8();
        row.detail = r.u8();
        row.from_handle = r.u64();
        row.to_handle = r.u64();
        row.value = r.i64();
        // A record may outlive the country it names.
        if (!r.ok() || row.id <= last || row.id >= tmp._next_note_id || row.kind < DIPLO_NOTE_SIGNED ||
            row.kind > DIPLO_NOTE_TRADE_REFUSED || row.day < 0 || row.day > tmp._last_day || !row.from_handle ||
            !row.to_handle || row.from_handle == row.to_handle) return false;
        last = row.id;
        tmp._diplo_notes.push_back(row);
    }
    return true;
}

bool read_diplomacy(Reader &r, MilitaryCore &tmp) {
    if (r.u8() != DIPLOMACY_SCHEMA) return false;
    tmp._next_coalition_id = r.u64();
    const uint32_t wars = r.u32();
    if (!r.ok() || !tmp._next_coalition_id || wars != tmp._wars.size()) return false;
    for (uint32_t i = 0; i < wars; ++i) {
        MilitaryWar *war = tmp.find_war(r.i32());
        const uint64_t coalition = r.u64();
        const int32_t lead = r.i32();
        const uint8_t reason = r.u8();
        if (!r.ok() || !war || coalition >= tmp._next_coalition_id || reason > WAR_JOIN_FORCED_REBELLION)
            return false;
        war->coalition_id = coalition;
        war->lead_war_id = lead;
        war->join_reason = reason;
    }
    const auto known = [&](uint64_t a, uint64_t b) {
        return a != b && tmp.country_slot_for_handle(a) >= 0 && tmp.country_slot_for_handle(b) >= 0;
    };
    const auto rate = [](int32_t bp) { return bp >= DIPLOMACY_TARIFF_MIN_BP && bp <= DIPLOMACY_TARIFF_MAX_BP; };
    constexpr int32_t memory = DIPLOMACY_OPINION_MAX * DIPLOMACY_DYNAMIC_SCALE;
    const uint32_t directed = r.u32();
    if (!r.ok() || directed > r.section_remaining() / 134) return false;
    tmp._diplo_directed.clear();
    for (uint32_t i = 0; i < directed; ++i) {
        DiplomacyDirectedRow row;
        row.from_handle = r.u64();
        row.to_handle = r.u64();
        row.embargo = r.u8();
        row.tariff_default_bp = r.i32();
        row.export_tariff_default_bp = r.i32();
        row.opinion_dynamic_x100 = r.i32();
        row.last_gift_day = r.i64();
        row.gift_streak = r.u8();
        row.last_envoy_day = r.i64();
        row.trade_policy_day = r.i64();
        for (int64_t &day : row.refused_until) day = r.i64();
        row.trade_refused_until = r.i64();
        row.embargo_lift_lock_until = r.i64();
        row.tariff_lock_until = r.i64();
        row.tariff_lock_max_bp = r.i32();
        const uint32_t goods = r.u32();
        if (!r.ok() || goods > r.section_remaining() / 12 || !known(row.from_handle, row.to_handle) ||
            row.embargo > 1 || !rate(row.tariff_default_bp) || !rate(row.export_tariff_default_bp) ||
            !rate(row.tariff_lock_max_bp) ||
            row.opinion_dynamic_x100 < -memory || row.opinion_dynamic_x100 > memory ||
            row.last_gift_day < -1 || row.last_envoy_day < -1 || row.trade_policy_day < -1 || row.gift_streak > 5 ||
            row.trade_refused_until < -1 || row.embargo_lift_lock_until < -1 || row.tariff_lock_until < -1 ||
            (row.last_gift_day < 0) != (row.gift_streak == 0) ||
            std::any_of(std::begin(row.refused_until), std::end(row.refused_until),
                [](int64_t day) { return day < -1; })) return false;
        const auto opt_rate = [&](int32_t bp) { return bp == DIPLOMACY_TARIFF_UNSET || rate(bp); };
        for (uint32_t g = 0; g < goods; ++g) {
            const int32_t good = r.i32();
            const int32_t imp_bp = r.i32();
            const int32_t exp_bp = r.i32();
            if (good < 0 || !opt_rate(imp_bp) || !opt_rate(exp_bp) ||
                (imp_bp == DIPLOMACY_TARIFF_UNSET && exp_bp == DIPLOMACY_TARIFF_UNSET) ||
                (g && good <= row.good_tariffs.back().good_id)) return false;
            row.good_tariffs.push_back({good, imp_bp, exp_bp});
        }
        // Strict order also rules out a duplicate pair.
        if (i) {
            const auto &last = tmp._diplo_directed.back();
            if (last.from_handle > row.from_handle ||
                (last.from_handle == row.from_handle && last.to_handle >= row.to_handle)) return false;
        }
        tmp._diplo_directed.push_back(std::move(row));
    }
    const uint32_t treaties = r.u32();
    if (!r.ok() || treaties > r.section_remaining() / 101) return false;
    tmp._diplo_treaties.clear();
    for (uint32_t i = 0; i < treaties; ++i) {
        DiplomacyTreatyRow row;
        row.handle_a = r.u64();
        row.handle_b = r.u64();
        row.open_borders = r.u8();
        row.open_borders_since = r.i64();
        row.open_borders_withdrawal_until = r.i64();
        row.non_aggression = r.u8();
        row.non_aggression_until = r.i64();
        row.nap_cooldown_until = r.i64();
        row.alliance = r.u8();
        row.alliance_since = r.i64();
        row.alliance_cooldown_until = r.i64();
        row.defensive_pact = r.u8();
        row.defensive_pact_since = r.i64();
        row.defensive_pact_cooldown_until = r.i64();
        row.trade_agreement = r.u8();
        row.trade_agreement_until = r.i64();
        row.trade_agreement_cooldown_until = r.i64();
        if (!r.ok() || row.handle_a >= row.handle_b || !known(row.handle_a, row.handle_b) ||
            row.open_borders > 1 || row.non_aggression > 1 || row.alliance > 1 ||
            row.defensive_pact > 1 || row.trade_agreement > 1) return false;
        for (int64_t date : {row.open_borders_since, row.open_borders_withdrawal_until, row.non_aggression_until,
                row.nap_cooldown_until, row.alliance_since, row.alliance_cooldown_until,
                row.defensive_pact_since, row.defensive_pact_cooldown_until,
                row.trade_agreement_until, row.trade_agreement_cooldown_until})
            if (date < -1) return false;
        // A country cannot be an ally and still be cooling off from leaving.
        if (row.alliance && row.alliance_cooldown_until >= 0) return false;
        if (row.defensive_pact && row.defensive_pact_cooldown_until >= 0) return false;
        if (i) {
            const auto &last = tmp._diplo_treaties.back();
            if (last.handle_a > row.handle_a ||
                (last.handle_a == row.handle_a && last.handle_b >= row.handle_b)) return false;
        }
        tmp._diplo_treaties.push_back(row);
    }
    const uint32_t reps = r.u32();
    if (!r.ok() || reps > r.section_remaining() / 12) return false;
    tmp._diplo_reputations.clear();
    constexpr int32_t rep_lim = DIPLOMACY_REPUTATION_MAX * DIPLOMACY_DYNAMIC_SCALE;
    for (uint32_t i = 0; i < reps; ++i) {
        DiplomacyCountryReputation row;
        row.handle = r.u64();
        row.reputation_x100 = r.i32();
        if (!r.ok() || tmp.country_slot_for_handle(row.handle) < 0 ||
            row.reputation_x100 < -rep_lim || row.reputation_x100 > rep_lim) return false;
        if (i && tmp._diplo_reputations.back().handle >= row.handle) return false;
        tmp._diplo_reputations.push_back(row);
    }
    if (!read_diplomacy_envoys(r, tmp)) return false;
    ++tmp._diplomacy_revision;
    return r.ok() && r.section_remaining() == 0;
}
