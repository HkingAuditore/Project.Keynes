// vegetation_impostor.gdshaderinc
// Body pass of every vegetation / decoration layer (ShrubLayer and the
// family batches built by VegetationFamilyLayer).
//
// The instance mesh is a single quad. Everything that only depends on the
// instance (cell climate, phenology palette, canopy sun/horizon and
// sky visibility) is evaluated in the vertex stage and passed flat; the
// fragment stage draws the top-down form from vegetation_forms and lights it.
// 高档贴地植被按片元世界位置采样法线、昼夜与 horizon/GI；树冠保留簇中心采样。
//
// custom.a packs sub_form + (count - 0.5) / 32 (see ShrubLayer.pack_form).
// Family batches add style_id * 4 and read per-style shading from the style
// LUT, so one material draws every profile of the family correctly.

#include "res://shaders/include/fog_memory.gdshaderinc"

// WebGL canvas programs reserve units 9 and 10 for 2D specular and normal maps.
// Keep both crown arrays ahead of the variable terrain, style and lighting samplers.
#include "res://shaders/include/vegetation_forms.gdshaderinc"

uniform sampler2D dyn_lut : filter_nearest, repeat_disable;
uniform sampler2D eco_lut : filter_nearest, repeat_disable;
// [veg-fog-knowledge 2026-11-18] A 通道 = 知识度 k（0 未探索 / 0.5 已探索未可见 /
// 1 可见），与主地形、资源、建筑、迷雾读的是同一张表。植被过去完全不看这张表，
// 于是"已探索未可见"区里的树冠保持全彩全黑，看起来像浮在云海上（雾只能靠半透明
// alpha 去盖，云缝处只有 9% 遮盖力，盖不住）。这里在 vertex 取一次 k，fragment
// 按 k 压暗 + 去饱和 + 降不透明度，让植被和别的世界层一样"沉进雾里"。
uniform sampler2D enum_lut : filter_nearest, repeat_disable;

// 移动高档也执行法线着色；只恢复植被这条路径，不改变 horizon 或其他移动特效开关。
#if !defined(PK_SKIP_VEGETATION_SHADING) || defined(PK_QUALITY_HIGH) || defined(PK_VEG_NEAR_MIN)
#define VEG_TERRAIN_SHADING
#endif

uniform vec2 lut_dims = vec2(1.0, 1.0);
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
#define VT_USE_MAP_INDEX
#define VT_USE_HEIGHT
#define VT_USE_TERRAIN_NORMAL
#if (!defined(PK_WEB_VEGETATION) || defined(PK_WEB_PC_HIGH)) && !defined(PK_SKIP_HORIZON_SHADOWS)
#define VT_USE_HORIZON
#define VT_HORIZON_ONLY
#endif
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"

uniform float world_time = 0.0;
uniform float season_phase = 1.0;
uniform float day_phase = 0.25;
uniform int detail_form = 3;
uniform float wind_strength = 1.0;
uniform float dry_yellow_strength = 0.82;
uniform float wet_green_strength = 0.48;
uniform float lush_green_strength = 0.72;
uniform float heat_red_strength = 0.55;
uniform float autumn_red_strength = 0.42;
uniform float temperature_color_strength = 0.78;
uniform float moisture_color_strength = 0.82;
uniform float snow_white_strength = 0.90;
uniform float stress_hide_strength = 0.78;
uniform float snow_hide_strength = 0.62;
uniform float disappear_alpha_threshold = 0.08;
uniform float lod_alpha = 1.0;
uniform bool lod_debug_view = false;
uniform float vitality_dead_threshold = 0.12;
uniform float vitality_healthy_threshold = 0.72;
uniform float vitality_alpha_power = 1.10;
uniform float vitality_size_min = 0.34;
uniform float vitality_size_max = 1.08;
uniform float vitality_low_color_strength = 0.72;
uniform float vitality_high_color_strength = 0.42;
uniform float vitality_color_contrast = 0.90;
uniform float aquatic_response = 0.0;
// 0 = decoration archetypes (rock, snow, snag) keep their own colour; 1 = plants.
uniform float veg_response = 1.0;
uniform float phenology_response = 1.0;
uniform float phenology_color_dominance = 0.64;
uniform float albedo_light_floor = 0.38;
uniform float color_saturation_gain = 1.0;
uniform float color_value_gain = 1.0;
uniform float snow_body_color_retention = 0.0;
uniform float snow_alpha_loss_strength = 0.32;
uniform float snow_size_floor = 0.0;
uniform vec2 wind_dir = vec2(1.0, 0.18);
uniform float weather_wind_boost = 0.0;
uniform float bloom_strength = 0.0;
uniform float snow_burial = 0.55;
uniform float axial_tilt_rad = 0.41;
uniform bool day_night_enabled = true;
uniform bool tod_debug_sun_position_enabled = false;
uniform vec2 tod_debug_sun_uv = vec2(0.25, 0.5);
uniform float tod_debug_sun_height_scale = 1.0;
uniform vec3 tod_sun_dir = vec3(0.4, -0.7, 0.6);
uniform float tod_exposure = 1.0;

uniform bool terrain_normal_tex_bound = false;
uniform vec2 hm_resolution = vec2(2048.0, 1536.0);
uniform int veg_shade_quality = 2;
uniform bool terrain_horizon_tex_bound = false;
uniform float terrain_horizon_max_angle = 1.309;
uniform float terrain_horizon_softness = 0.30;
uniform float terrain_horizon_strength = 1.20;
uniform float terrain_horizon_cast_floor = 0.82;
uniform int terrain_horizon_debug_view = 0;
// Sky visibility GI shared with the terrain: plants must use the same horizon
// and LUT or valley shrubs float brighter than the ground they stand on.
uniform bool gi_lut_bound = false;
uniform vec3 gi_horizon_lut[16];
uniform float gi_ao_strength : hint_range(0.0, 1.0) = 0.95;
uniform float gi_ao_floor : hint_range(0.0, 1.0) = 0.38;
uniform float gi_bent_strength : hint_range(0.0, 1.0) = 0.45;
uniform float gi_normal_floor : hint_range(0.0, 1.0) = 0.80;
uniform float shading_enabled = 1.0;
uniform float terrain_normal_influence = 1.0;
uniform float hillshade_coarse_strength = 2.10;
uniform float sun_shade_strength = 0.55;
uniform float ambient_floor = 0.22;
uniform float contact_ao_strength = 0.48;
uniform float ground_ao_strength = 0.10;
uniform float ground_ao_radius = 1.05;
uniform float floor_shadow_strength = 0.72;
uniform float floor_shadow_length = 1.0;
uniform float floor_shadow_radius = 1.0;
uniform float terrain_valley_ao_strength = 0.40;
uniform float terrain_valley_ao_gain = 6.0;

