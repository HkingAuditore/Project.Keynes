// military_core_diplomacy_trade.cpp - bilateral diplomacy trade table:
// pure integer deterministic valuation, validation, and atomic settlement
// (cash, territory cells, treaties, and locked trade-policy promises).

#include "military_core.h"
#include "military_core_internal.h"

#include <algorithm>
#include <set>

namespace pk {

using namespace mil;

namespace {

// A gift or trade payment answers when its cash receipt arrives.
static constexpr char kTradeAnswerLater[] = "answer_later";

inline int32_t clamp_i32(int32_t v, int32_t lo, int32_t hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

// Convert cash (MONEY_SCALE) to target-perspective valuation points.
// 100% of target's annual revenue ~= 120 trade points (capped to prevent overflow).
int32_t cash_to_points(int64_t amount, int64_t target_revenue, bool target_low_cash) {
    if (amount <= 0) return 0;
    const int64_t income = std::max<int64_t>(MILITARY_MONEY_SCALE * 10, target_revenue);
    // base: 120 points per annual revenue, scaled up 20% when target treasury is tight.
    const int64_t mult = target_low_cash ? 144 : 120;
    const int64_t pts = mul_div(std::min<int64_t>(amount, income * 50), mult, income);
    return (int32_t)std::clamp<int64_t>(pts, 0, 100000);
}

// Inverse of cash_to_points: smallest whole currency unit amount yielding >= need_points.
int64_t points_to_cash(int32_t need_points, int64_t target_revenue, bool target_low_cash) {
    if (need_points <= 0) return 0;
    const int64_t income = std::max<int64_t>(MILITARY_MONEY_SCALE * 10, target_revenue);
    const int64_t mult = target_low_cash ? 144 : 120;
    // cash_to_points caps the amount at 50 years of income. Never search past that cap.
    if (need_points > 50 * mult) return -1;
    const int64_t raw = ceil_div_pos(mul_div(income, need_points, 1), mult);
    return ceil_div_pos(raw, MILITARY_MONEY_SCALE) * MILITARY_MONEY_SCALE;
}

// Required value ratio (bp, 10000 = 1.00x) demanded by target based on opinion & reputation.
int32_t required_trade_ratio_bp(int32_t opinion, int32_t proposer_rep) {
    // opinion +100 -> 8500 bp (0.85x), opinion 0 -> 10500 bp (1.05x), opinion -60 -> 15300 bp (1.53x)
    int32_t ratio = 10500;
    if (opinion >= 0) {
        ratio -= (opinion * 20); // up to -2000 bp at +100
    } else {
        ratio += (-opinion * 80); // up to +4800 bp at -60
    }
    // Low proposer reputation increases suspicion; high reputation slightly eases terms.
    if (proposer_rep < 0) ratio += (-proposer_rep * 35);
    else ratio -= std::min(500, proposer_rep * 5);
    return clamp_i32(ratio, 8000, 20000);
}

// Promise credibility multiplier (bp) for non-tangible commitments (treaties / policy locks).
int32_t promise_credibility_bp(int32_t proposer_rep) {
    if (proposer_rep >= 0) return 10000 + std::min(1000, proposer_rep * 10);
    return clamp_i32(10000 + proposer_rep * 60, 4000, 10000);
}

} // namespace

bool MilitaryCore::encode_trade_items(const std::vector<DiplomacyTradeItem> &items,
                                      std::vector<int32_t> &ints, std::vector<int64_t> &longs) {
    ints.clear();
    longs.clear();
    if (items.empty() || items.size() > DIPLOMACY_TRADE_MAX_ITEMS) return false;
    ints.reserve(items.size() * 3);
    longs.reserve(items.size());
    for (const DiplomacyTradeItem &it : items) {
        if (it.kind < DIPLO_ITEM_CASH || it.kind > DIPLO_ITEM_TARIFF_CAP || it.side > 1) return false;
        ints.push_back(static_cast<int32_t>(it.kind));
        ints.push_back(static_cast<int32_t>(it.side));
        ints.push_back(it.subject);
        longs.push_back(it.amount);
    }
    return true;
}

bool MilitaryCore::decode_trade_items(const std::vector<int32_t> &ints, const std::vector<int64_t> &longs,
                                      std::vector<DiplomacyTradeItem> &out) {
    out.clear();
    if (ints.empty() || (ints.size() % 3) != 0) return false;
    const size_t n = ints.size() / 3;
    if (n > DIPLOMACY_TRADE_MAX_ITEMS || longs.size() != n) return false;
    out.reserve(n);
    for (size_t i = 0; i < n; ++i) {
        const int32_t kind = ints[i * 3 + 0];
        const int32_t side = ints[i * 3 + 1];
        const int32_t subject = ints[i * 3 + 2];
        const int64_t amount = longs[i];
        if (kind < DIPLO_ITEM_CASH || kind > DIPLO_ITEM_TARIFF_CAP || side < 0 || side > 1) return false;
        out.push_back({static_cast<uint8_t>(kind), static_cast<uint8_t>(side), subject, amount});
    }
    return true;
}

bool MilitaryCore::cell_tradeable(int32_t owner_slot, int32_t cell, const MilitaryWorldDigest &digest,
                                  const char **reason_out) const {
    const auto fail = [&](const char *r) {
        if (reason_out) *reason_out = r;
        return false;
    };
    const auto &owners = digest.cell_owner_slot.empty() ? _last_digest.cell_owner_slot : digest.cell_owner_slot;
    const auto &capitals = digest.country_capital_cell.empty()
        ? _last_digest.country_capital_cell : digest.country_capital_cell;
    if (owner_slot < 0 || cell < 0 || static_cast<size_t>(cell) >= owners.size())
        return fail("trade_cell_invalid");
    if (owners[static_cast<size_t>(cell)] != owner_slot)
        return fail("trade_cell_not_owned");
    if (static_cast<size_t>(owner_slot) < capitals.size() && capitals[static_cast<size_t>(owner_slot)] == cell)
        return fail("trade_cell_is_capital");
    const int32_t ctrl = controller_of(cell);
    if (ctrl >= 0 && ctrl != owner_slot)
        return fail("trade_cell_occupied");
    for (const MilitaryEngagement &e : _engagements) {
        if (e.active && (e.cell_a == cell || e.cell_b == cell)) return fail("trade_cell_in_combat");
    }
    return true;
}

int32_t MilitaryCore::trade_cell_value_for(int32_t cell, int32_t owner_slot, int32_t evaluator_slot,
                                           bool evaluator_is_owner, const MilitaryWorldDigest &digest) const {
    const auto &owners = digest.cell_owner_slot.empty() ? _last_digest.cell_owner_slot : digest.cell_owner_slot;
    const auto &capitals = digest.country_capital_cell.empty()
        ? _last_digest.country_capital_cell : digest.country_capital_cell;
    const auto &pops = digest.cell_population.empty() ? _last_digest.cell_population : digest.cell_population;

    // 1. Base intrinsic value from cell economic/terrain value + population.
    const int64_t base_q16 = std::max<int64_t>(MILITARY_Q16, cell_value_q16(cell));
    const int64_t pop = (cell >= 0 && static_cast<size_t>(cell) < pops.size()) ? std::max<int64_t>(0, pops[(size_t)cell]) : 0;
    // Scale to ~25..400 base trade points.
    int64_t base_pts = 20 + (base_q16 / (4 * MILITARY_Q16)) + (pop / 500);
    base_pts = std::clamp<int64_t>(base_pts, 25, 600);

    // 2. Spatial context: adjacency to owner, adjacency to buyer, distance to capitals.
    int32_t adj_owner = 0;
    int32_t adj_eval = 0;
    const int32_t other_slot = evaluator_is_owner ? -1 : evaluator_slot;
    if (cell >= 0 && cell < _terrain.cell_count && _terrain.neighbors.size() >= (size_t)_terrain.cell_count * 6) {
        for (int k = 0; k < 6; ++k) {
            const int32_t nb = _terrain.neighbors[(size_t)cell * 6 + (size_t)k];
            if (nb < 0 || (size_t)nb >= owners.size()) continue;
            if (owners[(size_t)nb] == owner_slot) ++adj_owner;
            if (other_slot >= 0 && owners[(size_t)nb] == other_slot) ++adj_eval;
        }
    }
    const int32_t owner_cap = (owner_slot >= 0 && (size_t)owner_slot < capitals.size()) ? capitals[(size_t)owner_slot] : -1;
    const int32_t eval_cap = (evaluator_slot >= 0 && (size_t)evaluator_slot < capitals.size()) ? capitals[(size_t)evaluator_slot] : -1;
    const int32_t dist_owner_cap = (owner_cap >= 0 && cell >= 0) ? cell_distance(cell, owner_cap) : 10;
    const int32_t dist_eval_cap = (eval_cap >= 0 && cell >= 0) ? cell_distance(cell, eval_cap) : 10;

    int32_t factor_bp = 10000;
    if (evaluator_is_owner) {
        // Seller's reluctance: homeland & capital-adjacent cells are heavily prized; isolated exclaves cheaper.
        factor_bp = 13500; // baseline seller premium (so you can't buy land cheaply)
        if (dist_owner_cap <= 1) factor_bp += 12000;       // capital ring: extreme reluctance
        else if (dist_owner_cap <= 3) factor_bp += 4500;   // core heartland
        if (adj_owner == 0) factor_bp -= 3500;             // isolated exclave: easier to part with
        else if (adj_owner >= 4) factor_bp += 2500;        // interior core cell
        // Count total owned cells: tiny countries refuse to shrink cheaply.
        int32_t total_owned = 0;
        for (int32_t o : owners) if (o == owner_slot) ++total_owned;
        if (total_owned <= 3) factor_bp += 10000;
        else if (total_owned <= 6) factor_bp += 4000;
    } else {
        // Buyer's valuation: bordering our territory is much more valuable than a distant exclave.
        if (adj_eval > 0) factor_bp += 2000 + std::min(1500, adj_eval * 400);
        else if (dist_eval_cap > 12) factor_bp -= 3500;    // distant exclave discount
        else if (dist_eval_cap > 6) factor_bp -= 2000;
    }
    factor_bp = clamp_i32(factor_bp, 4000, 35000);
    return (int32_t)std::max<int64_t>(10, mul_div(base_pts, factor_bp, 10000));
}

DiplomacyTradeEvaluation MilitaryCore::evaluate_trade_offer(
        int32_t proposer_slot, int32_t target_slot,
        const std::vector<DiplomacyTradeItem> &items,
        const MilitaryWorldDigest &digest,
        const std::vector<uint8_t> *neighbours) const {
    DiplomacyTradeEvaluation out;
    const auto reject = [&](const char *reason) {
        out.valid = false;
        out.accepted = false;
        out.reason = reason;
        return out;
    };
    if (proposer_slot < 0 || target_slot < 0 || proposer_slot == target_slot)
        return reject("trade_invalid_target");
    const uint64_t h_prop = country_handle_for_slot(proposer_slot);
    const uint64_t h_targ = country_handle_for_slot(target_slot);
    if (!h_prop || !h_targ) return reject("trade_invalid_target");
    if (at_war(proposer_slot, target_slot)) return reject("at_war");
    if (deal_pending(h_prop, h_targ)) return reject("deal_pending");
    if (items.empty() || items.size() > DIPLOMACY_TRADE_MAX_ITEMS) return reject("trade_empty_or_too_large");

    const int64_t day = std::max<int64_t>(0, _last_day);
    // Structural & ownership validation.
    int32_t prop_ceded_cells = 0, targ_ceded_cells = 0;
    bool has_cash_give = false, has_cash_want = false;
    int64_t offered_cash = 0;
    int64_t cash_amount = 0;
    int32_t offered_cash_points = 0;
    std::set<int32_t> seen_cells;
    std::set<uint8_t> seen_treaties;
    bool needs_lift = false;
    bool lift_embargo_side[2] = {false, false};
    bool tariff_cap_side[2] = {false, false};

    for (const DiplomacyTradeItem &it : items) {
        if (it.side > 1) return reject("trade_bad_item");
        const int32_t giver = it.side == 0 ? proposer_slot : target_slot;
        const int32_t receiver = it.side == 0 ? target_slot : proposer_slot;
        switch (it.kind) {
            case DIPLO_ITEM_CASH:
                if (it.amount <= 0) return reject("trade_bad_cash");
                cash_amount = it.amount;
                if (it.side == 0) {
                    if (has_cash_give) return reject("trade_duplicate_cash");
                    has_cash_give = true;
                } else {
                    if (has_cash_want) return reject("trade_duplicate_cash");
                    has_cash_want = true;
                }
                if (has_cash_give && has_cash_want) return reject("trade_both_sides_cash");
                break;
            case DIPLO_ITEM_CELL: {
                if (!seen_cells.insert(it.subject).second) return reject("trade_duplicate_cell");
                const char *cell_err = nullptr;
                if (!cell_tradeable(giver, it.subject, digest, &cell_err)) return reject(cell_err);
                if (it.side == 0) ++prop_ceded_cells;
                else ++targ_ceded_cells;
                break;
            }
            case DIPLO_ITEM_TREATY: {
                if (it.subject < DIPLO_TREATY_OPEN_BORDERS || it.subject > DIPLO_TREATY_TRADE_AGREEMENT)
                    return reject("trade_bad_treaty");
                const uint8_t tk = static_cast<uint8_t>(it.subject);
                if (!seen_treaties.insert(tk).second) return reject("trade_duplicate_treaty");
                if (treaty_in_force(proposer_slot, target_slot, tk, day) &&
                    !treaty_renewable(proposer_slot, target_slot, tk, day)) return reject("treaty_already_active");
                if (const char *blk = treaty_block_reason(proposer_slot, target_slot, tk, day)) {
                    if (std::string(blk) != "embargo_active") return reject(blk);
                    needs_lift = true;
                }
                break;
            }
            case DIPLO_ITEM_LIFT_EMBARGO:
                if (lift_embargo_side[it.side]) return reject("trade_duplicate_policy");
                lift_embargo_side[it.side] = true;
                if (!has_embargo(giver, receiver)) return reject("trade_no_embargo_to_lift");
                break;
            case DIPLO_ITEM_TARIFF_CAP:
                if (tariff_cap_side[it.side]) return reject("trade_duplicate_policy");
                tariff_cap_side[it.side] = true;
                if (it.subject < DIPLOMACY_TARIFF_MIN_BP || it.subject > DIPLOMACY_TARIFF_SCALE)
                    return reject("trade_bad_tariff_cap");
                if (bilateral_tariff_default_bp(giver, receiver) <= it.subject &&
                    ensure_diplo_directed_const_lock_check(giver, receiver, it.subject, day))
                    return reject("trade_tariff_already_lower");
                break;
            default:
                return reject("trade_bad_item");
        }
    }
    const bool lifting_embargo = (lift_embargo_side[0] || lift_embargo_side[1]) &&
        (lift_embargo_side[0] || !has_embargo(proposer_slot, target_slot)) &&
        (lift_embargo_side[1] || !has_embargo(target_slot, proposer_slot));
    if (needs_lift && !lifting_embargo) return reject("embargo_active");
    if (cash_amount > 0) {
        if (last_country_cash(has_cash_give ? proposer_slot : target_slot) < cash_amount)
            return reject(has_cash_give ? "trade_treasury_short" : "trade_target_treasury_short");
        for (const MilitaryReparation &row : _reparations)
            if ((row.payer == h_prop && row.receiver == h_targ) || (row.payer == h_targ && row.receiver == h_prop))
                return reject("deal_reparations_due");
    }
    // Only territory trades need a map scan. Treaty quotes are published for every partner.
    if (prop_ceded_cells || targ_ceded_cells) {
        const auto &owners = digest.cell_owner_slot.empty() ? _last_digest.cell_owner_slot : digest.cell_owner_slot;
        if ((prop_ceded_cells && std::count(owners.begin(), owners.end(), proposer_slot) <= prop_ceded_cells) ||
            (targ_ceded_cells && std::count(owners.begin(), owners.end(), target_slot) <= targ_ceded_cells))
            return reject("trade_cannot_cede_last_cell");
    }

    out.opinion = compute_opinion(target_slot, proposer_slot, digest, neighbours, lifting_embargo).total;
    out.proposer_reputation = country_reputation(h_prop);
    out.required_ratio_bp = required_trade_ratio_bp(out.opinion, out.proposer_reputation);
    out.valid = true;

    // Opinion hard floor for AI negotiations (still valid for human review / UI display).
    if (out.opinion < DIPLOMACY_TRADE_MIN_OPINION) {
        out.accepted = false;
        out.reason = "opinion_too_low";
        return out;
    }

    const int64_t quoted = size_t(target_slot) < _trade_quote_income.size() ? _trade_quote_income[target_slot] : -1;
    const int64_t target_rev = quoted >= 0 ? quoted : annual_revenue_q16(target_slot);
    const bool target_low_cash = last_country_cash(target_slot) < target_rev / 3;
    const int32_t cred_bp = promise_credibility_bp(out.proposer_reputation);

    for (const DiplomacyTradeItem &it : items) {
        DiplomacyTradeItemValuation val{it.kind, it.side, it.subject, it.amount, 0, ""};
        if (it.kind == DIPLO_ITEM_CASH) {
            int32_t pts = cash_to_points(it.amount, target_rev, target_low_cash);
            // Target values parting with its own cash slightly higher than receiving it.
            if (it.side == 1) pts = std::max(1, (int32_t)mul_div(pts, target_low_cash ? 13000 : 11500, 10000));
            val.value = pts;
            val.note = it.side == 0 ? "cash_received" : "cash_paid";
            if (it.side == 0) {
                offered_cash = it.amount;
                offered_cash_points = pts;
                out.give_value += pts;
            } else out.want_value += pts;
        } else if (it.kind == DIPLO_ITEM_CELL) {
            const int32_t owner_slot = it.side == 0 ? proposer_slot : target_slot;
            const bool eval_is_owner = (it.side == 1);
            const int32_t pts = trade_cell_value_for(it.subject, owner_slot, target_slot, eval_is_owner, digest);
            val.value = pts;
            val.note = eval_is_owner ? "cell_ceded" : "cell_gained";
            if (it.side == 0) out.give_value += pts;
            else out.want_value += pts;
        } else if (it.kind == DIPLO_ITEM_TREATY) {
            const DiplomacyAcceptanceResult ev =
                evaluate_treaty_acceptance(proposer_slot, target_slot, static_cast<uint8_t>(it.subject), digest, neighbours,
                                           lifting_embargo);
            // Positive score means target wants the treaty (counts as give_value);
            // negative score means target is reluctant (counts as want_value cost).
            if (ev.score >= 0) {
                const int32_t pts = (int32_t)mul_div(std::max(5, ev.score * 2), cred_bp, 10000);
                val.value = pts;
                val.note = "treaty_desired";
                out.give_value += pts;
            } else {
                // Hard reluctance cap: if treaty acceptance score is extremely negative (< -60),
                // AI refuses to sell this treaty for mere money/land.
                if (ev.score < -60) {
                    val.value = -ev.score * 4;
                    val.note = "treaty_unacceptable";
                    out.items.push_back(val);
                    out.accepted = false;
                    out.reason = ev.primary_reason;
                    return out;
                }
                // Two willingness points per trade point, about 0.42% of income per point at parity.
                const int32_t cost = (1 - ev.score) / 2;
                val.value = cost;
                val.note = "treaty_concession";
                out.want_value += cost;
            }
        } else if (it.kind == DIPLO_ITEM_LIFT_EMBARGO) {
            const int32_t base = 45;
            if (it.side == 0) {
                const int32_t pts = (int32_t)mul_div(base, cred_bp, 10000);
                val.value = pts;
                val.note = "embargo_lifted_for_us";
                out.give_value += pts;
            } else {
                val.value = base + 15;
                val.note = "embargo_lifted_by_us";
                out.want_value += val.value;
            }
        } else if (it.kind == DIPLO_ITEM_TARIFF_CAP) {
            const int32_t giver = it.side == 0 ? proposer_slot : target_slot;
            const int32_t receiver = it.side == 0 ? target_slot : proposer_slot;
            const int32_t cur_bp = bilateral_tariff_default_bp(giver, receiver);
            const int32_t drop_bp = std::max(1000, cur_bp - it.subject);
            const int32_t base = clamp_i32(drop_bp / 250, 8, 60);
            if (it.side == 0) {
                const int32_t pts = (int32_t)mul_div(base, cred_bp, 10000);
                val.value = pts;
                val.note = "tariff_cap_for_us";
                out.give_value += pts;
            } else {
                val.value = base + 10;
                val.note = "tariff_cap_by_us";
                out.want_value += val.value;
            }
        }
        out.items.push_back(val);
    }

    // Must offer something meaningful if demanding anything; pure gifts are always welcome.
    const int32_t required_give = out.want_value <= 0
        ? 0
        : (int32_t)ceil_div_pos(mul_div(out.want_value, out.required_ratio_bp, 1), 10000);
    out.net_score = out.give_value - required_give;
    out.accepted = out.net_score >= 0 && (out.give_value > 0 || out.want_value == 0);
    if (out.accepted) {
        out.reason = "accepted";
        out.cash_to_balance = 0;
    } else {
        out.reason = "offer_value_too_low";
        const int32_t deficit = std::max(1, required_give - out.give_value);
        // Only quote cash_to_balance when proposer is not also demanding cash from target.
        if (!has_cash_want) {
            const int64_t total = points_to_cash(deficit + offered_cash_points, target_rev, target_low_cash);
            if (total > offered_cash) out.cash_to_balance = total - offered_cash;
        }
    }
    return out;
}

bool MilitaryCore::ensure_diplo_directed_const_lock_check(int32_t giver, int32_t receiver,
                                                          int32_t cap_bp, int64_t day) const {
    const DiplomacyDirectedRow *dir =
        find_diplo_directed(country_handle_for_slot(giver), country_handle_for_slot(receiver));
    return dir != nullptr && dir->tariff_lock_until > day && dir->tariff_lock_max_bp <= cap_bp;
}

void MilitaryCore::commit_trade_bundle(uint64_t proposer, uint64_t target,
                                       const std::vector<DiplomacyTradeItem> &items, int64_t day) {
    const int32_t prop_slot = country_slot_for_handle(proposer);
    const int32_t targ_slot = country_slot_for_handle(target);
    if (prop_slot < 0 || targ_slot < 0) return;

    // 1. Lift embargoes first so treaties in the same bundle are cleanly unblocked.
    for (const DiplomacyTradeItem &it : items) {
        if (it.kind != DIPLO_ITEM_LIFT_EMBARGO) continue;
        const uint64_t giver = it.side == 0 ? proposer : target;
        const uint64_t receiver = it.side == 0 ? target : proposer;
        DiplomacyDirectedRow &dir = ensure_diplo_directed(giver, receiver);
        dir.embargo = 0;
        dir.trade_policy_day = day;
        dir.embargo_lift_lock_until = std::max(dir.embargo_lift_lock_until, day + DIPLOMACY_POLICY_LOCK_DAYS);
    }
    // 2. Apply tariff caps with lock period.
    for (const DiplomacyTradeItem &it : items) {
        if (it.kind != DIPLO_ITEM_TARIFF_CAP) continue;
        const uint64_t giver = it.side == 0 ? proposer : target;
        const uint64_t receiver = it.side == 0 ? target : proposer;
        DiplomacyDirectedRow &dir = ensure_diplo_directed(giver, receiver);
        dir.tariff_default_bp = std::min(dir.tariff_default_bp, it.subject);
        dir.export_tariff_default_bp = std::min(dir.export_tariff_default_bp, it.subject);
        dir.trade_policy_day = day;
        dir.tariff_lock_until = std::max(dir.tariff_lock_until, day + DIPLOMACY_POLICY_LOCK_DAYS);
        dir.tariff_lock_max_bp = std::min(dir.tariff_lock_max_bp, it.subject);
    }
    // 3. Emit territory transfer intents.
    for (const DiplomacyTradeItem &it : items) {
        if (it.kind != DIPLO_ITEM_CELL) continue;
        const uint64_t to_country = it.side == 0 ? target : proposer;
        MilitaryIntent intent;
        intent.kind = MILITARY_INTENT_TRANSFER_TERRITORY;
        intent.cell = it.subject;
        intent.count = 1;
        intent.country_b = to_country;
        _war_intents.push_back(intent);
    }
    // 4. Sign bundled treaties.
    for (const DiplomacyTradeItem &it : items) {
        if (it.kind != DIPLO_ITEM_TREATY) continue;
        sign_treaty(static_cast<uint8_t>(it.subject), proposer, target, day);
    }
    // A single treaty has the same goodwill and history as a direct proposal.
    if (items.size() == 1 && items.front().kind == DIPLO_ITEM_TREATY) return;
    adjust_dynamic_opinion(proposer, target, 5);
    adjust_dynamic_opinion(target, proposer, 5);
    ++_diplomacy_revision;
    note_diplomacy(DIPLO_NOTE_TRADE_DEAL, proposer, target, static_cast<uint8_t>(items.size()), 0, day);
}

const char *MilitaryCore::execute_trade_command(const MilitaryCommand &cmd, int32_t actor, int32_t target,
                                                int64_t day) {
    std::vector<DiplomacyTradeItem> items;
    if (!decode_trade_items(cmd.ints, cmd.longs, items)) return "trade_bad_arguments";

    const DiplomacyTradeEvaluation ev = evaluate_trade_offer(actor, target, items, _last_digest);
    if (!ev.valid) return ev.reason;

    const uint64_t ha = cmd.country;
    const uint64_t hb = cmd.other;

    // Identify optional cash leg (at most one side after validation).
    uint64_t payer = 0, receiver = 0;
    int64_t cash_amount = 0;
    for (const DiplomacyTradeItem &it : items) {
        if (it.kind != DIPLO_ITEM_CASH) continue;
        payer = it.side == 0 ? ha : hb;
        receiver = it.side == 0 ? hb : ha;
        cash_amount = it.amount;
    }
    // Human target: enqueue envoy proposal so the player answers via event system.
    if (human_country(target)) {
        DiplomacyProposal envoy;
        envoy.kind = DIPLO_PROPOSE_TRADE;
        envoy.from_handle = ha;
        envoy.to_handle = hb;
        envoy.ints = cmd.ints;
        envoy.longs = cmd.longs;
        if (!send_proposal(std::move(envoy), day)) return "trade_envoy_queue_full";
        return nullptr;
    }

    // AI target: evaluate immediately.
    if (!ev.accepted) {
        note_diplomacy(DIPLO_NOTE_TRADE_REFUSED, hb, ha, 0, 0, day);
        return ev.reason;
    }

    if (cash_amount > 0) {
        DiplomacyPayment pay;
        pay.id = _next_payment_id++;
        pay.treaty = DIPLO_PAYMENT_TRADE_BUNDLE;
        pay.from_handle = payer;
        pay.to_handle = receiver;
        pay.amount = cash_amount;
        pay.gain = 0;
        pay.caller = cmd.value > 0 ? cmd.value : -1;
        pay.proposer_handle = ha;
        pay.target_handle = hb;
        pay.trade_items = std::move(items);
        _diplo_payments.push_back(pay);
        MilitaryIntent cash;
        cash.kind = MILITARY_INTENT_TRANSFER_CASH;
        cash.count = 1;
        cash.country_a = payer;
        cash.country_b = receiver;
        cash.amount = cash_amount;
        cash.source_id = pay.source();
        _war_intents.push_back(cash);
        ++_diplomacy_revision;
        return kTradeAnswerLater;
    }

    commit_trade_bundle(ha, hb, items, day);
    return nullptr;
}

} // namespace pk
