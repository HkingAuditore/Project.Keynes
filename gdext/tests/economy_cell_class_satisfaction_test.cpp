#include "economy_cell_class_satisfaction.h"

#include <cassert>
#include <cstdint>
#include <iostream>
#include <limits>
#include <vector>

namespace {

int64_t sat_add(int64_t a, int64_t b, int64_t &sat) {
    if (b > 0 && a > std::numeric_limits<int64_t>::max() - b) {
        ++sat;
        return std::numeric_limits<int64_t>::max();
    }
    if (b < 0 && a < std::numeric_limits<int64_t>::min() - b) {
        ++sat;
        return std::numeric_limits<int64_t>::min();
    }
    return a + b;
}

int64_t sat_mul(int64_t a, int64_t b, int64_t &sat) {
    if (a == 0 || b == 0) return 0;
    const long double prod = static_cast<long double>(a) * static_cast<long double>(b);
    if (prod >= static_cast<long double>(std::numeric_limits<int64_t>::max())) {
        ++sat;
        return std::numeric_limits<int64_t>::max();
    }
    if (prod <= static_cast<long double>(std::numeric_limits<int64_t>::min())) {
        ++sat;
        return std::numeric_limits<int64_t>::min();
    }
    return a * b;
}

int64_t sat_mul_div(int64_t a, int64_t b, int64_t divisor, int64_t &sat) {
    if (divisor == 0) {
        ++sat;
        return 0;
    }
    return sat_mul(a, b, sat) / divisor;
}

int g_checks = 0;
int g_failures = 0;

void expect(const char *label, bool condition) {
    ++g_checks;
    std::cout << (condition ? "  [PASS] " : "  [FAIL] ") << label << "\n";
    if (!condition) ++g_failures;
}

} // namespace

int main() {
    using pk::EconomyCellClassSatisfaction;
    constexpr int64_t ONE = EconomyCellClassSatisfaction::ONE;
    const std::vector<int32_t> prof_classes = {0, 1, 2, 3, 4, 5, 6};
    int64_t sat = 0;

    // 1. Screenshot regression: 1 impoverished artisan (13% sat, ~2% influence)
    // alongside 42 content residents must NOT trigger discontent.
    {
        EconomyCellClassSatisfaction calc(3);
        calc.accumulate(0, prof_classes, 42, 0, 0, ONE * 80 / 100, sat, sat_add, sat_mul);
        calc.accumulate(1, prof_classes, 1, 0, 1, ONE * 13 / 100, sat, sat_add, sat_mul);
        const auto worst = calc.worst(sat, sat_add, sat_mul, sat_mul_div);
        expect("1 impoverished artisan out of 43 (~2% influence) is filtered out",
            worst.class_index == 0 && !worst.discontent());
    }

    // 2. Boundary below 15%: 149 / 1000 = 14.9% influence must be refused.
    {
        EconomyCellClassSatisfaction calc(2);
        calc.accumulate(0, prof_classes, 851, 0, 0, ONE * 80 / 100, sat, sat_add, sat_mul);
        calc.accumulate(1, prof_classes, 149, 0, 0, ONE * 10 / 100, sat, sat_add, sat_mul);
        const auto worst = calc.worst(sat, sat_add, sat_mul, sat_mul_div);
        expect("14.9% influence unhappy class is refused",
            worst.class_index == 0 && !worst.discontent());
    }

    // 3. Exact boundary 15.0%: 150 / 1000 = 15.0% influence must be accepted.
    {
        EconomyCellClassSatisfaction calc(2);
        calc.accumulate(0, prof_classes, 850, 0, 0, ONE * 80 / 100, sat, sat_add, sat_mul);
        calc.accumulate(1, prof_classes, 150, 0, 0, ONE * 10 / 100, sat, sat_add, sat_mul);
        const auto worst = calc.worst(sat, sat_add, sat_mul, sat_mul_div);
        expect("15.0% influence unhappy class triggers discontent",
            worst.class_index == 1 && worst.discontent());
    }

    // 4. Small headcount with high owner + wealth influence (>= 15%) must be accepted.
    // Class 0: 80 pop, 0 owners, 0 funds -> influence = 80
    // Class 1: 2 pop, 2 owners (+4), 14,000,000 funds (+14) -> influence = 20 (20/100 = 20%)
    {
        EconomyCellClassSatisfaction calc(2);
        calc.accumulate(0, prof_classes, 80, 0, 0, ONE * 85 / 100, sat, sat_add, sat_mul);
        calc.accumulate(1, prof_classes, 2, 2, 14000000, ONE * 20 / 100, sat, sat_add, sat_mul);
        const auto worst = calc.worst(sat, sat_add, sat_mul, sat_mul_div);
        expect("small elite class with >= 15% wealth/owner influence still triggers discontent",
            worst.class_index == 1 && worst.discontent());
    }

    // 5. All classes below 15% influence (7 equal classes at ~14.28% each) -> no alert.
    {
        EconomyCellClassSatisfaction calc(7);
        for (int32_t c = 0; c < 7; ++c) {
            calc.accumulate(c, prof_classes, 10, 0, 0, ONE * 10 / 100, sat, sat_add, sat_mul);
        }
        const auto worst = calc.worst(sat, sat_add, sat_mul, sat_mul_div);
        expect("all classes below 15% influence yields no discontent",
            worst.class_index == -1 && worst.severity_q16 == 0 && !worst.discontent());
    }

    std::cout << "=== economy_cell_class_satisfaction_test: checks=" << g_checks
              << " failures=" << g_failures << " ===\n";
    return g_failures == 0 ? 0 : 1;
}
