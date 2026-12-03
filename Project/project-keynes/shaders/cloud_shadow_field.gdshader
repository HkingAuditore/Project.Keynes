shader_type canvas_item;
render_mode unshaded;

uniform sampler2D weather_lut : filter_nearest, repeat_disable;
uniform sampler2D weather_lut_prev : filter_nearest, repeat_disable;
uniform bool has_weather_prev = false;
uniform float weather_lerp = 1.0;
uniform vec2 lut_dims = vec2(1.0);
uniform vec2 world_origin = vec2(0.0);
uniform vec2 world_size = vec2(1.0);
uniform float wrap_origin_x = 0.0;
uniform float wrap_period_x = 0.0;
uniform float world_time = 0.0;
uniform float cloud_shadow_coverage_gain : hint_range(0.25, 3.0, 0.01) = 1.0;
uniform float cloud_shadow_motion_speed : hint_range(0.0, 2.0, 0.005) = 0.15;
// UV 平流增益。motion_speed 保留为世界尺度调参，单独的增益避免
// 小地图/大地图在归一化 UV 后看起来像完全不动。
uniform float cloud_shadow_uv_scroll_gain : hint_range(0.0, 128.0, 0.5) = 8.0;
// 低频云形随时间翻涌变形的速度（0 = 静止不变形，只随风平移）。
uniform float cloud_shadow_morph_speed : hint_range(0.0, 8.0, 0.05) = 1.0;
uniform float cloud_shadow_shape_contrast : hint_range(0.0, 1.0, 0.01) = 1.0;
uniform float cloud_shadow_noise_warp : hint_range(0.0, 1.0, 0.01) = 0.36;
uniform float cloud_shadow_dynamic_detail_gain : hint_range(0.0, 1.0, 0.01) = 0.32;
uniform float cloud_shadow_dynamic_warp_gain : hint_range(0.0, 6.0, 0.05) = 0.8;
uniform float cloud_shadow_edge_softness : hint_range(0.0, 2.0, 0.01) = 1.1;
// Retained for material ABI compatibility. Wind no longer reshapes cloud
// morphology, so this legacy authoring value is intentionally inert.
uniform float cloud_shadow_wind_influence : hint_range(0.0, 1.0, 0.01) = 0.22;
uniform float cloud_shadow_mask_bias : hint_range(0.0, 0.8, 0.01) = 0.1;
// [cloud-tiling 2026-11-18] 每个世界 wrap 周期里铺几遍噪声纹理，取整生效：
// tile_period = world_wrap / repeat。只有整数除，fold 两侧才会采到同一 texel
// （非整数除会在接缝处错半格 → 一条竖向的错位缝）。
// 1 = 一个周期铺满（云团直径 3~5 格）；2 = 云团减半、数量翻倍。
// 这个值以前是 cloud_shadow_cell_scale，但那个 uniform 在 2026-11-07 重写形状
// 采样时被漏掉、从未被读取过 —— 所以"调 tiling 没反应"是必然的。
uniform float cloud_shadow_tile_repeat : hint_range(1.0, 8.0, 1.0) = 1.0;
// 云体内部的厚薄调制幅度：0 = 云心是一个常数值（一块铁板），1 = 最强。
uniform float cloud_shadow_interior_detail : hint_range(0.0, 1.0, 0.01) = 0.45;
// 云形各段的采样 LOD 由"世界 texel 尺寸"解析算出，不能用 texture() 的隐式导数：
// 本 shader 的 UV 是折叠过的，fold 处 d(base_uv)/dpixel 会爆到一整个周期，
// 隐式 LOD 于是在那一两列取到最粗 mip —— 那就是东西接缝的真正来源。
// cloud_noise_texel_world = tile_period / 噪声纹理宽度，由 CPU 侧写入。
uniform float cloud_noise_texel_world = 5.95;
// 云形采样的目标世界 texel（越大越柔）。实际 footprint 取它和场像素世界尺寸
// 的较大者，所以低分辨率场（LOW/MID/移动端）也不会走样。
uniform float cloud_shadow_detail_texel_world : hint_range(1.0, 64.0, 0.5) = 8.0;
uniform float cloud_shadow_world_scale : hint_range(0.001, 0.1, 0.001) = 0.1;
uniform float cloud_shadow_erosion : hint_range(0.0, 1.0, 0.01) = 0.4;
// 天气 LUT 的连续量空间混合参数保留为材质 ABI；实际权重现在由世界空间
// 六边形中心距离计算，不再把整格邻居平均值铺满当前 cell。
uniform float cloud_shadow_hex_world_diameter = 44.0;
// [cloud-tex 2026-11-07] 离线烘焙的 Perlin-Worley 无缝噪声（tools/prebake_cloud_shadow_noise.gd）：
//   R = 主体形状（低频 Perlin-Worley，蓬松连通）G = 中频 Worley 反相（边缘侵蚀）
//   B = 高频 Worley 反相（细节）        A = 低频 Perlin（域扭曲位移场）
// cloud_shadow_base_tex 是另一张离线底图；它只提供宏观云团覆盖，不在运行时烘焙。
uniform sampler2D cloud_shadow_base_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloud_noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D wind_lut : filter_nearest, repeat_disable;
uniform bool has_local_wind = false;
uniform sampler2D wind_lut_prev : filter_nearest, repeat_disable;
uniform bool has_wind_prev = false;
uniform sampler2D wind_lut_phase0 : filter_nearest, repeat_disable;
uniform sampler2D wind_lut_phase1 : filter_nearest, repeat_disable;
uniform bool has_phase_wind_luts = false;
uniform sampler2D prev_field_tex : filter_linear, repeat_disable;
uniform bool has_history = false;
uniform float history_dt = 0.0;
uniform float advect_dt = 0.0;
// Wind is a visual transport input. It needs its own transition because the
// weather LUT can commit independently of the wind field.
uniform float wind_lerp = 1.0;

