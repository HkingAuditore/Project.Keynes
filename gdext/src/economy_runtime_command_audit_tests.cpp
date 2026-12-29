#include "economy_runtime.h"
#include "economy_runtime_test_access.h"
#include "runtime_economy_pod.h"

#include <memory>

namespace pk {

bool EconomyTargetSelectorTests::run_owned_stock_audit(std::string &error) {
    auto authority = std::make_unique<RuntimeEconomyPodAuthority>();
    auto runtime = std::make_unique<NativeEconomyRuntime>();
    auto &rt = *runtime;
    authority->initialize_state(2, 2);
    authority->set_authority_mode(RuntimeEconomyAuthorityMode::POD_ACTIVE);
    auto &owned = authority->state();
    // This is the production OwnedState alias. No live-world scheduler or wall
    // clock chooses whether the command falls before or after an epoch close.
    rt._formula_owned = &owned;
    rt._cell_count = 2;
    rt._good_merchant_buy_factor_q16 = {65536, 65536};
    rt._closing_audit_mode = 2;
    rt._closing_audit_runtime_disabled = false;
    const auto expect = [&](bool ok, const char *label) {
        if (!ok && error.empty()) error = label;
        return ok;
    };
    const auto apply = [&](int32_t opcode, int32_t good, int64_t quantity,
                           int64_t expected_settled) {
        RuntimeEconomyPodCommand command;
        command.opcode = opcode;
        command.target_cell = 0;
        command.target_country = good;
        command.payload0 = quantity;
        int64_t settled = -1;
        return authority->try_apply_owned_core_command(command, error, settled) &&
            rt.pull_owned_command_result(owned, command, settled, error) &&
            expect(settled == expected_settled, "owned_stock_audit_settled_quantity");
    };
    const auto run = [&]() {
        owned.market.stock.write_scalar(0, 120);
        owned.market.stock.write_scalar(1, 80);
        rt._closing_totals = rt.audit_totals();
        rt.begin_incremental_audit_epoch();
        rt._epoch_active = false;
        // The completed epoch never wrote either lane. Both 400000-unit
        // additions must be part of the next opening, even after the per-epoch
        // explicit delta has reset. The old implementation loses all 800000.
        if (!apply(NativeEconomyRuntime::COMMAND_ADD_STOCK, 0, 400000, 400000) ||
            !apply(NativeEconomyRuntime::COMMAND_ADD_STOCK, 1, 400000, 400000))
            return false;
        if (!expect(rt._explicit_stock_delta == 800000,
                    "owned_stock_audit_explicit_delta_once")) return false;
        rt.clear_epoch_metrics();
        const auto opening = rt.audit_totals_from_shadow(rt._closing_totals);
        const auto full = rt.audit_totals();
        if (!expect(opening.goods_stock == 800200 &&
                    opening.goods_stock == full.goods_stock &&
                    rt._explicit_stock_delta == 0,
                    "owned_stock_audit_idle_opening_missing_800000")) return false;
        rt._opening_totals = opening;
        rt.begin_incremental_audit_epoch();
        rt._epoch_active = true;
        // Repeated writes of one lane register it once. The active-epoch
        // ledger still books each settled quantity, including capped removal.
        if (!apply(NativeEconomyRuntime::COMMAND_REMOVE_STOCK, 0, 17, 17) ||
            !apply(NativeEconomyRuntime::COMMAND_REMOVE_STOCK, 0, 23, 23) ||
            !apply(NativeEconomyRuntime::COMMAND_ADD_STOCK, 0, 9, 9) ||
            !apply(NativeEconomyRuntime::COMMAND_REMOVE_STOCK, 1, 900000, 400080))
            return false;
        const auto closing = rt.incremental_audit_totals();
        if (!expect(closing.goods_stock == rt.audit_totals().goods_stock &&
                    closing.goods_stock == opening.goods_stock + rt._explicit_stock_delta &&
                    rt._audit_market_touched_lanes.size() == 2,
                    "owned_stock_audit_active_ledger_and_dedup")) return false;
        rt._closing_totals = closing;
        rt.commit_incremental_audit_shadow();
        rt._epoch_active = false;
        rt.clear_epoch_metrics();
        const auto next = rt.audit_totals_from_shadow(rt._closing_totals);
        if (!expect(next.goods_stock == closing.goods_stock,
                    "owned_stock_audit_next_epoch_no_duplicate")) return false;
        rt._opening_totals = next;
        rt.begin_incremental_audit_epoch();
        // Another idle command after the shadow advances must be included in
        // the new generation rather than suppressed by the prior lane stamp.
        if (!apply(NativeEconomyRuntime::COMMAND_ADD_STOCK, 0, 11, 11)) return false;
        rt.clear_epoch_metrics();
        if (!expect(rt.audit_totals_from_shadow(rt._closing_totals).goods_stock ==
                        closing.goods_stock + 11 &&
                    rt.audit_totals().goods_stock == closing.goods_stock + 11,
                    "owned_stock_audit_next_generation_notification")) return false;

        // Exercise the restore-derived-state boundary, not a second save codec:
        // clear candidate scratch, install replacement stores, then run the
        // same audit snapshot/shadow rebuild used by end_restore(). The full
        // ECP2 round-trip remains covered by the world save/replay fixtures.
        rt.prepare_restore_candidate_scratch();
        authority->initialize_state(2, 2);
        owned.market.stock.write_scalar(0, 13);
        owned.market.stock.write_scalar(1, 17);
        rt._closing_totals = rt.audit_totals();
        rt._opening_totals = rt._closing_totals;
        rt.rebuild_incremental_audit_shadow();
        rt._closing_audit_force_full = true;
        rt.begin_incremental_audit_epoch();
        if (!apply(NativeEconomyRuntime::COMMAND_ADD_STOCK, 0, 7, 7) ||
            !apply(NativeEconomyRuntime::COMMAND_REMOVE_STOCK, 1, 4, 4))
            return false;
        rt.clear_epoch_metrics();
        return expect(rt.audit_totals_from_shadow(rt._closing_totals).goods_stock == 33 &&
                      rt.audit_totals().goods_stock == 33 &&
                      rt._audit_market_touched_lanes.size() == 2,
                      "owned_stock_audit_restore_rebuild_discards_old_lanes");
    };
    const bool ok = run();
    // The fixture only aliases the store; it does not own a world handoff.
    rt._formula_owned = nullptr;
    return ok;
}

bool EconomyTargetSelectorTests::run_personnel_receipts(std::string &error) {
    const auto expect = [&](bool ok, const char *label) {
        if (!ok && error.empty()) error = label;
        return ok;
    };
    // Two worlds on this thread intentionally reuse the same request identities.
    for (int world = 0; world < 2; ++world) {
#include "economy_runtime_personnel_receipt_test.inc"
#include "economy_runtime_military_ack_pressure_test.inc"
    }
    // Era advancement population must include embarked army personnel owned by
    // the country (both total population and profession breakdown) without
    // bleeding other countries' or inactive lanes.
    {
        auto era_fixture = std::make_unique<NativeEconomyRuntime>();
        auto &rt = *era_fixture;
        constexpr uint64_t country_a = 0x100000001ULL;
        constexpr uint64_t country_b = 0x100000002ULL;
        rt._configured = true;
        rt._bootstrapped = true;
        rt._cell_count = 2;
        rt._epoch_country_handles = {country_a, country_b};
        rt._epoch_cell_country = {0, 1};
        rt._profession_ids = {"unemployed", "soldier"};
        rt._signatures.resize(2);
        rt._signatures[0].profession_id = 0;
        rt._signatures[1].profession_id = 1;
        auto &pop = rt.population_store();
        pop.clear(2);
        const int32_t slot_a = pop.allocate_slot(0, 0);
        if (!expect(slot_a >= 0, "era_army_pop_slot_a")) return false;
        pop.population.write_scalar(slot_a, 100);
        auto &armies = rt._army_personnel;
        const int32_t a1 = armies.ensure(0x100000010ULL);
        const int32_t a2 = armies.ensure(0x100000011ULL);
        const int32_t b1 = armies.ensure(0x100000012ULL);
        const int32_t zero_row = armies.ensure(0x100000013ULL);
        if (!expect(a1 >= 0 && a2 >= 0 && b1 >= 0 && zero_row >= 0, "era_army_pop_rows")) return false;
        armies.country_handle[a1] = country_a;
        armies.profession_id[a1] = 1;
        armies.signature_id[a1] = 1;
        armies.population[a1] = 50;
        // Fallback to signature_id when profession_id is unset.
        armies.country_handle[a2] = country_a;
        armies.profession_id[a2] = -1;
        armies.signature_id[a2] = 1;
        armies.population[a2] = 25;
        // Foreign army on country A's cell still belongs to country B.
        armies.country_handle[b1] = country_b;
        armies.cell[b1] = 0;
        armies.profession_id[b1] = 1;
        armies.signature_id[b1] = 1;
        armies.population[b1] = 70;
        // Zero-pop lane must be ignored.
        armies.country_handle[zero_row] = country_a;
        armies.profession_id[zero_row] = 1;
        armies.population[zero_row] = 0;

        const godot::Dictionary sum_a = rt.era_advancement_economy_summary(static_cast<int64_t>(country_a));
        const godot::PackedInt64Array prof_a = sum_a.get("profession_population", godot::PackedInt64Array());
        if (!expect(bool(sum_a.get("ok", false)) &&
                    int64_t(sum_a.get("population", -1)) == 175 &&
                    prof_a.size() == 2 && prof_a[0] == 100 && prof_a[1] == 75,
                    "era_army_pop_country_a_mismatch")) return false;

        const godot::Dictionary sum_b = rt.era_advancement_economy_summary(static_cast<int64_t>(country_b));
        const godot::PackedInt64Array prof_b = sum_b.get("profession_population", godot::PackedInt64Array());
        if (!expect(bool(sum_b.get("ok", false)) &&
                    int64_t(sum_b.get("population", -1)) == 70 &&
                    prof_b.size() == 2 && prof_b[0] == 0 && prof_b[1] == 70,
                    "era_army_pop_country_b_mismatch")) return false;
    }
    // War devastation receipts are persisted query rows inside _pending_commands.
    // start_epoch must retain them (never pop them into _epoch_commands),
    // military_queued_commands_through must not count them as executable work,
    // and direct execution must still refuse them.
    {
        using E = NativeEconomyRuntime;
        auto dev_fixture = std::make_unique<E>();
        auto &rt = *dev_fixture;
        rt._configured = true;
        rt._bootstrapped = true;
        rt._cell_count = 1;
        rt._current_day = 3;
        rt._last_committed_day = 3;
        rt._sample_day = 3;
        rt._environment_day = 4;
        rt._environment_temperature_q16 = {0};
        rt._cell_rain_event_q16.assign(1, 0);
        rt._cell_hazard_today_mask.assign(1, 0);
        rt._cell_dry_streak_days.assign(1, 0);
        rt._cell_days_since_hazard.assign(1, 0);
        rt._cell_previous_hazard_mask.assign(1, 0);
        rt._merchant_primary_slot = {-1};
        rt._market_cell_offsets = {0};
        rt._committed_cells.resize(1);
        rt.population_store().clear(1);
        rt.market_store().clear();
        rt.market_store().cell_to_market.assign(1, -1);

        E::Command dev_cmd;
        dev_cmd.opcode = E::COMMAND_MILITARY_WAR_DEVASTATION;
        dev_cmd.sequence = 9001;
        dev_cmd.effective_day = 3;
        dev_cmd.i32_0 = 0;
        dev_cmd.i64_0 = 0; // valid packed bp (0,0,0): emits terminal zero receipt
        dev_cmd.i64_1 = 42;
        if (!rt.apply_command(dev_cmd, error)) return false;

        int64_t b = -1, c = -1, lc = -1, lg = -1;
        if (!expect(rt.military_war_devastation_receipt(9001, b, c, lc, lg) &&
                    b == 0 && c == 0 && lc == 0 && lg == 0,
                    "devastation_receipt_missing_after_apply")) return false;
        if (!expect(rt.military_queued_commands_through(4) == 0,
                    "devastation_receipt_counted_as_queued_command")) return false;

        if (!rt.finish_epoch_start_after_fiscal(4, error)) return false;
        if (!expect(rt._epoch_commands.empty() && rt._pending_commands.size() == 2 &&
                    rt.military_war_devastation_receipt(9001, b, c, lc, lg),
                    "devastation_receipt_not_retained_across_epoch_begin")) return false;

        E::Command receipt_cmd;
        receipt_cmd.opcode = E::COMMAND_MILITARY_DEVASTATION_RECEIPT;
        receipt_cmd.sequence = 9001;
        receipt_cmd.effective_day = 4;
        std::string refused;
        if (!expect(!rt.apply_command(receipt_cmd, refused) &&
                    refused == "military_devastation_receipt_not_executable",
                    "devastation_receipt_execution_must_fail")) return false;
    }
    return true;
}

bool EconomyTargetSelectorTests::run_formation_estate(
        NativeEconomyRuntime &rt, uint64_t owner, std::string &error) {
    using E = NativeEconomyRuntime;
    rt._cell_count = 1;
    rt._current_day = 3;
    rt._last_committed_day = 3;
    rt._sample_day = 3;
    rt._committed_generation = 1;
    rt._signatures.resize(1);
    rt.population_store().clear(1);
    rt._trace_mode = E::TRACE_FULL_DEBUG;
    rt._staging_events.cashflow_cell = 0;
    constexpr uint64_t army = 0x10000006bULL;
    auto &a = rt._army_personnel;
    const auto row = a.ensure(army);
    a.country_handle[row] = owner;
    a.cell[row] = 0;
    a.signature_id[row] = 0;
    a.population[row] = 5;
    a.funds[row] = 29;
    int64_t moved = 0;
    if (!rt.pay_army_lane_from_worker_country(army, owner, 7, moved, error)) return false;
    if (moved != 7 || a.funds[row] != 36 || a.epoch_income[row] != 7) {
        error = "formation_estate_wage_missing";
        return false;
    }
    RuntimeEconomyPodCommand cmd;
    cmd.target_cohort = army;
    cmd.target_cell = 0;
    cmd.opcode = E::COMMAND_ARMY_DISEMBARK;
    cmd.target_country = -1;
    cmd.payload1 = 1;
    cmd.payload2 = E::COMMAND_MILITARY_CONVERSION_RECEIPT;
    for (int i = 0; i < 3; ++i) {
        cmd.request_id = 4402 + i;
        cmd.payload0 = i ? 8 : 2;
        if (!rt.apply_pod_command(cmd, error)) return false;
        int64_t actual = -1;
        if (!rt.military_personnel_receipt(cmd.request_id, cmd.opcode, actual) ||
            actual != (i == 0 ? 2 : i == 1 ? 3 : 0) ||
            (i == 0 ? a.funds[row] != 36 || a.population[row] != 3 : a.find(army) != a.NO_ROW) ||
            rt._external_population_delta != (i ? -5 : -2) ||
            rt._structural_funds_to_treasury != (i ? 36 : 0)) {
            error = "formation_estate_lane_or_receipt_mismatch";
            return false;
        }
    }
    const auto &trace = rt._staging_events.cashflows;
    if (trace.size() != 1 || trace.front().cohort_handle != army ||
        trace.front().income != 7 || trace.front().expense != 36) {
        error = "formation_wage_income_or_estate_expense_mismatch";
        return false;
    }
    return true;
}

} // namespace pk
