#include "economy_runtime.h"
#include "economy_cost_probe.h"
#include "country_api.h"
#include "runtime_switch_registry.h"
#include <algorithm>
#include <array>
#include <chrono>
#include <limits>
#include <utility>
#include <unordered_map>

namespace pk {

namespace {
using Clock = std::chrono::steady_clock;

double elapsed_ms(const Clock::time_point &start) {
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}

int64_t household_threshold_activation_q16(
        int64_t savings_months_q16, int32_t threshold_months_q16,
        int64_t & /*sat*/) {
    constexpr int64_t q16_one = 65536;
    if (threshold_months_q16 <= 0) return q16_one;
    if (savings_months_q16 < threshold_months_q16) return 0;
    const int64_t full = threshold_months_q16 + threshold_months_q16 / 4;
    if (savings_months_q16 >= full) return q16_one;
    return (savings_months_q16 - threshold_months_q16) * q16_one /
        std::max<int64_t>(1, full - threshold_months_q16);
}
} // namespace

int64_t NativeEconomyRuntime::interpolate_household_wealth_lut(
        int64_t wealth_ratio_q16,
        const std::array<int32_t, HOUSEHOLD_WEALTH_ANCHOR_COUNT> &lut,
        int64_t & /*sat*/) {
    const auto &anchors = HOUSEHOLD_WEALTH_ANCHORS_Q16;
    const int64_t ratio = std::clamp<int64_t>(
        wealth_ratio_q16, anchors.front(), anchors.back());
    const auto upper = std::upper_bound(
        anchors.begin(), anchors.end(), ratio);
    if (upper == anchors.begin()) return lut.front();
    if (upper == anchors.end()) return lut.back();
    const size_t hi = static_cast<size_t>(upper - anchors.begin());
    const size_t lo = hi - 1;
    const int64_t x0 = anchors[lo];
    const int64_t x1 = anchors[hi];
    const int64_t y0 = lut[lo];
    const int64_t y1 = lut[hi];
    return y0 + (y1 - y0) * (ratio - x0) / (x1 - x0);
}

void NativeEconomyRuntime::apply_wealth_quality_substitution(
        const Need &need, int64_t wealth_ratio_q16,
        std::array<int64_t, MAX_VARIANTS_PER_NEED> &cohort_variant_scores,
        int64_t &score_sum, int64_t &sat) const {
    if (score_sum <= 0 || wealth_ratio_q16 <= Q16_ONE) return;
    if (need.satisfaction_tier != SAT_DIM_COMFORT &&
        need.satisfaction_tier != SAT_DIM_LUXURY) return;
    const int32_t v_count = std::min<int32_t>(
        need.variant_count, MAX_VARIANTS_PER_NEED);
    if (v_count <= 1) return;
    int32_t max_grade_q16 = -1;
    int32_t min_grade_q16 = Q16_ONE + 1;
    int32_t active_count = 0;
    for (int32_t v = 0; v < v_count; ++v) {
        if (cohort_variant_scores[static_cast<size_t>(v)] <= 0) continue;
        const int32_t grade = _variants[static_cast<size_t>(
            need.variant_begin + v)].satisfaction_grade_q16;
        max_grade_q16 = std::max(max_grade_q16, grade);
        min_grade_q16 = std::min(min_grade_q16, grade);
        ++active_count;
    }
    if (active_count <= 1 || max_grade_q16 <= min_grade_q16) return;
    // Ramps linearly from 0 at 1.0x reference wealth to 1.0 at 4.0x+.
    const int64_t affluence_q16 = std::clamp<int64_t>(
        (wealth_ratio_q16 - Q16_ONE) / 3, 0, Q16_ONE);
    if (affluence_q16 <= 0) return;
    int64_t new_sum = 0;
    for (int32_t v = 0; v < v_count; ++v) {
        const int64_t old_score = cohort_variant_scores[static_cast<size_t>(v)];
        if (old_score <= 0) continue;
        const int32_t grade = _variants[static_cast<size_t>(
            need.variant_begin + v)].satisfaction_grade_q16;
        const int64_t gap_q16 = std::max<int64_t>(0, max_grade_q16 - grade);
        int64_t adjusted = old_score;
        if (gap_q16 == 0) {
            const int64_t boost_q16 = Q16_ONE + affluence_q16 * 2;
            adjusted = std::max<int64_t>(1, mul_div_sat(
                old_score, boost_q16, Q16_ONE, sat));
        } else {
            const int64_t penalty_q16 = std::clamp<int64_t>(
                (affluence_q16 * gap_q16 * 2) / Q16_ONE,
                0, (Q16_ONE * 15) / 16);
            adjusted = std::max<int64_t>(1, mul_div_sat(
                old_score, Q16_ONE - penalty_q16, Q16_ONE, sat));
        }
        cohort_variant_scores[static_cast<size_t>(v)] = adjusted;
        new_sum = saturating_add(new_sum, adjusted, sat);
    }
    score_sum = new_sum;
}

int64_t NativeEconomyRuntime::variant_unit_price(int32_t market, int32_t variant_id,
                                                  int64_t &sat) const {
    if (market < 0 || market >= market_store().market_count.get() || variant_id < 0 ||
        variant_id >= static_cast<int32_t>(_variants.size())) return 1;
    const int32_t anchor_cell = market_anchor_cell(market);
    const VariantChoice &variant = _variants[variant_id];
    GoodsBill bill;
    for (int32_t c = 0; c < variant.component_count; ++c) {
        const NeedComponent &component = _components[variant.component_begin + c];
        bill.add(effective_household_good_quantity(
                     anchor_cell, component.good_id, component.qty_per_need, sat),
                 market_store().price[market_store().index(market, component.good_id)], sat);
    }
    return std::max<int64_t>(1, bill.total(sat));
}

void NativeEconomyRuntime::build_demand_basis(
        int32_t market, const EnvironmentSample &sample,
        std::vector<int64_t> &variant_scores, std::vector<int64_t> &variant_prices,
        std::vector<int64_t> &need_score_sums, std::vector<int64_t> &need_composites,
        std::vector<int64_t> &need_environment, int64_t &sat) const {
    EconomyCostProbe cost("demand_basis.compute", _current_day.get(), 1);
    static thread_local bool reference_call = false;
    static const bool disabled = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_PREVIEW_BASIS_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    static const bool verify = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_MEMO_VERIFY);
        return value && std::strcmp(value, "1") == 0;
    }();
    const bool reuse = !disabled && !reference_call &&
        _preview_need_basis_source.size() == _needs.size();
    static const bool price_basis_disabled = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_VARIANT_PRICE_BASIS_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    const bool reuse_prices = reuse && !price_basis_disabled;
    thread_local std::vector<VariantPriceBasis> price_basis;
    if (reuse_prices) price_basis.assign(_variants.size(), VariantPriceBasis{});
    uint64_t reused_prices = 0, computed_prices = 0;
    const int64_t initial_sat = sat;
    std::vector<int64_t> need_saturations(reuse ? _needs.size() : 0, 0);
    uint64_t reused = 0;
    variant_scores.assign(_variants.size(), 0);
    variant_prices.assign(_variants.size(), 1);
    need_score_sums.assign(_needs.size(), 0);
    need_composites.assign(_needs.size(), 0);
    need_environment.assign(_needs.size(), Q16_ONE);
    const int32_t anchor_cell = market_anchor_cell(market);
    const int32_t country = _epoch_active && anchor_cell >= 0 &&
            anchor_cell < static_cast<int32_t>(_epoch_cell_country.size())
        ? _epoch_cell_country[anchor_cell] : -1;
    for (int32_t need_index = 0; need_index < static_cast<int32_t>(_needs.size()); ++need_index) {
        const Need &need = _needs[need_index];
        const int32_t source = reuse ? _preview_need_basis_source[need_index] : need_index;
        if (source < need_index) {
            const Need &original = _needs[source];
            std::copy_n(variant_scores.begin() + original.variant_begin,
                need.variant_count, variant_scores.begin() + need.variant_begin);
            std::copy_n(variant_prices.begin() + original.variant_begin,
                need.variant_count, variant_prices.begin() + need.variant_begin);
            need_score_sums[need_index] = need_score_sums[source];
            need_composites[need_index] = need_composites[source];
            need_environment[need_index] = need_environment[source];
            need_saturations[need_index] = need_saturations[source];
            sat += need_saturations[source];
            ++reused;
            continue;
        }
        const int64_t before = sat;
        int64_t score_sum = 0;
        int64_t preference_sum = 0;
        need_environment[need_index] =
            sample_environment_curve(need.quantity_env_curve, sample);
        for (int32_t v = 0; v < need.variant_count; ++v) {
            const int32_t variant_id = need.variant_begin + v;
            const VariantChoice &variant = _variants[variant_id];
            const size_t availability_index =
                static_cast<size_t>(std::max(0, country)) * _variants.size() +
                static_cast<size_t>(variant_id);
            const bool technology_available = country >= 0 &&
                country < _epoch_country_count &&
                availability_index < _epoch_country_variant_available.size()
                ? _epoch_country_variant_available[availability_index] != 0
                : [&]() {
                    for (int32_t c = 0; c < variant.component_count; ++c) {
                        const NeedComponent &component =
                            _components[variant.component_begin + c];
                        if (!good_available(
                                anchor_cell, component.good_id, true)) return false;
                    }
                    return true;
                }();
            if (!technology_available) continue;
            const int32_t price_source = reuse_prices ? variant.price_basis_source : -1;
            VariantPriceBasis *price_entry = price_source >= 0 &&
                    price_source < static_cast<int32_t>(price_basis.size())
                ? &price_basis[price_source] : nullptr;
            int64_t unit_price = 1, elasticity_factor = 0;
            if (price_entry != nullptr && price_entry->ready) {
                unit_price = price_entry->unit_price;
                elasticity_factor = price_entry->elasticity_factor;
                sat += price_entry->saturations;
                ++reused_prices;
            } else {
                const int64_t price_sat_before = sat;
                unit_price = variant_unit_price(market, variant_id, sat);
                const int64_t price_ratio = mul_div_sat(
                    variant.reference_unit_price, Q16_ONE, unit_price, sat);
                elasticity_factor = pow_q16(std::max<int64_t>(1, price_ratio),
                    variant.price_elasticity_q16, sat);
                if (price_entry != nullptr)
                    *price_entry = {unit_price, elasticity_factor, sat - price_sat_before, true, true};
                ++computed_prices;
            }
            const int64_t effective_pref = variant_effective_preference_q16(variant);
            int64_t score = mul_div_sat(
                effective_pref,
                elasticity_factor, Q16_ONE, sat);
            score = mul_div_sat(score,
                sample_environment_curve(variant.preference_env_curve, sample), Q16_ONE, sat);
            score = std::max<int64_t>(0, score);
            variant_prices[variant_id] = unit_price;
            variant_scores[variant_id] = score;
            score_sum = saturating_add(score_sum, score, sat);
            preference_sum = saturating_add(
                preference_sum, std::max<int64_t>(1, effective_pref), sat);
        }
        need_score_sums[need_index] = score_sum;
        const int64_t raw_composite = score_sum > 0
            ? mul_div_sat(score_sum, Q16_ONE, std::max<int64_t>(1, preference_sum), sat)
            : 0;
        const bool is_survival_food = need.stable_id >= 0 &&
            need.stable_id < static_cast<int32_t>(_survival_food_need_mask.size()) &&
            _survival_food_need_mask[need.stable_id] != 0;
        const int64_t base_cap_q16 = is_survival_food
            ? Q16_ONE * 2
            : (need.satisfaction_tier >= SAT_DIM_LUXURY
                ? Q16_ONE * 32
                : (need.satisfaction_tier >= SAT_DIM_COMFORT ? Q16_ONE * 16 : Q16_ONE * 8));
        const int64_t composite_cap_q16 = _elasticity_scales_q16[ELASTICITY_PRICE_CAP] == Q16_ONE
            ? base_cap_q16
            : std::max<int64_t>(need.price_quantity_floor_q16,
                mul_div_sat(base_cap_q16, _elasticity_scales_q16[ELASTICITY_PRICE_CAP], Q16_ONE, sat));
        need_composites[need_index] = raw_composite > 0
            ? std::clamp<int64_t>(pow_q16(
                std::max<int64_t>(1, raw_composite),
                need.price_quantity_elasticity_q16, sat),
                need.price_quantity_floor_q16, composite_cap_q16)
            : 0;
        if (reuse) need_saturations[need_index] = sat - before;
    }
    EconomyCostProbe::record("demand_basis.needs_reused", _current_day.get(), 0.0, reused);
    EconomyCostProbe::record("demand_basis.price_reused", _current_day.get(), 0.0, reused_prices);
    EconomyCostProbe::record("demand_basis.price_computed", _current_day.get(), 0.0, computed_prices);
    if (reuse && verify) {
        std::vector<int64_t> scores, prices, sums, composites, environment;
        int64_t reference_sat = initial_sat;
        reference_call = true;
        build_demand_basis(market, sample, scores, prices, sums, composites,
            environment, reference_sat);
        reference_call = false;
        if (scores != variant_scores || prices != variant_prices ||
                sums != need_score_sums || composites != need_composites ||
                environment != need_environment || reference_sat != sat) {
            std::fprintf(stderr, "[demand-basis-reuse-mismatch] day=%lld market=%d\n",
                static_cast<long long>(_current_day.get()), market);
            std::abort();
        }
    }
}

