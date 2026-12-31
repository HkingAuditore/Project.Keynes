#pragma once

#include <cstdint>
#include <string>

namespace pk {
class NativeEconomyRuntime;

// Synthetic native fixtures share the existing runtime friendship. Keeping
// their entry points here avoids exposing test declarations to every consumer
// of the runtime header.
struct EconomyTargetSelectorTests {
    static bool run(std::string &error);
    static bool run_country_epoch_cache(std::string &error);
    static bool run_building_chain_metrics(std::string &error);
    static bool run_building_investment_review(std::string &error);
    static bool run_golden_population_market(std::string &error);
    static bool run_formation_estate(NativeEconomyRuntime &, uint64_t, std::string &);
    static bool run_personnel_receipts(std::string &error);
    static bool run_owned_stock_audit(std::string &error);
    static bool run_producer_continuation(std::string &error);
    static bool run_prune_zero_group(NativeEconomyRuntime &rt, std::string &error);
    static bool run_military_market_for_cell(std::string &error);
    static bool run_industrial_transition_mechanisms(std::string &error);
};

} // namespace pk
