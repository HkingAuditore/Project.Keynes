#include "economy_cost_probe.h"
#include <cstdio>
#include "economy_runtime.h"
#include "economy_runtime_publish_internal.h"
#include "economy_csv_recorder.h"
#include "economy_host_port.h"
#include "parallel_dispatcher.h"
#include "runtime_switch_registry.h"
#include <algorithm>
#include <limits>
#include <numeric>
#include <vector>

namespace pk {

using economy_publish_detail::Clock;
using economy_publish_detail::elapsed_ms;

void NativeEconomyRuntime::release_abandoned_market_stock(int32_t cell) {
    if (cell < 0 || cell >= _cell_count.get()) return;
    const auto &mapping = market_store().cell_to_market;
    if (cell >= static_cast<int32_t>(mapping.size())) return;
    const int32_t market = mapping[cell];
    if (market < 0 || market >= market_store().market_count.get()) return;
    // cell_to_market is the authority. The market-member CSR is a cache and
    // must not be trusted to decide that a still-living market is empty.
    const int32_t mapped = std::min(
        _cell_count.get(), static_cast<int32_t>(mapping.size()));
    for (int32_t member = 0; member < mapped; ++member) {
        if (mapping[member] != market) continue;
        bool living = false;
        population_store().for_each_in_cell(member, [&](int32_t slot) {
            if (population_store().population[slot] > 0) living = true;
        });
        if (living) return;
    }
    int64_t sunk = 0;
    int32_t lanes = 0;
    const int32_t goods = market_store().good_count.get();
    for (int32_t good = 0; good < goods; ++good) {
        const int64_t index = market_store().index(market, good);
        if (index < 0 ||
            static_cast<size_t>(index) >= market_store().stock.size()) continue;
        const int64_t quantity = market_store().stock[static_cast<size_t>(index)];
        if (quantity <= 0) continue;
        audit_touch_market_lane(static_cast<size_t>(index));
        market_store().stock.write_scalar(
            static_cast<size_t>(index), 0, market_mutation_sink());
        sunk = saturating_add(sunk, quantity, _saturation_count);
        ++lanes;
    }
    if (sunk <= 0) return;
    // Same conservation mouth as COMMAND_REMOVE_STOCK. Country goods transfer
    // is asynchronous on the worker, so a synchronous escheat would either
    // no-op or pause the day again.
    _explicit_stock_delta = saturating_sub(
        _explicit_stock_delta, sunk, _saturation_count);
    std::fprintf(stderr,
        "[economy] abandoned_market_stock_sunk cell=%d market=%d lanes=%d quantity=%lld\n",
        cell, market, lanes, static_cast<long long>(sunk));
}

void NativeEconomyRuntime::reset_publish_state() {
    _publish_phase = PublishPhase::PREPARE;
    _publish_cursor = 0;
    _publish_commit_initialized = false;
    _publish_order_cursor = 0;
    _publish_line_cursor = 0;
    _publish_valuation_sat = 0;
    _publish_trade_alpha = 0;
    _publish_have_populated = false;
    _trade_plan_init.clear();
    _publish_phase_ms.fill(0.0);
    _publish_phase_work.fill(0);
    _publish_slice_phase_ms.fill(0.0);
    _publish_slice_phase_work.fill(0);
    _publish_commit_cells_ms = 0.0;
    _publish_commit_prepare_ms = 0.0;
    _publish_commit_finalize_ms = 0.0;
    _publish_commit_cells_slice_ms = 0.0;
    _publish_commit_prepare_slice_ms = 0.0;
    _publish_commit_finalize_slice_ms = 0.0;
}

bool NativeEconomyRuntime::publish_epoch_slice(
        int64_t &work_done, std::string &error) {
    const auto started = Clock::now();
    const PublishPhase executed_phase = _publish_phase;
    EconomyCostProbe probe(publish_phase_name(executed_phase), _current_day.get());
    const int64_t work_before = work_done;
    mark_live_substage(publish_phase_name(executed_phase));
    const size_t budget = static_cast<size_t>(PUBLISH_ENTRIES_PER_SLICE);
    const size_t audit_budget = static_cast<size_t>(
        PUBLISH_AUDIT_ENTRIES_PER_SLICE);

    if (_publish_phase == PublishPhase::PREPARE) {
        if (_publish_cursor == 0) {
            std::sort(_structural_touched_cells.begin(), _structural_touched_cells.end());
            _structural_touched_cells.erase(
                std::unique(_structural_touched_cells.begin(),
                            _structural_touched_cells.end()),
                _structural_touched_cells.end());
        }
        const size_t start = _publish_cursor;
        const size_t end = std::min(
            _structural_touched_cells.size(), start + budget);
        for (; _publish_cursor < end; ++_publish_cursor) {
            const int32_t cell = _structural_touched_cells[_publish_cursor];
            if (cell < 0 || cell >= _cell_count.get()) continue;
            const CellSummary summary = build_cell_summary(cell);
            stage_cell_summary(cell, summary);
            if (summary.population != 0) continue;
            release_abandoned_market_stock(cell);
        }
        work_done += static_cast<int64_t>(end - start);
#include "economy_runtime_publish_section_closing_balance_checks.inc"
    } else if (_publish_phase == PublishPhase::AUDIT_POPULATION) {
        const size_t start = _publish_cursor;
        const size_t end = std::min(population_store().active.size(), start + audit_budget);
        for (; _publish_cursor < end; ++_publish_cursor) {
            if (population_store().active[_publish_cursor] == 0) continue;
            _closing_totals.population += population_store().population[_publish_cursor];
            _closing_totals.cohort_funds += population_store().funds[_publish_cursor];
            if (is_merchant_slot(static_cast<int32_t>(_publish_cursor))) {
                _closing_totals.merchant_cash = saturating_add(
                    _closing_totals.merchant_cash,
                    std::max<int64_t>(0, population_store().funds[_publish_cursor]),
                    _publish_valuation_sat);
            }
        }
        _closing_audit_population_full_scan_entries +=
            static_cast<int64_t>(end - start);
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= population_store().active.size()) {
            _closing_totals.country_cash =
                _country_runtime == nullptr ? 0 : country_reads().audit_total_cash();
            int64_t expedition_population = 0;
            for (int32_t expedition = 0; expedition < static_cast<int32_t>(
                    family_expeditions_store().active.size()); ++expedition) {
                if (family_expeditions_store().active[expedition] == 0) continue;
                expedition_population += family_expedition_payload_people(
                    expedition);
            }
            _closing_totals.transit_population = expedition_population;
            _closing_totals.population += expedition_population;
            // BEGIN army personnel lane (contract §1.2): embarked people are
            // Economy population too, they are simply not on a cell.
            const int64_t army_lane_population = _army_personnel.total_population();
            _closing_totals.army_lane_population = army_lane_population;
            _closing_totals.transit_population += army_lane_population;
            _closing_totals.population += army_lane_population;
            // END army personnel lane
            _publish_cursor = 0;
            _publish_phase = PublishPhase::AUDIT_MARKET;
        }
    } else if (_publish_phase == PublishPhase::AUDIT_MARKET) {
        const size_t total = static_cast<size_t>(market_store().market_count.get()) *
                             static_cast<size_t>(market_store().good_count.get());
        const size_t start = _publish_cursor;
        const size_t end = std::min(total, start + audit_budget);
        const int32_t entry_count = static_cast<int32_t>(end - start);
        _closing_audit_market_full_scan_entries += entry_count;
        const int32_t audit_tasks = _worker_enabled &&
                entry_count >= 32768 &&
                parallel_has_real_worker_threads()
            ? std::min<int32_t>(_worker_task_cap, _worker_tasks_hint > 0
                ? _worker_tasks_hint
                : std::max<int32_t>(2, (entry_count + 32767) / 32768))
            : 1;
        _audit_worker_tasks_max = std::max(
            _audit_worker_tasks_max, audit_tasks);
        ++_audit_worker_dispatches;
        if (audit_tasks > 1) {
            _audit_task_totals_scratch.assign(
                static_cast<size_t>(audit_tasks), {});
            _audit_task_saturation_scratch.assign(
                static_cast<size_t>(audit_tasks), 0);
            _audit_task_ms_scratch.assign(
                static_cast<size_t>(audit_tasks), 0.0);
            auto audit_task_range = [&](int32_t task_begin, int32_t task_end) {
                for (int32_t task = task_begin; task < task_end; ++task) {
                    const auto task_started = Clock::now();
                    AuditTotals &local = _audit_task_totals_scratch[task];
                    int64_t &local_sat =
                        _audit_task_saturation_scratch[task];
                    const int32_t relative_begin =
                        entry_count * task / audit_tasks;
                    const int32_t relative_end =
                        entry_count * (task + 1) / audit_tasks;
                    for (int32_t relative = relative_begin;
                         relative < relative_end; ++relative) {
                        const size_t index =
                            start + static_cast<size_t>(relative);
                        const int64_t stock = market_store().stock[index];
                        local.goods_stock += stock;
                        if (stock <= 0) continue; // 总量仍完整审计；零估值无需价格/除法。
                        const int32_t good = static_cast<int32_t>(
                            index % static_cast<size_t>(market_store().good_count.get()));
                        const int64_t retail_value = mul_div_sat(
                            std::max<int64_t>(0, market_store().stock[index]),
                            std::max<int64_t>(0, market_store().price[index]),
                            GOODS_SCALE, local_sat);
                        local.merchant_inventory_retail_value = saturating_add(
                            local.merchant_inventory_retail_value,
                            retail_value, local_sat);
                        local.merchant_inventory_liquidation_value =
                            saturating_add(
                                local.merchant_inventory_liquidation_value,
                                mul_div_sat(retail_value,
                                    std::clamp<int64_t>(
                                        _good_merchant_buy_factor_q16[good],
                                        0, Q16_ONE),
                                    Q16_ONE, local_sat),
                                local_sat);
                    }
                    _audit_task_ms_scratch[task] =
                        elapsed_ms(task_started);
                }
            };
            parallel_for_range("pk_economy_audit_market", audit_tasks,
                               audit_tasks, 1, audit_task_range);
            for (int32_t task = 0; task < audit_tasks; ++task) {
                const AuditTotals &local =
                    _audit_task_totals_scratch[task];
                _closing_totals.goods_stock += local.goods_stock;
                _closing_totals.merchant_inventory_retail_value =
                    saturating_add(
                        _closing_totals.merchant_inventory_retail_value,
                        local.merchant_inventory_retail_value,
                        _publish_valuation_sat);
                _closing_totals.merchant_inventory_liquidation_value =
                    saturating_add(
                        _closing_totals.merchant_inventory_liquidation_value,
                        local.merchant_inventory_liquidation_value,
                        _publish_valuation_sat);
                _publish_valuation_sat +=
                    _audit_task_saturation_scratch[task];
            }
            _audit_worker_cpu_ms += std::accumulate(
                _audit_task_ms_scratch.begin(),
                _audit_task_ms_scratch.end(), 0.0);
        } else {
            for (size_t index = start; index < end; ++index) {
                const int64_t stock = market_store().stock[index];
                _closing_totals.goods_stock += stock;
                if (stock <= 0) continue;
                const int32_t good = static_cast<int32_t>(
                    index % static_cast<size_t>(market_store().good_count.get()));
                const int64_t retail_value = mul_div_sat(
                    std::max<int64_t>(0, market_store().stock[index]),
                    std::max<int64_t>(0, market_store().price[index]),
                    GOODS_SCALE, _publish_valuation_sat);
                _closing_totals.merchant_inventory_retail_value =
                    saturating_add(
                        _closing_totals.merchant_inventory_retail_value,
                        retail_value, _publish_valuation_sat);
                _closing_totals.merchant_inventory_liquidation_value =
                    saturating_add(
                        _closing_totals.merchant_inventory_liquidation_value,
                        mul_div_sat(retail_value, std::clamp<int64_t>(
                            _good_merchant_buy_factor_q16[good], 0, Q16_ONE),
                            Q16_ONE, _publish_valuation_sat),
                        _publish_valuation_sat);
            }
        }
        _publish_cursor = end;
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= total) {
            _publish_order_cursor = 0;
            _publish_line_cursor = trade_orders_store().line_offsets.empty()
                ? 0 : trade_orders_store().line_offsets[0];
            _publish_phase = PublishPhase::AUDIT_TRANSIT;
        }
    } else if (_publish_phase == PublishPhase::AUDIT_TRANSIT) {
        size_t processed = 0;
        while (_publish_order_cursor < trade_orders_store().size() &&
               processed < audit_budget) {
            const int32_t order = _publish_order_cursor;
            if (_publish_line_cursor >= trade_orders_store().line_offsets[order + 1]) {
                ++_publish_order_cursor;
                if (_publish_order_cursor < trade_orders_store().size())
                    _publish_line_cursor = trade_orders_store().line_offsets[_publish_order_cursor];
                continue;
            }
            const int32_t line = _publish_line_cursor++;
            if (trade_orders_store().cargo_delivered[order] == 0) {
                _closing_totals.transit_goods = saturating_add(
                    _closing_totals.transit_goods,
                    trade_orders_store().line_quantities[line], _publish_valuation_sat);
            }
            ++processed;
        }
        work_done += static_cast<int64_t>(processed);
        if (_publish_order_cursor >= trade_orders_store().size()) {
            _closing_totals.goods_stock += _closing_totals.transit_goods;
            _publish_cursor = 0;
            _publish_phase = PublishPhase::AUDIT_ESCROW;
        }
    } else if (_publish_phase == PublishPhase::AUDIT_ESCROW) {
        const size_t start = _publish_cursor;
        const size_t end = std::min(
            trade_orders_store().cash_escrow.size(), start + audit_budget);
        for (; _publish_cursor < end; ++_publish_cursor) {
            _closing_totals.escrow_cash = saturating_add(
                _closing_totals.escrow_cash,
                trade_orders_store().cash_escrow[_publish_cursor], _publish_valuation_sat);
        }
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= trade_orders_store().cash_escrow.size()) {
            int64_t expedition_population = 0;
            int64_t expedition_funds = 0;
            sum_family_expedition_holdings(expedition_population,
                                           expedition_funds,
                                           _closing_totals.expedition_goods,
                                           _publish_valuation_sat);
            _closing_totals.expedition_funds = expedition_funds;
            _closing_totals.goods_stock = saturating_add(
                _closing_totals.goods_stock, _closing_totals.expedition_goods,
                _publish_valuation_sat);
            _closing_totals.escrow_cash = saturating_add(
                _closing_totals.escrow_cash, expedition_funds,
                _publish_valuation_sat);
            _closing_totals.escrow_cash = saturating_add(
                _closing_totals.escrow_cash, fiscal_escrow_total(),
                _publish_valuation_sat);
            // BEGIN army personnel lane (contract §1.2): lane cash left the
            // cohort table with its people; it is still Economy money.
            const int64_t army_lane_funds = _army_personnel.total_funds();
            _closing_totals.army_lane_funds = army_lane_funds;
            _closing_totals.escrow_cash = saturating_add(
                _closing_totals.escrow_cash, army_lane_funds,
                _publish_valuation_sat);
            // END army personnel lane
            _publish_cursor = 0;
            _publish_phase = PublishPhase::AUDIT_COUNTRY;
        }
    } else if (_publish_phase == PublishPhase::AUDIT_COUNTRY) {
        const size_t start = _publish_cursor;
        const size_t end = std::min(
            static_cast<size_t>(market_store().good_count.get()), start + audit_budget);
        if (_country_runtime != nullptr) {
            for (; _publish_cursor < end; ++_publish_cursor) {
                const int64_t country_good =
                    country_reads().total_good(
                        static_cast<int32_t>(_publish_cursor));
                _closing_totals.country_goods += country_good;
                _closing_totals.goods_stock += country_good;
            }
        } else {
            _publish_cursor = end;
        }
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= static_cast<size_t>(market_store().good_count.get()))
            _publish_phase = PublishPhase::VERIFY;
    } else if (_publish_phase == PublishPhase::VERIFY) {
        // Every closing total has now been recomputed for this epoch, so the
        // three conservation errors describe real balances from here on.
        _closing_totals_valid = true;
        // Country research catch-up / plan preview can move treasury goods and
        // research_consumed_total after incremental (or prior-slice full)
        // closing totals were frozen. Resync both from one snapshot here.
        resync_closing_country_goods_audit();
        const int64_t population_expected = _opening_totals.population +
            _births - _deaths + _external_population_delta;
        const int64_t money_open = _opening_totals.cohort_funds +
            _opening_totals.country_cash + _opening_totals.escrow_cash;
        const int64_t money_close = _closing_totals.cohort_funds +
            _closing_totals.country_cash + _closing_totals.escrow_cash;
        const int64_t money_expected = money_open + _explicit_money_mint -
            _explicit_money_burn;
        const int64_t goods_expected = _opening_totals.goods_stock +
            _explicit_stock_delta + _production_output_stock +
            _production_output_discarded + _production_output_retained -
            _consumed_goods -
            _owner_output_consumed - _construction_goods_consumed -
            _production_inputs_consumed - _maintenance_goods_consumed -
            _production_output_discarded -
            _cycle_flow_discarded - _bullion_stock_consumed -
            _country_research_goods_consumed;
        const bool incremental_conservation_mismatch =
            _closing_audit_incremental_this_epoch &&
            (_closing_totals.population != population_expected ||
             money_close != money_expected ||
             _closing_totals.goods_stock != goods_expected);
        if (incremental_conservation_mismatch) {
            // Incremental audit is an optimization. A nonzero ledger delta is
            // not actionable until a full snapshot confirms it; otherwise a
            // missed lane touch can pause an otherwise balanced economy.
            const AuditTotals incremental = _closing_totals;
            _closing_totals = audit_totals();
            ++_closing_audit_full_verifications;
            ++_closing_audit_mismatches;
            diagnose_incremental_audit_mismatch(_closing_totals);
            _closing_audit_runtime_disabled = true;
            _closing_audit_force_full = true;
            _closing_audit_incremental_this_epoch = false;
            _closing_totals_valid = true;
            const int64_t full_money = _closing_totals.cohort_funds +
                _closing_totals.country_cash + _closing_totals.escrow_cash;
            const int64_t full_goods_expected = _opening_totals.goods_stock +
                _explicit_stock_delta + _production_output_stock +
                _production_output_discarded + _production_output_retained -
                _consumed_goods - _owner_output_consumed -
                _construction_goods_consumed - _production_inputs_consumed -
                _maintenance_goods_consumed - _production_output_discarded -
                _cycle_flow_discarded - _bullion_stock_consumed -
                _country_research_goods_consumed;
            const bool full_audit_matches_incremental =
                incremental.population == _closing_totals.population &&
                incremental.cohort_funds == _closing_totals.cohort_funds &&
                incremental.goods_stock == _closing_totals.goods_stock;
            if (full_audit_matches_incremental) {
                _closing_audit_mismatch_ledger = "none";
                _closing_audit_mismatch_lane = -1;
            }
            if (_closing_totals.population != population_expected)
                error = "population_conservation_failed";
            else if (full_money != money_expected)
                error = "money_conservation_failed";
            else if (_closing_totals.goods_stock != full_goods_expected)
                error = "goods_conservation_failed";
            if (!full_audit_matches_incremental && error.empty())
                error = "incremental_audit_mismatch";
        }
        if (!_closing_audit_incremental_this_epoch &&
            !_closing_audit_lane_full &&
            !incremental_conservation_mismatch &&
            _closing_audit_mode != 0) {
            const int64_t incremental_money =
                _incremental_closing_totals.cohort_funds +
                _incremental_closing_totals.country_cash +
                _incremental_closing_totals.escrow_cash;
            const int64_t full_money = _closing_totals.cohort_funds +
                _closing_totals.country_cash +
                _closing_totals.escrow_cash;
            const bool mismatch =
                _incremental_closing_totals.population !=
                    _closing_totals.population ||
                incremental_money != full_money ||
                _incremental_closing_totals.goods_stock !=
                    _closing_totals.goods_stock;
            if (mismatch) {
                ++_closing_audit_mismatches;
                diagnose_incremental_audit_mismatch(_closing_totals);
                const auto &a = _incremental_closing_totals;
                const auto &b = _closing_totals;
                std::fprintf(stderr, "[audit-crosscheck] day=%lld lane=%lld population=%lld cash=%lld country=%lld escrow=%lld goods=%lld treasury_goods=%lld transit=%lld expedition=%lld\n",
                    (long long)_current_day.get(), (long long)_closing_audit_mismatch_lane,
                    (long long)(a.population - b.population), (long long)(a.cohort_funds - b.cohort_funds),
                    (long long)(a.country_cash - b.country_cash), (long long)(a.escrow_cash - b.escrow_cash),
                    (long long)(a.goods_stock - b.goods_stock), (long long)(a.country_goods - b.country_goods),
                    (long long)(a.transit_goods - b.transit_goods), (long long)(a.expedition_goods - b.expedition_goods));
                _closing_audit_runtime_disabled = true;
                _closing_audit_force_full = true;
                error = "incremental_audit_mismatch";
            }
        }
        if (_closing_totals.goods_stock != goods_expected) {
            std::fprintf(stderr, "[goods-ledger] day=%lld opening=%lld expected=%lld actual=%lld delta=%lld country=%lld/%lld transit=%lld/%lld explicit=%lld research=%lld consumed=%lld construction=%lld\n",
                (long long)_current_day.get(), (long long)_opening_totals.goods_stock,
                (long long)goods_expected, (long long)_closing_totals.goods_stock,
                (long long)(_closing_totals.goods_stock - goods_expected),
                (long long)_opening_totals.country_goods, (long long)_closing_totals.country_goods,
                (long long)_opening_totals.expedition_goods, (long long)_closing_totals.expedition_goods,
                (long long)_explicit_stock_delta, (long long)_country_research_goods_consumed,
                (long long)_consumed_goods, (long long)_construction_goods_consumed);
        }
        if (!error.empty()) return false;
        if (_closing_totals.population != population_expected)
            error = "population_conservation_failed";
        else if (money_close != money_expected) {
            error = "money_conservation_failed";
            const AuditTotals fresh = audit_totals();
            std::fprintf(stderr,
                "[diag-money-verify] day=%lld expected=%lld close=%lld fresh=%lld "
                "cohort close/fresh=%lld/%lld country close/fresh=%lld/%lld "
                "escrow close/fresh=%lld/%lld fiscal_escrow_now=%lld\n",
                static_cast<long long>(_current_day.get()),
                static_cast<long long>(money_expected), static_cast<long long>(money_close),
                static_cast<long long>(fresh.cohort_funds + fresh.country_cash + fresh.escrow_cash),
                static_cast<long long>(_closing_totals.cohort_funds), static_cast<long long>(fresh.cohort_funds),
                static_cast<long long>(_closing_totals.country_cash), static_cast<long long>(fresh.country_cash),
                static_cast<long long>(_closing_totals.escrow_cash), static_cast<long long>(fresh.escrow_cash),
                static_cast<long long>(fiscal_escrow_total()));
        }
        else if (_closing_totals.goods_stock != goods_expected)
            error = "goods_conservation_failed";
        if (!error.empty()) return false;
        _closing_audit_force_full = false;
        _verified_epoch_audit.day = _sample_day;
        _verified_epoch_audit.population_actual = _closing_totals.population;
        _verified_epoch_audit.population_expected = population_expected;
        _verified_epoch_audit.money_actual = money_close;
        _verified_epoch_audit.money_expected = money_expected;
        _verified_epoch_audit.goods_actual = _closing_totals.goods_stock;
        _verified_epoch_audit.goods_expected = goods_expected;
        _verified_epoch_audit.stock_delta = _explicit_stock_delta;
        _verified_epoch_audit.population_delta = _external_population_delta;
        _verified_epoch_audit.money_mint = _explicit_money_mint;
        _verified_epoch_audit.money_burn = _explicit_money_burn;
        _verified_epoch_audit.full_verification = !_closing_audit_incremental_this_epoch;
        _last_closing_audit_was_incremental =
            _closing_audit_incremental_this_epoch;
        _settlement_watermark = _sample_day;
        _settlement_newest_day = _sample_day;
        _publish_have_populated = false;
        _publish_cursor = 0;
        _publish_phase = PublishPhase::WATERMARK;
        ++work_done;
    } else if (_publish_phase == PublishPhase::WATERMARK) {
        const size_t start = _publish_cursor;
        const size_t end = std::min(static_cast<size_t>(_cell_count.get()), start + budget);
        for (; _publish_cursor < end; ++_publish_cursor) {
            if (_staging_cells[_publish_cursor].population <= 0) continue;
            const int64_t settlement_day =
                cell_in_market_workset(static_cast<int32_t>(_publish_cursor),
                                       _sample_day)
                ? _sample_day : _cell_last_settlement_day[_publish_cursor];
            if (!_publish_have_populated) {
                _settlement_watermark = settlement_day;
                _settlement_newest_day = settlement_day;
                _publish_have_populated = true;
            } else {
                _settlement_watermark = std::min(_settlement_watermark, settlement_day);
                _settlement_newest_day = std::max(_settlement_newest_day, settlement_day);
            }
        }
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= static_cast<size_t>(_cell_count.get())) {
            _settlement_max_age_days = _publish_have_populated
                ? std::max<int64_t>(0, _sample_day - _settlement_watermark) : 0;
            _publish_cursor = 0;
            _publish_valuation_sat = 0;
            _publish_trade_alpha = std::min<int64_t>(Q16_ONE, saturating_mul(
                _trade_flow_ema_alpha_q16.get(), std::max(1, _epoch_days.get()),
                _publish_valuation_sat));
            _publish_phase = PublishPhase::TRADE_FLOW;
        }
    } else if (_publish_phase == PublishPhase::TRADE_FLOW) {
        const size_t start = _publish_cursor;
        const size_t end = std::min(_trade_flows.cells.size(), start + budget);
        for (; _publish_cursor < end; ++_publish_cursor) {
            const int32_t flow_cell = _trade_flows.cells[_publish_cursor];
            const int32_t flow_days = cell_elapsed_days(flow_cell);
            const int64_t flow_alpha = std::min<int64_t>(Q16_ONE, saturating_mul(
                _trade_flow_ema_alpha_q16.get(), flow_days,
                _publish_valuation_sat));
            accumulate_trade_food_flow(
                flow_cell,
                _trade_flows.goods[_publish_cursor],
                _trade_flows.period_import[_publish_cursor],
                _trade_flows.period_export[_publish_cursor],
                _publish_valuation_sat);
            const int64_t observed_import = _trade_flows.period_import[_publish_cursor] /
                flow_days;
            const int64_t observed_export = _trade_flows.period_export[_publish_cursor] /
                flow_days;
            _trade_flows.import_ema.write_scalar(_publish_cursor, saturating_add(
                _trade_flows.import_ema[_publish_cursor], mul_div_sat(
                    observed_import - _trade_flows.import_ema[_publish_cursor],
                    flow_alpha, Q16_ONE, _publish_valuation_sat),
                _publish_valuation_sat), market_mutation_sink());
            _trade_flows.export_ema.write_scalar(_publish_cursor, saturating_add(
                _trade_flows.export_ema[_publish_cursor], mul_div_sat(
                    observed_export - _trade_flows.export_ema[_publish_cursor],
                    flow_alpha, Q16_ONE, _publish_valuation_sat),
                _publish_valuation_sat), market_mutation_sink());
            _trade_flows.period_import.write_scalar(_publish_cursor, 0, market_mutation_sink());
            _trade_flows.period_export.write_scalar(_publish_cursor, 0, market_mutation_sink());
        }
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= _trade_flows.cells.size()) {
            _saturation_count = saturating_add(
                _saturation_count, _publish_valuation_sat, _saturation_count);
            _trade_signal_max_age_days = 0;
            _trade_response_deadline_misses = 0;
            _trade_unresolved_no_attempt = 0;
            _trade_unresolved_no_spread = 0;
            _trade_unresolved_margin = 0;
            _trade_unresolved_route = 0;
            _trade_unresolved_stock = 0;
            _trade_unresolved_capacity = 0;
            _trade_unresolved_cash = 0;
            _trade_unresolved_order_cap = 0;
            _publish_cursor = 0;
            _publish_phase = PublishPhase::TRADE_DIAGNOSTICS;
        }
    } else if (_publish_phase == PublishPhase::TRADE_DIAGNOSTICS) {
        const size_t count = std::min({
            _trade_signal_clock_keys.size(),
            _trade_signal_first_seen_day.size(),
            _trade_signal_first_dispatch_day.size(),
            _trade_signal_deadline_reported.size(),
        });
        const size_t start = _publish_cursor;
        const size_t end = std::min(count, start + audit_budget);
        for (; _publish_cursor < end; ++_publish_cursor) {
            const int64_t first_seen = _trade_signal_first_seen_day[_publish_cursor];
            if (first_seen < 0) continue;
            int64_t diag_sat = 0;
            if (!trade_signal_clock_entry_active(_publish_cursor, diag_sat)) {
                clear_trade_signal_clock_at(_publish_cursor, false);
                continue;
            }
            const int64_t age = std::max<int64_t>(0, _sample_day - first_seen);
            _trade_signal_max_age_days = std::max(_trade_signal_max_age_days, age);
            if (_trade_signal_first_dispatch_day[_publish_cursor] >= 0 ||
                age <= _trade_response_days.get()) continue;
            ++_trade_response_deadline_misses;
            switch (_trade_signal_last_rejection_reason[_publish_cursor]) {
                case TRADE_SIGNAL_DIAG_NO_SPREAD: ++_trade_unresolved_no_spread; break;
                case TRADE_SIGNAL_DIAG_MARGIN: ++_trade_unresolved_margin; break;
                case TRADE_SIGNAL_DIAG_ROUTE: ++_trade_unresolved_route; break;
                case TRADE_SIGNAL_DIAG_STOCK: ++_trade_unresolved_stock; break;
                case TRADE_SIGNAL_DIAG_CAPACITY: ++_trade_unresolved_capacity; break;
                case TRADE_SIGNAL_DIAG_CASH: ++_trade_unresolved_cash; break;
                case TRADE_SIGNAL_DIAG_ORDER_CAP: ++_trade_unresolved_order_cap; break;
                default: ++_trade_unresolved_no_attempt; break;
            }
            if (_trade_signal_deadline_reported[_publish_cursor] == 0) {
                _trade_signal_deadline_reported[_publish_cursor] = 1;
                ++_trade_response_deadline_misses_cumulative;
            }
        }
        work_done += static_cast<int64_t>(end - start);
        if (_publish_cursor >= count) {
            _trade_plan_init.clear();
            _publish_phase = PublishPhase::TRADE_INIT;
        }
    } else if (_publish_phase == PublishPhase::TRADE_INIT) {
        const TradePlanInitPhase init_executed =
            _trade_plan_init.phase == TradePlanInitPhase::IDLE
            ? TradePlanInitPhase::COMPONENT_PREPARE : _trade_plan_init.phase;
        mark_live_substage(std::string("trade_init.") +
            trade_plan_init_phase_name(init_executed));
        const bool init_in_progress =
            _trade_plan_init.phase != TradePlanInitPhase::IDLE &&
            _trade_plan_init.phase != TradePlanInitPhase::DONE;
        const bool needs_plan = init_in_progress ||
            (_trade_runtime_mode.get() != 0 && _trade_topology.ready &&
            (_trade_plan.phase == TradePlanStore::IDLE ||
             _trade_plan.country_topology_hash != _epoch_country_topology_hash ||
             _trade_plan.topology_generation != _trade_topology.topology_generation));
        if (!needs_plan) {
            _publish_phase = PublishPhase::COMMIT;
        } else {
            if (!begin_trade_plan_slice(work_done, error)) return false;
            if (_trade_plan_init.phase == TradePlanInitPhase::DONE)
                _publish_phase = PublishPhase::COMMIT;
        }
    } else if (_publish_phase == PublishPhase::COMMIT) {
        publish_commit_slice(work_done);
    }

    const double slice_ms = elapsed_ms(started);
    const size_t phase_index = static_cast<size_t>(executed_phase);
    _publish_phase_ms[phase_index] += slice_ms;
    _publish_phase_work[phase_index] += work_done - work_before;
    _publish_slice_phase_ms[phase_index] = slice_ms;
    _publish_slice_phase_work[phase_index] = work_done - work_before;
    _publish_ms += slice_ms;
    if (executed_phase >= PublishPhase::AUDIT_POPULATION &&
        executed_phase <= PublishPhase::VERIFY)
        _audit_ms += slice_ms;
    if (executed_phase == PublishPhase::WATERMARK)
        _watermark_ms += slice_ms;
    if (executed_phase == PublishPhase::COMMIT && !_epoch_active && !_fatal) {
        _verified_epoch_audit.generation = _committed_generation;
        std::atomic_store_explicit(&_committed_audit_view,
            std::make_shared<const CommittedAuditView>(_verified_epoch_audit),
            std::memory_order_release);
        capture_completed_perf_snapshot();
        note_completed_epoch_cadence_ms();
        if (_csv_recorder && _simulation_host &&
            _simulation_host->economy_worker_owns_execution() && _csv_recorder->wants_capture()) {
            std::string reason;
            _csv_recorder->capture_worker_committed(*this, reason);
        }
    }
    return true;
}

} // namespace pk