int64_t NativeEconomyRuntime::desired_need_units(
        int32_t slot, int32_t need_index, int32_t dt_days,
        int64_t environment_factor_q16, int64_t composite_factor_q16,
        int64_t &sat) const {
    const int64_t funds = slot >= 0 && slot < static_cast<int32_t>(population_store().funds.size())
        ? population_store().funds[slot] : 0;
    return desired_need_units_for_funds(
        slot, need_index, dt_days, environment_factor_q16,
        composite_factor_q16, funds, sat);
}

int64_t NativeEconomyRuntime::desired_need_units_for_funds(
        int32_t slot, int32_t need_index, int32_t dt_days,
        int64_t environment_factor_q16, int64_t composite_factor_q16,
        int64_t funds, int64_t &sat) const {
    if (slot < 0 || slot >= static_cast<int32_t>(population_store().active.size()) ||
        population_store().active[slot] == 0 || need_index < 0 ||
        need_index >= static_cast<int32_t>(_needs.size())) return 0;
    const int64_t population = std::max<int64_t>(0, population_store().population[slot]);
    return desired_need_units_for_actor(
        slot, need_index, dt_days, environment_factor_q16,
        composite_factor_q16, population, funds, sat);
}

int64_t NativeEconomyRuntime::tech_consumption_factor_q16(
        int32_t cell, const Need &need, int64_t &/*sat*/) const {
    if (cell < 0 || cell >= _cell_count.get()) return Q16_ONE;
    if (need.stable_id >= 0 && need.stable_id < static_cast<int32_t>(_survival_food_need_mask.size()) &&
        _survival_food_need_mask[need.stable_id] != 0) return Q16_ONE;
    const int32_t era = satisfaction_country_era_index(cell);
    if (era <= 1) return Q16_ONE;
    const size_t idx = static_cast<size_t>(std::clamp(era, 0, 10));
    static constexpr std::array<int32_t, 11> COMFORT = {
        65536, 65536, 68813, 73400, 79954, 88474, 96993, 106168, 114688, 126157, 137626};
    static constexpr std::array<int32_t, 11> LUXURY = {
        65536, 65536, 70779, 77332, 86508, 98304, 111411, 124518, 137626, 154010, 170394};
    if (need.satisfaction_tier >= SAT_DIM_LUXURY) return LUXURY[idx];
    return need.satisfaction_tier >= SAT_DIM_COMFORT ? COMFORT[idx] : Q16_ONE;
}

