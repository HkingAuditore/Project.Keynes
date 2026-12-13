#include "military_core.h"
#include "military_core_internal.h"
#include <algorithm>

namespace pk {
namespace {
const char *corps_error(const MilitaryCore &core, const MilitaryCommand &cmd, bool applying = false) {
    const int32_t owner = core.country_slot_for_handle(cmd.country);
    if (owner < 0) return "command_unknown_country";
    const auto &handles = core.last_digest().country_handle;
    if (!handles.empty() && (size_t(owner) >= handles.size() || handles[owner] != cmd.country))
        return "command_unknown_country";
    if (cmd.op >= MCMD_CORPS_ASSIGN_FRONT) {
        if (cmd.op == MCMD_CORPS_ASSIGN_FRONT || cmd.op == MCMD_CORPS_RECALL) {
            if (cmd.count <= 0) return "corps_unknown";
            auto it = std::lower_bound(core._corps.begin(), core._corps.end(), uint64_t(cmd.count),
                [](const auto &row, uint64_t id) { return row.id < id; });
            if (it == core._corps.end() || it->id != uint64_t(cmd.count) || it->country != cmd.country || it->is_template)
                return "corps_unknown";
            if (it->closing) return "corps_closing";
            if (cmd.op == MCMD_CORPS_RECALL) return it->front ? nullptr : "corps_not_deployed";
        } else if (cmd.op != MCMD_FRONT_SET_OBJECTIVE && (cmd.count < 0 || cmd.count > 3)) {
            return cmd.op == MCMD_FRONT_SET_ORDER ? "front_bad_order" : "front_bad_priority";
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
    const bool creating = cmd.op == MCMD_CORPS_CREATE || cmd.op == MCMD_CORPS_TEMPLATE;
    if (creating && (core._next_corps_id >= INT64_MAX || core._corps.size() >= 65536))
        return "corps_capacity_full";
    const auto *quotas = &cmd.ints;
    const std::vector<int32_t> *historical = nullptr;
    if (cmd.other || !creating) {
        auto it = std::lower_bound(core._corps.begin(), core._corps.end(), cmd.other,
            [](const MilitaryCorps &c, uint64_t id) { return c.id < id; });
        if (it == core._corps.end() || it->id != cmd.other || it->country != cmd.country)
            return "corps_unknown";
        if (it->closing) return "corps_closing";
        if (cmd.op == MCMD_CORPS_REMOVE) return nullptr;
        if (cmd.op == MCMD_CORPS_EDIT) historical = &it->quotas;
        if (creating) {
            if (!cmd.ints.empty()) return "corps_ambiguous_source";
            quotas = &it->quotas;
        }
    }
    if (cmd.count < 0 || cmd.count > 2) return "corps_bad_priority";
    if (cmd.longs.size() > 48) return "corps_bad_name";
    for (int64_t c : cmd.longs)
        if (c < 32 || c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff)) return "corps_bad_name";
    const auto &units = core.catalog().units;
    if (quotas->size() % 2 || quotas->size() > units.size() * 2) return "corps_bad_quotas";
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
        const auto op = cmd.op == MCMD_FRONT_SET_OBJECTIVE ? "military.front.set_objective" :
            cmd.op == MCMD_FRONT_SET_SUPPLY_PRIORITY ? "military.front.set_supply_priority" :
            ops[cmd.op - MCMD_CORPS_CREATE];
        if (cmd.value > 0) _player_command_rejections.push_back({op, cmd.value, reason});
        return;
    }
    if (cmd.op == MCMD_FRONT_SET_ORDER || cmd.op == MCMD_FRONT_SET_SUPPLY_PRIORITY || cmd.op == MCMD_FRONT_SET_OBJECTIVE) {
        auto &f = *std::lower_bound(_fronts.begin(), _fronts.end(), cmd.other,
            [](const auto &front, uint64_t id) { return front.id < id; });
        const int side = find_war_const(f.war)->attacker_handle == cmd.country ? 0 : 1;
        if (cmd.op == MCMD_FRONT_SET_ORDER) f.orders[side] = uint8_t(cmd.count);
        else if (cmd.op == MCMD_FRONT_SET_SUPPLY_PRIORITY) f.supply_priority[side] = uint8_t(cmd.count);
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
        row.recalling = cmd.op == MCMD_CORPS_RECALL;
        row.front = row.recalling ? 0 : cmd.other;
        return;
    }
    auto it = std::lower_bound(_corps.begin(), _corps.end(), cmd.other,
        [](const MilitaryCorps &c, uint64_t id) { return c.id < id; });
    if (cmd.op == MCMD_CORPS_REMOVE) {
        if (it->armies.empty() && it->incoming.empty()) _corps.erase(it);
        else {
            it->closing = true;
            it->recalling = false;
            it->front = 0;
            it->quotas.clear();
        }
        return;
    }
    if (cmd.op != MCMD_CORPS_EDIT) {
        MilitaryCorps row;
        row.id = _next_corps_id++;
        row.country = cmd.country;
        row.is_template = cmd.op == MCMD_CORPS_TEMPLATE;
        row.quotas = cmd.other ? it->quotas : cmd.ints;
        _corps.push_back(std::move(row));
        it = _corps.end() - 1;
    } else {
        it->quotas = cmd.ints;
    }
    it->name.clear();
    for (int64_t c : cmd.longs) it->name.push_back(int32_t(c));
    it->priority = uint8_t(cmd.count);
}
} // namespace pk
