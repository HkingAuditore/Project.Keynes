#include "military_core_internal.h"

namespace pk {
using namespace mil;

// ============================================================== force targets

int64_t MilitaryCore::mobilized_target(int32_t s, uint8_t tier) const {
    const auto &p = _policies[s];
    const auto &bands = _catalog.mobilization_bp;
    size_t band = 0;
    while (band + 5 < bands.size() && bands[band + 5] <= militia_era(s)) band += 5;
    const int64_t bp = bands[band + 1 + tier];
    return p.standing_target > mul_div(INT64_MAX, 10000, bp)
        ? INT64_MAX : mul_div(p.standing_target, bp, 10000);
}

void MilitaryCore::update_force_targets(const MilitaryWorldDigest &digest) {
    for (size_t slot = 0; slot < _policies.size(); ++slot) {
        MilitaryCountryPolicy &p = _policies[slot];
        const int32_t s = (int32_t)slot;
        const int64_t heads = country_soldiers(s);
        const int64_t living = slot < digest.country_soldier_living_cost.size()
                                   ? digest.country_soldier_living_cost[slot]
                                   : 0;
        const int64_t wage = p.wage_mode == 1
                                 ? p.wage_absolute
                                 : mul_div(living, stat_q16(digest, s, MSTAT_WAGE), MILITARY_Q16);
        // Repairs are physical purchases. The retired nominal building charge
        // is neither a cash flow nor country-scoped; use settled receipts only.
        const int64_t upkeep_per_head = heads > 0 ? (p.spend_upkeep_30 / 30) / heads : 0;
        const int64_t procurement_per_head = p.spend_procurement_30 > 0
                                                 ? (p.spend_procurement_30 / 30) / std::max<int64_t>(heads, 1)
                                                 : 0;
        const int64_t expenses = procurement_per_head + std::max<int64_t>(0, upkeep_per_head);
        p.per_soldier_cost = std::max<int64_t>(1, std::min(wage, INT64_MAX - expenses) + expenses);
        int64_t target = 0;
        if (p.target_mode) {
            target = p.target_value / p.per_soldier_cost;
        } else if (p.target_value > 0) {
            target = p.target_value;
        } else if (_policy_handle[slot]) {
            int64_t corps_demand = 0;
            for (const auto &row : _corps) {
                if (row.is_template || row.closing || row.country != _policy_handle[slot]) continue;
                for (size_t i = 1; i < row.quotas.size(); i += 2) corps_demand += row.quotas[i];
            }
            // Account for the per-cell resident guard (max(1, posted / 10)) so corps can reach full strength.
            target = corps_demand > 0 ? corps_demand + std::max<int64_t>(1, corps_demand / 9) : 0;
        }
        const int64_t old = p.standing_target;
        // Hysteresis belongs to the unscaled budget, never yesterday's wartime strength.
        if (!p.target_mode || !old || target - old > old / 50 || old - target > old / 50)
            p.standing_target = target;
        p.effective_target = mobilized_target(s, p.mobilization);
        if (heads <= p.effective_target) p.demobilizing = 0;
    }
}

} // namespace pk
