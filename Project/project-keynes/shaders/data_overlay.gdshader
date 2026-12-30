// data_overlay.gdshader
// 数据热力图 overlay shader（独立于 world_map.gdshader）。
// 采样 overlay_tex（RGBA8）：
//   R = 归一化数值（连续通道） / 类别 id（离散通道 CLIMATE_ZONE / WEATHER）
//   G = 天气通道的强度（0..1）；连续通道写 0
//   A = 有效性（255 = 有效，0 = 无效 / 未覆盖像素）
//
// 通过 uniform int overlay_mode 分支走对应的色带/palette，最终 alpha
// = base_alpha × 通道自带强度（WEATHER 强度为 G 通道）× 有效性。
//
// **UV 处理**：MeshInstance2D + ArrayMesh 自定义 UV 在 canvas_item
// 路径下并不总能正确传到 fragment 的 UV（Godot 4 行为依赖 texture
// slot 是否绑定）。这里改为**在 vertex 阶段从 VERTEX（世界坐标）算
// 出归一化 UV**，通过 varying 传给 fragment，彻底独立于 canvas_item
// 的 UV 约定，避免出现"全白/全屏中性灰"。
shader_type canvas_item;
render_mode blend_mix, unshaded;

#include "res://shaders/include/shader_quality.gdshaderinc"
#include "res://shaders/include/hex_cell_core.gdshaderinc"

uniform sampler2D overlay_tex : filter_nearest, repeat_disable;
uniform sampler2D overlay_lut : filter_nearest, repeat_disable;
uniform vec2 lut_dims = vec2(1.0, 1.0);
uniform bool use_cell_lut = false;
uniform bool use_cell_field = false;
uniform float hex_size = 22.0;
uniform vec2 map_dims = vec2(1.0, 1.0);
uniform sampler2D offset_to_index_tex : filter_nearest, repeat_disable;
uniform bool terrain_warp_layer_bound = false;
uniform float terrain_warp_range = 1.6;
uniform float terrain_warp_amp = 0.4;
#ifdef MAP_VISUAL_TILED
uniform sampler2DArray visual_warp_tiles : filter_linear, repeat_disable;
#else
uniform sampler2DArray terrain_surface_tex : filter_linear, repeat_disable;
#endif
uniform sampler2DArray border_field_tex : filter_linear, repeat_disable;
uniform float border_warp_scale = 0.0;
uniform vec2 world_origin = vec2(0.0, 0.0);
uniform vec2 world_size   = vec2(1.0, 1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
#define VT_USE_MAP_INDEX
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"

uniform int overlay_mode = 0;
uniform float base_alpha = 0.7;

varying vec2 v_uv;
varying vec2 v_world;

// 离散通道颜色表。长度给到 8（WeatherType 有 8 种）；
// CLIMATE_ZONE 只用前 5 个槽位。
const vec3 CLIMATE_COLORS[5] = vec3[5](
	vec3(0.95, 0.42, 0.28),   // 热带   — 橙红
	vec3(0.96, 0.75, 0.30),   // 副热带 — 琥珀
	vec3(0.40, 0.78, 0.45),   // 温带   — 草绿
	vec3(0.45, 0.72, 0.92),   // 副极地 — 浅蓝
	vec3(0.92, 0.95, 1.00)    // 极地   — 雪白
);

// WeatherType.WT：CLEAR, RAIN, STORM, BLIZZARD, DROUGHT, FOG, HEATWAVE, MONSOON
const vec3 WEATHER_COLORS[8] = vec3[8](
	vec3(0.00, 0.00, 0.00),   // CLEAR    — 透明（alpha 为 0，见下）
	vec3(0.25, 0.55, 0.95),   // RAIN     — 蓝
	vec3(0.55, 0.25, 0.85),   // STORM    — 紫
	vec3(0.95, 0.97, 1.00),   // BLIZZARD — 冷白
	vec3(0.82, 0.55, 0.28),   // DROUGHT  — 橙棕
	vec3(0.72, 0.78, 0.82),   // FOG      — 灰蓝
	vec3(0.98, 0.45, 0.20),   // HEATWAVE — 暖橙
	vec3(0.30, 0.35, 0.85)    // MONSOON  — 靛蓝
);

const vec3 NEUTRAL_GRAY = vec3(0.45, 0.45, 0.45);

vec2 overlay_wrap_uv(vec2 uv) {
	if (wrap_period_x <= 0.0001) {
		return clamp(uv, vec2(0.0), vec2(1.0));
	}
	float world_x = world_origin.x + uv.x * world_size.x;
	float wrapped_x = wrap_origin_x + mod(world_x - wrap_origin_x, wrap_period_x);
	return vec2((wrapped_x - world_origin.x) / world_size.x, clamp(uv.y, 0.0, 1.0));
}

// 蓝→青→黄→红 冷到暖色带（TEMPERATURE）
vec3 ramp_cold_to_hot(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.10, 0.30, 0.80);   // 冷蓝
	vec3 c1 = vec3(0.20, 0.75, 0.85);   // 青
	vec3 c2 = vec3(0.95, 0.90, 0.35);   // 黄
	vec3 c3 = vec3(0.92, 0.25, 0.18);   // 红
	if (v < 0.333) return mix(c0, c1, v / 0.333);
	if (v < 0.666) return mix(c1, c2, (v - 0.333) / 0.333);
	return mix(c2, c3, (v - 0.666) / 0.334);
}

