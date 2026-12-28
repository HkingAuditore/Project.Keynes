// military_core_save.cpp - PKMI v9 restore of the whole Military state
// (owner: A1).
//
// Layout: every record is a little-endian fixed-width field sequence (no struct
// memcpy, so the format never depends on padding or MSVC layout). The header
// carries magic, version, the catalog hash and the world shape; the payload is
// a list of sections each prefixed with a section id and a byte length so a
// reader can skip unknown future sections, and terminated by an END sentinel.
// Restore is transactional: a temp instance is decoded first, bounds checked and
// only then swapped into the live object, so a corrupt save leaves the current
// game state untouched.

#include "military_core.h"
#include "military_core_internal.h"
#include "military_core_save_internal.h"

#include <algorithm>
#include <cstring>
#include <limits>
#include <set>
#include <map>
#include <tuple>
#include <vector>

namespace pk {

namespace {

template<class T> bool read_index_vector(Reader &r, std::vector<T> &values) {
    const uint32_t n = r.u32();
    if (n > kMaxRows || n > r.remaining() / 8) return false;
    values.resize(n);
    for (T &value : values) {
        const int64_t raw = r.i64();
        if (raw < (int64_t)std::numeric_limits<T>::min() ||
            raw > (int64_t)std::numeric_limits<T>::max()) return false;
        value = (T)raw;
    }
    return r.ok();
}
bool read_index_continuation(Reader &r, MilitaryCore &c) {
    if (!read_index_vector(r, c._lots.location_kind) ||
        !read_index_vector(r, c._lots.location) ||
        !read_index_vector(r, c._lots.country_slot) ||
        !read_index_vector(r, c._lots.unit_type) ||
        !read_index_vector(r, c._lots.equip_quality_q8) ||
        !read_index_vector(r, c._lots.kit_q16) ||
        !read_index_vector(r, c._lots.condition_q16) ||
        !read_index_vector(r, c._lots.count) ||
        !read_index_vector(r, c._lots.free_list)) return false;
    c._lot_index_ok = r.u8() != 0;
    if (!(read_index_vector(r, c._lot_next) &&
        read_index_vector(r, c._lot_link_kind) && read_index_vector(r, c._lot_link_loc) &&
        read_index_vector(r, c._lot_army_head) && read_index_vector(r, c._lot_cell_head) &&
        read_index_vector(r, c._armies.generation) && read_index_vector(r, c._armies.free_list) &&
        read_index_vector(r, c._army_lane_pending))) return false;
    c._lots.partial_equipment.resize(c._lots.active.size(), 0);
    if (r.section_remaining() == 0) return true;
    const size_t grades = c._lots.active.size() + c._training.size();
    if (r.section_remaining() < grades * sizeof(uint16_t)) return false;
    for (auto &kit : c._lots.partial_equipment) kit = r.u16();
    for (auto &order : c._training) order.source_partial_equipment = r.u16();
    return r.ok();
}


} // namespace

// ============================================================== restore

namespace {

#include "military_core_save_section_corps.inc"

bool read_fronts(Reader &r, MilitaryCore &tmp) {
    tmp._next_front_id = r.u64();
    const auto count = r.u32();
    if (!tmp._next_front_id || tmp._next_front_id > INT64_MAX || count > kMaxRows ||
        count > r.section_remaining() / 56) return false;
    std::vector<uint8_t> used(count ? tmp.terrain().neighbors.size() : 0, 0);
    uint64_t previous = 0;
    for (uint32_t i = 0; i < count; ++i) {
        MilitaryFront f;
        f.id = r.u64(); f.war = r.i32(); f.last_contact = r.i64();
        f.orders[0] = r.u8(); f.orders[1] = r.u8();
        for (auto &locked : f.manual_order) {
            const auto flag = r.u8();
            if (flag > 1) return false;
            locked = flag != 0;
        }
        for (auto &cell : f.objective) cell = r.i32();
        for (auto &notice : f.objective_notice) notice = r.u8();
        for (auto &id : f.merged_from) {
            id = r.u64();
            if (id >= tmp._next_front_id || id == f.id) return false;
        }
        const auto n = r.u32();
        const auto *war = tmp.find_war_const(f.war);
        if (!war || !war->active || f.id <= previous || f.id >= tmp._next_front_id ||
            f.last_contact < 0 || f.last_contact > tmp._last_day || tmp._last_day - f.last_contact > 3 ||
            f.orders[0] > 3 || f.orders[1] > 3 || !n || n > used.size() || n > r.section_remaining() / 4) return false;
        previous = f.id;
        for (uint32_t j = 0; j < n; ++j) {
            const auto key = r.u32();
            if (key >= used.size() || (j && key <= f.edges.back())) return false;
            const int32_t peer = tmp.terrain().neighbors[key];
            if (peer < 0 || peer >= tmp.terrain().cell_count) return false;
            const size_t back = size_t(peer) * 6 + (key % 6 + 3) % 6;
            if (back >= used.size() || tmp.terrain().neighbors[back] != int32_t(key / 6)) return false;
            if (f.last_contact == tmp._last_day) {
                if (used[key] || used[back]) return false;
                used[key] = used[back] = 1;
            }
            f.edges.push_back(key);
        }
        for (int side : {0, 1}) {
            const auto cell = f.objective[side];
            if (cell < -1 || f.objective_notice[side] > MilitaryFront::INVALIDATED ||
                (cell >= 0 && (f.objective_notice[side] || !f.faces(side, cell, tmp.terrain().neighbors)))) return false;
        }
        if (r.u8() != 2) return false;
        f.push_q16 = r.i32(); f.daily_push_delta_q16 = r.i32();
        f.battle_meter_q16 = r.i32(); f.days_since_battle = r.i32();
        f.last_battle_cell = r.i32(); f.last_battle_winner = r.i32(); f.last_battle_delta_q16 = r.i32();
        f.last_battle_losses[0] = r.i64(); f.last_battle_losses[1] = r.i64();
        f.focus_target_cell[0] = r.i32(); f.focus_target_cell[1] = r.i32();
        f.posture = r.u8();
        f.score_battle_q16 = r.i32(); f.score_occupation_q16 = r.i32();
        f.losses[0] = r.i64(); f.losses[1] = r.i64();
        f.cells_captured[0] = r.i32(); f.cells_captured[1] = r.i32();
        if (f.push_q16 < 0 || f.push_q16 > MILITARY_Q16 ||
            f.battle_meter_q16 < 0 || f.battle_meter_q16 > MILITARY_Q16 ||
            f.days_since_battle < 0 || f.posture > MilitaryFront::POSTURE_UNCOVERED ||
            f.last_battle_cell < -1 || f.last_battle_cell >= tmp.terrain().cell_count ||
            f.focus_target_cell[0] < -1 || f.focus_target_cell[0] >= tmp.terrain().cell_count ||
            f.focus_target_cell[1] < -1 || f.focus_target_cell[1] >= tmp.terrain().cell_count ||
            f.last_battle_losses[0] < 0 || f.last_battle_losses[1] < 0 ||
            f.losses[0] < 0 || f.losses[1] < 0 ||
            f.cells_captured[0] < 0 || f.cells_captured[1] < 0) return false;
        const auto samples = r.u32();
        if (samples > 2 * MilitaryFront::WINDOW || samples > r.section_remaining() / 76) return false;
        for (uint32_t j = 0; j < samples; ++j) {
            MilitaryFront::Day sample;
            sample.day = r.i64(); sample.control = r.i32();
            if (sample.day < 0 || sample.day < war->start_day || sample.day > tmp._last_day ||
                tmp._last_day - sample.day >= 2 * MilitaryFront::WINDOW ||
                (j && sample.day <= f.journal.back().day) || sample.control < -tmp.terrain().cell_count ||
                sample.control > tmp.terrain().cell_count) return false;
            for (auto &side : sample.side) {
                side.heads = r.i64(); side.arrivals = r.i64(); side.losses = r.i64();
                side.organization = r.i32(); side.ration = r.i32();
                for (auto n : {side.heads, side.arrivals, side.losses}) if (n < 0 || n > INT64_MAX / 64) return false;
                if (side.organization < -1 || side.organization > MILITARY_Q16 ||
                    (side.organization == -1) != (side.heads == 0) ||
                    side.ration < -1 || side.ration > MILITARY_Q16) return false;
            }
            f.journal.push_back(sample);
        }
        tmp._fronts.push_back(std::move(f));
    }
    for (const auto &f : tmp._fronts) for (auto id : f.merged_from) if (id) {
        const auto it = std::lower_bound(tmp._fronts.begin(), tmp._fronts.end(), id,
            [](const auto &row, uint64_t value) { return row.id < value; });
        if (it != tmp._fronts.end() && it->id == id) return false;
    }
    return r.ok();
}

#include "military_core_diplomacy_save.inc"

// Decodes into `tmp`; returns false on any structural problem. `tmp` is
// discarded by the caller on failure (transactional restore).
bool decode_into(MilitaryCore &tmp, Reader &r, std::string &error) {
    if (r.u32() != PKMI_MAGIC) {
        error = "pkmi_bad_magic";
        return false;
    }
    const uint32_t version = r.u32();
    if (version != PKMI_VERSION) {
        error = "pkmi_version_mismatch_expected_" + std::to_string(PKMI_VERSION);
        return false;
    }
    const uint64_t saved_catalog_hash = r.u64();
    (void)saved_catalog_hash;   // checked by the caller against the live catalog
    tmp._seed = r.u64();
    const int32_t cells = r.i32();
    const int32_t width = r.i32();
    const int32_t height = r.i32();
    tmp._last_day = r.i64();
    if (!r.ok()) {
        error = "pkmi_truncated_header";
        return false;
    }
    if (cells < 0 || width < 0 || height < 0) {
        error = "pkmi_bad_terrain";
        return false;
    }
    // The live terrain is authoritative for shape; a save from a different map
    // would have a different catalog/terrain anyway, so require equality.
    if (cells != tmp._terrain.cell_count && cells != 0) {
        error = "pkmi_terrain_mismatch";
        return false;
    }

    std::vector<int32_t> remap_path;
    std::vector<int32_t> remap_tpl;
    bool seen[kSection_Diplomacy + 1] = {};
    bool saw_end = false;
    bool saw_index_continuation = false;
    bool saw_exploration = false;
    while (r.ok()) {
        const uint16_t id = (uint16_t)r.open_section();
        if (!r.ok()) break;
        if (id != kSection_End) {
            if (!id || id > kSection_Diplomacy) { error = "pkmi_bad_section"; return false; }
            if (seen[id]) { error = "pkmi_duplicate_section"; return false; }
            seen[id] = true;
        }
        switch (id) {
            case kSection_Counters: {
                tmp._next_sequence = r.u64();
                tmp._next_id = r.u64();
                tmp._next_event_id = r.u64();
                tmp._control_revision = r.u64();
                tmp._front_revision = r.u64();
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_counters";
                    return false;
                }
                tmp._path_daily_requests.resize(n, 0);
                for (uint32_t i = 0; i < n; ++i) tmp._path_daily_requests[i] = r.i32();
                const uint32_t pending = r.u32();
                if (pending > kMaxRows) {
                    error = "pkmi_bad_pending";
                    return false;
                }
                break;
            }
#include "military_core_save_section_personnel_and_forces.inc"
#include "military_core_save_section_supply_orders.inc"
#include "military_core_save_section_conflict_and_control.inc"
            case kSection_Controller: {
                const uint32_t cells_n = r.u32();
                const uint32_t count = r.u32();
                if (cells_n > kMaxRows || count > cells_n) {
                    error = "pkmi_bad_controller";
                    return false;
                }
                tmp._cell_controller.assign((size_t)cells_n, -1);
                for (uint32_t i = 0; i < count; ++i) {
                    const int32_t cell = r.i32();
                    const int32_t slot = r.i32();
                    if (!r.ok()) break;
                    if (cell < 0 || (size_t)cell >= tmp._cell_controller.size()) {
                        error = "pkmi_bad_controller_cell";
                        return false;
                    }
                    tmp._cell_controller[(size_t)cell] = slot;
                }
                break;
            }
            case kSection_Ledger:
                tmp._ledger_received = r.i64();
                tmp._ledger_consumed = r.i64();
                tmp._ledger_intercepted_out = r.i64();
                tmp._ledger_intercepted_in = r.i64();
                tmp._ledger_returned = r.i64();
                tmp._ledger_stock = r.i64();
                tmp._ledger_transit = r.i64();
                break;
            case kSection_Events: {
                const uint32_t n = r.u32();
                if (n > (uint32_t)MILITARY_EVENT_RING_CAPACITY) {
                    error = "pkmi_bad_events";
                    return false;
                }
                tmp._events.clear();
                tmp._events.reserve(n);
                for (uint32_t i = 0; i < n; ++i) {
                    MilitaryEvent e;
                    e.id = r.u64();
                    e.day = r.i64();
                    e.type = r.u16();
                    e.payload_schema = r.u16();
                    e.war_id = r.i32();
                    e.cell = r.i32();
                    e.i0 = r.u64();
                    e.i1 = r.u64();
                    e.i2 = r.u64();
                    e.i3 = r.u64();
                    e.value = r.i64();
                    if (!r.ok()) break;
                    tmp._events.push_back(e);
                }
                break;
            }
            case kSection_Ai: {
                const uint32_t n = r.u32();
                if (n > kMaxRows) {
                    error = "pkmi_bad_ai";
                    return false;
                }
                tmp._ai_country.assign(n, 0);
                tmp._ai_next_decision_day.assign(n, 0);
                for (uint32_t i = 0; i < n; ++i) {
                    tmp._ai_country[i] = r.u8();
                    tmp._ai_next_decision_day[i] = r.i64();
                    if (!r.ok()) break;
                }
                break;
            }
#include "military_core_save_section_exploration.inc"
            case kSection_IndexContinuation:
                if (saw_index_continuation || !read_index_continuation(r, tmp)) {
                    error = "pkmi_index_continuation_invalid"; return false;
                }
                saw_index_continuation = true;
                break;
            case kSection_Corps:
                if (!read_corps(r, tmp)) { error = "pkmi_corps_invalid"; return false; }
                break;
            case kSection_End:
                saw_end = true;
                break;
            case kSection_Fronts:
                if (!read_fronts(r, tmp)) { error = "pkmi_fronts_invalid"; return false; }
                break;
            case kSection_Diplomacy:
                if (!read_diplomacy(r, tmp)) { error = "pkmi_diplomacy_invalid"; return false; }
                break;
            default: error = "pkmi_bad_section"; return false;
        }
        if (!r.ok()) break;
        r.close_section();
        if (saw_end) break;
    }
    if (!r.ok()) {
        error = "pkmi_truncated";
        return false;
    }
    for (auto &cmd : tmp._pending) if (cmd.op == MCMD_CORPS_EXPLORE) {
        if (cmd.count != 0) { error = "pkmi_bad_corps_order"; return false; }
    }
    if (!saw_exploration) {
        error = "pkmi_exploration_section_missing";
        return false;
    }
    if (!saw_index_continuation || !military_valid_index_continuation(tmp)) {
        error = "pkmi_index_continuation_missing_or_invalid"; return false;
    }
    if (!saw_end) {
        error = "pkmi_missing_end_sentinel";
        return false;
    }