int64_t NativeEconomyRuntime::wealth_reference_per_capita_for_cell(
        int32_t cell, int64_t &sat) const {
    const int64_t base_ref = std::max<int64_t>(1, _wealth_reference_per_capita);
    if (cell < 0 || cell >= static_cast<int32_t>(_cell_wealth_price_index_q16.size()))
        return base_ref;
    const int32_t cpi_q16 = _cell_wealth_price_index_q16[static_cast<size_t>(cell)];
    if (cpi_q16 <= 0) return base_ref;
    return std::max<int64_t>(1, mul_div_sat(base_ref, cpi_q16, Q16_ONE, sat));
}

int64_t NativeEconomyRuntime::desired_need_units_for_actor(
        int32_t slot, int32_t need_index, int32_t dt_days,
        int64_t environment_factor_q16, int64_t composite_factor_q16,
        int64_t actor_population, int64_t actor_funds, int64_t &sat) const {
    if (slot < 0 || slot >= static_cast<int32_t>(population_store().active.size()) ||
        population_store().active[slot] == 0 || need_index < 0 ||
        need_index >= static_cast<int32_t>(_needs.size())) return 0;
    const uint32_t signature_id = population_store().signature_id[slot];
    if (signature_id >= _signatures.size()) return 0;
    const Signature &signature = _signatures[signature_id];
    const Need &need = _needs[need_index];
    const int64_t population = std::max<int64_t>(0, actor_population);
    if (population <= 0) return 0;
    const int32_t page = slot / COHORT_PAGE_SIZE;
    const int32_t cell = page >= 0 &&
            page < static_cast<int32_t>(population_store().page_cell.size())
        ? population_store().page_cell[page] : -1;
    const int64_t wealth_pc = std::max<int64_t>(0, actor_funds) / population;
    const int64_t local_wealth_ref = wealth_reference_per_capita_for_cell(cell, sat);
    const int64_t wealth_ratio_q16 = mul_div_sat(
        wealth_pc, Q16_ONE, local_wealth_ref, sat);
    int64_t wealth_factor = interpolate_household_wealth_lut(
        wealth_ratio_q16, need.wealth_lut_q16, sat);
    wealth_factor = std::clamp<int64_t>(wealth_factor,
                                        need.wealth_min_q16, need.wealth_max_q16);
    const int64_t raw_tech = tech_consumption_factor_q16(cell, need, sat);
    // Engel's law + diminishing MPC: era lift activates at 2x..64x wealth_ratio.
    const int64_t affluence_q16 = (wealth_ratio_q16 <= Q16_ONE * 2 || wealth_ratio_q16 >= Q16_ONE * 64) ? 0
        : (wealth_ratio_q16 <= Q16_ONE * 6 ? mul_div_sat(wealth_ratio_q16 - Q16_ONE * 2, Q16_ONE, Q16_ONE * 4, sat)
        : (wealth_ratio_q16 <= Q16_ONE * 32 ? Q16_ONE
        : mul_div_sat(Q16_ONE * 64 - wealth_ratio_q16, Q16_ONE, Q16_ONE * 32, sat)));
    const int64_t eff_tech = Q16_ONE + mul_div_sat(raw_tech - Q16_ONE, affluence_q16, Q16_ONE, sat);
    const int64_t effective_wealth_factor = std::min<int64_t>(need.wealth_max_q16,
        saturating_add(wealth_factor, mul_div_sat(std::min<int64_t>(wealth_factor, Q16_ONE * 4),
            eff_tech - Q16_ONE, Q16_ONE, sat), sat));
    int64_t desired = saturating_mul(population, need.base_qty_per_person, sat);
    desired = saturating_mul(desired, std::max(1, dt_days), sat);
    desired = mul_div_sat(desired, effective_wealth_factor, Q16_ONE, sat);
    desired = mul_div_sat(desired, environment_factor_q16, Q16_ONE, sat);
    const int64_t ethnicity_factor = _ethnicity_need_factor_q16[
        static_cast<size_t>(signature.ethnicity_id) * _need_ids.size() + need.stable_id];
    desired = mul_div_sat(desired, ethnicity_factor, Q16_ONE, sat);
    desired = mul_div_sat(desired, composite_factor_q16, Q16_ONE, sat);
    // Family consumption preference is a cohort-level demand overlay. It is
    // intentionally applied before market ordering so the cohort still emits
    // one conserved order stream and anonymous population remains neutral.
    desired = mul_div_sat(desired,
        family_consumption_factor_q16(slot, need.stable_id), Q16_ONE, sat);
    return std::max<int64_t>(0, desired);
}

