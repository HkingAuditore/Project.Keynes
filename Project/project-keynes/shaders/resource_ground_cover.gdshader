shader_type canvas_item;
render_mode unshaded, blend_mix;

#include "res://shaders/include/shader_quality.gdshaderinc"

// ════════════════════════════════════════════════════════════════════════
// resource_ground_cover.gdshader: wild plant communities and grazing traces.
//
// One full-world quad, zero geometry per cell (same addressing as FogOfWarLayer):
// map index -> cell -> cover_lut. The cover LUT is written by ResourceGroundCover only
// from resource observations (fog memory), so unexplored cells are always empty.
//
// cover_lut (RGBA8, nearest):
//   R = primary layer * 16 + secondary layer   (cover_albedo layers 0..15)
//   G = primary abundance  (0 = no plant community)
//   B = secondary abundance
//   A = trace kind * 64 + trace strength (kind 1..3 -> layer trace_layer_base + kind - 1)
// memory_lut: last-seen climate (temp, moisture, snow, vitality), shared with the props.
//
// Textures are sampled in WORLD space, so neighbouring cells of one species merge into a
// single continuous meadow; cell borders are warped by noise and broken by clumping.
// All periodic quantities snap to the east-west wrap period so the seam is invisible.
//
// Cost per pixel (desktop q2): 3 cell taps (2 fetches each) + memory + height-relief
// probes + terrain normal + horizon + 4 albedo + 1 normal. q1: 1 tap, 3 albedo.
// Mobile: no normal map, no relief probes, no extra taps, no anti-tiling sample (compile-time).
// ════════════════════════════════════════════════════════════════════════

uniform sampler2D cover_lut : filter_nearest, repeat_disable;
uniform sampler2D cover_edge_lut : filter_nearest, repeat_disable;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
// [cover-cell-field 2026-11-22] High-quality desktop 3-cell continuous blending:
// offset-space mirror of cover_lut (1 texel = 1 hex at (col, row)) sampled via
// pk_hex_tri + pk_hex_sharpen, matching terrain's smooth ecotone transitions.
uniform sampler2D cover_grid_tex : filter_nearest, repeat_disable;
uniform vec2 cover_grid_dims = vec2(0.0);
uniform bool cover_grid_bound = false;
#endif
uniform sampler2D memory_lut : filter_nearest, repeat_disable;
// Live climate for currently visible cells (same blend rule as resource_impostor).
uniform sampler2D dyn_lut : filter_nearest, repeat_disable;
uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform bool has_dynamic_lut = false;
uniform bool fog_enabled = true;
// Keep ground cover on the same memory-fog contract as terrain and props.
uniform bool fog_gray_enabled = true;
uniform float fog_gray_strength : hint_range(0.0, 1.0) = 0.94;
uniform bool fog_early_out_enabled = false;
uniform float fog_early_out_k : hint_range(0.0, 0.5) = 0.02;
uniform sampler2DArray cover_albedo : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray cover_normal : filter_linear_mipmap, repeat_enable;
uniform bool art_bound = false;
uniform vec2 lut_dims = vec2(1.0);
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform float hex_size = 22.0;
uniform float camera_zoom = 1.0;
uniform float world_time = 0.0;
uniform int visual_quality = 1;
uniform float cover_opacity = 1.0;
uniform float tile_hex = 1.6;
uniform float edge_warp_hex = 0.35;
uniform float clump_scale_hex = 2.5;
uniform int cover_taps = 1;
uniform float edge_blend_strength = 0.85;
uniform float normal_strength = 0.8;
uniform float shadow_strength = 0.45;
uniform float lens_amount = 0.0;
uniform float lens_dim = 0.35;
uniform float trace_opacity = 1.0;
uniform float far_opacity = 1.0;
// [cover-ground-fit 2026-11-18] 地被贴合地表。
// slope_fit：坡面面积变形的增益（俯视下斜面的 1 单位只投影 nz，沿坡 /nz）。
// ground_tint：草地色温向脚下 hypsometric 地表色靠拢的比例（只取相对色偏，不动明度）。
uniform float cover_ground_tint = 0.35;
// 地表融合：低频世界噪声把连续群落拆成可见地表的斑块；高度图邻域起伏
// 在坡折处进一步羽化覆盖物，让地形颜色和细节能穿出来。
uniform float cover_noise_strength = 0.78;
uniform float cover_noise_scale_hex = 2.8;
uniform float cover_noise_threshold = 0.60;
uniform float cover_noise_feather = 0.06;
uniform float cover_noise_power = 1.2;
uniform float cover_height_blend = 0.55;
uniform float cover_height_probe_hex = 0.42;
uniform float cover_height_relief_low = 0.003;
uniform float cover_height_relief_high = 0.028;
uniform float trace_noise_strength = 0.82;
uniform float trace_noise_scale_hex = 2.0;
uniform float trace_noise_threshold = 0.60;
uniform float trace_noise_feather = 0.05;
uniform float trace_noise_power = 1.2;
uniform float trace_height_blend = 0.80;
uniform float plant_alpha_low = 0.20;
uniform float plant_alpha_high = 0.58;
uniform float plant_clump_low = 0.25;
uniform float plant_clump_high = 0.52;
uniform float trace_alpha_low = 0.20;
uniform float trace_alpha_high = 0.62;
uniform float trace_clump_low = 0.05;
uniform float trace_clump_high = 0.40;
uniform float trace_light_gain = 1.0;
// Material color and lighting calibration.
uniform float cover_saturation = 1.45;
uniform float cover_gain = 1.22;
uniform vec3 cover_grade = vec3(1.05, 1.0, 0.72);
uniform float light_gain = 1.32;
uniform float light_neutralize = 0.55;
uniform float cover_sky_gain = 0.62;
uniform float cover_sun_gain = 1.0;
// 天光 / 直射增益与颜色参数由 ResourceVisualProfile 提供，便于逐项校准。
uniform float trace_layer_base = 13.0;
uniform float climate_response = 0.7;
uniform float snow_response = 0.85;
uniform float vitality_dead_threshold = 0.04;
uniform float vitality_power = 0.65;
uniform float wind_strength = 0.35;
uniform float weather_wind_boost = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.18);
uniform bool has_height_tex = false;
uniform bool has_flow_tex = false;
uniform float sea_level = 0.42;
uniform float river_clear_threshold = 0.54;
uniform bool terrain_normal_tex_bound = false;
uniform float terrain_normal_influence = 0.65;
uniform bool terrain_horizon_tex_bound = false;
uniform float terrain_horizon_max_angle = 1.309;
uniform float terrain_horizon_softness = 0.30;
uniform float terrain_horizon_strength = 0.90;
uniform float terrain_horizon_cast_floor = 0.82;
uniform int terrain_horizon_debug_view = 0;
uniform bool gi_lut_bound = false;
uniform vec3 gi_horizon_lut[16];
uniform float gi_ao_strength = 0.90;
uniform float gi_ao_floor = 0.38;
uniform float gi_ao_smoothing = 0.75;
uniform float gi_bent_strength = 0.35;
uniform float gi_normal_floor = 0.85;
uniform float season_phase = 1.0;
uniform float day_phase = 0.25;
uniform float axial_tilt_rad = 0.4101523;
uniform bool day_night_enabled = true;
uniform bool tod_debug_sun_position_enabled = false;
uniform vec2 tod_debug_sun_uv = vec2(0.25, 0.5);
uniform float tod_debug_sun_height_scale = 1.0;
uniform vec3 tod_sun_dir = vec3(0.4, -0.7, 0.6);
uniform float tod_exposure = 1.0;
#define VT_USE_MAP_INDEX
#define VT_USE_HEIGHT
#define VT_USE_TERRAIN_NORMAL
#define VT_USE_EDGE_DISTANCE
#define VT_USE_HORIZON
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"
#include "res://shaders/include/earth_daylight.gdshaderinc"
#include "res://shaders/include/cloud_shadow.gdshaderinc"
#define PK_WORLD_LIGHTING_FIELD
#include "res://shaders/include/world_lighting_field.gdshaderinc"
#include "res://shaders/include/fog_memory.gdshaderinc"
#include "res://shaders/include/surface_wind.gdshaderinc"
vec2 wrap_map_uv(vec2 uv) { return visual_static_wrap_uv(uv); }
#include "res://shaders/include/terrain_horizon.gdshaderinc"
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
#include "res://shaders/include/hex_cell_core.gdshaderinc"
#endif

