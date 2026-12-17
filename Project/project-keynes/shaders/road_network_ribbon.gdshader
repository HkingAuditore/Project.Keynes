shader_type canvas_item;
render_mode unshaded;

// Terrain-following Ribbon Mesh road network shader.
// Vertex attributes packed by NativeRoadNetworkCache:
//   UV   = (arc_length_in_hex_units, lateral_signed [-1..1])
//   UV2  = unit lateral normal (nx, ny) for far-zoom screen-width compensation
//   COLOR = (tier / 3.0, era / 10.0, cell_norm, 1.0)

uniform sampler2D dyn_lut : filter_nearest, repeat_disable;
uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform sampler2D weather_lut : filter_nearest, repeat_disable;
uniform vec2 lut_dims = vec2(1.0);
uniform float cell_count = 1.0;
uniform float camera_zoom = 1.0;
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform float season_phase = 1.0;
uniform float day_phase = 0.25;
uniform float axial_tilt_rad = 0.4101523;
uniform bool day_night_enabled = true;
uniform bool tod_debug_sun_position_enabled = false;
uniform vec2 tod_debug_sun_uv = vec2(0.25, 0.5);
uniform float tod_debug_sun_height_scale = 1.0;
uniform vec3 tod_sun_dir = vec3(0.4, -0.7, 0.6);
uniform float tod_exposure = 1.0;

#include "res://shaders/include/material_constants.gdshaderinc"
#include "res://shaders/include/tonemap.gdshaderinc"
#include "res://shaders/include/earth_daylight.gdshaderinc"
#define PK_WORLD_LIGHTING_FIELD
#include "res://shaders/include/world_lighting_field.gdshaderinc"
#include "res://shaders/include/road_cell.gdshaderinc"

varying vec2 v_uv;
varying vec4 v_data; // tier_norm, era_norm, cell_norm, alpha
varying vec2 v_map_uv;
varying vec3 v_sun_irr;
varying vec3 v_amb_irr;
varying vec3 v_night_moon_irr;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_uv = UV;
	v_data = COLOR;

	vec2 world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	vec2 map_uv = (world_pos - world_origin) / max(world_size, vec2(0.0001));
	v_map_uv = map_uv;

	float lat_signed = clamp(map_uv.y, 0.0, 1.0) * 2.0 - 1.0;
	EarthDaylight ed = eval_earth_daylight(map_uv, lat_signed, day_night_enabled);
	v_sun_irr = ed.sun_col * max(ed.sun_dir.z, 0.0) * ed.local_day * 0.72;
	v_amb_irr = ed.amb_col * 0.66;
	v_night_moon_irr = ed.moon_col * ed.moon_strength * 0.35;
}