#define VT_USE_MAP_INDEX
#include "res://shaders/include/visual_tile_sampling.gdshaderinc"

int decode_cell_id(vec2 uv) {
	vec2 id_bytes = visual_sample_map_index(uv).gb;
	int cell_id = int(id_bytes.r * 255.0 + 0.5) + 256 * int(id_bytes.g * 255.0 + 0.5);
	if (cell_id >= 65535 || float(cell_id) >= lut_dims.x * lut_dims.y) {
		return -1;
	}
	return cell_id;
}

vec2 cell_lut_uv(int cell_id) {
	float width = max(lut_dims.x, 1.0);
	return (vec2(mod(float(cell_id), width), floor(float(cell_id) / width)) + 0.5)
		/ max(lut_dims, vec2(1.0));
}

vec2 weather_world_to_uv(vec2 world_pos) {
	if (wrap_period_x > 0.0001) {
		world_pos.x = wrap_origin_x + mod(world_pos.x - wrap_origin_x, wrap_period_x);
	}
	return vec2(
		(world_pos.x - world_origin.x) / max(world_size.x, 0.0001),
		clamp((world_pos.y - world_origin.y) / max(world_size.y, 0.0001), 0.0, 1.0)
	);
}

vec2 weather_hex_center(vec3 cube) {
	float radius = max(cloud_shadow_hex_world_diameter * 0.5, 1.0);
	return vec2(
		sqrt(3.0) * radius * (cube.x + 0.5 * cube.y),
		1.5 * radius * cube.y);
}

vec3 weather_cube_round(vec3 cube) {
	vec3 rounded = floor(cube + 0.5);
	vec3 delta = abs(rounded - cube);
	if (delta.x > delta.y && delta.x > delta.z) {
		rounded.x = -rounded.y - rounded.z;
	} else if (delta.y > delta.z) {
		rounded.y = -rounded.x - rounded.z;
	} else {
		rounded.z = -rounded.x - rounded.y;
	}
	return rounded;
}

vec4 weather_cell_value(int cell_id) {
	if (cell_id < 0 || float(cell_id) >= lut_dims.x * lut_dims.y) {
		return vec4(0.0);
	}
	vec4 current = texture(weather_lut, cell_lut_uv(cell_id));
	if (has_weather_prev) {
		vec4 previous = texture(weather_lut_prev, cell_lut_uv(cell_id));
		current.gba = mix(previous.gba, current.gba, clamp(weather_lerp, 0.0, 1.0));
	}
	return current;
}

