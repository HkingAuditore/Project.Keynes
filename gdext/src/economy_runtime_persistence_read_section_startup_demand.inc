// Only the final cadence chunk has a footer. The enclosing restore owns
// the candidate; do not publish or retain a previous world's demand indexes.
if (schema >= 70) {
    const int32_t goods = market_store().good_count.get();
    const uint64_t capacity = static_cast<uint64_t>(_cell_count.get()) * goods;
    uint32_t local = 0, remote = 0;
    if (_restore.committed_generation_seen || _restore.restored_cadence_cells != _cell_count.get() ||
            !read_le(bytes, cursor, local) || local > capacity || local > (bytes.size() - cursor) / 16 ||
            (local && !_startup_demand_runtime_mode.get())) {
        error = "save_startup_demand_count_invalid";
        return false;
    }
    begin_startup_demand_generation();
    for (uint32_t i = 0; i < local; ++i) {
        uint64_t key = 0;
        int64_t value = 0;
        if (!read_le(bytes, cursor, key) || !read_le(bytes, cursor, value) || value <= 0 ||
                (key >> 32) >= static_cast<uint32_t>(_cell_count.get()) ||
                static_cast<uint32_t>(key) >= static_cast<uint32_t>(goods)) {
            error = "save_startup_demand_row_invalid";
            return false;
        }
        const size_t index = static_cast<size_t>(key >> 32) * goods + static_cast<uint32_t>(key);
        if (index >= _startup_demand_stamps.size() || _startup_demand_stamps[index] == _startup_demand_generation) {
            error = "save_startup_demand_key_invalid";
            return false;
        }
        _startup_demand_stamps[index] = _startup_demand_generation;
        _startup_demand_values[index] = value;
        _startup_demand_touched_keys.push_back(key);
    }
    if (!read_le(bytes, cursor, remote) || remote > capacity || remote > (bytes.size() - cursor) / 20 ||
            remote > static_cast<uint32_t>(std::numeric_limits<int32_t>::max()) ||
            (remote && !_startup_demand_runtime_mode.get())) {
        error = "save_startup_remote_count_invalid";
        return false;
    }
    for (int32_t i = 0; i < static_cast<int32_t>(remote); ++i) {
        StartupRemoteLane row;
        if (!read_le(bytes, cursor, row.country) || !read_le(bytes, cursor, row.component) ||
                !read_le(bytes, cursor, row.good_id) || !read_le(bytes, cursor, row.remaining_daily) ||
                row.country < 0 || row.component < 0 || row.component >= _cell_count.get() ||
                row.good_id < 0 || row.good_id >= goods || row.remaining_daily < 0) {
            error = "save_startup_remote_row_invalid";
            return false;
        }
        if (i) {
            const auto &prev = _startup_remote_lanes.back();
            if (std::tie(row.country, row.component, row.good_id) <=
                    std::tie(prev.country, prev.component, prev.good_id)) {
                error = "save_startup_remote_order_invalid";
                return false;
            }
        }
        if (!i || _startup_remote_groups.back().country != row.country ||
                _startup_remote_groups.back().component != row.component)
            _startup_remote_groups.push_back({row.country, row.component, i, i});
        _startup_remote_groups.back().lane_end = i + 1;
        _startup_remote_lanes.push_back(row);
    }
}
