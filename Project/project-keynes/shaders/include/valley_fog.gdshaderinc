// Offset-space data, independent of clouds:
// R relative humidity [0, 8], G local valley floor [0, 1],
// B depression [0, 1] for land or -1.0 for water, A wind speed [0, 32].
uniform sampler2DArray valley_fog_table : filter_nearest, repeat_disable;
uniform sampler2D valley_fog_noise : filter_linear_mipmap, repeat_enable;
uniform int valley_fog_cur_layer = 0;
uniform int valley_fog_prev_layer = 0;
uniform bool valley_fog_active = false;
uniform bool valley_fog_visibility_required = false;
uniform float valley_fog_sea_level = 0.0;
group_uniforms Valley_Fog_Range;
uniform float valley_fog_humidity_start : hint_range(0.0, 1.5, 0.01) = 0.16;
uniform float valley_fog_humidity_full : hint_range(0.05, 2.0, 0.01) = 0.58;
uniform float valley_fog_humidity_gamma : hint_range(0.2, 3.0, 0.02) = 0.78;
uniform float valley_fog_wind_calm : hint_range(0.0, 4.0, 0.05) = 1.35;
uniform float valley_fog_wind_disperse : hint_range(0.1, 6.0, 0.05) = 2.55;
uniform float valley_fog_wind_floor : hint_range(0.0, 1.0, 0.01) = 0.20;
uniform float valley_fog_depression_weight : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float valley_fog_base_potential : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float valley_fog_flat_thickness : hint_range(0.0, 0.12, 0.001) = 0.022;
uniform float valley_fog_valley_thickness : hint_range(0.0, 0.20, 0.001) = 0.068;
uniform float valley_fog_elev_min : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float valley_fog_elev_max : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform float valley_fog_edge_start : hint_range(0.0, 0.95, 0.01) = 0.32;
uniform float valley_fog_edge_full : hint_range(0.05, 1.0, 0.01) = 0.80;
group_uniforms Valley_Fog_Shading;
uniform float valley_fog_extinction : hint_range(0.0, 128.0, 0.5) = 32.0;
uniform float valley_fog_opacity : hint_range(0.0, 1.0, 0.01) = 0.78;
uniform float valley_fog_top_offset : hint_range(-0.10, 0.10, 0.0005) = 0.0;
uniform float valley_fog_noise_height : hint_range(0.0, 0.02, 0.0005) = 0.005;
uniform float valley_fog_noise_period_hex : hint_range(4.0, 64.0, 1.0) = 28.0;
uniform float valley_fog_drift : hint_range(0.0, 160.0, 1.0) = 40.0;
uniform float valley_fog_filament_strength : hint_range(0.0, 0.75, 0.01) = 0.24;
uniform float valley_fog_side_light : hint_range(0.0, 0.5, 0.01) = 0.13;
uniform float valley_fog_far_opacity : hint_range(0.0, 1.0, 0.01) = 0.58;
uniform float valley_fog_shared_light_strength : hint_range(0.0, 1.0, 0.01) = 0.72;
uniform int valley_fog_detail : hint_enum("Static", "Flow", "Flow and Lighting") = 2;
uniform int valley_fog_debug : hint_enum("Off", "Ground Height", "Thickness", "Alpha", "Humidity", "Depression", "Atmosphere") = 0;
group_uniforms Inland_Atmosphere;
uniform float atmosphere_haze_opacity : hint_range(0.0, 1.0, 0.01) = 0.34;
uniform float atmosphere_haze_strength : hint_range(0.0, 4.0, 0.02) = 1.15;
uniform float atmosphere_height_base : hint_range(0.0, 0.8, 0.01) = 0.0;
uniform float atmosphere_height_top : hint_range(0.05, 1.0, 0.01) = 0.62;
uniform float atmosphere_height_falloff : hint_range(0.3, 5.0, 0.05) = 1.65;
uniform float atmosphere_valley_boost : hint_range(0.0, 2.5, 0.05) = 0.55;
uniform float atmosphere_humidity_weight : hint_range(0.0, 1.0, 0.01) = 0.45;
uniform float atmosphere_sun_scatter : hint_range(0.0, 0.8, 0.01) = 0.18;
uniform float atmosphere_far_opacity : hint_range(0.0, 1.0, 0.01) = 0.72;
uniform vec3 atmosphere_color : source_color = vec3(0.68, 0.80, 0.92);
group_uniforms;