    for (uint16_t id = 1; id <= kSection_Diplomacy; ++id) {
        if (id != kSection_BudgetEnvelope && !seen[id]) {
            error = "pkmi_required_section_missing"; return false;
        }
    }
    std::set<int32_t> schedules;
    for (const auto &r : tmp._reparations) {
        const auto *war = tmp.find_war_const(r.war_id);
        if (!war || war->active || !schedules.insert(r.war_id).second || !r.payer || !r.receiver ||
            !((war->attacker_handle == r.payer && war->defender_handle == r.receiver) ||
              (war->defender_handle == r.payer && war->attacker_handle == r.receiver)) ||
            r.installment <= 0 || r.installment > 100000000LL * MILITARY_MONEY_SCALE ||
            r.remaining <= 0 || r.remaining > 12 || r.next_day < 0 || r.arrears < 0 ||
            r.arrears > 3 * r.installment || r.pending_amount < 0 || r.pending_amount > r.installment ||
            (r.pending_amount && war->account[r.payer == war->attacker_handle ? 0 : 1].pending <=
                war->goods_pending(r.payer == war->attacker_handle ? 0 : 1))) {
            error = "pkmi_reparation_invalid"; return false;
        }
    }
    for (const auto &event : tmp._events) {
        if (event.war_id != -1 && (event.war_id <= 0 || !tmp.find_war_const(event.war_id))) {
            error = "pkmi_event_war_invalid"; return false;
        }
    }
    std::map<uint64_t, const MilitaryTrainingOrder *> courses;
    for (const auto &o : tmp._training) if (o.corps) {
        const auto group = std::lower_bound(tmp._corps.begin(), tmp._corps.end(), o.corps,
            [](const MilitaryCorps &g, uint64_t id) { return g.id < id; });
        if (group == tmp._corps.end() || group->id != o.corps || group->is_template ||
            tmp.country_slot_for_handle(group->country) != o.country_slot || o.id >= tmp._next_id ||
            !courses.emplace(o.id, &o).second) {
            error = "pkmi_course_owner_invalid"; return false;
        }
    }
    for (const auto &row : tmp._corps) {
        for (const auto &m : row.transfers) if (m.course) {
            const auto it = courses.find(m.course);
            if (it == courses.end() || it->second->corps != row.id || it->second->cell != m.origin ||
                it->second->to_unit != m.unit || it->second->count < m.heads ||
                it->second->days_done != it->second->days_total) {
                error = "pkmi_induction_invalid"; return false;
            }
            courses.erase(it);
        }
        if (row.assigned_war) {
            const auto *assigned = tmp.find_war_const(row.assigned_war);
            if (!assigned || !assigned->active || (row.country != assigned->attacker_handle &&
                row.country != assigned->defender_handle)) { error = "pkmi_bad_war_assignment"; return false; }
        }
        if (!row.front) continue;
        const auto it = std::lower_bound(tmp._fronts.begin(), tmp._fronts.end(), row.front,
            [](const MilitaryFront &f, uint64_t id) { return f.id < id; });
        const auto *war = it == tmp._fronts.end() || it->id != row.front ? nullptr : tmp.find_war_const(it->war);
        if (!war || (row.assigned_war && row.assigned_war != war->id) ||
            (row.country != war->attacker_handle && row.country != war->defender_handle)) {
            error = "pkmi_corps_front_invalid"; return false;
        }
    }
    if (!r.valid_end()) { error = "pkmi_invalid_end"; return false; }