void NativeEconomyRuntime::compute_cohort_demand_preview(
        int32_t slot, int32_t market, const EnvironmentSample &sample,
        const std::vector<int32_t> *price_override, int64_t funds_override,
        std::vector<int64_t> &good_per_capita_daily, int64_t &sat) const {
    EconomyCostProbe cost("cohort_demand_preview", _current_day.get(), 1);
    const int64_t preview_saturation_before = sat;
    good_per_capita_daily.assign(market_store().good_count.get(), 0);
    if (slot < 0 || slot >= static_cast<int32_t>(population_store().active.size()) ||
        population_store().active[slot] == 0 || market < 0 || market >= market_store().market_count.get())
        return;
    const uint32_t signature_id = population_store().signature_id[slot];
    if (signature_id >= _signatures.size()) return;
    LivingCostMemoState::PreviewBasis local_basis;
    const LivingCostMemoState::PreviewBasis *basis = nullptr;
    auto &memo = living_cost_memo_state();
    const int32_t slot_page = slot / COHORT_PAGE_SIZE;
    const int32_t slot_cell = slot_page >= 0 &&
            slot_page < static_cast<int32_t>(population_store().page_cell.size())
        ? population_store().page_cell[slot_page] : -1;
    const int32_t anchor_cell = slot_cell >= 0 && slot_cell < _cell_count.get()
        ? slot_cell : market_anchor_cell(market);
    const bool country_snapshot_ready = _epoch_active ||
        (memo.owner == this && memo.frozen_country_preview);
    const int32_t country = country_snapshot_ready && anchor_cell >= 0 &&
            anchor_cell < static_cast<int32_t>(_epoch_cell_country.size())
        ? _epoch_cell_country[anchor_cell] : -1;
    // Only derived propagation and post-settlement attribution hold stock,
    // supply, local production conditions and prices fixed for all actors.
    static thread_local bool reference_preview = false;
    const bool memo_active = !reference_preview && memo.depth > 0 && memo.owner == this &&
        (memo.frozen_price_overrides || (memo.frozen_country_preview && !price_override));
    // 非空价格只在显式冻结的归因范围复用；指针区分旧价格与本轮最终价格。
    // Basket prices use the cohort cell's physical consumption factors even
    // when attribution shares one market, country and environment sample.
    const int32_t local_cell = _local_factors.has_household_factor(anchor_cell) ? anchor_cell : -1;
    const std::array<int64_t, 11> memo_key{market, country, local_cell,
        sample.temperature_q16, sample.temperature_30d_q16, sample.moisture_q16,
        sample.plant_available_water_q16, sample.snow_q16, sample.weather_q16,
        sample.ready ? 1 : 0, static_cast<int64_t>(reinterpret_cast<uintptr_t>(price_override))};
    const auto cached = memo.previews.find(memo_key);
    const bool preview_cache_hit = memo_active && cached != memo.previews.end();
    if (preview_cache_hit) {
        basis = &cached->second;
        sat += cached->second.saturations;
        EconomyCostProbe::record("demand_preview.memo_hit", _current_day.get(), 0.0, 1);
    } else {
    EconomyCostProbe basis_cost("demand_preview.basis", _current_day.get(), 1);
    EconomyCostProbe::record("demand_preview.memo_miss", _current_day.get(), 0.0, 1);
    auto &variant_scores = local_basis.scores;
    auto &need_score_sums = local_basis.sums;
    auto &need_composites = local_basis.composites;
    auto &need_environment = local_basis.environment;
    variant_scores.assign(_variants.size(), 0);
    need_score_sums.assign(_needs.size(), 0);
    need_composites.assign(_needs.size(), 0);
    need_environment.assign(_needs.size(), Q16_ONE);
    const int64_t saturation_before = sat;
    std::vector<int64_t> need_saturations(_needs.size(), 0);
    int64_t reused_needs = 0;
    static const bool basis_disabled = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_PREVIEW_BASIS_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    const bool reuse_basis = memo_active && !basis_disabled;
    static const bool workset_disabled = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_ACTIVE_WORKSET_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    const bool filter_locked = memo_active && !workset_disabled;
    static const bool price_basis_disabled = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_VARIANT_PRICE_BASIS_DISABLE);
        return value && std::strcmp(value, "1") == 0;
    }();
    const bool reuse_prices = reuse_basis && !price_basis_disabled;
    thread_local std::vector<VariantPriceBasis> price_basis;
    if (reuse_prices) price_basis.assign(_variants.size(), VariantPriceBasis{});
    uint64_t reused_prices = 0, computed_prices = 0;
    uint64_t locked_variants_skipped = 0;
    for (int32_t need_index = 0; need_index < static_cast<int32_t>(_needs.size()); ++need_index) {
        const Need &need = _needs[need_index];
        const int32_t source = reuse_basis &&
                _preview_need_basis_source.size() == _needs.size()
            ? _preview_need_basis_source[need_index] : need_index;
        if (source < need_index) {
            const Need &original = _needs[source];
            std::copy_n(variant_scores.begin() + original.variant_begin,
                need.variant_count, variant_scores.begin() + need.variant_begin);
            need_score_sums[need_index] = need_score_sums[source];
            need_composites[need_index] = need_composites[source];
            need_environment[need_index] = need_environment[source];
            // Replay diagnostic events too, including discarded unavailable
            // variants, exactly as the full computation would have done.
            need_saturations[need_index] = need_saturations[source];
            sat += need_saturations[source];
            ++reused_needs;
            continue;
        }
        const int64_t need_saturation_before = sat;
        int64_t score_sum = 0;
        int64_t preference_sum = 0;
        need_environment[need_index] = sample_environment_curve(need.quantity_env_curve, sample);
        for (int32_t v = 0; v < need.variant_count; ++v) {
            const int32_t variant_id = need.variant_begin + v;
            const VariantChoice &variant = _variants[variant_id];
            const size_t availability_index =
                static_cast<size_t>(std::max(0, country)) * _variants.size() +
                static_cast<size_t>(variant_id);
            bool available = country >= 0 && country < _epoch_country_count &&
                availability_index < _epoch_country_variant_available.size()
                ? _epoch_country_variant_available[availability_index] != 0
                : true;
            const bool needs_availability_lookup = country < 0 ||
                availability_index >= _epoch_country_variant_available.size();
            bool availability_checked = false;
            if (filter_locked && variant.preview_price_saturation_free) {
                // EPOCH_BEGIN 的预估发生在 _epoch_active 置位之前；此时沿用
                // 原路径的科技查询，只把它前移，不能让过滤只在周期中途生效。
                if (needs_availability_lookup) {
                    for (int32_t c = 0; c < variant.component_count; ++c)
                        available &= good_available(anchor_cell,
                            _components[variant.component_begin + c].good_id, true);
                    availability_checked = true;
                }
                if (!available) {
                    ++locked_variants_skipped;
                    continue;
                }
            }
            const int32_t price_source = reuse_prices ? variant.price_basis_source : -1;
            VariantPriceBasis *price_entry = price_source >= 0 &&
                    price_source < static_cast<int32_t>(price_basis.size())
                ? &price_basis[price_source] : nullptr;
            int64_t elasticity_factor = 0;
            if (price_entry != nullptr && price_entry->ready) {
                available = price_entry->available;
                elasticity_factor = price_entry->elasticity_factor;
                sat += price_entry->saturations;
                ++reused_prices;
            } else {
            const int64_t price_sat_before = sat;
            int64_t unit_price = 0;
            for (int32_t c = 0; c < variant.component_count; ++c) {
                const NeedComponent &component = _components[variant.component_begin + c];
                if (!availability_checked && needs_availability_lookup) {
                    available &=
                        good_available(anchor_cell, component.good_id, true);
                }
                const int32_t price = price_override != nullptr &&
                        component.good_id < static_cast<int32_t>(price_override->size())
                    ? (*price_override)[component.good_id]
                    : market_store().price[market_store().index(market, component.good_id)];
                unit_price = saturating_add(unit_price, mul_div_sat(
                    effective_household_good_quantity(
                        anchor_cell, component.good_id, component.qty_per_need, sat),
                    price, GOODS_SCALE, sat), sat);
            }
            if (available) {
                unit_price = std::max<int64_t>(1, unit_price);
                const int64_t price_ratio = mul_div_sat(
                    variant.reference_unit_price, Q16_ONE, unit_price, sat);
                elasticity_factor = pow_q16(std::max<int64_t>(1, price_ratio),
                    variant.price_elasticity_q16, sat);
            }
            if (price_entry != nullptr)
                *price_entry = {unit_price, elasticity_factor, sat - price_sat_before, available, true};
            ++computed_prices;
            }
            if (!available) continue;
            const int64_t effective_pref = variant_effective_preference_q16(variant);
            int64_t score = mul_div_sat(
                effective_pref,
                elasticity_factor, Q16_ONE, sat);
            score = mul_div_sat(score,
                sample_environment_curve(variant.preference_env_curve, sample), Q16_ONE, sat);
            score = std::max<int64_t>(0, score);
            variant_scores[variant_id] = score;
            score_sum = saturating_add(score_sum, score, sat);
            preference_sum = saturating_add(
                preference_sum, std::max<int64_t>(1, effective_pref), sat);
        }
        need_score_sums[need_index] = score_sum;
        const int64_t raw_composite = score_sum > 0
            ? mul_div_sat(score_sum, Q16_ONE, std::max<int64_t>(1, preference_sum), sat) : 0;
        const bool is_survival_food = need.stable_id >= 0 &&
            need.stable_id < static_cast<int32_t>(_survival_food_need_mask.size()) &&
            _survival_food_need_mask[need.stable_id] != 0;
        const int64_t base_cap_q16 = is_survival_food
            ? Q16_ONE * 2
            : (need.satisfaction_tier >= SAT_DIM_LUXURY
                ? Q16_ONE * 32
                : (need.satisfaction_tier >= SAT_DIM_COMFORT ? Q16_ONE * 16 : Q16_ONE * 8));
        const int64_t composite_cap_q16 = _elasticity_scales_q16[ELASTICITY_PRICE_CAP] == Q16_ONE
            ? base_cap_q16
            : std::max<int64_t>(need.price_quantity_floor_q16,
                mul_div_sat(base_cap_q16, _elasticity_scales_q16[ELASTICITY_PRICE_CAP], Q16_ONE, sat));
        need_composites[need_index] = raw_composite > 0
            ? std::clamp<int64_t>(pow_q16(std::max<int64_t>(1, raw_composite),
                need.price_quantity_elasticity_q16, sat),
                need.price_quantity_floor_q16, composite_cap_q16) : 0;
        need_saturations[need_index] = sat - need_saturation_before;
    }
    EconomyCostProbe::record("demand_preview.basis_reused", _current_day.get(), 0.0, reused_needs);
    EconomyCostProbe::record("demand_preview.price_reused", _current_day.get(), 0.0, reused_prices);
    EconomyCostProbe::record("demand_preview.price_computed", _current_day.get(), 0.0, computed_prices);
    EconomyCostProbe::record("demand_preview.locked_variants_skipped",
        _current_day.get(), 0.0, locked_variants_skipped);
    EconomyCostProbe::record("demand_preview.basis_computed", _current_day.get(), 0.0,
        static_cast<int64_t>(_needs.size()) - reused_needs);
    // Pruning only reads the frozen market and the just-computed scores.
    // Keep its saturation events in the basis, replayed once per actor.
    {
        EconomyCostProbe prune_cost("demand_preview.prune", _current_day.get(), 1);
        prune_substituted_variant_scores(market, nullptr, price_override,
            country_snapshot_ready, variant_scores, nullptr, need_score_sums, sat);
    }
    if (memo_active) {
        local_basis.saturations = sat - saturation_before;
        basis = &memo.previews.emplace(memo_key, std::move(local_basis)).first->second;
    } else basis = &local_basis;
    }
    const auto &variant_scores = basis->scores;
    EconomyCostProbe actor_cost("demand_preview.actor", _current_day.get(), 1);
    const auto &need_score_sums = basis->sums;
    const auto &need_composites = basis->composites;
    const auto &need_environment = basis->environment;
    const Plan &plan = _plans[_signatures[signature_id].plan_id];
    const int64_t population = std::max<int64_t>(1, population_store().population[slot]);
    const int64_t wealth_pc = std::max<int64_t>(0, funds_override) / population;
    const int32_t cell = slot >= 0 &&
            slot / COHORT_PAGE_SIZE < static_cast<int32_t>(population_store().page_cell.size())
        ? population_store().page_cell[slot / COHORT_PAGE_SIZE] : -1;
    const int64_t local_wealth_ref = wealth_reference_per_capita_for_cell(cell, sat);
    const int64_t wealth_ratio_q16 = mul_div_sat(
        wealth_pc, Q16_ONE, local_wealth_ref, sat);
    const int64_t basic_living_cost = cell >= 0 &&
            cell < static_cast<int32_t>(_cell_living_cost_per_capita.size())
        ? _cell_living_cost_per_capita[cell] : 0;
    const int64_t savings_months_q16 = basic_living_cost > 0
        ? mul_div_sat(wealth_pc, Q16_ONE,
            saturating_mul(basic_living_cost, 30, sat), sat) : 0;
    const bool safe_zero_skip =
        population <= (std::numeric_limits<int64_t>::max() >> 20);
    // 一次只读 actor 预估中，家族/人口与消费因子都不变；跨 actor 立即清空。
    thread_local std::vector<int32_t> family_good_factors;
    family_good_factors.assign(_good_ids.size(), -1);
    for (int32_t n = 0; n < plan.need_count; ++n) {
        const int32_t need_index = plan.need_begin + n;
        const Need &need = _needs[need_index];
        const int64_t base_score_sum = need_score_sums[need_index];
        // 所有候选都为零时，原循环只写零后立即 continue；不必再遍历未解锁候选。
        if (memo_active && base_score_sum == 0 && safe_zero_skip) continue;
        std::array<int64_t, MAX_VARIANTS_PER_NEED> cohort_variant_scores{};
        int64_t activation_score_sum = 0;
        int64_t score_sum = 0;
        for (int32_t v = 0; v < need.variant_count; ++v) {
            const int32_t variant_id = need.variant_begin + v;
            const int64_t base_v_score = variant_scores[variant_id];
            if (base_v_score <= 0 && safe_zero_skip) {
                cohort_variant_scores[v] = 0;
                continue;
            }
            int64_t activated = std::max<int64_t>(0, mul_div_sat(
                base_v_score,
                family_variant_preference_factor_q16(slot, variant_id, sat, family_good_factors.data()),
                Q16_ONE, sat));
            activated = mul_div_sat(activated, household_threshold_activation_q16(
                savings_months_q16,
                _variants[variant_id].savings_threshold_months_q16, sat),
                Q16_ONE, sat);
            activated = std::max<int64_t>(0, activated);
            activation_score_sum = saturating_add(
                activation_score_sum, activated, sat);
            const int64_t score = std::max<int64_t>(0, mul_div_sat(
                activated, interpolate_household_wealth_lut(
                    wealth_ratio_q16, _variants[variant_id].wealth_lut_q16, sat),
                Q16_ONE, sat));
            cohort_variant_scores[v] = score;
            score_sum = saturating_add(
                score_sum, score, sat);
        }
        apply_wealth_quality_substitution(
            need, wealth_ratio_q16, cohort_variant_scores, score_sum, sat);
        if (score_sum <= 0) continue;
        int64_t desired = desired_need_units_for_funds(
            slot, need_index, 1, need_environment[need_index],
            need_composites[need_index], funds_override, sat);
        if (base_score_sum > 0) {
            desired = mul_div_sat(
                desired, activation_score_sum, base_score_sum, sat);
        }
        int64_t prefix = 0;
        int64_t allocated = 0;
        for (int32_t v = 0; v < need.variant_count; ++v) {
            const int32_t variant_id = need.variant_begin + v;
            prefix = saturating_add(prefix, cohort_variant_scores[v], sat);
            const int64_t next = mul_div_sat(desired, prefix, score_sum, sat);
            const int64_t units = std::max<int64_t>(0, next - allocated);
            allocated = next;
            if (units <= 0) continue;
            const VariantChoice &variant = _variants[variant_id];
            for (int32_t c = 0; c < variant.component_count; ++c) {
                const NeedComponent &component = _components[variant.component_begin + c];
                good_per_capita_daily[component.good_id] = saturating_add(
                    good_per_capita_daily[component.good_id],
                    mul_div_sat(units, effective_household_good_quantity(
                        anchor_cell, component.good_id, component.qty_per_need, sat),
                        GOODS_SCALE, sat), sat);
            }
        }
    }
    for (int32_t good = 0; good < market_store().good_count.get(); ++good)
        good_per_capita_daily[good] /= population;
    // Validate the complete actor-specific result, including saturation events,
    // against a fresh basis. This diagnostic does not change production cadence.
    static const bool verify_preview_memo = [] {
        const char *value = pk::runtime_switch_value(pk::RuntimeSwitch::PK_ECONOMY_MEMO_VERIFY);
        return value && std::strcmp(value, "1") == 0;
    }();
    if (memo_active && verify_preview_memo) {
        // The full scan must still read the same frozen country at epoch start.
        reference_preview = true;
        std::vector<int64_t> reference;
        int64_t reference_sat = preview_saturation_before;
        compute_cohort_demand_preview(slot, market, sample, price_override,
            funds_override, reference, reference_sat);
        reference_preview = false;
        if (reference != good_per_capita_daily || reference_sat != sat) {
            std::fprintf(stderr, "economy_preview_memo_mismatch day=%lld slot=%d market=%d\n",
                static_cast<long long>(_current_day.get()), slot, market);
            std::abort();
        }
    }
}

