shader_type canvas_item;
render_mode unshaded;

// Convoys use a rotated instance at the segment midpoint. Trade routes supply
// world positions via a path texture. Compile the unused route and samplers out.
#ifndef PK_INSTANCE_SHADOW
uniform sampler2DArray vehicle_sprites : source_color, filter_linear_mipmap, repeat_disable;
#endif
uniform float wall_seconds = 0.0;
uniform bool reduced_motion = false;
uniform float layer_alpha = 1.0;
#ifdef PK_MILITARY_CONVOY
uniform float vehicle_world_size = 18.0;
uniform float travel_speed = 9.0;
#ifndef PK_INSTANCE_SHADOW
uniform vec4 risk_tint : source_color = vec4(0.84, 0.34, 0.18, 1.0);
varying flat float risk;
#endif
const float ALPHA_CUTOFF = 0.002;
#else
uniform sampler2D path_texture : filter_nearest, repeat_disable;
uniform sampler2D visibility_texture : filter_nearest, repeat_disable;
uniform vec4 route_info[32]; // point count, length, last observed wall second, active
uniform float visual_seconds = 0.0;
uniform float camera_x = 0.0;
uniform float wrap_period = 0.0;
uniform float map_width = 1.0;
uniform bool fog_enabled = false;
uniform float vehicle_size = 24.0;
uniform float travel_speed = 11.0;
uniform float stale_fade_seconds = 2.0;
const float ALPHA_CUTOFF = 0.001;
#endif

#ifdef PK_INSTANCE_SHADOW
uniform float shadow_strength = 0.32;
uniform float shadow_height_ratio = 0.12;
uniform vec4 shadow_shapes[12]; // occupied UV center.xy and size.zw, from UITokens
uniform float shadow_heights[12];
uniform float shadow_max_length_ratio = 0.60;
uniform vec2 shadow_footprint = vec2(0.95, 0.90);
uniform float shadow_edge_softness = 0.35;
uniform vec4 shadow_color : source_color = vec4(0.11, 0.13, 0.17, 1.0);
#endif
#include "res://shaders/include/terrain_instance_lighting.gdshaderinc"
#ifdef PK_INSTANCE_SHADOW
#include "res://shaders/include/instance_shadow.gdshaderinc"
#endif

varying flat float sprite_row;
varying flat float vehicle_alpha;
#ifndef PK_INSTANCE_SHADOW
varying flat vec3 vehicle_light;
#endif
varying vec2 sprite_uv;

#ifndef PK_INSTANCE_SHADOW
// One canonical east-facing TRUE vertical view per vehicle. Rotating the quad
// gives every heading without mixing oblique frames or stretching the art.
vec4 sample_vehicle(vec2 uv) {
	// Separate mip chains keep adjacent vehicle silhouettes out of this sprite.
	float style = clamp(sprite_row, 0.0, 11.0);
	return texture(vehicle_sprites, vec3(uv, style));
}

#endif
#ifndef PK_MILITARY_CONVOY
float cell_visible(float payload) {
	if (!fog_enabled) { return 1.0; }
	int cell = int(round(payload)) / 4;
	int width = max(1, int(map_width));
	// MapData visibility bytes are 0/1, normalized R8 reads 1 as 1/255.
	return step(0.001, texelFetch(visibility_texture, ivec2(cell % width, cell / width), 0).r);
}

#endif