// 橙→白→蓝 干到湿（PRECIPITATION）
vec3 ramp_dry_wet(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.78, 0.48, 0.18);
	vec3 c1 = vec3(0.95, 0.95, 0.95);
	vec3 c2 = vec3(0.15, 0.40, 0.85);
	if (v < 0.5) return mix(c0, c1, v / 0.5);
	return mix(c1, c2, (v - 0.5) / 0.5);
}

// 黄→绿→蓝 干燥湿度（HUMIDITY）
vec3 ramp_humidity(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.90, 0.82, 0.32);
	vec3 c1 = vec3(0.35, 0.78, 0.45);
	vec3 c2 = vec3(0.18, 0.45, 0.85);
	if (v < 0.5) return mix(c0, c1, v / 0.5);
	return mix(c1, c2, (v - 0.5) / 0.5);
}

// 红→黄→绿 植被健康度（VEGETATION_VITALITY）
vec3 ramp_vitality(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.85, 0.22, 0.18);
	vec3 c1 = vec3(0.95, 0.88, 0.30);
	vec3 c2 = vec3(0.25, 0.70, 0.35);
	if (v < 0.5) return mix(c0, c1, v / 0.5);
	return mix(c1, c2, (v - 0.5) / 0.5);
}

// 黑→青→青绿→黄白 洋流强度（OCEAN_CURRENT）：以深海背景为 0，强流亮色。
vec3 ramp_current(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.04, 0.08, 0.18);   // 静水：深青黑
	vec3 c1 = vec3(0.12, 0.45, 0.85);   // 中强：海青
	vec3 c2 = vec3(0.30, 0.85, 0.85);   // 较强：青绿
	vec3 c3 = vec3(0.98, 0.95, 0.65);   // 极强：亮黄白
	if (v < 0.333) return mix(c0, c1, v / 0.333);
	if (v < 0.666) return mix(c1, c2, (v - 0.333) / 0.333);
	return mix(c2, c3, (v - 0.666) / 0.334);
}

// 冷蒄→中性灰→暖红 双向量（OCEAN_HEAT_TRANSPORT / UPWELLING）：0.5 = 中性。
vec3 ramp_diverging(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 cN = vec3(0.10, 0.30, 0.80);   // 负向极值：冷蓝
	vec3 c0 = vec3(0.85, 0.85, 0.85);   // 中性：中性灰
	vec3 cP = vec3(0.92, 0.25, 0.18);   // 正向极值：暖红
	if (v < 0.5) return mix(cN, c0, v / 0.5);
	return mix(c0, cP, (v - 0.5) / 0.5);
}

// 青灰→黄→橙→紫 风速（WIND_SPEED）：弱风冷调，强风热调。
vec3 ramp_wind(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.80, 0.85, 0.90);
	vec3 c1 = vec3(0.90, 0.85, 0.40);
	vec3 c2 = vec3(0.95, 0.55, 0.20);
	vec3 c3 = vec3(0.55, 0.20, 0.65);
	if (v < 0.333) return mix(c0, c1, v / 0.333);
	if (v < 0.666) return mix(c1, c2, (v - 0.333) / 0.333);
	return mix(c2, c3, (v - 0.666) / 0.334);
}

