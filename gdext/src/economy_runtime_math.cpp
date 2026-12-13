#include "economy_runtime.h"
#include "runtime_switch_registry.h"
#include <algorithm>
#include <cstdint>
#include <limits>
#include <cstdlib>
#include <cstring>
#include <cstdio>

#if defined(_MSC_VER) && defined(_M_X64)
#include <intrin.h>
#endif

namespace pk {

uint64_t economy_magnitude_i64(int64_t value) {
    return value >= 0 ? static_cast<uint64_t>(value)
                      : static_cast<uint64_t>(-(value + 1)) + 1ULL;
}

int64_t economy_clamp_i64_from_unsigned(uint64_t magnitude, bool negative,
                                        int64_t &saturation_count) {
    constexpr uint64_t POS_MAX = static_cast<uint64_t>(std::numeric_limits<int64_t>::max());
    constexpr uint64_t NEG_MAX = POS_MAX + 1ULL;
    if ((!negative && magnitude > POS_MAX) || (negative && magnitude > NEG_MAX)) {
        ++saturation_count;
        return negative ? std::numeric_limits<int64_t>::min()
                        : std::numeric_limits<int64_t>::max();
    }
    if (negative) {
        if (magnitude == NEG_MAX) return std::numeric_limits<int64_t>::min();
        return -static_cast<int64_t>(magnitude);
    }
    return static_cast<int64_t>(magnitude);
}

int64_t NativeEconomyRuntime::saturating_add(int64_t a, int64_t b, int64_t &sat) {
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

int64_t NativeEconomyRuntime::saturating_sub(int64_t a, int64_t b, int64_t &sat) {
    if (b == std::numeric_limits<int64_t>::min()) {
        if (a >= 0) {
            ++sat;
            return std::numeric_limits<int64_t>::max();
        }
        return a - b;
    }
    return saturating_add(a, -b, sat);
}

int64_t NativeEconomyRuntime::saturating_mul(int64_t a, int64_t b, int64_t &sat) {
    if (a == 0 || b == 0) return 0;
    const bool negative = (a < 0) ^ (b < 0);
    const uint64_t ua = economy_magnitude_i64(a);
    const uint64_t ub = economy_magnitude_i64(b);
#if defined(_MSC_VER) && defined(_M_X64)
    uint64_t high = 0;
    const uint64_t product = _umul128(ua, ub, &high);
#else
    const unsigned __int128 wide = static_cast<unsigned __int128>(ua) * ub;
    const uint64_t high = static_cast<uint64_t>(wide >> 64);
    const uint64_t product = static_cast<uint64_t>(wide);
#endif
    // 高位即可判断乘积是否溢出，避免为每次乘法额外执行一次整数除法。
    if (high != 0) {
        ++sat;
        return negative ? std::numeric_limits<int64_t>::min()
                        : std::numeric_limits<int64_t>::max();
    }
    return economy_clamp_i64_from_unsigned(product, negative, sat);
}

int64_t NativeEconomyRuntime::mul_div_sat(int64_t a, int64_t b, int64_t divisor,
                                          int64_t &sat) {
    if (divisor == 0) {
        ++sat;
        return ((a < 0) ^ (b < 0)) ? std::numeric_limits<int64_t>::min()
                                    : std::numeric_limits<int64_t>::max();
    }
    static const bool scalar_identity = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_MUL_DIV_SCALAR);
        return value && std::strcmp(value, "1") == 0;
    }();
    if (!scalar_identity) {
        // Exact cancellation in the original wide product, including INT64_MIN
        // and negative divisors. The result is an existing int64 operand, so
        // neither rounding nor saturation occurs. Neutral Q16 factors dominate
        // the economy's scaling chains and need no multiply/divide machinery.
        if (b == divisor) return a;
        if (a == divisor) return b;
    }
    const bool negative = (a < 0) ^ (b < 0) ^ (divisor < 0);
    const uint64_t ua = economy_magnitude_i64(a);
    const uint64_t ub = economy_magnitude_i64(b);
    const uint64_t ud = economy_magnitude_i64(divisor);
    if (ua == 0 || ub == 0) return 0;
#if defined(_MSC_VER) && defined(_M_X64)
    uint64_t hi = 0;
    const uint64_t lo = _umul128(ua, ub, &hi);
#else
    const unsigned __int128 product = static_cast<unsigned __int128>(ua) * ub;
    const uint64_t hi = static_cast<uint64_t>(product >> 64);
    const uint64_t lo = static_cast<uint64_t>(product);
#endif
    if (hi == 0) {
        // 最常用的 Q16 / 整数缩放无需通用除法；负数仍按原 magnitude 截断。
        const uint64_t quotient = ud == Q16_ONE ? lo >> 16 : (ud == 1 ? lo : lo / ud);
        return economy_clamp_i64_from_unsigned(quotient, negative, sat);
    }
#if defined(_MSC_VER) && defined(_M_X64)
    if (hi >= ud) {
        ++sat;
        return negative ? std::numeric_limits<int64_t>::min()
                        : std::numeric_limits<int64_t>::max();
    }
    uint64_t remainder = 0;
    const uint64_t quotient = _udiv128(hi, lo, ud, &remainder);
    return economy_clamp_i64_from_unsigned(quotient, negative, sat);
#else
    const unsigned __int128 quotient = product / ud;
    const unsigned __int128 limit = static_cast<unsigned __int128>(
        negative ? static_cast<uint64_t>(std::numeric_limits<int64_t>::max()) + 1ULL
                 : static_cast<uint64_t>(std::numeric_limits<int64_t>::max()));
    if (quotient > limit) {
        ++sat;
        return negative ? std::numeric_limits<int64_t>::min()
                        : std::numeric_limits<int64_t>::max();
    }
    return economy_clamp_i64_from_unsigned(static_cast<uint64_t>(quotient), negative, sat);
#endif
}

