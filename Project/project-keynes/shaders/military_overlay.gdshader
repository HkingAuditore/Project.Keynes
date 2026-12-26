shader_type canvas_item;
render_mode blend_mix, unshaded;

#include "res://shaders/include/shader_quality.gdshaderinc"

uniform float wrap_period_x = 0.0;
uniform float wall_seconds = 0.0;
uniform float layer_alpha : hint_range(0.0, 1.0) = 1.0;
#ifndef PK_OVERLAY_OCCUPATION
uniform bool reduced_motion = false;
#endif

#include "res://shaders/include/military_paper_common.gdshaderinc"

#ifdef PK_OVERLAY_OCCUPATION
// 占领斜线。地图索引图 G/B 解码格号，LUT 的 RGBA 依次为占领者、强度、差异和有效性。
uniform sampler2D map_index_atlas : filter_nearest, repeat_disable;
uniform sampler2D occupation_lut : filter_nearest, repeat_disable;
uniform vec2 lut_dims = vec2(1.0, 1.0);
uniform bool has_lut = false;
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float hatch_spacing = 10.5;     // 世界单位
uniform float hatch_line_ratio : hint_range(0.05, 0.9) = 0.38;
uniform float hatch_opacity : hint_range(0.0, 1.0) = 0.85;
uniform vec4 paper_tint : source_color = vec4(0.96, 0.93, 0.86, 1.0);
uniform float player_slot = -1.0;
uniform vec4 player_color : source_color = vec4(0.90, 0.73, 0.38, 1.0);
uniform sampler2D frontier_grain : repeat_enable, filter_linear_mipmap;

varying vec2 v_uv;


vec2 occ_wrap_uv(vec2 uv) {
	if (wrap_period_x <= 0.0001) {
		return clamp(uv, vec2(0.0), vec2(1.0));
	}
	float world_x = world_origin.x + uv.x * world_size.x;
	float wrapped_x = mod(world_x, wrap_period_x);
	return vec2((wrapped_x - world_origin.x) / world_size.x, clamp(uv.y, 0.0, 1.0));
}

vec4 sample_lut(vec2 uv) {
	vec4 encoded = texture(map_index_atlas, occ_wrap_uv(uv));
	int lo = int(floor(encoded.g * 255.0 + 0.5));
	int hi = int(floor(encoded.b * 255.0 + 0.5));
	int cell_id = lo | (hi << 8);
	int capacity = int(lut_dims.x * lut_dims.y);
	if (cell_id == 65535 || cell_id < 0 || cell_id >= capacity) {
		return vec4(0.0);
	}
	int x = cell_id % int(lut_dims.x);
	int y = cell_id / int(lut_dims.x);
	vec2 lut_uv = (vec2(float(x), float(y)) + vec2(0.5)) / lut_dims;
	return texture(occupation_lut, lut_uv);
}

vec3 hatcher_ink(float slot, float seed) {
	if (abs(slot - player_slot) < 0.5) {
		return player_color.rgb;
	}
	float h = fract(slot * 0.61803398875 + 0.137);
	float s = 0.72;
	float v = 0.78;
	float c = v * s;
	float h6 = fract(h) * 6.0;
	float x = c * (1.0 - abs(mod(h6, 2.0) - 1.0));
	vec3 rgb = vec3(c, x, 0.0);
	if (h6 >= 1.0 && h6 < 2.0) { rgb = vec3(x, c, 0.0); }
	else if (h6 >= 2.0 && h6 < 3.0) { rgb = vec3(0.0, c, x); }
	else if (h6 >= 3.0 && h6 < 4.0) { rgb = vec3(0.0, x, c); }
	else if (h6 >= 4.0 && h6 < 5.0) { rgb = vec3(x, 0.0, c); }
	else if (h6 >= 5.0) { rgb = vec3(c, 0.0, x); }
	return rgb + vec3(v - c);
}

void vertex() {
	v_uv = (VERTEX - world_origin) / world_size;
}

