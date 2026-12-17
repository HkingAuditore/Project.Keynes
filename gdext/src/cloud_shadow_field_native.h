#pragma once

#include <cstdint>
#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/rect2.hpp>

namespace pk {

// Zero-RT CPU semi-Lagrangian cloud-shadow advection field.
// Maintains a compact float grid (e.g. 128x64) that smoothly advects low-frequency
// cloud mass along locally smoothed winds and outputs an R8 byte buffer directly
// uploaded to an ImageTexture — eliminating SubViewport render targets and two-phase
// flowmap pulsing.
class NativeCloudShadowField : public godot::RefCounted {
    GDCLASS(NativeCloudShadowField, godot::RefCounted);

public:
    NativeCloudShadowField() = default;
    ~NativeCloudShadowField() override = default;

    void configure(int width, int height, const godot::Rect2 &bounds,
            float wrap_origin_x, float wrap_period_x, float hex_world_diameter,
            int map_width, int map_height, const godot::PackedInt32Array &offset_to_cell_id);

    void update_weather_and_wind(const godot::PackedByteArray &weather_bytes,
            const godot::PackedByteArray &wind_bytes, bool snap_immediately);

    void set_params(const godot::Dictionary &params);
    void reset_history(float world_time);
    godot::PackedByteArray step(float real_dt, float advect_dt, float world_time);
    // Surface motion uses its own instance of the same periodic advection grid.
    bool update_surface_wind(const godot::Dictionary &inputs);
    godot::PackedByteArray step_surface_wind(float dt, float time);
    int get_width() const { return _width; }
    int get_height() const { return _height; }

protected:
    static void _bind_methods();

private:
    float sample_lut_noise(float u, float v) const;
    float eval_source_mass(int x, int y, float morph_t) const;
    float sample_mass_catmull_rom(float sx, float sy) const;
    float sample_field_catmull_rom(const std::vector<float> &field, float sx, float sy) const;
    float sample_field_bilinear(const std::vector<float> &field, float sx, float sy) const;
    void build_noise_lut();
    void seed_cloud_mass(float world_time);

    int _width = 0;
    int _height = 0;
    godot::Rect2 _bounds;
    float _wrap_origin_x = 0.0f;
    float _wrap_period_x = 0.0f;
    float _hex_world_diameter = 44.0f;
    bool _initialized = false;
    bool _has_weather = false;
    bool _has_wind = false;

    // Authoring parameters (synced from Material Studio).
    float _coverage_gain = 1.0f;
    float _motion_speed = 0.15f;
    float _uv_scroll_gain = 8.0f;
    float _morph_speed = 1.0f;
    float _shape_contrast = 1.0f;
    float _noise_warp = 0.36f;
    float _dynamic_warp_gain = 0.8f;
    float _edge_softness = 1.1f;
    float _mask_bias = 0.1f;
    float _tile_repeat = 1.0f;
    float _interior_detail = 0.45f;
    float _world_scale = 0.1f;
    float _erosion = 0.4f;

    std::vector<int32_t> _cell_ids;
    std::vector<float> _base_u;
    std::vector<float> _base_v;
    std::vector<float> _target_wind_x;
    std::vector<float> _target_wind_y;
    std::vector<float> _smooth_wind_x;
    std::vector<float> _smooth_wind_y;
    std::vector<float> _target_coverage;
    std::vector<float> _smooth_coverage;
    std::vector<float> _scratch_a;
    std::vector<float> _scratch_b;
    std::vector<float> _cloud_mass;
    std::vector<float> _cloud_mass_next;
    std::vector<float> _noise_lut;
    godot::PackedByteArray _output_bytes;
    godot::PackedByteArray _surface_frames;
    std::vector<float> _surface_gust;
    std::vector<float> _surface_gust_next;
    std::vector<float> _surface_target_wind_x;
    std::vector<float> _surface_target_wind_y;
    std::vector<float> _surface_smooth_wind_x;
    std::vector<float> _surface_smooth_wind_y;
    std::vector<float> _surface_target_coverage;
    std::vector<float> _surface_smooth_coverage;
    std::vector<float> _surface_height;
    std::vector<float> _surface_cell_wind_x;
    std::vector<float> _surface_cell_wind_y;
    std::vector<float> _surface_cell_height;
    std::vector<float> _surface_cell_shelter;
    std::vector<float> _rotor_x;
    std::vector<float> _rotor_y;
    bool _seed_surface = true;
};

} // namespace pk
