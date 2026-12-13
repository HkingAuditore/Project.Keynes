// ===========================================================================
// ration satisfaction (design §9.2: staple/protein are supplied in kind)
// ===========================================================================

void MilitaryRations::calculate(
        const MilitaryCore &core,
        const std::vector<MilitaryIntent> &intents) {
    // Real per-cell garrison ration satisfaction for the day just stepped,
    // reconstructed from public const state (military_core.h is frozen):
    //   need  = garrison heads * ration_need_per_head (need units, q16 scale),
    //   met   = ration goods the holder consumed today (the
    //           STOCK_CONSUMED intents run_consumption emitted with
    //           source_id = (holder_kind << 32) | holder) * supply yield,
    //           plus ration units still held after consumption (a stocked
    //           garrison that already ate its fill reads 1.0).
    // Ratio = min(1, met / need) in q16. Garrisons are home-cell soldiers, so
    // the lane is per cell, which is what Economy reads. Terrain/consumption
    // multipliers scale need and consumption alike and are omitted.
    // The published set replaces the previous one, so a cell whose garrison
    // disappeared reads 1.0 again. Army lots are not home-cell cohorts in v1 (the soldier
    // cohort stays on its home cell), so only garrison lots are published.
    const int32_t cells_total = core.terrain().cell_count;
    if (cells_total <= 0) return;
    std::vector<int64_t> garrison(static_cast<size_t>(cells_total), 0);
    std::vector<int64_t> met(static_cast<size_t>(cells_total), 0);
    const MilitaryLotStore &lots = core.lots();
    for (size_t i = 0; i < lots.active.size(); ++i) {
        if (!lots.active[i] || lots.count[i] <= 0) continue;
        if (lots.location_kind[i] != MILITARY_LOT_GARRISON) continue;
        const int32_t cell = lots.location[i];
        if (cell < 0 || cell >= cells_total) continue;
        if (garrison[static_cast<size_t>(cell)] == 0) cells.push_back(cell);
        garrison[static_cast<size_t>(cell)] += lots.count[i];
    }
    const MilitaryCatalog &catalog = core.catalog();
    const std::vector<int32_t> &ration_goods = catalog.supply_goods[MILITARY_SUPPLY_RATION];
    const std::vector<int32_t> &ration_yield = catalog.supply_yield_q16[MILITARY_SUPPLY_RATION];
    const auto yield_of = [&](int32_t good) -> int32_t {
        for (size_t g = 0; g < ration_goods.size(); ++g) {
            if (ration_goods[g] != good) continue;
            const int32_t y = g < ration_yield.size() ? ration_yield[g] : MILITARY_Q;
            return y > 0 ? y : MILITARY_Q;
        }
        return 0;
    };
    const auto mul_q = [](int64_t v, int32_t q) { return (v * static_cast<int64_t>(q)) >> 16; };
    for (const MilitaryIntent &intent : intents) {
        if (intent.kind != MILITARY_INTENT_STOCK_CONSUMED) continue;
        if ((intent.source_id >> 32) != MILITARY_LOT_GARRISON) continue;
        const int32_t cell = static_cast<int32_t>(intent.source_id & 0xffffffffu);
        if (cell < 0 || cell >= cells_total || garrison[static_cast<size_t>(cell)] <= 0) continue;
        const int32_t y = yield_of(intent.good);
        if (y <= 0) continue;
        met[static_cast<size_t>(cell)] += mul_q(intent.count, y);
    }
    for (const MilitaryStockRow &row : core.stocks()) {
        if (row.holder_kind != MILITARY_LOT_GARRISON || row.qty <= 0) continue;
        const int32_t cell = row.holder;
        if (cell < 0 || cell >= cells_total || garrison[static_cast<size_t>(cell)] <= 0) continue;
        const int32_t y = yield_of(row.good);
        if (y <= 0) continue;
        met[static_cast<size_t>(cell)] += mul_q(row.qty, y);
    }
    const int32_t per_head = catalog.ration_need_per_head_q16 > 0
        ? catalog.ration_need_per_head_q16 : MILITARY_Q;
    std::sort(cells.begin(), cells.end());
    ratios.reserve(cells.size());
    heads.reserve(cells.size());
    for (const int32_t cell : cells) {
        const size_t c = static_cast<size_t>(cell);
        const int64_t need = mul_q(garrison[c], per_head);
        int64_t ratio = MILITARY_Q;
        if (need > 0) ratio = std::min<int64_t>(MILITARY_Q, (met[c] * MILITARY_Q) / need);
        ratios.push_back(static_cast<int32_t>(std::max<int64_t>(0, ratio)));
        heads.push_back(static_cast<int32_t>(std::min<int64_t>(
            garrison[c], std::numeric_limits<int32_t>::max())));
    }
    // ---- army lanes (contract §2.2) --------------------------------------
    // A deployed formation is not a home-cell cohort: its people sit in an
    // Economy lane keyed by army handle, so the staple/protein satisfaction has
    // to be published per formation. The core already keeps the 3-day EMA of
    // exactly that ratio (run_consumption, sec 10 morale input); no
    // reconstruction is needed here. Garrisons keep the per-cell lane above.
    const MilitaryArmyStore &formations = core.armies();
    for (size_t slot = 0; slot < formations.active.size(); ++slot) {
        if (!formations.active[slot] || formations.cached_headcount[slot] <= 0) continue;
        const uint64_t handle = core.army_handle(static_cast<int32_t>(slot));
        if (handle == 0) continue;
        armies.emplace_back(handle, std::clamp<int32_t>(
            formations.ration_ratio_q16[slot], 0, MILITARY_Q));
    }
}