const float WX_VALLEY_FOG_NOISE_SLOPE_RANGE = 16.0;

bool wx_valley_fog_in_bounds(ivec2 cell, PkHexGrid grid) {
	return cell.y >= 0 && cell.y < grid.map_h;
}

bool wx_valley_fog_has_cell_data() {
	return cell_table_bound && all(equal(cell_table_size, map_dims));
}

bool wx_valley_fog_visible(ivec2 cell) {
	return texelFetch(cell_table, ivec3(cell, PK_WX_CELL_LAYER_AUX), 0).b > 0.5;
}

bool wx_valley_fog_land(ivec2 cell) {
	int biome = int(texelFetch(cell_table, ivec3(cell, PK_WX_CELL_LAYER_CLASS), 0).r * 255.0 + 0.5);
	return biome != B_OCEAN && biome != B_COAST && biome != B_LAKE
			&& biome != B_REEF && biome != B_KELP && biome != B_SEA_ICE;
}

float wx_valley_fog_land_height(float height) {
	return clamp((height - valley_fog_sea_level) / max(1.0 - valley_fog_sea_level, 0.001), 0.0, 1.0);
}

WxValleyFogSample wx_valley_fog_eval_raw(vec4 raw) {
	WxValleyFogSample out_sample = wx_empty_valley_fog();
	if (raw.b < 0.0) {
		return out_sample;
	}
	float humidity = max(raw.r, 0.0);
	float floor_h = clamp(raw.g, 0.0, 1.0);
	float depression = clamp(raw.b, 0.0, 1.0);
	float wind = max(raw.a, 0.0);

	float hum_span = max(valley_fog_humidity_full - valley_fog_humidity_start, 0.001);
	float hum_t = clamp((humidity - valley_fog_humidity_start) / hum_span, 0.0, 1.0);
	float sat = pow(hum_t * hum_t * (3.0 - 2.0 * hum_t), max(valley_fog_humidity_gamma, 0.05));

	float wind_span = max(valley_fog_wind_disperse - valley_fog_wind_calm, 0.001);
	float wind_t = clamp((wind - valley_fog_wind_calm) / wind_span, 0.0, 1.0);
	float calm = mix(1.0, valley_fog_wind_floor, wind_t * wind_t * (3.0 - 2.0 * wind_t));

	float potential = max(valley_fog_base_potential, sat * calm);

	float cell_land_h = wx_valley_fog_land_height(floor_h);
	float elev_band = 1.0;
	if (valley_fog_elev_min >= valley_fog_elev_max) {
		elev_band = 0.0;
	} else {
		if (valley_fog_elev_min > 0.001) {
			elev_band *= smoothstep(max(valley_fog_elev_min - 0.04, 0.0),
					valley_fog_elev_min + 0.04, cell_land_h);
		}
		if (valley_fog_elev_max < 0.999) {
			elev_band *= 1.0 - smoothstep(valley_fog_elev_max - 0.04,
					min(valley_fog_elev_max + 0.04, 1.0), cell_land_h);
		}
	}
	potential *= elev_band;

	float density = potential * mix(1.0 - valley_fog_depression_weight, 1.0, depression);
	float thickness = mix(valley_fog_flat_thickness, valley_fog_valley_thickness, depression)
			* sqrt(max(potential, 0.0));

	out_sample.density = density;
	out_sample.fog_top = min(1.0, floor_h + thickness);
	out_sample.humidity = sat;
	out_sample.depression = depression;
	out_sample.land_weight = 1.0;
	return out_sample;
}

float wx_valley_fog_weight(ivec2 cell, float weight, PkHexGrid grid, bool cell_data) {
	if (!wx_valley_fog_in_bounds(cell, grid)) {
		return 0.0;
	}
	if (valley_fog_visibility_required && !wx_valley_fog_visible(cell)) {
		return 0.0;
	}
	if (cell_data && !wx_valley_fog_land(cell)) {
		return 0.0;
	}
	return weight;
}

