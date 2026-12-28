#pragma once

#include <cstdint>
#include <memory>
#include <vector>

#include <godot_cpp/variant/dictionary.hpp>

namespace pk {

class ModifierRuntime;
class NativeEconomyRuntime;
class RuntimeClimateAuthority;
struct RuntimeClimateStore;
struct RuntimeEnvironmentSnapshot;
struct RuntimeValleyFogFrame;
namespace pk_async_physics { struct RuntimeClimatePhysicsState; }

struct RuntimeClimateCalendar {
    int64_t year = 0;
    int64_t rng_state = 0;
    double anomaly = 0.0;
};

struct EcologySample {
    int64_t day = 0;
    std::vector<uint8_t> vegetation, vitality;
};

struct RuntimeSeasonView {
    // 批次按日期排列，复制视图时共享历史列。
    std::vector<std::shared_ptr<const EcologySample>> ecology;
    int days_per_year = 365, sample_period = 30;
    size_t ecology_capacity() const {
        return (2LL * days_per_year + sample_period - 1) / sample_period + 1;
    }
    static constexpr size_t HISTORY_LENGTH = 8;
    int64_t day = -1;
    std::vector<float> base_moisture;
    std::vector<uint8_t> landform, base_landform;
    std::vector<uint8_t> biome_history, vegetation_history;
    size_t history_next = 0;
};

// The startup adapter supplies the opening geography and immutable profile.
// Subsequent inputs are derived here from the last committed simulation day.
class RuntimeWorldEnvironment {
public:
    RuntimeWorldEnvironment(RuntimeEnvironmentSnapshot &&seed,
                            const godot::Dictionary &config);
    ~RuntimeWorldEnvironment();
    std::shared_ptr<const RuntimeEnvironmentSnapshot> prepare(
        int64_t day, uint64_t generation, const RuntimeClimateAuthority &climate,
        const ModifierRuntime *modifiers, const NativeEconomyRuntime *economy,
        bool annual_report, const char *&error);

    void sample_ecology(const RuntimeClimateStore &climate);
    std::shared_ptr<const RuntimeSeasonView> season_view(int64_t day) const;
    std::vector<uint8_t> capture_season_history(int64_t day) const;
    bool restore_season_history(const std::vector<uint8_t> &bytes, int64_t day);
    RuntimeClimateCalendar calendar(int64_t day) const;
    std::vector<uint8_t> capture_calendar(int64_t day) const;
    bool restore_calendar(const std::vector<uint8_t> &bytes);
    const RuntimeEnvironmentSnapshot &narrative_geography() const;
    const std::vector<uint8_t> &opening_landform() const;
    const uint8_t *water_terrain_lookup() const;
    std::shared_ptr<const RuntimeValleyFogFrame> publish_valley_fog(
        const RuntimeClimateStore *climate,
        const pk_async_physics::RuntimeClimatePhysicsState *physics, bool new_weather);

private:
    struct State;
    std::unique_ptr<State> _state;
};

} // namespace pk
