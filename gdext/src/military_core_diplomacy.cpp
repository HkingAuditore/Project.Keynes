// military_core_diplomacy.cpp - bilateral diplomacy, opinion, treaties,
// bilateral trade policy export, and Route-A alliance call-to-arms
// (with Route-B coalition_id/lead_war_id hooks).

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>
#include <cstdlib>
#include <utility>

namespace pk {

namespace {

inline void canonical_pair(uint64_t a, uint64_t b, uint64_t &lo, uint64_t &hi) {
    if (a < b) { lo = a; hi = b; } else { lo = b; hi = a; }
}

inline int32_t clamp_i32(int32_t v, int32_t lo, int32_t hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

inline uint64_t splitmix64_diplo(uint64_t x) {
    x += 0x9e3779b97f4a7c15ull;
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ull;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebull;
    return x ^ (x >> 31);
}

} // namespace

void MilitaryCore::reset_diplomacy_state() {
    _diplo_directed.clear();
    _diplo_treaties.clear();
    _next_coalition_id = 1;
    ++_diplomacy_revision;
}

const DiplomacyDirectedRow *MilitaryCore::find_diplo_directed(uint64_t from_handle,
                                                              uint64_t to_handle) const {
    if (!from_handle || !to_handle || from_handle == to_handle) return nullptr;
    for (const DiplomacyDirectedRow &row : _diplo_directed) {
        if (row.from_handle == from_handle && row.to_handle == to_handle) return &row;
    }
    return nullptr;
}

DiplomacyDirectedRow &MilitaryCore::ensure_diplo_directed(uint64_t from_handle,
                                                          uint64_t to_handle) {
    for (DiplomacyDirectedRow &row : _diplo_directed) {
        if (row.from_handle == from_handle && row.to_handle == to_handle) return row;
    }
    DiplomacyDirectedRow created;
    created.from_handle = from_handle;
    created.to_handle = to_handle;
    _diplo_directed.push_back(std::move(created));
    // Keep sorted by (from_handle, to_handle) for deterministic hash/save.
    std::sort(_diplo_directed.begin(), _diplo_directed.end(),
              [](const DiplomacyDirectedRow &a, const DiplomacyDirectedRow &b) {
                  if (a.from_handle != b.from_handle) return a.from_handle < b.from_handle;
                  return a.to_handle < b.to_handle;
              });
    for (DiplomacyDirectedRow &row : _diplo_directed) {
        if (row.from_handle == from_handle && row.to_handle == to_handle) return row;
    }
    return _diplo_directed.back();
}

const DiplomacyTreatyRow *MilitaryCore::find_diplo_treaty(uint64_t handle_a,
                                                          uint64_t handle_b) const {
    if (!handle_a || !handle_b || handle_a == handle_b) return nullptr;
    uint64_t lo = 0, hi = 0;
    canonical_pair(handle_a, handle_b, lo, hi);
    for (const DiplomacyTreatyRow &row : _diplo_treaties) {
        if (row.handle_a == lo && row.handle_b == hi) return &row;
    }
    return nullptr;
}

DiplomacyTreatyRow &MilitaryCore::ensure_diplo_treaty(uint64_t handle_a, uint64_t handle_b) {
    uint64_t lo = 0, hi = 0;
    canonical_pair(handle_a, handle_b, lo, hi);
    for (DiplomacyTreatyRow &row : _diplo_treaties) {
        if (row.handle_a == lo && row.handle_b == hi) return row;
    }
    DiplomacyTreatyRow created;
    created.handle_a = lo;
    created.handle_b = hi;
    _diplo_treaties.push_back(created);
    std::sort(_diplo_treaties.begin(), _diplo_treaties.end(),
              [](const DiplomacyTreatyRow &a, const DiplomacyTreatyRow &b) {
                  if (a.handle_a != b.handle_a) return a.handle_a < b.handle_a;
                  return a.handle_b < b.handle_b;
              });
    for (DiplomacyTreatyRow &row : _diplo_treaties) {
        if (row.handle_a == lo && row.handle_b == hi) return row;
    }
    return _diplo_treaties.back();
}

bool MilitaryCore::has_open_borders(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const uint64_t ha = country_handle_for_slot(slot_a);
    const uint64_t hb = country_handle_for_slot(slot_b);
    const DiplomacyTreatyRow *row = find_diplo_treaty(ha, hb);
    return row != nullptr && row->open_borders != 0;
}

bool MilitaryCore::open_borders_withdrawal_active(int32_t slot_a, int32_t slot_b, int64_t day) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row != nullptr && !row->open_borders && row->open_borders_withdrawal_until > 0 &&
           day < row->open_borders_withdrawal_until;
}

bool MilitaryCore::non_aggression_active(int32_t slot_a, int32_t slot_b, int64_t day) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const uint64_t ha = country_handle_for_slot(slot_a);
    const uint64_t hb = country_handle_for_slot(slot_b);
    const DiplomacyTreatyRow *row = find_diplo_treaty(ha, hb);
    if (!row) return false;
    if (row->non_aggression != 0 && (row->non_aggression_until < 0 || day < row->non_aggression_until)) {
        return true;
    }
    if (row->nap_cooldown_until > 0 && day < row->nap_cooldown_until) {
        return true;
    }
    return false;
}