int64_t NativeEconomyRuntime::inventory_adjusted_cost_pressure(
        int64_t cost, int64_t inventory, int64_t &sat) {
    if (cost <= 0 || inventory >= 0) return cost;
    // Retain a 40% floor on upward cost anchoring even under full glut (-1.0)
    // so overstock can discount below unit cost to clear without collapsing to
    // a tiny fraction of production cost.
    constexpr int64_t MIN_SUPPORT_Q16 = (Q16_ONE * 40) / 100;
    const int64_t remaining_q16 = std::max<int64_t>(0, Q16_ONE + inventory);
    const int64_t scale_q16 = MIN_SUPPORT_Q16 + mul_div_sat(
        Q16_ONE - MIN_SUPPORT_Q16, remaining_q16, Q16_ONE, sat);
    return mul_div_sat(cost, scale_q16, Q16_ONE, sat);
}

int64_t NativeEconomyRuntime::pow_q16(int64_t ratio_q16, int64_t exponent_q16,
                                      int64_t &sat) {
    const auto compute = [&](int64_t &sat) -> int64_t {
    if (ratio_q16 <= 0) return exponent_q16 <= 0 ? Q16_ONE : 0;
    uint64_t x_q32 = static_cast<uint64_t>(ratio_q16) << 16;
    int32_t integer_log = 0;
    while (x_q32 < (1ULL << 32)) {
        x_q32 <<= 1;
        --integer_log;
        if (integer_log < -31) return 0;
    }
    while (x_q32 >= (2ULL << 32)) {
        x_q32 >>= 1;
        ++integer_log;
        if (integer_log > 31) break;
    }
    uint32_t fractional_log = 0;
    for (int32_t bit = 15; bit >= 0; --bit) {
#if defined(_MSC_VER) && defined(_M_X64)
        uint64_t hi = 0;
        const uint64_t lo = _umul128(x_q32, x_q32, &hi);
        x_q32 = (hi << 32) | (lo >> 32);
#else
        x_q32 = static_cast<uint64_t>((static_cast<unsigned __int128>(x_q32) * x_q32) >> 32);
#endif
        if (x_q32 >= (2ULL << 32)) {
            x_q32 >>= 1;
            fractional_log |= 1U << bit;
        }
    }
    const int64_t log_q16 = static_cast<int64_t>(integer_log) * Q16_ONE + fractional_log;
    const int64_t exponent_value = mul_div_sat(log_q16, exponent_q16, Q16_ONE, sat);
    int64_t integer_exp = exponent_value / Q16_ONE;
    int64_t fractional_exp = exponent_value % Q16_ONE;
    if (fractional_exp < 0) {
        fractional_exp += Q16_ONE;
        --integer_exp;
    }
    static constexpr uint64_t EXP2_FRAC_Q32[16] = {
        6074001000ULL, 5107605667ULL, 4683695048ULL, 4485121744ULL,
        4389014833ULL, 4341736423ULL, 4318288544ULL, 4306612134ULL,
        4300785774ULL, 4297875550ULL, 4296421177ULL, 4295694175ULL,
        4295330720ULL, 4295149004ULL, 4295058149ULL, 4295012722ULL,
    };
    uint64_t out_q32 = 1ULL << 32;
    for (int32_t i = 0; i < 16; ++i) {
        if ((fractional_exp & (1LL << (15 - i))) == 0) continue;
#if defined(_MSC_VER) && defined(_M_X64)
        uint64_t hi = 0;
        const uint64_t lo = _umul128(out_q32, EXP2_FRAC_Q32[i], &hi);
        out_q32 = (hi << 32) | (lo >> 32);
#else
        out_q32 = static_cast<uint64_t>(
            (static_cast<unsigned __int128>(out_q32) * EXP2_FRAC_Q32[i]) >> 32);
#endif
    }
    if (integer_exp >= 0) {
        if (integer_exp >= 31 || out_q32 > (std::numeric_limits<uint64_t>::max() >> integer_exp)) {
            ++sat;
            return std::numeric_limits<int64_t>::max();
        }
        out_q32 <<= integer_exp;
    } else {
        if (integer_exp <= -63) return 0;
        out_q32 >>= -integer_exp;
    }
    return economy_clamp_i64_from_unsigned(out_q32 >> 16, false, sat);
    };
    static const bool disabled = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_POW_CACHE_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    static const bool verify = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_MEMO_VERIFY);
        return value && std::strcmp(value, "1") == 0;
    }();
    if (disabled) return compute(sat);
    // 只缓存纯整数函数的完整输入，碰撞只会覆盖，不会把别的输入当命中。
    // 不使用近似幂函数，不依赖世界/物价版本；线程私有且容量固定。
    struct Entry {
        int64_t ratio = -1, exponent = 0, value = 0, saturations = 0;
    };
    static thread_local std::array<Entry, 4096> entries;
    uint64_t key = static_cast<uint64_t>(ratio_q16) * 0x9e3779b97f4a7c15ULL ^
        static_cast<uint64_t>(exponent_q16);
    key = (key ^ (key >> 30)) * 0xbf58476d1ce4e5b9ULL;
    key = (key ^ (key >> 27)) * 0x94d049bb133111ebULL;
    Entry &entry = entries[(key ^ (key >> 31)) & (entries.size() - 1)];
    // ratio=-1 是未初始化哨兵，只对正 ratio 使用缓存。
    if (ratio_q16 > 0 && entry.ratio == ratio_q16 && entry.exponent == exponent_q16) {
        if (verify) {
            int64_t reference_sat = 0;
            if (compute(reference_sat) != entry.value || reference_sat != entry.saturations) {
                std::fprintf(stderr, "[pow-q16-cache-mismatch] ratio=%lld exponent=%lld\n",
                    static_cast<long long>(ratio_q16), static_cast<long long>(exponent_q16));
                std::abort();
            }
        }
        sat += entry.saturations;
        return entry.value;
    }
    const int64_t before = sat;
    const int64_t value = compute(sat);
    if (ratio_q16 > 0) entry = {ratio_q16, exponent_q16, value, sat - before};
    return value;
}

