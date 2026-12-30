shader_type canvas_item;
render_mode blend_mix, unshaded;

#include "res://shaders/include/shader_quality.gdshaderinc"

#include "res://shaders/include/border_cells.gdshaderinc"

// 烘焙模式 UV 编码格界掩码。无烘焙场时沿用梯形网格的世界距离。
uniform float ribbon_world_width = 13.6;
// 当前期望的世界线宽，由 GDScript 每帧按 zoom 推送。
uniform float border_world_width = 3.6;
uniform float border_width_scale : hint_range(0.1, 1.5, 0.01) = 0.65;
uniform float border_min_px : hint_range(0.5, 5.0, 0.1) = 2.3;
uniform float border_max_px : hint_range(1.0, 12.0, 0.1) = 5.5;
// 深色外套在总线宽里的占比（靠国界线一侧）。
uniform float outline_ratio : hint_range(0.0, 0.9) = 0.28;
uniform vec4 outline_color : source_color = vec4(0.05, 0.028, 0.012, 1.0);
uniform sampler2D frontier_grain : repeat_enable, filter_linear_mipmap;
uniform vec2 frontier_pulse_center = vec2(-100000.0);
uniform float frontier_pulse_age = 2.0;
uniform float frontier_pulse_radius = 44.0;
uniform float frontier_wrap_period = 0.0;
uniform float overall_alpha : hint_range(0.0, 1.0) = 1.0;
// 国色带向内侧渐隐的残留强度（1 = 不渐隐）。
uniform float inner_fade : hint_range(0.0, 1.0) = 0.82;
// 国色带亮度增益：让色带在深色外套旁边跳出来。
uniform float band_gain : hint_range(0.5, 2.0) = 1.55;
uniform bool thematic_overlay = false;
uniform bool cell_mesh = false;
varying vec2 v_data;
varying vec3 v_color;
varying vec2 v_world;
varying flat int edge_mask;
varying flat int shared_mask;

void vertex() {
	v_color = COLOR.rgb;
	v_world = VERTEX;
	v_data = cell_mesh ? sign(UV) * (hex_size * 1.7) : UV;
	edge_mask = int(round(abs(UV.x))) - 1;
	shared_mask = int(round(abs(UV.y))) - 1;
}

void fragment() {
	float pixel_world = max(length(dFdx(v_world)), 0.0001);
	float screen_radius = hex_size / pixel_world;
	float far_view = 1.0 - smoothstep(16.0, 76.0, screen_radius);
	float aa = pixel_world * 0.82;
	float w = clamp(border_world_width * border_width_scale, border_min_px * pixel_world, max(border_min_px, border_max_px) * pixel_world);
	if (thematic_overlay) { w *= 0.72; }
	float wash_width = min(ribbon_world_width * 0.78, w * 3.2);
	float extent = max(wash_width, w + aa);
	float dn = v_data.y;
	bool frontier = false;
	if (cell_mesh) {
		if (edge_mask == 0 && (thematic_overlay || far_view == 0.0)) { discard; }
		vec2 warp = border_warp(v_world);
		vec2 p = v_data + warp;
		if (outside_cell(p)) { discard; }
		dn = extent + aa;
		if (edge_mask != 0) {
			vec2 normal;
			int edge;
			float d = cell_edge(p, edge_mask, normal, edge);
			frontier = (shared_mask & (1 << edge)) == 0;
			dn = d;
			if (d < (w + aa) * 2.45) {
				dn = border_distance(d, v_world, -normal, w * 0.65, warp);
			}
		}
		if ((far_view == 0.0 && dn >= extent) || (thematic_overlay && dn > w + aa)) { discard; }
	}
	vec2 paper = v_world;
	if (frontier_wrap_period > 0.001) {
		paper.x = mod(paper.x, frontier_wrap_period);
	}
	float grain = 0.5;
#ifndef PK_QUALITY_LOW
	grain = textureLod(frontier_grain, paper * 0.055, max(0.0, log2(pixel_world * 0.055 * float(textureSize(frontier_grain, 0).x)))).r;
#endif
	// 远景用整片国色，近景仅在内沿留一层水彩。专题图保留墨线。
	float fill = cell_mesh ? 0.54 * far_view : 0.0;
	float wash = 1.0 - smoothstep(w * 0.48, max(wash_width, w), dn);
	float base = thematic_overlay ? 0.0 : (fill + (1.0 - fill) * wash * 0.26);
	vec3 dye = v_color * (0.96 + 0.08 * grain);
	float casing = max(w * outline_ratio, pixel_world * 0.63);
	float ink = 1.0 - smoothstep(casing - aa, casing + aa, dn);
	float crest = 1.0 - smoothstep(0.0, aa * 1.35, abs(dn - casing - aa));
	float line = 1.0 - smoothstep(w - aa, w + aa, dn);
	vec3 pigment = mix(dye * band_gain, vec3(1.0, 0.94, 0.79), crest * 0.36);
	// 无主地和海岸降低墨色对比，邻国之间保留双侧色带。
	vec3 ink_color = frontier ? mix(outline_color.rgb, dye, 0.37) : outline_color.rgb;
	vec3 stroke = mix(pigment, ink_color, ink);
	float stroke_alpha = line * mix(0.76 + inner_fade * 0.16, outline_color.a, ink);
	if (!cell_mesh) { stroke_alpha *= smoothstep(-aa, aa, dn); }
	if (frontier) { stroke_alpha *= 0.83; }
	if (thematic_overlay) { stroke_alpha *= 0.73; }
	float alpha = stroke_alpha + base * (1.0 - stroke_alpha);
	vec3 col = mix(dye, stroke, stroke_alpha / max(alpha, 0.0001));
	// One short, local frontier catch-light after an authoritative landing.
	vec2 delta = v_world - frontier_pulse_center;
	if (frontier_wrap_period > 0.001) {
		delta.x = mod(delta.x + frontier_wrap_period * 0.5, frontier_wrap_period) - frontier_wrap_period * 0.5;
	}
	float pulse_time = clamp(frontier_pulse_age / 1.8, 0.0, 1.0);
	float local_mask = 1.0 - smoothstep(frontier_pulse_radius * 0.3, frontier_pulse_radius, length(delta));
	float catchlight = sin(pulse_time * 3.14159265) * local_mask;
	col = mix(col, vec3(1.0, 0.91, 0.60), catchlight * 0.72);
	alpha *= overall_alpha;

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), clamp(alpha, 0.0, 1.0));
}
