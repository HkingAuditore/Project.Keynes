#[compute]
#version 450

// Pass 2: Unpack atomicMax buffer, shade with ecological palette + shared
// WorldLightingField + CloudShadowField, and perform Jarl-style 4-neighbor AA.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(std430, set = 0, binding = 0) readonly buffer AtomicBuf {
	uint pixels[];
} atomic_buf;

layout(set = 0, binding = 1) uniform sampler2D grass_field_tex;
layout(set = 0, binding = 2) uniform sampler2D world_lighting_tex;
layout(set = 0, binding = 3) uniform sampler2D cloud_shadow_tex;
layout(rgba8, set = 0, binding = 4) uniform writeonly image2D out_image;

layout(std140, set = 0, binding = 5) uniform UnpackParams {
	vec4 cam_rect;       // xy = camera world min, zw = camera world size
	vec4 world_rect;     // xy = world_origin, zw = world_size
	vec4 wrap_and_light; // x = wrap_origin_x, y = wrap_period_x, z = world_lighting_bound, w = radiance_scale
	vec4 cloud_cfg;      // x = cloud_bound, y = cloud_strength, z = wrap_origin_uv, w = wrap_period_uv
	vec4 out_and_shade;  // x = out_w, y = out_h, z = zoom_fade, w = tod_exposure
	vec4 color_cfg;      // x = brightness_gain, y = saturation_gain, z = tip_warm_shift, w = patch_contrast
	vec4 alpha_cfg;      // x = root_alpha, y = tip_alpha, z = min_light_floor, w = aa_strength
	vec4 sun_cfg;        // xyz = tod_sun_dir, w = sun_sss_strength
	vec4 detail_cfg;     // x = root_ao_strength, y = wind_time, z = 0, w = 0
} params;

layout(set = 0, binding = 6) uniform sampler2D grass_color_tex;
layout(set = 0, binding = 7) uniform sampler2D terrain_normal_tex;

vec2 wrap_world(vec2 wp) {
	float period = params.wrap_and_light.y;
	if (period > 0.0001) {
		float origin_x = params.wrap_and_light.x;
		wp.x = origin_x + mod(wp.x - origin_x, period);
	}
	return wp;
}

