shader_type canvas_item;
render_mode unshaded;
#ifdef PK_WEB_BUILDING_MIN
// Web restricted tier: these building shaders never include
// shader_quality.gdshaderinc, so they never received MOBILE_QUALITY_LOW.
// Without it the LOW branch of terrain_horizon.gdshaderinc does not apply and
// the gi_horizon_lut dynamic-array loop (8 iterations x 4 taps) is not DCE'd,
// which made the first compile 15-22 s in the browser. Web bakes a horizon
// texture. Desktop Web drops the local evaluation only when the shared
// lighting composite has actually been drawn and bound.
#define MOBILE_QUALITY_LOW
#endif

uniform sampler2D map_index_atlas : filter_nearest, repeat_disable;
uniform bool map_index_atlas_bound = false;
uniform sampler2D cell_index_high_atlas : filter_nearest, repeat_disable;
uniform sampler2D building_macro_lut : filter_nearest, repeat_disable;
uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform vec2 lut_dims = vec2(1.0);
uniform vec2 atlas_pixel_size = vec2(0.0009765625);
uniform vec2 world_size = vec2(1.0);
uniform float hex_size = 22.0;
uniform float camera_zoom = 1.0;
uniform vec2 world_origin = vec2(0.0);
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
uniform int visual_quality = 1;
const float BUILDING_MACRO_WINDOW_NIGHT_START = 0.18;
const float BUILDING_MACRO_WINDOW_NIGHT_FULL = 0.62;
const float BUILDING_MACRO_WINDOW_LIGHT_GAIN = 1.18;
// Same gains as the body pass: the 0.46–0.78 cross-fade must not change brightness,
// otherwise the whole settlement pops the moment the macro layer takes over.
const float BUILDING_MACRO_AMBIENT_GAIN = 0.62;
const float BUILDING_MACRO_SUN_GAIN = 0.78;
const float BUILDING_MACRO_MOON_GAIN = 0.40;

// [macro-terrain-light 2026-10-18] 远景字形不再是平光贴片：
//   法线 = 字形自身屋面坡度 + 地表坡度（vertex 不可用，macro 是整张地图一个 quad，
//          所以地表法线也只能逐像素采一次）；
//   光照 = 与 body 同一公式（L1 天光 + 方向光 × horizon 直射遮蔽 + 月光），
//   投影方向随太阳方位转，不再写死朝东南。
// horizon 采样放在各 discard 之后，只对真正画出聚落的像素付费。
#define VT_USE_HORIZON
#define VT_USE_TERRAIN_NORMAL
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"
uniform bool terrain_normal_tex_bound = false;
uniform bool terrain_horizon_tex_bound = false;
uniform float terrain_horizon_max_angle = 1.309;
uniform float terrain_horizon_softness = 0.30;
uniform float terrain_horizon_strength = 0.90;
uniform float terrain_normal_influence = 0.65;
uniform bool gi_lut_bound = false;
uniform vec3 gi_horizon_lut[16];
uniform float gi_ao_strength = 0.90;
uniform float gi_ao_floor = 0.38;
uniform float gi_ao_smoothing = 0.75;
uniform float gi_bent_strength = 0.35;
uniform float gi_normal_floor = 0.85;
#include "res://shaders/include/earth_daylight.gdshaderinc"
#include "res://shaders/include/cloud_shadow.gdshaderinc"
#ifndef PK_WEB_BUILDING_MIN
#define PK_WORLD_LIGHTING_FIELD
#endif
#include "res://shaders/include/world_lighting_field.gdshaderinc"
vec2 wrap_map_uv(vec2 uv) { return visual_static_wrap_uv(uv); }
#include "res://shaders/include/terrain_horizon.gdshaderinc"
#include "res://shaders/include/building_form.gdshaderinc"

// The macro pass is a world-sized QuadMesh. Derive its lookup coordinate from
// the transformed vertex position instead of trusting the mesh UV orientation.
// This keeps the cell index atlas aligned with the terrain when the scene or
// renderer applies a non-zero world origin or a vertically flipped canvas.
varying vec2 v_world_map_uv;
varying vec2 v_world_pos;

void vertex() {
	vec2 world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	v_world_pos = world_pos;
	v_world_map_uv = (world_pos - world_origin) / max(world_size, vec2(0.0001));
}

