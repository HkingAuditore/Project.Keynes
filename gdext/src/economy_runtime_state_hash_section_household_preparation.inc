    if (_household_market_phase == 1) {
        mark_live_substage("post_buildings");
        const auto phase_started = Clock::now();
        cursor_start = _household_post_cursor;
        const int32_t end =
            household_post_slice_end(_household_post_cursor);
        const int32_t begin = _household_post_cursor;
        const int32_t count = end - begin;
        _household_post_saturation_scratch.assign(count, 0);
        _household_post_restarted_scratch.assign(count, 0);
        _household_post_failed_scratch.assign(count, 0);
        // Markets may be shared: prices and stocks are frozen here. Give each
        // cell its own output span, then update tracked columns on the executor.
        const int32_t tasks = _worker_enabled && count >= 2 && parallel_has_real_worker_threads()
            ? std::min(count, _worker_task_cap) : 1;
        if (tasks > 1 && _building_cell_offsets.size() == static_cast<size_t>(_cell_count.get() + 1)) {
#include "economy_runtime_household_margin.inc"
            std::vector<size_t> offsets(static_cast<size_t>(count) + 1, 0);
            for (int32_t i = 0; i < count; ++i) {
                const int32_t cell = _epoch_building_cells[begin + i];
                offsets[i + 1] = offsets[i];
                if (cell >= 0 && cell < _cell_count.get())
                    offsets[i + 1] += _building_cell_offsets[cell + 1] - _building_cell_offsets[cell];
            }
            std::vector<HouseholdMargin> results(offsets.back());
            parallel_for_range("pk_economy_household_post", count, tasks, 1,
                [&](int32_t first, int32_t last) {
                    LivingCostMemoScope memo(*this);
                    for (int32_t i = first; i < last; ++i) {
                        const int32_t cell = _epoch_building_cells[begin + i];
                        int64_t local_sat = 0;
                        for (size_t j = offsets[i]; j < offsets[i + 1]; ++j) {
                            const int32_t g = _building_cell_offsets[cell] + static_cast<int32_t>(j - offsets[i]);
                            results[j] = household_margin(cell, g, local_sat);
                        }
                        _household_post_saturation_scratch[i] = local_sat;
                    }
                });
            static const bool verify_margins = [] {
                const char *value = runtime_switch_value(RuntimeSwitch::PK_ECONOMY_MEMO_VERIFY);
                return value && std::strcmp(value, "1") == 0;
            }();
            for (int32_t i = 0; i < count; ++i) {
                const int32_t cell = _epoch_building_cells[begin + i];
                int64_t reference_sat = 0;
                for (size_t j = offsets[i]; j < offsets[i + 1]; ++j) {
                    const int32_t g = _building_cell_offsets[cell] + static_cast<int32_t>(j - offsets[i]);
                    if (verify_margins) {
                        const auto ref = household_margin(cell, g, reference_sat);
                        if (ref.in_kind != results[j].in_kind || ref.profit_q16 != results[j].profit_q16) {
                            std::fprintf(stderr, "[household-margin-mismatch] cell=%d group=%d\n", cell, g);
                            std::abort();
                        }
                    }
                    apply_household_margin(g, results[j]);
                }
                if (verify_margins && reference_sat != _household_post_saturation_scratch[i]) {
                    std::fprintf(stderr, "[household-saturation-mismatch] cell=%d\n", cell);
                    std::abort();
                }
            }
            EconomyCostProbe::record("household.parallel_groups", _current_day.get(), 0.0, results.size());
        } else {
            for (int32_t i = 0; i < count; ++i)
                finalize_household_building_cell(_epoch_building_cells[begin + i],
                    _household_post_saturation_scratch[i], _household_post_restarted_scratch[i],
                    _household_post_failed_scratch[i]);
        }
        for (int32_t relative = 0; relative < count; ++relative) {
            _saturation_count = saturating_add(
                _saturation_count,
                _household_post_saturation_scratch[relative],
                _saturation_count);
            _recovery_restarted = saturating_add(
                _recovery_restarted,
                _household_post_restarted_scratch[relative],
                _saturation_count);
            _recovery_failed = saturating_add(
                _recovery_failed,
                _household_post_failed_scratch[relative],
                _saturation_count);
        }
        _household_post_cursor = end;
        work_done += end - cursor_start;
        cursor_end = _household_post_cursor;
        building_range_used = true;
        if (_household_post_cursor >= static_cast<int32_t>(
                _epoch_building_cells.size())) {
            _household_post_cursor = 0;
            _household_market_phase = 2;
        }
        const double phase_ms = elapsed_ms(phase_started);
        _household_slice_phase_ms[HOUSEHOLD_POST_BUILDINGS] += phase_ms;
        EconomyCostProbe::record("household.post_buildings", _current_day.get(), phase_ms, end - begin);
        _household_slice_phase_work[HOUSEHOLD_POST_BUILDINGS] +=
            end - begin;
        if (finish_chunk_and_should_yield()) {
            return HouseholdMarketChunkResult::StopSlice;
        }
        return HouseholdMarketChunkResult::ContinueFusing;
    }
    if (_household_market_phase == 2) {
        mark_live_substage("reserve_shortfall");
        const auto phase_started = Clock::now();
        cursor_start = _household_post_cursor;
        const int32_t end = std::min<int32_t>(
            static_cast<int32_t>(_epoch_settlement_cells.size()),
            _household_post_cursor + PUBLISH_ENTRIES_PER_SLICE);
        const int32_t begin = _household_post_cursor;
        const int32_t count = end - begin;
        _household_reserve_shortfall_scratch.assign(count, 0);
        _household_post_saturation_scratch.assign(count, 0);
        const int32_t tasks = _worker_enabled && count >= 2 &&
                parallel_has_real_worker_threads()
            ? std::min(count, _worker_task_cap) : 1;
        auto accumulate_cells = [&](int32_t relative_begin,
                                    int32_t relative_end) {
            for (int32_t relative = relative_begin;
                 relative < relative_end; ++relative) {
                _household_reserve_shortfall_scratch[relative] =
                    production_reserve_shortfall_cell(
                        _epoch_settlement_cells[begin + relative],
                        _household_post_saturation_scratch[relative]);
            }
        };
        if (tasks > 1) {
            parallel_for_range("pk_economy_household_reserve", count,
                               tasks, 1, accumulate_cells);
        } else {
            accumulate_cells(0, count);
        }
        for (int32_t relative = 0; relative < count; ++relative) {
            _saturation_count = saturating_add(
                _saturation_count,
                _household_post_saturation_scratch[relative],
                _saturation_count);
            _production_input_reserve_shortfall = saturating_add(
                _production_input_reserve_shortfall,
                _household_reserve_shortfall_scratch[relative],
                _saturation_count);
        }
        _household_post_cursor = end;
        work_done += end - cursor_start;
        cursor_end = _household_post_cursor;
        cell_range_used = true;
        if (_household_post_cursor >= static_cast<int32_t>(
                _epoch_settlement_cells.size())) {
            _household_post_cursor = 0;
            _household_market_phase = 3;
        }
        const double phase_ms = elapsed_ms(phase_started);
        _household_slice_phase_ms[HOUSEHOLD_RESERVE_SHORTFALL] += phase_ms;
        EconomyCostProbe::record("household.reserve_shortfall", _current_day.get(), phase_ms, end - begin);
        _household_slice_phase_work[HOUSEHOLD_RESERVE_SHORTFALL] +=
            end - begin;
        if (finish_chunk_and_should_yield()) {
            return HouseholdMarketChunkResult::StopSlice;
        }
        return HouseholdMarketChunkResult::ContinueFusing;
    }
    if (_household_market_phase == 3) {
        mark_live_substage("income_subsidy");
        const auto phase_started = Clock::now();
        cursor_start = _household_post_cursor;
        const int32_t begin = _household_post_cursor;
        const int32_t end = std::min<int32_t>(
            static_cast<int32_t>(_epoch_settlement_cells.size()),
            _household_post_cursor + PUBLISH_ENTRIES_PER_SLICE);
        for (; _household_post_cursor < end;
             ++_household_post_cursor) {
            const int32_t cell = _epoch_settlement_cells[_household_post_cursor];
            if ((_epoch_negative_tax_mask & static_cast<uint8_t>(
                    1U << CountryApi::TAX_INCOME)) != 0)
                settle_income_subsidies_for_cell(cell, _saturation_count);
            if ((_epoch_absolute_tax_mask & static_cast<uint8_t>(
                    (1U << CountryApi::TAX_INCOME) |
                    (1U << CountryApi::TAX_BUSINESS))) != 0)
                settle_absolute_daily_taxes_for_cell(cell, _saturation_count);
            ++work_done;
        }
        cursor_end = _household_post_cursor;
        cell_range_used = true;
        if (_household_post_cursor >= static_cast<int32_t>(
                _epoch_settlement_cells.size())) {
            _household_post_cursor = 0;
            _household_market_phase = 4;
        }
        {
            const double subsidy_ms = elapsed_ms(phase_started);
            _household_slice_phase_ms[HOUSEHOLD_INCOME_SUBSIDY] += subsidy_ms;
            _income_subsidy_epoch_ms += subsidy_ms;
            EconomyCostProbe::record("household.income_subsidy", _current_day.get(), subsidy_ms, end - begin);
        }
        _household_slice_phase_work[HOUSEHOLD_INCOME_SUBSIDY] +=
            end - begin;
        if (finish_chunk_and_should_yield()) {
            return HouseholdMarketChunkResult::StopSlice;
        }
        return HouseholdMarketChunkResult::ContinueFusing;
    }
    if (_household_market_phase == 4) {
        mark_live_substage("structural_sort");
        const auto phase_started = Clock::now();
        if (_approximation_cooldown_epochs_left > 0) {
            --_approximation_cooldown_epochs_left;
        } else if (_accuracy_preset != 0 &&
                   _approximation_runtime_mode != 0 &&
                   _approximation_decisions > 0) {
            const bool low_prune_rate =
                _approximation_frontier_candidates <= 0 ||
                _approximation_frontier_pruned * 50 <
                    _approximation_frontier_candidates;
            _approximation_low_prune_epochs = low_prune_rate
                ? _approximation_low_prune_epochs + 1 : 0;
            const bool excessive_certificate_failures =
                _approximation_certificate_failures * 4 >
                    _approximation_decisions;
            if (_approximation_probe_violations > 0 ||
                excessive_certificate_failures ||
                _approximation_low_prune_epochs >= 2) {
                _approximation_cooldown_epochs_left =
                    _accuracy_fallback_cooldown_epochs;
                _approximation_low_prune_epochs = 0;
            }
        }
        _structural_commands.stable_sort(
                         [](const StructuralCommand &a, const StructuralCommand &b) {
            if (a.cell != b.cell) return a.cell < b.cell;
            const int32_t a_phase = a.opcode == STRUCTURAL_BIRTH ? 1 : 0;
            const int32_t b_phase = b.opcode == STRUCTURAL_BIRTH ? 1 : 0;
            if (a_phase != b_phase) return a_phase < b_phase;
            if (a.signature != b.signature) return a.signature < b.signature;
            if (a.sequence != b.sequence) return a.sequence < b.sequence;
            return a.source_slot < b.source_slot;
        });
        work_done += static_cast<int64_t>(_structural_commands.size());
        const double phase_ms = elapsed_ms(phase_started);
        _household_slice_phase_ms[HOUSEHOLD_STRUCTURAL_SORT] += phase_ms;
        EconomyCostProbe::record("household.structural_sort", _current_day.get(), phase_ms, static_cast<int64_t>(_structural_commands.size()));
        _household_slice_phase_work[HOUSEHOLD_STRUCTURAL_SORT] +=
            static_cast<int64_t>(_structural_commands.size());
        _household_market_phase = 0;
        publish_shadow_graph_stage_reference(
            RuntimeEconomyGraphStage::HOUSEHOLD_MARKET);
        _stage = Stage::GOVERNMENT_RESEARCH_PROCUREMENT;
        if (finish_chunk_and_should_yield()) {
            return HouseholdMarketChunkResult::StopSlice;
        }
        return HouseholdMarketChunkResult::LeftStage;
    }
