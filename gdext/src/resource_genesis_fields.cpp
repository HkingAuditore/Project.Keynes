#include "resource_genesis_fields.h"
#include "simulation_math.h"

#include <algorithm>
#include <cmath>

namespace pk {

namespace {

inline double clamp01(double v) {
    return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

inline double smoothstep01(double edge0, double edge1, double x) {
    if (edge1 <= edge0) return x >= edge1 ? 1.0 : 0.0;
    const double t = clamp01((x - edge0) / (edge1 - edge0));
    return t * t * (3.0 - 2.0 * t);
}

// LandformType.LF 枚举值
constexpr uint8_t kLfCoast = 2;
constexpr uint8_t kLfLake = 3;
constexpr uint8_t kLfPlain = 4;
constexpr uint8_t kLfLowland = 5;
constexpr uint8_t kLfHill = 6;
constexpr uint8_t kLfMountain = 7;
constexpr uint8_t kLfPeak = 8;
constexpr uint8_t kLfDelta = 9;
constexpr uint8_t kLfBadlands = 10;
constexpr uint8_t kLfSaltFlat = 11;
constexpr uint8_t kLfVolcano = 12;
constexpr uint8_t kLfPlateau = 13;
constexpr uint8_t kLfRiftValley = 14;
constexpr uint8_t kLfCanyon = 15;

// VegetationType.VEG 枚举值
constexpr uint8_t kVegNone = 0;
constexpr uint8_t kVegPolarDesert = 1;
constexpr uint8_t kVegTundra = 2;
constexpr uint8_t kVegAlpineTundra = 3;
constexpr uint8_t kVegAlpineMeadow = 4;
constexpr uint8_t kVegTaiga = 5;
constexpr uint8_t kVegBorealShrub = 6;
constexpr uint8_t kVegTemperateDeciduous = 7;
constexpr uint8_t kVegTemperateConifer = 8;
constexpr uint8_t kVegTemperateGrassland = 9;
constexpr uint8_t kVegTemperateSteppe = 10;
constexpr uint8_t kVegMediterraneanShrub = 11;
constexpr uint8_t kVegSubtropicalForest = 12;
constexpr uint8_t kVegSavanna = 13;
constexpr uint8_t kVegTropicalRainforest = 14;
constexpr uint8_t kVegTropicalDryForest = 15;
constexpr uint8_t kVegDesertScrub = 16;
constexpr uint8_t kVegXericDesert = 17;
constexpr uint8_t kVegOasisVeg = 18;
constexpr uint8_t kVegMangrove = 19;
constexpr uint8_t kVegSwamp = 20;
constexpr uint8_t kVegMarsh = 21;
constexpr uint8_t kVegCloudForest = 24;
constexpr uint8_t kVegMonsoonForest = 25;
constexpr uint8_t kVegPeatBog = 27;

double soil_landform_factor(uint8_t lf) {
    switch (lf) {
        case kLfDelta:      return 1.00;
        case kLfLowland:    return 0.92;
        case kLfPlain:      return 0.88;
        case kLfHill:       return 0.48;
        case kLfPlateau:    return 0.36;
        case kLfRiftValley: return 0.34;
        case kLfCanyon:     return 0.25;
        case kLfMountain:   return 0.06;
        case kLfBadlands:   return 0.05;
        case kLfSaltFlat:   return 0.02;
        case kLfVolcano:    return 0.08;
        case kLfPeak:       return 0.00;
        default:            return 0.00;
    }
}

double soil_veg_humus_factor(uint8_t veg) {
    switch (veg) {
        case kVegTemperateGrassland:  return 1.00;
        case kVegTemperateDeciduous:  return 0.96;
        case kVegMarsh:               return 0.94;
        case kVegOasisVeg:            return 0.92;
        case kVegSubtropicalForest:   return 0.86;
        case kVegMonsoonForest:       return 0.86;
        case kVegSwamp:               return 0.84;
        case kVegTemperateSteppe:     return 0.78;
        case kVegSavanna:             return 0.74;
        case kVegTropicalDryForest:   return 0.74;
        case kVegMediterraneanShrub:  return 0.66;
        case kVegTemperateConifer:    return 0.62;
        case kVegTropicalRainforest:  return 0.56; // 高温强淋溶，腐殖质不如温带黑土
        case kVegCloudForest:         return 0.55;
        case kVegAlpineMeadow:        return 0.52;
        case kVegMangrove:            return 0.50;
        case kVegTaiga:               return 0.42;
        case kVegPeatBog:             return 0.45;
        case kVegBorealShrub:         return 0.30;
        case kVegTundra:              return 0.14;
        case kVegAlpineTundra:        return 0.10;
        case kVegDesertScrub:         return 0.06;
        case kVegXericDesert:         return 0.00;
        case kVegPolarDesert:         return 0.00;
        case kVegNone:                return 0.00;
        default:                      return 0.00;
    }
}

double bio_veg_factor(uint8_t veg) {
    switch (veg) {
        case kVegTropicalRainforest:  return 1.00;
        case kVegMonsoonForest:       return 0.96;
        case kVegSubtropicalForest:   return 0.94;
        case kVegTemperateDeciduous:  return 0.92;
        case kVegCloudForest:         return 0.90;
        case kVegTemperateConifer:    return 0.88;
        case kVegTemperateGrassland:  return 0.86;
        case kVegTropicalDryForest:   return 0.82;
        case kVegTaiga:               return 0.78;
        case kVegSavanna:             return 0.76;
        case kVegSwamp:               return 0.75;
        case kVegMarsh:               return 0.74;
        case kVegMangrove:            return 0.72;
        case kVegTemperateSteppe:     return 0.64;
        case kVegMediterraneanShrub:  return 0.60;
        case kVegOasisVeg:            return 0.70;
        case kVegAlpineMeadow:        return 0.54;
        case kVegPeatBog:             return 0.48;
        case kVegBorealShrub:         return 0.44;
        case kVegTundra:              return 0.24;
        case kVegAlpineTundra:        return 0.16;
        case kVegDesertScrub:         return 0.08;
        case kVegXericDesert:         return 0.00;
        case kVegPolarDesert:         return 0.00;
        default:                      return 0.00;
    }
}

double orogenic_seed_factor(uint8_t lf, bool has_volcano) {
    if (has_volcano || lf == kLfVolcano) return 1.00;
    switch (lf) {
        case kLfPeak:       return 0.95;
        case kLfMountain:   return 0.85;
        case kLfRiftValley: return 0.78;
        case kLfCanyon:     return 0.52;
        case kLfPlateau:    return 0.45;
        case kLfHill:       return 0.42;
        case kLfBadlands:   return 0.35;
        default:            return 0.00;
    }
}

double sedimentary_landform_factor(uint8_t lf) {
    switch (lf) {
        case kLfDelta:      return 1.00;
        case kLfLowland:    return 0.88;
        case kLfPlain:      return 0.84;
        case kLfCoast:      return 0.72; // 浅海大陆架
        case kLfLake:       return 0.45;
        case kLfRiftValley: return 0.55;
        case kLfPlateau:    return 0.36;
        case kLfHill:       return 0.32;
        case kLfBadlands:   return 0.30;
        case kLfSaltFlat:   return 0.65;
        default:            return 0.04;
    }
}

} // namespace

void ResourceGenesisFields::compute(const ResourceGenesisInputs &in) {
    const int n = in.n;
    if (n <= 0) {
        soil_fertility.clear();
        bio_npp.clear();
        orogenic_magmatic.clear();
        sedimentary_basin.clear();
        evaporite_arid.clear();
        marine_nutrient.clear();
        return;
    }
    soil_fertility.assign(size_t(n), 0.0f);
    bio_npp.assign(size_t(n), 0.0f);
    orogenic_magmatic.assign(size_t(n), 0.0f);
    sedimentary_basin.assign(size_t(n), 0.0f);
    evaporite_arid.assign(size_t(n), 0.0f);
    marine_nutrient.assign(size_t(n), 0.0f);

    std::vector<float> oro_seed(size_t(n), 0.0f);

    for (int i = 0; i < n; ++i) {
        const bool is_water = (in.water != nullptr && in.water[i] != 0);
        const double temp = in.temp != nullptr ? clamp01(double(in.temp[i])) : 0.5;
        const double moist = in.moisture != nullptr ? clamp01(double(in.moisture[i])) : 0.5;
        const double paw = in.paw != nullptr ? clamp01(double(in.paw[i])) : moist;
        const double elev = in.elev != nullptr ? clamp01(double(in.elev[i])) : 0.3;
        const uint8_t lf = in.lf != nullptr ? in.lf[i] : kLfPlain;
        const uint8_t veg = in.veg != nullptr ? in.veg[i] : kVegTemperateGrassland;
        const bool has_river = (in.river != nullptr && in.river[i] != 0);
        const bool is_lake = (in.lake != nullptr && in.lake[i] != 0);
        const bool has_volc = (in.volcano != nullptr && in.volcano[i] != 0);
        const double flow = has_river
                ? std::max(0.0, in.river_flow != nullptr ? double(in.river_flow[i]) : 1.0)
                : 0.0;
        const double river_boost = has_river
                ? (0.45 + 0.55 * (1.0 - simulation_math::exp(-flow * 0.35)))
                : (is_lake ? 0.55 : 0.0);

        // 1) 土壤肥力潜势：PAW × 温期 × 地貌冲积 × 腐殖质（大河冲积可在干旱带形成绿洲沃土）
        if (!is_water) {
            const double water_core = smoothstep01(0.08, 0.52, paw);
            const double temp_core = smoothstep01(0.10, 0.34, temp)
                    * (1.0 - 0.30 * smoothstep01(0.84, 1.00, temp));
            const double lf_soil = soil_landform_factor(lf);
            const double veg_humus = soil_veg_humus_factor(veg);
            const double rainfed_term = water_core * veg_humus;
            // 有河或绿洲植被时，河水冲积可单独支撑狭长肥沃河谷（即使周围是沙漠）
            const double oasis_term = (veg == kVegOasisVeg)
                    ? std::max(river_boost, 0.72) * 0.85
                    : river_boost * 0.88;
            const double moisture_and_humus = std::max(rainfed_term, oasis_term);
            const double raw_soil = temp_core * lf_soil * moisture_and_humus
                    * (1.0 + 0.18 * river_boost);
            soil_fertility[size_t(i)] = float(clamp01(raw_soil));

            // 2) 生物净初级生产力潜势
            const double bio_water = std::max(smoothstep01(0.06, 0.50, paw), river_boost * 0.65);
            const double bio_temp = smoothstep01(0.08, 0.32, temp);
            const double bio_veg = bio_veg_factor(veg);
            bio_npp[size_t(i)] = float(clamp01(bio_water * bio_temp * bio_veg));

            // 3) 构造岩浆种子（后续做 2 跳邻域扩散）
            const double oro_base = orogenic_seed_factor(lf, has_volc);
            const double elev_bonus = smoothstep01(0.45, 0.85, elev) * 0.25;
            oro_seed[size_t(i)] = float(clamp01(std::max(oro_base, elev_bonus)));

            // 5) 蒸发岩 / 干旱内流场
            double evap = 0.0;
            if (lf == kLfSaltFlat) {
                evap = 1.0;
            } else {
                const double aridity = 1.0 - smoothstep01(0.08, 0.42, paw);
                const double warmth = smoothstep01(0.30, 0.70, temp);
                const double basin_lf = (lf == kLfBadlands) ? 0.85
                        : ((lf == kLfPlain || lf == kLfLowland || lf == kLfRiftValley) ? 0.70 : 0.20);
                evap = aridity * warmth * basin_lf;
            }
            evaporite_arid[size_t(i)] = float(clamp01(evap));
        }

        // 4) 沉积盆地场（含陆地低洼盆地与浅海大陆架）
        const double sed_lf = sedimentary_landform_factor(lf);
        const double low_elev = 1.0 - smoothstep01(0.42, 0.82, elev);
        const double sed_flow = 0.75 + 0.25 * river_boost;
        sedimentary_basin[size_t(i)] = float(clamp01(sed_lf * (is_water ? 1.0 : low_elev) * sed_flow));

        // 6) 海洋营养盐场
        double marine = 0.0;
        const double upw = in.upwelling != nullptr ? clamp01(double(in.upwelling[i])) : 0.0;
        const double est = in.estuary != nullptr ? clamp01(double(in.estuary[i])) : 0.0;
        double curr = 0.0;
        if (in.ocean_x != nullptr && in.ocean_y != nullptr) {
            curr = clamp01(std::sqrt(double(in.ocean_x[i]) * double(in.ocean_x[i])
                    + double(in.ocean_y[i]) * double(in.ocean_y[i])));
        }
        const double shelf = (lf == kLfCoast) ? 0.35 : (is_water ? 0.10 : 0.25);
        marine = shelf + 0.40 * upw + 0.30 * est + 0.25 * curr;
        marine_nutrient[size_t(i)] = float(clamp01(marine));
    }

    // 构造岩浆带 2 跳邻域扩散：让山脉弧、火山带、裂谷两侧形成连续成矿带，
    // 同时保持远离造山带的平原低地接近 0。
    if (in.neighbors != nullptr) {
        std::vector<float> hop1(size_t(n), 0.0f);
        for (int i = 0; i < n; ++i) {
            float v = oro_seed[size_t(i)];
            for (int d = 0; d < 6; ++d) {
                const int32_t nb = in.neighbors[size_t(i) * 6 + size_t(d)];
                if (nb >= 0 && nb < n) {
                    v = std::max(v, oro_seed[size_t(nb)] * 0.65f);
                }
            }
            hop1[size_t(i)] = v;
        }
        for (int i = 0; i < n; ++i) {
            float v = hop1[size_t(i)];
            for (int d = 0; d < 6; ++d) {
                const int32_t nb = in.neighbors[size_t(i) * 6 + size_t(d)];
                if (nb >= 0 && nb < n) {
                    v = std::max(v, hop1[size_t(nb)] * 0.55f);
                }
            }
            orogenic_magmatic[size_t(i)] = v;
        }
    } else {
        orogenic_magmatic = oro_seed;
    }
}

const float *ResourceGenesisFields::channel_ptr(int32_t channel) const {
    switch (channel) {
        case kGenesisSoilFertility:    return soil_fertility.data();
        case kGenesisBioNpp:           return bio_npp.data();
        case kGenesisOrogenicMagmatic: return orogenic_magmatic.data();
        case kGenesisSedimentaryBasin: return sedimentary_basin.data();
        case kGenesisEvaporiteArid:    return evaporite_arid.data();
        case kGenesisMarineNutrient:   return marine_nutrient.data();
        default:                       return nullptr;
    }
}

const char *validate_genesis_knobs(
        int resource_count,
        const int32_t *channels, int channels_size,
        const float *powers, int powers_size,
        const float *thresholds, int thresholds_size,
        const uint8_t *climate_mult, int climate_mult_size,
        bool &need_genesis_fields) {
    need_genesis_fields = false;
    if (channels_size > 0 && channels_size != resource_count) {
        return "resource_deposit_genesis_channels_invalid";
    }
    if (powers_size > 0 && powers_size != resource_count) {
        return "resource_deposit_genesis_powers_invalid";
    }
    if (thresholds_size > 0 && thresholds_size != resource_count) {
        return "resource_deposit_genesis_thresholds_invalid";
    }
    if (climate_mult_size > 0 && climate_mult_size != resource_count) {
        return "resource_deposit_climate_fit_mode_invalid";
    }
    for (int r = 0; r < resource_count; ++r) {
        if (channels_size > 0) {
            const int32_t ch = channels[r];
            if (ch < kGenesisNone || ch > kGenesisChannelMax) {
                return "resource_deposit_genesis_channel_out_of_range";
            }
            if (ch != kGenesisNone) need_genesis_fields = true;
        }
        if (powers_size > 0) {
            const float pw = powers[r];
            if (!std::isfinite(pw) || pw <= 0.0f) {
                return "resource_deposit_genesis_power_invalid";
            }
        }
        if (thresholds_size > 0) {
            const float th = thresholds[r];
            if (!std::isfinite(th) || th < 0.0f || th > 1.0f) {
                return "resource_deposit_genesis_threshold_invalid";
            }
        }
    }
    (void)climate_mult;
    return nullptr;
}

bool evaluate_genesis_cell_suit(const GenesisCellEval &e, double &out_suit) {
    const double g = clamp01(e.genesis_val);
    if (g < e.genesis_min_threshold) {
        out_suit = 0.0;
        return false;
    }
    double climate_fit = 1.0;
    if (e.climate_fit_multiplicative) {
        const double temp_fit = 1.0 - clamp01(std::fabs(e.tn - e.climate_temp_opt)
                / std::max(e.climate_temp_tol, 0.0001));
        const double moisture_fit = 1.0 - clamp01(std::fabs(e.moisture - e.climate_moisture_opt)
                / std::max(e.climate_moisture_tol, 0.0001));
        climate_fit = temp_fit * moisture_fit;
        if (climate_fit <= 0.0) {
            out_suit = 0.0;
            return false;
        }
    }
    if (e.local_mod <= 0.0) {
        out_suit = 0.0;
        return false;
    }
    const double gate = simulation_math::pow(std::max(g, 1e-6), e.genesis_power) * climate_fit;
    const double mod = e.local_mod > 4.0 ? 4.0 : e.local_mod;
    out_suit = gate * mod;
    return out_suit > 0.0;
}

} // namespace pk