varying vec2 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

// World units per period cell, snapped so the wrap period holds an integer count.
float gc_snap(float s) {
	if (wrap_period_x <= 0.0001) {
		return s;
	}
	return wrap_period_x / max(1.0, floor(wrap_period_x / s + 0.5));
}

float gc_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Value noise on a lattice of `scale` world units, periodic across the map wrap.
float gc_noise(vec2 wp, float scale, float salt) {
	float s = gc_snap(scale);
	vec2 p = wp / s;
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = i.x;
	float x1 = i.x + 1.0;
	if (wrap_period_x > 0.0001) {
		float cells = floor(wrap_period_x / s + 0.5);
		x0 = mod(x0, cells);
		x1 = mod(x1, cells);
	}
	vec2 o = vec2(salt * 17.13, salt * 5.71);
	return mix(mix(gc_hash(vec2(x0, i.y) + o), gc_hash(vec2(x1, i.y) + o), f.x),
		mix(gc_hash(vec2(x0, i.y + 1.0) + o), gc_hash(vec2(x1, i.y + 1.0) + o), f.x), f.y);
}

vec2 gc_wrap(vec2 wp) {
	if (wrap_period_x > 0.0001) {
		wp.x = wrap_origin_x + mod(wp.x - wrap_origin_x, wrap_period_x);
	}
	return wp;
}

vec2 gc_map_uv(vec2 wp) {
	return (wp - world_origin) / max(world_size, vec2(0.0001));
}

// Cell under a world point; -1 when outside the map.
float gc_cell(vec2 wp) {
	vec4 encoded = visual_sample_map_index(gc_map_uv(wp));
	float lo = floor(encoded.g * 255.0 + 0.5);
	float hi = floor(encoded.b * 255.0 + 0.5);
	float cell = lo + hi * 256.0;
	return (cell >= 65535.0 || cell >= lut_dims.x * lut_dims.y) ? -1.0 : cell;
}

vec2 gc_lut_uv(float cell) {
	return (vec2(mod(cell, lut_dims.x), floor(cell / lut_dims.x)) + 0.5) / lut_dims;
}

vec4 gc_cover(float cell) {
	return cell < 0.0 ? vec4(0.0) : floor(texture(cover_lut, gc_lut_uv(cell)) * 255.0 + 0.5);
}

float gc_height_at(vec2 map_uv) {
	vec4 height_sample = visual_sample_height(visual_static_wrap_uv(map_uv));
	return (height_sample.r * 256.0 + height_sample.g) / 257.0;
}

float gc_height_relief(vec2 map_uv) {
	if (!has_height_tex) {
		return 0.0;
	}
	vec2 probe = vec2(hex_size * max(cover_height_probe_hex, 0.01))
		/ max(world_size, vec2(0.0001));
	float center = gc_height_at(map_uv);
	float east = gc_height_at(map_uv + vec2(probe.x, 0.0));
	float west = gc_height_at(map_uv - vec2(probe.x, 0.0));
	float north = gc_height_at(map_uv + vec2(0.0, probe.y));
	float south = gc_height_at(map_uv - vec2(0.0, probe.y));
	float relief = max(max(abs(east - center), abs(west - center)),
		max(abs(north - center), abs(south - center)));
	// A broad flat plain stays fully eligible. Height changes over roughly one
	// hex are treated as a blend edge, with a soft shoulder to avoid contour bands.
	return smoothstep(cover_height_relief_low, max(cover_height_relief_high,
		cover_height_relief_low + 0.0001), relief);
}

#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
vec4 gc_cover_grid(ivec2 c, PkHexGrid g) {
	if (c.y < 0 || c.y >= g.map_h) {
		return vec4(0.0);
	}
	ivec2 tc = ivec2(pk_posmod(c.x, g.map_w), c.y);
	return floor(texelFetch(cover_grid_tex, tc, 0) * 255.0 + 0.5);
}

