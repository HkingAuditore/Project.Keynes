// Keep the original per-material hash constants so paper patterns remain stable.
float ui_hash(vec2 p, vec2 factors, float bias, float seed_offset) {
	p = fract(p * factors + seed_offset);
	p += dot(p, p + bias);
	return fract(p.x * p.y);
}

float ui_noise(vec2 p, vec2 factors, float bias, float seed_offset) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = ui_hash(i, factors, bias, seed_offset);
	float b = ui_hash(i + vec2(1.0, 0.0), factors, bias, seed_offset);
	float c = ui_hash(i + vec2(0.0, 1.0), factors, bias, seed_offset);
	float d = ui_hash(i + vec2(1.0), factors, bias, seed_offset);
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float ui_gaussian(float x) {
	return exp(-x * x);
}
