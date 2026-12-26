#include "military_core_internal.h"

namespace pk {
using namespace mil;

// ============================================================== force targets

int64_t MilitaryCore::mobilized_target(int32_t s, uint8_t tier) const {
    const auto &p = _policies[s];
    if (!p.target_mode && p.target_value <= 0 && _policy_handle[s]) {
        const bool wartime = tier > 0 || country_at_war(s);
        int64_t demand = 0;
        for (const auto &row : _corps) {
            if (row.is_template || row.closing || row.country != _policy_handle[s]) continue;
            for (size_t i = 0; i + 1 < row.quotas.size(); i += 2) {
                const int64_t quota = row.quotas[i + 1];
                const size_t unit = size_t(row.quotas[i]);
                if (unit < _catalog.units.size()) {
                    const MilitaryUnitType &u = _catalog.units[unit];
                    if (!u.mobilized) demand += quota;
                    else if (u.is_default_militia) demand += wartime ? quota : 0;
                    else demand += wartime ? quota : (quota + 1) / 2;
                } else {
                    demand += quota;
                }
            }
        }
        return demand;
    }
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
        int64_t corps_demand = 0;
        bool has_corps = false;
        if (_policy_handle[slot]) {
            for (const auto &row : _corps) {
                if (row.is_template || row.closing || row.country != _policy_handle[slot]) continue;
                has_corps = true;
                for (size_t i = 0; i + 1 < row.quotas.size(); i += 2)
                    corps_demand += quota_heads(row, i);
            }
        }
        if (!p.target_mode && p.target_value <= 0) {
            p.standing_target = corps_demand;
            p.effective_target = corps_demand;
        } else {
            int64_t target = p.target_mode ? (p.target_value / p.per_soldier_cost) : p.target_value;
            const int64_t old = p.standing_target;
            if (!p.target_mode || !old || target - old > old / 50 || old - target > old / 50)
                p.standing_target = target;
            p.effective_target = mobilized_target(s, p.mobilization);
        }
        if (heads > p.effective_target && !country_at_war(s)) p.demobilizing = 1;
        else if (heads <= p.effective_target) p.demobilizing = 0;
    }
}

int64_t MilitaryCore::mobilizable_militia_quota(int32_t slot) const {
    if (slot < 0 || size_t(slot) >= _policies.size() || !_policy_handle[size_t(slot)]) return 0;
    if (!_policies[size_t(slot)].levy_enabled) return 0;
    const uint64_t handle = _policy_handle[size_t(slot)];
    int64_t total = 0;
    for (const auto &group : _corps) {
        if (group.country != handle || group.is_template || group.closing) continue;
        for (size_t i = 0; i + 1 < group.quotas.size(); i += 2) {
            const size_t unit = size_t(group.quotas[i]);
            if (unit >= _catalog.units.size()) continue;
            const MilitaryUnitType &u = _catalog.units[unit];
            if (u.is_default_militia && u.mobilized && group.quotas[i + 1] > 0)
                total += group.quotas[i + 1];
        }
    }
    return total;
}

bool MilitaryCore::can_declare_with_force(int32_t slot) const {
    return country_soldiers(slot) > 0 || mobilizable_militia_quota(slot) > 0;
}

} // namespace pk
