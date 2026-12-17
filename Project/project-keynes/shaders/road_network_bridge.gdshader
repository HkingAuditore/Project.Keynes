shader_type canvas_item;
render_mode unshaded;

// Shortest-span cross-river bridges rendered by RoadNetworkLayer via MultiMeshInstance2D.
// INSTANCE_CUSTOM = (era_norm, cell_norm, 0.0, 0.0)

uniform sampler2D enum_lut : filter_nearest, repeat_disable;
uniform sampler2D dyn_lut : filter_nearest, repeat_disable;
uniform vec2 lut_dims = vec2(1.0);
uniform float cell_count = 1.0;
uniform float camera_zoom = 1.0;
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform float tod_exposure = 1.0;

#include "res://shaders/include/material_constants.gdshaderinc"
#include "res://shaders/include/tonemap.gdshaderinc"
#define PK_WORLD_LIGHTING_FIELD
#include "res://shaders/include/world_lighting_field.gdshaderinc"
#include "res://shaders/include/road_cell.gdshaderinc"

varying vec2 v_local;
varying flat vec2 v_meta; // era_norm, cell_norm
varying vec2 v_map_uv;

void vertex() {
	v_local = VERTEX; // Quad in [-1, 1] x [-1, 1]
	v_meta = INSTANCE_CUSTOM.rg;
	vec2 world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	v_map_uv = (world_pos - world_origin) / max(world_size, vec2(0.0001));
}

void fragment() {
	float zoom_a = smoothstep(0.18, 0.34, camera_zoom);
	if (zoom_a < 0.01) discard;

	vec2 cell_uv = road_cell_uv(v_map_uv);
	vec4 knowledge = texture(enum_lut, cell_uv);
	if (knowledge.a < 0.04) discard;
	bool live = knowledge.a > 0.88;
	vec4 dyn = texture(dyn_lut, cell_uv);

	float ax = abs(v_local.x);
	float ay = abs(v_local.y);
	// Soft cast shadow band offset slightly downward (+y)
	float deck_mask = (1.0 - smoothstep(0.86, 1.0, ax)) * (1.0 - smoothstep(0.62, 0.78, ay));
	float parapet = smoothstep(0.46, 0.62, ay) * (1.0 - smoothstep(0.64, 0.78, ay)) * (1.0 - smoothstep(0.86, 1.0, ax));
	float shadow_mask = (1.0 - smoothstep(0.86, 1.0, ax)) * smoothstep(0.55, 0.75, v_local.y) * (1.0 - smoothstep(0.85, 1.0, v_local.y));

	float era = v_meta.x * 10.0;
	vec3 deck_col = era < 2.5 ? vec3(0.49, 0.38, 0.26)
		: (era < 7.0 ? vec3(0.64, 0.60, 0.52) : vec3(0.56, 0.57, 0.56));
	float planks = v_local.x * (era < 2.5 ? 8.0 : 4.0);
	float detail = 1.0 - smoothstep(0.22, 0.48, fwidth(planks));
	float joint = 1.0 - smoothstep(0.04, 0.16, abs(fract(planks) - 0.5));
	deck_col *= 1.0 - detail * joint * (era < 2.5 ? 0.28 : 0.10);
	vec3 rail_col = deck_col * 0.55;
	vec3 col = mix(deck_col, rail_col, parapet);
	col += deck_col * 0.28 * parapet * smoothstep(0.76, 0.84, ax);

	if (live) {
		col = mix(col, vec3(0.84, 0.87, 0.92), clamp(dyn.b * 1.1, 0.0, 1.0) * 0.65);
	}

	if (world_lighting_active()) {
		vec4 wl = sample_world_lighting(v_map_uv);
		vec3 wl_lin = srgb_to_linear(max(world_lighting_macro_irradiance(wl), vec3(0.14)));
		col = linear_to_srgb(apply_tonemap_luminance(srgb_to_linear(col) * wl_lin * 1.08 * tod_exposure));
	}
	if (!live) {
		float gray = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(gray), col, 0.30) * 0.72;
	}

	if (deck_mask > 0.02) {
		COLOR = vec4(col, deck_mask * zoom_a);
	} else if (shadow_mask > 0.02) {
		COLOR = vec4(0.06, 0.09, 0.11, shadow_mask * 0.48 * zoom_a);
	} else {
		discard;
	}
}
