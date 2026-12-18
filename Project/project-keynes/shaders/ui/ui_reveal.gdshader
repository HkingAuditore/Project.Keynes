shader_type canvas_item;

#ifdef PK_UI_PAGE
render_mode unshaded;
uniform float reveal : hint_range(0.0, 1.0) = 1.0;
uniform float page_height = 600.0;
uniform float page_top = 0.0;
uniform vec4 brass : source_color = vec4(0.88, 0.68, 0.34, 1.0);

varying float page_y;
#elif defined(PK_UI_INK)
render_mode unshaded;
uniform float bleed : hint_range(0.0, 1.2) = 1.0;
uniform float edge : hint_range(0.004, 0.2) = 0.045;
uniform vec2 direction = vec2(1.0, 0.15);
uniform vec4 rim_color : source_color = vec4(0.46, 0.16, 0.13, 1.0);
uniform float rim : hint_range(0.0, 0.6) = 0.18;
uniform float noise_scale = 6.0;
uniform float noise_amount : hint_range(0.0, 0.4) = 0.11;
uniform float seed = 0.0;
// 贴图（TextureRect）走 UV；自绘文字（Label 的字形四边形）UV 是图集坐标，
// 必须改用局部像素位置归一化，否则每个字各自从自己的左上角开始洇。
uniform vec2 bounds = vec2(0.0);
// 下沿化进纸里：在元素局部像素坐标里把 alpha 慢慢收掉。
// 用"化掉 alpha"而不是"盖一层纸色"——纸本身有纹理，盖上去会留一块平斑。
uniform float fade_from = 0.0;
uniform float fade_to = 0.0;

varying vec2 local_pos;
#include "res://shaders/include/ui_noise.gdshaderinc"

float value_noise(vec2 p) {
	return ui_noise(p, vec2(269.5, 183.3), 37.71, seed);
}

#else
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float x_min = -400.0;
uniform float x_max = 400.0;
uniform float softness = 48.0;
uniform vec4 lead_color : source_color = vec4(1.0, 0.86, 0.52, 1.0);

varying vec2 local_pos;
float hash11(float n) {
	return fract(sin(n * 78.233) * 43758.5453);
}

#endif

void vertex() {
#ifdef PK_UI_PAGE
	page_y = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).y;
#else
	local_pos = VERTEX;
#endif
}

// Fragment COLOR already includes the texture sample and vertex tint.
void fragment() {
#ifdef PK_UI_PAGE
	vec4 source = COLOR;
	float head = mix(-100.0, page_height + 100.0, reveal);
	float distance_to_head = head - (page_y - page_top);
	float exposure = smoothstep(-65.0, 25.0, distance_to_head);
	float normalized_head = distance_to_head / 32.0;
	float sheen = exp(-normalized_head * normalized_head) * sin(reveal * 3.14159265);
	source.rgb = mix(source.rgb, brass.rgb, sheen * 0.24);
	COLOR = vec4(source.rgb, source.a * exposure);
#elif defined(PK_UI_INK)
	vec4 src = COLOR;
	vec2 unit = (bounds.x > 0.0 && bounds.y > 0.0) ? clamp(local_pos / bounds, vec2(0.0), vec2(1.0)) : UV;
	vec2 dir = normalize(direction + vec2(1e-5));
	// 把点积归一化到 0..1，让 bleed 的语义在任意方向上都一致。
	float span = max(1e-4, dot(vec2(1.0), abs(dir)));
	float axis = dot(unit, dir) / span;
	float grain = value_noise(unit * noise_scale) - 0.5;
	float t = axis + grain * noise_amount;
	float alpha = 1.0 - smoothstep(bleed - edge, bleed + edge, t);
	// 湿边：前缘窄带混入朱红，宽度随 edge 变化。
	float band = ui_gaussian((t - bleed) / max(edge, 1e-3)) * rim;
	vec3 rgb = mix(src.rgb, rim_color.rgb, clamp(band, 0.0, 1.0));
	// 下沿羽化：沿 x 给一点起伏，收口不会是一条水平直线。
	float dissolve = 0.0;
	if (fade_to > fade_from + 1.0) {
		float wob = (value_noise(vec2(local_pos.x * 0.018, seed + 3.0)) - 0.5) * 26.0;
		dissolve = smoothstep(fade_from + wob, fade_to + wob, local_pos.y);
	}
	COLOR = vec4(rgb, src.a * alpha * (1.0 - dissolve));
#else
	float y = local_pos.y;
	float jitter = (hash11(floor(y / 3.0)) - 0.5) * softness * 0.7 + sin(y * 0.11) * softness * 0.3;
	float edge = mix(x_min - softness, x_max + softness, progress) + jitter;
	float mask = 1.0 - smoothstep(edge - softness, edge, local_pos.x);
	float lead = smoothstep(edge - softness * 1.6, edge - softness * 0.5, local_pos.x) * mask;
	vec4 c = COLOR;
	c.rgb += lead_color.rgb * lead * 0.65 * step(progress, 0.999);
	c.a *= mask;
	COLOR = c;
#endif
}