void fragment() {
	float tier = v_data.r * 3.0;
	float era = v_data.g * 10.0;

	// Strategic zoom LOD:
	// Far zoom fades out Tier 1 local dirt paths cleanly while preserving Tier 2/3 trade arteries.
	float zoom_alpha = 1.0;
	if (tier < 1.5) {
		zoom_alpha = smoothstep(0.52, 0.86, camera_zoom) * 0.72;
	} else if (tier < 2.5) {
		zoom_alpha = smoothstep(0.24, 0.42, camera_zoom) * 0.88;
	} else {
		zoom_alpha = smoothstep(0.16, 0.30, camera_zoom) * 0.96;
	}
	if (zoom_alpha < 0.01) discard;

	// Fog-of-war knowledge gating
	vec2 cell_uv = road_cell_uv(v_map_uv);
	vec4 knowledge = texture(enum_lut, cell_uv);
	if (knowledge.a < 0.04) discard;
	bool live = knowledge.a > 0.88;
	vec4 dyn = texture(dyn_lut, cell_uv);
	vec4 weather = texture(weather_lut, cell_uv);

	// Soft ribbon cross-section with screen-space AA so far-zoom arteries stay crisp
	float across = abs(v_uv.y);
	float footprint = max(fwidth(v_uv.y), 0.001);
	float aa = max(footprint * 1.15, 0.14);
	float core_w = mix(0.92, 0.68, smoothstep(0.35, 1.1, camera_zoom));
	float edge_alpha = 1.0 - smoothstep(core_w - aa, min(1.0, core_w + aa), across);
	float shoulder = smoothstep(core_w * 0.55, core_w, across);
	float near_detail = 1.0 - smoothstep(0.24, 0.62, footprint);
	float grain = (hash12(floor(vec2(v_uv.x * 16.0, v_uv.y * 5.0))) - 0.5) * 0.10 * near_detail;

	// Era-authentic & tier-differentiated natural palette (warm ochre/stone, never harsh UI white)
	vec3 dirt = vec3(0.45, 0.38, 0.28);
	vec3 gravel = vec3(0.56, 0.50, 0.39);
	vec3 cobble = vec3(0.62, 0.56, 0.45);
	vec3 asphalt = vec3(0.30, 0.31, 0.32);

	vec3 road_col = dirt;
	if (tier < 1.5) {
		road_col = mix(dirt, gravel, clamp((era - 2.0) / 5.0, 0.0, 0.45));
	} else if (tier < 2.5) {
		road_col = era < 2.0 ? mix(dirt, gravel, 0.55) : (era < 7.5 ? gravel : mix(gravel, asphalt, 0.65));
	} else {
		road_col = era < 1.5 ? gravel : (era < 7.5 ? cobble : asphalt);
	}
	road_col += vec3(grain);

	// 车辙位于两侧，路心留有断续草脊。按屏幕宽度收起亚像素纹理。
	if (tier < 2.5 && (tier < 1.5 || era < 7.5)) {
		float track = abs(across - core_w * 0.48);
		float rut = 1.0 - smoothstep(0.046, 0.13 + footprint * 0.34, track);
		float center = 1.0 - smoothstep(0.03, 0.25, across);
		float tuft = smoothstep(0.25, 0.82, hash12(vec2(floor(v_uv.x * 7.0), 3.7)));
		float grass = center * tuft * (tier < 1.5 ? 0.54 : 0.18);
		vec3 worn = mix(road_col, vec3(0.37, 0.40, 0.19), grass);
		road_col = mix(road_col, worn * (1.0 - rut * 0.32), near_detail);
	} else if (tier >= 2.5 && era >= 7.5) {
		float center_dash = (1.0 - smoothstep(0.05, 0.12, across)) * step(0.45, fract(v_uv.x * 3.0));
		road_col = mix(road_col, vec3(0.76, 0.72, 0.58), center_dash * 0.55 * smoothstep(0.6, 1.1, camera_zoom));
	} else if (tier >= 2.5) {
		float crown = 1.0 - smoothstep(0.0, 0.42, across);
		road_col = mix(road_col, road_col * 1.12, crown * 0.6);
	}

	// Darken shoulder slightly so ribbon seats organically into terrain
	road_col = mix(road_col, road_col * 0.58, shoulder * 0.65);

	float snow_hold = era < 7.5 ? 0.85 : 0.45;
	if (live) {
		float wet = clamp(dyn.g * weather.g, 0.0, 1.0);
		road_col *= 1.0 - wet * 0.22;
		road_col = mix(road_col, vec3(0.84, 0.87, 0.92), clamp(dyn.b * 1.15, 0.0, 1.0) * snow_hold * 0.85);
	}

	// World lighting / day-night
	vec3 alb_lin = srgb_to_linear(clamp(road_col, vec3(0.0), vec3(1.0)));
	vec3 lit_lin;
	if (world_lighting_active()) {
		vec4 wl = sample_world_lighting(v_map_uv);
		vec3 wl_lin = srgb_to_linear(max(world_lighting_macro_irradiance(wl), vec3(0.14)));
		lit_lin = alb_lin * wl_lin * 1.08;
	} else {
		lit_lin = alb_lin * (v_amb_irr + v_night_moon_irr + v_sun_irr);
	}
	lit_lin *= tod_exposure;
	vec3 final_col = linear_to_srgb(apply_tonemap_luminance(lit_lin));

	if (!live) {
		float gray = dot(final_col, vec3(0.299, 0.587, 0.114));
		final_col = mix(vec3(gray), final_col, 0.30) * 0.72;
	}

	float final_a = edge_alpha * zoom_alpha * v_data.a;
	if (final_a < 0.008) discard;
	COLOR = vec4(final_col, final_a);
}