int64_t MilitaryCore::non_aggression_until(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return -1;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    if (!row || !row->non_aggression) return -1;
    return row->non_aggression_until;
}

int64_t MilitaryCore::nap_cooldown_until(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return -1;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    if (!row) return -1;
    return row->nap_cooldown_until;
}

bool MilitaryCore::are_allies(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row != nullptr && row->alliance != 0;
}

bool MilitaryCore::has_embargo(int32_t from_slot, int32_t to_slot) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return false;
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    return row != nullptr && row->embargo != 0;
}

bool MilitaryCore::any_embargo_between(int32_t slot_a, int32_t slot_b) const {
    return has_embargo(slot_a, slot_b) || has_embargo(slot_b, slot_a);
}

int32_t MilitaryCore::bilateral_tariff_default_bp(int32_t from_slot, int32_t to_slot) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return DIPLOMACY_TARIFF_SCALE;
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    return row ? row->tariff_default_bp : DIPLOMACY_TARIFF_SCALE;
}

int32_t MilitaryCore::bilateral_tariff_good_bp(int32_t from_slot, int32_t to_slot,
                                               int32_t good_id) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return DIPLOMACY_TARIFF_SCALE;
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    if (!row) return DIPLOMACY_TARIFF_SCALE;
    for (const DiplomacyGoodTariff &g : row->good_tariffs) {
        if (g.good_id == good_id) return g.mult_bp;
    }
    return row->tariff_default_bp;
}

std::vector<DiplomacyGoodTariff> MilitaryCore::bilateral_good_tariffs(int32_t from_slot,
                                                                      int32_t to_slot) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return {};
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    return row ? row->good_tariffs : std::vector<DiplomacyGoodTariff>{};
}

int32_t MilitaryCore::ally_count(int32_t slot) const {
    const uint64_t h = country_handle_for_slot(slot);
    if (!h) return 0;
    int32_t count = 0;
    for (const DiplomacyTreatyRow &row : _diplo_treaties) {
        if (row.alliance && (row.handle_a == h || row.handle_b == h)) ++count;
    }
    return count;
}

bool MilitaryCore::countries_adjacent(int32_t slot_a, int32_t slot_b,
                                      const MilitaryWorldDigest &digest) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const auto &owners = digest.cell_owner_slot.empty() ? _last_digest.cell_owner_slot : digest.cell_owner_slot;
    const int32_t cells = std::min<int32_t>(_terrain.cell_count, (int32_t)owners.size());
    if (cells <= 0 || _terrain.neighbors.size() < (size_t)cells * 6) return false;
    for (int32_t c = 0; c < cells; ++c) {
        if (owners[(size_t)c] != slot_a) continue;
        for (int k = 0; k < 6; ++k) {
            const int32_t nb = _terrain.neighbors[(size_t)c * 6 + (size_t)k];
            if (nb >= 0 && nb < cells && owners[(size_t)nb] == slot_b) return true;
        }
    }
    return false;
}

