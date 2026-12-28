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
    _diplo_reputations.clear();
    _diplo_proposals.clear();
    _diplo_payments.clear();
    _diplo_notes.clear();
    _next_coalition_id = _next_proposal_id = _next_payment_id = _next_note_id = 1;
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

bool MilitaryCore::nap_treaty_active(int32_t slot_a, int32_t slot_b, int64_t day) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row != nullptr && row->non_aggression != 0 &&
           (row->non_aggression_until < 0 || day < row->non_aggression_until);
}

DiplomacyWarEligibility MilitaryCore::war_eligibility(int32_t attacker, int32_t defender,
                                                      int64_t day) const {
    const uint64_t ha = country_handle_for_slot(attacker);
    const uint64_t hb = country_handle_for_slot(defender);
    if (!ha || !hb || attacker == defender) return {DIPLO_WAR_BAD_TARGET, -1};
    if (at_war(attacker, defender)) return {DIPLO_WAR_ACTIVE, -1};
    int64_t truce = -1;
    for (const MilitaryTruce &t : _truces) {
        if ((t.slot_a == attacker && t.slot_b == defender) ||
            (t.slot_a == defender && t.slot_b == attacker)) truce = std::max(truce, t.until_day);
    }
    if (day < truce) return {DIPLO_WAR_TRUCE, truce};
    if (deal_pending(ha, hb)) return {DIPLO_WAR_DEAL_PENDING, -1};
    const DiplomacyTreatyRow *row = find_diplo_treaty(ha, hb);
    if (!row) return {};
    if (row->alliance) return {DIPLO_WAR_ALLIED, -1};
    if (row->defensive_pact) return {DIPLO_WAR_DEFENSIVE_PACT, -1};
    if (nap_treaty_active(attacker, defender, day)) return {DIPLO_WAR_NAP, row->non_aggression_until};
    // Multiple cooldowns can run at once; report the one that ends last.
    DiplomacyWarBarrier best_barrier = DIPLO_WAR_ALLOWED;
    int64_t best_until = -1;
    const auto consider_cd = [&](DiplomacyWarBarrier b, int64_t until) {
        if (day < until && until > best_until) { best_barrier = b; best_until = until; }
    };
    consider_cd(DIPLO_WAR_NAP_COOLDOWN, row->nap_cooldown_until);
    consider_cd(DIPLO_WAR_ALLIANCE_COOLDOWN, row->alliance_cooldown_until);
    consider_cd(DIPLO_WAR_DEFENSIVE_COOLDOWN, row->defensive_pact_cooldown_until);
    if (best_barrier != DIPLO_WAR_ALLOWED) return {best_barrier, best_until};
    return {};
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

int64_t MilitaryCore::alliance_cooldown_until(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return -1;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row ? row->alliance_cooldown_until : -1;
}

bool MilitaryCore::are_allies(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row != nullptr && row->alliance != 0;
}

bool MilitaryCore::has_defensive_pact(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row != nullptr && row->defensive_pact != 0;
}

int64_t MilitaryCore::defensive_pact_cooldown_until(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return -1;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row ? row->defensive_pact_cooldown_until : -1;
}

bool MilitaryCore::has_trade_agreement(int32_t slot_a, int32_t slot_b, int64_t day) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return false;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row != nullptr && row->trade_agreement != 0 &&
           (row->trade_agreement_until < 0 || day < row->trade_agreement_until);
}

int64_t MilitaryCore::trade_agreement_until(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return -1;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row && row->trade_agreement ? row->trade_agreement_until : -1;
}

int64_t MilitaryCore::trade_agreement_cooldown_until(int32_t slot_a, int32_t slot_b) const {
    if (slot_a < 0 || slot_b < 0 || slot_a == slot_b) return -1;
    const DiplomacyTreatyRow *row = find_diplo_treaty(country_handle_for_slot(slot_a),
                                                     country_handle_for_slot(slot_b));
    return row ? row->trade_agreement_cooldown_until : -1;
}

int32_t MilitaryCore::country_reputation(uint64_t handle) const {
    if (!handle) return 0;
    for (const DiplomacyCountryReputation &row : _diplo_reputations)
        if (row.handle == handle) return row.reputation_x100 / DIPLOMACY_DYNAMIC_SCALE;
    return 0;
}

int32_t MilitaryCore::country_reputation_slot(int32_t slot) const {
    return country_reputation(country_handle_for_slot(slot));
}

