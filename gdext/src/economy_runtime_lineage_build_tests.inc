// Included inside EconomyTargetSelectorTests::run, using the same isolated runtime
// and column writers as the spatial selector fixtures. No production test route.
{
    auto fixture = std::make_unique<NativeEconomyRuntime>();
    auto &r = *fixture;
    r._cell_count = 3;
    r._current_day = 10;
    r._build_policy = {1, 15, 300, 200, 30, 15, 40, 70, 30, 40, 20};
    r._building_neighbors.assign(18, -1);
    r._building_neighbors[0] = 1;
    r._building_neighbors[1] = 2;
    r._district_centers = {0};
    r._district_offsets = {0, 3};
    r._district_cells = {0, 1, 2};
    r._district_index = {0, 0, 0};
    r._epoch_cell_district_id = {1, 1, 1};
    r._building_terrain = {29, 2, 2};
    r._building_has_river = {0, 1, 1};
    r._epoch_cell_country = {0, 0, 0};
    r._cell_rain_event_q16 = {0, 0, 0};
    r._epoch_cell_neighbor_distinct_goods = {2, 0, 0};
    r._family_trait_ids = {"i025_pioneer", "i030_floodplain"};
    r._family_effect_keys = {"family.effect.colonial_tribute"};
    r._family_effect_keys.insert(r._family_effect_keys.end(), {"family.effect.crossroads_emporium",
        "family.effect.trade_sparks_industry", "family.effect.expansionism", "family.effect.market_boom"});
    r._family_trait_ids.push_back("i003_manufacturing");
    r._building_landform = {4, 9, 4};
    if (!expect(r.family_trait_origin_gates_allow(1, 0) &&
            !r.family_trait_origin_gates_allow(1, 1) &&
            !r.family_trait_origin_gates_allow(1, -1),
            "floodplain_origin_is_terrain_not_delta", error)) return false;
    const auto &keys = r._family_effect_keys;
    if (!expect(r.build_affinity(0, keys[2], {}, {}, {1}) == 100 &&
            r.build_affinity(0, keys[0], {}, {}, {3}) == 100,
            "draft_own_effect_is_not_another_house", error)) return false;
    if (!expect(r.build_affinity(0, keys[2], {}, {}, {4}) == 130,
            "draft_trade_throughput_feeds_arrivals", error)) return false;
    auto &houses = r.families_store();
    auto &branches = r.family_influences();
    auto add = [&](int cell) {
        const int f = houses.allocate();
        const int b = branches.allocate();
        houses.stable_id.write_scalar(f, 100 + f, r.market_mutation_sink());
        houses.origin_cell.write_scalar(f, cell, r.market_mutation_sink());
        houses.home_cell.write_scalar(f, cell, r.market_mutation_sink());
        branches.family_handle.write_scalar(b, houses.handle_for_index(f), r.market_mutation_sink());
        branches.cell.write_scalar(b, cell, r.market_mutation_sink());
        branches.stable_id.write_scalar(b, 200 + b, r.market_mutation_sink());
        branches.prestige_level.write_scalar(b, 1, r.market_mutation_sink());
        return b;
    };
    int instance = 0;
    auto bind = [&](int b, const char *key) {
        r.add_family_effect_binding({branches.handle_for_index(b), key, 65536, ++instance});
    };
    const int buyer = add(0);
    const auto handle = branches.family_handle[buyer];
    bind(buyer, "family.effect.trade_sparks_industry");
    bind(buyer, "family.effect.crossroads_emporium");
    r.record_family_synergy_trade_arrived(0, r.index_trade_branches());
    if (!expect(r._family_flywheel_states.size() == 1 && r._family_flywheel_states[0].accumulator == 1,
            "loom_self_excluded", error)) return false;
    const int peer = add(0);
    bind(peer, "family.effect.crossroads_emporium");
    bind(add(0), "family.effect.crossroads_emporium");
    if (!expect(r.build_affinity(0, keys[2], {}, {}, {}) == 170 &&
            r.build_affinity(1, keys[2], {}, {}, {}) == 100,
            "draft_existing_local_partner_only_once", error)) return false;
    const int distant = add(2);
    bind(distant, "family.effect.trade_sparks_industry");
    const auto arrivals = r.index_trade_branches();
    for (int i = 0; i < 8; ++i) r.record_family_synergy_trade_arrived(0, arrivals);
    if (!expect(r._family_flywheel_states.size() == 1 && arrivals.at(2).front() == distant,
            "loom_other_city_not_credited", error)) return false;
    if (!expect(r._family_flywheel_states[0].active_stacks == 1 &&
            r._family_flywheel_states[0].accumulator == 2 && r._family_flywheel_states[0].expiry_day == 100,
            "loom_single_provider_remainder", error)) return false;
    r._epoch_cell_neighbor_distinct_goods[0] = 1;
    r.record_family_synergy_trade_arrived(0, r.index_trade_branches());
    if (!expect(r._family_flywheel_states[0].accumulator == 3, "loom_road_lost", error)) return false;
    r.family_trait_rolls().push_back({handle, 2, 65536, 1});
    if (!expect(r.build_affinity(0, keys[2], {2}, {}, {}) == 130,
            "draft_inactive_road_no_partner_weight", error)) return false;
    NativeEconomyRuntime::BuildingGroup factory;
    factory.cell = 0;
    factory.type_id = 0;
    factory.count = 1;
    r.append_building_group(factory);
    r._building_cell_offsets = {0, 1, 1, 1};
    r._building_economic_sectors = {2};
    if (!expect(r.build_affinity(0, keys[2], {2}, {}, {}) == 170 &&
            r.build_affinity(0, keys[2], {2}, {1}, {}) == 130,
            "draft_factory_trait_and_repeat", error)) return false;
    for (int i = 0; i < 12; ++i) r.record_family_synergy_trade_arrived(0, arrivals);
    if (!expect(r._family_flywheel_states[0].active_stacks == 2 &&
            r._family_flywheel_states[0].expiry_day == 115,
            "loom_factory_trait_shared_expiry", error)) return false;
    const godot::Dictionary view = r.family_build_view(0, 0, buyer);
    const godot::Array effects = view["rows"];
    const godot::Dictionary manufacturing = effects[0];
    if (!expect(int64_t(manufacturing.get("stack_contribution_bp", 0)) == 20000 &&
            int64_t(manufacturing.get("workshop_days", 0)) == 15 &&
            int64_t(manufacturing.get("duration_days", 0)) == 105,
            "loom_bound_stack_contribution_and_refresh", error)) return false;
    r.family_trait_rolls().pop_back();
    bind(buyer, "family.effect.valley_farm");
    bind(add(1), "family.effect.shared_water");
    bind(add(2), "family.effect.shared_water");
    r.family_trait_rolls().push_back({handle, 0, 65536, 1});
    r.family_trait_rolls().push_back({handle, 1, 65536, 1});
    auto agriculture = [&]() { r.rebuild_family_policy_scalars(); return r._epoch_cell_sector_output_factor_q16[0]; };
    if (!expect(agriculture() == 65536 + 1311, "valley_dry_skill", error)) return false;
    r._cell_rain_event_q16 = {0, 65536, 65536};
    if (!expect(agriculture() == 65536 + 3277, "valley_once_per_cell", error)) return false;
    int32_t source_cell = -1;
    if (!expect(r.build_water_partner(0, handle, &source_cell) != 0 && source_cell == 1,
            "valley_provider_cell_matches_active_source", error)) return false;
    std::vector<int32_t> providers;
    if (!expect(r.build_water_partner(0, handle, nullptr, &providers) != 0 &&
            providers == std::vector<int32_t>{1, 2}, "all_active_water_sources_one_bonus", error)) return false;
    r._epoch_cell_country[1] = 1;
    r._building_has_river[2] = 0;
    if (!expect(agriculture() == 65536 + 1311, "valley_border_and_river", error)) return false;
    if (!expect(!r.build_water_partner(0, handle, &source_cell) && source_cell == -1,
            "valley_no_stale_source_after_loss", error)) return false;
    r._building_terrain[0] = 2;
    if (!expect(agriculture() == 65536, "valley_plain_required", error)) return false;
    r.set_family_founding_effects(100, {0});
    bind(peer, "family.effect.expansionism");
    const auto projection = r.tribute_projection(buyer, 0, true);
    if (!expect(int64_t(projection.get("duration_days", 0)) == 285 &&
            int64_t(projection.get("provider_cell", -1)) == 0 &&
            int64_t(r.tribute_projection(buyer, 2, true).get("duration_days", 0)) == 255 &&
            r.tribute_projection(buyer, 0, false).is_empty(), "tribute_origin_not_destination", error)) return false;
    r.record_family_synergy_colonial_tribute(handle, 1, -1);
    if (!expect(r._family_flywheel_states.size() == 2 && r._family_flywheel_states[1].expiry_day == 250,
            "tribute_promotion_base_only", error)) return false;
    r.record_family_synergy_colonial_tribute(handle, 1, 0);
    r.record_family_synergy_colonial_tribute(handle, 1, -1);
    if (!expect(r._family_flywheel_states[1].expiry_day == 295 && r._family_flywheel_states[1].active_stacks == 3,
            "tribute_claim_and_no_shortening", error)) return false;
}