// HSV → RGB（标准 6-segment hue wheel；输入 h ∈ [0,1)，s/v ∈ [0,1]）。
// 给方向型通道 WIND_DIR / OCEAN_CURRENT_DIR 用：R=hue、G=value(强度)。
vec3 hsv2rgb_dir(float h, float v) {
	float s = 0.85;
	float vv = mix(0.45, 1.0, v); // 弱风也保留可见亮度，避免变全黑
	float c = vv * s;
	float h6 = fract(h) * 6.0;
	float x = c * (1.0 - abs(mod(h6, 2.0) - 1.0));
	vec3 rgb1;
	if (h6 < 1.0)      rgb1 = vec3(c, x, 0.0);
	else if (h6 < 2.0) rgb1 = vec3(x, c, 0.0);
	else if (h6 < 3.0) rgb1 = vec3(0.0, c, x);
	else if (h6 < 4.0) rgb1 = vec3(0.0, x, c);
	else if (h6 < 5.0) rgb1 = vec3(x, 0.0, c);
	else               rgb1 = vec3(c, 0.0, x);
	float m = vv - c;
	return rgb1 + vec3(m);
}

// BIOME_GROUP 调色板（8 嶌入 + 2 fallback，总 10 档）——与 overlay_mode.gd
// BIOME_GROUP_NAMES 严格同样顺序，修改二者谁都要同步。
const vec3 BIOME_GROUP_COLORS[10] = vec3[10](
	vec3(0.05, 0.18, 0.45),   // 0 深海/远海
	vec3(0.85, 0.92, 0.98),   // 1 海冰
	vec3(0.30, 0.65, 0.85),   // 2 海岸礁滩
	vec3(0.20, 0.55, 0.70),   // 3 内陆水
	vec3(0.65, 0.85, 0.45),   // 4 开阔陆面
	vec3(0.20, 0.55, 0.25),   // 5 林地
	vec3(0.50, 0.45, 0.38),   // 6 高地/山岭
	vec3(0.92, 0.85, 0.45),   // 7 干旱荒漠
	vec3(0.95, 0.97, 1.00),   // 8 寒带/冰雪
	vec3(0.55, 0.55, 0.55)    // 9 未分类 fallback
);

// LANDFORM 调色板（6 档）——红色提高区分度，贯从“深静→亮热”的海拔隔热阶。
const vec3 LANDFORM_COLORS[6] = vec3[6](
	vec3(0.05, 0.18, 0.45),   // 0 深海
	vec3(0.30, 0.65, 0.85),   // 1 沿海/浅水
	vec3(0.65, 0.85, 0.45),   // 2 平原
	vec3(0.78, 0.62, 0.32),   // 3 丘陵
	vec3(0.55, 0.40, 0.30),   // 4 山地
	vec3(0.95, 0.97, 1.00)    // 5 冰雪
);

// ADMIN_DISTRICTS 调色板（16 色手绘水彩纸面制图色板，与 data_overlay_district_borders.gd 同步）。
const vec3 DISTRICT_COLORS[16] = vec3[16](
	vec3(0.74, 0.36, 0.30),   // 1  朱砂赭红
	vec3(0.32, 0.50, 0.70),   // 2  石青蓝
	vec3(0.40, 0.62, 0.43),   // 3  鼠尾草绿
	vec3(0.80, 0.62, 0.28),   // 4  琥珀黄铜
	vec3(0.56, 0.40, 0.64),   // 5  绛梅紫
	vec3(0.28, 0.58, 0.58),   // 6  松石青
	vec3(0.76, 0.48, 0.28),   // 7  焦赭橙
	vec3(0.45, 0.54, 0.68),   // 8  烟灰蓝
	vec3(0.60, 0.64, 0.34),   // 9  苔藓橄榄
	vec3(0.74, 0.46, 0.54),   // 10 干玫瑰粉
	vec3(0.32, 0.55, 0.45),   // 11 松针绿
	vec3(0.66, 0.35, 0.43),   // 12 茜草红
	vec3(0.40, 0.62, 0.72),   // 13 霁天青
	vec3(0.68, 0.55, 0.38),   // 14 古铜棕
	vec3(0.52, 0.46, 0.70),   // 15 紫藤灰
	vec3(0.52, 0.68, 0.52)    // 16 青玉绿
);

