#include "military_core.h"
#include "military_core_internal.h"
#include <algorithm>

namespace pk {
bool MilitaryCore::rally_eligible(int owner, int cell, const MilitaryWorldDigest &d) const {
    if (owner < 0 || size_t(cell) >= d.cell_owner_slot.size() || d.cell_owner_slot[cell] != owner ||
        size_t(cell) >= d.cell_population.size() || d.cell_population[cell] <= 0 ||
        cell >= terrain().cell_count || (size_t(cell) < terrain().is_water.size() && terrain().is_water[cell])) return false;
    const int controller = controller_of(cell);
    return controller < 0 || controller == owner;
}

int MilitaryCore::corps_rally(const MilitaryCorps &row, const MilitaryWorldDigest &d) const {
    const int owner = country_slot_for_handle(row.country);
    if (owner < 0 || row.is_template) return -1;
    if (rally_eligible(owner, row.rally_cell, d)) return row.rally_cell;
    const int capital = size_t(owner) < d.country_capital_cell.size() ? d.country_capital_cell[owner] : -1;
    if (rally_eligible(owner, capital, d)) return capital;
    for (int c = 0; c < terrain().cell_count; ++c) if (rally_eligible(owner, c, d)) return c;
    return -1;
}

void MilitaryCore::prepare_corps_quotes() {
    std::vector<int64_t> held(_catalog.units.size());
    std::vector<int32_t> route;
    for (auto &group : _corps) {
        const int slot = country_slot_for_handle(group.country);
        if (slot < 0 || group.closing) continue;
        const auto rate = _policies[slot].per_soldier_cost;
        int64_t heads = 0;
        group.template_locked = false;
        for (size_t i = 0; i < group.quotas.size(); i += 2) {
            heads += group.quotas[i + 1];
            if (group.is_template && !mil::unlocked(last_digest(), slot, catalog().units[group.quotas[i]].unlock_bit))
                group.template_locked = true;
        }
        group.quota_daily_cost = !heads ? 0 : rate <= 0 || heads > INT64_MAX / rate ? -1 : heads * rate;
        if (group.is_template) continue;
        group.recent = {};
        for (const auto &sample : group.history) {
            MilitaryCampaignAccount::credit(group.recent.joined, sample.joined);
            MilitaryCampaignAccount::credit(group.recent.lost, sample.lost);
            MilitaryCampaignAccount::credit(group.recent.payroll, sample.payroll);
        }
        std::fill(held.begin(), held.end(), 0);
        int64_t present = 0, cohesion = 0, provision = 0, spirit = 0, food = 0, paid = 0, days = 0;
        int32_t meeting = -1;
        bool settling = false, unknown = false;
        const auto &a = _armies;
        for (const auto *list : {&group.armies, &group.incoming}) for (auto handle : *list) {
            int32_t army = -1;
            if (!resolve_army(handle, army) || a.owner_slot[army] != slot) continue;
            if (meeting < 0) meeting = a.cell[army];
            military_for_each_lot(*this, MILITARY_LOT_ARMY, army, [&](int32_t lot) {
                held[_lots.unit_type[lot]] += _lots.count[lot];
            });
            if (list == &group.armies) {
                const int64_t count = a.cached_headcount[army];
                present += count;
                cohesion += count * a.organization_q16[army];
                provision += count * a.supply_ratio_q16[army];
                spirit += count * a.morale_q16[army];
                food += count * a.ration_ratio_q16[army];
                paid += count * a.pay_ratio_q16[army];
                continue;
            }
            // Only quote an existing path to the current rendezvous. Never run
            // a new route search for a publication. Joining precedes movement.
            if (army_lane_pending(army)) { settling = true; continue; }
            int32_t travel = 0;
            if (a.engagement[army] >= 0 || (a.cell[army] != meeting &&
                (a.path_cursor[army] >= a.path_len[army] || path_cell_at(army, a.path_len[army] - 1) != meeting ||
                 !preview_path(handle, meeting, route, travel)))) unknown = true;
            else days = std::max<int64_t>(days, int64_t(travel) + 1);
        }
        for (const auto &move : group.transfers) {
            held[move.unit] += move.heads;
            if (move.phase != MilitaryTransfer::TRAVELLING) { settling = true; continue; }
            if (move.cell == meeting) { days = std::max<int64_t>(days, 1); continue; }
            if (move.path.empty() || move.path.back() != meeting) { unknown = true; continue; }
            const auto travel = transfer_days(move, slot);
            if (travel < 0) unknown = true;
            else days = std::max<int64_t>(days, int64_t(travel) + 1);
        }
        group.organization = present ? int32_t(cohesion / present) : -1;
        group.supply = present ? int32_t(provision / present) : -1;
        group.morale = present ? int32_t(spirit / present) : -1;
        group.ration = present ? int32_t(food / present) : -1;
        group.pay_ratio = present ? int32_t(paid / present) : -1;
        int64_t effective_heads = 0;
        bool missing = false;
        for (size_t i = 0; i < group.quotas.size(); i += 2) {
            const int64_t need = quota_heads(group, i);
            effective_heads += need;
            missing |= held[group.quotas[i]] < need;
        }
        group.fill_days = -1;
        if (!group.returns.empty()) group.fill_status = "returning";
        else if (!heads) group.fill_status = "empty";
        else if (!effective_heads) group.fill_status = "standby";
        else if (missing) group.fill_status = "short";
        else if (settling) group.fill_status = "settling";
        else if (unknown) group.fill_status = "unplanned";
        else { group.fill_status = days ? "marching" : "full"; group.fill_days = days; }
    }
}

bool MilitaryCore::valid_corps_batch_shape(const MilitaryCommand &cmd) const {
    if (cmd.op == MCMD_WAR_STRATEGY)
        return cmd.country && cmd.other && cmd.other <= INT32_MAX && cmd.count >= 0 && cmd.count <= 3 &&
            !cmd.army && cmd.longs.empty() && cmd.ints.empty() && cmd.cells.empty();
    if (!cmd.country || !cmd.other || cmd.other > INT64_MAX || cmd.longs.empty() || cmd.longs.size() > 256 ||
        cmd.count || cmd.army || !cmd.cells.empty()) return false;
    int64_t previous = 0;
    for (auto id : cmd.longs) {
        if (id <= previous) return false;
        previous = id;
    }
    if (cmd.op == MCMD_CORPS_ASSIGN_WAR) return cmd.other <= INT32_MAX && cmd.ints.empty();
    if (cmd.op == MCMD_CORPS_DEPLOY_BATCH) return cmd.ints.empty();
    const size_t keys = catalog().units.size() + catalog().gear.size();
    if (cmd.op != MCMD_CORPS_APPLY_TEMPLATE || cmd.ints.size() % 2 || cmd.ints.size() > keys * 2)
        return false;
    for (size_t i = 0; i < cmd.ints.size(); i += 2)
        if (size_t(cmd.ints[i]) >= keys || cmd.ints[i + 1] <= 0 ||
            (i && cmd.ints[i] <= cmd.ints[i - 2])) return false;
    return true;
}

namespace {
template<class Rows>
auto find_group(Rows &rows, uint64_t id) {
    return std::lower_bound(rows.begin(), rows.end(), id,
        [](const MilitaryCorps &row, uint64_t key) { return row.id < key; });
}

// The wire form is one list: (troop, heads) pairs, then (units + gear, bp).
void split_establishment(const std::vector<int32_t> &wire, int32_t units,
                         std::vector<int32_t> &quotas, std::vector<int32_t> &mix) {
    quotas.clear();
    mix.clear();
    for (size_t i = 0; i + 1 < wire.size(); i += 2) {
        auto &into = wire[i] < units ? quotas : mix;
        into.push_back(wire[i] < units ? wire[i] : wire[i] - units);
        into.push_back(wire[i + 1]);
    }
}

// A corps is one service type. It may change to another as a whole, but not
// while any of its soldiers are in combat.
bool changes_service_in_combat(const MilitaryCore &core, const MilitaryCorps &row,
                               const std::vector<int32_t> &quotas) {
    if (row.quotas.empty() || quotas.empty() || row.quotas[0] == quotas[0]) return false;
    for (auto handle : row.armies) {
        int32_t army = -1;
        if (core.resolve_army(handle, army) && core.armies().engagement[army] >= 0) return true;
    }
    return false;
}

const char *corps_error(const MilitaryCore &core, const MilitaryCommand &cmd, bool applying = false) {
    const int32_t owner = core.country_slot_for_handle(cmd.country);
    if (owner < 0) return "command_unknown_country";
    const auto &handles = core.last_digest().country_handle;
    if (!handles.empty() && (size_t(owner) >= handles.size() || handles[owner] != cmd.country))
        return "command_unknown_country";
    if (cmd.op == MCMD_WAR_STRATEGY || cmd.op == MCMD_CORPS_ASSIGN_WAR) {
        if (!core.valid_corps_batch_shape(cmd)) return "corps_bad_batch";
        const auto *war = core.find_war_const(int32_t(cmd.other));
        if (!war || !war->active) return "war_not_found";
        if (war->attacker_handle != cmd.country && war->defender_handle != cmd.country) return "not_a_belligerent";
        if (cmd.op == MCMD_WAR_STRATEGY) return nullptr;
    }
    if (military_corps_batch(cmd.op)) {
        if (!core.valid_corps_batch_shape(cmd)) return "corps_bad_batch";
        for (auto id : cmd.longs) {
            auto row = find_group(core._corps, id);
            if (row == core._corps.end() || row->id != uint64_t(id) || row->country != cmd.country || row->is_template)
                return "corps_unknown";
            if (row->closing) return "corps_closing";
            if (cmd.op == MCMD_CORPS_ASSIGN_WAR) {
                if (row->recalling || (row->assigned_war && uint64_t(row->assigned_war) != cmd.other) ||
                    (row->opening && uint64_t(row->opening >> 32) != cmd.other)) return "corps_busy";
                if (row->front && std::none_of(core._fronts.begin(), core._fronts.end(), [&](const auto &f) {
                    return f.id == row->front && uint64_t(f.war) == cmd.other;
                })) return "corps_busy";
            }
        }
        if (cmd.op == MCMD_CORPS_APPLY_TEMPLATE) {
            auto source = find_group(core._corps, cmd.other);
            if (source == core._corps.end() || source->id != cmd.other || source->country != cmd.country ||
                !source->is_template || source->closing) return "corps_unknown";
            if (military_establishment_wire(*source, int32_t(core.catalog().units.size())) != cmd.ints)
                return "corps_template_changed";
            if (source->quotas.size() > 2) return "corps_mixed_service";
            for (auto id : cmd.longs)
                if (changes_service_in_combat(core, *find_group(core._corps, id), source->quotas))
                    return "corps_changeover_engaged";
            for (size_t i = 0; i < source->quotas.size(); i += 2)
                if (!mil::unlocked(core.last_digest(), owner, core.catalog().units[source->quotas[i]].unlock_bit))
                    return "technology_locked";
            for (size_t i = 0; i < source->mix.size(); i += 2)
                if (!mil::unlocked(core.last_digest(), owner, core.catalog().gear[source->mix[i]].unlock_bit))
                    return "technology_locked";
            return nullptr;
        }
        if (cmd.op == MCMD_CORPS_ASSIGN_WAR) return nullptr;
        // Deployment continues through the same live contact check as a single corps.
    }
    if (cmd.op >= MCMD_CORPS_ASSIGN_FRONT) {
        if (cmd.op == MCMD_CORPS_ASSIGN_FRONT || cmd.op == MCMD_CORPS_RECALL) {
            if (cmd.count <= 0) return "corps_unknown";
            auto it = std::lower_bound(core._corps.begin(), core._corps.end(), uint64_t(cmd.count),
                [](const auto &row, uint64_t id) { return row.id < id; });
            if (it == core._corps.end() || it->id != uint64_t(cmd.count) || it->country != cmd.country || it->is_template)
                return "corps_unknown";
            if (it->closing) return "corps_closing";
            if (cmd.op == MCMD_CORPS_RECALL) return it->assigned_war || it->front || it->opening ? nullptr : "corps_not_deployed";
        } else if (cmd.op != MCMD_FRONT_SET_OBJECTIVE && (cmd.count < 0 || cmd.count > 3)) {
            return "front_bad_order";
        }
        auto f = std::lower_bound(core._fronts.begin(), core._fronts.end(), cmd.other,
            [](const auto &front, uint64_t id) { return front.id < id; });
        if (f == core._fronts.end() || f->id != cmd.other) return "front_unknown";
        const auto *war = core.find_war_const(f->war);
        if (!war || !war->active || (war->attacker_handle != cmd.country && war->defender_handle != cmd.country))
            return "front_not_participant";
        // The due-command phase precedes today's border update. It consumes the
        // last completed contact, not a new command against a dormant line.
        if (f->last_contact < core.last_day() - (applying ? 1 : 0)) return "front_contact_lost";
        if (cmd.op == MCMD_FRONT_SET_OBJECTIVE && cmd.count != -1 &&
            !f->faces(war->attacker_handle == cmd.country ? 0 : 1, cmd.count, core.terrain().neighbors))
            return "front_bad_objective";
        return nullptr;
    }
    if (cmd.cell < -1 || (cmd.cell >= 0 && (cmd.op == MCMD_CORPS_TEMPLATE ||
        !core.rally_eligible(owner, cmd.cell, core.last_digest())))) return "corps_bad_rally";
    const bool creating = cmd.op == MCMD_CORPS_CREATE || cmd.op == MCMD_CORPS_TEMPLATE;
    if (creating && (core._next_corps_id >= INT64_MAX || core._corps.size() >= 65536))
        return "corps_capacity_full";
    const int32_t unit_count = int32_t(core.catalog().units.size());
    std::vector<int32_t> wire = cmd.ints;
    const std::vector<int32_t> *historical = nullptr;
    const std::vector<int32_t> *historical_mix = nullptr;
    if (cmd.other || !creating) {
        auto it = std::lower_bound(core._corps.begin(), core._corps.end(), cmd.other,
            [](const MilitaryCorps &c, uint64_t id) { return c.id < id; });
        if (it == core._corps.end() || it->id != cmd.other || it->country != cmd.country)
            return "corps_unknown";
        if (it->closing) return "corps_closing";
        if (cmd.op == MCMD_CORPS_REMOVE) return nullptr;
        if (cmd.op == MCMD_CORPS_EDIT && it->is_template && cmd.cell >= 0) return "corps_bad_rally";
        if (cmd.op == MCMD_CORPS_EDIT) { historical = &it->quotas; historical_mix = &it->mix; }
        if (creating) {
            if (!cmd.ints.empty()) return "corps_ambiguous_source";
            wire = military_establishment_wire(*it, unit_count);
        }
    }
    if (cmd.count < 0 || cmd.count > 2) return "corps_bad_priority";
    if (cmd.longs.size() > 48) return "corps_bad_name";
    for (int64_t c : cmd.longs)
        if (c < 32 || c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff)) return "corps_bad_name";
    const auto &units = core.catalog().units;
    const auto &gear = core.catalog().gear;
    if (wire.size() % 2 || wire.size() > (units.size() + gear.size()) * 2) return "corps_bad_quotas";
    for (size_t i = 0, last = 0; i < wire.size(); i += 2) {
        if (wire[i] < 0 || size_t(wire[i]) >= units.size() + gear.size() || (i && wire[i] <= int32_t(last)))
            return "corps_bad_quotas";
        last = size_t(wire[i]);
    }
    std::vector<int32_t> troop_pairs, mix;
    split_establishment(wire, unit_count, troop_pairs, mix);
    const auto *quotas = &troop_pairs;
    if (quotas->size() > 2) return "corps_mixed_service";
    if (cmd.op == MCMD_CORPS_EDIT && changes_service_in_combat(core, *find_group(core._corps, cmd.other), *quotas))
        return "corps_changeover_engaged";
    int64_t used[3] = {};
    for (size_t i = 0; i < mix.size(); i += 2) {
        const auto &piece = gear[(size_t)mix[i]];
        if (mix[i + 1] <= 0 || (used[piece.slot] += mix[i + 1]) > 10000) return "corps_bad_mix";
        if (!mil::unlocked(core.last_digest(), owner, piece.unlock_bit) &&
            !(historical_mix && std::search(historical_mix->begin(), historical_mix->end(),
                mix.begin() + i, mix.begin() + i + 2) != historical_mix->end()))
            return "technology_locked";
    }
    if (creating && quotas->empty()) {
        const int32_t militia = core.catalog().militia_unit;
        if (militia >= 0 && size_t(militia) < units.size() &&
            !mil::unlocked(core.last_digest(), owner, units[size_t(militia)].unlock_bit))
            return "technology_locked";
    }
    size_t old = 0;
    int32_t previous = -1;
    for (size_t i = 0; i < quotas->size(); i += 2) {
        const int32_t unit = (*quotas)[i];
        if (unit <= previous || size_t(unit) >= units.size() || (*quotas)[i + 1] <= 0)
            return "corps_bad_quotas";
        if (!mil::unlocked(core.last_digest(), owner, units[unit].unlock_bit)) {
            // Only this exact organization can retain a historical line. Both
            // lists are sorted; recheck against the live quota at execution.
            if (!historical) return "technology_locked";
            while (old < historical->size() && (*historical)[old] < unit) old += 2;
            if (old >= historical->size() || (*historical)[old] != unit ||
                (*historical)[old + 1] < (*quotas)[i + 1]) return "technology_locked";
        }
        previous = unit;
    }
    return nullptr;
}
} // namespace