#ifdef DETAIL_FAMILY_BATCH
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY && !defined(PK_WEB_VEGETATION)
// Four fixed vec4 values per style leave a texture unit for the crown normals.
uniform vec4 detail_style_rows[128];
vec4 detail_style_param(float style_id, float slot) {
	return detail_style_rows[4 * int(style_id) + max(int(slot) - 2, 0)];
}
#else
uniform sampler2D detail_style_lut : filter_nearest, repeat_disable;
uniform vec2 detail_style_lut_size = vec2(16.0, 32.0);
vec4 detail_style_param(float style_id, float slot) {
	vec2 uv = vec2((slot + 0.5) / detail_style_lut_size.x,
		(style_id + 0.5) / detail_style_lut_size.y);
	return texture(detail_style_lut, uv);
}
#endif
#endif

#include "res://shaders/include/earth_daylight.gdshaderinc"
#include "res://shaders/include/cloud_shadow.gdshaderinc"
#if !defined(PK_WEB_RESOURCE_MIN) && (!defined(PK_WEB_VEGETATION) || defined(PK_WEB_PC_HIGH))
#define PK_WORLD_LIGHTING_FIELD
#endif
#include "res://shaders/include/world_lighting_field.gdshaderinc"
#include "res://shaders/include/vegetation_climate.gdshaderinc"
#include "res://shaders/include/surface_wind.gdshaderinc"

vec2 shrub_macro_normal(vec2 uv) {
	vec2 macro_xy = (visual_sample_terrain_normal(uv).rg * 2.0 - 1.0)
			* hillshade_coarse_strength * terrain_normal_influence;
	float macro_z = sqrt(max(1e-4, 1.0 - clamp(dot(macro_xy, macro_xy), 0.0, 0.998)));
	return macro_xy / max(macro_z, 0.2);
}

const float VEG_QUAD_HALF = 0.62;

varying flat vec3 v_crown_params;
varying float v_cloud_visibility;
varying flat vec3 v_a;  // seed, count, leaf
varying flat vec4 v_b;  // vigor, bloom, form, albedo floor
varying flat vec2 v_c;  // leaf-tip bend (local element radii)
varying flat vec4 v_d;  // autumn red colour, red support
varying flat vec4 v_e;  // climate foliage colour, veg_response
varying flat vec4 v_f;  // snow amount, snow cap retention, body alpha, floor alpha
varying flat vec4 v_g;  // instance x axis, terrain normal xy
varying flat vec4 v_h;  // sun direction, valley ao
varying flat vec4 v_i;  // local day, sun high, moon, horizon visibility
varying flat vec4 v_j;  // bent normal, sky visibility
// Ground lighting and the vertex cloud-shadow sample both use this coordinate.
varying vec2 v_ground_uv; // 不在顶点 wrap，避免跨地图接缝时插值穿过整张图。
// [veg-fog-knowledge 2026-11-18] 知识度刻意**不用 flat**：格与格之间靠顶点插值过渡，
// 免得同一丛植被在格界上出现一条硬边（树冠的 quad 常常跨 2~3 格）。
varying flat vec4 v_ground_light; // RGB = anchor bounce, A = exploration knowledge

float shrub_decode_height(vec2 uv) {
	vec2 rg = visual_sample_height(uv).rg;
	return (rg.r * 256.0 + rg.g) / 257.0;
}

vec2 shrub_wrap_map_uv(vec2 uv) {
	if (wrap_period_x <= 0.0001) {
		return clamp(uv, vec2(0.0), vec2(1.0));
	}
	float world_x = world_origin.x + uv.x * world_size.x;
	float wrapped_x = wrap_origin_x + mod(world_x - wrap_origin_x, wrap_period_x);
	float ux = (wrapped_x - world_origin.x) / max(world_size.x, 1e-5);
	return vec2(ux, clamp(uv.y, 0.0, 1.0));
}

float shrub_horizon_unpack_byte(vec4 packed, int channel_index) {
	if (channel_index == 0) return floor(packed.r * 255.0 + 0.5);
	if (channel_index == 1) return floor(packed.g * 255.0 + 0.5);
	if (channel_index == 2) return floor(packed.b * 255.0 + 0.5);
	return floor(packed.a * 255.0 + 0.5);
}

float shrub_horizon_unpack_nibble(vec4 packed, int dir_index) {
	int ch = dir_index / 2;
	float byte_v = shrub_horizon_unpack_byte(packed, ch);
	float hi = floor(byte_v / 16.0);
	float lo = byte_v - hi * 16.0;
	return ((dir_index % 2) == 0) ? hi : lo;
}

float shrub_horizon_angle_by_index(vec4 packed, int dir_index) {
	int idx = dir_index;
	if (idx < 0) idx += 8;
	if (idx >= 8) idx -= 8;
	return (shrub_horizon_unpack_nibble(packed, idx) / 15.0) * terrain_horizon_max_angle;
}

float shrub_horizon_angle_from_packed(vec4 packed, float sector) {
	int i0 = int(floor(sector));
	float t = fract(sector);
	return mix(shrub_horizon_angle_by_index(packed, i0), shrub_horizon_angle_by_index(packed, i0 + 1), t);
}

float shrub_sample_horizon_angle(vec2 uv, vec2 sun_xy) {
#ifdef PK_WEB_VEGETATION
	return 0.0;
#elif defined(PK_WEB_RESOURCE_MIN)
	// 手机/web 精简档明确不采样地平线（与 visual_tile_sampling 的 web-min 语义一致）。
	return 0.0;
#else
	float angle = atan(sun_xy.y, sun_xy.x);
	if (angle < 0.0) angle += 6.2831853;
	float sector = angle / 0.78539816;
	vec2 dims = visual_static_texture_size();
	vec2 p = shrub_wrap_map_uv(uv) * dims - vec2(0.5);
	vec2 b = floor(p);
	vec2 f = fract(p);
	vec2 inv_dims = 1.0 / max(dims, vec2(1.0));
	vec2 uv00 = shrub_wrap_map_uv((b + vec2(0.5, 0.5)) * inv_dims);
	vec2 uv10 = shrub_wrap_map_uv((b + vec2(1.5, 0.5)) * inv_dims);
	vec2 uv01 = shrub_wrap_map_uv((b + vec2(0.5, 1.5)) * inv_dims);
	vec2 uv11 = shrub_wrap_map_uv((b + vec2(1.5, 1.5)) * inv_dims);
	float h00 = shrub_horizon_angle_from_packed(visual_sample_horizon(uv00), sector);
	float h10 = shrub_horizon_angle_from_packed(visual_sample_horizon(uv10), sector);
	float h01 = shrub_horizon_angle_from_packed(visual_sample_horizon(uv01), sector);
	float h11 = shrub_horizon_angle_from_packed(visual_sample_horizon(uv11), sector);
	return mix(mix(h00, h10, f.x), mix(h01, h11, f.x), f.y);
#endif
}

