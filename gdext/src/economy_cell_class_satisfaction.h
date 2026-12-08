#pragma once

#include <algorithm>
#include <cstdint>
#include <vector>

namespace pk {

// Shared by the map batch and selected-cell population queries.
struct EconomyCellClassSatisfaction {
    static constexpr int64_t ONE = 65536;
    static constexpr int64_t DISCONTENT_THRESHOLD = ONE * 3 / 5;
    // Matches IdeologyProfile defaults (opinion_owner_influence_weight / opinion_funds_per_influence).
    static constexpr int64_t OWNER_INFLUENCE_WEIGHT = 2;
    static constexpr int64_t FUNDS_PER_INFLUENCE = 1000000;
    // Classes below 15% of local political influence do not trigger map discontent alerts.
    static constexpr int64_t MIN_INFLUENCE_PERCENT = 15;

    struct Worst {
        int32_t class_index = -1;
        int32_t severity_q16 = 0;

        bool discontent() const { return class_index >= 0 && severity_q16 >= DISCONTENT_THRESHOLD; }
    };

    explicit EconomyCellClassSatisfaction(size_t count)
        : headcounts(count), weighted(count), owners(count), funds(count) {}

    void clear() {
        std::fill(headcounts.begin(), headcounts.end(), 0);
        std::fill(weighted.begin(), weighted.end(), 0);
        std::fill(owners.begin(), owners.end(), 0);
        std::fill(funds.begin(), funds.end(), 0);
    }

    template <typename Add, typename Multiply>
    void accumulate(int32_t profession, const std::vector<int32_t> &profession_classes,
                    int64_t people, int64_t owner_employed, int64_t cohort_funds,
                    int64_t satisfaction, int64_t &saturation,
                    Add add, Multiply multiply) {
        if (people <= 0 || profession < 0 ||
            static_cast<size_t>(profession) >= profession_classes.size()) return;
        const int32_t index = profession_classes[profession];
        if (index < 0 || static_cast<size_t>(index) >= headcounts.size()) return;
        headcounts[index] = add(headcounts[index], people, saturation);
        weighted[index] = add(weighted[index], multiply(people, satisfaction, saturation), saturation);
        owners[index] = add(owners[index], std::max<int64_t>(0, owner_employed), saturation);
        funds[index] = add(funds[index], cohort_funds, saturation);
    }

    template <typename Add, typename Multiply, typename MulDiv>
    Worst worst(int64_t &saturation, Add add, Multiply multiply, MulDiv mul_div) const {
        Worst result;
        const size_t count = headcounts.size();
        std::vector<int64_t> influence(count, 0);
        int64_t total_influence = 0;
        for (size_t index = 0; index < count; ++index) {
            if (headcounts[index] <= 0) continue;
            int64_t value = std::max<int64_t>(0, headcounts[index]);
            value = add(value, multiply(std::max<int64_t>(0, owners[index]),
                OWNER_INFLUENCE_WEIGHT, saturation), saturation);
            value = add(value, std::max<int64_t>(0, funds[index]) / FUNDS_PER_INFLUENCE,
                saturation);
            influence[index] = std::max<int64_t>(0, value);
            total_influence = add(total_influence, influence[index], saturation);
        }
        if (total_influence <= 0) return result;
        int64_t lowest = ONE;
        for (size_t index = 0; index < count; ++index) {
            if (headcounts[index] <= 0 || influence[index] <= 0) continue;
            if (mul_div(influence[index], 100, total_influence, saturation) < MIN_INFLUENCE_PERCENT)
                continue;
            const int64_t value = weighted[index] / headcounts[index];
            if (value < lowest) {
                lowest = value;
                result.class_index = static_cast<int32_t>(index);
            }
        }
        if (result.class_index >= 0)
            result.severity_q16 = static_cast<int32_t>(ONE - 1 - lowest);
        return result;
    }

    std::vector<int64_t> headcounts;

private:
    std::vector<int64_t> weighted;
    std::vector<int64_t> owners;
    std::vector<int64_t> funds;
};

} // namespace pk