// Pointy-top hex center recovery matching HexUtils.world_to_cube + cube_to_world.
// Returns hex-local coordinates normalized by hex_size (inradius ≈ 0.866).
vec2 macro_hex_local(vec2 world_pos, float hs) {
	float inv_hs = 1.0 / max(hs, 1.0);
	float qf = (0.57735027 * world_pos.x - 0.33333333 * world_pos.y) * inv_hs;
	float rf = (0.66666667 * world_pos.y) * inv_hs;
	float sf = -qf - rf;
	float rq = round(qf);
	float rr = round(rf);
	float rs = round(sf);
	float dq = abs(rq - qf);
	float dr = abs(rr - rf);
	float ds = abs(rs - sf);
	if (dq > dr && dq > ds) {
		rq = -rr - rs;
	} else if (dr > ds) {
		rr = -rq - rs;
	}
	vec2 center = vec2(hs * 1.7320508 * (rq + rr * 0.5), hs * 1.5 * rr);
	return (world_pos - center) * inv_hs;
}

vec2 lut_uv(float cell) {
	float x = mod(cell, max(lut_dims.x, 1.0));
	float y = floor(cell / max(lut_dims.x, 1.0));
	return (vec2(x, y) + 0.5) / max(lut_dims, vec2(1.0));
}

// 只有高画质付 horizon 的 4 次采样；其余档位返回精确中性值，与接入前一致。
TerrainHorizonSample macro_horizon(vec2 map_uv, vec3 sun_dir, out vec3 wl_bounce) {
	wl_bounce = vec3(0.0);
	TerrainHorizonSample neutral;
	neutral.direct_visibility = 1.0;
	neutral.sky_visibility = 1.0;
	neutral.bent_normal = vec3(0.0, 0.0, 1.0);
	neutral.nearest_packed = vec4(0.0);
	neutral.has_data = false;
	if (visual_quality < 2) {
		return neutral;
	}
	if (world_lighting_active()) {
		vec4 wl = sample_world_lighting(map_uv);
		TerrainHorizonSample hs;
		hs.direct_visibility = wl.a;
		hs.sky_visibility = -1.0;
		hs.bent_normal = vec3(0.0, 0.0, 1.0);
		hs.nearest_packed = vec4(0.0);
		hs.has_data = false;
		wl_bounce = world_lighting_macro_irradiance(wl);
		return hs;
	}
#ifdef PK_BUILDING_SHARED_ONLY
	return neutral;
#else
	if (terrain_horizon_strength <= 0.0) {
		return neutral;
	}
	return terrain_horizon_evaluate(map_uv, sun_dir);
#endif
}