bool MilitaryCore::validate_corps(const MilitaryCommand &cmd, std::string &error) const {
    if (const char *reason = corps_error(*this, cmd)) { error = reason; return false; }
    return true;
}

void MilitaryCore::apply_corps(const MilitaryCommand &cmd) {
    if (const char *reason = corps_error(*this, cmd, true)) {
        static constexpr const char *ops[] = {"military.corps.create", "military.corps.template",
            "military.corps.edit", "military.corps.remove", "military.corps.assign_front",
            "military.corps.recall", "military.front.set_order"};
        const auto op = cmd.op == MCMD_CORPS_ASSIGN_WAR ? "military.corps.assign_war" :
            cmd.op == MCMD_WAR_STRATEGY ? "military.war.set_strategy" :
            cmd.op == MCMD_CORPS_APPLY_TEMPLATE ? "military.corps.apply_template" :
            cmd.op == MCMD_CORPS_DEPLOY_BATCH ? "military.corps.deploy_batch" :
            cmd.op == MCMD_FRONT_SET_OBJECTIVE ? "military.front.set_objective" :
            ops[cmd.op - MCMD_CORPS_CREATE];
        if (cmd.value > 0) _player_command_rejections.push_back({op, cmd.value, reason});
        return;
    }
    if (cmd.op == MCMD_WAR_STRATEGY) {
        auto &war = *find_war(int32_t(cmd.other));
        const int side = war.attacker_handle == cmd.country ? 0 : 1;
        war.strategy[side] = uint8_t(cmd.count);
        for (auto &f : _fronts) if (f.war == war.id) f.manual_order[side] = false;
        return;
    }
    auto manual = [&](MilitaryCorps &group, uint64_t front) {
        const auto owner = country_slot_for_handle(group.country);
        const bool national_ai = size_t(owner) < _ai_country.size() && _ai_country[owner];
        group.manual_front = front && !national_ai;
        group.assigned_war = group.manual_front ? std::lower_bound(_fronts.begin(), _fronts.end(), front,
            [](const auto &f, uint64_t id) { return f.id < id; })->war : 0;
    };
    if (military_corps_batch(cmd.op)) {
        // All targets and the source were checked before touching the first row.
        for (auto id : cmd.longs) {
            auto row = find_group(_corps, id);
            if (cmd.op == MCMD_CORPS_ASSIGN_WAR) {
                if (!row->front && !row->opening) row->activity = CORPS_IDLE;
                row->assigned_war = int32_t(cmd.other);
                row->manual_front = false;
                continue;
            }
            if (cmd.op == MCMD_CORPS_APPLY_TEMPLATE)
                split_establishment(cmd.ints, int32_t(_catalog.units.size()), row->quotas, row->mix);
            else {
                const bool changed = row->front != cmd.other || row->recalling || row->opening != 0;
                manual(*row, cmd.other);
                row->front = cmd.other; row->recalling = false; row->opening = 0;
                if (changed) {
                    for (auto handle : row->armies) {
                        int32_t s = -1;
                        if (resolve_army(handle, s)) _armies.move_points_q16[s] = 0;
                    }
                }
            }
        }
        return;
    }
    if (cmd.op == MCMD_FRONT_SET_ORDER || cmd.op == MCMD_FRONT_SET_OBJECTIVE) {
        auto &f = *std::lower_bound(_fronts.begin(), _fronts.end(), cmd.other,
            [](const auto &front, uint64_t id) { return front.id < id; });
        const int side = find_war_const(f.war)->attacker_handle == cmd.country ? 0 : 1;
        if (cmd.op == MCMD_FRONT_SET_ORDER) { f.orders[side] = uint8_t(cmd.count); f.manual_order[side] = true; }
        else {
            f.objective[side] = int32_t(cmd.count);
            f.objective_notice[side] = MilitaryFront::NONE;
        }
        f.merged_from[side] = 0;
        return;
    }
    if (cmd.op == MCMD_CORPS_ASSIGN_FRONT || cmd.op == MCMD_CORPS_RECALL) {
        auto &row = *std::lower_bound(_corps.begin(), _corps.end(), uint64_t(cmd.count),
            [](const auto &c, uint64_t id) { return c.id < id; });
        const bool next_recalling = cmd.op == MCMD_CORPS_RECALL;
        const uint64_t next_front = next_recalling ? 0 : cmd.other;
        const bool changed = row.front != next_front || row.recalling != next_recalling || row.opening != 0;
        row.recalling = next_recalling;
        manual(row, next_front);
        row.front = next_front;
        row.opening = 0;
        if (changed) {
            for (auto handle : row.armies) {
                int32_t s = -1;
                if (resolve_army(handle, s)) _armies.move_points_q16[s] = 0;
            }
        }
        return;
    }
    auto it = std::lower_bound(_corps.begin(), _corps.end(), cmd.other,
        [](const MilitaryCorps &c, uint64_t id) { return c.id < id; });
    if (cmd.op == MCMD_CORPS_REMOVE) {
        if (it->armies.empty() && it->incoming.empty() && it->transfers.empty()) _corps.erase(it);
        else {
            manual(*it, 0);
            it->closing = true;
            it->recalling = false;
            it->front = 0;
            it->opening = 0;
            it->quotas.clear();
            it->mix.clear();
        }
        return;
    }
    if (cmd.op != MCMD_CORPS_EDIT) {
        MilitaryCorps row;
        row.id = _next_corps_id++;
        row.country = cmd.country;
        row.is_template = cmd.op == MCMD_CORPS_TEMPLATE;
        if (cmd.value > 0) _report.orders.assignments.push_back({cmd.country, row.id, cmd.value});
        if (cmd.other) { row.quotas = it->quotas; row.mix = it->mix; }
        else split_establishment(cmd.ints, int32_t(_catalog.units.size()), row.quotas, row.mix);
        _corps.push_back(std::move(row));
        it = _corps.end() - 1;
    } else {
        split_establishment(cmd.ints, int32_t(_catalog.units.size()), it->quotas, it->mix);
    }
    it->rally_cell = cmd.cell;
    it->name.clear();
    for (int64_t c : cmd.longs) it->name.push_back(int32_t(c));
    it->priority = uint8_t(cmd.count);
}
} // namespace pk
