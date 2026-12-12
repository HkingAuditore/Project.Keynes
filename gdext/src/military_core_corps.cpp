#include "military_core.h"
#include "military_core_internal.h"
#include <algorithm>

namespace pk {
namespace {
const char *corps_error(const MilitaryCore &core, const MilitaryCommand &cmd) {
    const int32_t owner = core.country_slot_for_handle(cmd.country);
    if (owner < 0) return "command_unknown_country";
    const auto &handles = core.last_digest().country_handle;
    if (!handles.empty() && (size_t(owner) >= handles.size() || handles[owner] != cmd.country))
        return "command_unknown_country";
    const bool creating = cmd.op == MCMD_CORPS_CREATE || cmd.op == MCMD_CORPS_TEMPLATE;
    if (creating && (core._next_corps_id >= INT64_MAX || core._corps.size() >= 65536))
        return "corps_capacity_full";
    const auto *quotas = &cmd.ints;
    if (cmd.other || !creating) {
        auto it = std::lower_bound(core._corps.begin(), core._corps.end(), cmd.other,
            [](const MilitaryCorps &c, uint64_t id) { return c.id < id; });
        if (it == core._corps.end() || it->id != cmd.other || it->country != cmd.country)
            return "corps_unknown";
        if (it->closing) return "corps_closing";
        if (cmd.op == MCMD_CORPS_REMOVE) return nullptr;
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
    int32_t previous = -1;
    for (size_t i = 0; i < quotas->size(); i += 2) {
        const int32_t unit = (*quotas)[i];
        if (unit <= previous || size_t(unit) >= units.size() || (*quotas)[i + 1] <= 0)
            return "corps_bad_quotas";
        if (!mil::unlocked(core.last_digest(), owner, units[unit].unlock_bit)) return "technology_locked";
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
    if (const char *reason = corps_error(*this, cmd)) {
        static constexpr const char *ops[] = {"military.corps.create", "military.corps.template",
            "military.corps.edit", "military.corps.remove"};
        if (cmd.value > 0) _player_command_rejections.push_back({ops[cmd.op - MCMD_CORPS_CREATE], cmd.value, reason});
        return;
    }
    auto it = std::lower_bound(_corps.begin(), _corps.end(), cmd.other,
        [](const MilitaryCorps &c, uint64_t id) { return c.id < id; });
    if (cmd.op == MCMD_CORPS_REMOVE) {
        if (it->armies.empty() && it->incoming.empty()) _corps.erase(it);
        else {
            it->closing = true;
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
