// Static entry points keep the blur kernel and dissolve noise out of the HUD.
#ifdef PK_EMBLEM_BLUR
uniform float blur_step = 0.010;

void fragment() {
	// 共用纸徽 alpha 轮廓，柔化范围约 4px，以柔边投影衬起纸张。
	float alpha = 0.0;
	float weight_sum = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			vec2 delta = vec2(float(x), float(y));
			float weight = exp(-dot(delta, delta) / 3.0);
			alpha += texture(TEXTURE, UV + delta * blur_step).a * weight;
			weight_sum += weight;
		}
	}
	COLOR = vec4(0.08, 0.055, 0.035, alpha / weight_sum * 0.32);
}
#else

#ifdef PK_EMBLEM_DISSOLVE

// 时代徽记：碎裂燃尽（dissolve 0→1）与从光中凝形（dissolve 1→0）共用一套。
// 噪声全部在着色器内计算，不依赖外部贴图。
uniform float dissolve : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width = 0.09;
uniform vec4 edge_color : source_color = vec4(1.0, 0.55, 0.14, 1.0);
uniform vec4 edge_hot : source_color = vec4(1.0, 0.95, 0.74, 1.0);
uniform float crack = 0.0;
uniform float glow = 0.0;
uniform vec4 glow_color : source_color = vec4(1.0, 0.79, 0.30, 1.0);
uniform float flash = 0.0;
uniform float seed = 0.0;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

#include "res://shaders/include/ui_noise.gdshaderinc"

float value_noise(vec2 p) {
	return ui_noise(p, vec2(123.34, 456.21), 45.32, 0.0);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		total += value_noise(p) * amp;
		p = p * 2.03 + vec2(1.7, 9.2);
		amp *= 0.5;
	}
	return total;
}

#else
uniform float progress : hint_range(0.0, 1.0) = 0.0;
// 时代晋升收购进度：收购中金色自上而下漫过徽记，暂停时只留淡金、不再流光。
uniform bool purchasing = false;
uniform bool paused = false;
// 4 选 2 条件已达成、尚未开始晋升：黄铜外缘缓慢呼吸，提醒玩家点开面板。
uniform bool advance_ready = false;
uniform bool reward_available = false;
uniform bool highlighted = false;
uniform float ceremony = 0.0;
#endif

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	float rim = 0.0;
	for (int i = 0; i < 8; i++) {
		float angle = float(i) * 0.785398;
		vec2 offset = vec2(cos(angle), sin(angle));
#ifdef PK_EMBLEM_DISSOLVE
		rim = max(rim, texture(TEXTURE, UV + offset * 0.018).a);
		rim = max(rim, texture(TEXTURE, UV + offset * 0.036).a * 0.6);
#else
		rim = max(rim, texture(TEXTURE, UV + offset * 0.014).a);
#endif
	}
#ifdef PK_EMBLEM_DISSOLVE
	float n = fbm(UV * 5.0 + vec2(seed, seed * 1.37));
	// fbm 实际只落在 ~0.25..0.75：先拉伸到 0..1，燃烧前沿才是一条细线而不是整片染色。
	n = clamp((n - 0.25) * 2.0, 0.0, 1.0);
	// 先从边缘和噪声低处烧起，中心最后消失，像纸被火舌舔尽。
	float shape = n * 0.75 + clamp(1.0 - length(UV - vec2(0.5)) * 1.6, 0.0, 1.0) * 0.25;
	float t = dissolve * (1.0 + edge_width) - edge_width;
	float alive = step(t, shape);
	float band = 1.0 - clamp((shape - t) / edge_width, 0.0, 1.0);
	band *= alive * step(0.0001, dissolve);

	// 裂纹：噪声等值线，随 crack 变亮。
	float lines = 1.0 - smoothstep(0.0, 0.022, abs(fbm(UV * 3.4 + vec2(seed * 2.1, 3.0)) - 0.5));
	lines *= base.a * crack;

	vec3 rgb = base.rgb;
	// 前沿后方先焦黑，再在最前缘烧成橙金。
	rgb = mix(rgb, rgb * 0.35, smoothstep(0.0, 0.6, band));
	rgb = mix(rgb, edge_color.rgb, smoothstep(0.55, 1.0, band));
	rgb += edge_hot.rgb * pow(band, 4.0) * 1.2;
	rgb += edge_hot.rgb * lines * 1.1;
	rgb = mix(rgb, vec3(1.0, 0.96, 0.86), clamp(flash, 0.0, 1.0));

	// 外缘光晕（同纸徽 rim 做法）：只画在原图透明处。
	float body = base.a * alive;
	// 光晕只画在原图本来就透明的外缘，烧穿的内部保持镂空。
	float outside = (1.0 - base.a) * rim * glow * (1.0 - dissolve);
	float alpha = clamp(body + outside, 0.0, 1.0);
	vec3 color = (rgb * body + glow_color.rgb * outside) / max(body + outside, 0.0001);
	// 注意：fragment 里的 COLOR 已乘过贴图 alpha，这里不再乘它（否则外缘光晕会被清零），
	// 整体透明度改走 opacity。
	COLOR = vec4(color, alpha * opacity);
#else
	float glow = reward_available ? (0.70 + 0.25 * sin(TIME * 3.0)) : 0.0;
	glow = max(glow, highlighted ? 0.5 : 0.0);
	glow = max(glow, advance_ready ? (0.30 + 0.18 * sin(TIME * 1.7)) : 0.0);
	vec3 gold = vec3(1.0, 0.79, 0.30);
	// 原图 alpha 遮罩：上至下覆盖不透明金色；收购中在漫溢前沿加一条缓慢流动的亮线。
	bool filling = purchasing || paused;
	float strength = paused ? 0.28 : 0.5;
	float fill = filling ? step(UV.y, progress) * strength : 0.0;
	vec3 rgb = mix(base.rgb, gold, fill);
	if (purchasing && progress > 0.0) {
		float front = exp(-abs(UV.y - progress) * 38.0) * (0.55 + 0.45 * sin(TIME * 2.2 + UV.x * 6.0));
		rgb += gold * front * 0.45;
	}
	float sweep = max(0.0, 1.0 - abs(UV.x + UV.y - ceremony * 2.8) * 9.0);
	rgb += gold * sweep * sin(ceremony * 3.14159) * 0.7;
	float outside = (1.0 - base.a) * rim * glow;
	float alpha = base.a + outside;
	COLOR = vec4((rgb * base.a + gold * outside) / max(alpha, 0.0001), alpha);
#endif
}
#endif
