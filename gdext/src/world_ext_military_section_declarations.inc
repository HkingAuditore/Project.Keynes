// Observer-only action preview. Build on the private frame, including skip
// days and restores when the core's last digest can be stale or absent.
static void military_publish_declarations(RuntimeMilitaryFrame &frame,
        const RuntimeCountryPodSnapshot *state, const CountryEconomySnapshot &initial) {
    const auto &core = *frame.view;
    const int32_t observer = core._exploration_observer_slot;
    const auto &owners = frame.owner_slots;
    const auto &neighbors = core.terrain().neighbors;
    if (observer < 0 || owners.empty() || neighbors.size() != owners.size() * 6 ||
            frame.published_day < 0 || frame.published_day == INT64_MAX) return;
    const auto handle = [&](int32_t slot) -> uint64_t {
        if (slot < 0) return 0;
        const size_t i = size_t(slot);
        if (!state) return i < initial.country_handles.size() ? initial.country_handles[i] : 0;
        if (i >= state->country_active.size() || !state->country_active[i] ||
                i >= state->country_generation.size()) return 0;
        return (uint64_t(state->country_generation[i]) << 32) | uint32_t(slot);
    };
    const uint64_t country = handle(observer);
    const int32_t attacker = core.country_slot_for_handle(country);
    if (attacker < 0) return;
    const auto &capitals = state ? state->capital_cell : initial.country_capital_cells;

    // Match the two-ring picker. Expand only the first exterior ring; every
    // home cell is already a seed. A shared neighbor contributes exactly once.
    std::vector<uint8_t> seen(owners.size());
    std::vector<int32_t> ring;
    struct Region { int32_t cells = 0; bool adjoining = false; };
    std::map<int32_t, Region> regions;
    auto visit = [&](size_t cell, bool first) {
        for (size_t dir = 0; dir < 6; ++dir) {
            const int32_t other = neighbors[cell * 6 + dir];
            if (other < 0 || size_t(other) >= owners.size() || owners[other] == observer || seen[other]) continue;
            seen[other] = 1;
            if (first) ring.push_back(other);
            if (owners[other] >= 0) {
                auto &region = regions[owners[other]];
                ++region.cells;
                if (first) region.adjoining = true;
            }
        }
    };
    for (size_t i = 0; i < owners.size(); ++i) if (owners[i] == observer) visit(i, true);
    for (int32_t i : ring) visit(size_t(i), false);

    // The earliest normal order executes on D+1. This is not admission: the
    // selected aim and the actual (possibly deferred) day are checked again.
    const int64_t day = frame.published_day + 1;
    const bool has_soldiers = core.country_soldiers(attacker) > 0;
    Array rows;
    for (const auto &[slot, region] : regions) {
        MilitaryCommand cmd;
        cmd.op = MCMD_WAR_DECLARE;
        cmd.country = country;
        cmd.other = handle(slot);
        cmd.effective_day = day;
        const int32_t defender = core.country_slot_for_handle(cmd.other);
        const bool fighting = core.at_war(attacker, defender);
        int64_t until = -1;
        std::string reason;
        if (!core.validate_command(cmd, reason)) {
            // Fail closed even if a new validator omits its reason.
            if (reason.empty()) reason = "war_declaration_rejected";
        } else if (fighting) {
            reason = "war_already_active";
        } else if (core.truce_active(attacker, defender, day)) {
            reason = "war_truce_active";
            for (const auto &tr : core.truces()) {
                if ((tr.slot_a == attacker && tr.slot_b == defender) ||
                        (tr.slot_b == attacker && tr.slot_a == defender)) until = std::max(until, tr.until_day);
            }
        } else if (core.are_allies(attacker, defender)) {
            reason = "war_allies";
        } else if (core.non_aggression_active(attacker, defender, day)) {
            reason = "war_non_aggression_active";
        } else if (!has_soldiers) {
            reason = "war_no_soldiers";
        }
        Dictionary row;
        row["slot"] = slot;
        row["handle"] = int64_t(cmd.other);
        row["capital_cell"] = size_t(slot) < capitals.size() ? capitals[slot] : -1;
        row["cells"] = region.cells;
        row["adjoining"] = region.adjoining;
        row["war"] = fighting;
        row["truce_until"] = until;
        row["can_declare"] = reason.empty();
        row["reason"] = String(reason.c_str());
        rows.append(row);
    }
    Dictionary publication;
    publication["country"] = int64_t(country);
    publication["published_day"] = frame.published_day;
    publication["published_revision"] = frame.revision;
    publication["rows"] = rows;
    frame.result["_declarations"] = publication;
}