    // Reconstruct custody from the rows, not the cached end-of-day counters.
    // Debit the original receipts instead of summing untrusted signed amounts.
    int64_t remaining = tmp._ledger_received;
    const auto debit = [&](int64_t qty) {
        if (qty < 0 || qty > remaining) return false;
        remaining -= qty;
        return true;
    };
    if (tmp._ledger_intercepted_in < 0 || tmp._ledger_intercepted_out < tmp._ledger_intercepted_in ||
        !debit(tmp._ledger_intercepted_out - tmp._ledger_intercepted_in) ||
        !debit(tmp._ledger_consumed) || !debit(tmp._ledger_returned)) {
        error = "pkmi_custody_balance_invalid"; return false;
    }
    const auto valid_training_good = [&](int32_t category, int32_t good, int32_t quality) {
        if (size_t(category) >= tmp.catalog().categories.size() || good < 0 ||
            good >= tmp.catalog().economy_good_count || quality != mil::equip_good_quality(tmp.catalog(), good)) return false;
        const auto &ids = tmp.catalog().categories[category].good_ids;
        return std::find(ids.begin(), ids.end(), good) != ids.end();
    };
    for (const auto &order : tmp._purchase_orders) {
        const bool army_gear = order.dest_kind == MILITARY_LOT_ARMY && order.category >= 0;
        if ((order.dest_kind == MILITARY_LOT_TRAINING || army_gear) && (!order.dest_handle || order.channel != 0 ||
            !valid_training_good(order.category, order.real_good, order.quality) ||
            order.intent.good != order.real_good || order.stock_good != -1 - order.category)) {
            error = army_gear ? "pkmi_army_order_good_invalid" : "pkmi_training_order_good_invalid"; return false;
        }
    }
    uint64_t previous_shipment = 0;
    for (const auto &batch : tmp._shipments) {
        if (batch.id <= previous_shipment || batch.id >= tmp._next_id || batch.country_slot < 0 ||
            batch.blocked_days < 0 || batch.eta_day <= batch.departure_day) {
            error = "pkmi_shipment_identity_invalid"; return false;
        }
        previous_shipment = batch.id;
        if (batch.dest_kind == MILITARY_LOT_TRAINING && (!batch.dest_handle ||
            !valid_training_good(-1 - batch.good, batch.real_good, batch.quality))) {
            error = "pkmi_training_shipment_good_invalid"; return false;
        }
        if (!debit(batch.qty)) { error = "pkmi_custody_balance_invalid"; return false; }
    }
    std::set<std::tuple<uint8_t, int32_t, int32_t, int32_t>> stock_keys;
    for (const auto &stock : tmp._stocks) {
        if (!stock_keys.emplace(stock.holder_kind, stock.holder, stock.country_slot, stock.good).second) {
            error = "pkmi_stock_duplicate"; return false;
        }
        if (stock.holder_kind == MILITARY_LOT_ARMY &&
            (size_t(stock.holder) >= tmp._armies.active.size() || !tmp._armies.active[stock.holder] ||
             tmp._armies.owner_slot[stock.holder] != stock.country_slot)) {
            error = "pkmi_stock_army_invalid"; return false;
        }
        if (!debit(stock.qty)) { error = "pkmi_custody_balance_invalid"; return false; }
    }
    if (remaining) { error = "pkmi_custody_balance_invalid"; return false; }
    // ---- rebuild the derived spans from the compacted arenas
    std::vector<bool> scout_seen(tmp._policy_handle.size(), false);
    for (size_t i = 0; i < tmp._armies.active.size(); ++i) {
        const auto &a = tmp._armies;
        if (!a.active[i] || !a.scout[i]) continue;
        const auto owner = a.owner_slot[i];
        if (size_t(owner) >= scout_seen.size() || scout_seen[owner] || a.scout[i] > SCOUT_RETURN_PENDING ||
            a.reinforce_enabled[i] || a.cached_headcount[i] != 1 || tmp.corps_member(tmp.army_handle(int32_t(i))) ||
            (a.scout[i] == SCOUT_RETURN_PENDING && (tmp.army_lane_pending(int32_t(i)) || a.path_len[i]))) {
            error = "pkmi_bad_scout"; return false;
        }
        scout_seen[owner] = true;
    }
    size_t max_path_end = 0;
    size_t max_tpl_end = 0;
    for (size_t i = 0; i < tmp._armies.active.size(); ++i) {
        if (!tmp._armies.active[i]) continue;
        const int32_t off = tmp._armies.path_offset[i];
        const int32_t len = tmp._armies.path_len[i];
        if (len <= 0) {
            tmp._armies.path_len[i] = 0;
            tmp._armies.path_offset[i] = 0;
            tmp._armies.path_cursor[i] = 0;
        } else {
            if (off < 0 || (size_t)(off + len) > remap_path.size()) {
                error = "pkmi_bad_path_span";
                return false;
            }
            if (tmp._armies.path_cursor[i] < 0) tmp._armies.path_cursor[i] = 0;
            if (tmp._armies.path_cursor[i] > len) tmp._armies.path_cursor[i] = len;
            max_path_end = std::max(max_path_end, (size_t)(off + len));
        }
        const int32_t toff = tmp._armies.template_offset[i];
        const int32_t tlen = tmp._armies.template_len[i];
        if (tlen <= 0) {
            tmp._armies.template_len[i] = 0;
            tmp._armies.template_offset[i] = 0;
        } else {
            if (toff < 0 || (size_t)(toff + tlen) > remap_tpl.size()) {
                error = "pkmi_bad_template_span";
                return false;
            }
            max_tpl_end = std::max(max_tpl_end, (size_t)(toff + tlen));
        }
    }
    tmp._path_cells.assign(remap_path.begin(), remap_path.begin() + static_cast<std::ptrdiff_t>(max_path_end));
    tmp._template_rows.assign(remap_tpl.begin(), remap_tpl.begin() + static_cast<std::ptrdiff_t>(max_tpl_end));