uint read_buf(ivec2 p, int w, int h) {
	if (p.x < 0 || p.x >= w || p.y < 0 || p.y >= h) {
		return 0u;
	}
	return atomic_buf.pixels[uint(p.x) + uint(p.y) * uint(w)];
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

vec3 shade_grass_pixel(vec2 map_uv, vec2 uv_screen, vec2 wp, float h_weight, float variation, float coverage) {
	// 1) World-anchored ecological sRGB albedo (zero screen-space lag), frost-blended near snow edges.
	vec4 field = textureLod(grass_field_tex, map_uv, 0.0);
	float grass_density = field.r;
	float snow_free = field.a;
	vec3 base_srgb = textureLod(grass_color_tex, map_uv, 0.0).rgb;
	base_srgb = mix(vec3(0.72, 0.70, 0.60), base_srgb, smoothstep(0.15, 0.85, snow_free));

	// 2) Multi-scale meadow mottling & patch variation (rich deep-green hollows vs sunlit golden tufts)
	float macro_patch = smoothstep(0.20, 0.80, value_noise(wp * 0.022));
	float mid_patch = smoothstep(0.18, 0.82, value_noise(wp * 0.068 + vec2(11.7, 23.4)));
	float fine_patch = value_noise(wp * 0.19 + vec2(37.1, 9.7));
	float pc = params.color_cfg.w;
	vec3 warm_patch = base_srgb * vec3(1.24, 1.12, 0.68);
	vec3 cool_patch = base_srgb * vec3(0.74, 0.98, 0.88);
	vec3 patch_col = mix(cool_patch, warm_patch, macro_patch * 0.65 + mid_patch * 0.35);
	base_srgb = mix(base_srgb, patch_col, clamp(pc, 0.0, 1.0));
	// Extra mottling contrast when patch_contrast > 1.0
	float extra_pc = max(pc - 1.0, 0.0);
	float mottle_luma = mix(0.76, 1.26, mid_patch * 0.65 + fine_patch * 0.35);
	base_srgb *= mix(1.0, mottle_luma, clamp(pc * 0.65 + extra_pc * 0.65, 0.0, 1.35));

	// 3) Per-blade hue & brightness variation (young yellow-green tips vs deeper blades + occasional dry straw)
	float dry_blade = smoothstep(0.76, 0.98, variation);
	vec3 straw_tint = mix(base_srgb, vec3(0.80, 0.68, 0.34), dry_blade * 0.62);
	float hue_jitter = (variation - 0.5) * 0.20;
	vec3 blade_srgb = vec3(
		straw_tint.r + hue_jitter * 0.65,
		straw_tint.g + hue_jitter * 0.25,
		straw_tint.b - hue_jitter * 0.45
	);

	// 4) Clean root-to-tip vertical AO & darkening gradient (concave curve so the shadowed lower-mid
	//    blade stays clearly visible even when root_alpha is soft; no clump contact AO).
	float ao_str = clamp(params.detail_cfg.x, 0.0, 1.0);
	float h_clamped = clamp(h_weight, 0.0, 1.0);
	float ao_curve = pow(h_clamped, 1.45);
	float root_ao = mix(1.0 - ao_str * 0.86, 1.0, ao_curve);

	// Root-to-tip brightness, cool shadow tint near base & sunlit warm tip shift
	float brightness = mix(0.78, 1.30, h_clamped) * root_ao * params.color_cfg.x;
	float tip_warm = pow(h_clamped, 1.15) * params.color_cfg.z;
	vec3 shadow_tinted = mix(blade_srgb * vec3(0.78, 0.90, 0.95), blade_srgb, ao_curve);
	vec3 shifted_srgb = clamp(vec3(
		shadow_tinted.r + tip_warm,
		shadow_tinted.g + tip_warm * 0.60,
		shadow_tinted.b - tip_warm * 0.32
	) * brightness, vec3(0.0), vec3(1.0));

	// Saturation control
	float luma = dot(shifted_srgb, vec3(0.299, 0.587, 0.114));
	shifted_srgb = clamp(mix(vec3(luma), shifted_srgb, params.color_cfg.y), vec3(0.0), vec3(1.0));

	// 5) Fine directional lighting: virtual bent blade normal + Wrap Lambert + sunlit SSS + rolling wave sheen
	vec3 sun_dir = params.sun_cfg.xyz;
	float sun_len = length(sun_dir);
	sun_dir = sun_len > 0.001 ? (sun_dir / sun_len) : normalize(vec3(0.45, -0.35, 0.82));
	float sun_elev = clamp(sun_dir.z, 0.0, 1.0);

	float wt = params.detail_cfg.y;
	// Exact same layered rolling meadow wave as grass_generate.glsl so bright sunlit wave bands
	// glide in 1:1 lockstep with physical blade bending.
	const vec2 wave_fwd = vec2(0.866, 0.500);
	const vec2 wave_side = vec2(-0.500, 0.866);
	float along = dot(wp, wave_fwd);
	float across = dot(wp, wave_side);
	float front_warp = sin(across * 0.012 + along * 0.004) * 1.35
		+ sin(across * 0.025 - wt * 0.22) * 0.55;
	float ph1 = along * 0.068 + front_warp - wt * 2.15;
	float crest1 = pow(0.5 + 0.5 * sin(ph1), 2.1);
	float ph2 = along * 0.031 + front_warp * 0.65 - wt * 1.15;
	float crest2 = pow(0.5 + 0.5 * sin(ph2), 1.8);
	float wave_crest = clamp(crest1 * 0.78 + crest2 * 0.32, 0.0, 1.0);

	// 5) Fine directional lighting: terrain slope normal + curved blade normal + cross-section curvature
	vec2 terrain_xy = textureLod(terrain_normal_tex, map_uv, 0.0).rg * 2.0 - 1.0;
	vec3 terrain_n = normalize(vec3(terrain_xy, sqrt(max(1.0 - dot(terrain_xy, terrain_xy), 0.16))));

	float blade_ang = variation * 6.2831853;
	vec2 blade_dir = vec2(cos(blade_ang), sin(blade_ang));
	vec2 blade_perp = vec2(-blade_dir.y, blade_dir.x);
	// Subtle cross-section curvature across each blade's width (midrib rounding)
	float cross_curve = sin(dot(wp, blade_perp) * 4.5 + variation * 12.566) * 0.18;
	vec2 blade_tilt_xy = blade_dir * (0.28 * h_weight)
		+ blade_perp * (cross_curve * (0.35 + 0.65 * h_weight))
		+ wave_fwd * (0.52 * wave_crest * h_weight);

	// Blend macro terrain slope normal with local bent blade normal so hill slopes match ground shading
	vec3 blade_n = normalize(vec3(
		terrain_xy * 0.90 + blade_tilt_xy * terrain_n.z,
		mix(0.62, 1.0, h_weight) * terrain_n.z
	));

	float ndotl = dot(blade_n, sun_dir);
	float wrap_diff = clamp((ndotl + 0.42) / 1.42, 0.0, 1.0);
	float terrain_sun_vis = clamp((dot(terrain_n, sun_dir) + 0.30) / 1.30, 0.0, 1.0);
	// Clear light/dark contrast between upright trough grass and wind-swept gleaming wave crests
	float wave_luma = mix(0.86, 1.24, wave_crest * mix(0.35, 1.0, h_weight));
	float dir_light = mix(0.68, 1.28, wrap_diff * sun_elev + (1.0 - sun_elev) * 0.35) * wave_luma;

	// Convert sRGB albedo to linear before multiplying linear WorldLightingField irradiance.
	vec3 col_lin = pow(shifted_srgb, vec3(2.2)) * dir_light;

	// Sunlit subsurface translucency (modulated by terrain sun exposure so shaded slopes stay grounded)
	float sss_str = params.sun_cfg.w;
	float sss_gate = sun_elev * mix(0.30, 1.0, terrain_sun_vis);
	float sss_mask = pow(h_weight, 1.75) * sss_gate * sss_str;
	float wave_sheen = pow(wave_crest, 1.75) * mix(0.25, 1.0, h_weight) * mix(0.30, 1.0, sss_gate) * (0.28 + 0.42 * sss_str);
	vec3 sss_col = vec3(0.42, 0.56, 0.14) * sss_mask + vec3(0.36, 0.44, 0.22) * wave_sheen;

	float cloud_vis = 1.0;
	if (params.cloud_cfg.x > 0.5) {
		vec2 cuv = map_uv;
		if (params.cloud_cfg.w > 0.0001) {
			cuv.x = params.cloud_cfg.z + mod(cuv.x - params.cloud_cfg.z, params.cloud_cfg.w);
		}
		float raw_c = textureLod(cloud_shadow_tex, clamp(cuv, vec2(0.0), vec2(1.0)), 0.0).r * params.cloud_cfg.y;
		float c_amt = 0.85 * (1.0 - exp(-raw_c / 0.85));
		cloud_vis = 1.0 - c_amt * 0.62;
	}

	if (params.wrap_and_light.z > 0.5) {
		vec3 macro_irr = textureLod(world_lighting_tex, map_uv, 0.0).rgb * params.wrap_and_light.w;
		vec3 light_term = max(macro_irr, vec3(params.alpha_cfg.z)) * params.out_and_shade.w;
		col_lin = (col_lin + sss_col * cloud_vis) * light_term * cloud_vis;
	} else {
		col_lin = (col_lin + sss_col * cloud_vis) * params.out_and_shade.w * cloud_vis;
	}

	// Subtle edge coverage softening & encode back to sRGB for RGBA8_UNORM output.
	vec3 col_srgb = pow(clamp(col_lin, vec3(0.0), vec3(1.0)), vec3(1.0 / 2.2));
	float edge_dim = mix(0.92, 1.0, coverage);
	return clamp(col_srgb * edge_dim, vec3(0.0), vec3(1.0));
}

void main() {
	int out_w = int(params.out_and_shade.x + 0.5);
	int out_h = int(params.out_and_shade.y + 0.5);
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= out_w || p.y >= out_h) {
		return;
	}

	uint packed = read_buf(p, out_w, out_h);

	// Cardinal neighbors for Jarl-style coverage & edge AA.
	uint n0 = read_buf(p + ivec2(1, 0), out_w, out_h);
	uint n1 = read_buf(p + ivec2(-1, 0), out_w, out_h);
	uint n2 = read_buf(p + ivec2(0, 1), out_w, out_h);
	uint n3 = read_buf(p + ivec2(0, -1), out_w, out_h);

	int n_count = int(n0 != 0u) + int(n1 != 0u) + int(n2 != 0u) + int(n3 != 0u);

	vec2 uv_screen = (vec2(p) + 0.5) / max(vec2(float(out_w), float(out_h)), vec2(1.0));
	vec2 wp = wrap_world(params.cam_rect.xy + uv_screen * params.cam_rect.zw);
	vec2 map_uv = clamp((wp - params.world_rect.xy) / max(params.world_rect.zw, vec2(1e-4)), vec2(0.0), vec2(1.0));

	if (packed != 0u) {
		float h_weight = float((packed >> 8u) & 0xFFu) / 255.0;
		float variation = float(packed & 0xFFu) / 255.0;
		float coverage = float(n_count + 1) / 5.0;
		vec3 col = shade_grass_pixel(map_uv, uv_screen, wp, h_weight, variation, coverage);
		// Root alpha fades only the base into the ground; tip alpha fades only the upper tip.
		float body_alpha = mix(params.alpha_cfg.x, 1.0, smoothstep(0.0, 0.35, h_weight));
		float alpha = mix(body_alpha, params.alpha_cfg.y, smoothstep(0.60, 0.96, h_weight)) * params.out_and_shade.z;
		imageStore(out_image, p, vec4(col, alpha));
		return;
	}

	// Empty pixel: Jarl-style neighbor AA fill.
	if (n_count >= 2 && params.alpha_cfg.w > 0.005) {
		float h_sum = 0.0;
		float v_sum = 0.0;
		if (n0 != 0u) { h_sum += float((n0 >> 8u) & 0xFFu); v_sum += float(n0 & 0xFFu); }
		if (n1 != 0u) { h_sum += float((n1 >> 8u) & 0xFFu); v_sum += float(n1 & 0xFFu); }
		if (n2 != 0u) { h_sum += float((n2 >> 8u) & 0xFFu); v_sum += float(n2 & 0xFFu); }
		if (n3 != 0u) { h_sum += float((n3 >> 8u) & 0xFFu); v_sum += float(n3 & 0xFFu); }
		float avg_h = (h_sum / float(n_count)) / 255.0;
		float avg_v = (v_sum / float(n_count)) / 255.0;
		vec3 col = shade_grass_pixel(map_uv, uv_screen, wp, avg_h, avg_v, 0.45);
		float aa_body = mix(params.alpha_cfg.x, 1.0, smoothstep(0.0, 0.35, avg_h));
		float aa_height_alpha = mix(aa_body, params.alpha_cfg.y, smoothstep(0.60, 0.96, avg_h));
		float aa_alpha = (float(n_count) / 4.0) * params.alpha_cfg.w * aa_height_alpha * params.out_and_shade.z;
		imageStore(out_image, p, vec4(col, aa_alpha));
		return;
	}

	imageStore(out_image, p, vec4(0.0));
}
