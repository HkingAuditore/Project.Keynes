#include "runtime_country_pod_selftest_district_radii.inc"

bool RuntimeCountryPodAuthority::self_test(std::string &error) {
    error.clear();
    RuntimeCountryPodCatalog catalog;
    catalog.catalog_hash = 0x43545259504f4433ULL; // CTRY POD3
    catalog.technology_count = 4;
    catalog.technology_words = 1;
    catalog.technology_points_good_id = 0;
    catalog.technology_costs.assign(4, 1);
    catalog.technology_domains = {0, 1, 2, 3};
    catalog.technology_flags.assign(4, 0);
    catalog.technology_effect_required.assign(4, 0);
    catalog.prerequisite_offsets.assign(5, 0);
    catalog.entry_milestone_indices.assign(4, -1);
    catalog.research_condition_offsets.assign(5, 0);
    catalog.reveal_condition_offsets.assign(5, 0);
    catalog.research_conditions_complete = true;
    catalog.political_regime_ids = {"local_council", "early_clan"};
    catalog.political_regime_capability_bits = {0u, CountryApi::CAP_TREASURY_CONSTRUCTION};
    catalog.political_regime_catalog_hash = 1;

    RuntimeCountryPodSnapshot state;
    state.session_epoch = 1;
    state.generation = 1;
    state.committed_day = -1;
    state.last_research_day = -1;
    state.catalog_hash = catalog.catalog_hash;
    state.cell_count = 4;
    state.country_count = 2;
    state.technology_words = 1;
    state.technology_count = 4;
    state.good_count = 1;
    state.profession_count = 1;
    state.building_type_count = 1;
    state.country_stable_ids = {"alpha", "beta"};
    state.country_display_names = {"Alpha", "Beta"};
    state.research_signal_words = 0;
    state.research_signal_count = 0;
    state.bootstrapped = true;
    state.research_active_index_valid = true;
    state.country_active = {1, 1};
    state.country_generation = {1, 1};
    state.country_state_version = {0, 0};
    state.country_political_regime_ids = {0, 0};
    state.country_political_regime_capabilities = {0u, 0u};
    state.research_active_country_slots = {0, 1};
    state.territory_count = {2, 2};
    state.country_cash = {0, 0};
    state.country_goods = {0, 0};
    state.cell_country_slot = {0, 0, 1, 1};
    state.territory_offsets = {0, 2, 4};
    state.territory_cells = {0, 1, 2, 3};
    state.country_technologies = {0, 0};
    state.country_discovered = {15, 15};
    state.country_pending_technologies = {0, 0};
    state.research_signal_evidence_offsets = {0, 0, 0};
    state.research_queues.assign(2 * 4 * COUNTRY_QUEUE_SLOTS, -1);
    state.research_queue_lengths.assign(2 * 4, 0);
    state.research_weights_bp.assign(2 * 4, 2500);
    state.research_auto_purchase = {0, 0};
    state.research_deferred_points = {0, 0};
    state.research_progress.assign(2 * 4, 0);
    state.research_cost_factor = {1.0, 1.0};
    state.research_efficiency.assign(2 * 4, 1.0);
    state.research_peer_flags.assign(2 * 4, 0);
    state.research_purchased_total = {0, 0};
    state.research_consumed_total = {0, 0};
    state.research_progress_total = {0, 0};
    state.research_completed_total = {0, 0};
    state.is_water = {0, 0, 0, 0};
    state.country_district_limits = {1, 1};
    state.country_district_radii = {10, 10};

    // A kingdom save still carries the pre-research cap. Two committed +2
    // modifiers must admit seats 4..7 on the first day, but refuse seat 8.
    {
        auto kingdom = state;
        auto rules = catalog;
        rules.technology_era_milestone_indices = {-1, -1, 2};
        kingdom.country_technologies[0] = 1u << 2;
        kingdom.country_district_limits = {3, 1};
        kingdom.cell_count = 9;
        kingdom.is_water.assign(9, 0);
        kingdom.cell_country_slot = {0,0,0,0,0,0,0,0,1};
        kingdom.territory_count = {8, 1};
        kingdom.territory_offsets = {0, 8, 9};
        kingdom.territory_cells = {0,1,2,3,4,5,6,7,8};
        kingdom.capital_cell = {0, 8};
        kingdom.next_admin_district_id = 4;
        for (int cell = 0; cell < 3; ++cell) {
            auto &seat = kingdom.admin_districts.emplace_back();
            seat.country_slot = 0;
            seat.district_id = cell + 1;
            seat.center_cell = cell;
        }
        RuntimeCountryPodAuthority districts;
        RuntimeCountryPodPlan day;
        if (!districts.bootstrap(kingdom, rules, error)) return false;
        for (int cell = 3; cell < 8; ++cell) {
            RuntimeCountryCommand add;
            add.request_id = 7000 + cell;
            add.sequence = cell;
            add.effective_day = add.requested_day = 0;
            add.target_handle = uint64_t{1} << 32u;
            add.opcode = CountryApi::COMMAND_ADD_ADMIN_DISTRICT;
            add.cell = cell;
            if (!districts.queue_command(add, error)) return false;
        }
        if (districts.plan_day(0, 1, day, error, nullptr, {4.0}) ||
            error != "country_district_bonus_shape_mismatch") return false;
        if (!districts.plan_day(0, 1, day, error, nullptr, {4.0, 0.0}) ||
            day.next_state.country_district_limits != std::vector<int32_t>{7, 1} ||
            day.next_state.admin_districts.size() != 7 ||
            day.rejected_admin_districts.size() != 1 ||
            day.rejected_admin_districts.front().command.cell != 7 ||
            day.rejected_admin_districts.front().reason != "country_admin_district_limit_reached") {
            error = "country_district_bonus_seats_" + std::to_string(day.next_state.admin_districts.size());
            return false;
        }
    }

    // A newly founded country can start research before any modifier refresh.
    // Existing countries keep their bonuses, while the new lanes are neutral.
    {
        auto founded = state;
        founded.research_signal_cell_offsets = {0, 0, 0};
        founded.research_cost_factor[0] = 1.25;
        founded.research_efficiency[0] = 1.5;
        RuntimeCountryCommand create{};
        create.opcode = 1;
        create.cell = 1;
        create.stable_id[0] = 'c';
        create.display_name[0] = 'C';
        RuntimeCountryPodPlan creation;
        if (!country_core_apply_command(founded, catalog, create, creation, error) ||
            founded.country_count != 3 ||
            founded.research_cost_factor != std::vector<double>{1.25, 1.0, 1.0} ||
            founded.research_efficiency.size() != 3 * RUNTIME_COUNTRY_RESEARCH_DOMAIN_COUNT ||
            founded.research_efficiency[0] != 1.5 ||
            !std::all_of(founded.research_efficiency.begin() + 1,
                         founded.research_efficiency.end(), [](double v) { return v == 1.0; })) {
            error = "country_pod_self_test_creation_research_lanes:" + error;
            return false;
        }
    }

    // A legacy save establishes its missing processed radius without claiming
    // on that first day, even when another existing country legitimately grows.
    {
        RuntimeCountryPodCatalog radius_catalog = catalog;
        constexpr int32_t radius_cell_count = 10;
        radius_catalog.district_topology_cell_count = radius_cell_count;
        radius_catalog.district_topology_neighbors.assign(
            static_cast<size_t>(radius_cell_count) * 6u, -1);
        radius_catalog.district_topology_is_land.assign(
            static_cast<size_t>(radius_cell_count), 1u);
        radius_catalog.district_topology_land_cost.assign(
            static_cast<size_t>(radius_cell_count), kTerrainCostScale);
        radius_catalog.district_topology_has_river.assign(
            static_cast<size_t>(radius_cell_count), 0u);
        radius_catalog.district_topology_water_class.assign(
            static_cast<size_t>(radius_cell_count), 0u);
        radius_catalog.district_topology_canal_mask.assign(
            static_cast<size_t>(radius_cell_count), 0u);
        for (int32_t cell = 0; cell < radius_cell_count; ++cell) {
            if (cell + 1 < radius_cell_count) {
                radius_catalog.district_topology_neighbors[
                    static_cast<size_t>(cell) * 6u] = cell + 1;
            }
            if (cell > 0) {
                radius_catalog.district_topology_neighbors[
                    static_cast<size_t>(cell) * 6u + 3u] = cell - 1;
            }
        }

        RuntimeCountryPodSnapshot legacy_radius = state;
        legacy_radius.cell_count = radius_cell_count;
        legacy_radius.is_water.assign(radius_cell_count, 0u);
        legacy_radius.cell_country_slot.resize(radius_cell_count);
        for (int32_t cell = 0; cell < radius_cell_count; ++cell) {
            legacy_radius.cell_country_slot[static_cast<size_t>(cell)] =
                cell < 5 ? 0 : 1;
        }
        legacy_radius.territory_count = {5, 5};
        legacy_radius.territory_offsets = {0, 5, 10};
        legacy_radius.territory_cells = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9};
        legacy_radius.capital_cell = {0, 5};
        legacy_radius.admin_districts.clear();
        for (int32_t slot = 0; slot < 2; ++slot) {
            auto &district = legacy_radius.admin_districts.emplace_back();
            district.district_id = slot + 1;
            district.country_slot = slot;
            district.center_cell = slot * 5;
        }
        legacy_radius.next_admin_district_id = 3;
        legacy_radius.cell_district_id.assign(radius_cell_count, -1);
        legacy_radius.cell_district_id[0] = 1;
        legacy_radius.cell_district_id[5] = 2;
        legacy_radius.country_district_radii = {25, 25};
        legacy_radius.country_district_processed_radii.clear();

        RuntimeCountryPodAuthority radius_authority;
        RuntimeCountryPodPlan radius_plan;
        if (!radius_authority.bootstrap(
                legacy_radius, radius_catalog, error)) {
            error = "country_pod_self_test_radius_baseline_bootstrap:" + error;
            return false;
        }
        radius_authority._state.country_district_processed_radii = {0, 25};
        if (!radius_authority.plan_day(
                0, 1, radius_plan, error, nullptr, {}, {5.0, 5.0})) {
            error = "country_pod_self_test_radius_baseline_plan:" + error;
            return false;
        }
        if (!radius_authority.commit_day(radius_plan, {}, error)) {
            error = "country_pod_self_test_radius_baseline_commit:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot radius_committed;
        if (!radius_authority.snapshot(radius_committed, error) ||
            radius_committed.cell_district_id[1] != -1 ||
            radius_committed.cell_district_id[6] != 2 ||
            radius_committed.cell_district_id[7] != 2 ||
            radius_committed.cell_district_id[8] != 2 ||
            radius_committed.cell_district_id[9] != -1) {
            error = "country_pod_self_test_radius_baseline_claimed_legacy_country";
            return false;
        }
    }

    // A command can observe a temporary shrink below a sticky member's reach.
    // Same-day research raises the final radius enough for that member to stay.
    {
        RuntimeCountryPodCatalog shrink_catalog = catalog;
        shrink_catalog.technology_costs = {0, 1, 1, 1};
        shrink_catalog.technology_era_milestone_indices = {-1, 0};
        constexpr int32_t shrink_cell_count = 8;
        shrink_catalog.district_topology_cell_count = shrink_cell_count;
        shrink_catalog.district_topology_neighbors.assign(
            static_cast<size_t>(shrink_cell_count) * 6u, -1);
        shrink_catalog.district_topology_is_land.assign(
            static_cast<size_t>(shrink_cell_count), 1u);
        shrink_catalog.district_topology_land_cost.assign(
            static_cast<size_t>(shrink_cell_count), kTerrainCostScale);
        shrink_catalog.district_topology_has_river.assign(
            static_cast<size_t>(shrink_cell_count), 0u);
        shrink_catalog.district_topology_water_class.assign(
            static_cast<size_t>(shrink_cell_count), 0u);
        shrink_catalog.district_topology_canal_mask.assign(
            static_cast<size_t>(shrink_cell_count), 0u);
        for (int32_t cell = 0; cell < shrink_cell_count; ++cell) {
            if (cell + 1 < shrink_cell_count) {
                shrink_catalog.district_topology_neighbors[
                    static_cast<size_t>(cell) * 6u] = cell + 1;
            }
            if (cell > 0) {
                shrink_catalog.district_topology_neighbors[
                    static_cast<size_t>(cell) * 6u + 3u] = cell - 1;
            }
        }

        RuntimeCountryPodSnapshot shrink_state = state;
        shrink_state.cell_count = shrink_cell_count;
        shrink_state.is_water.assign(shrink_cell_count, 0u);
        shrink_state.cell_country_slot.resize(shrink_cell_count);
        for (int32_t cell = 0; cell < shrink_cell_count; ++cell) {
            shrink_state.cell_country_slot[static_cast<size_t>(cell)] =
                cell < 7 ? 0 : 1;
        }
        shrink_state.territory_count = {7, 1};
        shrink_state.territory_offsets = {0, 7, 8};
        shrink_state.territory_cells = {0, 1, 2, 3, 4, 5, 6, 7};
        shrink_state.capital_cell = {0, 7};
        shrink_state.admin_districts.clear();
        for (int32_t slot = 0; slot < 2; ++slot) {
            auto &district = shrink_state.admin_districts.emplace_back();
            district.district_id = slot + 1;
            district.country_slot = slot;
            district.center_cell = slot == 0 ? 0 : 7;
        }
        shrink_state.next_admin_district_id = 3;
        shrink_state.cell_district_id.assign(shrink_cell_count, -1);
        shrink_state.cell_district_id[0] = 1;
        shrink_state.cell_district_id[3] = 1;
        shrink_state.cell_district_id[7] = 2;
        shrink_state.cell_district_override = {{3, 1}};
        shrink_state.country_district_limits = {1, 1};
        shrink_state.country_district_radii = {40, 25};
        shrink_state.country_district_processed_radii = {40, 25};
        shrink_state.research_queues.assign(
            2 * 4 * COUNTRY_QUEUE_SLOTS, -1);
        shrink_state.research_queue_lengths.assign(2 * 4, 0);
        shrink_state.research_queues[0] = 0;
        shrink_state.research_queue_lengths[0] = 1;
        shrink_state.country_goods = {4, 0};
        shrink_state.country_technologies = {0, 0};
        shrink_state.country_pending_technologies = {0, 0};
        shrink_state.last_research_day = -1;

        RuntimeCountryPodAuthority shrink_authority;
        RuntimeCountryPodPlan shrink_plan;
        if (!shrink_authority.bootstrap(
                shrink_state, shrink_catalog, error)) {
            error = "country_pod_self_test_same_day_shrink_bootstrap:" +
                error;
            return false;
        }
        RuntimeCountryCommand release{};
        release.request_id = 8130;
        release.sequence = 1;
        release.effective_day = release.requested_day = 0;
        release.target_handle = uint64_t{1} << 32u;
        release.opcode =
            CountryApi::COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT;
        release.cell = 2;
        if (!shrink_authority.queue_command(release, error) ||
            !shrink_authority.plan_day(
                0, 1, shrink_plan, error, nullptr, {0.0, 0.0},
                {0.0, 0.0}) ||
            !shrink_authority.commit_day(shrink_plan, {}, error)) {
            error = "country_pod_self_test_same_day_shrink_plan:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot shrunk;
        if (!shrink_authority.snapshot(shrunk, error) ||
            !shrink_plan.rejected_admin_districts.empty() ||
            (shrunk.country_technologies[0] & 1u) == 0 ||
            shrunk.cell_district_id[2] != -1 ||
            shrunk.cell_district_id[3] != 1 ||
            shrunk.country_district_processed_radii !=
                std::vector<int32_t>({35, 25})) {
            error =
                "country_pod_self_test_same_day_shrink_pruned_member:" +
                error;
            return false;
        }
    }

    // A country founded during the day extends the frozen neutral modifier
    // slice instead of rejecting the commit with a pre-create vector shape.
    {
        RuntimeCountryPodCatalog create_catalog = catalog;
        create_catalog.technology_era_milestone_indices = {-1, 2};
        RuntimeCountryPodSnapshot create_state = state;
        create_state.country_technologies[0] = uint64_t{1} << 2u;
        create_state.country_district_processed_radii = {25, 25};
        RuntimeCountryPodAuthority create_authority;
        RuntimeCountryPodPlan create_plan;
        if (!create_authority.bootstrap(
                create_state, create_catalog, error)) {
            return false;
        }
        RuntimeCountryCommand create{};
        create.request_id = 8801;
        create.sequence = 1;
        create.effective_day = create.requested_day = 0;
        create.opcode = CountryApi::COMMAND_CREATE_COUNTRY;
        create.cell = 1;
        create.stable_id[0] = 'c';
        create.display_name[0] = 'C';
        if (!create_authority.queue_command(create, error) ||
            !create_authority.plan_day(
                0, 1, create_plan, error, nullptr, {1.0, 2.0},
                {5.0, 5.0}) ||
            create_plan.next_state.country_count != 3u ||
            !create_authority.commit_day(create_plan, {}, error)) {
            error = "country_pod_self_test_create_radius_commit:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot created;
        if (!create_authority.snapshot(created, error) ||
            created.country_district_radii !=
                std::vector<int32_t>({40, 30, 35}) ||
            created.country_district_processed_radii !=
                std::vector<int32_t>({40, 30, 35})) {
            error = "country_pod_self_test_create_radius_mismatch";
            return false;
        }
    }

    // Eligibility comes from the compiled condition, including alternatives.
    // Its compatibility prerequisite CSR must not impose an extra ALL gate.
    RuntimeCountryPodCatalog route_catalog = catalog;
    route_catalog.prerequisite_offsets = {0, 1, 1, 1, 1};
    route_catalog.prerequisites = {1};
    route_catalog.research_condition_offsets = {0, 3, 3, 3, 3};
    route_catalog.research_condition_ops = {1, 1, 11};
    route_catalog.research_condition_refs = {1, 2, 2};
    route_catalog.research_condition_values = {0, 0, 0};
    RuntimeCountryPodSnapshot route_state = state;
    route_state.country_technologies[0] = uint64_t{1} << 2u;
    route_state.country_goods[0] = 1;
    RuntimeCountryCommand enqueue;
    enqueue.request_id = 9001;
    enqueue.sequence = 1;
    enqueue.effective_day = 0;
    enqueue.requested_day = 0;
    enqueue.target_handle = uint64_t{1} << 32u;
    enqueue.opcode = 6;
    enqueue.aux = 0;
    enqueue.domain = 0;
    enqueue.position = -1;
    RuntimeCountryPodAuthority route_authority;
    RuntimeCountryPodPlan route_plan;
    if (!route_authority.bootstrap(route_state, route_catalog, error) ||
        !route_authority.queue_command(enqueue, error) ||
        !route_authority.plan_day(0, 1, route_plan, error) ||
        route_plan.next_state.research_consumed_total[0] != 1 ||
        (route_plan.next_state.country_technologies[0] & 1u) == 0) {
        error = "country_pod_self_test_alternative_route_blocked:" + error;
        return false;
    }
    RuntimeCountryPodCatalog milestone_catalog = catalog;
    milestone_catalog.technology_flags[0] = 2;
    for (int32_t carrier = 0; carrier < 4; ++carrier) {
        RuntimeCountryPodAuthority milestone_authority;
        RuntimeCountryPodPlan milestone_plan;
        enqueue.domain = carrier;
        if (!milestone_authority.bootstrap(state, milestone_catalog, error) ||
            !milestone_authority.queue_command(enqueue, error) ||
            !milestone_authority.plan_day(0, 1, milestone_plan, error) ||
            milestone_plan.next_state.research_queue_lengths[
                static_cast<size_t>(carrier)] != 1) {
            error = "country_pod_self_test_milestone_carrier_rejected:" + error;
            return false;
        }
    }
    RuntimeCountryPodAuthority wrong_domain_authority;
    RuntimeCountryPodPlan wrong_domain_plan;
    if (!wrong_domain_authority.bootstrap(state, catalog, error) ||
        !wrong_domain_authority.queue_command(enqueue, error)) return false;
    if (wrong_domain_authority.plan_day(0, 1, wrong_domain_plan, error) ||
        error != "country_research_domain_mismatch") {
        error = "country_pod_self_test_ordinary_wrong_domain_accepted";
        return false;
    }

    RuntimeCountryPodAuthority authority;
    if (!authority.bootstrap(state, catalog, error)) return false;
    RuntimeCountryPodSnapshot malformed = state;
    malformed.territory_offsets[1] = 4;
    RuntimeCountryPodAuthority malformed_authority;
    if (malformed_authority.bootstrap(malformed, catalog, error)) {
        error = "country_pod_self_test_malformed_snapshot_accepted";
        return false;
    }
    RuntimeCountryCommand transfer;
    transfer.request_id = 1;
    transfer.producer_id = 2;
    transfer.sequence = 1;
    transfer.requested_day = 0;
    transfer.effective_day = 0;
    transfer.opcode = 3;
    transfer.target_handle = (uint64_t{1} << 32u) | 1u;
    transfer.cell = 0;
    if (!authority.queue_command(transfer, error)) return false;
    RuntimeCountryPodPlan plan;
    if (!authority.plan_day(0, 1, plan, error) ||
        !authority.commit_day(plan, {}, error)) return false;
    RuntimeCountryPodSnapshot committed;
    if (!authority.snapshot(committed, error) || committed.committed_day != 0 ||
        committed.cell_country_slot[0] != 1 ||
        committed.territory_offsets != std::vector<int32_t>({0, 1, 4})) {
        error = "country_pod_self_test_commit_failed";
        return false;
    }
    RuntimeCountryCommand stale = transfer;
    stale.request_id = 2;
    stale.sequence = 2;
    stale.requested_day = 0;
    stale.effective_day = 0;
    stale.observed_generation = 999;
    RuntimeCountryPodAuthority stale_authority;
    if (!stale_authority.bootstrap(state, catalog, error) ||
        !stale_authority.queue_command(stale, error)) return false;
    RuntimeCountryPodPlan stale_plan;
    if (stale_authority.plan_day(0, 1, stale_plan, error) ||
        error != "stale_command_generation") {
        error = "country_pod_self_test_stale_generation_not_rejected";
        return false;
    }
    RuntimeCountryPodCatalog reveal_catalog = catalog;
    reveal_catalog.reveal_condition_offsets = {0, 1, 1, 1, 1};
    reveal_catalog.reveal_condition_ops = {2};
    reveal_catalog.reveal_condition_refs = {0};
    reveal_catalog.reveal_condition_values = {0};
    RuntimeCountryPodSnapshot reveal_state = state;
    reveal_state.country_discovered = {14, 15};
    reveal_state.research_signal_count = 1;
    reveal_state.research_signal_words = 1;
    reveal_state.country_research_signals = {0, 0};
    reveal_state.research_signal_cell_offsets = {0, 0, 0};
    RuntimeCountryPodAuthority reveal_authority;
    if (!reveal_authority.bootstrap(reveal_state, reveal_catalog, error))
        return false;
    RuntimeCountryCommand discover_signal;
    discover_signal.request_id = 3;
    discover_signal.producer_id = 2;
    discover_signal.sequence = 3;
    discover_signal.requested_day = 0;
    discover_signal.effective_day = 0;
    discover_signal.opcode = 14;
    discover_signal.target_handle = uint64_t{1} << 32u;
    discover_signal.cell = 0;
    discover_signal.aux = 0;
    if (!reveal_authority.queue_command(discover_signal, error)) return false;
    RuntimeCountryPodPlan reveal_plan;
    if (!reveal_authority.plan_day(0, 1, reveal_plan, error) ||
        !reveal_authority.commit_day(reveal_plan, {}, error))
        return false;
    RuntimeCountryPodSnapshot revealed;
    if (!reveal_authority.snapshot(revealed, error) ||
        (revealed.country_discovered[0] & uint64_t{1}) == 0) {
        error = "country_pod_self_test_signal_reveal_not_applied";
        return false;
    }
    RuntimeCountryPodSaveSection save;
    if (!authority.encode_save(save, error)) return false;
    RuntimeCountryPodAuthority restored;
    if (!restored.restore_save(save, catalog, error) ||
        restored.state_hash() != authority.state_hash()) {
        error = "country_pod_self_test_restore_failed:" + error;
        return false;
    }
    auto malformed_save = save;
    // Negative cumulative administration spend with a valid transport checksum.
    RuntimeCountryPodSnapshot authority_snapshot;
    if (!authority.snapshot(authority_snapshot, error) ||
        authority.pending_command_count() != 0u) return false;
    const size_t checkpoint_tail_bytes =
        4u + authority_snapshot.cell_admin_manual_release.size() * 8u +
        4u + authority_snapshot.country_district_processed_radii.size() * 4u;
    const size_t admin_cash_last =
        malformed_save.payload.size() - 4u - checkpoint_tail_bytes - 8u - 1u;
    malformed_save.payload[admin_cash_last] = 0xff;
    malformed_save.descriptor.checksum = checksum(malformed_save.payload.data(), malformed_save.payload.size());
    if (restored.restore_save(malformed_save, catalog, error) || error != "country_section_administration_invalid" ||
        restored.state_hash() != authority.state_hash()) {
        error = "country_pod_self_test_invalid_administration_accepted";
        return false;
    }
    save.payload.back() ^= 1u;
    if (restored.restore_save(save, catalog, error) ||
        restored.state_hash() != authority.state_hash()) {
        error = "country_pod_self_test_restore_not_transactional";
        return false;
    }

    if (!country_pod_radius_checkpoint_self_test(catalog, state, error)) {
        return false;
    }

    RuntimeCountryPodCatalog research_catalog = catalog;
    research_catalog.technology_effect_required.assign(4, 0);
    research_catalog.technology_effect_required[0] = 1;
    research_catalog.technology_flags[0] |= 2;
    RuntimeCountryPodSnapshot research_state = state;
    research_state.country_goods = {1, 0};
    research_state.research_queues.assign(2 * 4 * COUNTRY_QUEUE_SLOTS, -1);
    research_state.research_queue_lengths.assign(2 * 4, 0);
    research_state.research_queues[0] = 0;
    research_state.research_queue_lengths[0] = 1;
    research_state.research_weights_bp.assign(2 * 4, 0);
    research_state.research_weights_bp[0] = 10000;
    research_state.research_weights_bp[4] = 10000;
    research_state.research_progress.assign(2 * 4, 0);
    research_state.research_cost_factor = {1.0, 1.0};
    research_state.research_efficiency.assign(2 * 4, 1.0);
    research_state.research_peer_flags.assign(2 * 4, 0);
    research_state.last_research_day = -1;
    RuntimeCountryPodAuthority research_authority;
    if (!research_authority.bootstrap(research_state, research_catalog, error))
        return false;
    RuntimeCountryPodPlan research_plan;
    if (!research_authority.plan_day(0, 1, research_plan, error) ||
        research_plan.intents.size() != 1u ||
        !research_plan.activated_milestones.empty() ||
        research_plan.next_state.research_consumed_total[0] != 1 ||
        research_plan.next_state.last_research_day != 0) {
        error = "country_pod_self_test_research_plan_failed";
        return false;
    }
    RuntimeDomainAck research_ack;
    research_ack.request_id = research_plan.intents[0].request_id;
    research_ack.transaction_id = research_plan.intents[0].source_id;
    research_ack.target_handle = research_plan.intents[0].target_handle;
    research_ack.target_generation = research_plan.intents[0].target_generation;
    research_ack.domain = research_plan.intents[0].target_domain;
    research_ack.code = RuntimeDomainAckCode::OK;
    research_ack.effective_day = research_plan.intents[0].effective_day;
    research_ack.technology_flags = COUNTRY_PEER_EFFECT_EXISTS |
        COUNTRY_PEER_EFFECT_FIRE_ACKED;
    if (!research_authority.commit_day(research_plan, {research_ack}, error))
        return false;
    RuntimeCountryPodSnapshot researched;
    if (!research_authority.snapshot(researched, error) ||
        (researched.country_technologies[0] & 1u) == 0 ||
        (researched.country_pending_technologies[0] & 1u) != 0 ||
        researched.research_consumed_total[0] != 1 ||
        researched.last_research_day != 0) {
        error = "country_pod_self_test_research_commit_failed";
        return false;
    }
    if (research_plan.activated_milestones.size() != 1u ||
        research_plan.activated_milestones[0].slot != 0 ||
        research_plan.activated_milestones[0].technology != 0) {
        error = "country_pod_self_test_milestone_activation_unreported";
        return false;
    }
    RuntimeCountryPodPlan continuation_plan;
    if (!research_authority.plan_day(1, 2, continuation_plan, error) ||
        continuation_plan.next_state.research_consumed_total[0] != 1 ||
        !continuation_plan.activated_milestones.empty()) {
        error = "country_pod_self_test_research_double_consume";
        return false;
    }
    if (!research_authority.commit_day(continuation_plan, {}, error)) return false;

    // Freeze only the Modifier bonus. A same-day ACK that advances the era
    // applies the new base radius immediately, while a Modifier granted by
    // that technology starts affecting radius on the next day's plan.
    {
        RuntimeCountryPodCatalog ack_catalog = catalog;
        ack_catalog.technology_effect_required[0] = 1;
        ack_catalog.technology_flags[0] |= 2;
        ack_catalog.technology_era_milestone_indices = {-1, 0};

        RuntimeCountryPodSnapshot ack_state = state;
        ack_state.country_goods = {0, 0};
        ack_state.country_technologies = {0, 0};
        ack_state.country_pending_technologies = {1, 0};
        ack_state.research_queues.assign(
            2 * 4 * COUNTRY_QUEUE_SLOTS, -1);
        ack_state.research_queue_lengths.assign(2 * 4, 0);
        ack_state.research_weights_bp.assign(2 * 4, 0);
        ack_state.research_progress.assign(2 * 4, 0);
        ack_state.research_cost_factor = {1.0, 1.0};
        ack_state.research_efficiency.assign(2 * 4, 1.0);
        ack_state.research_peer_flags.assign(2 * 4, 0);
        ack_state.last_research_day = -1;
        ack_state.country_district_radii = {25, 25};
        ack_state.country_district_processed_radii = {25, 25};

        RuntimeCountryPodAuthority ack_authority;
        RuntimeCountryPodPlan ack_plan;
        if (!ack_authority.bootstrap(ack_state, ack_catalog, error)) {
            error = "country_pod_self_test_radius_ack_bootstrap:" + error;
            return false;
        }
        if (!ack_authority.plan_day(
                0, 1, ack_plan, error, nullptr, {0.0, 0.0},
                {0.0, 0.0}) ||
            ack_plan.intents.size() != 1u ||
            ack_plan.frozen_district_radius_bonuses !=
                std::vector<double>({0.0, 0.0}) ||
            ack_plan.next_state.country_district_radii !=
                std::vector<int32_t>({25, 25}) ||
            (ack_plan.next_state.country_technologies[0] & 1u) != 0 ||
            !ack_plan.activated_milestones.empty()) {
            error = "country_pod_self_test_radius_ack_plan:" + error;
            return false;
        }
        RuntimeDomainAck ack;
        ack.request_id = ack_plan.intents[0].request_id;
        ack.transaction_id = ack_plan.intents[0].source_id;
        ack.target_handle = ack_plan.intents[0].target_handle;
        ack.target_generation = ack_plan.intents[0].target_generation;
        ack.domain = ack_plan.intents[0].target_domain;
        ack.code = RuntimeDomainAckCode::OK;
        ack.effective_day = ack_plan.intents[0].effective_day;
        ack.technology_flags = COUNTRY_PEER_EFFECT_FIRE_ACKED;
        if (!ack_authority.commit_day(ack_plan, {ack}, error)) {
            error = "country_pod_self_test_radius_ack_commit:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot ack_committed;
        if (!ack_authority.snapshot(ack_committed, error) ||
            (ack_committed.country_technologies[0] & 1u) == 0 ||
            (ack_committed.country_pending_technologies[0] & 1u) != 0 ||
            ack_committed.country_district_radii !=
                std::vector<int32_t>({35, 25}) ||
            ack_committed.country_district_processed_radii !=
                std::vector<int32_t>({35, 25}) ||
            ack_plan.activated_milestones.size() != 1u) {
            error = "country_pod_self_test_radius_ack_same_day:" + error;
            return false;
        }
        RuntimeCountryPodPlan next_day_plan;
        if (!ack_authority.plan_day(
                1, 2, next_day_plan, error, nullptr, {0.0, 0.0},
                {35.0, 0.0}) ||
            !next_day_plan.intents.empty() ||
            next_day_plan.next_state.country_district_radii !=
                std::vector<int32_t>({70, 25}) ||
            !ack_authority.commit_day(next_day_plan, {}, error)) {
            error = "country_pod_self_test_radius_ack_next_day:" + error;
            return false;
        }
        RuntimeCountryPodSnapshot next_day_committed;
        if (!ack_authority.snapshot(next_day_committed, error) ||
            next_day_committed.country_district_radii !=
                std::vector<int32_t>({70, 25}) ||
            next_day_committed.country_district_processed_radii !=
                std::vector<int32_t>({70, 25})) {
            error = "country_pod_self_test_radius_ack_refresh:" + error;
            return false;
        }
    }

    if (country_core_hash_business_state(committed) != committed.state_hash) {
        error = "country_pod_self_test_export_hash_mismatch";
        return false;
    }
    return true;
}
