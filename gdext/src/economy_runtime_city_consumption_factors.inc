bool NativeEconomyRuntime::refresh_city_modifier_factors() {
    const size_t cells = static_cast<size_t>(std::max(0, _cell_count.get()));
    const size_t need_count = _need_ids.size();
    const size_t good_count = _good_ids.size();
    // With no GROUP scopes all cells read the same consumption row. Birth
    // stays indexed by cell. Switching layouts invalidates the old paint.
    const auto matches_rows = [&](size_t rows) {
        return _epoch_cell_need_consumption_factor_q16.size() == rows * need_count &&
            _epoch_cell_good_consumption_factor_q16.size() == rows * good_count;
    };
    const size_t shared_rows = cells ? 1 : 0;
    const bool shape_valid = _epoch_cell_birth_factor_q16.size() == cells &&
        (matches_rows(shared_rows) || matches_rows(cells));
    if (_modifier_runtime == nullptr) {
        if (_epoch_city_factor_valid && shape_valid) return true;
        _epoch_cell_birth_factor_q16.assign(cells, Q16_ONE);
        _epoch_cell_need_consumption_factor_q16.assign(shared_rows * need_count, Q16_ONE);
        _epoch_cell_good_consumption_factor_q16.assign(shared_rows * good_count, Q16_ONE);
        _city_factor_shared_birth_q16 = Q16_ONE;
        _city_factor_shared_needs_q16.assign(need_count, Q16_ONE);
        _city_factor_shared_goods_q16.assign(good_count, Q16_ONE);
        _city_factor_dirty_cells.clear();
        _epoch_city_factor_valid = true;
        return true;
    }

    _city_factor_stat_ids_scratch.clear();
    _city_factor_stat_ids_scratch.reserve(2 + need_count + good_count);
    _city_factor_stat_ids_scratch.push_back(_city_birth_stat_id);
    _city_factor_stat_ids_scratch.push_back(_city_consumption_stat_id);
    _city_factor_stat_ids_scratch.insert(
        _city_factor_stat_ids_scratch.end(),
        _city_need_consumption_stat_ids.begin(),
        _city_need_consumption_stat_ids.end());
    _city_factor_stat_ids_scratch.insert(
        _city_factor_stat_ids_scratch.end(),
        _city_good_consumption_stat_ids.begin(),
        _city_good_consumption_stat_ids.end());
    const uint64_t version = modifier_api::stat_bucket_version(*_modifier_runtime,
        kEconomyDomain, _city_factor_stat_ids_scratch.data(),
        _city_factor_stat_ids_scratch.size());
    // A shard in flight must keep resuming even when the version has not moved:
    // otherwise the second entry short-circuits on `_epoch_city_factor_valid`,
    // which is exactly the state a partial paint leaves behind, and the work
    // set would stall forever with only the first shards applied.
    if (_city_factor_shard_cursor < 0 && _epoch_city_factor_valid &&
        shape_valid && _epoch_city_factor_stat_version == version) {
        return true;
    }
    // A cell id enters effective_value() as the GROUP key, so the GLOBAL and
    // ENTITY(0) contributions are shared by every cell. Resolve that shared row
    // once with an empty group handle, then re-probe only the cells that own a
    // group bucket.
    const auto shared_factor = [&](int32_t stat_id) {
        return modifier_factor_q16(modifier_api::effective_value(*_modifier_runtime,
            kEconomyDomain, stat_id, 0,
            std::numeric_limits<uint64_t>::max(), 1.0));
    };
    const auto need_factor = [](int32_t general, int32_t selected) {
        int64_t sat = 0;
        return static_cast<int32_t>(std::clamp<int64_t>(mul_div_sat(
            general, selected, Q16_ONE, sat), 0, 4 * Q16_ONE));
    };
    const int32_t shared_birth = shared_factor(_city_birth_stat_id);
    const int32_t shared_general = shared_factor(_city_consumption_stat_id);
    std::vector<int32_t> shared_needs(need_count, Q16_ONE);
    for (size_t need = 0; need < need_count; ++need)
        shared_needs[need] = need_factor(
            shared_general, shared_factor(_city_need_consumption_stat_ids[need]));
    std::vector<int32_t> shared_goods(good_count, Q16_ONE);
    for (size_t good = 0; good < good_count; ++good)
        shared_goods[good] = shared_factor(_city_good_consumption_stat_ids[good]);

    const bool restart = _city_factor_shard_cursor < 0 || _city_factor_shard_version != version;
    if (restart) {
        modifier_api::collect_scope_ids(*_modifier_runtime,
            kEconomyDomain, kCityGroupScope,
            _city_factor_stat_ids_scratch.data(),
            _city_factor_stat_ids_scratch.size(),
            _city_factor_group_cells_scratch);
    }
    const size_t rows = _city_factor_group_cells_scratch.empty() ? shared_rows : cells;
    const bool shared_changed = !_epoch_city_factor_valid || !shape_valid || !matches_rows(rows) ||
        shared_birth != _city_factor_shared_birth_q16 ||
        shared_needs != _city_factor_shared_needs_q16 ||
        shared_goods != _city_factor_shared_goods_q16;
    const auto paint_shared = [&](size_t cell) {
        _epoch_cell_birth_factor_q16[cell] = shared_birth;
        std::copy(shared_needs.begin(), shared_needs.end(),
                  _epoch_cell_need_consumption_factor_q16.begin() +
                      static_cast<ptrdiff_t>(cell * need_count));
        std::copy(shared_goods.begin(), shared_goods.end(),
                  _epoch_cell_good_consumption_factor_q16.begin() +
                      static_cast<ptrdiff_t>(cell * good_count));
    };
    if (shared_changed) {
        _epoch_cell_birth_factor_q16.assign(cells, shared_birth);
        _epoch_cell_need_consumption_factor_q16.resize(rows * need_count);
        _epoch_cell_good_consumption_factor_q16.resize(rows * good_count);
        for (size_t cell = 0; cell < rows; ++cell) paint_shared(cell);
    } else {
        // Only the previously overridden cells can still hold a stale row.
        for (const int32_t cell : _city_factor_dirty_cells)
            if (cell >= 0 && static_cast<size_t>(cell) < cells)
                paint_shared(static_cast<size_t>(cell));
    }
    _city_factor_shared_birth_q16 = shared_birth;
    _city_factor_shared_needs_q16 = std::move(shared_needs);
    _city_factor_shared_goods_q16 = std::move(shared_goods);

    // ── Sharded work set (plan §14.3) ──────────────────────────────────────
    //
    // A new version replaces the work set. On resume retain the cursor and
    // the collected scopes, including when the shared factors are unchanged.
    if (restart) {
        _city_factor_dirty_cells.clear();
        _city_factor_dirty_cells.reserve(_city_factor_group_cells_scratch.size());
        _city_factor_shard_cursor = 0;
        _city_factor_shard_version = version;
        _city_factor_work_cells =
            static_cast<int64_t>(_city_factor_group_cells_scratch.size());
        _city_factor_collected_cells =
            static_cast<int64_t>(_city_factor_group_cells_scratch.size());
    }

    const auto cell_factor = [&](int32_t stat_id, uint64_t scope_id) {
        return modifier_factor_q16(modifier_api::effective_value(*_modifier_runtime,
            kEconomyDomain, stat_id, 0, scope_id, 1.0));
    };
    // Reset per pass so the counter answers "did THIS pass do the work", which
    // `_city_factor_work_cells` cannot: that field only moves when collect runs,
    // so a version-gate short-circuit leaves it reporting the previous pass.
    _city_factor_cells_processed = 0;
    // Cumulative epoch timing (plan §14.3): a full build spans many calls, and
    // `_epoch_begin_city_factor_ms` only measures one of them. Reset here when a
    // NEW build starts (collect branch ran, or a pass begins with no build open),
    // accumulate per slice below.
    if (!_city_factor_epoch_in_progress) {
        _city_factor_epoch_ms = 0.0;
        _city_factor_epoch_slices = 0;
        _city_factor_epoch_cells = 0;
        _city_factor_epoch_in_progress = true;
    }
    const Clock::time_point city_factor_pass_started = Clock::now();
    const int32_t shard_start = _city_factor_shard_cursor;
    int32_t &cursor = _city_factor_shard_cursor;
    const int32_t total = static_cast<int32_t>(_city_factor_group_cells_scratch.size());
    while (cursor < total) {
        const uint64_t scope_id =
            _city_factor_group_cells_scratch[static_cast<size_t>(cursor)];
        ++cursor;
        if (scope_id < cells) {
            ++_city_factor_cells_processed;
            _epoch_cell_birth_factor_q16[scope_id] =
                cell_factor(_city_birth_stat_id, scope_id);
            const int32_t general =
                cell_factor(_city_consumption_stat_id, scope_id);
            for (size_t need = 0; need < need_count; ++need) {
                _epoch_cell_need_consumption_factor_q16[
                    scope_id * need_count + need] = need_factor(general,
                        cell_factor(_city_need_consumption_stat_ids[need], scope_id));
            }
            for (size_t good = 0; good < good_count; ++good) {
                _epoch_cell_good_consumption_factor_q16[
                    scope_id * good_count + good] =
                    cell_factor(_city_good_consumption_stat_ids[good], scope_id);
            }
            _city_factor_dirty_cells.push_back(static_cast<int32_t>(scope_id));
        }
        // Yield check AFTER doing one cell, so a shard of size 0 can never spin.
        // The per-slice budget is a *slice* budget, not a per-cell one: spending
        // it on the cell we already started is always correct, and stopping
        // before doing any work would livelock a caller that re-enters with the
        // same deadline.
        // Cell-count shard rather than a wall-clock check: a deterministic bound
        // is testable, and §14.4 warns that wall-clock slicing moves work into
        // latency without proving anything. M1-6 measured ~6.0 us per covered
        // cell at B7 scale, so 64 cells ~= 0.38 ms -- comfortably inside the
        // 1 ms slice gate with room for the surrounding epoch-open work.
        if (cursor < total &&
                (cursor - shard_start) >= CITY_FACTOR_SHARD_CELLS) {
            // Accumulate before yielding: the slice cost belongs to the epoch
            // even though this call did not finish the build.
            _city_factor_epoch_ms += elapsed_ms(city_factor_pass_started);
            _city_factor_epoch_slices += 1;
            _city_factor_epoch_cells += _city_factor_cells_processed;
            return false;
        }
    }
    _city_factor_epoch_ms += elapsed_ms(city_factor_pass_started);
    _city_factor_epoch_slices += 1;
    _city_factor_epoch_cells += _city_factor_cells_processed;
    _city_factor_epoch_in_progress = false;  // build complete
    _city_factor_shard_cursor = -1;
    _epoch_city_factor_stat_version = version;
    _epoch_city_factor_valid = true;
    return true;
}