void fragment() {
	vec4 out_color = vec4(0.0);
	if (has_lut) {
		vec4 lut = sample_lut(v_uv);
		if (lut.a >= 0.5) {
			float raw_slot = floor(lut.r * 255.0 + 0.5);
			// MilitaryOccupationLayer encodes country slot 0 as 255 to distinguish from empty 0.
			float decoded_slot = raw_slot > 254.5 ? 0.0 : raw_slot;
			vec3 ink = hatcher_ink(decoded_slot, 1.0);
			vec2 world = v_uv * world_size + world_origin;
			float lod = fwidth(world.x) * 0.6 + fwidth(world.y) * 0.6;
			// 45° 斜纹：对角坐标 + 轻微铅笔抖动，保持清晰条纹与对比度。
			float jitter = (pk_fbm(world * 0.18, lod) - 0.5) * 0.70;
			float diag = (world.x + world.y) * 0.7071 + jitter;
			float phase = fract(diag / max(hatch_spacing * 0.7071, 0.5));
			float aa = clamp(fwidth(phase), 0.0008, 0.5);
			float band = 1.0 - smoothstep(hatch_line_ratio - aa, hatch_line_ratio + aa, phase);
			// 条纹两端轻微压深描边，避免亮色占领纹在草地/平原上融掉。
			float edge = (smoothstep(0.0, aa * 1.4, phase)
				* (1.0 - smoothstep(hatch_line_ratio - aa * 1.4, hatch_line_ratio, phase)));
			// 足迹收细：条纹密到 pixel 以下时退成均匀占领色罩，避免摩尔纹。
			float fine = 1.0 - smoothstep(0.22, 0.55, aa);
			float blotch = pk_paper_blotch(world, lod);
			vec3 stamp = texture(frontier_grain, fract(world * 0.018)).rgb;
			float strength = clamp(lut.g, 0.0, 1.0);
			vec3 stripe_ink = mix(ink * 0.58, ink, 0.55);
			stripe_ink = mix(stripe_ink * 0.78, stripe_ink, edge);
			vec3 wash_col = mix(ink, paper_tint.rgb, 0.12);
			vec3 col = mix(wash_col, stripe_ink, band * fine);
			col *= 0.92 + stamp * 0.14;
			float gap_alpha = 0.12 + strength * 0.05;
			float stripe_alpha = 0.72 * band * fine;
			float zoom_out_alpha = (0.34 - gap_alpha) * (1.0 - fine);
			float alpha = (gap_alpha + stripe_alpha + zoom_out_alpha) * hatch_opacity;
			alpha *= 0.90 + blotch * 0.22;
			out_color = vec4(col * (0.94 + blotch * 0.12), clamp(alpha, 0.0, 0.90));
		}
	}
	out_color.a *= layer_alpha;
	COLOR = out_color;
}

#elif defined(PK_OVERLAY_BATTLE)
// 交战环。INSTANCE_CUSTOM 的 RGB 为进度、脉冲年龄、种子。
uniform float battle_radius = 26.0;     // 世界半径（CPU 按 zoom 夹住）
uniform float ring_width_ratio : hint_range(0.05, 0.6) = 0.24;
uniform vec4 attacker_color : source_color = vec4(0.80, 0.24, 0.16, 1.0);
uniform vec4 defender_color : source_color = vec4(0.22, 0.40, 0.72, 1.0);
uniform vec4 paper_color : source_color = vec4(0.975, 0.955, 0.905, 1.0);
uniform vec4 pencil_color : source_color = vec4(0.18, 0.15, 0.11, 1.0);
uniform bool aggregate_mode = false;    // 缩太小：只画实心进度点
uniform bool fog_enabled = false;
uniform sampler2D battle_decal : filter_linear, repeat_disable;
uniform float battle_decal_strength : hint_range(0.0, 1.0) = 0.38;

varying vec2 v_local;
varying vec2 v_world;
varying vec4 v_style;