vec3 categorical_color(int bucket, float offset) {
	float h = fract(float(bucket) * 0.61803398875 + offset);
	return hsv2rgb_dir(h, 0.72);
}

vec4 sample_overlay_cell_id(int cell_id) {
	int lw = max(int(lut_dims.x + 0.5), 1);
	int lh = max(int(lut_dims.y + 0.5), 1);
	int capacity = lw * lh;
	if (cell_id == 65535 || cell_id < 0 || cell_id >= capacity) {
		return vec4(0.0);
	}
	int x = cell_id % lw;
	int y = cell_id / lw;
	return texelFetch(overlay_lut, ivec2(x, y), 0);
}

vec4 sample_overlay_offset(ivec2 c) {
	int mw = int(map_dims.x + 0.5);
	int mh = int(map_dims.y + 0.5);
	if (c.y < 0 || c.y >= mh || mw <= 0 || mh <= 0) {
		return vec4(0.0);
	}
	int col = pk_posmod(c.x, mw);
	vec4 idx_enc = texelFetch(offset_to_index_tex, ivec2(col, c.y), 0);
	int lo = int(floor(idx_enc.r * 255.0 + 0.5));
	int hi = int(floor(idx_enc.g * 255.0 + 0.5));
	return sample_overlay_cell_id(lo | (hi << 8));
}

vec2 overlay_warp_world(vec2 wp_wrapped, int mode) {
	vec2 warp_uv = (wp_wrapped - world_origin) / max(world_size, vec2(0.0001));
	if (mode >= 23) {
		if (border_warp_scale <= 0.0) {
			return vec2(0.0);
		}
#ifdef MAP_VISUAL_TILED
		vec2 brg = texture(border_field_tex, visual_tile_address(warp_uv)).rg;
#else
		vec2 brg = texture(border_field_tex, vec3(visual_static_wrap_uv(warp_uv), 0.0)).rg;
#endif
		return (brg * 2.0 - 1.0) * border_warp_scale;
	}
	if (!terrain_warp_layer_bound) {
		return vec2(0.0);
	}
#ifdef MAP_VISUAL_TILED
	vec2 rg = texture(visual_warp_tiles, visual_tile_address(warp_uv)).rg;
#else
	vec2 rg = texture(terrain_surface_tex, vec3(visual_static_wrap_uv(warp_uv), 6.0)).rg;
#endif
	return (rg * 2.0 - 1.0) * (terrain_warp_range * hex_size * terrain_warp_amp);
}

vec4 sample_overlay(vec2 uv) {
	if (!use_cell_lut) {
		return texture(overlay_tex, uv);
	}
	vec4 encoded = visual_sample_map_index(uv);
	int lo = int(floor(encoded.g * 255.0 + 0.5));
	int hi = int(floor(encoded.b * 255.0 + 0.5));
	return sample_overlay_cell_id(lo | (hi << 8));
}

vec3 ramp_elevation(float v) {
	v = clamp(v, 0.0, 1.0);
	vec3 c0 = vec3(0.07, 0.09, 0.34);
	vec3 c1 = vec3(0.00, 0.58, 0.88);
	vec3 c2 = vec3(0.12, 0.72, 0.42);
	vec3 c3 = vec3(0.96, 0.82, 0.16);
	vec3 c4 = vec3(0.82, 0.27, 0.16);
	vec3 c5 = vec3(0.98, 0.97, 0.94);
	if (v < 0.28) return mix(c0, c1, v / 0.28);
	if (v < 0.46) return mix(c1, c2, (v - 0.28) / 0.18);
	if (v < 0.66) return mix(c2, c3, (v - 0.46) / 0.20);
	if (v < 0.84) return mix(c3, c4, (v - 0.66) / 0.18);
	return mix(c4, c5, (v - 0.84) / 0.16);
}

vec3 ramp_resource(float v) {
	// Fixed, world-independent contrast curve plus a violet→magenta→orange
	// ramp. These hues remain legible over the map's tan, green and ocean blue.
	v = pow(clamp(v, 0.0, 1.0), 0.42);
	vec3 c0 = vec3(0.10, 0.05, 0.32);
	vec3 c1 = vec3(0.00, 0.48, 0.92);
	vec3 c2 = vec3(0.76, 0.08, 0.68);
	vec3 c3 = vec3(1.00, 0.34, 0.08);
	vec3 c4 = vec3(1.00, 0.94, 0.20);
	if (v < 0.25) return mix(c0, c1, v * 4.0);
	if (v < 0.50) return mix(c1, c2, (v - 0.25) * 4.0);
	if (v < 0.75) return mix(c2, c3, (v - 0.50) * 4.0);
	return mix(c3, c4, (v - 0.75) * 4.0);
}

