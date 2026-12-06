// data_overlay_vector_arrow.gdshader
// 风向 / 洋流地图 Overlay 的动态流向箭头着色器（挂在 MultiMeshInstance2D 上）。
// 通过 INSTANCE_CUSTOM 接收每格数据：
//   R = 归一化强度 (0..1)
//   G = 确定性相位偏移 (0..1)，避免全图箭头同步闪烁
//   B = 模式标识（0 = 风向 WIND_DIR，1 = 洋流 OCEAN_CURRENT_DIR）
//   A = 预留
// 使用双相错位滑行箭头（two-phase conveyor chevron），让箭头沿真实方向
// 持续平滑流动且永不空窗，外带深色描边以保证在各类地形/海面上的可读性。
shader_type canvas_item;
render_mode blend_mix, unshaded;

uniform float base_alpha = 0.92;
uniform float anim_speed_scale = 1.0;

varying vec4 v_custom;
varying vec2 v_local_pos;

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
	return length(pa - ba * h);
}

// 朝向 +X 的流线型箭头 SDF：带细长箭杆和内收 chevron 箭翼。
float sd_arrow(vec2 p, float len_scale) {
	float tip_x = 0.26 * len_scale;
	float tail_x = -0.24 * len_scale;
	float neck_x = tip_x - 0.05 * len_scale;
	float wing_x = tip_x - 0.19 * len_scale;
	float wing_y = 0.145 * len_scale;

	float shaft_t = clamp((p.x - tail_x) / max(neck_x - tail_x, 1e-4), 0.0, 1.0);
	float shaft_r = mix(0.020, 0.036, shaft_t) * len_scale;
	float d_shaft = sd_segment(p, vec2(tail_x, 0.0), vec2(neck_x, 0.0)) - shaft_r;

	float wing_r = 0.029 * len_scale;
	float d_wing_top = sd_segment(p, vec2(tip_x, 0.0), vec2(wing_x, wing_y)) - wing_r;
	float d_wing_bot = sd_segment(p, vec2(tip_x, 0.0), vec2(wing_x, -wing_y)) - wing_r;

	return min(d_shaft, min(d_wing_top, d_wing_bot));
}

vec3 wind_arrow_color(float intensity) {
	float v = clamp(intensity, 0.0, 1.0);
	vec3 c0 = vec3(0.86, 0.94, 0.99);  // 微风：浅雾白蓝
	vec3 c1 = vec3(0.99, 0.87, 0.40);  // 中风：暖金黄
	vec3 c2 = vec3(0.98, 0.46, 0.16);  // 强风：亮琥珀橙
	if (v < 0.5) {
		return mix(c0, c1, v * 2.0);
	}
	return mix(c1, c2, (v - 0.5) * 2.0);
}

vec3 ocean_arrow_color(float intensity) {
	float v = clamp(intensity, 0.0, 1.0);
	vec3 c0 = vec3(0.45, 0.78, 0.98);  // 缓流：浅海蓝
	vec3 c1 = vec3(0.24, 0.94, 0.88);  // 中流：亮碧青
	vec3 c2 = vec3(0.94, 0.99, 0.82);  // 急流：亮海沫白黄
	if (v < 0.5) {
		return mix(c0, c1, v * 2.0);
	}
	return mix(c1, c2, (v - 0.5) * 2.0);
}

vec4 eval_arrow_phase(
	vec2 p,
	float t,
	float len_scale,
	vec3 fill_rgb,
	vec3 outline_rgb
) {
	float env = smoothstep(0.0, 0.26, t) * (1.0 - smoothstep(0.66, 1.0, t));
	float ox = mix(-0.22, 0.22, t);
	vec2 q = p - vec2(ox, 0.0);

	float d = sd_arrow(q, len_scale);
	float aa = max(fwidth(d), 0.010);
	float fill_mask = 1.0 - smoothstep(-aa * 0.4, aa * 0.8, d);
	float outline_w = 0.026 * len_scale;
	float outline_mask = 1.0 - smoothstep(outline_w - aa * 0.4, outline_w + aa * 0.8, d);

	// 箭尖方向略微提亮，强化指向感
	float tip_boost = smoothstep(-0.18 * len_scale, 0.24 * len_scale, q.x);
	vec3 body_rgb = mix(fill_rgb * 0.92, min(fill_rgb * 1.12, vec3(1.0)), tip_boost);
	vec3 rgb = mix(outline_rgb, body_rgb, fill_mask);
	float alpha = outline_mask * env;
	return vec4(rgb, alpha);
}

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_local_pos = VERTEX;
}

void fragment() {
	vec2 p = vec2(v_local_pos.x * 1.24, v_local_pos.y * 0.72);
	float intensity = clamp(v_custom.r, 0.0, 1.0);
	float phase = v_custom.g;
	bool is_ocean = v_custom.b >= 0.5;

	float len_scale = mix(0.76, 1.12, intensity);
	float speed = mix(0.32, 0.90, intensity) * anim_speed_scale;

	vec3 fill_rgb = is_ocean ? ocean_arrow_color(intensity) : wind_arrow_color(intensity);
	vec3 outline_rgb = is_ocean ? vec3(0.04, 0.13, 0.24) : vec3(0.10, 0.12, 0.16);

	float t0 = fract(TIME * speed + phase);
	float t1 = fract(TIME * speed + phase + 0.5);

	vec4 a0 = eval_arrow_phase(p, t0, len_scale, fill_rgb, outline_rgb);
	vec4 a1 = eval_arrow_phase(p, t1, len_scale, fill_rgb, outline_rgb);

	// 叠加两相箭头（取较亮/前移相优先的柔和混合）
	float out_a = clamp(a0.a + a1.a * (1.0 - a0.a), 0.0, 1.0);
	vec3 out_rgb = vec3(0.0);
	if (out_a > 0.001) {
		out_rgb = (a0.rgb * a0.a + a1.rgb * a1.a * (1.0 - a0.a)) / out_a;
	}

	float strength_alpha = mix(0.62, 1.0, intensity);
	COLOR = vec4(out_rgb, out_a * strength_alpha * base_alpha);
}
