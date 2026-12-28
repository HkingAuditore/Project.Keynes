#include "country_api.h"
#include "country_core_apply.h"
#include "country_district_policy.h"
#include "terrain_movement_cost.h"

#include <cassert>
#include <iostream>
#include <string>
#include <vector>

namespace {

constexpr int32_t CELL_COUNT = 10;
constexpr int32_t COUNTRY_SLOT = 0;

pk::RuntimeCountryPodCatalog line_catalog(int32_t cell_count = CELL_COUNT) {
    pk::RuntimeCountryPodCatalog catalog;
    catalog.district_topology_cell_count = cell_count;
    catalog.district_topology_neighbors.assign(
        static_cast<size_t>(cell_count) * 6u, -1);
    catalog.district_topology_is_land.assign(
        static_cast<size_t>(cell_count), 1u);
    catalog.district_topology_land_cost.assign(
        static_cast<size_t>(cell_count), pk::kTerrainCostScale);
    catalog.district_topology_has_river.assign(
        static_cast<size_t>(cell_count), 0u);
    catalog.district_topology_water_class.assign(
        static_cast<size_t>(cell_count), 0u);
    catalog.district_topology_canal_mask.assign(
        static_cast<size_t>(cell_count), 0u);
    for (int32_t cell = 0; cell < cell_count; ++cell) {
        if (cell + 1 < cell_count) {
            catalog.district_topology_neighbors[
                static_cast<size_t>(cell) * 6u] = cell + 1;
        }
        if (cell > 0) {
            catalog.district_topology_neighbors[
                static_cast<size_t>(cell) * 6u + 3u] = cell - 1;
        }
    }
    return catalog;
}

pk::RuntimeCountryPodSnapshot base_state(bool legacy_baseline) {
    pk::RuntimeCountryPodSnapshot state;
    state.cell_count = CELL_COUNT;
    state.country_count = 1;
    state.country_active = {1};
    state.country_generation = {1};
    state.country_state_version = {0};
    state.country_cash = {100};
    state.capital_cell = {0};
    state.cell_country_slot.assign(static_cast<size_t>(CELL_COUNT), -1);
    for (int32_t cell = 0; cell <= 6; ++cell) {
        state.cell_country_slot[static_cast<size_t>(cell)] = COUNTRY_SLOT;
    }
    state.cell_district_id.assign(static_cast<size_t>(CELL_COUNT), -1);
    state.cell_district_id[0] = 1;
    state.cell_district_id[1] = 1;
    state.cell_district_override = {{1, 1}};
    state.is_water.assign(static_cast<size_t>(CELL_COUNT), 0u);
    pk::RuntimeCountryPodSnapshot::AdminDistrict district;
    district.district_id = 1;
    district.country_slot = COUNTRY_SLOT;
    district.center_cell = 0;
    state.admin_districts = {district};
    state.next_admin_district_id = 2;
    state.country_district_limits = {1};
    state.country_district_radii = {25};
    if (!legacy_baseline) {
        state.country_district_processed_radii = {25};
    }
    return state;
}

bool in_district(const pk::RuntimeCountryPodSnapshot &state, int32_t cell,
                 int32_t district_id = 1) {
    return cell >= 0 &&
           cell < static_cast<int32_t>(state.cell_district_id.size()) &&
           state.cell_district_id[static_cast<size_t>(cell)] == district_id;
}

void update_and_reconcile(
        pk::RuntimeCountryPodSnapshot &state,
        const pk::RuntimeCountryPodCatalog &catalog,
        const std::vector<double> &radius_bonuses,
        pk::CountryDistrictRadiusReconcile &reconciled,
        std::string &error) {
    assert(pk::country_core_update_country_district_radii(
        state, catalog, radius_bonuses, error));
    assert(error.empty());
    reconciled =
        pk::country_core_reconcile_country_district_radii(state, catalog);
}

void test_growth_release_idempotence_and_shrink() {
    const pk::RuntimeCountryPodCatalog catalog = line_catalog();
    pk::RuntimeCountryPodSnapshot state = base_state(false);
    state.cell_admin_manual_release = {{2, COUNTRY_SLOT}};
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    update_and_reconcile(state, catalog, {30.0}, reconciled, error);
    assert(reconciled.processed_changed);
    assert(reconciled.active_processed_changed);
    assert(!reconciled.baseline_changed);
    assert(reconciled.grown_slots == std::vector<int32_t>({COUNTRY_SLOT}));
    assert(state.country_district_radii == std::vector<int32_t>({55}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({55}));
    assert(state.country_state_version[0] == 1);

    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(in_district(state, 0));
    assert(in_district(state, 1));
    assert(!in_district(state, 2));
    assert(in_district(state, 3));
    assert(in_district(state, 4));
    assert(in_district(state, 5));
    assert(!in_district(state, 6));
    assert((state.cell_admin_manual_release ==
            std::vector<std::pair<int32_t, int32_t>>(
                {{2, COUNTRY_SLOT}})));
    assert(state.country_cash[0] == 100);
    assert(state.admin_cash_spent_total == 0);

    const uint64_t version_after_growth = state.country_state_version[0];
    update_and_reconcile(state, catalog, {30.0}, reconciled, error);
    assert(!reconciled.processed_changed);
    assert(!reconciled.active_processed_changed);
    assert(reconciled.grown_slots.empty());
    assert(state.country_state_version[0] == version_after_growth);
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(in_district(state, 5) && !in_district(state, 2));

    update_and_reconcile(state, catalog, {20.0}, reconciled, error);
    assert(reconciled.processed_changed);
    assert(reconciled.active_processed_changed);
    assert(reconciled.grown_slots.empty());
    assert(state.country_district_radii == std::vector<int32_t>({45}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({45}));
    assert(in_district(state, 4));
    assert(!in_district(state, 5));

    update_and_reconcile(state, catalog, {30.0}, reconciled, error);
    assert(reconciled.grown_slots == std::vector<int32_t>({COUNTRY_SLOT}));
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(in_district(state, 5));
    assert(!in_district(state, 2));
    assert(state.country_cash[0] == 100);
    assert(state.admin_cash_spent_total == 0);
}

void test_legacy_baseline_does_not_claim() {
    const pk::RuntimeCountryPodCatalog catalog = line_catalog();
    pk::RuntimeCountryPodSnapshot state = base_state(true);
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    update_and_reconcile(state, catalog, {30.0}, reconciled, error);
    assert(reconciled.processed_changed);
    assert(!reconciled.active_processed_changed);
    assert(reconciled.baseline_changed);
    assert(reconciled.grown_slots.empty());
    assert(state.country_district_radii == std::vector<int32_t>({55}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({55}));
    assert(!in_district(state, 3));
    assert(state.country_state_version[0] == 0);

    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(!in_district(state, 3));
    update_and_reconcile(state, catalog, {30.0}, reconciled, error);
    assert(!reconciled.processed_changed);
    assert(!reconciled.baseline_changed);
    assert(reconciled.grown_slots.empty());

    update_and_reconcile(state, catalog, {40.0}, reconciled, error);
    assert(!reconciled.baseline_changed);
    assert(reconciled.active_processed_changed);
    assert(reconciled.grown_slots == std::vector<int32_t>({COUNTRY_SLOT}));
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(in_district(state, 2));
    assert(in_district(state, 3));
    assert(in_district(state, 6));
}

void test_inactive_negative_and_missing_bonus_fallback() {
    const pk::RuntimeCountryPodCatalog catalog = line_catalog();
    pk::RuntimeCountryPodSnapshot state = base_state(false);
    state.country_count = 2;
    state.country_active = {1, 0};
    state.country_generation = {1, 1};
    state.country_state_version = {0, 0};
    state.country_cash = {100, 0};
    state.capital_cell = {0, -1};
    state.country_district_limits = {1, 1};
    state.country_district_radii = {55, 50};
    state.country_district_processed_radii = {55, 50};
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    update_and_reconcile(state, catalog, {30.0, 30.0}, reconciled, error);
    assert(state.country_district_radii == std::vector<int32_t>({55, 25}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({55, 25}));
    assert(reconciled.processed_changed);
    assert(!reconciled.active_processed_changed);
    assert(!reconciled.baseline_changed);
    assert(reconciled.grown_slots.empty());
    assert(state.country_state_version ==
           std::vector<uint64_t>({0, 0}));

    state = base_state(false);
    state.country_district_radii = {90};
    state.country_district_processed_radii = {25};
    update_and_reconcile(state, catalog, {}, reconciled, error);
    assert(state.country_district_radii == std::vector<int32_t>({25}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({25}));
    assert(!reconciled.processed_changed);
    assert(reconciled.grown_slots.empty());

    state = base_state(false);
    update_and_reconcile(state, catalog, {-10.0}, reconciled, error);
    assert(state.country_district_radii == std::vector<int32_t>({15}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({15}));
    assert(reconciled.active_processed_changed);
    assert(reconciled.grown_slots.empty());
    assert(state.country_state_version[0] == 1);
}

pk::RuntimeCountryPodSnapshot two_district_state(int32_t cell_count) {
    pk::RuntimeCountryPodSnapshot state;
    state.cell_count = cell_count;
    state.country_count = 1;
    state.country_active = {1};
    state.country_generation = {1};
    state.country_state_version = {0};
    state.country_cash = {100};
    state.capital_cell = {0};
    state.cell_country_slot.assign(static_cast<size_t>(cell_count), 0);
    state.cell_district_id.assign(static_cast<size_t>(cell_count), -1);
    state.cell_district_id[0] = 2;
    state.cell_district_id[static_cast<size_t>(cell_count - 1)] = 1;
    state.is_water.assign(static_cast<size_t>(cell_count), 0u);
    pk::RuntimeCountryPodSnapshot::AdminDistrict west;
    west.district_id = 2;
    west.country_slot = 0;
    west.center_cell = 0;
    pk::RuntimeCountryPodSnapshot::AdminDistrict east;
    east.district_id = 1;
    east.country_slot = 0;
    east.center_cell = cell_count - 1;
    state.admin_districts = {west, east};
    state.next_admin_district_id = 3;
    state.country_district_limits = {2};
    state.country_district_radii = {25};
    state.country_district_processed_radii = {25};
    return state;
}

void test_multidistrict_equal_cost_uses_lower_id() {
    const pk::RuntimeCountryPodCatalog catalog = line_catalog(5);
    pk::RuntimeCountryPodSnapshot state = two_district_state(5);
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    update_and_reconcile(state, catalog, {5.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(in_district(state, 1, 2));
    assert(in_district(state, 2, 1));
    assert(in_district(state, 3, 1));
}

void test_weighted_terrain_river_and_canal() {
    pk::RuntimeCountryPodCatalog catalog = line_catalog(6);
    catalog.district_topology_land_cost[1] = 50;
    pk::RuntimeCountryPodSnapshot weighted = two_district_state(6);
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    update_and_reconcile(weighted, catalog, {20.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        weighted, catalog, reconciled.grown_slots);
    assert(!in_district(weighted, 1));
    assert(in_district(weighted, 2, 1));

    pk::RuntimeCountryPodCatalog river_catalog = catalog;
    river_catalog.water_tech_river = 0;
    river_catalog.district_topology_has_river[0] = 1u;
    river_catalog.district_topology_has_river[1] = 1u;
    pk::RuntimeCountryPodSnapshot river = two_district_state(6);
    river.technology_count = 1;
    river.technology_words = 1;
    river.country_technologies = {1u};
    update_and_reconcile(river, river_catalog, {20.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        river, river_catalog, reconciled.grown_slots);
    assert(in_district(river, 1, 2));

    pk::RuntimeCountryPodCatalog canal_catalog = catalog;
    canal_catalog.district_topology_canal_mask[0] =
        static_cast<uint8_t>(1u << 0u);
    canal_catalog.district_topology_canal_mask[1] =
        static_cast<uint8_t>(1u << 3u);
    pk::RuntimeCountryPodSnapshot canal = two_district_state(6);
    update_and_reconcile(canal, canal_catalog, {20.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        canal, canal_catalog, reconciled.grown_slots);
    assert(in_district(canal, 1, 2));
}

void test_water_transport_tech_unlocks_route() {
    pk::RuntimeCountryPodCatalog catalog = line_catalog(3);
    catalog.district_topology_is_land[1] = 0u;
    catalog.district_topology_water_class[1] = 2u;
    pk::RuntimeCountryPodSnapshot state;
    state.cell_count = 3;
    state.country_count = 1;
    state.country_active = {1};
    state.country_generation = {1};
    state.country_state_version = {0};
    state.country_cash = {100};
    state.capital_cell = {0};
    state.cell_country_slot = {0, -1, 0};
    state.cell_district_id = {1, -1, -1};
    state.is_water = {0, 1, 0};
    pk::RuntimeCountryPodSnapshot::AdminDistrict district;
    district.district_id = 1;
    district.country_slot = 0;
    district.center_cell = 0;
    state.admin_districts = {district};
    state.next_admin_district_id = 2;
    state.country_district_limits = {1};
    state.country_district_radii = {25};
    state.country_district_processed_radii = {25};
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    update_and_reconcile(state, catalog, {10.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(!in_district(state, 2));

    catalog.water_tech_shallow = 0;
    state = two_district_state(3);
    state.technology_count = 1;
    state.technology_words = 1;
    state.country_technologies = {1u};
    state.cell_country_slot = {0, -1, 0};
    state.cell_district_id = {1, -1, -1};
    state.is_water = {0, 1, 0};
    state.admin_districts.resize(1);
    state.admin_districts[0].district_id = 1;
    state.admin_districts[0].country_slot = 0;
    state.admin_districts[0].center_cell = 0;
    state.capital_cell = {0};
    state.country_district_limits = {1};
    state.country_district_radii = {25};
    state.country_district_processed_radii = {25};
    update_and_reconcile(state, catalog, {10.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(in_district(state, 2));
}

void test_frozen_radius_bonus_defers_modifier_but_not_era_gain() {
    const pk::RuntimeCountryPodCatalog catalog = line_catalog();
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    // A same-day Modifier increase is not part of the frozen bonus yet.
    pk::RuntimeCountryPodSnapshot modifier_state = base_state(false);
    update_and_reconcile(
        modifier_state, catalog, {0.0}, reconciled, error);
    assert(modifier_state.country_district_radii ==
           std::vector<int32_t>({25}));
    assert(modifier_state.country_district_processed_radii ==
           std::vector<int32_t>({25}));
    assert(reconciled.grown_slots.empty());

    // The next day's freeze observes the new bonus and triggers growth.
    update_and_reconcile(
        modifier_state, catalog, {35.0}, reconciled, error);
    assert(modifier_state.country_district_radii ==
           std::vector<int32_t>({60}));
    assert(modifier_state.country_district_processed_radii ==
           std::vector<int32_t>({60}));
    assert(reconciled.grown_slots == std::vector<int32_t>({COUNTRY_SLOT}));

    // A same-day era milestone still raises the base radius immediately while
    // the old frozen bonus stays in force.
    pk::RuntimeCountryPodCatalog era_catalog = line_catalog();
    era_catalog.technology_count = 1;
    era_catalog.technology_words = 1;
    era_catalog.technology_era_milestone_indices = {-1, 0};
    pk::RuntimeCountryPodSnapshot era_state = base_state(false);
    era_state.technology_count = 1;
    era_state.technology_words = 1;
    era_state.country_technologies = {1u};
    update_and_reconcile(era_state, era_catalog, {0.0}, reconciled, error);
    assert(era_state.country_district_radii == std::vector<int32_t>({35}));
    assert(era_state.country_district_processed_radii ==
           std::vector<int32_t>({35}));
    assert(reconciled.grown_slots == std::vector<int32_t>({COUNTRY_SLOT}));

    // The Modifier that accompanied the milestone becomes effective tomorrow.
    update_and_reconcile(era_state, era_catalog, {35.0}, reconciled, error);
    assert(era_state.country_district_radii == std::vector<int32_t>({70}));
    assert(era_state.country_district_processed_radii ==
           std::vector<int32_t>({70}));
    assert(reconciled.grown_slots == std::vector<int32_t>({COUNTRY_SLOT}));
}

void test_same_day_shrink_then_research_keeps_sticky_member() {
    pk::RuntimeCountryPodCatalog catalog = line_catalog(7);
    catalog.technology_count = 1;
    catalog.technology_words = 1;
    catalog.technology_era_milestone_indices = {-1, 0};
    pk::RuntimeCountryPodSnapshot state = two_district_state(7);
    state.country_district_radii = {40};
    state.country_district_processed_radii = {40};
    state.cell_district_id[3] = 2;
    state.cell_district_override = {{3, 2}};
    pk::CountryDistrictRadiusReconcile reconciled;
    std::string error;

    assert(pk::country_core_update_country_district_radii(
        state, catalog, {}, error));
    assert(state.country_district_radii == std::vector<int32_t>({25}));
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({40}));
    assert(in_district(state, 3, 2));

    pk::RuntimeCountryPodPlan plan;
    pk::RuntimeCountryCommand release;
    release.request_id = 1;
    release.sequence = 1;
    release.effective_day = 0;
    release.requested_day = 0;
    release.opcode =
        pk::CountryApi::COMMAND_CLEAR_CELL_DISTRICT_ASSIGNMENT;
    release.target_handle = uint64_t{1} << 32u;
    release.cell = 2;
    assert(pk::country_core_apply_command(
        state, catalog, release, plan, error));
    assert(error.empty());
    assert(in_district(state, 3, 2));

    state.technology_count = 1;
    state.technology_words = 1;
    state.country_technologies = {1u};
    pk::country_core_refresh_country_districts_for_tech(state, catalog, 0);
    assert(state.country_district_radii == std::vector<int32_t>({35}));
    assert(in_district(state, 3, 2));

    update_and_reconcile(state, catalog, {}, reconciled, error);
    assert(reconciled.processed_changed);
    assert(reconciled.active_processed_changed);
    assert(reconciled.grown_slots.empty());
    assert(state.country_district_processed_radii ==
           std::vector<int32_t>({35}));
    assert(in_district(state, 3, 2));
}

void test_transfer_clears_stale_manual_release() {
    const pk::RuntimeCountryPodCatalog catalog = line_catalog(4);
    pk::RuntimeCountryPodSnapshot state;
    state.cell_count = 4;
    state.country_count = 2;
    state.country_active = {1, 1};
    state.country_generation = {1, 1};
    state.country_state_version = {0, 0};
    state.country_cash = {100, 100};
    state.capital_cell = {0, 3};
    state.territory_count = {2, 2};
    state.cell_country_slot = {0, 0, 1, 1};
    state.cell_district_id = {1, -1, -1, 2};
    state.is_water = {0, 0, 0, 0};
    state.cell_admin_manual_release = {{1, 0}};
    pk::RuntimeCountryPodSnapshot::AdminDistrict west;
    west.district_id = 1;
    west.country_slot = 0;
    west.center_cell = 0;
    pk::RuntimeCountryPodSnapshot::AdminDistrict east;
    east.district_id = 2;
    east.country_slot = 1;
    east.center_cell = 3;
    state.admin_districts = {west, east};
    state.next_admin_district_id = 3;
    state.country_district_limits = {1, 1};
    state.country_district_radii = {25, 25};
    state.country_district_processed_radii = {25, 25};

    pk::RuntimeCountryPodPlan plan;
    std::string error;
    pk::RuntimeCountryCommand transfer;
    transfer.request_id = 1;
    transfer.sequence = 1;
    transfer.effective_day = 0;
    transfer.requested_day = 0;
    transfer.opcode = pk::CountryApi::COMMAND_TRANSFER_TERRITORY;
    transfer.target_handle = (uint64_t{1} << 32u) | 1u;
    transfer.cell = 1;
    assert(pk::country_core_apply_command(
        state, catalog, transfer, plan, error));
    assert(error.empty());
    assert(state.cell_admin_manual_release.empty());
    assert(state.cell_country_slot[1] == 1);
    assert(!in_district(state, 1, 1));
    assert(!in_district(state, 1, 2));

    pk::CountryDistrictRadiusReconcile reconciled;
    update_and_reconcile(state, catalog, {0.0, 5.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(reconciled.grown_slots == std::vector<int32_t>({1}));
    assert(in_district(state, 1, 2));

    transfer.request_id = 2;
    transfer.sequence = 2;
    transfer.target_handle = uint64_t{1} << 32u;
    assert(pk::country_core_apply_command(
        state, catalog, transfer, plan, error));
    assert(error.empty());
    assert(state.cell_admin_manual_release.empty());
    assert(state.cell_country_slot[1] == 0);
    assert(!in_district(state, 1, 1));

    update_and_reconcile(state, catalog, {10.0, 5.0}, reconciled, error);
    pk::country_core_claim_country_district_radius_growth(
        state, catalog, reconciled.grown_slots);
    assert(reconciled.grown_slots == std::vector<int32_t>({0}));
    assert(in_district(state, 1, 1));
    assert(state.country_cash == std::vector<int64_t>({100, 100}));
    assert(state.admin_cash_spent_total == 0);
}

}  // namespace

int main() {
    test_growth_release_idempotence_and_shrink();
    test_legacy_baseline_does_not_claim();
    test_inactive_negative_and_missing_bonus_fallback();
    test_multidistrict_equal_cost_uses_lower_id();
    test_weighted_terrain_river_and_canal();
    test_water_transport_tech_unlocks_route();
    test_frozen_radius_bonus_defers_modifier_but_not_era_gain();
    test_same_day_shrink_then_research_keeps_sticky_member();
    test_transfer_clears_stale_manual_release();
    std::cout << "country_admin_district_auto_expand_test: ok\n";
    return 0;
}
