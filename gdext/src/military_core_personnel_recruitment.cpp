#include "military_core.h"
#include "military_core_personnel_internal.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <string>
#include <utility>

namespace pk {
using namespace mil;

namespace {
constexpr int64_t kRecruitCheckPeriod = MILITARY_RECRUIT_PERIOD;
constexpr int32_t kMinCellPopulationAfterLevy = 5;
constexpr int64_t kPayRatioDesertThreshold = 32768;

struct QuotaCell {
    int32_t cell = -1;
    int64_t open = 0, local_limit = 0;
    int64_t share = 0, volunteers = 0, levy = 0;
};

// Execution and forecast use identical cell eligibility, rounding and levy caps.
int64_t collect_posts(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t s, int64_t heads,
                      std::vector<QuotaCell> &quota_rows, int64_t *local_capacity = nullptr) {
    const auto cells = core.terrain().cell_count;
    quota_rows.clear();
    const int32_t militia = core.catalog().militia_unit;
    if (militia >= 0 && size_t(militia) < core.catalog().units.size() &&
        !unlocked(digest, s, core.catalog().units[size_t(militia)].unlock_bit))
        return 0;
    int64_t open_sum = 0;
    bool barracks = false, home_paused = false;
    const auto home = size_t(s) < digest.country_capital_cell.size() ? digest.country_capital_cell[s] : -1;
    // The sparse state table is in cell order.
    for (size_t sti = 0; sti < core._cell_states.size(); ++sti) {
        const MilitaryCellState *st = &core._cell_states[sti];
        const int32_t cell = st->cell;
        if (cell < 0 || cell >= cells) continue;
        if ((size_t)cell >= digest.cell_owner_slot.size()) break;
        if (digest.cell_owner_slot[(size_t)cell] != s) continue;
        // A paid, scheduled barracks already commits this country to formal
        // recruitment. Do not recruit ahead of its construction receipt.
        if (!barracks) {
            for (auto count : st->barracks_count) barracks |= count > 0;
            for (auto id : st->construction_building)
                if (size_t(id) < core.catalog().state_buildings.size() &&
                    core.catalog().state_buildings[id].role == MILITARY_STATE_BARRACKS) barracks = true;
        }
        if (cell == home) home_paused = st->paused;
        const int32_t ctrl = core.controller_of(cell);
        if (ctrl >= 0 && ctrl != s) continue;
        if (st->paused) continue;
        const int64_t posts = core.posts_for_cell(cell, s);
        if (posts <= 0) continue;
        const int64_t open = std::max<int64_t>(0, posts - core.present_for_cell(cell) - st->pending_enlist);
        if (open <= 0) continue;
        QuotaCell q;
        q.cell = cell;
        q.open = open;
        quota_rows.push_back(q);
        open_sum += open;
    }
    // Legacy unmobilized militia local muster (used when militia.mobilized == 0).
    const bool militia_is_mobilized = militia >= 0 && size_t(militia) < core.catalog().units.size() &&
        core.catalog().units[size_t(militia)].mobilized != 0;
    if (!militia_is_mobilized) {
        if (barracks || home_paused || !core.policies()[s].levy_enabled || home < 0 || home >= cells ||
            size_t(home) >= digest.cell_owner_slot.size() || digest.cell_owner_slot[home] != s ||
            (core.controller_of(home) >= 0 && core.controller_of(home) != s)) return open_sum;
        int64_t limit = 0;
        for (const auto &building : core.catalog().state_buildings)
            if (building.role == MILITARY_STATE_BARRACKS && building.capacity > 0 && (!limit || building.capacity < limit))
                limit = building.capacity;
        if (local_capacity) {
            if (size_t(home) < digest.cell_population.size())
                *local_capacity = std::min(limit, std::max<int64_t>(0, digest.cell_population[home] - kMinCellPopulationAfterLevy));
            return open_sum;
        }
        if (!limit) return open_sum;
        int64_t wanted = 0;
        for (const auto &group : core._corps) {
            if (group.country != core.country_handle_for_slot(s) || group.is_template || group.closing) continue;
            for (size_t i = 0; i < group.quotas.size(); i += 2)
                if (group.quotas[i] == core.catalog().militia_unit) wanted += core.quota_heads(group, i);
        }
        if (!wanted) return open_sum;
        QuotaCell local;
        local.cell = home;
        local.local_limit = std::min(limit, wanted);
        local.open = std::max<int64_t>(0, local.local_limit - heads);
        quota_rows.push_back(local);
        return local.open;
    }
    // Wartime militia (100%) and wartime conscript surge (the extra 50%) do not
    // require barracks posts: they draw directly from controlled populated cells.
    if (local_capacity) {
        if (!barracks && !home_paused && core.policies()[s].levy_enabled && home >= 0 && home < cells &&
            size_t(home) < digest.cell_owner_slot.size() && digest.cell_owner_slot[home] == s &&
            (core.controller_of(home) < 0 || core.controller_of(home) == s) &&
            size_t(home) < digest.cell_population.size()) {
            *local_capacity = std::max<int64_t>(0, digest.cell_population[home] - kMinCellPopulationAfterLevy);
        }
        return open_sum;
    }
    if (!core.country_at_war(s) || !core.policies()[s].levy_enabled) return open_sum;
    int64_t wartime_levy_quota = 0;
    for (const auto &group : core._corps) {
        if (group.country != core.country_handle_for_slot(s) || group.is_template || group.closing) continue;
        for (size_t i = 0; i + 1 < group.quotas.size(); i += 2) {
            const size_t u = size_t(group.quotas[i]);
            if (u >= core.catalog().units.size()) continue;
            const auto &ut = core.catalog().units[u];
            const int64_t q = group.quotas[i + 1];
            if (!ut.mobilized) continue;
            if (ut.is_default_militia) wartime_levy_quota += q;
            else wartime_levy_quota += q - (q + 1) / 2;
        }
    }
    if (wartime_levy_quota <= 0) return open_sum;
    int64_t remaining = std::max<int64_t>(0, std::min(wartime_levy_quota,
        core.policies()[s].effective_target - heads - open_sum));
    if (remaining <= 0) return open_sum;
    auto add_cell_levy = [&](int32_t cell) {
        if (remaining <= 0 || cell < 0 || cell >= cells) return;
        if (size_t(cell) >= digest.cell_owner_slot.size() || digest.cell_owner_slot[cell] != s) return;
        if (size_t(cell) >= digest.cell_population.size()) return;
        const int32_t ctrl = core.controller_of(cell);
        if (ctrl >= 0 && ctrl != s) return;
        const auto st_it = std::lower_bound(core._cell_states.begin(), core._cell_states.end(), cell,
            [](const MilitaryCellState &row, int32_t target) { return row.cell < target; });
        const MilitaryCellState *st = (st_it != core._cell_states.end() && st_it->cell == cell) ? &*st_it : nullptr;
        if (st && st->paused) return;
        const int64_t pending = st ? st->pending_enlist : 0;
        const int64_t room = std::max<int64_t>(0, digest.cell_population[cell] - kMinCellPopulationAfterLevy - pending);
        if (room <= 0) return;
        for (auto &q : quota_rows) {
            if (q.cell != cell) continue;
            const int64_t extra = std::min(remaining, std::max<int64_t>(0, room - q.open));
            q.open += extra;
            open_sum += extra;
            remaining -= extra;
            return;
        }
        const int64_t take = std::min(remaining, room);
        QuotaCell local;
        local.cell = cell;
        local.local_limit = take;
        local.open = take;
        quota_rows.push_back(local);
        open_sum += take;
        remaining -= take;
    };
    if (home >= 0) add_cell_levy(home);
    for (int32_t cell = 0; cell < cells && remaining > 0; ++cell) {
        if (cell == home) continue;
        add_cell_levy(cell);
    }
    return open_sum;
}

void plan_recruits(const MilitaryCore &core, const MilitaryWorldDigest &digest, int32_t s,
                   int64_t target, int64_t heads, int64_t open_sum, std::vector<QuotaCell> &quota_rows) {
    for (auto &q : quota_rows) q.share = q.volunteers = q.levy = 0;
    // `plan` ignores the cell-level `pending_enlist` (already replaced by what
    // the receipts applied); `open` above keeps it so a cell never overshoots
    // its posts while a row is still in flight.
    const int64_t deficit = target - heads;
    int64_t plan = 0;
    if (deficit > 0) {
        plan = std::min(deficit, open_sum);
        int64_t assigned = 0;
        for (QuotaCell &q : quota_rows) {
            q.share = mul_div(plan, q.open, open_sum);
            assigned += q.share;
        }
        int64_t rest = plan - assigned;
        for (size_t i = 0; i < quota_rows.size() && rest > 0; ++i) {
            if (quota_rows[i].share < quota_rows[i].open) {
                quota_rows[i].share += 1;
                --rest;
            }
        }
    }
    const auto rate = clamp32(stat_bp(digest, s, MSTAT_LEVY_RATE), 0, 10000);
    for (auto &q : quota_rows) {
        if (!q.share) continue;
        const auto pop = digest.cell_population[q.cell];
        const auto room = std::max<int64_t>(0, pop - kMinCellPopulationAfterLevy);
        q.volunteers = std::min({q.share, std::max<int64_t>(0, digest.cell_unemployed[q.cell]), room});
        if (core.policies()[s].levy_enabled) {
            const auto cap = std::max<int64_t>(1, mul_div(pop, rate, 10000));
            q.levy = std::min({q.share - q.volunteers, cap, room - q.volunteers});
        }
    }
}

} // namespace

// Before a first quota exists, use exactly the same eligibility as recruitment.
int64_t MilitaryCore::local_muster_capacity(const MilitaryWorldDigest &digest, int32_t slot) const {
    int64_t capacity = 0;
    std::vector<QuotaCell> rows;
    collect_posts(*this, digest, slot, 0, rows, &capacity);
    return capacity;
}

// Invoked on the executor's publication copy. These are one-sample estimates,
// not accepted Economy receipts. No price, delivery or kit availability promise.
void MilitaryCore::prepare_mobilization_preview() {
    const auto &d = _last_digest;
    std::vector<QuotaCell> rows;
    for (size_t slot = 0; slot < _policies.size(); ++slot) {
        auto &p = _policies[slot];
        p.preview_ready = false;
        p.local_muster_limit = 0;
        if (slot >= d.country_cash.size() || slot >= d.country_handle.size() || !_policy_handle[slot] ||
            d.country_handle[slot] != _policy_handle[slot] || d.cell_population.size() != size_t(_terrain.cell_count) ||
            d.cell_unemployed.size() != d.cell_population.size()) continue;
        const auto s = int32_t(slot);
        const auto heads = country_soldiers(s);
        std::vector<bool> wanted(_catalog.units.size(), false);
        for (const auto &row : _corps) if (!row.is_template && row.country == _policy_handle[slot])
            for (size_t k = 0; k < row.quotas.size(); k += 2) if (quota_heads(row, k) > 0) wanted[row.quotas[k]] = true;
        int64_t course = 0;
        for (size_t i = 0; i < wanted.size(); ++i) {
            if (int32_t(i) == _catalog.militia_unit || !wanted[i]) continue;
            const auto &unit = _catalog.units[i];
            if (!unlocked(d, s, unit.unlock_bit)) continue;
            const auto kind = kind_factor_q16(MILITARY_CLASS_LINE, unit.unit_class, false);
            course = std::max(course, ceil_div_pos(unit.training_days * int64_t(kind), MILITARY_Q16));
        }
        const auto open = collect_posts(*this, d, s, heads, rows);
        p.local_muster_limit = rows.empty() ? 0 : rows.front().local_limit;
        for (uint8_t tier = 0; tier < p.preview.size(); ++tier) {
            auto &r = p.preview[tier];
            r = {};
            r.target = mobilized_target(s, tier);
            plan_recruits(*this, d, s, r.target, heads, open, rows);
            for (const auto &q : rows) {
                r.recruits += q.volunteers + q.levy;
                r.employed += q.levy;
                if (!q.local_limit && p.auto_retrain && course && q.volunteers + q.levy > 0) {
                    const auto speed = cell_training_speed_q16(_catalog, cell_state(q.cell, false));
                    r.training_days = std::max<int64_t>(r.training_days,
                        std::max<int64_t>(1, mul_div(course, stat_q16(d, s, MSTAT_TRAINING_TIME), speed)));
                }
            }
            if (tier < p.mobilization || p.demobilizing || p.auto_discharge)
                r.release = std::max<int64_t>(0, heads - r.target);
            r.posts_short = r.target - heads > open;
            const auto delta = r.recruits - r.release;
            r.field_limit = heads + delta;
            const auto cost = std::max<int64_t>(1, p.per_soldier_cost);
            r.daily_cost_delta = clamp64(delta, -INT64_MAX / cost, INT64_MAX / cost) * cost;
            r.cash_short = r.field_limit > d.country_cash[slot] / cost;
            r.ration_delta = mul_div(delta, _catalog.ration_need_per_head_q16, MILITARY_Q16);
            const auto &food = p.coverage[MILITARY_SUPPLY_RATION];
            r.ration_short = food.remaining < food.daily_need + r.ration_delta;
        }
        p.preview_ready = true;
    }
}

void MilitaryCore::run_recruitment(const MilitaryWorldDigest &digest, std::vector<MilitaryIntent> &out) {
    const bool sampling = (_last_day >= 0) && (_last_day % kRecruitCheckPeriod) == 0;
    const bool militia_is_mobilized = _catalog.militia_unit >= 0 &&
        size_t(_catalog.militia_unit) < _catalog.units.size() &&
        _catalog.units[size_t(_catalog.militia_unit)].mobilized != 0;
    bool urgent_wartime_muster = false;
    if (!sampling && militia_is_mobilized) {
        for (size_t slot = 0; slot < _policies.size(); ++slot) {
            if (_policy_handle[slot] == 0) continue;
            const int32_t s = int32_t(slot);
            if (!country_at_war(s)) continue;
            if (country_soldiers(s) < _policies[slot].effective_target) {
                urgent_wartime_muster = true;
                break;
            }
        }
    }
    if (!sampling && !urgent_wartime_muster) return;
    const int32_t cells = _terrain.cell_count;
    // `pending_enlist` is counted from the moment an ENLIST/LEVY intent is emitted
    // until its receipt arrives. A row can leave the bridge without a successful
    // receipt (timeout, refused submit), and the receipt for a partially applied
    // row never carries the shortfall, so a counter that is only decremented by
    // `committed_count` would keep a cell's posts occupied forever. The pending
    // total therefore lives only inside one receipt window: the outbound count of
    // the previous sample is replaced by the difference the receipts actually
    // applied (reconcile_receipts tracked it in `_report.reconcile_delta`).
    int64_t pending_applied = _report.reconcile_delta;
    for (MilitaryCellState &st : _cell_states) {
        if (st.pending_enlist <= 0) continue;
        if (pending_applied <= 0) {
            st.pending_enlist = 0;
            continue;
        }
        const int64_t keep = std::min(st.pending_enlist, pending_applied);
        st.pending_enlist -= keep;
        pending_applied -= keep;
    }
    static thread_local std::vector<QuotaCell> quota_rows;
    for (size_t slot = 0; slot < _policies.size(); ++slot) {
        MilitaryCountryPolicy &p = _policies[slot];
        const int32_t s = (int32_t)slot;
        const uint64_t handle = _policy_handle[slot];
        if (handle == 0) continue;
        const auto heads = country_soldiers(s);
        const auto open = collect_posts(*this, digest, s, heads, quota_rows);
        plan_recruits(*this, digest, s, p.effective_target, heads, open, quota_rows);
        // Re-freeze the per-cell quota for this sample period.
        for (QuotaCell &q : quota_rows) {
            if (q.local_limit) continue; // not a permanent barracks row
            MilitaryCellState *st = cell_state(q.cell, true);
            if (st) st->quota = std::min(q.open, q.share);
        }
        // No early `continue` here: an over-target country still has to reach
        // the auto-discharge / desertion block below (it used to be skipped
        // whenever there was no open post or nothing to recruit).
        for (const QuotaCell &q : quota_rows) {
            if (!q.share) continue;
            MilitaryCellState *st = cell_state(q.cell, true);
            if (!st) continue;
            const int64_t volunteers = q.volunteers;
            if (volunteers > 0) {
                MilitaryIntent in;
                in.kind = MILITARY_INTENT_ENLIST;
                in.cell = q.cell;
                in.country_a = handle;
                in.count = volunteers;
                // Pre-apply the roster exactly like DISCHARGE does and pack the
                // request into source_id: booking only on the receipt left the
                // roster a day behind, so the quota kept recruiting past the
                // posts (economy 16 soldiers against 12 posts).
                in.source_id = military_discharge_source(q.cell, s, volunteers);
                out.push_back(in);
                st->pending_enlist += volunteers;
                const int32_t lot = lot_find_or_create(
                    (uint8_t)MILITARY_LOT_GARRISON, q.cell, s,
                    (int16_t)(_catalog.militia_unit >= 0 ? _catalog.militia_unit : 0), 256);
                if (lot >= 0) _lots.count[(size_t)lot] += volunteers;
            }
            // Design 5.4: when the unemployed pool cannot fill the quota the levy
            // draws from the cell's non-merchant, non-owner employee cohorts. The
            // bridge translates that as a CHANGE_SIGNATURE from any non-merchant
            // profession cohort of the cell, so the levy is bounded only by the
            // people that may leave, never by `unemployed`.
            const int64_t levy = q.levy;
            if (levy > 0) {
                MilitaryIntent in;
                in.kind = MILITARY_INTENT_LEVY;
                in.cell = q.cell;
                in.country_a = handle;
                in.count = levy;
                in.source_id = military_discharge_source(q.cell, s, levy);
                out.push_back(in);
                st->pending_enlist += levy;
                const int32_t lot = lot_find_or_create(
                    (uint8_t)MILITARY_LOT_GARRISON, q.cell, s,
                    (int16_t)(_catalog.militia_unit >= 0 ? _catalog.militia_unit : 0), 256);
                if (lot >= 0) _lots.count[(size_t)lot] += levy;
                MilitaryEvent ev;
                ev.day = _last_day;
                ev.type = MILITARY_EVENT_LEVY_APPLIED;
                ev.cell = q.cell;
                ev.i0 = (uint64_t)s;
                ev.i1 = handle;
                ev.value = levy;
                push_event(ev);
            }
        }

        // ---- auto discharge (5.5) and desertion, same sample day.
        const int64_t target = p.effective_target;
        const int64_t pay = p.pay_ratio_30_q16;
        int64_t over = country_soldiers(s) - target;
        const bool discharge = over > 0 && (p.auto_discharge || p.demobilizing);
        const bool desert = pay < kPayRatioDesertThreshold;
        if (!discharge && !desert) continue;
        static thread_local std::vector<int32_t> cells_with_soldiers;
        cells_with_soldiers.clear();
        for (size_t i = 0; i < _lots.active.size(); ++i) {
            if (!_lots.active[i]) continue;
            if (_lots.country_slot[i] != s) continue;
            if (_lots.location_kind[i] != (uint8_t)MILITARY_LOT_GARRISON) continue;
            cells_with_soldiers.push_back(_lots.location[i]);
        }
        std::sort(cells_with_soldiers.begin(), cells_with_soldiers.end());
        cells_with_soldiers.erase(std::unique(cells_with_soldiers.begin(), cells_with_soldiers.end()),
                                  cells_with_soldiers.end());
        // DISCHARGE pre-applies to the lots; the receipt reconciles a shortfall
        // (reconcile_receipts), so source_id carries cell, slot and request.
        auto emit_discharge = [&](int32_t cell, int64_t done) {
            MilitaryIntent in;
            in.kind = MILITARY_INTENT_DISCHARGE;
            in.cell = cell;
            in.country_a = handle;
            in.count = done;
            in.source_id = military_discharge_source(cell, s, done);
            out.push_back(in);
        };
        for (int32_t cell : cells_with_soldiers) {
            if (!discharge) break;
            if (cell < 0 || cell >= cells) continue;
            if (over <= 0) break;
            // Order: militia -> rear garrison -> obsolete; approximated by
            // "lowest unit id first", which puts the militia (id 0) first.
            // source_id packs the request in 16 bits, so a cell never asks for
            // more than MILITARY_DISCHARGE_CHUNK (a truncated request would make
            // the receipt refund the wrong number of heads).
            const int64_t take = std::min<int64_t>(over, MILITARY_DISCHARGE_CHUNK);
            const int64_t done = lot_remove_casualties((uint8_t)MILITARY_LOT_GARRISON, cell, take);
            if (done > 0) {
                over -= done;
                emit_discharge(cell, done);
            }
        }
        if (desert) {
            const uint64_t key = mix_key(mix_key(0x4445534552ull, (uint64_t)s), (uint64_t)_last_day);
            for (int32_t cell : cells_with_soldiers) {
                if (cell < 0 || cell >= cells) continue;
                int64_t garrison = 0;
                military_for_each_lot(*this, (uint8_t)MILITARY_LOT_GARRISON, cell, [&](int32_t i) {
                    if (_lots.country_slot[(size_t)i] == s) garrison += _lots.count[(size_t)i];
                });
                if (garrison <= 0) continue;
                // Daily 0.5% * (1 - pay_ratio), deterministic in (seed, cell, day).
                const int64_t gap_q16 = MILITARY_Q16 - pay;
                int64_t want = mul_div(garrison * 50, gap_q16, MILITARY_Q16 * 10000);
                if (want <= 0) {
                    const int64_t roll = rng_q16(_seed, mix_key(key, (uint64_t)cell), _last_day);
                    if (roll * 10000 < mul_div(50 * 10000, gap_q16, MILITARY_Q16)) want = 1;
                }
                want = std::min<int64_t>(want, MILITARY_DISCHARGE_CHUNK);
                if (want > 0) {
                    const int64_t done = lot_remove_casualties((uint8_t)MILITARY_LOT_GARRISON, cell, want);
                    if (done > 0) emit_discharge(cell, done);
                }
            }
        }
    }
}

} // namespace pk
