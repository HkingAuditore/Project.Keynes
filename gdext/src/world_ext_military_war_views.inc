    // ---- wars ----
    Array wars;
    std::map<int32_t, int> war_rows;
    for (const MilitaryWar &war : core->wars()) {
        if (!war.active) continue;
        if (war.attacker_slot != slot && war.defender_slot != slot) continue;
        const bool attacker = war.attacker_slot == slot;
        const int32_t sign = attacker ? 1 : -1;
        const int64_t our_losses = attacker ? war.attacker_losses : war.defender_losses;
        const int64_t their_losses = attacker ? war.defender_losses : war.attacker_losses;
        const int32_t score = static_cast<int32_t>(core->war_score(war.id, slot));
        Dictionary score_parts;
        score_parts["battle"] = static_cast<int64_t>(war.score_battle_q16 * sign);
        score_parts["occupation"] = static_cast<int64_t>(war.score_occupation_q16 * sign);
        score_parts["casualties"] = static_cast<int64_t>(war.score_casualties_q16() * sign);
        Dictionary row;
        row["strategy"] = int32_t(war.strategy[attacker ? 0 : 1]);
        row["war_id"] = static_cast<int64_t>(war.id);
        row["attacker_slot"] = static_cast<int64_t>(war.attacker_slot);
        row["defender_slot"] = static_cast<int64_t>(war.defender_slot);
        row["start_day"] = war.start_day;
        row["score_q16"] = static_cast<int64_t>(score);
        row["score_parts"] = score_parts;
        row["archived_battle_q16"] = static_cast<int64_t>(war.archived_battle_q16 * sign);
        row["archived_occupation_q16"] = static_cast<int64_t>(war.archived_occupation_q16 * sign);
        row["global_occupation_q16"] = static_cast<int64_t>(war.global_occupation_q16 * sign);
        row["casualty_baseline"] = war.casualty_baseline;
        const auto &aim = war.aims[attacker ? 0 : 1];
        row["aim"] = int32_t(aim.kind);
        row["aim_value"] = aim.value;
        row["aim_progress_bp"] = aim.progress_bp;
        row["aim_obsolete"] = aim.obsolete;
        row["recommended_front"] = int64_t(aim.suggested_front);
        Dictionary term;
        term["kind"] = "white";
        if (aim.draft_ready) {
            if (aim.kind == MPEACE_CEDE_CELL) { term["kind"] = "cede"; term["cell"] = aim.value; }
            if (aim.kind == MPEACE_LUMP_SUM) { term["kind"] = "lump_sum"; term["amount"] = aim.value; }
            if (aim.kind == MPEACE_ANNEX) term["kind"] = "annex";
        }
        row["recommended_term"] = term;
        row["attacker_losses"] = war.attacker_losses;
        row["defender_losses"] = war.defender_losses;
        row["fully_occupied"] = (attacker ? war.fully_occupied_since_b
                                         : war.fully_occupied_since_a) >= 0;
        row["coalition_id"] = static_cast<int64_t>(war.coalition_id);
        row["lead_war_id"] = static_cast<int64_t>(war.lead_war_id);
        row["join_reason"] = static_cast<int32_t>(war.join_reason);
        row["coalition_size"] = int64_t(std::count_if(core->wars().begin(), core->wars().end(),
            [&](const MilitaryWar &w) { return w.active && w.coalition_id == war.coalition_id; }));
        if (const DiplomacyProposal *incoming = core->peace_offer(war.id, static_cast<uint64_t>(country))) {
            row["incoming_offer"] = pack_incoming_peace_offer(*core, *incoming);
        }
        war_rows.emplace(war.id, 0);
        wars.push_back(row);
    }
    // Keep recent rows per war, not a shared cut of the global event stream.
    // Both identity and score confirmation come from the same pinned frame.
    Array log;
    if (!war_rows.empty()) {
        const auto events = core->events_after(0, MILITARY_EVENT_RING_CAPACITY);
        for (auto it = events.rbegin(); it != events.rend(); ++it) {
            const auto &e = *it;
            auto active = war_rows.find(e.war_id);
            if (active == war_rows.end() || active->second >= 8) continue;
            if (e.type != MILITARY_EVENT_BATTLE_RESOLVED && e.type != MILITARY_EVENT_CELL_CONTROL_CHANGED &&
                e.type != MILITARY_EVENT_ARMY_DESTROYED && e.type != MILITARY_EVENT_CONVOY_INTERCEPTED) continue;
            ++active->second;
            Dictionary item;
            item["id"] = int64_t(e.id); item["day"] = e.day; item["war_id"] = e.war_id;
            item["cell"] = e.cell; item["type"] = int32_t(e.type); item["value"] = e.value;
            item["i0"] = int64_t(e.i0); item["i1"] = int64_t(e.i1);
            if (e.type == MILITARY_EVENT_BATTLE_RESOLVED) {
                const auto &scores = core->battle_log();
                item["scored_battle"] = std::any_of(scores.begin(), scores.end(), [&](const auto &b) {
                    return b.war_id == e.war_id && b.day == e.day && b.cell == e.cell &&
                        b.winner_slot == int32_t(e.i0) && b.loser_slot == int32_t(e.i1);
                });
            }
            log.push_back(item);
        }
    }
    out["war_events"] = log;
    out["wars"] = wars;
    out["war_summaries"] = campaign_summaries(*core, uint64_t(country));
    out["wars_active"] = static_cast<int64_t>(wars.size());
    publish_military_contacts(*core, out, slot);