void vertex() {
	// QuadMesh size is 1x1 (VERTEX in [-0.5, +0.5]); transform already scales
	// to battle_radius * 2 in world space, so v_local is simply VERTEX * 2.0.
	v_local = VERTEX * 2.0;
	v_world = MODEL_MATRIX[3].xy;
	v_style = INSTANCE_CUSTOM;
}

void fragment() {
	float aa = max(max(fwidth(v_local.x), fwidth(v_local.y)), 0.0006);
	vec2 p = v_local;
	float r = length(p);
	float ang = atan(p.x, p.y);                       // 顶部为 0，顺时针为正
	float t = fract(ang / 6.2831853 + 1.0);           // 0..1 顺时针
	float progress = clamp(v_style.r, 0.0, 1.0);
	float seed = v_style.b;
	float pulse = clamp(v_style.g, 0.0, 1.0);

	float blotch = pk_paper_blotch(v_world, aa);
	float disc = 1.0 - smoothstep(0.96 - aa, 0.96 + aa, r + blotch * 0.06);
	float ring_inner = 0.96 * (1.0 - ring_width_ratio);
	float ring_band = smoothstep(ring_inner - aa, ring_inner + aa, r)
		* (1.0 - smoothstep(0.96 - aa, 0.96 + aa, r));

	// 双色弧：分界在 t = progress，边界一像素内软化。
	float at_attacker = step(t, progress);
	float dist_to_edge = min(abs(t - progress), 1.0 - abs(t - progress));
	float edge_mix = 1.0 - smoothstep(0.0, aa * 2.2, dist_to_edge);
	vec3 arc = mix(defender_color.rgb, attacker_color.rgb, at_attacker);
	arc = mix(arc, mix(attacker_color.rgb, defender_color.rgb, 0.5), edge_mix * 0.5);

	vec3 paper = paper_color.rgb * (0.96 + blotch * 0.12);
	vec3 col = paper;
	if (!aggregate_mode) {
		vec2 decal_uv = vec2(0.5) + p * 0.42;
		vec4 decal = texture(battle_decal, decal_uv);
		float decal_mask = decal.a * battle_decal_strength;
		col = mix(col, decal.rgb, decal_mask);
	}
	float ring_ink = max(1.0 - smoothstep(aa, aa * 2.2, abs(r - ring_inner)),
		1.0 - smoothstep(aa, aa * 2.2, abs(r - 0.96)));
	col = mix(col, pencil_color.rgb * 0.85, ring_ink * 0.42 * (1.0 - edge_mix));
	col = mix(col, arc, ring_band * 0.95);

	// 每 25% 一道铅笔刻痕。
	float tick_phase = fract(t * 4.0);
	float tick = (1.0 - smoothstep(0.0, aa * 6.0, min(tick_phase, 1.0 - tick_phase))) * ring_band;
	col = mix(col, pencil_color.rgb, tick * 0.5);

	// 环内交叉短剑：若已有蜡印贴图且显影，避免与程序化短剑重影；仅在贴图弱时补画。
	float sword_fade = (1.0 - smoothstep(0.06, 0.22, aa)) * (1.0 - smoothstep(0.15, 0.35, battle_decal_strength));
	vec2 sp = p * 2.0;
	vec2 rp = vec2(sp.x * 0.7071 + sp.y * 0.7071, -sp.x * 0.7071 + sp.y * 0.7071);
	float blade_a = (1.0 - smoothstep(0.05, 0.09, abs(sp.x))) * step(abs(sp.y), 0.80);
	float blade_b = (1.0 - smoothstep(0.05, 0.09, abs(rp.x))) * step(abs(rp.y), 0.80);
	float cross_a = (1.0 - smoothstep(0.04, 0.08, abs(abs(sp.y) - 0.58))) * step(abs(sp.x), 0.20);
	float cross_b = (1.0 - smoothstep(0.04, 0.08, abs(abs(rp.y) - 0.58))) * step(abs(rp.x), 0.20);
	float swords = clamp(max(max(blade_a, blade_b), max(cross_a, cross_b) * 0.9), 0.0, 1.0)
		* sword_fade;
	col = mix(col, pencil_color.rgb, swords * 0.60);

	// 会战脉冲：环外冲击波 + 整环短暂提亮。
	float wave = 0.0;
	if (pulse < 1.0) {
		float wave_r = 1.0 + pulse * 0.85;
		wave = (1.0 - smoothstep(0.0, 0.09, abs(r - wave_r))) * (1.0 - pulse);
	}
	float flash = (1.0 - pulse) * pulse * 0.5;
	col = mix(col, vec3(1.0, 0.90, 0.66), clamp(wave * 0.6 + flash, 0.0, 1.0));
	float shake = reduced_motion ? 0.0 : sin(wall_seconds * 24.0 + seed * 20.0) * 0.02 * (1.0 - pulse);
	col *= 1.0 + shake;

	if (aggregate_mode) {
		// 缩到 0.35 以下：只留一个双色实心点，读攻守比例即可。
		float dot_r = 0.62;
		float m = 1.0 - smoothstep(dot_r - aa, dot_r + aa, r);
		col = mix(defender_color.rgb, attacker_color.rgb, step(t, progress));
		COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), m * 0.92 * layer_alpha);
	} else {
		float alpha = clamp(disc * 0.95 + wave * 0.5, 0.0, 1.0) * layer_alpha;
		COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), alpha);
	}
}