void MilitaryCore::adjust_dynamic_opinion(uint64_t from_handle, uint64_t to_handle,
                                          int32_t delta_points) {
    if (!from_handle || !to_handle || from_handle == to_handle || delta_points == 0) return;
    DiplomacyDirectedRow &row = ensure_diplo_directed(from_handle, to_handle);
    const int32_t next = clamp_i32(row.opinion_dynamic_x100 + delta_points * DIPLOMACY_DYNAMIC_SCALE,
                                   DIPLOMACY_OPINION_MIN * DIPLOMACY_DYNAMIC_SCALE,
                                   DIPLOMACY_OPINION_MAX * DIPLOMACY_DYNAMIC_SCALE);
    if (next != row.opinion_dynamic_x100) {
        row.opinion_dynamic_x100 = next;
        ++_diplomacy_revision;
    }
}

DiplomacyOpinionBreakdown MilitaryCore::compute_opinion(int32_t slot_a, int32_t slot_b,
                                                        const MilitaryWorldDigest &digest) const {
    DiplomacyOpinionBreakdown out;
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return out;
    const uint64_t ha = country_handle_for_slot(slot_a);
    const uint64_t hb = country_handle_for_slot(slot_b);
    if (!ha || !hb) return out;

    // 1. Deterministic personality affinity in [-10, +10].
    uint64_t lo = 0, hi = 0;
    canonical_pair(ha, hb, lo, hi);
    const uint64_t h = splitmix64_diplo(_seed ^ (lo * 0x9e3779b185ebca87ull) ^ (hi * 0xc2b2ae3d27d4eb4full));
    out.base_affinity = static_cast<int32_t>(h % 21ull) - 10;

    // 2. Border friction.
    if (countries_adjacent(slot_a, slot_b, digest)) {
        out.border_friction = -10;
    }

    // 3. Relative power balance (slot_a's view of slot_b).
    const int64_t pa = std::max<int64_t>(1, country_power(slot_a));
    const int64_t pb = std::max<int64_t>(1, country_power(slot_b));
    if (pb >= pa * 2) out.power_balance = -10;
    else if (pb * 4 >= pa * 5) out.power_balance = -5;
    else if (pa >= pb * 2) out.power_balance = 5;

    // 4. Common active enemies & common allies.
    int32_t enemy_matches = 0;
    int32_t ally_matches = 0;
    const int32_t n_slots = static_cast<int32_t>(_policy_handle.size());
    for (int32_t c = 0; c < n_slots; ++c) {
        if (c == slot_a || c == slot_b || !_policy_handle[(size_t)c]) continue;
        if (at_war(slot_a, c) && at_war(slot_b, c)) ++enemy_matches;
        if (are_allies(slot_a, c) && are_allies(slot_b, c)) ++ally_matches;
    }
    out.common_enemies = std::min(40, enemy_matches * 20);
    out.common_allies = std::min(20, ally_matches * 10);

    // 5. Active treaties.
    const DiplomacyTreatyRow *treaty = find_diplo_treaty(ha, hb);
    if (treaty) {
        if (treaty->open_borders) out.treaty_bonus += 10;
        if (treaty->non_aggression && (treaty->non_aggression_until < 0 || _last_day < treaty->non_aggression_until)) {
            out.treaty_bonus += 15;
        }
        if (treaty->alliance) out.treaty_bonus += 35;
    }

    // 6. Embargo & bilateral tariff stance.
    const DiplomacyDirectedRow *a_to_b = find_diplo_directed(ha, hb);
    const DiplomacyDirectedRow *b_to_a = find_diplo_directed(hb, ha);
    if (b_to_a && b_to_a->embargo) out.trade_and_tariff -= 30;
    if (a_to_b && a_to_b->embargo) out.trade_and_tariff -= 15;
    if (b_to_a) {
        if (b_to_a->tariff_default_bp > 12000) {
            const int32_t penalty = std::min(20, (b_to_a->tariff_default_bp - 10000) / 2000);
            out.trade_and_tariff -= std::max(5, penalty);
        } else if (b_to_a->tariff_default_bp < 8000) {
            out.trade_and_tariff += (b_to_a->tariff_default_bp <= 5000) ? 10 : 5;
        }
    }

    // 7. War / truce.
    if (at_war(slot_a, slot_b)) {
        out.war_and_truce = -80;
    } else if (truce_active(slot_a, slot_b, std::max<int64_t>(0, _last_day))) {
        out.war_and_truce = -25;
    }

    // 8. Dynamic event modifier (a's memory toward b).
    if (a_to_b) {
        out.dynamic_events = a_to_b->opinion_dynamic_x100 / DIPLOMACY_DYNAMIC_SCALE;
    }

    const int32_t raw = out.base_affinity + out.border_friction + out.power_balance +
                        out.common_enemies + out.common_allies + out.treaty_bonus +
                        out.trade_and_tariff + out.war_and_truce + out.dynamic_events;
    out.total = clamp_i32(raw, DIPLOMACY_OPINION_MIN, DIPLOMACY_OPINION_MAX);
    return out;
}

