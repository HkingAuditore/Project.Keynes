// Requires terrain_instance_lighting and the instance shadow material uniforms.
vec2 instance_shadow_shift(TerrainInstanceLight lighting, float size, float relative_height) {
	float height = size * shadow_height_ratio * relative_height;
	vec2 shift = -lighting.sun_dir.xy / max(lighting.sun_dir.z, 0.15) * height;
	float limit = size * shadow_max_length_ratio * relative_height;
	return shift * min(1.0, limit / max(length(shift), 0.001));
}

float instance_shadow_strength(TerrainInstanceLight lighting) {
	return shadow_strength * lighting.local_day * lighting.direct_visibility
		* smoothstep(0.0, 0.15, lighting.sun_dir.z)
		* (visual_quality >= 2 ? 1.0 : 0.0);
}

vec4 instance_shadow_color(vec2 uv, float opacity) {
	float radius = length((uv - vec2(0.5)) * 2.0);
	float coverage = 1.0 - smoothstep(1.0 - shadow_edge_softness, 1.0, radius);
	if (coverage * opacity < 0.003) {
		discard;
	}
	return vec4(shadow_color.rgb, coverage * opacity * shadow_color.a);
}