#else
// 军事区域和战线共用沿边距离、垂距、颜色和随机种子。
#ifdef PK_OVERLAY_FRONT
uniform float front_world_width = 4.2;
uniform vec4 hold_color : source_color = vec4(0.20, 0.44, 0.74, 1.0);   // 守方稳
uniform vec4 push_color : source_color = vec4(0.86, 0.25, 0.15, 1.0);   // 攻方稳
uniform vec4 neutral_color : source_color = vec4(0.58, 0.38, 0.22, 1.0);
uniform vec4 pencil_color : source_color = vec4(0.15, 0.12, 0.09, 1.0);
uniform float zigzag_amplitude = 0.42;   // 占线宽比例
uniform float zigzag_frequency = 9.0;    // 每世界单位的三角波数
uniform float bead_speed = 0.55;
uniform sampler2D frontier_grain : repeat_enable, filter_linear_mipmap;
#else
uniform float area_world_width = 3.0;
uniform vec4 pencil_color : source_color = vec4(0.17, 0.14, 0.11, 1.0);
uniform vec4 paper_color : source_color = vec4(0.98, 0.95, 0.88, 1.0);
uniform vec4 select_color : source_color = vec4(0.72, 0.19, 0.13, 1.0);
uniform float dash_length = 7.5;      // 世界单位
uniform float gap_length = 5.0;
uniform float flow_speed = 0.35;
uniform float noise_amount : hint_range(0.0, 0.5) = 0.14;
#endif

varying vec2 v_data;
varying vec4 v_color;

void vertex() {
	v_data = UV;
	v_color = COLOR;
}

