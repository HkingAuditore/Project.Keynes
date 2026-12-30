// 直接采样独立的疆界 RG8 位移场（与地形 boundary_warp 解耦）。整图取第 0 层，分块复用地形寻址。
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_period_x = 0.0;
uniform float wrap_origin_x = 0.0;
uniform float hex_size = 22.0;
uniform float warp_scale = 0.0;
uniform bool warp_tiled = false;
uniform sampler2DArray border_field : filter_linear, repeat_disable;
#define MAP_VISUAL_TILED
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"

vec2 border_warp(vec2 wp) {
	if (warp_scale <= 0.0) {
		return vec2(0.0);
	}
	vec2 uv = (wp - world_origin) / world_size;
	vec3 addr = warp_tiled ? visual_tile_address(uv) : vec3(visual_static_wrap_uv(uv), 0.0);
	return (texture(border_field, addr).rg * 2.0 - 1.0) * warp_scale;
}

// 分别估计四个象限朝零线的最大斜率，避免凹角两侧的斜率抵消。
// 复用中心位移，额外只采四点。保留 d 的符号和原始零线。
float border_distance(float d, vec2 wp, vec2 normal, float radius, vec2 warp) {
	if (warp_scale <= 0.0) { return d; }
	vec2 r = vec2(radius, 0.0);
	vec2 toward = -sign(d) * normal;
	vec2 pos = vec2(dot(toward, r + border_warp(wp + r) - warp),
		dot(toward, r.yx + border_warp(wp + r.yx) - warp));
	vec2 neg = vec2(dot(toward, border_warp(wp - r) - warp - r),
		dot(toward, border_warp(wp - r.yx) - warp - r.yx));
	float slope = length(max(max(pos, neg), vec2(0.0))) / radius;
	return d / clamp(slope, 0.85, 2.45);
}