vec4 weather_at(vec2 uv) {
	vec2 world_pos = world_origin + uv * world_size;
	float radius = max(cloud_shadow_hex_world_diameter * 0.5, 1.0);
	float qf = (sqrt(3.0) / 3.0 * world_pos.x - world_pos.y / 3.0) / radius;
	float rf = (2.0 / 3.0 * world_pos.y) / radius;
	vec3 center_cube = weather_cube_round(vec3(qf, rf, -qf - rf));
	vec2 center_world = weather_hex_center(center_cube);
	vec2 east = vec2(sqrt(3.0) * radius, 0.0);
	vec2 diag = vec2(sqrt(3.0) * radius * 0.5, 1.5 * radius);
	vec2 candidates[7] = vec2[7](
		center_world,
		center_world + east,
		center_world - east,
		center_world + diag,
		center_world + vec2(-diag.x, diag.y),
		center_world - diag,
		center_world + vec2(diag.x, -diag.y)
	);
	vec3 weather_sum = vec3(0.0);
	float weight_sum = 0.0;
	float support = 1.55 * radius;
	int center_id = decode_cell_id(weather_world_to_uv(center_world));
	for (int i = 0; i < 7; i++) {
		int candidate_id = decode_cell_id(weather_world_to_uv(candidates[i]));
		if (candidate_id < 0) {
			continue;
		}
		float distance_to_sample = length(candidates[i] - world_pos);
		float weight = 1.0 - smoothstep(0.0, support, distance_to_sample);
		if (weight <= 0.0001) {
			continue;
		}
		weather_sum += weather_cell_value(candidate_id).gba * weight;
		weight_sum += weight;
	}
	if (weight_sum <= 0.0001) {
		return weather_cell_value(center_id);
	}
	// 天气类型仍保留中心 cell；云量/水汽则按世界空间中的六边形中心距离
	// 连续混合。这里不再把整格邻居平均值铺满当前 cell。
	vec4 center = weather_cell_value(center_id);
	return vec4(center.r, weather_sum / weight_sum);
}

// [cloud-tiling 2026-11-18] 这里原来还留着 value noise / cellular 三个函数，
// 自从 2026-11-07 改成采样预烘 Perlin-Worley 纹理后就再没有调用点。删掉，
// 免得下次又被当成"云形来源"去调参。
vec2 decode_wind(vec4 encoded) {
	vec2 direction = encoded.rg * 2.0 - 1.0;
	float direction_length = length(direction);
	return direction_length > 0.01
		? direction / direction_length * (0.25 + encoded.b) : vec2(0.0);
}


// 两个相位分别读取由 CPU 在各自周期零权重边界锁存的风场纹理，
// 同时输出最新实时风场供 RT 历史帧做增量平流与时间平滑。
void sample_wind_cell_triple(int cell_id, out vec2 phase0_wind, out vec2 phase1_wind, out vec2 latest_wind) {
	phase0_wind = vec2(0.0);
	phase1_wind = vec2(0.0);
	latest_wind = vec2(0.0);
	if (has_local_wind && cell_id >= 0) {
		vec2 uv = cell_lut_uv(cell_id);
		latest_wind = decode_wind(texture(wind_lut, uv));
		if (has_phase_wind_luts) {
			phase0_wind = decode_wind(texture(wind_lut_phase0, uv));
			phase1_wind = decode_wind(texture(wind_lut_phase1, uv));
		} else {
			phase0_wind = latest_wind;
			phase1_wind = latest_wind;
		}
	}
}

