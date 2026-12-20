shader_type canvas_item;
render_mode blend_mix, unshaded;

// Top-down 360-degree stylized GPU-instanced grass tuft shader.
// - Camera-windowed MultiMeshInstance2D with 2x discrete Clipmap world grid anchoring.
// - World-space wrap continuity: world_cell.x is integer-wrapped by wrap_period_cells before PCG2D.
// - Early-return degenerate vertex culling before wind/palette VTF reads.
// - Cell LUT indirection via grass_cell_id_tex (RG8 16-bit cell_id) -> dyn_lut / enum_lut / bounce_lut.
// - Strict sRGB palette grading -> Linear world_lighting_tex + cloud_shadow -> sRGB shadow floor + fog memory.

#include "res://shaders/include/fog_memory.gdshaderinc"

// 4x2 RGBA8 tuft atlas: hand-painted RGBA sprite (atlas_color_mode=true) or 4-channel data atlas
uniform sampler2D grass_tuft_atlas : filter_linear, repeat_disable;
// Pure terrain screen buffer (GrassTuftInstancedLayer renders right after WorldQuad, before roads/buildings/trees)
uniform sampler2D terrain_screen_tex : hint_screen_texture, filter_linear, repeat_disable;

// Baked static world textures (same resolution, <= 1024x640)
// static_mask: R=suitability*coast*river*city, G=biome_height_weight, BA=terrain slope normal XY (0.5+0.5*n)
uniform sampler2D grass_static_mask_tex : filter_linear, repeat_disable;
// cell_id_tex: RG8 16-bit cell index (0xFFFF = invalid)
uniform sampler2D grass_cell_id_tex : filter_nearest, repeat_disable;

// Shared HexRenderer simulation LUTs (rebound daily by renderer_material_publish.gd)
uniform sampler2D dyn_lut : filter_nearest, repeat_disable;
uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform sampler2D bounce_lut : filter_nearest, repeat_disable;
uniform vec2 lut_dims = vec2(1.0, 1.0);
uniform bool cell_luts_bound = false;
uniform bool bounce_lut_bound = false;

// Shared world wind, lighting & cloud shadow textures
uniform sampler2D surface_wind_tex : filter_linear, repeat_enable;
uniform sampler2D world_lighting_tex : filter_linear, repeat_enable;
uniform sampler2D cloud_shadow_tex : filter_linear, repeat_enable;

// World & camera window mapping
uniform vec4 world_rect = vec4(0.0, 0.0, 1000.0, 1000.0); // xy=origin, zw=size
uniform vec4 cam_view_rect = vec4(0.0, 0.0, 0.001, 0.001); // xy=top-left world, zw=inv_size
uniform vec2 node_origin_world = vec2(0.0, 0.0);          // MultiMeshInstance2D.position (= cam_rect.center)
uniform ivec2 snapped_cell_origin = ivec2(0, 0);          // integer world grid origin for slot (0,0)
uniform float grid_step_world = 2.85;                     // active Clipmap step (S or 2S)
uniform int wrap_period_cells = 0;                        // exact integer cells per wrap_period_x (0 = no wrap)
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform float clipmap_odd_fade = 1.0;                     // 1.0 in near mode, 0..1 fading odd slots out
uniform float zoom_fade = 1.0;                            // 0..1 overall zoom fade-in
uniform int mesh_mode = 0;                                // 0=RadialFan9, 1=RadialFan7, 2=Quad4
uniform bool wind_dual_wave = true;                       // false on Q1/mobile medium for lower VTF

// Shared wind / light / cloud configs
uniform vec4 wind_domain = vec4(0.0, 0.0, 1.0, 1.0);      // xy=origin, zw=inv_size
uniform vec4 wind_state = vec4(0.0, 0.0, 0.0, 1.0);       // x=bound, y=phase, z=visual_time, w=strength
uniform vec4 light_cfg = vec4(0.0, 2.0, 1.0, 0.18);       // x=wl_bound, y=wl_scale, z=tod_exposure, w=shadow_floor
uniform vec4 cloud_cfg = vec4(0.0, 0.48, 0.0, 0.0);       // x=cs_bound, y=cs_strength, z=wrap_origin_uv, w=wrap_period_uv
uniform vec3 tod_sun_dir = vec3(0.45, -0.35, 0.82);

group_uniforms Shape_And_Density;
uniform float density_scale : hint_range(0.2, 3.0, 0.05) = 1.95;
uniform float base_tuft_radius_world : hint_range(0.4, 4.0, 0.05) = 1.85;
uniform float step_boost_power : hint_range(0.0, 1.0, 0.02) = 0.56;
uniform float step_boost_max : hint_range(1.0, 2.5, 0.05) = 1.85;
uniform float patch_density_min : hint_range(0.1, 1.2, 0.02) = 0.72;
uniform float patch_density_max : hint_range(0.8, 2.0, 0.02) = 1.35;
uniform float patch_cluster_freq : hint_range(0.01, 0.15, 0.005) = 0.045;
uniform float accent_tuft_chance : hint_range(0.0, 0.30, 0.005) = 0.08;
uniform bool alpha_scissor_mode = false;
uniform float edge_softness : hint_range(0.01, 0.35, 0.01) = 0.08;

