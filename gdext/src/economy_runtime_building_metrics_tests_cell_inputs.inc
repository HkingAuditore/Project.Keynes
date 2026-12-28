    // Non-intervention adds one review per two cycles, never to mixed economies.
    {
        auto instance = std::make_unique<NativeEconomyRuntime>();
        auto &review = *instance;
        review._cell_count = 702;
        review._epoch_cell_country.assign(702, 0);
        review._epoch_cell_country[317] = 1;
        review._locked_market_cycle_days = 5;
        review._locked_investment_cycle_days = 30;
        // Freeze the private ban separately from treasury capability, as in
        // the epoch capture. Include a blocked country without treasury powers.
        review._epoch_country_blocks_private_investment = {0, 1, 0};
        review._epoch_country_political_regime_capabilities = {UINT32_MAX, 0, 0};
        review._epoch_cell_country[12] = 2;
        int mixed = 0, private_led = 0;
        for (int day = 1; day <= 60; ++day) {
            mixed += review.cell_due_investment_review(13, day);
            private_led += review.cell_due_investment_review(12, day);
        }
        if (mixed != 2 || private_led != 3 || review.laissez_faire(317) ||
            review.laissez_faire(-1) || review.laissez_faire(702)) {
            error = "investment_law_review_cadence_invalid";
            return false;
        }
    }
    // Demand is addressed by cell even when several cells share one market.
    // Only touched cells should pay for a row of goods, including after reuse.
    {
        auto demand = std::make_unique<NativeEconomyRuntime>();
        demand->_cell_count = 16384;
        demand->market_store().market_count = 1;
        demand->market_store().good_count = 90;
        demand->_startup_demand_runtime_mode = 1;
        demand->begin_startup_demand_generation();
        demand->record_startup_demand(16383, 89, 4);
        demand->record_startup_demand(1, 0, 7);
        demand->record_startup_demand(1, 0, 6);
        demand->record_startup_demand(16383, 89, 8);
        demand->record_startup_demand(5, 0, 0);
        demand->record_startup_demand(1, 90, 9);
        demand->record_startup_demand(16384, 0, 9);
        const std::vector<uint64_t> keys = {(16383ULL << 32) | 89, 1ULL << 32};
        if (demand->_startup_demand_touched_keys != keys ||
            demand->startup_demand_for(16383, 89) != 8 ||
            demand->startup_demand_for(1, 0) != 7 ||
            demand->startup_demand_for(1, 89) != 0 ||
            demand->startup_demand_for(0, 0) != 0 ||
            demand->_startup_demand_values.size() > 2 * 90) {
            error = "startup_demand_sparse_max_and_order";
            return false;
        }
        demand->begin_startup_demand_generation();
        demand->record_startup_demand(1, 1, 3);
        if (demand->startup_demand_for(16383, 89) != 0 ||
            demand->startup_demand_for(1, 89) != 0 ||
            demand->startup_demand_for(1, 0) != 0 ||
            demand->startup_demand_for(1, 1) != 3 ||
            demand->_startup_demand_touched_keys.size() != 1) {
            error = "startup_demand_generation_reused_previous_row";
            return false;
        }
    }
    auto runtime = std::make_unique<NativeEconomyRuntime>();
    auto &rt = *runtime;
    rt._cell_count = 4;
    rt._building_upgrade_family_ids = {"complete", "missing", "single", "high"};
    rt._building_upgrade_family_indices = {0, 0, 0, 1, 1, 2, 2, 3, 3};
    rt._building_upgrade_tiers = {0, 1, 1, 0, 2, 0, 0, 0, 31};
    rt.rebuild_building_upgrade_requirements();
    // Cell 0: complete chain plus a duplicate tier, and an incomplete chain.
    // Cell 1: two types of the same tier must NOT count as a complete chain.
    // Cell 2: tier 31 must survive the unsigned bit mask. Cell 3 is empty.
    const int32_t types[] = {0, 1, 2, 3, 5, 6, 7, 8};
    const int32_t cells[] = {0, 0, 0, 0, 1, 1, 2, 2};
    for (size_t i = 0; i < 8; ++i) {
        NativeEconomyRuntime::BuildingGroup group;
        group.cell = cells[i];
        group.type_id = types[i];
        group.count = 1;
        rt.append_building_group(group);
    }
    rt._building_cell_offsets = {0, 4, 6, 8, 8};
    // X8 must notice changes with unchanged row counts, including a directed
    // neighbour edge and the last producer of a good disappearing.
    {
        auto fixture = std::make_unique<NativeEconomyRuntime>();
        auto &goods = *fixture;
        goods._configured = true;
        goods._cell_count = 3;
        goods._building_types.resize(2);
        goods._building_outputs = {{0, 1}, {1, 1}};
        for (int i = 0; i < 2; ++i) {
            goods._building_types[i].output_begin = i;
            goods._building_types[i].output_count = 1;
            NativeEconomyRuntime::BuildingGroup group;
            group.cell = i;
            group.type_id = i;
            group.count = 1;
            group.last_output = 10;
            goods.append_building_group(group);
        }
        goods.rebuild_building_cell_offsets();
        std::vector<int32_t> topology(18, -1);
        auto set_district = [&](const std::vector<int32_t> &members) {
            goods._district_centers = {0};
            goods._district_offsets = {0, static_cast<int32_t>(members.size())};
            goods._district_cells = members;
            goods._district_index.assign(3, -1);
            goods._epoch_cell_district_id.assign(3, 0);
            for (int32_t mc : members) {
                goods._district_index[mc] = 0;
                goods._epoch_cell_district_id[mc] = 1;
            }
        };
        set_district({0, 1, 2});
        auto sample = [&](int day, const std::vector<int32_t> &expected, int rebuilds) {
            if (!goods.capture_building_context(day, nullptr, nullptr, nullptr, nullptr,
                    nullptr, nullptr, topology.data(), {}, {}, 3, error)) return false;
            goods.refresh_neighbor_distinct_goods_metrics();
            return goods._epoch_cell_neighbor_distinct_goods == expected &&
                goods._neighbor_distinct_goods_rebuilds.load() == rebuilds;
        };
        if (!sample(0, {1, 1, 2}, 1)) { error = "neighbor_goods_initial"; return false; }
        goods.building_at(0).last_output = 15;
        if (!sample(1, {1, 1, 2}, 1)) { error = "neighbor_goods_idle"; return false; }
        goods.building_at(0).last_output = 0;
        if (!sample(2, {1, 0, 1}, 2)) { error = "neighbor_goods_output_removed"; return false; }
        set_district({0, 2});
        if (!sample(3, {0, 0, 0}, 3)) { error = "neighbor_goods_topology_changed"; return false; }
        goods.building_at(0).last_output = 5;
        if (!sample(4, {0, 0, 1}, 4)) { error = "neighbor_goods_output_restored"; return false; }
        set_district({0, 1, 2});
        if (!sample(5, {1, 1, 2}, 5)) { error = "neighbor_goods_topology_restored"; return false; }
        goods.building_at(1).cell = 2;
        goods.rebuild_building_cell_offsets();
        if (!sample(6, {1, 2, 1}, 6)) { error = "neighbor_goods_structure_changed"; return false; }
    }
    MetricMask mask;
    mask.set(NativeEconomyRuntime::FAMILY_METRIC_CELL_COMPLETE_CHAIN_COUNT);
    std::array<int64_t, NativeEconomyRuntime::FAMILY_METRIC_COUNT> values{};
    for (int repeat = 0; repeat < 3; ++repeat) {
        for (int cell = 0; cell < 4; ++cell) {
            rt.sample_effect_metrics(cell, values.size(), values.data(), mask);
            const int64_t expected = (cell == 0 || cell == 2) ? 65536 : 0;
            if (values[NativeEconomyRuntime::FAMILY_METRIC_CELL_COMPLETE_CHAIN_COUNT] != expected) {
                error = "building_chain_complete_distinct_and_empty";
                return false;
            }
        }
    }
    if (rt._building_upgrade_catalog_builds != 1 ||
        rt._building_upgrade_catalog_rows != 9) {
        error = "building_chain_sampling_does_not_rebuild_catalog";
        return false;
    }
    // Structural changes use current building rows, not a cached cell answer.
    rt.building_at(1).count = 0;
    rt.building_at(2).count = 0;
    rt.sample_effect_metrics(0, values.size(), values.data(), mask);
    if (values[NativeEconomyRuntime::FAMILY_METRIC_CELL_COMPLETE_CHAIN_COUNT] != 0) {
        error = "building_chain_removed_tier_is_immediately_visible";
        return false;
    }
    rt.reset("building_chain_catalog_reset");
    if (!rt._building_upgrade_required_tiers.empty() ||
        rt._building_upgrade_catalog_builds != 0) {
        error = "building_chain_reset_clears_catalog";
        return false;
    }
    rt._building_upgrade_family_ids = {"replacement"};
    rt._building_upgrade_family_indices = {0, 0};
    rt._building_upgrade_tiers = {2, 3};
    rt.rebuild_building_upgrade_requirements();
    if (rt._building_upgrade_required_tiers != std::vector<uint32_t>{12}) {
        error = "building_chain_new_catalog_replaces_old_tiers";
        return false;
    }