float shrub_horizon_direct_visibility(vec2 uv, vec3 light_dir) {
#ifdef PK_SKIP_HORIZON_SHADOWS
	return 1.0;
#else
	if (!terrain_horizon_tex_bound || veg_shade_quality < 1 || terrain_horizon_strength <= 0.0) {
		return 1.0;
	}
	vec2 sun_xy = light_dir.xy;
	float sun_h_len = length(sun_xy);
	if (sun_h_len <= 1e-4) return 1.0;
	sun_xy /= sun_h_len;
	float horizon_angle = shrub_sample_horizon_angle(uv, sun_xy);
	float sun_elev = atan(max(light_dir.z, 0.0) / max(sun_h_len, 1e-4));
	float shadow = smoothstep(sun_elev - terrain_horizon_softness,
		sun_elev + terrain_horizon_softness, horizon_angle);
	float horizon_day_w = smoothstep(-0.14, 0.18, light_dir.z);
	return clamp(1.0 - shadow * terrain_horizon_strength * horizon_day_w, 0.0, 1.0);
#endif
}

const float SHRUB_GI_INV_SQRT2 = 0.70710678;
const vec2 SHRUB_GI_DIRECTIONS[8] = vec2[8](
	vec2(1.0, 0.0), vec2(SHRUB_GI_INV_SQRT2, SHRUB_GI_INV_SQRT2),
	vec2(0.0, 1.0), vec2(-SHRUB_GI_INV_SQRT2, SHRUB_GI_INV_SQRT2),
	vec2(-1.0, 0.0), vec2(-SHRUB_GI_INV_SQRT2, -SHRUB_GI_INV_SQRT2),
	vec2(0.0, -1.0), vec2(SHRUB_GI_INV_SQRT2, -SHRUB_GI_INV_SQRT2)
);

struct ShrubSkySample {
	float visibility;
	vec3 bent_normal;
};

// Same formula as terrain_horizon.gdshaderinc (V_sky = 1/8 sum cos^2 h_d),
// Caller chooses the canopy anchor or the high-quality ground pixel UV.
ShrubSkySample shrub_sample_sky(vec2 uv) {
	ShrubSkySample s;
	s.visibility = 1.0;
	s.bent_normal = vec3(0.0, 0.0, 1.0);
#if defined(PK_SKIP_HORIZON_SHADOWS) || defined(PK_WEB_RESOURCE_MIN)
	// 精简档不采样地平线：既省一次 texture()，也避免依赖 horizon 纹理是否绑定。
	return s;
#else
	if (!terrain_horizon_tex_bound || !gi_lut_bound || veg_shade_quality < 1) return s;
	vec4 packed = visual_sample_horizon(shrub_wrap_map_uv(uv));
	vec4 bytes = floor(packed * 255.0 + 0.5);
	vec4 hi = floor(bytes * 0.0625);
	vec4 lo = bytes - hi * 16.0;
	int nibbles[8];
	nibbles[0] = int(hi.r); nibbles[1] = int(lo.r);
	nibbles[2] = int(hi.g); nibbles[3] = int(lo.g);
	nibbles[4] = int(hi.b); nibbles[5] = int(lo.b);
	nibbles[6] = int(hi.a); nibbles[7] = int(lo.a);
	float sum = 0.0;
	vec3 bent = vec3(0.0);
	for (int d = 0; d < 8; d++) {
		vec3 entry = gi_horizon_lut[nibbles[d]];
		sum += entry.x;
		bent += entry.x * vec3(SHRUB_GI_DIRECTIONS[d] * entry.y, entry.z);
	}
	float v_scaled = mix(1.0, clamp(sum * 0.125, 0.0, 1.0), gi_ao_strength);
	s.visibility = clamp(mix(gi_ao_floor, 1.0, v_scaled), 0.0, 1.0);
	float bent_len = length(bent);
	s.bent_normal = (bent_len > 1e-4)
		? normalize(mix(vec3(0.0, 0.0, 1.0), bent / bent_len, gi_bent_strength))
		: vec3(0.0, 0.0, 1.0);
	return s;
#endif
}

int decode_cell_index(vec2 uv) {
	vec2 gb = visual_sample_map_index(uv).gb;
	int lo = int(gb.r * 255.0 + 0.5);
	int hi = int(gb.g * 255.0 + 0.5);
	int cid = lo + hi * 256;
	return (cid >= 65535) ? -1 : cid;
}

vec2 cell_lut_uv(int cid) {
	int lw = int(lut_dims.x + 0.5);
	if (lw < 1) {
		lw = 1;
	}
	int cx = cid % lw;
	int cy = cid / lw;
	return (vec2(float(cx), float(cy)) + 0.5) / max(lut_dims, vec2(1.0));
}

vec4 sample_dyn_state(vec2 uv) {
	int cid = decode_cell_index(uv);
	return (cid >= 0) ? texture(dyn_lut, cell_lut_uv(cid)) : vec4(0.0);
}

vec4 sample_eco_state(vec2 uv) {
#ifdef PK_QUALITY_LOW
	return vec4(0.0);
#else
	int cid = decode_cell_index(uv);
	return (cid >= 0) ? texture(eco_lut, cell_lut_uv(cid)) : vec4(0.0);
#endif
}

bool veg_form_has_skeleton(int form) {
	return form == VF_BROADLEAF || form == VF_SHRUB || form == VF_SNAG || form == VF_MANGROVE
		|| form == VF_CONIFER || form == VF_PALM || form == VF_CACTUS;
}

bool veg_form_is_canopy(int form) {
	return form == VF_BROADLEAF || form == VF_CONIFER || form == VF_PALM || form == VF_SNAG;
}

bool veg_form_follows_ground(int form) {
#ifdef PK_VEG_GROVE
	return false;
#else
	return form == VF_GRASS || form == VF_LICHEN || form == VF_PEAT_TUFT
		|| form == VF_FLOWER || form == VF_SHRUB;
#endif
}