WxValleyFogSample wx_valley_fog_fetch(ivec2 cell, float weight) {
	WxValleyFogSample result = wx_empty_valley_fog();
	if (weight <= 0.0) {
		return result;
	}
	WxValleyFogSample cur_sample = wx_valley_fog_eval_raw(
			texelFetch(valley_fog_table, ivec3(cell, valley_fog_cur_layer), 0));
	if (weather_lerp < 0.999 && valley_fog_prev_layer != valley_fog_cur_layer) {
		WxValleyFogSample prev_sample = wx_valley_fog_eval_raw(
				texelFetch(valley_fog_table, ivec3(cell, valley_fog_prev_layer), 0));
		float lw = mix(prev_sample.land_weight, cur_sample.land_weight, weather_lerp);
		if (lw <= 0.0001) {
			return result;
		}
		float w_prev = prev_sample.land_weight * (1.0 - weather_lerp);
		float w_cur = cur_sample.land_weight * weather_lerp;
		float w_sum = max(w_prev + w_cur, 0.0001);
		cur_sample.density = mix(prev_sample.density, cur_sample.density, weather_lerp);
		cur_sample.fog_top = (prev_sample.fog_top * w_prev + cur_sample.fog_top * w_cur) / w_sum;
		cur_sample.humidity = (prev_sample.humidity * w_prev + cur_sample.humidity * w_cur) / w_sum;
		cur_sample.depression = (prev_sample.depression * w_prev + cur_sample.depression * w_cur) / w_sum;
		cur_sample.land_weight = lw;
	}
	float land_w = cur_sample.land_weight * weight;
	result.density = cur_sample.density * weight;
	result.fog_top = cur_sample.fog_top * land_w;
	result.humidity = cur_sample.humidity * land_w;
	result.depression = cur_sample.depression * land_w;
	result.land_weight = land_w;
	return result;
}

float wx_valley_fog_edge_mask(float land_weight, vec2 raw_warp, float amp_world) {
	float edge_k = clamp(land_weight, 0.0, 1.0);
	if (amp_world > 0.0001) {
		edge_k = pk_overlay_fog_edge_k(edge_k, raw_warp, amp_world);
	}
	float edge_start = clamp(valley_fog_edge_start, 0.0, 0.999);
	float edge_full = max(edge_start + 0.001, clamp(valley_fog_edge_full, 0.0, 1.0));
	return smoothstep(edge_start, edge_full, edge_k);
}

WxValleyFogSample wx_sample_valley_fog(PkHexTri tri, PkHexGrid grid,
		vec2 raw_warp, float warp_amp, out vec3 weights) {
	weights = vec3(0.0);
	bool cell_data = wx_valley_fog_has_cell_data();
	if (valley_fog_visibility_required && !cell_data) {
		return wx_empty_valley_fog();
	}

	weights = vec3(wx_valley_fog_weight(tri.c0, tri.w_raw.x, grid, cell_data),
			wx_valley_fog_weight(tri.c1, tri.w_raw.y, grid, cell_data),
			wx_valley_fog_weight(tri.c2, tri.w_raw.z, grid, cell_data));
	WxValleyFogSample s0 = wx_valley_fog_fetch(tri.c0, weights.x);
	WxValleyFogSample s1 = wx_valley_fog_fetch(tri.c1, weights.y);
	WxValleyFogSample s2 = wx_valley_fog_fetch(tri.c2, weights.z);
	WxValleyFogSample combined = wx_empty_valley_fog();
	combined.density = s0.density + s1.density + s2.density;
	combined.land_weight = s0.land_weight + s1.land_weight + s2.land_weight;
	combined.edge_mask = wx_valley_fog_edge_mask(combined.land_weight, raw_warp, warp_amp);
	// 缺失、隐藏或水域格不参与雾顶与地形凹陷度分母，避免把雾顶拉到海平面以下。
	float inv_land = 1.0 / max(combined.land_weight, 0.0001);
	combined.fog_top = (s0.fog_top + s1.fog_top + s2.fog_top) * inv_land;
	combined.humidity = (s0.humidity + s1.humidity + s2.humidity) * inv_land;
	combined.depression = (s0.depression + s1.depression + s2.depression) * inv_land;
	return combined;
}

