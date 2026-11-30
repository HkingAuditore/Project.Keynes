shader_type canvas_item;
render_mode unshaded, blend_mul;

uniform sampler2D cloud_shadow_tex : filter_linear, repeat_disable;
// Strength is an artist gain before soft compression. It has no artificial
// upper slider limit. Zero disables the effect, larger values make dense
// clouds converge smoothly toward the soft maximum.
uniform float cloud_shadow_strength = 0.8;
// These two uniforms are authoring controls shared with the direct-light
// terrain shaders. The composite pass keeps them available in the material
// asset so Material Studio has one source of truth for both paths.
uniform float cloud_shadow_ambient_weight : hint_range(0.0, 1.0, 0.01) = 0.97;
uniform float cloud_shadow_water_scale : hint_range(0.0, 1.0, 0.01) = 0.97;
uniform float night_visibility = 1.0;
uniform vec2 drift_uv = vec2(0.0);
uniform bool wrap_x_enabled = false;
uniform float wrap_origin_uv = 0.0;
uniform float wrap_period_uv = 1.0;

// 整屏乘法路径的软压缩上限与增益折算：
// 1. blend_mul 作用在已经 Tonemap + linear_to_srgb 之后的最终画面上，会连同
//    环境光/天光一起压暗，sRGB 乘法在物理亮度上呈 ~2.2 次方放大；
// 2. 共用的 cloud_shadow_strength（如 3.0）是按线性直射路径（SOFT_MAX=0.85）标定的，
//    直接喂给低上限软膝会把薄云和中等云全部顶到饱和平台，表现为又重又平的脏斑。
// 通过独立增益折算与更克制的上限，让 composite 路径保留云心内部层次，且不把深海压黑。
const float CLOUD_SHADOW_COMPOSITE_MAX = 0.32;
const float CLOUD_SHADOW_COMPOSITE_GAIN = 0.28;
// 真实云影主要遮挡暖色直射光、保留偏蓝天光；R/G 衰减略强于 B，消除纯灰乘法带来的发泥脏感。
const vec3 CLOUD_SHADOW_COMPOSITE_WEIGHTS = vec3(1.06, 1.00, 0.88);

void fragment() {
	vec2 uv = UV + drift_uv;
	if (wrap_x_enabled && wrap_period_uv > 0.0001) {
		uv.x = wrap_origin_uv + mod(uv.x - wrap_origin_uv, wrap_period_uv);
	} else {
		uv.x = clamp(uv.x, 0.0, 1.0);
	}
	uv.y = clamp(uv.y, 0.0, 1.0);
	float cloud = texture(cloud_shadow_tex, uv).r;
	// 云影应当读作"光线被挡了一层"，不是"贴了块黑纸"。
	// 指数软膝保持单调性（云心越厚仍越暗），但避免低分辨率模糊边缘与高 strength 过早饱和。
	float raw = cloud * max(cloud_shadow_strength, 0.0) * CLOUD_SHADOW_COMPOSITE_GAIN
		* clamp(night_visibility, 0.0, 1.0);
	float shade = CLOUD_SHADOW_COMPOSITE_MAX
		* (1.0 - exp(-raw / CLOUD_SHADOW_COMPOSITE_MAX));
	vec3 tint = clamp(vec3(1.0) - CLOUD_SHADOW_COMPOSITE_WEIGHTS * shade, vec3(0.0), vec3(1.0));
	COLOR = vec4(tint, 1.0);
}
