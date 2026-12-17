// One pass over the committed market rows: per-cell CSR (rows in (cell, row)
// order), the day quota (50% of the sellable stock, design 9.3) and the
// per-cell merchant flag used by the connectivity probes.
void build_market_csr(MilitaryCore &core, const MilitaryWorldDigest &digest) {
    const int32_t cells = core._terrain.cell_count;
    const size_t n = (size_t)std::max(0, cells);
    ++core._report.market_index_builds;
    core._report.market_index_cells += (int64_t)n;
    const size_t rows = digest.market_cell.size();
    core._md_source.clear();
    core._md_row_cell.clear();
    core._md_row_good.clear();
    core._md_row_sellable.clear();
    core._md_row_price.clear();
    core._md_row_cell.reserve(rows);
    core._md_row_good.reserve(rows);
    core._md_row_sellable.reserve(rows);
    core._md_row_price.reserve(rows);
    std::map<int32_t, std::vector<int32_t>> pickups;
    for (size_t c = 0; c < digest.pickup_market_anchor.size() && c < n; ++c) {
        const int32_t anchor = digest.pickup_market_anchor[c];
        if (anchor >= 0) pickups[anchor].push_back(static_cast<int32_t>(c));
    }
    for (size_t i = 0; i < rows; ++i) {
        const int32_t cell = digest.market_cell[i];
        const int32_t good = i < digest.market_good.size() ? digest.market_good[i] : -1;
        if (cell < 0 || cell >= cells || good < 0) continue;
        const int32_t slot = market_good_slot(digest, good);
        if (slot < 0) continue;
        const int64_t sellable = i < digest.market_sellable.size() ? digest.market_sellable[i] : 0;
        const int64_t price = i < digest.market_price.size() ? digest.market_price[i] : 0;
        const size_t source = core._md_row_cell.size();
        const auto add_point = [&](int32_t point) {
            core._md_source.push_back(source);
            core._md_row_cell.push_back(point);
            core._md_row_good.push_back(slot);
            // A pickup reference has no stock of its own.
            core._md_row_sellable.push_back(source == core._md_row_sellable.size() && sellable > 0
                ? (sellable * MARKET_DAY_SALE_CAP_Q16) >> 16 : 0);
            core._md_row_price.push_back(price);
        };
        if (digest.pickup_market_anchor.empty()) add_point(cell);
        else if (auto found = pickups.find(cell); found != pickups.end())
            for (int32_t point : found->second) add_point(point);
    }
    const size_t live = core._md_row_cell.size();
    core._md_cell_off.assign(n + 1, 0);
    for (int32_t cell : core._md_row_cell) ++core._md_cell_off[(size_t)cell + 1];
    for (size_t c = 0; c < n; ++c) core._md_cell_off[c + 1] += core._md_cell_off[c];
    core._md_cell_rows.assign(live, -1);
    std::vector<int32_t> cursor(core._md_cell_off.begin(), core._md_cell_off.end() - 1);
    for (size_t i = 0; i < live; ++i) {
        const size_t cell = (size_t)core._md_row_cell[i];
        core._md_cell_rows[(size_t)cursor[cell]++] = (int32_t)i;
    }
    core._md_cell_has_merchant.assign(n, 0);
    const size_t merchants = digest.cell_has_merchant.size();
    for (size_t c = 0; c < n; ++c) {
        if (c < merchants) {
            core._md_cell_has_merchant[c] = digest.cell_has_merchant[c] != 0 ? 1 : 0;
        } else {
            core._md_cell_has_merchant[c] = core._md_cell_off[c + 1] > core._md_cell_off[c] ? 1 : 0;
        }
    }
}