void sample_wind_triple(vec2 uv, out vec2 phase0_wind, out vec2 phase1_wind, out vec2 latest_wind) {
	phase0_wind = vec2(0.0);
	phase1_wind = vec2(0.0);
	latest_wind = vec2(0.0);
	if (has_local_wind) {
		vec2 world_pos = world_origin + uv * world_size;
		float radius = max(cloud_shadow_hex_world_diameter * 0.5, 1.0);
		float qf = (sqrt(3.0) / 3.0 * world_pos.x - world_pos.y / 3.0) / radius;
		float rf = (2.0 / 3.0 * world_pos.y) / radius;
		vec3 center_cube = weather_cube_round(vec3(qf, rf, -qf - rf));
		vec2 center_world = weather_hex_center(center_cube);
		vec2 east = vec2(sqrt(3.0) * radius, 0.0);
		vec2 diag = vec2(sqrt(3.0) * radius * 0.5, 1.5 * radius);
		vec2 candidates[7] = vec2[7](
			center_world,
			center_world + east,
			center_world - east,
			center_world + diag,
			center_world + vec2(-diag.x, diag.y),
			center_world - diag,
			center_world + vec2(diag.x, -diag.y)
		);
		vec2 phase0_sum = vec2(0.0);
		vec2 phase1_sum = vec2(0.0);
		vec2 latest_sum = vec2(0.0);
		float weight_sum = 0.0;
		float support = 1.55 * radius;
		for (int i = 0; i < 7; i++) {
			int candidate_id = decode_cell_id(weather_world_to_uv(candidates[i]));
			vec2 cell_phase0;
			vec2 cell_phase1;
			vec2 cell_latest;
			sample_wind_cell_triple(candidate_id, cell_phase0, cell_phase1, cell_latest);
			float distance_to_sample = length(candidates[i] - world_pos);
			float weight = 1.0 - smoothstep(0.0, support, distance_to_sample);
			if (weight > 0.0001 && (dot(cell_phase0, cell_phase0) > 0.0001
					|| dot(cell_phase1, cell_phase1) > 0.0001
					|| dot(cell_latest, cell_latest) > 0.0001)) {
				phase0_sum += cell_phase0 * weight;
				phase1_sum += cell_phase1 * weight;
				latest_sum += cell_latest * weight;
				weight_sum += weight;
			}
		}
		if (weight_sum > 0.0001) {
			phase0_wind = phase0_sum / weight_sum;
			phase1_wind = phase1_sum / weight_sum;
			latest_wind = latest_sum / weight_sum;
			return;
		}
	}
}

vec2 wrap_field_uv(vec2 uv) {
	if (wrap_period_x > 0.0001 && world_size.x > 0.0001) {
		float world_x = world_origin.x + uv.x * world_size.x;
		float wrapped_x = wrap_origin_x + mod(world_x - wrap_origin_x, wrap_period_x);
		uv.x = (wrapped_x - world_origin.x) / world_size.x;
	} else {
		uv.x = clamp(uv.x, 0.0, 1.0);
	}
	uv.y = clamp(uv.y, 0.0, 1.0);
	return uv;
}

// [cloud-tiling 2026-11-18] 每段的采样 LOD 都从"采样 footprint 的世界尺寸"解析
// 算出来，绝不依赖 texture() 的隐式导数：本 shader 的世界 UV 在 fold 处会从
// 一整周期跳到 0，导数随之爆炸，隐式 LOD 会在那一两列直接取到最粗 mip —— 一条
// 竖向硬缝就是这么来的（用探针在恒定天气下量到的 fold 列梯度是平均列的 4.7 倍）。
float cloud_band_lod(float footprint_world, float freq) {
	float texel_world = max(cloud_noise_texel_world, 0.0001);
	return log2(max(footprint_world * freq / texel_world, 1.0));
}