void vertex() {
#ifdef PK_MILITARY_CONVOY
	// INSTANCE_CUSTOM = vehicle style, risk, span, phase.
	sprite_row = clamp(INSTANCE_CUSTOM.x, 0.0, 11.0);
#ifndef PK_INSTANCE_SHADOW
	risk = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
#endif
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
	vec2 direction = basis_x / len_x;
	vec2 across = basis_y / len_y;
	vec2 center = MODEL_MATRIX[3].xy + direction * along_offset;

	vehicle_alpha = layer_alpha * end_fade;
	float size = vehicle_world_size;
#else
	int row = clamp(int(INSTANCE_CUSTOM.x), 0, 31);
	vec4 info = route_info[row];
	int count = clamp(int(info.x), 2, 1024);
	float phase = INSTANCE_CUSTOM.y;
	float progress = reduced_motion ? phase : fract(phase + visual_seconds * travel_speed / max(info.y, 1.0));
	float distance = progress * info.y;
	int low = 0;
	int high = count - 1;
	for (int i = 0; i < 10; i++) {
		int mid = (low + high + 1) / 2;
		float cost = texelFetch(path_texture, ivec2(mid, row), 0).b;
		if (cost <= distance) { low = mid; } else { high = mid - 1; }
	}
	int edge = min(low, count - 2);
	vec4 a = texelFetch(path_texture, ivec2(edge, row), 0);
	vec4 b = texelFetch(path_texture, ivec2(edge + 1, row), 0);
	float t = clamp((distance - a.b) / max(b.b - a.b, 0.001), 0.0, 1.0);
	vec2 center = mix(a.rg, b.rg, t);
	if (wrap_period > 0.0) { center.x += round((camera_x - center.x) / wrap_period) * wrap_period; }
	vec2 direction = b.rg - a.rg;
	direction = normalize(direction + vec2(0.000001, 0.0));
	vec2 across = vec2(-direction.y, direction.x);
	int mode = int(round(a.a)) % 4;
	sprite_row = INSTANCE_CUSTOM.z + float(mode);
	vec4 first = texelFetch(path_texture, ivec2(0, row), 0);
	vec4 last = texelFetch(path_texture, ivec2(count - 1, row), 0);
	float visible = cell_visible(a.a) * cell_visible(b.a) * cell_visible(first.a) * cell_visible(last.a);
	float stale = info.w > 0.5 ? 1.0 : 1.0 - clamp((wall_seconds - info.z) / stale_fade_seconds, 0.0, 1.0);
	vehicle_alpha = visible * stale * layer_alpha;
	// Every vertex evaluates the SAME caravan center; no per-pixel terrain/TOD
	// fetches. Both passes share the immutable path and visibility textures.
	float size = vehicle_size;
#endif
	TerrainInstanceLight lighting = eval_terrain_instance_lighting(center);
#ifndef PK_INSTANCE_SHADOW
	vehicle_light = lighting.color;
#endif
	sprite_uv = VERTEX + vec2(0.5);
	vec2 scale = vec2(size, size * 0.5);
	vec2 local = VERTEX * scale;
#ifdef PK_INSTANCE_SHADOW
#ifdef PK_MILITARY_CONVOY
	int style = int(floor(sprite_row + 0.5));
#else
	int style = clamp(int(sprite_row), 0, 11);
#endif
	vec4 shape = shadow_shapes[style];
	vec2 foot = (shape.xy - vec2(0.5)) * scale;
	vec2 footprint = scale * max(shape.zw * shadow_footprint, vec2(0.01));
	vec2 shift = instance_shadow_shift(lighting, size, shadow_heights[style]);
	vec2 offset = vec2(dot(shift, direction), dot(shift, across));
	local = VERTEX * (footprint + abs(offset)) + foot + offset * 0.5;
	vehicle_alpha *= instance_shadow_strength(lighting);
#endif
#ifdef PK_MILITARY_CONVOY
	VERTEX = local + vec2(along_offset, 0.0);
#else
	VERTEX = center + direction * local.x + across * local.y;
#endif
}

void fragment() {
	if (vehicle_alpha <= ALPHA_CUTOFF) { discard; }
#ifdef PK_INSTANCE_SHADOW
	COLOR = instance_shadow_color(sprite_uv, vehicle_alpha);
#else
	vec4 paint = sample_vehicle(sprite_uv);
	if (paint.a < 0.025) { discard; }
#ifdef PK_MILITARY_CONVOY
	if (risk > 0.35) {
		float wash = clamp((risk - 0.35) / 0.65, 0.0, 1.0) * 0.28;
		paint.rgb = mix(paint.rgb, risk_tint.rgb, wash);
	}
#endif
	COLOR = vec4(paint.rgb * vehicle_light, paint.a * vehicle_alpha);
#endif
}