vec2 gc_offset_to_world(ivec2 off) {
	return vec2(
		hex_size * PK_HEX_SQRT3 * (float(off.x) + 0.5 * float(off.y & 1)),
		hex_size * 1.5 * float(off.y)
	);
}

void gc_accum_layer(float layer, float weight, inout vec3 ls, inout vec3 ws) {
	if (weight <= 0.0001) {
		return;
	}
	if (ws.x > 0.0 && ls.x == layer) { ws.x += weight; return; }
	if (ws.y > 0.0 && ls.y == layer) { ws.y += weight; return; }
	if (ws.z > 0.0 && ls.z == layer) { ws.z += weight; return; }
	if (ws.x <= 0.0) { ls.x = layer; ws.x = weight; return; }
	if (ws.y <= 0.0) { ls.y = layer; ws.y = weight; return; }
	if (ws.z <= 0.0) { ls.z = layer; ws.z = weight; return; }
	if (ws.x <= ws.y && ws.x <= ws.z) {
		if (weight > ws.x) { ls.x = layer; ws.x = weight; }
	} else if (ws.y <= ws.z) {
		if (weight > ws.y) { ls.y = layer; ws.y = weight; }
	} else {
		if (weight > ws.z) { ls.z = layer; ws.z = weight; }
	}
}

vec4 gc_sample_albedo_hq(vec2 uv, vec2 dx, vec2 dy, vec2 sway, float layer, float anti_m) {
	vec4 s0 = textureGrad(cover_albedo, vec3(uv + sway, layer), dx, dy);
	mat2 rot = mat2(vec2(0.766, 0.643), vec2(-0.643, 0.766)) * 0.61;
	vec4 s1 = textureGrad(cover_albedo, vec3(rot * uv + vec2(0.31, 0.17) + sway, layer),
		rot * dx, rot * dy);
	return mix(s0, s1, anti_m);
}

vec4 gc_cell_climate(float cid) {
	vec2 cell_uv = gc_lut_uv(cid);
	vec4 c = texture(memory_lut, cell_uv);
	if (has_dynamic_lut) {
		float live = fog_enabled ? step(0.88, texture(enum_lut, cell_uv).a) : 1.0;
		c = mix(c, texture(dyn_lut, cell_uv), live);
	}
	return c;
}
#endif

