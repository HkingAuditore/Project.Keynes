#include "military_core_internal.h"

namespace pk {

const char *MilitaryCore::war_aim_error(const MilitaryCommand &cmd) const {
    if (!MilitaryWarAim::valid(cmd.count, cmd.value, _terrain.cell_count)) return "war_bad_aim";
    const int32_t owner = country_slot_for_handle(cmd.country);
    int32_t enemy = -1;
    if (cmd.op == MCMD_WAR_SET_OBJECTIVE) {
        const auto *war = cmd.other <= INT32_MAX ? find_war_const(int32_t(cmd.other)) : nullptr;
        if (!war || !war->active) return "war_not_found";
        if (owner == war->attacker_slot) enemy = war->defender_slot;
        else if (owner == war->defender_slot) enemy = war->attacker_slot;
        else return "not_a_belligerent";
    } else {
        enemy = country_slot_for_handle(cmd.other);
        if (enemy < 0 || enemy == owner) return "war_bad_opponent";
    }
    if (cmd.count == MPEACE_CEDE_CELL) {
        const size_t cell = size_t(cmd.value);
        if (cell >= _last_digest.cell_owner_slot.size() || _last_digest.cell_owner_slot[cell] != enemy ||
            (owner == _exploration_observer_slot &&
                (cell >= _exploration_explored_view.size() || !_exploration_explored_view[cell])))
            return "war_bad_claim";
    }
    return nullptr;
}

// Called on the immutable publication's construction copy. One pass over the
// ownership column supplies both participants of all ongoing wars.
void MilitaryCore::prepare_war_aims() {
    prepare_campaign_results();
    _known_claims.clear();
    const auto &owners = _last_digest.cell_owner_slot;
    if (owners.empty()) return;
    const bool fighting = std::any_of(_wars.begin(), _wars.end(), [](const auto &war) { return war.active; });
    if (!fighting && _exploration_observer_slot < 0) return;
    struct Land { int64_t owned = 0, occupied = 0; };
    std::vector<Land> totals(_policies.size());
    std::map<std::pair<int32_t, int32_t>, int64_t> occupations;
    const auto observer = _exploration_observer_slot;
    for (size_t i = 0; i < owners.size(); ++i) {
        const int32_t slot = owners[i];
        if (size_t(slot) >= totals.size()) continue;
        if (slot != observer && observer >= 0 && i < _exploration_explored_view.size() &&
            _exploration_explored_view[i]) _known_claims[slot].push_back(int32_t(i));
        if (!fighting) continue;
        auto &land = totals[slot];
        ++land.owned;
        const auto occupier = controller_of(int32_t(i));
        if (occupier >= 0 && occupier != slot) {
            ++land.occupied;
            ++occupations[{slot, occupier}];
        }
    }
    for (auto &war : _wars) {
        if (!war.active) continue;
        for (int side = 0; side < 2; ++side) {
            const int32_t us = side ? war.defender_slot : war.attacker_slot;
            const int32_t enemy = side ? war.attacker_slot : war.defender_slot;
            if (size_t(us) >= totals.size() || size_t(enemy) >= totals.size()) continue;
            auto &aim = war.aims[side];
            aim = {aim.kind, aim.value};
            int32_t focus = -1;
            if (aim.kind == MPEACE_WHITE) {
                const auto &land = totals[us];
                aim.progress_bp = land.owned ? int32_t((land.owned - land.occupied) * 10000 / land.owned) : 0;
                aim.draft_ready = true;
            } else if (aim.kind == MPEACE_ANNEX) {
                const auto held = occupations[{enemy, us}];
                const auto owned = totals[enemy].owned;
                aim.progress_bp = owned ? int32_t(held * 10000 / owned) : 0;
                aim.draft_ready = owned && held == owned;
            } else if (aim.kind == MPEACE_LUMP_SUM) {
                const auto evaluation = evaluate_peace(war.id, side ? war.defender_handle : war.attacker_handle,
                    {MPEACE_LUMP_SUM, 0, 0}, {aim.value * MILITARY_MONEY_SCALE});
                aim.draft_ready = evaluation.valid;
                if (evaluation.valid && evaluation.price_q16 > 0)
                    aim.progress_bp = int32_t(std::min<int64_t>(10000,
                        int64_t(evaluation.willing_q16) * 10000 / evaluation.price_q16));
            } else if (aim.kind == MPEACE_CEDE_CELL) {
                focus = int32_t(aim.value);
                aim.obsolete = size_t(focus) >= owners.size() || owners[focus] != enemy;
                if (aim.obsolete) continue;
                aim.draft_ready = controller_of(focus) == us;
                aim.progress_bp = aim.draft_ready ? 10000 : 0;
            }
            int32_t best = INT32_MAX;
            for (const auto &line : _fronts) {
                if (line.war != war.id || line.last_contact != _last_day || line.edges.empty()) continue;
                for (auto key : line.edges) {
                    const int32_t cell = side ? int32_t(key / 6) : _terrain.neighbors[key];
                    if (size_t(cell) >= owners.size() || (aim.kind == MPEACE_WHITE && owners[cell] != us)) continue;
                    const auto distance = focus >= 0 ? cell_distance(cell, focus) : 0;
                    if (distance < best || (distance == best && line.id < aim.suggested_front)) {
                        best = distance;
                        aim.suggested_front = line.id;
                    }
                }
            }
        }
    }
}

} // namespace pk
