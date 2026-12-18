shader_type canvas_item;
render_mode unshaded;

#ifdef PK_UI_VEIL
uniform vec4 paper_color : source_color = vec4(0.965, 0.925, 0.835, 1.0);
// 0 = 页眉（不透明在上）；1 = 页脚（不透明在下）。
uniform float flip : hint_range(0.0, 1.0) = 0.0;

// 撕口蒙版：只取 A 通道做轮廓裁切。mask_uv_rect 是本节点在蒙版里的子矩形
// （xy = 原点，zw = 缩放），但**只用 x / z** —— 纵向固定在 mask_v。
//
// 为什么纵向不能跟着算：蒙版烘的是四边撕开的纸，上下各有一段（CAP_FAR 行）
// 完全是纸外，A = 0。而页眉页脚是钉在屏幕上下沿的浮层，它们要的从来只是
// "这一列是不是纸"（横向轮廓），不是"这个高度是不是纸"。按 rect 缩放纵向
// 会一头扎进纸外区，整条遮罩直接变透明，正文就从页眉下面直着穿过去。
// 取蒙版正中那一行（永远在纸内）才是这句话的准确翻译。
uniform sampler2D paper_mask_tex : filter_linear, repeat_disable;
uniform float has_mask : hint_range(0.0, 1.0) = 0.0;
uniform vec4 mask_uv_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float mask_v : hint_range(0.0, 1.0) = 0.5;

#elif defined(PK_UI_SEAL)
uniform float press : hint_range(0.0, 1.0) = 1.0;
uniform vec4 ink : source_color = vec4(0.46, 0.16, 0.13, 1.0);
uniform float grit : hint_range(0.0, 1.0) = 0.55;
uniform float glint = -1.0;
uniform float density : hint_range(0.2, 1.0) = 0.92;
uniform float ring : hint_range(0.0, 1.0) = 0.0;
uniform float seed = 0.0;

#include "res://shaders/include/ui_noise.gdshaderinc"

float value_noise(vec2 p) {
	return ui_noise(p, vec2(143.13, 271.79), 61.37, seed);
}

#elif defined(PK_UI_WASH)
uniform float seed = 0.0;
uniform vec4 paper_color : source_color = vec4(0.965, 0.925, 0.835, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.62;
uniform float feather : hint_range(0.02, 0.8) = 0.34;
uniform float edge_taper : hint_range(0.0, 0.4) = 0.08;
// 0 = 右缘羽化（文字在左，插画在右）；1 = 下缘羽化（插画在上，正文在其下）。
uniform int axis = 0;
// 翻转：让雾"上浓下透"，给版画压一层暖调而不在下沿留一块平斑。
uniform float flip : hint_range(0.0, 1.0) = 0.0;

#include "res://shaders/include/ui_noise.gdshaderinc"

float value_noise(vec2 p) {
	return ui_noise(p, vec2(127.11, 311.7), 19.19, seed);
}

#else
#include "res://shaders/include/ui_noise.gdshaderinc"
uniform float grain : hint_range(0.0, 0.1) = 0.028;
uniform float vignette : hint_range(0.0, 0.3) = 0.10;
uniform vec4 shade_color : source_color = vec4(0.30, 0.21, 0.11, 1.0);
uniform float seed = 0.0;

#endif

void fragment() {
#ifdef PK_UI_VEIL
	float t = mix(UV.y, 1.0 - UV.y, step(0.5, flip));
	// 页码和操作按钮下方保持实色，正文只在靠近版心的边缘淡出。
	float alpha = 1.0 - smoothstep(0.76, 1.0, t);
	// 无条件采样：未绑定 sampler 时拿到白图，has_mask = 0 时靠 mix 忽略它。
	vec4 tear_mask = texture(paper_mask_tex,
		vec2(mask_uv_rect.x + UV.x * mask_uv_rect.z, mask_v));
	alpha *= mix(1.0, tear_mask.a, step(0.5, has_mask));
	COLOR = vec4(paper_color.rgb, alpha * COLOR.a);
#elif defined(PK_UI_SEAL)
	vec4 src = texture(TEXTURE, UV);
	// 干墨：两层不同频率的噪声相乘，形成断续的墨粒而不是均匀斑点。
	float dry = value_noise(UV * 68.0) * 0.6 + value_noise(UV * 210.0) * 0.4;
	float coverage = mix(1.0, 0.55 + 0.85 * dry, grit);
	// 压印前缘：press 从 0 到 1 时，先从边缘往里吃墨。
	float bias = mix(0.0, 1.0, smoothstep(0.0, 0.35, press));
	float mask = smoothstep(0.26, 0.60, src.a) * coverage * press * mix(0.82, 1.0, bias);
	// The generated rosette already carries its final paper, pigment and foil
	// colours. Grit should break up the stamped edge, not recolour the sprite.
	vec3 rgb = src.rgb;
	// 斜向掠光
	float sweep = 1.0 - smoothstep(0.0, 0.13, abs(UV.x + UV.y * 0.28 - glint));
	rgb = mix(rgb, vec3(0.97, 0.84, 0.52), sweep * 0.34 * step(0.0, glint));
	// 落印冲击环：一圈很淡的墨晕向外散开
	float r = length(UV - 0.5);
	float halo = (1.0 - smoothstep(0.0, 0.03, abs(r - mix(0.28, 0.62, ring)))) * (1.0 - ring);
	rgb = mix(rgb, ink.rgb * 1.5, halo * 0.28);
	COLOR = vec4(rgb, src.a * mask * density * COLOR.a);
#elif defined(PK_UI_WASH)
	// Orient the same feather and taper across the right or lower edge.
	float vertical = float(axis == 1);
	vec2 oriented = mix(UV, UV.yx, vertical);
	vec2 frequency = mix(vec2(4.0, 2.6), vec2(2.6, 4.0), vertical);
	float wobble = (value_noise(UV * frequency) - 0.5) * mix(0.12, 0.10, vertical);
	float fade = smoothstep(1.0 - feather, 1.0, oriented.x + wobble);
	float taper = smoothstep(0.0, edge_taper, oriented.y)
		* (1.0 - smoothstep(1.0 - edge_taper, 1.0, oriented.y));
	float alpha = mix(1.0 - fade, fade, vertical) * mix(0.55, 1.0, taper);
	alpha = mix(alpha, 1.0 - alpha, flip);
	COLOR = vec4(paper_color.rgb, paper_color.a * alpha * strength * COLOR.a);
#else
	vec2 px = floor(FRAGCOORD.xy);
	float n = ui_hash(px, vec2(233.34, 851.73), 23.45, seed) - 0.5;
	vec2 edge = UV - 0.5;
	float v = smoothstep(0.56, 1.08, length(edge * vec2(1.0, 1.12)));
	float alpha = clamp(abs(n) * grain * 2.0 + v * vignette, 0.0, 0.24);
	COLOR = vec4(shade_color.rgb, alpha * COLOR.a);
#endif
}