vec2 vegetation_tip_bend(int form, vec2 anchor, float response, float seed, float presence) {
	if (form == VF_ROCK || form == VF_SCREE || form == VF_SNAG || form == VF_FALLEN_LOG
			|| form == VF_SNOW_MOUND || form == VF_CORAL || form == VF_CACTUS || form == VF_LICHEN) {
		return vec2(0.0);
	}
	float live = smoothstep(0.10, 0.75, presence);
	// 按植物形态区分物理刚度、固有摆频、摆幅与横向扰动，避免所有树种与灌木同频齐摆。
	float inertia = 0.78;
	float base_amp = 0.28;
	float freq_scale = 1.08;
	float cross_ratio = 0.34;
	if (form == VF_CONIFER) {
		inertia = 0.92;
		base_amp = 0.16;
		freq_scale = 0.78;
		cross_ratio = 0.20;
	} else if (form == VF_MANGROVE) {
		inertia = 0.86;
		base_amp = 0.20;
		freq_scale = 0.90;
		cross_ratio = 0.25;
	} else if (form == VF_PALM) {
		inertia = 0.48;
		base_amp = 0.38;
		freq_scale = 1.32;
		cross_ratio = 0.40;
	} else if (form == VF_SHRUB) {
		inertia = 0.44;
		base_amp = 0.26;
		freq_scale = 1.65;
		cross_ratio = 0.45;
	} else if (form == VF_REED) {
		inertia = 0.24;
		base_amp = 0.38;
		freq_scale = 1.95;
		cross_ratio = 0.38;
	} else if (form != VF_BROADLEAF) {
		inertia = 0.14;
		base_amp = 0.32;
		freq_scale = 2.25;
		cross_ratio = 0.45;
	}
	// 每株/每簇独立的固有相位、摆频、柔韧度与偏角，在共享宏观阵风包络下异步摇曳。
	float r_phase = fract(seed * 11.73 + 0.19) * VF_TAU;
	float r_freq = mix(0.76, 1.32, fract(seed * 23.41 + 0.37));
	float r_amp = mix(0.70, 1.35, fract(seed * 41.89 + 0.53));
	float r_ang = (fract(seed * 67.13 + 0.71) - 0.5) * 0.42;
	float ca = cos(r_ang);
	float sa = sin(r_ang);
	mat2 jitter_rot = mat2(vec2(ca, sa), vec2(-sa, ca));

	if (pk_surface_wind_active()) {
		// 每簇共用一次顶点风场：严禁用大世界坐标点乘动态 wdir（避免风向微转引发相位抽搐）。
		vec4 wind = pk_surface_wind(anchor);
		float speed = length(wind.xy);
		vec2 wdir = speed > 0.0001 ? (wind.xy / speed) : normalize(wind_dir + vec2(0.0001, 0.0));
		wdir = jitter_rot * wdir;
		vec2 wperp = vec2(-wdir.y, wdir.x);
		float gust = wind.z;
		float pressure = mix(gust, wind.w, inertia);
		float t = surface_wind_time;
		// 宏观行进阵风包络（共享风团经过感，不压死常态风幅），叠加每株独立的固有频率异步摇摆。
		float macro_p = anchor.x * 0.016 + anchor.y * 0.010 - t * mix(1.95, 1.15, inertia);
		float gust_wave = 0.90 + 0.35 * (sin(macro_p) * 0.65 + sin(macro_p * 0.57 - anchor.y * 0.011 + t * 0.32) * 0.35);
		float own_f = 1.55 * freq_scale * r_freq;
		float own_sway = sin(t * own_f + r_phase + macro_p * 0.25) * 0.72
			+ sin(t * own_f * 1.63 + r_phase * 1.9 + anchor.x * 0.03) * 0.28;
		float cross_sway = cos(t * own_f * 1.37 + r_phase * 1.7 + anchor.y * 0.025) * cross_ratio;
		float gust_env = clamp(0.55 + 0.55 * gust, 0.48, 1.15) * gust_wave;
		float strength = mix(0.45, 1.0, clamp(speed * 1.6 + pressure * 0.65, 0.0, 1.0));
		float amp = base_amp * r_amp * clamp(max(response, 0.65), 0.5, 1.5) * strength;
		vec2 disp = wdir * (0.28 * strength * gust_wave + own_sway * gust_env) + wperp * (cross_sway * gust_env);
		return disp * (min(amp, 0.46) * live);
	}
	// 预览和加载期间尚无已发布风场，保留原有天气输入（同样按形态与单株异步分化）。
	vec2 dir = jitter_rot * normalize(wind_dir + vec2(0.0001, 0.0));
	vec2 perp = vec2(-dir.y, dir.x);
	float mp = anchor.x * 0.016 + anchor.y * 0.010 - world_time * 1.25;
	float gust_env = 0.85 + 0.30 * sin(mp);
	float own_f = 1.45 * freq_scale * r_freq;
	float sway = sin(world_time * own_f + r_phase + mp * 0.25) * 0.72
		+ sin(world_time * own_f * 1.57 + r_phase * 1.7) * 0.28;
	float cross_s = cos(world_time * own_f * 1.31 + r_phase * 1.4) * cross_ratio;
	float amplitude = base_amp * 0.78 * r_amp * clamp(max(response, 0.65) + weather_wind_boost * 0.6, 0.5, 1.6);
	return (dir * (0.22 * gust_env + sway * gust_env) + perp * (cross_s * gust_env)) * (min(amplitude, 0.42) * live);
}