int64_t NativeEconomyRuntime::survival_required_units(
        int32_t slot, int32_t stable_need_id, int32_t dt_days,
        const EnvironmentSample &sample, int64_t &sat) const {
    if (slot < 0 || slot >= static_cast<int32_t>(population_store().active.size()) ||
        population_store().active[slot] == 0 || stable_need_id < 0 ||
        stable_need_id >= static_cast<int32_t>(_survival_required_need_indices.size())) return 0;
    const int32_t need_index = _survival_required_need_indices[stable_need_id];
    if (need_index < 0 || need_index >= static_cast<int32_t>(_needs.size())) return 0;
    const uint32_t signature_id = population_store().signature_id[slot];
    if (signature_id >= _signatures.size()) return 0;
    const Signature &signature = _signatures[signature_id];
    const Need &need = _needs[need_index];
    const int64_t population = std::max<int64_t>(0, population_store().population[slot]);
    if (population <= 0) return 0;
    int64_t required = saturating_mul(population, need.survival_base_qty_per_person, sat);
    required = saturating_mul(required, std::max(1, dt_days), sat);
    required = mul_div_sat(required,
        sample_environment_curve(need.quantity_env_curve, sample), Q16_ONE, sat);
    const int64_t ethnicity_factor = _ethnicity_need_factor_q16[
        static_cast<size_t>(signature.ethnicity_id) * _need_ids.size() + stable_need_id];
    required = mul_div_sat(required, ethnicity_factor, Q16_ONE, sat);
    return std::max<int64_t>(0, required);
}

