namespace {
// Day-local identities must be captured before movement: a destroyed army may
// already have left the roster by settlement, and contact geometry may change.
struct FrontJournal {
    using Sample = MilitaryFront::Day;
    struct Assignment { uint64_t front, country; size_t group; };
    std::map<uint64_t, Assignment> members;
    std::map<uint64_t, Sample> rows;
    size_t start;
    FrontJournal(const MilitaryCore &core, size_t begin) : start(begin) {
        for (size_t i = 0; i < core._corps.size(); ++i) {
            const auto &group = core._corps[i];
            if (group.is_template) continue;
            const auto front = group.closing || group.recalling ? 0 : group.front;
            for (auto handle : group.armies) members.emplace(handle, Assignment{front, group.country, i});
            for (auto handle : group.incoming) members.emplace(handle, Assignment{0, group.country, i});
        }
    }
    // Only the movement + engagement range: exclude treaty transfers, ordinary
    // disembarkation, and losses outside deployed army lanes. Do not infer
    // casualties from changes in headcount or double count the battle log.
    void settle(MilitaryCore &core, const std::vector<MilitaryIntent> &intents, size_t engagement_begin) {
        if (members.empty() && core._fronts.empty()) return;
        using Change = std::tuple<uint64_t, uint64_t, int32_t>;
        std::map<Change, int> captures;
        std::map<uint64_t, int64_t> losses, attrition;
        for (size_t i = start; i < intents.size(); ++i) {
            const auto &intent = intents[i];
            if (intent.kind == MILITARY_INTENT_CASUALTY && intent.count > 0) {
                const auto it = members.find(intent.source_id);
                if (it != members.end() && it->second.country == intent.country_a) {
                    losses[intent.source_id] += intent.count;
                    if (i < engagement_begin) attrition[intent.source_id] += intent.count;
                    else if (it->second.front)
                        core._report.combat_debits.emplace_back(i, core._corps[it->second.group].id);
                }
            } else if (intent.kind == MILITARY_INTENT_CONTROL_OBSERVED &&
                       intent.country_a != intent.country_b) {
                ++captures[{intent.country_a, intent.country_b, intent.cell}];
            }
        }
        for (const auto &[handle, count] : losses) {
            const auto &member = members.at(handle);
            auto &group = core._corps[member.group];
            MilitaryCampaignAccount::credit(group.sample(core.last_day()).lost, count);
            if (!member.front) continue;
            const auto line = std::lower_bound(core._fronts.begin(), core._fronts.end(), member.front,
                [](const auto &f, uint64_t id) { return f.id < id; });
            if (line == core._fronts.end() || line->id != member.front) continue;
            auto *war = core.find_war(line->war);
            if (!war) continue;
            const int side = war->attacker_handle == member.country ? 0 : 1;
            rows[line->id].side[side].losses += count;
            // Combat is already attributed at the engagement, even for non-corps defenders.
            MilitaryCampaignAccount::credit(war->account[side].losses, attrition[handle]);
        }
        // Several adjacent edges can end at the same cell. Consume a transfer
        // once, not once per edge. Never assign by geographical proximity.
        for (const auto &line : core._fronts) {
            if (captures.empty()) break;
            const auto *war = core.find_war_const(line.war);
            if (!war || line.last_contact < core.last_day() - 1) continue;
            auto take = [&](uint64_t from, uint64_t to, int cell, int sign) {
                auto it = captures.find({from, to, cell});
                if (it == captures.end()) return;
                rows[line.id].control += it->second * sign;
                captures.erase(it);
            };
            for (auto edge : line.edges) {
                take(war->defender_handle, war->attacker_handle, core.terrain().neighbors[edge], 1);
                take(war->attacker_handle, war->defender_handle, int(edge / 6), -1);
            }
        }
    }
    // Attribute combat casualties emitted after run_engagements (e.g. front skirmishes & pitched battles).
    void settle_post_war_casualties(MilitaryCore &core, const std::vector<MilitaryIntent> &intents, size_t from) {
        if (members.empty() || from >= intents.size()) return;
        std::map<uint64_t, int64_t> losses;
        for (size_t i = from; i < intents.size(); ++i) {
            const auto &intent = intents[i];
            if (intent.kind != MILITARY_INTENT_CASUALTY || intent.count <= 0) continue;
            const auto it = members.find(intent.source_id);
            if (it == members.end() || it->second.country != intent.country_a) continue;
            losses[intent.source_id] += intent.count;
            if (it->second.front) core._report.combat_debits.emplace_back(i, core._corps[it->second.group].id);
        }
        for (const auto &[handle, count] : losses) {
            const auto &member = members.at(handle);
            auto &group = core._corps[member.group];
            MilitaryCampaignAccount::credit(group.sample(core.last_day()).lost, count);
            if (!member.front) continue;
            const auto line = std::lower_bound(core._fronts.begin(), core._fronts.end(), member.front,
                [](const auto &f, uint64_t id) { return f.id < id; });
            if (line == core._fronts.end() || line->id != member.front) continue;
            const auto *war = core.find_war_const(line->war);
            if (!war) continue;
            const int side = war->attacker_handle == member.country ? 0 : 1;
            rows[line->id].side[side].losses += count;
        }
    }
    void finish(MilitaryCore &core) {
        for (auto &group : core._corps) if (group.joined_today > 0 && !group.is_template)
            group.sample(core.last_day()).joined = group.joined_today;
        if (core._fronts.empty()) return;
        struct Sum { int64_t heads = 0, organization = 0, arrivals = 0; };
        std::map<std::pair<uint64_t, uint64_t>, Sum> end;
        const auto &armies = core.armies();
        for (const auto &group : core._corps) {
            if (!group.front || group.is_template || group.closing || group.recalling) continue;
            auto &sum = end[{group.front, group.country}];
            sum.arrivals += group.joined_today;
            for (auto handle : group.armies) {
                int32_t army;
                if (!core.resolve_army(handle, army)) continue;
                const int64_t heads = armies.cached_headcount[army];
                sum.heads += heads;
                sum.organization += heads * armies.organization_q16[army];
            }
        }
        const auto day = core.last_day();
        for (auto &line : core._fronts) {
            auto *war = core.find_war(line.war);
            if (!war || !war->active) continue;
            auto &history = line.journal;
            history.erase(history.begin(), std::lower_bound(history.begin(), history.end(), day - 2 * MilitaryFront::WINDOW + 1,
                [](const Sample &sample, int64_t first) { return sample.day < first; }));
            if (line.last_contact != day && !rows.count(line.id)) continue;
            auto &sample = rows[line.id];
            sample.day = day;
            sample.control += line.control_today;
            line.control_today = 0;
            for (int i : {0, 1}) {
                auto &side = sample.side[i];
                auto it = end.find({line.id, i ? war->defender_handle : war->attacker_handle});
                if (it != end.end()) {
                    const auto &sum = it->second;
                    side.heads = sum.heads;
                    side.arrivals = sum.arrivals;
                    MilitaryCampaignAccount::credit(war->account[i].joined, side.arrivals);
                    if (sum.heads) side.organization = int32_t(sum.organization / sum.heads);
                }
                const auto &food = line.supply[i][MILITARY_SUPPLY_RATION];
                if (food.daily_need) side.ration = int32_t(mil::mul_div(food.fulfilled, MILITARY_Q16, food.daily_need));
            }
            if (!history.empty() && history.back().day == day) history.back() = sample;
            else history.push_back(sample);
        }
    }
};
} // namespace