DiplomacyAcceptanceResult MilitaryCore::evaluate_treaty_acceptance(
        int32_t proposer_slot, int32_t target_slot, uint8_t treaty_kind,
        const MilitaryWorldDigest &digest) const {
    DiplomacyAcceptanceResult res;
    res.threshold = 0;
    if (proposer_slot < 0 || target_slot < 0 || proposer_slot == target_slot) {
        res.primary_reason = "invalid_target";
        return res;
    }
    if (at_war(proposer_slot, target_slot)) {
        res.score = -100;
        res.primary_reason = "at_war";
        res.factors.push_back({"at_war", -100});
        return res;
    }
    if ((treaty_kind == DIPLO_TREATY_OPEN_BORDERS || treaty_kind == DIPLO_TREATY_ALLIANCE) &&
        any_embargo_between(proposer_slot, target_slot)) {
        res.score = -100;
        res.primary_reason = "embargo_active";
        res.factors.push_back({"embargo_active", -100});
        return res;
    }
    if (treaty_kind == DIPLO_TREATY_NON_AGGRESSION) {
        const int64_t cd = nap_cooldown_until(proposer_slot, target_slot);
        if (cd > 0 && _last_day < cd) {
            res.score = -100;
            res.primary_reason = "recent_breach";
            res.factors.push_back({"recent_breach", -100});
            return res;
        }
    }

    // Target's opinion of proposer is the primary driver.
    const DiplomacyOpinionBreakdown op = compute_opinion(target_slot, proposer_slot, digest);
    int32_t score = 0;
    auto add = [&](const char *code, int32_t delta) {
        if (delta == 0) return;
        score += delta;
        res.factors.push_back({code, delta});
    };

    if (treaty_kind == DIPLO_TREATY_OPEN_BORDERS) {
        add("base_reluctance", -10);
        add("opinion", op.total);
        if (are_allies(proposer_slot, target_slot)) add("allies", 30);
        if (non_aggression_active(proposer_slot, target_slot, std::max<int64_t>(0, _last_day)))
            add("non_aggression", 10);
    } else if (treaty_kind == DIPLO_TREATY_NON_AGGRESSION) {
        add("base_reluctance", -5);
        add("opinion", op.total);
        const int64_t p_prop = std::max<int64_t>(1, country_power(proposer_slot));
        const int64_t p_targ = std::max<int64_t>(1, country_power(target_slot));
        if (p_prop >= p_targ) add("deterrence", 10);
        if (has_open_borders(proposer_slot, target_slot)) add("open_borders", 10);
    } else if (treaty_kind == DIPLO_TREATY_ALLIANCE) {
        add("base_reluctance", -35);
        add("opinion", op.total);
        if (op.common_enemies > 0) add("common_enemies", 25);
        if (non_aggression_active(proposer_slot, target_slot, std::max<int64_t>(0, _last_day)))
            add("non_aggression", 15);
        if (has_open_borders(proposer_slot, target_slot)) add("open_borders", 10);
        const int32_t target_allies = ally_count(target_slot);
        if (target_allies > 0) add("existing_allies", -15 * target_allies);
    } else {
        res.primary_reason = "unknown_treaty";
        return res;
    }

    res.score = score;
    res.accepted = score >= res.threshold;
    res.primary_reason = res.accepted ? "accepted" : "opinion_too_low";
    return res;
}

