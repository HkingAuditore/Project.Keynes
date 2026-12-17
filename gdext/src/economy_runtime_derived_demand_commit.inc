    if (derived_spread_active) {
        int32_t refreshed_cells = 0;
        for (int32_t relative = 0; relative < cells; ++relative) {
            if (!derived_spread_refresh_all &&
                (relative % track_b_derived_spread) != derived_spread_phase)
                continue;
            const DerivedCellWork &work_item = cell_work[static_cast<size_t>(relative)];
            TrackBDerivedCellWork &cached =
                _track_b_derived_cell_cache[static_cast<size_t>(relative)];
            cached.goods = work_item.goods;
            cached.quantities = work_item.quantities;
            cached.anchors = work_item.anchors;
            cached.edges = work_item.edges;
            cached.startup_calls = work_item.startup_calls;
            cached.enqueued_goods = work_item.enqueued_goods;
            cached.seeded = work_item.seeded;
            ++refreshed_cells;
        }
        _track_b_derived_cell_cache_day = _current_day.get();
        EconomyCostProbe::record("derived.track_b_spread_cells",
                                 _current_day.get(), 0.0,
                                 static_cast<uint64_t>(refreshed_cells));
    }
    uint64_t derived_seed_cells = 0;
    uint64_t derived_enqueued_goods = 0;
    uint64_t derived_startup_calls = 0;
    {
        // Ordered merge: same cell order, same per-cell BFS order and the same
        // deferred ensure_market_signal_index call sequence as the serial
        // implementation, so the derived vector, lanes/total counters and the
        // appended signal lanes are bit-identical.
        EconomyCostProbe merge_probe("derived.merge", _current_day.get(), cells);
        for (int32_t relative = 0; relative < cells; ++relative) {
            const bool use_cached = derived_spread_active &&
                !derived_spread_refresh_all &&
                (relative % track_b_derived_spread) != derived_spread_phase;
            const DerivedCellWork &out = use_cached
                ? _track_b_derived_cell_cache[static_cast<size_t>(relative)]
                : cell_work[relative];
            if (!out.seeded) continue;
            ++derived_seed_cells;
            derived_enqueued_goods += out.enqueued_goods;
            derived_startup_calls += out.startup_calls;
            _derived_business_demand_edges = saturating_add(
                _derived_business_demand_edges, out.edges, _saturation_count);
            const int32_t cell = _economy_live_cells[relative];
            for (size_t index = 0; index < out.goods.size(); ++index) {
                const int32_t signal = ensure_market_signal_index(
                    cell, out.goods[index]);
                if (signal < 0) continue;
                if (signal >= static_cast<int32_t>(
                        _epoch_derived_business_demand.size())) {
                    _epoch_derived_business_demand.resize(
                        _market_signals.good_ids.size(), 0);
                }
                if (derived_price_conduction_enabled()) {
                    if (signal >= static_cast<int32_t>(
                            _epoch_derived_anchor_price.size())) {
                        _epoch_derived_anchor_price.resize(
                            _market_signals.good_ids.size(), 0);
                    }
                    if (index < out.anchors.size() && out.anchors[index] > 0) {
                        _epoch_derived_anchor_price[signal] = std::max(
                            _epoch_derived_anchor_price[signal],
                            out.anchors[index]);
                    }
                }
                const int64_t before = _epoch_derived_business_demand[signal];
                _epoch_derived_business_demand[signal] = saturating_add(
                    before, out.quantities[index], _saturation_count);
                if (before <= 0 &&
                    _epoch_derived_business_demand[signal] > 0) {
                    ++_derived_business_demand_lanes;
                }
                _derived_business_demand_total = saturating_add(
                    _derived_business_demand_total, out.quantities[index],
                    _saturation_count);
            }
        }
    }
    ++_derived_snapshot_generation;
    uint64_t derived_hash = 14695981039346656037ull;
    auto mix = [&](uint64_t value) {
        derived_hash ^= value;
        derived_hash *= 1099511628211ull;
    };
    mix(static_cast<uint64_t>(_derived_snapshot_generation));
    mix(static_cast<uint64_t>(_derived_business_demand_total));
    mix(static_cast<uint64_t>(_derived_business_demand_lanes));
    for (size_t i = 0; i < _epoch_derived_business_demand.size(); ++i) {
        if (_epoch_derived_business_demand[i] == 0) continue;
        mix(static_cast<uint64_t>(i));
        mix(static_cast<uint64_t>(_epoch_derived_business_demand[i]));
    }
    _derived_snapshot_hash = derived_hash;
    if (track_b_enabled && track_b_derived_spread <= 1 &&
        track_b_derived_cadence > 1) {
        _track_b_derived_carry = _epoch_derived_business_demand;
        _track_b_derived_anchor_carry = _epoch_derived_anchor_price;
    }
    // Deterministic work counters for the optimization gates. Aggregated by
    // EconomyCostProbe into one row per day, so this is cheap.
    EconomyCostProbe::record("derived.seed_cells", _current_day.get(), 0.0,
        derived_seed_cells);
    EconomyCostProbe::record("derived.enqueued_goods", _current_day.get(), 0.0,
        derived_enqueued_goods);
    EconomyCostProbe::record("derived.startup_calls", _current_day.get(), 0.0,
        derived_startup_calls);