void MilitaryCore::adjust_reputation(uint64_t handle, int32_t delta_points) {
    if (!handle || delta_points == 0) return;
    constexpr int32_t lim = DIPLOMACY_REPUTATION_MAX * DIPLOMACY_DYNAMIC_SCALE;
    for (DiplomacyCountryReputation &row : _diplo_reputations) {
        if (row.handle != handle) continue;
        const int32_t next = clamp_i32(row.reputation_x100 + delta_points * DIPLOMACY_DYNAMIC_SCALE, -lim, lim);
        if (next != row.reputation_x100) {
            row.reputation_x100 = next;
            ++_diplomacy_revision;
        }
        return;
    }
    const int32_t next = clamp_i32(delta_points * DIPLOMACY_DYNAMIC_SCALE, -lim, lim);
    if (next == 0) return;
    _diplo_reputations.push_back({handle, next});
    std::sort(_diplo_reputations.begin(), _diplo_reputations.end(),
              [](const DiplomacyCountryReputation &a, const DiplomacyCountryReputation &b) {
                  return a.handle < b.handle;
              });
    ++_diplomacy_revision;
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

int32_t MilitaryCore::bilateral_export_tariff_default_bp(int32_t from_slot, int32_t to_slot) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return DIPLOMACY_TARIFF_SCALE;
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    return row ? row->export_tariff_default_bp : DIPLOMACY_TARIFF_SCALE;
}

int32_t MilitaryCore::bilateral_tariff_good_bp(int32_t from_slot, int32_t to_slot,
                                               int32_t good_id) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return DIPLOMACY_TARIFF_SCALE;
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    if (!row) return DIPLOMACY_TARIFF_SCALE;
    for (const DiplomacyGoodTariff &g : row->good_tariffs) {
        if (g.good_id == good_id && g.import_mult_bp != DIPLOMACY_TARIFF_UNSET) return g.import_mult_bp;
    }
    return row->tariff_default_bp;
}