    // Slot payload, free-list order and linked sets are continuation state.
    if (tmp._cell_states.size() > 1) {
        std::sort(tmp._cell_states.begin(), tmp._cell_states.end(),
                  [](const MilitaryCellState &a, const MilitaryCellState &b) { return a.cell < b.cell; });
        tmp._cell_states.erase(std::unique(tmp._cell_states.begin(), tmp._cell_states.end(),
                                           [](const MilitaryCellState &a, const MilitaryCellState &b) {
                                               return a.cell == b.cell;
                                           }),
                               tmp._cell_states.end());
    }
    if (tmp._cell_controller.size() != (size_t)tmp._terrain.cell_count) {
        if (tmp._cell_controller.size() < (size_t)tmp._terrain.cell_count) {
            error = "pkmi_controller_size_mismatch";
            return false;
        }
        tmp._cell_controller.resize((size_t)tmp._terrain.cell_count);
    }
    // Derived index + army cache.
    tmp._cell_head.assign((size_t)std::max(0, tmp._terrain.cell_count), -1);
    tmp._cell_state_index.assign((size_t)std::max(0, tmp._terrain.cell_count), -1);
    for (size_t i = 0; i < tmp._cell_states.size(); ++i) {
        const int32_t c = tmp._cell_states[i].cell;
        if (c >= 0 && (size_t)c < tmp._cell_state_index.size()) tmp._cell_state_index[(size_t)c] = (int32_t)i;
    }
    tmp.rebuild_cell_index();
    if (!military_validate_restored_exploration_paths(tmp, error)) return false;
    // Army caches are saved verbatim (refreshing here would diverge from the
    // live cache, which lags condition decay and needs the era mirror).
    return true;
}

} // namespace

