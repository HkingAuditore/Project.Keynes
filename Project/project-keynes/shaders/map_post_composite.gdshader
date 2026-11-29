shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D world_screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform vec2 thresholds = vec2(0.86, 0.99);
uniform float strength = 0.10;
uniform float radius_scale = 1.0;
uniform bool wide = false;

vec3 highlight(vec2 uv, float lod) {
	vec3 color = textureLod(world_screen, uv, lod).rgb;
	float luminance = dot(color, vec3(0.2126, 0.7152, 0.0722));
	return color * smoothstep(thresholds.x, thresholds.y, luminance);
}

vec3 gather(vec2 uv, vec2 x, vec2 y, float lod) {
	return (highlight(uv - x, lod) + highlight(uv + x, lod)
		+ highlight(uv - y, lod) + highlight(uv + y, lod)) * 0.25;
}

void fragment() {
	vec4 base = textureLod(world_screen, SCREEN_UV, 0.0);
	vec2 pixel = SCREEN_PIXEL_SIZE * radius_scale;
	vec3 glow = gather(SCREEN_UV, vec2(pixel.x, 0.0) * 8.0, vec2(0.0, pixel.y) * 8.0, 1.0);
	if (wide) {
		vec2 diagonal = pixel * 9.0;
		glow = mix(glow, gather(SCREEN_UV, diagonal, vec2(diagonal.x, -diagonal.y), 2.0), 0.35);
	}
	COLOR = vec4(base.rgb + (vec3(1.0) - base.rgb) * glow * strength, base.a);
}