vec4 eval_overlay_color(vec4 sampled, vec2 uv, float hatch_fw) {
	// A < 0.5 → 无效像素，保持完全透明。
	if (sampled.a < 0.5) {
		return vec4(0.0);
	}
	float value = sampled.r;
	int   bucket = int(floor(sampled.r * 255.0 + 0.5));
	float intensity = sampled.g;

	vec3 rgb = NEUTRAL_GRAY;
	float alpha_mul = 1.0;

	if (overlay_mode == 1) {         // TEMPERATURE
		rgb = ramp_cold_to_hot(value);
	} else if (overlay_mode == 2) {  // PRECIPITATION
		rgb = ramp_dry_wet(value);
	} else if (overlay_mode == 3) {  // CLIMATE_ZONE
		int z = clamp(bucket, 0, 4);
		rgb = CLIMATE_COLORS[z];
	} else if (overlay_mode == 4) {  // HUMIDITY
		rgb = ramp_humidity(value);
	} else if (overlay_mode == 5) {  // WEATHER
		int w = clamp(bucket, 0, 7);
		rgb = WEATHER_COLORS[w];
		if (w == 0) {
			alpha_mul = 0.0;
		} else {
			alpha_mul = clamp(0.3 + intensity * 0.7, 0.0, 1.0);
		}
	} else if (overlay_mode == 6) {  // VEGETATION_VITALITY
		rgb = ramp_vitality(value);
	} else if (overlay_mode == 7) {  // OCEAN_CURRENT
		rgb = ramp_current(value);
	} else if (overlay_mode == 8) {  // OCEAN_HEAT_TRANSPORT
		rgb = ramp_diverging(value);
	} else if (overlay_mode == 9) {  // UPWELLING
		rgb = ramp_diverging(value);
	} else if (overlay_mode == 10) { // WIND_SPEED
		rgb = ramp_wind(value);
	} else if (overlay_mode == 11) { // BIOME_GROUP
		int b = clamp(bucket, 0, 9);
		rgb = BIOME_GROUP_COLORS[b];
	} else if (overlay_mode == 12) { // LANDFORM
		rgb = categorical_color(clamp(bucket, 0, 15), 0.42);
	} else if (overlay_mode == 13) { // WIND_DIR
		rgb = hsv2rgb_dir(value, intensity);
		alpha_mul = clamp(0.35 + intensity * 0.65, 0.0, 1.0);
	} else if (overlay_mode == 14) { // OCEAN_CURRENT_DIR
		rgb = hsv2rgb_dir(value, intensity);
		alpha_mul = clamp(0.35 + intensity * 0.65, 0.0, 1.0);
	} else if (overlay_mode == 15) { // SLP（Physical Circulation 调试）
		rgb = ramp_diverging(value);
	} else if (overlay_mode == 16) { // WIND_STRESS_CURL（Physical Circulation 调试）
		rgb = ramp_diverging(value);
	} else if (overlay_mode == 17) { // OCEAN_PSI（Physical Circulation 调试）
		rgb = ramp_diverging(value);
	} else if (overlay_mode == 18) { // DEMO_THERMAL_GRADIENT（Reference-impl Pass #2）
		rgb = ramp_cold_to_hot(value);
	} else if (overlay_mode == 19) { // ELEVATION
		rgb = ramp_elevation(value);
		alpha_mul = 1.34;
	} else if (overlay_mode == 20) { // VEGETATION_TYPE
		rgb = categorical_color(bucket, 0.12);
	} else if (overlay_mode == 21) { // RESOURCE_RESERVE
		rgb = ramp_resource(value);
		alpha_mul = 1.28;
	} else if (overlay_mode == 22) { // BIO_OCCUPANCY
		rgb = categorical_color(bucket, 0.22);
	} else if (overlay_mode == 23) { // TAX_OVERRIDE
		if (bucket == 2) {
			rgb = vec3(0.86, 0.28, 0.20);
			alpha_mul = 1.32;
		} else if (bucket == 1) {
			rgb = vec3(0.92, 0.72, 0.24);
			alpha_mul = 1.24;
		} else {
			rgb = vec3(0.55, 0.54, 0.50);
			alpha_mul = 0.22;
		}
	} else if (overlay_mode == 24) { // TAX_RATE
		rgb = ramp_diverging(value);
		alpha_mul = 1.18;
	} else if (overlay_mode == 25) { // ADMIN_DISTRICTS (R=0 散地斜纹 / 1..16 区划水彩, G>0.5 外国大幅压暗降饱和)
		bool is_foreign = intensity > 0.5;
		if (is_foreign) {
			vec3 base_c = (bucket == 0)
				? vec3(0.46, 0.43, 0.39)
				: DISTRICT_COLORS[(bucket - 1) % 16];
			float luma = dot(base_c, vec3(0.299, 0.587, 0.114));
			rgb = mix(vec3(luma), base_c, 0.16) * 0.36;
			alpha_mul = 0.74;
		} else if (bucket == 0) {
			vec2 wpos = uv * world_size;
			float phase = (wpos.x + wpos.y) / 16.0;
			float stripe = fract(phase);
			float hatch_vis = 1.0 - smoothstep(0.28, 0.72, hatch_fw);
			float edge = clamp(hatch_fw * 1.25, 0.04, 0.25);
			float hatch = (smoothstep(0.50 - edge, 0.50 + edge, stripe)
				- smoothstep(0.82 - edge, 0.82 + edge, stripe)) * hatch_vis;
			rgb = mix(vec3(0.66, 0.61, 0.52), vec3(0.38, 0.33, 0.26), hatch);
			alpha_mul = mix(0.20, 0.42, hatch);
		} else {
			int idx16 = (bucket - 1) % 16;
			vec3 swatch = DISTRICT_COLORS[idx16];
			float luma = dot(swatch, vec3(0.299, 0.587, 0.114));
			rgb = clamp(mix(vec3(luma), swatch, 1.65), vec3(0.0), vec3(1.0));
			alpha_mul = 1.15;
		}
	} else if (overlay_mode == 26) { // CELL_GDP (浅金 → 琥珀金 → 深金棕)
		vec3 g0 = vec3(0.96, 0.92, 0.72);
		vec3 g1 = vec3(0.90, 0.66, 0.18);
		vec3 g2 = vec3(0.58, 0.30, 0.06);
		rgb = value < 0.5 ? mix(g0, g1, value * 2.0) : mix(g1, g2, (value - 0.5) * 2.0);
		alpha_mul = mix(0.65, 1.32, value);
	} else if (overlay_mode == 27) { // POPULATION_DENSITY (单一暖橙色系由浅到深表示人口量)
		vec3 p0 = vec3(0.98, 0.90, 0.76);
		vec3 p1 = vec3(0.92, 0.48, 0.16);
		vec3 p2 = vec3(0.56, 0.12, 0.08);
		rgb = value < 0.5 ? mix(p0, p1, value * 2.0) : mix(p1, p2, (value - 0.5) * 2.0);
		alpha_mul = mix(0.55, 1.38, value);
	} else if (overlay_mode == 28) { // SATISFACTION (红 → 琥珀 → 翠绿)
		vec3 s0 = vec3(0.84, 0.22, 0.18);
		vec3 s1 = vec3(0.92, 0.76, 0.24);
		vec3 s2 = vec3(0.24, 0.72, 0.38);
		rgb = value < 0.6 ? mix(s0, s1, value / 0.6) : mix(s1, s2, (value - 0.6) / 0.4);
		alpha_mul = 1.22;
	} else if (overlay_mode == 29) { // AGRICULTURE_OUTPUT (麦金 → 柠绿 → 墨绿，避开地形绿)
		vec3 a0 = vec3(0.98, 0.88, 0.28);
		vec3 a1 = vec3(0.62, 0.86, 0.08);
		vec3 a2 = vec3(0.06, 0.36, 0.05);
		rgb = value < 0.5 ? mix(a0, a1, value * 2.0) : mix(a1, a2, (value - 0.5) * 2.0);
		alpha_mul = mix(0.92, 1.40, value);
	} else if (overlay_mode == 30) { // INDUSTRY_OUTPUT (浅钢 → 钴蓝 → 墨蓝)
		vec3 i0 = vec3(0.62, 0.78, 0.98);
		vec3 i1 = vec3(0.16, 0.38, 0.92);
		vec3 i2 = vec3(0.05, 0.08, 0.38);
		rgb = value < 0.5 ? mix(i0, i1, value * 2.0) : mix(i1, i2, (value - 0.5) * 2.0);
		alpha_mul = mix(0.92, 1.40, value);
	} else if (overlay_mode == 31) { // COLONIZATION_SUITABILITY
		vec3 low = vec3(0.67, 0.19, 0.19);
		vec3 medium = vec3(0.94, 0.72, 0.28);
		vec3 high = vec3(0.08, 0.60, 0.45);
		rgb = value < 0.62 ? mix(low, medium, value / 0.62)
			: mix(medium, high, (value - 0.62) / 0.38);
		alpha_mul = 1.22;
	}

	return vec4(rgb, clamp(base_alpha * alpha_mul, 0.0, 1.0));
}

