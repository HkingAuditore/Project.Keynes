shader_type canvas_item;
render_mode blend_mix, unshaded;

#include "res://shaders/include/shader_quality.gdshaderinc"

// ════════════════════════════════════════════════════════════════════════
// military_paper_sticker.gdshader — 部队纸片战旗徽章（z=10）
//
// 选项 A：中远景与回退态统一以手绘撕纸战旗（military_army_banner_token_v1.png）
// 作为清晰可辨的战略主体，按国家阵营色重染盾徽与滚边，配软投影压住深色林地；
// 兵力数字、兵种微图标与状态告警统一交给屏幕像素空间锐利纸签（MilitaryTokenNameplate），
// 不再在 shader 里画电子表七段数码管。
// ════════════════════════════════════════════════════════════════════════

uniform float visual_day = 0.0;
uniform float wall_seconds = 0.0;
uniform bool reduced_motion = false;
uniform float layer_alpha = 1.0;
uniform bool aggregate_mode = false;
uniform float selected_boost = 1.0;
uniform float hex_size = 22.0;

uniform vec4 paper_color : source_color = vec4(0.955, 0.918, 0.835, 1.0);
uniform vec4 paper_shadow : source_color = vec4(0.11, 0.09, 0.07, 1.0);
uniform vec4 ink_color : source_color = vec4(0.16, 0.13, 0.10, 1.0);
uniform vec4 select_color : source_color = vec4(0.72, 0.19, 0.13, 1.0);
uniform float player_slot = -1.0;
uniform vec4 player_color : source_color = vec4(0.86, 0.66, 0.28, 1.0);
uniform sampler2D paper_decal : source_color, filter_linear_mipmap, repeat_disable;
uniform float paper_decal_strength : hint_range(0.0, 1.0) = 1.0;

varying flat vec4 v_style;   // x=owner slot, y=unit class, z=headcount, w=flags
varying vec2 v_world;
varying vec2 v_local;        // -1..1 quad 空间

vec3 owner_ink(float slot) {
	if (player_slot >= 0.0 && abs(slot - player_slot) < 0.5) {
		return player_color.rgb;
	}
	float h = fract(slot * 0.61803398875 + 0.137);
	float s = 0.58;
	float v = 0.78;
	float c = v * s;
	float h6 = fract(h) * 6.0;
	float x = c * (1.0 - abs(mod(h6, 2.0) - 1.0));
	vec3 rgb = vec3(c, x, 0.0);
	if (h6 >= 1.0 && h6 < 2.0) { rgb = vec3(x, c, 0.0); }
	else if (h6 >= 2.0 && h6 < 3.0) { rgb = vec3(0.0, c, x); }
	else if (h6 >= 3.0 && h6 < 4.0) { rgb = vec3(0.0, x, c); }
	else if (h6 >= 4.0 && h6 < 5.0) { rgb = vec3(x, 0.0, c); }
	else if (h6 >= 5.0) { rgb = vec3(c, 0.0, x); }
	return rgb + vec3(v - c);
}

void vertex() {
	v_style = INSTANCE_CUSTOM;
	v_local = VERTEX * 2.0;
	v_world = MODEL_MATRIX[3].xy;
}

void fragment() {
	float scale = max(selected_boost, 0.5);
	vec2 lp = v_local / scale;
	vec2 uv = lp * 0.5 + vec2(0.5);

	// 软投影：略向右下方偏移，让纸片战旗在暗色林地和雪地上都清晰分离。
	vec2 shadow_uv = uv - vec2(0.035, 0.055);
	float shadow_a = 0.0;
	if (all(greaterThanEqual(shadow_uv, vec2(0.0))) && all(lessThanEqual(shadow_uv, vec2(1.0)))) {
		shadow_a = texture(paper_decal, shadow_uv).a * 0.42;
	}

	vec4 decal = vec4(0.0);
	if (all(greaterThanEqual(uv, vec2(0.0))) && all(lessThanEqual(uv, vec2(1.0)))) {
		decal = texture(paper_decal, uv);
	}

	vec3 owner = owner_ink(v_style.x);
	vec3 col = decal.rgb;
	// 仅对原旗帜上的红/绿彩色纹章区域做阵营色重染，完整保留暖羊皮纸底与深墨线条。
	float max_c = max(col.r, max(col.g, col.b));
	float min_c = min(col.r, min(col.g, col.b));
	float sat = (max_c > 0.001) ? (max_c - min_c) / max_c : 0.0;
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	// 暖纸底的 R > G > B 且高亮度低中饱和；纹章红/绿饱和度更高且偏暗。
	float emblem_mask = smoothstep(0.26, 0.48, sat) * (1.0 - smoothstep(0.56, 0.78, luma));
	vec3 faction_tinted = owner * clamp(luma * 1.45 + 0.12, 0.25, 1.15);
	col = mix(col, faction_tinted, emblem_mask * 0.85 * paper_decal_strength);

	// 交战中的轻微朱红脉冲提亮（reduced_motion 下静止）。
	int flags = int(v_style.w + 0.5);
	if ((flags & (1 << 4)) != 0) {
		float pulse = reduced_motion ? 0.35 : (sin(wall_seconds * 4.2) * 0.5 + 0.5);
		col = mix(col, select_color.rgb, 0.14 * pulse);
	}

	float breath = reduced_motion ? 0.0 : sin(visual_day * 6.28318) * 0.012 + 0.012;
	col *= 1.0 + breath;

	// 合成阴影与主体（主体覆盖在阴影之上）。
	float body_a = decal.a;
	float out_a = clamp(body_a + shadow_a * (1.0 - body_a), 0.0, 1.0);
	if (out_a <= 0.004) {
		discard;
	}
	vec3 out_rgb = mix(paper_shadow.rgb, clamp(col, vec3(0.0), vec3(1.0)),
		body_a / max(out_a, 0.0001));
	COLOR = vec4(out_rgb, out_a * layer_alpha);
}
