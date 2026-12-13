shader_type canvas_item;
render_mode blend_mix, unshaded;

#include "res://shaders/include/shader_quality.gdshaderinc"

// ════════════════════════════════════════════════════════════════════════
// district_border.gdshader — 行政区划内部边界与水彩收边
//
// 几何同构于 CountryBorderLayer：每条区划边界由朝本格内侧的内缩梯形 ribbon
// 构成，共享边两侧各出一条，因此屏幕宽度 seam_world_width 是「单侧半宽」
// （双侧合计 = 2 * seam_world_width），始终比外圈国界更细、更克制。
//
// 顶点属性约定（世界单位）：
//   UV.x      = 沿边距离 + 确定性 per-edge 相位偏移（三份 wrap 副本一致）
//   UV.y      = 距六角边的垂距（外侧为负，用于 fwidth 抗锯齿余量；内侧为正）
//   COLOR.rgb = 区划水彩基色（外国已降饱和压暗）
//   COLOR.a   = 离散样式码 mode / 7.0：
//                 0 = 本国仅水彩收边（贴外圈国界，不画内部墨线）
//                 1 = 本国水彩收边 + 内部墨线
//                 2 = 本国散地侧仅内部墨线
//                 3 = 外国仅淡收边
//                 4 = 外国淡收边 + 极细内部炭灰线
//                 5 = 外国散地侧仅极细内部炭灰线
// ════════════════════════════════════════════════════════════════════════

uniform float seam_world_width = 1.15;
uniform float bevel_world_width = 3.8;
uniform float foreign_width_scale : hint_range(0.2, 1.0) = 0.65;
uniform vec4 seam_color : source_color = vec4(0.16, 0.11, 0.07, 0.84);
uniform vec4 foreign_seam_color : source_color = vec4(0.16, 0.15, 0.14, 0.26);
uniform float bevel_alpha : hint_range(0.0, 1.0) = 0.34;
uniform float foreign_bevel_alpha : hint_range(0.0, 1.0) = 0.10;
uniform float noise_amount : hint_range(0.0, 0.4) = 0.08;
uniform float noise_scale : hint_range(0.01, 0.5) = 0.09;

varying vec2 v_data;
varying vec4 v_color;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void vertex() {
	v_data = UV;
	v_color = COLOR;
}

void fragment() {
	int mode = clamp(int(floor(v_color.a * 7.0 + 0.5)), 0, 5);
	float is_foreign = step(2.5, float(mode));
	int local_mode = mode - int(is_foreign) * 3;
	float has_bevel = 1.0 - step(1.5, float(local_mode));
	float has_seam = step(0.5, float(local_mode));

	float w_scale = mix(1.0, foreign_width_scale, is_foreign);
	float sw = max(seam_world_width * w_scale, 0.001);
	float bw = max(bevel_world_width * w_scale, 0.001);
	float d = v_data.y;
	float aa = max(fwidth(d), 0.0001);

	float wobble = 0.0;
#ifndef PK_QUALITY_LOW
	if (noise_amount > 0.001) {
		float n = value_noise(vec2(v_data.x * noise_scale, 0.37));
		wobble = (n - 0.5) * 2.0 * noise_amount * sw;
	}
#endif
	float dn = d + wobble;

	// 外缘严格锁在六角共享边 d=0 上（不加抖动，保证相邻两侧无缝贴合）；
	// 内缘与水彩收边叠加轻微手绘抖动，既自然又不会在接缝处漏缝。
	float outer = smoothstep(-aa, aa, d);
	float seam_inner = 1.0 - smoothstep(sw - aa, sw + aa, dn);
	float seam_mask = outer * seam_inner * has_seam;

	float bevel_inv = 1.0 - clamp(dn / bw, 0.0, 1.0);
	float bevel_falloff = bevel_inv * bevel_inv;
	float b_alpha = outer * bevel_falloff * mix(bevel_alpha, foreign_bevel_alpha, is_foreign) * has_bevel;
	vec3 bevel_rgb = v_color.rgb * 0.52;

	vec4 s_col = mix(seam_color, foreign_seam_color, is_foreign);
	float s_alpha = seam_mask * s_col.a;

	// 墨线压在水彩收边之上（标准 Porter-Duff src-over 合成）。
	float out_alpha = s_alpha + b_alpha * (1.0 - s_alpha);
	vec3 premul = s_col.rgb * s_alpha + bevel_rgb * b_alpha * (1.0 - s_alpha);
	vec3 out_rgb = premul / max(out_alpha, 0.0001);

	COLOR = vec4(clamp(out_rgb, vec3(0.0), vec3(1.0)), clamp(out_alpha, 0.0, 1.0));
}
