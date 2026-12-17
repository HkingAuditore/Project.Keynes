shader_type canvas_item;
render_mode blend_mix, unshaded;

// Shared ecological & world textures from GrassComputeLayer
uniform sampler2D grass_field_tex : filter_linear, repeat_enable;
uniform sampler2D grass_color_tex : filter_linear, repeat_enable;
uniform sampler2D world_lighting_tex : filter_linear, repeat_enable;
uniform sampler2D cloud_shadow_tex : filter_linear, repeat_enable;
uniform sampler2D surface_wind_tex : filter_linear, repeat_enable;

// World & camera mapping
uniform vec4 cam_rect = vec4(0.0, 0.0, 100.0, 100.0);     // xy = world min, zw = world size
uniform vec4 world_rect = vec4(0.0, 0.0, 1000.0, 1000.0); // xy = world origin, zw = world size
uniform vec4 wrap_cfg = vec4(0.0, 0.0, 0.0, 0.0);         // x = wrap_origin_x, y = wrap_period_x
uniform vec4 wind_domain = vec4(0.0, 0.0, 1.0, 1.0);      // xy = origin, zw = inv_size
uniform vec4 wind_state = vec4(0.0, 0.0, 0.0, 0.0);       // x = bound, y = phase, z = visual_time, w = zoom_fade
uniform vec4 light_cfg = vec4(0.0, 2.0, 1.0, 0.22);       // x = wl_bound, y = wl_scale, z = tod_exposure, w = min_light_floor
uniform vec4 cloud_cfg = vec4(0.0, 0.48, 0.0, 0.0);       // x = cs_bound, y = cs_strength, z = wrap_origin_uv, w = wrap_period_uv

// Live tunable shell parameters
uniform float shell_height_world = 4.5;   // max vertical lift in world units
uniform float tuft_density = 1.65;        // world-space blade grid frequency
uniform float blade_thickness = 0.62;     // base radius of each blade cone
uniform float blade_taper = 1.15;         // how fast blade narrows toward tip
uniform float density_scale = 1.0;        // scales ecological field coverage
uniform float wind_bend_world = 3.2;      // max wind lean offset in world units
uniform float sway_amp_world = 0.85;      // harmonic flutter amplitude
uniform float brightness_gain = 1.05;     // overall albedo brightness
uniform float saturation_gain = 1.0;      // saturation multiplier
uniform float root_ao = 0.68;             // root darkening (higher = less black dots)
uniform float tip_warm_shift = 0.08;      // warm sunlight lift at tips
uniform float patch_contrast = 0.75;      // meadow color patch variation
uniform float root_alpha = 0.45;          // alpha near ground
uniform float tip_alpha = 0.88;           // alpha near tips
uniform float edge_softness = 0.14;       // anti-aliased edge feathering

varying float v_layer_h;

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec2 world_to_map_uv(vec2 wp) {
	float x = wp.x;
	if (wrap_cfg.y > 0.001) {
		x = wrap_cfg.x + mod(x - wrap_cfg.x, wrap_cfg.y);
	}
	return vec2(
		(x - world_rect.x) / max(world_rect.z, 0.001),
		clamp((wp.y - world_rect.y) / max(world_rect.w, 0.001), 0.0, 1.0)
	);
}

vec4 sample_wind(vec2 wp) {
	if (wind_state.x < 0.5) {
		return vec4(0.35, 0.08, 0.4, 0.3);
	}
	vec2 wuv = (wp - wind_domain.xy) * wind_domain.zw;
	float band_px = max(float(textureSize(surface_wind_tex, 0).y) / 3.0, 1.0);
	float margin = 0.5 / band_px;
	float local_y = clamp(wuv.y, margin, 1.0 - margin);
	vec2 uv0 = vec2(wuv.x, local_y / 3.0);
	vec4 a = texture(surface_wind_tex, uv0);
	vec4 b = texture(surface_wind_tex, uv0 + vec2(0.0, 1.0 / 3.0));
	vec4 field = mix(a, b, wind_state.y);
	return vec4((field.rg * 255.0 - 128.0) / 127.0, field.ba);
}

void vertex() {
	v_layer_h = INSTANCE_CUSTOM.x;
}