group_uniforms Ground_Match_And_Color;
uniform bool atlas_color_mode = false;
uniform float ground_match_strength : hint_range(0.0, 1.0, 0.02) = 0.98;
uniform float color_tint_strength : hint_range(0.0, 1.0, 0.02) = 0.72;
uniform float blade_relief_contrast : hint_range(0.0, 0.8, 0.02) = 0.24;
uniform float root_brightness : hint_range(0.60, 1.15, 0.01) = 0.96;
uniform float tip_brightness : hint_range(0.85, 1.35, 0.01) = 1.03;
uniform float root_blend_start : hint_range(0.0, 1.0, 0.02) = 0.05;
uniform float root_blend_end : hint_range(0.1, 1.8, 0.02) = 0.68;
uniform vec3 tip_warm_tint : source_color = vec3(0.99, 1.00, 0.95);
uniform vec3 dry_tip_tint : source_color = vec3(1.00, 0.98, 0.92);
uniform float flower_brightness : hint_range(0.5, 2.0, 0.05) = 1.45;
uniform vec3 cool_meadow_tint : source_color = vec3(0.16, 0.46, 0.34);
uniform vec3 mid_meadow_tint : source_color = vec3(0.32, 0.63, 0.25);
uniform vec3 warm_meadow_tint : source_color = vec3(0.56, 0.77, 0.23);
uniform float patch_macro_freq : hint_range(0.005, 0.12, 0.002) = 0.028;
uniform float patch_toon_sharpness : hint_range(0.0, 1.0, 0.02) = 0.58;
uniform float sub_leaf_variation : hint_range(0.0, 0.35, 0.01) = 0.14;

group_uniforms World_Color_Variation;
uniform float color_var_strength : hint_range(0.0, 1.0, 0.02) = 0.32;
uniform float color_var_freq : hint_range(0.005, 0.12, 0.002) = 0.032;
uniform float color_var_yellow : hint_range(0.0, 1.0, 0.01) = 0.18;
uniform float color_var_red : hint_range(0.0, 1.0, 0.01) = 0.10;
uniform float color_var_green : hint_range(0.0, 1.0, 0.01) = 0.16;
uniform float color_var_dark : hint_range(0.0, 1.0, 0.01) = 0.14;

group_uniforms Root_AO_And_Contact_Shadow;
uniform float ao_strength : hint_range(0.0, 2.5, 0.02) = 0.45;
uniform float root_ao_max_darken : hint_range(0.0, 0.95, 0.01) = 0.28;
uniform float root_ao_radius : hint_range(0.10, 2.5, 0.02) = 0.82;
uniform float blade_self_shadow_strength : hint_range(0.0, 1.5, 0.02) = 0.38;
uniform float blade_self_shadow_offset : hint_range(0.005, 0.16, 0.002) = 0.036;
uniform float contact_shadow_strength : hint_range(0.0, 1.5, 0.02) = 0.38;
uniform float contact_shadow_darken : hint_range(0.05, 0.95, 0.01) = 0.55;
uniform float contact_shadow_shift : hint_range(0.0, 0.80, 0.01) = 0.22;
uniform float contact_shadow_softness : hint_range(0.2, 5.0, 0.05) = 1.45;
uniform vec3 ao_cool_hue_shift : source_color = vec3(0.94, 0.97, 1.00);

group_uniforms Volumetric_Lighting_And_Normals;
uniform float dome_normal_strength : hint_range(0.0, 1.4, 0.02) = 0.85;
uniform float dome_sun_elev_cap : hint_range(0.15, 0.95, 0.02) = 0.48;
uniform float terrain_slope_shade_strength : hint_range(0.0, 1.0, 0.02) = 0.55;
uniform float dome_dark_side : hint_range(0.55, 1.0, 0.01) = 0.78;
uniform float dome_lit_side : hint_range(1.0, 1.35, 0.01) = 1.12;
uniform float dome_direct_weight : hint_range(0.0, 1.0, 0.02) = 0.85;
uniform float dome_ambient_contrast : hint_range(0.0, 0.25, 0.01) = 0.05;
uniform float macro_light_tint_strength : hint_range(0.0, 1.0, 0.02) = 0.45;
uniform float tip_translucency_strength : hint_range(0.0, 0.6, 0.02) = 0.12;
uniform float wind_sheen_strength : hint_range(0.0, 1.0, 0.02) = 0.42;
uniform float fog_gray_strength : hint_range(0.0, 1.0, 0.02) = 0.75;

group_uniforms Wind_Motion;
uniform float wind_bend_world : hint_range(0.0, 6.0, 0.05) = 1.85;
uniform float wind_stretch_gain : hint_range(0.0, 0.85, 0.02) = 0.48;
uniform float wind_compress_gain : hint_range(0.0, 0.55, 0.02) = 0.24;
uniform float wind_wave_freq : hint_range(0.005, 0.08, 0.002) = 0.022;
uniform float wind_wave_speed : hint_range(0.2, 4.0, 0.05) = 1.35;
uniform float sway_amp_world : hint_range(0.0, 1.5, 0.02) = 0.36;
uniform float wind_stepped_fps : hint_range(0.0, 24.0, 1.0) = 0.0;

group_uniforms Climate_And_Vitality;
uniform float snow_hide_start : hint_range(0.0, 0.8, 0.02) = 0.18;
uniform float snow_hide_full : hint_range(0.2, 1.0, 0.02) = 0.78;
uniform float dry_golden_strength : hint_range(0.0, 1.2, 0.02) = 0.85;
uniform float vitality_dead_threshold : hint_range(0.0, 0.4, 0.01) = 0.12;
uniform float vitality_healthy_threshold : hint_range(0.3, 1.0, 0.01) = 0.72;
uniform float vitality_density_power : hint_range(0.4, 2.0, 0.05) = 1.05;
group_uniforms;

// Varyings (flat per-instance data to keep fragment stage ultra-light)
varying vec2 v_local_uv;
varying flat vec2 v_atlas_cell;
varying flat vec3 v_ground_srgb;
varying flat vec3 v_tip_srgb;
varying flat vec3 v_flower_srgb;
varying flat vec2 v_map_uv;
varying flat vec2 v_root_screen_uv;
varying flat vec2 v_quad_wind_uv_shift;
varying flat vec3 v_local_sun_3d;
varying flat vec3 v_local_terrain_n;
varying flat vec3 v_light_tint;
varying flat vec3 v_world_color_var;
varying flat float v_direct_lit;
varying flat float v_wind_gust;
varying flat float v_slope_lit;
varying flat float v_fog_k;
varying flat float v_alpha_scale;
varying flat float v_dry_factor;
varying flat float v_vit_norm;