void fragment() {
	// High zoom is body territory; every macro pixel is fully transparent there, so
	// bail out before the map index / LUT / horizon fetches.
	float macro_fade = smoothstep(0.78, 0.40, camera_zoom);
	if (macro_fade <= 0.001) {
		discard;
	}
	// The macro quad is positioned in world space and can cross the wrapped
	// horizontal map seam. Keep its cell lookup on the same wrapped UV contract
	// as every other static-map consumer, otherwise a far-view city can read the
	// LUT entry belonging to a distant cell.
	vec2 map_uv = visual_static_wrap_uv(v_world_map_uv);
	vec4 index_sample = texture(map_index_atlas, map_uv);
	if (map_index_atlas_bound) {
		int biome_id = int(floor(index_sample.r * 255.0 + 0.5));
		if (biome_id == 0 || biome_id == 1 || biome_id == 18 || biome_id == 19
				|| biome_id == 20 || biome_id == 21) {
			discard;
		}
	}
	float cell = floor(index_sample.g * 255.0 + 0.5)
		+ 256.0 * floor(index_sample.b * 255.0 + 0.5)
		+ 65536.0 * floor(texture(cell_index_high_atlas, map_uv).r * 255.0 + 0.5);
	if (cell > 16777214.0) discard;
	vec2 cell_uv = lut_uv(cell);
	vec4 data = texture(building_macro_lut, cell_uv);
	if (data.a < 0.5) discard;
	// The macro LUT is populated only from known intelligence rows.  Fog is a
	// presentation mode (live vs remembered), never an occupancy gate.
	float knowledge = texture(enum_lut, cell_uv).a;
	float density = data.r;
	// 先做六边形半径早退，避免外围 60%+ 最终被 discard 的空白像素白跑天光、地形法线、
	// 地平线阴影与云影采样。
	vec2 local = macro_hex_local(v_world_pos, hex_size);
	float r_hex = length(local);
	float apron_r = mix(0.24, 0.68, density);
	if (r_hex > apron_r + 0.16) discard;

	float g_byte = floor(data.g * 255.0 + 0.5);
	float b_byte = floor(data.b * 255.0 + 0.5);
	float region_style = floor(g_byte / 16.0);
	float era = mod(b_byte, 16.0);
	float walled = step(0.5, mod(floor(b_byte / 16.0), 2.0));

	float lat_signed = clamp(map_uv.y, 0.0, 1.0) * 2.0 - 1.0;
	EarthDaylight ed = eval_earth_daylight(map_uv, lat_signed, day_night_enabled);

	float cell_seed = bf_hash12(vec2(mod(cell, 251.0), floor(cell / 251.0)));
	float apron_wobble = (bf_vnoise(local * 4.5 + cell_seed * 19.0) - 0.5) * 0.11;
	float apron_cov = (1.0 - smoothstep(apron_r * 0.55, apron_r + 0.05, r_hex + apron_wobble)) * 0.72;

	// Regional / era base palette matching building_compound + BG_URBAN_MAT.
	vec3 mat_col = region_style > 1.5 && region_style < 2.5 ? vec3(0.55, 0.47, 0.35)
		: (region_style > 0.5 && region_style < 1.5 ? vec3(0.52, 0.46, 0.37)
		: (region_style > 3.5 ? vec3(0.41, 0.39, 0.36) : vec3(0.45, 0.41, 0.34)));
	mat_col = mix(mat_col, vec3(0.37, 0.38, 0.39), smoothstep(5.5, 9.0, era) * 0.65);

	vec3 roof_early = region_style > 1.5 && region_style < 2.5 ? vec3(0.66, 0.55, 0.39)
		: (region_style > 0.5 && region_style < 1.5 ? vec3(0.68, 0.39, 0.25)
		: (region_style > 2.5 && region_style < 3.5 ? vec3(0.36, 0.39, 0.44)
		: vec3(0.58, 0.44, 0.27)));
	vec3 roof_mid = region_style > 1.5 && region_style < 2.5 ? vec3(0.62, 0.53, 0.40)
		: (region_style > 0.5 && region_style < 1.5 ? vec3(0.66, 0.35, 0.22)
		: (region_style > 2.5 && region_style < 3.5 ? vec3(0.34, 0.37, 0.43)
		: vec3(0.54, 0.34, 0.24)));
	vec3 roof_late = vec3(0.48, 0.52, 0.56);
	vec3 roof_base = era < 3.0 ? mix(roof_early, roof_mid, era / 3.0)
		: mix(roof_mid, roof_late, smoothstep(4.5, 9.5, era));

	// Sun cast direction in hex-local plane.
	vec2 sun_h = ed.sun_dir.xy;
	vec2 cast_dir = -sun_h / max(length(sun_h), 1e-4);
	float cast_len = 0.045 + 0.065 * (1.0 - clamp(ed.sun_dir.z, 0.0, 1.0));

	// Evaluate 3..6 deterministic miniature top-down roofs in the hex cluster
	// (halves per-pixel ALU while keeping far-zoom silhouettes readable).
	int roof_count = 3 + int(floor(density * 3.0 + 0.5));
	float roof_hit = 0.0;
	float shadow_hit = 0.0;
	float window_hit = 0.0;
	vec2 roof_slope = vec2(0.0);
	vec3 roof_tint = roof_base;
	for (int k = 0; k < 6; k++) {
		if (k >= roof_count) break;
		float fk = float(k);
		float h0 = bf_hash12(vec2(cell_seed * 97.0 + fk * 13.7, fk * 5.3 + 1.1));
		float h1 = bf_hash12(vec2(cell_seed * 53.0 + fk * 7.1, fk * 11.9 + 2.3));
		float h2 = bf_hash12(vec2(cell_seed * 29.0 + fk * 17.3, fk * 3.1 + 4.7));
		float ang = (k == 0) ? (cell_seed * 6.2831853)
			: (fk * 2.3999632 + cell_seed * 6.2831853);
		float dist = (k == 0) ? 0.0
			: mix(0.16, apron_r * 0.74, sqrt((fk + 0.3) / float(roof_count)));
		vec2 center_k = vec2(cos(ang), sin(ang)) * dist;
		float rot = ang + (h0 - 0.5) * 0.6;
		float cr = cos(rot);
		float sr = sin(rot);
		vec2 rel = local - center_k;
		vec2 rp = vec2(cr * rel.x + sr * rel.y, -sr * rel.x + cr * rel.y);
		vec2 bsize = (k == 0)
			? vec2(0.125 + density * 0.045, 0.095 + density * 0.035)
			: vec2(0.088 + h1 * 0.050, 0.065 + h2 * 0.035) * mix(0.85, 1.15, density);
		float d_box = bf_box(rp, bsize);
		float cov = 1.0 - smoothstep(-0.015, 0.015, d_box);
		if (cov > roof_hit) {
			roof_hit = cov;
			float slope_sign = rp.y >= 0.0 ? 0.38 : -0.38;
			roof_slope = vec2(-sr * slope_sign, cr * slope_sign);
			// Pseudo-4D tint hint at macro scale: inner central roofs preserve historic hue.
			vec3 c_var = (k <= 1 && era >= 6.0 && density >= 0.5)
				? mix(roof_mid, roof_base, 0.35)
				: roof_base;
			roof_tint = c_var * mix(0.86, 1.14, h2);
			window_hit = max(window_hit, cov * step(0.35, h1) * smoothstep(0.01, 0.04, -d_box));
		}
		vec2 srel = rel - cast_dir * cast_len;
		vec2 srp = vec2(cr * srel.x + sr * srel.y, -sr * srel.x + cr * srel.y);
		float d_sh = bf_box(srp, bsize * 1.04);
		shadow_hit = max(shadow_hit, (1.0 - smoothstep(-0.025, 0.035, d_sh)) * (1.0 - cov));
	}

	// Optional historic stone wall hint around dense classical/medieval clusters.
	float wall_ring = 0.0;
	if (walled > 0.5) {
		float wr = apron_r * 0.84;
		wall_ring = (1.0 - smoothstep(0.012, 0.032, abs(r_hex - wr))) * 0.85;
	}

	float glyph = max(apron_cov, max(roof_hit, max(wall_ring, shadow_hit * 0.42)));
	if (glyph <= 0.01) discard;

	vec2 terrain_xy = vec2(0.0);
	if (visual_quality >= 2 && terrain_normal_tex_bound) {
		terrain_xy = (visual_sample_terrain_normal(map_uv).rg * 2.0 - 1.0)
			* terrain_normal_influence;
	}
	vec3 wl_bounce = vec3(0.0);
	TerrainHorizonSample hs = macro_horizon(map_uv, ed.sun_dir, wl_bounce);
	float cloud_visibility = cloud_shadow_direct_visibility(map_uv, ed.local_day);

	vec3 color = mat_col;
	color = mix(color, vec3(0.18, 0.21, 0.26), shadow_hit * 0.42 * clamp(ed.local_day, 0.0, 1.0)
		* hs.direct_visibility * cloud_visibility);
	color = mix(color, vec3(0.50, 0.47, 0.42), wall_ring);
	color = mix(color, roof_tint, roof_hit);

	vec3 N = normalize(vec3(terrain_xy + roof_slope * roof_hit, 1.0));
	bool macro_lit = hs.sky_visibility < 0.0;
	vec3 amb_n = N;
	float sky = 1.0;
	if (hs.has_data) {
		amb_n = normalize(mix(N, hs.bent_normal, gi_bent_strength));
		sky = terrain_horizon_apply_normal(hs.sky_visibility, N, hs.bent_normal);
	}
	vec3 amb = sky_ambient_srgb(ed.local_day, amb_n, ed.amb_col, ed.sun_col, ed.sun_dir);
	vec3 emit = vec3(0.0);
	if (knowledge > 0.88) {
		float window_night = smoothstep(BUILDING_MACRO_WINDOW_NIGHT_START,
			BUILDING_MACRO_WINDOW_NIGHT_FULL, ed.pixel_night);
		float cluster_glow = (1.0 - smoothstep(0.0, apron_r * 0.85, r_hex)) * 0.35;
		emit += vec3(1.0, 0.62, 0.26) * (window_hit * 0.95 + cluster_glow)
			* window_night * BUILDING_MACRO_WINDOW_LIGHT_GAIN * 0.72;
		float early = 1.0 - smoothstep(1.5, 4.0, era);
		float hearth = (1.0 - smoothstep(0.0, 0.24, r_hex)) * 0.55;
		emit += vec3(1.0, 0.50, 0.18) * hearth * window_night * early;
	}
	color = bf_shade_surface(color, N, ed.sun_dir, ed.sun_col, amb, EARTH_MOONLIGHT,
		ed.local_day, ed.moon_strength, hs.direct_visibility * cloud_visibility,
		sky, wl_bounce, macro_lit, tod_exposure, 0.82, 0.0, 0.24, emit);
	if (knowledge < 0.88) {
		float gray = dot(color, vec3(0.299, 0.587, 0.114));
		color = mix(vec3(gray), color, 0.35) * 0.72;
	}
	float memory_alpha = mix(0.66, 1.0, step(0.04, knowledge));
	float alpha = clamp(glyph * (0.68 + 0.32 * density), 0.0, 1.0) * macro_fade * memory_alpha;
	COLOR = vec4(color, alpha * 0.94);
}