vec4 wx_shade_valley_fog(vec2 wp, vec2 ground_uv, vec2 world_dx, vec2 world_dy,
		WxValleyFogSample fog, vec2 previous_fog_wind, vec2 fog_wind,
		EarthDaylight daylight, out float probe) {
	probe = 0.0;
	if (fog.land_weight <= 0.0001) {
		return vec4(0.0);
	}
	float ground = decode_height_rg8(ground_uv);
	if (valley_fog_debug == 1) {
		probe = ground;
	}
	float footprint = max(length(world_dx), length(world_dy)) / max(hex_size, 0.001);
	vec3 shared_macro_light = vec3(1.0);
	float shared_direct_visibility = 1.0;
	if (world_lighting_active()) {
		vec4 shared_light = sample_world_lighting(ground_uv);
		float shared_strength = clamp(valley_fog_shared_light_strength, 0.0, 1.0);
		shared_macro_light = mix(vec3(1.0),
				max(world_lighting_macro_irradiance(shared_light), vec3(0.0)), shared_strength);
		shared_direct_visibility = mix(1.0, clamp(shared_light.a, 0.0, 1.0), shared_strength);
	}
	vec4 atmos = vec4(0.0);
	if (atmosphere_haze_opacity > 0.0 && atmosphere_haze_strength > 0.0) {
		float pixel_land_h = wx_valley_fog_land_height(ground);
		float h_span = max(atmosphere_height_top - atmosphere_height_base, 0.01);
		float h_norm = clamp((pixel_land_h - atmosphere_height_base) / h_span, 0.0, 1.0);
		float height_column = pow(1.0 - h_norm, max(atmosphere_height_falloff, 0.05));
		float basin_factor = 1.0 + atmosphere_valley_boost * fog.depression;
		float hum_factor = mix(1.0, fog.humidity, atmosphere_humidity_weight);
		float atmos_dist = mix(1.0, atmosphere_far_opacity, smoothstep(0.35, 1.25, footprint));
		float atmos_od = height_column * basin_factor * hum_factor
				* atmosphere_haze_strength * fog.land_weight;
		float atmos_alpha = (1.0 - exp(-atmos_od))
				* atmosphere_haze_opacity * atmos_dist * weather_strength;
		vec3 atmos_col = atmosphere_color;
		if (cloud_tod_tint_enabled) {
			vec3 amb = clamp(daylight.amb_col * vec3(1.28, 1.26, 1.22), vec3(0.0), vec3(1.0));
			atmos_col = atmosphere_color * mix(vec3(0.55), amb, 0.85);
			atmos_col += daylight.sun_col * (atmosphere_sun_scatter * daylight.local_day
					* (0.45 + 0.55 * height_column) * shared_direct_visibility);
			atmos_col = clamp(atmos_col * tod_exposure, vec3(0.0), vec3(1.0));
		}
		atmos_col *= shared_macro_light;
		atmos = vec4(atmos_col, atmos_alpha);
	}

	vec4 fog_out = vec4(0.0);
	float fog_thickness = 0.0;
	if (fog.density > 0.0 && valley_fog_opacity > 0.0 && valley_fog_extinction > 0.0) {
		float base_thickness = fog.fog_top + valley_fog_top_offset - ground;
		if (base_thickness > -valley_fog_noise_height * 0.5) {
			float height_noise = 0.0;
			vec2 surface_slope = vec2(0.0);
			float filament = 0.0;
			if (valley_fog_detail > 0) {
				float base_period = max(hex_size * valley_fog_noise_period_hex, 1.0);
				float wrap_tiles = max(round(wrap_period_x / base_period), 1.0);
				vec2 noise_scale = vec2(wrap_period_x > 0.0001 ? wrap_tiles / wrap_period_x : 1.0 / base_period,
						1.0 / base_period);
				vec2 noise_uv = (wp - vec2(wrap_origin_x, 0.0)) * noise_scale;
				vec2 grad_x = world_dx * noise_scale;
				vec2 grad_y = world_dy * noise_scale;
				vec3 phases = weather_flow_phases();
				vec2 cycles = weather_flow_cycles();
				vec2 phase_previous_wind = weather_flow_gate_wind(
						previous_fog_wind, fog_wind, phases.x);
				vec2 phase_current_wind = weather_flow_gate_wind(
						previous_fog_wind, fog_wind, phases.y);
				// 云的风解码有 0.25 的最低速度偏置，谷雾静风时应停在原地。
				float previous_length = length(phase_previous_wind);
				float current_length = length(phase_current_wind);
				float previous_drift = clamp((previous_length - 0.251) * valley_fog_drift,
						0.0, hex_size * 0.7);
				float current_drift = clamp((current_length - 0.251) * valley_fog_drift,
						0.0, hex_size * 0.7);
				vec2 previous_displacement = phase_previous_wind
						* (previous_drift / max(previous_length, 0.001)) * phases.x;
				vec2 current_displacement = phase_current_wind
						* (current_drift / max(current_length, 0.001)) * phases.y;
				vec2 previous_cycle_shift = vec2(mod(cycles.x, 997.0), mod(cycles.x * 0.37, 997.0));
				vec2 current_cycle_shift = vec2(mod(cycles.y, 997.0), mod(cycles.y * 0.37, 997.0));
				vec4 previous_noise = textureGrad(valley_fog_noise,
						noise_uv + previous_cycle_shift - previous_displacement * noise_scale,
						grad_x, grad_y);
				vec4 current_noise = textureGrad(valley_fog_noise,
						noise_uv + current_cycle_shift - current_displacement * noise_scale,
						grad_x, grad_y);
				vec4 noise_data = mix(current_noise, previous_noise, phases.z);
				float amplitude = valley_fog_noise_height * smoothstep(0.0, 0.38, fog.density);
				height_noise = amplitude * (noise_data.r - 0.5);
				// GB 存同一高度的 UV 斜率。缩放同时应用于位移和斜率，保证方向光与雾面一致。
				surface_slope = (noise_data.gb * 2.0 - 1.0) * WX_VALLEY_FOG_NOISE_SLOPE_RANGE
						* noise_scale * amplitude * hex_size * 42.0;
				filament = (noise_data.a - 0.5) * (1.0 - smoothstep(0.16, 0.46, footprint));
			}
			fog_thickness = max(base_thickness + height_noise, 0.0);
			float optical_depth = fog.density * fog_thickness * valley_fog_extinction;
			float transmission = exp(-optical_depth);
			// 雾丝只调制半透明部分；远景保留大轮廓，降低对道路和国界的遮挡。
			float body = 4.0 * transmission * (1.0 - transmission);
			float distance_fade = mix(1.0, valley_fog_far_opacity, smoothstep(0.35, 1.25, footprint));
			float fog_alpha = (1.0 - exp(-optical_depth * (1.0 + filament * valley_fog_filament_strength * body)))
					* valley_fog_opacity * distance_fade * weather_strength;
			vec3 color = vec3(0.80, 0.88, 0.94);
			if (cloud_tod_tint_enabled) {
				color = clamp(daylight.amb_col * vec3(1.38, 1.33, 1.22), vec3(0.0), vec3(1.0));
				if (valley_fog_detail >= 2) {
					vec3 normal = normalize(vec3(-surface_slope, 1.0));
					float side = clamp(dot(normal.xy, daylight.sun_dir.xy), -0.65, 0.65);
					color += daylight.sun_col * (valley_fog_side_light * side * daylight.local_day
							* shared_direct_visibility);
				}
				color = clamp(color * tod_exposure, vec3(0.0), vec3(1.0));
			}
			color *= shared_macro_light;
			fog_out = vec4(color, fog_alpha);
		}
	}
	float edge_mask = clamp(fog.edge_mask, 0.0, 1.0);
	atmos.a *= edge_mask;
	fog_out.a *= edge_mask;

	if (valley_fog_debug == 2) {
		probe = clamp(fog_thickness * valley_fog_extinction, 0.0, 1.0);
	} else if (valley_fog_debug == 3) {
		probe = fog_out.a;
	} else if (valley_fog_debug == 4) {
		probe = fog.humidity;
	} else if (valley_fog_debug == 5) {
		probe = fog.depression;
	} else if (valley_fog_debug == 6) {
		probe = atmos.a;
	}

	// 谷雾叠在内陆大气上方，以直通色交由主片元与主云/卷云合成。
	if (fog_out.a <= 0.0) {
		return atmos;
	}
	if (atmos.a <= 0.0) {
		return fog_out;
	}
	float atmos_beneath = atmos.a * (1.0 - fog_out.a);
	float combined_alpha = fog_out.a + atmos_beneath;
	vec3 combined_rgb = (fog_out.rgb * fog_out.a + atmos.rgb * atmos_beneath) / max(combined_alpha, 0.0001);
	return vec4(combined_rgb, combined_alpha);
}
