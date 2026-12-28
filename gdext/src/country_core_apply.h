#pragma once

#include "runtime_country_pod.h"

#include <cstdint>
#include <string>

namespace pk {

bool country_core_validate_target(
    const RuntimeCountryPodSnapshot &state,
    const RuntimeCountryCommand &command, int32_t &slot,
    std::string &error);

bool country_core_research_condition_met(
    const RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog, int32_t slot,
    int32_t technology);

bool country_core_technology_prerequisites_met(
    const RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog, int32_t slot,
    int32_t technology);

void country_core_refresh_discovery(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog, int32_t slot);

void country_core_refresh_country_districts_for_tech(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog, int32_t slot);

// Materializes the day's frozen effective radius. This does not advance the
// processed baseline or touch district membership, so commands and research
// can use one consistent radius before the end-of-day reconcile.
bool country_core_update_country_district_radii(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog,
    const std::vector<double> &radius_bonuses,
    std::string &error);

struct CountryDistrictRadiusReconcile {
    bool processed_changed = false;
    bool active_processed_changed = false;
    bool baseline_changed = false;
    std::vector<int32_t> grown_slots;
};

// Compares the materialized effective radius with the previously processed
// baseline. A legacy baseline is installed without claiming; only a strict
// increase for an active country is returned in grown_slots.
CountryDistrictRadiusReconcile
country_core_reconcile_country_district_radii(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog);

void country_core_claim_country_district_radius_growth(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog,
    const std::vector<int32_t> &grown_slots);

// Keeps the sorted POD research index aligned with commands that create work.
void country_core_mark_research_active(
    RuntimeCountryPodSnapshot &state, int32_t slot);

// Repairs captures/saves whose index omitted countries with queued or pending
// research. The index is a scheduling cache and is not part of business hash.
void country_core_repair_research_active_index(
    RuntimeCountryPodSnapshot &state);

// Shared worker command formula. NativeCountryRuntime keeps a staged SoA
// apply for large territory batches; Host/POD plan_day must call this.
bool country_core_apply_command(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog,
    const RuntimeCountryCommand &command,
    RuntimeCountryPodPlan &plan, std::string &error);

void country_core_rebuild_territory_csr(RuntimeCountryPodSnapshot &state);

// Economy-origin / Country-origin treasury mutation against the worker
// snapshot. Reservations live on the Host request record, not the snapshot.
bool country_core_apply_economy_asset_prepare(
    const RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog,
    RuntimeEconomyAssetRequest &request,
    std::string &error);

// Who settles a treasury movement owed to or by `handle`: the country itself,
// or, once it has been annexed, whoever holds the land its seat was left on.
// -1 when neither exists.
int32_t country_core_settling_slot(
    const RuntimeCountryPodSnapshot &state, uint64_t handle);

bool country_core_apply_economy_asset_commit(
    RuntimeCountryPodSnapshot &state,
    const RuntimeCountryPodCatalog &catalog,
    const RuntimeEconomyAssetRequest &request,
    const RuntimeEconomyAssetResult &result,
    std::string &error);

// Shared Country business projection hash. SHADOW parity and POD commit must
// use this; PKCN/reference-trace may keep a separate canonical hash.
uint64_t country_core_hash_business_state(const RuntimeCountryPodSnapshot &state);

// First field that disagrees between a production export and a worker snapshot.
// Unknown/uncompared days must not be reported as a match.
bool country_core_first_business_difference(
    const RuntimeCountryPodSnapshot &reference,
    const RuntimeCountryPodSnapshot &worker,
    char *field, size_t field_capacity, int32_t &index);

} // namespace pk
