#[compute]
#version 450

// Pass 1: Jarl-style procedural 2D grass generator & atomicMax depth rasterizer.
// One 64-thread workgroup per 16x16 half-resolution screen tile.
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

layout(std430, set = 0, binding = 0) buffer AtomicBuf {
	uint pixels[];
} atomic_buf;

// World-space ecological grass field (bilinear filtered):
//   R = grass density (0 = water / desert / cliff / snow-buried)
//   G = grass height multiplier (0..1)
//   B = ecological hue blend (0 = lush green, 1 = golden/dry steppe)
//   A = vitality / frost-free factor (0..1)
layout(set = 0, binding = 1) uniform sampler2D grass_field_tex;

// Unified SurfaceWind 3-band RGBA8 texture (prev wind / curr wind / rotor).
layout(set = 0, binding = 2) uniform sampler2D surface_wind_tex;

layout(std140, set = 0, binding = 3) uniform GrassParams {
	vec4 cam_rect;        // xy = camera world min, zw = camera world size
	vec4 world_rect;      // xy = world_origin, zw = world_size
	vec4 wind_domain;     // xy = domain origin, zw = inv domain size
	vec4 wrap_and_wind;   // x = wrap_origin_x, y = wrap_period_x, z = wind_phase, w = wind_time
	vec4 out_and_flags;   // x = out_w, y = out_h, z = zoom_fade, w = wind_bound (0 or 1)
	vec4 blade_cfg;       // x = world_tile_size, y = max_blades_per_tile, z = blade_height_px, w = blade_width_px
	vec4 motion_cfg;      // x = wind_bend_px, y = sway_amp_px, z = density_scale, w = camera_zoom
} params;

uvec2 pcg2d(uvec2 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * 1664525u;
	v.y += v.x * 1664525u;
	v = v ^ (v >> 16u);
	v.x += v.y * 1664525u;
	v.y += v.x * 1664525u;
	v = v ^ (v >> 16u);
	return v;
}