void fragment() {
	vec2 wp = gc_wrap(v_world);
	float hex_px = hex_size * camera_zoom;
	// Gradients come from the unwrapped, continuous position (no seam spikes) and are
	// taken before any branch so mip selection and AA stay valid in divergent quads.
	float tile = gc_snap(max(tile_hex, 0.1) * hex_size);
	vec2 uv = wp / tile;
	vec2 dx = dFdx(v_world) / tile;
	vec2 dy = dFdy(v_world) / tile;

	vec2 terrain_map_uv = visual_static_wrap_uv(gc_map_uv(wp));
	float terrain_height = 0.0;
	float terrain_land = 1.0;
	float terrain_river = 1.0;
	float terrain_relief = 0.0;
	if (has_height_tex) {
		vec4 ground = visual_sample_height(terrain_map_uv);
		terrain_height = (ground.r * 256.0 + ground.g) / 257.0;
		terrain_land = smoothstep(sea_level - 0.002, sea_level + 0.004, terrain_height);
		if (terrain_land <= 0.001) {
			discard;
		}
		terrain_river = has_flow_tex
			? 1.0 - smoothstep(river_clear_threshold - 0.10, river_clear_threshold, ground.b)
			: 1.0;
	}

	// Warped lookup position: community borders follow noise, not hexagon edges.
	float warp_scale = hex_size * 0.85;
	vec2 warp = (vec2(gc_noise(wp, warp_scale, 1.0), gc_noise(wp, warp_scale, 2.0)) - 0.5)
		* 2.0 * edge_warp_hex * hex_size;
	warp += (vec2(gc_noise(wp, warp_scale * 0.31, 3.0), gc_noise(wp, warp_scale * 0.31, 4.0)) - 0.5)
		* 0.7 * edge_warp_hex * hex_size;
	vec2 lookup = wp + warp;

	float cell = -1.0;
	float layer_p = 0.0;
	float layer_s = 0.0;
	float ab_p = 0.0;
	float ab_s = 0.0;
	float trace_kind = 0.0;
	float trace_k = 0.0;
	bool use_field = false;
	vec3 field_ls = vec3(0.0);
	vec3 field_ws = vec3(0.0);
	vec4 field_climate = vec4(0.0);
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	float field_aa = pk_hex_field_aa(v_world, hex_size, 1.5);
	use_field = visual_quality >= 2 && cover_grid_bound
		&& cover_grid_dims.x >= 1.0 && cover_grid_dims.y >= 1.0;
	if (use_field) {
		PkHexGrid grid;
		grid.hex_size = hex_size;
		grid.map_w = int(cover_grid_dims.x + 0.5);
		grid.map_h = int(cover_grid_dims.y + 0.5);
		PkHexTri tri = pk_hex_tri(gc_wrap(lookup), grid);
		float band = clamp(max(0.84, field_aa), 1e-4, PK_FIELD_BAND_MAX);
		vec3 w3 = pk_hex_sharpen(tri.w_raw, band);

		vec4 cv0 = gc_cover_grid(tri.c0, grid);
		vec4 cv1 = gc_cover_grid(tri.c1, grid);
		vec4 cv2 = gc_cover_grid(tri.c2, grid);

		// Permutation-invariant 3-cell accumulation (primary + within-cell secondary).
		// Every layer weight is C1-continuous across both species-to-species and
		// species-to-bare borders, eliminating midline UV/normal/secondary-layer pops.
		float clump_sec = smoothstep(0.42, 0.62, gc_noise(wp, clump_scale_hex * hex_size * 0.8, 7.0));
		float lp0 = floor(cv0.r / 16.0);
		float ls0 = cv0.r - lp0 * 16.0;
		float abp0 = cv0.g / 255.0;
		float abs0 = cv0.b / 255.0;
		float m0 = abs0 * clump_sec;
		gc_accum_layer(lp0, w3.x * abp0 * (1.0 - m0), field_ls, field_ws);
		gc_accum_layer(ls0, w3.x * abs0 * m0, field_ls, field_ws);

		float lp1 = floor(cv1.r / 16.0);
		float ls1 = cv1.r - lp1 * 16.0;
		float abp1 = cv1.g / 255.0;
		float abs1 = cv1.b / 255.0;
		float m1 = abs1 * clump_sec;
		gc_accum_layer(lp1, w3.y * abp1 * (1.0 - m1), field_ls, field_ws);
		gc_accum_layer(ls1, w3.y * abs1 * m1, field_ls, field_ws);

		float lp2 = floor(cv2.r / 16.0);
		float ls2 = cv2.r - lp2 * 16.0;
		float abp2 = cv2.g / 255.0;
		float abs2 = cv2.b / 255.0;
		float m2 = abs2 * clump_sec;
		gc_accum_layer(lp2, w3.z * abp2 * (1.0 - m2), field_ls, field_ws);
		gc_accum_layer(ls2, w3.z * abs2 * m2, field_ls, field_ws);

		ab_p = w3.x * mix(abp0, abs0, m0) + w3.y * mix(abp1, abs1, m1) + w3.z * mix(abp2, abs2, m2);
		layer_p = field_ls.x;

		float tk0 = floor(cv0.a / 64.0);
		float tk1 = floor(cv1.a / 64.0);
		float tk2 = floor(cv2.a / 64.0);
		float tw0 = w3.x * ((cv0.a - tk0 * 64.0) / 63.0);
		float tw1 = w3.y * ((cv1.a - tk1 * 64.0) / 63.0);
		float tw2 = w3.z * ((cv2.a - tk2 * 64.0) / 63.0);
		float best_tk = 0.0;
		float best_tw = 0.0;
		if (tk0 > 0.5 && tw0 > 0.0) { best_tk = tk0; best_tw = tw0; }
		if (tk1 > 0.5 && tw1 > 0.0) {
			if (tk1 == best_tk) { best_tw += tw1; }
			else if (tw1 > best_tw) { best_tk = tk1; best_tw = tw1; }
		}
		if (tk2 > 0.5 && tw2 > 0.0) {
			if (tk2 == best_tk) { best_tw += tw2; }
			else if (tw2 > best_tw) { best_tk = tk2; best_tw = tw2; }
		}
		trace_kind = best_tk;
		trace_k = best_tw;

		// Blend climate continuously across active vertices so phenology/vitality
		// never steps at the hex midline.
		if (ab_p > 0.001 || (trace_kind > 0.5 && trace_k > 0.001)) {
			float cw_sum = 0.0;
			vec4 c_sum = vec4(0.0);
			float a0 = w3.x * ((abp0 > 0.0 || tw0 > 0.0) ? 1.0 : 0.0);
			float a1 = w3.y * ((abp1 > 0.0 || tw1 > 0.0) ? 1.0 : 0.0);
			float a2 = w3.z * ((abp2 > 0.0 || tw2 > 0.0) ? 1.0 : 0.0);
			if (a0 > 0.001) {
				float cid0 = gc_cell(gc_offset_to_world(tri.c0));
				if (cid0 >= 0.0) { c_sum += gc_cell_climate(cid0) * a0; cw_sum += a0; cell = cid0; }
			}
			if (a1 > 0.001) {
				float cid1 = gc_cell(gc_offset_to_world(tri.c1));
				if (cid1 >= 0.0) { c_sum += gc_cell_climate(cid1) * a1; cw_sum += a1; if (cell < 0.0) { cell = cid1; } }
			}
			if (a2 > 0.001) {
				float cid2 = gc_cell(gc_offset_to_world(tri.c2));
				if (cid2 >= 0.0) { c_sum += gc_cell_climate(cid2) * a2; cw_sum += a2; if (cell < 0.0) { cell = cid2; } }
			}
			if (cw_sum > 0.0001) {
				field_climate = c_sum / cw_sum;
			} else {
				cell = gc_cell(lookup);
				if (cell >= 0.0) {
					field_climate = gc_cell_climate(cell);
				}
			}
		}
	} else {
		cell = gc_cell(lookup);
		vec4 cover = gc_cover(cell);
		layer_p = floor(cover.r / 16.0);
		layer_s = cover.r - layer_p * 16.0;
		ab_p = cover.g / 255.0;
		ab_s = cover.b / 255.0;
		trace_kind = floor(cover.a / 64.0);
		trace_k = (cover.a - trace_kind * 64.0) / 63.0;
	}
#else
	cell = gc_cell(lookup);
	vec4 cover = gc_cover(cell);
	layer_p = floor(cover.r / 16.0);
	layer_s = cover.r - layer_p * 16.0;
	ab_p = cover.g / 255.0;
	ab_s = cover.b / 255.0;
	trace_kind = floor(cover.a / 64.0);
	trace_k = (cover.a - trace_kind * 64.0) / 63.0;
#endif

	vec3 out_pm = vec3(0.0);
	float out_a = 0.0;
	float fog_k = (fog_enabled && cell >= 0.0) ? texture(enum_lut, gc_lut_uv(cell)).a : 1.0;
	if (art_bound && cell >= 0.0 && (ab_p > 0.001 || (trace_kind > 0.5 && trace_k > 0.001))) {
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
		if (has_height_tex && (cover_height_blend > 0.001 || trace_height_blend > 0.001)) {
			terrain_relief = gc_height_relief(terrain_map_uv);
		}
#endif
		vec4 climate = field_climate;
		if (!use_field) {
			vec2 cell_uv = gc_lut_uv(cell);
			climate = texture(memory_lut, cell_uv);
			if (has_dynamic_lut) {
				float live = fog_enabled ? step(0.88, texture(enum_lut, cell_uv).a) : 1.0;
				climate = mix(climate, texture(dyn_lut, cell_uv), live);
			}
		}
		float health = pow(clamp(climate.a, 0.0, 1.0), vitality_power);
		float snow = clamp(climate.b * snow_response, 0.0, 1.0);
		// Temperature phenology with the vegetation palette's thresholds
		// (vegetation_climate.gdshaderinc) so the meadow turns with the woods: cool
		// transition -> autumn gold, cold -> winter-withered, mild + moist -> fresh green,
		// heat counts as drought. A world-space jitter staggers the change across cells.
		float temp_j = climate.r + (gc_noise(wp, hex_size * 1.3, 11.0) - 0.5) * 0.08;
		float heat = smoothstep(0.74, 0.96, climate.r);
		float golden = smoothstep(0.16, 0.34, temp_j) * (1.0 - smoothstep(0.38, 0.58, temp_j))
			* mix(0.55, 1.0, smoothstep(0.30, 0.68, climate.g));
		float withered = 1.0 - smoothstep(0.16, 0.38, temp_j);
		float fresh = smoothstep(0.30, 0.56, temp_j) * (1.0 - smoothstep(0.62, 0.82, climate.r))
			* smoothstep(0.30, 0.68, climate.g) * health;
		float cool = 1.0 - smoothstep(0.20, 0.44, climate.r);
		float dry = clamp(max((0.35 - climate.g) * 1.4 + (1.0 - health) * 0.45, heat * 0.78), 0.0, 1.0);

		// Soft community edge: fraction of nearby taps that share this community
		// (only used by the legacy single-cell path; high-quality field path blends continuously).
		float edge = 1.0;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
		if (!use_field && cover_taps > 1 && ab_p > 0.0) {
			float r = hex_size * 0.22;
			vec4 c1 = gc_cover(gc_cell(lookup + vec2(r, r * 0.35)));
			vec4 c2 = gc_cover(gc_cell(lookup - vec2(r * 0.45, r)));
			float m1 = (floor(c1.r / 16.0) == layer_p ? 1.0 : 0.0) * c1.g / 255.0;
			float m2 = (floor(c2.r / 16.0) == layer_p ? 1.0 : 0.0) * c2.g / 255.0;
			edge = (1.0 + m1 + m2) / 3.0 / max(ab_p, 0.001);
			edge = smoothstep(0.15, 0.85, clamp(edge, 0.0, 1.0));
		}
#endif

		// Shared local wind drives both a bounded UV sway and a world-space wave crest.
		// The legacy phase stays as the fallback where the global sampler is gated out.
		vec2 w = normalize(wind_dir + vec2(0.0001));
		float gust = sin(world_time * 1.15 + dot(wp, w) / (hex_size * 0.26))
			+ 0.4 * sin(world_time * 2.3 + dot(wp, vec2(-w.y, w.x)) / (hex_size * 0.17));
		vec2 sway = w * gust * 0.0055 * (0.5 + wind_strength + weather_wind_boost * 0.6);
		float shared_activity = 0.0;
		float shared_crest = 0.0;
		if (pk_surface_wind_active()) {
			vec4 shared = pk_surface_wind(wp);
			shared_activity = pk_surface_wind_activity(shared);
			// Use a fixed macro wave axis and constant clock rate so wind rotation
			// or gust changes never cause world-space phase snapping.
			float phase = wp.x * 0.11 + wp.y * 0.08 - surface_wind_time * 0.95;
			float phase_per_pixel = 0.14 * max(length(dx), length(dy)) * tile;
			float wave_lod = 1.0 - smoothstep(0.85, 1.65, phase_per_pixel);
			float crest = cos(phase + shared.z * 1.7) * 0.5 + 0.5;
			shared_crest = (smoothstep(0.24, 0.86, crest) - 0.34) * wave_lod;
			float pressure = mix(shared.z, shared.w, 0.28);
			float flutter = sin(phase * 2.0 + shared.w * 3.1);
			sway = shared.xy * shared_activity * wave_lod
				* (0.0012 + 0.0018 * pressure + 0.0006 * flutter);
		}

		float clump = gc_noise(wp, clump_scale_hex * hex_size, 5.0) * 0.7
			+ gc_noise(wp, clump_scale_hex * hex_size * 0.37, 6.0) * 0.3;
		vec3 plant_pm = vec3(0.0);
		float raw_plant_a = 0.0;
		float abundance = ab_p;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
		if (use_field) {
			float anti_m = smoothstep(0.35, 0.65, gc_noise(wp, hex_size * 3.7, 9.0));
			float w_sum = field_ws.x + field_ws.y + field_ws.z;
			if (w_sum > 0.0001) {
				vec3 nw = field_ws / w_sum;
				if (nw.x > 0.0001) {
					vec4 s0 = gc_sample_albedo_hq(uv, dx, dy, sway, field_ls.x, anti_m);
					plant_pm += s0.rgb * s0.a * nw.x;
					raw_plant_a += s0.a * nw.x;
				}
				if (nw.y > 0.0001) {
					vec4 s1 = gc_sample_albedo_hq(uv, dx, dy, sway, field_ls.y, anti_m);
					plant_pm += s1.rgb * s1.a * nw.y;
					raw_plant_a += s1.a * nw.y;
				}
				if (nw.z > 0.0001) {
					vec4 s2 = gc_sample_albedo_hq(uv, dx, dy, sway, field_ls.z, anti_m);
					plant_pm += s2.rgb * s2.a * nw.z;
					raw_plant_a += s2.a * nw.z;
				}
			}
		} else {
			vec4 a = textureGrad(cover_albedo, vec3(uv + sway, layer_p), dx, dy);
			if (visual_quality >= 2) {
				mat2 rot = mat2(vec2(0.766, 0.643), vec2(-0.643, 0.766)) * 0.61;
				vec4 a2 = textureGrad(cover_albedo, vec3(rot * uv + vec2(0.31, 0.17) + sway, layer_p),
					rot * dx, rot * dy);
				float m = smoothstep(0.35, 0.65, gc_noise(wp, hex_size * 3.7, 9.0));
				a = mix(a, a2, m);
			}
			vec4 b = textureGrad(cover_albedo, vec3(uv * 0.93 + vec2(0.37, 0.21) + sway, layer_s), dx * 0.93, dy * 0.93);
			float mix_s = ab_s * smoothstep(0.42, 0.62, gc_noise(wp, clump_scale_hex * hex_size * 0.8, 7.0));
			plant_pm = mix(a.rgb * a.a, b.rgb * b.a, mix_s);
			raw_plant_a = mix(a.a, b.a, mix_s);
			abundance = mix(ab_p, ab_s, mix_s);
		}
#else
		vec4 a = textureGrad(cover_albedo, vec3(uv + sway, layer_p), dx, dy);
		vec4 b = textureGrad(cover_albedo, vec3(uv * 0.93 + vec2(0.37, 0.21) + sway, layer_s), dx * 0.93, dy * 0.93);
		float mix_s = ab_s * smoothstep(0.42, 0.62, gc_noise(wp, clump_scale_hex * hex_size * 0.8, 7.0));
		plant_pm = mix(a.rgb * a.a, b.rgb * b.a, mix_s);
		raw_plant_a = mix(a.a, b.a, mix_s);
		abundance = mix(ab_p, ab_s, mix_s);
#endif
		float plant_a = raw_plant_a;
		// Coverage is sharpened so plant clumps read as solid foliage, gaps as open ground.
		// [cover-ground-fit 2026-11-18] 0.08–0.62 → 0.06–0.74。原区间把图集里
		// 半透明的叶簇直接切成二值斑点（0.62 以上全实、0.08 以下全空），中间没有
		// 过渡，读作"贴纸碎片"。放宽后保留叶簇之间的渐变，群落才连得起来。
		// [cover-cell-field 2026-11-22] In field mode, abundance smoothly approaches 0 across
		// bare-ground boundaries; gently lifting the lower alpha threshold lets wispy leaf
		// tips recede first so the meadow feathers organically into the terrain.
		// Keep bitmap alpha as a narrow silhouette transition. Abundance and clump
		// decide whether a tuft is present, not whether its interior is translucent.
		plant_a = smoothstep(plant_alpha_low, max(plant_alpha_high, plant_alpha_low + 0.001), plant_a);
		float abundance_gate = smoothstep(0.0, 0.62, abundance);
		float clump_gate = smoothstep(plant_clump_low,
			max(plant_clump_high, plant_clump_low + 0.001), clump);
		plant_a *= abundance_gate * clump_gate * edge;
		// The source bitmap describes a plant tuft, not the desired area coverage.
		// Apply a separate world-space mask so a high abundance cell still contains
		// open ground and the map underneath remains legible.
		float noise_strength = clamp(cover_noise_strength, 0.0, 1.0);
		float cover_noise = gc_noise(wp, max(0.5, cover_noise_scale_hex) * hex_size, 17.0) * 0.68
			+ gc_noise(wp, max(0.5, cover_noise_scale_hex) * hex_size * 0.43, 18.0) * 0.32;
		float noise_threshold = cover_noise_threshold * noise_strength;
		float noise_feather = max(cover_noise_feather * noise_strength, 0.001);
		float noise_gate = smoothstep(max(0.0, noise_threshold - noise_feather),
			min(1.0, noise_threshold + noise_feather), cover_noise);
		// Noise strength directly controls the patch mask. Do not remap it through
		// another smoothstep, which made ordinary values nearly ineffective.
		float sparse_gate = pow(noise_gate, max(cover_noise_power, 0.1));
		plant_a *= sparse_gate;
		// Height blending is based on local relief rather than absolute elevation, so
		// fertile lowlands remain eligible while ridges and fine terrain breaks show through.
		plant_a *= mix(1.0, 1.0 - terrain_relief, clamp(cover_height_blend, 0.0, 1.0));
		// Legacy single-cell path: fade near the terrain edge distance (sampled at the same
		// warped lookup coordinate so the fade aligns with the warped cell boundary).
		if (!use_field) {
			vec2 edge_uv = gc_lut_uv(cell);
			float community_edge = texture(cover_edge_lut, edge_uv).r;
			vec2 edge_map_uv = visual_static_wrap_uv(gc_map_uv(lookup));
			float terrain_edge = visual_sample_edge_distance(edge_map_uv).r;
			float edge_fade = smoothstep(0.04, 0.34, terrain_edge);
			float edge_strength = clamp(community_edge * edge_blend_strength, 0.0, 1.0);
			plant_a *= mix(1.0, edge_fade, edge_strength);
		}
		plant_a *= mix(0.25, 1.0, health)
			* smoothstep(vitality_dead_threshold * 0.3, vitality_dead_threshold, climate.a);
		// Snow buries low communities; only tall tips poke through.
		plant_a *= 1.0 - smoothstep(0.1, 0.8, snow) * 0.85;
		// Winter-withered meadows die back to sparse stubble.
		plant_a *= 1.0 - withered * climate_response * 0.35;
		plant_a = ab_p > 0.0 ? plant_a : 0.0;
		vec3 plant = plant_pm / max(raw_plant_a, 0.0001);
		float plant_l = dot(plant, vec3(0.299, 0.587, 0.114));
		plant = max(mix(vec3(plant_l), plant, cover_saturation), vec3(0.0)) * cover_gain * cover_grade;
		// Phenology hues keep the bitmap's luma so leaf detail survives the colour change.
		float graded_l = dot(plant, vec3(0.299, 0.587, 0.114));
		plant = mix(plant, plant * vec3(0.92, 1.07, 0.90), fresh * climate_response * 0.5);
		plant = mix(plant, vec3(0.86, 0.64, 0.18) * graded_l / 0.62, golden * climate_response * 0.60);
		plant = mix(plant, vec3(0.60, 0.47, 0.30) * graded_l / 0.49, withered * climate_response * 0.65);
		float cool_l = dot(plant, vec3(0.299, 0.587, 0.114));
		plant = mix(plant, vec3(cool_l) * vec3(0.96, 1.0, 1.06), cool * climate_response * 0.30);
		plant = mix(plant, vec3(0.56, 0.47, 0.29) * (0.7 + 0.6 * dot(plant, vec3(0.333))), dry * climate_response * 0.45);
		plant *= 1.0 + shared_activity * shared_crest * 0.11;
		plant = mix(plant, vec3(0.84, 0.88, 0.92), snow * 0.45);
		// [cover-ground-fit 2026-11-18] 地表色继承。群落原本只有一套固定的
		// cover_saturation/gain/grade 全局调色，与它脚下是什么地无关 —— 这是
		// "两张图叠在一起"的直接来源。这里按已绑定的 height 推一个 hypsometric
		// 地表色（低地沃土偏暖黄、高地偏灰褐），只取**相对色偏**（除以自身明度）
		// 调制色温，不动明度，所以不会把深色群落洗灰。零新增采样。
		if (has_height_tex && cover_ground_tint > 0.001) {
			vec4 gsample = visual_sample_height(gc_map_uv(wp));
			float gh = (gsample.r * 256.0 + gsample.g) / 257.0;
			float upland = smoothstep(sea_level + 0.02, 0.86, gh);
			vec3 ground_col = mix(vec3(0.66, 0.64, 0.40), vec3(0.76, 0.70, 0.58), upland);
			vec3 ground_shift = ground_col / max(dot(ground_col, vec3(0.299, 0.587, 0.114)), 0.02);
			plant *= mix(vec3(1.0), ground_shift, cover_ground_tint);
		}

		// Grazing trace underneath (trampled paths, rooting mud, caravan prints).
		vec4 t = vec4(0.0);
		if (trace_kind > 0.5) {
			t = textureGrad(cover_albedo, vec3(uv * 1.27 + vec2(0.53, 0.11), trace_layer_base + trace_kind - 1.0),
				dx * 1.27, dy * 1.27);
		}
		float trace_present = step(0.001, trace_k);
		float trace_a = smoothstep(trace_alpha_low,
			max(trace_alpha_high, trace_alpha_low + 0.001), t.a)
			* trace_present * trace_opacity * (1.0 - snow * 0.7)
			* smoothstep(trace_clump_low, max(trace_clump_high, trace_clump_low + 0.001), clump);
		// Traces share this ground-cover pass but do not contribute to plant_a.
		// Apply the same spatial sparsity here, otherwise pasture/mud textures can
		// still carpet a whole continent after plant communities are thinned.
		float trace_noise = gc_noise(wp, max(0.5, trace_noise_scale_hex) * hex_size, 21.0) * 0.68
			+ gc_noise(wp, max(0.5, trace_noise_scale_hex) * hex_size * 0.43, 22.0) * 0.32;
		float trace_noise_cut = trace_noise_threshold * trace_noise_strength;
		float trace_noise_width = max(trace_noise_feather * trace_noise_strength, 0.001);
		float trace_noise_gate = smoothstep(max(0.0, trace_noise_cut - trace_noise_width),
			min(1.0, trace_noise_cut + trace_noise_width), trace_noise);
		float trace_sparse_gate = pow(trace_noise_gate, max(trace_noise_power, 0.1));
		trace_a *= trace_sparse_gate;
		trace_a *= mix(1.0, 1.0 - terrain_relief,
			clamp(trace_height_blend, 0.0, 1.0));
		// Plant and trace layers share map-light inputs but use different normals.
		// Skip the per-layer lighting path when that layer is transparent.
		bool plant_active = plant_a > 0.001;
		bool trace_active = trace_a > 0.001;
		if (!plant_active && !trace_active) {
			discard;
		}

		// Lighting: same astronomical daylight as terrain; per-pixel sun direction.
		vec2 map_uv = visual_static_wrap_uv(gc_map_uv(wp));
		// 调试覆盖的是太阳直射点经纬度，仍须逐像素求昼夜；只有关闭昼夜时，
		// 共享 evaluator 才把 tod_sun_dir 当作调试平行光，不能在这里绕开它。
		EarthDaylight ed = eval_earth_daylight(map_uv, clamp(map_uv.y, 0.0, 1.0) * 2.0 - 1.0, day_night_enabled);
		vec3 sun = ed.sun_dir;
		vec3 amb_c = ed.amb_col;
		vec3 sun_c = ed.sun_col;
		float day = ed.local_day;
		float moon = ed.moon_strength;
		vec2 terrain_xy = terrain_normal_tex_bound ? (visual_sample_terrain_normal(map_uv).rg * 2.0 - 1.0) * terrain_normal_influence : vec2(0.0);
		vec3 ground_n = normalize(vec3(terrain_xy, 1.0));
		vec3 n = ground_n;
		float ao = 1.0;
		float self_shadow = 0.0;
		// Canopy height 0..1 (normal strip B); coverage is a cheap proxy without the normal map.
		float hgt = raw_plant_a * 0.6;
#if !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
		if (plant_active && visual_quality >= 1) {
			vec4 nm = vec4(0.5, 0.5, 0.5, 1.0);
			if (use_field) {
				float w_sum = field_ws.x + field_ws.y + field_ws.z;
				if (w_sum > 0.0001) {
					vec3 nw = field_ws / w_sum;
					nm = vec4(0.0);
					if (nw.x > 0.0001) { nm += textureGrad(cover_normal, vec3(uv + sway, field_ls.x), dx, dy) * nw.x; }
					if (nw.y > 0.0001) { nm += textureGrad(cover_normal, vec3(uv + sway, field_ls.y), dx, dy) * nw.y; }
					if (nw.z > 0.0001) { nm += textureGrad(cover_normal, vec3(uv + sway, field_ls.z), dx, dy) * nw.z; }
				}
			} else {
				nm = textureGrad(cover_normal, vec3(uv + sway, layer_p), dx, dy);
			}
			vec2 nxy = (nm.rg * 2.0 - 1.0) * normal_strength;
			n = normalize(vec3(terrain_xy + vec2(nxy.x, -nxy.y), 1.0));
			ao = mix(1.0, nm.a, 0.8);
			hgt = nm.b;
			// Rough cast shadow, zero extra fetches (the tree blob-shadow idea): the relief
			// normal is the slope of the blurred tuft height, so in a gap a normal facing
			// away from the sun means a tuft stands sunward of it. Longer at low sun.
			float away = -dot(vec2(nxy.x, -nxy.y), normalize(sun.xy + vec2(0.0001)));
			float cast = smoothstep(0.04, 0.30, away * mix(1.0, 1.8, 1.0 - clamp(sun.z, 0.0, 1.0)));
			self_shadow = cast * (1.0 - raw_plant_a) * shadow_strength * day * abundance * edge;
		}
#endif
		TerrainHorizonSample horizon;
		vec3 wl_bounce = vec3(0.0);
		vec3 macro_light = vec3(0.0);
		bool macro_lit = false;
		if (world_lighting_active()) {
			vec4 wl = sample_world_lighting(map_uv);
			macro_light = world_lighting_macro_irradiance(wl);
			macro_lit = true;
			horizon.direct_visibility = wl.a;
			horizon.sky_visibility = 1.0;
			horizon.bent_normal = vec3(0.0, 0.0, 1.0);
			horizon.nearest_packed = vec4(0.0);
			horizon.has_data = false;
		} else {
			horizon = terrain_horizon_evaluate(map_uv, sun);
		}
		// Fake GI: deep foliage sees less sky (height AO), terrain sky visibility and bent
		// normal from the shared horizon bake, exactly like the vegetation impostors.
		// Mean-preserving: tops brighten as much as the deep foliage darkens.
		float depth_ao = mix(0.78, 1.08, pow(clamp(hgt, 0.0, 1.0), 0.6));
		vec3 amb_n = n;
		float sky_vis = 1.0;
		if (horizon.has_data) {
			vec3 mixed_n = mix(n, horizon.bent_normal, gi_bent_strength);
			amb_n = dot(mixed_n, mixed_n) > 1e-6 ? normalize(mixed_n) : n;
			sky_vis = terrain_horizon_apply_normal(horizon.sky_visibility, n, horizon.bent_normal);
			// [ground-cover-contrast 2026-10-18] 全强度吃地形 AO：谷底草甸原先只拿到六成
			// 天空遮蔽，与脚下地形比永远"浮"一层。
			sky_vis = mix(1.0, sky_vis, gi_lut_bound ? gi_ao_strength : 0.6);
		}
		vec2 cloud_vis = cloud_shadow_land_visibility(map_uv, day);
		float direct = day * horizon.direct_visibility * cloud_vis.x;
		// Shadowed valleys of the terrain dim the meadow like the rest of the ground.
		float horizon_cast = clamp((1.0 - horizon.direct_visibility) * day, 0.0, 1.0);
		float horizon_cast_factor = macro_lit
			? 1.0
			: mix(1.0, mix(1.0, terrain_horizon_cast_floor, 0.7), horizon_cast);
		vec3 light = vec3(0.0);
		if (plant_active) {
			vec3 sky = earth_sky_sh(amb_c, sun_c, sun, day, amb_n);
			sky = mix(sky, vec3(dot(sky, vec3(0.333))), light_neutralize * day) * ao * depth_ao * sky_vis;
			// Leaf tips glow a little when backlit/side-lit (thin-leaf transmission).
			float transmit = day * pow(clamp(hgt, 0.0, 1.0), 2.0) * (1.0 - sun.z * 0.6) * 0.22;
			// [ground-cover-contrast 2026-10-18] 天光与直射分开增益：天光 0.62、直射 1.00。
			vec3 plant_base = macro_lit
				? (macro_light * cloud_vis.y)
				: (sky * cloud_vis.y * cover_sky_gain + wl_bounce
					+ sun_c * direct * max(dot(n, sun), 0.0) * cover_sun_gain
					+ EARTH_MOONLIGHT * moon * max(n.z, 0.0) * 0.30);
			vec3 plant_light = (plant_base
				+ sun_c * transmit * horizon.direct_visibility * cloud_vis.x)
				* tod_exposure * light_gain;
			light = plant_light * horizon_cast_factor;
		}

		// Trampled soil, mud, and pasture are ground decals. Shade them with the
		// terrain normal and shared world-light field, without canopy normals, leaf
		// AO, transmission, or plant self-shadow lighting.
		vec3 ground_light = vec3(0.0);
		if (trace_active) {
			vec3 ground_amb_n = ground_n;
			float ground_sky_vis = 1.0;
			if (horizon.has_data) {
				vec3 mixed_ground_n = mix(ground_n, horizon.bent_normal, gi_bent_strength);
				ground_amb_n = dot(mixed_ground_n, mixed_ground_n) > 1e-6
					? normalize(mixed_ground_n) : ground_n;
				ground_sky_vis = terrain_horizon_apply_normal(
					horizon.sky_visibility, ground_n, horizon.bent_normal);
				ground_sky_vis = mix(1.0, ground_sky_vis, gi_lut_bound ? gi_ao_strength : 0.6);
			}
			vec3 ground_sky = earth_sky_sh(amb_c, sun_c, sun, day, ground_amb_n);
			ground_sky = mix(ground_sky, vec3(dot(ground_sky, vec3(0.333))),
				light_neutralize * day) * ground_sky_vis;
			ground_light = (macro_lit ? (macro_light * cloud_vis.y) : (ground_sky * cloud_vis.y * cover_sky_gain
				+ wl_bounce
				+ sun_c * direct * max(dot(ground_n, sun), 0.0) * cover_sun_gain
				+ EARTH_MOONLIGHT * moon * max(ground_n.z, 0.0) * 0.30))
				* tod_exposure * light_gain;
			ground_light *= horizon_cast_factor;
		}

		// Composite inside the layer: plant over canopy shadow over trace.
		vec3 trace_rgb = t.rgb / max(t.a, 0.0001) * ground_light * trace_light_gain;
		out_pm = trace_rgb * trace_a;
		out_a = trace_a;
		vec3 shadow_rgb = vec3(0.10, 0.11, 0.08) * light;
		out_pm = shadow_rgb * self_shadow + out_pm * (1.0 - self_shadow);
		out_a = self_shadow + out_a * (1.0 - self_shadow);
		out_pm = plant * light * plant_a + out_pm * (1.0 - plant_a);
		out_a = plant_a + out_a * (1.0 - plant_a);

		// Never on water or the river body.
		if (has_height_tex) {
			out_a *= terrain_land * terrain_river;
			out_pm *= terrain_land * terrain_river;
		}
		float far = mix(far_opacity, 1.0, smoothstep(8.0, 24.0, hex_px));
		float k = cover_opacity * far * mix(1.0, lens_dim, clamp(lens_amount, 0.0, 1.0));
		out_a *= k;
		out_pm *= k;
	}
	if (fog_enabled && fog_early_out_enabled && fog_k <= fog_early_out_k) {
		// The opaque FogOfWarLayer owns fully unexplored pixels. Do not leak a
		// ground-cover fragment through the terrain early-out color.
		out_a = 0.0;
	} else if (fog_enabled && fog_gray_enabled && out_a > 0.0001) {
		// Same pure function and strength as terrain, vegetation and resource props.
		out_pm = pk_fog_memory_wash(out_pm / out_a, fog_k, fog_gray_strength) * out_a;
	}
	COLOR = vec4(out_pm / max(out_a, 0.0001), out_a);
}
