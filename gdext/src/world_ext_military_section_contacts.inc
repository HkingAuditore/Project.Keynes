// Read only the pinned military frame. Internal engagement.attacker_slot names
// an army, whereas the defender and all public UI slots name countries.
namespace {
int32_t engagement_attacker_country(const MilitaryCore &core, const MilitaryEngagement &e) {
    const auto &armies = core.armies();
    const size_t index = static_cast<size_t>(e.attacker_slot);
    return index < armies.active.size() && armies.active[index] ? armies.owner_slot[index] : -1;
}

Dictionary front_assessment_view(const MilitaryFrontAssessment &a) {
    static constexpr const char *verdicts[] = {"unknown", "weak", "behind", "even", "ahead", "strong"};
    static constexpr const char *sights[] = {"none", "partial", "full"};
    static constexpr const char *codes[] = {"fort", "terrain", "river", "first_month", "condition", "crowded", "shelter"};
    Dictionary out;
    out["own_heads"] = a.own_heads;
    out["own_engaged"] = a.own_engaged;
    out["enemy_heads_min"] = a.enemy_heads_min;
    out["own_power"] = a.own_power;
    out["enemy_power_min"] = a.enemy_power_min;
    out["enemy_known"] = sights[a.enemy_known];
    if (a.enemy_known == FRONT_ENEMY_SEEN) {
        out["effective_power"] = a.effective_power;
        out["opposing_power"] = a.opposing_power;
        out["deployed"] = a.deployed;
        out["reserves"] = a.reserves;
        out["front_width"] = a.width;
        out["contacts"] = a.contacts;
        out["win_bp"] = a.win_bp;
        out["daily_bp"] = a.daily_bp;
        out["blocked"] = a.blocked;
    }
    out["verdict"] = verdicts[a.verdict];
    out["attacking"] = a.attacking;
    out["target_cell"] = a.target_cell;
    out["days_min"] = a.days_min;
    out["days_max"] = a.days_max;
    Array factors;
    for (const auto &f : a.factors) {
        Dictionary row;
        row["code"] = codes[f.code];
        row["effect_bp"] = f.effect_bp;
        row["ours"] = f.side == 0;
        factors.push_back(row);
    }
    out["factors"] = factors;
    return out;
}

uint64_t contact_pair(int32_t a, int32_t b) {
    return (static_cast<uint64_t>(std::min(a, b)) << 32) | static_cast<uint32_t>(std::max(a, b));
}

// The map consumes both directions; the country view consumes one row per
// physical contact and excludes other wars. Index engagements once, never
// scan the whole engagement store for each edge.
void publish_military_contacts(const MilitaryCore &core, Dictionary &out, int32_t country = -1) {
    const auto &neighbors = core.terrain().neighbors;
    struct Contact { int32_t attacker; uint8_t progress; };
    std::unordered_map<uint64_t, Contact> by_pair;
    Array rows;
    for (const auto &e : core.engagements()) {
        if (!e.active) continue;
        const int32_t attacker = engagement_attacker_country(core, e);
        if (country >= 0 && country != attacker && country != e.defender_slot) continue;
        const int64_t q = std::clamp<int64_t>(e.progress_q16, 0, MILITARY_Q);
        by_pair.emplace(contact_pair(e.cell_a, e.cell_b), Contact{attacker, static_cast<uint8_t>(q * 254 / MILITARY_Q)});
        if (country < 0) continue;
        Dictionary row;
        row["cell_a"] = e.cell_a;
        row["cell_b"] = e.cell_b;
        row["war_id"] = e.war_id;
        row["attacker_slot"] = attacker;
        row["defender_slot"] = e.defender_slot;
        row["progress_q16"] = q;
        row["start_day"] = e.start_day;
        row["battle"] = e.days_since_battle == 0;
        rows.push_back(row);
    }
    struct Side { uint64_t id; int32_t war, left, right; uint8_t push_byte; int32_t push_delta, lead, left_target, right_target; };
    std::unordered_map<uint32_t, Side> sides;
    Array fronts, severe, warnings;
    std::unordered_map<uint64_t, int32_t> coverage;
    if (country >= 0) for (const auto &group : core._corps) {
        if (group.front && !group.closing && !group.recalling && !group.is_template && core.country_slot_for_handle(group.country) == country)
            ++coverage[group.front];
    }
    for (const auto &f : core._fronts) {
        const auto *war = core.find_war_const(f.war);
        if (!war || !war->active) continue;
        const int32_t a = war->attacker_slot, b = war->defender_slot;
        if (country >= 0 && country != a && country != b) continue;
        const bool active = f.last_contact == core.last_day();
        if (country >= 0) {
            Dictionary row;
            row["front_id"] = int64_t(f.id);
            row["war_id"] = f.war;
            row["attacker_slot"] = a;
            row["defender_slot"] = b;
            row["manual_order"] = f.manual_order[country == a ? 0 : 1];
            row["order"] = int32_t(f.orders[country == a ? 0 : 1]);
            const int side = country == a ? 0 : 1;
            row["objective"] = f.objective[side];
            row["objective_notice"] = int32_t(f.objective_notice[side]);
            // Only landmarks already exposed by this participant's contacts.
            std::vector<int32_t> landmarks;
            if (active) for (auto key : f.edges) landmarks.push_back(side ? int32_t(key / 6) : neighbors[key]);
            std::sort(landmarks.begin(), landmarks.end());
            landmarks.erase(std::unique(landmarks.begin(), landmarks.end()), landmarks.end());
            PackedInt32Array candidates;
            for (auto cell : landmarks) candidates.push_back(cell);
            row["objective_candidates"] = candidates;
            Array supply;
            for (int cls = 0; cls < MILITARY_MAX_SUPPLY_CLASSES; ++cls) {
                const auto &flow = f.supply[country == a ? 0 : 1][cls];
                if (!flow.requested && !flow.daily_need) continue;
                Dictionary item;
                item["class_id"] = cls;
                item["requested"] = flow.requested;
                item["daily_need"] = flow.daily_need;
                item["fulfilled"] = flow.fulfilled;
                item["local_orders"] = flow.local_orders;
                item["remaining"] = flow.remaining;
                static constexpr const char *codes[] = {"disconnected", "funds", "market", "transport"};
                static_assert(sizeof(codes) / sizeof(*codes) == pk::MilitaryFront::SupplyFlow::REASONS);
                Dictionary reasons;
                for (size_t i = 0; i < flow.blocked.size(); ++i)
                    if (flow.blocked[i]) reasons[codes[i]] = flow.blocked[i];
                item["reasons"] = reasons;
                supply.push_back(item);
            }
            row["supply_flow"] = supply;
            const auto &brief = f.brief[side];
            Array periods;
            for (const auto &p : brief.periods) {
                Dictionary period;
                period["samples"] = p.samples;
                period["first"] = p.first;
                period["last"] = p.last;
                period["heads"] = p.heads;
                period["organization_q16"] = p.organization;
                period["control"] = p.control;
                period["arrivals"] = p.arrivals;
                period["losses"] = p.losses;
                period["ration_days"] = p.ration_days;
                period["short_days"] = p.short_days;
                period["ration_q16"] = p.ration_days ? p.ration_sum / p.ration_days : -1;
                periods.push_back(period);
            }
            row["periods"] = periods;
            row["period_days"] = MilitaryFront::WINDOW;
            if (country == core._exploration_observer_slot) row["assessment"] = front_assessment_view(f.assessment);
            auto add_alert = [&](int level, const char *code) {
                if (!level || !active) return;
                Dictionary alert;
                alert["war_id"] = f.war;
                alert["front_id"] = int64_t(f.id);
                alert["level"] = level;
                alert["code"] = code;
                alert["heads"] = brief.heads;
                alert["target"] = brief.target;
                alert["short_classes"] = brief.short_classes;
                if (brief.focus >= 0) {
                    const auto &flow = f.supply[side][brief.focus];
                    alert["class_id"] = brief.focus;
                    alert["daily_need"] = flow.daily_need;
                    alert["fulfilled"] = flow.fulfilled;
                }
                (level == 2 ? severe : warnings).push_back(alert);
            };
            add_alert(brief.staff_level, brief.assigned ? "understrength" : "uncovered");
            add_alert(brief.supply_level, "supply");
            row["merged_from"] = int64_t(f.merged_from[country == a ? 0 : 1]);
            row["assigned_corps"] = coverage[f.id];
            row["uncovered"] = active && coverage[f.id] == 0;
            row["last_contact"] = f.last_contact;
            row["active"] = active;
            row["edges"] = active ? int64_t(f.edges.size()) : 0;
            // Push axis, battle meter, 3-day battle replay & per-front score ledger.
            const int32_t sign = side == 0 ? 1 : -1;
            const int32_t own_push = side == 0 ? f.push_q16 : (MILITARY_Q16 - f.push_q16);
            const int32_t own_delta = f.daily_push_delta_q16 * sign;
            const char *posture_str = "stalemate";
            if (f.posture == MilitaryFront::POSTURE_BATTLE) posture_str = "battle";
            else if (f.posture == MilitaryFront::POSTURE_UNCOVERED || (active && coverage[f.id] == 0)) posture_str = "uncovered";
            else if (f.posture == MilitaryFront::POSTURE_PUSHING_ATTACKER) posture_str = side == 0 ? "pushing" : "pushed";
            else if (f.posture == MilitaryFront::POSTURE_PUSHING_DEFENDER) posture_str = side == 1 ? "pushing" : "pushed";
            row["posture"] = posture_str;
            row["push_q16"] = own_push;
            row["daily_push_delta_q16"] = own_delta;
            row["battle_meter_q16"] = f.battle_meter_q16;
            row["days_since_battle"] = f.days_since_battle;
            row["target_cell"] = f.focus_target_cell[side];
            if (f.days_since_battle <= 2 && f.last_battle_cell >= 0) {
                Dictionary lb;
                lb["cell"] = f.last_battle_cell;
                lb["won"] = f.last_battle_winner == country;
                lb["delta_q16"] = f.last_battle_delta_q16 * sign;
                lb["our_losses"] = f.last_battle_losses[side];
                lb["enemy_losses"] = f.last_battle_losses[1 - side];
                lb["days_ago"] = f.days_since_battle;
                row["last_battle"] = lb;
            }
            const int64_t war_loss_denom = war->attacker_losses + war->defender_losses + std::max<int64_t>(200, war->casualty_baseline);
            const int64_t f_cas_q16 = war_loss_denom > 0 ? (f.losses[1] - f.losses[0]) * 10 * MILITARY_Q16 / war_loss_denom : 0;
            const int64_t f_bat = int64_t(f.score_battle_q16) * sign;
            const int64_t f_occ = int64_t(f.score_occupation_q16) * sign;
            const int64_t f_cas = f_cas_q16 * sign;
            row["front_score_battle_q16"] = f_bat;
            row["front_score_occupation_q16"] = f_occ;
            row["front_score_casualties_q16"] = f_cas;
            row["front_score_total_q16"] = f_bat + f_occ + f_cas;
            row["front_our_losses"] = f.losses[side];
            row["front_enemy_losses"] = f.losses[1 - side];
            row["front_our_captures"] = f.cells_captured[side];
            row["front_enemy_captures"] = f.cells_captured[1 - side];
            fronts.push_back(row);
        }
        if (!active) continue;
        const int64_t fq = std::clamp<int64_t>(f.push_q16, 0, MILITARY_Q);
        const uint8_t push_byte = static_cast<uint8_t>(fq * 254 / MILITARY_Q);
        const uint8_t rev_byte = static_cast<uint8_t>(254 - push_byte);
        for (uint32_t key : f.edges) {
            const auto back = uint32_t(neighbors[key]) * 6 + (key % 6 + 3) % 6;
            const int32_t lead = static_cast<int32_t>(fq) - MILITARY_Q16 / 2;
            sides.emplace(key, Side{f.id, f.war, a, b, push_byte, f.daily_push_delta_q16,
                    lead, f.focus_target_cell[0], f.focus_target_cell[1]});
            sides.emplace(back, Side{f.id, f.war, b, a, rev_byte, -f.daily_push_delta_q16,
                    -lead, f.focus_target_cell[1], f.focus_target_cell[0]});
        }
    }
    PackedInt32Array keys, wars, attackers, defenders, push_dirs, bulges;
    PackedInt64Array ids;
    PackedByteArray progress;
    for (uint32_t key : core.front_edges()) {
        const auto side = sides.find(key);
        if (side == sides.end()) continue;
        const auto &info = side->second;
        const int32_t a = int32_t(key / 6), b = neighbors[key];
        if (country >= 0 && a > b) continue;
        const auto it = by_pair.find(contact_pair(a, b));
        const int32_t attacker = it == by_pair.end() ? -1 : it->second.attacker;
        keys.push_back(int32_t(key));
        ids.push_back(int64_t(info.id));
        wars.push_back(info.war);
        attackers.push_back(attacker < 0 ? info.left : attacker);
        defenders.push_back(attacker == info.right ? info.left : info.right);
        progress.push_back(it == by_pair.end() ? info.push_byte : it->second.progress);
        push_dirs.push_back(info.push_delta);
        // Only the edges around the contested cell bend: positive means the
        // key cell's side is pushing into its neighbour.
        const bool bends = (info.lead > 0 && b == info.left_target) || (info.lead < 0 && a == info.right_target);
        bulges.push_back(bends ? info.lead : 0);
    }
    out["front_edge_ids"] = ids;
    out["front_edge_wars"] = wars;
    out["front_side_a"] = attackers;
    out["front_side_b"] = defenders;
    if (country < 0) {
        out["front_edges"] = keys;
        out["front_progress"] = progress;
        out["front_push_dir"] = push_dirs;
        out["front_bulge"] = bulges;
    } else {
        severe.append_array(warnings);
        out["front_alerts"] = severe;
        out["fronts"] = fronts;
        out["front_edge_keys"] = keys;
        out["front_edge_progress"] = progress;
        out["engagements"] = rows;
    }
}
} // namespace
