#include "economy_authority_transfer.h"
#include "economy_runtime.h"
#include "economy_runtime_persistence_codec.h"
#include "economy_runtime_test_access.h"
#include <limits>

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
    source->_epoch_desired_business_demand = {140, 7654};
    source->_epoch_funded_business_demand = {140, 5807};
    source->_production_input_reserve = {8, 0};
    source->_construction_material_reserve = {49500, 0};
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
    if (target->_epoch_desired_business_demand != source->_epoch_desired_business_demand ||
        target->_epoch_funded_business_demand != source->_epoch_funded_business_demand ||
        target->_production_input_reserve != source->_production_input_reserve ||
        target->_construction_material_reserve != source->_construction_material_reserve) {
        error = "trade_scan_observation_cold_restore_lost";
        return false;
    }
    for (size_t column = 0; column < 4; ++column) {
        auto broken = wire;
        // First row: 16 byte chunk header, 68 byte signal prefix.
        broken.at(16 + 68 + 8 * column + 7) |= 0x80;
        auto rejected = std::make_unique<NativeEconomyRuntime>();
        rejected->_cell_count = 2;
        rejected->market_store().good_count = 2;
        rejected->_market_signals.clear(2);
        rejected->_restore.header_seen = true;
        rejected->_restore.schema_version = NativeEconomyRuntime::SCHEMA_VERSION;
        std::string reason;
        if (rejected->decode_restore_chunk(broken, reason) ||
                reason != "save_market_signal_record_invalid" ||
                !rejected->_market_signals.good_ids.empty()) {
            error = "negative_trade_scan_observation_accepted";
            return false;
        }
    }
    target->prepare_restore_candidate_scratch();
    if (!target->_epoch_desired_business_demand.empty() ||
        !target->_epoch_funded_business_demand.empty() ||
        !target->_production_input_reserve.empty() ||
        !target->_construction_material_reserve.empty()) {
        error = "trade_scan_observation_warm_restore_leaked";
        return false;
    }
    if (!target->_epoch_producer_sellable_current.empty() ||
        !target->_epoch_producer_merchant_sold_current.empty() ||
        !target->_epoch_previous_producer_sellable.empty() ||
        !target->_epoch_previous_producer_merchant_sold.empty()) {
        error = "producer_sales_history_warm_restore_leaked";
        return false;
    }

    // Countries 0 and 2 met before their borders drifted apart. Losing that
    // after a load silently ends their trade weeks later.
    {
        NativeEconomyRuntime origin, loaded;
        for (auto *side : {&origin, &loaded}) {
            side->_cell_count = 3;
            side->market_store().market_count = 3;
            side->market_store().good_count = 1;
            side->market_store().cell_to_market = {0, 1, 2};
            side->market_store().stock = {0, 0, 0};
        }
        origin._country_trade_contact_stride = 3;
        origin._country_trade_contact = {1, 0, 1, 0, 1, 0, 1, 0, 1};
        const auto saved = EconomyAuthorityTransfer::capture_trade_continuation(origin);
        if (!EconomyAuthorityTransfer::restore_trade_continuation(loaded, saved) ||
            loaded._country_trade_contact_stride != 3 ||
            loaded._country_trade_contact != origin._country_trade_contact) {
            error = "trade_contact_cold_restore_lost";
            return false;
        }
        // stride(4) + count(4) + 9 cells close the record: refuse an asymmetric
        // pair, a value other than 0/1, a missing self row and a wrong stride.
        for (const auto &[from_end, value] : {std::pair<size_t, uint8_t>{7, 0}, {8, 2}, {9, 0}, {17, 2}}) {
            auto broken = saved;
            broken[broken.size() - from_end] = value;
            NativeEconomyRuntime refused;
            refused._cell_count = 3;
            refused.market_store().market_count = 3;
            refused.market_store().good_count = 1;
            refused.market_store().cell_to_market = {0, 1, 2};
            refused.market_store().stock = {0, 0, 0};
            if (EconomyAuthorityTransfer::restore_trade_continuation(refused, broken) ||
                refused._country_trade_contact_stride != 0) {
                error = "invalid_trade_contact_accepted";
                return false;
            }
        }
    }

    // A save taken in the middle of a route search holds the search, not how
    // many searches this process ran before it or what they left behind.
    {
        NativeEconomyRuntime fresh, veteran, loaded;
        for (auto *side : {&fresh, &veteran, &loaded}) {
            side->_cell_count = 3;
            side->market_store().market_count = 3;
            side->market_store().good_count = 1;
            side->market_store().cell_to_market = {0, 1, 2};
            side->market_store().stock = {0, 0, 0};
        }
        size_t slots = 1;
        while (slots < static_cast<size_t>(fresh._trade_route_cache_entries.get())) slots <<= 1;
        const auto open_search = [&](NativeEconomyRuntime &side, uint32_t stamp, uint32_t old, int32_t junk) {
            auto &plan = side._trade_plan;
            plan.lanes_initialized = true;
            plan.market_search = true;
            plan.lanes.emplace(2, NativeEconomyRuntime::TradeLane{0, 2, 7});
            plan.phase = NativeEconomyRuntime::TradePlanStore::ROUTE;
            plan.route_search_active = true;
            plan.route_search_source = 0;
            plan.route_search_pending_targets = 1;
            plan.sources.resize(1);
            plan.sources[0].cell = 0;
            plan.sources[0].good = 0;
            plan.destinations = plan.sources;
            plan.destinations[0].cell = 2;
            plan.route_cache_keys.assign(slots, std::numeric_limits<uint64_t>::max());
            plan.route_cache_costs.assign(slots, -1);
            plan.route_cache_src_cells.assign(slots, -1);
            plan.route_cache_dst_cells.assign(slots, -1);
            plan.search_stamp = stamp;
            plan.distance = {0, 7, junk};
            plan.distance_stamp = {stamp, stamp, old};
            plan.distance_route_flags = {0, 1, static_cast<uint8_t>(junk)};
            plan.route_origin_cell = {0, 0, junk % 3};
            plan.target_signal = {junk, -1, 0};
            plan.target_stamp = {old, old, stamp};
            plan.dest_hit_stamp = {old};
            plan.heap = {{7, 1}};
        };
        open_search(fresh, 1, 0, 0);
        open_search(veteran, 174, 165, 40);
        const auto saved = EconomyAuthorityTransfer::capture_trade_continuation(veteran);
        if (saved != EconomyAuthorityTransfer::capture_trade_continuation(fresh)) {
            error = "trade_search_history_in_save";
            return false;
        }
        const auto &plan = loaded._trade_plan;
        if (!EconomyAuthorityTransfer::restore_trade_continuation(loaded, saved) ||
            EconomyAuthorityTransfer::capture_trade_continuation(loaded) != saved ||
            plan.distance[1] != 7 || plan.distance_stamp[1] != plan.search_stamp ||
            plan.distance_stamp[2] == plan.search_stamp || plan.distance_route_flags[1] != 1 ||
            plan.target_stamp[2] != plan.search_stamp || plan.target_signal[2] != 0 ||
            plan.dest_hit_stamp[0] == plan.search_stamp || plan.heap != veteran._trade_plan.heap) {
            error = "trade_search_cold_restore_lost";
            return false;
        }
        // TLN1 ends in key, origin, destination, cost. Corrupt each field and
        // require rejection without partially overwriting the installed state.
        for (const size_t back : {20u, 12u, 8u, 4u}) {
            auto bad = saved;
            bad[bad.size() - back] = back == 4 ? 0 : 3;
            if (EconomyAuthorityTransfer::restore_trade_continuation(loaded, bad) ||
                EconomyAuthorityTransfer::capture_trade_continuation(loaded) != saved) {
                error = "trade_lane_invalid_or_partial_restore";
                return false;
            }
        }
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
    if (p0_unsupplied.derived_q16 <= 0) {
        error = "p0_derived_pressure_should_build_toward_shadow_value";
        return false;
    }
    // P0b: once price is above both default and shadow value, zero real
    // demand/supply/shortage must stop shadow demand from compounding and
    // permit the lane to revert instead of rising forever.
    rt->market_store().price.write_scalar(0, 800000);
    rt->_market_signals.cost_anchor_price = {0};
    rt->_epoch_cost_anchor_price = {0};
    const auto p0_over_value = rt->price_pressure(0, 0, 0, 0, 0, 0, sat);
    if (p0_over_value.derived_q16 != 0 ||
        p0_over_value.inventory_target != 0 ||
        p0_over_value.idle_q16 >= 0 ||
        p0_over_value.total_q16 > 0) {
        error = "p0_shadow_only_overprice_kept_rising";
        return false;
    }
    // P0c: a missing shadow anchor must fall back to the default price as the
    // cap instead of reopening unbounded shadow-only inflation.
    rt->_epoch_derived_anchor_price = {0};
    rt->market_store().price.write_scalar(0, 4100);
    const auto p0_over_default = rt->price_pressure(0, 0, 0, 0, 0, 0, sat);
    if (p0_over_default.derived_q16 != 0 ||
        p0_over_default.idle_q16 >= 0 ||
        p0_over_default.total_q16 > 0) {
        error = "p0_shadow_only_without_anchor_kept_rising";
        return false;
    }
    rt->_epoch_derived_anchor_price = {700000};
    rt->market_store().price.write_scalar(0, 41557);
    rt->_market_signals.cost_anchor_price = {2822};
    rt->_epoch_cost_anchor_price = {2822};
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
    // With a 10-day target on demand=980 (target=9800), stock=20000 (>1.25x)
    // restores downward inventory overhang.
    rt->_epoch_offered_supply_ema = {5000};
    const auto p4_supplied = rt->price_pressure(0, 0, 0, 20000, 0, 0, sat);
    if (p4_supplied.inventory_q16 >= 0) {
        error = "p4_supplied_good_should_restore_real_inventory_overhang";
        return false;
    }
    // Control B: even with supply == 0, genuine glut (stock >> target of
    // demand+derived = 8748 * 10 = 87480) still produces downward pressure.
    rt->_epoch_offered_supply_ema = {0};
    const auto p4_glut = rt->price_pressure(0, 0, 0, 200000, 0, 0, sat);
    if (p4_glut.inventory_q16 >= 0 || p4_glut.total_q16 >= 0) {
        error = "p4_true_glut_should_still_clear_downward";
        return false;
    }

    // P5: at epoch_days == 1, 1.5 days of stock with demand >> supply must
    // stay tight using the full configured target days (10 * demand = 100000,
    // inventory_q16 > 0, total_q16 > 0) and must not double-count business_demand_ema.
    rt->_epoch_days = 1;
    rt->_good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE * 10};
    rt->_good_default_price = {45000};
    rt->market_store().price.write_scalar(0, 54300);
    rt->market_store().stock.write_scalar(0, 15000);
    rt->_epoch_business_demand_ema = {10000};
    rt->_epoch_offered_supply_ema = {1000};
    rt->_epoch_cost_anchor_price = {50600};
    rt->_epoch_derived_business_demand = {0};
    rt->_epoch_derived_anchor_price = {0};
    const auto p5_tight = rt->price_pressure(0, 0, 10000, 15000, 0, 0, sat);
    if (p5_tight.inventory_target != 100000 ||
        p5_tight.inventory_q16 <= 0 || p5_tight.total_q16 <= 0) {
        error = "p5_tight_stock_at_epoch_1_should_not_fall";
        return false;
    }

    // P6: shared-market (N:1) price_pressure aggregates member-cell signals
    // instead of reading only the anchor cell.
    auto rt_shared = std::make_unique<NativeEconomyRuntime>();
    rt_shared->_cell_count = 2;
    rt_shared->market_store().market_count = 1;
    rt_shared->market_store().good_count = 1;
    rt_shared->market_store().cell_to_market = {0, 0};
    rt_shared->_market_cell_offsets = {0, 2};
    rt_shared->_market_cells = {0, 1};
    rt_shared->market_store().price = {50000};
    rt_shared->market_store().stock = {10000};
    rt_shared->_good_storage_modes = {0};
    rt_shared->_good_default_price = {45000};
    rt_shared->_good_monetary_issue_values = {0};
    rt_shared->_good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE * 10};
    rt_shared->_good_excess_demand_weight_q16 = {8192};
    rt_shared->_good_inventory_weight_q16 = {32768};
    rt_shared->_good_shortage_weight_q16 = {65536};
    rt_shared->_good_cost_anchor_weight_q16 = {16384};
    rt_shared->_good_inactive_reversion_weight_q16 = {0};
    rt_shared->_good_demand_price_elasticity_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt_shared->_good_price_adjust_q16 = {2048};
    rt_shared->_market_signals.clear(2);
    rt_shared->_market_signals.cell_offsets = {0, 1, 2};
    rt_shared->_market_signals.good_ids = {0, 0};
    rt_shared->_market_signals.business_demand_ema = {2000, 3000};
    rt_shared->_market_signals.offered_supply_ema = {0, 5000};
    rt_shared->_market_signals.realized_withdrawal_ema = {0, 0};
    rt_shared->_market_signals.cost_anchor_price = {0, 60000};
    rt_shared->_epoch_business_demand_ema = {2000, 3000};
    rt_shared->_epoch_offered_supply_ema = {0, 5000};
    rt_shared->_epoch_cost_anchor_price = {0, 60000};
    const auto p6_shared = rt_shared->price_pressure(0, 0, 5000, 10000, 0, 0, sat);
    if (p6_shared.supply != 5000 || p6_shared.business_demand != 5000 ||
        p6_shared.cost_q16 <= 0) {
        error = "p6_shared_market_price_pressure_missed_member_cell_signals";
        return false;
    }

    // P7: segmented inventory curve, balanced weights, retained cost support,
    // below-cost fall damping, healthy-stock overprice convergence, and
    // cadence independence (_epoch_days = 1 vs 5).
    rt->_good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE * 60};
    rt->_good_excess_demand_weight_q16 = {29491};
    rt->_good_inventory_weight_q16 = {16384};
    rt->_good_shortage_weight_q16 = {45875};
    rt->_good_cost_anchor_weight_q16 = {22938};
    rt->_good_demand_price_elasticity_q16 = {NativeEconomyRuntime::Q16_ONE};
    rt->_good_price_adjust_q16 = {2048};
    rt->_good_max_price_rise_q16 = {8192};
    rt->_good_max_price_fall_q16 = {4096};
    rt->_good_default_price = {10000};
    rt->_epoch_derived_business_demand = {0};
    rt->_epoch_derived_anchor_price = {0};
    rt->_epoch_business_demand_ema = {1000};
    rt->_epoch_offered_supply_ema = {1000};
    rt->_epoch_cost_anchor_price = {10000};
    rt->market_store().price.write_scalar(0, 10000);

    // P7a: healthy buffer deadband (30..75 days for 60-day target).
    rt->_epoch_days = 1;
    const auto p7_healthy_low = rt->price_pressure(0, 0, 1000, 30000, 0, 0, sat);
    const auto p7_healthy_mid = rt->price_pressure(0, 0, 1000, 60000, 0, 0, sat);
    const auto p7_healthy_high = rt->price_pressure(0, 0, 1000, 75000, 0, 0, sat);
    if (p7_healthy_low.inventory_q16 != 0 ||
        p7_healthy_mid.inventory_q16 != 0 ||
        p7_healthy_high.inventory_q16 != 0 ||
        p7_healthy_mid.total_q16 != 0) {
        error = "p7a_healthy_buffer_deadband_failed";
        return false;
    }

    // P7b: low-stock warning (15 days < 30 days) lifts price before stockout.
    const auto p7_low_stock = rt->price_pressure(0, 0, 1000, 15000, 0, 0, sat);
    if (p7_low_stock.inventory_q16 <= 0 || p7_low_stock.total_q16 <= 0) {
        error = "p7b_low_stock_warning_failed";
        return false;
    }

    // P7c: mild overstock (100 days = 1.67x target) during drawdown
    // (demand > supply) must not dump downward; flow excess dominates.
    rt->_epoch_offered_supply_ema = {500};
    const auto p7_drawdown = rt->price_pressure(0, 0, 1500, 150000, 0, 0, sat);
    if (p7_drawdown.inventory_q16 >= 0 ||
        p7_drawdown.inventory_q16 <= -(NativeEconomyRuntime::Q16_ONE / 2) ||
        p7_drawdown.total_q16 <= 0) {
        error = "p7c_drawdown_overstock_still_dumped";
        return false;
    }

    // P7d: deep glut (240+ days = 4.0x target) retains 40% upward cost anchor
    // support when price < cost, and below-cost markdowns are damped.
    rt->_epoch_offered_supply_ema = {2000};
    rt->market_store().price.write_scalar(0, 5000);
    const auto p7_deep_glut = rt->price_pressure(0, 0, 1000, 260000, 0, 0, sat);
    if (p7_deep_glut.inventory_q16 != -NativeEconomyRuntime::Q16_ONE ||
        !p7_deep_glut.glut_cost_damped ||
        p7_deep_glut.cost_q16 <= 0) {
        error = "p7d_deep_glut_cost_floor_lost";
        return false;
    }
    const int64_t p7_below_cost_next = rt->next_price_v6(
        0, 5000, p7_deep_glut, 1, sat, rate_clamped, rise_damped, &min_tick);
    const int64_t damped_drop = 5000 - p7_below_cost_next;
    NativeEconomyRuntime::PricePressure no_cost_anchor_pressure = p7_deep_glut;
    no_cost_anchor_pressure.cost_anchor_price = 0;
    const int64_t p7_undamped_next = rt->next_price_v6(
        0, 5000, no_cost_anchor_pressure, 1, sat, rate_clamped, rise_damped, &min_tick);
    if (damped_drop >= (5000 - p7_undamped_next)) {
        error = "p7d_below_cost_fall_not_damped";
        return false;
    }

    // P7e: overpriced good in healthy stock converges toward anchor without
    // crossing below it.
    rt->_epoch_offered_supply_ema = {1000};
    rt->market_store().price.write_scalar(0, 50000);
    const auto p7_overpriced = rt->price_pressure(0, 0, 1000, 60000, 0, 0, sat);
    const int64_t p7_overpriced_next = rt->next_price_v6(
        0, 50000, p7_overpriced, 1, sat, rate_clamped, rise_damped, &min_tick);
    if (p7_overpriced.inventory_q16 != 0 ||
        p7_overpriced.total_q16 >= 0 ||
        p7_overpriced_next >= 50000 ||
        p7_overpriced_next < p7_overpriced.adjustment_anchor_price) {
        error = "p7e_healthy_stock_overprice_convergence_failed";
        return false;
    }

    // P7f: cadence independence (_epoch_days = 1 vs 5 produces identical
    // inventory target, inventory pressure, and total pressure).
    rt->market_store().price.write_scalar(0, 10000);
    rt->_epoch_days = 1;
    const auto p7_cadence_1 = rt->price_pressure(0, 0, 1000, 100000, 0, 0, sat);
    rt->_epoch_days = 5;
    const auto p7_cadence_5 = rt->price_pressure(0, 0, 1000, 100000, 0, 0, sat);
    if (p7_cadence_1.inventory_target != p7_cadence_5.inventory_target ||
        p7_cadence_1.inventory_q16 != p7_cadence_5.inventory_q16 ||
        p7_cadence_1.total_q16 != p7_cadence_5.total_q16) {
        error = "p7f_pricing_depends_on_epoch_days";
        return false;
    }

    // P8a: Open-market pricing reflects cross-market export_ema in effective
    // demand and pricing inventory target, and import_ema in effective supply
    // while keeping cost_q16 confidence grounded in local_supply only.
    rt->_epoch_days = 1;
    rt->_market_signals.offered_supply_ema = {10000};
    rt->_market_signals.business_demand_ema = {0};
    rt->_market_signals.cost_anchor_price = {200};
    rt->_epoch_offered_supply_ema.clear();
    rt->_epoch_business_demand_ema.clear();
    rt->_epoch_cost_anchor_price.clear();
    rt->market_store().price = {100};
    rt->_trade_flows.clear();
    const auto p8_closed_export = rt->price_pressure(0, 0, 0, 10000, 0, 0, sat);
    const int32_t flow0 = rt->trade_flow_index(0, 0, true);
    if (flow0 < 0) {
        error = "p8a_trade_flow_alloc_failed";
        return false;
    }
    rt->_trade_flows.export_ema = {10000};
    const auto p8_open_export = rt->price_pressure(0, 0, 0, 10000, 0, 0, sat);
    if (p8_open_export.excess_q16 <= p8_closed_export.excess_q16 ||
        p8_open_export.inventory_target <= p8_closed_export.inventory_target) {
        error = "p8a_export_ema_not_reflected_in_pricing";
        return false;
    }
    // Import-reliant market: tiny high-cost local supply (1000) vs large import
    // (9000) must reduce upward cost-anchor confidence relative to full local
    // supply (10000), allowing cheaper imports to clear.
    rt->_trade_flows.export_ema = {0};
    rt->_trade_flows.import_ema = {0};
    rt->_market_signals.offered_supply_ema = {10000};
    const auto p8_local_cost = rt->price_pressure(0, 0, 10000, 10000, 0, 0, sat);
    rt->_market_signals.offered_supply_ema = {1000};
    rt->_trade_flows.import_ema = {9000};
    const auto p8_import_cost = rt->price_pressure(0, 0, 10000, 10000, 0, 0, sat);
    if (p8_import_cost.cost_q16 >= p8_local_cost.cost_q16) {
        error = "p8a_import_inflated_local_cost_anchor_confidence";
        return false;
    }

    // P8b: Cross-market Top-K lane demand & net export price propagation
    // (both domestic cross-market and international) with shared deficit
    // consumption to prevent multi-market overbuilding.
    {
        auto rt2 = std::make_unique<NativeEconomyRuntime>();
        rt2->_cell_count = 5;
        rt2->_good_ids = {"ore"};
        rt2->_good_default_price = {100};
        rt2->_good_reference_max_price = {1000};
        rt2->_good_storage_modes = {0};
        rt2->_good_trade_enabled = {1};
        rt2->_good_transit_loss_factor_q16 = {NativeEconomyRuntime::Q16_ONE};
        rt2->_good_target_inventory_days_q16 = {NativeEconomyRuntime::Q16_ONE * 10};
        rt2->market_store().market_count = 5;
        rt2->market_store().good_count = 1;
        rt2->market_store().cell_to_market = {0, 1, 2, 3, 4};
        rt2->market_store().price = {100, 100, 100, 100, 300};
        rt2->market_store().stock.assign(5, 0);
        rt2->market_store().demand_ema.assign(5, 0);
        rt2->market_store().last_shortage_q16.assign(5, 0);
        rt2->_epoch_cell_country = {0, 0, 1, 1, 0};
        rt2->_epoch_country_count = 2;
        rt2->_trade_topology.ready = true;
        rt2->_trade_topology.component = {0, 0, 0, 0, 0};
        rt2->_trade_min_margin_q16 = 0;
        rt2->_trade_speed_cost_per_day = 100;
        rt2->_startup_demand_runtime_mode = 2;
        rt2->_trade_plan.lanes.clear();
        // 4 source markets (0,1 domestic; 2,3 foreign) -> dest market 4 with
        // strictly ordered route costs (100 < 200 < 300 < 400).
        for (int32_t src = 0; src < 4; ++src) {
            const uint64_t key = rt2->trade_route_cache_key(src, 4, 0);
            rt2->_trade_plan.lanes.emplace(
                key, NativeEconomyRuntime::TradeLane{
                    src, 4, (src + 1) * 100});
        }
        std::vector<std::tuple<int32_t, int32_t, int64_t>> deficits = {
            {4, 0, 10000}
        };
        rt2->prepare_remote_lane_demand_offers(deficits);
        const int32_t p0 = rt2->remote_export_net_price_for(0, 0);
        const int32_t p1 = rt2->remote_export_net_price_for(1, 0);
        const int32_t p2 = rt2->remote_export_net_price_for(2, 0);
        const int32_t p3 = rt2->remote_export_net_price_for(3, 0);
        // Top-K (K=3) keeps markets 0, 1, 2 (including cross-border market 2)
        // and excludes market 3; net prices strictly decrease with route cost.
        if (!(p0 > p1 && p1 > p2 && p2 > 0 && p3 == 0)) {
            error = "p8b_topk_net_export_price_order_failed";
            return false;
        }
        const int64_t d0_before = rt2->remote_startup_demand_for(0, 0);
        const int64_t d2_before = rt2->remote_startup_demand_for(2, 0);
        if (d0_before <= 0 || d2_before <= 0 || rt2->remote_startup_demand_for(3, 0) != 0) {
            error = "p8b_topk_remote_demand_failed";
            return false;
        }
        // Consuming full capacity in source 0 drains the shared pool for 1 & 2.
        rt2->consume_remote_startup_demand(0, 0, d0_before + 1000);
        if (rt2->remote_startup_demand_for(0, 0) != 0 ||
            rt2->remote_startup_demand_for(2, 0) != 0 ||
            rt2->remote_export_net_price_for(2, 0) != 0) {
            error = "p8b_shared_pool_consumption_failed";
            return false;
        }
    }

    // P8c: Per-market trade capacity shortfall boosts merchant post income pool
    // proportionally to active cross-market turnover on that market only, and
    // stays zero when capacity is unconstrained.
    rt->_epoch_cell_country = {0};
    rt->_epoch_country_count = 1;
    rt->_merchant_service_post_share_q16 = NativeEconomyRuntime::Q16_ONE;
    rt->_trade_market_capacity_demand = {1000, 1000};
    rt->_trade_market_capacity_shortfall = {0, 500};
    rt->_trade_flows.export_ema = {5000};
    rt->_trade_flows.import_ema = {0};
    const int64_t inc_unconstrained =
        rt->merchant_retail_owner_income_per_day(0, 1, 1, sat);
    rt->_trade_market_capacity_shortfall = {500, 0};
    const int64_t inc_constrained =
        rt->merchant_retail_owner_income_per_day(0, 1, 1, sat);
    if (rt->market_trade_capacity_shortfall_ratio_q16(0) != NativeEconomyRuntime::Q16_ONE / 2 ||
        rt->market_trade_capacity_shortfall_ratio_q16(1) != 0 ||
        inc_constrained <= inc_unconstrained) {
        error = "p8c_trade_capacity_shortfall_merchant_post_failed";
        return false;
    }
    return true;
}

} // namespace pk
