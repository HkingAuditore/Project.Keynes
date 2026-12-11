#include "economy_runtime.h"
#include "economy_runtime_persistence_codec.h"
#include "economy_runtime_test_access.h"

#include <memory>

namespace pk {

bool EconomyTargetSelectorTests::run_producer_continuation(std::string &error) {
    auto source = std::make_unique<NativeEconomyRuntime>();
    auto target = std::make_unique<NativeEconomyRuntime>();
    source->_cell_count = 2;
    source->market_store().good_count = 2;
    source->_market_signals.clear(2);
    source->_market_signals.cell_offsets = {0, 1, 2};
    source->_market_signals.good_ids = {0, 1};
    source->_market_signals.business_demand_ema = {3, 4};
    source->_market_signals.offered_supply_ema = {5, 6};
    source->_market_signals.realized_withdrawal_ema = {7, 8};
    source->_market_signals.cost_anchor_price = {100, 200};
    // Supported/discarded sales must not become a fictitious 100% merchant
    // channel after a cold restore. Both generations are read by quotes.
    source->_epoch_producer_sellable_current = {1000, 2000};
    source->_epoch_producer_merchant_sold_current = {200, 0};
    // The second signal can be created after the prior epoch's sample.
    source->_epoch_previous_producer_sellable = {500};
    source->_epoch_previous_producer_merchant_sold = {400};
    source->_save.active = true;
    source->_save.section = persistence_codec::SAVE_SECTION_SIGNALS;
    const auto packed = source->read_save_chunk(65536);
    const std::vector<uint8_t> wire(packed.ptr(), packed.ptr() + packed.size());
    target->_cell_count = 2;
    target->market_store().good_count = 2;
    target->_market_signals.clear(2);
    target->_restore.header_seen = true;
    target->_restore.schema_version = NativeEconomyRuntime::SCHEMA_VERSION;
    if (!target->decode_restore_chunk(wire, error)) return false;
    if (target->_epoch_producer_sellable_current != source->_epoch_producer_sellable_current ||
        target->_epoch_producer_merchant_sold_current != source->_epoch_producer_merchant_sold_current ||
        target->_epoch_previous_producer_sellable != source->_epoch_previous_producer_sellable ||
        target->_epoch_previous_producer_merchant_sold != source->_epoch_previous_producer_merchant_sold) {
        error = "producer_sales_history_cold_restore_lost";
        return false;
    }
    target->prepare_restore_candidate_scratch();
    if (!target->_epoch_producer_sellable_current.empty() ||
        !target->_epoch_producer_merchant_sold_current.empty() ||
        !target->_epoch_previous_producer_sellable.empty() ||
        !target->_epoch_previous_producer_merchant_sold.empty()) {
        error = "producer_sales_history_warm_restore_leaked";
        return false;
    }

    // P0/P1/P2 pricing & producer support invariants.
    auto rt = std::make_unique<NativeEconomyRuntime>();
    rt->_cell_count = 1;
    rt->market_store().market_count = 1;
    rt->market_store().good_count = 1;
    rt->market_store().cell_to_market = {0};
    rt->market_store().price = {41557};
    rt->market_store().stock = {0};
    rt->_good_storage_modes = {0};
    rt->_good_default_price = {4000};
    rt->_good_monetary_issue_values = {0};
    rt->_good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE * 10};
    rt->_good_excess_demand_weight_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt->_good_inventory_weight_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt->_good_shortage_weight_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt->_good_cost_anchor_weight_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt->_good_inactive_reversion_weight_q16 = {0};
    rt->_good_demand_price_elasticity_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt->_good_price_adjust_q16 = {NativeEconomyRuntime::Q16_ONE / 16};
    rt->_derived_business_demand_weight_q16 = NativeEconomyRuntime::Q16_ONE / 2;
    rt->_market_signals.clear(1);
    rt->_market_signals.cell_offsets = {0, 1};
    rt->_market_signals.good_ids = {0};
    rt->_market_signals.business_demand_ema = {0};
    rt->_market_signals.offered_supply_ema = {0};
    rt->_market_signals.realized_withdrawal_ema = {0};
    rt->_market_signals.cost_anchor_price = {2822};
    rt->_epoch_business_demand_ema = {0};
    rt->_epoch_offered_supply_ema = {0};
    rt->_epoch_cost_anchor_price = {2822};
    rt->_epoch_derived_business_demand = {20000};
    rt->_epoch_derived_anchor_price = {700000};
    int64_t sat = 0;

    // P0: stale positive cost_anchor_price must not block derived shadow anchor
    // when active supply and stock are both zero.
    const auto p0_unsupplied = rt->price_pressure(0, 0, 0, 0, 0, 0, sat);
    if (p0_unsupplied.adjustment_anchor_price != 700000 - 41557) {
        error = "p0_stale_cost_anchor_blocked_derived_shadow_anchor";
        return false;
    }
    // Control: when stock > 0, positive cost anchor keeps shadow anchor gated.
    const auto p0_stocked = rt->price_pressure(0, 0, 0, 1000, 0, 0, sat);
    if (p0_stocked.adjustment_anchor_price != 4000) {
        error = "p0_stocked_good_should_not_use_derived_shadow_anchor";
        return false;
    }