void MilitaryCore::run_diplomacy_daily(int64_t day, const MilitaryWorldDigest & /*digest*/) {
    bool changed = false;
    // Decay dynamic opinion toward 0 (~14 points/year => 4 x100 units/day).
    for (DiplomacyDirectedRow &row : _diplo_directed) {
        if (row.opinion_dynamic_x100 > 0) {
            row.opinion_dynamic_x100 = std::max(0, row.opinion_dynamic_x100 - 4);
        } else if (row.opinion_dynamic_x100 < 0) {
            row.opinion_dynamic_x100 = std::min(0, row.opinion_dynamic_x100 + 4);
        }
    }
    // Expire time-bounded non-aggression pacts & breach cooldowns.
    for (DiplomacyTreatyRow &row : _diplo_treaties) {
        if (row.non_aggression && row.non_aggression_until >= 0 && day >= row.non_aggression_until) {
            row.non_aggression = 0;
            row.non_aggression_until = -1;
            changed = true;
        }
        if (row.nap_cooldown_until >= 0 && day >= row.nap_cooldown_until) {
            row.nap_cooldown_until = -1;
        }
    }
    if (changed) ++_diplomacy_revision;
}

void MilitaryCore::apply_diplomacy_command(const MilitaryCommand &cmd, int64_t day) {
    const int32_t actor = country_slot_for_handle(cmd.country);
    const int32_t target = country_slot_for_handle(cmd.other);
    if (actor < 0 || target < 0 || actor == target) return;
    const uint64_t ha = cmd.country;
    const uint64_t hb = cmd.other;

    switch (cmd.op) {
        case MCMD_DIPLOMACY_OPEN_BORDERS: {
            const bool enable = cmd.count != 0;
            DiplomacyTreatyRow &tr = ensure_diplo_treaty(ha, hb);
            if (enable) {
                if (tr.open_borders) return;
                const DiplomacyAcceptanceResult ev =
                    evaluate_treaty_acceptance(actor, target, DIPLO_TREATY_OPEN_BORDERS, _last_digest);
                if (!ev.accepted) {
                    if (!((size_t)actor < _ai_country.size() && _ai_country[(size_t)actor] != 0)) {
                        _player_command_rejections.push_back(
                            {"diplomacy.open_borders", static_cast<int64_t>(cmd.sequence), ev.primary_reason});
                    }
                    return;
                }
                tr.open_borders = 1;
                tr.open_borders_since = day;
                tr.open_borders_withdrawal_until = -1;
                adjust_dynamic_opinion(ha, hb, 5);
                adjust_dynamic_opinion(hb, ha, 5);
                ++_diplomacy_revision;
            } else {
                if (!tr.open_borders) return;
                tr.open_borders = 0;
                tr.open_borders_since = -1;
                tr.open_borders_withdrawal_until = day + 90;
                adjust_dynamic_opinion(hb, ha, -10);
                ++_diplomacy_revision;
            }
            return;
        }
        case MCMD_DIPLOMACY_NON_AGGRESSION: {
            const bool enable = cmd.count != 0;
            DiplomacyTreatyRow &tr = ensure_diplo_treaty(ha, hb);
            if (enable) {
                if (tr.non_aggression && (tr.non_aggression_until < 0 || day < tr.non_aggression_until)) return;
                const DiplomacyAcceptanceResult ev =
                    evaluate_treaty_acceptance(actor, target, DIPLO_TREATY_NON_AGGRESSION, _last_digest);
                if (!ev.accepted) {
                    if (!((size_t)actor < _ai_country.size() && _ai_country[(size_t)actor] != 0)) {
                        _player_command_rejections.push_back(
                            {"diplomacy.non_aggression", static_cast<int64_t>(cmd.sequence), ev.primary_reason});
                    }
                    return;
                }
                tr.non_aggression = 1;
                tr.non_aggression_until = day + DIPLOMACY_NON_AGGRESSION_DAYS;
                tr.nap_cooldown_until = -1;
                adjust_dynamic_opinion(ha, hb, 10);
                adjust_dynamic_opinion(hb, ha, 10);
                ++_diplomacy_revision;
            } else {
                if (!tr.non_aggression) return;
                tr.non_aggression = 0;
                tr.non_aggression_until = -1;
                // Breaking NAP triggers a 1-year war cooldown and strong opinion hit.
                tr.nap_cooldown_until = day + DIPLOMACY_BREACH_COOLDOWN_DAYS;
                adjust_dynamic_opinion(hb, ha, -35);
                ++_diplomacy_revision;
            }
            return;
        }
        case MCMD_DIPLOMACY_ALLIANCE: {
            const bool enable = cmd.count != 0;
            DiplomacyTreatyRow &tr = ensure_diplo_treaty(ha, hb);
            if (enable) {
                if (tr.alliance) return;
                const DiplomacyAcceptanceResult ev =
                    evaluate_treaty_acceptance(actor, target, DIPLO_TREATY_ALLIANCE, _last_digest);
                if (!ev.accepted) {
                    if (!((size_t)actor < _ai_country.size() && _ai_country[(size_t)actor] != 0)) {
                        _player_command_rejections.push_back(
                            {"diplomacy.alliance", static_cast<int64_t>(cmd.sequence), ev.primary_reason});
                    }
                    return;
                }
                tr.alliance = 1;
                tr.alliance_since = day;
                // Alliance implies open borders so allies can reinforce each other.
                if (!tr.open_borders) {
                    tr.open_borders = 1;
                    tr.open_borders_since = day;
                }
                adjust_dynamic_opinion(ha, hb, 15);
                adjust_dynamic_opinion(hb, ha, 15);
                ++_diplomacy_revision;
            } else {
                if (!tr.alliance) return;
                tr.alliance = 0;
                tr.alliance_since = -1;
                adjust_dynamic_opinion(hb, ha, -30);
                ++_diplomacy_revision;
            }
            return;
        }
        case MCMD_DIPLOMACY_EMBARGO: {
            const bool enable = cmd.count != 0;
            DiplomacyDirectedRow &dir = ensure_diplo_directed(ha, hb);
            const uint8_t next = enable ? 1 : 0;
            if (dir.embargo == next) return;
            dir.embargo = next;
            if (enable) {
                adjust_dynamic_opinion(hb, ha, -20);
                // Embargoing an ally dissolves the alliance.
                if (const DiplomacyTreatyRow *existing = find_diplo_treaty(ha, hb)) {
                    if (existing->alliance) {
                        DiplomacyTreatyRow &tr = ensure_diplo_treaty(ha, hb);
                        tr.alliance = 0;
                        tr.alliance_since = -1;
                    }
                }
            } else {
                adjust_dynamic_opinion(hb, ha, 10);
            }
            ++_diplomacy_revision;
            return;
        }
        case MCMD_DIPLOMACY_TARIFF_DEFAULT: {
            const int32_t bp = clamp_i32(static_cast<int32_t>(cmd.value),
                                         DIPLOMACY_TARIFF_MIN_BP, DIPLOMACY_TARIFF_MAX_BP);
            DiplomacyDirectedRow &dir = ensure_diplo_directed(ha, hb);
            if (dir.tariff_default_bp == bp) return;
            const int32_t prev = dir.tariff_default_bp;
            dir.tariff_default_bp = bp;
            if (bp > prev + 2500) adjust_dynamic_opinion(hb, ha, -5);
            else if (bp + 2500 < prev) adjust_dynamic_opinion(hb, ha, 5);
            ++_diplomacy_revision;
            return;
        }
        case MCMD_DIPLOMACY_TARIFF_GOOD: {
            const int32_t good_id = cmd.count;
            if (good_id < 0) return;
            DiplomacyDirectedRow &dir = ensure_diplo_directed(ha, hb);
            auto &list = dir.good_tariffs;
            if (cmd.value < 0) {
                // Clear override.
                const size_t before = list.size();
                list.erase(std::remove_if(list.begin(), list.end(),
                                          [good_id](const DiplomacyGoodTariff &g) {
                                              return g.good_id == good_id;
                                          }),
                           list.end());
                if (list.size() != before) ++_diplomacy_revision;
                return;
            }
            const int32_t bp = clamp_i32(static_cast<int32_t>(cmd.value),
                                         DIPLOMACY_TARIFF_MIN_BP, DIPLOMACY_TARIFF_MAX_BP);
            for (DiplomacyGoodTariff &g : list) {
                if (g.good_id == good_id) {
                    if (g.mult_bp != bp) {
                        g.mult_bp = bp;
                        ++_diplomacy_revision;
                    }
                    return;
                }
            }
            list.push_back({good_id, bp});
            std::sort(list.begin(), list.end(),
                      [](const DiplomacyGoodTariff &a, const DiplomacyGoodTariff &b) {
                          return a.good_id < b.good_id;
                      });
            ++_diplomacy_revision;
            return;
        }
        default:
            return;
    }
}

