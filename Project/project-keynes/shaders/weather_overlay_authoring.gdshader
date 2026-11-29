shader_type canvas_item;

// Authoring-only parameter surface for WeatherLayerValleyFog. Runtime weather
// and LUT uniforms remain owned by WeatherLayer and are not part of this asset.
// Cloud presentation controls are also declared here so the Material Studio
// asset is the single editable source for the full weather overlay.
uniform float cloud_opacity_scale : hint_range(0.0, 1.0, 0.01) = 0.72;
uniform float weather_warp_freq : hint_range(0.0, 0.05, 0.0001) = 0.004;
uniform float weather_warp_amp : hint_range(0.0, 2.0, 0.01) = 0.75;
uniform bool cloud_tod_tint_enabled = true;
uniform float cloud_tod_exposure_scale : hint_range(0.2, 2.5, 0.01) = 1.0;
uniform float valley_fog_humidity_start : hint_range(0.0, 1.5, 0.01) = 0.16;
uniform float valley_fog_humidity_full : hint_range(0.05, 2.0, 0.01) = 0.58;
uniform float valley_fog_humidity_gamma : hint_range(0.2, 3.0, 0.02) = 0.78;
uniform float valley_fog_wind_calm : hint_range(0.0, 4.0, 0.05) = 1.35;
uniform float valley_fog_wind_disperse : hint_range(0.1, 6.0, 0.05) = 2.55;
uniform float valley_fog_wind_floor : hint_range(0.0, 1.0, 0.01) = 0.20;
uniform float valley_fog_depression_weight : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float valley_fog_base_potential : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float valley_fog_flat_thickness : hint_range(0.0, 0.12, 0.001) = 0.022;
uniform float valley_fog_valley_thickness : hint_range(0.0, 0.20, 0.001) = 0.068;
uniform float valley_fog_elev_min : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float valley_fog_elev_max : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform float valley_fog_edge_start : hint_range(0.0, 0.95, 0.01) = 0.32;
uniform float valley_fog_edge_full : hint_range(0.05, 1.0, 0.01) = 0.80;
uniform float valley_fog_extinction : hint_range(0.0, 128.0, 0.5) = 32.0;
uniform float valley_fog_opacity : hint_range(0.0, 1.0, 0.01) = 0.78;
uniform float valley_fog_top_offset : hint_range(-0.10, 0.10, 0.0005) = 0.0;
uniform float valley_fog_noise_height : hint_range(0.0, 0.02, 0.0005) = 0.005;
uniform float valley_fog_noise_period_hex : hint_range(4.0, 64.0, 1.0) = 28.0;
uniform float valley_fog_drift : hint_range(0.0, 160.0, 1.0) = 40.0;
uniform float valley_fog_filament_strength : hint_range(0.0, 0.75, 0.01) = 0.24;
uniform float valley_fog_side_light : hint_range(0.0, 0.5, 0.01) = 0.13;
uniform float valley_fog_far_opacity : hint_range(0.0, 1.0, 0.01) = 0.58;
uniform float valley_fog_shared_light_strength : hint_range(0.0, 1.0, 0.01) = 0.72;
uniform int valley_fog_detail : hint_enum("Static", "Flow", "Flow and Lighting") = 2;
uniform int valley_fog_debug : hint_enum("Off", "Ground Height", "Thickness", "Alpha", "Humidity", "Depression", "Atmosphere") = 0;
uniform float atmosphere_haze_opacity : hint_range(0.0, 1.0, 0.01) = 0.34;
uniform float atmosphere_haze_strength : hint_range(0.0, 4.0, 0.02) = 1.15;
uniform float atmosphere_height_base : hint_range(0.0, 0.8, 0.01) = 0.0;
uniform float atmosphere_height_top : hint_range(0.05, 1.0, 0.01) = 0.62;
uniform float atmosphere_height_falloff : hint_range(0.3, 5.0, 0.05) = 1.65;
uniform float atmosphere_valley_boost : hint_range(0.0, 2.5, 0.05) = 0.55;
uniform float atmosphere_humidity_weight : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float atmosphere_sun_scatter : hint_range(0.0, 0.8, 0.01) = 0.18;
uniform float atmosphere_far_opacity : hint_range(0.0, 1.0, 0.01) = 0.72;
uniform vec3 atmosphere_color : source_color = vec3(0.68, 0.80, 0.92);

void fragment() {
	COLOR = vec4(1.0);
}
