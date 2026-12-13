// PKEC72. History is keyed by cell, building type and output good, not
// by a live group index. Preserve insertion order for the next review.
if (schema >= 72) {
    uint32_t count = 0;
    constexpr size_t row_bytes = 3 * sizeof(int32_t) + 7 * sizeof(int64_t);
    const uint64_t max_rows = static_cast<uint64_t>(_cell_count.get()) * _building_outputs.size();
    if (!read_le(bytes, cursor, count) || count > max_rows ||
            count > (bytes.size() - cursor) / row_bytes) {
        error = "save_incumbent_count_invalid";
        return false;
    }
    // The existing cadence decoder consumes this generation after the table.
    size_t generation_cursor = cursor + count * row_bytes;
    uint64_t boundary = 0;
    if (!read_le(bytes, generation_cursor, boundary)) {
        error = "save_incumbent_boundary_missing";
        return false;
    }
    std::set<std::tuple<int32_t, int32_t, int32_t>> seen;
    std::vector<InvestmentIncumbentRecord> rows;
    rows.reserve(count);
    for (uint32_t i = 0; i < count; ++i) {
        InvestmentIncumbentRecord row;
        if (!read_le(bytes, cursor, row.cell) || !read_le(bytes, cursor, row.type_id) ||
                !read_le(bytes, cursor, row.output_good) || !read_le(bytes, cursor, row.settled_unit_cost) ||
                !read_le(bytes, cursor, row.daily_offered_capacity) || !read_le(bytes, cursor, row.owner_fill) ||
                !read_le(bytes, cursor, row.employee_fill) || !read_le(bytes, cursor, row.settled_day) ||
                !read_le(bytes, cursor, row.generation) || !read_le(bytes, cursor, row.stealable_capacity) ||
                row.cell < 0 || row.cell >= _cell_count.get() || row.type_id < 0 ||
                static_cast<size_t>(row.type_id) >= _building_types.size() || row.output_good < 0 ||
                row.output_good >= market_store().good_count.get() || row.settled_unit_cost <= 0 ||
                row.daily_offered_capacity <= 0 || row.stealable_capacity != row.daily_offered_capacity ||
                row.owner_fill < 0 || row.employee_fill < 0 || row.settled_day < 0 ||
                row.settled_day > _last_committed_day.get() || row.generation <= 0 ||
                static_cast<uint64_t>(row.generation) > boundary) {
            error = "save_incumbent_row_invalid";
            return false;
        }
        const auto &type = _building_types[row.type_id];
        bool produces = false;
        for (int32_t j = 0; j < type.output_count; ++j) {
            if (_building_outputs[type.output_begin + j].good_id == row.output_good) {
                produces = true;
                break;
            }
        }
        if (!produces || !seen.emplace(row.cell, row.type_id, row.output_good).second) {
            error = "save_incumbent_key_invalid";
            return false;
        }
        rows.push_back(row);
    }
    _investment_incumbent_records.swap(rows);
}