int32_t MilitaryCore::bilateral_export_tariff_good_bp(int32_t from_slot, int32_t to_slot,
                                                      int32_t good_id) const {
    if (from_slot < 0 || to_slot < 0 || from_slot == to_slot) return DIPLOMACY_TARIFF_SCALE;
    const DiplomacyDirectedRow *row = find_diplo_directed(country_handle_for_slot(from_slot),
                                                          country_handle_for_slot(to_slot));
    if (!row) return DIPLOMACY_TARIFF_SCALE;
    for (const DiplomacyGoodTariff &g : row->good_tariffs) {
        if (g.good_id == good_id && g.export_mult_bp != DIPLOMACY_TARIFF_UNSET) return g.export_mult_bp;
    }
    return row->export_tariff_default_bp;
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

std::vector<uint8_t> MilitaryCore::neighbour_slots(int32_t slot,
                                                   const MilitaryWorldDigest &digest) const {
    std::vector<uint8_t> out(_policy_handle.size(), 0);
    const auto &owners = digest.cell_owner_slot.empty() ? _last_digest.cell_owner_slot : digest.cell_owner_slot;
    const int32_t cells = std::min<int32_t>(_terrain.cell_count, (int32_t)owners.size());
    if (slot < 0 || cells <= 0 || _terrain.neighbors.size() < (size_t)cells * 6) return out;
    for (int32_t c = 0; c < cells; ++c) {
        if (owners[(size_t)c] != slot) continue;
        for (int k = 0; k < 6; ++k) {
            const int32_t nb = _terrain.neighbors[(size_t)c * 6 + (size_t)k];
            if (nb < 0 || nb >= cells) continue;
            const int32_t owner = owners[(size_t)nb];
            if (owner >= 0 && owner != slot && (size_t)owner < out.size()) out[(size_t)owner] = 1;
        }
    }
    return out;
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
                                                        const MilitaryWorldDigest &digest,
        const std::vector<uint8_t> *neighbours, bool lifting_embargo) const {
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
    // `neighbours` belongs to one of the two; the other slot indexes it, and a
    // country never borders itself, so either index answers the question.
    const bool adjacent = neighbours
        ? ((size_t)slot_a < neighbours->size() && (*neighbours)[(size_t)slot_a] != 0) ||
          ((size_t)slot_b < neighbours->size() && (*neighbours)[(size_t)slot_b] != 0)
        : countries_adjacent(slot_a, slot_b, digest);
    if (adjacent) {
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
        if (treaty->trade_agreement && (treaty->trade_agreement_until < 0 || _last_day < treaty->trade_agreement_until)) {
            out.treaty_bonus += 8;
        }
        if (treaty->defensive_pact) out.treaty_bonus += 15;
        if (treaty->alliance) out.treaty_bonus += 35;
    }

    // 6. Embargo & bilateral tariff stance.
    const DiplomacyDirectedRow *a_to_b = find_diplo_directed(ha, hb);
    const DiplomacyDirectedRow *b_to_a = find_diplo_directed(hb, ha);
    if (!lifting_embargo && b_to_a && b_to_a->embargo) out.trade_and_tariff -= 30;
    if (!lifting_embargo && a_to_b && a_to_b->embargo) out.trade_and_tariff -= 15;
    // Read the policy in force, never the act of changing it: stepping a rate up
    // and back must leave the relation where it started.
    if (b_to_a) {
        int32_t penalty = 0;
        const int32_t max_default = std::max(b_to_a->tariff_default_bp, b_to_a->export_tariff_default_bp);
        const int32_t min_default = std::min(b_to_a->tariff_default_bp, b_to_a->export_tariff_default_bp);
        bool raised = max_default > DIPLOMACY_TARIFF_SCALE;
        if (max_default > 12000)
            penalty = std::max(5, (max_default - 10000) / 2000);
        for (const DiplomacyGoodTariff &g : b_to_a->good_tariffs) {
            const int32_t peak = std::max(g.import_mult_bp, g.export_mult_bp);
            if (peak > DIPLOMACY_TARIFF_SCALE) raised = true;
            if (peak > 12000 && penalty < 20) penalty += 2;
        }
        if (penalty > 0) out.trade_and_tariff -= std::min(20, penalty);
        // Halving a tariff nobody pays is not a favour.
        else if (!raised && min_default < 8000 &&
                 ((size_t)slot_b >= digest.country_untaxed_trade.size() || !digest.country_untaxed_trade[(size_t)slot_b]))
            out.trade_and_tariff += min_default <= 5000 ? 10 : 5;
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
        const MilitaryWorldDigest &digest,
        const std::vector<uint8_t> *neighbours, bool lifting_embargo) const {
    DiplomacyAcceptanceResult res;
    res.threshold = 0;
    if (proposer_slot < 0 || target_slot < 0 || proposer_slot == target_slot) {
        res.primary_reason = "invalid_target";
        return res;
    }
    if (const char *blocked = treaty_block_reason(proposer_slot, target_slot, treaty_kind, std::max<int64_t>(0, _last_day));
        blocked && !(lifting_embargo && std::string(blocked) == "embargo_active")) {
        res.score = -100;
        res.primary_reason = blocked;
        res.factors.push_back({blocked, -100});
        return res;
    }

    // Target's opinion of proposer is the primary driver.
    const DiplomacyOpinionBreakdown op = compute_opinion(target_slot, proposer_slot, digest, neighbours, lifting_embargo);
    int32_t score = 0;
    auto add = [&](const char *code, int32_t delta) {
        if (delta == 0) return;
        score += delta;
        res.factors.push_back({code, delta});
    };

    const int32_t rep_delta = country_reputation_slot(proposer_slot) / 4;
    if (treaty_kind == DIPLO_TREATY_OPEN_BORDERS) {
        add("base_reluctance", -10);
        add("opinion", op.total);
        add("reputation", rep_delta);
        if (are_allies(proposer_slot, target_slot)) add("allies", 30);
        if (has_defensive_pact(proposer_slot, target_slot)) add("defensive_pact", 15);
        if (nap_treaty_active(proposer_slot, target_slot, std::max<int64_t>(0, _last_day)))
            add("non_aggression", 10);
    } else if (treaty_kind == DIPLO_TREATY_NON_AGGRESSION) {
        add("base_reluctance", -5);
        add("opinion", op.total);
        add("reputation", rep_delta);
        const int64_t p_prop = std::max<int64_t>(1, country_power(proposer_slot));
        const int64_t p_targ = std::max<int64_t>(1, country_power(target_slot));
        if (p_prop >= p_targ) add("deterrence", 10);
        if (has_open_borders(proposer_slot, target_slot)) add("open_borders", 10);
    } else if (treaty_kind == DIPLO_TREATY_TRADE_AGREEMENT) {
        add("base_reluctance", -10);
        add("opinion", op.total);
        add("reputation", rep_delta);
        if (has_open_borders(proposer_slot, target_slot)) add("open_borders", 10);
        if (nap_treaty_active(proposer_slot, target_slot, std::max<int64_t>(0, _last_day)))
            add("non_aggression", 10);
        if (has_defensive_pact(proposer_slot, target_slot) || are_allies(proposer_slot, target_slot))
            add("allies", 15);
    } else if (treaty_kind == DIPLO_TREATY_DEFENSIVE_PACT) {
        add("base_reluctance", -20);
        add("opinion", op.total);
        add("reputation", rep_delta);
        if (op.common_enemies > 0) add("common_enemies", 20);
        if (nap_treaty_active(proposer_slot, target_slot, std::max<int64_t>(0, _last_day)))
            add("non_aggression", 10);
        if (has_open_borders(proposer_slot, target_slot)) add("open_borders", 5);
        const int32_t target_allies = ally_count(target_slot);
        if (target_allies > 0) add("existing_allies", -10 * target_allies);
    } else if (treaty_kind == DIPLO_TREATY_ALLIANCE) {
        add("base_reluctance", -35);
        add("opinion", op.total);
        add("reputation", rep_delta);
        if (op.common_enemies > 0) add("common_enemies", 25);
        if (has_defensive_pact(proposer_slot, target_slot)) add("defensive_pact", 20);
        if (nap_treaty_active(proposer_slot, target_slot, std::max<int64_t>(0, _last_day)))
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

// Runs before the day's commands. Idle military days are skipped, so memory
// fades by elapsed calendar days rather than by executed steps.
void MilitaryCore::run_diplomacy_daily(int64_t day, int64_t previous_day,
                                       const MilitaryWorldDigest &digest) {
    bool changed = false;
    // A fallen country leaves no treaties behind: a ghost alliance would keep
    // lowering its former partner's interest in new ones.
    const auto gone = [&](uint64_t handle) {
        const int32_t slot = country_slot_for_handle(handle);
        return slot < 0 || (size_t)slot >= digest.country_handle.size() ||
               digest.country_handle[(size_t)slot] != handle;
    };
    const size_t rows = _diplo_directed.size() + _diplo_treaties.size() + _diplo_reputations.size();
    _diplo_directed.erase(std::remove_if(_diplo_directed.begin(), _diplo_directed.end(),
        [&](const DiplomacyDirectedRow &row) { return gone(row.from_handle) || gone(row.to_handle); }),
        _diplo_directed.end());
    _diplo_treaties.erase(std::remove_if(_diplo_treaties.begin(), _diplo_treaties.end(),
        [&](const DiplomacyTreatyRow &row) { return gone(row.handle_a) || gone(row.handle_b); }),
        _diplo_treaties.end());
    _diplo_reputations.erase(std::remove_if(_diplo_reputations.begin(), _diplo_reputations.end(),
        [&](const DiplomacyCountryReputation &row) { return gone(row.handle); }),
        _diplo_reputations.end());
    if (rows != _diplo_directed.size() + _diplo_treaties.size() + _diplo_reputations.size()) changed = true;

    const int64_t elapsed = previous_day < 0 ? 0 : std::max<int64_t>(0, day - previous_day);
    constexpr int64_t whole = (int64_t)DIPLOMACY_OPINION_MAX * DIPLOMACY_DYNAMIC_SCALE;
    const int32_t fade = (int32_t)std::min<int64_t>(std::min(elapsed, whole) * DIPLOMACY_DYNAMIC_DECAY, whole);
    for (DiplomacyDirectedRow &row : _diplo_directed) {
        if (row.opinion_dynamic_x100 > 0) {
            row.opinion_dynamic_x100 = std::max(0, row.opinion_dynamic_x100 - fade);
        } else if (row.opinion_dynamic_x100 < 0) {
            row.opinion_dynamic_x100 = std::min(0, row.opinion_dynamic_x100 + fade);
        }
        if (row.embargo_lift_lock_until >= 0 && day >= row.embargo_lift_lock_until) {
            row.embargo_lift_lock_until = -1;
            changed = true;
        }
        if (row.tariff_lock_until >= 0 && day >= row.tariff_lock_until) {
            row.tariff_lock_until = -1;
            row.tariff_lock_max_bp = DIPLOMACY_TARIFF_MAX_BP;
            changed = true;
        }
    }
    const int32_t rep_fade = (int32_t)std::min<int64_t>(std::min(elapsed, whole) * DIPLOMACY_REPUTATION_DECAY, whole);
    for (DiplomacyCountryReputation &row : _diplo_reputations) {
        if (row.reputation_x100 > 0) row.reputation_x100 = std::max(0, row.reputation_x100 - rep_fade);
        else if (row.reputation_x100 < 0) row.reputation_x100 = std::min(0, row.reputation_x100 + rep_fade);
    }
    // Expire time-bounded pacts and cooldowns.
    for (DiplomacyTreatyRow &row : _diplo_treaties) {
        // Crossing the threshold, not a flag, so skipped days remind once too.
        const int64_t remind = row.non_aggression_until - DIPLOMACY_RENEWAL_DAYS;
        if (row.non_aggression && row.non_aggression_until > day && previous_day < remind && remind <= day)
            note_diplomacy(DIPLO_NOTE_EXPIRING, row.handle_a, row.handle_b, DIPLO_TREATY_NON_AGGRESSION,
                           row.non_aggression_until, day);
        if (row.non_aggression && row.non_aggression_until >= 0 && day >= row.non_aggression_until) {
            note_diplomacy(DIPLO_NOTE_EXPIRED, row.handle_a, row.handle_b, DIPLO_TREATY_NON_AGGRESSION, 0, day);
            row.non_aggression = 0;
            row.non_aggression_until = -1;
            changed = true;
        }
        if (row.trade_agreement && row.trade_agreement_until >= 0 && day >= row.trade_agreement_until) {
            note_diplomacy(DIPLO_NOTE_EXPIRED, row.handle_a, row.handle_b, DIPLO_TREATY_TRADE_AGREEMENT, 0, day);
            row.trade_agreement = 0;
            row.trade_agreement_until = -1;
            changed = true;
        }
        for (int64_t *until : {&row.nap_cooldown_until, &row.alliance_cooldown_until,
                               &row.defensive_pact_cooldown_until, &row.trade_agreement_cooldown_until}) {
            if (*until >= 0 && day >= *until) { *until = -1; changed = true; }
        }
    }
    if (changed) ++_diplomacy_revision;
}

std::vector<std::pair<int32_t, bool>> MilitaryCore::war_call_candidates(
        int32_t attacker, int32_t defender, int64_t day) const {
    // Allies of allies are not asked, and a partner of both sides stays out without blame.
    const int32_t n_slots = static_cast<int32_t>(_policy_handle.size());
    std::vector<std::pair<int32_t, bool>> asked; // ally, defensive
    for (const bool defensive : {false, true}) {
        const int32_t caller = defensive ? defender : attacker, other = defensive ? attacker : defender;
        for (int32_t c = 0; c < n_slots; ++c) {
            if (c == attacker || c == defender || !_policy_handle[(size_t)c]) continue;
            const bool bound_caller = are_allies(c, caller) || (defensive && has_defensive_pact(c, caller));
            const bool bound_other = are_allies(c, other) || (defensive && has_defensive_pact(c, other));
            if (bound_caller && !bound_other && war_eligibility(c, other, day).barrier == DIPLO_WAR_ALLOWED)
                asked.emplace_back(c, defensive);
        }
    }
    return asked;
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
        tr.defensive_pact = 0;
        tr.defensive_pact_since = -1;
        tr.trade_agreement = 0;
        tr.trade_agreement_until = -1;
    }
    adjust_dynamic_opinion(hb, ha, -40);
    adjust_dynamic_opinion(ha, hb, -20);
    ++_diplomacy_revision;

    // 2. Ask each ally (and defensive-pact partner on defense) once.
    for (const auto &[ally, defensive] : war_call_candidates(attacker, defender, day)) {
        const int32_t caller = defensive ? defender : attacker, enemy = defensive ? attacker : defender;
        const uint8_t reason = defensive ? WAR_JOIN_ALLY_DEFENSIVE : WAR_JOIN_ALLY_OFFENSIVE;
        if (human_country(ally)) {
            DiplomacyProposal call;
            call.kind = DIPLO_PROPOSE_CALL_TO_ARMS;
            call.join_reason = reason;
            call.from_handle = country_handle_for_slot(caller);
            call.to_handle = country_handle_for_slot(ally);
            call.war_id = lead_war_id;
            send_proposal(std::move(call), day);
        } else if (ally_will_join(ally, caller, enemy, defensive)) {
            join_war(ally, enemy, lead_war_id, coalition_id, reason, day);
            note_diplomacy(DIPLO_NOTE_JOINED, country_handle_for_slot(ally), country_handle_for_slot(caller),
                           reason, lead_war_id, day);
        } else {
            refuse_call(ally, caller, reason, day);
        }
    }
}

void MilitaryCore::on_peace_signed_diplomacy(const MilitaryWar &war, bool annexed, int64_t day) {
    const uint64_t ha = war.attacker_handle, hb = war.defender_handle;
    note_diplomacy(DIPLO_NOTE_PEACE, ha, hb, 0, war.id, day);
    if (annexed) return;
    adjust_dynamic_opinion(ha, hb, 10);
    adjust_dynamic_opinion(hb, ha, 10);
    if (war.lead_war_id == war.id) offer_coalition_peace(war.id, day);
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
    snap.export_tariff_default_bp.assign(static_cast<size_t>(n) * static_cast<size_t>(n),
                                         DIPLOMACY_TARIFF_SCALE);
    for (const DiplomacyDirectedRow &row : _diplo_directed) {
        const int32_t from = country_slot_for_handle(row.from_handle);
        const int32_t to = country_slot_for_handle(row.to_handle);
        if (from < 0 || to < 0 || from >= n || to >= n || from == to) continue;
        const size_t idx = static_cast<size_t>(from) * static_cast<size_t>(n) + static_cast<size_t>(to);
        if (row.embargo) {
            snap.embargo_matrix[idx] = 1;
            snap.embargo_matrix[static_cast<size_t>(to) * static_cast<size_t>(n) + static_cast<size_t>(from)] = 1;
        }
        snap.tariff_default_bp[idx] = row.tariff_default_bp;
        snap.export_tariff_default_bp[idx] = row.export_tariff_default_bp;
        for (const DiplomacyGoodTariff &g : row.good_tariffs) {
            if (g.good_id < 0 || g.good_id > 0xFFFF) continue;
            if (g.import_mult_bp == DIPLOMACY_TARIFF_UNSET && g.export_mult_bp == DIPLOMACY_TARIFF_UNSET) continue;
            snap.good_overrides.push_back(
                {DiplomacyTradePolicySnapshot::make_good_key(from, to, g.good_id),
                 g.import_mult_bp, g.export_mult_bp});
        }
    }
    // Active trade agreements guarantee no embargo and <= preferential tariff cap.
    const int64_t day = std::max<int64_t>(0, _last_day);
    for (const DiplomacyTreatyRow &tr : _diplo_treaties) {
        if (!tr.trade_agreement || (tr.trade_agreement_until >= 0 && day >= tr.trade_agreement_until)) continue;
        const int32_t a = country_slot_for_handle(tr.handle_a);
        const int32_t b = country_slot_for_handle(tr.handle_b);
        if (a < 0 || b < 0 || a >= n || b >= n || a == b) continue;
        const size_t ab = static_cast<size_t>(a) * static_cast<size_t>(n) + static_cast<size_t>(b);
        const size_t ba = static_cast<size_t>(b) * static_cast<size_t>(n) + static_cast<size_t>(a);
        snap.embargo_matrix[ab] = 0;
        snap.embargo_matrix[ba] = 0;
        snap.tariff_default_bp[ab] = std::min(snap.tariff_default_bp[ab], DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP);
        snap.tariff_default_bp[ba] = std::min(snap.tariff_default_bp[ba], DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP);
        snap.export_tariff_default_bp[ab] = std::min(snap.export_tariff_default_bp[ab], DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP);
        snap.export_tariff_default_bp[ba] = std::min(snap.export_tariff_default_bp[ba], DIPLOMACY_TRADE_AGREEMENT_TARIFF_BP);
    }
    std::sort(snap.good_overrides.begin(), snap.good_overrides.end(),
              [](const DiplomacyTradePolicySnapshot::GoodOverride &a,
                 const DiplomacyTradePolicySnapshot::GoodOverride &b) {
                  return a.key < b.key;
              });
    return snap;
}

} // namespace pk