void MilitaryCore::on_war_declared_diplomacy(int32_t attacker, int32_t defender,
                                             int32_t lead_war_id, uint64_t coalition_id,
                                             int64_t day) {
    const uint64_t ha = country_handle_for_slot(attacker);
    const uint64_t hb = country_handle_for_slot(defender);
    if (!ha || !hb || attacker == defender) return;

    // 1. Dissolve any peaceful treaties between direct belligerents.
    if (find_diplo_treaty(ha, hb) != nullptr) {
        DiplomacyTreatyRow &tr = ensure_diplo_treaty(ha, hb);
        tr.open_borders = 0;
        tr.open_borders_since = -1;
        tr.non_aggression = 0;
        tr.non_aggression_until = -1;
        tr.alliance = 0;
        tr.alliance_since = -1;
    }
    adjust_dynamic_opinion(hb, ha, -40);
    adjust_dynamic_opinion(ha, hb, -20);
    ++_diplomacy_revision;

    // 2. Snapshot allies of both sides BEFORE spawning secondary wars (no infinite chain).
    std::vector<int32_t> attacker_allies;
    std::vector<int32_t> defender_allies;
    const int32_t n_slots = static_cast<int32_t>(_policy_handle.size());
    for (int32_t c = 0; c < n_slots; ++c) {
        if (c == attacker || c == defender || !_policy_handle[(size_t)c]) continue;
        const bool ally_a = are_allies(c, attacker);
        const bool ally_b = are_allies(c, defender);
        // Rule: if enemy is also our ally (ally to BOTH A and B), stay neutral!
        if (ally_a && ally_b) continue;
        if (ally_a) attacker_allies.push_back(c);
        else if (ally_b) defender_allies.push_back(c);
    }

    auto spawn_ally_war = [&](int32_t ally_slot, int32_t enemy_slot, uint8_t join_reason) {
        if (ally_slot < 0 || enemy_slot < 0 || ally_slot == enemy_slot) return;
        if (at_war(ally_slot, enemy_slot)) return;
        // Double-check mutual ally exclusion and peace barriers.
        if (are_allies(ally_slot, enemy_slot)) return;
        if (truce_active(ally_slot, enemy_slot, day)) return;
        if (non_aggression_active(ally_slot, enemy_slot, day)) return;
        const uint64_t h_ally = country_handle_for_slot(ally_slot);
        const uint64_t h_enemy = country_handle_for_slot(enemy_slot);
        if (!h_ally || !h_enemy) return;

        // Dissolve open borders between ally and enemy.
        if (find_diplo_treaty(h_ally, h_enemy) != nullptr) {
            DiplomacyTreatyRow &tr = ensure_diplo_treaty(h_ally, h_enemy);
            tr.open_borders = 0;
            tr.open_borders_since = -1;
        }
        adjust_dynamic_opinion(h_enemy, h_ally, -25);

        MilitaryWar sub;
        sub.id = next_war_id();
        sub.attacker_slot = ally_slot;
        sub.defender_slot = enemy_slot;
        sub.attacker_handle = h_ally;
        sub.defender_handle = h_enemy;
        sub.start_day = day;
        sub.active = 1;
        sub.coalition_id = coalition_id;
        sub.lead_war_id = lead_war_id;
        sub.join_reason = join_reason;
        _wars.push_back(sub);

        if (_terrain.cell_count > 0 && !_last_digest.cell_owner_slot.empty()) {
            std::vector<int32_t> border_cells;
            for (int32_t cell = 0; cell < _terrain.cell_count; ++cell) {
                const int32_t ctrl = controller_of(cell);
                const int32_t eff = ctrl >= 0 ? ctrl :
                    ((size_t)cell < _last_digest.cell_owner_slot.size() ? _last_digest.cell_owner_slot[(size_t)cell] : -1);
                if (eff == ally_slot || eff == enemy_slot) border_cells.push_back(cell);
            }
            if (!border_cells.empty()) update_front_cells(border_cells);
        }

        MilitaryEvent event;
        event.day = day;
        event.type = MILITARY_EVENT_WAR_DECLARED;
        event.war_id = sub.id;
        event.payload_schema = 20;
        event.cell = -1;
        event.i0 = static_cast<uint64_t>(static_cast<uint32_t>(ally_slot));
        event.i1 = static_cast<uint64_t>(static_cast<uint32_t>(enemy_slot));
        event.i2 = static_cast<uint64_t>(static_cast<uint32_t>(sub.id));
        push_event(event);
    };

    for (int32_t ally : attacker_allies) {
        spawn_ally_war(ally, defender, WAR_JOIN_ALLY_OFFENSIVE);
    }
    for (int32_t ally : defender_allies) {
        spawn_ally_war(ally, attacker, WAR_JOIN_ALLY_DEFENSIVE);
    }
}

