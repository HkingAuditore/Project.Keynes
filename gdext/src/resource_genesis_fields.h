#pragma once

#include <cstdint>
#include <vector>

namespace pk {

// 生成期地理成因潜势通道编码（与 ResourceProfile.init_genesis_channel 一一对应）。
enum ResourceGenesisChannel : int32_t {
    kGenesisNone = 0,
    kGenesisSoilFertility = 1,
    kGenesisBioNpp = 2,
    kGenesisOrogenicMagmatic = 3,
    kGenesisSedimentaryBasin = 4,
    kGenesisEvaporiteArid = 5,
    kGenesisMarineNutrient = 6,
    kGenesisChannelMax = 6,
};

struct ResourceGenesisInputs {
    int n = 0;
    const float *temp = nullptr;
    const float *moisture = nullptr;
    const float *paw = nullptr;       // 可选；缺失时回退 moisture
    const float *elev = nullptr;      // 可选
    const uint8_t *lf = nullptr;      // 可选
    const uint8_t *veg = nullptr;     // 可选
    const uint8_t *river = nullptr;   // 可选
    const float *river_flow = nullptr;// 可选
    const uint8_t *lake = nullptr;    // 可选
    const uint8_t *volcano = nullptr; // 可选
    const uint8_t *water = nullptr;   // 可选
    const float *ocean_x = nullptr;   // 可选
    const float *ocean_y = nullptr;   // 可选
    const float *upwelling = nullptr; // 可选
    const float *estuary = nullptr;   // 可选
    const int32_t *neighbors = nullptr; // 可选（n * 6）
};

// 生成期一次性派生的 6 张 [0, 1] 地理成因潜势场。
// 纯派生只读中间量：不进入模拟状态，不写入存档。
struct ResourceGenesisFields {
    std::vector<float> soil_fertility;
    std::vector<float> bio_npp;
    std::vector<float> orogenic_magmatic;
    std::vector<float> sedimentary_basin;
    std::vector<float> evaporite_arid;
    std::vector<float> marine_nutrient;

    void compute(const ResourceGenesisInputs &in);

    const float *channel_ptr(int32_t channel) const;
};

// 校验可选成因场配置数组：空数组表示全部走旧加法路径；非空时校验长度与取值范围。
// 返回 nullptr 表示通过，否则返回稳定错误码字符串。
const char *validate_genesis_knobs(
        int resource_count,
        const int32_t *channels, int channels_size,
        const float *powers, int powers_size,
        const float *thresholds, int thresholds_size,
        const uint8_t *climate_mult, int climate_mult_size,
        bool &need_genesis_fields);

struct GenesisCellEval {
    double genesis_val = 0.0;
    double genesis_power = 1.0;
    double genesis_min_threshold = 0.0;
    bool climate_fit_multiplicative = false;
    double tn = 0.0;
    double moisture = 0.0;
    double climate_temp_opt = 0.5;
    double climate_temp_tol = 1.0;
    double climate_moisture_opt = 0.5;
    double climate_moisture_tol = 1.0;
    double local_mod = 1.0;
};

// 计算开启成因潜势场后的单格乘性适宜度。返回 true 表示通过门槛并产出 suit；
// 返回 false 表示低于门槛或气候/局部调制归零（该格应置 0 且不进入排名池）。
bool evaluate_genesis_cell_suit(const GenesisCellEval &e, double &out_suit);

} // namespace pk
