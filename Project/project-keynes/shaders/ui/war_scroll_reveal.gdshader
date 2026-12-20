shader_type canvas_item;

// Full-width torn-paper scroll reveal shader for WarDeclarationBanner.
// mode = 0: Defender ("被宣战") — organic center-outward rip/tear reveal with
//           a brief cinnabar-ink flash along the tearing front.
// mode = 1: Attacker ("主动宣战") — left-to-right paper scroll unfurl reveal.

uniform float progress : hint_range(0.0, 1.0) = 1.0;
uniform int mode = 0;
uniform float tear_glow : hint_range(0.0, 1.0) = 0.0;

varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void fragment() {
	vec4 paper = texture(TEXTURE, UV);
	// Coarse + fine fibrous paper tear noise
	float coarse = value_noise(vec2(UV.x * 16.0, UV.y * 28.0));
	float fine = value_noise(vec2(UV.x * 90.0, UV.y * 120.0));
	float jagged = (coarse - 0.5) * 0.055 + (fine - 0.5) * 0.018;

	float dist = 0.0;
	if (mode == 0) {
		// Defender: center-outward horizontal rip with slight diagonal bias
		float center_bias = abs(UV.x - 0.5) * 2.0 + (UV.y - 0.5) * 0.14;
		dist = center_bias + jagged;
	} else {
		// Attacker: left-to-right scroll unfurl
		dist = UV.x + jagged;
	}

	float p = clamp(progress, 0.0, 1.0);
	float edge = smoothstep(p - 0.025, p + 0.02, dist);
	float mask = 1.0 - edge;

	// When progress is essentially complete, guarantee 100% crisp full banner
	if (p >= 0.995) {
		mask = 1.0;
	}

	// Brief cinnabar-red ink highlight right at the moving tear edge
	float rim = exp(-pow((dist - p) * 22.0, 2.0)) * tear_glow * step(0.01, p) * step(p, 0.995);
	vec3 ink_red = vec3(0.68, 0.18, 0.13);
	vec3 rgb = mix(paper.rgb, ink_red, clamp(rim * 0.72, 0.0, 0.72));

	COLOR = vec4(rgb, paper.a * mask) * v_modulate;
}
