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
uniform float warp_strength = 0.048;
uniform float erosion_strength = 0.24;
uniform float density_gain = 1.25;
uniform float layer_extinction = 2.50;
uniform float cloud_softness = 0.55;

void fragment() {
	vec2 uv = UV;

	// Internal evolution only (bulk wind translation is applied per-frame in Pass 2).
	vec2 warp_phase = vec2(cloud_time * 0.032, -cloud_time * 0.025);
	vec2 shape_phase = vec2(cloud_time * 0.018, cloud_time * 0.014);
	vec2 detail_phase = vec2(-cloud_time * 0.042, cloud_time * 0.034);
	vec2 erosion_phase = vec2(cloud_time * 0.055, -cloud_time * 0.040);

	vec2 warp = texture(fog_cloud_base, uv + warp_phase).ba * 2.0 - vec2(1.0);
	vec2 p = uv + warp * warp_strength;

	float macro_shape = texture(fog_cloud_base, p + shape_phase).r;
	float mid_billow = texture(fog_cloud_base, p * 2.0 + detail_phase).g;
	float combined_shape = mix(macro_shape, mid_billow, 0.24);

	// 4 vertically correlated 3D Worley erosion slices (R=L0 top .. A=L3 bottom).
	vec4 erosion = texture(fog_cloud_erosion, p * 2.0 + erosion_phase);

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