void NativeEconomyRuntime::formula_fixed_per_capita(const FormulaBatchInput &in,
                                                     int64_t *out, int64_t &sat) {
    const int64_t base_qty = in.param_count > 0 ? std::max<int64_t>(0, in.params[0]) : 0;
    const int64_t epoch_qty = saturating_mul(base_qty, std::max(1, in.dt_days), sat);
    for (int32_t i = 0; i < in.count; ++i)
        out[i] = saturating_mul(in.population[i], epoch_qty, sat);
}

void NativeEconomyRuntime::formula_income_price_linear(const FormulaBatchInput &in,
                                                        int64_t *out, int64_t &sat) {
    const int64_t base_qty = in.param_count > 0 ? std::max<int64_t>(0, in.params[0]) : 0;
    const int64_t ref_income = in.param_count > 1 ? std::max<int64_t>(1, in.params[1]) : MONEY_SCALE;
    const int64_t income_weight = in.param_count > 2 ? in.params[2] : Q16_ONE;
    const int64_t ref_price = in.param_count > 3 ? std::max<int64_t>(1, in.params[3]) : MONEY_SCALE;
    const int64_t price_elasticity = in.param_count > 4 ? in.params[4] : Q16_ONE;
    const int64_t min_factor = in.param_count > 5 ? std::max<int64_t>(0, in.params[5]) : 0;
    const int64_t max_factor = in.param_count > 6 ? std::max<int64_t>(min_factor, in.params[6]) : Q16_ONE * 4;
    for (int32_t i = 0; i < in.count; ++i) {
        const int64_t pop = std::max<int64_t>(1, in.population[i]);
        const int64_t income_pc = in.income_ema[i] / pop;
        int64_t income_factor = saturating_add(
            Q16_ONE, mul_div_sat(income_pc - ref_income, income_weight, ref_income, sat), sat);
        int64_t price_factor = saturating_sub(
            Q16_ONE, mul_div_sat(static_cast<int64_t>(in.price) - ref_price,
                                price_elasticity, ref_price, sat), sat);
        income_factor = std::clamp(income_factor, min_factor, max_factor);
        price_factor = std::clamp(price_factor, min_factor, max_factor);
        int64_t qty = saturating_mul(in.population[i], base_qty, sat);
        qty = saturating_mul(qty, std::max(1, in.dt_days), sat);
        qty = mul_div_sat(qty, income_factor, Q16_ONE, sat);
        out[i] = mul_div_sat(qty, price_factor, Q16_ONE, sat);
    }
}

