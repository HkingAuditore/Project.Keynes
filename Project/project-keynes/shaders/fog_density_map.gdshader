shader_type canvas_item;
render_mode unshaded, blend_disabled;

// Pass 1 (Packed Layered Volumetric Cloud):
// Packs 4 vertical cloud optical-depth layers (L0 top -> L3 bottom) into an RGBA8
// tileable density map, encoded as tau / FOG_TAU_MAX (FOG_TAU_MAX = 6.0).
// Runs at 512x512 on a low-frequency tick (10 Hz); bulk wind drift happens per-frame
// in fog_of_war.gdshader so camera pan/zoom never triggers Pass 1 redraws.

const float FOG_TAU_MAX = 6.0;

uniform sampler2D fog_cloud_base : filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_cloud_erosion : filter_linear_mipmap, repeat_enable;

uniform float cloud_time = 0.0;
uniform float phase_offset = 0.0;
uniform float macro_tiling = 1.0;
uniform float mid_tiling = 2.0;
uniform float mid_blend = 0.24;
uniform float warp_tiling = 1.0;
uniform float warp_strength = 0.048;
uniform float warp_speed = 1.0;
uniform float shape_speed = 1.0;
uniform float erosion_tiling = 2.0;
uniform float erosion_strength = 0.24;
uniform float erosion_speed = 1.0;
uniform float coverage_bias = 0.0;
uniform float density_gain = 1.25;
uniform float layer_extinction = 2.50;
uniform float cloud_softness = 0.55;

// Seamless fractional tiling on a [0,1]^2 periodic render target:
// - Integer scales >= 1 take a single tap (already periodic).
// - Fractional or sub-1.0 scales (e.g. 0.1..12.0) crossfade 4 half-period shifted
//   windows with C1-continuous sin^2/cos^2 weights, guaranteeing zero edge seams.
// - Uses textureGrad with continuous pre-fract derivatives so mipmap selection
//   never spikes to 1x1 mip along the fract(uv + 0.5) wrap lines.
vec4 sample_seamless(sampler2D tex, vec2 uv, float scale, vec2 phase) {
	float s = max(scale, 0.05);
	vec2 dx = dFdx(uv) * s;
	vec2 dy = dFdy(uv) * s;
	if (s >= 0.999 && abs(s - round(s)) < 0.002) {
		return textureGrad(tex, uv * round(s) + phase, dx, dy);
	}
	vec2 u0 = fract(uv);
	vec2 u1 = fract(uv + vec2(0.5));
	vec2 w = sin(u0 * PI);
	w *= w; // sin^2(pi*u): 0 at edges 0 & 1, 1 at center 0.5, C1 smooth.
	vec4 c00 = textureGrad(tex, u0 * s + phase, dx, dy);
	vec4 c10 = textureGrad(tex, vec2(u1.x, u0.y) * s + phase + vec2(0.37, 0.0), dx, dy);
	vec4 c01 = textureGrad(tex, vec2(u0.x, u1.y) * s + phase + vec2(0.0, 0.61), dx, dy);
	vec4 c11 = textureGrad(tex, u1 * s + phase + vec2(0.37, 0.61), dx, dy);
	vec4 cx0 = mix(c10, c00, w.x);
	vec4 cx1 = mix(c11, c01, w.x);
	return mix(cx1, cx0, w.y);
}

void fragment() {
	vec2 uv = UV;
	float t = cloud_time + phase_offset;

	// Internal evolution only (bulk wind translation is applied per-frame in Pass 2).
	vec2 warp_phase = vec2(t * 0.032, -t * 0.025) * warp_speed;
	vec2 shape_phase = vec2(t * 0.018, t * 0.014) * shape_speed;
	vec2 detail_phase = vec2(-t * 0.042, t * 0.034) * shape_speed;
	vec2 erosion_phase = vec2(t * 0.055, -t * 0.040) * erosion_speed;

	vec2 warp = sample_seamless(fog_cloud_base, uv, warp_tiling, warp_phase).ba * 2.0 - vec2(1.0);
	vec2 p = uv + warp * warp_strength;

	float macro_shape = sample_seamless(fog_cloud_base, p, macro_tiling, shape_phase).r;
	float mid_billow = sample_seamless(fog_cloud_base, p, mid_tiling, detail_phase).g;
	float combined_shape = mix(macro_shape, mid_billow, clamp(mid_blend, 0.0, 1.0)) + coverage_bias;

	// 4 vertically correlated 3D Worley erosion slices (R=L0 top .. A=L3 bottom).
	vec4 erosion = sample_seamless(fog_cloud_erosion, p, erosion_tiling, erosion_phase);

	// Top layers have higher thresholds to carve puffy towering cumulus tops;
	// bottom layer stays broader and gently undulating to avoid flat clipped holes.
	vec4 layer_threshold = vec4(0.32, 0.18, 0.04, -0.14);
	vec4 height_profile = vec4(0.60, 0.92, 1.00, 0.74);
	// Stronger erosion on upper layers for soft wispy cumulus edges.
	vec4 layer_erosion_scale = vec4(1.05, 0.90, 0.75, 0.50);

	vec4 raw_d = (vec4(combined_shape) - layer_threshold - erosion * (erosion_strength * layer_erosion_scale)) * density_gain;
	vec4 lin_d = clamp(raw_d, vec4(0.0), vec4(1.0));
	// Smooth cubic ramp softens hard density cutoffs so cumulus edges read puffy rather than chiseled.
	vec4 soft_d = smoothstep(vec4(-0.18 * cloud_softness), vec4(1.0 + 0.35 * cloud_softness), raw_d);
	vec4 d = mix(lin_d, soft_d, clamp(cloud_softness, 0.0, 1.0)) * height_profile;

	vec4 tau = d * layer_extinction;
	COLOR = clamp(tau / FOG_TAU_MAX, vec4(0.0), vec4(1.0));
}