void vertex() {
	float form_f = float(detail_form);
	float wind_s = wind_strength;
	float phen_resp = phenology_response;
	float phen_dom = phenology_color_dominance;
	float veg_resp = veg_response;
	float bloom_s = bloom_strength;
	float snow_ret = snow_body_color_retention;
	float alb_floor = albedo_light_floor;
	float burial = snow_burial;
	float aquatic = aquatic_response;
	float size_floor = snow_size_floor;
	float sat_gain = color_saturation_gain;
	float val_gain = color_value_gain;
	float packed = max(INSTANCE_CUSTOM.a, 0.0);
#ifdef DETAIL_FAMILY_BATCH
	float style_id = floor(packed * 0.25 + 0.0001);
	packed -= style_id * 4.0;
	wind_s = detail_style_param(style_id, 0.0).r;
	vec4 s3 = detail_style_param(style_id, 3.0);
	vec4 s4 = detail_style_param(style_id, 4.0);
	vec4 s5 = detail_style_param(style_id, 5.0);
	form_f = s3.r;
	phen_resp = s3.g;
	phen_dom = s3.b;
	veg_resp = s3.a;
	bloom_s = s4.r;
	snow_ret = s4.g;
	alb_floor = s4.b;
	burial = s4.a;
	aquatic = s5.r;
	size_floor = s5.g;
	sat_gain = s5.b;
	val_gain = s5.a;
#endif
	int form = int(form_f + 0.5);
	float sub_form = floor(packed + 0.0001);
	float count = floor(clamp(packed - sub_form, 0.0, 0.9999) * 32.0) + 1.0;
	float seed = INSTANCE_CUSTOM.b;
	v_crown_params = vec3(vf_seed_offset(seed), vf_elem_radius(count));

	vec2 inst_ax = MODEL_MATRIX[0].xy;
	float inst_axl = length(inst_ax);
	vec2 bx = (inst_axl > 1e-5) ? inst_ax / inst_axl : vec2(1.0, 0.0);
	vec2 by = vec2(-bx.y, bx.x);
	vec2 uv = clamp(INSTANCE_CUSTOM.rg, vec2(0.0), vec2(1.0));
	vec4 dyn = sample_dyn_state(uv);
	vec4 eco = sample_eco_state(uv);
	// [veg-fog-knowledge 2026-11-18] 与 sample_dyn_state 同一条 cell 寻址，
	// 只多一次 A 通道采样（每顶点，不是每像素）。表没绑时 a=1，等价于全可见。
	int k_cid = decode_cell_index(uv);
	float knowledge = (k_cid >= 0) ? texture(enum_lut, cell_lut_uv(k_cid)).a : 1.0;
	VegCellState cs = veg_cell_state(dyn, eco, aquatic);
	float presence = veg_presence(cs, dyn, phen_resp);
	float vit_n = veg_vitality_norm(cs.vitality);

	bool skeleton = veg_form_has_skeleton(form);
	bool canopy = veg_form_is_canopy(form);
	float vigor = smoothstep(0.0, 0.35, vit_n);
	float leaf = smoothstep(0.04, 0.70, presence);
	if (form == VF_SNAG) {
		leaf = 0.0;
	}
	if (form == VF_ROCK || form == VF_SCREE || form == VF_FALLEN_LOG || form == VF_SNOW_MOUND) {
		vigor = 1.0;
		leaf = 1.0;
	}
	float body_alpha = skeleton ? max(presence, vigor * 0.92) : presence;
	if (form == VF_ROCK || form == VF_SCREE || form == VF_FALLEN_LOG) {
		body_alpha = 1.0;
	}
	if (form == VF_SNOW_MOUND) {
		body_alpha = smoothstep(0.05, 0.35, cs.snow);
	}
	body_alpha *= 1.0 - cs.snow * snow_alpha_loss_strength * (skeleton ? 0.25 : 1.0)
		* (form == VF_SNOW_MOUND ? 0.0 : 1.0);
	body_alpha *= lod_alpha * min(COLOR.a * 1.25, 1.0);

	float scale = 1.0;
	if (canopy) {
		scale = mix(0.86, 1.0, vigor);
	} else if (skeleton) {
		scale = mix(0.55, 1.0, smoothstep(0.0, 0.85, max(presence, vigor * 0.6)));
	} else if (form != VF_ROCK && form != VF_SCREE && form != VF_FALLEN_LOG && form != VF_SNOW_MOUND) {
		scale = mix(0.30, 1.0, smoothstep(0.0, 0.85, presence));
		scale *= mix(vitality_size_min, vitality_size_max, pow(vit_n, 0.85));
	}
	float snow_restore = smoothstep(0.12, 0.72, cs.snow);
	scale = max(scale, mix(scale, size_floor, snow_restore));
	float bury = clamp(cs.snow * burial, 0.0, 0.85);
	scale *= 1.0 - bury * 0.36;
	// [static-canopy-no-pop] 树冠不在 disappear_alpha_threshold 处一帧硬缩成 0，
	// 避免干旱/积雪/活力在阈值上下抖动时整簇树冠闪烁消失；改用平滑过渡。
	bool hidden = !canopy && (body_alpha < disappear_alpha_threshold * lod_alpha || lod_alpha <= 0.001);
	float canopy_fade = canopy
		? smoothstep(disappear_alpha_threshold * 0.4, disappear_alpha_threshold * 2.0, body_alpha)
		: 1.0;
	VERTEX *= hidden ? 0.0 : (scale * mix(0.84, 1.0, canopy_fade));
	// 与声明同源：无条件写，见 varying 处的说明（fragment 无条件要用它）。
	v_ground_uv = ((MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy - world_origin)
		/ max(world_size, vec2(0.00001));

	vec2 bend = vegetation_tip_bend(form, world_origin + uv * world_size, wind_s, seed, presence);
	vec2 local_bend = vec2(dot(bend, bx), dot(bend, by));
	// Keep gentle crown silhouette sway visible at all zoom levels; multi-element clusters use
	// smaller whole-quad drift while per-element asynchronous sway inside vf_bitmap breaks uniformity.
	if (!hidden) {
		float quad_sway = count < 1.5 ? (canopy ? 0.24 : 0.14) : (canopy ? 0.14 : 0.08);
		VERTEX += local_bend * quad_sway;
	}

	VegPalette pal = veg_palette(COLOR.rgb, cs, seed, phen_resp, phen_dom, veg_resp, sat_gain, val_gain);
	float bloom = bloom_s * clamp(pal.sprouting * 1.8 + presence * 0.35, 0.0, 1.0)
		* vit_n * (1.0 - pal.snow_amt * 0.85);

	float lat_signed = uv.y * 2.0 - 1.0;
	EarthDaylight ed = eval_earth_daylight(uv, lat_signed, day_night_enabled);
	bool pixel_ground = false;
#ifdef VEG_TERRAIN_SHADING
	pixel_ground = veg_shade_quality >= 2 && veg_form_follows_ground(form);
#endif
	// High-quality ground samples these at its actual surface below; do not pay
	// for both an anchor horizon lookup and the per-pixel lookup.
	float horizon_vis = 1.0;
	vec3 anchor_bounce = vec3(0.0);
	ShrubSkySample sky;
	sky.bent_normal = vec3(0.0, 0.0, 1.0);
	sky.visibility = 1.0;
	if (!pixel_ground) {
#if defined(PK_WORLD_LIGHTING_FIELD) && !defined(PK_SKIP_HORIZON_SHADOWS)
		if (world_lighting_active()) {
			vec4 wl = sample_world_lighting(uv);
			horizon_vis = wl.a;
			anchor_bounce = world_lighting_macro_irradiance(wl);
		} else
#endif
		{
			horizon_vis = shrub_horizon_direct_visibility(uv, ed.sun_dir);
		}
		if (!world_lighting_active()) {
			sky = shrub_sample_sky(uv);
		}
	}

	vec2 terrain_n = vec2(0.0);
	float valley_ao = 0.0;
#ifdef VEG_TERRAIN_SHADING
	bool pixel_terrain = veg_shade_quality >= 2 && veg_form_follows_ground(form);
	bool terrain_shading = true;
#ifdef PK_SKIP_VEGETATION_SHADING
	terrain_shading = pixel_terrain;
#endif
#ifdef PK_VEG_NEAR_MIN
	terrain_shading = veg_shade_quality >= 1;
#endif
	bool center_normal = terrain_shading && !pixel_terrain;
#ifdef PK_MOBILE_HIGH_SLIM
	// Keep a single canopy anchor without enabling the five height taps for valley AO.
	center_normal = center_normal || (veg_shade_quality >= 2 && canopy);
#endif
	if (center_normal && terrain_normal_tex_bound) {
		terrain_n = shrub_macro_normal(uv);
	}
	if (terrain_shading && veg_shade_quality >= 2 && terrain_valley_ao_strength > 0.0 && !gi_lut_bound) {
		vec2 texel = 3.0 / hm_resolution;
		float hc = shrub_decode_height(uv);
		float hn = (shrub_decode_height(uv + vec2(texel.x, 0.0))
			+ shrub_decode_height(uv - vec2(texel.x, 0.0))
			+ shrub_decode_height(uv + vec2(0.0, texel.y))
			+ shrub_decode_height(uv - vec2(0.0, texel.y))) * 0.25;
		valley_ao = clamp((hn - hc) * terrain_valley_ao_gain, 0.0, 1.0);
	}
#endif

	float floor_alpha = (skeleton ? max(presence, vigor) : presence) * lod_alpha;
	if (form == VF_ROCK || form == VF_SCREE || form == VF_FALLEN_LOG || form == VF_SNOW_MOUND) {
		floor_alpha = body_alpha;
	}
	v_a = vec3(seed, count, leaf);
	v_b = vec4(vigor, bloom, form_f, alb_floor);
	v_c = local_bend;
	v_d = vec4(pal.red_col, pal.red_amt);
	v_e = vec4(pal.leaf, veg_resp);
	v_f = vec4(pal.snow_amt, snow_ret, hidden ? 0.0 : body_alpha, hidden ? 0.0 : floor_alpha);
	v_g = vec4(bx, terrain_n);
	v_h = vec4(ed.sun_dir, valley_ao);
	v_cloud_visibility = cloud_shadow_direct_visibility(shrub_wrap_map_uv(v_ground_uv), ed.local_day);
	v_i = vec4(ed.local_day, ed.sun_high, ed.moon_strength, horizon_vis);
	v_j = vec4(sky.bent_normal, sky.visibility);
	v_ground_light = vec4(anchor_bounce, knowledge);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float px = max(length(fwidth(p)) * 0.75, 1e-4);
	VegCtx ctx;
	ctx.seed = v_a.x;
	ctx.seed_offset = v_crown_params.xy;
	ctx.radius = v_crown_params.z;
	ctx.count = v_a.y;
	ctx.leaf = v_a.z;
	ctx.vigor = v_b.x;
	ctx.bloom = v_b.y;
	ctx.px = px;
	int form = int(v_b.z + 0.5);
	ctx.bend = v_c;
	ctx.wind_time = pk_surface_wind_active() ? surface_wind_time : world_time;

#ifdef PK_VEG_GROVE
	bool far = true;
#else
	float elem_px = ctx.radius / px;
#if defined(PK_MOBILE_ANY) || defined(PK_MOBILE_HIGH_SLIM)
	bool far = elem_px < 6.0;
#else
	// PC 中画质（veg_shade_quality == 1）保留近景法线、AO 与树下阴影；高画质
	// （>= 2）在拉远总览视距也保留，避免画面变平，同时消除 elem_px ≈ 3.0 附近的
	// 逐像素法线/阴影开关闪烁。移动中档仍由 PK_MOBILE_ANY 在编译期裁掉。
	float far_cutoff = (veg_shade_quality >= 2) ? 0.75 : 3.0;
	bool far = elem_px < far_cutoff;
#endif
#ifdef PK_VEG_NEAR_MIN
	// LOW uses the same sprite coverage and skips the relief-normal fetch.
	far = far || veg_shade_quality < 1;
#endif
#ifdef PK_VEG_FAR_ONLY
	far = true;
#endif
#endif
	VegSurf s = vf_bitmap(form, p, ctx, far);
	// 草地没有单独的地面阴影，透明区无需再采地形光照和法线。
	if (form == VF_GRASS && s.cov * v_f.z < 0.004) {
		discard;
	}

	vec3 L = v_h.xyz;
	vec4 daylight = v_i;
	vec4 sky = v_j;
	vec3 wl_bounce = v_ground_light.rgb;
#ifdef VEG_TERRAIN_SHADING
	if (veg_shade_quality >= 2 && veg_form_follows_ground(form)) {
		vec2 ground_uv = shrub_wrap_map_uv(v_ground_uv);
		EarthDaylight ed = eval_earth_daylight(ground_uv, ground_uv.y * 2.0 - 1.0, day_night_enabled);
		L = ed.sun_dir;
		if (world_lighting_active()) {
			vec4 wl = sample_world_lighting(ground_uv);
			daylight = vec4(ed.local_day, ed.sun_high, ed.moon_strength, wl.a);
			wl_bounce = world_lighting_macro_irradiance(wl);
		} else {
			daylight = vec4(ed.local_day, ed.sun_high, ed.moon_strength,
				shrub_horizon_direct_visibility(ground_uv, L));
		}
		if (!world_lighting_active()) {
			ShrubSkySample ground_sky = shrub_sample_sky(ground_uv);
			sky = vec4(ground_sky.bent_normal, ground_sky.visibility);
		}
	}
#endif
	vec2 bx = v_g.xy;
	vec2 by = vec2(-bx.y, bx.x);
	float local_day = daylight.x;
	float cloud_visibility = v_cloud_visibility;
	bool macro_lit = world_lighting_active();
	float sun_vis = 1.0;
	float floor_shadow = 0.0;
	float ground_ao = 0.0;
#if defined(PK_VEG_GROVE) && !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM)
	if ((form == VF_BROADLEAF || form == VF_CONIFER || form == VF_PALM || form == VF_SNAG)
			&& veg_shade_quality >= 2 && v_f.w > 0.0) {
		vec2 ap_ao = abs(p);
		float border_ao = 1.0 - smoothstep(0.72, 0.98, max(ap_ao.x, ap_ao.y));
		// Grove sprites pack the whole cluster in [-1, 1]^2: sample a blurred mip of
		// crown_art for a soft contact AO halo and a sun-shifted mip for directional cast shadow.
		if (crown_art_bound) {
			bool bare_ao = form == VF_SNAG || (form == VF_BROADLEAF && ctx.leaf < mix(0.18, 0.78, ctx.seed));
			float grove_r = bare_ao ? 0.30 : mix(0.55, 1.0, smoothstep(0.10, 0.75, ctx.leaf));
			float grove_a = bare_ao ? 0.24 : mix(0.55, 1.0, smoothstep(0.10, 0.75, ctx.leaf));
			int layer_ao = (form == VF_BROADLEAF && bare_ao) ? 4 : form == VF_SNAG ? 3 : form;
			float col_ao = step(1.5, ctx.count) + step(5.5, ctx.count) + step(13.5, ctx.count);
			float row_ao = step(0.5, fract(ctx.seed * 5.731 + 0.13));
			vec2 cell_ao = vec2(col_ao, row_ao);
			vec2 uv_ao = (cell_ao + vec2(p.x, -p.y) * 0.5 + 0.5) / vec2(4.0, 2.0);
			float blur_k = clamp(0.032 * ground_ao_radius * grove_r, 0.008, 0.095);
			float halo_cov = textureGrad(crown_art, vec3(uv_ao, float(layer_ao)),
				vec2(blur_k * 0.25, 0.0), vec2(0.0, blur_k * 0.5)).a;
			ground_ao = smoothstep(0.04, 0.72, halo_cov) * border_ao * ground_ao_strength * grove_a;
			if (local_day > 0.02 && floor_shadow_strength > 0.001) {
				vec2 sl_g = vec2(dot(L.xy, bx), dot(L.xy, by)) / max(L.z, 0.30);
				float sh_len = max(floor_shadow_length, 0.0) * grove_r;
				vec2 p_sh = p + clamp(sl_g * (0.14 * sh_len), vec2(-0.42), vec2(0.42));
				if (max(abs(p_sh.x), abs(p_sh.y)) < 0.98) {
					vec2 uv_sh = (cell_ao + vec2(p_sh.x, -p_sh.y) * 0.5 + 0.5) / vec2(4.0, 2.0);
					float sh_blur = clamp(0.020 * floor_shadow_radius * grove_r, 0.006, 0.095);
					float sh_cov = textureGrad(crown_art, vec3(uv_sh, float(layer_ao)),
						vec2(sh_blur * 0.25, 0.0), vec2(0.0, sh_blur * 0.5)).a;
					floor_shadow = max(floor_shadow, smoothstep(0.12, 0.75, sh_cov) * border_ao * grove_a);
				}
			}
		}
	}
#elif !defined(PK_MOBILE_ANY) && !defined(PK_MOBILE_HIGH_SLIM) && !defined(PK_VEG_FAR_ONLY)
	float hs = vf_height_scale(form);
	if (crown_art_bound && !far && veg_shade_quality >= 1 && v_f.w > 0.0) {
		bool casts_shadow = form != VF_ROCK && form != VF_SCREE && form != VF_FALLEN_LOG
			&& form != VF_SNOW_MOUND && local_day > 0.02 && hs > 0.1;
		bool canopy = veg_form_is_canopy(form);
		float ao_radius = canopy && ground_ao_strength > 0.001 ? ground_ao_radius : 0.0;
		float sh_length = max(floor_shadow_length, 0.0);
		float sh_radius = max(floor_shadow_radius, 0.05);
		if (casts_shadow || ao_radius > 0.0) {
			vec2 sv = -vec2(dot(L.xy, bx), dot(L.xy, by)) * hs / max(L.z, 0.28);
			// vf_canopy_shadows 内部按每株 slot.id 独立判定是否落叶/枯死（裸枝株收缩半径与不透明度），
			// 同簇内绿树与枯树互不串扰；非冠层/孤株枯木在此按叶量缩放。
			float non_canopy_r = (form == VF_SNAG) ? 0.30 : mix(0.42, 1.0, smoothstep(0.08, 0.72, ctx.leaf));
			float non_canopy_a = (form == VF_SNAG) ? 0.24 : mix(0.42, 1.0, smoothstep(0.08, 0.72, ctx.leaf));
			vec3 sh = canopy
				? vf_canopy_shadows(p, ctx, form, sv, casts_shadow, ao_radius, sh_length, sh_radius)
				: vec3(vf_soft_shadow(p, ctx.radius, s.shadow_crown, sv, sh_length * non_canopy_r, sh_radius * non_canopy_r) * non_canopy_a, 0.0);
			sun_vis = 1.0 - sh.y * 0.50 * step(0.001, s.cov);
			float quad_edge = max(abs(p.x), abs(p.y));
			floor_shadow = sh.x * (1.0 - smoothstep(0.72, 0.98, quad_edge));
			ground_ao = sh.z * (1.0 - smoothstep(0.58, 0.995, quad_edge)) * ground_ao_strength;
		}
	}
#endif

	float body_a = s.cov * v_f.z;
	float sun_floor_a = floor_shadow * floor_shadow_strength * local_day * daylight.w * cloud_visibility * v_f.w;
	float ao_floor_a = ground_ao * mix(0.55, 1.0, local_day) * v_f.w;
	float floor_a = clamp(max(sun_floor_a, ao_floor_a), 0.0, 0.88) * (1.0 - s.cov);
	if (body_a + floor_a < 0.004) {
		discard;
	}

	vec3 n_loc = s.n;
	vec2 terrain_n = v_g.zw;
#ifdef VEG_TERRAIN_SHADING
	if (veg_shade_quality >= 2 && veg_form_follows_ground(form) && terrain_normal_tex_bound) {
		terrain_n = shrub_macro_normal(v_ground_uv);
	}
#endif
	vec3 N = normalize(vec3(n_loc.x * bx + n_loc.y * by + terrain_n * n_loc.z, n_loc.z));
	vec3 leaf = v_e.rgb;
	leaf *= 0.90 + 0.20 * fract(s.elem * 13.7 + ctx.seed);
	float red_pick = smoothstep(0.40, 0.70, fract(s.elem * 7.31 + ctx.seed * 3.3));
	leaf = mix(leaf, v_d.rgb, red_pick * v_d.a);
	if (s.art.a > 0.0) {
		// Crown bitmap hue at the climate palette's brightness: drought/autumn/snow still
		// drive the colour, the sprite keeps its own species tint and leaf detail.
		// The sprites are summer green, so their hue weight fades as the palette leaves
		// green (autumn gold/red, drought straw, cold grey); s.tone keeps the leaf detail.
		float leaf_l = dot(leaf, vec3(0.299, 0.587, 0.114));
		float greenness = smoothstep(0.08, 0.35, (leaf.g - max(leaf.r, leaf.b)) / max(leaf.g, 0.01));
		leaf = mix(leaf, s.art.rgb * 1.45 * leaf_l, s.art.a * mix(0.15, 1.0, greenness));
	}
	vec3 albedo = mix(s.tint, leaf, s.leaf_w) * s.tone;
	float cap = smoothstep(0.35, 0.85, n_loc.z + (fract(s.elem * 5.3 + p.x * 3.1) - 0.5) * 0.16);
	float local_snow = v_f.x * s.snow_hold * mix(1.0, cap, max(v_f.y, 0.55));
	albedo = mix(albedo, vec3(0.93, 0.95, 0.99), clamp(local_snow, 0.0, 1.0));

	vec3 sun_col = mix(EARTH_DAYLIGHT_DUSK, EARTH_DAYLIGHT_NOON, daylight.y);
	vec3 amb_col = mix(EARTH_NIGHT_AMBIENT, EARTH_DAY_AMBIENT, local_day);
	if (!day_night_enabled) {
		sun_col *= EARTH_ETERNAL_SUN_GAIN;
		amb_col *= EARTH_ETERNAL_AMBIENT_GAIN;
	}
	vec3 rgb;
	bool use_shading = shading_enabled > 0.5;
#if defined(PK_VEG_GROVE_LIGHTING)
	// The grove normal and cavity map stay active below the single-crown pixel cutoff.
#elif defined(PK_VEG_GROVE) || !defined(VEG_TERRAIN_SHADING)
	use_shading = false;
#elif defined(PK_VEG_NEAR_MIN)
	use_shading = use_shading && veg_shade_quality >= 1;
#elif defined(PK_MOBILE_HIGH_SLIM)
	use_shading = use_shading && veg_shade_quality >= 2 && (veg_form_follows_ground(form) || veg_form_is_canopy(form));
#elif defined(PK_SKIP_VEGETATION_SHADING)
	use_shading = use_shading && veg_shade_quality >= 2 && veg_form_follows_ground(form);
#endif
	if (use_shading) {
		float wrap = 0.30 * s.leaf_w;
		float diff = clamp((dot(N, L) + wrap) / (1.0 + wrap), 0.0, 1.0);
		float direct = diff * local_day * daylight.w * sun_vis * cloud_visibility;
		vec3 bent = sky.xyz;
		vec3 amb_n = N;
		if (gi_bent_strength > 0.0) {
			vec3 mixed_n = mix(N, bent, gi_bent_strength);
			amb_n = dot(mixed_n, mixed_n) > 1e-6 ? normalize(mixed_n) : N;
		}
		float gi_ao = clamp(sky.w * mix(gi_normal_floor, 1.0, clamp(dot(N, bent), 0.0, 1.0)), 0.0, 1.0);
		vec3 amb = sky_ambient_srgb(local_day, amb_n, amb_col, sun_col, L) * gi_ao;
		float moon = max(dot(N, -L), 0.0) * daylight.z;
		vec3 light = macro_lit
			? wl_bounce * sun_vis * mix(1.0, cloud_visibility, local_day)
			: max(amb * mix(1.0, 0.70, local_day), vec3(ambient_floor * 0.5))
			+ wl_bounce
			+ sun_col * direct * sun_shade_strength * 1.40
			+ EARTH_MOONLIGHT * moon * 0.35;
		rgb = albedo * light * mix(1.0, s.ao, clamp(contact_ao_strength * 2.0, 0.0, 1.0));
		rgb *= 1.0 - v_h.w * terrain_valley_ao_strength * mix(0.38, 1.0, v_e.a);
		// [veg-night-floor 2026-11-18] 夜间暗部地板。旧式 `mix(0.35, 1.0, local_day)`
		// 让深夜地板只剩 albedo×0.38×0.45×0.35 ≈ albedo×0.06；树冠 albedo 本来就是
		// 深绿（线性 0.05 量级），乘完落到 0.003 —— 纯黑剪影，压在月光照亮的云海上
		// 就是作者说的"黑黢黢的树"。两处一起抬：
		//   ① 相对地板：夜间系数 0.35 → 0.75；
		//   ② 绝对地板：月光/天光下最暗的植被也有冷蓝轮廓，与雾的暗部同一量级。
		rgb = max(rgb, albedo * v_b.w * 0.45 * mix(0.75, 1.0, local_day));
		rgb = max(rgb, vec3(0.013, 0.016, 0.023) * (1.0 - local_day));
	} else {
		vec3 light = macro_lit
			? max(wl_bounce * sun_vis * mix(1.0, cloud_visibility, local_day),
				vec3(ambient_floor * 0.5))
			: max(amb_col * sky.w, vec3(ambient_floor)) + wl_bounce
			+ sun_col * (local_day * 0.35 * daylight.w * cloud_visibility);
		rgb = albedo * light;
		rgb = max(rgb, vec3(0.013, 0.016, 0.023) * (1.0 - local_day));
	}
	float horizon_cast = clamp((1.0 - daylight.w) * local_day, 0.0, 1.0);
	if (!macro_lit && horizon_cast > 0.001) {
		float veg_floor = mix(1.0, terrain_horizon_cast_floor, 0.70);
		if (gi_lut_bound) {
			veg_floor = mix(1.0, veg_floor, mix(1.0, sky.w, gi_ao_strength));
		}
		rgb *= mix(1.0, veg_floor, horizon_cast);
	}
	rgb *= mix(1.0, 0.86, 1.0 - local_day);
	rgb *= tod_exposure;
	if (terrain_horizon_debug_view == 1) {
		rgb = vec3(clamp((1.0 - daylight.w) * local_day, 0.0, 1.0));
	} else if (terrain_horizon_debug_view == 2) {
		rgb = vec3(daylight.w);
	}
	if (lod_debug_view) {
		rgb = vec3(lod_alpha);
	}
	vec3 floor_col = mix(vec3(0.035, 0.05, 0.045), vec3(0.26, 0.31, 0.42), v_f.x * 0.7);
	if (veg_form_follows_ground(form) || veg_form_is_canopy(form)) {
		// Contact AO / shadow under canopies is ground shading, not an emissive overlay.
		floor_col *= mix(EARTH_NIGHT_AMBIENT / EARTH_DAY_AMBIENT, vec3(1.0), local_day) * tod_exposure;
	}
	// [veg-fog-knowledge 2026-11-18] 与地形**同一份**灰化（fog_memory.gdshaderinc）：
	// 同一片未发现区里，植株和地表必须是同一个纸白，否则地形已经褪色、植株还是全彩，
	// 看起来像浮在雾上。alpha 仍按知识度收一点，让植株沉进雾里而不是一块实心灰像。
	float vk = clamp(v_ground_light.a, 0.0, 1.0);
	rgb = pk_fog_memory_wash(rgb, vk, 0.94);
	float veg_alpha_mul = mix(0.55, 1.0, smoothstep(0.86, 1.0, vk));
	float a = body_a + floor_a;
	COLOR = vec4((rgb * body_a + floor_col * floor_a) / a,
		clamp(a * veg_alpha_mul, 0.0, 1.0));}