void fragment() {
	float seed = v_color.a;
	float d = v_data.y;
	float aa = max(fwidth(d), 0.0002);
#ifdef PK_OVERLAY_FRONT
	float w = max(front_world_width, 0.001);
	float lod = fwidth(v_data.x) * 2.0 + aa * 0.5;

	// 手绘锯齿：三角波 + 低频漂移，高频按足迹淡出。
	float jag_fade = 1.0 - smoothstep(0.15, 0.45, lod);
	float tri = abs(fract(v_data.x * zigzag_frequency / 3.14159 + seed) - 0.5) * 2.0;
	float jag = (tri - 0.5) * zigzag_amplitude * w * jag_fade;
	float drift = (pk_fbm(vec2(v_data.x * 1.7 + seed * 13.0, seed * 7.0), lod) - 0.5) * w * 0.30;
	float dn = d - jag - drift;

	// 线宽：三角波驱动的起伏（不是等宽矢量线），两端由 CPU 收尖。
	float half_w = w * (0.42 + 0.30 * (0.5 + 0.5 * sin(v_data.x * 0.9 + seed * 6.0)));

	float body = smoothstep(half_w + aa, half_w - aa, abs(dn));
	float ink_edge = (1.0 - smoothstep(aa * 0.8, aa * 1.8,
		abs(abs(dn) - half_w * 0.88))) * 0.60;
	// 纸边高光：中心线一道浅色，模拟纸被撕开后露出的白纤维。
	float fiber = (1.0 - smoothstep(aa, aa * 2.2, abs(dn) - aa * 0.6)) * 0.35;

	vec3 col = v_color.rgb;
	vec3 stamp = texture(frontier_grain, fract(vec2(v_data.x * 0.035 + seed * 7.0,
		d * 0.09 + seed * 3.0))).rgb;
	col *= 0.91 + stamp * 0.16;
	col = mix(col, pencil_color.rgb, ink_edge);
	col = mix(col, vec3(1.0, 0.95, 0.82), fiber * 0.45);

	// 进度流动珠：沿线方向移动的亮点，直观读出推进方向。
	float flow = reduced_motion ? 0.5 : fract(v_data.x * 0.16 - wall_seconds * bead_speed + seed);
	float bead = smoothstep(0.88, 1.0, flow)
		* (1.0 - smoothstep(0.0, half_w, abs(dn)));
	col = mix(col, vec3(1.0, 0.93, 0.72), bead * 0.38);

	// 战火烤黄：中心线 2 倍宽内的地面轻微暖化。
	float burn = (1.0 - smoothstep(w * 0.4, w * 1.9, abs(dn))) * 0.20;
	col = mix(col, push_color.rgb, burn * 0.6);

	float alpha = clamp(body * 0.94 + ink_edge * 0.45 + burn * 0.32 + fiber * 0.2,
		0.0, 1.0) * layer_alpha;
#else
	float w = max(area_world_width, 0.001);
	// 沿边手绘抖动（边局部坐标，wrap 副本一致）。
	float wobble = (pk_value_noise(vec2(v_data.x * 0.22 + seed * 91.0, seed * 37.0)) - 0.5)
		* 2.0 * noise_amount * w;
	float dn = d + wobble;

	// 虚线相位：沿边距离 + 缓慢流动。
	float flow = reduced_motion ? 0.0 : wall_seconds * flow_speed;
	float period = max(dash_length + gap_length, 1.0);
	float phase = mod(v_data.x + flow + seed * period, period);
	float dash_aa = max(fwidth(v_data.x), 0.0003);
	float dash = 1.0 - smoothstep(dash_length - dash_aa, dash_length + dash_aa, phase);
	// 缩到虚线周期小于 ~3 像素时退为实线，避免闪烁。
	float dash_lod = smoothstep(2.2, 4.0, period / max(dash_aa, 0.0001));
	dash = mix(1.0, dash, dash_lod);

	float outer = smoothstep(-aa, aa, dn);
	float inner = 1.0 - smoothstep(w - aa, w + aa, dn);
	float line = outer * inner * dash;

	float casing = 1.0 - smoothstep(w * 0.42 - aa, w * 0.42 + aa, dn);
	vec3 ink = mix(v_color.rgb, pencil_color.rgb, 0.55);
	vec3 col = mix(ink, pencil_color.rgb * 0.8, casing * 0.7);
	// 虚线尾部压一层淡纸色，让断口看起来像铅笔没画到底。
	float tip = smoothstep(dash_length - dash_aa * 2.0, dash_length, phase);
	col = mix(col, paper_color.rgb, tip * 0.35 * (1.0 - casing));

	float alpha = line * 0.90 * layer_alpha;
	// 选中区域再加一道朱红内描。
	float select_ring = (1.0 - smoothstep(w * 0.18 - aa, w * 0.18 + aa, dn)) * line;
	col = mix(col, select_color.rgb, select_ring * 0.8);
#endif
	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), clamp(alpha, 0.0, 1.0));
}
#endif
