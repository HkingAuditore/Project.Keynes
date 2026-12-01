// 桌面高档近景原型。它只补视觉法线，不改变高度、阴影、碰撞或 GI 几何。
uniform bool terrain_erosion_rt_enabled = false;
uniform float terrain_erosion_rt_strength : hint_range(0.0, 2.0) = 0.0;
uniform float terrain_erosion_rt_softness : hint_range(0.0, 1.0) = 0.0;
uniform float terrain_erosion_rt_tile_world : hint_range(32.0, 512.0) = 160.0;
uniform float terrain_erosion_rt_amplitude : hint_range(0.0, 1.0) = 0.12;
uniform float terrain_erosion_rt_decode_scale = 1.0;

#ifdef PK_TERRAIN_EROSION_RT
uniform sampler2D terrain_erosion_rt_gradient : filter_linear_mipmap, repeat_enable;

const float TERRAIN_EROSION_RT_DIAGONAL = 0.70710678118;

float terrain_erosion_rt_cross(vec2 a, vec2 b) {
	return a.x * b.y - a.y * b.x;
}

float terrain_erosion_rt_select_axes(vec2 downhill, out vec2 first, out vec2 second) {
	vec2 axis = downhill.y < 0.0 ? -downhill : downhill;
	const vec2 east = vec2(1.0, 0.0);
	const vec2 diagonal = vec2(TERRAIN_EROSION_RT_DIAGONAL);
	const vec2 south = vec2(0.0, 1.0);
	const vec2 other_diagonal = vec2(-TERRAIN_EROSION_RT_DIAGONAL,
			TERRAIN_EROSION_RT_DIAGONAL);
	vec2 upper_angle;
	if (axis.x >= axis.y) {
		first = east; second = diagonal; upper_angle = diagonal;
	} else if (axis.x >= 0.0) {
		first = diagonal; second = south; upper_angle = south;
	} else if (-axis.x <= axis.y) {
		first = south; second = other_diagonal; upper_angle = other_diagonal;
	} else {
		first = other_diagonal; second = east; upper_angle = -east;
	}
	float lower = max(terrain_erosion_rt_cross(first, axis), 0.0);
	float upper = max(terrain_erosion_rt_cross(axis, upper_angle), 0.0);
	return smoothstep(0.0, 1.0, lower / max(lower + upper, 1e-6));
}

vec2 terrain_erosion_rt_sample_axis(
		vec2 p, vec4 derivatives, vec2 axis, float lod_scale) {
	float width = max(terrain_erosion_rt_tile_world, 32.0);
	float length = width * 2.0;
	vec2 transverse = vec2(-axis.y, axis.x);
	vec2 uv_scale = vec2(1.0 / width, 1.0 / length);
	vec2 uv = vec2(dot(p, transverse), dot(p, axis)) * uv_scale;
	vec2 dx = vec2(dot(derivatives.xy, transverse), dot(derivatives.xy, axis)) * uv_scale;
	vec2 dy = vec2(dot(derivatives.zw, transverse), dot(derivatives.zw, axis)) * uv_scale;
	// softness 直接选择已经预过滤好的更宽 mip，而不是在片元里做多 tap。
	// textureGrad 仍用屏幕导数保持各向异性，只把采样足迹放大到更柔的层。
	vec2 encoded = textureGrad(terrain_erosion_rt_gradient, uv,
			dx * lod_scale, dy * lod_scale).rg;
	vec2 gradient = (encoded * 255.0 - 128.0) * (terrain_erosion_rt_decode_scale / 127.0);
	return terrain_erosion_rt_amplitude
			* (transverse * gradient.x / width + axis * gradient.y / length);
}

vec2 terrain_erosion_rt_sample_detail(
		vec2 p, vec4 derivatives, vec2 first, vec2 second, float blend) {
	float lod_scale = 1.0 + 8.0
			* smoothstep(0.0, 1.0, clamp(terrain_erosion_rt_softness, 0.0, 1.0));
	return mix(terrain_erosion_rt_sample_axis(p, derivatives, first, lod_scale),
			terrain_erosion_rt_sample_axis(p, derivatives, second, lod_scale), blend);
}

vec3 terrain_erosion_rt_enhance_normal(vec2 wp, vec3 base_normal, float mask) {
	if (!terrain_erosion_rt_enabled || terrain_erosion_rt_strength <= 0.0 || mask <= 0.0) {
		return base_normal;
	}
	vec2 d = base_normal.xy / max(base_normal.z, 0.001);
	float slope = length(d);
	if (slope <= 0.09) {
		return base_normal;
	}
	float zoom = smoothstep(2.5, 6.0,
			terrain_erosion_rt_tile_world * 0.0625 * pk_px_per_world_unit());
	float slope_mask = smoothstep(0.09, 0.47, slope);
	float weight = mask * zoom * slope_mask * clamp(terrain_erosion_rt_strength, 0.0, 2.0);
	if (weight <= 0.0) {
		return base_normal;
	}
	vec2 first;
	vec2 second;
	float blend = terrain_erosion_rt_select_axes(d / slope, first, second);
	vec2 p = wp - world_origin;
	vec4 derivatives = vec4(dFdx(wp), dFdy(wp));
	vec2 detail = terrain_erosion_rt_sample_detail(
			p, derivatives, first, second, blend);
	detail *= weight * min(1.0, 0.5 / max(length(detail), 1e-6));
	// 粗法线的 xy 已经是最终坡向；不要在这里整体取反。旧的 -d 写法在
	// weight 刚越过零时把整片山体法线翻面，形成不受 softness/strength
	// 控制的锐利接缝。零权重现在精确还原 base_normal。
	vec3 enhanced = normalize(vec3(d.x - detail.x, 1.0, d.y - detail.y));
	if (terrain_erosion_rt_softness <= 0.001) {
		return enhanced;
	}
	// mip 负责采样源的平滑，最终法线混合负责降低局部明暗对比。
	// softness=1 仍保留三成实时沟壑，避免细节完全消失。
	float normal_softness = mix(1.0, 0.30,
			smoothstep(0.0, 1.0, terrain_erosion_rt_softness));
	return normalize(mix(base_normal, enhanced, normal_softness));
}
#else
vec3 terrain_erosion_rt_enhance_normal(vec2 wp, vec3 base_normal, float mask) {
	return base_normal;
}
#endif