    // P1: non-monetary producer support valuation is capped at
    // default_price / PRODUCER_SUPPORT_PRICE_DENOMINATOR (5%)
    // even when market price has inflated far above default_price.
    rt->market_store().price.write_scalar(0, 500000);
    const int64_t p1_inflated = rt->producer_support_receipt_value(
        0, 0, NativeEconomyRuntime::GOODS_SCALE, sat);
    if (p1_inflated != 4000 / NativeEconomyRuntime::PRODUCER_SUPPORT_PRICE_DENOMINATOR) {
        error = "p1_producer_support_valuation_not_capped_at_default_price";
        return false;
    }
    rt->market_store().price.write_scalar(0, 2000);
    const int64_t p1_deflated = rt->producer_support_receipt_value(
        0, 0, NativeEconomyRuntime::GOODS_SCALE, sat);
    if (p1_deflated != 2000 / NativeEconomyRuntime::PRODUCER_SUPPORT_PRICE_DENOMINATOR) {
        error = "p1_producer_support_valuation_below_default_price_wrong";
        return false;
    }

    // P2: inflated cost_anchor_price is bounded at 4x default_price in
    // adjustment_anchor so upward price steps cannot compound exponentially.
    rt->market_store().price.write_scalar(0, 41557);
    rt->_epoch_cost_anchor_price = {500000};
    rt->_epoch_derived_business_demand = {0};
    rt->_epoch_derived_anchor_price = {0};
    const auto p2_bounded = rt->price_pressure(0, 0, 0, 1000, 0, 0, sat);
    if (p2_bounded.adjustment_anchor_price != 4000 * 4) {
        error = "p2_cost_anchor_adjustment_step_not_bounded";
        return false;
    }

    // P3: monetary goods (gold/silver) stay pinned to their configured face
    // value regardless of offered_supply_ema / zero demand / drifted price.
    rt->_good_monetary_issue_values = {80000};
    rt->_good_default_price = {10000};
    rt->_good_max_price_rise_q16 = {NativeEconomyRuntime::Q16_ONE / 8};
    rt->_good_max_price_fall_q16 = {NativeEconomyRuntime::Q16_ONE / 16};
    rt->market_store().price.write_scalar(0, 1800);
    rt->market_store().stock.write_scalar(0, 0);
    rt->_epoch_offered_supply_ema = {50000};
    const auto p3_monetary = rt->price_pressure(0, 0, 0, 0, 0, 0, sat);
    if (p3_monetary.adjustment_anchor_price != 80000 ||
        p3_monetary.excess_q16 != 0 || p3_monetary.total_q16 != 0 ||
        p3_monetary.change_q16 != 0) {
        error = "p3_monetary_good_price_pressure_nonzero";
        return false;
    }
    bool rate_clamped = true;
    bool rise_damped = true;
    bool min_tick = true;
    const int64_t p3_next = rt->next_price_v6(
        0, 1800, p3_monetary, 1, sat, rate_clamped, rise_damped, &min_tick);
    if (p3_next != 80000 || rate_clamped || rise_damped || min_tick) {
        error = "p3_monetary_good_next_price_not_pinned_to_face_value";
        return false;
    }

    // P4: unsupplied good with small remnant stock (< derived demand) must not
    // stay pinned at floor price 1 by a -1.0 inventory overhang; once supply
    // resumes or stock exceeds demand+derived, inventory overhang still clears.
    rt->_good_monetary_issue_values = {0};
    rt->_good_default_price = {10000};
    rt->_good_excess_demand_weight_q16 = {8192};
    rt->_good_inventory_weight_q16 = {32768};
    rt->_good_shortage_weight_q16 = {65536};
    rt->_good_cost_anchor_weight_q16 = {16384};
    rt->_good_demand_price_elasticity_q16 = {29491};
    rt->_good_price_adjust_q16 = {922};
    rt->_good_max_price_rise_q16 = {8192};
    rt->_good_max_price_fall_q16 = {4096};
    rt->market_store().price.write_scalar(0, 1);
    rt->market_store().stock.write_scalar(0, 4921);
    rt->_epoch_business_demand_ema = {980};
    rt->_epoch_offered_supply_ema = {0};
    rt->_epoch_cost_anchor_price = {7891};
    rt->_epoch_derived_business_demand = {7768};
    rt->_epoch_derived_anchor_price = {1482955};
    const auto p4_deadlock = rt->price_pressure(0, 0, 0, 4921, 0, 0, sat);
    if (p4_deadlock.total_q16 <= 0 || p4_deadlock.inventory_q16 <= 0) {
        error = "p4_remnant_stock_still_blocks_derived_price_recovery";
        return false;
    }
    const int64_t p4_next = rt->next_price_v6(
        0, 1, p4_deadlock, 1, sat, rate_clamped, rise_damped, &min_tick);
    if (p4_next <= 1) {
        error = "p4_remnant_stock_next_price_stayed_pinned_at_floor";
        return false;
    }
    // Control A: once active supply resumes, real demand governs inventory_q16.
    rt->_epoch_offered_supply_ema = {5000};
    const auto p4_supplied = rt->price_pressure(0, 0, 0, 4921, 0, 0, sat);
    if (p4_supplied.inventory_q16 >= 0) {
        error = "p4_supplied_good_should_restore_real_inventory_overhang";
        return false;
    }
    // Control B: even with supply == 0, genuine glut (stock >> demand+derived)
    // still produces downward inventory pressure.
    rt->_epoch_offered_supply_ema = {0};
    const auto p4_glut = rt->price_pressure(0, 0, 0, 50000, 0, 0, sat);
    if (p4_glut.inventory_q16 >= 0 || p4_glut.total_q16 >= 0) {
        error = "p4_true_glut_should_still_clear_downward";
        return false;
    }
    return true;
}

} // namespace pk
