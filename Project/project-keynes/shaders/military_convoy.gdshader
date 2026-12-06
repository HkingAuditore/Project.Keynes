shader_type canvas_item;
render_mode blend_mix, unshaded;

// ════════════════════════════════════════════════════════════════════════
// military_convoy.gdshader — 军需补给车队（z=9）
//
// 直接沿用贸易商队（TradeActivityLayer / vehicles_topdown_v2.png）的俯视
// 精绘载具与共享地图光照（terrain_instance_lighting.gdshaderinc）+ 太阳投影，
// 消除无光照程序化粉块与城心重叠问题。
//
//   INSTANCE_CUSTOM = (sprite_row 0..11, risk 0..1, travel_span, phase_seed)
//   MODEL_MATRIX    = 路线中点位置 + 航向旋转（单位缩放，由 vehicle_world_size 控尺）
// ════════════════════════════════════════════════════════════════════════

uniform sampler2DArray vehicle_sprites : source_color, filter_linear_mipmap, repeat_disable;
uniform float vehicle_world_size = 18.0;
uniform float wall_seconds = 0.0;
uniform bool reduced_motion = false;
uniform float layer_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float travel_speed = 9.0;
uniform vec4 risk_tint : source_color = vec4(0.84, 0.34, 0.18, 1.0);

uniform bool shadow_pass = false;
uniform float shadow_strength = 0.32;
uniform float shadow_height_ratio = 0.12;
uniform vec4 shadow_shapes[12];
uniform float shadow_heights[12];
uniform float shadow_max_length_ratio = 0.60;
uniform vec2 shadow_footprint = vec2(0.95, 0.90);
uniform float shadow_edge_softness = 0.35;
uniform vec4 shadow_color : source_color = vec4(0.11, 0.13, 0.17, 1.0);

#include "res://shaders/include/terrain_instance_lighting.gdshaderinc"

varying flat float v_sprite_row;
varying flat float v_risk;
varying flat float v_alpha;
varying flat vec3 v_light;
varying vec2 v_sprite_uv;

void vertex() {
	v_sprite_row = clamp(INSTANCE_CUSTOM.x, 0.0, 11.0);
	v_risk = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	float span = max(INSTANCE_CUSTOM.z, 0.0);
	float phase = INSTANCE_CUSTOM.w;

	float t = 0.5;
	float end_fade = 1.0;
	float along_offset = 0.0;
	if (span > 1.0) {
		t = reduced_motion ? 0.5 : fract(phase + wall_seconds * travel_speed / max(span, 24.0));
		along_offset = (t - 0.5) * span;
		end_fade = smoothstep(0.0, 0.16, t) * (1.0 - smoothstep(0.84, 1.0, t));
	}

	vec2 basis_x = MODEL_MATRIX[0].xy;
	vec2 basis_y = MODEL_MATRIX[1].xy;
	float len_x = max(length(basis_x), 0.0001);
	float len_y = max(length(basis_y), 0.0001);
	vec2 dir = basis_x / len_x;
	vec2 across = basis_y / len_y;
	vec2 world_center = MODEL_MATRIX[3].xy + dir * along_offset;

	TerrainInstanceLight lighting = eval_terrain_instance_lighting(world_center);
	v_light = lighting.color;
	v_alpha = layer_alpha * end_fade;
	v_sprite_uv = VERTEX + vec2(0.5);

	vec2 scale = vec2(vehicle_world_size, vehicle_world_size * 0.5);
	if (shadow_pass) {
		int style = clamp(int(floor(v_sprite_row + 0.5)), 0, 11);
		vec4 shape = shadow_shapes[style];
		vec2 foot_offset = (shape.xy - vec2(0.5)) * scale;
		vec2 shadow_scale = scale * max(shape.zw * shadow_footprint, vec2(0.01));
		float relative_height = shadow_heights[style];
		float height = vehicle_world_size * shadow_height_ratio * relative_height;
		vec2 world_shift = -lighting.sun_dir.xy / max(lighting.sun_dir.z, 0.15) * height;
		float max_shift = vehicle_world_size * shadow_max_length_ratio * relative_height;
		world_shift *= min(1.0, max_shift / max(length(world_shift), 0.001));
		vec2 local_shift = vec2(dot(world_shift, dir), dot(world_shift, across));
		vec2 expanded = vec2(1.0) + abs(local_shift) / max(shadow_scale, vec2(0.001));
		VERTEX = VERTEX * expanded * shadow_scale + foot_offset + local_shift * 0.5 + vec2(along_offset, 0.0);
		v_alpha *= shadow_strength * lighting.local_day
			* lighting.direct_visibility
			* smoothstep(0.0, 0.15, lighting.sun_dir.z)
			* (visual_quality >= 2 ? 1.0 : 0.0);
	} else {
		VERTEX = VERTEX * scale + vec2(along_offset, 0.0);
	}
}

void fragment() {
	if (v_alpha <= 0.002) {
		discard;
	}
	if (shadow_pass) {
		float radius = length((v_sprite_uv - vec2(0.5)) * 2.0);
		float coverage = 1.0 - smoothstep(1.0 - shadow_edge_softness, 1.0, radius);
		if (coverage * v_alpha < 0.003) {
			discard;
		}
		COLOR = vec4(shadow_color.rgb, coverage * v_alpha * shadow_color.a);
	} else {
		vec4 paint = texture(vehicle_sprites, vec3(v_sprite_uv, v_sprite_row));
		if (paint.a < 0.025) {
			discard;
		}
		if (v_risk > 0.35) {
			float wash = clamp((v_risk - 0.35) / 0.65, 0.0, 1.0) * 0.28;
			paint.rgb = mix(paint.rgb, risk_tint.rgb, wash);
		}
		COLOR = vec4(paint.rgb * v_light, paint.a * v_alpha);
	}
}