int32_t NativeEconomyRuntime::base_price_ceiling(
        int32_t /*reference*/, int32_t /*default_price*/, int64_t /*cost_anchor*/) {
    // No authored economic ceiling. Catalog reference_max_price is retained for
    // content/UI only; settlement clamps solely to the i32 numeric guard.
    return PRICE_NUMERIC_GUARD_MAX;
}

NativeEconomyRuntime::PriceCeilingState NativeEconomyRuntime::advance_price_ceiling(
        PriceCeilingState state, int32_t base, int32_t price, int64_t shortage,
        int32_t days, int32_t confirm_days, int32_t expand_bp, int32_t recover_bp) {
    state.limit = std::max(base, state.limit);
    // A local settlement represents at most five actual elapsed days. Replay
    // fixed daily integer steps so cadence never changes the confirmation clock.
    for (int32_t day = 0; day < std::clamp(days, 0, 5); ++day) {
        const bool confirmed = state.confirmation_days >= confirm_days;
        const bool release = int64_t(price) * 10 < int64_t(state.limit) * 7 ||
                             shortage * 10 <= Q16_ONE;
        if (confirmed) {
            if (release) state.confirmation_days = 0;
            else if (shortage >= Q16_ONE / 4) {
                const int64_t growth = (int64_t(state.limit) * expand_bp + 9999) / 10000;
                state.limit = static_cast<int32_t>(std::min<int64_t>(INT32_MAX,
                    int64_t(state.limit) + growth));
            }
        } else if (int64_t(price) * 5 >= int64_t(state.limit) * 4 &&
                   shortage >= Q16_ONE / 4) {
            ++state.confirmation_days;
        } else {
            state.confirmation_days = 0;
        }
        if (int64_t(price) * 10 < int64_t(state.limit) * 7 && shortage * 10 <= Q16_ONE) {
            const int64_t reduction = (int64_t(state.limit) * recover_bp + 9999) / 10000;
            state.limit = static_cast<int32_t>(std::max<int64_t>(base, state.limit - reduction));
        }
    }
    return state;
}

int64_t NativeEconomyRuntime::shape_price(int32_t ceiling, int64_t current_price,
        int64_t next_price, int64_t &sat, bool *headroom_damped,
        bool *catalog_bound, bool *minimum_tick) {
    if (minimum_tick) *minimum_tick = false;
    // Price V5 has no economic floor. Small positive prices are a UI
    // formatting concern; only the numeric minimum protects arithmetic.
    const int64_t catalog_min = PRICE_NUMERIC_GUARD_MIN;
    const int64_t catalog_max = std::min<int64_t>(
        PRICE_NUMERIC_GUARD_MAX, std::max<int64_t>(catalog_min, ceiling));
    // Only the final 20% of the current cap damps upward movement.
    // Contracting a cap never forces a markdown; falls keep their rate limit.
    const int64_t soft_start = catalog_max * 4 / 5;
    const int64_t catalog_span = catalog_max - soft_start;
    int64_t shaped = next_price;
    if (headroom_damped != nullptr) *headroom_damped = false;
    if (next_price > current_price && current_price >= soft_start && catalog_span > 0) {
        const int64_t headroom_q16 = mul_div_sat(
            std::max<int64_t>(0, catalog_max - current_price), Q16_ONE,
            catalog_span, sat);
        const int64_t damped = saturating_add(current_price, mul_div_sat(
            next_price - current_price, headroom_q16, Q16_ONE, sat), sat);
        if (headroom_damped != nullptr) *headroom_damped = damped != next_price;
        shaped = damped;
        if (shaped == current_price && current_price < catalog_max) {
            shaped = current_price + 1;
            if (minimum_tick) *minimum_tick = true;
        }
    }
    const int64_t bounded = std::clamp<int64_t>(shaped, catalog_min, std::max(catalog_max, current_price));
    if (catalog_bound != nullptr) *catalog_bound = bounded != shaped;
    return bounded;
}

} // namespace pk