void vertex() {
	// VERTEX 此时是 mesh 局部坐标 = 世界坐标（quad 顶点在 _build_quad_mesh
	// 中按 bounds.position + bounds.size 给出的世界坐标写入）。
	// 把它归一化到 [0,1] 作为数据纹理的采样 UV，独立于 canvas_item 默认 UV。
	v_world = VERTEX;
	v_uv = (VERTEX - world_origin) / world_size;
}

void fragment() {
	// 注意：Godot 4 的 canvas_item shader 禁止在 fragment 中使用 `return`。
	vec4 out_color = vec4(0.0);
	// 屏幕导数一律在非一致分支之外求值（未回绕坐标，避免跨经线接缝 fwidth 爆表）。
	float hatch_fw = max(fwidth(v_world.x + v_world.y) / 16.0, 0.001);
	float field_aa = clamp(pk_hex_field_aa(v_world, hex_size, 1.15), 1e-4, PK_FIELD_BAND_MAX);

	if (overlay_mode != 0) {
		vec2 uv = overlay_wrap_uv(v_uv);
		if (use_cell_field && use_cell_lut) {
			vec2 wp = v_world;
			if (wrap_period_x > 0.0001) {
				wp.x = wrap_origin_x + mod(wp.x - wrap_origin_x, wrap_period_x);
			}
			vec2 p = wp + overlay_warp_world(wp, overlay_mode);
			if (wrap_period_x > 0.0001) {
				p.x = wrap_origin_x + mod(p.x - wrap_origin_x, wrap_period_x);
			}
			PkHexGrid grid;
			grid.hex_size = max(hex_size, 0.0001);
			grid.map_w = max(int(map_dims.x + 0.5), 1);
			grid.map_h = max(int(map_dims.y + 0.5), 1);
			PkHexTri tri = pk_hex_tri(p, grid);
			if (pk_hex_tri_gap(tri) >= field_aa) {
				int dom = pk_hex_tri_dom(tri);
				ivec2 dc = (dom == 0) ? tri.c0 : ((dom == 1) ? tri.c1 : tri.c2);
				out_color = eval_overlay_color(sample_overlay_offset(dc), uv, hatch_fw);
			} else {
				// 各自查色后再做预乘 alpha 混合：离散/无效边界不会出现中间色号或黑边。
				vec3 w = pk_hex_sharpen(tri.w_raw, field_aa);
				vec4 c0 = (w.x > 0.001) ? eval_overlay_color(sample_overlay_offset(tri.c0), uv, hatch_fw) : vec4(0.0);
				vec4 c1 = (w.y > 0.001) ? eval_overlay_color(sample_overlay_offset(tri.c1), uv, hatch_fw) : vec4(0.0);
				vec4 c2 = (w.z > 0.001) ? eval_overlay_color(sample_overlay_offset(tri.c2), uv, hatch_fw) : vec4(0.0);
				vec3 premul = c0.rgb * (c0.a * w.x) + c1.rgb * (c1.a * w.y) + c2.rgb * (c2.a * w.z);
				float alpha = c0.a * w.x + c1.a * w.y + c2.a * w.z;
				out_color = (alpha > 1e-4) ? vec4(premul / alpha, alpha) : vec4(0.0);
			}
		} else {
			out_color = eval_overlay_color(sample_overlay(uv), uv, hatch_fw);
		}
	}

	COLOR = out_color;
}