bool MilitaryCore::restore(const uint8_t *data, size_t size, std::string &error,
                           const std::vector<MilitaryIntent> *pending_installments,
                           const std::vector<MilitaryIntent> *pending_purchases,
                           const std::vector<MilitaryIntent> *pending_goods) {
    error.clear();
    if (!_configured) {
        error = "military_not_configured";
        return false;
    }
    if (!data || size < 24) {
        error = "pkmi_empty";
        return false;
    }
    // Header pre-read: magic/version/catalog hash before any allocation.
    Reader head(data, size);
    if (head.u32() != PKMI_MAGIC) {
        error = "pkmi_bad_magic";
        return false;
    }
    if (head.u32() != PKMI_VERSION) {
        error = "pkmi_version_mismatch_expected_" + std::to_string(PKMI_VERSION);
        return false;
    }
    const uint64_t saved_hash = head.u64();
    if (saved_hash != _catalog.hash) {
        error = "pkmi_catalog_mismatch";
        return false;
    }
    // Decode into a temp copy of the configured object, then swap. The temp
    // shares catalog/terrain (cheap) but starts from a clean state.
    MilitaryCore tmp;
    tmp._configured = true;
    tmp._seed = _seed;
    tmp._catalog = _catalog;
    tmp._terrain = _terrain;
    tmp.reset_state();
    Reader r(data, size);
    if (!decode_into(tmp, r, error)) {
        // Transactional restore: `this` was never touched (decode_into works on
        // a temp instance created by restore()).
        return false;
    }
    // The game archive supplies all three committed ledgers. Standalone
    // store fixtures may instead decode incomplete combat snapshots.
    if (pending_installments && pending_purchases && pending_goods) {
        std::set<uint64_t> members;
        for (const auto &g : tmp._corps) {
            if (g.armies.size() > 1 || !g.incoming.empty()) { error = "pkmi_multiple_corps_bodies"; return false; }
            for (auto h : g.armies) members.insert(h);
        }
        for (size_t i = 0; i < tmp._armies.active.size(); ++i) {
            if (tmp._armies.active[i] && !members.count(tmp.army_handle(int(i)))) {
                error = "pkmi_unassigned_army"; return false;
            }
        }
        for (size_t i = 0; i < tmp._lots.active.size(); ++i) {
            if (tmp._lots.active[i] && tmp._lots.count[i] && tmp._lots.location_kind[i] != MILITARY_LOT_ARMY) {
                error = "pkmi_unassigned_soldiers"; return false;
            }
        }
        for (const auto &o : tmp._training) if (!o.corps) { error = "pkmi_unassigned_course"; return false; }
    }
    if (pending_purchases) {
        // Core orders are strictly increasing by source_id. The bridge sorts
        // its copy, so missing, repeated and substituted requests all fail.
        const auto matches = [](const MilitaryIntent &row, const MilitaryPurchaseOrder &order) {
            const auto &a = order.intent;
            return row.source_id == a.source_id && row.kind == a.kind && row.country_a == a.country_a &&
                row.cell == a.cell && row.good == a.good && row.count == a.count && row.amount == a.amount;
        };
        if (!std::equal(pending_purchases->begin(), pending_purchases->end(),
                        tmp._purchase_orders.begin(), tmp._purchase_orders.end(), matches)) {
            error = "pkmi_purchase_receipt_invalid"; return false;
        }
    }
    if (pending_goods && !tmp.matches_treaty_goods(*pending_goods)) {
        error = "pkmi_goods_receipt_invalid"; return false;
    }
    if (pending_installments) {
        std::map<uint64_t, std::pair<uint64_t, int64_t>> expected;
        for (const auto &row : tmp._reparations) if (row.pending_amount)
            expected.emplace(row.source(), std::make_pair(row.payer, row.pending_amount));
        // Gifts and paid treaties wait on the same kind of receipt.
        for (const auto &row : tmp._diplo_payments)
            expected.emplace(row.source(), std::make_pair(row.from_handle, row.amount));
        for (const auto &row : *pending_installments) {
            const auto it = expected.find(row.source_id);
            if (it == expected.end() || it->second.first != row.country_a || it->second.second != row.amount) {
                error = "pkmi_installment_receipt_invalid"; return false;
            }
            expected.erase(it);
        }
        if (!expected.empty()) { error = "pkmi_installment_receipt_missing"; return false; }
    }
    for (const auto &row : tmp._breakthroughs) {
        if (row.until_day < tmp._last_day || row.until_day - tmp._last_day > MilitaryBreakthrough::DAYS) {
            error = "pkmi_bad_breakthrough";
            return false;
        }
    }
    // Sanity: every lot / army reference must resolve on this map.
    const size_t cells = (size_t)std::max(0, _terrain.cell_count);
    for (size_t i = 0; i < tmp._lots.active.size(); ++i) {
        if (!tmp._lots.active[i]) continue;
        if (tmp._lots.location_kind[i] == (uint8_t)MILITARY_LOT_GARRISON) {
            const int32_t loc = tmp._lots.location[i];
            if (loc < 0 || (size_t)loc >= cells) {
                error = "pkmi_lot_cell_out_of_range";
                return false;
            }
        } else if (!mil::army_alive(tmp._armies, tmp._lots.location[i])) {
            error = "pkmi_lot_army_missing";
            return false;
        }
    }
    for (size_t i = 0; i < tmp._armies.active.size(); ++i) {
        if (!tmp._armies.active[i]) continue;
        const int32_t cell = tmp._armies.cell[i];
        if (cell < 0 || (size_t)cell >= cells) {
            error = "pkmi_army_cell_out_of_range";
            return false;
        }
    }
    if (tmp._cell_controller.size() != cells) tmp._cell_controller.resize(cells, -1);

    // ---- commit (transactional swap)
    military_market_reuse_cancel(*this);
    _seed = tmp._seed;
    _last_day = tmp._last_day;
    _next_sequence = tmp._next_sequence;
    _next_id = tmp._next_id;
    _next_event_id = tmp._next_event_id;
    _control_revision = tmp._control_revision;
    _front_revision = tmp._front_revision;
    _path_daily_requests = std::move(tmp._path_daily_requests);
    _pending = std::move(tmp._pending);
    _lot_next = std::move(tmp._lot_next);
    _lot_link_kind = std::move(tmp._lot_link_kind);
    _lot_link_loc = std::move(tmp._lot_link_loc);
    _lot_army_head = std::move(tmp._lot_army_head);
    _lot_cell_head = std::move(tmp._lot_cell_head);
    _lot_index_ok = tmp._lot_index_ok;
    _lot_garrison_lookup_complete = tmp._lot_garrison_lookup_complete;
    _army_lane_pending = std::move(tmp._army_lane_pending);
    _lots = std::move(tmp._lots);
    _training = std::move(tmp._training);
    _next_front_id = tmp._next_front_id;
    _fronts = std::move(tmp._fronts);
    rebuild_front_topology(_fronts, _terrain);
    _next_corps_id = tmp._next_corps_id;
    _corps = std::move(tmp._corps);
    _armies = std::move(tmp._armies);
    _path_cells = std::move(tmp._path_cells);
    _template_rows = std::move(tmp._template_rows);
    _stocks = std::move(tmp._stocks);
    _stock_index_ok = false;
    _stock_rows.clear();
    _shipments = std::move(tmp._shipments);
    _purchase_orders = std::move(tmp._purchase_orders);
    _next_purchase_id = tmp._next_purchase_id;
    _maint_rows = std::move(tmp._maint_rows);
    _engagements = std::move(tmp._engagements);
    _breakthroughs = std::move(tmp._breakthroughs);
    _wars = std::move(tmp._wars);
    _truces = std::move(tmp._truces);
    _reparations = std::move(tmp._reparations);
    _next_coalition_id = tmp._next_coalition_id;
    _diplomacy_revision = tmp._diplomacy_revision;
    _diplo_directed = std::move(tmp._diplo_directed);
    _diplo_treaties = std::move(tmp._diplo_treaties);
    _diplo_reputations = std::move(tmp._diplo_reputations);
    _next_proposal_id = tmp._next_proposal_id;
    _next_payment_id = tmp._next_payment_id;
    _next_note_id = tmp._next_note_id;
    _diplo_proposals = std::move(tmp._diplo_proposals);
    _diplo_payments = std::move(tmp._diplo_payments);
    _diplo_notes = std::move(tmp._diplo_notes);
    _battle_log = std::move(tmp._battle_log);
    _areas = std::move(tmp._areas);
    _explorations = std::move(tmp._explorations);
    _policies = std::move(tmp._policies);
    _policy_handle = std::move(tmp._policy_handle);
    _ai_country = std::move(tmp._ai_country);
    _ai_next_decision_day = std::move(tmp._ai_next_decision_day);
    _cell_states = std::move(tmp._cell_states);
    _cell_controller = std::move(tmp._cell_controller);
    _ledger_received = tmp._ledger_received;
    _ledger_consumed = tmp._ledger_consumed;
    _ledger_intercepted_out = tmp._ledger_intercepted_out;
    _ledger_intercepted_in = tmp._ledger_intercepted_in;
    _ledger_returned = tmp._ledger_returned;
    _ledger_stock = tmp._ledger_stock;
    _ledger_transit = tmp._ledger_transit;
    _events = std::move(tmp._events);
    _event_day_rows.clear(); _event_index_day = -1;
    rebuild_exploration_index();
    _exploration_daily_path_requests.clear();
    _exploration_observer_slot = -1;
    _exploration_explored_view.clear();
    _visible_view.clear();
    _exploration_view_day = -1;
    _exploration_view_revision = 0;
    _exploration_trail.clear();
    _exploration_trail_stamp.clear();
    _exploration_trail_gen = 1;

    invalidate_engagement_members(); // Rebuild derived state only after successful commit.
    _cell_head.assign(cells, -1);
    _cell_engagement_mask.assign(cells, 0);
    _front_edge_set.assign(cells * 6, 0);
    _front_edges.clear();
    _front_edge_pos.clear();
    restore_front_geometry();
    _front_recompute = 1;
    _threat.assign(cells, 0);
    _guard.assign(cells, 0);
    _threat_stamp.assign(cells, 0);
    _threat_owner.assign(cells, 0);
    _guard_owners.assign(cells, 0);
    _dij_dist.assign(cells, 0);
    _dij_parent.assign(cells, -1);
    _dij_stamp.assign(cells, 0);
    _dij_gen = 1;
    _heap.clear();
    _cell_owner_dirty.assign(cells, 0);
    _report = MilitaryReport();
    _report.day = _last_day;
    _attrition_intents.clear();
    _last_digest = MilitaryWorldDigest();
    // The previous-day ledger is a derived signal for the divergence probe, not
    // state: after a restore there is no "yesterday" to compare against, so the
    // first rebuild must not report the whole map as repaired.
    _state_ledger_prev.clear();
    _state_ledger_prev_valid = false;
    _country_annual_revenue.clear();
    _country_era.clear();
    _war_intents.clear();
    _event_counter_control = 0;
    rebuild_cell_index();
    // Cached army stats were restored verbatim from the save (hash parity).

    return true;
}

} // namespace pk
