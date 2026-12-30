shader_type canvas_item;
render_mode blend_mix, unshaded;
#include "res://shaders/include/border_cells.gdshaderinc"

uniform float district_rim_scale : hint_range(0.5, 2.5, 0.05) = 1.5;
uniform float opacity = 1.0;
uniform float fill_alpha = 0.15;
uniform bool shadow = false;
varying vec2 wp;
varying vec2 local_pos;
varying vec4 tint;
varying flat ivec2 flags;

void vertex() {
	wp = VERTEX;
	local_pos = sign(UV) * (hex_size * 1.7);
	flags = ivec2(round(abs(UV))) - ivec2(1);
	tint = COLOR;
}

void fragment() {
	float pixel = max(length(dFdx(wp)), 0.0001);
	vec2 warp = border_warp(wp);
	vec2 p = local_pos + warp;
	if (outside_cell(p)) { discard; }
	vec2 normal;
	int edge;
	float d = cell_edge(p, flags.x, normal, edge);
	bool planning = flags.y != 0;
	bool dashed = flags.y == 2 || flags.y == 3;
	vec4 base = planning ? vec4(tint.rgb, flags.y == 3 ? 0.0 : 0.20)
		: vec4(mix(tint.rgb, vec3(0.98,0.95,0.88), 0.22), fill_alpha);
	if (shadow) {
		base = vec4(0.07,0.05,0.03,0.22);
	} else if (flags.x != 0 && d < pixel * (2.5 * district_rim_scale + 0.7) * 2.45) {
		float dist = border_distance(d, wp, -normal, pixel * 1.5, warp) / pixel;
		float ink = 1.0 - smoothstep(2.5 * district_rim_scale - 0.7, 2.5 * district_rim_scale + 0.7, dist);
		float rim = 1.0 - smoothstep(1.4 * district_rim_scale - 0.6, 1.4 * district_rim_scale + 0.6, dist);
		vec3 accent = planning ? tint.rgb : mix(tint.rgb, vec3(1.0,0.94,0.78), 0.55);
		float dash = dashed ? smoothstep(-0.15,0.15,sin(dot(p,vec2(-normal.y,normal.x)) * 18.85 / hex_size)) : 1.0;
		base = mix(base, vec4(mix(vec3(0.14,0.09,0.05),accent,rim),0.95), ink * dash);
	}
	COLOR = vec4(base.rgb, base.a * opacity);
}