void fragment() {
	float h = clamp(v_layer_h, 0.0, 1.0);
	// Pixel world position on this shell slice
	vec2 wp_slice = cam_rect.xy + UV * cam_rect.zw;

	// Inverse-project shell vertical lift (-Y is up in 2D top-down) and coherent rolling wind wave
	vec4 ws = sample_wind(wp_slice);
	vec2 wind_vec = ws.xy;
	float wind_mag = length(wind_vec);
	vec2 wind_dir = wind_mag > 0.001 ? (wind_vec / wind_mag) : vec2(0.86, 0.50);
	float wave_p = wp_slice.x * 0.022 + wp_slice.y * 0.014 - wind_state.z * 1.95;
	float wave_s = sin(wave_p) * 0.68 + sin(wave_p * 0.59 - wp_slice.y * 0.011 + wind_state.z * 0.45) * 0.32;
	float gust_wave = clamp(0.18 + 0.92 * pow(clamp(0.5 + 0.5 * wave_s, 0.0, 1.0), 1.35), 0.12, 1.15);
	float wind_strength_n = mix(0.42, 1.0, clamp(wind_mag * 1.7 + ws.z * 0.55, 0.0, 1.0));
	float sway = sin(wave_p * 1.85 + wind_state.z * 1.6) * 0.6 + sin(wave_p * 3.1 - wind_state.z * 0.9) * 0.4;

	float bend_curve = h * h;
	vec2 lean = wind_dir * (wind_bend_world * wind_strength_n * gust_wave + sway * sway_amp_world * gust_wave) * bend_curve;
	// Ground anchor position corresponding to this shell pixel
	vec2 wp = wp_slice + vec2(0.0, h * shell_height_world) - lean;

	vec2 map_uv = world_to_map_uv(wp);
	vec4 field = texture(grass_field_tex, map_uv);
	float eco_density = clamp(field.r * density_scale, 0.0, 1.0);
	float eco_height = clamp(field.g * 1.4, 0.0, 1.0);
	if (eco_density < 0.04 || eco_height < 0.05) {
		discard;
	}

	// Jittered Voronoi / cell-grid blade cones so grass looks organic, not grid-aligned
	vec2 gpos = wp * tuft_density;
	vec2 cell_id = floor(gpos);
	vec2 cell_uv = fract(gpos);

	float best_cov = 0.0;
	float best_var = 0.5;
	float best_blade_h = 0.0;

	// Check 2x2 neighborhood for jittered blades (fast & seamless across cell borders)
	vec2 base_off = step(vec2(0.5), cell_uv) - vec2(1.0);
	for (int iy = 0; iy <= 1; iy++) {
		for (int ix = 0; ix <= 1; ix++) {
			vec2 nb = cell_id + base_off + vec2(float(ix), float(iy));
			vec2 rnd = hash22(nb);
			float spawn_p = hash21(nb + vec2(31.7, 19.3));
			if (spawn_p > eco_density) {
				continue;
			}
			// Blade height varies naturally per tuft
			float blade_h = eco_height * mix(0.45, 1.05, hash21(nb + vec2(7.1, 53.9)));
			if (h > blade_h) {
				continue;
			}
			// Center inside cell + slight per-blade random curve with height
			vec2 center = (base_off + vec2(float(ix), float(iy))) + mix(vec2(0.18), vec2(0.82), rnd);
			vec2 curl = (rnd - 0.5) * 0.45 * bend_curve;
			float dist = length(cell_uv - (center + curl));

			float norm_h = clamp(h / max(blade_h, 0.01), 0.0, 1.0);
			float radius = blade_thickness * 0.5 * pow(max(1.0 - norm_h, 0.0), blade_taper);
			float cov = 1.0 - smoothstep(max(radius - edge_softness, 0.0), radius + edge_softness, dist);
			if (cov > best_cov) {
				best_cov = cov;
				best_var = rnd.x;
				best_blade_h = norm_h;
			}
		}
	}

	if (best_cov <= 0.01) {
		discard;
	}

	// World-anchored ecological sRGB albedo, frost-blended near snow edges (field.a = snow_free).
	float snow_free = field.a;
	vec3 base_srgb = texture(grass_color_tex, map_uv).rgb;
	base_srgb = mix(vec3(0.72, 0.70, 0.60), base_srgb, smoothstep(0.15, 0.85, snow_free));
	float patch_n = value_noise(wp * 0.055);
	vec3 warm_patch = base_srgb * vec3(1.14, 1.05, 0.80);
	vec3 cool_patch = base_srgb * vec3(0.86, 1.04, 0.94);
	base_srgb = mix(base_srgb, mix(cool_patch, warm_patch, patch_n), patch_contrast);

	float hue_j = (best_var - 0.5) * 0.14;
	vec3 blade_srgb = vec3(
		base_srgb.r + hue_j * 0.6,
		base_srgb.g + hue_j * 0.25,
		base_srgb.b - hue_j * 0.4
	);

	// Soft root AO -> bright sunlit tip (controlled by root_ao so top-down never looks like black dots)
	float ao = mix(root_ao, 1.22, best_blade_h) * brightness_gain;
	float warm = best_blade_h * tip_warm_shift;
	vec3 col_srgb = clamp(vec3(
		blade_srgb.r + warm,
		blade_srgb.g + warm * 0.55,
		blade_srgb.b - warm * 0.30
	) * ao, vec3(0.0), vec3(1.0));

	float luma = dot(col_srgb, vec3(0.299, 0.587, 0.114));
	col_srgb = clamp(mix(vec3(luma), col_srgb, saturation_gain), vec3(0.0), vec3(1.0));

	// Linear WorldLightingField + CloudShadowField
	vec3 col_lin = pow(col_srgb, vec3(2.2));
	if (light_cfg.x > 0.5) {
		vec3 macro_irr = texture(world_lighting_tex, map_uv).rgb * light_cfg.y;
		col_lin *= max(macro_irr, vec3(light_cfg.w)) * light_cfg.z;
	} else {
		col_lin *= light_cfg.z;
	}
	if (cloud_cfg.x > 0.5) {
		vec2 cs_uv = map_uv;
		if (cloud_cfg.w > 0.0001) {
			cs_uv.x = cloud_cfg.z + mod(cs_uv.x - cloud_cfg.z, cloud_cfg.w);
		}
		float shadow = clamp(texture(cloud_shadow_tex, cs_uv).r, 0.0, 1.0);
		col_lin *= mix(1.0, 1.0 - cloud_cfg.y, shadow);
	}
	vec3 final_srgb = pow(clamp(col_lin, vec3(0.0), vec3(1.0)), vec3(1.0 / 2.2));

	// Root alpha fades only the base into the ground; tip alpha fades only the upper tip.
	float body_alpha = mix(root_alpha, 1.0, smoothstep(0.0, 0.35, best_blade_h));
	float layer_alpha = mix(body_alpha, tip_alpha, smoothstep(0.60, 1.0, best_blade_h));
	COLOR = vec4(final_srgb, best_cov * layer_alpha * wind_state.w);
}