void MilitaryCore::on_peace_signed_diplomacy(int32_t slot_a, int32_t slot_b, int64_t /*day*/) {
    const uint64_t ha = country_handle_for_slot(slot_a);
    const uint64_t hb = country_handle_for_slot(slot_b);
    if (!ha || !hb) return;
    adjust_dynamic_opinion(ha, hb, 10);
    adjust_dynamic_opinion(hb, ha, 10);
}

DiplomacyTradePolicySnapshot MilitaryCore::build_diplomacy_trade_policy() const {
    DiplomacyTradePolicySnapshot snap;
    snap.revision = _diplomacy_revision;
    const int32_t n = static_cast<int32_t>(_policy_handle.size());
    snap.country_count = n;
    if (n <= 0) return snap;
    snap.embargo_matrix.assign(static_cast<size_t>(n) * static_cast<size_t>(n), 0);
    snap.tariff_default_bp.assign(static_cast<size_t>(n) * static_cast<size_t>(n),
                                  DIPLOMACY_TARIFF_SCALE);
    for (const DiplomacyDirectedRow &row : _diplo_directed) {
        const int32_t from = country_slot_for_handle(row.from_handle);
        const int32_t to = country_slot_for_handle(row.to_handle);
        if (from < 0 || to < 0 || from >= n || to >= n || from == to) continue;
        if (row.embargo) {
            snap.embargo_matrix[static_cast<size_t>(from) * static_cast<size_t>(n) + static_cast<size_t>(to)] = 1;
            snap.embargo_matrix[static_cast<size_t>(to) * static_cast<size_t>(n) + static_cast<size_t>(from)] = 1;
        }
        snap.tariff_default_bp[static_cast<size_t>(from) * static_cast<size_t>(n) + static_cast<size_t>(to)] =
            row.tariff_default_bp;
        for (const DiplomacyGoodTariff &g : row.good_tariffs) {
            if (g.good_id < 0 || g.good_id > 0xFFFF) continue;
            snap.good_overrides.push_back(
                {DiplomacyTradePolicySnapshot::make_good_key(from, to, g.good_id), g.mult_bp});
        }
    }
    std::sort(snap.good_overrides.begin(), snap.good_overrides.end(),
              [](const DiplomacyTradePolicySnapshot::GoodOverride &a,
                 const DiplomacyTradePolicySnapshot::GoodOverride &b) {
                  return a.key < b.key;
              });
    return snap;
}

} // namespace pk