int64_t NativeEconomyRuntime::severe_cold_exposure_q16(
        int64_t temperature_q16, int64_t snow_q16, int64_t &saturation_count) {
    int64_t temperature_exposure_q16 = 0;
    if (temperature_q16 < SEVERE_COLD_TEMPERATURE_Q16) {
        temperature_exposure_q16 = std::clamp<int64_t>(
            mul_div_sat(SEVERE_COLD_TEMPERATURE_Q16 - temperature_q16, Q16_ONE,
                        SEVERE_COLD_TEMPERATURE_Q16, saturation_count),
            0, Q16_ONE);
    }
    int64_t snow_exposure_q16 = 0;
    if (snow_q16 > SEVERE_COLD_SNOW_THRESHOLD_Q16) {
        snow_exposure_q16 = std::clamp<int64_t>(
            mul_div_sat(snow_q16 - SEVERE_COLD_SNOW_THRESHOLD_Q16, Q16_ONE,
                        Q16_ONE - SEVERE_COLD_SNOW_THRESHOLD_Q16,
                        saturation_count),
            0, Q16_ONE);
    }
    return std::max(temperature_exposure_q16, snow_exposure_q16);
}

int64_t NativeEconomyRuntime::apply_heating_mitigation_q16(
        int64_t cold_exposure_q16, int64_t heating_q16,
        int64_t &saturation_count) {
    if (cold_exposure_q16 <= 0) return 0;
    const int64_t clamped_heating = std::clamp<int64_t>(heating_q16, 0, Q16_ONE);
    const int64_t mitigated = mul_div_sat(
        cold_exposure_q16, clamped_heating, Q16_ONE * 2, saturation_count);
    return std::max<int64_t>(0, cold_exposure_q16 - mitigated);
}