float cloud_flow_shape(vec2 base_uv, vec2 drift,
		float footprint_world, float cycle_seed, out float puff) {
	// 云影是高空云层投射到地面的柔和半影，不需要高频碎纹：
	// 采样 footprint 至少柔化到 18 世界单位，天然滤掉贴图里的细碎高频噪点。
	float soft_footprint = max(footprint_world, 18.0);
	float lod_base = cloud_band_lod(soft_footprint, 1.0);
	float lod_macro = lod_base + 1.0;
	vec2 cycle_shift = vec2(cycle_seed * 0.173, cycle_seed * 0.317);
	// 宏观云团底图：严格按世界空间 base_uv 展开，保证全图云团密度与尺度均匀。
	vec4 base_layer = textureLod(cloud_shadow_base_tex,
		base_uv + cycle_shift + drift * 0.75, lod_macro);
	float macro_density = smoothstep(0.18, 0.84, base_layer.r);
	float macro_edge = smoothstep(0.22, 0.80, base_layer.g);
	// Wind only transports the cloud field through drift. Keep morphology in
	// stable world-space noise so a wind publication cannot reshape a cloud.
	vec2 uv_shaped = base_uv + cycle_shift + drift;
#ifndef CLOUD_SHADOW_DETAIL_LOW
	// 只保留一层低频、大尺度的柔和域扭曲（mip + 2.0），并用 cloud_shadow_morph_speed
	// 独立驱动低频扭曲场的随时间缓慢演进，避免高频细碎褶皱。
	float lod_warp = lod_base + 2.0;
	vec2 morph_shift = vec2(world_time * 0.0065, -world_time * 0.0042)
		* max(cloud_shadow_morph_speed, 0.0);
	float warp_x = textureLod(cloud_noise_tex,
		base_uv + cycle_shift + drift * 0.5 + morph_shift + vec2(0.317, 0.113), lod_warp).a;
	float warp_y = textureLod(cloud_noise_tex,
		base_uv + cycle_shift + drift * 0.5 - morph_shift * 0.85 + vec2(0.731, 0.427), lod_warp).a;
	float warp_amp = clamp(cloud_shadow_noise_warp, 0.0, 1.0) * 0.014
		+ clamp(cloud_shadow_dynamic_warp_gain, 0.0, 6.0) * 0.012;
	uv_shaped += (vec2(warp_x, warp_y) - vec2(0.5)) * 2.0 * warp_amp;
#endif
	vec4 n = textureLod(cloud_noise_tex, uv_shaped, lod_base);
	// 云影只需低频主体(n.r)与温和中频起伏(n.g)，去掉高频 Worley(n.b) 与 2x detail_n。
	puff = clamp(n.g, 0.0, 1.0);
	float shape = n.r
		- (n.g - 0.5) * cloud_shadow_erosion * 0.45;
	shape = shape * mix(0.72, 1.12, macro_density)
		+ (macro_edge - 0.5) * 0.10
		+ (n.g - 0.5) * cloud_shadow_dynamic_detail_gain * 0.12;
	return shape;
}

