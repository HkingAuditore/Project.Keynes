shader_type canvas_item;
render_mode blend_mix, unshaded;

#include "res://shaders/include/shader_quality.gdshaderinc"

#include "res://shaders/include/border_cells.gdshaderinc"

// 每格的样式低六位为行政区内部边，高两位为外国和有治所辖区。
uniform float seam_world_width = 1.15;
uniform float bevel_world_width = 3.8;
uniform float seam_width_scale : hint_range(0.5, 2.5, 0.05) = 1.45;
uniform float bevel_width_scale : hint_range(0.5, 2.0, 0.05) = 1.2;
uniform float foreign_width_scale : hint_range(0.2, 1.0) = 0.65;
uniform vec4 seam_color : source_color = vec4(0.16, 0.11, 0.07, 0.84);
uniform vec4 foreign_seam_color : source_color = vec4(0.16, 0.15, 0.14, 0.26);
uniform float bevel_alpha : hint_range(0.0, 1.0) = 0.34;
uniform float foreign_bevel_alpha : hint_range(0.0, 1.0) = 0.10;
varying vec2 local_pos;
varying vec2 world_pos;
varying vec4 v_color;
varying flat ivec2 flags;

void vertex() {
	world_pos = VERTEX;
	local_pos = sign(UV) * (hex_size * 1.7);
	flags = ivec2(round(abs(UV))) - ivec2(1);
	v_color = COLOR;
}

void fragment() {
	float pixel = max(length(dFdx(world_pos)), 0.0001);
	vec2 warp = border_warp(world_pos);
	vec2 p = local_pos + warp;
	if (outside_cell(p)) { discard; }
	vec2 normal;
	int edge;
	float d = cell_edge(p, flags.x, normal, edge);
	float is_foreign = float((flags.y >> 6) & 1);
	float has_bevel = float((flags.y >> 7) & 1);
	float has_seam = float((flags.y >> edge) & 1);
	float w_scale = mix(1.0, foreign_width_scale, is_foreign);
	float sw = min(seam_world_width * seam_width_scale, hex_size * 0.12) * w_scale;
	float bw = clamp(bevel_world_width * bevel_width_scale * w_scale, sw * 1.4, hex_size * 0.24 * w_scale);
	float aa = pixel * 0.75;
	if (d > (bw + aa) * 2.45) { discard; }
	float dn = border_distance(d, world_pos, -normal, max(pixel, sw), warp);
	float outer = smoothstep(-aa, aa, d);
	float seam_inner = 1.0 - smoothstep(sw - aa, sw + aa, dn);
	float seam_mask = outer * seam_inner * has_seam;

	float bevel_inv = 1.0 - clamp(dn / bw, 0.0, 1.0);
	float bevel_falloff = bevel_inv * bevel_inv;
	float b_alpha = outer * bevel_falloff * mix(bevel_alpha, foreign_bevel_alpha, is_foreign) * has_bevel;
	vec3 bevel_rgb = v_color.rgb * 0.52;

	vec4 s_col = mix(seam_color, foreign_seam_color, is_foreign);
	float s_alpha = seam_mask * s_col.a;

	// 墨线压在水彩收边之上（标准 Porter-Duff src-over 合成）。
	float out_alpha = s_alpha + b_alpha * (1.0 - s_alpha);
	vec3 premul = s_col.rgb * s_alpha + bevel_rgb * b_alpha * (1.0 - s_alpha);
	vec3 out_rgb = premul / max(out_alpha, 0.0001);

	COLOR = vec4(clamp(out_rgb, vec3(0.0), vec3(1.0)), clamp(out_alpha * mix(0.62, 1.0, smoothstep(15.0, 48.0, hex_size / pixel)), 0.0, 1.0));
}