// Deterministic integer PCG2D hash (cross-platform stable, zero float drift)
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

float fbm2_world(vec2 p) {
	return value_noise(p) * 0.65 + value_noise(p * 2.13 + vec2(17.3, 31.7)) * 0.35;
}

vec2 rotate2d(vec2 v, float rad) {
	float c = cos(rad);
	float s = sin(rad);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

vec2 world_to_map_uv(vec2 wp) {
	float x = wp.x;
	if (wrap_period_x > 0.001) {
		x = wrap_origin_x + mod(x - wrap_origin_x, wrap_period_x);
	}
	return vec2(
		clamp((x - world_rect.x) / max(world_rect.z, 0.001), 0.0, 1.0),
		clamp((wp.y - world_rect.y) / max(world_rect.w, 0.001), 0.0, 1.0)
	);
}

vec2 cell_lut_uv(int cid) {
	float lw = max(lut_dims.x, 1.0);
	float lh = max(lut_dims.y, 1.0);
	float fcid = float(cid);
	float cx = mod(fcid, lw);
	float cy = floor(fcid / lw);
	return vec2((cx + 0.5) / lw, (cy + 0.5) / lh);
}

vec4 sample_surface_wind_lod(vec2 wp) {
	if (wind_state.x < 0.5) {
		return vec4(0.35, 0.08, 0.40, 0.30);
	}
	vec2 wuv = (wp - wind_domain.xy) * wind_domain.zw;
	float band_px = max(float(textureSize(surface_wind_tex, 0).y) / 3.0, 1.0);
	float margin = 0.5 / band_px;
	float local_y = clamp(wuv.y, margin, 1.0 - margin);
	vec2 uv0 = vec2(wuv.x, local_y / 3.0);
	vec4 a = textureLod(surface_wind_tex, uv0, 0.0);
	vec4 b = textureLod(surface_wind_tex, uv0 + vec2(0.0, 1.0 / 3.0), 0.0);
	vec4 field = mix(a, b, wind_state.y);
	return vec4((field.rg * 255.0 - 128.0) / 127.0, field.ba);
}

vec3 srgb_to_linear(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 linear_to_srgb(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

void vertex() {
	// Default outputs for safe early-return culling
	v_local_uv = UV;
	v_atlas_cell = vec2(0.0);
	v_ground_srgb = mid_meadow_tint;
	v_tip_srgb = mid_meadow_tint;
	v_flower_srgb = vec3(0.98, 0.94, 0.72);
	v_map_uv = vec2(0.0);
	v_root_screen_uv = vec2(0.5);
	v_quad_wind_uv_shift = vec2(0.0);
	v_local_sun_3d = vec3(0.45, -0.35, 0.82);
	v_local_terrain_n = vec3(0.0, 0.0, 1.0);
	v_light_tint = vec3(1.0);
	v_world_color_var = vec3(1.0);
	v_direct_lit = 1.0;
	v_wind_gust = 0.0;
	v_slope_lit = 1.0;
	v_fog_k = 1.0;
	v_alpha_scale = 0.0;
	v_dry_factor = 0.0;
	v_vit_norm = 0.85;

	bool alive = zoom_fade > 0.005;

	// 0. World-anchored integer grid ID + exact integer wrap for seamless east-west meridian
	ivec2 world_cell = ivec2(0);
	float clipmap_scale = 0.0;
	if (alive) {
		ivec2 slot_ij = ivec2(int(round(INSTANCE_CUSTOM.x)), int(round(INSTANCE_CUSTOM.y)));
		world_cell = snapped_cell_origin + slot_ij;
		bool is_odd_slot = ((world_cell.x & 1) != 0) || ((world_cell.y & 1) != 0);
		clipmap_scale = is_odd_slot ? clipmap_odd_fade : 1.0;
		if (clipmap_scale <= 0.01) {
			alive = false;
		}
	}

	float survive_rnd = 1.0;
	float rot_rnd = 0.0;
	float size_rnd = 0.5;
	float variant_rnd = 0.0;
	float hue_rnd = 0.5;
	float accent_rnd = 1.0;
	vec2 root_world = vec2(0.0);
	vec2 map_uv = vec2(0.0);
	vec4 static_mask = vec4(0.0);
	int cid = 65535;
	vec2 luv = vec2(0.0);
	float fog_k = 1.0;
	vec4 dyn = vec4(0.52, 0.55, 0.0, 0.85);
	float vit_norm = 0.0;
	float snow_free = 0.0;

	if (alive) {
		int wrapped_x = world_cell.x;
		if (wrap_period_cells > 0) {
			wrapped_x = ((world_cell.x % wrap_period_cells) + wrap_period_cells) % wrap_period_cells;
		}

		uvec2 h1 = pcg2d(uvec2(uint(wrapped_x + 1048576), uint(world_cell.y + 1048576)));
		uvec2 h2 = pcg2d(h1 ^ uvec2(0x9E3779B9u, 0x85EBCA6Bu));
		float rnd_jx = float(h1.x & 0xFFFFu) / 65535.0;
		float rnd_jy = float((h1.x >> 16u) & 0xFFFFu) / 65535.0;
		survive_rnd = float(h1.y & 0xFFFFu) / 65535.0;
		rot_rnd = float((h1.y >> 16u) & 0xFFFFu) / 65535.0;
		size_rnd = float(h2.x & 0xFFFFu) / 65535.0;
		variant_rnd = float((h2.x >> 16u) & 0xFFFFu) / 65535.0;
		hue_rnd = float(h2.y & 0xFFFFu) / 65535.0;
		accent_rnd = float((h2.y >> 16u) & 0xFFFFu) / 65535.0;

		vec2 jitter = (vec2(rnd_jx, rnd_jy) - 0.5) * (grid_step_world * 0.82);
		root_world = (vec2(world_cell) + vec2(0.5)) * grid_step_world + jitter;
		map_uv = world_to_map_uv(root_world);

		// 1. Early-out #1: static geographic/coast/river/city mask (cheapest texture read)
		static_mask = textureLod(grass_static_mask_tex, map_uv, 0.0);
		if (static_mask.r <= 0.015) {
			alive = false;
		}
	}

	if (alive) {
		// 2. Early-out #2: 16-bit cell_id + war fog unexplored culling
		vec4 cid_tex = textureLod(grass_cell_id_tex, map_uv, 0.0);
		cid = int(round(cid_tex.r * 255.0)) + (int(round(cid_tex.g * 255.0)) << 8);
		if (cid >= 65535) {
			alive = false;
		} else {
			luv = cell_lut_uv(cid);
			if (cell_luts_bound) {
				fog_k = textureLod(enum_lut, luv, 0.0).a;
				if (fog_k <= 0.02) {
					alive = false;
				}
			}
		}
	}

	vec2 wrapped_root = vec2(0.0);
	float cluster_n = 0.5;
	if (alive) {
		// 3. Early-out #3: dynamic climate LUT survival check (skips wind & palette for dead/snowed tufts)
		dyn = cell_luts_bound ? textureLod(dyn_lut, luv, 0.0) : vec4(0.52, 0.55, 0.0, 0.85);
		float vit_denom = max(vitality_healthy_threshold - vitality_dead_threshold, 0.001);
		vit_norm = clamp((dyn.a - vitality_dead_threshold) / vit_denom, 0.0, 1.0);
		float vit_presence = pow(vit_norm, vitality_density_power);
		snow_free = 1.0 - smoothstep(snow_hide_start, snow_hide_full, dyn.b);
		float cold_stress = 1.0 - smoothstep(0.06, 0.20, 1.0 - dyn.r) * 0.25;

		wrapped_root = vec2(
			(wrap_period_x > 0.001) ? (wrap_origin_x + mod(root_world.x - wrap_origin_x, wrap_period_x)) : root_world.x,
			root_world.y
		);
		cluster_n = smoothstep(0.18, 0.84, fbm2_world(wrapped_root * patch_cluster_freq));
		float patch_density = mix(patch_density_min, patch_density_max, cluster_n);

		// Do not thin instance survival by zoom_fade (zoom_fade drives alpha smoothly without mid-zoom gaps)
		float live_density = clamp(static_mask.r * vit_presence * snow_free * cold_stress * patch_density * density_scale, 0.0, 1.0);
		if (survive_rnd > live_density) {
			alive = false;
		}
	}

	if (!alive) {
		VERTEX = vec2(0.0);
	} else {
		// 4. Dynamic tuft radius & atlas slot selection (6 primary + 2 accent flower tufts)
		bool is_accent = (accent_rnd < accent_tuft_chance) && (vit_norm > 0.35) && (snow_free > 0.65);
		int slot_idx = is_accent
			? (6 + int(floor(variant_rnd * 1.999)))
			: int(floor(variant_rnd * 5.999));
		v_atlas_cell = vec2(float(slot_idx % 4), float(slot_idx / 4));

		float moist_scale = mix(0.78, 1.24, smoothstep(0.14, 0.72, dyn.g));
		float vit_scale = mix(0.62, 1.12, vit_norm);
		float snow_scale = mix(0.50, 1.00, snow_free);
		float accent_boost = is_accent ? 1.18 : 1.0;

		// Scale radius smoothly when stepping to 2S/4S so mid-zoom meadow stays lush and cohesive
		float step_boost = clamp(pow(max(grid_step_world / 1.25, 0.5), step_boost_power), 0.90, max(step_boost_max, 1.0));
		float tuft_radius = base_tuft_radius_world * mix(0.74, 1.28, static_mask.g)
			* moist_scale * vit_scale * snow_scale * clipmap_scale * step_boost
			* mix(0.82, 1.26, cluster_n) * mix(0.88, 1.14, size_rnd) * accent_boost
			* smoothstep(0.0, 0.25, zoom_fade);

		// 5. 360-degree surface wind & dual-divergent (+/-12 deg) gust waves
		// Decouple rolling gust-wave travel axis from dynamic W_dir so rotating wind
		// never multiplies accumulated wind_time by a changing direction vector (which
		// causes severe high-frequency phase twitching).
		vec4 ws = sample_surface_wind_lod(wrapped_root);
		vec2 wind_vec = ws.xy;
		float wind_speed = length(wind_vec);
		vec2 default_dir = vec2(0.866, 0.500);
		float dir_blend_w = smoothstep(0.002, 0.03, wind_speed);
		vec2 W_dir = normalize(mix(default_dir, wind_vec / max(wind_speed, 0.002), dir_blend_w));
		float wind_time = wind_state.z;

		float gust_wave = 0.35;
		if (wind_dual_wave) {
			const vec2 WAVE_DIR_A = vec2(0.7431448, 0.6691306); // +12 deg from default_dir
			const vec2 WAVE_DIR_B = vec2(0.9510565, 0.3090170); // -12 deg from default_dir
			vec2 wuv_a = wrapped_root * wind_wave_freq - WAVE_DIR_A * (wind_time * wind_wave_speed);
			vec2 wuv_b = wrapped_root * (wind_wave_freq * 0.71) - WAVE_DIR_B * (wind_time * wind_wave_speed * 0.83);
			float n_a = value_noise(wuv_a);
			float n_b = value_noise(wuv_b);
			gust_wave = pow(clamp(n_a * 0.58 + n_b * 0.42, 0.0, 1.0), 1.55);
		} else {
			vec2 wuv = wrapped_root * wind_wave_freq - default_dir * (wind_time * wind_wave_speed);
			gust_wave = pow(clamp(value_noise(wuv), 0.0, 1.0), 1.45);
		}

		float wind_power = mix(0.22, 1.0, clamp(wind_speed * 1.65 + ws.z * 0.35, 0.0, 1.0)) * gust_wave * wind_state.w;

		// 6. Center-anchored 360-degree asymmetric vertex deformation (or Quad4 fallback)
		float instance_rot_rad = rot_rnd * 6.2831853;
		vec2 local_dir = rotate2d(VERTEX.xy, instance_rot_rad);
		float anim_t = (wind_stepped_fps > 0.5)
			? (floor(wind_time * wind_stepped_fps) / wind_stepped_fps)
			: wind_time;
		vec2 W_perp = vec2(-W_dir.y, W_dir.x);
		float instance_phase = hue_rnd * 6.2831853;

		vec2 world_pos;
		if (mesh_mode == 2) {
			// Q1 / mobile 4-vertex QuadMesh path: keep quad centered on root, shift UV radially in fragment
			world_pos = root_world + local_dir * tuft_radius;
			float q_sway = sin(anim_t * 5.2 + instance_phase) * sway_amp_world * 0.35;
			vec2 world_shift = W_dir * (wind_bend_world * wind_power * 0.32) + W_perp * q_sway;
			v_quad_wind_uv_shift = rotate2d(world_shift / max(tuft_radius * 2.0, 0.1), -instance_rot_rad);
		} else {
			// 9-vertex or 7-vertex center-anchored radial fan
			float vertex_ring = COLOR.r;
			if (vertex_ring < 0.5) {
				world_pos = root_world;
			} else {
				vec2 radial_unit = normalize(local_dir);
				float align = dot(radial_unit, W_dir);
				float stretch = 1.0
					+ max(align, 0.0) * (wind_stretch_gain * wind_power)
					+ min(align, 0.0) * (wind_compress_gain * wind_power);
				float flutter = sin(anim_t * 5.8 + instance_phase + dot(radial_unit, W_perp) * 2.6)
					* sway_amp_world * (0.25 + 0.75 * gust_wave);
				vec2 offset = radial_unit * (tuft_radius * stretch)
					+ W_dir * (wind_bend_world * wind_power * mix(0.65, 1.25, static_mask.g))
					+ W_perp * flutter;
				world_pos = root_world + offset;
			}
		}

		// Write back in MultiMeshInstance2D local coordinates (node_origin_world == cam_rect.center)
		VERTEX = world_pos - node_origin_world;

		// 7. Ground color inheritance from cell-exact bounce_lut (zero shoreline ocean bleed)
		vec3 ground_srgb = bounce_lut_bound
			? textureLod(bounce_lut, luv, 0.0).rgb
			: mid_meadow_tint;
		v_ground_srgb = ground_srgb;

		// 8. Phenology palette + multi-scale world-space mottled toon patches (sRGB)
		float dry_factor = clamp((1.0 - smoothstep(0.16, 0.54, dyn.g)) * dry_golden_strength
			+ (1.0 - vit_norm) * 0.45, 0.0, 1.0);
		float cold_factor = 1.0 - smoothstep(0.18, 0.42, dyn.r);
		float frost_factor = clamp(dyn.b * 1.15 + cold_factor * 0.25, 0.0, 0.85);

		vec3 c_cool = mix(cool_meadow_tint, vec3(0.56, 0.48, 0.24), dry_factor * 0.80);
		vec3 c_mid = mix(mid_meadow_tint, vec3(0.76, 0.64, 0.27), dry_factor * 0.85);
		vec3 c_warm = mix(warm_meadow_tint, vec3(0.86, 0.73, 0.34), dry_factor * 0.82);

		vec3 frost_tint = vec3(0.76, 0.82, 0.80);
		c_cool = mix(c_cool, frost_tint * 0.86, frost_factor * 0.65);
		c_mid = mix(c_mid, frost_tint * 0.94, frost_factor * 0.65);
		c_warm = mix(c_warm, frost_tint, frost_factor * 0.65);

		float p_macro = value_noise(wrapped_root * patch_macro_freq);
		float p_mid = value_noise(wrapped_root * (patch_macro_freq * 3.1) + vec2(19.3, 41.7));
		float p_val = p_macro * 0.65 + p_mid * 0.35 + (hue_rnd - 0.5) * 0.14;
		float edge_w1 = 0.22 * (1.0 - patch_toon_sharpness);
		float edge_w2 = 0.20 * (1.0 - patch_toon_sharpness);
		float w1 = smoothstep(0.38 - edge_w1, 0.38 + edge_w1, p_val);
		float w2 = smoothstep(0.68 - edge_w2, 0.68 + edge_w2, p_val);
		vec3 palette_tip = mix(mix(c_cool, c_mid, w1), c_warm, w2);
		// Ground-matched tip: anchors directly to cell bounce_lut with subtle mottled warmth & sunlit tip lift
		vec3 patch_mod = mix(vec3(0.90, 0.94, 0.96), vec3(1.12, 1.10, 0.94), w2 * 0.65 + w1 * 0.35);
		vec3 ground_tip = clamp(ground_srgb * patch_mod * 1.06, vec3(0.0), vec3(1.0));
		v_tip_srgb = mix(palette_tip, ground_tip, ground_match_strength);

		// Wildflower accent palette (cream white / buttercup yellow / soft lavender)
		if (hue_rnd < 0.42) {
			v_flower_srgb = vec3(0.98, 0.96, 0.88);
		} else if (hue_rnd < 0.78) {
			v_flower_srgb = vec3(0.98, 0.88, 0.42);
		} else {
			v_flower_srgb = vec3(0.92, 0.76, 0.94);
		}

		// 9. Macro terrain normal + shared world_lighting_tex & cloud_shadow_tex sampling (once per tuft)
		vec2 n_xy = static_mask.ba * 2.0 - 1.0;
		float n_z = sqrt(max(0.08, 1.0 - clamp(dot(n_xy, n_xy), 0.0, 0.92)));
		vec3 terrain_n = normalize(vec3(n_xy, n_z));
		vec3 sun_n = normalize(tod_sun_dir);
		float ndl = dot(terrain_n, sun_n);
		float wrap_lit = clamp((ndl + 0.55) / 1.55, 0.0, 1.0);
		v_slope_lit = mix(1.0, mix(0.76, 1.14, wrap_lit), terrain_slope_shade_strength);

		vec2 local_sun_xy = rotate2d(sun_n.xy, -instance_rot_rad);
		v_local_sun_3d = normalize(vec3(local_sun_xy, max(sun_n.z, 0.25)));
		vec2 local_tn_xy = rotate2d(terrain_n.xy, -instance_rot_rad);
		v_local_terrain_n = normalize(vec3(local_tn_xy, terrain_n.z));

		float sun_elev_gate = smoothstep(0.04, 0.24, sun_n.z);
		float direct_vis = sun_elev_gate;
		vec3 light_tint = vec3(1.0);
		if (light_cfg.x > 0.5) {
			vec4 wl = textureLod(world_lighting_tex, map_uv, 0.0);
			// wl.a = exact terrain direct visibility (0 in mountain/horizon shadow, 1 in sunlight)
			direct_vis = wl.a * sun_elev_gate;
			vec3 wl_rgb = wl.rgb * light_cfg.y;
			float wl_max = max(max(wl_rgb.r, wl_rgb.g), max(wl_rgb.b, 0.001));
			// Extract normalized macro lighting chromaticity without double-applying luminance
			light_tint = mix(vec3(1.0), clamp(wl_rgb / wl_max, vec3(0.72), vec3(1.18)), macro_light_tint_strength);
		}
		if (cloud_cfg.x > 0.5) {
			vec2 cs_uv = map_uv;
			if (cloud_cfg.w > 0.0001) {
				cs_uv.x = cloud_cfg.z + mod(cs_uv.x - cloud_cfg.z, cloud_cfg.w);
			}
			float raw_c = textureLod(cloud_shadow_tex, cs_uv, 0.0).r * max(cloud_cfg.y, 0.0);
			float cloud_amt = 0.85 * (1.0 - exp(-raw_c / 0.85));
			float cloud_vis = 1.0 - cloud_amt;
			direct_vis *= cloud_vis;
		}
		v_direct_lit = clamp(direct_vis, 0.0, 1.0);
		v_light_tint = light_tint;

		// World-space multi-hue color variation (yellow / red / green / dark organic patches)
		float cv_yg = fbm2_world(wrapped_root * color_var_freq + vec2(3.7, 11.3));
		float cv_rd = fbm2_world(wrapped_root * (color_var_freq * 1.37) + vec2(29.1, 7.4));
		float tuft_jitter = (hue_rnd - 0.5) * 0.45;
		float yg_axis = clamp((cv_yg - 0.5) * 4.2 + tuft_jitter, -1.0, 1.0);
		float rd_axis = clamp((cv_rd - 0.5) * 4.2 - tuft_jitter * 0.7, -1.0, 1.0);
		float w_yellow = max(yg_axis, 0.0) * color_var_yellow;
		float w_green = max(-yg_axis, 0.0) * color_var_green;
		float w_red = max(rd_axis, 0.0) * color_var_red;
		float w_dark = max(-rd_axis, 0.0) * color_var_dark;
		vec3 var_mult = vec3(1.0)
			+ vec3(0.95, 0.62, -0.88) * w_yellow
			+ vec3(-0.62, 0.72, -0.38) * w_green
			+ vec3(0.98, -0.45, -0.62) * w_red
			- vec3(0.85, 0.80, 0.72) * w_dark;
		v_world_color_var = mix(vec3(1.0), clamp(var_mult, vec3(0.35), vec3(1.65)), clamp(color_var_strength, 0.0, 1.0));

		v_map_uv = map_uv;
		v_root_screen_uv = clamp((root_world - cam_view_rect.xy) * cam_view_rect.zw, vec2(0.002), vec2(0.998));
		v_wind_gust = clamp(gust_wave * wind_power, 0.0, 1.0);
		v_fog_k = fog_k;
		v_dry_factor = dry_factor;
		v_vit_norm = vit_norm;
		v_alpha_scale = smoothstep(0.0, 0.30, zoom_fade) * smoothstep(0.0, 0.20, clipmap_scale);
	}
}

void fragment() {
	if (v_alpha_scale <= 0.005) {
		discard;
	}

	// Optional Quad4 radial UV wind offset (roots stay centered, tips sway)
	vec2 local_uv = v_local_uv;
	if (mesh_mode == 2) {
		vec2 d_q = local_uv - vec2(0.5);
		float r_q = clamp(length(d_q) * 2.0, 0.0, 1.0);
		local_uv = clamp(local_uv - v_quad_wind_uv_shift * (r_q * r_q), vec2(0.002), vec2(0.998));
	}

	// Local radial coordinates (-1..1)
	vec2 d = (local_uv - vec2(0.5)) * 2.0;
	float radial = length(d);

	// Sample 4x2 tuft atlas with safe half-texel inset
	vec2 cell_uv = clamp(local_uv, vec2(0.004), vec2(0.996));
	vec2 atlas_uv = (v_atlas_cell + cell_uv) * vec2(0.25, 0.5);
	vec4 tex = texture(grass_tuft_atlas, atlas_uv);

	float mask = tex.a;
	float blade_alpha;
	if (alpha_scissor_mode) {
		blade_alpha = (mask < 0.42) ? 0.0 : 1.0;
	} else {
		float soft = clamp(edge_softness, 0.01, 0.45);
		blade_alpha = smoothstep(max(0.02, 0.35 - soft), min(0.98, 0.35 + soft * 2.2), mask);
	}

	// Pure analytic soft-edge circle shadow beneath the tuft (zero extra texture fetch, matches tree shadows)
	vec2 sun_xy = v_local_sun_3d.xy;
	float sun_xy_len = length(sun_xy);
	vec2 shadow_shift = ((sun_xy_len > 0.001) ? (sun_xy / sun_xy_len) * contact_shadow_shift : vec2(0.08, -0.08)) * v_direct_lit;
	float shadow_r = length(d + shadow_shift);
	float core_r = clamp(0.70 - contact_shadow_softness * 0.18, 0.0, 0.72);
	float s_t = clamp((shadow_r - core_r) / max(1.0 - core_r, 0.05), 0.0, 1.0);
	// Quintic smootherstep (C2 continuous, zero Mach banding at shadow rim)
	float s_smooth = s_t * s_t * s_t * (s_t * (s_t * 6.0 - 15.0) + 10.0);
	float shadow_depth = clamp(1.0 - contact_shadow_darken * 0.85, 0.08, 0.96);
	float contact_halo = (1.0 - s_smooth) * contact_shadow_strength * shadow_depth * mix(0.45, 1.0, v_direct_lit);
	float ground_ao_alpha = contact_halo * (1.0 - blade_alpha) * v_alpha_scale;

	float final_alpha = max(blade_alpha * v_alpha_scale, ground_ao_alpha);
	if (final_alpha <= 0.015) {
		discard;
	}

	vec3 pure_shadow_rgb = mix(vec3(0.04, 0.06, 0.09), vec3(0.08, 0.06, 0.04), v_dry_factor);

	// Pure ground shadow pixel outside grass blades: skip all terrain_screen_tex reads completely
	if (blade_alpha <= 0.02) {
		COLOR = vec4(pure_shadow_rgb, clamp(ground_ao_alpha, 0.0, 0.85));
	} else {
		// Sample ground color at tuft pivot once per blade pixel + apply world-space multi-hue variation
		vec3 pivot_ground = texture(terrain_screen_tex, v_root_screen_uv).rgb;
		vec3 ground_lit = clamp(pivot_ground * v_world_color_var, vec3(0.0), vec3(1.0));
		float ground_luma = dot(pivot_ground, vec3(0.299, 0.587, 0.114));
		vec3 soft_shadow_col = pivot_ground * mix(vec3(0.92, 0.96, 1.04), vec3(1.02, 0.98, 0.92), v_dry_factor)
			* clamp(contact_shadow_darken * 0.55, 0.05, 0.95);
		float h = clamp(radial, 0.0, 1.0);
		vec3 blade_col;
		float flower_mask = 0.0;
		vec3 tip_tint_col = mix(tip_warm_tint, dry_tip_tint, v_dry_factor);

		if (atlas_color_mode) {
			vec3 sprite_rgb = tex.rgb;
			float sprite_luma = dot(sprite_rgb, vec3(0.299, 0.587, 0.114));

			// Detect pale cream/yellow wildflower petals so terrain recolor preserves petals
			float non_green = (sprite_rgb.r + sprite_rgb.b) * 0.5 - sprite_rgb.g;
			flower_mask = smoothstep(0.62, 0.80, sprite_luma) * smoothstep(-0.08, 0.04, non_green);

			// Energy-conserving ground match: root blends with terrain, tips lift gently by tip_brightness
			float growth_t = smoothstep(root_blend_start, max(root_blend_end, root_blend_start + 0.02), h);
			vec3 root_col = ground_lit * root_brightness;
			vec3 tip_col = clamp(ground_lit * (tip_tint_col * tip_brightness), vec3(0.0), vec3(1.0));
			vec3 base_col = mix(root_col, tip_col, growth_t);

			// Gentle zero-centered blade vein relief (never crushes center black or blows out tips white)
			float rel_detail = clamp((sprite_luma - 0.45) / 0.32, -0.85, 0.85);
			float relief_mult = 1.0 + rel_detail * (blade_relief_contrast * 0.65);
			vec3 recolored = clamp(base_col * relief_mult, vec3(0.0), vec3(1.0));

			// Optional slight artist tint blend only when ground_match_strength < 1.0
			float match_w = clamp(ground_match_strength, 0.0, 1.0);
			vec3 blended_grass = mix(mix(sprite_rgb * max(ground_luma * 1.4, 0.25), recolored, color_tint_strength), recolored, match_w);

			// Wildflowers inherit terrain lighting brightness so they never glow in shadow/night
			vec3 lit_flower = sprite_rgb * clamp(ground_luma * flower_brightness, 0.18, 1.15);
			blade_col = mix(blended_grass, lit_flower, flower_mask);
		} else {
			// Plan B packed 4-channel RGBA8 atlas: R=blade relief, G=baked 8-bit height/depth, B=cavity/flower(>0.85), A=pure alpha
			float relief = tex.r;
			h = tex.g;
			float sub = tex.b;
			flower_mask = smoothstep(0.84, 0.92, sub);

			float growth_t = smoothstep(root_blend_start, max(root_blend_end, root_blend_start + 0.02), h);
			vec3 root_col = ground_lit * root_brightness;
			vec3 tip_col = clamp(ground_lit * (tip_tint_col * tip_brightness), vec3(0.0), vec3(1.0));
			vec3 base_col = mix(root_col, tip_col, growth_t);

			// Apply zero-centered blade vein relief from R channel
			float relief_mult = 1.0 + (relief - 0.5) * 2.0 * (blade_relief_contrast * 0.75);
			vec3 grass_col = clamp(base_col * relief_mult, vec3(0.0), vec3(1.0));

			// Wildflower petals from B > 0.85 inherit terrain lighting brightness
			vec3 lit_flower = v_flower_srgb * clamp(ground_luma * flower_brightness, 0.18, 1.15);
			blade_col = mix(grass_col, lit_flower, flower_mask);
		}

		// 3D hemisphere dome normal tilted by macro terrain slope (no flattening on flat ground)
		float r2 = clamp(dot(d, d), 0.0, 0.96);
		vec3 local_dome = normalize(vec3(d * dome_normal_strength, sqrt(max(0.06, 1.0 - r2 * 0.82))));
		vec3 fused_n = normalize(local_dome + vec3(v_local_terrain_n.xy, 0.0) * clamp(terrain_slope_shade_strength, 0.0, 1.0));

		// Clamp effective sun elevation for tuft-scale sculpting so high noon still shows clear hemisphere form
		vec2 sun_dir_2d = (sun_xy_len > 0.001) ? (sun_xy / sun_xy_len) : vec2(0.707, -0.707);
		vec3 sculpt_sun = normalize(vec3(sun_dir_2d * max(sun_xy_len, 0.65), min(v_local_sun_3d.z, dome_sun_elev_cap)));
		float sun_ndl = dot(fused_n, sculpt_sun);
		float dome_t = smoothstep(-0.48, 0.88, sun_ndl);

		// Directional blade-level self-shadow (uses real baked G height in Plan B; skipped when strength == 0)
		float blade_self_shadow = 0.0;
		if (blade_self_shadow_strength > 0.005 && v_direct_lit > 0.01) {
			vec2 sun_tap_uv = clamp(local_uv + sun_dir_2d * blade_self_shadow_offset, vec2(0.004), vec2(0.996));
			vec4 sun_tex = texture(grass_tuft_atlas, (v_atlas_cell + sun_tap_uv) * vec2(0.25, 0.5));
			if (atlas_color_mode) {
				float cur_luma = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
				float sun_luma = dot(sun_tex.rgb, vec3(0.299, 0.587, 0.114));
				blade_self_shadow = clamp((sun_tex.a * (0.45 + sun_luma * 0.85) - cur_luma * 0.90) * 1.35, 0.0, 1.0);
			} else {
				// True height difference: taller occluder blade toward sun casts clean self-shadow onto lower blade
				float occluder_h = sun_tex.g * smoothstep(0.15, 0.65, sun_tex.a);
				blade_self_shadow = clamp((occluder_h - h) * 2.4, 0.0, 1.0);
			}
		}

		float lit_gate = v_direct_lit;
		// Shaded side gently cools/deepens (never muddy gray), lit side warms & lifts cleanly
		vec3 dark_tint = mix(vec3(0.92, 0.98, 1.05), vec3(1.00, 0.96, 0.90), v_dry_factor) * dome_dark_side;
		vec3 lit_tint = (vec3(1.03, 1.01, 0.94) * dome_lit_side) * v_light_tint;
		vec3 dome_shade = mix(dark_tint, lit_tint, dome_t);
		float ambient_dome = mix(1.0 - dome_ambient_contrast, 1.0 + dome_ambient_contrast * 0.6, clamp(fused_n.z, 0.0, 1.0));
		blade_col *= mix(vec3(ambient_dome), dome_shade, mix(0.18, dome_direct_weight, lit_gate));

		// Apply directional leaf-on-leaf self-shadow independently from root AO
		float self_sh_amt = clamp(blade_self_shadow * blade_self_shadow_strength * lit_gate, 0.0, 0.95) * (1.0 - flower_mask * 0.8);
		blade_col *= mix(vec3(1.0), mix(vec3(0.70, 0.78, 0.86), vec3(0.80, 0.76, 0.70), v_dry_factor), self_sh_amt);

		// Ultra-smooth C2 quintic + soft bell-curve root AO (eliminates Mach bands & harsh transitions)
		float ao_u = clamp(h / max(root_ao_radius, 0.05), 0.0, 1.0);
		float ao_quintic = ao_u * ao_u * ao_u * (ao_u * (ao_u * 6.0 - 15.0) + 10.0);
		float root_ao_falloff = (1.0 - ao_quintic) * exp(-ao_u * ao_u * 0.65);
		float ao_darken = clamp(ao_strength * root_ao_max_darken, 0.0, min(root_ao_max_darken, 0.95)) * root_ao_falloff;
		vec3 subtle_ao_tint = mix(ao_cool_hue_shift, vec3(0.96, 0.93, 0.88), v_dry_factor);
		vec3 root_shaded = blade_col * mix(vec3(1.0), subtle_ao_tint, root_ao_falloff) * (1.0 - ao_darken);
		blade_col = mix(root_shaded, blade_col, flower_mask * 0.75);

		// Restrained sunlit tip translucency + wind gust wave sheen gated by exact direct visibility
		float tip_trans = smoothstep(0.40, 0.96, h) * smoothstep(0.45, 0.95, dome_t) * lit_gate;
		vec3 warm_tip = blade_col * (vec3(1.10, 1.07, 0.94) * v_light_tint);
		blade_col = mix(blade_col, warm_tip, tip_trans * tip_translucency_strength + v_wind_gust * smoothstep(0.30, 0.95, h) * wind_sheen_strength * 0.45 * lit_gate);

		// Soft blend between blade and underlying ground contact shadow at anti-aliased fringes
		float blade_w = clamp(blade_alpha / max(blade_alpha + contact_halo * (1.0 - blade_alpha), 0.001), 0.0, 1.0);
		vec3 out_srgb = mix(soft_shadow_col, clamp(blade_col, vec3(0.0), vec3(1.0)), blade_w);

		COLOR = vec4(out_srgb, clamp(final_alpha, 0.0, 1.0));
	}
}