void fragment() {
	vec2 mask_uv = wrap_field_uv(UV);
	// UV 只用来定位当前 field texel；所有云形采样统一从世界空间位置派生，
	// 不随 cell mesh 或局部 UV 重置。
	vec2 world_pos = world_origin + mask_uv * world_size;
	vec4 weather = weather_at(mask_uv);
	// 与 weather_overlay.gdshader 同口径：保留平滑水汽缓冲并抬高起影门槛。
	float coverage = clamp(weather.b + 0.45 * weather.a, 0.0, 1.0);
	float world_wrap = max(wrap_period_x, 1.0);
	// [cloud-tiling 2026-11-18] 平铺次数取整后除周期：只有整数除，fold 两侧
	// 才会落在同一 texel 上（非整数除 = 接缝错半格）。
	float tile_repeat = max(1.0, floor(cloud_shadow_tile_repeat + 0.5));
	float tile_period = world_wrap / tile_repeat;
	vec2 phase0_wind;
	vec2 phase1_wind;
	vec2 latest_wind;
	sample_wind_triple(mask_uv, phase0_wind, phase1_wind, latest_wind);
	// 历史 RT 的 GB 通道保存时间平滑后的风场向量，用真实墙钟步长阻尼风向突变。
	float wind_alpha = has_history
		? (1.0 - exp(-max(history_dt, 0.0) / 0.45))
		: 1.0;
	vec2 smooth_wind = has_history
		? mix(texture(prev_field_tex, mask_uv).gb, latest_wind, wind_alpha)
		: latest_wind;
	float target_shadow = 0.0;
	// 统一目标场与历史 RT 平流的速度口径，避免高速下两者的位移速度打架。
	float raw_drift_rate_tile = cloud_shadow_motion_speed * cloud_shadow_uv_scroll_gain
		* 0.50 / max(world_wrap * cloud_shadow_world_scale, 1.0);
	float drift_scale = min(raw_drift_rate_tile * 24.0, 0.60);
	float effective_drift_rate_tile = drift_scale / 24.0;
	if (coverage > 0.001) {
		// LUT 云量只定义云影可以出现的范围；形状和运动来自独立噪声场。
		float masked_coverage = clamp(coverage * cloud_shadow_coverage_gain, 0.0, 1.0);
		float edge_softness = clamp(cloud_shadow_edge_softness, 0.0, 2.0);
		float mask_softness = clamp(edge_softness, 0.0, 1.0);
		float mask_lo = max(cloud_shadow_mask_bias - 0.06 * mask_softness, 0.0);
		float mask_hi = min(cloud_shadow_mask_bias + 0.80 + 0.16 * mask_softness, 1.0);
		float mask = smoothstep(mask_lo, mask_hi, masked_coverage);
		// X 使用圆柱 wrap 原点；Y 不应使用绝对世界坐标。地图赤道附近
		// world_pos.y 会穿过 0，直接除以世界周期会让 repeat 纹理在赤道
		// 发生一次 UV 折返，形成整条横向断裂。改用相对 world_origin.y 的
		// 非负世界距离，噪声仍是 world-space 且不会在赤道重置。
		vec2 base_uv = vec2(
			(world_pos.x - wrap_origin_x) / tile_period,
			(world_pos.y - world_origin.y) / tile_period);
		// 采样 footprint 用**未折叠**的 UV 求导：UV 是场 quad 上的线性参数，
		// 这里的 fwidth 恒定，不会被 fold 污染。取 x/y 较大者（纵向 texel
		// 通常更粗）。再和"目标柔化 texel"取大者，低分辨率场也不会走样。
		float footprint_world = max(
			fwidth(UV.x) * world_size.x,
			fwidth(UV.y) * world_size.y);
		footprint_world = max(footprint_world, cloud_shadow_detail_texel_world);
		float cycle = world_time / 24.0;
		float phase0 = fract(cycle);
		float phase1 = fract(phase0 + 0.5);
		// 余弦平滑窗 + 保方差混合（同海面洋流 water_hash_ripple_flow）：
		// 既保证相位切换点一阶导数为 0，又避免两相 50/50 叠合时对比度骤降造成的“一阵一阵”脉动。
		float phase_weight = 0.5 - 0.5 * cos(phase0 * 6.2831853);
		float cycle0 = floor(cycle);
		float cycle1 = floor(cycle + 0.5);
		// 每个相位的位移都限制在一个 24 秒周期内。phase0_wind / phase1_wind 由 CPU
		// 在各自相位归零（权重为 0）时锁存，周期中途的新风发布不会改写活跃相位的位移。
		float puff0 = 0.5;
		float puff1 = 0.5;
		float shape0 = cloud_flow_shape(base_uv,
			-phase0_wind * phase0 * drift_scale, footprint_world, cycle0, puff0);
		float shape1 = cloud_flow_shape(base_uv,
			-phase1_wind * phase1 * drift_scale, footprint_world, cycle1, puff1);
		float var_norm = inversesqrt(
			phase_weight * phase_weight + (1.0 - phase_weight) * (1.0 - phase_weight));
		float shape = 0.5 + (mix(shape1, shape0, phase_weight) - 0.5) * var_norm;
		float puff = clamp(0.5 + (mix(puff1, puff0, phase_weight) - 0.5) * var_norm, 0.0, 1.0);
		float cloud_floor = mix(0.24, 0.02, cloud_shadow_shape_contrast);
		float edge_lo = max(0.05, 0.28 - 0.13 * edge_softness);
		float edge_hi = min(1.04, 0.82 + 0.13 * edge_softness);
		float density = smoothstep(edge_lo, edge_hi, shape);
		density = clamp(density * mix(1.0, 0.42 + 0.66 * puff,
			clamp(cloud_shadow_interior_detail, 0.0, 1.0)), 0.0, 1.0);
		target_shadow = mask * (cloud_floor
			+ (1.0 - cloud_floor) * density);
#ifdef CLOUD_SHADOW_DETAIL_LOW
		target_shadow *= 0.92;
#endif
	}
	float cloud_shadow = target_shadow;
	if (has_history) {
		// 按本帧风场增量对上一帧云影 RT 做半拉格朗日平流，再以真实墙钟时间常数
		// 指数平滑融合：消除高速推进下天气 LUT 高频刷新与风场变化引起的闪烁。
		vec2 flow_step_uv = smooth_wind * (effective_drift_rate_tile * tile_period * max(advect_dt, 0.0))
			/ max(world_size, vec2(1.0));
		vec2 advected_uv = wrap_field_uv(mask_uv - flow_step_uv);
		float prev_shadow = texture(prev_field_tex, advected_uv).r;
		float shadow_alpha = 1.0 - exp(-max(history_dt, 0.0) / 0.22);
		cloud_shadow = mix(prev_shadow, target_shadow, shadow_alpha);
	}
	COLOR = vec4(clamp(cloud_shadow, 0.0, 1.0), smooth_wind.x, smooth_wind.y, 1.0);
}