vec2 wrap_world(vec2 wp) {
	float period = params.wrap_and_wind.y;
	if (period > 0.0001) {
		float origin_x = params.wrap_and_wind.x;
		wp.x = origin_x + mod(wp.x - origin_x, period);
	}
	return wp;
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

vec4 sample_wind(vec2 wp) {
	if (params.out_and_flags.w < 0.5) {
		return vec4(0.18, 0.06, 0.25, 0.25);
	}
	vec2 uv = (wp - params.wind_domain.xy) * params.wind_domain.zw;
	float tex_h = max(float(textureSize(surface_wind_tex, 0).y) / 3.0, 1.0);
	float margin = 0.5 / tex_h;
	float ly = clamp(uv.y, margin, 1.0 - margin);
	uv.y = ly / 3.0;
	vec4 a = textureLod(surface_wind_tex, uv, 0.0);
	vec4 b = textureLod(surface_wind_tex, uv + vec2(0.0, 1.0 / 3.0), 0.0);
	vec4 f = mix(a, b, params.wrap_and_wind.z);
	return vec4((f.rg * 255.0 - 128.0) / 127.0, f.ba);
}

void emit_pixel(ivec2 p, int out_w, int out_h, uint depth_y, float h_weight, uint var_byte, int thick) {
	if (p.y < 0 || p.y >= out_h) {
		return;
	}
	uint h_byte = uint(clamp(h_weight * 255.0, 1.0, 255.0));
	uint packed = (depth_y << 16u) | (h_byte << 8u) | (var_byte & 0xFFu);
	int half_t = thick / 2;
	for (int col = 0; col < thick; col++) {
		int px = p.x - half_t + col;
		if (px < 0 || px >= out_w) {
			continue;
		}
		uint idx = uint(px) + uint(p.y) * uint(out_w);
		atomicMax(atomic_buf.pixels[idx], packed);
	}
}

void main() {
	float zoom_fade = params.out_and_flags.z;
	if (zoom_fade <= 0.005) {
		return;
	}

	int out_w = int(params.out_and_flags.x + 0.5);
	int out_h = int(params.out_and_flags.y + 0.5);
	uint local_idx = gl_LocalInvocationID.x;

	// Screen tile covered by this workgroup (16x16 half-res pixels).
	vec2 tile_px_min = vec2(gl_WorkGroupID.xy * 16u);
	vec2 tile_px_max = min(tile_px_min + vec2(16.0), vec2(float(out_w), float(out_h)));
	if (tile_px_min.x >= float(out_w) || tile_px_min.y >= float(out_h)) {
		return;
	}

	vec2 px_to_world = params.cam_rect.zw / max(vec2(float(out_w), float(out_h)), vec2(1.0));
	vec2 world_to_px = vec2(float(out_w), float(out_h)) / max(params.cam_rect.zw, vec2(1e-4));

	// Expand slightly downward so tall biome/climate blades (up to 1.4x base) rooted below the tile reach in.
	float margin_world = max(params.blade_cfg.z * 1.45, 4.0) * px_to_world.y;
	vec2 w_min = params.cam_rect.xy + tile_px_min * px_to_world;
	vec2 w_max = params.cam_rect.xy + tile_px_max * px_to_world + vec2(0.0, margin_world);

	float wts = max(params.blade_cfg.x, 1.0);
	ivec2 wt_min = ivec2(floor(w_min / wts));
	ivec2 wt_max = ivec2(floor(w_max / wts));
	// Cap traversed world tiles per screen tile to bound work at lower zooms.
	int span_x = min(wt_max.x - wt_min.x + 1, 10);
	int span_y = min(wt_max.y - wt_min.y + 1, 10);
	int total_wt = span_x * span_y;
	int max_blades = clamp(int(params.blade_cfg.y + 0.5), 1, 48);
	int total_work = total_wt * max_blades;

	float t = params.wrap_and_wind.w;
	float base_h_px = params.blade_cfg.z * zoom_fade;
	int thick = clamp(int(round(params.blade_cfg.w)), 1, 3);

	for (int work_i = int(local_idx); work_i < total_work; work_i += 64) {
		int wt_i = work_i / max_blades;
		int blade_idx = work_i - wt_i * max_blades;
		int wx = wt_min.x + (wt_i % span_x);
		int wy = wt_min.y + (wt_i / span_x);

		// World-anchored deterministic PCG2D hash (sticks to ground as camera moves).
		uvec2 seed = pcg2d(uvec2(
			uint(wx + 100000) + uint(blade_idx) * 73856093u,
			uint(wy + 100000) + uint(blade_idx) * 19349663u
		));

		float jx = float(seed.x & 0xFFu) / 255.0;
		float jy = float((seed.x >> 8u) & 0xFFu) / 255.0;
		float h_rnd = float((seed.x >> 16u) & 0xFFu) / 255.0;
		float survive_rnd = float((seed.x >> 24u) & 0xFFu) / 255.0;
		uint var_byte = seed.y & 0xFFu;
		float phase = (float((seed.y >> 8u) & 0xFFu) / 255.0) * 6.2831853;
		float freq = 1.6 + (float((seed.y >> 16u) & 0xFFu) / 255.0) * 1.4;

		vec2 root_world = (vec2(float(wx), float(wy)) + vec2(jx, jy)) * wts;
		// Only let the owning screen tile process this root to prevent duplicate work across tiles.
		vec2 root_px_f = (root_world - params.cam_rect.xy) * world_to_px;
		if (root_px_f.x < tile_px_min.x || root_px_f.x >= tile_px_max.x
				|| root_px_f.y < tile_px_min.y || root_px_f.y >= tile_px_max.y + params.blade_cfg.z * 1.45) {
			continue;
		}

		vec2 wrapped_root = wrap_world(root_world);
		vec2 map_uv = (wrapped_root - params.world_rect.xy) / max(params.world_rect.zw, vec2(1e-4));
		if (map_uv.x < 0.0 || map_uv.x > 1.0 || map_uv.y < 0.0 || map_uv.y > 1.0) {
			continue;
		}

		vec4 gf = textureLod(grass_field_tex, map_uv, 0.0);
		float density = gf.r * params.motion_cfg.z * zoom_fade;
		if (density <= 0.02 || survive_rnd > density) {
			continue;
		}

		// gf.g encodes biome × climate height multiplier in [0..1.4] mapped to [0..1].
		float bio_h = gf.g * 1.4;
		// Two-scale world-space height noise: broad meadow undulations + organic tall/short wild tufts.
		float h_macro = value_noise(wrapped_root * 0.026 + vec2(5.1, 13.7));
		float h_tuft = value_noise(wrapped_root * 0.088 + vec2(27.3, 41.9));
		float h_noise = smoothstep(0.14, 0.86, h_macro * 0.58 + h_tuft * 0.42);
		float noise_h_mult = mix(0.45, 1.32, h_noise);

		float eff_h_mult = bio_h * noise_h_mult;
		float blade_h_f = base_h_px * eff_h_mult * mix(0.72, 1.18, h_rnd);
		int blade_h = clamp(int(round(blade_h_f)), 2, 34);

		// Sample unified SurfaceWind for macro direction & speed only (smooth, no high-freq jitter).
		vec4 ws = sample_wind(wrapped_root);
		vec2 wv = ws.xy;
		float wmag = length(wv);
		// Taller biome/climate/tuft blades bend more dramatically in wind; short grass stays stiffer.
		float height_bend_scale = clamp(eff_h_mult, 0.30, 1.45);
		float max_bend = params.motion_cfg.x * zoom_fade * height_bend_scale;
		vec2 wdir = (wmag > 1e-4) ? (wv / wmag) : vec2(0.86, 0.50);

		// Layered rolling meadow waves (Ghost of Tsushima / BotW style):
		// Fixed smooth travel axis with gentle organic wavefront curvature so 4-6 distinct parallel
		// wave bands glide continuously across the screen without breaking into jitter.
		const vec2 wave_fwd = vec2(0.866, 0.500);
		const vec2 wave_side = vec2(-0.500, 0.866);
		float along = dot(wrapped_root, wave_fwd);
		float across = dot(wrapped_root, wave_side);
		// Gentle organic bend along each wavefront so bands feel like real air currents, not straight rulers.
		float front_warp = sin(across * 0.012 + along * 0.004) * 1.35
			+ sin(across * 0.025 - t * 0.22) * 0.55;
		// Primary layered rolling waves (~92 world-unit wavelength, steady forward drift)
		float ph1 = along * 0.068 + front_warp - t * 2.15;
		float crest1 = pow(0.5 + 0.5 * sin(ph1), 2.1);
		// Secondary wider swell travelling in the same direction (adds natural group rhythm)
		float ph2 = along * 0.031 + front_warp * 0.65 - t * 1.15;
		float crest2 = pow(0.5 + 0.5 * sin(ph2), 1.8);
		float gust_wave = clamp(0.10 + crest1 * 0.72 + crest2 * 0.30, 0.08, 1.12);

		float wind_strength_n = mix(0.68, 1.0, clamp(wmag * 1.4, 0.0, 1.0));
		// Blend push direction smoothly between local wind and wave propagation axis
		vec2 push_dir = normalize(mix(wave_fwd, wdir, 0.45));
		float bend_mag = max_bend * wind_strength_n * gust_wave;

		// Very gentle, slow per-blade breathing so blades stay silky instead of pixel-jittering
		float slow_sway = sin(t * (0.75 + freq * 0.22) + phase * 0.25 + ph1 * 0.35);
		float sway = slow_sway * params.motion_cfg.y * height_bend_scale * (0.20 + 0.60 * crest1);

		// Natural lean + smooth layered rolling wave push
		float natural_lean = (float((seed.y >> 24u) & 0xFFu) / 255.0 - 0.5) * 1.8;
		vec2 total_disp = push_dir * (bend_mag + sway) + vec2(natural_lean, 0.0);

		ivec2 base_px = ivec2(round(root_px_f));
		uint depth_y = uint(clamp(base_px.y + 32, 1, 65534));

		ivec2 prev_p = base_px;
		float prev_h = 0.0;
		for (int row = 0; row < blade_h; row++) {
			float hw = float(row) / float(max(blade_h - 1, 1));
			if (hw > 0.96) {
				continue;
			}
			float hw_cu = hw * hw * hw;
			ivec2 p = ivec2(
				base_px.x + int(round(total_disp.x * hw_cu)),
				base_px.y - row + int(round(total_disp.y * hw_cu * 0.45))
			);
			if (row == 0) {
				emit_pixel(p, out_w, out_h, depth_y, hw, var_byte, thick);
			} else {
				// Bresenham bridging keeps strongly bent blades continuous under gusts.
				ivec2 dseg = p - prev_p;
				int steps = max(max(abs(dseg.x), abs(dseg.y)), 1);
				for (int s = 1; s <= steps; s++) {
					float a = float(s) / float(steps);
					ivec2 q = prev_p + ivec2(round(vec2(dseg) * a));
					emit_pixel(q, out_w, out_h, depth_y, mix(prev_h, hw, a), var_byte, thick);
				}
			}
			prev_p = p;
			prev_h = hw;
		}
	}
}
