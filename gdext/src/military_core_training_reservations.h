#pragma once

#include "military_core_internal.h"

namespace pk::mil {

// A training order is a claim on an existing local lot, not a separate cohort.
// Resolve once in stable lot order. A refit requiring a particular partial kit
// takes precedence over interchangeable sources. Both reinforcement paths use
// the same reservation rules as the school; nothing here survives a day.
struct TrainingReservations {
    struct Claim { int32_t lot; int64_t heads; };
    std::vector<int64_t> held;
    struct Range { size_t begin, end; int64_t heads; };
    std::vector<Claim> claims;
    std::vector<Range> ranges;

    explicit TrainingReservations(const MilitaryCore &core, bool retain_sources = false) {
        const auto &orders = core.training();
        if (orders.empty()) return;
        const auto &lots = core.lots();
        held.resize(lots.active.size());
        if (retain_sources) { ranges.resize(orders.size()); claims.reserve(orders.size()); }
        for (bool specific : {true, false}) for (size_t i = 0; i < orders.size(); ++i) {
            const auto &order = orders[i];
            if (order.corps) continue;
            if ((order.source_partial_equipment != 0) != specific) continue;
            const size_t begin = claims.size();
            auto remaining = order.count;
            military_for_each_lot(core, MILITARY_LOT_GARRISON, order.cell, [&](int32_t lot) {
                if (remaining <= 0 || lots.country_slot[lot] != order.country_slot ||
                    lots.unit_type[lot] != order.from_unit ||
                    (specific && lots.partial_equipment[lot] != order.source_partial_equipment)) return;
                const auto take = std::min(remaining, lots.count[lot] - held[lot]);
                if (take <= 0) return;
                held[lot] += take;
                remaining -= take;
                if (retain_sources) claims.push_back({lot, take});
            });
            if (retain_sources) ranges[i] = {begin, claims.size(), order.count - remaining};
        }
    }
    int64_t reserved(size_t lot) const { return lot < held.size() ? held[lot] : 0; }
};

// Goods already fitted were consumed, not stock to be recreated on discharge.
// Cap progress at the smaller requirement. Later deliveries retain the original
// ID and are stored by issue_training_goods if no further fitting is possible.
inline void resize_training_claim(MilitaryTrainingOrder &order, const MilitaryUnitType &unit, int64_t heads) {
    if (heads >= order.count) return;
    order.count = heads;
    for (int i = 0; heads && i < unit.slot_count && i < MILITARY_MAX_EQUIP_SLOTS; ++i) {
        auto &issued = order.issued_goods[i];
        const int category = unit.slot_category[i];
        if (!issued || category < 0 || category >= 64) continue;
        const auto required = training_requirement(heads, unit.slot_qty_per_100[i]);
        if (issued >= required) {
            issued = required;
            order.equipped_slot_mask |= uint64_t{1} << category;
        }
    }
}

} // namespace pk::mil
