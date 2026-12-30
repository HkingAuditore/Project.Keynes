shader_type canvas_item;
render_mode unshaded;
#include "res://shaders/include/border_field.gdshaderinc"

uniform vec2 selection_center;
uniform vec2 lift_shift = vec2(0.0);
uniform float lift_scale = 1.0;
uniform int hidden_edges = 0;
uniform float opacity = 1.0;
uniform vec4 line_color : source_color;
uniform vec4 inner_color : source_color;
uniform vec4 fill_color : source_color;
uniform float line_width = 2.2;
uniform bool hovering = false;
varying vec2 wp;

void vertex() {
	wp = VERTEX;
}

void fragment() {
	vec2 p = wp - selection_center - lift_shift;
	if (wrap_period_x > 0.0001) {
		p.x -= round(p.x / wrap_period_x) * wrap_period_x;
	}
	p /= lift_scale;
	vec2 source = p + selection_center;
	vec2 warp = border_warp(source);
	p += warp;
	vec2 quadrant = sign(p);
	p = abs(p);
	float diagonal = dot(p, vec2(0.5, 0.8660254));
	float d = max(p.x, diagonal) - 0.8660254 * hex_size;
	float pixel_world = max(length(dFdx(wp)), 0.0001);
	vec2 normal = p.x > diagonal ? vec2(1.0, 0.0) : vec2(0.5, 0.8660254);
	d = border_distance(d, source, quadrant * normal, pixel_world * 1.5, warp);
	float aa = pixel_world * 0.75;
	float half_width = clamp(line_width * 0.42, aa, 1.25 * pixel_world);
	if (hovering) { half_width = 1.86 * pixel_world; }
	float ink = 1.0 - smoothstep(half_width, half_width + (hovering ? 0.5 : 1.3) * pixel_world + aa, abs(d));
	float gold = 1.0 - smoothstep(half_width - aa, half_width + aa, abs(d));
	float glint = 1.0 - smoothstep(0.0, 0.65 * pixel_world + aa, abs(d));
	vec4 col = mix(vec4(fill_color.rgb, fill_color.a * (1.0 - step(0.0, d))), vec4(0.08, 0.045, 0.015, 0.82), ink);
	col = mix(col, hovering ? vec4(1.0, 0.96, 0.83, 0.86) : line_color, gold);
	col.rgb = mix(col.rgb, inner_color.rgb, inner_color.a * glint);
	if (hidden_edges != 0) {
		int edge = p.x > diagonal ? (quadrant.x > 0.0 ? 0 : 3)
			: (quadrant.y < 0.0 ? (quadrant.x > 0.0 ? 1 : 2) : (quadrant.x > 0.0 ? 5 : 4));
		if ((hidden_edges & (1 << edge)) != 0) {
			col = vec4(fill_color.rgb, fill_color.a * (1.0 - step(0.0, d)));
		}
	}
	COLOR = vec4(col.rgb, col.a * opacity);
}
