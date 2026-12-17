shader_type canvas_item;
render_mode unshaded;

// All animation, fog and local lighting are evaluated on small sprite quads.
uniform sampler2DArray cells : filter_nearest, repeat_disable;
uniform int columns = 1;
uniform bool fog = false;
uniform float clock = 0.0;
uniform float radius = 22.0;
uniform vec2 wind = vec2(1.0, 0.18);
uniform vec2 world_origin;
uniform vec2 world_size;
uniform float wrap_period_x = 0.0;
uniform float wrap_origin_x = 0.0;
uniform vec3 fallback_light = vec3(1.0);
#define PK_WORLD_LIGHTING_FIELD
#include "res://shaders/include/world_lighting_field.gdshaderinc"
#include "res://shaders/include/surface_wind.gdshaderinc"

// Atlas artwork points east. Rotate the dorsal view along the orbit tangent.
vec2 orient(vec2 p, vec2 tangent) {
	vec2 d = normalize(tangent);
	return mat2(d, vec2(-d.y, d.x)) * p;
}

void vertex() {
	int kind = int(INSTANCE_CUSTOM.x);
	float seed = INSTANCE_CUSTOM.y;
	float member = INSTANCE_CUSTOM.z;
	int cell = int(INSTANCE_CUSTOM.w);
	vec2 center = MODEL_MATRIX[3].xy;
	vec2 p = VERTEX;
	float alpha = 1.0;
	vec3 tint = vec3(1.0);
	float phase = seed * TAU;
	ivec2 coord = ivec2(cell % columns, cell / columns);
	vec4 aux = texelFetch(cells, ivec3(coord, 2), 0);
	if (kind == 0 || kind == 8) {
		bool stack = kind == 8;
		float age = fract(clock * (0.19 + seed * 0.05) + seed + member * 0.25);
		vec2 drift = wind * (0.13 + age * 0.22) + vec2(0.030 * sin(clock * 1.7 + phase + age * 5.0), -0.13);
		if (pk_surface_wind_active()) {
			vec4 shared = pk_surface_wind(center);
			float activity = pk_surface_wind_activity(shared);
			float sway = 0.030 * activity * sin(surface_wind_time * 1.7 + phase + age * 5.0);
			drift = shared.xy * (0.16 + age * 0.26) + vec2(sway, -0.13);
		}
		p = p * (0.073 + age * 0.22) + age * drift;
		alpha = smoothstep(0.0, 0.15, age) * (1.0 - age) * (stack ? 0.75 : 0.64);
		tint = stack ? vec3(0.45, 0.42, 0.39) : vec3(1.0, 0.96, 0.89);
		kind = 0;
	} else if (kind == 1) {
		// A loose echelon: leave a wingspan between adjacent tracks at turns.
		float turn = seed < 0.5 ? -1.0 : 1.0;
		float a = phase + turn * (clock * (0.36 + seed * 0.24) - member * 0.41);
		// Ellipses differ by flock. A slow cross-track sway breaks the rigid formation.
		vec2 heading = vec2(cos(phase), sin(phase));
		float flap = sin(clock * (10.0 + member * 0.46) + member * 3.0);
		float glide = smoothstep(-0.3, 0.45, sin(a * 3.0 + member));
		kind = flap * glide < -0.18 ? 2 : 1;
		vec2 orbit = vec2(sin(a), cos(a));
		vec2 d = turn * vec2(0.55 * orbit.y, -0.32 * orbit.x);
		p.y *= 0.92 + 0.12 * glide * flap;
		p = orient(p, d) * (0.085 + seed * 0.025);
		tint = aux.g > 0.0 ? vec3(0.90, 0.93, 0.94) : vec3(0.43, 0.40, 0.36);
		p += vec2(0.55, 0.32) * orbit + vec2(0.0, 0.038 * sin(4.2 * member + 0.57 * clock));
		p = mat2(heading, vec2(-heading.y, heading.x)) * p;
	} else if (kind == 3 || kind == 4) {
		// Inshore crews slow to tend nets before moving off again.
		float t = clock * (0.16 + seed * 0.075) + phase;
		float linger = member > 0.0 ? 0.86 : 0.34;
		float a = t + linger * sin(t);
		vec2 orbit = vec2(sin(a), cos(a));
		vec2 d = vec2(orbit.y, -0.53 * orbit.x);
		// The wake begins behind the stern and shares the hull's position/heading.
		if (kind == 4) {
			p = p * 0.35 - vec2(0.066, 0.0);
			alpha = length(d) * (1.0 + linger * cos(t)) * 0.36;
		} else {
			p *= 0.235;
		}
		p = orient(p, d) + vec2(0.32, 0.17) * orbit;
		vec2 heading = vec2(cos(phase), sin(phase));
		p = mat2(heading, vec2(-heading.y, heading.x)) * p;
	} else if (kind >= 10) {
		// Ground anchors follow the existing plaza, road or yard axes. No pathfinding.
		float angle = member * TAU;
		vec2 axis = vec2(cos(angle), sin(angle));
		if (kind == 10) {
			float trip = fract(clock * (0.042 + 0.020 * seed) + seed);
			float dir = trip < 0.5 ? 1.0 : -1.0;
			float walk = fract(trip * 2.0);
			float stride = sin(clock * 9.0 + phase);
			p = p * 0.042 + vec2((walk - 0.5) * 0.32, 0.0025 * stride);
			p *= dir;
			alpha = smoothstep(0.0, 0.095, min(walk, 1.0 - walk));
		} else {
			p *= (kind == 11 || kind == 13) ? 0.092 : 0.068;
			tint = vec3(0.88 + seed * 0.12);
		}
		p = mat2(axis, vec2(-axis.y, axis.x)) * p;
		kind -= 5;
	}
	bool boat = kind == 3 || kind == 4;
	bool hidden = fog && aux.b < 0.5;
	if (boat && fog && member > 0.0) {
		int quay = int(member) - 1;
		hidden = hidden || texelFetch(cells, ivec3(quay % columns, quay / columns, 2), 0).b < 0.5;
	}
	if (hidden || (boat && (aux.g < 0.016 || aux.g > 0.62 || texelFetch(cells, ivec3(coord, 1), 0).a > 0.25))) {
		p = vec2(0.0);
	}
	VERTEX = p * radius;
	UV = (vec2(float(kind % 4), float(kind / 4)) + UV) / vec2(4.0, 3.0);
	vec3 light = fallback_light;
	if (world_lighting_active()) {
		light = max(sample_world_macro_irradiance((center - world_origin) / world_size), vec3(0.15));
	}
	COLOR = vec4(light * tint, alpha);
}