bool NativeEconomyRuntime::process_market_cell(int32_t market, MarketResult &result,
#include "economy_runtime_market_section_demand_inputs.inc"
#include "economy_runtime_market_section_bundle_quotes.inc"
#include "economy_runtime_market_section_order_settlement.inc"
#include "economy_runtime_market_section_revenue_distribution.inc"
#include "economy_runtime_market_section_consumption_and_livelihood.inc"
#include "economy_runtime_market_section_signals_and_prices.inc"
}

void NativeEconomyRuntime::finalize_market_result(int32_t market, MarketResult &result) {
    for (int32_t k = _market_cell_offsets[market]; k < _market_cell_offsets[market + 1]; ++k) {
        const int32_t cell = _market_cells[k];
        const CellSummary summary = build_cell_summary(cell);
        stage_cell_summary(cell, summary);
        result.closing_population = saturating_add(result.closing_population, summary.population,
                                                   result.saturation_count);
        result.closing_cohort_funds = saturating_add(result.closing_cohort_funds, summary.funds,
                                                     result.saturation_count);
    }
    for (int32_t good = 0; good < market_store().good_count.get(); ++good) {
        result.closing_goods_stock = saturating_add(
            result.closing_goods_stock, market_store().stock[market_store().index(market, good)],
            result.saturation_count);
    }
}


} // namespace pk
