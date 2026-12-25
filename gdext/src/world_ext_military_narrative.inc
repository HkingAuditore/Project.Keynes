// What the event system may read of Military's committed state. Every number an
// envoy event shows comes from here; narrative keeps no copy of the bargain.
void sample_narrative_military_country(const MilitaryCore &core, NarrativeCountryView &out) {
    const int32_t slot = core.country_slot_for_handle(out.handle);
    if (slot < 0) return;
    out.military_available = true;
    out.soldiers = core.country_soldiers(slot);
    const auto &armies = core.armies();
    for (size_t army = 0; army < armies.active.size(); ++army)
        if (armies.active[army] && armies.owner_slot[army] == slot)
            out.soldiers_in_armies += armies.cached_headcount[army];
    for (const auto &war : core.wars()) {
        if (war.attacker_handle != out.handle && war.defender_handle != out.handle) continue;
        out.wars.push_back(war.id);
        if (!war.active) continue;
        const int32_t score = static_cast<int32_t>(war.score_q16());
        ++out.war_count;
        out.war_score = std::min<int64_t>(out.war_score, war.attacker_slot == slot ? score : -score);
        out.war_losses += war.attacker_losses + war.defender_losses;
    }
    out.at_war = out.war_count > 0;
}

void sample_narrative_diplomacy(const MilitaryCore &core, NarrativeCountryView &out) {
    const int32_t slot = core.country_slot_for_handle(out.handle);
    if (slot < 0) return;
    auto &view = out.diplomacy;
    const int64_t day = core.last_day();
    for (const DiplomacyProposal &row : core._diplo_proposals) {
        const int32_t from = core.country_slot_for_handle(row.from_handle);
        if (row.to_handle != out.handle || from < 0) continue;
        NarrativeEnvoy envoy;
        envoy.proposal = row.id;
        envoy.from = row.from_handle;
        envoy.kind = row.kind;
        envoy.war = row.war_id;
        envoy.defensive = row.join_reason == WAR_JOIN_ALLY_DEFENSIVE;
        envoy.opinion = core.compute_opinion(slot, from, core._last_digest).total;
        envoy.amount = row.amount;
        envoy.terms = row.ints;
        envoy.term_amounts = row.longs;
        for (const MilitaryWar &war : core._wars) {
            if (!war.active || (war.attacker_handle != row.from_handle && war.defender_handle != row.from_handle)) continue;
            const uint64_t enemy = war.attacker_handle == row.from_handle ? war.defender_handle : war.attacker_handle;
            envoy.enemies.push_back(enemy);
            if (war.id == row.war_id) envoy.enemy = enemy;
        }
        switch (row.kind) {
            case DIPLO_PROPOSE_OPEN_BORDERS: envoy.goodwill = 5; break;
            case DIPLO_PROPOSE_NON_AGGRESSION:
                envoy.goodwill = 10;
                envoy.days = DIPLOMACY_NON_AGGRESSION_DAYS;
                break;
            case DIPLO_PROPOSE_ALLIANCE: envoy.goodwill = 15; break;
            case DIPLO_PROPOSE_DEFENSIVE_PACT: envoy.goodwill = 12; break;
            case DIPLO_PROPOSE_TRADE_AGREEMENT:
                envoy.goodwill = 10;
                envoy.days = DIPLOMACY_TRADE_AGREEMENT_DAYS;
                break;
            case DIPLO_PROPOSE_TRADE: envoy.goodwill = 5; break;
            case DIPLO_PROPOSE_GIFT: envoy.goodwill = core.gift_gain(from, slot, row.amount, day); break;
            case DIPLO_PROPOSE_PEACE: envoy.goodwill = 10; envoy.days = 365; break;
            case DIPLO_PROPOSE_CALL_TO_ARMS:
                envoy.goodwill = -25;
                envoy.penalty = envoy.defensive ? 40 : 15;
                envoy.days = DIPLOMACY_ALLIANCE_COOLDOWN_DAYS;
                break;
        }
        view.envoys.push_back(std::move(envoy));
    }
    for (const DiplomacyNote &note : core._diplo_notes)
        if (note.from_handle == out.handle || note.to_handle == out.handle)
            view.notes.push_back({note.id, note.from_handle, note.to_handle, note.kind, note.detail, note.value});
    for (const DiplomacyTreatyRow &row : core._diplo_treaties) {
        if (row.handle_a != out.handle && row.handle_b != out.handle) continue;
        if (row.non_aggression && row.non_aggression_until > day &&
            row.non_aggression_until - day <= DIPLOMACY_RENEWAL_DAYS)
            view.renewable.emplace_back(row.handle_a == out.handle ? row.handle_b : row.handle_a, row.non_aggression_until);
    }
    for (const MilitaryWar &war : core._wars)
        view.wars.push_back({war.id, war.attacker_slot, war.defender_slot});
}

// The player's answer, or the news that an envoy left unanswered.
bool NativeMilitaryRuntime::submit_diplomacy_reply(uint64_t player, const NarrativeDiplomacyReply &reply, int64_t day) {
    if (!reply.proposal && reply.answer != 1) return true; // a pact left to run out needs no order
    MilitaryCommand command;
    command.op = reply.proposal ? MCMD_DIPLOMACY_RESPOND : MCMD_DIPLOMACY_NON_AGGRESSION;
    command.country = player;
    command.other = reply.proposal ? reply.proposal : reply.from;
    command.army = reply.proposal ? reply.from : 0;
    command.value = reply.proposal ? reply.kind : 0;
    command.count = reply.answer;
    command.effective_day = day;
    std::string error;
    if (submit(std::move(command), error)) return true;
    log_error("diplomacy reply: %s", error.c_str());
    return false;
}
